---
layout: default
title: Concepts
has_children: true
nav_order: 6
---

# Concepts

Why ModuleForge works the way it does. The tutorials show the steps. These pages explain the reasons, so you can decide what fits your project.

## Writing a module

- [Commit Strategy and PR Process](./CommitStrategy_And_PRProcess.md): commits that write the release notes, and what a pull request records
- [Module Versioning with SemVer](./ModuleVersioning_With_SemVer.md): how versions are read from tags, and how prereleases are numbered
- [Writing Pester Tests](./Pester.md): the test pattern, coverage, and what deserves a test
- [Classes, Enums and Validators - Scoping Concerns](./Classes_Enums_And_Validators.md): why they stay inside the module, and how to export them
- [PowerShell Style Recommendations](./PowerShellStyle.md): help, naming and habits that make a module easy to use

## Checking it

- [Project Rules](./ProjectRules.md): your own PSScriptAnalyzer rules, on every pull request
- [Project Rule Sets](./ProjectRuleSets.md): each ready-made rule set, what it finds, and when to add it

## What it depends on

- [Required Modules vs External Module Dependencies](./RequiredModules_vs_ExternalModuleDependencies.md): the two ways a manifest names a dependency
- [Build Dependencies and Version Pinning](./BuildDependencies.md): `BuildDependencies.psd1`, and the versions your pipelines install
- [Where Builds Take Modules From](./RepositoryPolicy.md): the repository policy, declared feeds, and saving dependencies for each run
- [What a Module Was Built With](./DependencyRecord.md): the record of dependencies in each package's manifest
- [The Files ModuleForge Puts in Your Repository](./FilesInYourRepository.md): what the workflows and `scripts/` are for, why they're copies, and how they're updated

## Releasing it

- [How a Release Is Built](./HowAReleaseIsBuilt.md): the build, test and release jobs, and how the package passes between them
- [Release Integrity and Checksums](./ReleaseIntegrity.md): the hashes and build provenance each release records
- [Verifying a Release](./VerifyingARelease.md): checking a module you installed against its release
- [CI Security Model](./CISecurityModel.md): what each workflow may do, and how tokens are kept from code that doesn't need them
- [GitHub and Azure DevOps](./GitHubAndAzureDevOps.md): what's the same on both, and where they differ

## About ModuleForge

- [ModuleForge vs Alternatives](./ModuleForgeVsAlternatives.md)
- [From Bartender to ModuleForge](./Origin.md)
- [ModuleForge Builds Itself](./SelfBuild.md)
- [How ModuleForge Tests Itself](./IntegrationTesting.md)
