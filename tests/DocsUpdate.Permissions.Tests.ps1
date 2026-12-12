[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

#The docsUpdate job lists its permissions, so every scope it doesn't list is none. Its checkout and gh release list
#use GITHUB_TOKEN, which a private repository refuses without contents: read. A public one allows them anyway,
#which is why ModuleForge's own runs never showed it

BeforeDiscovery{
    $root = Split-Path -Path $PSScriptRoot -Parent
    $workflows = @(
        @{ Name = 'the template'; Path = Join-Path $root 'source/resource/github/workflows/docsUpdate.yml.example' }
        @{ Name = 'ModuleForge''s own copy'; Path = Join-Path $root '.github/workflows/docsUpdate.yml' }
    )
}

Describe 'DocsUpdate in <Name>' -ForEach $workflows {
    BeforeAll {
        $text = Get-Content -LiteralPath $Path -Raw
        #The docsUpdate job's permissions block: from its permissions: line to the first line indented less
        $block = [regex]::Match($text, '(?ms)^  docsUpdate:.*?^    permissions:\r?\n(?<scopes>(?:      .*\r?\n)+)').Groups['scopes'].Value
    }

    It 'Should list the docsUpdate job''s permissions' {
        $block | Should -Not -BeNullOrEmpty
    }

    It 'Should give the job contents: read, for checkout and gh release list on a private repository' {
        $block | Should -Match '(?m)^      contents: read\b'
    }
}
