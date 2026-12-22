# A deliberately awkward set of modules, published to a local repository, for tests of saving dependencies and
# recording them. Dot-source this, call New-MFDependencyFixture in BeforeAll, and Remove-MFDependencyFixture in AfterAll.
#
# What it holds, and why each is awkward:
#   MFFxCompiled 1.0.0   a compiled module with no .psm1: its root module is a .dll
#   MFFxLoader 1.0.0     a .psm1 that loads another file, so the .psm1's hash alone doesn't cover its code
#   MFFxTop 1.0.0        the top of a diamond: it needs MFFxLeft and MFFxRight, which both need MFFxShared 1.0.0
#   MFFxBase 1.0.0, 2.0.0  two versions of one module: MFFxLeft needs exactly 1.0.0, MFFxRight 2.0.0 or newer
#   MFFxCycleA, MFFxCycleB 1.0.0  a cycle: each needs the other. Save each alone, with -SkipDependencyCheck: PSResourceGet
#                        1.2.1, which comes with PowerShell 7.6, never finishes working out what they need
#   MFFxNeedy 1.0.0      needs MFFxAbsent, which is in no repository: declared, but missing
#   MFFxPre 1.0.0-prev001  a prerelease
#
# A second repository holds its own MFFxBase 1.0.0, with different content, as a module of the same name from the
# wrong place.

function New-MFDependencyFixture
{
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'A test fixture, removed by Remove-MFDependencyFixture')]
    PARAM(
        #A new, empty folder for the module sources and the two repositories. Not TestDrive when the modules are saved
        #from it, as Pester can't clear files another process still holds
        [Parameter(Mandatory)]
        [string]$Path
    )
    Import-Module Microsoft.PowerShell.PSResourceGet
    $source = Join-Path -Path $Path -ChildPath 'source'
    $mainFolder = Join-Path -Path $Path -ChildPath 'main'
    $otherFolder = Join-Path -Path $Path -ChildPath 'other'
    $null = New-Item -ItemType Directory -Path $source, $mainFolder, $otherFolder -Force

    #Unique names, as a repository is registered for the whole user account, and two test runs can overlap
    $suffix = [guid]::NewGuid().Guid.Substring(0, 8)
    $main = "MFFxMain$suffix"
    $other = "MFFxOther$suffix"
    Register-PSResourceRepository -Name $main -Uri $mainFolder -Trusted -ErrorAction Stop
    Register-PSResourceRepository -Name $other -Uri $otherFolder -Trusted -ErrorAction Stop

    $newModule = {
        PARAM([string]$Name, [string]$Version, [string]$Requires, [string]$Variant = 'main', [string]$Prerelease, [scriptblock]$Content)
        $folder = Join-Path -Path $source -ChildPath "$Variant/$Name-$Version/$Name"
        $null = New-Item -ItemType Directory -Path $folder -Force
        $rootModule = "$Name.psm1"
        if($Content)
        {
            #The content block writes the module's files, and returns its root module
            $rootModule = & $Content $folder
        }else{
            Set-Content -LiteralPath (Join-Path -Path $folder -ChildPath $rootModule) -Value "function Get-$Name { '$Name $Version from $Variant' }"
        }
        #Written as text, as New-ModuleManifest checks that every required module is installed
        $manifest = @(
            '@{'
            "    RootModule = '$rootModule'"
            "    ModuleVersion = '$Version'"
            "    GUID = '$([guid]::NewGuid().Guid)'"
            "    Author = 'ModuleForge test fixture'"
            "    Description = 'A test fixture: $Name'"
            "    FunctionsToExport = @('Get-$Name')"
            if($Requires){ "    RequiredModules = @($Requires)" }
            "    PrivateData = @{ PSData = @{ $(if($Prerelease){ "Prerelease = '$Prerelease'" }) } }"
            '}'
        ) -join "`n"
        Set-Content -LiteralPath (Join-Path -Path $folder -ChildPath "$Name.psd1") -Value $manifest
        $folder
    }
    $publish = {
        PARAM([string]$Folder, [string]$Repository)
        #No checks, as the fixture has a cycle, and a dependency that is in no repository
        Publish-PSResource -Path $Folder -Repository $Repository -SkipDependenciesCheck -SkipModuleManifestValidate -ErrorAction Stop
    }

    & $publish (& $newModule -Name 'MFFxBase' -Version '1.0.0') $main
    & $publish (& $newModule -Name 'MFFxBase' -Version '2.0.0') $main
    & $publish (& $newModule -Name 'MFFxShared' -Version '1.0.0') $main
    & $publish (& $newModule -Name 'MFFxLeft' -Version '1.0.0' -Requires "@{ ModuleName = 'MFFxBase'; RequiredVersion = '1.0.0' }, 'MFFxShared'") $main
    & $publish (& $newModule -Name 'MFFxRight' -Version '1.0.0' -Requires "@{ ModuleName = 'MFFxBase'; ModuleVersion = '2.0.0' }, 'MFFxShared'") $main
    & $publish (& $newModule -Name 'MFFxTop' -Version '1.0.0' -Requires "'MFFxLeft', 'MFFxRight'") $main
    & $publish (& $newModule -Name 'MFFxCycleA' -Version '1.0.0' -Requires "'MFFxCycleB'") $main
    & $publish (& $newModule -Name 'MFFxCycleB' -Version '1.0.0' -Requires "'MFFxCycleA'") $main
    & $publish (& $newModule -Name 'MFFxNeedy' -Version '1.0.0' -Requires "@{ ModuleName = 'MFFxAbsent'; ModuleVersion = '3.0.0' }") $main
    & $publish (& $newModule -Name 'MFFxPre' -Version '1.0.0' -Prerelease 'prev001') $main
    & $publish (& $newModule -Name 'MFFxLoader' -Version '1.0.0' -Content {
        PARAM([string]$Folder)
        $null = New-Item -ItemType Directory -Path (Join-Path -Path $Folder -ChildPath 'lib')
        Set-Content -LiteralPath (Join-Path -Path $Folder -ChildPath 'lib/part.ps1') -Value "function Get-MFFxLoader { 'loaded from another file' }"
        Set-Content -LiteralPath (Join-Path -Path $Folder -ChildPath 'MFFxLoader.psm1') -Value '. (Join-Path -Path $PSScriptRoot -ChildPath ''lib/part.ps1'')'
        'MFFxLoader.psm1'
    }) $main
    & $publish (& $newModule -Name 'MFFxCompiled' -Version '1.0.0' -Content {
        PARAM([string]$Folder)
        #A real assembly, so the module imports, with no .psm1 anywhere
        Add-Type -TypeDefinition 'namespace MFFx { public static class Compiled { public static string Name { get { return "MFFxCompiled"; } } } }' -OutputAssembly (Join-Path -Path $Folder -ChildPath 'MFFxCompiled.dll')
        'MFFxCompiled.dll'
    }) $main
    #The same name and version, from somewhere else, with other content
    & $publish (& $newModule -Name 'MFFxBase' -Version '1.0.0' -Variant 'other') $other

    [PSCustomObject]@{
        Path = $Path
        #The repository the fixture's modules belong in
        Repository = $main
        RepositoryUri = ([uri]$mainFolder).AbsoluteUri
        #A second repository, with its own MFFxBase 1.0.0
        OtherRepository = $other
        OtherRepositoryUri = ([uri]$otherFolder).AbsoluteUri
    }
}

function Remove-MFDependencyFixture
{
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Removes only what New-MFDependencyFixture made')]
    PARAM(
        #What New-MFDependencyFixture returned
        [Parameter(Mandatory)]
        [AllowNull()]
        [object]$Fixture
    )
    if(!$Fixture){ return }
    foreach($repository in $Fixture.Repository, $Fixture.OtherRepository)
    {
        Unregister-PSResourceRepository -Name $repository -ErrorAction SilentlyContinue
    }
    if($Fixture.Path -and (Test-Path -LiteralPath $Fixture.Path))
    {
        Remove-Item -LiteralPath $Fixture.Path -Recurse -Force -ErrorAction SilentlyContinue
    }
}
