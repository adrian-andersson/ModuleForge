---
layout: default
title: Signing with Azure Key Vault
parent: Tutorials
nav_order: 3.8
---

# Signing with Azure Key Vault

[Sign Release](./signing-releases.md) normally signs with a `.pfx` file kept in a secret. This page changes it to sign with a private key that's **made in Azure Key Vault and can never leave it**. There's no key file, no password, and no secret in your repository.

ModuleForge doesn't do this for you yet, though a workflow for it is planned. Until then, you change two files and add one, and look after them yourself.

> **What's been tested.** The signing below has run on a GitHub Windows runner with a stand-in for the vault: every signature read as `Valid`, and the module imported under `AllSigned`. It hasn't been run against a real vault yet, or on Azure DevOps. So start with a dry run, in step 6.

---

## Is it worth it?

| | A `.pfx` in a secret | A key in the vault |
| --- | --- | --- |
| Can the key be copied? | Yes, by anyone who can read the secret | No, not even by the vault's administrator |
| If someone gets into the `sign` job | They have the key, until every machine stops trusting it | They can sign until you remove one role |
| A record of each signature | No | Yes, if you turn the vault's logs on |
| To look after | Two secrets | A vault, an app registration, and three files ModuleForge no longer updates for you |

It doesn't decide *what* gets signed. Anyone who can change `main` can still get code signed, as they can with a `.pfx`.

---

## How it works

```mermaid
flowchart LR
    A["Sign job"] -->|"who am I?"| B["App registration\nin your tenant"]
    B -->|"a sign-in that\nlasts about an hour"| A
    A -->|"a hash of each file"| C["Key Vault\nsigns it"]
    C -->|"a signature"| A
```

A vault doesn't know what a PowerShell script is. It only signs hashes, and Azure PowerShell has no command for even that. So a small script does the rest:

1. It signs the file with a throwaway key, made on the spot, which gets Windows to work out the file's hash.
2. It asks the vault to sign the same hash.
3. It adds a timestamp, and swaps the throwaway signature for the vault's.

Your code never goes to Azure. Nothing is installed either, as the Windows machines GitHub and Microsoft host already have Azure PowerShell.

---

## Before you start

- Sign Release, added as [Signing Your Releases](./signing-releases.md) says. Skip its steps 1 and 3, the certificate and the key.
- An Azure subscription where you can create a vault and assign roles, and a tenant where you can register an app.
- Azure PowerShell on your own machine: `Install-PSResource Az.KeyVault, Az.Resources`.

Run steps 1 to 3 in one PowerShell window, as each uses the values before it.

---

## Step 1 - Make the vault

Use a vault for signing and nothing else, so nobody has a role on it for another reason. **Premium** keeps the key in hardware, which is what stops it being copied.

```powershell
Connect-AzAccount -Tenant '<your tenant ID>' -Subscription '<your subscription ID>'

$vaultName = 'contoso-signing'              #Has to be unique across Azure
$certificateName = 'powershell-signing'

New-AzResourceGroup -Name 'rg-signing' -Location 'australiaeast'
$vault = New-AzKeyVault -Name $vaultName -ResourceGroupName 'rg-signing' -Location 'australiaeast' -Sku Premium -EnablePurgeProtection

#So you can make the certificate. Remove it again afterwards
New-AzRoleAssignment -ObjectId (Get-AzADUser -SignedIn).Id -RoleDefinitionName 'Key Vault Certificates Officer' -Scope $vault.ResourceId
```

A new role can take a few minutes to work. With purge protection, a deleted vault can't be removed for good until its retention period ends, by you or by anyone else.

---

## Step 2 - Make the certificate

The vault makes the key and the certificate together. `RSA-HSM` and `-KeyNotExportable` are what keep the key inside, and **you can't add them to an existing key**. Importing a `.pfx` doesn't give you the same thing, as a copy of that key has already been outside.

```powershell
$policySplat = @{
    SubjectName = 'CN=Contoso PowerShell Signing'
    IssuerName = 'Self'                             #Self-signed. See below for your own authority
    KeyType = 'RSA-HSM'
    KeySize = 3072
    KeyNotExportable = $true
    KeyUsage = 'DigitalSignature'
    Ekus = '1.3.6.1.5.5.7.3.3'                      #Code Signing
    ValidityInMonths = 12
    SecretContentType = 'application/x-pkcs12'
    EmailAtNumberOfDaysBeforeExpiry = 60            #Tell someone, rather than renew it without asking
}
$policy = New-AzKeyVaultCertificatePolicy @policySplat
Add-AzKeyVaultCertificate -VaultName $vaultName -Name $certificateName -CertificatePolicy $policy
```

After a minute or so, check that it's there, and that the key can't be exported. `Exportable` has to be `False`:

```powershell
(Get-AzKeyVaultCertificate -VaultName $vaultName -Name $certificateName).Policy | Select-Object Kty, Exportable
```

Say who gets the email with `Add-AzKeyVaultCertificateContact -VaultName $vaultName -EmailAddress 'team@contoso.com'`.

### Self-signed, or from your own authority?

| | Self-signed | From your own authority, such as AD CS |
| --- | --- | --- |
| Set-up | Nothing more to do | One request to your authority |
| Machines that use the module | Each has to be sent the certificate, as a **trusted root** and a **trusted publisher** | They already trust the authority, so only as a trusted publisher |
| Renewing | Every machine needs the new certificate before you sign with it | Trusted publisher again, but not the root |
| If you need to stop trusting it | Take it off every machine. Nobody can revoke it | Your authority can revoke it too |

For your own authority, use `IssuerName = 'Unknown'` above. The vault then gives you a request to take to them:

```powershell
$operation = Get-AzKeyVaultCertificateOperation -VaultName $vaultName -Name $certificateName
"-----BEGIN CERTIFICATE REQUEST-----`n$($operation.CertificateSigningRequest)`n-----END CERTIFICATE REQUEST-----" | Set-Content signing.csr
```

Give the certificate they send back to the vault, which joins it to the key:

```powershell
Import-AzKeyVaultCertificate -VaultName $vaultName -Name $certificateName -FilePath ./signing.cer
```

Ask them for their own public certificates as a `.p7b` file as well, and commit it to your repository, such as `signing-authorities.p7b`. It isn't secret. The runner has never heard of your authority, so it needs them to check the signature.

---

## Step 3 - Make the app registration

This is who the `sign` job is when it talks to Azure. It has **no password or secret**: Azure trusts the job because of where it's running.

```powershell
$app = New-AzADApplication -DisplayName 'Sign Release - MyModule'
$principal = New-AzADServicePrincipal -ApplicationId $app.AppId

#Use the vault, and nothing else in your subscription
New-AzRoleAssignment -ObjectId $principal.Id -RoleDefinitionName 'Key Vault Reader' -Scope $vault.ResourceId
New-AzRoleAssignment -ObjectId $principal.Id -RoleDefinitionName 'Key Vault Crypto User' -Scope $vault.ResourceId
```

*Reader* lets it read the certificate, and *Crypto User* lets it ask for a signature. Neither can read a private key.

### GitHub

Tell Azure which job to trust. The name has to match exactly, and has two forms:

| Your repository | `$subject` |
| --- | --- |
| Created, renamed or moved after 15 July 2026 | `repo:<owner>@<owner ID>/<repository>@<repository ID>:environment:signing` |
| Older | `repo:<owner>/<repository>:environment:signing` |

`gh api repos/<owner>/<repository> --jq '.owner.id, .id'` gives the two IDs, in that order.

```powershell
$subject = 'repo:contoso@123456/MyModule@456789:environment:signing'
New-AzADAppFederatedCredential -ApplicationObjectId $app.Id -Name 'sign-release' -Issuer 'https://token.actions.githubusercontent.com' -Audience 'api://AzureADTokenExchange' -Subject $subject
```

Then, in your repository:

1. Go to **Settings → Environments → New environment**, and call it `signing`.
2. Under **Deployment branches and tags**, choose **Selected branches and tags**, and add `main`. **Don't skip this.** It's the only thing that stops a workflow on another branch using your key.
3. Add these as environment **variables**. None of them is a secret.

| Variable | Value |
| --- | --- |
| `AZURE_TENANT_ID` | `(Get-AzContext).Tenant.Id` |
| `AZURE_CLIENT_ID` | `$app.AppId` |
| `SIGNING_VAULT` | `$vaultName` |
| `SIGNING_CERTIFICATE_NAME` | `$certificateName` |

> **No environments?** A private repository needs a paid plan for them. Without one, end `$subject` with `:ref:refs/heads/main` instead of `:environment:signing`, add the four as repository variables, and leave out the `environment` line in step 5. Any workflow on `main` can then use the key.

### Azure DevOps

A **service connection** does the same job:

1. Go to **Project settings → Service connections → New**, and choose **Azure Resource Manager**.
2. Choose **App registration or managed identity (manual)**, with **Workload identity federation**. Call it `moduleforge-signing`.
3. It shows an **Issuer** and a **Subject identifier**. Use them in the `New-AzADAppFederatedCredential` command above, in place of GitHub's.
4. Fill in your tenant, your subscription and `$app.AppId`, then verify and save. Leave **Grant access permission to all pipelines** unticked.
5. In the connection's **Security**, allow only the Sign Release pipeline.
6. Under **Approvals and checks**, add **Branch control**, and allow `refs/heads/main`.

---

## Step 4 - Add the script that signs

Save this as `scripts/signing/Set-KeyVaultSignature.ps1`:

<details markdown="1">
<summary><strong>Show the script</strong></summary>

```powershell
<#
    .SYNOPSIS
        Signs a PowerShell file with a key that never leaves Azure Key Vault.

    .DESCRIPTION
        Windows can only sign a file with a key it can reach, and a vault only signs a hash. So a throwaway key signs the
        file first, which gets Windows to work out the hash. The vault then signs that same hash, and its signature
        replaces the throwaway one. The vault is sent a hash, never the file.

        Needs Windows, PowerShell 7, and an Azure sign-in with Connect-AzAccount.
#>
[CmdletBinding()]
PARAM(
    #The file to sign
    [Parameter(Mandatory)]
    [string]$LiteralPath,
    #The signing certificate, without its key
    [Parameter(Mandatory)]
    [Security.Cryptography.X509Certificates.X509Certificate2]$Certificate,
    #The address of the certificate's key: https://<vault>.vault.azure.net/keys/<name>/<version>
    [Parameter(Mandatory)]
    [ValidatePattern('^https://[^/]+/keys/[^/]+/[^/]+$')]
    [string]$KeyId,
    #The authorities above the certificate, to go in the signature with it
    [Parameter()]
    [Security.Cryptography.X509Certificates.X509Certificate2[]]$Authority,
    #An RFC 3161 timestamp server
    [Parameter(Mandatory)]
    [string]$TimestampServer
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Security.Cryptography.Pkcs
$sha256 = [Security.Cryptography.HashAlgorithmName]::SHA256

#An RSA key whose private half is in the vault. .NET hands it each hash that needs signing
class KeyVaultRsa : Security.Cryptography.RSA
{
    [string]$KeyId
    KeyVaultRsa([string]$KeyId, [int]$Bits){ $this.KeyId = $KeyId; $this.KeySizeValue = $Bits }
    [byte[]] SignHash([byte[]]$Hash, [Security.Cryptography.HashAlgorithmName]$Algorithm, [Security.Cryptography.RSASignaturePadding]$Padding)
    {
        if($Algorithm.Name -ne 'SHA256' -or $Padding -ne [Security.Cryptography.RSASignaturePadding]::Pkcs1){ throw "Only SHA-256 with PKCS #1 padding is supported, not $($Algorithm.Name) with $Padding" }
        #Az PowerShell has no command that signs, so this is the vault's own REST API, with Az PowerShell's sign-in
        $request = @{
            Uri = "$($this.KeyId)/sign?api-version=7.4"
            Method = 'Post'
            Authentication = 'Bearer'
            Token = (Get-AzAccessToken -ResourceUrl 'https://vault.azure.net' -AsSecureString).Token
            ContentType = 'application/json'
            Body = @{ alg = 'RS256'; value = [Convert]::ToBase64String($Hash).TrimEnd('=').Replace('+', '-').Replace('/', '_') } | ConvertTo-Json
        }
        $value = (Invoke-RestMethod @request).value.Replace('-', '+').Replace('_', '/')
        return [Convert]::FromBase64String($value.PadRight([Math]::Ceiling($value.Length / 4) * 4, '='))
    }
    [Security.Cryptography.RSAParameters] ExportParameters([bool]$IncludePrivate){ throw 'The key is in the vault, and can''t be exported' }
    [void] ImportParameters([Security.Cryptography.RSAParameters]$Parameters){ throw 'The key is in the vault, and can''t be replaced' }
}

$path = (Resolve-Path -LiteralPath $LiteralPath).ProviderPath
$unsigned = [IO.File]::ReadAllBytes($path)
$throwawayKey = [Security.Cryptography.RSA]::Create(2048)
$vaultKey = [KeyVaultRsa]::new($KeyId, $Certificate.PublicKey.GetRSAPublicKey().KeySize)
try{
    #1. A signature from a throwaway certificate, made here and trusted by nobody, so Windows hashes the file
    $request = [Security.Cryptography.X509Certificates.CertificateRequest]::new('CN=Throwaway', $throwawayKey, $sha256, [Security.Cryptography.RSASignaturePadding]::Pkcs1)
    $usage = [Security.Cryptography.OidCollection]::new()
    $null = $usage.Add([Security.Cryptography.Oid]::new('1.3.6.1.5.5.7.3.3'))
    $request.CertificateExtensions.Add([Security.Cryptography.X509Certificates.X509EnhancedKeyUsageExtension]::new($usage, $true))
    $ephemeral = $request.CreateSelfSigned([DateTimeOffset]::UtcNow.AddMinutes(-5), [DateTimeOffset]::UtcNow.AddHours(1))
    $throwaway = [Security.Cryptography.X509Certificates.X509Certificate2]::new($ephemeral.Export('Pfx'))
    $null = Set-AuthenticodeSignature -LiteralPath $path -Certificate $throwaway -HashAlgorithm SHA256
    $signedBytes = [IO.File]::ReadAllBytes($path)
    $block = [Text.Encoding]::ASCII.GetString($signedBytes, $unsigned.Length, $signedBytes.Length - $unsigned.Length)
    #In a script each line is a comment, starting '# '. In a .ps1xml it's '<!-- ' and ' -->'
    $open, $close = if($block.Contains('<!-- SIG # Begin')){ '<!-- ', ' -->' }else{ '# ', '' }
    $lines = $block -split '\r\n' | Where-Object { $_ -and $_ -notlike '*SIG # *' } | ForEach-Object { $_.Substring($open.Length, $_.Length - $open.Length - $close.Length) }
    $windows = [Security.Cryptography.Pkcs.SignedCms]::new()
    $windows.Decode([Convert]::FromBase64String(-join $lines))

    #2. The same hash, signed by the vault
    $signer = [Security.Cryptography.Pkcs.CmsSigner]::new([Security.Cryptography.Pkcs.SubjectIdentifierType]::IssuerAndSerialNumber, $Certificate, $vaultKey)
    $signer.DigestAlgorithm = [Security.Cryptography.Oid]::new('2.16.840.1.101.3.4.2.1') #SHA-256
    $signer.IncludeOption = 'EndCertOnly'
    foreach($item in $Authority | Where-Object { $_ }){ $null = $signer.Certificates.Add($item) }
    #Authenticode's own details, as Windows wrote them
    foreach($attribute in $windows.SignerInfos[0].SignedAttributes | Where-Object { $_.Oid.Value -like '1.3.6.1.4.1.311.*' }){ $null = $signer.SignedAttributes.Add($attribute.Values[0]) }
    $vaultSigned = [Security.Cryptography.Pkcs.SignedCms]::new($windows.ContentInfo)
    $vaultSigned.ComputeSignature($signer)

    #3. A timestamp, so the signature lasts after the certificate expires. The server is sent a hash of the signature
    $query = [Security.Cryptography.Pkcs.Rfc3161TimestampRequest]::CreateFromSignerInfo($vaultSigned.SignerInfos[0], $sha256, $null, $null, $true)
    $answer = Invoke-WebRequest -Uri $TimestampServer -Method Post -ContentType 'application/timestamp-query' -Body $query.Encode()
    $read = 0
    $token = $query.ProcessResponse([byte[]]$answer.Content, [ref]$read)
    $vaultSigned.SignerInfos[0].AddUnsignedAttribute([Security.Cryptography.AsnEncodedData]::new('1.3.6.1.4.1.311.3.3.1', $token.AsSignedCms().Encode()))

    #4. In place of the throwaway signature
    $text = [Convert]::ToBase64String($vaultSigned.Encode())
    $newBlock = @(
        ''
        "$($open)SIG # Begin signature block$close"
        for($at = 0; $at -lt $text.Length; $at += 64){ "$open$($text.Substring($at, [Math]::Min(64, $text.Length - $at)))$close" }
        "$($open)SIG # End signature block$close"
        ''
    ) -join "`r`n"
    [IO.File]::WriteAllBytes($path, $unsigned + [Text.Encoding]::ASCII.GetBytes($newBlock))
}catch{
    #Never leave the throwaway signature behind
    [IO.File]::WriteAllBytes($path, $unsigned)
    Write-Error "$(Split-Path -Path $path -Leaf) wasn't signed: $($_.Exception.Message)" -ErrorAction Continue
}finally{
    foreach($item in $ephemeral, $throwaway, $throwawayKey, $vaultKey){ if($item){ $item.Dispose() } }
}
```

</details>

---

## Step 5 - Change the two files

### `scripts/signing/Invoke-MFPackageSigning.ps1`

Three changes. Everything else stays, so every check it makes before and after signing still runs.

**1. The parameters.** Replace `$CertificatePath` and `$CertificatePassword`, with their comments and `[Parameter(Mandatory)]` lines, with:

```powershell
    #The vault that holds the signing certificate, by name
    [Parameter(Mandatory)]
    [string]$VaultName,
    #The certificate's name in the vault
    [Parameter(Mandatory)]
    [string]$CertificateName,
    #The public certificates of the authorities above it, as a .p7b or .cer. Leave it out for a self-signed one
    [Parameter()]
    [string]$AuthorityPath,
```

**2. Where it opens the certificate.** Replace everything from the comment `#The key goes to a temporary key file` to the line `$certificate = $withKey[0]` with:

```powershell
    #The certificate alone. Its key stays in the vault
    $vaultCertificate = Get-AzKeyVaultCertificate -VaultName $VaultName -Name $CertificateName -ErrorAction Stop
    if(!$vaultCertificate){ throw "$VaultName has no certificate called $CertificateName, or this sign-in can't read it. Nothing was signed" }
    $certificate = [Security.Cryptography.X509Certificates.X509Certificate2]::new($vaultCertificate.Certificate.RawData)
    if($AuthorityPath){ $certificates.Import((Resolve-Path -LiteralPath $AuthorityPath -ErrorAction Stop).ProviderPath) }
    $authorities = @($certificates | Where-Object { $_.Thumbprint -ne $certificate.Thumbprint })
    if($authorities.Count -eq $certificates.Count){ $null = $certificates.Add($certificate) }
```

**3. The line that signs.** Replace the one that starts `$null = Set-AuthenticodeSignature` with:

```powershell
$null = & (Join-Path -Path $PSScriptRoot -ChildPath 'Set-KeyVaultSignature.ps1') -LiteralPath $path -Certificate $certificate -KeyId $vaultCertificate.KeyId -Authority $authorities -TimestampServer $TimestampServer
```

### `signRelease.yml`, on GitHub

In the `sign` job, change `permissions`, and uncomment `environment`:

```yaml
    permissions:
      contents: read #Checkout, for the scripts
      id-token: write #To sign in to Azure
    environment: signing
```

In its **Sign the package** step, replace the two `SIGNING_CERTIFICATE` lines under `env` with:

{% raw %}
```yaml
          AZURE_TENANT_ID: ${{ vars.AZURE_TENANT_ID }}
          AZURE_CLIENT_ID: ${{ vars.AZURE_CLIENT_ID }}
          SIGNING_VAULT: ${{ vars.SIGNING_VAULT }}
          SIGNING_CERTIFICATE_NAME: ${{ vars.SIGNING_CERTIFICATE_NAME }}
```
{% endraw %}

In the same step's script, replace everything from the line that starts `$certificatePath =` to the closing `}` of `finally` with:

```powershell
#Sign in as the app registration, for this step alone. GitHub vouches for the job, so there's no secret
$oidc = Invoke-RestMethod -Uri "$($env:ACTIONS_ID_TOKEN_REQUEST_URL)&audience=api://AzureADTokenExchange" -Headers @{ Authorization = "Bearer $($env:ACTIONS_ID_TOKEN_REQUEST_TOKEN)" }
$null = Connect-AzAccount -ServicePrincipal -Tenant $env:AZURE_TENANT_ID -ApplicationId $env:AZURE_CLIENT_ID -FederatedToken $oidc.value -Scope Process
$signSplat = @{
  PackagePath = $package.FullName
  ModuleName = $env:MODULE_NAME
  VaultName = $env:SIGNING_VAULT
  CertificateName = $env:SIGNING_CERTIFICATE_NAME
  ExpectedSHA256 = $env:PACKAGE_SHA256
  PublicCertificatePath = Join-Path -Path $handover -ChildPath 'signing-certificates.p7b'
  #A signature only reads as Valid where its certificate is trusted. A hosted runner is thrown away after this job
  TrustOnHostedRunner = $env:RUNNER_ENVIRONMENT -eq 'github-hosted'
}
$signed = ./scripts/signing/Invoke-MFPackageSigning.ps1 @signSplat
```

### `signRelease.yml`, on Azure DevOps

In the `sign` job, add these to `variables`, with your own values:

```yaml
  - name: SIGNING_VAULT
    value: 'contoso-signing'
  - name: SIGNING_CERTIFICATE_NAME
    value: 'powershell-signing'
```

Replace the whole **Sign the package** step, from its `- pwsh: |` to the end of its `env`, with:

```yaml
  - task: AzurePowerShell@5
    displayName: 'Sign the package'
    inputs:
      azureSubscription: 'moduleforge-signing' #The service connection
      azurePowerShellVersion: 'LatestVersion'
      pwsh: true
      workingDirectory: '$(Build.SourcesDirectory)'
      ScriptType: 'InlineScript'
      Inline: |
        $VerbosePreference = 'Continue'
        $handover = Join-Path -Path $env:AGENT_TEMPDIRECTORY -ChildPath 'handover'
        $null = New-Item -ItemType Directory -Path $handover -Force
        $package = Copy-Item -LiteralPath (Join-Path -Path $env:PIPELINE_WORKSPACE -ChildPath "signing-source/unsigned/$($env:PACKAGE_NAME)") -Destination $handover -PassThru
        $signSplat = @{
          PackagePath = $package.FullName
          ModuleName = $env:MODULE_NAME
          VaultName = $env:SIGNING_VAULT
          CertificateName = $env:SIGNING_CERTIFICATE_NAME
          ExpectedSHA256 = $env:PACKAGE_SHA256
          PublicCertificatePath = Join-Path -Path $handover -ChildPath 'signing-certificates.p7b'
          #A signature only reads as Valid where its certificate is trusted. A hosted agent is thrown away after this job
          TrustOnHostedRunner = $env:AGENT_ISSELFHOSTED -eq '0'
        }
        $signed = ./scripts/signing/Invoke-MFPackageSigning.ps1 @signSplat
        $signed.Files | Format-Table -AutoSize | Out-String -Width 200 | write-host
        $signed | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path -Path $env:AGENT_TEMPDIRECTORY -ChildPath 'signed.json')
```

### With your own authority

On either platform, add this line to `$signSplat`, so the runner can check the signature:

```powershell
AuthorityPath = './signing-authorities.p7b'
```

On GitHub, the `sign` job only checks out `scripts/`, so keep the file in there, and give that path.

---

## Step 6 - Try it

Commit it on a branch, and merge it. Then run Sign Release by hand with **dry run** ticked. It signs and tests your newest release with the vault's key, and stops before releasing anything.

When that works, take away your own role from step 1:

```powershell
Remove-AzRoleAssignment -ObjectId (Get-AzADUser -SignedIn).Id -RoleDefinitionName 'Key Vault Certificates Officer' -Scope $vault.ResourceId
```

The certificates to send to your machines are in `signing-certificates.p7b`, which comes with each signed release. [Setting up the machines that use it](./signing-releases.md#setting-up-the-machines-that-use-it) says where they go. For a self-signed certificate, the same one goes in both places.

---

## Looking after it

- **Updates.** `Update-MFProjectTemplate` leaves the two files you changed as they are. After a ModuleForge update, run it with `-WriteNew`, and bring the new version's changes across [by hand](./updating-scaffold.md#5-compare-the-files-youve-changed).
- **Logs.** Send the vault's **Audit** logs to a Log Analytics workspace, and each signature is recorded. One that doesn't match a Sign Release run is worth a look.
- **Renewing.** Running step 2 again makes a new version of the certificate, and the next release signs with it at once. So send the new certificate to your machines first. Older releases are timestamped, so they stay valid as long as machines still trust the old one.
- **If something looks wrong.** Remove the app's *Key Vault Crypto User* role, and signing stops. Nobody has a copy of the key, but anything already signed is still trusted. [If the key leaks](./signing-releases.md#if-the-key-leaks) covers what to weigh up.

---

## When it doesn't work

| The run says | What to do |
| --- | --- |
| `AADSTS700213` or `AADSTS70021`, no matching federated identity | The subject in step 3 is wrong. The error quotes the one it was sent: use that |
| `ACTIONS_ID_TOKEN_REQUEST_URL` is empty, or the sign-in address isn't valid | `id-token: write` is missing from the `sign` job |
| `Forbidden`, or the caller isn't authorized | The app is missing a role, or it was added in the last few minutes. If the vault limits which networks can reach it, a hosted runner can't |
| `has no certificate called` | Check the two names. If you asked your own authority, the certificate they sent back hasn't been imported yet |
| `gave no timestamp ... Trying again`, then `couldn't be signed` | Read the error just above it, which says what failed: the vault or the timestamp server |
| `reads as UnknownError after signing, not Valid` | Your authority's certificates are missing: see [With your own authority](#with-your-own-authority) |

---

## Related

- [Signing Your Releases](./signing-releases.md)
- [Updating Your Workflows and Templates](./updating-scaffold.md)
- [Securing Your Repository](./github/github-securing-your-repository.md)
