# ModuleForge Roadmap

## v1.5.2

- [x] **A module name can't point the build outside its folder** (1.5.2-prev001). `Build-MFProject` deleted and recreated `build/<moduleName>`, so a moduleName of `..` deleted the project, `.git` included, and one with `*` deleted everything it matched in `build/`. **Done:** a private `Test-MFModuleName` allows letters, digits, dots, hyphens and underscores, starting with a letter or digit, with no `..`, no dot at the end and no Windows device name. `New-MFProject` and `Update-MFProject` check `-ModuleName` with it, and `Build-MFProject` checks the config before touching the disk, as the config can be edited by hand. The build then only deletes a folder directly inside `build/`, with `-LiteralPath`
- [x] **Projects build from a folder whose name has brackets** (1.5.2-prev001). `-Path` reads `[` and `]` as a wildcard, so a project in `My[Team]Module` couldn't build. **Done:** the build, `Get-MFFolderItems`, `Get-MFFolderItemDetails` and `Get-MFMissingBuildFunction` use `-LiteralPath`. `Start-Job` can't start in such a folder, so the dependency scan starts in the temp folder and moves itself, and `New-ModuleManifest` can't write there either, so the manifest is written in the temp folder and moved into place. Every other `Remove-Item` uses `-LiteralPath` too
- [x] **The Commit Summary names the Release choice and the version a release now would make** (1.5.2-prev001), brought forward from 1.6, as the old line could mislead: in a minor series under way, a `feat` said "the next release is at least a new minor version", and New Prerelease Series: minor would have skipped to the next minor. **Done:** `Get-MFCommitSummary.ps1` reads the version tags and counts everything since the last stable, this branch and what's merged into the base, as `Get-MFNextRelease` does. It says, for example, "**Next Prerelease** makes **v1.6.0-prev003**, if released now, or **Promote to Stable** makes **v1.6.0** once it's tested", with a hidden `moduleforge:next-release` marker and a `NextRelease` property. Tests build tagged repositories and check it agrees with `Get-MFNextRelease` and `Get-MFNextSemver`. The Azure DevOps pipeline fetches tags
- [x] **The Commit Summary's release line is four lines: the situation, the recommendation, its impact, and how** (1.5.2-prev002). Tried on the test repositories, the one sentence was hard to read, and a project with no stable release read as "already a major series". **Done:** **Situation:** says what's in the branch and what's merged, and whether the series should take it: "The v2.0.1 series is a patch series, so it shouldn't take a new feature", or "The v1.0.1 series is the first, as there's no stable release yet". **Recommend:** names the choice, with Promote to Stable while a series is under way. **Impact if followed:** gives the version from and to, such as `v2.0.1-prev015 → v2.1.0-prev001`. A branch with nothing for the release notes, such as a chore, still gets all four lines, with **Recommend:** saying nothing for this branch, and what the next release needs, as a chore can be what's merged before a release. One whose commits it can't read says so under **Recommend:**. **How:** quotes the option to choose in Build and Release word for word, read from the project's own workflow or pipeline, so a customised option reads as the project wrote it, and names the choice when there's no file
- [x] **DocsUpdate has `contents: read`** (1.5.2-prev001). Its job lists its permissions, which sets the rest to none, and its checkout and `gh release list` use `GITHUB_TOKEN`, so it failed on a private repository. **Done:** in the template and ModuleForge's own copy

## v1.5.1

- [x] **Release notes are shortened to fit the module manifest** (1.5.1-prev001), after PSGallery refused 1.5.0, whose 11,490 characters of notes were over its 10,600. **Done:** `Build-MFProject` cuts the manifest's notes, and the description's with `-IncludeReleaseNotesInDescription`, to 2,000 characters at the end of a line, ending with a link to the full notes: the GitHub release from a github.com project URI, or the project URI. The GitHub release keeps them in full. A private `Limit-MFReleaseNote` does the cutting

## v1.6.0

- [ ] Optional code-signing support in the pipeline - keep it simple: the workflow checks for a code-signing cert and, if present, signs the module **before** the local publish step. Opt-in (no cert = no-op), so it never gets in the way. Design note: signing is intentionally not used by MF's own pipeline; the hard part is testing it (would require handling a real private+public key pair), so the test story needs thought. Pairs with the docs signing tutorial below. Moved from 1.4.0: it needs to be done well, not quickly Moved from 1.5.0 on 2026-12-06, as it needs a real key pair to test properly

## v1.7.0

- [ ] **Project config as `moduleForgeConfig.psd1`, with `moduleForgeConfig.xml` still read when there's no PSD1.** Readable, commentable and reviewable in a pull request, the same format as the manifest and `BuildDependencies.psd1`, and `Import-PowerShellDataFile` only reads data where `Import-Clixml` can reconstruct objects. Its own prerelease series, as it's the one change that reaches into every project's own files:
  - The config file is also how everything finds a project's root, and every test in every project walks up to `moduleForgeConfig.xml`. Those tests are the project's code, so a project whose XML goes away loses all its tests
  - A private `Get-MFProjectConfig` reads the PSD1 if there is one and the XML otherwise; the standalone scripts, workflow templates and root-finding accept either file
  - Writing the PSD1 needs a writer (`Format-MFManifestBlock` is most of one) and plain values only, so `minimumPsVersion` is stored as a string
  - `Convert-MFProjectConfig` writes the PSD1, and updates or lists the test files still looking for the XML, with Managed project workflows updating the templates
- [ ] **Maintenance branches: a patch for an earlier stable release during a prerelease series.** Today a fix for 1.4.x can't be released while 1.5.0 is in prerelease. Branches for features and for maintenance would make it easier for several people to work on a project at once. These all need changing, in the GitHub and Azure DevOps templates:
  - **Versions come from every tag in the repository** (`git tag --list` in `Get-MFGitVersionTag`), so Build and Release on a `release/1.4` branch from `v1.4.1` still sees `v1.5.0-prevN` as the latest. On the default branch, keep reading every tag. On any other branch, read only the tags it contains (`git tag --merged HEAD`), so `release/1.4` sees `v1.4.1`, and `main` never sees `v1.4.2`
  - **Refuse a version whose tag already exists, naming it**, as `main` could otherwise work out a 1.4.2 of its own
  - **Pester runs on pull requests into `release/**`**, so the Pester gate finds a run for the commit being released. The gate already looks up the run for that exact commit with the API's `head_sha` filter, since 1.5.0, so another branch's run doesn't affect it
  - **Only patch releases on a maintenance branch**
  - **A maintenance release isn't marked Latest on GitHub when a newer stable exists**, and doesn't run `docsUpdate`, which would rebuild the docs site from the older branch. PSGallery needs nothing, as installing still takes the highest stable version
  - **The fix is cherry-picked to `main`**, so it's also in the next series' notes. Document that, and the branch naming, in the guide
  - **Until then**, an urgent fix to an earlier stable release is a hand-made release: branch from its tag, `Build-MFProject -Version`, then tag and publish
- [ ] **Consider: Build and Release on merge, from a pull request label.** A label such as `release: next prerelease`, `release: minor series` or `release: major series` starts Build and Release when the pull request merges. A person still chooses the release, so it keeps the rule of no version bumps decided from commit prefixes, and one release per pull request is what the Pester gate already asks for. A label rather than a `release(...)` commit, which would be an empty commit in the history for good, misuses a scope, and would need leaving out of every project's changelog prefixes. Notes:
  - No label, no release. Promote to Stable stays manual, as it's a decision about a series, and ModuleForge's own needs `psgallery-prerelease`. The form stays for dry runs, reruns and other dependency sources
  - Opt-in per project, such as through `Add-MFProjectWorkflow`
  - A `concurrency` group, so two quick merges queue rather than race for a tag
  - Azure DevOps PRs have tags, but the pipeline has to find the PR from the "Merged PR N" commit through the API
  - The preflight's NextRelease could suggest the label
  - Goes well with maintenance branches, as a label on a pull request into `release/1.4` would release the patch

## Docs Site

- [ ] Add document signing tutorial - working YAML example showing how to bolt signing onto the existing pipeline
- [ ] **Commit Prefixes guide to match how commits are actually written.** Measured on 2026-12-01, across 116 commits since October: every one has a prefix, but only 12 use the imperative mood the guide asks for ("If applied, this commit will..."), and 69% go over its 72-character limit (median 95, longest 171). The repository's own style describes the result in the present tense, such as "build fails when a source file can't be read", which reads better now that the subject is the release note. Describe that style in the guide, with a realistic limit of about 100 characters, rather than change the habit. `ci:` was also used 7 times against the guide's advice, which Configurable changelog prefixes settles by making it a known, excluded prefix
- [ ] **Explain the two kinds of prerelease.** Every prerelease goes to GitHub Packages and the GitHub release assets, for the maintainer and the downstream test repositories. Only selected ones are promoted to PSGallery, for people who opt in with `-Prerelease`, so the Gallery's version list has gaps, such as `prev003` then `prev007`. The PSGallery release installs and republishes the exact package already tested, rather than rebuilding it, so its checksums match the GitHub release. This is artifact promotion through channels, as PowerShell (daily, preview, GA), .NET (nightly feeds, then nuget.org previews) and many NuGet projects (a CI feed, then nuget.org) do. Say so in ModuleForge Builds Itself and Making the Most of Releases, so the gaps make sense and other projects can copy the pattern with the PSGallery workflow

## Discoverability / SEO

Improve SEO

- [x] **Add `jekyll-sitemap` plugin** to docs `_config.yml` (already have `jekyll-seo-tag`; sitemap is on the GH Pages allowlist) so crawlers get a `sitemap.xml`. **Done:** the site serves `/ModuleForge/sitemap.xml`. As the site isn't at the domain root, no crawler finds a `robots.txt` pointing to it, so it's submitted in Search Console
- [x] **Put the keyword in the title** - change docs `title` / add a `tagline` so page `<title>`s carry "PowerShell" (e.g. `ModuleForge - PowerShell Module Build Tool`). **Done:** a `tagline` of "PowerShell Module Build Tool", which `jekyll-seo-tag` puts in the home page's title. The site title is unchanged, so other pages stay "Page | ModuleForge", and the sidebar is unaffected
- [x] **Add an icon + OG/social image** (1.5.0) - `iconUri` in the manifest is empty and links unfurl blank; a social card lifts click-through and backlinks. **Done:** the icon pack is in `img/icon`. The manifest's `IconUri` is the 128px icon's raw GitHub URL, for PSGallery, and the README shows it. The docs site uses the transparent SVG as its logo, the 32px icon as its favicon, and the 512px icon as the social image, which unfurls as a small square card. A 1200x630 card with the name and a tagline would unfurl larger, if one is made later
- [x] **`llms.txt` for AI tools** (1.5.0) - **Done:** `docs/llms.txt`, from the llmstxt.org convention, lists every docs page with a line on what it's for, so AI tools browsing the web find the right page directly. Keep it in step when pages are added or renamed. Alongside it, a **Working with AI** page covers CONVENTIONS.md, `Get-MFProject`, `Invoke-MFPreFlight` with JSON output, and a pre-push hook with `-FailOnError`
- [x] **Register with Google Search Console** (1.5.0) - verify the site and submit the sitemap; lets us see actual indexing/ranking. **Done:** verified as a URL-prefix property with the file `docs/google015b339ba922a9b2.html`, which must stay on the site, and `sitemap.xml` is submitted
- [ ] **Build backlinks** - PR to `awesome-powershell`, a dev.to / r/PowerShell launch post.

## Considerations

- **Not doing: marking AI-assisted changes in release notes** (an `ai-assisted: true` footer). Decided on 2026-12-06. Whether and how to disclose AI assistance is a project's own policy, not the build tool's, and a marker on some entries reads as a judgement on them. Commit trailers such as `Co-Authored-By:` and `Assisted-by:` already record it, in the commit, which changelog attribution links every entry to

- **GitHub Environments for releases** - an `environment:` on Build and Release and the PSGallery release workflow would allow a `main`-only branch restriction (nothing stops a release from a PR branch today), required reviewers, and environment-scoped secrets such as the PSGallery key. Small change; PSGallery is the strongest case, as a publish there can't be undone

- **Out of scope: integration testing, private or authenticated dependency feeds, and the secrets they need.** ModuleForge does unit testing; anything needing real or private dependencies is the user's to run, in a separate runner or repository if needed. `BuildDependencies.psd1` can name any feed already registered on the runner. Decided during 1.4.0-prev003, as an integration tier kept adding jobs, config files and secrets handling

- **Configurable Pester settings** via `pesterConfig.xml` - stay opinionated for now; the fixed defaults are a feature

## Community Contributions

The following areas are out of scope for the core maintainers but welcome as community contributions. If you'd like to collaborate and add support, please open an issue to request contributor access.

- **GitLab scaffold** - CI/CD pipeline and repo scaffold templates targeting GitLab
- **DSC resource support** - support for authoring and packaging DSC resources
