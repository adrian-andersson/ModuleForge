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

            A test that only uses a changed function through another, without naming it, isn't found. -Affected finds those
            too: from Get-MFFolderItemDetails, every source file that uses a changed one, directly or through others, has its
            tests run as well. Either way, a run of these tests is a quick check while you work, not a replacement for the
            full run.

            Returns the changed files, the files affected by them with -Affected, the test files, and the changed scripts under
            source no test was found for, relative to the project's root. Only those, as a workflow, template or README with
            no test is normal: their tests still run when a test names them, but one without isn't reported.

        .EXAMPLE
            Get-MFChangedTest -ModulePath C:\Projects\MyModule -Since main

            #### DESCRIPTION
            The tests for what's changed since the branch left main. Get-Other has no test, and README.md needs none.

            #### OUTPUT
            ChangedFiles      : {source/functions/Get-Thing.ps1, source/functions/Get-Other.ps1, README.md}
            AffectedFiles     : {}
            TestFiles         : {source/functions/Get-Thing.Tests.ps1}
            Untested          : {source/functions/Get-Other.ps1}

        .EXAMPLE
            Get-MFChangedTest -ModulePath C:\Projects\MyModule -Since main -Affected

            #### DESCRIPTION
            The tests for what's changed, and for everything that uses it, such as Get-Report, which calls Get-Thing.

            #### OUTPUT
            ChangedFiles      : {source/functions/Get-Thing.ps1}
            AffectedFiles     : {source/functions/Get-Report.ps1}
            TestFiles         : {source/functions/Get-Report.Tests.ps1, source/functions/Get-Thing.Tests.ps1}
            Untested          : {}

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
        [string]$Since,
        #The git tree of the project now, when Since is an earlier one. Without it, the files as they are
        [Parameter()]
        [string]$To,
        #Also the tests for every source file that uses a changed one, directly or through others
        [Parameter()]
        [switch]$Affected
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
                if($To){ git diff --name-only --relative $Since $To 2>$null }
                else{
                    git diff --name-only --relative $Since 2>$null
                    git ls-files --others --exclude-standard 2>$null
                }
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

            #The source files that use a changed one, from what each file references. Followed through, as a file that uses
            #one that uses a changed file is affected too
            $affectedFiles = [Collections.Generic.List[string]]::new()
            if($Affected)
            {
                $normalise = { param($path) ("$path" -replace '\\', '/') -replace '^\./', '' }
                $details = try{
                    @(Get-MFFolderItemDetails -Path (Join-Path -Path $ModulePath -ChildPath 'source') -WarningAction SilentlyContinue -ErrorAction Stop)
                }catch{
                    write-warning "Couldn't work out what uses the changed files, so only their own tests are found. $($_.Exception.Message)"
                    @()
                }
                #Each file, with the files that use it
                $links = foreach($item in $details)
                {
                    $user = & $normalise $item.relativePath
                    foreach($dependency in @($item.Dependencies)){ [PSCustomObject]@{ Reference = & $normalise $dependency.ReferenceFile; User = $user } }
                }
                $usedBy = @{}
                foreach($group in @($links | Where-Object Reference | Group-Object -Property Reference)){ $usedBy[$group.Name] = @($group.Group.User | Sort-Object -Unique) }
                $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
                $queue = [Collections.Generic.Queue[string]]::new()
                foreach($file in $changed){ $file = & $normalise $file; if($seen.Add($file)){ $queue.Enqueue($file) } }
                while($queue.Count)
                {
                    $file = $queue.Dequeue()
                    #Hashtable keys ignore case, as paths on Windows and macOS do
                    if(!$usedBy.ContainsKey($file)){ continue }
                    #Only the users not reached before, so each file is queued once. Each list is already unique
                    foreach($user in @($usedBy[$file]).Where({ !$seen.Contains($_) }))
                    {
                        $null = $seen.Add($user)
                        $affectedFiles.Add($user)
                        $queue.Enqueue($user)
                    }
                }
                write-verbose "$($affectedFiles.Count) files use the changed ones: $($affectedFiles -join ', ')"
            }

            $found = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
            $untested = [Collections.Generic.List[string]]::new()
            foreach($file in $changed)
            {
                $file = $file -replace '\\', '/'
                Write-Verbose "Finding tests for $file"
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
                #Only a script under source is a gap. A workflow, template, data file or README without a test is normal
                if(!$hasTest -and $file -like 'source/*' -and $file -match '\.ps1$'){ $untested.Add($file) }
            }
            #An affected file's tests: beside it, or naming it. One with none isn't reported, as it hasn't changed
            foreach($file in $affectedFiles)
            {
                $name = (Split-Path -Path $file -Leaf) -replace '\.ps1$', ''
                $beside = $file -replace '\.ps1$', '.Tests.ps1'
                foreach($test in $tests)
                {
                    if($test.Path -eq $beside -or ($test.Text -and $test.Text.Contains($name, [StringComparison]::OrdinalIgnoreCase))){ $null = $found.Add($test.Path) }
                }
            }

            [PSCustomObject]@{
                ChangedFiles = @($changed | ForEach-Object { $_ -replace '\\', '/' })
                AffectedFiles = @($affectedFiles)
                TestFiles = @($found | Sort-Object)
                Untested = @($untested)
            }
        }finally{
            Pop-Location
        }
    }
}
