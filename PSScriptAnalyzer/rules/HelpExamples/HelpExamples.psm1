function Measure-MFHelpExample
{
    <#
        .SYNOPSIS
            Public functions should include at least one .EXAMPLE in their comment-based help.

        .DESCRIPTION
            The docs site is generated from comment-based help, and an example is the first thing most
            people look for. Only functions in source/functions or source/public are checked, as those are the ones exported.
    #>
    [CmdletBinding()]
    [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
    PARAM(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [System.Management.Automation.Language.ScriptBlockAst]$ScriptBlockAst
    )
    process{
        #Called for every script block in a file. Only the file's top level is checked, so nothing is reported twice
        if($null -ne $ScriptBlockAst.Parent){ return }
        #The exported functions, in source/functions or source/public. Matched from source, so a project stored under a folder named functions isn't read as all public
        if($ScriptBlockAst.Extent.File -notmatch '[\\/]source[\\/](functions|public)[\\/]'){ return }

        $functions = $ScriptBlockAst.FindAll({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)
        foreach($function in $functions)
        {
            $help = $function.GetHelpContent()
            if(!$help -or !$help.Examples -or $help.Examples.Count -lt 1)
            {
                [Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord]@{
                    Message  = "Function '$($function.Name)' has no .EXAMPLE in its comment-based help"
                    Extent   = $function.Extent
                    RuleName = 'Measure-MFHelpExample'
                    Severity = 'Warning'
                }
            }
        }
    }
}
function Measure-MFHelpExampleParameter
{
    <#
        .SYNOPSIS
            A help example should only use parameters its function has.

        .DESCRIPTION
            An example that names a parameter that was renamed or removed misleads people, and AI assistants, who copy it.
            Each .EXAMPLE is read as PowerShell, and each call to a function defined in the same file is checked against
            that function's parameters, their aliases, and the common parameters. A shortened name is fine if it's the start
            of a parameter's name. Functions with a dynamicparam block are left alone, as their parameters aren't known
            until they run. Every function under source is checked, as a wrong example misleads wherever it is.
    #>
    [CmdletBinding()]
    [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
    PARAM(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [System.Management.Automation.Language.ScriptBlockAst]$ScriptBlockAst
    )
    begin{
        $common = @('Verbose','Debug','ErrorAction','WarningAction','InformationAction','ProgressAction','ErrorVariable','WarningVariable','InformationVariable','OutVariable','OutBuffer','PipelineVariable','WhatIf','Confirm')
    }
    process{
        #Called for every script block in a file. Only the file's top level is checked, so nothing is reported twice
        if($null -ne $ScriptBlockAst.Parent){ return }
        if($ScriptBlockAst.Extent.File -notmatch '[\\/]source[\\/]'){ return }

        $functions = @($ScriptBlockAst.FindAll({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true))
        #Each function's parameter names and aliases, by its name, for the examples to be checked against
        $known = @{}
        foreach($function in $functions)
        {
            if($function.Body.DynamicParamBlock){ continue }
            $parameters = if($function.Body.ParamBlock){ $function.Body.ParamBlock.Parameters }else{ $function.Parameters }
            $names = [System.Collections.Generic.List[string]]::new()
            foreach($parameter in @($parameters | Where-Object { $_ }))
            {
                $names.Add($parameter.Name.VariablePath.UserPath)
                foreach($attribute in @($parameter.Attributes | Where-Object { $_.TypeName.Name -eq 'Alias' }))
                {
                    foreach($alias in $attribute.PositionalArguments){ $names.Add("$($alias.SafeGetValue())") }
                }
            }
            $known[$function.Name] = $names
        }
        if($known.Count -lt 1){ return }

        foreach($function in $functions)
        {
            $help = $function.GetHelpContent()
            if(!$help -or !$help.Examples){ continue }
            $exampleNumber = 0
            foreach($example in $help.Examples)
            {
                $exampleNumber++
                #A prompt such as PS C:\> before the code isn't part of it
                $code = ($example -split '\r?\n' | ForEach-Object { $_ -replace '^\s*PS [^>]*>\s?', '' }) -join "`n"
                $exampleAst = [System.Management.Automation.Language.Parser]::ParseInput($code, [ref]$null, [ref]$null)
                $commands = $exampleAst.FindAll({ $args[0] -is [System.Management.Automation.Language.CommandAst] }, $true)
                foreach($command in $commands)
                {
                    $commandName = "$($command.GetCommandName())" -replace '^.*\\', ''
                    if(!$commandName -or !$known.ContainsKey($commandName)){ continue }
                    $names = @($known[$commandName]) + $common
                    foreach($used in @($command.CommandElements | Where-Object { $_ -is [System.Management.Automation.Language.CommandParameterAst] }))
                    {
                        $given = $used.ParameterName
                        if(@($names | Where-Object { $_.StartsWith($given, [StringComparison]::OrdinalIgnoreCase) }).Count -gt 0){ continue }
                        [Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord]@{
                            Message  = "Example $exampleNumber of '$($function.Name)' uses -$given, which $commandName doesn't have"
                            Extent   = $function.Extent
                            RuleName = 'Measure-MFHelpExampleParameter'
                            Severity = 'Warning'
                        }
                    }
                }
            }
        }
    }
}
Export-ModuleMember -Function Measure-*
