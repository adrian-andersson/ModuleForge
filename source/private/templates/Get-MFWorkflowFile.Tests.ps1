BeforeAll{
    #Load This File
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command 'Get-MFWorkflowFile').Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFWorkflowFile' {
    It 'Should list both platforms'' workflows, and nothing else there' {
        foreach($path in '.github/workflows/a.yml','.github/workflows/b.yml.example','.github/workflows/notes.md','.github/other.yml','.azuredevops/pipelines/c.yaml')
        {
            $null = New-Item -ItemType File -Path (Join-Path $TestDrive "both/$path") -Force
        }
        $result = @(Get-MFWorkflowFile -ModulePath (Join-Path $TestDrive 'both'))
        $result.Path | Should -Be @('.github/workflows/a.yml', '.azuredevops/pipelines/c.yaml')
        $result[0].FullName | Should -Exist
    }

    It 'Should give nothing, with no error, for a project with no workflows' {
        Get-MFWorkflowFile -ModulePath $TestDrive -ErrorAction Stop | Should -BeNullOrEmpty
    }
}
