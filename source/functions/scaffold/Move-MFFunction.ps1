function Move-MFFunction
{
    <#
        .SYNOPSIS
            Moves a function, class, enum or validation attribute to another subfolder, with the tests beside it

        .DESCRIPTION
            Finds the file by the name of what's in it, and moves it with git, so its history follows. Tests beside it go too.
            Tests in the project's tests folder stay, as they find the function by name. A subfolder left empty is removed.

            Subfolders only group files for people: the build, .mfignore and the tests find them by name, so nothing else has to
            change. What a move can break is a path to the file, so each one in the project comes back as a Check, for you to
            change.

            -Type moves a function between the exported folder and source/private. That changes what the module exports, so it
            needs -Force.

            Nothing is committed. -WhatIf gives the same list, and moves nothing.

        .EXAMPLE
            Move-MFFunction -Name Get-Report -Folder reports

            #### DESCRIPTION
            Moves Get-Report, and its test, into the reports subfolder of the folder it's in. Makes reports if it isn't there.

            #### OUTPUT
            Action File                                     Line Detail
            ------ ----                                     ---- ------
            Move   source/functions/Get-Report.ps1               to source/functions/reports/Get-Report.ps1
            Move   source/functions/Get-Report.Tests.ps1         to source/functions/reports/Get-Report.Tests.ps1
            Check  README.md                                  12 Has a path to it: See source/functions/Get-Report.ps1

        .EXAMPLE
            Get-ChildItem source/private -File -Filter *Report*.ps1 | Move-MFFunction -Folder reports

            #### DESCRIPTION
            Moves every file at the top of source/private with Report in its name. Test files are passed over, as each goes with
            its function.

        .EXAMPLE
            Move-MFFunction -Name Get-Report -Type Private -Force

            #### DESCRIPTION
            Stops exporting Get-Report, and keeps it in the same subfolder. A breaking change, when a release has had it.

        .EXAMPLE
            Move-MFFunction -Name Get-Report -Folder .

            #### DESCRIPTION
            Moves it out of its subfolder, to the top of the folder it's in, such as source/functions.

        .OUTPUTS
            [PSCustomObject] - One for each thing done or to do: Action, which is Move or Check; File, from the project's root, and
            as it was for a Move; Line, for a Check; and Detail

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([PSCustomObject])]
    PARAM(
        #The function, class, enum or validation attribute. A file name, such as Get-Thing.ps1, is read as its name, so files
        #from Get-ChildItem can be piped in
        [Parameter(Mandatory, Position = 0, ValueFromPipelineByPropertyName)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,
        #The subfolder to move it to, such as reports, under the folder for its type. A full stop is the top of that folder.
        #Needed unless -Type is given, which keeps the subfolder it has
        [Parameter(Position = 1)]
        [ValidatePattern('^[\w.-]+([\\/][\w.-]+)*$')]
        [string]$Folder,
        #Functions, also called Public, to export the function, or Private to stop exporting it. Needs -Force
        [Parameter()]
        [ValidateSet('Functions', 'Public', 'Private')]
        [string]$Type,
        #Root path of the module. Uses the current working directory by default
        [Parameter()]
        [Alias('Path')]
        [string]$ModulePath = $(Get-Location).Path,
        #Change whether the function is exported, with -Type
        [Parameter()]
        [switch]$Force
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        Write-Verbose "===========Executing $($MyInvocation.InvocationName)==========="
        if(!$Folder -and !$Type){ throw 'Say where to move it, with -Folder, such as -Folder reports, or -Type' }
        $parts = @($Folder -split '[\\/]')
        #So the file can't end up outside its type's folder
        if($Folder -ne '.' -and ($parts -contains '..' -or $parts -contains '.'))
        {
            throw "-Folder is a subfolder, such as reports, or a full stop for the top of the folder it's in, so it can't contain . or .. ('$Folder')"
        }
        $root = Get-MFProjectRoot -ModulePath $ModulePath
        $config = Read-MFProjectConfig -Path (Join-Path -Path $root -ChildPath 'moduleForgeConfig.xml')
    }
    process{
        if($Name -like '*.Tests.ps1')
        {
            Write-Verbose "Passing over $Name, as a test goes with its function"
            return
        }
        $found = Resolve-MFNameDefinition -Root $root -Name ($Name -replace '\.ps1$', '') -Prefix "$($config.functionPrefix)".Trim()
        $isExported = $found.Folder -in 'functions', 'public'

        #source/<its type's folder>/<the subfolder it has>
        $typeFolder = $found.Folder
        $subfolder = (Split-Path -Path $found.File -Parent).Replace('\', '/') -replace "^source/$typeFolder/?", ''
        if($Folder){ $subfolder = if($Folder -ne '.'){ $parts -join '/' } }
        if($Type -and !$isExported -and $found.Folder -ne 'private')
        {
            throw "-Type is only for functions, and $($found.Name) is in source/$($found.Folder)"
        }
        if($Type -and $isExported -ne ($Type -ne 'Private'))
        {
            $typeFolder = if($Type -eq 'Private'){ 'private' }elseif($config.preferredPublicFolder){ "$($config.preferredPublicFolder)".ToLowerInvariant() }else{ 'functions' }
            if(!$Force)
            {
                $effect = if($isExported){ 'stops the module exporting it, which breaks whoever calls it' }else{ 'exports it, so it becomes part of what the module offers' }
                throw "Moving $($found.Name) to source/$typeFolder $effect. Use -Force if that's what you want"
            }
        }
        $target = @('source'; $typeFolder; if($subfolder){ $subfolder }) -join '/'
        $current = (Split-Path -Path $found.File -Parent).Replace('\', '/')
        if($target -ceq $current)
        {
            Write-Warning "$($found.Name) is in $target already"
            return
        }

        $base = [IO.Path]::GetFileNameWithoutExtension($found.File)
        $escaped = [regex]::Escape($base)
        $tests = @(Get-ChildItem -LiteralPath (Split-Path -Path $found.Path -Parent) -File | Where-Object { $_.Name -match "^$escaped(\.[\w-]+)*\.Tests\.ps1$" })
        $moves = foreach($fileName in @("$base.ps1"; $tests.ForEach({ $_.Name }))){ [PSCustomObject]@{ From = "$current/$fileName"; To = "$target/$fileName" } }
        foreach($move in $moves)
        {
            if(Test-Path -LiteralPath (Join-Path -Path $root -ChildPath $move.To)){ throw "$($move.To) is there already, so $($move.From) can't move to it" }
        }

        #Read before anything moves, so -WhatIf gives the same list
        $newPath = @{}
        foreach($move in $moves){ $newPath[$move.From] = $move.To }
        $checks = @(
            Find-MFTextReference -Root $root -Pattern "(?:[\\/]|PSScriptRoot.*)$escaped(?:\.Tests)?\.ps1\b" | Select-Object -Property *, @{ n = 'Reason'; e = { 'Has a path to it' } }
            #The build puts functions in one file, so only a test's own folder matters
            foreach($test in $tests)
            {
                Find-MFTextReference -Root $root -Pattern 'PSScriptRoot[^#]*\.\.|PSScriptRoot[\\/]|(Split-Path|Join-Path)[^#|;]*PSScriptRoot' -Only "$current/$($test.Name)" | Select-Object -Property *, @{ n = 'Reason'; e = { "Uses the test's own folder" } }
            }
        ) | Sort-Object -Property File, Line -Unique

        if($PSCmdlet.ShouldProcess($found.File, "Move to $target"))
        {
            foreach($move in $moves){ Move-MFSourceFile -Root $root -File $move.From -Destination $move.To }
        }
        foreach($move in $moves){ [PSCustomObject]@{ Action = 'Move'; File = $move.From; Line = $null; Detail = "to $($move.To)" } }
        foreach($check in $checks)
        {
            $file = if($newPath[$check.File]){ $newPath[$check.File] }else{ $check.File }
            [PSCustomObject]@{ Action = 'Check'; File = $file; Line = $check.Line; Detail = "$($check.Reason): $($check.Text)" }
        }
        if($found.Kind -eq 'Class' -and $found.Folder -eq 'classes')
        {
            [PSCustomObject]@{ Action = 'Check'; File = "$target/$base.ps1"; Line = $null; Detail = 'Classes load in the order of their files, so one that uses another has to come after it. Build the module to check' }
        }
    }
}
