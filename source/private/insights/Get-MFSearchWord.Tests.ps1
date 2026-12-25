BeforeAll{
    #Load This File
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
}

Describe 'Get-MFSearchWord' {
    It 'Should split names, drop common words, and give plurals and verb endings as one word' {
        Get-MFSearchWord -Text 'Reads the words of its reports', 'Get-ReportWord' | Should -Be @('read', 'word', 'report', 'get', 'report', 'word')
        Get-MFSearchWord -Text 'Copies one copy' | Should -Be @('copy', 'copy')
    }
    It 'Should leave out short words, unless it''s for a search' {
        Get-MFSearchWord -Text 'find a page by its id' | Should -Be @('find', 'page')
        Get-MFSearchWord -Text 'find a word by its id' -ForSearch | Should -Be @('find', 'word', 'id')
    }
    It 'Should give the forms of a word as one, for a search: <Forms>' -ForEach @(
        @{ Forms = 'line', 'lines', 'lined' }
        @{ Forms = 'cache', 'cached', 'caches', 'caching' }
        @{ Forms = 'map', 'maps', 'mapped', 'mapping' }
        @{ Forms = 'copy', 'copies', 'copied', 'copying' }
        @{ Forms = 'match', 'matches', 'matched' }
    ) {
        @(Get-MFSearchWord -Text $Forms -ForSearch | Select-Object -Unique).Count | Should -Be 1
    }
    It 'Should keep digits, runs of capitals and other alphabets, for a search' {
        Get-MFSearchWord -Text 'sha256', 'PSGallery', 'Get-MFH1FromPath', "caf$([char]0xE9)" -ForSearch | Should -Be @('sha256', 'ps', 'gallery', 'get', 'mfh1', 'path', "caf$([char]0xE9)")
    }
    It 'Should give nothing for empty text, or none' {
        Get-MFSearchWord -Text '' | Should -BeNullOrEmpty
        Get-MFSearchWord -Text @() | Should -BeNullOrEmpty
    }
}