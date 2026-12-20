function Get-MFCommandPrefix
{
    <#
        .SYNOPSIS
            Gives a project's command prefix: the DefaultCommandPrefix setting, and the prefix its exported functions share

        .DESCRIPTION
            Two places a prefix can come from, both needed before naming a new function:
              Setting    DefaultCommandPrefix in the settings, which the manifest adds to every exported name when the
                         module is imported, so Get-Thing in source/ is Get-ABCThing to callers. Null when it isn't set
              Shared     the run of capitals the exported functions' nouns all start with, such as MF in Get-MFProject and
                         Set-MFThing, written into each name by hand. Null when there are fewer than two exported
                         functions, or they don't all share one

            A prefix is the capitals before the noun's first word: MF in MFProject, ABC in ABCReport. A noun with no
            such run, such as Report, means the functions share no prefix. Exported functions are read from the file
            names in source/functions and source/public, as each file is named for its function.

        .EXAMPLE
            Get-MFCommandPrefix -ModulePath C:\Projects\MyModule

            #### DESCRIPTION
            The prefix of a project whose exported functions are Get-ABCReport and Set-ABCOwner.

            #### OUTPUT
            Setting Shared Functions
            ------- ------ ---------
                    ABC            2

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The project's root folder
        [Parameter(Mandatory)]
        [string]$ModulePath,
        #Name of the ModuleForge config file
        [Parameter()]
        [string]$ConfigFile = 'moduleForgeConfig.xml'
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
    }
    process{
        $config = Read-MFProjectConfig -Path (Join-Path -Path $ModulePath -ChildPath $ConfigFile) -ErrorAction Stop
        $setting = "$($config.DefaultCommandPrefix)".Trim()

        $source = Join-Path -Path $ModulePath -ChildPath 'source'
        $names = @(
            foreach($folder in 'functions', 'public')
            {
                $path = Join-Path -Path $source -ChildPath $folder
                if(!(Test-Path -LiteralPath $path)){ continue }
                Get-ChildItem -LiteralPath $path -Recurse -File -Filter '*.ps1' |
                    Where-Object { $_.Name -notlike '*.tests.ps1' -and $_.Name -notlike '*.skip.ps1' } |
                    ForEach-Object { $_.BaseName }
            }
        )
        write-verbose "$($names.Count) exported functions"

        #Each noun's capitals before its first word. One noun without them means there's no shared prefix
        $candidates = @(foreach($name in $names)
        {
            if($name -cmatch '^[A-Za-z]+-([A-Z0-9]+)(?=[A-Z][a-z])'){ $Matches[1] }
        })
        $shared = $null
        if($names.Count -ge 2 -and $candidates.Count -eq $names.Count)
        {
            $shared = $candidates[0]
            foreach($candidate in $candidates)
            {
                while($shared -and !$candidate.StartsWith($shared, [StringComparison]::Ordinal)){ $shared = $shared.Substring(0, $shared.Length - 1) }
            }
            #One capital in common is more likely chance than a prefix
            if($shared.Length -lt 2){ $shared = $null }
        }
        write-verbose "Shared prefix: $(if($shared){ $shared }else{ 'none' }). Setting: $(if($setting){ $setting }else{ 'not set' })"

        [PSCustomObject][ordered]@{
            Setting   = $(if($setting){ $setting })
            Shared    = $shared
            Functions = $names.Count
        }
    }
}
