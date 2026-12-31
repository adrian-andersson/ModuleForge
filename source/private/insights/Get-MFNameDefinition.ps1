function Get-MFNameDefinition
{
    <#
        .SYNOPSIS
            Finds where a project's source defines a name: a function, an alias of one, a class or an enum

        .DESCRIPTION
            Looks at the top of each file the build reads, so a helper inside another function isn't found, whichever file
            it's in and whatever that file is called. Names match whatever their case, as PowerShell reads them.

        .EXAMPLE
            Get-MFNameDefinition -Root $root -Name Get-Thing

            #### DESCRIPTION
            Where Get-Thing is defined.

            #### OUTPUT
            Name     : Get-Thing
            Kind     : Function
            Function : Get-Thing
            Line     : 12
            Folder   : private
            Path     : C:\Projects\MyModule\source\private\Things.ps1
            File     : source/private/Things.ps1

        .OUTPUTS
            [PSCustomObject] - Name; Kind, Function, Alias, Class or Enum; Function, the function it is or is an alias of;
            Line; Folder, the one under source; Path, in full; and File, from the project's root

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The project's root folder, from Get-MFProjectRoot
        [Parameter(Mandatory)]
        [string]$Root,
        #The name to find
        [Parameter(Mandatory)]
        [string]$Name
    )
    process{
        $folders = @('enums', 'validationClasses', 'classes', 'functions', 'public', 'private').Where({ Test-Path -LiteralPath (Join-Path -Path $Root -ChildPath 'source' -AdditionalChildPath $_) })
        foreach($folder in $folders)
        {
            Write-Verbose "Looking for $Name in source/$folder"
            foreach($item in Get-MFFolderItems -Path (Join-Path -Path $Root -ChildPath 'source' -AdditionalChildPath $folder) -PSScriptsOnly)
            {
                #Reading the text first saves parsing every file for a name most don't have
                if(![IO.File]::ReadAllText($item.Path).Contains($Name, [StringComparison]::OrdinalIgnoreCase)){ continue }
                Get-MFFileDefinition -Path $item.Path | Where-Object Name -eq $Name | Select-Object -Property *, @{ n = 'Folder'; e = { $folder } }, @{ n = 'Path'; e = { $item.Path } }, @{ n = 'File'; e = { [IO.Path]::GetRelativePath($Root, $item.Path).Replace('\', '/') } }
            }
        }
    }
}
