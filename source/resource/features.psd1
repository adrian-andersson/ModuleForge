#The features Get-MFVersion reports, so a script or an AI assistant checks for a feature rather than a version.
#Each names what provides it: a command, a parameter of it, a value that parameter takes, or a field of the command's
#-AsJson output, which must be in its schema in schemas/. Get-MFVersion.Tests.ps1 checks each against the source.
#Add one when a release adds something an agent would check for. Never rename or remove one while the thing is there.
@{
    'Build.DependencyRecord'           = @{ Command = 'Add-MFDependencyRecord' }
    'Build.PreRelease'                 = @{ Command = 'Invoke-MFBuildPreRelease' }
    'Build.PreRelease.Import'          = @{ Command = 'Invoke-MFBuildPreRelease'; Parameter = 'Import' }
    'CommitMessage.AsJson'             = @{ Command = 'Test-MFCommitMessage'; Parameter = 'AsJson' }
    'CommitMessage.Check'              = @{ Command = 'Test-MFCommitMessage'; Parameter = 'Message' }
    'CommitMessage.Range'              = @{ Command = 'Test-MFCommitMessage'; Parameter = 'Range' }
    'Conventions'                      = @{ Command = 'Add-MFConventions' }
    'Conventions.WriteNew'             = @{ Command = 'Add-MFConventions'; Parameter = 'WriteNew' }
    'Dependencies.Install'             = @{ Command = 'Install-MFProjectDependency' }
    'Function.Folder'                  = @{ Command = 'New-MFFunction'; Parameter = 'Folder' }
    'Function.Move'                    = @{ Command = 'Move-MFFunction' }
    'Function.Only'                    = @{ Command = 'New-MFFunction'; Parameter = 'Only' }
    'Function.Overlap'                 = @{ Command = 'Find-MFSimilarFunction'; Parameter = 'All' }
    'Function.RepeatedCode'            = @{ Command = 'Find-MFRepeatedCode' }
    'Function.Rename'                  = @{ Command = 'Rename-MFFunction' }
    'Function.Search'                  = @{ Command = 'Find-MFSimilarFunction'; Parameter = 'Text' }
    'Function.Similar'                 = @{ Command = 'Find-MFSimilarFunction' }
    'PreFlight.AsJson'                 = @{ Command = 'Invoke-MFPreFlight'; Parameter = 'AsJson' }
    'PreFlight.FailOnError'            = @{ Command = 'Invoke-MFPreFlight'; Parameter = 'FailOnError' }
    'PreFlight.LastPass'               = @{ Command = 'Invoke-MFPreFlight'; Parameter = 'Since' }
    'PreFlight.RemoveSnapshots'        = @{ Command = 'Invoke-MFPreFlight'; Parameter = 'RemoveSnapshots' }
    'PreFlight.Snapshot'               = @{ Command = 'Invoke-MFPreFlight'; Parameter = 'Snapshot' }
    'Project.AgentFiles'               = @{ Command = 'Get-MFProject'; Output = 'AgentFiles' }
    'Project.AllTags'                  = @{ Command = 'Get-MFProject'; Parameter = 'AllTags' }
    'Project.AsJson'                   = @{ Command = 'Get-MFProject'; Parameter = 'AsJson' }
    'Project.Audit'                    = @{ Command = 'Get-MFProject'; Parameter = 'Audit' }
    'PreFlight.Audit'                  = @{ Command = 'Invoke-MFPreFlight'; Parameter = 'Skip'; Value = 'Audit' }
    'PreFlight.Exceptions'             = @{ Command = 'Invoke-MFPreFlight'; Parameter = 'Skip'; Value = 'Exceptions' }
    'PreFlight.SkipCodeCoverage'       = @{ Command = 'Invoke-MFPreFlight'; Parameter = 'SkipCodeCoverage' }
    'Project.CommandPrefix'            = @{ Command = 'Get-MFProject'; Output = 'CommandPrefix' }
    'Project.DefaultDifferences'       = @{ Command = 'Get-MFProject'; Output = 'DefaultDifferences' }
    'Project.Dependencies'             = @{ Command = 'Get-MFProject'; Output = 'Dependencies' }
    'Project.GitState'                 = @{ Command = 'Get-MFProject'; Output = 'Git' }
    'Project.IgnoredOutputs'           = @{ Command = 'Get-MFProject'; Output = 'IgnoredOutputs' }
    'Project.ModuleForgePinStatus'     = @{ Command = 'Get-MFProject'; Output = 'ModuleForgePinStatus' }
    'Project.Repositories'             = @{ Command = 'Get-MFProject'; Output = 'Repositories' }
    'Project.TestSettings'             = @{ Command = 'Get-MFProject'; Output = 'FileCoverageTarget' }
    'ProjectRules.Compatibility'       = @{ Command = 'Add-MFProjectRules'; Parameter = 'RuleSet'; Value = 'Compatibility' }
    'ProjectRules.Complexity'          = @{ Command = 'Add-MFProjectRules'; Parameter = 'RuleSet'; Value = 'Complexity' }
    'ProjectRules.Contract'            = @{ Command = 'Add-MFProjectRules'; Parameter = 'RuleSet'; Value = 'Contract' }
    'ProjectRules.DynamicCode'         = @{ Command = 'Add-MFProjectRules'; Parameter = 'RuleSet'; Value = 'DynamicCode' }
    'ProjectRules.ErrorHygiene'        = @{ Command = 'Add-MFProjectRules'; Parameter = 'RuleSet'; Value = 'ErrorHygiene' }
    'ProjectRules.Modernize'           = @{ Command = 'Add-MFProjectRules'; Parameter = 'RuleSet'; Value = 'Modernize' }
    'ProjectRules.PesterIntegrity'     = @{ Command = 'Add-MFProjectRules'; Parameter = 'RuleSet'; Value = 'PesterIntegrity' }
    'ProjectRules.Pitfalls'            = @{ Command = 'Add-MFProjectRules'; Parameter = 'RuleSet'; Value = 'Pitfalls' }
    'ProjectRules.Placeholders'        = @{ Command = 'Add-MFProjectRules'; Parameter = 'RuleSet'; Value = 'Placeholders' }
    'ProjectRules.Remove'              = @{ Command = 'Remove-MFProjectRules' }
    'ProjectRules.RemovedRecord'       = @{ Command = 'Get-MFProject'; Output = 'RemovedProjectRules' }
    'ProjectRules.Suppressions'        = @{ Command = 'Add-MFProjectRules'; Parameter = 'RuleSet'; Value = 'Suppressions' }
    'ProjectRules.Verbosity'           = @{ Command = 'Add-MFProjectRules'; Parameter = 'RuleSet'; Value = 'Verbosity' }
    'Release.Checksum'                 = @{ Command = 'Test-MFReleaseChecksum' }
    'Release.Identity'                 = @{ Command = 'New-MFReleaseIdentity' }
    'Release.Sbom'                     = @{ Command = 'New-MFReleaseSbom' }
    'Settings.Clear'                   = @{ Command = 'Update-MFProject'; Parameter = 'Clear' }
    'Settings.FunctionPrefix'          = @{ Command = 'Update-MFProject'; Parameter = 'FunctionPrefix' }
    'Settings.LimitReleasesToBranches' = @{ Command = 'Update-MFProject'; Parameter = 'LimitReleasesToBranches' }
    'Settings.PublishStableToPSGallery' = @{ Command = 'Update-MFProject'; Parameter = 'PublishStableToPSGallery' }
    'Settings.ReleaseBehaviour'        = @{ Command = 'Update-MFProject'; Parameter = 'ReleaseBehaviour' }
    'Settings.SignPrereleases'         = @{ Command = 'Update-MFProject'; Parameter = 'SignPrereleases' }
    'Settings.PesterParallel'          = @{ Command = 'Update-MFProject'; Parameter = 'PesterParallel' }
    'Settings.StageBuilds'             = @{ Command = 'Update-MFProject'; Parameter = 'StageBuilds' }
    'Settings.TestRunners'             = @{ Command = 'Update-MFProject'; Parameter = 'PesterAdditionalRunners' }
    'Settings.CoverageTargets'         = @{ Command = 'Update-MFProject'; Parameter = 'FileCoverageTarget' }
    'Templates.AsJson'                 = @{ Command = 'Get-MFProjectTemplate'; Parameter = 'AsJson' }
    'Templates.WriteNew'               = @{ Command = 'Update-MFProjectTemplate'; Parameter = 'WriteNew' }
    'TestScope.Affected'               = @{ Command = 'Invoke-MFPreFlight'; Parameter = 'TestScope'; Value = 'Affected' }
    'TestScope.Changed'                = @{ Command = 'Invoke-MFPreFlight'; Parameter = 'TestScope'; Value = 'Changed' }
    'Version.Schema'                   = @{ Command = 'Get-MFVersion'; Parameter = 'Schema' }
    'Workflow.ReleaseHandover'         = @{ Command = 'Add-MFProjectWorkflow'; Parameter = 'Name'; Value = 'ReleaseHandover' }
}
