function Add-MFBuildDependency
{
    <#
        .SYNOPSIS
            Adds a module's pin to a project's BuildDependencies.psd1, if it isn't there already

        .DESCRIPTION
            For an optional workflow that installs a module the others don't, such as Microsoft.PowerShell.PlatyPS for
            DocsUpdate, so the project only lists what its workflows use.

            The entry goes in before the file's last closing brace, keeping its comments, layout and line endings. A
            module already listed is left as it is, as its pin is the project's. Nothing is written if the file is
            missing, as Install-MFBuildDependencies.ps1 then installs the newest version anyway, or if the result
            wouldn't be a valid data file. Returns whether it added the entry.

        .EXAMPLE
            Add-MFBuildDependency -ModulePath . -Name Microsoft.PowerShell.PlatyPS -Version '[1.0.3, 2.0.0)'

            #### DESCRIPTION
            Pins Microsoft.PowerShell.PlatyPS for the docs update workflow.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([bool])]
    PARAM(
        #Root path of the project
        [Parameter(Mandatory)]
        [string]$ModulePath,
        #The module to pin
        [Parameter(Mandatory)]
        [string]$Name,
        #Its version or NuGet range
        [Parameter(Mandatory)]
        [string]$Version,
        #The repository to install it from
        [Parameter()]
        [string]$Repository = 'PSGallery'
    )
    $path = Join-Path -Path (Resolve-Path -LiteralPath $ModulePath).ProviderPath -ChildPath 'BuildDependencies.psd1'
    if(!(Test-Path -LiteralPath $path -PathType Leaf))
    {
        write-verbose "No BuildDependencies.psd1, so $Name isn't pinned"
        return $false
    }
    try{
        $current = Import-PowerShellDataFile -LiteralPath $path -ErrorAction Stop
    }catch{
        Write-Warning "BuildDependencies.psd1 can't be read, so $Name isn't added to it: $($_.Exception.Message)"
        return $false
    }
    if($current.ContainsKey($Name))
    {
        write-verbose "BuildDependencies.psd1 already pins $Name"
        return $false
    }

    $text = [IO.File]::ReadAllText($path)
    $newline = if($text.Contains("`r`n")){ "`r`n" }else{ "`n" }
    $end = $text.LastIndexOf('}')
    if($end -lt 0)
    {
        Write-Warning "BuildDependencies.psd1 has no closing brace, so $Name isn't added to it"
        return $false
    }
    $entry = @(
        "    '$Name' = @{"
        "        version = '$Version'"
        "        repository = '$Repository'"
        '    }'
    ) -join $newline
    #Before the last brace, after whatever ends the last entry, on a line of its own
    $before = $text.Substring(0, $end).TrimEnd()
    $updated = $before + $newline + $entry + $newline + $text.Substring($end)

    $errors = $null
    $null = [System.Management.Automation.Language.Parser]::ParseInput($updated, [ref]$null, [ref]$errors)
    if($errors)
    {
        Write-Warning "Adding $Name would leave BuildDependencies.psd1 unreadable, so it isn't added. Add it by hand: '$Name' = @{ version = '$Version'; repository = '$Repository' }"
        return $false
    }
    if($PSCmdlet.ShouldProcess('BuildDependencies.psd1', "Pin $Name to $Version"))
    {
        #Keep a UTF-8 byte order mark if the file had one, as ReadAllText drops it
        $head = [byte[]]::new(3)
        $stream = [IO.File]::OpenRead($path)
        try{ $null = $stream.Read($head, 0, 3) }finally{ $stream.Dispose() }
        $hasBom = $head[0] -eq 0xEF -and $head[1] -eq 0xBB -and $head[2] -eq 0xBF
        [IO.File]::WriteAllText($path, $updated, [Text.UTF8Encoding]::new($hasBom))
        return $true
    }
    $false
}
