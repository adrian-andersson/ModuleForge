#pester:no-parallel group=PSResourceGet
#This file uses PSResourceGet's list of repositories, one file that every process shares and nothing locks
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
param()

BeforeAll{
    $WarningPreference = 'SilentlyContinue'
    #Load This File
    $fileName = ($PSCommandPath -replace '\.tests\.ps1$','.ps1')
    $functionName = 'Resolve-MFModuleCase'
    . $fileName
    
    $TestModuleName = 'ModuleForgeCaseTest'

    #Remove our test module and start clean
    Uninstall-PSResource -Name $TestModuleName -ErrorAction Ignore -Scope CurrentUser

    #Fresh Install our test module. PSGallery can fail for a moment, so it's asked again before every test here fails
    $installError = $null
    for($try = 1; $try -le 3; $try++)
    {
        try{ Install-PSResource $TestModuleName -Repository PSGallery -TrustRepository -Scope CurrentUser -ErrorAction Stop }catch{ $installError = $_ }
        $ModuleBase = (Get-Module $TestModuleName -ListAvailable | Select-Object -First 1).ModuleBase
        if($ModuleBase){ break }
    }
    if(!$ModuleBase){ throw "$TestModuleName couldn't be installed from PSGallery in three tries, so nothing here was tested: $(if($installError){ $installError }else{ 'it gave no error' })" }

    #Now we need to figure out how to do a rename of our module
    #I suspect things from the PSGallery are discoverable with Get-Module, because they won't have this problem
    $ModuleFolder = Split-Path $ModuleBase -Parent
    If($ModuleFolder)
    {
        Rename-Item -Path $ModuleFolder -NewName $TestModuleName.ToLower()
    }
}

Describe 'Check Clean Environment' {
    BeforeAll {
        write-warning "PSCommandPath: $psCommandPath; scriptToLoad: $(($PSCommandPath -replace '\.tests\.ps1$','.ps1'))"
    }
    It 'Should have loaded the script directly, not from the module' {
        ($PSCommandPath -replace '\.tests\.ps1$','.ps1')|should -be $fileName
        (get-command $functionName).source |should -BeNullOrEmpty
    }
}

Describe 'Check Resolve-MFModuleCase with bad case folder' {
    BeforeAll {
        $Result = resolve-MFModuleCase -ModuleName $TestModuleName
    }

    It 'Should have Attempted a rename' {
        $Result.RenameAttempt | Should -Be $true
    }
    It 'Should have case matching Manifest and FolderBase names' {
        $Result.ManifestAndFolderMatch |  Should -Be $true
    }
}

Describe 'Check Resolve-MFModuleCase with good case folder' {
    BeforeAll {
        $Result2 = resolve-MFModuleCase -ModuleName $TestModuleName
    }

    It 'Should not have Attempted a rename' {
        $Result2.RenameAttempt | Should -Be $false
    }
    It 'Should still have case matching Manifest and FolderBase names' {
        $Result2.ManifestAndFolderMatch |  Should -Be $true
    }
}

Describe 'Resolve-MFModuleCase with an explicit ModuleFolder' {
    BeforeAll {
        # By this point the earlier describes have corrected the folder casing, so -Filter matches
        # the now-PascalCase folder on both case-sensitive and case-insensitive filesystems.
        $ModulesRoot = Split-Path (Split-Path (Get-Module $TestModuleName -ListAvailable | Select-Object -First 1).ModuleBase -Parent) -Parent
        $Result3 = Resolve-MFModuleCase -ModuleName $TestModuleName -ModuleFolder $ModulesRoot
    }

    It 'Should resolve the module using the supplied ModuleFolder path' {
        $Result3 | Should -Not -BeNullOrEmpty
    }
    It 'Should report case matching Manifest and FolderBase names' {
        $Result3.ManifestAndFolderMatch | Should -Be $true
    }
}

Describe 'Resolve-MFModuleCase when something holds the folder for a moment' {
    BeforeEach {
        #A module folder in lower case, as a NuGet install leaves it, with its manifest in PascalCase. Named in lower case,
        #so -Filter finds it on a case-sensitive filesystem too
        $heldRoot = Join-Path $TestDrive "held$([guid]::NewGuid().Guid.Substring(0,8))"
        $null = New-Item -ItemType Directory -Path (Join-Path $heldRoot 'heldmodule/1.0.0') -Force
        Set-Content -Path (Join-Path $heldRoot 'heldmodule/1.0.0/HeldModule.psd1') -Value '@{ ModuleVersion = ''1.0.0'' }'
        Mock Start-Sleep {}
        #The real command, for a mock to call once it has failed
        $realRenameItem = Get-Command -Name 'Microsoft.PowerShell.Management\Rename-Item'
    }

    It 'Should rename without waiting when nothing holds the folder' {
        $result = Resolve-MFModuleCase -ModuleName 'heldmodule' -ModuleFolder $heldRoot
        $result.ManifestAndFolderMatch | Should -BeTrue
        Should -Invoke Start-Sleep -Times 0 -Exactly
    }

    It 'Should try the rename again, waiting longer each time' {
        $tries = @{ Count = 0 }
        Mock Rename-Item {
            $tries.Count++
            if($tries.Count -lt 3){ throw [IO.IOException]::new('The process cannot access the file because it is being used by another process') }
            & $realRenameItem -Path $Path -NewName $NewName -Force
        }
        $result = Resolve-MFModuleCase -ModuleName 'heldmodule' -ModuleFolder $heldRoot
        Should -Invoke Rename-Item -Times 3 -Exactly
        Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 1 }
        Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 2 }
        $result.RenameAttempt | Should -BeTrue
        $result.ManifestAndFolderMatch | Should -BeTrue
        (Get-ChildItem -LiteralPath $heldRoot -Directory).Name | Should -BeExactly 'HeldModule'
    }

    It 'Should warn, after 4 tries, when the rename keeps failing' {
        Mock Rename-Item { throw [IO.IOException]::new('The process cannot access the file because it is being used by another process') }
        #Its warnings are written inside .forEach{}, which -WarningVariable doesn't collect, so read the stream itself
        $output = Resolve-MFModuleCase -ModuleName 'heldmodule' -ModuleFolder $heldRoot -WarningAction Continue 3>&1
        Should -Invoke Rename-Item -Times 4 -Exactly
        Should -Invoke Start-Sleep -Times 3 -Exactly
        @($output | Where-Object { $_ -is [Management.Automation.WarningRecord] }).Message | Should -Contain 'Error renaming folder'
        ($output | Where-Object { $_ -isnot [Management.Automation.WarningRecord] }).ManifestAndFolderMatch | Should -BeFalse
        (Get-ChildItem -LiteralPath $heldRoot -Directory).Name | Should -BeExactly 'heldmodule'
    }
}

Describe 'Resolve-MFModuleCase with a module that does not exist' {
    It 'Should warn and return nothing when the module is not installed' {
        $result = Resolve-MFModuleCase -ModuleName 'ThisModuleDefinitelyDoesNotExist99999'
        $result | Should -BeNullOrEmpty
    }
}

AfterAll {
    #Remove our test module and start clean
    Uninstall-PSResource -Name $TestModuleName -ErrorAction Ignore -Scope CurrentUser
}