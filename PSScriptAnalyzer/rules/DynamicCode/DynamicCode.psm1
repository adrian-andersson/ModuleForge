using namespace System.Management.Automation.Language

#Code that runs, compiles or rebuilds something it reads at runtime, so what it does depends on what's there when it
#runs rather than on what's written here: it can't be read, linted or tested where it's written, and whoever can change
#what it reads can change what runs. Often deliberate, so each finding is a decision to make visible: suppress it with a
#Justification saying where the input comes from and why it's safe. Invoke-Expression is lint's own rule

#An expression that builds a path, by a command or property that gives one, or text naming a script
$script:MFDynamicPathLike = '(?i)\bJoin-Path\b|\bResolve-Path\b|\bGet-ChildItem\b|\bGet-Item\b|\.FullName\b|\.Path\b|\$PSScriptRoot|\$PSCommandPath|\.ps1\b|\.psm1\b'

function Get-MFDynamicArgument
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

function Test-MFDynamicLiteral
{
    #Whether an argument is text written in the code, with nothing substituted into it
    [CmdletBinding()]
    [OutputType([bool])]
    PARAM([Ast]$Ast)
    $Ast -is [StringConstantExpressionAst]
}

function New-MFDynamicRecord
{
    #One finding
    [CmdletBinding()]
    [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord])]
    PARAM([string]$Message,[IScriptExtent]$Extent,[string]$RuleName,[string]$Severity = 'Warning')
    [Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord]@{ Message = $Message; Extent = $Extent; RuleName = $RuleName; Severity = $Severity }
}

function Measure-MFDynamicCodeScriptBlock
{
    <#
        .SYNOPSIS
            A script block made from text at runtime.

        .DESCRIPTION
            [scriptblock]::Create and $ExecutionContext.InvokeCommand.NewScriptBlock turn text into code, so whatever
            the text holds runs, and the code can't be read, linted or tested where it's written. Pass a script block
            or call a function instead. Text written in the code, with nothing substituted, is left alone.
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
        $creates = $ScriptBlockAst.FindAll({
            $args[0] -is [InvokeMemberExpressionAst] -and $args[0].Extent.Text -match '(?i)^\[(System\.Management\.Automation\.)?scriptblock\]::Create\s*\(|\.InvokeCommand\.NewScriptBlock\s*\('
        }, $true)
        foreach($create in $creates)
        {
            $arguments = @($create.Arguments | Where-Object { $_ })
            if($arguments.Count -eq 1 -and (Test-MFDynamicLiteral -Ast $arguments[0])){ continue }
            New-MFDynamicRecord -Extent $create.Extent -RuleName 'Measure-MFDynamicCodeScriptBlock' -Message "'$(($create.Extent.Text -split "`n")[0].Trim())' makes code from text at runtime, so whatever the text holds runs, and it can't be read, linted or tested where it's written. Pass a script block or call a function instead, or, if the text is the module's own, say so in a suppression's Justification"
        }
    }
}

function Measure-MFDynamicCodePath
{
    <#
        .SYNOPSIS
            & or . on a script whose path is built at runtime.

        .DESCRIPTION
            Running or dot-sourcing a path built at runtime, such as & (Join-Path $root 'scripts/Setup.ps1') or a
            variable holding one, runs whatever file is at that path when it runs, with the caller's rights, and
            dot-sourcing it puts its variables and functions into the caller's scope. If that isn't the point, call a
            function from the module instead. If running the file is the point, as with a plugin or the project's own
            script, suppress it with a Justification saying so and who controls the folder, rather than changing the
            function's interface only to clear the finding.
            A variable is only counted when it's assigned a path, such as from Join-Path or .FullName, in the same
            function, and never a script block, so & $scriptBlock is left alone.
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
        foreach($command in $ScriptBlockAst.FindAll({ $args[0] -is [CommandAst] -and "$($args[0].InvocationOperator)" -in 'Dot','Ampersand' }, $true))
        {
            $target = $command.CommandElements[0]
            $built = $false
            if($target -is [ExpandableStringExpressionAst] -or $target -is [ParenExpressionAst] -or $target -is [BinaryExpressionAst])
            {
                $built = $target.Extent.Text -match $script:MFDynamicPathLike
            }
            elseif($target -is [VariableExpressionAst])
            {
                $name = [regex]::Escape($target.VariablePath.UserPath)
                #The function it's in, or the file, as the scope its assignments are in
                $scope = $command.Parent
                while($scope -and $scope -isnot [FunctionDefinitionAst]){ $scope = $scope.Parent }
                if(!$scope){ $scope = $ScriptBlockAst }
                $assigned = @($scope.FindAll({ $args[0] -is [AssignmentStatementAst] -and $args[0].Left.Extent.Text -match "(?i)^(\[[^\]]+\])?\`$$name$" }, $true))
                $isBlock = @($assigned | Where-Object { $_.Right.Extent.Text.TrimStart() -match '(?i)^\{|^\[scriptblock\]|::Create|NewScriptBlock|^\(?\s*Get-Command\b' }).Count -gt 0
                $isPath = @($assigned | Where-Object { $_.Right.Extent.Text -match $script:MFDynamicPathLike }).Count -gt 0
                $built = $isPath -and !$isBlock
            }
            if(!$built){ continue }
            $how = if("$($command.InvocationOperator)" -eq 'Dot'){ 'Dot-sources' }else{ 'Runs' }
            New-MFDynamicRecord -Extent $command.Extent -RuleName 'Measure-MFDynamicCodePath' -Message "$how '$($target.Extent.Text)', a path built at runtime, so whatever file is there when it runs is what runs, with the caller's rights. If that isn't the point, call a function from the module instead. If running the file is the point, as with a plugin or the project's own script, suppress Measure-MFDynamicCodePath with a Justification saying so and who controls the folder, rather than changing the function's interface only to clear this"
        }
    }
}

function Measure-MFDynamicCodeAddType
{
    <#
        .SYNOPSIS
            Add-Type compiling code that isn't written in the file.

        .DESCRIPTION
            Add-Type -TypeDefinition and -MemberDefinition compile C# into the session, which can then do anything
            .NET can. Given a variable, or text with values substituted in, what's compiled depends on what's there at
            runtime, and the code can't be reviewed where it's written. Keep the C# as literal text in the file, or
            ship it compiled in the module's bin folder. Literal text, a here-string included, is left alone.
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
        foreach($command in $ScriptBlockAst.FindAll({ $args[0] -is [CommandAst] -and $args[0].GetCommandName() -eq 'Add-Type' }, $true))
        {
            $arguments = Get-MFDynamicArgument -Command $command -WithValue 'TypeDefinition','MemberDefinition','Name','Namespace','UsingNamespace','Language','ReferencedAssemblies','OutputAssembly','OutputType','Path','LiteralPath','AssemblyName','CompilerOptions'
            $source = @('TypeDefinition','MemberDefinition').Where{ $arguments.Named.ContainsKey($_) }.ForEach{ $arguments.Named[$_] }
            #Add-Type's first position is the type definition
            if(!$source -and !$arguments.Named.ContainsKey('Path') -and !$arguments.Named.ContainsKey('LiteralPath') -and !$arguments.Named.ContainsKey('AssemblyName'))
            {
                $source = @($arguments.Positional) | Select-Object -First 1
            }
            foreach($item in @($source | Where-Object { $_ -and $_ -isnot [bool] }))
            {
                if(Test-MFDynamicLiteral -Ast $item){ continue }
                New-MFDynamicRecord -Extent $command.Extent -RuleName 'Measure-MFDynamicCodeAddType' -Message "Add-Type compiles '$(($item.Extent.Text -split "`n")[0].Trim())', code built at runtime, so what's compiled into the session can't be reviewed where it's written. Keep the C# as literal text in the file, or ship it compiled in the module's bin folder"
            }
        }
    }
}

function Measure-MFDynamicCodeClixml
{
    <#
        .SYNOPSIS
            Import-Clixml or PSSerializer::Deserialize, which rebuild objects from a file or text.

        .DESCRIPTION
            CLIXML records types as well as values, and rebuilding them from a file someone else can write lets that
            file decide what comes back, so Microsoft advises against importing CLIXML that isn't your own. For data
            from elsewhere, ConvertFrom-Json and Import-PowerShellDataFile only build plain data. A module reading its
            own settings is the usual exception: say so in a suppression's Justification.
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
        $found = @(
            $ScriptBlockAst.FindAll({ $args[0] -is [CommandAst] -and $args[0].GetCommandName() -eq 'Import-Clixml' }, $true)
            $ScriptBlockAst.FindAll({ $args[0] -is [InvokeMemberExpressionAst] -and $args[0].Extent.Text -match '(?i)PSSerializer\]::Deserialize' }, $true)
        ) | Sort-Object -Property { $_.Extent.StartOffset }
        foreach($item in $found)
        {
            New-MFDynamicRecord -Extent $item.Extent -RuleName 'Measure-MFDynamicCodeClixml' -Message "'$(($item.Extent.Text -split "`n")[0].Trim())' rebuilds objects from CLIXML, which records types as well as values, so a file someone else can write decides what comes back. For data from elsewhere use ConvertFrom-Json or Import-PowerShellDataFile, or, if the file is the module's or the project's own, say so in a suppression's Justification"
        }
    }
}

function Measure-MFDynamicCodeBinaryFormatter
{
    <#
        .SYNOPSIS
            BinaryFormatter, which .NET calls unsafe and has removed.

        .DESCRIPTION
            BinaryFormatter rebuilds any type its input names, so data from elsewhere can run code as it's read. .NET
            marks it obsolete and unsafe, and from .NET 9, which PowerShell 7.5 runs on, it throws. Use
            ConvertTo-Json and ConvertFrom-Json, or another format that only holds data.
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
        $found = @(
            $ScriptBlockAst.FindAll({ $args[0] -is [TypeExpressionAst] -and $args[0].TypeName.FullName -match '(?i)BinaryFormatter$' }, $true)
            $ScriptBlockAst.FindAll({ $args[0] -is [ConvertExpressionAst] -and $args[0].Type.TypeName.FullName -match '(?i)BinaryFormatter$' }, $true)
            $ScriptBlockAst.FindAll({ $args[0] -is [CommandAst] -and $args[0].GetCommandName() -eq 'New-Object' -and $args[0].Extent.Text -match '(?i)BinaryFormatter\b' }, $true)
        ) | Sort-Object -Property { $_.Extent.StartOffset }
        foreach($item in $found)
        {
            New-MFDynamicRecord -Extent $item.Extent -RuleName 'Measure-MFDynamicCodeBinaryFormatter' -Message "'$(($item.Extent.Text -split "`n")[0].Trim())' uses BinaryFormatter, which rebuilds any type its input names, so data from elsewhere can run code as it's read. .NET marks it unsafe, and from .NET 9 it throws. Use ConvertTo-Json and ConvertFrom-Json instead"
        }
    }
}

Export-ModuleMember -Function Measure-*
