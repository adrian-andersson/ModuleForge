[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $ids = @{}
    $read = {
        param([string]$Code)
        $tokens = $errors = $null
        $ast = [Management.Automation.Language.Parser]::ParseInput($Code, [ref]$tokens, [ref]$errors)
        Get-MFCodeNumber -Block $ast.EndBlock -Id $ids
    }
    $original = & $read '$lines = Get-Content -LiteralPath $Path; if($lines.Count -gt 5){ "Too many" }'
}

Describe 'Get-MFCodeNumber' {
    It 'Should give the same numbers when only the names of variables, the values and the case differ' {
        (& $read '$text = get-content -literalpath $File; if($text.count -gt 90){ "Long" }').Numbers | Should -Be $original.Numbers
    }
    It 'Should give the whole another number when the <What> differs, and what''s around it the same' -ForEach @(
        @{ What = 'command'; Code = '$lines = Get-Item -LiteralPath $Path; if($lines.Count -gt 5){ "Too many" }' }
        @{ What = 'parameter'; Code = '$lines = Get-Content -Path $Path; if($lines.Count -gt 5){ "Too many" }' }
        @{ What = 'operator'; Code = '$lines = Get-Content -LiteralPath $Path; if($lines.Count -lt 5){ "Too many" }' }
        @{ What = 'member'; Code = '$lines = Get-Content -LiteralPath $Path; if($lines.Length -gt 5){ "Too many" }' }
        @{ What = 'type'; Code = '$lines = [IO.File]::ReadAllLines($Path); if($lines.Count -gt 5){ "Too many" }' }
    ) {
        $changed = & $read $Code
        $changed.Numbers | Should -Not -Be $original.Numbers
        @($changed.Numbers | Where-Object { $_ -in $original.Numbers }).Count | Should -BeGreaterThan 0
    }
    It 'Should tell a member named by a variable from one with a name, whatever the variable' {
        $first = (& $read '$a = $b.$name').Numbers
        (& $read '$a = $b.$other').Numbers | Should -Be $first
        (& $read '$a = $b.Name').Numbers | Should -Not -Be $first
    }
    It 'Should count the parts of each, and those with a name' {
        $code = & $read 'Get-Thing -Name $a'
        $pipeline = 0..($code.Nodes.Count - 1) | Where-Object { $code.Nodes[$_] -is [Management.Automation.Language.PipelineAst] }
        $code.Sizes[$pipeline] | Should -Be 5 -Because 'the pipeline, its command, and the command''s name, parameter and variable'
        $code.Names[$pipeline] | Should -Be 2 -Because 'the command and the parameter have names'
    }
}