---
layout: default
title: Signing Your Releases
parent: Tutorials
nav_order: 3.7
---

# Signing Your Releases

**Sign Release** is an optional workflow that signs a copy of a release with your organization's code signing certificate. Windows machines that only run signed scripts can then import your module, and anyone can see that you released it and that nobody has changed it since.

Most projects don't need it. Build and Release is the same with it or without it. Needs ModuleForge 1.7 or newer, and works on GitHub and Azure DevOps.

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

```mermaid
flowchart LR
    BR["Build and Release\nv1.7.0"] -->|"the package it made"| C["Check\nis this exactly\nwhat was released?"]
    C --> S["Sign\nas v1.7.1"]
    S --> T["Test\nonly signatures added?\nbuild tests"]
    T --> R["Release\nv1.7.1+signed"]
```

Build and Release makes a release as it always has. Then Sign Release takes the package from that run, signs a copy, and releases the copy beside the original. Your feed ends up with both.

### The signed copy takes the next version

A package feed holds one package for each version, so the copy can't have the same one:

| The release | Its signed copy |
| --- | --- |
| `v1.7.0` | `v1.7.1+signed` |
| `v1.7.0-prev003` | `v1.7.0-prev004+signed` |

**The code is the same.** Only the version, a `Signed` tag and the signatures differ, and [the encoding mark](#emoji-and-accents) on a file that needs one. The next release you build carries on from there, so a gap in your version numbers is a signed copy.

This is also why **only the newest release can be signed**. An older one's next version is taken, or would look newer than it is. To sign after something newer is out, run Build and Release again, and sign that.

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
MyModule 1.7.1                True
MyModule 1.7.0               False
MyModule 1.7.0   prev004      True
MyModule 1.7.0   prev003     False
```

| You want to know | How |
| --- | --- |
| The newest signed version | Add `\| Where-Object Signed \| Select-Object -First 1` to the command above |
| Which releases are signed, on GitHub | The tag ends `+signed`, and the title says which release it's a copy of |
| Which releases are signed, in a clone | `git tag --list '*+signed'` |
| Whether an installed module is a signed copy, and of what | `(Get-Module MyModule -ListAvailable).PrivateData.ModuleForge.SignedFrom` gives the release, such as `v1.7.0`. Nothing means it isn't one |
| Whether this machine trusts it | `Get-AuthenticodeSignature` on the module's `.psm1`. It should say `Valid` |

> **`Find-PSResource -Tag Signed` doesn't work** on GitHub Packages or Azure Artifacts, as their kind of feed can't be searched by tag. Filter the list, as above. A feed that needs a sign-in needs `-Credential` too: see [Using Private Package Feeds](./private-package-feeds.md).

**Usually you won't need to look.** When every stable release is signed, which is the default, the newest stable version in the feed is always the signed one. So `Install-PSResource MyModule` gets it.

---

## Step 1 - Get a certificate

You need a **code signing certificate with its private key, as a `.pfx` file with a password**.

| Kind | Trusted by | Good for |
| --- | --- | --- |
| From your organization's own authority, such as AD CS | Machines your organization manages, which already trust the authority | Company-wide tools. The usual choice |
| Self-signed | Only machines where someone has installed it | Trying this out |
| From a public authority | Windows machines everywhere | Modules for people outside your organization. Most public authorities now keep the key on their own hardware or service and won't give you a `.pfx`: see [Keeping the key somewhere else](#keeping-the-key-somewhere-else) |

If your own authority issued it, export the `.pfx` **with every certificate in its chain**. The runner has never heard of your authority, so it needs them to check the signature.

---

## Step 2 - Add the workflow

On a branch, from your project's folder:

```powershell
Add-MFProjectWorkflow -Name SignRelease
```

That adds `.github/workflows/signRelease.yml`, `.azuredevops/pipelines/signRelease.yml`, or both, and the scripts they call, most of them in `scripts/signing/`, which a project that doesn't sign never has.

Don't merge it yet: stable releases start being signed as soon as it's on `main`, and the key isn't there. Do step 3 first.

---

## Step 3 - Give it the key

The `.pfx` goes in as text. This puts it on the clipboard, and nowhere else:

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes('C:\path\to\certificate.pfx')) | Set-Clipboard
```

It needs two secrets. Copy something else afterwards, so the key isn't left on the clipboard.

| Secret | Value |
| --- | --- |
| `SIGNING_CERTIFICATE` | The text on the clipboard |
| `SIGNING_CERTIFICATE_PASSWORD` | The `.pfx` file's password |

### GitHub

Keep them in an **environment**, which hands them out only to runs from `main`:

1. Go to **Settings → Environments → New environment**, and call it `signing`.
2. Under **Deployment branches and tags**, choose **Selected branches and tags**, and add `main`.
3. Add the two secrets to the environment.
4. In `signRelease.yml`, find the `sign` job and uncomment its `environment: signing` line.

Environments are available to every public repository, and to private ones on GitHub Pro, Team and Enterprise. Without one, add the two as repository secrets, under **Settings → Secrets and variables → Actions**, and leave the file alone.

> **Know who can reach a repository secret.** Anyone who can push a branch can write a workflow that reads it. So write access to the repository is access to your signing key. An environment closes that.

### Azure DevOps

Keep them in a **variable group**, as only the pipeline and branch you choose can read its secrets:

1. Create a pipeline for `.azuredevops/pipelines/signRelease.yml`, and call it Sign Release.
2. Go to **Pipelines → Library → + Variable group**, and call it `moduleforge-signing`.
3. Add the two, and click the padlock on each to make it secret. Checks and permissions protect only secret variables.
4. Under **Pipeline permissions**, allow only Sign Release.
5. Under **Approvals and checks**, add **Branch control**, and allow `refs/heads/main`. Write it in full, as `main` alone matches nothing.
6. In `signRelease.yml`, find the `sign` job and uncomment its `- group: moduleforge-signing` line.
7. So that Build and Release can start it, open Sign Release's own security, and set **Queue builds** and **Edit queue build configuration** to **Allow** for **\<Project\> Build Service (\<organization\>)**.

To try signing first, you can add the two as secret variables of the pipeline itself, and leave the file alone. Anyone who can push a branch and run the pipeline can then read them.

Uncommenting the line, on either platform, makes the file one you've changed, so `Update-MFProjectTemplate` leaves it for you to [update by hand](./updating-scaffold.md).

---

## Step 4 - Try it

Merge it. You need a release made by ModuleForge 1.7's Build and Release, so run that first if you haven't got one.

On GitHub, go to **Actions → Sign Release → Run workflow**. On Azure DevOps, open the pipeline and choose **Run pipeline**. Tick **dry run**, and leave the rest.

It checks, signs and tests your newest release, and stops before releasing anything. The run's summary lists the files it signed.

---

## When it runs

By default, **Build and Release starts it for each stable release**, once the release is out. Prereleases aren't signed.

```powershell
Update-MFProject -AutoSignReleases All      #Prereleases too
Update-MFProject -AutoSignReleases None     #Only by hand
Update-MFProject -AutoSignReleases Stable   #The default
```

Commit `moduleForgeConfig.xml` afterwards. Whatever the setting, you can run Sign Release by hand for the newest release.

If it can't start, Build and Release says so as a warning and still passes, as your release is out. Run Sign Release by hand.

---

## What it checks before it signs

A signature tells people you vouch for this code, so the first job tries hard to find a reason not to:

- **The run was yours.** It ran Build and Release, in this repository, from a branch you allow, on a commit that's part of that branch, and it passed. A copy of the workflow changed on somebody's branch doesn't count, however well its files agree with each other. The branches are the ones in `limitReleasesToBranches`, or your default branch.
- **The tag is on the commit that was built.**
- **The package is the one that was released.** Its hash, every file inside it, `release.json` and the SBOM all have to agree. On GitHub, so do the hashes in the release notes and the files on the release page.
- **It's the newest release, and not signed yet.**

Any difference stops the run, and the message names each one. Nothing is signed.

It takes the package from the run's artifacts, not from the release page, where a file can be replaced. So the run has to be there still: GitHub keeps artifacts for 90 days unless your repository says otherwise.

---

## What gets signed

The files PowerShell runs when it imports your module: the manifest, the `.psm1`, and any script, type or format file the manifest loads, such as the validators.

**Nothing under `resource/` or `bin/` is signed.** Those files aren't tested, linted or scanned with the rest, and signing them would vouch for something nobody checked. Two things follow:

- Under `AllSigned`, a script your module ships in `resource/` won't run, even though the module does.
- `Install-PSResource -AuthenticodeCheck` checks every script in a package, so it **refuses a module that has an unsigned one** in `resource/`. The run's summary lists any script it left unsigned.

`release.json` still has a hash of every file, those included.

### Emoji and accents

A signature covers a file's text, not its bytes, so Windows has to decide how to read the file first. If a script has an emoji or an accented letter, and nothing at its start to say it's UTF-8, Windows guesses, and the guess can depend on the machine's language settings. A file signed on one machine can then read as `HashMismatch` on another, though nobody has changed it.

So Sign Release adds that mark, called a byte order mark, to each file it signs that needs one. You don't have to do anything. It also means Windows PowerShell 5.1 shows those characters properly, which it doesn't without the mark.

---

## How it stays safe

- **Only the Sign job has the key,** on a machine of its own, in one step. That job installs nothing, and runs none of your module's code.
- **Signing can't change your code.** The Test job makes the unsigned copy again itself, from the package that was released, and compares the signed one with it. The only difference allowed is a signature at the end of each signed file.
- **The signed package is the one that's tested.** It has to import with only signed scripts allowed, then pass your build tests, on Windows.
- **The job that releases runs nothing from the repository.** On GitHub it's also the only one that can write. It checks every file it releases against the hash the Sign job gave, the public certificates included, as those are what people are asked to trust.
- **On GitHub, nobody sees half a release.** It's published once all its files are attached. If a run fails on the way, rerun the job: it makes the release again, and only leaves an existing one alone when every file in it matches.
- **It never falls back to unsigned.** With a missing or expired certificate, no answer from the timestamp server, or a signature that doesn't check out, the run stops, and nothing is released.

Each signature has a timestamp from DigiCert's public server, so it stays valid after your certificate expires. The server is sent a hash, never your code.

### On locked-down machines

Machines with App Control for Business or AppLocker run PowerShell in [Constrained Language Mode](../Concepts/ProjectRuleSets.md#clm), which blocks a lot of ordinary code. Signing gets a module out of most of that, where the machine's policy trusts your certificate. The Test job checks whether it's enough for yours, by running the same rule on the files before and after signing. The signed release's notes have the answer:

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

| | The release | Its signed copy |
| --- | --- | --- |
| Tag | `v1.7.0` | `v1.7.1+signed`, on the same commit |
| Release title, on GitHub | Release v1.7.0 | Release v1.7.1, signed copy of v1.7.0 |
| Notes | What changed | Who signed it, a link to the release it's a copy of, and whether [CLMCheck](#on-locked-down-machines) passed |
| Attached | The package, `release.json`, `bom.json` | The same, for the signed package, and `signing-certificates.p7b`, the public half of your certificate |

On GitHub, **Latest** stays on the release whose notes say what changed. PSGallery and Docs Update use that one too, unless you name a signed one by its tag.

Azure DevOps has no release page, so those files are in the `release-identity` artifact of the Sign Release run. Retain the runs of releases you may need to check.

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

- **The vault stores the `.pfx`, and hands it over.** In the `sign` job, one block of the script fetches the key. It's marked **What signs the files**. Change only that block, and leave `CertificatePath` and `CertificatePassword` in `$signer`. The key is still on the runner while it signs.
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
| `is newer than ..., and only the newest release can be signed` | Run Build and Release again, and sign that |
| `is signed already, as` | Nothing. The signed copy is the version it names |
| `only main can release a version to sign` | The release was made from another branch. Make it from `main`, or add the branch with `Update-MFProject -LimitReleasesToBranches` |
| `has no release-package artifact to download` | The run was a dry run, or is too old and its artifacts are gone. Run Build and Release again |
| `release.json doesn't list its files` | The release was made before 1.7. Update your templates, and release again |
| `was released while this ran` | Something newer came out in the meantime. Sign that one |
| `SIGNING_CERTIFICATE or SIGNING_CERTIFICATE_PASSWORD ... is missing or empty` | Add both. If they're in an environment or a variable group, uncomment its line in the `sign` job, and check the branch is allowed |
| `isn't a .pfx file as base64` | Copy the text again, with the command in step 3 |
| `expired on` | Replace both secrets with the new certificate's |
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
