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
            $null = git rev-parse --is-inside-work-tree 2>&1
            if($LASTEXITCODE -ne 0){ throw "$ModulePath isn't in a git repository" }
            #check-ignore exits 0 for ignored, 1 for not, and anything else for an error. A path inside build/ rather than
            #build/ itself, as a pattern such as /build/ matches only a folder, and the folder may not be there yet
            $isIgnored = {
                param([string]$Path)
                $null = git check-ignore -q -- $Path 2>&1
                switch($LASTEXITCODE)
                {
                    0 { $true }
                    1 { $false }
                    default { throw "git check-ignore failed for $Path, exit code $LASTEXITCODE" }
                }
            }
            $build = & $isIgnored 'build/module.psd1'
            $coverage = & $isIgnored 'coverage.xml'
            write-verbose "build/ ignored: $build. coverage.xml ignored: $coverage"
            [PSCustomObject][ordered]@{ Build = $build; Coverage = $coverage }
        }finally{
            Pop-Location
        }
    }
}
