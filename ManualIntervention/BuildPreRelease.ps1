#Builds ModuleForge locally as 0.0.0-zprevNNN, counting on from the last local build, and imports it, replacing the
#ModuleForge loaded in the session. Needs a ModuleForge already loaded, to build with
Invoke-MFBuildPreRelease -ModulePath (Split-Path -Path $PSScriptRoot -Parent) -Import -Verbose
