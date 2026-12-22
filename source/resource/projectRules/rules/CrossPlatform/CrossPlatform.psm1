using namespace System.Management.Automation.Language

#Each check's suggestion, by what it finds. Windows-only names with no equivalent elsewhere suggest an $IsWindows check
$script:MFWindowsEnvironmentVariable = @{
    USERPROFILE            = 'use $HOME'
    HOMEDRIVE              = 'use $HOME'
    HOMEPATH               = 'use $HOME'
    APPDATA                = "use [Environment]::GetFolderPath('ApplicationData')"
    LOCALAPPDATA           = "use [Environment]::GetFolderPath('LocalApplicationData')"
    PROGRAMDATA            = "use [Environment]::GetFolderPath('CommonApplicationData')"
    TEMP                   = 'use [IO.Path]::GetTempPath()'
    TMP                    = 'use [IO.Path]::GetTempPath()'
    COMPUTERNAME           = 'use [Environment]::MachineName'
    USERNAME               = 'use [Environment]::UserName'
    USERDOMAIN             = 'use [Environment]::UserDomainName'
    NUMBER_OF_PROCESSORS   = 'use [Environment]::ProcessorCount'
    PROCESSOR_ARCHITECTURE = 'use [Runtime.InteropServices.RuntimeInformation]::OSArchitecture'
}
#Windows-only, with nothing to swap in on Linux or macOS
$script:MFWindowsOnlyEnvironmentVariable = 'WINDIR','SYSTEMROOT','SYSTEMDRIVE','PROGRAMFILES','PROGRAMFILES(X86)','PROGRAMW6432','COMMONPROGRAMFILES','COMMONPROGRAMFILES(X86)','COMSPEC','PATHEXT','PUBLIC','ALLUSERSPROFILE','LOGONSERVER','SESSIONNAME'
#The other way round: set on Linux and macOS, but not on Windows
$script:MFUnixEnvironmentVariable = @{
    HOME            = 'use $HOME'
    USER            = 'use [Environment]::UserName'
    LOGNAME         = 'use [Environment]::UserName'
    TMPDIR          = 'use [IO.Path]::GetTempPath()'
    HOSTNAME        = 'use [Environment]::MachineName'
    PWD             = 'use $PWD, or Get-Location'
    XDG_CONFIG_HOME = "use [Environment]::GetFolderPath('ApplicationData')"
    XDG_DATA_HOME   = "use [Environment]::GetFolderPath('LocalApplicationData')"
}
$script:MFUnixOnlyEnvironmentVariable = 'SHELL','XDG_CACHE_HOME','XDG_RUNTIME_DIR','XDG_STATE_HOME','DISPLAY','LANG','TERM'
#The top-level folders of Linux and macOS, which Windows doesn't have. Case-sensitive, as they are on Linux
$script:MFUnixRootPath = '^/(tmp|etc|usr|var|opt|home|root|bin|sbin|dev|proc|mnt|srv|Users|Library|Applications|Volumes|private)(/|$)'

$script:MFWindowsCommand = @{
    'Resolve-DnsName' = 'use [System.Net.Dns]::GetHostAddresses()'
    'Get-ComputerInfo' = 'use [Environment] or $PSVersionTable'
    'Out-GridView'    = 'use Format-Table, or export to a file'
    'ogv'             = 'use Format-Table, or export to a file'
}
#Windows-only cmdlets, by name or pattern, that have no stand-in
$script:MFWindowsCommandPattern = @(
    '^(Get|Set|Invoke|Remove|Register)-Wmi(Object|Instance|Method|Event)$','^gwmi$'
    '^\w+-Cim(Instance|Class|Session|Method|IndicationEvent)$','^gcim$'
    '^\w+-EventLog$','^\w+-WinEvent$'
    '^\w+-Service$','^(gsv|sasv|spsv)$'
    '^(Get|Set)-Acl$'
    '^(Get-Counter|Get-HotFix|Show-Command|Get-ControlPanelItem|Show-ControlPanelItem|Clear-RecycleBin|Checkpoint-Computer|Restore-Computer)$'
    '^(Add|Remove|Rename)-Computer$','^(Test-ComputerSecureChannel|Reset-ComputerMachinePassword)$'
    '^\w+-Local(User|Group|GroupMember)$'
    '^\w+-AD[A-Z]\w*$'
    '^\w+-ScheduledTask\w*$','^\w+-ScheduledJob\w*$'
    '^\w+-Net(Adapter|IPAddress|IPConfiguration|IPInterface|Route|FirewallRule|FirewallProfile|Neighbor|TCPConnection|ConnectionProfile)\w*$','^Test-NetConnection$'
    '^\w+-Smb\w+$','^\w+-(Disk|Volume|Partition|PhysicalDisk|StoragePool)$','^\w+-Printer\w*$'
)
#Modules that only exist on Windows
$script:MFWindowsModule = 'ActiveDirectory','ScheduledTasks','PSScheduledJob','NetTCPIP','NetAdapter','NetSecurity','DnsClient','Storage','Hyper-V','Microsoft.PowerShell.LocalAccounts','CimCmdlets','SmbShare','PrintManagement','BitLocker','Defender','ServerManager','GroupPolicy','Dism','WindowsUpdate','PKI','Appx','International','Microsoft.WSMan.Management'
#Aliases PowerShell doesn't define on Linux or macOS, as they'd hide a native command. Bare names there run the native command instead
$script:MFNativeAlias = @{
    ac = 'Add-Content'; cat = 'Get-Content'; clear = 'Clear-Host'; compare = 'Compare-Object'; cp = 'Copy-Item'; cpp = 'Copy-ItemProperty'
    diff = 'Compare-Object'; kill = 'Stop-Process'; ls = 'Get-ChildItem'; man = 'Get-Help'; mount = 'New-PSDrive'; mv = 'Move-Item'
    ps = 'Get-Process'; rm = 'Remove-Item'; rmdir = 'Remove-Item'; sleep = 'Start-Sleep'; sort = 'Sort-Object'; start = 'Start-Process'
    tee = 'Tee-Object'; write = 'Write-Output'
}
#Native tools that only come with Linux and macOS, with the PowerShell command to use where there is one
$script:MFUnixTool = @{
    grep = 'Select-String'; sed = 'the -replace operator'; awk = 'Select-String, or -split'; which = 'Get-Command'; touch = 'New-Item'
    head = 'Get-Content -TotalCount'; tail = 'Get-Content -Tail'; wc = 'Measure-Object'; cut = '-split'; xargs = 'ForEach-Object'
    uname = '$IsLinux, $IsMacOS or [Runtime.InteropServices.RuntimeInformation]::OSDescription'; ln = 'New-Item -ItemType SymbolicLink'
    killall = 'Stop-Process -Name'; lsof = $null; chmod = $null; chown = $null; chgrp = $null; sudo = $null; bash = $null; sh = $null; zsh = $null
    apt = $null; 'apt-get' = $null; yum = $null; dnf = $null; brew = $null; systemctl = $null; launchctl = $null; 'xdg-open' = 'Invoke-Item'
    pbcopy = 'Set-Clipboard'; pbpaste = 'Get-Clipboard'; crontab = $null
}
#Native tools that only come with Windows
$script:MFWindowsTool ='cmd','powershell','reg','sc','net','netsh','ipconfig','icacls','takeown','robocopy','xcopy','tasklist','taskkill','wmic','schtasks','certutil','msiexec','setx','findstr','clip','explorer','notepad','regedit','bcdedit','diskpart','gpupdate','gpresult','systeminfo','wevtutil','where.exe'
#A platform check in a condition, so code near it might only run on some platforms
$script:MFPlatformCheck = '\$IsWindows|\$IsLinux|\$IsMacOS|\$PSVersionTable\.(Platform|OS)|IsOSPlatform|OSVersion\.Platform|\$env:OS\b'
#PSScriptAnalyzer loads a copy of this module for each of its rules, in a runspace of its own, and runs them at the same
#time, so a cache in script scope is never shared. These are kept once per process, where every copy finds them, keyed by
#this file's path, so two copies of the rule set, such as a project's and ModuleForge's, never share one
$script:MFSharedCacheName = "ModuleForge.ProjectRules.CrossPlatform|$PSCommandPath"
[System.Threading.Monitor]::Enter([AppDomain]::CurrentDomain)
try
{
    if($null -eq [AppDomain]::CurrentDomain.GetData($script:MFSharedCacheName))
    {
        [AppDomain]::CurrentDomain.SetData($script:MFSharedCacheName, @{
            #Project files by lower-case name, per project root, each with when it was listed
            ProjectNames = [System.Collections.Concurrent.ConcurrentDictionary[string,object]]::new()
            #Each file's findings, for the rules after the first. Weak, so a file's entry goes when PSScriptAnalyzer is done with it
            Analysis = [System.Runtime.CompilerServices.ConditionalWeakTable[object,object[]]]::new()
        })
    }
}
finally
{
    [System.Threading.Monitor]::Exit([AppDomain]::CurrentDomain)
}
$script:MFProjectNames = [AppDomain]::CurrentDomain.GetData($script:MFSharedCacheName).ProjectNames
$script:MFAnalysisCache = [AppDomain]::CurrentDomain.GetData($script:MFSharedCacheName).Analysis
#How long a project's file list is kept. A run takes seconds, and a session left open may rename a file between runs
$script:MFProjectNamesLifetime = [TimeSpan]::FromMinutes(1)

function Test-MFCrossPlatformGuard
{
    #True when the node might only run on some platforms: inside an if, elseif or ternary whose condition checks the
    #platform, or after such a check earlier in the same function, such as if(!$IsWindows){ throw '...' }
    [CmdletBinding()]
    [OutputType([bool])]
    PARAM([Ast]$Node)
    $checkedEarlier = $false
    $parent = $Node.Parent
    while($parent)
    {
        if($parent -is [IfStatementAst] -and ($parent.Clauses.Item1.Extent.Text -match $script:MFPlatformCheck)){ return $true }
        if($parent -is [TernaryExpressionAst] -and ($parent.Condition.Extent.Text -match $script:MFPlatformCheck)){ return $true }
        if(!$checkedEarlier -and ($parent -is [FunctionDefinitionAst] -or $null -eq $parent.Parent))
        {
            $checkedEarlier = $true
            $start = $Node.Extent.StartOffset
            #Only checks in this function or file, not in other functions defined inside it, which stop only themselves
            $boundary = $parent
            $earlierChecks = $parent.FindAll({ param($item)
                if($item -isnot [IfStatementAst] -or $item.Extent.EndOffset -gt $start){ return $false }
                for($up = $item.Parent; $up -and $up -ne $boundary; $up = $up.Parent){ if($up -is [FunctionDefinitionAst]){ return $false } }
                $true
            }, $true)
            #Only a check that stops the function, such as if(!$IsWindows){ throw }, guards the code after it.
            #An if that runs something on one platform and carries on, guards only its own body
            $stops = { param($clauseBody) [bool]$clauseBody.Find({ param($item) $item -is [ThrowStatementAst] -or $item -is [ReturnStatementAst] -or $item -is [ExitStatementAst] -or $item -is [BreakStatementAst] }, $true) }
            foreach($check in $earlierChecks)
            {
                foreach($clause in $check.Clauses)
                {
                    if($clause.Item1.Extent.Text -match $script:MFPlatformCheck -and (& $stops $clause.Item2)){ return $true }
                }
            }
        }
        $parent = $parent.Parent
    }
    $false
}

function Test-MFCrossPlatformRegexContext
{
    #True when a string is a regular expression or a -Pattern, or sits in an attribute, where \ is an escape, not a path
    [CmdletBinding()]
    [OutputType([bool])]
    PARAM([Ast]$Node)
    for($item = $Node.Parent; $item; $item = $item.Parent){ if($item -is [AttributeAst]){ return $true } }
    $parent = $Node.Parent
    if($parent -is [ArrayLiteralAst]){ $parent = $parent.Parent }
    if($parent -is [BinaryExpressionAst] -and "$($parent.Operator)" -match 'match|replace|split'){ return $true }
    if($parent -is [UnaryExpressionAst] -and "$($parent.TokenKind)" -match 'split'){ return $true }
    if($parent -is [ConvertExpressionAst] -and $parent.Type.TypeName.FullName -match '^(System\.Text\.RegularExpressions\.)?regex$'){ return $true }
    if($parent -is [InvokeMemberExpressionAst] -and $parent.Expression -is [TypeExpressionAst] -and $parent.Expression.TypeName.FullName -match 'regex$'){ return $true }
    if($parent -is [CommandParameterAst] -and $parent.ParameterName -like 'Pattern*'){ return $true }
    if($parent -is [CommandAst])
    {
        if($parent.GetCommandName() -in 'Select-String','sls'){ return $true }
        $index = $parent.CommandElements.IndexOf($Node)
        if($index -gt 0 -and $parent.CommandElements[$index - 1] -is [CommandParameterAst] -and $parent.CommandElements[$index - 1].ParameterName -like 'Pattern*'){ return $true }
    }
    if($parent -is [SwitchStatementAst] -and ($parent.Flags -band [SwitchFlags]::Regex)){ return $true }
    $false
}

function Get-MFCrossPlatformProjectName
{
    #Every file and folder name in the project the file belongs to, by lower-case name, or nothing outside a project.
    #For the module's own code, not what's inside the folders the build reads code from, such as source/functions/lists,
    #as the build puts their code into the .psm1, so they aren't there when the module runs. A test or a script, which
    #reads source files by path, gets every name
    [CmdletBinding()]
    [OutputType([hashtable])]
    PARAM([string]$File)
    if(!$File){ return }
    $folder = Split-Path -Path $File -Parent
    while($folder -and !(Test-Path -LiteralPath (Join-Path $folder 'moduleForgeConfig.xml'))){ $folder = Split-Path -Path $folder -Parent }
    if(!$folder){ return }
    #A path inside one of the folders the build reads code from, from the project root
    $inCode = { param([string]$Path) $Path.Substring($folder.Length).TrimStart('\', '/') -match '^source[\\/](functions|public|private|classes|enums|validationClasses)[\\/].' }
    $listed = $null
    #An entry from before the module's own names were kept apart, from a copy loaded earlier at this path, is listed again
    if(!$script:MFProjectNames.TryGetValue($folder, [ref]$listed) -or !$listed.ContainsKey('Runtime') -or ([DateTime]::UtcNow - $listed.At) -gt $script:MFProjectNamesLifetime)
    {
        $names = @{}
        $runtime = @{}
        $skip = '.git','build','node_modules'
        $pending = [System.Collections.Generic.Queue[string]]::new()
        $pending.Enqueue($folder)
        while($pending.Count)
        {
            foreach($child in (Get-ChildItem -LiteralPath $pending.Dequeue() -Force -ErrorAction Ignore))
            {
                if($child.PSIsContainer -and $child.Name -in $skip){ continue }
                $key = $child.Name.ToLowerInvariant()
                $lists = @($names) + @(if(!(& $inCode $child.FullName)){ $runtime })
                foreach($list in $lists)
                {
                    if(!$list.ContainsKey($key)){ $list[$key] = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal) }
                    $null = $list[$key].Add($child.Name)
                }
                if($child.PSIsContainer){ $pending.Enqueue($child.FullName) }
            }
        }
        $listed = @{ Names = $names; Runtime = $runtime; At = [DateTime]::UtcNow }
        $script:MFProjectNames[$folder] = $listed
    }
    if((& $inCode $File) -and $File -notlike '*.Tests.ps1'){ $listed.Runtime }else{ $listed.Names }
}

function Get-MFCrossPlatformFinding
{
    <#
        Every CrossPlatform finding in a file, for the Measure-MFCrossPlatform* rules to return their own from.
        Each check is its own rule, so a project can suppress one by name and keep the others. PSScriptAnalyzer
        passes each rule the same syntax tree, so the first rule to reach a file analyses it, and the others wait
        for its result.

        Code that might only run on one platform, inside an if that checks $IsWindows, $IsLinux or $IsMacOS, or after
        such a check earlier in the function, is reported as Information. Everything else is a Warning.
    #>
    [CmdletBinding()]
    [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
    PARAM(
        [Parameter(Mandatory)]
        [ScriptBlockAst]$ScriptBlockAst,
        [Parameter(Mandatory)]
        [string]$Check
    )
    process{
        #Rules are called for every script block in a file. Only the file's top level is checked, so nothing is reported twice
        if($null -ne $ScriptBlockAst.Parent){ return }
        #Keyed by the file's syntax tree, which every rule is given, so rules run at the same time can't mix up files.
        #Locked on it too, as the rules run at the same time, and would otherwise each analyse the file
        $analysis = $null
        [System.Threading.Monitor]::Enter($ScriptBlockAst)
        try
        {
            if(!$script:MFAnalysisCache.TryGetValue($ScriptBlockAst, [ref]$analysis))
            {
                $analysis = [object[]]@(Get-MFCrossPlatformAnalysis -ScriptBlockAst $ScriptBlockAst)
                $script:MFAnalysisCache.Add($ScriptBlockAst, $analysis)
            }
        }
        finally
        {
            [System.Threading.Monitor]::Exit($ScriptBlockAst)
        }
        $ruleName = "Measure-MFCrossPlatform$Check"
        $analysis.Where{ $_.RuleName -eq $ruleName }
    }
}

function Get-MFCrossPlatformAnalysis
{
    #Runs every check on a file's top-level script block
    [CmdletBinding()]
    [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
    PARAM(
        [Parameter(Mandatory)]
        [ScriptBlockAst]$ScriptBlockAst
    )
    process{
        $findings = [System.Collections.Generic.List[object]]::new()
        $reported = [System.Collections.Generic.HashSet[string]]::new()
        $addFinding = {
            param([Ast]$Node,[string]$Check,[string]$Message)
            #One finding per check for each piece of code, as a string can be found more than one way
            if(!$reported.Add("$Check|$($Node.Extent.StartOffset)")){ return }
            $guarded = Test-MFCrossPlatformGuard -Node $Node
            $findings.Add([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord]@{
                Message           = if($guarded){ "$Message. This might only run on some platforms, as it's near a platform check such as `$IsWindows. If that check keeps it to the platforms it works on, nothing needs changing: this is listed for review" }else{ $Message }
                Extent            = $Node.Extent
                RuleName          = "Measure-MFCrossPlatform$Check"
                Severity          = if($guarded){ 'Information' }else{ 'Warning' }
            })
        }

        $isPathEnvironment = { param([string]$Text) $Text -match '\$env:(PATH|PSModulePath)\b' }

        #Strings, other than here-strings, which are usually blocks of text
        $strings = $ScriptBlockAst.FindAll({ param($item)
            ($item -is [StringConstantExpressionAst] -and $item.StringConstantType -notin 'SingleQuotedHereString','DoubleQuotedHereString') -or
            ($item -is [ExpandableStringExpressionAst] -and $item.StringConstantType -ne 'DoubleQuotedHereString')
        }, $true)
        $projectNames = Get-MFCrossPlatformProjectName -File $ScriptBlockAst.Extent.File

        foreach($string in $strings)
        {
            $value = $string.Value
            $parent = $string.Parent
            if($string -is [StringConstantExpressionAst] -and $parent -is [CommandAst] -and $parent.CommandElements[0] -eq $string)
            {
                #A command name, checked with the commands below
                continue
            }
            $isRegex = Test-MFCrossPlatformRegexContext -Node $string

            if(!$isRegex)
            {
                if($value -match '^(HKLM|HKCU|HKCR|HKU|HKCC):|^Registry::|^HKEY_')
                {
                    & $addFinding $string 'Registry' "'$value' is a registry path, and only Windows has a registry. Keep it inside an `$IsWindows check, or keep the setting in a file that works everywhere"
                }elseif($value -cmatch $script:MFUnixRootPath){
                    & $addFinding $string 'Path' "'$value' is a Linux or macOS folder, and Windows doesn't have it. Build the path from `$HOME, [IO.Path]::GetTempPath() or the module's folder with Join-Path"
                }elseif($value -match '\\'){
                    $isCommandArgument = $parent -is [CommandAst] -or $parent -is [CommandParameterAst]
                    $looksLikePath = $value -match '^[A-Za-z]:\\' -or
                        $value -match '^\.{1,2}\\' -or
                        $value -match '^\\\\[^\\]' -or
                        #A variable followed by \, including scoped ones such as $env:TEMP and $script:root
                        ($string -is [ExpandableStringExpressionAst] -and $value -match '(\$[\w:]+|\$\{[^}]+\}|\))\\[\w.$({-]') -or
                        $value -match '[\w.-]\\[\w.-]+\.[A-Za-z0-9]{1,5}$' -or
                        ($isCommandArgument -and $value -match '^[\w.$-]+(\\[\w.$-]+)+\\?$')
                    #'\' on its own, used to split or join a path, or put into one with .Replace(). Replacing '\' with '/',
                    #or checking for it with .EndsWith('\'), handles Windows paths, which is what cross-platform code should do
                    $isSeparator = $value -eq '\' -and (
                        ($parent -is [InvokeMemberExpressionAst] -and $parent.Member.Extent.Text -in 'Split','Join') -or
                        ($parent -is [InvokeMemberExpressionAst] -and $parent.Member.Extent.Text -eq 'Replace' -and $parent.Arguments.Count -ge 2 -and $parent.Arguments[1] -eq $string) -or
                        ($parent -is [BinaryExpressionAst] -and "$($parent.Operator)" -match 'join'))
                    if($looksLikePath -or $isSeparator)
                    {
                        & $addFinding $string 'Path' "'$value' uses \ as a path separator, and Linux and macOS use /. Use Join-Path, or /, which works on every platform"
                    }
                }
                if($value -match '\.exe$' -and $value -notmatch '\$')
                {
                    & $addFinding $string 'Exe' "'$value' names a .exe, which only Windows uses. Leave the extension off, so the same name works everywhere"
                }
            }

            #Not a string with a web address in it, such as a link in a message, whose path isn't the project's files
            if($projectNames -and !$isRegex -and $value -notmatch '[A-Za-z][A-Za-z0-9+.-]*://')
            {
                #Only strings used as a path: with a separator or a file extension, or a part passed to Join-Path
                $joinPathPart = $parent -is [CommandAst] -and $parent.GetCommandName() -eq 'Join-Path'
                if($joinPathPart -or $value -match '[\\/]' -or $value -match '^[\w.-]+\.[A-Za-z][A-Za-z0-9]{0,4}$')
                {
                    foreach($segment in ($value -split '[\\/]'))
                    {
                        if(!$segment -or $segment -in '.','..' -or $segment -match '[$*?`]'){ continue }
                        $matching = $projectNames[$segment.ToLowerInvariant()]
                        if($matching -and !$matching.Contains($segment))
                        {
                            & $addFinding $string 'FileNameCase' "'$segment' is '$(@($matching)[0])' in the project. File names are case-sensitive on Linux, so it won't be found there. Match the case"
                            break
                        }
                    }
                }
            }
        }

        #Environment variables only Windows sets
        $variables = $ScriptBlockAst.FindAll({ param($item) $item -is [VariableExpressionAst] -and $item.VariablePath.DriveName -eq 'env' }, $true)
        foreach($variable in $variables)
        {
            $name = ($variable.VariablePath.UserPath -replace '^env:','').ToUpperInvariant()
            if($script:MFWindowsEnvironmentVariable.ContainsKey($name))
            {
                & $addFinding $variable 'EnvironmentVariable' "`$env:$name is only set on Windows. Instead, $($script:MFWindowsEnvironmentVariable[$name])"
            }elseif($name -in $script:MFWindowsOnlyEnvironmentVariable){
                & $addFinding $variable 'EnvironmentVariable' "`$env:$name is only set on Windows, and has no equivalent on Linux or macOS. Check `$IsWindows before using it"
            }elseif($script:MFUnixEnvironmentVariable.ContainsKey($name)){
                & $addFinding $variable 'EnvironmentVariable' "`$env:$name is only set on Linux and macOS. Instead, $($script:MFUnixEnvironmentVariable[$name])"
            }elseif($name -in $script:MFUnixOnlyEnvironmentVariable){
                & $addFinding $variable 'EnvironmentVariable' "`$env:$name is only set on Linux and macOS, and has no equivalent on Windows. Check `$IsLinux or `$IsMacOS before using it"
            }
        }

        #Splitting or setting the PATH-style lists with ';', which is ':' on Linux and macOS, or the other way round
        $pathSeparatorFix = @{
            ';' = "Linux and macOS separate them with ':'. Use [IO.Path]::PathSeparator"
            ':' = "Windows separates them with ';', and its paths have : in them, such as C:\. Use [IO.Path]::PathSeparator"
        }
        foreach($binary in $ScriptBlockAst.FindAll({ param($item) $item -is [BinaryExpressionAst] -and "$($item.Operator)" -match 'split|join' }, $true))
        {
            if($binary.Right -is [StringConstantExpressionAst] -and $binary.Right.Value -in ';',':' -and (& $isPathEnvironment $binary.Left.Extent.Text))
            {
                & $addFinding $binary 'PathSeparator' "$($binary.Left.Extent.Text) is split on '$($binary.Right.Value)'. $($pathSeparatorFix[$binary.Right.Value])"
            }
        }
        foreach($call in $ScriptBlockAst.FindAll({ param($item) $item -is [InvokeMemberExpressionAst] -and $item.Member.Extent.Text -eq 'Split' }, $true))
        {
            if($call.Arguments.Count -ge 1 -and $call.Arguments[0] -is [StringConstantExpressionAst] -and $call.Arguments[0].Value -in ';',':' -and (& $isPathEnvironment $call.Expression.Extent.Text))
            {
                & $addFinding $call 'PathSeparator' "$($call.Expression.Extent.Text) is split on '$($call.Arguments[0].Value)'. $($pathSeparatorFix[$call.Arguments[0].Value])"
            }
        }
        foreach($assignment in $ScriptBlockAst.FindAll({ param($item) $item -is [AssignmentStatementAst] }, $true))
        {
            if(!(& $isPathEnvironment $assignment.Left.Extent.Text)){ continue }
            #Variable scopes, such as $env:PATH and ${env:PATH}, and drive letters, such as C:\, have colons that aren't separators
            $listText = $assignment.Right.Extent.Text -replace '\$\{?\w+:[\w()]+\}?','' -replace '(?<![\w])[A-Za-z]:[\\/]',''
            $separator = if($listText -match ';'){ ';' }elseif($listText -match ':'){ ':' }
            if($separator)
            {
                & $addFinding $assignment 'PathSeparator' "$($assignment.Left.Extent.Text) is set with '$separator' between its entries. $($pathSeparatorFix[$separator])"
            }
        }

        #Commands, modules and tools only one platform has
        foreach($command in $ScriptBlockAst.FindAll({ param($item) $item -is [CommandAst] }, $true))
        {
            $name = $command.GetCommandName()
            $first = $command.CommandElements[0]
            if(!$name)
            {
                #Run by path, such as & "$tools\thing.exe"
                if($first.Extent.Text -match '\.exe[''"]?$'){ & $addFinding $first 'Exe' "$($first.Extent.Text) runs a .exe, which only Windows has. Leave the extension off, so the same name works everywhere" }
                continue
            }
            $baseName = Split-Path -Path $name -Leaf
            if($script:MFNativeAlias.ContainsKey($name))
            {
                & $addFinding $first 'Command' "'$name' runs the native $name command on Linux and macOS, not $($script:MFNativeAlias[$name]). Use $($script:MFNativeAlias[$name])"
            }elseif($script:MFWindowsCommand.ContainsKey($name)){
                & $addFinding $first 'Command' "$name is only available on Windows. Instead, $($script:MFWindowsCommand[$name])"
            }elseif($script:MFWindowsCommandPattern.Where({ $name -match $_ }, 'First')){
                & $addFinding $first 'Command' "$name is only available on Windows. Check `$IsWindows before using it, or use a cross-platform alternative"
            }elseif(($baseName -replace '\.exe$','') -in $script:MFWindowsTool -or $baseName -in $script:MFWindowsTool){
                & $addFinding $first 'Exe' "$name is a Windows tool, and isn't on Linux or macOS. Check `$IsWindows before using it, or use a PowerShell command"
            }elseif($baseName -match '\.exe$'){
                & $addFinding $first 'Exe' "$name uses .exe, which only Windows has. Use $($baseName -replace '\.exe$',''), which works everywhere"
            }elseif($script:MFUnixTool.ContainsKey($baseName)){
                $instead = if($script:MFUnixTool[$baseName]){ "use $($script:MFUnixTool[$baseName])" }else{ 'check $IsLinux or $IsMacOS before using it' }
                & $addFinding $first 'Exe' "$name is a Linux and macOS tool, and isn't on Windows. Instead, $instead"
            }

            if($name -in 'Import-Module','ipmo')
            {
                foreach($element in $command.CommandElements | Select-Object -Skip 1)
                {
                    if($element -is [StringConstantExpressionAst] -and $element.Value -in $script:MFWindowsModule)
                    {
                        & $addFinding $element 'Command' "The $($element.Value) module is only available on Windows. Check `$IsWindows before importing it"
                    }
                }
            }
        }
        foreach($using in $ScriptBlockAst.UsingStatements)
        {
            if($using.UsingStatementKind -eq 'Module' -and $using.Name.Value -in $script:MFWindowsModule)
            {
                & $addFinding $using 'Command' "The $($using.Name.Value) module is only available on Windows"
            }
        }

        #The registry classes
        foreach($type in $ScriptBlockAst.FindAll({ param($item) $item -is [TypeExpressionAst] -and $item.TypeName.FullName -match '^(Microsoft\.Win32\.)?Registry(Key)?$' }, $true))
        {
            & $addFinding $type 'Registry' "$($type.Extent.Text) uses the registry, and only Windows has a registry. Keep it inside an `$IsWindows check, or keep the setting in a file that works everywhere"
        }

        $findings.ToArray()
    }
}

#One rule per check, so each can be suppressed on its own, such as:
#    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('Measure-MFCrossPlatformEnvironmentVariable', '', Justification = 'Why')]
#Code a platform check, such as $IsWindows or $IsLinux, might guard is reported as Information, everything else as a Warning

function Measure-MFCrossPlatformPath
{
    <#
        .SYNOPSIS
            A \ in a path, such as "$root\source", '.\file.txt' or 'C:\Temp', which Linux and macOS don't use, or a Linux or macOS folder, such as '/tmp', which Windows doesn't have. Use Join-Path, or /, which works on every platform.
    #>
    [CmdletBinding()]
    [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
    PARAM([Parameter(Mandatory)][ValidateNotNullOrEmpty()][ScriptBlockAst]$ScriptBlockAst)
    process{ Get-MFCrossPlatformFinding -ScriptBlockAst $ScriptBlockAst -Check 'Path' }
}

function Measure-MFCrossPlatformPathSeparator
{
    <#
        .SYNOPSIS
            Splitting or setting $env:PATH or $env:PSModulePath with ';', which is ':' on Linux and macOS, or the other way round. Use [IO.Path]::PathSeparator.
    #>
    [CmdletBinding()]
    [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
    PARAM([Parameter(Mandatory)][ValidateNotNullOrEmpty()][ScriptBlockAst]$ScriptBlockAst)
    process{ Get-MFCrossPlatformFinding -ScriptBlockAst $ScriptBlockAst -Check 'PathSeparator' }
}

function Measure-MFCrossPlatformEnvironmentVariable
{
    <#
        .SYNOPSIS
            Environment variables only one platform sets, such as $env:USERPROFILE and $env:TEMP on Windows, or $env:HOME and $env:USER on Linux and macOS, with what to use instead.
    #>
    [CmdletBinding()]
    [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
    PARAM([Parameter(Mandatory)][ValidateNotNullOrEmpty()][ScriptBlockAst]$ScriptBlockAst)
    process{ Get-MFCrossPlatformFinding -ScriptBlockAst $ScriptBlockAst -Check 'EnvironmentVariable' }
}

function Measure-MFCrossPlatformCommand
{
    <#
        .SYNOPSIS
            Windows-only commands and modules, such as Get-CimInstance, Get-Service and Resolve-DnsName, and aliases such as ls and cat, which run the native command on Linux and macOS.
    #>
    [CmdletBinding()]
    [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
    PARAM([Parameter(Mandatory)][ValidateNotNullOrEmpty()][ScriptBlockAst]$ScriptBlockAst)
    process{ Get-MFCrossPlatformFinding -ScriptBlockAst $ScriptBlockAst -Check 'Command' }
}

function Measure-MFCrossPlatformRegistry
{
    <#
        .SYNOPSIS
            Registry paths, such as HKLM:\, and the registry classes. Only Windows has a registry.
    #>
    [CmdletBinding()]
    [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
    PARAM([Parameter(Mandatory)][ValidateNotNullOrEmpty()][ScriptBlockAst]$ScriptBlockAst)
    process{ Get-MFCrossPlatformFinding -ScriptBlockAst $ScriptBlockAst -Check 'Registry' }
}

function Measure-MFCrossPlatformExe
{
    <#
        .SYNOPSIS
            .exe in a command or file name, tools only Windows has, such as cmd and robocopy, and tools only Linux and macOS have, such as grep and chmod.
    #>
    [CmdletBinding()]
    [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
    PARAM([Parameter(Mandatory)][ValidateNotNullOrEmpty()][ScriptBlockAst]$ScriptBlockAst)
    process{ Get-MFCrossPlatformFinding -ScriptBlockAst $ScriptBlockAst -Check 'Exe' }
}

function Measure-MFCrossPlatformFileNameCase
{
    <#
        .SYNOPSIS
            A path whose case doesn't match the project's file or folder, such as 'Resource' for source/resource. File names are case-sensitive on Linux.
    #>
    [CmdletBinding()]
    [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
    PARAM([Parameter(Mandatory)][ValidateNotNullOrEmpty()][ScriptBlockAst]$ScriptBlockAst)
    process{ Get-MFCrossPlatformFinding -ScriptBlockAst $ScriptBlockAst -Check 'FileNameCase' }
}

Export-ModuleMember -Function Measure-*
