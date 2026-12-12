[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeDiscovery{
    $safe = @(
        @{ Name = 'Contoso' }
        @{ Name = 'Contoso.Tools' }
        @{ Name = 'Az.Accounts' }
        @{ Name = 'posh-git' }
        @{ Name = '7Zip4Powershell' }
        @{ Name = 'My_Module' }
        @{ Name = 'Console' }
    )
    $unsafe = @(
        @{ Reason = 'the parent folder'; Name = '..' }
        @{ Reason = 'the current folder'; Name = '.' }
        @{ Reason = 'a parent folder before a name'; Name = '../Escape' }
        @{ Reason = 'two dots inside'; Name = 'My..Module' }
        @{ Reason = 'a dot at the end'; Name = 'MyModule.' }
        @{ Reason = 'a forward slash'; Name = 'My/Module' }
        @{ Reason = 'a backslash'; Name = 'My\Module' }
        @{ Reason = 'a wildcard'; Name = 'My*' }
        @{ Reason = 'a character class'; Name = 'My[a]Module' }
        @{ Reason = 'a question mark'; Name = 'My?Module' }
        @{ Reason = 'a colon'; Name = 'C:Module' }
        @{ Reason = 'a space'; Name = 'My Module' }
        @{ Reason = 'a leading hyphen'; Name = '-Module' }
        @{ Reason = 'a leading dot'; Name = '.Module' }
        @{ Reason = 'a non-ASCII letter'; Name = "Modul$([char]0x00E9)" }
        @{ Reason = 'a Windows device name'; Name = 'CON' }
        @{ Reason = 'a Windows device name in lower case'; Name = 'nul' }
        @{ Reason = 'a Windows device name before a dot'; Name = 'COM1.Tools' }
        @{ Reason = 'an empty name'; Name = '' }
    )
}

BeforeAll{
    #Load This File (the function lives alongside this test in source/private)
    $fileName = $PSCommandPath -replace '\.tests\.ps1$','.ps1'
    $functionName = 'Test-MFModuleName'
    . $fileName
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the script directly, not from the module' {
        (get-command $functionName).source | should -BeNullOrEmpty
    }
}

Describe 'Test-MFModuleName accepts <Name>' -ForEach $safe {
    It 'Should return true' {
        Test-MFModuleName -Name $Name | Should -BeTrue
    }
}

Describe 'Test-MFModuleName refuses a name with <Reason>' -ForEach $unsafe {
    It 'Should return false' {
        Test-MFModuleName -Name $Name | Should -BeFalse
    }
}
