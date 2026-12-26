function Get-MFIgnoredOutput
{
    <#
        .SYNOPSIS
            Says whether git ignores the build's output folder and the coverage file in a project

        .DESCRIPTION
            Builds write build/, and test runs write coverage.xml, at the project's root. New-MFProject adds both to the
            root .gitignore, but a project made another way, or by an older ModuleForge, shows them as untracked after
            every run. Asks git with git check-ignore, so any .gitignore, or the repository's exclude file, counts, and a
            file git already tracks counts as not ignored. Throws outside a git repository.

        .EXAMPLE
            Get-MFIgnoredOutput -ModulePath C:\Projects\MyModule

            #### DESCRIPTION
            A project whose .gitignore has /build/ but not coverage.xml.

            #### OUTPUT
            Build Coverage
            ----- --------
             True    False

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The project's root folder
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
        Push-Location -LiteralPath $ModulePath
        try{
            #Lists the ones it ignores, and exits 1 when that's neither, or anything higher for an error. A path inside build/
            #rather than build/ itself, as a pattern such as /build/ matches only a folder, and the folder may not be there yet
            $answer = @(git check-ignore -- 'build/module.psd1' 'coverage.xml' 2>&1)
            if($LASTEXITCODE -gt 1)
            {
                if("$answer" -match 'not a git repository'){ throw "$ModulePath isn't in a git repository" }
                throw "git check-ignore failed in ${ModulePath}: $answer"
            }
            $build = $answer -contains 'build/module.psd1'
            $coverage = $answer -contains 'coverage.xml'
            write-verbose "build/ ignored: $build. coverage.xml ignored: $coverage"
            [PSCustomObject][ordered]@{ Build = $build; Coverage = $coverage }
        }finally{
            Pop-Location
        }
    }
}
