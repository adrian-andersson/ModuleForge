#A stand-in for ModuleForge's resource folder, with a few templates and a known history, for the tests of
#Get-MFProjectTemplate, Update-MFProjectTemplate and Add-MFProjectWorkflow. Dot-source it, after Get-MFTemplateHash.
#
#Each template's current text ends v2, and its released, older text ends v1, so a project can be given either, or
#something else, to be Current, Outdated or Customised.

function New-MFTemplateFixture
{
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification='A test fixture, writing only under TestDrive')]
    param([Parameter(Mandatory)][string]$Root)
    $resource = Join-Path $Root 'resource'
    $current = [ordered]@{
        'github/workflows/pesterTest.yml'                  = 'name: pester v2'
        'github/workflows/buildandrelease.yml'             = 'name: release v2'
        'github/workflows/buildTest.yml.example'           = 'name: buildtest v2'
        'github/workflows/psgalleryRelease.yml.example'    = 'name: psgallery v2'
        'github/workflows/docsUpdate.yml.example'          = 'name: docs v2'
        'github/PULL_REQUEST_TEMPLATE.md'                  = 'short template v2'
        'github/PULL_REQUEST_TEMPLATE.md.example'          = 'detailed template v2'
        'azureDevOps/pipelines/pesterTest.yml'             = 'name: azd pester v2'
        'azureDevOps/pipelines/buildTest.yml.example'      = 'name: azd buildtest v2'
        'azureDevOps/pipelines/releaseHandover.yml.example' = 'name: azd handover v2'
        'azureDevOps/pipelines/simpleSigning.yml.example'    = 'name: azd signing v2'
        'scripts/Invoke-MFPester.ps1'                      = '#pester script v2'
        'buildTest/Module.Build.Tests.ps1.template'        = '#build test v2'
        'projectRules/clm.psd1'                            = '@{ clm = 2 }'
        'projectRules/rules/HelpExamples/HelpExamples.psm1' = '#help examples v2'
    }
    foreach($path in $current.Keys)
    {
        $full = Join-Path $resource $path
        $null = New-Item -ItemType Directory -Path (Split-Path $full -Parent) -Force
        [IO.File]::WriteAllText($full, "$($current[$path])`n")
    }

    #Released, older versions, keyed as Update-MFTemplateHistory.ps1 keys them
    $released = [ordered]@{
        '.github/workflows/pesterTest.yml'                 = 'name: pester v1'
        '.github/workflows/buildandrelease.yml'            = 'name: release v1'
        '.github/PULL_REQUEST_TEMPLATE.md'                 = 'short template v1'
        '.github/PULL_REQUEST_TEMPLATE.md|alternative'     = 'detailed template v1'
        'scripts/Invoke-MFPester.ps1'                      = '#pester script v1'
        'PSScriptAnalyzer/rules/HelpExamples/HelpExamples.psm1' = '#help examples v1'
    }
    $scratch = Join-Path $Root 'scratch.txt'
    $lines = @('@{')
    foreach($key in $released.Keys)
    {
        [IO.File]::WriteAllText($scratch, $released[$key])
        $lines += "    '$key' = @{ '$(Get-MFTemplateHash -Path $scratch)' = '1.4.0', '1.4.1' }"
    }
    $lines += '}'
    Remove-Item $scratch
    [IO.File]::WriteAllText((Join-Path $resource 'templateHistory.psd1'), ($lines -join "`n"))
    $Root
}

#A project with an empty config, which is all these commands check for, and the files given, by path and text
function New-MFTemplateProject
{
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification='A test fixture, writing only under TestDrive')]
    param([Parameter(Mandatory)][string]$Root, [Parameter(Mandatory)][string]$Name, [hashtable]$Files = @{})
    $path = Join-Path $Root $Name
    $null = New-Item -ItemType Directory -Path $path -Force
    $null = New-Item -ItemType File -Path (Join-Path $path 'moduleForgeConfig.xml') -Force
    foreach($file in $Files.Keys)
    {
        $full = Join-Path $path $file
        $null = New-Item -ItemType Directory -Path (Split-Path $full -Parent) -Force
        [IO.File]::WriteAllText($full, "$($Files[$file])`n")
    }
    $path
}
