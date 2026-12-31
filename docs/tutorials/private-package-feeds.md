---
layout: default
title: Using Private Package Feeds
parent: Tutorials
nav_order: 4
---
# Using Private Package Feeds

ModuleForge's Build and Release publishes your module to a private package feed: GitHub Packages on GitHub, or an Azure Artifacts feed on Azure DevOps. This page covers installing from that feed, on your own machine and in CI, [building with modules from any other private feed](#a-feed-that-needs-a-token), and the quirks you will meet along the way.

You only need to register a feed once per machine. After that, it works like PSGallery, with a credential.

---

## The feed address and token

| | GitHub Packages | Azure Artifacts |
| --- | --- | --- |
| **Feed address** | `https://nuget.pkg.github.com/<owner>/index.json` | Project feed: `https://pkgs.dev.azure.com/<org>/<project>/_packaging/<feed>/nuget/v3/index.json`<br>Organization feed: `https://pkgs.dev.azure.com/<org>/_packaging/<feed>/nuget/v3/index.json` |
| **Scope** | One feed per user or organization, shared by all its repositories | One feed per name, in a project or the organization |
| **Token** | A **classic** personal access token with only `read:packages` | A personal access token with **Packaging: Read** |
| **Username** | Your GitHub username | Anything; your Azure DevOps email is conventional |

> **GitHub only accepts classic tokens for its NuGet feed.** Fine-grained tokens are rejected, even for public packages. A classic token can't be limited to one package or repository: `read:packages` can read every package your account can see. It is read-only, so set an expiry and keep it to that one scope.

If your Azure DevOps organization uses the older `https://<org>.visualstudio.com` address, its feeds are at `https://<org>.pkgs.visualstudio.com/...` instead.

---

## Register the feed

### With a credential each time

Registering a feed doesn't store a credential. You pass it to each `Find-PSResource` or `Install-PSResource` call instead:

```powershell
Register-PSResourceRepository -Name 'MyPackages' -Uri 'https://nuget.pkg.github.com/<owner>/index.json' -Trusted

# Username, and the token as the password
$credential = Get-Credential

Find-PSResource -Name 'MyModule' -Repository 'MyPackages' -Prerelease -Credential $credential
Install-PSResource -Name 'MyModule' -Repository 'MyPackages' -Prerelease -Credential $credential
```

> `Register-PSResourceRepository` has no `-Credential` parameter. To keep the credential with the registration, use a secret vault, below.

### With a secret vault (recommended)

With [Microsoft.PowerShell.SecretManagement](https://learn.microsoft.com/powershell/utility-modules/secretmanagement/overview), PSResourceGet reads the credential from your vault whenever it needs it, so you never pass it again.

1. Store the credential as a secret: the username, with the token as the password.
2. Register the feed with a pointer to that secret:

```powershell
# The PSCredentialInfo type comes from PSResourceGet, and isn't available until the module is imported.
# Without this, you get "Unable to find type [Microsoft.PowerShell.PSResourceGet.UtilClasses.PSCredentialInfo]"
Import-Module Microsoft.PowerShell.PSResourceGet

$credentialInfo = [Microsoft.PowerShell.PSResourceGet.UtilClasses.PSCredentialInfo]::new('VaultName', 'SecretName')
Register-PSResourceRepository -Name 'MyPackages' -Uri 'https://nuget.pkg.github.com/<owner>/index.json' -Trusted -CredentialInfo $credentialInfo

# No -Credential needed from here on
Install-PSResource -Name 'MyModule' -Repository 'MyPackages' -Prerelease
```

---

## Quirks

- **No wildcard searches.** NuGet v3 feeds can't list or search, so `Find-PSResource -Name 'My*'`, or a `Find-PSResource` without `-Name`, returns nothing. Use the exact module name.
- **Prereleases are hidden unless you ask.** Add `-Prerelease` to see and install them. Most of your early builds are prereleases.
- **Updating a prerelease can skip the install.** If `Install-PSResource` reports the module as already installed, add `-Reinstall`. See [the FAQ](../faq.md).
- **A new version can take a moment to appear.** Feeds index a newly published package shortly after the push. If a version your pipeline just published isn't found, wait and try again.
- **Lowercase install folders on Linux and macOS.** GitHub Packages lowercases package names, so `MyModule` can install into a folder named `mymodule`. Windows doesn't mind, but on a case-sensitive file system `Import-Module MyModule` then fails. ModuleForge has `Resolve-MFModuleCase` for this; run it after installing:

```powershell
Resolve-MFModuleCase -ModuleName 'MyModule'
```

The scaffolded workflows do the same thing for you where they install from a feed.

---

## In CI

The scaffolded pipelines already read your own module from your feed. These notes are for when you add your own steps, or read another repository's packages. For modules your module depends on, go to [A feed that needs a token](#a-feed-that-needs-a-token).

| | GitHub Actions | Azure DevOps |
| --- | --- | --- |
| **This repository's feed** | The built-in `GITHUB_TOKEN`, with `packages: read` permission on the job | The built-in `System.AccessToken`, mapped into the step's environment |
| **Another repository's package** | The package must grant the reading repository access: on the package, **Package settings → Manage Actions access**, add the repository with the **Read** role | The project's build service needs a role on the feed |
| **Organization-scoped feed** | Not applicable | Add the build service, usually `<Project> Build Service (<Org>)`, to the feed's **Permissions** with **Feed Reader**, or **Feed Publisher (Contributor)** to publish. Organization feeds often don't include it by default |

### A feed that needs a token

When your module depends on modules from a feed that needs a sign-in, the pipelines need a token for it. That can be Azure Artifacts from GitHub, GitHub Packages from Azure DevOps, a supplier's feed, or a feed on the same platform: the built-in tokens above aren't used for dependencies. From ModuleForge 1.7, it takes three steps.

**1. Make a token that can only read.** For [GitHub Packages or Azure Artifacts](#the-feed-address-and-token), the table at the top says which kind. Give it an expiry date.

**2. Put it in a secret called `MF_FEED_TOKEN_1`.** There are five, up to `MF_FEED_TOKEN_5`.

| | Where |
| --- | --- |
| **GitHub** | **Settings → Secrets and variables → Actions → New repository secret** |
| **Azure DevOps** | A secret variable of that name on **each pipeline that installs modules**: Build and Release, Pester, Lint, and Build Test if you have it. A variable group saves repeating it, but each pipeline file then has to name the group, which makes it one you've changed |

**3. Say which feed uses it**, in [`BuildRepositories.psd1`](../Concepts/RepositoryPolicy.md#declaring-a-feed):

```powershell
@{
    Policy = 'Default'
    Feeds  = @(
        @{ Name = 'Team'; Uri = 'https://pkgs.dev.azure.com/contoso/_packaging/modules/nuget/v3/index.json'; Token = 'MF_FEED_TOKEN_1'; Expires = '2030-01-31' }
    )
}
```

Then name the feed in `BuildDependencies.psd1`, as `repository = 'Team'`, for each module that comes from it.

Good to know:

- **`Token` is the secret's name, never the token.** No user name is needed. Two feeds can share a secret, when one token reads both.
- **Each token goes only to its own feed**, and only when something being installed comes from it.
- **Fill in `Expires`.** Builds warn from 30 days before, so you can renew the token before a release fails on it. GitHub and Azure DevOps don't tell a build when a token is about to run out.
- **Pull requests from a fork, or from Dependabot, get no secrets.** So a check that needs the feed fails on those, and says why.
- **On your own machine,** the feed is used as you've registered it, such as with a secret vault. Or set an environment variable of the same name for the session.
- **A new feed or a changed address shows up in review.** The pull request's Project Rules comment, and preflight's Exceptions step, list any change to where a token is sent.

| The run says | What to do |
| --- | --- |
| `needs the secret MF_FEED_TOKEN_1, which is empty or missing` | Add the secret, under exactly that name. On Azure DevOps, add it to the pipeline that failed |
| `refused the token in MF_FEED_TOKEN_1` | It has expired, been revoked, or can't read that feed. Make another |
| `may not be able to read it`, after a module wasn't found | Check the module's name first. Some feeds say a package isn't there when the token isn't allowed to see it |
| `expired on` | `Expires` has passed. Renew the token, replace the secret, and change the date |

### When your module depends on a module from a feed

List it in `BuildDependencies.psd1`, with `repository` set to the feed's name. Since ModuleForge 1.6, that name matters more than it did:

- **Build and Release checks where each dependency came from.** A module that arrived from another repository than its entry names stops the run. That's what catches a public module with the same name as your private one.
- **Declare the feed in `BuildRepositories.psd1`**, and the pipelines register it themselves, with [its token](#a-feed-that-needs-a-token) if it needs one.
- **The repository policy decides whether PSGallery may be used at all.** Under `Strict`, only the build tools may come from it.

See [Where Builds Take Modules From](../Concepts/RepositoryPolicy.md). `Install-MFProjectDependency` runs the same check on your own machine, with the repositories you have registered.

---

## Related

- [Publishing your module to PSGallery](./github/psGallery-Release-Workflow.md): once it's ready to be public
- [Testing the Published Module](./build-test.md): an automatic check of what you published
- [Where Builds Take Modules From](../Concepts/RepositoryPolicy.md): the repository policy, and declaring a feed
- [Verifying a Release](../Concepts/VerifyingARelease.md): check a module you installed against its release
- [`Resolve-MFModuleCase`](../functions/Resolve-MFModuleCase.md)
