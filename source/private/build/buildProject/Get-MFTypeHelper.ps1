function Get-MFTypeHelper
{
    <#
        .SYNOPSIS
            Reads the ModuleForgeTypeHelper comments in a source file, and returns the file's content without them

        .DESCRIPTION
            A block comment directly ahead of a class or enum says how the build should treat it. It holds
            ModuleForgeTypeHelper: and then its settings, each as Name=value; with a semicolon or a new line between them.
            The only one is ExportAsTypeAccelerator=true; which makes the type's name work for whoever imports the module.

            It's an instruction to the build, so it's left out of the built module. One that can't be followed stops the
            build, as a type that silently isn't exported is only found by whoever needs it: a setting or value it doesn't
            know, no class or enum after it, a file in any other folder, or a name that already means something in
            PowerShell. An exported name goes ahead of those, so a class called Console would take [Console] from everything
            else in the process.

        .EXAMPLE
            Get-MFTypeHelper -Item $sourceItem

            #### DESCRIPTION
            Returns the content to build, and the names of the types to export, for one of Get-MFFolderItemDetails' files

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #The source file, as Get-MFFolderItemDetails returns it
        [Parameter(Mandatory)]
        [object]$Item
    )
    process{
        $content = "$($Item.content)"
        $exported = [System.Collections.Generic.List[string]]::new()
        #Most files have none, and needn't be read again
        if($content -match '#\s*ModuleForgeTypeHelper')
        {
            $tokens = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseInput($content, [ref]$tokens, [ref]$null)
            $types = $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.TypeDefinitionAst] }, $false)
            #Read as comments, so the same words in a string or in help do nothing
            $comments = @($tokens | Where-Object { $_.Kind -eq 'Comment' -and $_.Text -match '^(<#|#)\s*ModuleForgeTypeHelper\b' })
            #From the last, as taking one out moves everything after it
            [array]::Reverse($comments)
            foreach($comment in $comments)
            {
                $where = "The ModuleForgeTypeHelper comment in $($Item.name), line $($comment.Extent.StartLineNumber),"
                if($comment.Text -notlike '<#*'){ throw "$where has to be a block comment, between <# and #>" }
                if($Item.group -notin 'classes', 'enums'){ throw "$where only works on a class in source/classes, or an enum in source/enums" }

                $next = $tokens | Where-Object { $_.Extent.StartOffset -ge $comment.Extent.EndOffset -and $_.Kind -notin 'NewLine', 'Comment' } | Select-Object -First 1
                $type = $types | Where-Object { $_.Extent.StartOffset -eq $next.Extent.StartOffset } | Select-Object -First 1
                if(!$type){ throw "$where has to be directly ahead of a class or enum" }

                $settings = @($comment.Text -replace '^<#\s*ModuleForgeTypeHelper\s*:?' -replace '#>$' -split '[;\r\n]' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
                write-verbose "$where is for $($type.Name): $($settings -join ', ')"
                if(!$settings){ throw "$where has no settings. To export $($type.Name), add ExportAsTypeAccelerator=true;" }
                foreach($setting in $settings)
                {
                    if($setting -notmatch '^(?<name>\w+)\s*=\s*(?<value>\S.*)$' -or $Matches.name -ne 'ExportAsTypeAccelerator')
                    {
                        throw "$where has a setting ModuleForge doesn't know: $setting. The only one is ExportAsTypeAccelerator=true;"
                    }
                    if($Matches.value -notin 'true', 'false'){ throw "$where has ExportAsTypeAccelerator=$($Matches.value). It can be true or false" }
                    if($Matches.value -eq 'true' -and !$exported.Contains($type.Name)){ $exported.Insert(0, $type.Name) }
                }
                $content = $content.Substring(0, $comment.Extent.StartOffset) + ($content.Substring($comment.Extent.EndOffset) -replace '^[ \t]*\r?\n')
            }
        }

        if($exported.Count -ge 1)
        {
            write-verbose "Checking PowerShell has no other meaning for: $($exported -join ', ')"
            $accelerators = [psobject].Assembly.GetType('System.Management.Automation.TypeAccelerators')::Get
            #Classes written in PowerShell are in dynamic assemblies, and may be this module's own, imported earlier
            $assemblies = [AppDomain]::CurrentDomain.GetAssemblies() | Where-Object { !$_.IsDynamic }
            foreach($name in $exported)
            {
                $taken = if($accelerators.ContainsKey($name) -and !$accelerators[$name].Assembly.IsDynamic){ $accelerators[$name] }
                else{ $assemblies | ForEach-Object { $_.GetType("System.$name", $false, $true) } | Where-Object { $_.IsPublic } | Select-Object -First 1 }
                if($taken){ throw "$($Item.name) exports $name, but [$name] already means $($taken.FullName) in PowerShell, and would stop meaning that for everything else in the process. Rename it, such as with the module's prefix" }
            }
        }

        [PSCustomObject]@{
            Content = $content
            ExportedTypes = [string[]]$exported.ToArray()
        }
    }
}
