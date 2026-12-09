# Build dependencies for this project, in the format Install-PSResource -RequiredResourceFile reads.
# The CI templates install from this file with scripts/Install-MFBuildDependencies.ps1, so builds and tests
# use the versions pinned here rather than whatever is newest.
#
# Versions use NuGet range syntax:
#   '1.2.3'           exactly 1.2.3
#   '[1.2.3, ]'       1.2.3 or newer
#   '[1.2.3, 2.0.0)'  1.2.3 or newer, but not 2.0.0
# Prereleases, as PSResourceGet reads them:
#   '1.5.0-prev003'   exactly that prerelease. This form alone needs nothing more
#   a range           stable versions only, unless the module has prerelease = 'true'. Without it, a range
#                     with no stable version in it, such as '[1.5.0-prev003, 2.0.0)', fails to install
# prerelease = 'true' takes the newest in the range, prereleases included, so it moves on to the next series's too.
#
# Add your own module's dependencies here too, such as anything in RequiredModules, so tests can import them.
# Microsoft.PowerShell.PSResourceGet is not listed, as it installs everything else. PowerShell 7.4 and newer include it.
# Add-MFProjectWorkflow adds the modules an optional workflow needs when it turns that workflow on, such as
# Microsoft.PowerShell.PlatyPS for DocsUpdate.
@{
    'ModuleForge' = @{
        version = '[1.4.0, 2.0.0)'
        repository = 'PSGallery'
    }
    'Pester' = @{
        version = '[6.0.0, 7.0.0)'
        repository = 'PSGallery'
    }
    'PSScriptAnalyzer' = @{
        version = '[1.25.0, 2.0.0)'
        repository = 'PSGallery'
    }
}
