# A repository with renovate_automerge (variables.tf): Renovate's pull requests merge by
# themselves once the default branch's ruleset is satisfied, which is the required checks and,
# where an approval is required, the reviewer App's. Three things make that so, and the
# repository's own renovate.json asks for the merge ("automerge": true):
#
#   1. allow_auto_merge on the repository (repos.tf, or repos_imported.tf).
#   2. The reviewer App installed on the repository. The job `approve` of this repository's
#      renovate.yml, which runs after Renovate, approves the open pull requests whose author is
#      Renovate's App and whose branch is renovate/*, in every repository that App is
#      installed on, with a token minted from the App's id and key: Actions secrets of this
#      repository (below), beside Renovate's own.
#   3. The ruleset below: nobody but Renovate's App and an organisation owner creates, moves or
#      deletes a branch renovate/*. Without it the approval would be worth nothing: whatever
#      else can push a branch (an agent's token, the agents' App) could add a commit to a pull
#      request of Renovate's and have it approved and merged, which is the one thing the
#      required approval is there to prevent. The job approves nothing in a repository where
#      no rule restricts updates of renovate/*.
#
# The reviewer's key is readable by a workflow run on any branch of this repository, as
# Renovate's is (actions_secrets.tf): by people with write access here, not by the tokens
# agents work with, which do not cover this repository. What the key buys is an approval on
# the repositories the reviewer App is installed on; it pushes nothing (github-apps.json).

locals {
  # Only once Renovate's App exists: its id is the ruleset's bypass. scripts/github-tf.sh
  # refuses a plan that has lost the id while the state holds what was made with it.
  renovate_automerge = var.renovate_app_id == "" ? {} : { for k, v in var.repos : k => v if v.renovate_automerge }
  reviewer_secrets   = var.reviewer_app_id != "" && length([for v in var.repos : 1 if v.renovate_automerge]) > 0 ? 1 : 0
}

resource "github_repository_ruleset" "renovate_branches" {
  for_each = local.renovate_automerge

  name        = "renovate-branches"
  repository  = lookup(local.created_repos, each.key, each.key) # a created repository first
  target      = "branch"
  enforcement = var.enforcement

  conditions {
    ref_name {
      include = ["refs/heads/renovate/**/*"]
      exclude = []
    }
  }

  # actor_id 1 = the organisation-admin role, read back as 0 or 1: the ignore_changes below.
  bypass_actors {
    actor_id    = 1
    actor_type  = "OrganizationAdmin"
    bypass_mode = "always"
  }

  bypass_actors {
    actor_id    = tonumber(var.renovate_app_id)
    actor_type  = "Integration"
    bypass_mode = "always"
  }

  rules {
    creation         = true
    update           = true
    deletion         = true
    non_fast_forward = true
  }

  lifecycle {
    ignore_changes = [bypass_actors[0].actor_id]
  }
}

resource "github_actions_secret" "reviewer_app_id" {
  count       = local.reviewer_secrets
  repository  = ".github"
  secret_name = "REVIEWER_APP_ID"
  value       = var.reviewer_app_id
}

resource "github_actions_secret" "reviewer_app_private_key" {
  count       = local.reviewer_secrets
  repository  = ".github"
  secret_name = "REVIEWER_APP_PRIVATE_KEY"
  value       = var.reviewer_app_private_key
}
