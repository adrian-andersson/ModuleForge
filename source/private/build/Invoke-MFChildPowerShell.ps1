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
        [string]$WorkingDirectory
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
        try{
            Set-Content -LiteralPath $scriptFile -Value $wrapper -Encoding utf8
            write-verbose "Running in a new process, from $WorkingDirectory"
            $output = & $pwsh -NoProfile -NonInteractive -File $scriptFile -ResultFile $resultFile -WorkingDirectory $WorkingDirectory 2>&1
            if(Test-Path -LiteralPath $resultFile)
            {
                Get-Content -LiteralPath $resultFile -Raw | ConvertFrom-Json
            }else{
                [PSCustomObject]@{ Error = "The process ended without a result: $((@($output) | Select-Object -Last 5) -join ' ')" }
            }
        }finally{
            Remove-Item -LiteralPath $scriptFile, $resultFile -ErrorAction Ignore
        }
    }
}
