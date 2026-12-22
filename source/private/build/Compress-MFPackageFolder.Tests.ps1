[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    #Load This File
    $functionName = 'Compress-MFPackageFolder'
    . ($PSCommandPath -replace '\.tests\.ps1$','.ps1')

    #A folder shaped like an unpacked package: its own files, one of them a dotfile, and a module that ships one too
    $folder = Join-Path $TestDrive 'unpacked'
    $null = New-Item -ItemType Directory -Path (Join-Path $folder '_rels'), (Join-Path $folder 'resource/settings')
    Set-Content -Path (Join-Path $folder 'PackModule.nuspec') -Value '<package />' -NoNewline
    Set-Content -Path (Join-Path $folder 'PackModule.psm1') -Value 'function Get-Thing { 1 }' -NoNewline
    Set-Content -Path (Join-Path $folder '_rels/.rels') -Value '<Relationships />' -NoNewline
    Set-Content -Path (Join-Path $folder 'resource/settings/.settings') -Value 'a dotfile' -NoNewline
    Set-Content -Path (Join-Path $folder 'resource/settings/plain file.txt') -Value 'a plain file' -NoNewline

    #Each entry's name and text, read straight from the zip, as no extract step should get a say in what's there
    function Get-ZipText
    {
        param([string]$ZipPath)
        $entries = @{}
        $zip = [System.IO.Compression.ZipFile]::OpenRead($ZipPath)
        try{
            foreach($entry in $zip.Entries | Where-Object { !$_.FullName.EndsWith('/') })
            {
                $reader = [System.IO.StreamReader]::new($entry.Open())
                try{ $entries[$entry.FullName] = $reader.ReadToEnd() }finally{ $reader.Dispose() }
            }
        }finally{
            $zip.Dispose()
        }
        $entries
    }
}

Describe 'Check Clean Environment' {
    It 'Should have loaded the function directly, not from an imported module' {
        (Get-Command $functionName).Source | Should -BeNullOrEmpty
    }
}

Describe 'Compress-MFPackageFolder' {
    BeforeAll{
        $package = Join-Path $TestDrive 'PackModule.1.0.0.nupkg'
        Compress-MFPackageFolder -Path $folder -DestinationPath $package
        $packed = Get-ZipText -ZipPath $package
    }

    It 'Should pack every file, with / between the folders in its name' {
        $packed.Keys | Sort-Object | Should -Be (@('_rels/.rels', 'PackModule.nuspec', 'PackModule.psm1', 'resource/settings/.settings', 'resource/settings/plain file.txt') | Sort-Object)
    }

    It 'Should pack <Name>, a file whose name starts with a dot, on every platform' -ForEach @(
        @{ Name = '_rels/.rels'; Text = '<Relationships />' }
        @{ Name = 'resource/settings/.settings'; Text = 'a dotfile' }
    ) {
        $packed[$Name] | Should -BeExactly $Text
    }

    It 'Should pack each file as it is' {
        $packed['PackModule.psm1'] | Should -BeExactly 'function Get-Thing { 1 }'
        $packed['resource/settings/plain file.txt'] | Should -BeExactly 'a plain file'
    }

    It 'Should pack a file Windows marks as hidden' -Skip:(!$IsWindows) {
        $hiddenFolder = Join-Path $TestDrive 'withHidden'
        $null = New-Item -ItemType Directory -Path $hiddenFolder
        $hidden = New-Item -ItemType File -Path (Join-Path $hiddenFolder 'hidden.txt') -Value 'hidden'
        $hidden.Attributes = $hidden.Attributes -bor [IO.FileAttributes]::Hidden
        $hiddenPackage = Join-Path $TestDrive 'hidden.zip'
        Compress-MFPackageFolder -Path $hiddenFolder -DestinationPath $hiddenPackage
        (Get-ZipText -ZipPath $hiddenPackage)['hidden.txt'] | Should -BeExactly 'hidden'
    }

    It 'Should replace the file that is there, and leave nothing else beside it' {
        $replaced = Join-Path $TestDrive 'replace/PackModule.1.0.0.nupkg'
        $null = New-Item -ItemType Directory -Path (Split-Path $replaced -Parent)
        Set-Content -Path $replaced -Value 'the package as it was'
        Compress-MFPackageFolder -Path $folder -DestinationPath $replaced
        (Get-ZipText -ZipPath $replaced).Count | Should -Be 5
        (Get-ChildItem -Path (Split-Path $replaced -Parent) -Force).Name | Should -Be 'PackModule.1.0.0.nupkg'
    }

    It 'Should take paths relative to the current location' {
        Push-Location $TestDrive
        try{
            Compress-MFPackageFolder -Path './unpacked' -DestinationPath './relative.zip'
        }finally{
            Pop-Location
        }
        (Get-ZipText -ZipPath (Join-Path $TestDrive 'relative.zip')).Count | Should -Be 5
    }

    It 'Should leave the file that is there as it was, and nothing beside it, when the folder can''t be packed' {
        $kept = Join-Path $TestDrive 'kept/PackModule.1.0.0.nupkg'
        $null = New-Item -ItemType Directory -Path (Split-Path $kept -Parent)
        Set-Content -Path $kept -Value 'the package as it was' -NoNewline
        { Compress-MFPackageFolder -Path (Join-Path $TestDrive 'noSuchFolder') -DestinationPath $kept } | Should -Throw '*noSuchFolder*'
        Get-Content -Path $kept -Raw | Should -BeExactly 'the package as it was'
        (Get-ChildItem -Path (Split-Path $kept -Parent) -Force).Name | Should -Be 'PackModule.1.0.0.nupkg'
    }
}
