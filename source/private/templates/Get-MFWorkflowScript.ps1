function Get-MFWorkflowScript
{
    <#
        .SYNOPSIS
            Lists the scripts a project's workflows call, and whether each one is there

        .DESCRIPTION
            Reads the project's own workflow and pipeline files, changed ones included, for the scripts they run from a
            scripts folder, then reads those scripts for the ones they run in turn. A workflow whose script is missing
            only fails once it runs, which for a release can be too late to be cheap.

            Each has:
              Path      where it is, or should be, in the project, with / between folders
              UsedBy    the first workflow or script that calls it
              Exists    whether it's there
              Template  its entry in the catalog when it's one of ModuleForge's, so it can be added

            Comments are left out. A path is matched by its end too, as a job can check the project out into a folder of its
            own, such as ./signing/scripts/. A script that isn't ModuleForge's, in a folder the project doesn't have, is
            left out, as it could come from another repository.

        .EXAMPLE
            Get-MFWorkflowScript -ModulePath . -Catalog $catalog | Where-Object { !$_.Exists }

            #### DESCRIPTION
            The scripts the project's workflows call that aren't there.

            #### OUTPUT
            Path                                 UsedBy                              Exists Template
            ----                                 ------                              ------ --------
            scripts/signing/Get-MFSigningRun.ps1 .github/workflows/signRelease.yml   False  @{...}

        .NOTES
            Author: Adrian Andersson
    #>

    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    PARAM(
        #Root path of the module
        [Parameter(Mandatory)]
        [string]$ModulePath,
        #The templates, from Get-MFTemplateCatalog
        [Parameter(Mandatory)]
        [PSCustomObject[]]$Catalog,
        #The workflow files to read. By default, every one in the project
        [Parameter()]
        [string[]]$WorkflowPath
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"

        #The code in a file, as lines with no comment lines and one kind of slash
        $readCode = {
            param([string]$Path)
            $text = [IO.File]::ReadAllText($Path) -replace '(?s)<#.*?#>'
            ($text -split '\r?\n').Where({ $_ -notmatch '^\s*#' }) -join "`n" -replace '\\', '/'
        }
    }
    process{
        $root = (Resolve-Path -LiteralPath $ModulePath -ErrorAction Stop).ProviderPath
        $isThere = { param([string]$Path) Test-Path -LiteralPath (Join-Path -Path $root -ChildPath $Path) -PathType Leaf }
        $templates = @{}
        foreach($template in $Catalog.Where({ $_.Kind -eq 'Script' })){ $templates[$template.ProjectPath] = $template }

        $files = if($WorkflowPath){ $WorkflowPath }else{
            foreach($folder in '.github/workflows', '.azuredevops/pipelines')
            {
                (Get-ChildItem -LiteralPath (Join-Path -Path $root -ChildPath $folder) -File -Force -ErrorAction Ignore).Where({ $_.Extension -in '.yml','.yaml' }).FullName
            }
        }
        $found = [ordered]@{}
        $toRead = [Collections.Generic.Queue[psobject]]::new()
        $add = {
            param([string]$Path, [string]$UsedBy)
            if($found.Contains($Path)){ return }
            $exists = & $isThere $Path
            $found[$Path] = [PSCustomObject]@{ Path = $Path; UsedBy = $UsedBy; Exists = $exists; Template = $templates[$Path] }
            #A missing one of ModuleForge's is read from its template, so what it calls in turn is found as well
            $source = if($exists){ Join-Path -Path $root -ChildPath $Path }else{ $templates[$Path].Source }
            if($source){ $toRead.Enqueue([PSCustomObject]@{ Path = $Path; Source = $source }) }
        }

        foreach($file in $files | Where-Object { $_ })
        {
            Write-Verbose "Reading the scripts $file calls"
            $usedBy = [IO.Path]::GetRelativePath($root, $file) -replace '\\', '/'
            foreach($match in [regex]::Matches((& $readCode $file), '(?<path>(?:[\w.-]+/)*scripts/(?:[\w-]+/)*[\w-]+\.ps1)'))
            {
                $path = $match.Groups['path'].Value -replace '^(\./)+'
                #The path as written, then without its leading folders, one at a time
                $parts = $path -split '/'
                $ends = foreach($start in 0..($parts.Count - 2)){ $parts[$start..($parts.Count - 1)] -join '/' }
                $known = @($ends | Where-Object { & $isThere $_ }) + @($ends | Where-Object { $templates.ContainsKey($_) })
                if($known)
                {
                    & $add $known[0] $usedBy
                }elseif($parts[0] -eq 'scripts' -or (Test-Path -LiteralPath (Join-Path -Path $root -ChildPath $parts[0]) -PathType Container)){
                    & $add $path $usedBy
                }
            }
        }
        while($toRead.Count)
        {
            $script = $toRead.Dequeue()
            $folder = $script.Path -replace '/[^/]+$'
            foreach($match in [regex]::Matches((& $readCode $script.Source), '\$PSScriptRoot\b[^\n]*?(?<name>(?:\.\./)*(?:[\w-]+/)*[\w-]+\.ps1)'))
            {
                #Resolved from the script's own folder, as ../ can lead out of a subfolder
                $path = [IO.Path]::GetRelativePath($root, [IO.Path]::GetFullPath("$root/$folder/$($match.Groups['name'].Value)")) -replace '\\', '/'
                & $add $path $script.Path
            }
        }
        $found.Values
    }
}
