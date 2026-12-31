function Find-MFTextReference
{
    <#
        .SYNOPSIS
            Finds the lines of a project's files that match a pattern

        .DESCRIPTION
            Every text file git has, or would add, so nothing git ignores, such as build/. Without git, every file but those in
            build and .git. A file with a null character in it, such as an image, isn't text, so it isn't read.

        .EXAMPLE
            Find-MFTextReference -Root $root -Pattern '[\\/]Get-Thing\.ps1'

            #### DESCRIPTION
            The lines with a path to Get-Thing.ps1 in them.

            #### OUTPUT
            File       Line Text
            ----       ---- ----
            README.md    12 See source/functions/Get-Thing.ps1

        .OUTPUTS
            [PSCustomObject] - File, from the project's root, Line and Text, without the spaces around it

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The project's root folder
        [Parameter(Mandatory)]
        [string]$Root,
        #A regular expression, matched whatever the case
        [Parameter(Mandatory)]
        [string]$Pattern,
        #Files to leave out, from the project's root
        [Parameter()]
        [AllowEmptyCollection()]
        [string[]]$Exclude = @(),
        #Only this file, from the project's root
        [Parameter()]
        [string]$Only
    )
    process{
        #-z, as git writes a name outside ASCII as an escape otherwise
        $console = [Console]::OutputEncoding
        try{
            #git writes names as UTF-8, which PowerShell on Windows reads with the console's encoding
            [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
            $files = @("$(git -C $Root ls-files -z --cached --others --exclude-standard 2>$null)" -split "`0" | Where-Object { $_ })
        }finally{
            [Console]::OutputEncoding = $console
        }
        if($LASTEXITCODE)
        {
            Write-Verbose "$Root isn't in a git repository, so every file is read"
            $global:LASTEXITCODE = 0
            $files = @(Get-ChildItem -LiteralPath $Root -Recurse -File | ForEach-Object { [IO.Path]::GetRelativePath($Root, $_.FullName).Replace('\', '/') } | Where-Object { $_ -notmatch '^(build|\.git)/' })
        }
        $regex = [regex]::new($Pattern, 'IgnoreCase')
        foreach($file in $files)
        {
            if($file -in $Exclude -or ($Only -and $file -ne $Only)){ continue }
            $path = Join-Path -Path $Root -ChildPath $file
            #One git has, but that's been deleted since
            if(!(Test-Path -LiteralPath $path -PathType Leaf)){ continue }
            $text = [IO.File]::ReadAllText($path)
            if($text.Contains([char]0) -or !$regex.IsMatch($text)){ continue }
            Write-Verbose "Found in $file"
            $number = 0
            foreach($line in $text -split '\r?\n')
            {
                $number++
                if($regex.IsMatch($line)){ [PSCustomObject]@{ File = $file; Line = $number; Text = $line.Trim() } }
            }
        }
    }
}
