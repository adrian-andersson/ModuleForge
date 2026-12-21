function Get-MFProjectDependencyPath
{
    <#
        .SYNOPSIS
            Gets the folder Install-MFProjectDependency saves a project's dependencies in, when it isn't given one

        .DESCRIPTION
            One folder for each project, under ModuleForge/dependencies in the temporary folder, so the modules a
            project pins never mix with another project's, or with the modules installed for the user. It's named for
            the project's folder, with a short hash of its full path, so two projects in folders of the same name
            don't share one.

            The folder isn't created here. Get-MFProject looks in it too, so a dependency saved in an earlier session
            still counts as installed.

        .EXAMPLE
            Get-MFProjectDependencyPath -ModulePath C:\Projects\MyModule

            #### DESCRIPTION
            Where MyModule's dependencies are saved.

            #### OUTPUT
            C:\Users\me\AppData\Local\Temp\ModuleForge\dependencies\MyModule-3f2a1b9c

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([string])]
    PARAM(
        #The project root
        [Parameter(Mandatory)]
        [string]$ModulePath
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
    }
    process{
        $full = [System.IO.Path]::GetFullPath($ModulePath).TrimEnd('\', '/')
        #Windows paths differ only by case for the same folder
        $key = if($IsWindows){ $full.ToLowerInvariant() }else{ $full }
        $hash = [System.BitConverter]::ToString([System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes($key))).Replace('-', '').Substring(0, 8).ToLower()
        Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'ModuleForge' -AdditionalChildPath 'dependencies', "$(Split-Path -Path $full -Leaf)-$hash"
    }
}
