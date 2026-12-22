#A real git repository for a test, built in one git fast-import rather than a git process for each step, which is
#most of the time a test spends on a repository, on Windows above all. Dot-source it, then call New-MFTestGitRepo.
#
#-History is the commits, oldest first, each a hashtable of:
#  Message  the commit message, its subject and any body
#  Branch   the branch it goes on. A new branch starts from the last commit of the branch before it, as git switch -c
#           would. Without it, the commit goes on the branch before it, starting with main
#  Tag      a lightweight tag on the commit, or several
#  Files    @{ 'path' = 'text' } to add or change. Without it, each commit adds fileN.txt, so none is empty
#
#Commits are a minute apart, from 2026-01-01 UTC, so their order never rests on two sharing a second. -Checkout is the
#branch left checked out. Without it, the last branch used. If it has no commits of its own, it's made at the last
#commit of the last branch used, so give it a commit first if that should be earlier. The repository's user is set,
#for a test that commits or merges in it, and -UserName names them, and the author of each commit, for a test that
#reads who made one. The repository is made under the temp folder, not TestDrive, as git makes its object files
#read-only. Its path is returned: remove it in AfterAll with Remove-Item -Recurse -Force.

function New-MFTestGitRepo
{
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification='A test fixture, writing only under the temp folder')]
    param(
        [AllowEmptyCollection()][hashtable[]]$History = @(),
        [string]$Path = (Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath "mfgit-$([guid]::NewGuid().Guid.Substring(0,8))"),
        [string]$Checkout,
        [string]$UserName = 'Test'
    )
    $null = New-Item -ItemType Directory -Path $Path -Force
    $utf8 = [Text.UTF8Encoding]::new($false)
    $stream = [Text.StringBuilder]::new()
    $addData = {
        param([string]$Text)
        $null = $stream.Append("data $($utf8.GetByteCount($Text))`n").Append($Text).Append("`n")
    }
    $tips = @{}
    $branch = 'main'
    $mark = 0
    $time = [DateTimeOffset]::new(2026, 1, 1, 0, 0, 0, [TimeSpan]::Zero).ToUnixTimeSeconds()
    foreach($commit in $History)
    {
        if($commit.Branch -and $commit.Branch -ne $branch)
        {
            if(!$tips.ContainsKey($commit.Branch)){ $tips[$commit.Branch] = $tips[$branch] }
            $branch = $commit.Branch
        }
        $mark++
        $time += 60
        $null = $stream.Append("commit refs/heads/$branch`nmark :$mark`n")
        $null = $stream.Append("author $UserName <test@example.invalid> $time +0000`ncommitter $UserName <test@example.invalid> $time +0000`n")
        #git commit ends a message with a line break, so the log reads the same as from a repository made with it
        & $addData ("$($commit.Message)".TrimEnd() + "`n")
        if($tips[$branch]){ $null = $stream.Append("from :$($tips[$branch])`n") }
        $files = if($commit.Files){ $commit.Files }else{ @{ "file$mark.txt" = "$mark`n" } }
        foreach($file in $files.GetEnumerator())
        {
            $null = $stream.Append("M 100644 inline $($file.Key)`n")
            & $addData $file.Value
        }
        $tips[$branch] = $mark
        foreach($tag in @($commit.Tag)){ if($tag){ $null = $stream.Append("reset refs/tags/$tag`nfrom :$mark`n") } }
    }
    if(!$Checkout){ $Checkout = $branch }
    if(!$tips.ContainsKey($Checkout) -and $tips[$branch]){ $null = $stream.Append("reset refs/heads/$Checkout`nfrom :$($tips[$branch])`n") }

    Push-Location -LiteralPath $Path
    try{
        #Started on the branch to leave checked out, which saves a git process to move HEAD there afterwards: every
        #branch in the history is named in full to fast-import, so none of them rests on it. With no template, as the
        #sample hooks git copies in take a quarter of the time, and no test uses them
        git init --quiet --template= "--initial-branch=$Checkout" 2>$null
        if($LASTEXITCODE){ throw "git init failed in $Path" }
        #Who commits, for a test that commits or merges itself, as a CI runner has no one set. Written to the file, as
        #git config would, to save starting git twice
        [IO.File]::AppendAllText((Join-Path -Path $Path -ChildPath '.git/config'), "[user]`n`tname = $UserName`n`temail = test@example.invalid`n[commit]`n`tgpgsign = false`n")
        #Nothing to import leaves a repository with no commits, which some tests ask for
        if($stream.Length){ Invoke-MFTestGitWithInput -Path $Path -Arguments 'fast-import --quiet' -Text $stream.ToString() }
        if($History.Count){ git reset --quiet --hard }
        if($LASTEXITCODE){ throw "Unable to check out $Checkout in $Path" }
    }finally{
        Pop-Location
    }
    $Path
}

#Changes a repository's tags in one git process, where git tag takes one for each tag made or removed, which is most of
#the time of a test that gives the same repository different tags each time. -Add goes on HEAD, lightweight, as git tag
#would make it. -Remove is the tags to take away first: git doesn't say which there are without another process, so the
#test keeps the list of what it added.
function Update-MFTestGitTag
{
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification='A test fixture, writing only under the temp folder')]
    param(
        [Parameter(Mandatory)][string]$Path,
        [AllowEmptyCollection()][string[]]$Add = @(),
        [AllowEmptyCollection()][string[]]$Remove = @()
    )
    #A tag in both lists is moved to HEAD, as taking it away and making it again would do: git takes one change to a tag
    #in a call, so it's left out of those to take away
    $orders = @($Remove | Where-Object { $_ -and $_ -cnotin $Add } | ForEach-Object { "delete refs/tags/$_" }) + @($Add | Where-Object { $_ } | Select-Object -Unique | ForEach-Object { "update refs/tags/$_ HEAD" })
    if($orders.Count){ Invoke-MFTestGitWithInput -Path $Path -Arguments 'update-ref --stdin' -Text (($orders -join "`n") + "`n") }
}

#Runs git in a repository with text on its input, as bytes with plain line feeds: piped from PowerShell on Windows, each
#line would end with a carriage return too, which git reads as part of a name
function Invoke-MFTestGitWithInput
{
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Arguments, [Parameter(Mandatory)][string]$Text)
    $start = [Diagnostics.ProcessStartInfo]::new('git', $Arguments)
    $start.WorkingDirectory = $Path
    $start.UseShellExecute = $false
    $start.RedirectStandardInput = $true
    $start.RedirectStandardError = $true
    $process = [Diagnostics.Process]::Start($start)
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($Text)
    $process.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
    $process.StandardInput.Close()
    $errorText = $process.StandardError.ReadToEnd()
    $process.WaitForExit()
    if($process.ExitCode){ throw "git $Arguments failed in ${Path}: $errorText" }
}
