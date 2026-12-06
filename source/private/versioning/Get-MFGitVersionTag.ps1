function Get-MFGitVersionTag
{
    <#
        .SYNOPSIS
            Gets the repository's version tags, newest version first

        .DESCRIPTION
            Reads the git tags and keeps only those that are semantic versions exactly, such as v1.5.0 or v1.5.0-prev008, by
            ConvertTo-MFSemver. Other tags, such as release-notes, v1.5 or a .NET four-part v1.2.3.4, are left out, so they never
            decide the next version or where a changelog starts. Ordered by version, not date: a lightweight tag takes its
            commit's date, so releases that tag the same commit would tie. Throws when git fails.

        .EXAMPLE
            Get-MFGitVersionTag

            #### DESCRIPTION
            Each version tag, with its version.

            #### OUTPUT
            Tag            Version
            ---            -------
            v1.5.0-prev008 1.5.0-prev008
            v1.5.0-prev007 1.5.0-prev007
            v1.4.1         1.4.1

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM()
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
    }
    process{
        #Read git's errors from its output, not $LASTEXITCODE, which a git stood in for by a function in tests never sets
        $output = @(git tag --list 2>&1)
        $errors = @($output | Where-Object { $_ -is [Management.Automation.ErrorRecord] -and "$_" -match '^(fatal|error):' })
        if($errors)
        {
            throw "Unable to read the git tags: $($errors -join ' ')"
        }
        $output | Where-Object { $_ -isnot [Management.Automation.ErrorRecord] } | ForEach-Object {
            $tag = "$_"
            $version = ConvertTo-MFSemver -InputObject $tag
            if($version){ [PSCustomObject]@{ Tag = $tag; Version = $version } }
        } | Sort-Object -Property Version -Descending
    }
}
