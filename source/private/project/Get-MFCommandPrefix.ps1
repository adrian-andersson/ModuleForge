function Get-MFCommandPrefix
{
    <#
        .SYNOPSIS
            Gives a project's command prefix, where it comes from, and the prefix its exported functions share

        .DESCRIPTION
            What's needed before naming a new function:
              Prefix     the prefix callers see, such as ABC in Get-ABCThing. Null when there isn't one
              Kind       how it gets there. Static: written into each function's name, by the FunctionPrefix setting or by
                         hand. Dynamic: added when the module is imported, by the DefaultCommandPrefix setting, so it's never
                         written into a name. Null when there isn't one
              Setting    DefaultCommandPrefix in the settings, which the manifest adds to every exported name when the
                         module is imported, so Get-Thing in source/ is Get-ABCThing to callers. Null when it isn't set
              Shared     the start the exported functions' nouns all share, such as MF in Get-MFProject and Set-MFThing,
                         or Jnl in Get-JnlEntry and Get-Jnl, written into each name by hand. Null when there are fewer
                         than two exported functions, or they don't all share one

            A prefix is the longest start every noun shares that ends where a word does: at the end of the noun, or
            before a capital. So Get-JnlEntry and Get-JnlEditor share Jnl, not JnlE, and a run of capitals can end
            anywhere, so ABCReport and ABXOwner share AB. It's at least 2 characters and starts with a capital, and
            more than half the nouns carry on past it, so Get-Thing and Set-Thing share no prefix, as Thing is the
            whole noun. One with lower-case letters is at most 5 characters, so a word the nouns share, such as Report
            in ReportItem and ReportOwner, isn't taken for one. Exported functions are read from the file names in
            source/functions and source/public, as each file is named for its function.

        .EXAMPLE
            Get-MFCommandPrefix -ModulePath C:\Projects\MyModule

            #### DESCRIPTION
            The prefix of a project whose exported functions are Get-ABCReport and Set-ABCOwner.

            #### OUTPUT
            Prefix    : ABC
            Kind      : Static
            Setting   :
            Shared    : ABC
            Functions : 2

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
        $functionPrefix = "$($config.functionPrefix)".Trim()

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

        #Each name's noun. One name without a Verb-Noun shape means there's no shared prefix
        $nouns = @(foreach($name in $names){ if($name -match '^[A-Za-z]+-(?<noun>.+)$'){ $Matches.noun } })
        $shared = $null
        if($names.Count -ge 2 -and $nouns.Count -eq $names.Count)
        {
            #The start every noun shares
            $common = $nouns[0]
            foreach($noun in $nouns)
            {
                while($common -and !$noun.StartsWith($common, [StringComparison]::Ordinal)){ $common = $common.Substring(0, $common.Length - 1) }
            }
            #The longest part of it that ends a word in every noun, and passes for a prefix. One capital in common is
            #more likely chance than a prefix, as is a start most nouns end at, or a word longer than a prefix
            for($length = $common.Length; $length -ge 2 -and !$shared; $length--)
            {
                $start = $common.Substring(0, $length)
                if($nouns.Where({ $_.Length -gt $length -and $_[$length] -cnotmatch '[A-Z]' }, 'First')){ continue }
                if($start -cnotmatch '^[A-Z]'){ continue }
                if($start -cmatch '[a-z]' -and $length -gt 5){ continue }
                if(@($nouns.Where({ $_.Length -gt $length })).Count * 2 -le $nouns.Count){ continue }
                $shared = $start
            }
        }
        write-verbose "Shared prefix: $(if($shared){ $shared }else{ 'none' }). Setting: $(if($setting){ $setting }else{ 'not set' })"

        $static = if($functionPrefix){ $functionPrefix }else{ $shared }
        [PSCustomObject][ordered]@{
            Prefix    = $(if($setting){ $setting }else{ $static })
            Kind      = $(if($setting){ 'Dynamic' }elseif($static){ 'Static' })
            Setting   = $(if($setting){ $setting })
            Shared    = $shared
            Functions = $names.Count
        }
    }
}
