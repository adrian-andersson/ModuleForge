<#
    .SYNOPSIS
        Trusts a signing certificate's public half on a hosted CI runner, which is thrown away after the job.

    .DESCRIPTION
        A signature only reads as Valid on a machine that trusts the certificate's root, and a module only imports
        under the AllSigned execution policy where its publisher is trusted too. A hosted runner knows nothing of a
        company's own certificate authority, or of a self-signed certificate, so the jobs that sign and test a signed
        package run this first. It puts each self-signed certificate in the machine's trusted roots, each other authority
        in its intermediate authorities, and the signing certificate in its trusted publishers.

        It refuses to run anywhere but a Windows runner that GitHub or Microsoft hosts. Those are used for one job.
        Anywhere else, a trusted root stays trusted, so on a self-hosted runner, set the trust up as the organisation
        does for its other machines. Only public certificates are added: a private key is never read or stored.

        Needs only PowerShell: it does not import or depend on ModuleForge.

    .EXAMPLE
        ./scripts/signing/Add-MFSigningTrust.ps1 -Path $env:RUNNER_TEMP/handover/signing-certificates.p7b -Thumbprint $env:SIGNING_THUMBPRINT

        Trusts the certificates the sign job handed over, for the rest of this job.

    .OUTPUTS
        [PSCustomObject] - each certificate added, with its Store, Subject and SHA-256 Thumbprint

    .NOTES
        Author: Adrian Andersson
#>
[CmdletBinding()]
[OutputType([PSCustomObject])]
PARAM(
    #The public certificates, as a .p7b or .cer file, the signing certificate and any authorities above it
    [Parameter(Mandatory)]
    [string]$Path,
    #The signing certificate's SHA-256 thumbprint. The file must hold it
    [Parameter(Mandatory)]
    [ValidatePattern('^[0-9a-fA-F]{64}$')]
    [string]$Thumbprint
)

$hosted = ($env:GITHUB_ACTIONS -eq 'true' -and $env:RUNNER_ENVIRONMENT -eq 'github-hosted') -or ($env:TF_BUILD -eq 'True' -and $env:AGENT_ISSELFHOSTED -eq '0')
if(!$hosted){ throw 'This only trusts a certificate on a runner that GitHub or Microsoft hosts, which is thrown away after the job. Anywhere else, it would stay trusted. On a self-hosted runner, trust the certificate as your organisation does on its other machines' }
if(!$IsWindows){ throw 'Trusting a signing certificate needs a Windows runner, as only Windows checks these signatures' }

$certificates = [Security.Cryptography.X509Certificates.X509Certificate2Collection]::new()
$certificates.Import((Resolve-Path -LiteralPath $Path -ErrorAction Stop).ProviderPath)
$sha256 = [Security.Cryptography.HashAlgorithmName]::SHA256
$signer = $certificates | Where-Object { $_.GetCertHashString($sha256) -eq $Thumbprint } | Select-Object -First 1
if(!$signer){ throw "$Path doesn't hold the signing certificate, $Thumbprint" }

$additions = @(
    foreach($certificate in $certificates)
    {
        if($certificate.Subject -eq $certificate.Issuer){ @{ Store = 'Root'; Certificate = $certificate } }
        elseif($certificate -ne $signer){ @{ Store = 'CertificateAuthority'; Certificate = $certificate } }
    }
    @{ Store = 'TrustedPublisher'; Certificate = $signer }
)
foreach($addition in $additions)
{
    $store = [Security.Cryptography.X509Certificates.X509Store]::new($addition.Store, 'LocalMachine')
    try{
        $store.Open('ReadWrite')
        #From its public bytes alone, so nothing but the public certificate can reach the store
        $public = [Security.Cryptography.X509Certificates.X509Certificate2]::new($addition.Certificate.RawData)
        $store.Add($public)
    }finally{
        $store.Dispose()
    }
    [PSCustomObject]@{
        Store = $addition.Store
        Subject = $addition.Certificate.Subject
        Thumbprint = $addition.Certificate.GetCertHashString($sha256).ToLower()
    }
}
