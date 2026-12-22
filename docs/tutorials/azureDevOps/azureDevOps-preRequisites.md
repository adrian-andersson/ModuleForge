---
layout: default
title: Prerequisites for Azure DevOps with ModuleForge
parent: Azure DevOps
grand_parent: Tutorials
nav_order: 1
---
# Prerequisites for Azure DevOps with ModuleForge

The following steps need to be completed once per Azure DevOps project. You do _NOT_ need to repeat this for each subsequent repository within an Azure DevOps project space.

## Part 1 - Create a package feed

In order for us to _publish_ and host our private modules, we need to setup a package feed.

If you have an existing feed, you can skip this process

1. Within your Azure DevOps project, click on `Artifacts`
2. Select `Create new Feed`
    - Create a name for your feed. ModuleForge will by default expect it to be `psPackages`
        - If you use another name, change the `feed_name` default in `.azuredevops/pipelines/buildAndRelease.yml` after scaffolding, or type the name each time you run it
    - Set the visibility to `Members of {projectName}`
    - You can disable _Upstream sources_
    - Set the scope to the project level. An organization-scoped feed works too: the pipelines find which kind it is. If you use one, make sure you complete Part 2 for it, as organization feeds often don't include your project's build service by default

![Azure DevOps Artifacts new feed creation form](./img/pre_newFeed.png)

## Part 2 - Grant Build Service Feed Permissions

This lets the Build and Release pipeline publish your module to the feed

1. Click on Artifacts again
2. With your `psPackages` (or alternative name) feed selected, click on the small cog (⚙️) icon in the top right, that when hovered over states `Feed Settings`
3. Select the `Permissions` tab
4. Find and select the User/Group item that is labelled as Build Service, something like: `{ProjectName} Build Service ({OrganizationName})`
5. Select _Edit_ and add the `Feed Publisher (Contributor)` permissions
6. Save the changes

![Azure DevOps Artifacts feed permissions showing Build Service contributor role](./img/pre_feedPerms2.png)

## Part 3 - Grant Build Service PR Permissions

This lets the pipelines post their results as comments on pull requests, and tag each release

1. Select the `⚙️ Project Settings` option in the bottom left of the project screen
2. Select the `Repos/Repositories` menu item
3. Select the `Security` tab
4. Ensure that the top of the display states `All Repositories`.
    - If you like, you can permission this to individual repositories. Note that if you do so, you will need to follow this process for any new repositories in the future
5. Find the Build Service account, something like: `{ProjectName} Build Service ({OrganizationName})`
6. Ensure the following permissions are set to `Allow`:
   - _Contribute to pull requests_
      - (Allows commenting on PRs for Lint and Pester Results)
   - _Contribute_
     - (Required for Build and Release to tag each version)
   - _Read_ 
     - (Required by all pipelines to pull the repository, read tags etc)
   - _Create Tag_ 
     - (Required for Build and Release to tag each version)

![Azure DevOps repository security settings for Build Service account](./img/pre_repoPerms.png)

## Optional - for the Release Handover

Skip this unless you turn on the optional [Release Handover](../release-handover.md#on-azure-devops), which starts Build and Release when a pull request merges. It needs one more grant, on the Build and Release pipeline itself, and that pipeline has to exist first, so come back to this after the tutorial.

1. Go to **Pipelines**, select the **Build and Release** pipeline, and from its menu choose **Manage security**
2. Find the Build Service account, something like: `{ProjectName} Build Service ({OrganizationName})`
3. Set these to `Allow`:
   - _Queue builds_
   - _Edit queue build configuration_

Azure DevOps leaves both unset for the build service, and unset means it can't start the pipeline with parameters, which is what the handover does.

## A note on which Build Service account

These pages name the project's own account, `{ProjectName} Build Service ({OrganizationName})`. That's the one pipelines run as when the project limits job authorization scope to the current project, which is the default for new projects. If yours doesn't, under **Project settings → Pipelines → Settings**, pipelines run as `Project Collection Build Service ({OrganizationName})` instead, and that's the account to grant.

## A note on Test Plans and code coverage

The Pester pipeline publishes code coverage to each run's **Code Coverage** tab. That needs the project's **Test Plans** service, under **Project settings → Overview → Azure DevOps services**. If it's turned off, the publish step warns, with _Could not find dataspace with category TestManagement_, and the run shows as partially succeeded. Your tests, the coverage check and the PR comment are not affected, so you can turn Test Plans on, or ignore the warning.

