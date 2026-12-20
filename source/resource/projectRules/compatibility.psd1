#Syntax, commands and types the project's MinimumPsVersion doesn't have. scripts/Invoke-MFProjectRules.ps1 fills in
#TargetVersions and TargetProfiles from moduleForgeConfig.xml, so leave them out to follow it, or set them to check
#something else. PSScriptAnalyzer knows of no changes after PowerShell 7.0, so from 7.0 there's little to find
@{
    IncludeRules = @('PSUseCompatibleSyntax','PSUseCompatibleCommands','PSUseCompatibleTypes')
    Rules = @{
        PSUseCompatibleSyntax = @{
            Enable = $true
        }
        PSUseCompatibleCommands = @{
            Enable = $true
            #A function in Windows PowerShell 5.1 that its profile leaves out
            IgnoreCommands = @('Get-Verb')
        }
        PSUseCompatibleTypes = @{
            Enable = $true
        }
    }
}
