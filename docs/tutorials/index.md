---
layout: default
title: Tutorials
has_children: true
nav_order: 4
---

# Tutorials

Step-by-step setup for each platform:

- [GitHub](./github/)
- [Azure DevOps](./azureDevOps/)

Each ends with a short page on locking the repository down: protecting `main`, naming who reviews a change to the pipelines, and saying who can release. See [GitHub](./github/github-securing-your-repository.md) or [Azure DevOps](./azureDevOps/azureDevOps-securing-your-repository.md).

For both platforms, in the order you'll meet them:

- [Checking Your Work with Preflight](./preflight.md): run what the pipelines will, on your own machine, before you push
- [Finding Repeated and Similar Code](./repeated-code.md): what to do before adding a function that's already there
- [Deciding What a Pull Request Must Pass](./pull-request-checks.md): the runners, coverage targets and findings that fail a check, as settings
- [Faster Checks for Larger Projects](./faster-checks.md): running your tests in parallel, for when they take minutes
- [Making the Most of Releases](./releases.md): what to pick in the Build and Release form, and when
- [Releasing from a Pull Request](./release-handover.md): the optional Release Handover, where a label or a 🚀 releases a pull request when it merges
- [Signing Your Releases](./signing-releases.md): signing with your organization's certificate, for machines that only run signed scripts
- [Signing with Azure Key Vault](./signing-azure-key-vault.md): signing with a key that never leaves the vault
- [Using Private Package Feeds](./private-package-feeds.md): installing your module from GitHub Packages or Azure Artifacts, building with modules from any other private feed, and the quirks
- [Testing the Published Module](./build-test.md): the build tests that run before each release, and the optional Build Test that runs after
- [Updating Your Workflows and Templates](./updating-scaffold.md): getting a new ModuleForge version's workflows into your project, without losing your own changes
- [Bringing an Existing Module to ModuleForge](./migrating-existing-module.md): moving a module you already have, keeping the versions you've published
