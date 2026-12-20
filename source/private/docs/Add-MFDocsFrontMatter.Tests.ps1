[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Add-MFDocsFrontMatter'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    #The commands it calls, which the tests mock
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'ConvertTo-MFNavTitle.ps1'
        'Add-MFDocsSectionFrontMatter.ps1'
    )
    $dependencies.ForEach{ . $_ }
    Mock Add-MFDocsSectionFrontMatter { }

    #docs/functions, which is left alone; guides, with a sub-section that has a folder too deep to stamp;
    #empty, with a folder but no markdown; and notes, with a sub-folder that holds no markdown directly
    $docs = Join-Path $TestDrive 'docs'
    foreach($page in 'functions/Get-Thing.md', 'guides/install.md', 'guides/setup/first.md', 'guides/setup/deeper/more.md', 'notes/archive/old/page.md')
    {
        $null = New-Item -ItemType File -Path (Join-Path $docs $page) -Force
    }
    $null = New-Item -ItemType Directory -Path (Join-Path $docs 'empty/images') -Force
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Add-MFDocsFrontMatter' {
    BeforeAll{
        Add-MFDocsFrontMatter -DocsPath $docs -FunctionsFolder 'functions' -WarningVariable warnings -WarningAction SilentlyContinue
    }

    It 'Stamps each section that holds markdown, linking its sub-sections' {
        Should -Invoke Add-MFDocsSectionFrontMatter -Times 1 -Exactly -Scope Describe -ParameterFilter { $Title -eq 'Guides' -and !$PesterBoundParameters.Parent -and @($PesterBoundParameters.SubDirs).Name -contains 'setup' }
        Should -Invoke Add-MFDocsSectionFrontMatter -Times 1 -Exactly -Scope Describe -ParameterFilter { $Title -eq 'Notes' -and !$PesterBoundParameters.Parent -and @($PesterBoundParameters.SubDirs).Count -eq 0 }
    }

    It 'Stamps each sub-section under its section' {
        Should -Invoke Add-MFDocsSectionFrontMatter -Times 1 -Exactly -Scope Describe -ParameterFilter { $Title -eq 'Setup' -and $PesterBoundParameters.Parent -eq 'Guides' }
    }

    It 'Leaves out the functions folder, and folders with no markdown' {
        Should -Invoke Add-MFDocsSectionFrontMatter -Times 3 -Exactly -Scope Describe
    }

    It 'Warns about a folder deeper than Just The Docs shows' {
        "$warnings" | Should -BeLike "*'setup' has sub-folders beyond depth 2*"
    }
}
