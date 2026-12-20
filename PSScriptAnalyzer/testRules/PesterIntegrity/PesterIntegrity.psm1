using namespace System.Management.Automation.Language

#Rules for Pester tests, run on *.Tests.ps1 files only, from PSScriptAnalyzer/testRules. Two kinds: tests that pass
#without checking anything, and tests that check the wrong thing, such as the code's declarations or the mocks

#Should's parameters that take a value. The rest, such as -Be, -Not and -Throw, are switches
$script:MFShouldValue = @('ActualValue','ExpectedValue','ExpectedMessage','ExceptionType','ErrorId','Because','Times','CommandName','ModuleName','ParameterFilter','Scope','ExpectedType','RegularExpression','ExpectedContent','Encoding','ExceptionMessage','FullyQualifiedErrorId','Actual','Expected')

function Get-MFPesterArgument
{
    #A command's arguments, without its metadata: Named, keyed by parameter name, with $true for a switch, and
    #Positional, in order. -WithValue names the parameters that take the next element as their value
    [CmdletBinding()]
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

function Get-MFPesterTest
{
    #Each It in the file, with its name, its body, and whether -ForEach or -TestCases run it once for each item
    [CmdletBinding()]
    PARAM([Parameter(Mandatory)][ScriptBlockAst]$ScriptBlockAst)
    foreach($command in $ScriptBlockAst.FindAll({ $args[0] -is [CommandAst] -and $args[0].GetCommandName() -eq 'It' }, $true))
    {
        $arguments = Get-MFPesterArgument -Command $command -WithValue 'Name','Test','ForEach','TestCases','Tag'
        $body = if($arguments.Named.Test -is [ScriptBlockExpressionAst]){ $arguments.Named.Test }else{ @($arguments.Positional).Where({ $_ -is [ScriptBlockExpressionAst] }, 'First') | Select-Object -First 1 }
        if(!$body){ continue }
        $nameAst = if($arguments.Named.Name){ $arguments.Named.Name }else{ @($arguments.Positional).Where({ $_ -isnot [ScriptBlockExpressionAst] }, 'First') | Select-Object -First 1 }
        $name = if($nameAst -is [StringConstantExpressionAst]){ $nameAst.Value }elseif($nameAst){ $nameAst.Extent.Text }
        [PSCustomObject]@{
            Command  = $command
            Name     = $name
            Body     = $body.ScriptBlock
            Data     = $arguments.Named.ContainsKey('ForEach') -or $arguments.Named.ContainsKey('TestCases')
            Skipped  = $arguments.Named.ContainsKey('Skip') -or $arguments.Named.ContainsKey('Pending')
        }
    }
}

function Get-MFPesterAssertingHelper
{
    #Functions the file defines that assert, so a test that calls one isn't reported as checking nothing
    [CmdletBinding()]
    PARAM([Parameter(Mandatory)][ScriptBlockAst]$ScriptBlockAst)
    $functions = @($ScriptBlockAst.FindAll({ $args[0] -is [FunctionDefinitionAst] }, $true))
    $asserting = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    #Twice, so a helper that calls an asserting helper counts too
    foreach($pass in 1,2)
    {
        foreach($function in $functions)
        {
            if(Test-MFPesterAssertion -Ast $function.Body -Helper $asserting){ $null = $asserting.Add($function.Name) }
        }
    }
    ,$asserting
}

function Test-MFPesterAssertion
{
    #Whether code asserts: Should, Pester 6's Should-*, Assert-*, an asserting helper, a throw, or a script block
    #run from a variable, which may assert, so is given the benefit of the doubt
    [CmdletBinding()]
    PARAM([Parameter(Mandatory)][Ast]$Ast,[System.Collections.Generic.HashSet[string]]$Helper)
    $null -ne $Ast.Find({
        param($node)
        if($node -is [ThrowStatementAst]){ return $true }
        if($node -isnot [CommandAst]){ return $false }
        $name = $node.GetCommandName()
        if(!$name){ return $node.InvocationOperator -ne [TokenKind]::Unknown }
        $name -eq 'Should' -or $name -like 'Should-*' -or $name -like 'Assert-*' -or $name -eq 'Set-ItResult' -or ($Helper -and $Helper.Contains($name))
    }, $true)
}

function Get-MFPesterShould
{
    #Each Should in some code, with its arguments and the subject it checks: the first element of its pipeline, or
    #-ActualValue
    [CmdletBinding()]
    PARAM([Parameter(Mandatory)][Ast]$Ast)
    foreach($should in $Ast.FindAll({ $args[0] -is [CommandAst] -and ($args[0].GetCommandName() -eq 'Should' -or $args[0].GetCommandName() -like 'Should-*') }, $true))
    {
        $arguments = Get-MFPesterArgument -Command $should -WithValue $script:MFShouldValue
        $pipeline = $should.Parent
        $subject = if($arguments.Named.ActualValue -is [Ast]){ $arguments.Named.ActualValue }
            elseif($arguments.Named.Actual -is [Ast]){ $arguments.Named.Actual }
            elseif($pipeline -is [PipelineAst] -and $pipeline.PipelineElements.Count -gt 1){ $pipeline.PipelineElements[0] }
        [PSCustomObject]@{ Command = $should; Name = $should.GetCommandName(); Arguments = $arguments; Subject = $subject }
    }
}

function Get-MFPesterSubjectCommand
{
    #The command a Should subject runs, when it is one call: Get-Thing, (Get-Thing), or { Get-Thing }
    [CmdletBinding()]
    PARAM([Ast]$Subject)
    $inner = $Subject
    while($true)
    {
        if($inner -is [CommandExpressionAst]){ $inner = $inner.Expression; continue }
        if($inner -is [ParenExpressionAst]){ $inner = $inner.Pipeline; continue }
        if($inner -is [ScriptBlockExpressionAst])
        {
            $statements = @($inner.ScriptBlock.EndBlock.Statements)
            if($statements.Count -ne 1){ return }
            $inner = $statements[0]
            continue
        }
        if($inner -is [PipelineAst] -and $inner.PipelineElements.Count -eq 1){ $inner = $inner.PipelineElements[0]; continue }
        break
    }
    if($inner -is [CommandAst]){ $inner }
}

function Get-MFPesterComment
{
    #The file's comments, for whether a line, or the one above it, says why
    [CmdletBinding()]
    PARAM([Parameter(Mandatory)][ScriptBlockAst]$ScriptBlockAst)
    $tokens = $null
    $parseErrors = $null
    if($ScriptBlockAst.Extent.File -and (Test-Path -LiteralPath $ScriptBlockAst.Extent.File))
    {
        $null = [Parser]::ParseFile($ScriptBlockAst.Extent.File, [ref]$tokens, [ref]$parseErrors)
    }else{
        $null = [Parser]::ParseInput($ScriptBlockAst.Extent.Text, [ref]$tokens, [ref]$parseErrors)
    }
    $tokens.Where{ $_.Kind -eq [TokenKind]::Comment }
}

function New-MFPesterRecord
{
    #One finding
    [CmdletBinding()]
    [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord])]
    PARAM([string]$Message,[IScriptExtent]$Extent,[string]$RuleName,[string]$Severity)
    [Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord]@{ Message = $Message; Extent = $Extent; RuleName = $RuleName; Severity = $Severity }
}

function Test-MFPesterEmptyBody
{
    #Whether a script block holds no statements at all
    [CmdletBinding()]
    PARAM([Parameter(Mandatory)][ScriptBlockAst]$Body)
    $blocks = @($Body.BeginBlock, $Body.ProcessBlock, $Body.EndBlock, $Body.DynamicParamBlock) | Where-Object { $_ }
    @($blocks | ForEach-Object { $_.Statements } | Where-Object { $_ }).Count -eq 0
}

function Measure-MFPesterNoAssertion
{
    <#
        .SYNOPSIS
            A test that never asserts.

        .DESCRIPTION
            An It passes unless something in it throws, so one with no Should, Should -Invoke or Assert-MockCalled
            passes whatever the code does, and counts towards coverage without checking any of it. Calls to the file's
            own functions that assert count, as does a script block run from a variable, which may. Skipped and
            pending tests, and empty ones, which Measure-MFPesterEmptyTest reports, are left out.
    #>
    [CmdletBinding()]
    [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
    PARAM(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [ScriptBlockAst]$ScriptBlockAst
    )
    process{
        #Called for every script block in a file. Only the file's top level is searched, so nothing is reported twice
        if($null -ne $ScriptBlockAst.Parent){ return }
        $helpers = Get-MFPesterAssertingHelper -ScriptBlockAst $ScriptBlockAst
        foreach($test in (Get-MFPesterTest -ScriptBlockAst $ScriptBlockAst))
        {
            if($test.Skipped -or (Test-MFPesterEmptyBody -Body $test.Body)){ continue }
            if(Test-MFPesterAssertion -Ast $test.Body -Helper $helpers){ continue }
            New-MFPesterRecord -Extent $test.Command.Extent -RuleName 'Measure-MFPesterNoAssertion' -Severity 'Warning' -Message "The test '$($test.Name)' never asserts, so it passes whatever the code does, unless something throws. Add a Should that checks what the code returns or changes"
        }
    }
}

function Measure-MFPesterEmptyTest
{
    <#
        .SYNOPSIS
            A test with an empty body.

        .DESCRIPTION
            An It with nothing in it passes, so it reads as a passing test of what its name describes. It's often a
            placeholder that was never filled in. Write the test, or mark it with -Skip and a comment saying why it
            waits.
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
        foreach($test in (Get-MFPesterTest -ScriptBlockAst $ScriptBlockAst))
        {
            if($test.Skipped -or !(Test-MFPesterEmptyBody -Body $test.Body)){ continue }
            New-MFPesterRecord -Extent $test.Command.Extent -RuleName 'Measure-MFPesterEmptyTest' -Severity 'Warning' -Message "The test '$($test.Name)' is empty, so it passes without testing anything. Write the test, or add -Skip with a comment saying why it waits"
        }
    }
}

function Measure-MFPesterTautology
{
    <#
        .SYNOPSIS
            A Should that checks a constant.

        .DESCRIPTION
            $true | Should -BeTrue, or 1 | Should -Be 1, checks a value written into the test, not one the code made,
            so it gives the same result whatever the code does. Check what the code returns instead. -Exist and
            -FileContentMatch are left out, as they check the file a path names.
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
        foreach($should in (Get-MFPesterShould -Ast $ScriptBlockAst))
        {
            #Only 'constant | Should', not a constant piped through the code first
            $pipeline = $should.Command.Parent
            if(!$should.Arguments.Named.ContainsKey('ActualValue') -and !$should.Arguments.Named.ContainsKey('Actual') -and !($pipeline -is [PipelineAst] -and $pipeline.PipelineElements.Count -eq 2)){ continue }
            #These check a file the constant names, not the constant
            if(@($should.Arguments.Named.Keys | Where-Object { $_ -in 'Exist' -or $_ -like 'FileContentMatch*' }).Count -gt 0 -or $should.Name -in 'Should-Exist'){ continue }
            $subject = $should.Subject
            if($subject -is [CommandExpressionAst]){ $subject = $subject.Expression }
            $constant = $subject -is [ConstantExpressionAst] -or ($subject -is [VariableExpressionAst] -and $subject.VariablePath.UserPath -in 'true','false','null')
            if(!$constant){ continue }
            New-MFPesterRecord -Extent $should.Command.Parent.Extent -RuleName 'Measure-MFPesterTautology' -Severity 'Warning' -Message "'$($should.Command.Parent.Extent.Text)' checks $($subject.Extent.Text), a value written into the test, so its result never depends on the code. Check what the code returns instead"
        }
    }
}

function Measure-MFPesterThrowAnyError
{
    <#
        .SYNOPSIS
            Should -Throw with no expected message, error ID or exception type.

        .DESCRIPTION
            Should -Throw on its own passes on any error, CommandNotFound and a typo included, so a test of an error
            path still passes when the function is broken, or isn't loaded at all. Say which error is expected: a
            message, as Should -Throw '*not found*', -ErrorId or -ExceptionType. Should -Not -Throw is left alone.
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
        foreach($should in (Get-MFPesterShould -Ast $ScriptBlockAst))
        {
            $named = $should.Arguments.Named
            $throws = if($should.Name -eq 'Should'){ $named.ContainsKey('Throw') -and !$named.ContainsKey('Not') }else{ $should.Name -eq 'Should-Throw' }
            if(!$throws){ continue }
            $expected = @($named.Keys | Where-Object { $_ -in 'ExpectedMessage','ErrorId','ExceptionType','ExceptionMessage','FullyQualifiedErrorId' }).Count -gt 0
            if($expected -or @($should.Arguments.Positional).Count -gt 0){ continue }
            New-MFPesterRecord -Extent $should.Command.Extent -RuleName 'Measure-MFPesterThrowAnyError' -Severity 'Warning' -Message "'$($should.Command.Extent.Text)' passes on any error, a missing command or a typo included, so it can pass when the code is broken. Say which error is expected, with a message such as '*not found*', -ErrorId or -ExceptionType"
        }
    }
}

function Measure-MFPesterMockedSubject
{
    <#
        .SYNOPSIS
            A Should that checks the output of a mocked command.

        .DESCRIPTION
            Calling a mocked command straight from the test runs the mock, not the code, so checking its output tests
            the mock's own script block. Call the function under test, and check what it does with the mock's output.
            Mocks given -ModuleName are left out, as a call from the test runs the real command.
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
        #Each mock, with the Describe, Context and It blocks it sits in, as it applies only to tests inside all of them
        $mocks = foreach($mock in $ScriptBlockAst.FindAll({ $args[0] -is [CommandAst] -and $args[0].GetCommandName() -eq 'Mock' }, $true))
        {
            $arguments = Get-MFPesterArgument -Command $mock -WithValue 'CommandName','MockWith','ParameterFilter','ModuleName','RemoveParameterType','RemoveParameterValidation'
            if($arguments.Named.ContainsKey('ModuleName')){ continue }
            $nameAst = if($arguments.Named.CommandName){ $arguments.Named.CommandName }else{ @($arguments.Positional) | Select-Object -First 1 }
            if($nameAst -isnot [StringConstantExpressionAst]){ continue }
            $blocks = [System.Collections.Generic.List[Ast]]::new()
            for($outer = $mock.Parent; $outer; $outer = $outer.Parent)
            {
                if($outer -is [CommandAst] -and $outer.GetCommandName() -in 'Describe','Context','It'){ $blocks.Add($outer) }
            }
            @{ Name = $nameAst.Value; Blocks = $blocks }
        }
        if(!$mocks){ return }
        foreach($test in (Get-MFPesterTest -ScriptBlockAst $ScriptBlockAst))
        {
            $around = [System.Collections.Generic.HashSet[Ast]]::new()
            for($outer = $test.Command; $outer; $outer = $outer.Parent){ $null = $around.Add($outer) }
            $mocked = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
            foreach($mock in $mocks)
            {
                if(@($mock.Blocks | Where-Object { !$around.Contains($_) }).Count -eq 0){ $null = $mocked.Add($mock.Name) }
            }
            if($mocked.Count -lt 1){ continue }
            foreach($should in (Get-MFPesterShould -Ast $test.Body))
            {
                $command = Get-MFPesterSubjectCommand -Subject $should.Subject
                if(!$command -or !$mocked.Contains("$($command.GetCommandName())")){ continue }
                New-MFPesterRecord -Extent $should.Command.Parent.Extent -RuleName 'Measure-MFPesterMockedSubject' -Severity 'Warning' -Message "The test '$($test.Name)' checks the output of '$($command.GetCommandName())', which is mocked, so it tests the mock rather than the code. Call the function under test, and check what it does with the mock's output"
            }
        }
    }
}

function Measure-MFPesterSkipNoReason
{
    <#
        .SYNOPSIS
            A test skipped with no condition and no reason.

        .DESCRIPTION
            -Skip with no condition, or Set-ItResult -Skipped, -Pending or -Inconclusive, turns a test off for every
            run, and a skipped test is easy to forget. Say why where it's skipped: a comment on the line or the line
            above, or -Because for Set-ItResult. A condition, such as -Skip:(!$IsWindows), is a reason already.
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
        $commentLines = [System.Collections.Generic.HashSet[int]]::new()
        foreach($comment in (Get-MFPesterComment -ScriptBlockAst $ScriptBlockAst))
        {
            for($line = $comment.Extent.StartLineNumber; $line -le $comment.Extent.EndLineNumber; $line++){ $null = $commentLines.Add($line) }
        }
        $blocks = $ScriptBlockAst.FindAll({ $args[0] -is [CommandAst] -and $args[0].GetCommandName() -in 'It','Describe','Context','Set-ItResult' }, $true)
        foreach($command in $blocks)
        {
            $arguments = Get-MFPesterArgument -Command $command -WithValue 'Name','Test','Fixture','ForEach','TestCases','Tag','Because'
            $named = $arguments.Named
            if($command.GetCommandName() -eq 'Set-ItResult')
            {
                if(!($named.Keys -match '^(Skipped|Pending|Inconclusive)$') -or $named.ContainsKey('Because')){ continue }
            }else{
                if(!$named.ContainsKey('Skip')){ continue }
                #A condition is a reason. Only -Skip, or -Skip:$true, turns it off for good
                $value = $named.Skip
                if($value -ne $true -and !($value -is [VariableExpressionAst] -and $value.VariablePath.UserPath -eq 'true')){ continue }
            }
            $line = $command.Extent.StartLineNumber
            if($commentLines.Contains($line) -or $commentLines.Contains($line - 1)){ continue }
            $how = if($command.GetCommandName() -eq 'Set-ItResult'){ 'Add -Because' }else{ 'Add a comment on the line, or the line above, or skip it on a condition' }
            New-MFPesterRecord -Extent $command.Extent -RuleName 'Measure-MFPesterSkipNoReason' -Severity 'Information' -Message "'$($command.GetCommandName())' at line $line turns a test off for every run without saying why, so it's easy to forget. $how, saying why it's skipped and what would bring it back"
        }
    }
}

function Measure-MFPesterInvokeNoCount
{
    <#
        .SYNOPSIS
            Should -Invoke with no -Times or -Exactly.

        .DESCRIPTION
            Should -Invoke on its own checks a mock was called at least once, so a loop that calls it ten times, or a
            call made twice by mistake, still passes. Say how many calls are expected, with -Times, and -Exactly
            when the number must match. Should -Not -Invoke is left alone.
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
        $calls = $ScriptBlockAst.FindAll({ $args[0] -is [CommandAst] -and $args[0].GetCommandName() -in 'Should','Assert-MockCalled' }, $true)
        foreach($call in $calls)
        {
            $arguments = Get-MFPesterArgument -Command $call -WithValue $script:MFShouldValue
            $named = $arguments.Named
            if($call.GetCommandName() -eq 'Should' -and (!$named.ContainsKey('Invoke') -or $named.ContainsKey('Not'))){ continue }
            if($named.ContainsKey('Times') -or $named.ContainsKey('Exactly')){ continue }
            #The command's name, then the count, can both be given by position
            $byPosition = if($named.ContainsKey('CommandName')){ 1 }else{ 2 }
            if(@($arguments.Positional).Count -ge $byPosition){ continue }
            New-MFPesterRecord -Extent $call.Extent -RuleName 'Measure-MFPesterInvokeNoCount' -Severity 'Information' -Message "'$($call.Extent.Text)' passes on any number of calls from one up, so an extra or repeated call goes unnoticed. Say how many are expected, with -Times, and -Exactly when it must match"
        }
    }
}

function Measure-MFPesterInvokeQuery
{
    <#
        .SYNOPSIS
            Should -Invoke on a command that only reads, such as Get-Date or Get-ChildItem.

        .DESCRIPTION
            A command that only reads matters for the value it returns, and the test can check what the code does
            with that value. Checking it was called tests how the code works, so the test fails when the code is
            refactored to get the value another way, though nothing a caller sees has changed. Left alone: a
            -ParameterFilter, which checks what the code asked for, -Times 0 or Should -Not -Invoke, which check
            that work was skipped, and Read-Host, which prompts. A command that changes something, such as Set-,
            Remove- or Invoke-RestMethod, is a side effect worth asserting.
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
        $readVerbs = 'Get','Test','Find','Resolve','Search','Read','Measure','Select','Compare','Format','ConvertTo','ConvertFrom','Join','Split'
        $calls = $ScriptBlockAst.FindAll({ $args[0] -is [CommandAst] -and $args[0].GetCommandName() -in 'Should','Assert-MockCalled' }, $true)
        foreach($call in $calls)
        {
            $arguments = Get-MFPesterArgument -Command $call -WithValue $script:MFShouldValue
            $named = $arguments.Named
            if($call.GetCommandName() -eq 'Should' -and (!$named.ContainsKey('Invoke') -or $named.ContainsKey('Not'))){ continue }
            if($named.ContainsKey('ParameterFilter')){ continue }
            $positional = @($arguments.Positional)
            $nameAst = if($named.ContainsKey('CommandName')){ $named.CommandName }else{ $positional | Select-Object -First 1 }
            if($nameAst -isnot [StringConstantExpressionAst]){ continue }
            $name = $nameAst.Value
            if($name -notlike '*-*' -or $name -eq 'Read-Host' -or ($name -split '-')[0] -notin $readVerbs){ continue }
            #The count can be given by name or by position, after the command's name
            $times = if($named.ContainsKey('Times')){ $named.Times }elseif(!$named.ContainsKey('CommandName')){ $positional | Select-Object -Skip 1 -First 1 }else{ $positional | Select-Object -First 1 }
            if($times -is [ConstantExpressionAst] -and "$($times.Value)" -eq '0'){ continue }
            New-MFPesterRecord -Extent $call.Extent -RuleName 'Measure-MFPesterInvokeQuery' -Severity 'Information' -Message "'$($call.Extent.Text)' checks that '$name', which only reads, was called, so the test breaks when the code gets the value another way. Check the result that uses its value instead, or add -ParameterFilter if what it's asked for matters"
        }
    }
}

function Measure-MFPesterSleep
{
    <#
        .SYNOPSIS
            Start-Sleep in a test.

        .DESCRIPTION
            Every run waits for it, locally and in CI, and a wait long enough on one machine can be too short on a
            slower one. Mock what the code waits for, or wait on the condition itself. For time stamps, such as git
            commit dates, set the time instead, such as GIT_AUTHOR_DATE and GIT_COMMITTER_DATE. A sleep inside a
            Mock is left out, as standing in for something slow, to test a progress message or a timeout, is the point.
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
        foreach($call in $ScriptBlockAst.FindAll({ $args[0] -is [CommandAst] -and $args[0].GetCommandName() -in 'Start-Sleep','sleep' }, $true))
        {
            #A mock that stands in for something slow, to test a progress message or a timeout, is the point of the test
            $inMock = $false
            for($outer = $call.Parent; $outer; $outer = $outer.Parent)
            {
                if($outer -is [CommandAst] -and $outer.GetCommandName() -eq 'Mock'){ $inMock = $true; break }
            }
            if($inMock){ continue }
            New-MFPesterRecord -Extent $call.Extent -RuleName 'Measure-MFPesterSleep' -Severity 'Information' -Message "'$($call.Extent.Text)' makes every run wait, and a wait long enough on one machine can be too short on another. Mock what the code waits for, wait on the condition itself, or set the time, such as GIT_AUTHOR_DATE"
        }
    }
}

function Measure-MFPesterDeclaration
{
    <#
        .SYNOPSIS
            A test that checks a function's parameter declarations.

        .DESCRIPTION
            A test of whether a parameter is mandatory, its type or its ValidateSet, through Get-Command's Parameters
            or Should -HaveParameter, says again what the param() block says, so it changes whenever the code does,
            and a call that tests the behaviour catches a wrong declaration anyway. Tests of an alias are left out, as
            an alias that keeps an old name working guards callers.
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
        #Variables that hold Get-Command's output, anywhere in the file, such as in a BeforeAll
        $commandVariables = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach($assignment in $ScriptBlockAst.FindAll({ $args[0] -is [AssignmentStatementAst] -and $args[0].Left -is [VariableExpressionAst] }, $true))
        {
            if($assignment.Right.Find({ $args[0] -is [CommandAst] -and $args[0].GetCommandName() -eq 'Get-Command' }, $true))
            {
                $null = $commandVariables.Add(($assignment.Left.VariablePath.UserPath -replace '^\w+:', ''))
            }
        }
        foreach($test in (Get-MFPesterTest -ScriptBlockAst $ScriptBlockAst))
        {
            if($test.Body.Find({ $args[0] -is [MemberExpressionAst] -and "$($args[0].Member)" -match '^Alias(es)?$' }, $true)){ continue }
            $declaration = $test.Body.Find({
                param($node)
                if($node -is [CommandAst] -and $node.GetCommandName() -in 'Should','Should-HaveParameter')
                {
                    $arguments = Get-MFPesterArgument -Command $node -WithValue $script:MFShouldValue
                    return ($node.GetCommandName() -eq 'Should-HaveParameter' -or $arguments.Named.ContainsKey('HaveParameter')) -and !$arguments.Named.ContainsKey('Alias')
                }
                if($node -isnot [MemberExpressionAst] -or "$($node.Member)" -notin 'Parameters','ParameterSets'){ return $false }
                $target = $node.Expression
                if($target -is [VariableExpressionAst]){ return $commandVariables.Contains(($target.VariablePath.UserPath -replace '^\w+:', '')) }
                $null -ne $target.Find({ $args[0] -is [CommandAst] -and $args[0].GetCommandName() -eq 'Get-Command' }, $true)
            }, $true)
            if(!$declaration){ continue }
            New-MFPesterRecord -Extent $test.Command.Extent -RuleName 'Measure-MFPesterDeclaration' -Severity 'Information' -Message "The test '$($test.Name)' checks the function's parameter declarations, which says again what its param() block says. Test what the function does when it's called instead, which catches a wrong declaration too. A test that an old name still works as an alias guards callers, so it's left alone"
        }
    }
}

function Measure-MFPesterExistenceTest
{
    <#
        .SYNOPSIS
            A test whose only check is that a command exists.

        .DESCRIPTION
            Get-Command Get-Thing | Should -Not -BeNullOrEmpty can only fail if the file failed to load, and every
            other test of the command fails then too. Test what the command does instead. A check that a command
            does not exist, such as a private function staying private, and Get-Command -Module, which checks what a
            built package exports, are left alone.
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
        foreach($test in (Get-MFPesterTest -ScriptBlockAst $ScriptBlockAst))
        {
            $shoulds = @(Get-MFPesterShould -Ast $test.Body)
            if($shoulds.Count -lt 1){ continue }
            $existsOnly = @($shoulds | Where-Object {
                $command = Get-MFPesterSubjectCommand -Subject $_.Subject
                #Get-Command -Module checks which module a command comes from, as a test of a built package does
                $fromModule = $command -and @($command.CommandElements | Where-Object { $_ -is [CommandParameterAst] -and $_.ParameterName -like 'Module*' }).Count -gt 0
                !($command -and $command.GetCommandName() -eq 'Get-Command' -and !$fromModule -and $_.Arguments.Named.ContainsKey('Not'))
            }).Count -eq 0
            if(!$existsOnly){ continue }
            New-MFPesterRecord -Extent $test.Command.Extent -RuleName 'Measure-MFPesterExistenceTest' -Severity 'Information' -Message "The test '$($test.Name)' only checks that a command exists, which fails only when the file doesn't load, and every other test of it fails then too. Test what the command does instead"
        }
    }
}

function Measure-MFPesterNotThrowOnly
{
    <#
        .SYNOPSIS
            A test whose only check is Should -Not -Throw.

        .DESCRIPTION
            A function that does nothing at all passes Should -Not -Throw, so a test with no other check only shows
            the code ran. Check what it returned or changed as well.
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
        $helpers = Get-MFPesterAssertingHelper -ScriptBlockAst $ScriptBlockAst
        foreach($test in (Get-MFPesterTest -ScriptBlockAst $ScriptBlockAst))
        {
            $shoulds = @(Get-MFPesterShould -Ast $test.Body)
            if($shoulds.Count -lt 1){ continue }
            $notThrowOnly = @($shoulds | Where-Object {
                $named = $_.Arguments.Named
                !(($_.Name -eq 'Should' -and $named.ContainsKey('Not') -and $named.ContainsKey('Throw')) -or $_.Name -eq 'Should-NotThrow')
            }).Count -eq 0
            if(!$notThrowOnly){ continue }
            #Any other kind of assertion, such as Assert-MockCalled or a helper, is a check of its own
            $other = $test.Body.Find({
                param($node)
                if($node -isnot [CommandAst]){ return $false }
                $name = $node.GetCommandName()
                if(!$name){ return $node.InvocationOperator -ne [TokenKind]::Unknown }
                $name -like 'Assert-*' -or $helpers.Contains($name)
            }, $true)
            if($other){ continue }
            New-MFPesterRecord -Extent $test.Command.Extent -RuleName 'Measure-MFPesterNotThrowOnly' -Severity 'Information' -Message "The test '$($test.Name)' only checks that nothing throws, which a function that does nothing passes too. Check what it returns or changes as well"
        }
    }
}

function Measure-MFPesterDuplicate
{
    <#
        .SYNOPSIS
            Two tests in one block with the same name or the same body.

        .DESCRIPTION
            A copy of a test adds to the count without testing anything new, and two tests with one name can't be
            told apart in the results. Merge them, or use -ForEach for the same check on different data. Tests that
            already use -ForEach or -TestCases, skipped tests, and names with <placeholders>, are left out.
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
        $seen = @{}
        foreach($test in (Get-MFPesterTest -ScriptBlockAst $ScriptBlockAst))
        {
            if($test.Data -or $test.Skipped){ continue }
            #The block the test sits in: tests in different Describe or Context blocks can share a name
            $parent = $test.Command.Parent
            while($parent -and $parent -isnot [ScriptBlockAst]){ $parent = $parent.Parent }
            $where = "$($parent.Extent.StartOffset)"
            $keys = @(
                if($test.Name -and $test.Name -notmatch '<'){ @{ Key = "$where|name|$($test.Name)"; What = 'name' } }
                if(!(Test-MFPesterEmptyBody -Body $test.Body)){ @{ Key = "$where|body|$(($test.Body.Extent.Text -replace '\s+', ' ').Trim())"; What = 'body' } }
            )
            foreach($key in $keys)
            {
                if($seen.ContainsKey($key.Key))
                {
                    $first = $seen[$key.Key]
                    New-MFPesterRecord -Extent $test.Command.Extent -RuleName 'Measure-MFPesterDuplicate' -Severity 'Information' -Message "The test '$($test.Name)' has the same $($key.What) as '$($first.Name)' at line $($first.Command.Extent.StartLineNumber), in the same block. Merge them, or use -ForEach for the same check on different data"
                    break
                }
                $seen[$key.Key] = $test
            }
        }
    }
}
Export-ModuleMember -Function Measure-*
