---
layout: default
title: Getting Started with ModuleForge and Azure DevOps
parent: Azure DevOps
grand_parent: Tutorials
nav_order: 2
---
# Getting Started with ModuleForge and Azure DevOps

This tutorial will demonstrate how to create a simple, single-function module using ModuleForge, with 1 Pester test, and deploy via Azure DevOps Pipelines.

## Part 0 - Local Environment Setup

1. Make sure you have completed the [prerequisites](./azureDevOps-preRequisites.md)
2. Setup your local workspace. You will need to have installed
    - PowerShell 7.6+
    - VSCode (or your IDE of choice)
        - If you use an IDE other than VSCode, you will need to correct the instructions in this tutorial accordingly
    - GIT commandline
3. Install PowerShell module dependencies. You will need the following modules from the PSGallery:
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

1. Sign in to your Azure DevOps project
2. Select _Repos_ from the left menu, then use the small down arrow at the top to select `New Repo`
    - ![Azure DevOps new repository creation dialog](./img/tut_newRepo.png)
3. Fill in the Create a Repository menu
   - Your new repository should be called `PSHelloWorld`
   - Leave the option to add a README selected, so the repository starts with a `main` branch
   - You can leave .gitignore set to _none_
4. Clone your repository to your local environment, and change into its folder

```powershell
# The repository's Clone button shows its address
git clone https://dev.azure.com/<OrgName>/<ProjectName>/_git/PSHelloWorld
Set-Location PSHelloWorld
```

## Part 2 - Create a new ModuleForge Project

1. From your repository folder, run `New-MFProject` with `-Scaffold AzureDevOps`. This builds the project files, and adds the Azure Pipelines YAML files and a PR template to the `.azuredevops` directory, in one step

   ```powershell
   New-MFProject -ModuleName 'psGetHelloWorld' -description 'Another Hello World module' -Scaffold AzureDevOps
   ```

2. Check you have created a `source` directory and a module config file `moduleForgeConfig.xml`. The source directory should have a number of subfolders. Beside them are `BuildDependencies.psd1`, the versions your pipelines install, and `BuildRepositories.psd1`, where they may install from
3. Check the `.azuredevops/pipelines` directory was created. It has three pipelines, for Pester testing, linting, and Build and Release. Optional pipelines, such as Build Test, are turned on later by name, with `Add-MFProjectWorkflow`. A fourth file, `releaseHandover.yml`, is for [releasing from a pull request](../release-handover.md#on-azure-devops). It does nothing until you create a pipeline for it, so leave it for now
4. Get the new files onto `main`, as they need to be there before you can create the pipelines in Part 3. The quickest way is to commit them straight to `main` and push. A branch and a pull request works too, and as there are no pipelines yet, nothing checks it. Everything after this goes through a pull request

   ```powershell
   git add .
   git commit -m "chore: initialise the ModuleForge project, with its pipelines"
   git push
   ```

> Your first release will be `1.0.0-prev001`. To start at another major version, such as `0.0.0-prev001`, add `-StartVersion 0` to `New-MFProject`.

> Adding ModuleForge to an existing project, or already ran `New-MFProject` without `-Scaffold`? Run `Add-MFAzureDevOpsScaffold` to add the pipelines on their own.

> **Optional: Project Rules and CONVENTIONS.md.** Add `-ProjectRules` to `New-MFProject`, or run `Add-MFProjectRules` later, to add ModuleForge's ready-made rule sets and enable the Project Rules pipeline (`projectRules.yml`). It checks your code for likely bugs, errors that go unseen, secrets, cross-platform problems, tests that can't fail and more, and posts its findings as an advisory PR comment. `Add-MFProjectRules -RuleSet` adds only the ones you name, and [Project Rule Sets](../../Concepts/ProjectRuleSets.md) says when each is worth adding. `-AddConventions` adds `CONVENTIONS.md`, the project's rules for contributors and AI assistants. See [Working with AI](../../working-with-ai.md). If you enable it, add it alongside the others in Part 3, as an _Optional_ build policy. See [Project Rules](../../Concepts/ProjectRules.md).

## Part 3 - Add our Azure Pipelines and Build Policies

>Note: The Pipeline setup and build policies steps need to be repeated for any new repositories

### Adding Azure Pipelines

1. Open Azure DevOps in your browser and select _Pipelines_
2. Select `New Pipeline` in the top right of the Pipelines window.
3. In the _connect_ tab, select `Azure Repos Git` as the option for _where is your code_
    - ![Pipeline setup - selecting Azure Repos Git as code source](./img/tut_whereIsCode.png)
4. Select the correct repository `PSHelloWorld`
5. In the _Configure your Pipeline_ screen, select `Existing Azure Pipeline YAML file`
    - ![Pipeline configuration - selecting existing Azure Pipeline YAML file](./img/tut_configurePipeline.png)
6. Select the `scriptAnalyzerLintReport.yml` file
    - ![Azure DevOps YAML file selection dialog](./img/tut_selectYaml.png)
7. In the _Review your Pipeline_ screen, use the small arrow next to _RUN_ and select `SAVE`
8. In the next screen, select the small _three dot_ menu in the top-right, and select `Rename/Move`
    - ![Azure DevOps pipeline three-dot menu with Rename/Move option](./img/tut_renMove.png)
9. Change the name and folder of the pipeline
    - The Name of the pipeline should be renamed to `psScriptAnalyzerLintReport` to better identify it later
    - The `Select Folder` should be named after the repository - `PSGetHelloWorld`
    - This organisational step is critical to ensure that your Pipelines are well organised and identifiable later
    - ![Azure DevOps pipeline rename dialog with name and folder fields](./img/tut_renMove2.png)
10. Repeat steps 2 through to 9 for `buildAndRelease.yml` and `pesterTest.yml`
    - ![All three pipelines organised into repository folder](./img/tut_pipelineOrganisation.png)
    - Name the `buildAndRelease` pipeline **Build and Release**. The optional Build Test pipeline finds it by that name, so naming it now saves a step if you enable Build Test later. See [Testing the Published Module](../build-test.md)
    - If you enabled Project Rules, repeat the steps for `projectRules` too

### Adding Branch Build Policies

1. Go to your newly created Repo and select _Branches_ option
2. At the far right, when hovering over the _main_ branch item, there will be a `More Options` menu. Open it, and select `💡Branch policies`
3. Under Build Validation, add a new item
    - Point to the `psScriptAnalyzer` pipeline we made in the previous section
    - Trigger should be `Automatic`
    - Policy should be `Optional`
    - Expiry can be left at default
    - Change the displayname to `Script Analyzer Report` for easier visualisation
4. Under Build Validation, add a second new item
    - Point to the `Pester Testing` pipeline we made in the previous section
    - Trigger should be `Automatic`
    - Policy should be `Required`
    - Expiry can be left at default
    - Change the displayname to `Pester` for easier visualisation
5. You should now have 2 Build Validation steps, 1 _Optional_ Script Analyzer step, and 1 _Required_ Pester step

- ![Azure DevOps branch build policies showing Required Pester and Optional Script Analyzer](./img/tut_buildPols.png)

## Part 4 - Create a Function and a Test

> If we did all the previous steps correctly, we should not need to do any more settings configurations for this repository.

### Creating our get-helloWorld function

1. Return to VSCode (or other IDE)
2. Create a branch called `feature/hello-world-function`. 
    - You can deviate from this naming convention if you like. The objective is to be consistent.
3. Create a new file in the `public` sub-directory of the `source` directory, where exported functions go
   - Call the file `Get-HelloWorld.ps1`
4. Code up your PowerShell function code.
   - An example is provided below
   - Make sure you include some form of Inline Help and follow good coding practices

> Hint: In VSCode you can create a branch by clicking on the current branch name in the bottom left corner, then in the dialog box, selecting `+Create New Branch`. VSCode will automatically switch you to the new branch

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
        [string]$Name = 'World'
    )
    begin{
        #Return the script name when running verbose, makes it tidier
        write-verbose "===========Executing $($MyInvocation.InvocationName)==========="
        #Return the sent variables when running debug
        Write-Debug "BoundParams: $($MyInvocation.BoundParameters|Out-String)"
        
    }
    
    process{
        "Hello $Name!"
    }
    
}

```

### Creating our Pester Test

1. Create a new file in the `public` sub-directory of the `source` directory, beside the function
   - Call the file `Get-HelloWorld.Tests.ps1`
   - It is important that `Tests` is in the correct, capital-case format for `invoke-pester` to work.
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

> Optional: `Invoke-MFPreFlight` runs everything the pull request and release pipelines will, locally: the tests, lint, a build, the build tests, and a preview of the release notes. It's worth running before every pull request. See [Checking Your Work with Preflight](../preflight.md).

## Part 5 - Pull Request and Build and Release

### Commit changes

1. Commit the function and its test together, with the `feat` commit prefix, the function's name as the scope, and what it does
   - Something like `feat(Get-HelloWorld): greets the world, or someone by name`
   - The subject is what your release notes will say, so describe the result. See [Commit Prefixes](../../commit-prefixes.md)
2. Publish your branch back to Azure DevOps

>Hint: From the terminal, `git add source`, then `git commit -m "<your message>"`, then `git push -u origin feature/hello-world-function`. If you are not sure how to commit in VSCode, switch to the `Source Control` item in the left-most menu. You will need to _stage_ each file by clicking the small plus sign next to the filename. Enter the _commit_ message into the text box labelled _changes_, when ready, hit _commit_. Once all your files are committed, you can publish your branch with the `Publish Branch` button that replaces the `Commit` button

> Note: Don't forget to checkout the Main branch on your local working directory before adding any more code.


### Create a Pull request

1. In your browser, navigate to your Azure DevOps project workspace and then repository and select the _files_ Item. You should see a notification banner at the top advising that a new branch can be used to create a PR.
   - ![Azure DevOps banner prompting to create a pull request from the new branch](./img/tut_newPr.png)
2. Click the option to create a Pull Request
3. Fill in the Pull Request template
   - Add notes for reviewers: anything your commits don't say
   - Tick every type of change the pull request includes. Here that's **Feature**
   - That's the whole template. Since ModuleForge 1.5.2 it has no checklist or Release section, as the comments in the next step say more than a tick can
   - ![Pull request template with notes for reviewers and the types of change](./img/tut_newPrForm.png)
4. Once you have completed the PR template, create the Pull Request
5. On submission of a Pull Request to the Main branch, the Pester and ScriptAnalyzer pipelines will automatically be invoked. The results will be added as comments to the PR: the test results and code coverage, any lint findings, and a **Commit Summary**, which says which Release choice your commits call for and previews their release notes
   - ![Automated Pester and PSScriptAnalyzer results posted as pull request comments](./img/tut_prComments.png)
6. If everything is tracking well, our tests passed, there are no merge conflicts, and we should be ok to proceed to `Merge Pull Request`
   - A new project starts with a coverage target of 75%, which fails the check when it's missed. Our two tests cover the whole function, so it passes. [Deciding What a Pull Request Must Pass](../pull-request-checks.md) shows how to change the target, test on Windows and macOS too, or make lint findings fail the check

> If you want to explore your Pester results in more detail before a merge, you can click on `checks` and review the pipeline results in details. You can also check out the Code-Coverage results that get added as part of the Pester Test step.

### Build and Release

1. With our Pull Request merged, navigate to `Pipelines` menu
2. Find and select the `Build and Release` pipeline associated to your repository
3. Select the `Run Pipeline` option, a menu will appear. Fill out the fields appropriately and then choose `run workflow`
   - Branch should be main
   - Leave **Release** at **Next Prerelease**. With no versions yet, this builds `1.0.0-prev001`
   - Leave the **Advanced** options at their defaults
   - The feed name should match what you set in the Prerequisites
        - If you changed the feedname, recommend you also update this form to reflect that change by editing the _buildAndRelease.yml_ file. `Get-MFProjectTemplate` then shows it as changed by you, and `Update-MFProjectTemplate` keeps it as it is rather than overwriting your change. `Update-MFProjectTemplate -WriteNew` writes later versions beside it as a `.new` file, to compare
   - ![Azure DevOps Run Pipeline form for Build and Release](./img/tut_runPipeline.png)
4. Wait for our pipeline to finish. It runs three jobs in turn: **Build** makes the package, **Test** installs it as a user would and checks it, and **Release** tags and publishes it, only if the test passed. [How a Release Is Built](../../Concepts/HowAReleaseIsBuilt.md) explains why
5. Open the run's **Extensions** tab. It shows a build summary: the version, what the module exports, and SHA256 checksums of the built files, which anyone can use to check a copy they've installed. See [Verifying a Release](../../Concepts/VerifyingARelease.md)
   - ![Azure DevOps Extensions tab showing the build summary with version, exports and SHA256 checksums](./img/tut_buildSummary.png)
6. Browse to _Artifacts_ and your Package Feed, where you can see your new module

>If you want to `manually` download and install your new module, you can download the nupkg from the package feed, rename the extension to `.zip` and uncompress to find your module.

## Part 6 - Install locally with PSResourceGet

Your module is now in your Azure Artifacts feed. To install it, you need a personal access token with only **Packaging: Read**, from **User settings → Personal access tokens** in Azure DevOps, and to register the feed once on your machine:

```powershell
# Swap in your organization, project and feed. For an organization-scoped feed, leave out /<PROJECT_NAME>
Register-PSResourceRepository -Name 'myAzureDevopsFeed' -Uri 'https://pkgs.dev.azure.com/<ORGANIZATION_NAME>/<PROJECT_NAME>/_packaging/<FEED_NAME>/nuget/v3/index.json' -Trusted

# Any username, with the token as the password
$azdCredential = Get-Credential

# Your first build is a prerelease, so -Prerelease is needed to see it
Install-PSResource -Name psGetHelloWorld -Prerelease -Repository myAzureDevopsFeed -Credential $azdCredential
```

[Using Private Package Feeds](../private-package-feeds.md) covers the rest: storing the credential in a secret vault so you don't pass it each time, and the quirks worth knowing, such as no wildcard searches. Microsoft's [private PowerShell library tutorial](https://learn.microsoft.com/en-us/azure/devops/artifacts/tutorials/private-powershell-library?view=azure-devops&pivots=psresourceget) has more on Azure Artifacts itself.

## Wrapping up

In this tutorial, we created a new repository, added our ModuleForge scaffolding, created a new PowerShell function + test, performed a review and unit test, and released it as a PreRelease into our private Azure DevOps Packages feed for consumption. We effectively made a CI/CD PowerShell Pipeline using Azure DevOps Pipelines + ModuleForge, and published a single-function module.

Ready to go further?

| Goal | Where to go |
| --- | --- |
| Which Build and Release option to pick, and when | [Making the Most of Releases](../releases.md) |
| Check everything locally before a pull request | [Checking Your Work with Preflight](../preflight.md) |
| Choose what a pull request must pass | [Deciding What a Pull Request Must Pass](../pull-request-checks.md) |
| Test the published module after each release | [Testing the Published Module](../build-test.md) |
| Release from a pull request, rather than from the Pipelines page | [Releasing from a Pull Request](../release-handover.md#on-azure-devops) |
| Lock the project down: who can merge, release and change the pipelines | [Locking Down Your Azure DevOps Project](./azureDevOps-securing-your-repository.md) |
| How Azure DevOps and GitHub differ | [GitHub and Azure DevOps](../../Concepts/GitHubAndAzureDevOps.md) |

