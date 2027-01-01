[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Get-MFTypeHelper'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    $read = {
        param([string]$Content, [string]$Group = 'classes')
        Get-MFTypeHelper -Item ([PSCustomObject]@{ name = 'Visitor.ps1'; group = $Group; content = $Content })
    }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFTypeHelper' {
    It 'Should take out the comment and name the type, for <Case>' -ForEach @(
        @{ Case = 'a comment on one line'; Comment = '<#ModuleForgeTypeHelper: ExportAsTypeAccelerator=true; #>' }
        @{ Case = 'a comment over several'; Comment = "<#ModuleForgeTypeHelper:`r`nExportAsTypeAccelerator=true;`r`n#>" }
        @{ Case = 'other spacing and case'; Comment = "<#  moduleforgetypehelper`n  exportastypeaccelerator = TRUE`n#>  " }
    ) {
        $result = & $read "#A visitor`n$Comment`nclass MFVisitor {}`n"
        $result.ExportedTypes | Should -Be 'MFVisitor'
        $result.Content | Should -Be "#A visitor`nclass MFVisitor {}`n"
    }

    It 'Should read one for each type in a file, in order, and leave the others alone' {
        $comment = '<#ModuleForgeTypeHelper: ExportAsTypeAccelerator=true; #>'
        $result = & $read "$comment`nclass MFOne {}`nclass MFTwo {}`n$comment`n#Help for three`n[Flags()]`nenum MFThree { A; B }`n"
        $result.ExportedTypes | Should -Be 'MFOne', 'MFThree'
        $result.Content | Should -Be "class MFOne {}`nclass MFTwo {}`n#Help for three`n[Flags()]`nenum MFThree { A; B }`n"
    }

    It 'Should take out a comment that says false, and export nothing' {
        $result = & $read "<#ModuleForgeTypeHelper: ExportAsTypeAccelerator=false #>`nclass MFVisitor {}"
        $result.ExportedTypes | Should -BeNullOrEmpty
        $result.Content | Should -Be 'class MFVisitor {}'
    }

    It 'Should leave a file as it is when the words are only in <Case>' -ForEach @(
        @{ Case = 'a string'; Content = 'class MFVisitor { [string]$Text = ''<#ModuleForgeTypeHelper: Nonsense=1 #>'' }' }
        @{ Case = 'another comment'; Content = "<# See #ModuleForgeTypeHelper: Nonsense=1 #>`nclass MFVisitor {}" }
        @{ Case = 'no part of it'; Content = 'class MFVisitor {}' }
    ) {
        $result = & $read $Content
        $result.ExportedTypes | Should -BeNullOrEmpty
        $result.Content | Should -Be $Content
    }

    It 'Should stop for <Case>, naming the file and line' -ForEach @(
        @{ Case = 'a setting it doesn''t know'; Content = "`n<#ModuleForgeTypeHelper: Order=1; #>`nclass MFVisitor {}"; Expected = '*Visitor.ps1, line 2, has a setting ModuleForge doesn''t know: Order=1. *' }
        @{ Case = 'a setting with no value'; Content = "`n<#ModuleForgeTypeHelper: ExportAsTypeAccelerator #>`nclass MFVisitor {}"; Expected = '*line 2, has a setting ModuleForge doesn''t know: ExportAsTypeAccelerator. *' }
        @{ Case = 'a value it doesn''t know'; Content = "`n<#ModuleForgeTypeHelper: ExportAsTypeAccelerator=yes; #>`nclass MFVisitor {}"; Expected = '*line 2, has ExportAsTypeAccelerator=yes. It can be true or false' }
        @{ Case = 'no settings'; Content = "`n<#ModuleForgeTypeHelper: #>`nclass MFVisitor {}"; Expected = '*line 2, has no settings. To export MFVisitor, *' }
        @{ Case = 'a line comment'; Content = "`n#ModuleForgeTypeHelper: ExportAsTypeAccelerator=true;`nclass MFVisitor {}"; Expected = '*line 2, has to be a block comment*' }
        @{ Case = 'code between it and the type'; Content = "`n<#ModuleForgeTypeHelper: ExportAsTypeAccelerator=true; #>`n`$x = 1`nclass MFVisitor {}"; Expected = '*line 2, has to be directly ahead of a class or enum' }
        @{ Case = 'a comment after the type'; Content = "class MFVisitor {}`n<#ModuleForgeTypeHelper: ExportAsTypeAccelerator=true; #>"; Expected = '*line 2, has to be directly ahead of a class or enum' }
    ) {
        { & $read $Content } | Should -Throw $Expected
    }

    It 'Should stop in <_>, where there''s no class or enum to export' -ForEach 'functions', 'private', 'validationClasses' {
        { & $read "<#ModuleForgeTypeHelper: ExportAsTypeAccelerator=true; #>`nclass MFVisitor {}" $_ } | Should -Throw '*line 1, only works on a class in source/classes, or an enum in source/enums'
    }

    It 'Should stop for [<Name>], which already means <Means>' -ForEach @(
        @{ Name = 'xml'; Means = 'System.Xml.XmlDocument' }
        @{ Name = 'Version'; Means = 'System.Version' }
        @{ Name = 'console'; Means = 'System.Console' }
    ) {
        { & $read "<#ModuleForgeTypeHelper: ExportAsTypeAccelerator=true; #>`nclass $Name {}" } | Should -Throw "*exports $Name, but *$Name* already means $Means in PowerShell*"
        (& $read "class $Name {}").Content | Should -Be "class $Name {}" -Because 'inside the module, a class can have any name'
    }
}
