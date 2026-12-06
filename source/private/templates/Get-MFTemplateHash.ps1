function Get-MFTemplateHash
{
    <#
        .SYNOPSIS
            Hashes a template file's text, so the same template matches however its line endings were saved

        .DESCRIPTION
            Gives the SHA256 of a file's text, as lower case hex, after removing a byte order mark, turning CRLF line endings
            into LF, and removing white space at the end. Git and editors change those without changing the template, so a
            project's copy of a template still matches the version it came from.

        .EXAMPLE
            Get-MFTemplateHash -Path .github/workflows/pesterTest.yml

            #### DESCRIPTION
            The hash to look up in ModuleForge's template history.

            #### OUTPUT
            3f2a...e91c

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([string])]
    PARAM(
        #The file to hash
        [Parameter(Mandatory,ValueFromPipeline,ValueFromPipelineByPropertyName)]
        [Alias('FullName')]
        [string]$Path
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
    }
    process{
        #Full path, as .NET resolves a relative one from the process's folder, not PowerShell's location
        $fullPath = (Resolve-Path -LiteralPath $Path -ErrorAction Stop).ProviderPath
        #ReadAllText reads the byte order mark to choose the encoding, and leaves it out of the text
        $text = [IO.File]::ReadAllText($fullPath)
        $text = ($text -replace "`r`n", "`n").TrimEnd()
        $bytes = [Text.Encoding]::UTF8.GetBytes($text)
        $sha = [Security.Cryptography.SHA256]::Create()
        try{
            ([BitConverter]::ToString($sha.ComputeHash($bytes)) -replace '-', '').ToLower()
        }finally{
            $sha.Dispose()
        }
    }
}
