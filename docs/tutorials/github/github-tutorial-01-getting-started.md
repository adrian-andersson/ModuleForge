---
layout: default
title: Getting Started with ModuleForge and GitHub
parent: GitHub
grand_parent: Tutorials
nav_order: 1
---
# Getting Started with ModuleForge and GitHub

This tutorial will demonstrate how to create a simple, single-function module using ModuleForge, with 1 Pester test, and deploy it with GitHub Actions workflows.

## Part 0 - Local Environment Setup

1. Setup your local workspace. You will need to have installed
    - PowerShell 7.6+
    - VSCode (or your IDE of choice)
        - If you use an IDE other than VSCode, you will need to correct the instructions in this tutorial accordingly
    - GIT commandline
2. Install PowerShell module dependencies. You will need the following modules from the PSGallery:
    - `Pester` 6.3+
    - `PSScriptAnalyzer` 1.25+
    - `Microsoft.PowerShell.PSResourceGet` 1.1.1+ (included with PowerShell 7.6)
    - `ModuleForge` 1.6.0+

> Note: All the required modules are cross-platform compatible. Your OS of choice does not matter.

Here is a code-snippet to help get you started

```powershell
Install-PSResource -repository PSGallery -Name Pester,PSScriptAnalyzer,ModuleForge
```

## Part 1 - New Repository

1. Sign in to GitHub
2. Browse to your personal repositories and select 'Create a new repository'
3. Fill in the new repository details
   - Repository Name should be 'psGetHelloWorld'
   - Repository Description should be 'Another Hello World Module'
   - Repository should be private
   - Tick **Add a README file**, so the repository starts with a `main` branch
    ![GitHub new repository form](./img/newRepo.png)
4. Clone your repository to your local environment, and change into its folder

```powershell
# Swap in your GitHub username. The repository's green Code button shows the address
git clone https://github.com/<your-username>/psGetHelloWorld
Set-Location psGetHelloWorld
```

## Part 2 - Create a new ModuleForge Project

1. From your repository folder, run `New-MFProject` with `-Scaffold GitHub`. This builds the project files, and adds the GitHub Actions workflows and a PR template to the `.github` directory, in one step

   ```powershell
   New-MFProject -ModuleName 'psGetHelloWorld' -description 'Another Hello World module' -Scaffold GitHub
   ```

2. Check you have created a `source` directory and a module config file `moduleForgeConfig.xml`. The source directory should have a number of subfolders. Beside them are `BuildDependencies.psd1`, the versions your workflows install, and `BuildRepositories.psd1`, where they may install from
3. Check the `.github` directory was created. The workflows run Pester, lint your code, and build and release your module. Optional workflows, such as Build Test, are turned on later by name, with `Add-MFProjectWorkflow`
4. Get the new files onto `main` before going on, as the rest of this tutorial builds on them. The quickest way is to commit them straight to `main` and push. A branch and a pull request works too. Everything after this goes through a pull request

   ```powershell
   git add .
   git commit -m "chore: initialise the ModuleForge project, with its workflows"
   git push
   ```

> **Using a pull request for this step?** Its Pester and lint checks fail, as they read their settings from `main`, which doesn't have them yet. That's expected, this once: merge it anyway. See [the FAQ](../../faq.md#the-pull-request-that-adds-moduleforge-fails-its-checks).

> Your first release will be `1.0.0-prev001`. To start at another major version, such as `0.0.0-prev001`, add `-StartVersion 0` to `New-MFProject`.

> Adding ModuleForge to an existing project, or already ran `New-MFProject` without `-Scaffold`? Run `Add-MFGithubScaffold` to add the workflows on their own.

> **Optional: Project Rules and CONVENTIONS.md.** Add `-ProjectRules` to `New-MFProject` in step 1, or run `Add-MFProjectRules` later, to add ModuleForge's ready-made rule sets and enable the Project Rules workflow. On every pull request it then checks your code for likely bugs, errors that go unseen, secrets, cross-platform problems, tests that can't fail and more, as an advisory comment beside the lint results. `Add-MFProjectRules -RuleSet` adds only the ones you name. See [Project Rules](../../Concepts/ProjectRules.md), and [Project Rule Sets](../../Concepts/ProjectRuleSets.md) for when each is worth adding. `-AddConventions` adds `CONVENTIONS.md`, the project's rules for contributors and AI assistants. See [Working with AI](../../working-with-ai.md).

## Part 3 - Create a Function and a Test

### Creating our get-helloWorld function

1. Create a branch called `feature/hello-world-function`. You can deviate from this naming convention if you like. The objective is to be consistent.
2. Create a new file in the `public` sub-directory of the `source` directory, where exported functions go
   - Call the file `Get-HelloWorld.ps1`
3. Code up your PowerShell function code.
   - An example is provided below
   - Make sure you include some form of Inline Help and follow good coding practices

> Hint: In VSCode you can create a branch by clicking on the current branch name in the bottom left corner, then in the dialog box, selecting `+Create New Branch`. VSCode will automatically switch you to the new branch

> Shortcut: `New-MFFunction -Name Get-HelloWorld` makes the function file and its test from templates, ready to fill in. This tutorial writes them by hand, so you can see what's in each.

```powershell
function Get-HelloWorld
{

    <#
        .SYNOPSIS
            Return Hello World
            
        .DESCRIPTION
            Return Hello World. Allows you to overwrite the default name of world with 
            
        .EXAMPLE
            Get-HelloWorld
            
            #### OUTPUT
            Returns "Hello World!"

        .EXAMPLE
            Get-HelloWorld -name 'James'
            
            #### OUTPUT
            Returns "Hello James!"
    #>

    [CmdletBinding()]
    PARAM(
        #Name param, specify to override the default of World
        [Parameter()]
        [string]$name = 'World'
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
        
    }
    
    process{
        "Hello $name!"
    }
    
}

```

### Creating our Pester Test

1. Create a new file in the `public` sub-directory of the `source` directory, beside the function
   - Call the file `Get-HelloWorld.Tests.ps1`
   - Pester finds test files by the `.Tests.ps1` ending. Keep the capital `T`: on Linux and macOS, where the pipelines run, file names are case-sensitive
2. Code up your Pester Test. You can use the example below
   - Load your function's file in a `BeforeAll` block, so the test can call it
   - This can be achieved dynamically with this little piece of code: `. $PSCommandPath.Replace('.Tests.ps1','.ps1')`

```powershell
BeforeAll{
    #Load The Function File
    . $PSCommandPath.Replace('.Tests.ps1','.ps1')
}

Describe "Get-HelloWorld Default Parameters" {
    BeforeAll {
        $hello = Get-HelloWorld
    }

    It 'Should not be null or empty' {
        $hello |Should -Not -BeNullOrEmpty
    }

    It 'Should contain "Hello World!"' {
        $hello |Should  -Be 'Hello World!'
    }
}

Describe "Get-HelloWorld Custom Name" {
    BeforeAll {
        $hello = Get-HelloWorld -name 'James'
    }

    It 'Should not be null or empty' {
        $hello |Should -Not -BeNullOrEmpty
    }

    It 'Should contain "Hello James!"' {
        $hello |Should  -Be 'Hello James!'
    }
}

```

### Run our Pester Test Locally

1. It is a good idea to test locally before we submit our code back to the repository
    - We can do that by invoking Pester from our working directory, as per below
    - If everything is working as intended, you should have passed the 4 tests (represented in our Pester test as 'It' blocks)

```powershell
Invoke-Pester '.\source\public\Get-HelloWorld.Tests.ps1'
```

![Pester test results showing 4 passed tests](./img/invokePester.png)

> Optional: `Invoke-MFPreFlight` runs everything the pull request and release workflows will, locally: the tests, lint, a build, the build tests, and a preview of the release notes. It's worth running before every pull request. See [Checking Your Work with Preflight](../preflight.md).

## Part 4 - Pull Request and Build and Release

### Commit Changes

1. Commit the function and its test together, with the `feat` commit prefix, the function's name as the scope, and what it does
   - Something like `feat(Get-HelloWorld): greets the world, or someone by name`
   - The subject is what your release notes will say, so describe the result. See [Commit Prefixes](../../commit-prefixes.md)
2. Publish your branch back to GitHub

>Hint: From the terminal, `git add source`, then `git commit -m "<your message>"`, then `git push -u origin feature/hello-world-function`. If you are not sure how to commit in VSCode, switch to the `Source Control` item in the left-most menu. You will need to _stage_ each file by clicking the small plus sign next to the filename. Enter the _commit_ message into the text box labelled _changes_, when ready, hit _commit_. Once all your files are committed, you can publish your branch with the `Publish Branch` button that replaces the `Commit` button

### Create Pull Request

1. In your browser, navigate to your new repository. You should see a notification banner at the top of GitHub advising that a new branch can be used to create a PR.
   - ![GitHub banner prompting to create a pull request from the new branch](./img/prbanner.png)
2. Click the option to create a Pull Request
3. Fill in the Pull Request template
   - Add notes for reviewers: anything your commits don't say
   - Tick every type of change the pull request includes. Here that's **Feature**
   - That's the whole template. Since ModuleForge 1.5.2 it has no checklist or Release section, as the comments in the next step say more than a tick can
   - ![Pull request template with notes for reviewers and the types of change](./img/prForm.png)
4. Once you have completed the PR template, create the Pull Request
5. On submission of a Pull Request to the Main branch, the Pester and ScriptAnalyzer workflows will automatically be invoked. The results will be added as comments to the PR: the test results and code coverage, any lint findings, and a **Commit Summary**, which says which Release choice your commits call for and previews their release notes
   - ![Automated Pester and PSScriptAnalyzer results posted as pull request comments](./img/prComments.png)
   - There's one more comment, *🚀 Release when merged*, from the Release Handover. Leave it alone for now, and merging releases nothing. [Releasing from a Pull Request](../release-handover.md) shows what it's for
6. If everything is tracking well, our tests passed, there are no merge conflicts, and we should be ok to proceed to `Merge Pull Request`
   - A new project starts with a coverage target of 75%, which fails the check when it's missed. Our two tests cover the whole function, so it passes. [Deciding What a Pull Request Must Pass](../pull-request-checks.md) shows how to change the target, test on Windows and macOS too, or make lint findings fail the check

> If you want to explore your Pester results in more detail before a merge, you can click on `Actions`, find the **Execute Pester Testing** workflow, open the `pesterTest (Linux)` job of our latest run, and expand its steps to view things such as code coverage, or get more details on failures etc.

### Protect the main branch

Now that Pester has run once, GitHub knows its check, so you can require it. Build and Release only releases a commit that Pester passed on, or for a merge, the pull request's last commit. A change pushed straight to `main` has no Pester run, so Build and Release stops at that check. Protecting `main` makes every change take the pull request route instead.

1. In the repository, open **Settings**, then **Rules**, then **Rulesets**, and choose **New ruleset**, then **New branch ruleset**
2. Name it, such as `main`, and set **Enforcement status** to **Active**
3. Under **Targets**, add the default branch
4. Tick these rules:
   - **Restrict deletions**
   - **Require a pull request before merging**. Under its **Allowed merge methods**, keep only **Merge**, as a squash loses each commit's prefix and scope from the release notes
   - **Require status checks to pass**, adding the `pesterTest (Linux)` check. If you later [test on Windows or macOS too](../pull-request-checks.md#tests), add `pesterTest (Windows)` and `pesterTest (macOS)`. A required check holds the merge until its runner has run, and hosted macOS runners can be slow to start
   - **Block force pushes**
5. Create the ruleset

Build and Release pushes only a version tag, never a commit to `main`, so the ruleset doesn't get in its way. Working alone, you can still add yourself to the ruleset's **Bypass list**, for the rare fix that can't wait for a pull request.

That's the minimum. [Locking Down Your GitHub Repository](./github-securing-your-repository.md) goes further: required approvals, a `CODEOWNERS` file for the workflows, who can release, and the Actions settings worth changing.

### Build and Release

1. With our Pull Request merged, navigate to `Actions` menu
2. Find and select the `Build and Release` workflow
3. This workflow has a `workflow_dispatch` event that we can use to version, build and release our code as a PowerShell module
4. Select the `Run Workflow` option, a menu will appear. Fill out the fields appropriately and then choose `run workflow`
   - Branch should be main
   - Leave **Release** at **Next Prerelease**. With no versions yet, this builds `1.0.0-prev001`
   - Leave the **Advanced** options at their defaults
   - ![GitHub Actions Run Workflow form for Build and Release](./img/workflowMenu.png)
5. Wait for our workflow to finish. It runs three jobs in turn: **Build** makes the package, **Test** installs it as a user would and checks it, and **Release** tags and publishes it, only if the test passed. [How a Release Is Built](../../Concepts/HowAReleaseIsBuilt.md) explains why
6. Open the run's summary page. It starts with the release plan, then a build summary: the version, what the module exports, and SHA256 checksums of the built files
   - ![GitHub Actions run summary showing the release plan and build summary](./img/buildSummary.png)
7. Navigate back to the `code` tab after the workflow completes. You should now see:
   - A new release, **Prerelease v1.0.0-prev001**, with a version tag. It's a prerelease, so it has no `Latest` badge. That comes with your first **Promote to Stable**
   - Packages set at 1
   - ![GitHub Code tab showing the new release with version tag and Latest badge](./img/codeTab.png)
8. Click on the release to see more details
   - The release should have created a changelog based on our commit messages
   - The notes end with **SHA256 Checksums** of the module's files, which anyone can use to check a copy they've installed. See [Verifying a Release](../../Concepts/VerifyingARelease.md)
   - There should also be some artifacts, or assets, with the important one being the nupkg file. This file contains our module. 
   - ![GitHub release details with generated changelog and nupkg asset](./img/release.png)

> Don't forget to checkout the Main branch on your local working directory before adding any more code.

>If you want to manually download and install your new module, you can download the nupkg from the releases page, rename the extension to `.zip` and uncompress to find your module.

## Part 5 - Install locally with PSResourceGet

Your module is now in your GitHub Packages feed. To install it, you need a **classic** personal access token with only the `read:packages` scope, and to register the feed once on your machine:

```powershell
# Swap in your GitHub username or organization
Register-PSResourceRepository -Name 'myGithubPackages' -Uri 'https://nuget.pkg.github.com/<githubaccount>/index.json' -Trusted

# Your GitHub username, with the token as the password
$githubCredential = Get-Credential

# Your first build is a prerelease, so -Prerelease is needed to see it
Install-PSResource -Name psGetHelloWorld -Prerelease -Repository myGithubPackages -Credential $githubCredential
```

[Using Private Package Feeds](../private-package-feeds.md) covers the rest: storing the credential in a secret vault so you don't pass it each time, and the quirks worth knowing, such as no wildcard searches and lowercase install folders on Linux and macOS.

## Wrapping up

In this tutorial, we created a new repository, added our ModuleForge scaffolding, created a new PowerShell function + test, performed a review and unit test, and released it as a prerelease into our private GitHub Packages feed for consumption. We effectively made a CI/CD PowerShell Pipeline using GitHub Actions + ModuleForge, and published a single-function module.

Ready to go further?

| Goal | Where to go |
| --- | --- |
| The full source folder structure: enums, validation classes, classes, private functions and resource files | [Advanced ModuleForge Tutorial](./github-tutorial-02-full-ModuleForge-Featureset.md) |
| Which Build and Release option to pick, and when | [Making the Most of Releases](../releases.md) |
| Check everything locally before a pull request | [Checking Your Work with Preflight](../preflight.md) |
| Choose what a pull request must pass | [Deciding What a Pull Request Must Pass](../pull-request-checks.md) |
| Release by labelling a pull request, rather than from the Actions tab | [Releasing from a Pull Request](../release-handover.md) |

