[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    . (Join-Path -Path $PSScriptRoot -ChildPath 'Get-MFCodeNumber.ps1')
    $ids = @{}
    $read = {
        param([string]$Code)
        $tokens = $errors = $null
        $ast = [Management.Automation.Language.Parser]::ParseInput($Code, [ref]$tokens, [ref]$errors)
        @(Get-MFFunctionPiece -Function $ast.EndBlock.Statements[0] -Id $ids | Sort-Object)
    }
    $original = & $read 'function Get-A { param($Path) $lines = Get-Content -LiteralPath $Path; if($lines.Count -gt 5){ "Too many" } }'
}

Describe 'Get-MFFunctionPiece' {
    It 'Should give the same pieces when only the names of variables, the values and the case differ' {
        $original.Count | Should -BeGreaterThan 3
        & $read 'function Get-B { param($File) $text = get-content -literalpath $File; if($text.count -gt 90){ "Long" } }' | Should -Be $original
    }
    It 'Should give different pieces when the <What> differs, and keep those around it' -ForEach @(
        @{ What = 'command'; Code = 'function Get-B { $lines = Get-Item -LiteralPath $Path; if($lines.Count -gt 5){ "Too many" } }' }
        @{ What = 'parameter'; Code = 'function Get-B { $lines = Get-Content -Path $Path; if($lines.Count -gt 5){ "Too many" } }' }
        @{ What = 'operator'; Code = 'function Get-B { $lines = Get-Content -LiteralPath $Path; if($lines.Count -lt 5){ "Too many" } }' }
        @{ What = 'member'; Code = 'function Get-B { $lines = Get-Content -LiteralPath $Path; if($lines.Length -gt 5){ "Too many" } }' }
    ) {
        $changed = & $read $Code
        $shared = @($changed | Where-Object { $_ -in $original }).Count
        $shared | Should -BeGreaterThan 0
        $shared | Should -BeLessThan $original.Count
    }
    It 'Should not read the param or begin block, but read process and end' {
        & $read 'function Get-B { param($Path = (Get-Content -LiteralPath "x")) begin{ $lines = Get-Content -LiteralPath $Path } process{ } }' | Should -BeNullOrEmpty
        & $read 'function Get-B { process{ $lines = Get-Content -LiteralPath $Path } end{ if($lines.Count -gt 5){ "Too many" } } }' | Where-Object { $_ -in $original } | Should -Not -BeNullOrEmpty
    }
    It 'Should tell a member named by a variable from one with a name, whatever the variable' {
        $first = & $read 'function Get-A { $a = $b.$name + 1 }'
        & $read 'function Get-B { $a = $b.$other + 1 }' | Should -Be $first
        & $read 'function Get-B { $a = $b.Name + 1 }' | Should -Not -Be $first
    }
}