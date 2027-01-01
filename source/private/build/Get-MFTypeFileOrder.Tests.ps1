[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Get-MFTypeFileOrder'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    #Writes each file, named for its key, and returns them in the order given, as Get-MFFolderItems would
    $newFiles = {
        param([System.Collections.Specialized.OrderedDictionary]$Content)
        $folder = New-Item -ItemType Directory -Path (Join-Path $TestDrive ([System.IO.Path]::GetRandomFileName()))
        foreach($name in $Content.Keys)
        {
            $path = Join-Path $folder.FullName "$name.ps1"
            Set-Content -LiteralPath $path -Value $Content[$name]
            [PSCustomObject]@{ Name = "$name.ps1"; Path = $path }
        }
    }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Get-MFTypeFileOrder' {
    It 'Should put <Case>' -ForEach @(
        @{ Case = 'a parent before its child'; Content = [ordered]@{ Apple = 'class Apple : Zfruit {}'; Zfruit = 'class Zfruit {}' }; Expected = 'Zfruit', 'Apple' }
        @{ Case = 'a whole line of parents first'; Content = [ordered]@{ Apple = 'class Apple : Mfruit {}'; Mfruit = 'class Mfruit : Zfood {}'; Zfood = 'class Zfood {}' }; Expected = 'Zfood', 'Mfruit', 'Apple' }
        @{ Case = 'a type inside an interface first'; Content = [ordered]@{ Apple = 'class Apple : System.IComparable[Zfruit] { [int]CompareTo([Zfruit]$other){ return 0 } }'; Zfruit = 'class Zfruit {}' }; Expected = 'Zfruit', 'Apple' }
        @{ Case = 'a parent written in another case first'; Content = [ordered]@{ Apple = 'class Apple : zFRUIT {}'; Zfruit = 'class Zfruit {}' }; Expected = 'Zfruit', 'Apple' }
        @{ Case = 'a parent in a file with another name first'; Content = [ordered]@{ Apple = 'class Apple : Zfruit {}'; Other = 'class Other {}'; Shared = "enum Ripeness { Green }`nclass Zfruit {}" }; Expected = 'Shared', 'Apple', 'Other' }
    ) {
        (Get-MFTypeFileOrder -Item @(& $newFiles $Content)).Name | Should -Be $Expected.ForEach{ "$_.ps1" }
    }

    It 'Should keep the order for <Case>' -ForEach @(
        @{ Case = 'classes with no parents'; Content = [ordered]@{ B = 'class B {}'; A = 'class A {}'; C = 'class C {}' } }
        @{ Case = 'a class that only uses a later one'; Content = [ordered]@{ Apple = "class Apple {`n [Zfruit]`$Like`n [Zfruit] Get(){ return [Zfruit]::new() }`n}"; Zfruit = 'class Zfruit {}' } }
        @{ Case = 'a parent that is already first'; Content = [ordered]@{ A = 'class A {}'; X = 'class X {}'; B = 'class B : A {}' } }
        @{ Case = 'parents from outside the project, and a class that compares with itself'; Content = [ordered]@{ B = 'class B : System.Exception {}'; A = 'class A : System.IEquatable[A] { [bool]Equals([A]$other){ return $true } }' } }
        @{ Case = 'a parent in the same file'; Content = [ordered]@{ B = "class Base {}`nclass B : Base {}"; A = 'class A {}' } }
    ) {
        $files = @(& $newFiles $Content)
        $result = Get-MFTypeFileOrder -Item $files -WarningVariable warnings
        $result.Name | Should -Be $files.Name
        $warnings | Should -BeNullOrEmpty
    }

    It 'Should return the items themselves, and nothing for none' {
        $files = @(& $newFiles ([ordered]@{ A = 'class A {}' }))
        Get-MFTypeFileOrder -Item $files | Should -Be $files[0]
        Get-MFTypeFileOrder -Item @() | Should -BeNullOrEmpty
    }

    It 'Should warn, naming the files, when they inherit from each other, and still return them all' {
        $files = @(& $newFiles ([ordered]@{ First = 'class First {}'; A = "class A : B2 {}`nclass A2 {}"; B = "class B : A2 {}`nclass B2 {}" }))
        $result = Get-MFTypeFileOrder -Item $files -WarningVariable warnings -WarningAction SilentlyContinue
        $result.Name | Sort-Object | Should -Be 'A.ps1', 'B.ps1', 'First.ps1'
        $warnings | Should -HaveCount 1
        "$warnings" | Should -BeLike '*A.ps1 and B.ps1 inherit from each other*'
    }

    It 'Should leave a file it cannot read for the build to report' {
        $files = @(& $newFiles ([ordered]@{ Apple = 'class Apple : Zfruit {}'; Zfruit = 'class Zfruit {}' })) + [PSCustomObject]@{ Name = 'Gone.ps1'; Path = (Join-Path $TestDrive 'Gone.ps1') }
        (Get-MFTypeFileOrder -Item $files).Name | Should -Be 'Zfruit.ps1', 'Apple.ps1', 'Gone.ps1'
    }
}
