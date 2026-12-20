function Invoke-MFChildPowerShell
{
    <#
        .SYNOPSIS
            Runs a script in a new PowerShell process, and returns the result it saves

        .DESCRIPTION
            Runs a script in a new pwsh, with no profile, from the folder given, so nothing it loads, such as a module's
            classes, functions dot-sourced by tests, or another version of a module, reaches the calling session.

            The script hands back its result by assigning it to $result, which is saved as JSON and returned as an object.
            A script that throws, or a process that ends without a result, gives an object with an Error property instead,
            with the error, or the end of what the process wrote.

            -OnOutput is given what the process writes as it goes, such as to show progress during a long test run.

        .EXAMPLE
            Invoke-MFChildPowerShell -WorkingDirectory C:\Projects\MyModule -Script '$result = @{ Files = @(Get-ChildItem).Count }'

            #### DESCRIPTION
            Counts the files in C:\Projects\MyModule from a new process.

            #### OUTPUT
            Files
            -----
                9

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The script to run. It sets $result to what it returns
        [Parameter(Mandatory)]
        [string]$Script,
        #The folder to run it from
        [Parameter(Mandatory)]
        [string]$WorkingDirectory,
        #Called with each line the process writes, as it writes it, and the time since it started. Called with no line
        #at least once a second while the process is quiet, so the caller can show the time going by
        [Parameter()]
        [scriptblock]$OnOutput
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
    }
    process{
        $pwsh = (Get-Process -Id $PID).Path
        $id = [guid]::NewGuid().Guid
        $scriptFile = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath "mfChild-$id.ps1"
        $resultFile = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath "mfChild-$id.json"
        $wrapper = @(
            'param([string]$ResultFile, [string]$WorkingDirectory)'
            '$ErrorActionPreference = ''Stop'''
            'Set-Location -LiteralPath $WorkingDirectory'
            '$result = $null'
            'try{'
            $Script
            '}catch{'
            '    $result = @{ Error = "$_" }'
            '}'
            'ConvertTo-Json -InputObject $result -Depth 6 | Set-Content -LiteralPath $ResultFile -Encoding utf8'
        ) -join "`n"
        $process = $null
        try{
            Set-Content -LiteralPath $scriptFile -Value $wrapper -Encoding utf8
            write-verbose "Running in a new process, from $WorkingDirectory"
            $startInfo = [Diagnostics.ProcessStartInfo]::new($pwsh)
            foreach($argument in @('-NoProfile', '-NonInteractive', '-File', $scriptFile, '-ResultFile', $resultFile, '-WorkingDirectory', $WorkingDirectory)){ $startInfo.ArgumentList.Add($argument) }
            $startInfo.UseShellExecute = $false
            $startInfo.RedirectStandardOutput = $true
            $startInfo.RedirectStandardError = $true
            $startInfo.StandardOutputEncoding = [Console]::OutputEncoding
            $startInfo.StandardErrorEncoding = [Console]::OutputEncoding
            $stopwatch = [Diagnostics.Stopwatch]::StartNew()
            $process = [Diagnostics.Process]::Start($startInfo)
            #Errors read in the background, so a full error stream can't stall the process while its output is read
            $errorRead = $process.StandardError.ReadToEndAsync()
            #The output read a line at a time as it's written, and handed on, with a call at least once a second while it's quiet
            $lastLines = [Collections.Generic.Queue[string]]::new()
            $lineRead = $process.StandardOutput.ReadLineAsync()
            while($true)
            {
                if($lineRead.Wait(1000))
                {
                    $line = $lineRead.Result
                    if($null -eq $line){ break }
                    #Without colour codes, as a script writing to the console may add them
                    $line = $line -replace "\x1b\[[0-9;?]*[A-Za-z]", ''
                    $lastLines.Enqueue($line)
                    if($lastLines.Count -gt 5){ $null = $lastLines.Dequeue() }
                    if($OnOutput){ & $OnOutput $line $stopwatch.Elapsed }
                    $lineRead = $process.StandardOutput.ReadLineAsync()
                }elseif($OnOutput){
                    & $OnOutput $null $stopwatch.Elapsed
                }
            }
            $process.WaitForExit()
            if(Test-Path -LiteralPath $resultFile)
            {
                Get-Content -LiteralPath $resultFile -Raw | ConvertFrom-Json
            }else{
                $tail = @($lastLines) + @("$($errorRead.Result)" -split '\r?\n' | Where-Object { $_.Trim() } | Select-Object -Last 5)
                [PSCustomObject]@{ Error = "The process ended without a result: $(($tail | Select-Object -Last 5) -join ' ')" }
            }
        }finally{
            #Stopped with Ctrl+C, the process is ended too, rather than left running the tests
            if($process -and !$process.HasExited){ $process.Kill($true) }
            if($process){ $process.Dispose() }
            #Clean-up of temporary files, which may not have been written if the process didn't start
            Remove-Item -LiteralPath $scriptFile, $resultFile -ErrorAction Ignore
        }
    }
}
