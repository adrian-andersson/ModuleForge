function Get-MFTypeExportContent
{
    <#
        .SYNOPSIS
            Returns the code that exports a built module's classes and enums, as type accelerators

        .DESCRIPTION
            PowerShell has no way to export a class or enum from a module. A type accelerator, which is how [xml] means
            System.Xml.XmlDocument, makes its name work anywhere in the process. Unlike ScriptsToProcess, that includes a
            caller that imports the module inside a function, or from a Constrained Language Mode session.

            The code goes at the end of the module, after the types. It leaves alone a name that another type has already
            taken, with a warning, and gives its names back when the module is removed, after any OnRemove the module has.

            It uses a class inside PowerShell that isn't documented, as there's no other way.

        .EXAMPLE
            Get-MFTypeExportContent -ModuleName 'MyModule' -TypeName 'MyStatus', 'MyVisitor'

            #### DESCRIPTION
            Returns the code for two types, to add to the end of the module

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([string])]
    PARAM(
        #The module's name, for its warning
        [Parameter(Mandatory)]
        [string]$ModuleName,
        #The names of the types to export
        [Parameter(Mandatory)]
        [string[]]$TypeName
    )
    process{
        #Test-MFSignedLanguageMode.ps1 finds this code by its first line, and reads the types from the foreach.
        #It runs in Windows PowerShell 5.1 too, and under whatever strict mode the module sets
        @'
#Added by ModuleForge, from the ModuleForgeTypeHelper comments: lets whoever imports this module use these types by name
& {
    $accelerators = [psobject].Assembly.GetType('System.Management.Automation.TypeAccelerators')
    $exported = @(foreach($type in {TYPES})
    {
        if(!$accelerators::Get.ContainsKey($type.Name))
        {
            $accelerators::Add($type.Name, $type)
            $type
        }elseif($accelerators::Get[$type.Name] -ne $type){
            Write-Warning "{MODULE} can't export [$($type.Name)], as another module, or another version of this one, already has. Until that one is removed, [$($type.Name)] means its type, not {MODULE}'s"
        }
    })
    $module = $ExecutionContext.SessionState.Module
    if($exported -and $module)
    {
        $onRemove = $module.OnRemove
        $module.OnRemove = {
            if($onRemove){ & $onRemove @args }
            foreach($type in $exported)
            {
                if($accelerators::Get.ContainsKey($type.Name) -and $accelerators::Get[$type.Name] -eq $type){ $null = $accelerators::Remove($type.Name) }
            }
        }.GetNewClosure()
    }
}
'@.Replace('{TYPES}', "[$($TypeName -join '], [')]").Replace('{MODULE}', $ModuleName)
    }
}
