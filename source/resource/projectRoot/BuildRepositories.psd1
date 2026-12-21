# Where this project's builds may take modules from. BuildDependencies.psd1 says which module comes from which
# repository, by name. This file sets the policy, and declares any feed beyond PSGallery and MAR.
# scripts/Get-MFBuildRepository.ps1 reads both files and names anything that breaks the rules.
#
# Policy:
#   'Default'     everything may come from PSGallery, MAR or a feed declared here
#   'SemiStrict'  the build tools may come from PSGallery, so a hosted runner builds with no setup. Everything
#                 the module depends on, or its tests load, comes from MAR or a feed declared here
#   'Strict'      nothing comes from PSGallery. The build tools come from a feed declared here, or are already
#                 on the runner
# The build tools are ModuleForge, Pester, PSScriptAnalyzer, Microsoft.PowerShell.PlatyPS,
# Microsoft.PowerShell.SecretManagement and Microsoft.PowerShell.PSResourceGet.
#
# Feeds, each a hashtable:
#   Name      the repository name BuildDependencies.psd1 refers to. PSGallery and MAR are taken
#   Uri       where it is. HTTPS, with no user name, password or query string
#   Type      'NuGet', the default, or 'ContainerRegistry'
#   Priority  a whole number from 0 to 100, where lower wins. 30 by default, ahead of MAR, 40, and PSGallery, 50
# Only feeds that need no sign-in for now. No secrets, user names or tenants belong in this file.
#
#   Feeds = @(
#       @{ Name = 'Community'; Uri = 'https://feeds.example.org/powershell/v3/index.json' }
#       @{ Name = 'Vetted'; Uri = 'https://registry.example.org'; Type = 'ContainerRegistry'; Priority = 20 }
#   )
@{
    Policy = 'Default'
    Feeds  = @()
}
