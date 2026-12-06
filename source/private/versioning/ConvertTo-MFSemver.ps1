function ConvertTo-MFSemver
{
    <#
        .SYNOPSIS
            Converts text to a semantic version, only when it is one exactly

        .DESCRIPTION
            PowerShell's [semver] is lenient: it reads 1 and 1.0 as 1.0.0, and allows leading zeros, such as 01.2.3. ModuleForge
            reads its versions from git tags and from what it's given, and treats only exact Semantic Versioning 2.0.0 as a
            version: major.minor.patch, with an optional -prerelease and +build, and an optional leading v, as ModuleForge tags
            have. Anything else, such as a .NET four-part version like 1.2.3.4, gives nothing, and says why with -Verbose.

            The pattern is the one semver.org gives.

        .EXAMPLE
            'v1.5.0-prev008','v1.5','release-notes','1.2.3.4' | ConvertTo-MFSemver

            #### DESCRIPTION
            Only the first is a semantic version.

            #### OUTPUT
            Major  Minor  Patch  PreReleaseLabel BuildLabel
            -----  -----  -----  --------------- ----------
            1      5      0      prev008

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([semver])]
    PARAM(
        #The text to convert, such as a git tag
        [Parameter(Mandatory,ValueFromPipeline)]
        [AllowEmptyString()]
        [AllowNull()]
        [string]$InputObject
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
        #From semver.org, with an optional leading v. Numbers have no leading zeros, and prerelease and build parts are dot-separated.
        #Build and Release's workflows have the same pattern as $semverTag, and a test checks they agree
        $pattern = '^v?(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(-(0|[1-9]\d*|\d*[a-zA-Z-][0-9a-zA-Z-]*)(\.(0|[1-9]\d*|\d*[a-zA-Z-][0-9a-zA-Z-]*))*)?(\+[0-9a-zA-Z-]+(\.[0-9a-zA-Z-]+)*)?\z'
    }
    process{
        $version = $null
        #-cmatch, so only a lower case v is read as the prefix. The pattern lists both cases where letters are allowed
        if($InputObject -cmatch $pattern -and [semver]::TryParse(($InputObject -replace '^v',''), [ref]$version))
        {
            $version
        }else{
            write-verbose "'$InputObject' is not a semantic version, so it's left out"
        }
    }
}
