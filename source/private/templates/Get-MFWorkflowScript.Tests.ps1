[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Get-MFWorkflowScript'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    . (Join-Path $PSScriptRoot 'Get-MFWorkflowFile.ps1')

    #A script of ModuleForge's, which runs another beside it
    $templateFolder = Join-Path $TestDrive 'templates'
    $null = New-Item -ItemType Directory -Path $templateFolder
    Set-Content -LiteralPath (Join-Path $templateFolder 'Sign.ps1') -Value "<#`n./scripts/InHelp.ps1`n#>`n& (Join-Path -Path `$PSScriptRoot -ChildPath 'List.ps1')"
    Set-Content -LiteralPath (Join-Path $templateFolder 'List.ps1') -Value "'nothing more'"
    $catalog = foreach($name in 'Sign', 'List', 'Unused'){ [PSCustomObject]@{ ProjectPath = "scripts/$name.ps1"; Kind = 'Script'; Source = Join-Path $templateFolder "$name.ps1" } }

    $newProject = {
        param([hashtable]$File)
        $path = Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $path
        foreach($name in $File.Keys)
        {
            $full = Join-Path $path $name
            $null = New-Item -ItemType Directory -Path (Split-Path $full -Parent) -Force
            Set-Content -LiteralPath $full -Value $File[$name]
        }
        $path
    }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFWorkflowScript' {
    It 'Should find a script <Name>, and the one it runs in turn' -ForEach @(
        @{ Name = 'a GitHub workflow calls'; File = '.github/workflows/a.yml'; Call = '          $x = ./scripts/Sign.ps1 -Path .' }
        @{ Name = 'an Azure DevOps pipeline calls'; File = '.azuredevops/pipelines/a.yml'; Call = '      $x = ./scripts/Sign.ps1' }
        @{ Name = 'called from a checkout in its own folder'; File = '.github/workflows/a.yaml'; Call = '  ./signing/scripts/Sign.ps1' }
        @{ Name = 'called with backslashes'; File = '.github/workflows/a.yml'; Call = '  & .\scripts\Sign.ps1' }
        @{ Name = 'joined from a folder'; File = '.github/workflows/a.yml'; Call = "  Join-Path -Path (Get-Location).Path -ChildPath 'scripts/Sign.ps1'" }
    ) {
        $found = @(Get-MFWorkflowScript -ModulePath (& $newProject @{ $File = $Call }) -Catalog $catalog)
        $found.Path | Should -Be 'scripts/Sign.ps1', 'scripts/List.ps1'
        $found.UsedBy | Should -Be $File, 'scripts/Sign.ps1'
        $found.Exists | Should -Be $false, $false
        $found.Template.Source | Should -Be @($catalog[0].Source, $catalog[1].Source)
    }

    It 'Should say a script is there when it is, reading the project''s own copy for what it runs' {
        $project = & $newProject @{ '.github/workflows/a.yml' = './scripts/Sign.ps1'; 'scripts/Sign.ps1' = "'changed, and runs nothing'" }
        $found = @(Get-MFWorkflowScript -ModulePath $project -Catalog $catalog)
        $found.Path | Should -Be 'scripts/Sign.ps1'
        $found.Exists | Should -BeTrue
    }

    It 'Should find the project''s own script that isn''t there, with no template' {
        $found = @(Get-MFWorkflowScript -ModulePath (& $newProject @{ '.github/workflows/a.yml' = "./.github/scripts/Send-Status.ps1`n./scripts/Own.ps1" }) -Catalog $catalog)
        $found.Path | Should -Be '.github/scripts/Send-Status.ps1', 'scripts/Own.ps1'
        $found.Exists | Should -Be $false, $false
        $found.Where({ $_.Template }) | Should -BeNullOrEmpty
    }

    It 'Should find nothing in <Name>' -ForEach @(
        @{ Name = 'a comment'; File = @{ '.github/workflows/a.yml' = "# needs scripts/Sign.ps1`n      #and ./scripts/List.ps1" } }
        @{ Name = 'another repository''s folder'; File = @{ '.github/workflows/a.yml' = './tools/scripts/Theirs.ps1' } }
        @{ Name = 'a file that isn''t a workflow'; File = @{ '.github/workflows/a.yml.example' = './scripts/Sign.ps1'; 'docs/a.yml' = './scripts/Sign.ps1' } }
        @{ Name = 'a project with no workflows'; File = @{ 'readme.md' = 'hello' } }
    ) {
        Get-MFWorkflowScript -ModulePath (& $newProject $File) -Catalog $catalog | Should -BeNullOrEmpty
    }

    It 'Should follow a script in a subfolder to one above it' {
        $project = & $newProject @{ '.github/workflows/a.yml' = './signing/scripts/signing/Go.ps1'; 'scripts/signing/Go.ps1' = "& (Join-Path -Path `$PSScriptRoot -ChildPath '../Sign.ps1')" }
        $found = @(Get-MFWorkflowScript -ModulePath $project -Catalog $catalog)
        $found.Path | Should -Be 'scripts/signing/Go.ps1', 'scripts/Sign.ps1', 'scripts/List.ps1'
        $found.Exists | Should -Be $true, $false, $false
    }

    It 'Should list a script once, and read only the workflows it''s given' {
        $project = & $newProject @{ '.github/workflows/a.yml' = "./scripts/List.ps1`n./scripts/List.ps1"; '.github/workflows/b.yml' = './scripts/Sign.ps1' }
        @(Get-MFWorkflowScript -ModulePath $project -Catalog $catalog -WorkflowPath (Join-Path $project '.github/workflows/a.yml')).Path | Should -Be 'scripts/List.ps1'
    }
}
