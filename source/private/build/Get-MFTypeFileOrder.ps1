function Get-MFTypeFileOrder
{
    <#
        .SYNOPSIS
            Puts class files in an order that loads, each parent class before the classes that inherit from it

        .DESCRIPTION
            PowerShell finds a class's parent when it reads the class, so a parent further down the same file, or in a later
            file of the built module, stops the import with "Unable to find type". The same goes for a type inside an interface,
            such as IComparable[Fruit]. Properties and methods can use a later class, so nothing else needs an order.

            Files keep the order they came in unless one needs another first, so a module that already loads builds the same.

        .EXAMPLE
            Get-MFTypeFileOrder -Item (Get-MFFolderItems -Path ./source/classes -PSScriptsOnly)

            #### DESCRIPTION
            Returns the same items. With class Apple : Fruit in Apple.ps1, Fruit.ps1 comes before Apple.ps1

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([object[]])]
    PARAM(
        #The files, as Get-MFFolderItems returns them, in the order they'd otherwise load
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Item
    )
    process{
        $definedIn = @{}
        $parents = @{}
        foreach($file in $Item)
        {
            try{
                $ast = [System.Management.Automation.Language.Parser]::ParseFile($file.Path, [ref]$null, [ref]$null)
            }catch{
                #The build reads each file again, and stops there with a message that names it
                Write-Verbose "Unable to read $($file.Path) for its parent classes: $($_.Exception.Message)"
                continue
            }
            $types = $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.TypeDefinitionAst] }, $true)
            $parents[$file.Path] = foreach($type in $types)
            {
                if(!$definedIn.ContainsKey($type.Name)){ $definedIn[$type.Name] = $file }
                #A generic type's name holds others, which can hold more
                $names = [System.Collections.Generic.Queue[object]]::new()
                foreach($base in $type.BaseTypes){ $names.Enqueue($base.TypeName) }
                while($names.Count -ge 1)
                {
                    $name = $names.Dequeue()
                    $name.Name
                    foreach($argument in $name.GenericArguments){ $names.Enqueue($argument) }
                }
            }
        }

        $waiting = [System.Collections.Generic.List[object]]::new($Item)
        while($waiting.Count -ge 1)
        {
            $next = $waiting[0]
            $chain = [System.Collections.Generic.List[object]]::new()
            #Follow the parents up to a file that needs none of those still waiting
            while($next)
            {
                $chain.Add($next)
                $current = $next
                $next = foreach($name in $parents[$current.Path])
                {
                    $parentFile = $definedIn[$name]
                    if($parentFile -and $parentFile -ne $current -and $waiting.Contains($parentFile)){ $parentFile; break }
                }
                if($next -and $chain.Contains($next))
                {
                    $circle = $chain.GetRange($chain.IndexOf($next), $chain.Count - $chain.IndexOf($next))
                    Write-Warning "The classes in $($circle.Name -join ' and ') inherit from each other, so the module won't import whichever comes first. Put them in one file, each parent above its children"
                    $next = $null
                }
            }
            $null = $waiting.Remove($current)
            $current
        }
    }
}
