<#
    .SYNOPSIS
        Signs the scripts in a module's package, and packs it again.

    .DESCRIPTION
        Sign Release's sign job runs this on its copy of a release's package, before it's tested and published. It takes
        the scripts out of the package, signs each with Authenticode and a timestamp, checks each signature, and
        puts them back. Every other file in the package is left as it is, and the package on disk only changes once
        every signature has passed.

        It signs the files Get-MFSigningFile.ps1 lists, and only those: the manifest, the module script, and any other
        script the manifest loads, such as the validators. Nothing under resource/ is signed. Any script left unsigned is
        in LeftUnsigned, as Install-PSResource -AuthenticodeCheck refuses a module that has one.

        It fails, and leaves the package as it was, when:
          - it isn't running on Windows, as only Windows can sign with Authenticode
          - the certificate has no private key, isn't for code signing, or is out of date
          - the package isn't the one -ExpectedSHA256 names
          - a file is already signed
          - the timestamp server doesn't answer, after three tries. Without a timestamp, a signature stops being valid
            the day the certificate expires
          - a signature doesn't read as Valid afterwards, which needs the certificate's root trusted on this machine
          - signing changed anything in a file but added its signature

        The timestamp server gets a hash of each signature, not the files.

        Needs only PowerShell: it does not import or depend on ModuleForge, or anything else from outside the project,
        as it runs where the signing key is.

    .EXAMPLE
        ./scripts/signing/Invoke-MFPackageSigning.ps1 -PackagePath ./MyModule.1.2.0.nupkg -ModuleName MyModule -CertificatePath $pfx -CertificatePassword $password -ExpectedSHA256 $env:PACKAGE_SHA256

        Signs the package the build job handed over, once it's checked to be that package.

    .EXAMPLE
        ./scripts/signing/Invoke-MFPackageSigning.ps1 -PackagePath ./MyModule.1.2.0.nupkg -ModuleName MyModule -CertificatePath $pfx -CertificatePassword $password -PublicCertificatePath ./signing-certificates.p7b -TrustOnHostedRunner

        On a runner GitHub or Microsoft hosts, trusts the certificate for this job first, with Add-MFSigningTrust.ps1.

    .OUTPUTS
        [PSCustomObject] - the package's new SHA256, each file signed, with its SHA256 before and after, the scripts
        left unsigned, and the certificate

    .NOTES
        Author: Adrian Andersson
#>
[CmdletBinding()]
[OutputType([PSCustomObject])]
PARAM(
    #The package to sign, a .nupkg. It's replaced with the signed one
    [Parameter(Mandatory)]
    [string]$PackagePath,
    #The module's name, as moduleForgeConfig.xml has it
    [Parameter(Mandatory)]
    [string]$ModuleName,
    #The code signing certificate with its private key, a .pfx, with any authorities above it
    [Parameter(Mandatory)]
    [string]$CertificatePath,
    #The .pfx file's password
    [Parameter(Mandatory)]
    [securestring]$CertificatePassword,
    #The SHA256 the package should have, as the job that handed it over reported it
    [Parameter()]
    [ValidatePattern('^[0-9a-fA-F]{64}$')]
    [string]$ExpectedSHA256,
    #An RFC 3161 timestamp server. http, not https, as Windows signs with these over http, and each answer is itself signed
    [Parameter()]
    [ValidatePattern('^https?://')]
    [string]$TimestampServer = 'http://timestamp.digicert.com',
    #Where to write the public certificates, as a .p7b, for a machine that checks the signatures
    [Parameter()]
    [string]$PublicCertificatePath,
    #Trust the certificate on this machine first, with Add-MFSigningTrust.ps1, which only works on a hosted CI runner
    [Parameter()]
    [switch]$TrustOnHostedRunner
)

if(!$IsWindows){ throw 'Signing needs Windows, as Set-AuthenticodeSignature only works there. Run it on a Windows runner' }

$package = Get-Item -LiteralPath $PackagePath -ErrorAction Stop
$sha256Name = [Security.Cryptography.HashAlgorithmName]::SHA256
$hashOf = { param([byte[]]$Bytes) [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($Bytes)).ToLower() }
$packageHash = (Get-FileHash -LiteralPath $package.FullName -Algorithm SHA256).Hash.ToLower()
if($ExpectedSHA256 -and $packageHash -ne $ExpectedSHA256){ throw "$($package.Name) has SHA-256 $packageHash, not $ExpectedSHA256, so it isn't the package that was built. Nothing was signed" }

$certificates = [Security.Cryptography.X509Certificates.X509Certificate2Collection]::new()
$working = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath "mfSigning-$([guid]::NewGuid().ToString('n'))"
try{
    #The key goes to a temporary key file, not a certificate store, and is removed when the certificate is disposed of
    try{
        $plain = [Net.NetworkCredential]::new('', $CertificatePassword).Password
        $certificates.Import((Resolve-Path -LiteralPath $CertificatePath -ErrorAction Stop).ProviderPath, $plain, [Security.Cryptography.X509Certificates.X509KeyStorageFlags]::DefaultKeySet)
    }catch{
        throw "Unable to open the signing certificate, so nothing was signed. Check it's a .pfx and its password is right: $($_.Exception.Message)"
    }finally{
        $plain = $null
    }
    $withKey = @($certificates | Where-Object { $_.HasPrivateKey })
    if($withKey.Count -ne 1){ throw "The certificate file has $($withKey.Count) certificates with a private key, and signing needs exactly one. Nothing was signed" }
    $certificate = $withKey[0]
    $usages = @($certificate.Extensions | Where-Object { $_ -is [Security.Cryptography.X509Certificates.X509EnhancedKeyUsageExtension] } | ForEach-Object { $_.EnhancedKeyUsages } | ForEach-Object { $_.Value })
    if('1.3.6.1.5.5.7.3.3' -notin $usages){ throw "$($certificate.Subject) isn't a code signing certificate: its enhanced key usage doesn't include Code Signing. Nothing was signed" }
    $now = [DateTime]::UtcNow
    $validFrom = $certificate.NotBefore.ToUniversalTime()
    $validTo = $certificate.NotAfter.ToUniversalTime()
    if($now -lt $validFrom){ throw "$($certificate.Subject) isn't valid until $($validFrom.ToString('u')). Nothing was signed" }
    if($now -gt $validTo){ throw "$($certificate.Subject) expired on $($validTo.ToString('u')). Nothing was signed" }
    if(($validTo - $now).TotalDays -lt 30){ Write-Warning "$($certificate.Subject) expires on $($validTo.ToString('u')), within 30 days. Renew it before then, or releases stop" }
    $thumbprint = $certificate.GetCertHashString($sha256Name).ToLower()

    if($PublicCertificatePath)
    {
        #Cert, not Pfx: the public certificates alone
        $publicOnly = [Security.Cryptography.X509Certificates.X509Certificate2Collection]::new()
        foreach($item in $certificates){ $null = $publicOnly.Add([Security.Cryptography.X509Certificates.X509Certificate2]::new($item.RawData)) }
        $PublicCertificatePath = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($PublicCertificatePath)
        [IO.File]::WriteAllBytes($PublicCertificatePath, $publicOnly.Export([Security.Cryptography.X509Certificates.X509ContentType]::Pkcs7))
    }
    if($TrustOnHostedRunner)
    {
        if(!$PublicCertificatePath){ throw '-TrustOnHostedRunner needs -PublicCertificatePath, the file it trusts' }
        & (Join-Path -Path $PSScriptRoot -ChildPath 'Add-MFSigningTrust.ps1') -Path $PublicCertificatePath -Thumbprint $thumbprint | ForEach-Object { Write-Verbose "Trusted for this job, in $($_.Store): $($_.Subject)" }
    }

    $fileNames = @(& (Join-Path -Path $PSScriptRoot -ChildPath 'Get-MFSigningFile.ps1') -PackagePath $package.FullName -ModuleName $ModuleName)
    $null = New-Item -ItemType Directory -Path $working
    #The package is changed as a copy, and replaces the original only once every signature has passed
    $signedPackage = Join-Path -Path $working -ChildPath 'signed.nupkg'
    Copy-Item -LiteralPath $package.FullName -Destination $signedPackage

    $zip = [IO.Compression.ZipFile]::Open($signedPackage, [IO.Compression.ZipArchiveMode]::Update)
    try{
        #The kinds of file Install-PSResource -AuthenticodeCheck looks at
        $leftUnsigned = @($zip.Entries.FullName | Where-Object { [IO.Path]::GetExtension($_) -in '.ps1', '.psm1', '.psd1', '.ps1xml', '.mof' -and $_ -cnotin $fileNames })
        $signedFiles = foreach($name in $fileNames)
        {
            #In a folder of its own, under the file's own name, as its extension says how it's signed
            $folder = Join-Path -Path $working -ChildPath ([guid]::NewGuid().ToString('n'))
            $null = New-Item -ItemType Directory -Path $folder
            $path = Join-Path -Path $folder -ChildPath (Split-Path -Path $name -Leaf)
            $entry = $zip.GetEntry($name)
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $path)
            $unsigned = [IO.File]::ReadAllBytes($path)
            if((Get-AuthenticodeSignature -LiteralPath $path).Status -ne 'NotSigned'){ throw "$name is already signed, or has part of a signature, so what it was built from can't be checked. Nothing was signed" }

            foreach($wait in 0, 5, 15)
            {
                if($wait)
                {
                    Write-Warning "$TimestampServer gave no timestamp for $name. Trying again in $wait seconds"
                    Start-Sleep -Seconds $wait
                    [IO.File]::WriteAllBytes($path, $unsigned)
                }
                #Its own result isn't read: an unreachable timestamp server can still leave a signature, so look at the file
                $null = Set-AuthenticodeSignature -LiteralPath $path -Certificate $certificate -HashAlgorithm SHA256 -IncludeChain All -TimestampServer $TimestampServer -ErrorAction SilentlyContinue
                $signature = Get-AuthenticodeSignature -LiteralPath $path
                if($signature.TimeStamperCertificate){ break }
            }
            if($signature.Status -eq 'NotSigned'){ throw "$name couldn't be signed: $($signature.StatusMessage)" }
            if(!$signature.TimeStamperCertificate){ throw "$TimestampServer gave no timestamp for $name after three tries. Without one, the signature stops being valid when the certificate expires, so nothing was signed" }
            if($signature.Status -ne 'Valid'){ throw "$name reads as $($signature.Status) after signing, not Valid: $($signature.StatusMessage) If the certificate comes from your own authority, include its root in the .pfx, or trust it on this machine" }
            if($signature.SignerCertificate.GetCertHashString($sha256Name) -ne $thumbprint){ throw "$name is signed by $($signature.SignerCertificate.Subject), not by $($certificate.Subject)" }

            #Everything the build made is still there, byte for byte, with the signature after it
            $signed = [IO.File]::ReadAllBytes($path)
            if($signed.Length -le $unsigned.Length -or !([Linq.Enumerable]::SequenceEqual([ArraySegment[byte]]::new($signed, 0, $unsigned.Length), [ArraySegment[byte]]::new($unsigned)))){ throw "Signing $name changed more than its signature, so nothing was signed" }

            $entry.Delete()
            $null = [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $path, $name, [IO.Compression.CompressionLevel]::Optimal)
            Write-Verbose "Signed $name"
            [PSCustomObject]@{
                Name = $name
                UnsignedSHA256 = & $hashOf $unsigned
                SHA256 = & $hashOf $signed
            }
        }
    }finally{
        $zip.Dispose()
    }
    Move-Item -LiteralPath $signedPackage -Destination $package.FullName -Force -ErrorAction Stop

    [PSCustomObject]@{
        PackagePath = $package.FullName
        SHA256 = (Get-FileHash -LiteralPath $package.FullName -Algorithm SHA256).Hash.ToLower()
        UnsignedSHA256 = $packageHash
        Files = @($signedFiles)
        LeftUnsigned = $leftUnsigned
        Subject = $certificate.Subject
        Thumbprint = $thumbprint
        NotAfter = $validTo
        TimestampServer = $TimestampServer
    }
}finally{
    foreach($item in $certificates){ $item.Dispose() }
    Remove-Item -LiteralPath $working -Recurse -Force -ErrorAction SilentlyContinue
}
