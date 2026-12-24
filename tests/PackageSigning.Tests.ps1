# NOTE: This lives in the dedicated /tests folder as the scripts under test are resource templates,
# and neither source/resource nor its tests are discovered alongside functions.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='PSScriptAnalyzer cannot see Pester BeforeAll scoping')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingConvertToSecureStringWithPlainText', '', Justification='The password of a certificate made for one test, and random')]
param()

BeforeAll{
    #Walk up from this test to the project root, so it runs the same from any working directory
    $projectRoot = $PSScriptRoot
    while(!(test-path (join-path -path $projectRoot -childPath 'moduleForgeConfig.xml'))){ $projectRoot = split-path -path $projectRoot -parent; if(!$projectRoot){ throw 'Unable to find moduleForgeConfig.xml above this test' } }
    $scripts = join-path -path $projectRoot -childPath 'source/resource/scripts'
    $listScript = join-path -path $scripts -childPath 'signing/Get-MFSigningFile.ps1'
    $signScript = join-path -path $scripts -childPath 'signing/Invoke-MFPackageSigning.ps1'
    $checkScript = join-path -path $scripts -childPath 'signing/Test-MFPackageSignature.ps1'
    $trustScript = join-path -path $scripts -childPath 'signing/Add-MFSigningTrust.ps1'

    $newPackage = {
        param([string]$Path, [Collections.IDictionary]$File)
        Remove-Item -LiteralPath $Path -ErrorAction SilentlyContinue
        $zip = [IO.Compression.ZipFile]::Open($Path, 'Create')
        try{
            foreach($name in $File.Keys)
            {
                $stream = $zip.CreateEntry($name).Open()
                try{
                    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($File[$name])
                    $stream.Write($bytes, 0, $bytes.Length)
                }finally{
                    $stream.Dispose()
                }
            }
        }finally{
            $zip.Dispose()
        }
    }
    #A module with validators, a format file, and a script under resource/, which is never signed
    $moduleFiles = {
        [ordered]@{
            'SignModule.nuspec' = '<package />'
            'SignModule.psd1' = "@{`r`n    RootModule = 'SignModule.psm1'`r`n    ModuleVersion = '1.2.0'`r`n    GUID = '5b3f0b5e-6a0a-4d0a-9a53-0f3c5a5f2f11'`r`n    ScriptsToProcess = @('SignModule.Validators.ps1')`r`n    FormatsToProcess = 'SignModule.Format.ps1xml'`r`n    FunctionsToExport = 'Get-Thing'`r`n}`r`n"
            #With a byte order mark, as Copy-MFPackageVersion.ps1 gives a file with characters outside ASCII
            'SignModule.psm1' = "$([char]0xFEFF)function Get-Thing {`n    'caf$([char]0xE9)'`n}`n"
            'SignModule.Validators.ps1' = "class ThingValidator {}`r`n"
            'SignModule.Format.ps1xml' = '<Configuration><ViewDefinitions></ViewDefinitions></Configuration>'
            'resource/planted.ps1' = "'not signed'"
            '_rels/.rels' = '<Relationships />'
        }
    }
    $readEntry = {
        param([string]$Path, [string]$Name)
        $zip = [IO.Compression.ZipFile]::OpenRead($Path)
        try{
            $reader = [IO.StreamReader]::new($zip.GetEntry($Name).Open())
            try{ $reader.ReadToEnd() }finally{ $reader.Dispose() }
        }finally{
            $zip.Dispose()
        }
    }
    #Changes one file in a package, or adds one
    $setEntry = {
        param([string]$Path, [string]$Name, [string]$Text)
        $zip = [IO.Compression.ZipFile]::Open($Path, 'Update')
        try{
            $entry = $zip.GetEntry($Name)
            if($entry){ $entry.Delete() }
            $writer = [IO.StreamWriter]::new($zip.CreateEntry($Name).Open(), [Text.UTF8Encoding]::new($false))
            try{ $writer.Write($Text) }finally{ $writer.Dispose() }
        }finally{
            $zip.Dispose()
        }
    }
    $filesSigned = 'SignModule.psd1', 'SignModule.psm1', 'SignModule.Validators.ps1', 'SignModule.Format.ps1xml'
}

Describe 'Get-MFSigningFile' {
    BeforeEach{
        $package = Join-Path $TestDrive 'SignModule.1.2.0.nupkg'
        $files = & $moduleFiles
    }

    It 'lists the manifest first, then what it loads, and nothing under resource' {
        & $newPackage $package $files
        & $listScript -PackagePath $package -ModuleName SignModule | Should -Be $filesSigned
    }

    It 'lists each file once, as the package names it, and leaves out an assembly and a table naming another module' {
        $files['SignModule.psd1'] = "@{ RootModule = '.\signmodule.psm1'; ModuleVersion = '1.2.0'; NestedModules = @('SignModule.psm1', 'lib.dll', @{ ModuleName = 'Other'; ModuleVersion = '1.0' }) }"
        & $newPackage $package $files
        & $listScript -PackagePath $package -ModuleName SignModule | Should -Be 'SignModule.psd1', 'SignModule.psm1'
    }

    It 'stops when the manifest names <Name>' -ForEach @(
        @{ Name = 'resource/planted.ps1'; Expected = '*Nothing under resource/ or bin/ is signed*' }
        @{ Name = '.\resource\planted.ps1'; Expected = '*Nothing under resource/ or bin/ is signed*' }
        @{ Name = '../outside.ps1'; Expected = '*outside the package*' }
        @{ Name = 'C:\outside.ps1'; Expected = '*outside the package*' }
        @{ Name = 'Missing.ps1'; Expected = '*doesn''t have it*' }
    ) {
        $files['SignModule.psd1'] = "@{ RootModule = 'SignModule.psm1'; ModuleVersion = '1.2.0'; ScriptsToProcess = @('$Name') }"
        & $newPackage $package $files
        { & $listScript -PackagePath $package -ModuleName SignModule } | Should -Throw $Expected
    }

    It 'stops when the package has no manifest' {
        $files.Remove('SignModule.psd1')
        & $newPackage $package $files
        { & $listScript -PackagePath $package -ModuleName SignModule } | Should -Throw '*has no SignModule.psd1*'
    }
}

Describe 'Add-MFSigningTrust' {
    #What would add to a certificate store is never reached here: each of these stops first
    It 'refuses to trust anything on a machine that isn''t a hosted runner: <Name>' -ForEach @(
        @{ Name = 'a developer''s machine'; Environment = @{} }
        @{ Name = 'a self-hosted GitHub runner'; Environment = @{ GITHUB_ACTIONS = 'true'; RUNNER_ENVIRONMENT = 'self-hosted' } }
        @{ Name = 'a self-hosted Azure DevOps agent'; Environment = @{ TF_BUILD = 'True'; AGENT_ISSELFHOSTED = '1' } }
        @{ Name = 'an agent that doesn''t say'; Environment = @{ TF_BUILD = 'True' } }
    ) {
        $names = 'GITHUB_ACTIONS', 'RUNNER_ENVIRONMENT', 'TF_BUILD', 'AGENT_ISSELFHOSTED'
        $saved = @{}
        foreach($item in $names){ $saved[$item] = [Environment]::GetEnvironmentVariable($item); [Environment]::SetEnvironmentVariable($item, $Environment[$item]) }
        try{
            { & $trustScript -Path (Join-Path $TestDrive 'none.p7b') -Thumbprint ('ab' * 32) } | Should -Throw '*only trusts a certificate on a runner that GitHub or Microsoft hosts*'
        }finally{
            foreach($item in $names){ [Environment]::SetEnvironmentVariable($item, $saved[$item]) }
        }
    }
}

Describe 'Signing without Windows' -Skip:$IsWindows {
    It 'stops, saying it needs a Windows runner' {
        $password = ConvertTo-SecureString -String 'x' -AsPlainText -Force
        { & $signScript -PackagePath 'x.nupkg' -ModuleName x -CertificatePath 'x.pfx' -CertificatePassword $password } | Should -Throw '*Run it on a Windows runner*'
        { & $checkScript -PackagePath 'x.nupkg' -UnsignedPackagePath 'y.nupkg' -ModuleName x -Thumbprint ('ab' * 32) } | Should -Throw '*Run it on a Windows runner*'
    }
}

Describe 'Signing a package' -Skip:(!$IsWindows) {
    BeforeAll{
        #Made in memory and as a file in TestDrive, and never added to a certificate store
        $password = ConvertTo-SecureString -String ([guid]::NewGuid().Guid) -AsPlainText -Force
        $newCertificate = {
            param([string]$Path, [int]$FromDays = -1, [int]$ToDays = 90, [string]$Usage = '1.3.6.1.5.5.7.3.3', [switch]$PublicOnly)
            $rsa = [Security.Cryptography.RSA]::Create(2048)
            try{
                $request = [Security.Cryptography.X509Certificates.CertificateRequest]::new('CN=ModuleForge Test Signing', $rsa, 'SHA256', [Security.Cryptography.RSASignaturePadding]::Pkcs1)
                $usages = [Security.Cryptography.OidCollection]::new()
                $null = $usages.Add([Security.Cryptography.Oid]::new($Usage))
                $request.CertificateExtensions.Add([Security.Cryptography.X509Certificates.X509EnhancedKeyUsageExtension]::new($usages, $true))
                $made = $request.CreateSelfSigned([DateTimeOffset]::UtcNow.AddDays($FromDays), [DateTimeOffset]::UtcNow.AddDays($ToDays))
                $source = if($PublicOnly){ [Security.Cryptography.X509Certificates.X509Certificate2]::new($made.RawData) }else{ $made }
                [IO.File]::WriteAllBytes($Path, $source.Export('Pfx', [Net.NetworkCredential]::new('', $password).Password))
                $made.GetCertHashString([Security.Cryptography.HashAlgorithmName]::SHA256).ToLower()
            }finally{
                $rsa.Dispose()
            }
        }
        $pfx = Join-Path $TestDrive 'signing.pfx'
        $thumbprint = & $newCertificate $pfx

        #The real commands, found before they're mocked, as a mock calling its own name calls itself
        $realSet = Get-Command -Name Set-AuthenticodeSignature -CommandType Cmdlet
        $realGet = Get-Command -Name Get-AuthenticodeSignature -CommandType Cmdlet
        #Signs for real, but asks no timestamp server
        $signReal = { $null = & $realSet -LiteralPath $LiteralPath -Certificate $Certificate -HashAlgorithm SHA256 }
        #What this machine reads, with the two things it can't have: a trusted root, so UnknownError is taken as Valid,
        #and a timestamp. A changed file still reads HashMismatch, and an unsigned one NotSigned
        $readReal = {
            $real = & $realGet -LiteralPath $LiteralPath
            [PSCustomObject]@{
                Status = $(if($real.Status -eq 'UnknownError' -and $real.SignerCertificate){ 'Valid' }else{ "$($real.Status)" })
                StatusMessage = $real.StatusMessage
                SignerCertificate = $real.SignerCertificate
                TimeStamperCertificate = $(if($real.SignerCertificate){ 'a timestamp' })
            }
        }
        Mock -CommandName Start-Sleep -MockWith {}
    }

    BeforeEach{
        Mock -CommandName Set-AuthenticodeSignature -MockWith $signReal
        Mock -CommandName Get-AuthenticodeSignature -MockWith $readReal
        $built = Join-Path $TestDrive 'built.nupkg'
        $package = Join-Path $TestDrive 'SignModule.1.2.0.nupkg'
        & $newPackage $built (& $moduleFiles)
        Copy-Item -LiteralPath $built -Destination $package -Force
        $builtHash = (Get-FileHash -LiteralPath $built -Algorithm SHA256).Hash.ToLower()
        $sign = @{ PackagePath = $package; ModuleName = 'SignModule'; CertificatePath = $pfx; CertificatePassword = $password }
        $check = @{ PackagePath = $package; UnsignedPackagePath = $built; ModuleName = 'SignModule'; Thumbprint = $thumbprint }
    }

    Context 'Invoke-MFPackageSigning' {
        It 'signs the expected files and only those, and reports the new package' {
            $result = & $signScript @sign -ExpectedSHA256 $builtHash
            $result.Files.Name | Should -Be $filesSigned
            $result.UnsignedSHA256 | Should -Be $builtHash
            $result.SHA256 | Should -Be (Get-FileHash -LiteralPath $package -Algorithm SHA256).Hash.ToLower()
            $result.SHA256 | Should -Not -Be $builtHash
            $result.Thumbprint | Should -Be $thumbprint
            foreach($name in $filesSigned){ & $readEntry $package $name | Should -Match 'SIG # Begin signature block' }
            & $readEntry $package 'resource/planted.ps1' | Should -Be "'not signed'"
            $result.LeftUnsigned | Should -Be @('resource/planted.ps1')
            & $readEntry $package '_rels/.rels' | Should -Be '<Relationships />'
        }

        It 'asks the timestamp server it is given' {
            $null = & $signScript @sign -TimestampServer 'http://timestamp.example.invalid'
            Should -Invoke -CommandName Set-AuthenticodeSignature -Times 4 -Exactly -ParameterFilter { $TimestampServer -eq 'http://timestamp.example.invalid' }
        }

        It 'writes the public certificates alone, with no private key' {
            $public = Join-Path $TestDrive 'public.p7b'
            $null = & $signScript @sign -PublicCertificatePath $public
            $read = [Security.Cryptography.X509Certificates.X509Certificate2Collection]::new()
            $read.Import($public)
            $read.Count | Should -Be 1
            $read[0].HasPrivateKey | Should -BeFalse
            $read[0].GetCertHashString([Security.Cryptography.HashAlgorithmName]::SHA256) | Should -Be $thumbprint
        }

        It 'stops, and leaves the package as it was, when it isn''t the package that was built' {
            { & $signScript @sign -ExpectedSHA256 ('00' * 32) } | Should -Throw '*isn''t the package that was built. Nothing was signed*'
            (Get-FileHash -LiteralPath $package -Algorithm SHA256).Hash | Should -Be $builtHash
        }

        It 'stops for a certificate that <Name>' -ForEach @(
            @{ Name = 'has expired'; Certificate = @{ FromDays = -10; ToDays = -1 }; Expected = '*expired on*' }
            @{ Name = 'isn''t valid yet'; Certificate = @{ FromDays = 1; ToDays = 10 }; Expected = '*isn''t valid until*' }
            @{ Name = 'isn''t for code signing'; Certificate = @{ Usage = '1.3.6.1.5.5.7.3.1' }; Expected = '*isn''t a code signing certificate*' }
            @{ Name = 'has no private key'; Certificate = @{ PublicOnly = $true }; Expected = '*0 certificates with a private key*' }
        ) {
            $sign.CertificatePath = Join-Path $TestDrive 'other.pfx'
            $null = & $newCertificate $sign.CertificatePath @Certificate
            { & $signScript @sign } | Should -Throw $Expected
            (Get-FileHash -LiteralPath $package -Algorithm SHA256).Hash | Should -Be $builtHash
        }

        It 'stops when the certificate is missing or its password is wrong, without showing the password' {
            $sign.CertificatePassword = ConvertTo-SecureString -String 'wrong-one' -AsPlainText -Force
            $message = try{ & $signScript @sign; '' }catch{ "$_" }
            $message | Should -Match 'Unable to open the signing certificate'
            $message | Should -Not -Match 'wrong-one'
            $sign.CertificatePath = Join-Path $TestDrive 'nothing.pfx'
            { & $signScript @sign } | Should -Throw '*Unable to open the signing certificate*'
        }

        It 'warns when the certificate expires within 30 days, and still signs' {
            $sign.CertificatePath = Join-Path $TestDrive 'soon.pfx'
            $null = & $newCertificate $sign.CertificatePath -ToDays 10
            $result = & $signScript @sign -WarningVariable warned -WarningAction SilentlyContinue
            "$warned" | Should -Match 'within 30 days'
            $result.Files.Count | Should -Be 4
        }

        It 'tries three times for a timestamp, then stops with the package as it was' {
            Mock -CommandName Get-AuthenticodeSignature -MockWith { $found = & $readReal; $found.TimeStamperCertificate = $null; $found }
            { & $signScript @sign -WarningAction SilentlyContinue } | Should -Throw '*gave no timestamp for SignModule.psd1 after three tries*'
            Should -Invoke -CommandName Set-AuthenticodeSignature -Times 3 -Exactly
            (Get-FileHash -LiteralPath $package -Algorithm SHA256).Hash | Should -Be $builtHash
        }

        It 'stops when a signature doesn''t read as Valid, as on this machine, which doesn''t trust the certificate' {
            Mock -CommandName Get-AuthenticodeSignature -MockWith { $found = & $readReal; if($found.Status -eq 'Valid'){ $found.Status = 'UnknownError' }; $found }
            { & $signScript @sign } | Should -Throw '*reads as UnknownError after signing, not Valid*include its root*'
            (Get-FileHash -LiteralPath $package -Algorithm SHA256).Hash | Should -Be $builtHash
        }

        It 'stops when a file is already signed' {
            $null = & $signScript @sign
            { & $signScript @sign } | Should -Throw '*SignModule.psd1 is already signed*'
        }

        It 'stops when signing changes more than the signature' {
            Mock -CommandName Set-AuthenticodeSignature -MockWith {
                Set-Content -LiteralPath $LiteralPath -Value "'swapped'"
                & $signReal
            }
            { & $signScript @sign } | Should -Throw '*changed more than its signature*'
            (Get-FileHash -LiteralPath $package -Algorithm SHA256).Hash | Should -Be $builtHash
        }

        It 'won''t trust the certificate on a machine that isn''t a hosted runner' {
            $saved = $env:RUNNER_ENVIRONMENT, $env:AGENT_ISSELFHOSTED
            $env:RUNNER_ENVIRONMENT = 'self-hosted'
            $env:AGENT_ISSELFHOSTED = '1'
            try{
                { & $signScript @sign -PublicCertificatePath (Join-Path $TestDrive 'trust.p7b') -TrustOnHostedRunner } | Should -Throw '*only trusts a certificate on a runner*'
            }finally{
                $env:RUNNER_ENVIRONMENT, $env:AGENT_ISSELFHOSTED = $saved
            }
        }
    }

    Context 'Test-MFPackageSignature' {
        BeforeEach{
            $null = & $signScript @sign
        }

        It 'passes a package that is what was built with signatures added' {
            $result = & $checkScript @check -FailOnProblem
            $result.Problems | Should -BeNullOrEmpty
            $result.Passed | Should -BeTrue
            $result.Files.Name | Should -Be $filesSigned
            $result.Files.SameCode | Should -Not -Contain $false
            $result.Import | Should -Be 'Not asked for'
        }

        It 'finds code changed in a signed file, by its bytes and its signature' {
            & $setEntry $package 'SignModule.psm1' ((& $readEntry $package 'SignModule.psm1') -replace 'Get-Thing', 'Get-Theft')
            $result = & $checkScript @check
            $result.Passed | Should -BeFalse
            $result.Problems | Should -Contain "SignModule.psm1 isn't what was built with a signature after it"
            "$($result.Problems)" | Should -Match 'SignModule.psm1 reads as HashMismatch'
        }

        It 'finds changed code that was signed again with the same certificate' {
            $swapped = & $moduleFiles
            $swapped['SignModule.psm1'] = "function Get-Thing { 'something else' }`n"
            & $newPackage $package $swapped
            $null = & $signScript @sign
            (& $checkScript @check).Problems | Should -Be "SignModule.psm1 isn't what was built with a signature after it"
        }

        It 'finds code added between what was built and its signature' {
            $swapped = & $moduleFiles
            $swapped['SignModule.psm1'] += "Get-Date`n"
            & $newPackage $package $swapped
            $null = & $signScript @sign
            (& $checkScript @check).Problems | Should -Be 'SignModule.psm1 has more than a signature added to what was built'
        }

        It 'finds a signature that depends on the machine''s code page, as the file has no byte order mark' {
            $unmarked = & $moduleFiles
            $unmarked['SignModule.psm1'] = $unmarked['SignModule.psm1'].TrimStart([char]0xFEFF)
            & $newPackage $built $unmarked
            Copy-Item -LiteralPath $built -Destination $package -Force
            $null = & $signScript @sign
            (& $checkScript @check).Problems | Should -Be 'SignModule.psm1 has characters outside ASCII and no byte order mark, so its signature can read as HashMismatch on another machine'
        }

        It 'signs a file with a byte order mark by its UTF-8 text, whatever this machine''s code page' {
            #Windows reads a few unmarked bytes as UTF-8 anyway, so the file has to be longer than that to show anything
            $longer = & $moduleFiles
            $longer['SignModule.psm1'] = $longer['SignModule.psm1'].Insert(1, "#$('a' * 2000)`n")
            & $newPackage $package $longer
            $null = & $signScript @sign
            #Read without its mark, which is part of what was signed
            $text = "$([char]0xFEFF)$(& $readEntry $package 'SignModule.psm1')"
            $code, $block = $text -split "\r\n# SIG # Begin signature block\r\n", 2
            $message = [Security.Cryptography.Pkcs.SignedCms]::new()
            $message.Decode([Convert]::FromBase64String(($block -replace '# SIG # End signature block' -replace '[#\s]')))
            #The digest is the last thing in what was signed
            $digest = [Convert]::ToHexString($message.ContentInfo.Content[-32..-1])
            $code | Should -Match "caf$([char]0xE9)"
            [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::Unicode.GetBytes($code))) | Should -Be $digest
        }

        It 'finds an unsigned file that <Name>' -ForEach @(
            @{ Name = 'changed'; File = 'resource/planted.ps1'; Expected = "resource/planted.ps1 isn't a file that's signed, but it changed after the build" }
            @{ Name = 'was added'; File = 'resource/extra.ps1'; Expected = "resource/extra.ps1 is in the signed package, but wasn't built" }
        ) {
            & $setEntry $package $File "'changed'"
            (& $checkScript @check).Problems | Should -Be $Expected
        }

        It 'finds a file taken out' {
            $zip = [IO.Compression.ZipFile]::Open($package, 'Update')
            try{ $zip.GetEntry('resource/planted.ps1').Delete() }finally{ $zip.Dispose() }
            (& $checkScript @check).Problems | Should -Be "resource/planted.ps1 was built, but isn't in the signed package"
        }

        It 'finds a file left unsigned, and stops when asked to' {
            Copy-Item -LiteralPath $built -Destination $package -Force
            $result = & $checkScript @check
            @($result.Files | Where-Object { $_.Status -eq 'NotSigned' }).Count | Should -Be 4
            { & $checkScript @check -FailOnProblem } | Should -Throw '*isn''t the package that was built with valid signatures added*'
        }

        It 'finds a signature from another certificate' {
            $check.Thumbprint = 'ab' * 32
            $result = & $checkScript @check
            $result.Problems.Count | Should -Be 4
            $result.Problems[0] | Should -Match 'not by the certificate expected'
        }

        It 'fails a package that doesn''t import under AllSigned, as here, where the certificate isn''t trusted' {
            $result = & $checkScript @check -Import
            $result.Import | Should -Be 'Failed'
            "$($result.Problems)" | Should -Match 'doesn''t import under the AllSigned execution policy'
            #It's the module that was refused, not a command the check itself uses, and the policy was in force
            "$($result.Problems)" | Should -Not -Match 'prove nothing|Microsoft\.PowerShell\.Security'
        }

        It 'skips the import for a module that requires others, and says so' {
            $withNeeds = & $moduleFiles
            $withNeeds['SignModule.psd1'] = "@{ RootModule = 'SignModule.psm1'; ModuleVersion = '1.2.0'; RequiredModules = @('Other') }"
            & $newPackage $built $withNeeds
            Copy-Item -LiteralPath $built -Destination $package -Force
            $null = & $signScript @sign
            $result = & $checkScript @check -Import
            $result.Passed | Should -BeTrue
            $result.Import | Should -Be 'Skipped, as SignModule requires 1 other module, which need signatures of their own'
        }
    }
}
