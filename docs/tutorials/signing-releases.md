---
layout: default
title: Signing Your Releases
parent: Tutorials
nav_order: 3.7
---

# Signing Your Releases

Build and Release can sign your module with your organization's code signing certificate before it releases it. Windows machines that only run signed scripts can then import it, and anyone can see that you released it and that nobody has changed it since.

Most projects don't need it, and it's off unless you turn it on. Needs ModuleForge 1.7 or newer. It's in the templates for GitHub and Azure DevOps.

---

## Do you need it?

| Your users' machines | Signing |
| --- | --- |
| Windows, with the `AllSigned` execution policy | Needed. PowerShell refuses an unsigned module |
| Windows, with App Control for Business | Usually needed. A policy can trust your certificate, so your modules run in full language mode |
| Windows, with `RemoteSigned` | Rarely needed. Modules installed with `Install-PSResource` import either way |
| Linux or macOS | No effect. PowerShell there doesn't check signatures |

If you only want to know whether a file has changed since its release, you don't need a certificate: every release already has [hashes for that](../Concepts/VerifyingARelease.md).

---

## How it works

Two settings decide how your project releases:

| Setting | Values | Decides |
| --- | --- | --- |
| `ReleaseBehaviour` | `NoSign`, the default, or `SimpleSign` | Whether releases are signed, and how |
| `SignPrereleases` | `$false`, the default, or `$true` | Whether prereleases are signed too |

With `SimpleSign`, Build and Release signs the package after its tests pass, tests it again, and only then releases it:

```mermaid
flowchart LR
    B["Build"] --> T["Test\nbuild tests"]
    T --> S["Sign"]
    S --> T2["Test the signed package\nonly signatures added?\nbuild tests again"]
    T2 --> R["Finalise\ntag and publish"]
```

**There's one package for each version, signed or not.** A signed `v1.7.0` is `v1.7.0`, on your feed and on its release page. There's no unsigned one beside it to install by mistake.

"Simple" is about the key: it's one `.pfx` file, kept as a secret on GitHub, and as a secure file on Azure DevOps. For a key that never leaves a vault, see [Keeping the key somewhere else](#keeping-the-key-somewhere-else).

A release that isn't to be signed, such as a prerelease with `SignPrereleases` off, skips the two extra jobs and goes out as it was built.

---

## Telling signed from unsigned

The package in the feed carries a `Signed` tag, so you can tell without installing anything. To see every version, and which ones are signed:

```powershell
Find-PSResource -Name MyModule -Repository MyFeed -Version '*' -Prerelease |
    Select-Object Name, Version, Prerelease, @{ n = 'Signed'; e = { $_.Tags -contains 'Signed' } }
```

```text
Name     Version Prerelease Signed
----     ------- ---------- ------
MyModule 1.7.0                True
MyModule 1.7.0   prev003     False
MyModule 1.6.2               False
```

| You want to know | How |
| --- | --- |
| The newest signed version | Add `\| Where-Object Signed \| Select-Object -First 1` to the command above |
| Whether a release is signed, on GitHub | Its notes have a **Signed** section, and `signing-certificates.p7b` is attached |
| Whether a release is signed, on Azure DevOps | The run's **Release summary** says by whom |
| Whether an installed module is signed, and whether this machine trusts it | `Get-AuthenticodeSignature` on the module's `.psm1`. It should say `Valid` |

> **`Find-PSResource -Tag Signed` doesn't work** on GitHub Packages or Azure Artifacts, as their kind of feed can't be searched by tag. Filter the list, as above. A feed that needs a sign-in needs `-Credential` too: see [Using Private Package Feeds](./private-package-feeds.md).

---

## Step 1 - Get a certificate

You need a **code signing certificate with its private key, as a `.pfx` file with a password**.

| Kind | Trusted by | Good for |
| --- | --- | --- |
| From your organization's own authority, such as AD CS | Machines your organization manages, which already trust the authority | Company-wide tools. The usual choice |
| Self-signed | Only machines where someone has installed it | Trying this out |
| From a public authority | Windows machines everywhere | Modules for people outside your organization. Most public authorities now keep the key on their own hardware or service and won't give you a `.pfx`: see [Keeping the key somewhere else](#keeping-the-key-somewhere-else) |

If your own authority issued it, export the `.pfx` **with every certificate in its chain**. The runner has never heard of your authority, so it needs them to check the signature.

**Give it a long, random password.** On Azure DevOps, the password is what keeps the file locked until the step that signs. GitHub hides a secret's value wherever it turns up in a run, so a short, common word can hide part of what one job hands to the next, and the run stops.

---

## Step 2 - Turn it on

On a branch, from your project's folder:

```powershell
Update-MFProject -ReleaseBehaviour SimpleSign
```

That changes the setting, and swaps `releaseModule.yml` for the one that signs. It also adds the scripts it runs, in `scripts/signing/`, which a project that doesn't sign never has. Commit all of it.

If it warns that Build and Release is out of date, run `Update-MFProjectTemplate` too, or releases may not be signed.

Don't merge it yet. Once it's on `main`, a stable release has to be signed, and the key isn't there. Do step 3 first.

---

## Step 3 - Give it the key

Each platform has its own place for it: [GitHub](#github), or [Azure DevOps](#azure-devops).

### GitHub

The `.pfx` goes in as text. This puts it on the clipboard, and nowhere else:

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes('C:\path\to\certificate.pfx')) | Set-Clipboard
```

It needs two secrets. Copy something else afterwards, so the key isn't left on the clipboard.

| Secret | Value |
| --- | --- |
| `SIGNING_CERTIFICATE` | The text on the clipboard |
| `SIGNING_CERTIFICATE_PASSWORD` | The `.pfx` file's password |

Keep them in an **environment**, which hands them out only to runs from `main`:

1. Go to **Settings → Environments → New environment**, and call it `signing`.
2. Under **Deployment branches and tags**, choose **Selected branches and tags**, and add `main`.
3. Add the two secrets to the environment.
4. In `releaseModule.yml`, find the `sign` job and uncomment its `environment: signing` line.

Make the environment before you merge that line. If a workflow names one that isn't there, GitHub makes it, open to every branch.

Environments are available to every public repository, and to private ones on GitHub Pro, Team and Enterprise. Without one, add the two as repository secrets, under **Settings → Secrets and variables → Actions**, and leave the file alone.

> **Know who can reach a repository secret.** Anyone who can push a branch can write a workflow that reads it. So write access to the repository is access to your signing key. An environment closes that.

Uncommenting the line makes the file one you've changed, so `Update-MFProjectTemplate` leaves it for you to [update by hand](./updating-scaffold.md).

### Azure DevOps

The `.pfx` is a **secure file**, and its password is a secret in a **variable group**. Both are in **Pipelines → Library**:

1. Rename your file to `moduleforge-signing.pfx`. Under **Secure files**, upload it.
2. Under **Variable groups**, make one called `moduleforge-signing`. Add `SIGNING_CERTIFICATE_PASSWORD`, with the file's password, and click the padlock to make it secret. Checks and permissions protect only secret variables.
3. On the secure file, open **Pipeline permissions**, and allow only Build and Release.
4. Still on the secure file, open **Approvals and checks**, add **Branch control**, and allow `refs/heads/main`. Write it in full, as `main` alone matches nothing.
5. Do steps 3 and 4 again on the variable group.

There's no pipeline file to change, and no pipeline to create: `releaseModule.yml` is part of Build and Release.

**Don't skip steps 3 to 5.** Without them, anyone who can push a branch can read the certificate and its password, with a changed copy of `releaseModule.yml`.

Azure DevOps looks for both before a run starts, whether or not that release will be signed. So every branch you release from has to be one their checks allow.

> **Why not a secret variable, as on GitHub?** A variable in a variable group can have 4,096 characters at most. A 3072-bit certificate is longer than that as text, before you add the authority that issued it. The password fits easily.

**To renew the certificate**, delete the secure file and upload the new one with the same name, as a secure file can't be changed. Then set its permissions and its check again, and update the password.

Azure DevOps downloads the file before the `sign` job's first step. So it's on that machine for the whole job, but only the step that signs has the password, and that step deletes the file. The job runs none of your module's code.

---

## Step 4 - Try it

Merge it. Then run Build and Release from `main` with **dry run** ticked, and a Release choice that would be signed. That's a stable one, or any with `SignPrereleases` on.

It builds, tests, signs, and tests the signed package, then stops before releasing anything. The run's summary lists the files it signed.

---

## Which releases are signed

**Each stable release is signed.** Prereleases aren't, unless you ask:

```powershell
Update-MFProject -SignPrereleases $true
```

Leaving it off is usually right. Your key then signs only what you've decided to release for good, and prereleases take less time, as signing adds two Windows jobs. Turn it on if the machines you test prereleases on only run signed scripts.

Commit `moduleForgeConfig.xml` afterwards. You can change either setting between any two releases, and the next one follows it. An existing release is never signed afterwards: to have a signed one, make another release.

To stop signing, run `Update-MFProject -ReleaseBehaviour NoSign`.

**Only a branch you release from can sign**: one in `limitReleasesToBranches`, or your default branch when that isn't set. From any other branch, a release that would be signed stops before anything is released. A dry run still works from any branch, and leaves signing out.

---

## What gets signed

The files PowerShell runs when it imports your module: the manifest, the `.psm1`, and any script, type or format file the manifest loads, such as the validators.

**Nothing under `resource/` or `bin/` is signed.** Those files aren't tested, linted or scanned with the rest, and signing them would vouch for something nobody checked. Two things follow:

- Under `AllSigned`, a script your module ships in `resource/` won't run, even though the module does.
- `Install-PSResource -AuthenticodeCheck` checks every script in a package, so it **refuses a module that has an unsigned one** in `resource/`. The run's summary lists any script it left unsigned.

`release.json` still has a hash of every file, those included.

### Emoji and accents

A signature covers a file's text, not its bytes, so Windows has to decide how to read the file first. If a script has an emoji or an accented letter, and nothing at its start to say it's UTF-8, Windows guesses, and the guess can depend on the machine's language settings. A file signed on one machine can then read as `HashMismatch` on another, though nobody has changed it.

So signing adds that mark, called a byte order mark, to each file it signs that needs one. You don't have to do anything. It also means Windows PowerShell 5.1 shows those characters properly, which it doesn't without the mark.

---

## How it stays safe

- **It signs what this run built and tested, and nothing else.** The package comes from the same run, checked by its hash. Nobody picks a package to sign.
- **Only the Sign job has the key,** on a machine of its own, in one step. That job installs nothing, and runs none of your module's code.
- **Signing can't change your code.** The next job gets the package ready again itself, from the one that was built, and compares the signed one with it. The only difference allowed is a signature at the end of each signed file.
- **The signed package is the one that's tested.** It has to import with only signed scripts allowed, then pass your build tests, on Windows.
- **The job that releases runs nothing from the repository.** On GitHub it's also the only one that can write. It checks every file it releases against the hash the Sign job gave, the public certificates included, as those are what people are asked to trust.
- **On GitHub, nobody sees half a release.** It's published once all its files are attached.
- **It never falls back to unsigned.** With a missing or expired certificate, no answer from the timestamp server, or a signature that doesn't check out, the run stops, and nothing is released. The last job checks once more that a release meant to be signed is.

Each signature has a timestamp from DigiCert's public server, so it stays valid after your certificate expires. The server is sent a hash, never your code.

### On locked-down machines

Machines with App Control for Business or AppLocker run PowerShell in [Constrained Language Mode](../Concepts/ProjectRuleSets.md#clm), which blocks a lot of ordinary code. Signing gets a module out of most of that, where the machine's policy trusts your certificate. The job that tests the signed package checks whether it's enough for yours, by running the same rule on the files before and after signing. The release's notes have the answer:

| The notes say | Meaning |
| --- | --- |
| `CLMCheck: Pass, with 14 findings unsigned and none signed` | It needs to be signed, and signing is enough |
| `CLMCheck: Pass, signed or not` | It doesn't need signing for this |
| `CLMCheck: Fail, with 14 findings unsigned and 1 signed` | Something would still go wrong once it's signed |

**A Fail never stops a release.** The run's summary lists what's left: usually dot-sourcing, a parameter of an unusual type, a wildcard export, or a script the manifest loads into the caller's session. On Azure DevOps, which has no release notes page, the summary has the result too.

It's an idea, not proof, as it reads the code without running it. Try the module on a locked-down machine if it matters.

> **Avoid validators in a module you sign.** A module with [validation classes](../Concepts/Classes_Enums_And_Validators.md) always says Fail, and don't expect it to work on a locked-down machine, signed or not. ModuleForge has to load validators through `ScriptsToProcess`, which runs them in the caller's session, where Constrained Language Mode still applies. Signing doesn't change that. Use PowerShell's own attributes, such as `[ValidateSet()]`, `[ValidatePattern()]` and `[ValidateScript()]`, or an enum, or check the value at the start of the function.
>
> Signed validators do load on a machine that only asks for signed scripts, with the `AllSigned` policy.

---

## What a signed release has

A signed release is an ordinary one, with a little more:

| | |
| --- | --- |
| **The package** | Signatures on [the files PowerShell runs](#what-gets-signed), and a `Signed` tag |
| **`signing-certificates.p7b`** | The public half of your certificate, and the authorities above it, for the machines that use the module |
| **The release notes, on GitHub** | Who signed it, the certificate's SHA-256 thumbprint, and whether [CLMCheck](#on-locked-down-machines) passed |
| **`release.json`** | The same, with the SHA-256 of the package as it was before it was signed |

The hashes in the notes and in `release.json` are of the signed files, so [checking an installed copy](../Concepts/VerifyingARelease.md) works the same way.

Azure DevOps has no release page, so its files are in the run's `release-identity` artifact. Retain the runs of releases you may need to check.

---

## Setting up the machines that use it

A signature only helps where the certificate is trusted. On each machine:

- The **authority that issued your certificate** has to be in **Trusted Root Certification Authorities**. Machines in your domain usually have it already.
- **Your signing certificate** has to be in **Trusted Publishers**. Without it, `AllSigned` asks the user before running anything of yours, and a script nobody is watching just fails.

Send both out with Group Policy or Intune. `signing-certificates.p7b`, which comes with the release, has the certificates to use.

> **PowerShell 7 needs Microsoft trusted too.** Under `AllSigned`, PowerShell 7 won't load some of its own modules, such as `Microsoft.PowerShell.Security`, unless Microsoft's signing certificate is also in Trusted Publishers.

---

## Keeping the key somewhere else

There are two ways to use a vault:

- **The vault stores the `.pfx`, and hands it over.** In `releaseModule.yml`, in the `sign` job, one block of the script fetches the key. It's marked **What signs the files**. Change only that block, and leave `CertificatePath` and `CertificatePassword` in `$signer`. The key is still on the runner while it signs.
- **The key never leaves the vault, which signs when asked.** This is safer, as there's nothing to steal. The same block takes a `Signer` instead: any script or tool that signs the files it's given, where they are. ModuleForge still picks the files, and checks the certificate before and each signature after, so a signer that misses a file, uses another certificate or changes your code stops the run. [Signing with Azure Key Vault](./signing-azure-key-vault.md) has each step for Azure. For any other service, `Signer` is the part to change.

---

## Before you rely on it

A signature tells every machine that trusts you to run this code. So decide, as an organization:

- **Who can merge to `main`.** They can now release code your machines will trust. [Secure the repository](./github/github-securing-your-repository.md) first.
- **Who looks after the certificate,** and who renews it. The Sign job warns when it has less than 30 days left.
- **What you'll do if the key leaks.** It's easier to plan now than on the day: see [If the key leaks](#if-the-key-leaks).

ModuleForge gives you the workflow. The certificate, the key and what they're used to sign are your organization's responsibility.

---

## If the key leaks

Whoever has your key can sign code that your machines will trust. How to respond is for your organization, and whoever runs its certificates, to decide. This is what's worth knowing when you do:

- **Revoking may not be enough by itself.** Only the authority that issued the certificate can revoke it, and it should. But don't count on PowerShell noticing: it may not check for revocation before it runs a script.
- **Your own machines are where you can block it.** Under `AllSigned`, a script needs its certificate in Trusted Publishers to run unattended, and one in **Untrusted Certificates** is refused. Group Policy or Intune can change both everywhere. App Control has its own policy, so a rule there that trusts the certificate needs changing too.
- **Blocking it blocks your good releases as well.** They were signed with the same certificate. So it helps to have a new certificate, and a release signed with it, ready to go out at about the same time.
- **The date of the revocation matters.** Signatures are timestamped, and one made before that date can stay valid. That can keep your good releases working, but also anything signed with the stolen key before then. The date to ask for is before the leak, not the day you found it.
- **The new key can leak the same way.** Find out how the first one got out before you replace it.

**A bad release isn't a leaked key.** If you signed something you shouldn't have, and the key is safe, revoking the certificate punishes every other release. It's usually better to take that version out of your feed and release a fix. Copies already installed stay trusted until they're removed.

---

## When it doesn't work

| The run says | What to do |
| --- | --- |
| `releaseBehaviour ... is SimpleSign, but ... releaseModule.yml is the one for NoSign` | Run `Update-MFProject -ReleaseBehaviour SimpleSign`, and commit what it changed. If you've changed `releaseModule.yml`, it keeps yours: bring the new one across [by hand](./updating-scaffold.md) |
| `would be signed, but only main can sign` | Run it from `main`, or add the branch with `Update-MFProject -LimitReleasesToBranches`. In an environment, or the checks on a secure file and a variable group, allow it there too |
| `SIGNING_CERTIFICATE or SIGNING_CERTIFICATE_PASSWORD ... is missing or empty`, on GitHub | Add both. If they're in an environment, uncomment its line in the `sign` job, and check the branch is allowed |
| `The sign job handed over nothing` | The certificate's password is a short, common word, and GitHub hid it in what the job handed on. Export the `.pfx` again with a long, random one |
| `Variable group moduleforge-signing could not be found`, or the same about the secure file `moduleforge-signing.pfx`, on Azure DevOps | Add the one it names, or allow Build and Release to use it, under its **Pipeline permissions** |
| `Length of variable 'SIGNING_CERTIFICATE' is invalid`, on Azure DevOps | The certificate goes in as a secure file, not a variable: see [step 3](#azure-devops) |
| `SIGNING_CERTIFICATE_PASSWORD secret variable is missing or empty`, on Azure DevOps | Add it to the variable group, and make it secret |
| `isn't a .pfx file as base64`, on GitHub | Copy the text again, with the command in step 3 |
| `expired on` | Replace the certificate and its password with the new one's |
| `has characters outside ASCII but isn't UTF-8` | Save the file it names as UTF-8, and release again |
| `reads as UnknownError after signing, not Valid` | The chain is missing. Export the `.pfx` again with every certificate in it |
| `gave no timestamp ... after three tries` | The timestamp server is down or blocked. Run it again later |
| `doesn't import under the AllSigned execution policy` | Your module runs or loads a script that isn't signed as it's imported, such as one in `resource/` |

---

## Related

- [Signing with Azure Key Vault](./signing-azure-key-vault.md)
- [Verifying a Release](../Concepts/VerifyingARelease.md)
- [How a Release Is Built](../Concepts/HowAReleaseIsBuilt.md)
- [Making the Most of Releases](./releases.md)
- [Securing Your Repository](./github/github-securing-your-repository.md)
