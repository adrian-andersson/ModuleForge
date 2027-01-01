[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Get-MFTypeExportContent'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    #An exported name lasts as long as its process, so each of these runs in one of its own
    $zoo = "enum MFZooMood { Calm; Cross }`nclass MFZooKeeper { [string]`$Name; [string] Greet() { return Get-Greeting `$this.Name } }`nfunction Get-Greeting { param([string]`$Name) `"hello `$Name`" }`nfunction Get-Mood { param([MFZooMood]`$Mood) `"`$Mood`" }`n"
    $export = Get-MFTypeExportContent -ModuleName 'Zoo' -TypeName 'MFZooMood', 'MFZooKeeper'
    Set-Content -Path (Join-Path $TestDrive 'Zoo.psm1') -Value "$zoo`nSet-StrictMode -Version Latest`n`$ExecutionContext.SessionState.Module.OnRemove = { Write-Host 'the module''s own OnRemove' }`n$export"
    Set-Content -Path (Join-Path $TestDrive 'OtherZoo.psm1') -Value "enum MFZooMood { Asleep }`nfunction Get-Nap { [MFZooMood]::Asleep }`n$(Get-MFTypeExportContent -ModuleName 'OtherZoo' -TypeName 'MFZooMood')"
    $try = {
        param([string]$Code, [string]$Shell = 'pwsh')
        #Names are looked up when a script is read, so the import and its use are in two
        $probe = Join-Path $TestDrive "$([guid]::NewGuid().Guid).ps1"
        Set-Content -Path $probe -Value "Set-Location '$TestDrive'`n`$run = { param(`$Text) & ([scriptblock]::Create(`$Text)) }`n$Code"
        $policy = if($IsWindows){ '-ExecutionPolicy', 'Bypass' }
        @('' | & $Shell -NoProfile -NonInteractive @policy -File $probe 3>&1 6>&1).ForEach{ "$_" }
    }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFTypeExportContent' {
    It 'Should let a caller use the types, imported inside a function too, in <_>' -ForEach @('pwsh'; if($IsWindows){ 'powershell' }) {
        $said = & $try -Shell $_ -Code @'
function Start-Work { Import-Module ./Zoo.psm1; & $run '[MFZooMood]::Cross; ([MFZooKeeper]@{ Name = ''Zed'' }).Greet(); Get-Mood ([MFZooMood]::Calm)' }
Start-Work
'@
        $said | Should -Be 'Cross', 'hello Zed', 'Calm'
    }

    It 'Should give the names back when the module is removed, after the module''s own OnRemove' {
        $said = & $try @'
Import-Module ./Zoo.psm1
Remove-Module Zoo
"left: $(& $run '[bool](''MFZooMood'' -as [type])')"
'@
        $said | Should -Be 'the module''s own OnRemove', 'left: False'
    }

    It 'Should say nothing when the module is imported again, or in another runspace' {
        $said = & $try @'
Import-Module ./Zoo.psm1
Import-Module ./Zoo.psm1 -Force 6>$null
$other = [powershell]::Create()
$other.AddScript("Import-Module '$PWD/Zoo.psm1'; Get-Mood ([MFZooMood]::Calm)").Invoke()
$other.Streams.Warning
& $run 'Get-Mood ([MFZooMood]::Cross)'
'@
        $said | Should -Be 'Calm', 'Cross'
    }

    It 'Should warn about a name another module has, leave it alone, and still work' {
        $said = & $try @'
Import-Module ./Zoo.psm1
Import-Module ./OtherZoo.psm1
Get-Nap
Remove-Module OtherZoo
& $run '[MFZooMood]::Cross'
'@
        $said[0] | Should -BeLike '*OtherZoo can''t export ?MFZooMood?, as another module, or another version of this one, already has.*'
        $said[1..2] | Should -Be 'Asleep', 'Cross'
    }
}
