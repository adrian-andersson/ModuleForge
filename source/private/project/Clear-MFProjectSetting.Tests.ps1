BeforeAll{
    #Load This File
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command 'Clear-MFProjectSetting').Source | Should -BeNullOrEmpty
    }
}

Describe 'Clear-MFProjectSetting' {
    BeforeEach{
        $config = [PSCustomObject]@{ moduleName = 'Thing'; iconUri = 'https://example.com/icon.png'; tags = @('one'); DefaultCommandPrefix = 'Old'; pesterAdditionalRunners = @('Windows') }
    }

    It 'Should empty only the settings named, under the names the config has' {
        Clear-MFProjectSetting -Config $config -Setting IconUri, ModuleTags, DefaultCommandPrefix
        $config.iconUri | Should -BeNullOrEmpty
        $config.tags | Should -BeNullOrEmpty
        $config.DefaultCommandPrefix | Should -BeNullOrEmpty
        $config.moduleName | Should -Be 'Thing'
        @($config.PSObject.Properties.Name | Sort-Object) | Should -BeExactly @('DefaultCommandPrefix', 'iconUri', 'moduleName', 'pesterAdditionalRunners', 'tags')
    }

    It 'Should leave a list setting an empty list, including one the config never had' {
        Clear-MFProjectSetting -Config $config -Setting PesterAdditionalRunners, ProjectRulesMustPass
        foreach($name in 'pesterAdditionalRunners', 'projectRulesMustPass')
        {
            , $config.$name | Should -BeOfType [Collections.IList]
            $config.$name.Count | Should -Be 0
        }
    }

    It 'Should change nothing when no setting is named' {
        Clear-MFProjectSetting -Config $config -Setting @()
        $config.iconUri | Should -Be 'https://example.com/icon.png'
    }
}