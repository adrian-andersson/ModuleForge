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
#   Token     for a feed that needs a sign-in, the name of the secret that holds its token: MF_FEED_TOKEN_1 to
#             MF_FEED_TOKEN_5. Never the token itself. Feeds can share one. Not for a ContainerRegistry
#   Expires   the last day the feed can be used, such as '2030-01-31'. Builds warn from 30 days before, then fail
#             while a dependency still comes from it. ExpiryWarningDays, beside Policy, changes the 30
# The tokens go in the pipeline's secrets, under those names, and need read access only. No user name is needed.
# Nothing secret belongs in this file.
#
#   Feeds = @(
#       @{ Name = 'Community'; Uri = 'https://feeds.example.org/powershell/v3/index.json' }
#       @{ Name = 'Vetted'; Uri = 'https://registry.example.org'; Type = 'ContainerRegistry'; Priority = 20 }
#       @{ Name = 'Team'; Uri = 'https://nuget.pkg.github.com/example/index.json'; Token = 'MF_FEED_TOKEN_1'; Expires = '2030-01-31' }
#   )
@{
    Policy = 'Default'
    Feeds  = @()
}
