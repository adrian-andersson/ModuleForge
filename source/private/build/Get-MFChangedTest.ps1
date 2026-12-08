function Get-MFChangedTest
{
    <#
        .SYNOPSIS
            Finds the test files for the files changed since a commit, for a quicker test run while you work

        .DESCRIPTION
            Lists the files changed since the commit given, including changes not yet committed and new files git doesn't
            ignore, and the test files that go with them, from the folders Invoke-MFPester.ps1 runs tests from:
              a changed test file           itself
              a changed script              the test file beside it, and any test that names it, such as Get-Thing for
                                            Get-Thing.ps1
              any other changed file        any test that names it, such as buildandrelease.yml

            A test that only uses a changed function through another, without naming it, isn't found. So a run of these
            tests is a quick check while you work, not a replacement for the full run.

            Returns the changed files, the test files, and the changed files no test was found for, relative to the
            project's root.

        .EXAMPLE
            Get-MFChangedTest -ModulePath C:\Projects\MyModule -Since main

            #### DESCRIPTION
            The tests for what's changed since the branch left main.

            #### OUTPUT
            ChangedFiles                                     TestFiles                                        Untested
            ------------                                     ---------                                        --------
            {source/functions/Get-Thing.ps1, README.md}      {source/functions/Get-Thing.Tests.ps1}           {README.md}

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The project's root folder
        [Parameter(Mandatory)]
        [string]$ModulePath,
        #The commit, branch or tag the changes are since
        [Parameter(Mandatory)]
        [string]$Since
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
            #Committed, staged and unstaged changes, and new files, relative to the project's root. Deleted files are left out
            $changed = @(
                git diff --name-only --relative $Since 2>$null
                git ls-files --others --exclude-standard 2>$null
            ) | Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Leaf) } | Sort-Object -Unique

            #The test files Invoke-MFPester.ps1 runs: under source, and in a root tests folder
            $testRoots = @(
                Get-ChildItem -LiteralPath (Join-Path -Path $ModulePath -ChildPath 'source') -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -in 'functions','public','private','classes','enums','validationClasses' }
                Get-ChildItem -LiteralPath $ModulePath -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -ieq 'tests' }
            )
            $root = (Get-Item -LiteralPath $ModulePath).FullName
            $tests = @(foreach($testRoot in $testRoots){
                Get-ChildItem -LiteralPath $testRoot.FullName -Recurse -File -Filter '*.Tests.ps1' | ForEach-Object {
                    [PSCustomObject]@{
                        Path = [IO.Path]::GetRelativePath($root, $_.FullName) -replace '\\', '/'
                        Text = Get-Content -LiteralPath $_.FullName -Raw
                    }
                }
            })

            $found = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
            $untested = [Collections.Generic.List[string]]::new()
            foreach($file in $changed)
            {
                $file = $file -replace '\\', '/'
                if($file -match '\.Tests\.ps1$')
                {
                    if($tests.Path -contains $file){ $null = $found.Add($file) }
                    continue
                }
                $leaf = Split-Path -Path $file -Leaf
                #A script's name without .ps1, as tests call the function. Any other file by its full name
                $name = if($leaf -match '\.ps1$'){ $leaf -replace '\.ps1$', '' }else{ $leaf }
                $beside = $file -replace '\.ps1$', '.Tests.ps1'
                $hasTest = $false
                foreach($test in $tests)
                {
                    if($test.Path -eq $beside -or ($test.Text -and $test.Text.Contains($name, [StringComparison]::OrdinalIgnoreCase)))
                    {
                        $null = $found.Add($test.Path)
                        $hasTest = $true
                    }
                }
                if(!$hasTest){ $untested.Add($file) }
            }

            [PSCustomObject]@{
                ChangedFiles = @($changed | ForEach-Object { $_ -replace '\\', '/' })
                TestFiles = @($found | Sort-Object)
                Untested = @($untested)
            }
        }finally{
            Pop-Location
        }
    }
}
