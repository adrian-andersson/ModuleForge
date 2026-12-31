function Edit-MFFunctionName
{
    <#
        .SYNOPSIS
            Changes a function's name everywhere a script's text has it, and says what it left for a person to check

        .DESCRIPTION
            Works on the text, and writes nothing. A Verb-Noun name is changed wherever it's a whole word: calls, mocks, strings,
            comments and help, as nothing else is written that way. A name with no hyphen could be any word, so it's only changed
            where the syntax shows it's the function: its definition, a command, or a string that's only the name or its file.

            Left for a person to check:
              - the name in text, when it has no hyphen
              - another module's command with the same name, such as Other\Get-Thing
              - a column counted by hand on a line that's changed, as in a test of tab completion
              - a name built at runtime that could be this one, such as & "Get-$Kind"

        .EXAMPLE
            Edit-MFFunctionName -Text $text -Name Get-Thing -NewName Get-Widget

            #### DESCRIPTION
            The text with Get-Widget in place of Get-Thing.

        .OUTPUTS
            [PSCustomObject] - Text; Changes, each line changed, with its Line and its new Text; and Checks, each with its Line,
            Text and Reason

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The script's text
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Text,
        #The function's name now
        [Parameter(Mandatory)]
        [string]$Name,
        #Its new name
        [Parameter(Mandatory)]
        [string]$NewName,
        #The project's module, as MyModule\Get-Thing is this function too
        [Parameter()]
        [string]$ModuleName,
        #It's text with the name in it, such as a README, not a script
        [Parameter()]
        [switch]$PlainText
    )
    process{
        Write-Verbose "Changing $Name to $NewName"
        $tokens = $errors = $null
        $ast = [Management.Automation.Language.Parser]::ParseInput("$(if(!$PlainText){ $Text })", [ref]$tokens, [ref]$errors)
        $newLine = { param([int]$Offset) $Text.Substring(0, $Offset).Split("`n").Count }
        $lines = $Text -split '\r?\n'
        $checks = [Collections.Generic.List[psobject]]::new()
        $addCheck = { param([int]$Offset, [string]$Reason) $line = & $newLine $Offset; $checks.Add([PSCustomObject]@{ Line = $line; Text = $lines[$line - 1].Trim(); Reason = $Reason }) }

        #Where the syntax shows a word is the function, for a name that could be any word
        $places = if($Name -notmatch '-')
        {
            $escaped = [regex]::Escape($Name)
            foreach($node in $ast.FindAll({ $args[0] -is [Management.Automation.Language.FunctionDefinitionAst] -or $args[0] -is [Management.Automation.Language.StringConstantExpressionAst] }, $true))
            {
                if($node -is [Management.Automation.Language.FunctionDefinitionAst]){ if($node.Name -eq $Name){ $node.Extent.StartOffset + [regex]::Match($node.Extent.Text, '^\w+\s+').Length } }
                elseif($node.Value -match "^$escaped(\.Tests)?(\.ps1)?$"){ $node.Extent.StartOffset + $node.Extent.Text.IndexOf($node.Value) }
            }
        }
        $changed = [Collections.Generic.List[int]]::new()
        $edited = [Text.StringBuilder]::new()
        $from = 0
        foreach($match in [regex]::Matches($Text, "(?<![\w-])$([regex]::Escape($Name))(?![\w-])", 'IgnoreCase'))
        {
            #Other\Get-Thing, but not a path to its file
            $owner = [regex]::Match($Text.Substring([Math]::Max(0, $match.Index - 200), [Math]::Min(200, $match.Index)), '(?<![\w:\\/.$-])([\w.]+)\\$').Groups[1].Value
            $isFile = $Text.Substring($match.Index + $match.Length) -match '^\.(Tests\.)?ps1\b'
            if($owner -and $owner -ne $ModuleName -and !$isFile){ & $addCheck $match.Index "Another module's $Name, so it's left as it is"; continue }
            if($Name -notmatch '-' -and $match.Index -notin $places){ & $addCheck $match.Index "$Name in text, which may not mean the function"; continue }
            $null = $edited.Append($Text, $from, $match.Index - $from).Append($NewName)
            $from = $match.Index + $match.Length
            $changed.Add((& $newLine $match.Index))
        }
        $null = $edited.Append($Text, $from, $Text.Length - $from)

        #"Get-$Kind": the parts PowerShell fills in could be anything. Anywhere, as it may be called through a variable
        foreach($string in $ast.FindAll({ $args[0] -is [Management.Automation.Language.ExpandableStringExpressionAst] }, $true))
        {
            $pattern = $string.Value
            foreach($part in $string.NestedExpressions){ $pattern = $pattern.Replace($part.Extent.Text, '*') }
            $called = $string.Parent -is [Management.Automation.Language.CommandAst] -and $string.Parent.CommandElements[0] -eq $string
            if($pattern -match '\w' -and ($called -or $pattern -match '^[\w*]+-[\w*]+$') -and $Name -like $pattern){ & $addCheck $string.Extent.StartOffset "A name built at runtime, which could be $Name" }
        }

        $newText = $edited.ToString()
        $newLines = $newText -split '\r?\n'
        if($Name.Length -ne $NewName.Length)
        {
            foreach($line in ($changed | Sort-Object -Unique).Where({ $newLines[$_ - 1] -match 'cursorColumn\W+\d' }))
            {
                $checks.Add([PSCustomObject]@{ Line = $line; Text = $newLines[$line - 1].Trim(); Reason = "Counts characters, and $NewName is $([Math]::Abs($NewName.Length - $Name.Length)) $(if($NewName.Length -gt $Name.Length){ 'longer' }else{ 'shorter' })" })
            }
        }
        [PSCustomObject]@{
            Text = $newText
            Changes = @($changed | Sort-Object -Unique | ForEach-Object { [PSCustomObject]@{ Line = $_; Text = $newLines[$_ - 1].Trim() } })
            Checks = $checks.ToArray()
        }
    }
}
