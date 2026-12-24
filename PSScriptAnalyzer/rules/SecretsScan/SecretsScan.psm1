using namespace System.Management.Automation.Language

#Secrets with a recognisable shape, each with what it is. Matched against strings, comments and bare arguments
$script:MFSecretPattern = @(
    @{ Name = 'GitHub token'; Pattern = '\b(ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{36}\b' }
    @{ Name = 'GitHub fine-grained token'; Pattern = '\bgithub_pat_[A-Za-z0-9_]{60,}' }
    @{ Name = 'AWS access key'; Pattern = '\b(AKIA|ASIA|ABIA|ACCA)[A-Z0-9]{16}\b' }
    @{ Name = 'AWS secret access key'; Pattern = '(?i)aws_?secret_?access_?key\W{0,4}[A-Za-z0-9/+=]{40}\b' }
    @{ Name = 'Azure AD client secret'; Pattern = '(?<![A-Za-z0-9_~.-])[A-Za-z0-9_~.-]{3}\dQ~[A-Za-z0-9_~.-]{31,34}(?![A-Za-z0-9_~.-])' }
    @{ Name = 'Azure DevOps token'; Pattern = '\b[A-Za-z0-9]{76}AZDO[A-Za-z0-9]{4}\b' }
    @{ Name = 'NuGet or PowerShell Gallery API key'; Pattern = '\boy2[a-z0-9]{43}\b' }
    @{ Name = 'npm token'; Pattern = '\bnpm_[A-Za-z0-9]{36}\b' }
    @{ Name = 'PyPI token'; Pattern = '\bpypi-AgEIcHlwaS5vcmc[A-Za-z0-9_-]{50,}' }
    @{ Name = 'Slack token'; Pattern = '\bxox[abposr]-[A-Za-z0-9-]{10,}' }
    @{ Name = 'Slack webhook'; Pattern = 'https://hooks\.slack\.com/services/T[A-Za-z0-9]+/B[A-Za-z0-9]+/[A-Za-z0-9]{16,}' }
    @{ Name = 'Google API key'; Pattern = '\bAIza[0-9A-Za-z_-]{35}\b' }
    @{ Name = 'Stripe live key'; Pattern = '\b(sk|rk)_live_[0-9A-Za-z]{24,}\b' }
    @{ Name = 'JSON web token'; Pattern = '\beyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}' }
)
#The header and then key data, so a header on its own, such as in documentation, isn't reported. The data can follow
#real line breaks, or `n or \n in a one-line string
$script:MFPrivateKeyPattern = '-----BEGIN ((RSA|DSA|EC|OPENSSH|ENCRYPTED|PGP) )?PRIVATE KEY( BLOCK)?-----(\s|`[rn]|\\[rn])*[A-Za-z0-9+/=]{40}'
#Connection string parts that hold a secret. Keys are always a secret. A password could be a placeholder, so it's a Warning
$script:MFConnectionStringPattern = @(
    @{ Name = 'Azure storage account key'; Pattern = '(?i)AccountKey=[A-Za-z0-9+/]{40,}={0,2}'; Severity = 'Error' }
    @{ Name = 'Azure shared access key'; Pattern = '(?i)SharedAccessKey=[A-Za-z0-9+/]{40,}={0,2}'; Severity = 'Error' }
    @{ Name = 'Azure SAS signature'; Pattern = '[?&]sig=[A-Za-z0-9%+/]{40,}'; Severity = 'Error' }
    @{ Name = 'password'; Pattern = '(?i)(?<![A-Za-z])(password|pwd)\s*=\s*(?<value>[^;''"\s$]{4,})'; Severity = 'Warning' }
    #user:password@host. Not a value built at runtime, which has a $ or a brace in it, or one that's plainly an example
    @{ Name = 'password in a web address'; Pattern = '(?i)\b[a-z][a-z0-9+.-]*://[^\s/:@''"<>{}$`]+:(?!(password|pass|pwd)@)(?<value>[^\s/@''"<>{}$`]+)@[\w\[]'; Severity = 'Warning' }
)
#Names that end by saying a value is a secret: $password, $apiKey, $clientSecret, $GitHubToken, Password = ...
#Only the end, so $tokenType or $passwordPolicy aren't read as secrets. Not pwd, which is also $PWD, the current folder
$script:MFSecretName = '(?i)(passw(or)?d|secret|api_?key|access_?key|private_?key|token|credential)s?$'
#Values that are clearly not real: empty, all x or *, <like this>, {like this}, and example wording
$script:MFPlaceholder = '(?i)^(x+|\*+|<.*>|\{.*\}|\[.*\]|your[-_ ].*|.*placeholder.*|.*example.*|.*redacted.*|dummy|test|fake|none|null|n/a|token|secret)$'
#Each file's findings, for the rules after the first. Weak, so a file's entry goes when PSScriptAnalyzer is done with it.
#PSScriptAnalyzer loads a copy of this module for each of its rules, in a runspace of its own, and runs them at the same
#time, so a cache in script scope is never shared. This one is kept once per process, where every copy finds it, keyed
#by this file's path, so two copies of the rule set, such as a project's and ModuleForge's, never share one
$script:MFSharedCacheName = "ModuleForge.ProjectRules.SecretsScan|$PSCommandPath"
[System.Threading.Monitor]::Enter([AppDomain]::CurrentDomain)
try
{
    if($null -eq [AppDomain]::CurrentDomain.GetData($script:MFSharedCacheName))
    {
        [AppDomain]::CurrentDomain.SetData($script:MFSharedCacheName, [System.Runtime.CompilerServices.ConditionalWeakTable[object,object[]]]::new())
    }
}
finally
{
    [System.Threading.Monitor]::Exit([AppDomain]::CurrentDomain)
}
$script:MFSecretsCache = [AppDomain]::CurrentDomain.GetData($script:MFSharedCacheName)

function Get-MFSecretsScanAnalysis
{
    #Runs every check on a file. Messages describe a secret without showing it, as findings end up in pull request comments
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
            param([IScriptExtent]$Extent,[string]$Check,[string]$Message,[string]$Severity)
            if(!$reported.Add("$Check|$($Extent.StartOffset)|$Message")){ return }
            $findings.Add([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord]@{
                Message  = $Message
                Extent   = $Extent
                RuleName = "Measure-MFSecretsScan$Check"
                Severity = $Severity
            })
        }
        #Only a value's length. Even its first characters are part of the secret
        $describe = { param([string]$Value) "$($Value.Length) characters" }

        #Tokens, so comments are checked as well as strings and bare arguments
        $tokens = $null
        $parseErrors = $null
        if($ScriptBlockAst.Extent.File -and (Test-Path -LiteralPath $ScriptBlockAst.Extent.File))
        {
            $null = [Parser]::ParseFile($ScriptBlockAst.Extent.File, [ref]$tokens, [ref]$parseErrors)
        }else{
            $null = [Parser]::ParseInput($ScriptBlockAst.Extent.Text, [ref]$tokens, [ref]$parseErrors)
        }
        #Bare arguments are Generic, or Identifier when they start with a letter, such as -ApiKey oy2...
        $textKinds = 'Comment','StringLiteral','StringExpandable','HereStringLiteral','HereStringExpandable','Generic','Identifier'
        foreach($token in $tokens.Where{ "$($_.Kind)" -in $textKinds })
        {
            $text = $token.Text
            foreach($secret in $script:MFSecretPattern)
            {
                foreach($match in [regex]::Matches($text, $secret.Pattern))
                {
                    & $addFinding $token.Extent 'Token' "$($secret.Name) in the code ($(& $describe $match.Value)). Remove it, revoke it, and read it from a secret store or an environment variable instead" 'Error'
                }
            }
            if($text -match $script:MFPrivateKeyPattern)
            {
                & $addFinding $token.Extent 'PrivateKey' 'A private key is in the code. Remove it, replace the key, and load it from a secret store or a protected file instead' 'Error'
            }
            foreach($part in $script:MFConnectionStringPattern)
            {
                foreach($match in [regex]::Matches($text, $part.Pattern))
                {
                    if($match.Groups['value'].Success -and $match.Groups['value'].Value -match $script:MFPlaceholder){ continue }
                    #A token in a web address is already reported as what it is
                    if($match.Groups['value'].Success -and $script:MFSecretPattern.Where({ $match.Groups['value'].Value -match $_.Pattern }, 'First')){ continue }
                    & $addFinding $token.Extent 'ConnectionString' "Connection string with a secret in it: $($part.Name). Build it at runtime from a secret store or an environment variable instead" $part.Severity
                }
            }
        }

        #Literal values given to something named like a secret
        $isLiteralSecret = {
            param($valueAst)
            #A value with a recognisable shape is already reported as what it is, so it isn't reported again here
            $valueAst -is [StringConstantExpressionAst] -and $valueAst.Value -and $valueAst.Value -notmatch $script:MFPlaceholder -and
                !$script:MFSecretPattern.Where({ $valueAst.Value -match $_.Pattern }, 'First')
        }
        $passwordFix = 'Pass it in as a [SecureString] or [PSCredential], or read it from a secret store or an environment variable'
        foreach($assignment in $ScriptBlockAst.FindAll({ param($item) $item -is [AssignmentStatementAst] -and $item.Operator -eq 'Equals' }, $true))
        {
            $left = $assignment.Left
            if($left -is [ConvertExpressionAst]){ $left = $left.Child }
            $value = if($assignment.Right -is [CommandExpressionAst]){ $assignment.Right.Expression }
            if($left -is [VariableExpressionAst] -and $left.VariablePath.DriveName -ne 'env' -and $left.VariablePath.UserPath -match $script:MFSecretName -and (& $isLiteralSecret $value))
            {
                & $addFinding $assignment.Extent 'Password' "`$$($left.VariablePath.UserPath) is set to a literal value ($(& $describe $value.Value)). $passwordFix" 'Warning'
            }
        }
        foreach($parameter in $ScriptBlockAst.FindAll({ param($item) $item -is [ParameterAst] -and $item.DefaultValue }, $true))
        {
            if($parameter.Name.VariablePath.UserPath -match $script:MFSecretName -and (& $isLiteralSecret $parameter.DefaultValue))
            {
                & $addFinding $parameter.Extent 'Password' "-$($parameter.Name.VariablePath.UserPath) defaults to a literal value ($(& $describe $parameter.DefaultValue.Value)). $passwordFix" 'Warning'
            }
        }
        foreach($hashtable in $ScriptBlockAst.FindAll({ param($item) $item -is [HashtableAst] }, $true))
        {
            foreach($pair in $hashtable.KeyValuePairs)
            {
                $key = if($pair.Item1 -is [StringConstantExpressionAst]){ $pair.Item1.Value }
                $value = if($pair.Item2 -is [PipelineAst] -and $pair.Item2.PipelineElements.Count -eq 1 -and $pair.Item2.PipelineElements[0] -is [CommandExpressionAst]){ $pair.Item2.PipelineElements[0].Expression }
                if($key -match $script:MFSecretName -and (& $isLiteralSecret $value))
                {
                    & $addFinding $pair.Item1.Extent 'Password' "$key is set to a literal value ($(& $describe $value.Value)). $passwordFix" 'Warning'
                }
            }
        }
        foreach($command in $ScriptBlockAst.FindAll({ param($item) $item -is [CommandAst] -and $item.GetCommandName() -eq 'ConvertTo-SecureString' }, $true))
        {
            $literal = $command.CommandElements | Select-Object -Skip 1 | Where-Object { & $isLiteralSecret $_ } | Select-Object -First 1
            if($literal -and ($command.CommandElements | Where-Object { $_ -is [CommandParameterAst] -and $_.ParameterName -like 'AsPlain*' }))
            {
                & $addFinding $command.Extent 'Password' "ConvertTo-SecureString is given a literal value ($(& $describe $literal.Value)), so the secret is in the code. $passwordFix" 'Warning'
            }
        }

        $findings.ToArray()
    }
}

function Get-MFSecretsScanFinding
{
    #The findings for one check. PSScriptAnalyzer gives each rule the same syntax tree, so the first rule to reach a
    #file analyses it, and the others wait for its result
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
        #Locked on the file's syntax tree, as the rules run at the same time, and would otherwise each analyse the file
        $analysis = $null
        [System.Threading.Monitor]::Enter($ScriptBlockAst)
        try
        {
            if(!$script:MFSecretsCache.TryGetValue($ScriptBlockAst, [ref]$analysis))
            {
                $analysis = [object[]]@(Get-MFSecretsScanAnalysis -ScriptBlockAst $ScriptBlockAst)
                $script:MFSecretsCache.Add($ScriptBlockAst, $analysis)
            }
        }
        finally
        {
            [System.Threading.Monitor]::Exit($ScriptBlockAst)
        }
        $ruleName = "Measure-MFSecretsScan$Check"
        $analysis.Where{ $_.RuleName -eq $ruleName }
    }
}

#One rule per check, so each can be suppressed on its own, such as:
#    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('Measure-MFSecretsScanPassword', '', Justification = 'Why')]

function Measure-MFSecretsScanToken
{
    <#
        .SYNOPSIS
            Tokens and API keys in the code, such as GitHub, AWS, Azure, NuGet, npm, Slack, Google and Stripe keys, and JSON web tokens. Remove them, revoke them, and read them at runtime instead.
    #>
    [CmdletBinding()]
    [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
    PARAM([Parameter(Mandatory)][ValidateNotNullOrEmpty()][ScriptBlockAst]$ScriptBlockAst)
    process{ Get-MFSecretsScanFinding -ScriptBlockAst $ScriptBlockAst -Check 'Token' }
}

function Measure-MFSecretsScanPrivateKey
{
    <#
        .SYNOPSIS
            Private keys in the code, such as a PEM private key block. Remove them, replace the key, and load it at runtime instead.
    #>
    [CmdletBinding()]
    [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
    PARAM([Parameter(Mandatory)][ValidateNotNullOrEmpty()][ScriptBlockAst]$ScriptBlockAst)
    process{ Get-MFSecretsScanFinding -ScriptBlockAst $ScriptBlockAst -Check 'PrivateKey' }
}

function Measure-MFSecretsScanConnectionString
{
    <#
        .SYNOPSIS
            Connection strings with a secret in them, such as an Azure AccountKey, SharedAccessKey or SAS signature, or a Password, and web addresses with a password in them.
    #>
    [CmdletBinding()]
    [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
    PARAM([Parameter(Mandatory)][ValidateNotNullOrEmpty()][ScriptBlockAst]$ScriptBlockAst)
    process{ Get-MFSecretsScanFinding -ScriptBlockAst $ScriptBlockAst -Check 'ConnectionString' }
}

function Measure-MFSecretsScanPassword
{
    <#
        .SYNOPSIS
            A literal value given to something named like a password, secret, token or API key, or to ConvertTo-SecureString -AsPlainText.
    #>
    [CmdletBinding()]
    [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
    PARAM([Parameter(Mandatory)][ValidateNotNullOrEmpty()][ScriptBlockAst]$ScriptBlockAst)
    process{ Get-MFSecretsScanFinding -ScriptBlockAst $ScriptBlockAst -Check 'Password' }
}

Export-ModuleMember -Function Measure-*
