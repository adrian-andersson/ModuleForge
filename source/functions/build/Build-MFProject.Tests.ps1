#pester:no-parallel group=PSResourceGet
#This file uses PSResourceGet's list of repositories, one file that every process shares and nothing locks
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{

    $WarningPreference = 'SilentlyContinue'
    #Reference Current Path
    $currentPath = $(get-location).path
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $sourcePath = join-path -path $projectRoot -childPath 'source'
    # Captured before $sourcePath is reassigned to the temp build folder below
    $mockPsScriptRoot = $sourcePath

    #Dependencies by filename anywhere under source/, loaded in this order. Throws if a name is missing or found more than once
    $dependencies = & (join-path -path $sourcePath -childPath 'resource' -AdditionalChildPath 'scripts','Get-MFTestDependency.ps1') -SourcePath $sourcePath -Name @(
        'Read-MFProjectConfig.ps1'
        'Save-MFProjectConfig.ps1'
        'ConvertTo-MFStartVersion.ps1'
        'ConvertTo-MFSafeUri.ps1'
        'Test-MFModuleName.ps1'
        'Get-MFCIProvenance.ps1'
        'ConvertTo-MFCommentText.ps1'
        'Format-MFManifestBlock.ps1'
        'Initialize-MFBuildFolder.ps1'
        'Publish-MFStagedBuild.ps1'
        'Get-MFBuildProvenance.ps1'
        'Write-MFBuildModuleContent.ps1'
        'Get-MFTypeHelper.ps1'
        'Get-MFTypeExportContent.ps1'
        'Copy-MFBuildContent.ps1'
        'Write-MFManifestProvenance.ps1'
        'Get-MFFolderItems.ps1'
        'Get-MFTypeFileOrder.ps1'
        'Get-MFDependencyTree.ps1'
        'printTree.ps1'
        'Get-MFFolderItemDetails.ps1'
        'Get-MFMissingBuildFunction.ps1'
        'Get-MFLicenseUri.ps1'
        'Get-MFDefaultBranch.ps1'
        'New-MFProject.ps1'
        'Register-MFLocalPsResourceRepository.ps1'
        'Remove-MFLocalPsResourceRepository.ps1'
        'Add-MFRepositoryXmlData.ps1'
        'Compress-MFPackageFolder.ps1'
        'Add-MFProjectScripts.ps1'
        'Add-MFFilesAndFolders.ps1'
        'Limit-MFReleaseNote.ps1'
        'ConvertTo-MFTemplateProjectPath.ps1'
        'Get-MFTemplateCatalog.ps1'
        'Get-MFWorkflowFile.ps1'
        'Get-MFWorkflowScript.ps1'
    )
    $dependencies.ForEach{ . $_ }
    
    #Load This File
    $fileName = ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $functionName = 'Build-MFProject'
    . $fileName
    
    #Create a temp folder so we don't clobber anything
    $testPath = join-path -path ([System.IO.Path]::GetTempPath()) -childPath "mfTest_buildTest_$(New-Guid)"
    $sourcePath = join-path $testPath -ChildPath 'source'
    $functionsPath = join-path $sourcePath -ChildPath functions
    $privatePath = join-path $sourcePath -ChildPath private
    $classPath = join-path $sourcePath -ChildPath classes
    $enumPath = join-path $sourcePath -ChildPath enums
    $classPath = join-path $sourcePath -ChildPath classes
    $resourcePath = join-path $sourcePath -ChildPath resource
    $validatorPath = join-path $sourcePath -childPath validationClasses
    $testFunctionPath = join-path $privatePath -ChildPath 'test.ps1'
    $privateFunctionPath = join-path $functionsPath -ChildPath 'private.ps1'
    $classDefinitionPath = join-path $classPath -ChildPath 'class.ps1'
    $enumDefinitionPath = join-path $enumPath -ChildPath 'enum.ps1'
    $resourceFilePath = join-path $resourcePath -ChildPath 'example.txt'
    $validatorFilePath = join-path $validatorPath -ChildPath 'validator.ps1'


    #Create a temp folder for the repo
    $repoTestPath = join-path -path $testPath -childPath 'repoTest'
    $repoName = 'PesterTesting'


}

Describe 'Check Clean Environment' {
    BeforeAll {
        write-warning "PSCommandPath: $psCommandPath; scriptToLoad: $(($PSCommandPath -replace '\.tests\.ps1$','.ps1'))"
    }
    It 'Should have loaded the script directly, not from the module' {
        ($PSCommandPath -replace '\.tests\.ps1$','.ps1')|should -be $fileName
        (get-command $functionName).source |should -BeNullOrEmpty
    }
}

Describe 'Build-MFProject' {
    It 'should throw an error if module path does not exist' {
        $params = @{
            version = [semver]::new('1.0.0')
            ModulePath = 'NonExistentPath'
        }
        { Build-MFProject @params } | Should -Throw "Unable to read from NonExistentPath"
    }
}


describe 'Build-MFProject' {
    beforeAll {
        write-verbose 'build test module files'
        #Lands in source/private, so its alias must not be exported
        $testFunction = @(
            'function get-text {'
            '    [Alias("gtNotExported")]'
            '    param ('
            '        [string]$returnString = "Hello"'
            '    )'
            '    process {'
            '        return $returnString'
            '    }'
            '}'
        )

        #Lands in source/functions, so it and its aliases are public
        $privateFunction = @(
            'function get-textPrivate {'
            '    [CmdletBinding()]'
            '    [Alias("gtp","Get-TextAlias")]'
            '    param ('
            '        [string]$returnString = "Hello"'
            '    )'
            '    process {'
            '        return $returnString'
            '    }'
            '}'
            #Script-level aliases, the pattern the docs tutorial uses. Literal names are exported
            'Set-Alias -Name gtpSet -Value get-textPrivate'
            'New-Alias gtpNew get-textPrivate'
            #A runtime name can not go in the manifest, so it is warned about and left out
            '$dynamicAlias = "gtpDynamic"'
            'Set-Alias -Name $dynamicAlias -Value get-textPrivate'
        )

        $classDefinition = @(
            'class MyClass {'
            '    [string]$Property = "Value"'
            '    MyClass() {}'
            '    [string] GetProperty() {'
            '        return $this.Property'
            '    }'
            '}'
        )

        $enumDefinition = @(
            'enum MyEnum {'
            '    Value1'
            '    Value2'
            '}'
        )

        $textFile = @(
            'Some Text'
            'In a file'
        )

        $validatorFile = @(
            'class CustomValidator : System.Management.Automation.ValidateArgumentsAttribute {'
            '    [void] Validate([object]$arguments,[System.Management.Automation.EngineIntrinsics]$engineIntrinsics) {'
            '        $input = $arguments -as [string]'
            '        if ($input -notin @("my","list")) {'
            '            throw [System.Management.Automation.ValidationMetadataException] "Invalid input"'
            '        }'
            '    }'
            '}'
        )


        write-verbose "Create module directory at: $testPath"
        new-item -itemType Directory -Path $testPath
        write-verbose "Set location to: $testPath"
        Set-Location $testPath
        

        $mfProjSplat = @{
            ModuleName = 'TestModule'
            description = 'Test description'
            moduleAuthors = @('Author1', 'Author2')
            companyName = 'TestCompany'
            minimumPsVersion = '7.4'
            projectUri = 'https://example.com'
            iconUri = 'https://example.com/logo.png'
            licenseUri = 'https://example.com/license.md'
            DefaultCommandPrefix = 'te'
            moduleTags = @('pester','testing')
            ExternalModuleDependencies = @('Microsoft.PowerShell.PSResourceGet')
            PrivateData = @{ TestKey = 'TestValue' }
            #The layout from before 1.5, as these tests write to source/functions. Public is tested on its own below
            PreferredPublicFolder = 'Functions'
        }
        write-verbose 'Creating ModuleForge Test Project'
        new-mfProject @mfProjSplat
        write-verbose "Outputting Test files. Example: $testFunctionPat"
        $testFunction -join "`n"|Out-File $testFunctionPath -force
        $privateFunction -join "`n"|Out-file $privateFunctionPath -Force
        $classDefinition -join "`n" | Out-File $classDefinitionPath -Force
        $enumDefinition -join "`n" | out-file $enumDefinitionPath -Force
        $textFile -join "`n" | out-file $resourceFilePath -Force
        $validatorFile -join "`n" | out-file $validatorFilePath -Force
        write-verbose 'Building project'
        Build-MFProject -version '1.0.0-PREv001'
    }

    It 'Should have created a build folder' {
        (test-path 'build') |Should -be $true
    }

    It 'Should have created a psd1 file' {
        (get-childItem -path 'build' -recurse -filter '*.psd1').count |Should -be 1
    }

    It 'Should have created a psm1 file' {
        (get-childItem -path 'build' -recurse -filter '*.psm1').count |Should -be 1
    }

    It 'Should have created a txt file' {
        (get-childItem -path 'build' -recurse -filter '*.txt').count |Should -be 1
    }

    It 'Should have put the validators in a file the module loads, each with the build''s header' {
        $built = Get-ChildItem -Path 'build' -Recurse -File | Where-Object { $_.Extension -in '.ps1', '.psm1' }
        $built.Name | Sort-Object | Should -Be 'TestModule.Main.ps1', 'TestModule.psm1', 'TestModule.Types.ps1'
        foreach($file in $built){ Get-Content -LiteralPath $file.FullName -TotalCount 2 | Should -Be '<#', 'Module built with ModuleForge' }
        (Import-PowerShellDataFile -Path (Get-ChildItem -Path 'build' -Recurse -Filter '*.psd1').FullName).ScriptsToProcess | Should -BeNullOrEmpty
    }

    It 'Should have written the module tags to the manifest' {
        $psd = (get-childItem -path 'build' -recurse -filter '*.psd1').fullname
        (Import-PowerShellDataFile -Path $psd).PrivateData.PSData.Tags | Should -Contain 'pester'
    }

    It 'Should have written the custom private data to the manifest' {
        $psd = (get-childItem -path 'build' -recurse -filter '*.psd1').fullname
        (Import-PowerShellDataFile -Path $psd).PrivateData.TestKey | Should -Be 'TestValue'
    }

    It 'Should keep the custom private data and the auto-generated PSData metadata side by side' {
        #Guards against a regression where merging custom PrivateData clobbers PSData (or vice versa)
        $psd = (get-childItem -path 'build' -recurse -filter '*.psd1').fullname
        $privateData = (Import-PowerShellDataFile -Path $psd).PrivateData
        #Custom user data survives
        $privateData.TestKey | Should -Be 'TestValue'
        #The PSData block New-ModuleManifest generates from Tags/ProjectUri/LicenseUri/IconUri is intact
        $privateData.PSData | Should -Not -BeNullOrEmpty
        $privateData.PSData.Tags | Should -Contain 'pester'
        $privateData.PSData.Tags | Should -Contain 'testing'
        #New-ModuleManifest normalises a bare host URI by appending a trailing slash
        $privateData.PSData.ProjectUri | Should -BeLike 'https://example.com*'
        $privateData.PSData.LicenseUri | Should -Be 'https://example.com/license.md'
        $privateData.PSData.IconUri | Should -Be 'https://example.com/logo.png'
    }

    It 'Should record ModuleForge build provenance in the manifest PrivateData' {
        #Flat scalar keys let a consumer verify which ModuleForge build produced the module, by comparing
        #these SHA256 hashes against the checksums published on the ModuleForge release. They are flat rather
        #than a nested hashtable because New-ModuleManifest stringifies nested hashtables in custom PrivateData
        $psd = (get-childItem -path 'build' -recurse -filter '*.psd1').fullname
        $privateData = (Import-PowerShellDataFile -Path $psd).PrivateData
        $privateData.ModuleForge.Version | Should -Not -BeNullOrEmpty
        #Hashes are lower-case SHA256 hex, or 'unknown' when the ModuleForge files cannot be located
        $privateData.ModuleForge.Psd1SHA256 | Should -Match '^([a-f0-9]{64}|unknown)$'
        $privateData.ModuleForge.Psm1SHA256 | Should -Match '^([a-f0-9]{64}|unknown)$'
        $privateData.ModuleForge.BuildDate | Should -Not -BeNullOrEmpty
    }

    It 'Should export the aliases of public functions by name' {
        $psd = (get-childItem -path 'build' -recurse -filter '*.psd1').fullname
        $manifest = Import-PowerShellDataFile -Path $psd
        $manifest.AliasesToExport | Sort-Object | Should -Be @('Get-TextAlias','gtp','gtpNew','gtpSet')
    }

    It 'Should leave out a script-level alias whose name is only known at runtime' {
        $psd = (get-childItem -path 'build' -recurse -filter '*.psd1').fullname
        $aliases = (Import-PowerShellDataFile -Path $psd).AliasesToExport
        $aliases | Should -Not -Contain 'gtpDynamic'
        $aliases | Should -Not -Contain '$dynamicAlias'
        $aliases | Should -Not -Contain ''
    }

    It 'Should make script-level aliases available when the built module is imported' {
        $psd = (get-childItem -path 'build' -recurse -filter '*.psd1').fullname
        $imported = Import-Module $psd -PassThru -Force
        try{
            $module = $imported | Where-Object { $_.Name -eq 'TestModule' }
            $module.ExportedAliases.Keys | Should -Contain 'gtpSet'
            $module.ExportedAliases.Keys | Should -Contain 'gtpNew'
            #Definition, not ResolvedCommandName: the test project's DefaultCommandPrefix renames the function outside the module
            $module.ExportedAliases['gtpSet'].Definition | Should -Be 'get-textPrivate'
        }finally{
            $imported | Remove-Module -Force
        }
    }

    It 'Should not export aliases of private functions' {
        $psd = (get-childItem -path 'build' -recurse -filter '*.psd1').fullname
        (Import-PowerShellDataFile -Path $psd).AliasesToExport | Should -Not -Contain 'gtNotExported'
    }

    It 'Should export no variables, rather than everything' {
        $psd = (get-childItem -path 'build' -recurse -filter '*.psd1').fullname
        #New-ModuleManifest writes an empty list as a commented line, so the key is absent, which exports nothing
        (Import-PowerShellDataFile -Path $psd).VariablesToExport | Should -BeNullOrEmpty
        Get-Content -Path $psd | Should -Not -Match "^\s*VariablesToExport\s*=\s*'\*'"
    }

    It 'Should not use a wildcard for aliases' {
        $psd = (get-childItem -path 'build' -recurse -filter '*.psd1').fullname
        Get-Content -Path $psd | Should -Not -Match "^\s*AliasesToExport\s*=\s*'\*'"
    }

    It 'Should include the ModuleForge version and hashes in the psm1 header' {
        $psm1 = (get-childItem -path 'build' -recurse -filter '*.psm1').fullname
        $header = Get-Content -Path $psm1 -Raw
        $header | Should -BeLike '*Module built with ModuleForge*'
        $header | Should -BeLike '*ModuleForge psd1 SHA256:*'
        $header | Should -BeLike '*ModuleForge psm1 SHA256:*'
    }



}


describe 'Register-PSRepository'{
    BeforeAll {
        Set-Location $testPath
        new-item -ItemType Directory -Path $repoTestPath -Force
        register-mfLocalPsResourceRepository -repositoryName $repoName -path $repoTestPath
    }

    it 'Should have registered a local repository' {
        (get-psResourceRepository).Name |Should -Contain $repoName
    }
}


describe 'Publish-PSResource'{
    BeforeAll {
        Set-Location $testPath
        $psdReference = $(get-childItem -path 'build' -recurse -filter '*.psd1').fullname
        
    }

    it 'Should have a PSD1 reference' {
        $psdReference| Should -beLike '*TestModule.psd1'
    }

    it 'Should publish to the local repository' {
        publish-psResource -repository $repoName -Path $psdReference
        (get-childItem -path $repoTestPath -recurse -filter '*.nupkg').count |Should -be 1
    }
}



describe 'Add-MFRepositoryXmlData'{
    BeforeAll {
        Set-Location $testPath
        $nuPkgRef = $(get-childItem -path $repoTestPath -recurse -filter '*.nupkg').fullname
    }

    it 'Should have a nuPkg reference' {
        $nuPkgRef | Should -not -BeNullOrEmpty
    }

    it 'Should update the XML' {
        $null = add-mfRepositoryXmlData -repositoryUri 'https://example.com' -branch 'main' -commit 'a1b2c3d' -NugetPackagePath $nuPkgRef -force
        #The package is a zip: read its nuspec back to see the repository element went in
        $zip = [System.IO.Compression.ZipFile]::OpenRead($nuPkgRef)
        try{
            $reader = [System.IO.StreamReader]::new(($zip.Entries | Where-Object Name -like '*.nuspec').Open())
            try{ $nuspec = [xml]$reader.ReadToEnd() }finally{ $reader.Dispose() }
        }finally{ $zip.Dispose() }
        $nuspec.package.metadata.repository.url | Should -BeLike 'https://example.com*'
        $nuspec.package.metadata.repository.branch | Should -Be 'main'
        $nuspec.package.metadata.repository.commit | Should -Be 'a1b2c3d'
    }
}

describe 'Remove-MFLocalPsResourceRepository'  {

    it 'Should unregister the repository Correctly' {
        remove-mfLocalPsResourceRepository -repositoryName $repoName -path $repoTestPath
        (get-psResourceRepository).Name |Should -Not -Contain $repoName
    }

}


describe 'Build-MFProject writes RequiredModules to the manifest' {
    beforeAll {
        Set-Location $testPath
        #Edit the config directly to add a RequiredModule (avoids an Update-MFProject dependency here).
        #It must include the existing ExternalModuleDependencies entry to satisfy the manifest subset rule.
        #This build is not published, so the dependency does not need to resolve from the local repo.
        $cfgPath = join-path $testPath 'moduleForgeConfig.xml'
        $cfg = Import-Clixml $cfgPath
        $cfg.RequiredModules = @('Microsoft.PowerShell.PSResourceGet')
        $cfg | Export-Clixml $cfgPath
        Build-MFProject -version '1.0.0-PREv009'
    }
    it 'Should write the RequiredModules into the module manifest' {
        $psd = (get-childItem -path 'build' -recurse -filter '*.psd1').fullname
        (Import-PowerShellDataFile -Path $psd).RequiredModules | Should -Contain 'Microsoft.PowerShell.PSResourceGet'
    }
}


describe 'Build-MFProject' {
    beforeAll {
        Set-Location $testPath
        Build-MFProject -version '1.0.0-PREv002' -noExternalFiles
    }
    it 'Should rebuild the project as a single file ' {
        Get-ChildItem -Path 'build' -Recurse -Filter '*.ps1' | Should -BeNullOrEmpty
    }
}

describe 'Build-MFProject with stageBuilds, and with -OutputFolder' {
    beforeAll {
        Set-Location $testPath
        $cfgPath = join-path $testPath 'moduleForgeConfig.xml'
        $cfg = Import-Clixml $cfgPath
        $cfg | Add-Member -NotePropertyName 'stageBuilds' -NotePropertyValue $true -Force
        $cfg | Export-Clixml $cfgPath
        $builtVersion = { (Import-PowerShellDataFile -LiteralPath (join-path $testPath 'build' 'TestModule' 'TestModule.psd1')).PrivateData.PSData.Prerelease }
    }
    afterAll {
        $cfg.stageBuilds = $false
        $cfg | Export-Clixml $cfgPath
    }

    it 'Should replace the last build, and leave no staging folder' {
        Build-MFProject -version '1.0.0-PREv020'
        & $builtVersion | Should -Be 'PREv020'
        Test-Path -LiteralPath (join-path $testPath 'build' '.staging') | Should -BeFalse
    }

    it 'Should leave the last build in place when a build fails' {
        Mock Get-MFMissingBuildFunction { [PSCustomObject]@{ Function = 'Get-Gone'; File = 'Get-Gone.ps1'; Problem = 'not there' } }
        { Build-MFProject -version '1.0.0-PREv021' } | Should -Throw '*missing functions from the source*'
        & $builtVersion | Should -Be 'PREv020'
        Test-Path -LiteralPath (join-path $testPath 'build' '.staging') | Should -BeFalse
    }

    it 'Should build in -OutputFolder, leaving the project''s build folder alone' {
        $output = join-path $TestDrive 'buildOutput'
        Build-MFProject -version '1.0.0-PREv022' -OutputFolder $output
        (Import-PowerShellDataFile -LiteralPath (join-path $output 'TestModule' 'TestModule.psd1')).PrivateData.PSData.Prerelease | Should -Be 'PREv022'
        & $builtVersion | Should -Be 'PREv020'
    }
}

describe 'Build-MFProject with ExportClasses and ExportEnums' {
    beforeAll {
        Set-Location $testPath
        Build-MFProject -version '1.0.0-PREv003' -ExportClasses -ExportEnums
    }
    it 'Should have created an external Classes file' {
        (get-childItem -path 'build' -recurse -filter '*.Classes.ps1').count | Should -Be 1
    }
    it 'Should have created an external Enums file' {
        (get-childItem -path 'build' -recurse -filter '*.Enums.ps1').count | Should -Be 1
    }
}

describe 'Build-MFProject with ReleaseNotes' {
    beforeAll {
        Set-Location $testPath
        Build-MFProject -version '1.0.0-PREv004' -ReleaseNotes 'Test release notes' -IncludeReleaseNotesInDescription
    }
    it 'Should have release notes in the manifest' {
        $manifest = Import-PowerShellDataFile (get-childItem -path 'build' -recurse -filter '*.psd1').fullname
        $manifest.PrivateData.PSData.ReleaseNotes | Should -Be 'Test release notes'
    }
    it 'Should have release notes appended to the description' {
        $manifest = Import-PowerShellDataFile (get-childItem -path 'build' -recurse -filter '*.psd1').fullname
        $manifest.Description | Should -BeLike '*Test release notes*'
    }
}

describe 'Build-MFProject with release notes escaped for Markdown' {
    beforeAll {
        Set-Location $testPath
        #As ConvertTo-MFChangeLogMarkdown writes a subject: < and > as entities, and a zero-width space after @
        #and another in a comment's opening inside a code span
        $escapedNotes = "- returns List&lt;string&gt;, thanks @$([char]0x200B)someone, for ``<$([char]0x200B)!-- a marker -->``"
        Build-MFProject -version '1.0.0-PREv005' -ReleaseNotes $escapedNotes
    }
    it 'Should put them in the manifest as they were typed, as it''s read as plain text' {
        $manifest = Import-PowerShellDataFile (get-childItem -path 'build' -recurse -filter '*.psd1').fullname
        $manifest.PrivateData.PSData.ReleaseNotes | Should -Be '- returns List<string>, thanks @someone, for `<!-- a marker -->`'
    }
}

describe 'Build-MFProject with release notes too long for PSGallery' {
    beforeAll {
        Set-Location $testPath
        #A whole series' notes, over the 10,600 characters PSGallery takes
        $longNotes = (@('# Complete Series Change Log', '') + @(1..400 | ForEach-Object { "- feat number $_ does a thing worth reading about" })) -join "`n"
        Build-MFProject -version '1.0.0' -ReleaseNotes $longNotes -IncludeReleaseNotesInDescription
    }
    it 'Should shorten the manifest''s notes, saying where the full notes are' {
        $manifest = Import-PowerShellDataFile (get-childItem -path 'build' -recurse -filter '*.psd1').fullname
        $manifest.PrivateData.PSData.ReleaseNotes.Length | Should -BeLessOrEqual 2000
        $manifest.PrivateData.PSData.ReleaseNotes | Should -BeLike '# Complete Series Change Log*_Shortened to fit the module manifest. The full release notes*'
    }
    it 'Should put the shortened notes in the description' {
        $manifest = Import-PowerShellDataFile (get-childItem -path 'build' -recurse -filter '*.psd1').fullname
        $manifest.Description | Should -BeLike '*_Shortened to fit the module manifest.*'
        $manifest.Description.Length | Should -BeLessThan 2500
    }
}

describe 'Build-MFProject with NoBuildProvenance' {
    beforeAll {
        Set-Location $testPath
        Build-MFProject -version '1.0.0-PREv005' -NoBuildProvenance
    }
    it 'Should not write ModuleForge build provenance to the manifest' {
        $privateData = (Import-PowerShellDataFile (get-childItem -path 'build' -recurse -filter '*.psd1').fullname).PrivateData
        $privateData.ModuleForge | Should -BeNullOrEmpty
        @($privateData.Keys | Where-Object { $_ -like 'ModuleForge*' }) | Should -BeNullOrEmpty
    }
    it 'Should keep any custom PrivateData even with provenance suppressed' {
        #The switch only drops ModuleForge provenance, not the author's own PrivateData
        $privateData = (Import-PowerShellDataFile (get-childItem -path 'build' -recurse -filter '*.psd1').fullname).PrivateData
        $privateData.TestKey | Should -Be 'TestValue'
    }
    it 'Should not stamp the ModuleForge provenance header in the psm1' {
        $psm1 = Get-Content -Path (get-childItem -path 'build' -recurse -filter '*.psm1').fullname -Raw
        $psm1 | Should -Not -BeLike '*built with ModuleForge*'
        $psm1 | Should -Not -BeLike '*ModuleForge psm1 SHA256:*'
    }
}

describe 'Build-MFProject records the CI source and run' {
    beforeAll {
        #These tests set the CI variables themselves, so they run the same locally and inside GitHub Actions
        $ciVariables = 'GITHUB_ACTIONS','GITHUB_SERVER_URL','GITHUB_REPOSITORY','GITHUB_SHA','GITHUB_REF_NAME','GITHUB_RUN_ID','GITHUB_RUN_ATTEMPT','GITHUB_EVENT_PATH','TF_BUILD'
        $savedCiVariables = @{}
        foreach($name in $ciVariables){ $savedCiVariables[$name] = [Environment]::GetEnvironmentVariable($name) }
        $getManifestData = { (Import-PowerShellDataFile (get-childItem -path 'build' -recurse -filter '*.psd1').fullname).PrivateData }
        $getPsm1 = { Get-Content -Path (get-childItem -path 'build' -recurse -filter '*.psm1').fullname -Raw }
        #GitHub event data saying whether the repository is public, which decides how much the default records
        $publicEvent = join-path $TestDrive 'publicEvent.json'
        '{"repository":{"private":false,"visibility":"public"}}' | Set-Content -Path $publicEvent
        $privateEvent = join-path $TestDrive 'privateEvent.json'
        '{"repository":{"private":true,"visibility":"private"}}' | Set-Content -Path $privateEvent
        $setSourceProvenance = { param($value) $configPath = join-path $testPath 'moduleForgeConfig.xml'; $config = Import-Clixml $configPath; $config | Add-Member -NotePropertyName 'sourceProvenance' -NotePropertyValue $value -Force; $config | Export-Clixml $configPath }
        Set-Location $testPath
    }
    afterEach {
        foreach($name in $ciVariables){ [Environment]::SetEnvironmentVariable($name, $savedCiVariables[$name]) }
    }
    it 'Should record the commit and run when built in a public GitHub repository' {
        $env:TF_BUILD = $null
        $env:GITHUB_EVENT_PATH = $publicEvent
        $env:GITHUB_ACTIONS = 'true'
        $env:GITHUB_SERVER_URL = 'https://github.com'
        $env:GITHUB_REPOSITORY = 'contoso/TestModule'
        $env:GITHUB_SHA = 'a44b41efcf2c1eac6a1f66d9c0633f8660da8eaf'
        $env:GITHUB_REF_NAME = 'main'
        $env:GITHUB_RUN_ID = '123456789'
        $env:GITHUB_RUN_ATTEMPT = '2'
        Build-MFProject -version '1.0.0-PREv006'
        $privateData = & $getManifestData
        $privateData.ModuleForge.Source.Platform | Should -Be 'GitHub Actions'
        $privateData.ModuleForge.Source.Repository | Should -Be 'https://github.com/contoso/TestModule'
        $privateData.ModuleForge.Source.Commit | Should -Be 'a44b41efcf2c1eac6a1f66d9c0633f8660da8eaf'
        $privateData.ModuleForge.Source.Branch | Should -Be 'main'
        $privateData.ModuleForge.Source.RunId | Should -Be '123456789'
        $privateData.ModuleForge.Source.RunAttempt | Should -Be '2'
        $privateData.ModuleForge.Source.RunUrl | Should -Be 'https://github.com/contoso/TestModule/actions/runs/123456789'
        $psm1 = & $getPsm1
        $psm1 | Should -BeLike '*Source Commit: a44b41efcf2c1eac6a1f66d9c0633f8660da8eaf*'
        $psm1 | Should -BeLike '*Source RunUrl: https://github.com/contoso/TestModule/actions/runs/123456789*'
    }
    it 'Should keep the ModuleForge provenance beside the CI source' {
        $env:TF_BUILD = $null
        $env:GITHUB_ACTIONS = 'true'
        $env:GITHUB_SHA = 'a44b41efcf2c1eac6a1f66d9c0633f8660da8eaf'
        Build-MFProject -version '1.0.0-PREv007'
        $privateData = & $getManifestData
        $privateData.ModuleForge.Version | Should -Not -BeNullOrEmpty
        $privateData.ModuleForge.BuildDate | Should -Not -BeNullOrEmpty
        $privateData.ModuleForge.Source.Commit | Should -Be 'a44b41efcf2c1eac6a1f66d9c0633f8660da8eaf'
    }
    it 'Should write the provenance as one ModuleForge section, with the CI values in a Source group' {
        $env:TF_BUILD = $null
        $env:GITHUB_ACTIONS = 'true'
        $env:GITHUB_SHA = 'a44b41efcf2c1eac6a1f66d9c0633f8660da8eaf'
        $env:GITHUB_REF_NAME = 'main'
        Build-MFProject -version '1.0.0-PREv010'
        $privateData = & $getManifestData
        @($privateData.Keys | Where-Object { $_ -like 'ModuleForge*' }) | Should -Be @('ModuleForge')
        $privateData.ModuleForge | Should -BeOfType [hashtable]
        $privateData.ModuleForge.Source | Should -BeOfType [hashtable]
        $manifestText = Get-Content -Path (get-childItem -path 'build' -recurse -filter '*.psd1').fullname -Raw
        $manifestText | Should -Not -BeLike '*ModuleForgeProvenancePlaceholder*'
        $manifestText | Should -Not -BeLike '*System.Collections*'
        #In a fixed order, so the section reads the same in every build
        $manifestText.IndexOf("Version = '") | Should -BeLessThan $manifestText.IndexOf("BuildDate = '")
        $manifestText.IndexOf("BuildDate = '") | Should -BeLessThan $manifestText.IndexOf('Source = @{')
    }
    it 'Should keep the custom PrivateData beside the ModuleForge section' {
        $env:GITHUB_ACTIONS = $null
        $env:TF_BUILD = $null
        Build-MFProject -version '1.0.0-PREv011'
        $privateData = & $getManifestData
        $privateData.TestKey | Should -Be 'TestValue'
        $privateData.ModuleForge.Version | Should -Not -BeNullOrEmpty
        $privateData.PSData | Should -Not -BeNullOrEmpty
    }
    it 'Should not name a private GitHub repository in the module' {
        $env:TF_BUILD = $null
        $env:GITHUB_ACTIONS = 'true'
        $env:GITHUB_EVENT_PATH = $privateEvent
        $env:GITHUB_SERVER_URL = 'https://github.com'
        $env:GITHUB_REPOSITORY = 'contoso/SecretProject'
        $env:GITHUB_SHA = 'a44b41efcf2c1eac6a1f66d9c0633f8660da8eaf'
        $env:GITHUB_REF_NAME = 'feature/customer-x'
        $env:GITHUB_RUN_ID = '123456789'
        Build-MFProject -version '1.0.0-PREv012'
        $source = (& $getManifestData).ModuleForge.Source
        $source.Commit | Should -Be 'a44b41efcf2c1eac6a1f66d9c0633f8660da8eaf'
        $source.RunId | Should -Be '123456789'
        $source.Repository | Should -BeNullOrEmpty
        $source.RunUrl | Should -BeNullOrEmpty
        $source.Branch | Should -BeNullOrEmpty
        $everything = (& $getPsm1) + (Get-Content -Path (get-childItem -path 'build' -recurse -filter '*.psd1').fullname -Raw)
        $everything | Should -Not -BeLike '*SecretProject*'
        $everything | Should -Not -BeLike '*customer-x*'
    }
    it 'Should name a private repository when the project sets sourceProvenance to Full' {
        & $setSourceProvenance 'Full'
        try{
            $env:TF_BUILD = $null
            $env:GITHUB_ACTIONS = 'true'
            $env:GITHUB_EVENT_PATH = $privateEvent
            $env:GITHUB_SERVER_URL = 'https://github.com'
            $env:GITHUB_REPOSITORY = 'contoso/SecretProject'
            $env:GITHUB_SHA = 'a44b41efcf2c1eac6a1f66d9c0633f8660da8eaf'
            Build-MFProject -version '1.0.0-PREv013'
            (& $getManifestData).ModuleForge.Source.Repository | Should -Be 'https://github.com/contoso/SecretProject'
        }finally{
            & $setSourceProvenance 'Auto'
        }
    }
    it 'Should keep a branch name written to break out of the header or the manifest as data in both' {
        & $setSourceProvenance 'Full'
        try{
            #Git allows both: a name that ends the header's comment, and one with a typographic quote, which PowerShell
            #reads as ending a string. Built from pieces, so this file holds neither outside a string
            $close = '#' + '>'
            $quote = [string][char]0x2019
            $branch = "a$close;Invoke-MFInjectedBranch;<" + "#$quote; Injected = $($quote)yes"
            $env:TF_BUILD = $null
            $env:GITHUB_ACTIONS = 'true'
            $env:GITHUB_EVENT_PATH = $privateEvent
            $env:GITHUB_SERVER_URL = 'https://github.com'
            $env:GITHUB_REPOSITORY = 'contoso/TestModule'
            $env:GITHUB_SHA = 'a44b41efcf2c1eac6a1f66d9c0633f8660da8eaf'
            $env:GITHUB_REF_NAME = $branch
            Build-MFProject -version '1.0.0-PREv041'

            #The manifest still reads as data, with the name as it was and no key of the branch's making
            $source = (& $getManifestData).ModuleForge.Source
            $source.Branch | Should -BeExactly $branch
            $source.Keys | Should -Not -Contain 'Injected'

            #The module file parses, and nothing in it calls what the name tried to add
            $errors = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseInput((& $getPsm1), [ref]$null, [ref]$errors)
            @($errors).Count | Should -Be 0
            $commands = $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.CommandAst] }, $true)
            @($commands | Where-Object { $_.GetCommandName() -eq 'Invoke-MFInjectedBranch' }).Count | Should -Be 0
        }finally{
            & $setSourceProvenance 'Auto'
        }
    }
    it 'Should record no CI source when the project sets sourceProvenance to None' {
        & $setSourceProvenance 'None'
        try{
            $env:TF_BUILD = $null
            $env:GITHUB_ACTIONS = 'true'
            $env:GITHUB_EVENT_PATH = $publicEvent
            $env:GITHUB_SHA = 'a44b41efcf2c1eac6a1f66d9c0633f8660da8eaf'
            Build-MFProject -version '1.0.0-PREv014'
            $privateData = & $getManifestData
            $privateData.ModuleForge.Version | Should -Not -BeNullOrEmpty
            $privateData.ModuleForge.Source | Should -BeNullOrEmpty
            & $getPsm1 | Should -Not -BeLike '*Source Commit:*'
        }finally{
            & $setSourceProvenance 'Auto'
        }
    }
    it 'Should stop on a sourceProvenance setting it does not know' {
        & $setSourceProvenance 'Everything'
        try{
            { Build-MFProject -version '1.0.0-PREv015' } | Should -Throw '*Auto, Full, Minimal or None*'
        }finally{
            & $setSourceProvenance 'Auto'
        }
    }
    it 'Should record the build date with its UTC offset' {
        $env:GITHUB_ACTIONS = $null
        $env:TF_BUILD = $null
        Build-MFProject -version '1.0.0-PREv016'
        (& $getManifestData).ModuleForge.BuildDate | Should -Match '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}[+-]\d{2}:\d{2}$'
    }
    it 'Should not record a CI source for a local build' {
        $env:GITHUB_ACTIONS = $null
        $env:TF_BUILD = $null
        Build-MFProject -version '1.0.0-PREv008'
        $privateData = & $getManifestData
        $privateData.ModuleForge.Version | Should -Not -BeNullOrEmpty
        $privateData.ModuleForge.Source | Should -BeNullOrEmpty
        & $getPsm1 | Should -Not -BeLike '*Source Commit:*'
    }
    it 'Should not record a CI source with -NoBuildProvenance' {
        $env:TF_BUILD = $null
        $env:GITHUB_ACTIONS = 'true'
        $env:GITHUB_SHA = 'a44b41efcf2c1eac6a1f66d9c0633f8660da8eaf'
        Build-MFProject -version '1.0.0-PREv009' -NoBuildProvenance
        $privateData = & $getManifestData
        $privateData.ModuleForge | Should -BeNullOrEmpty
        & $getPsm1 | Should -Not -BeLike '*Source Commit:*'
    }
}

Describe 'Build-MFProject with exported functions in source/public' {
    BeforeAll {
        $publicProject = Join-Path $testPath 'publicLayout'
        $null = New-Item -ItemType Directory -Path $publicProject -Force
        Set-Location $publicProject
        New-MFProject -ModuleName 'PublicModule' -Description 'Public layout' -ModulePath $publicProject -PreferredPublicFolder Public 6>$null
        $startedWithPublic = Test-Path (Join-Path $publicProject 'source/public')
        $startedWithFunctions = Test-Path (Join-Path $publicProject 'source/functions')
        #Part way through moving from functions to public, so both are in use
        'function Get-FromPublic { [CmdletBinding()] param() ''public'' }' | Set-Content (Join-Path $publicProject 'source/public/Get-FromPublic.ps1')
        $null = New-Item -ItemType Directory -Path (Join-Path $publicProject 'source/functions') -Force
        'function Get-FromFunctions { [CmdletBinding()] param() ''functions'' }' | Set-Content (Join-Path $publicProject 'source/functions/Get-FromFunctions.ps1')
        'function Get-PrivateHelper { ''helper'' }' | Set-Content (Join-Path $publicProject 'source/private/Get-PrivateHelper.ps1')
        Build-MFProject -Version '1.0.0' -ModulePath $publicProject -NoBuildProvenance -WarningAction SilentlyContinue 6>$null
        $builtFolder = Join-Path $publicProject 'build/PublicModule'
        $manifest = Import-PowerShellDataFile -Path (Join-Path $builtFolder 'PublicModule.psd1')
        $psm1 = Get-Content -Path (Join-Path $builtFolder 'PublicModule.psm1') -Raw
    }
    AfterAll {
        Set-Location $testPath
    }

    It 'Should start a project with source/public when asked, and not source/functions' {
        $startedWithPublic | Should -BeTrue
        $startedWithFunctions | Should -BeFalse
    }

    It 'Should export the functions in source/public and source/functions alike' {
        $manifest.FunctionsToExport | Should -Contain 'Get-FromPublic'
        $manifest.FunctionsToExport | Should -Contain 'Get-FromFunctions'
    }

    It 'Should not export private functions' {
        $manifest.FunctionsToExport | Should -Not -Contain 'Get-PrivateHelper'
    }

    It 'Should refuse to build when the config''s moduleName points outside the build folder, and delete nothing' {
        $configPath = Join-Path $publicProject 'moduleForgeConfig.xml'
        $original = Import-Clixml $configPath
        $marker = Join-Path $publicProject 'keep.txt'
        'keep' | Set-Content -LiteralPath $marker
        try{
            foreach($badName in '..', '*', 'Public/../..'){
                $config = Import-Clixml $configPath
                $config.moduleName = $badName
                $config | Export-Clixml $configPath
                { Build-MFProject -Version '1.0.1' -ModulePath $publicProject -NoBuildProvenance -WarningAction SilentlyContinue 6>$null } | Should -Throw "*can't be used to build*"
                Test-Path -LiteralPath $marker | Should -BeTrue -Because "a moduleName of '$badName' must not delete the project"
                Test-Path -LiteralPath $builtFolder | Should -BeTrue -Because "a moduleName of '$badName' must not delete the last build"
            }
        }finally{
            $original | Export-Clixml $configPath
            Remove-Item -LiteralPath $marker -Force -ErrorAction Ignore
        }
    }

    It 'Should build every function into the module' {
        foreach($name in 'Get-FromPublic','Get-FromFunctions','Get-PrivateHelper'){ $psm1 | Should -BeLike "*function $name*" }
    }
}

Describe 'Build-MFProject with about topics in source/about' {
    BeforeAll {
        $aboutProject = Join-Path $testPath 'aboutTopics'
        $null = New-Item -ItemType Directory -Path $aboutProject -Force
        Set-Location $aboutProject
        New-MFProject -ModuleName 'AboutModule' -Description 'About topics' -ModulePath $aboutProject -PreferredPublicFolder Functions 6>$null
        'function Get-AboutThing { [CmdletBinding()] param() ''thing'' }' | Set-Content (Join-Path $aboutProject 'source/functions/Get-AboutThing.ps1')
        $aboutSource = Join-Path $aboutProject 'source/about'
        "TOPIC`n    about_AboutModule`n`nSHORT DESCRIPTION`n    Says what AboutModule is for." | Set-Content (Join-Path $aboutSource 'en-US/about_AboutModule.help.txt')
        #fr-fr has no fr-FR beside it, so it's a folder of its own on every file system, including those that ignore case
        foreach($folder in @('de-DE','notACulture','fr-fr'))
        {
            $null = New-Item -ItemType Directory -Path (Join-Path $aboutSource $folder) -Force
            "TOPIC`n    about_AboutModule" | Set-Content (Join-Path $aboutSource "$folder/about_AboutModule.help.txt")
        }
        Build-MFProject -Version '1.0.0' -ModulePath $aboutProject -NoBuildProvenance -WarningVariable buildWarnings -WarningAction SilentlyContinue 6>$null
        $builtFolder = Join-Path $aboutProject 'build/AboutModule'
    }
    AfterAll {
        Set-Location $testPath
    }

    It 'Should start a project with source/about/en-US' {
        Test-Path (Join-Path $aboutSource 'en-US') | Should -BeTrue
    }

    It 'Should put each culture''s about topics beside the manifest' {
        Test-Path (Join-Path $builtFolder 'en-US/about_AboutModule.help.txt') | Should -BeTrue
        Test-Path (Join-Path $builtFolder 'de-DE/about_AboutModule.help.txt') | Should -BeTrue
    }

    It 'Should leave out the files that keep the folder in git' {
        @(Get-ChildItem (Join-Path $builtFolder 'en-US') -Force).Name | Should -Be @('about_AboutModule.help.txt')
    }

    It 'Should leave out, with a warning, a folder that isn''t named for a culture' {
        Test-Path (Join-Path $builtFolder 'notACulture') | Should -BeFalse
        "$buildWarnings" | Should -BeLike "*source/about/notACulture isn't named for a culture*"
    }

    It 'Should leave out, with a warning naming the right one, a culture folder in the wrong case, as Linux wouldn''t find it' {
        @(Get-ChildItem $builtFolder -Directory).Name.Where({ $_ -like 'fr-*' }) | Should -BeNullOrEmpty
        "$buildWarnings" | Should -BeLike '*source/about/fr-fr should be named fr-FR*'
    }

    It 'Should make the topic one Get-Help finds once the module is on PSModulePath' {
        $previous = $env:PSModulePath
        try{
            $env:PSModulePath = (Join-Path $aboutProject 'build') + [IO.Path]::PathSeparator + $env:PSModulePath
            (Get-Help about_AboutModule -ErrorAction SilentlyContinue | Out-String) | Should -BeLike '*Says what AboutModule is for*'
        }finally{
            $env:PSModulePath = $previous
        }
    }
}

Describe 'Build-MFProject in a folder whose name has brackets' {
    BeforeAll {
        #Brackets are a wildcard character class to -Path, so [et] would match e or t, not the folder's own name
        $plainProject = Join-Path $testPath 'bracketSource'
        $null = New-Item -ItemType Directory -Path $plainProject -Force
        Set-Location $plainProject
        New-MFProject -ModuleName 'BracketModule' -Description 'Brackets in the path' -ModulePath $plainProject -PreferredPublicFolder Functions 6>$null
        'function Get-BracketThing { [CmdletBinding()] param() ''bracket'' }' | Set-Content -LiteralPath (Join-Path $plainProject 'source/functions/Get-BracketThing.ps1')
        'data' | Set-Content -LiteralPath (Join-Path $plainProject 'source/resource/data[1].txt')
        $bracketProject = Join-Path $testPath 'brack[et]Project'
        $null = New-Item -ItemType Directory -Path $bracketProject -Force
        Get-ChildItem -LiteralPath $plainProject -Force | Copy-Item -Destination $bracketProject -Recurse -Force
        Set-Location -LiteralPath $bracketProject
        Build-MFProject -Version '1.0.0' -ModulePath $bracketProject -NoBuildProvenance -WarningAction SilentlyContinue 6>$null
        $builtFolder = Join-Path $bracketProject 'build/BracketModule'
    }
    AfterAll {
        Set-Location $testPath
    }

    It 'Should build the module' {
        Test-Path -LiteralPath (Join-Path $builtFolder 'BracketModule.psm1') | Should -BeTrue
        Get-Content -LiteralPath (Join-Path $builtFolder 'BracketModule.psm1') -Raw | Should -BeLike '*function Get-BracketThing*'
    }

    It 'Should copy a resource file whose name has brackets' {
        Test-Path -LiteralPath (Join-Path $builtFolder 'resource/data[1].txt') | Should -BeTrue
    }
}

Describe 'Build-MFProject with a validator on a class property' {
    BeforeAll {
        #PowerShell can't read a class whose property uses a validator from the same file, so each build is imported for real
        $gateProject = Join-Path $testPath 'validatorModule'
        $null = New-Item -ItemType Directory -Path $gateProject -Force
        Set-Location $gateProject
        New-MFProject -ModuleName 'GateModule' -Description 'A validator on a property' -ModulePath $gateProject -PreferredPublicFolder Functions -MinimumPsVersion '5.1' 6>$null
        $code = @{
            'enums/GateKind.ps1' = "<#ModuleForgeTypeHelper: ExportAsTypeAccelerator=true; #>`nenum GateKind { Wood; Iron }"
            #Uses one of the module's own enums, which the types file puts before it
            'validationClasses/ValidateGateAttribute.ps1' = 'class ValidateGateAttribute : System.Management.Automation.ValidateArgumentsAttribute { [void] Validate([object]$value, [System.Management.Automation.EngineIntrinsics]$engine) { if($value -notin [enum]::GetNames([GateKind])){ throw "$value is no gate" } } }'
            'classes/Gate.ps1' = 'class Gate { [ValidateGateAttribute()][string]$Kind; [string] Describe() { return Get-GateText $this.Kind } }'
            'private/Get-GateText.ps1' = 'function Get-GateText { param([string]$Kind) "a $Kind gate" }'
            'functions/New-Gate.ps1' = 'function New-Gate { [CmdletBinding()] param([ValidateGateAttribute()][string]$Kind, [string]$Then) $gate = [Gate]@{ Kind = $Kind }; if($Then){ $gate.Kind = $Then }; $gate }'
        }
        foreach($name in $code.Keys){ Set-Content -Path (Join-Path $gateProject "source/$name") -Value $code[$name] }
        #Writes one line for each thing tried, from a process that has never had these types
        $probe = Join-Path $gateProject 'probe.ps1'
        Set-Content -Path $probe -Value @'
param([string]$Manifest)
try{ Import-Module $Manifest -ErrorAction Stop }catch{ "import: $($_.Exception.Message)"; exit }
try{ "describe: $((New-Gate -Kind Wood).Kind)" }catch{ "describe: $($_.Exception.Message)" }
try{ "text: $((New-Gate -Kind Iron).Describe())" }catch{ "text: $($_.Exception.Message)" }
try{ $null = New-Gate -Kind Jelly; 'parameter: allowed' }catch{ 'parameter: refused' }
try{ $null = New-Gate -Kind Wood -Then Jelly; 'property: allowed' }catch{ 'property: refused' }
"caller has the validator: $([bool]('ValidateGateAttribute' -as [type]))"
"caller has the enum: $('GateKind' -as [type])"
'@
        $tryIn = {
            param([string]$Shell)
            $policy = if($IsWindows){ '-ExecutionPolicy', 'Bypass' }
            '' | & $Shell -NoProfile -NonInteractive @policy -File $probe -Manifest (Join-Path $gateProject 'build/GateModule/GateModule.psd1')
        }
        $works = 'describe: Wood', 'text: a Iron gate', 'parameter: refused', 'property: refused'
    }
    AfterAll {
        Set-Location $testPath
    }

    It 'Should import and check values, without giving the caller the validator' {
        $said = Build-MFProject -Version '1.0.0' -ModulePath $gateProject 6>&1
        "$said" | Should -BeLike '*GateModule.psm1 loads GateModule.Types.ps1, then GateModule.Main.ps1, as the module has validators*Exports ?GateKind? as type accelerators*'
        $expected = $works + 'caller has the validator: False' + 'caller has the enum: GateKind'
        & $tryIn 'pwsh' | Should -Be $expected
        if($IsWindows){ & $tryIn 'powershell' | Should -Be $expected }
    }

    It 'Should give the caller the validator with -ExportEnums, as before' {
        $null = Build-MFProject -Version '1.0.0' -ModulePath $gateProject -ExportEnums 6>$null 3>$null
        Get-ChildItem -Path (Join-Path $gateProject 'build/GateModule') -Filter '*.ps1' | ForEach-Object Name | Sort-Object | Should -Be 'GateModule.Enums.ps1', 'GateModule.Validators.ps1'
        $expected = $works + 'caller has the validator: True' + 'caller has the enum: GateKind'
        & $tryIn 'pwsh' | Should -Be $expected
        if($IsWindows){ & $tryIn 'powershell' | Should -Be $expected }
    }
}

Describe 'Build-MFProject with a class whose parent is in a later file' {
    BeforeAll {
        #By name, the child comes first, and a module like that doesn't import
        $parentProject = Join-Path $testPath 'parentClass'
        $null = New-Item -ItemType Directory -Path $parentProject -Force
        Set-Location $parentProject
        New-MFProject -ModuleName 'ParentModule' -Description 'A class with a parent' -ModulePath $parentProject -PreferredPublicFolder Functions 6>$null
        'class AntBadger : ZooBadger { }' | Set-Content -Path (Join-Path $parentProject 'source/classes/AntBadger.ps1')
        'class ZooBadger { [string]$Home = ''sett'' }' | Set-Content -Path (Join-Path $parentProject 'source/classes/ZooBadger.ps1')
        'function Get-AntBadger { [CmdletBinding()] param() [AntBadger]::new().Home }' | Set-Content -Path (Join-Path $parentProject 'source/functions/Get-AntBadger.ps1')
    }
    AfterEach {
        Remove-Module -Name ParentModule -Force -ErrorAction SilentlyContinue
    }
    AfterAll {
        Set-Location $testPath
    }

    It 'Should build a module that imports<With>' -ForEach @(
        @{ With = ''; Switches = @{} }
        @{ With = ', with -ExportClasses'; Switches = @{ ExportClasses = $true } }
    ) {
        Build-MFProject -Version '1.0.0' -ModulePath $parentProject -NoBuildProvenance @Switches -WarningVariable warnings -WarningAction SilentlyContinue 6>$null
        Import-Module (Join-Path $parentProject 'build/ParentModule/ParentModule.psd1') -Force -ErrorAction Stop
        Get-AntBadger | Should -Be 'sett'
        $warnings -match 'Unable to load types|inherit' | Should -BeNullOrEmpty
    }
}

Describe 'Build-MFProject in a project with no code yet' {
    BeforeAll {
        #As New-MFProject leaves it: the folders under source, and nothing in them to build
        $emptyProject = Join-Path $testPath 'nothingYet'
        $null = New-Item -ItemType Directory -Path $emptyProject -Force
        Set-Location $emptyProject
        New-MFProject -ModuleName 'EmptyModule' -Description 'Nothing yet' -ModulePath $emptyProject 6>$null
    }
    AfterAll {
        Set-Location $testPath
    }

    It 'Should stop, saying there''s nothing to build yet and how to add a first function' {
        { Build-MFProject -Version '1.0.0' -ModulePath $emptyProject -NoBuildProvenance -WarningAction SilentlyContinue 6>$null } |
            Should -Throw -ExpectedMessage 'Nothing to build yet, as there are no .ps1 files to build under *source. New-MFFunction -Name Get-Thing adds a first function, with its test'
    }

    It 'Should still stop that way when the only file under source is a test, which isn''t built' {
        Set-Content -LiteralPath (Join-Path $emptyProject 'source/private/Get-Thing.Tests.ps1') -Value 'Describe ''Get-Thing'' { }'
        { Build-MFProject -Version '1.0.0' -ModulePath $emptyProject -NoBuildProvenance -WarningAction SilentlyContinue 6>$null } | Should -Throw -ExpectedMessage 'Nothing to build yet*'
    }
}

afterAll {

    Set-Location $currentPath
    Remove-Item $testPath -Force -Recurse -ErrorAction Ignore -ProgressAction SilentlyContinue
    #Remove-Item $repoTestPath -Recurse -Force -ErrorAction Ignore
}
