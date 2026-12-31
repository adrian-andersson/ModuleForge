function Rename-MFFunction
{
    <#
        .SYNOPSIS
            Renames a function everywhere the project uses it, and keeps the old name working as an alias

        .DESCRIPTION
            Changes the function, its file, its tests' files, and its name wherever a .ps1 file under source, tests or buildTest
            has it: calls, mocks, help, comments and the lists of files the tests load. The README and about topics are changed
            too, as they describe the module as it is now. Files are renamed with git, so their history follows.

            An exported function that a release has had keeps its old name as an alias, so the rename doesn't break anyone.
            -NoAlias leaves it out, which is a breaking change. A function no release has had doesn't need one.

            What it can't be sure of comes back as a Check, for you to read, and is left as it is:
              - the name anywhere else, such as a changelog, a workflow or a .psd1
              - a name built at runtime that could be this one, such as & "Get-$Kind"
              - another module's command with the same name
              - a name without a hyphen, where it's in text and could be any word

            Nothing is committed. -WhatIf gives the same list, and changes nothing. Run Invoke-MFPreFlight afterwards.

        .EXAMPLE
            Rename-MFFunction -Name Get-Report -NewName Get-Summary

            #### DESCRIPTION
            Renames Get-Report. The project's function prefix is written into the new name when it has one, as New-MFFunction
            does.

            #### OUTPUT
            Action File                                      Line Detail
            ------ ----                                      ---- ------
            Move   source/functions/Get-Report.ps1                to source/functions/Get-Summary.ps1
            Move   source/functions/Get-Report.Tests.ps1          to source/functions/Get-Summary.Tests.ps1
            Change source/functions/Get-Summary.ps1             1 function Get-Summary
            Change source/functions/Get-Summary.ps1            20 [Alias('Get-Report')]
            Change source/functions/Send-Mail.ps1              31 $report = Get-Summary -Since $date
            Change README.md                                   12 Run Get-Summary to start
            Check  CHANGELOG.md                                 8 Has the old name: Get-Report reads the archive too

        .EXAMPLE
            Rename-MFFunction -Name Get-Report -NewName Get-Summary -WhatIf | Where-Object Action -eq Check

            #### DESCRIPTION
            What would be left to look at by hand, before renaming anything.

        .EXAMPLE
            Rename-MFFunction -Name printTree -NewName Show-Tree

            #### DESCRIPTION
            Gives a function from an older script a Verb-Noun name. printTree is changed where it's called, and stays as an alias
            if a release has had it.

        .OUTPUTS
            [PSCustomObject] - One for each thing done or to do: Action, which is Move, Change or Check; File, from the project's
            root, as it was for a Move and as it is afterwards for the others; Line; and Detail, which for a Change is the new line

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([PSCustomObject])]
    PARAM(
        #The function's name now
        [Parameter(Mandatory, Position = 0)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,
        #Its new name, which is Verb-Noun, such as Get-Thing
        [Parameter(Mandatory, Position = 1)]
        [ValidateNotNullOrEmpty()]
        [string]$NewName,
        #Don't keep the old name as an alias
        [Parameter()]
        [switch]$NoAlias,
        #Root path of the module. Uses the current working directory by default
        [Parameter()]
        [Alias('Path')]
        [string]$ModulePath = $(Get-Location).Path,
        #Use the new name even if its verb isn't an approved PowerShell verb
        [Parameter()]
        [switch]$Force
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        Write-Verbose "===========Executing $($MyInvocation.InvocationName)==========="
    }
    process{
        $root = Get-MFProjectRoot -ModulePath $ModulePath
        $config = Read-MFProjectConfig -Path (Join-Path -Path $root -ChildPath 'moduleForgeConfig.xml')
        $prefix = "$($config.functionPrefix)".Trim()
        $found = Resolve-MFNameDefinition -Root $root -Name $Name -Prefix $prefix
        if($found.Kind -ne 'Function'){ throw "$($found.Name) is $(if($found.Kind -eq 'Enum'){ 'an enum' }else{ 'a class' }), at $($found.File):$($found.Line), and Rename-MFFunction only renames functions" }
        $oldName = $found.Name

        Confirm-MFApprovedVerb -Name $NewName -Force:$Force
        $NewName = ConvertTo-MFPrefixedName -Name $NewName -Prefix $prefix
        if($NewName -ceq $oldName)
        {
            Write-Warning "$oldName is called that already"
            return
        }
        #Going back to a name that's its alias since the last rename. Any other use of the name stops it
        $ownAlias = $NewName -ne $oldName -and (Get-MFNameDefinition -Root $root -Name $NewName | Where-Object { $_.Kind -eq 'Alias' -and $_.Function -eq $oldName })
        if(!$ownAlias -and $NewName -ne $oldName){ Confirm-MFNameIsFree -Root $root -Name $NewName }

        $moves = @(Get-MFRenamedFile -Root $root -File $found.File -Name $oldName -NewName $NewName)
        $newPath = @{}
        foreach($move in $moves){ $newPath[$move.From] = $move.To }

        #Whether callers may be using the old name. Outside git nobody can tell, so it's kept
        $isExported = $found.Folder -in 'functions', 'public'
        $keepAlias = $isExported -and !$NoAlias -and $NewName -ne $oldName
        if($keepAlias)
        {
            $released = try{ Get-MFReleasedFunctionName -ProjectRoot $root -ErrorAction Stop }catch{ Write-Verbose "Can't read the releases, so the alias is added: $($_.Exception.Message)" }
            $keepAlias = !$released -or $released.Names.Contains($oldName) -or $released.Names.Contains([IO.Path]::GetFileNameWithoutExtension($found.File))
        }

        #Everything is worked out before anything is written, so an error leaves the project as it was
        $scripts = @(Get-ChildItem -LiteralPath @('source', 'tests', 'buildTest').ForEach({ Join-Path -Path $root -ChildPath $_ }).Where({ Test-Path -LiteralPath $_ }) -Recurse -File -Filter *.ps1)
        #Callers of a module with a DefaultCommandPrefix use the name with that in it, so what's written for them is left to check
        $importPrefix = "$($config.DefaultCommandPrefix)".Trim()
        $docs = @(if(!$importPrefix)
        {
            Get-ChildItem -LiteralPath $root -File -Filter README.md
            Get-ChildItem -Path (Join-Path -Path $root -ChildPath 'source' -AdditionalChildPath 'about') -Recurse -File -Filter *.help.txt -ErrorAction Ignore
        })
        $edits = @(foreach($script in @($scripts; $docs))
        {
            $content = Read-MFTextFile -Path $script.FullName
            if($content.Text -notmatch '\S'){ continue }
            $edit = Edit-MFFunctionName -Text $content.Text -Name $oldName -NewName $NewName -ModuleName "$($config.moduleName)" -PlainText:($script.Extension -ne '.ps1')
            if($script.FullName -eq $found.Path)
            {
                if($ownAlias){ $edit = Update-MFRenameAlias -Edit $edit -Function $NewName -Remove $NewName }
                if($keepAlias){ $edit = Update-MFRenameAlias -Edit $edit -Function $NewName -Add $oldName }
            }
            if(!$edit.Changes -and !$edit.Checks){ continue }
            $file = [IO.Path]::GetRelativePath($root, $script.FullName).Replace('\', '/')
            Write-Verbose "$($edit.Changes.Count) lines to change in $file"
            [PSCustomObject]@{ Path = $script.FullName; File = $(if($newPath[$file]){ $newPath[$file] }else{ $file }); Edit = $edit; Changed = $edit.Text -cne $content.Text; Encoding = $content.Encoding }
        })
        $names = @($oldName; ConvertTo-MFPrefixedName -Name $oldName -Prefix $importPrefix).ForEach({ [regex]::Escape($_) }) | Select-Object -Unique
        $read = @($scripts; $docs).ForEach({ [IO.Path]::GetRelativePath($root, $_.FullName).Replace('\', '/') })
        $mentions = @(Find-MFTextReference -Root $root -Pattern "(?<![\w-])($($names -join '|'))(?![\w-])" -Exclude $read)

        if($PSCmdlet.ShouldProcess($oldName, "Rename to $NewName"))
        {
            foreach($edit in $edits.Where({ $_.Changed })){ [IO.File]::WriteAllText($edit.Path, $edit.Edit.Text, $edit.Encoding) }
            foreach($move in $moves){ Move-MFSourceFile -Root $root -File $move.From -Destination $move.To }
        }

        foreach($move in $moves){ [PSCustomObject]@{ Action = 'Move'; File = $move.From; Line = $null; Detail = "to $($move.To)" } }
        foreach($edit in $edits)
        {
            foreach($change in $edit.Edit.Changes){ [PSCustomObject]@{ Action = 'Change'; File = $edit.File; Line = $change.Line; Detail = $change.Text } }
        }
        foreach($edit in $edits)
        {
            foreach($check in $edit.Edit.Checks){ [PSCustomObject]@{ Action = 'Check'; File = $edit.File; Line = $check.Line; Detail = "$($check.Reason): $($check.Text)" } }
        }
        foreach($mention in $mentions){ [PSCustomObject]@{ Action = 'Check'; File = $mention.File; Line = $mention.Line; Detail = "Has the old name: $($mention.Text)" } }
    }
}
