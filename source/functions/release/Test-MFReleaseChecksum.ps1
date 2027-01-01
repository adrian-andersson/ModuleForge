function Test-MFReleaseChecksum
{

    <#
        .SYNOPSIS
            Checks an installed module against the SHA256 checksums in its release notes, before it's published to PSGallery.

        .DESCRIPTION
            Build and Release writes the SHA256 of the module's .psd1, .psm1 and any other script beside them, as they are
            inside the package, at the end of each GitHub release's notes, under SHA256 Checksums. The PSGallery Release
            workflow installs that release from GitHub Packages, then runs this before Publish-PSResource. A publish to
            PSGallery can only be unlisted, never taken back, so it stops when the installed module isn't the one the
            release recorded.

            It finds the installed module by its exact version, prerelease label included, as a runner can have other
            copies of it, and gives the folder to publish. Each of these is a problem:
              - no installed copy at that version, or more than one
              - the release notes have no checksum for the .psd1, the .psm1, or the .Types.ps1 and .Main.ps1 that the .psm1
                of a module with validators loads, or two different ones for any file
              - an installed file whose SHA256 isn't the one in the release notes, or that is missing

            Manifests are read as data, so nothing in them runs.

        .EXAMPLE
            $notes = gh release view v1.2.0 --json body --jq .body
            $check = Test-MFReleaseChecksum -ModuleName MyModule -Version v1.2.0 -ReleaseNotes ($notes -join "`n") -FailOnProblem
            Publish-PSResource -Repository PSGallery -Path $check.ModuleBase -ApiKey $env:PSGALLERY_KEY

            Publishes MyModule 1.2.0 only when the installed copy is the one release v1.2.0 recorded.

        .OUTPUTS
            [PSCustomObject] - Passed, ModuleBase, the folder to publish, Files, each with its Expected and Actual SHA256, and Problems

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The module's name, as moduleForgeConfig.xml has it
        [Parameter(Mandatory)]
        [string]$ModuleName,
        #The version to check, such as 1.2.0-prev003, with or without the tag's leading v
        [Parameter(Mandatory)]
        [string]$Version,
        #The release's notes, as gh release view gives them
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$ReleaseNotes,
        #The folders to look for the module in, each holding module folders. Defaults to PSModulePath
        [Parameter()]
        [string[]]$ModulePath = @($env:PSModulePath -split [IO.Path]::PathSeparator | Where-Object { $_ }),
        #Throw when there are problems, naming each
        [Parameter()]
        [switch]$FailOnProblem
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
    }
    process{
        $semver = [semver]($Version -replace '^v', '')
        $problems = [Collections.Generic.List[string]]::new()

        #Every installed copy at this exact version: Major.Minor.Patch from ModuleVersion, and the prerelease label
        $copies = foreach($root in $ModulePath)
        {
            foreach($moduleFolder in Get-ChildItem -LiteralPath $root -Directory -ErrorAction Ignore | Where-Object { $_.Name -ieq $ModuleName })
            {
                foreach($manifest in Get-ChildItem -LiteralPath $moduleFolder.FullName -Filter '*.psd1' -File -Recurse -Depth 1 -ErrorAction Ignore | Where-Object { $_.BaseName -ieq $ModuleName })
                {
                    try{
                        $data = Import-PowerShellDataFile -LiteralPath $manifest.FullName -ErrorAction Stop
                    }catch{
                        Write-Verbose "Skipping $($manifest.FullName), which isn't a manifest this can read: $($_.Exception.Message)"
                        continue
                    }
                    $moduleVersion = $data.ModuleVersion -as [version]
                    if(!$moduleVersion){ continue }
                    $sameVersion = $moduleVersion.Major -eq $semver.Major -and $moduleVersion.Minor -eq $semver.Minor -and $moduleVersion.Build -eq $semver.Patch
                    if($sameVersion -and "$($data.PrivateData.PSData.Prerelease)" -eq "$($semver.PreReleaseLabel)")
                    {
                        $manifest.Directory.FullName
                    }
                }
            }
        }
        $copies = @($copies | Select-Object -Unique)
        $moduleBase = $null
        if($copies.Count -eq 0)
        {
            $problems.Add("No installed $ModuleName at $semver, in $($ModulePath -join ', ')")
        }elseif($copies.Count -gt 1){
            $problems.Add("$($copies.Count) installed copies of $ModuleName at $semver, so which to publish isn't clear: $($copies -join ', ')")
        }else{
            $moduleBase = $copies[0]
        }

        #Beside those two, every script the notes have a checksum for, and the two that hold the code of a module with
        #validators, whether the notes have one or not, as the .psm1 alone then says nothing about the code. Any other
        #script isn't a problem, as releases from before ModuleForge 1.7 recorded only the .psd1 and .psm1
        $scriptPattern = '(?im)^[ \t]*(' + [regex]::Escape($ModuleName) + '\.[A-Za-z0-9_-]+\.ps1):'
        $scripts = @(
            [regex]::Matches($ReleaseNotes, $scriptPattern) | ForEach-Object { $_.Groups[1].Value }
            if($moduleBase){ (Get-ChildItem -LiteralPath $moduleBase -File | Where-Object { $_.Name -in "$ModuleName.Types.ps1", "$ModuleName.Main.ps1" }).Name }
        ) | Where-Object { $_ } | Sort-Object -Unique
        $files = foreach($fileName in @("$ModuleName.psd1", "$ModuleName.psm1") + @($scripts))
        {
            Write-Verbose "Checking $fileName against the release notes"
            #Each checksum is on a line of its own, as Build and Release writes it: MyModule.psd1: <SHA256>
            $pattern = '(?im)^[ \t]*' + [regex]::Escape($fileName) + ':[ \t]*([0-9a-f]{64})[ \t]*$'
            $recorded = @([regex]::Matches($ReleaseNotes, $pattern) | ForEach-Object { $_.Groups[1].Value.ToLower() } | Select-Object -Unique)
            $expected = $null
            if($recorded.Count -eq 0)
            {
                $problems.Add("The release notes have no SHA256 checksum for $fileName")
            }elseif($recorded.Count -gt 1){
                $problems.Add("The release notes have $($recorded.Count) different SHA256 checksums for $fileName, so which is right isn't clear")
            }else{
                $expected = $recorded[0]
            }
            $actual = $null
            if($moduleBase)
            {
                $file = Get-ChildItem -LiteralPath $moduleBase -File | Where-Object { $_.Name -ieq $fileName } | Select-Object -First 1
                if($file)
                {
                    $actual = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLower()
                }else{
                    $problems.Add("$fileName isn't in $moduleBase")
                }
            }
            if($expected -and $actual -and $expected -ne $actual)
            {
                $problems.Add("$fileName has SHA256 $actual, but the release notes have $expected")
            }
            [PSCustomObject]@{
                File = $fileName
                Expected = $expected
                Actual = $actual
                Matched = [bool]($expected -and $actual -and $expected -eq $actual)
            }
        }

        $result = [PSCustomObject]@{
            Passed = $problems.Count -eq 0
            ModuleBase = $moduleBase
            Files = @($files)
            Problems = @($problems)
        }
        if($FailOnProblem -and !$result.Passed)
        {
            throw "$ModuleName $semver doesn't match its release, so nothing was published:`n$($problems -join "`n")"
        }
        $result
    }
}
