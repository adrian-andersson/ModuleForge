using namespace System.Management.Automation.Language

#Code that runs on the project's MinimumPsVersion, but was written for an older version, where the minimum has a better
#way: faster, correct in more cases, or less code. Each rule reads MinimumPsVersion from the project's
#moduleForgeConfig.xml, and stays quiet for a file outside a project, or a project that targets a version without the
#better way. A project with the CLM rule set, PSScriptAnalyzer/clm.psd1, gets no suggestion that Constrained Language
#Mode forbids, such as [PSCustomObject]@{} or ::new(), so the two sets never give opposite advice on the same line

#Each project's facts, by its moduleForgeConfig.xml and when that last changed
$script:MFModernizeProject = @{}

function Get-MFModernizeProject
{
    #The MinimumPsVersion and CLM rule set of the project a file is in, from the nearest moduleForgeConfig.xml above it
    [CmdletBinding()]
    PARAM([string]$Path)
    if(!$Path){ return }
    $folder = Split-Path -Path $Path -Parent
    while($folder)
    {
        $config = Get-ChildItem -LiteralPath $folder -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -ieq 'moduleForgeConfig.xml' } | Select-Object -First 1
        if($config)
        {
            $key = "$($config.FullName)|$($config.LastWriteTimeUtc.Ticks)"
            if(!$script:MFModernizeProject.ContainsKey($key))
            {
                $minimum = $null
                $raw = try
                {
                    "$((Import-Clixml -LiteralPath $config.FullName -ErrorAction Stop).MinimumPsVersion)"
                }
                catch
                {
                    Write-Warning "Modernize can't read $($config.FullName), so it checks nothing in this project: $($_.Exception.Message)"
                }
                #A [version] needs a minor version, so 7 is read as 7.0
                foreach($text in $raw, "$raw.0")
                {
                    if(!$minimum){ $null = [version]::TryParse($text, [ref]$minimum) }
                }
                $rulesFolder = Join-Path -Path $folder -ChildPath 'PSScriptAnalyzer'
                $clm = [bool](Get-ChildItem -LiteralPath $rulesFolder -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -ieq 'clm.psd1' })
                $script:MFModernizeProject[$key] = [PSCustomObject]@{ Minimum = $minimum; Clm = $clm }
            }
            return $script:MFModernizeProject[$key]
        }
        $parent = Split-Path -Path $folder -Parent
        if($parent -eq $folder){ return }
        $folder = $parent
    }
}

function Test-MFModernizeApplicable
{
    #Whether a rule's better way is open to the project: its minimum has it, and CLM doesn't forbid it
    [CmdletBinding()]
    [OutputType([bool])]
    PARAM($Project,[version]$Since,[switch]$ClmForbids)
    $Project -and $Project.Minimum -and $Project.Minimum -ge $Since -and !($ClmForbids -and $Project.Clm)
}

function Get-MFModernizeArgument
{
    #A command's arguments: Named, keyed by parameter name, with $true for a switch, and Positional, in order.
    #-WithValue names the parameters that take the next element as their value
    [CmdletBinding()]
    [OutputType([hashtable])]
    PARAM([Parameter(Mandatory)][CommandAst]$Command,[string[]]$WithValue = @())
    $named = @{}
    $positional = [System.Collections.Generic.List[Ast]]::new()
    $elements = $Command.CommandElements
    for($i = 1; $i -lt $elements.Count; $i++)
    {
        $element = $elements[$i]
        if($element -is [CommandParameterAst])
        {
            if($element.Argument)
            {
                $named[$element.ParameterName] = $element.Argument
            }elseif($element.ParameterName -in $WithValue -and ($i + 1) -lt $elements.Count){
                $i++
                $named[$element.ParameterName] = $elements[$i]
            }else{
                $named[$element.ParameterName] = $true
            }
        }else{
            $positional.Add($element)
        }
    }
    @{ Named = $named; Positional = $positional.ToArray() }
}

function Get-MFModernizeNewObject
{
    #Each New-Object with a type named as text, with the type's name and its arguments
    [CmdletBinding()]
    PARAM([Parameter(Mandatory)][Ast]$Ast)
    foreach($command in $Ast.FindAll({ $args[0] -is [CommandAst] -and $args[0].GetCommandName() -eq 'New-Object' }, $true))
    {
        $arguments = Get-MFModernizeArgument -Command $command -WithValue 'TypeName','ArgumentList','Property','ComObject'
        $named = $arguments.Named
        $positional = @($arguments.Positional)
        $typeAst = if($named.ContainsKey('TypeName')){ $named.TypeName }else{ $positional | Select-Object -First 1 }
        if($named.ContainsKey('ComObject') -or $typeAst -isnot [StringConstantExpressionAst]){ continue }
        $argumentAst = if($named.ContainsKey('ArgumentList')){ $named.ArgumentList }elseif(!$named.ContainsKey('TypeName')){ $positional | Select-Object -Skip 1 -First 1 }else{ $positional | Select-Object -First 1 }
        [PSCustomObject]@{
            Command = $command
            Type = $typeAst.Value
            Arguments = if($argumentAst){ $argumentAst.Extent.Text }else{ '' }
            Property = $named.ContainsKey('Property')
        }
    }
}

function New-MFModernizeRecord
{
    #One finding
    [CmdletBinding()]
    [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord])]
    PARAM([string]$Message,[IScriptExtent]$Extent,[string]$RuleName,[string]$Severity = 'Information')
    [Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord]@{ Message = $Message; Extent = $Extent; RuleName = $RuleName; Severity = $Severity }
}

function Get-MFModernizeVersionSide
{
    #What a side of a comparison reads: Major, Version or Edition, or nothing if it's none of them
    [CmdletBinding()]
    [OutputType([string])]
    PARAM([Ast]$Ast)
    $text = "$($Ast.Extent.Text)"
    if($text -match '(?i)^\$PSVersionTable\.PSVersion\.Major$'){ return 'Major' }
    if($text -match '(?i)^\$PSVersionTable\.PSVersion$'){ return 'Version' }
    if($text -match '(?i)^\$(PSVersionTable\.)?PSEdition$'){ return 'Edition' }
}

function Get-MFModernizeConstant
{
    #A constant's value, also inside a cast such as [version]'7.0', or nothing
    [CmdletBinding()]
    [OutputType([string])]
    PARAM([Ast]$Ast)
    if($Ast -is [ConvertExpressionAst]){ $Ast = $Ast.Child }
    if($Ast -is [ConstantExpressionAst]){ "$($Ast.Value)" }
}

function Measure-MFModernizeVersionCheck
{
    <#
        .SYNOPSIS
            A check of PowerShell's version or edition whose answer the project's MinimumPsVersion already decides.

        .DESCRIPTION
            Such as $PSVersionTable.PSVersion.Major -lt 7 in a project whose minimum is 7.6, or $PSEdition -eq
            'Desktop' when the minimum is 6.0 or later. The check is always true or always false, so the code for the
            other answer never runs: it's dead code, kept, read and tested for versions the module doesn't support.
    #>
    [CmdletBinding()]
    [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
    PARAM(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [ScriptBlockAst]$ScriptBlockAst
    )
    process{
        if($null -ne $ScriptBlockAst.Parent){ return }
        $project = Get-MFModernizeProject -Path $ScriptBlockAst.Extent.File
        if(!(Test-MFModernizeApplicable -Project $project -Since '0.0')){ return }
        $minimum = $project.Minimum
        $flip = @{ lt = 'gt'; gt = 'lt'; le = 'ge'; ge = 'le'; eq = 'eq'; ne = 'ne' }
        foreach($comparison in $ScriptBlockAst.FindAll({ $args[0] -is [BinaryExpressionAst] -and "$($args[0].Operator)" -match '^[IC](eq|ne|lt|le|gt|ge)$' }, $true))
        {
            $op = "$($comparison.Operator)".Substring(1).ToLowerInvariant()
            $side = Get-MFModernizeVersionSide -Ast $comparison.Left
            $constant = Get-MFModernizeConstant -Ast $comparison.Right
            if(!$side)
            {
                $side = Get-MFModernizeVersionSide -Ast $comparison.Right
                $constant = Get-MFModernizeConstant -Ast $comparison.Left
                $op = $flip[$op]
            }
            if(!$side -or $null -eq $constant){ continue }
            #The lowest value the version can have, and the value it's compared with, as numbers that compare
            $low = $null
            $value = $null
            switch($side)
            {
                'Major'
                {
                    $number = 0
                    if([int]::TryParse($constant, [ref]$number)){ $low = $minimum.Major; $value = $number }
                }
                'Version'
                {
                    $version = $null
                    foreach($text in $constant, "$constant.0")
                    {
                        if(!$version){ $null = [version]::TryParse($text, [ref]$version) }
                    }
                    if($version){ $low = $minimum; $value = $version }
                }
                'Edition'
                {
                    #From 6.0 the edition is always Core
                    if($minimum.Major -ge 6 -and $constant -in 'Desktop','Core' -and $op -in 'eq','ne'){ $low = 'Core'; $value = $constant }
                }
            }
            if($null -eq $low){ continue }
            $always = if($side -eq 'Edition')
            {
                ($low -eq $value) -eq ($op -eq 'eq')
            }else{
                switch($op)
                {
                    'lt' { if($low -ge $value){ $false } }
                    'le' { if($low -gt $value){ $false } }
                    'gt' { if($low -gt $value){ $true } }
                    'ge' { if($low -ge $value){ $true } }
                    'eq' { if($low -gt $value){ $false } }
                    'ne' { if($low -gt $value){ $true } }
                }
            }
            if($null -eq $always){ continue }
            $answer = if($always){ 'true' }else{ 'false' }
            New-MFModernizeRecord -Extent $comparison.Extent -RuleName 'Measure-MFModernizeVersionCheck' -Severity 'Warning' -Message "'$($comparison.Extent.Text)' is always $answer, as MinimumPsVersion is $minimum, so the code for the other answer never runs. Remove the check, and any code only older versions need"
        }
    }
}

function Measure-MFModernizePSCustomObject
{
    <#
        .SYNOPSIS
            New-Object PSObject, where [PSCustomObject]@{} does the same.

        .DESCRIPTION
            New-Object builds the object through a cmdlet, and with -Property, a plain hashtable loses the order the
            properties were written in. [PSCustomObject]@{ ... }, from PowerShell 3.0, is faster, and keeps the
            order. Left out in a project with the CLM rule set, which forbids it.
    #>
    [CmdletBinding()]
    [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
    PARAM(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [ScriptBlockAst]$ScriptBlockAst
    )
    process{
        if($null -ne $ScriptBlockAst.Parent){ return }
        if(!(Test-MFModernizeApplicable -Project (Get-MFModernizeProject -Path $ScriptBlockAst.Extent.File) -Since '3.0' -ClmForbids)){ return }
        foreach($item in (Get-MFModernizeNewObject -Ast $ScriptBlockAst))
        {
            if($item.Type -notmatch '(?i)^(System\.Management\.Automation\.)?PS(Custom)?Object$'){ continue }
            New-MFModernizeRecord -Extent $item.Command.Extent -RuleName 'Measure-MFModernizePSCustomObject' -Message "New-Object $($item.Type) builds the object through a cmdlet, and a plain hashtable given to -Property loses the order its properties were written in. [PSCustomObject]@{ ... } is faster, and keeps the order"
        }
    }
}

function Measure-MFModernizeArrayList
{
    <#
        .SYNOPSIS
            A new System.Collections.ArrayList, where a generic List does the job better.

        .DESCRIPTION
            ArrayList holds anything, so a wrong item goes unnoticed, and its Add() returns the new item's index,
            which becomes the function's output unless it's discarded. [System.Collections.Generic.List[T]]::new(),
            from PowerShell 5.0, is typed, and its Add() returns nothing. Reports New-Object, ::new() and casts that
            make one, not a parameter's type, which callers depend on. Left out in a project with the CLM rule set,
            which forbids it.
    #>
    [CmdletBinding()]
    [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
    PARAM(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [ScriptBlockAst]$ScriptBlockAst
    )
    process{
        if($null -ne $ScriptBlockAst.Parent){ return }
        if(!(Test-MFModernizeApplicable -Project (Get-MFModernizeProject -Path $ScriptBlockAst.Extent.File) -Since '5.0' -ClmForbids)){ return }
        $arrayList = '(?i)^(System\.)?Collections\.ArrayList$'
        $made = @(
            (Get-MFModernizeNewObject -Ast $ScriptBlockAst).Where{ $_.Type -match $arrayList }.Command
            $ScriptBlockAst.FindAll({ $args[0] -is [InvokeMemberExpressionAst] -and $args[0].Static -and $args[0].Expression -is [TypeExpressionAst] -and "$($args[0].Member)" -eq 'new' -and $args[0].Expression.TypeName.FullName -match $arrayList }, $true)
            $ScriptBlockAst.FindAll({ $args[0] -is [ConvertExpressionAst] -and $args[0].Type.TypeName.FullName -match $arrayList }, $true)
        ) | Where-Object { $_ } | Sort-Object -Property { $_.Extent.StartOffset }
        foreach($ast in $made)
        {
            New-MFModernizeRecord -Extent $ast.Extent -RuleName 'Measure-MFModernizeArrayList' -Message "'$(($ast.Extent.Text -split "`n")[0].Trim())' makes an ArrayList, which holds any type, and whose Add() returns an index that becomes output unless discarded. [System.Collections.Generic.List[T]]::new() is typed, and its Add() returns nothing"
        }
    }
}

function Measure-MFModernizeNewObject
{
    <#
        .SYNOPSIS
            New-Object for a .NET type, where ::new() calls its constructor directly.

        .DESCRIPTION
            New-Object finds the type and its constructor through a cmdlet each time, many times slower than calling
            the constructor, which adds up in a loop. [Type]::new(arguments), from PowerShell 5.0, calls it
            directly. New-Object PSObject and ArrayList have rules of their own, and COM objects and -Property are
            left alone. Left out in a project with the CLM rule set, which forbids ::new().
    #>
    [CmdletBinding()]
    [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
    PARAM(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [ScriptBlockAst]$ScriptBlockAst
    )
    process{
        if($null -ne $ScriptBlockAst.Parent){ return }
        if(!(Test-MFModernizeApplicable -Project (Get-MFModernizeProject -Path $ScriptBlockAst.Extent.File) -Since '5.0' -ClmForbids)){ return }
        foreach($item in (Get-MFModernizeNewObject -Ast $ScriptBlockAst))
        {
            if($item.Property -or $item.Type -match '(?i)^(System\.Management\.Automation\.)?PS(Custom)?Object$|^(System\.)?Collections\.ArrayList$'){ continue }
            New-MFModernizeRecord -Extent $item.Command.Extent -RuleName 'Measure-MFModernizeNewObject' -Message "New-Object $($item.Type) finds the type and its constructor through a cmdlet, many times slower than calling it, which adds up in a loop. [$($item.Type)]::new($($item.Arguments)) calls the constructor directly"
        }
    }
}

function Measure-MFModernizeJoinPath
{
    <#
        .SYNOPSIS
            Join-Path inside Join-Path, where one Join-Path takes every part.

        .DESCRIPTION
            From PowerShell 6.0, Join-Path takes more than one child path, by position or with
            -AdditionalChildPath, so Join-Path (Join-Path $a $b) $c is Join-Path $a $b $c: one call, read left to
            right. Only the outermost Join-Path is reported, and -Resolve, which checks the path at each step, is
            left alone.
    #>
    [CmdletBinding()]
    [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
    PARAM(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [ScriptBlockAst]$ScriptBlockAst
    )
    process{
        if($null -ne $ScriptBlockAst.Parent){ return }
        if(!(Test-MFModernizeApplicable -Project (Get-MFModernizeProject -Path $ScriptBlockAst.Extent.File) -Since '6.0')){ return }
        #The Join-Path a path argument holds, if that's all it holds
        $innerJoin = {
            param($PathAst)
            if($PathAst -isnot [ParenExpressionAst] -or $PathAst.Pipeline -isnot [PipelineAst]){ return }
            $elements = @($PathAst.Pipeline.PipelineElements)
            if($elements.Count -eq 1 -and $elements[0] -is [CommandAst] -and $elements[0].GetCommandName() -eq 'Join-Path'){ $elements[0] }
        }
        foreach($command in $ScriptBlockAst.FindAll({ $args[0] -is [CommandAst] -and $args[0].GetCommandName() -eq 'Join-Path' }, $true))
        {
            #Inside another Join-Path's path, so that one is reported instead
            $outer = $command.Parent.Parent.Parent
            if($command.Parent.Parent -is [ParenExpressionAst] -and $outer -is [CommandAst] -and $outer.GetCommandName() -eq 'Join-Path'){ continue }
            $arguments = Get-MFModernizeArgument -Command $command -WithValue 'Path','ChildPath','AdditionalChildPath','Credential'
            $pathAst = if($arguments.Named.ContainsKey('Path')){ $arguments.Named.Path }else{ @($arguments.Positional) | Select-Object -First 1 }
            $inner = & $innerJoin $pathAst
            if(!$inner -or $arguments.Named.ContainsKey('Resolve') -or $inner.Extent.Text -match '(?i)\s-Resolve\b'){ continue }
            New-MFModernizeRecord -Extent $command.Extent -RuleName 'Measure-MFModernizeJoinPath' -Message 'Join-Path inside Join-Path builds one path a step at a time. From PowerShell 6.0, Join-Path takes every part in one call, such as Join-Path $a $b $c, or -AdditionalChildPath'
        }
    }
}

function Measure-MFModernizeUseBasicParsing
{
    <#
        .SYNOPSIS
            Invoke-WebRequest -UseBasicParsing, which does nothing from PowerShell 6.0.

        .DESCRIPTION
            Windows PowerShell parsed a page with Internet Explorer unless -UseBasicParsing said not to. From
            PowerShell 6.0 every request is parsed the basic way, and the switch is kept only so old scripts run, so
            it can go.
    #>
    [CmdletBinding()]
    [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
    PARAM(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [ScriptBlockAst]$ScriptBlockAst
    )
    process{
        if($null -ne $ScriptBlockAst.Parent){ return }
        if(!(Test-MFModernizeApplicable -Project (Get-MFModernizeProject -Path $ScriptBlockAst.Extent.File) -Since '6.0')){ return }
        foreach($command in $ScriptBlockAst.FindAll({ $args[0] -is [CommandAst] -and $args[0].GetCommandName() -in 'Invoke-WebRequest','iwr' }, $true))
        {
            $switch = $command.CommandElements | Where-Object { $_ -is [CommandParameterAst] -and $_.ParameterName -eq 'UseBasicParsing' } | Select-Object -First 1
            if(!$switch){ continue }
            New-MFModernizeRecord -Extent $switch.Extent -RuleName 'Measure-MFModernizeUseBasicParsing' -Message '-UseBasicParsing does nothing from PowerShell 6.0, where every request is parsed this way, so it can go'
        }
    }
}

function Measure-MFModernizePlatformCheck
{
    <#
        .SYNOPSIS
            [Environment]::OSVersion.Platform, where $IsWindows, $IsLinux and $IsMacOS say which platform this is.

        .DESCRIPTION
            OSVersion.Platform gives Win32NT or Unix, so it can't tell Linux from macOS, and the check reads as a
            string comparison. $IsWindows, $IsLinux and $IsMacOS, from PowerShell 6.0, say it directly.
    #>
    [CmdletBinding()]
    [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
    PARAM(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [ScriptBlockAst]$ScriptBlockAst
    )
    process{
        if($null -ne $ScriptBlockAst.Parent){ return }
        if(!(Test-MFModernizeApplicable -Project (Get-MFModernizeProject -Path $ScriptBlockAst.Extent.File) -Since '6.0')){ return }
        foreach($member in $ScriptBlockAst.FindAll({ $args[0] -is [MemberExpressionAst] -and $args[0].Extent.Text -match '(?i)^\[(System\.)?Environment\]::OSVersion\.Platform$' }, $true))
        {
            New-MFModernizeRecord -Extent $member.Extent -RuleName 'Measure-MFModernizePlatformCheck' -Message '[Environment]::OSVersion.Platform gives Win32NT or Unix, so it can''t tell Linux from macOS. $IsWindows, $IsLinux and $IsMacOS, from PowerShell 6.0, say which platform this is directly'
        }
    }
}

Export-ModuleMember -Function Measure-*
