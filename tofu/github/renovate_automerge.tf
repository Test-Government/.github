# A repository with renovate_automerge (variables.tf): Renovate's pull requests merge by
# themselves once the default branch's ruleset is satisfied, which is the required checks and,
# where an approval is required, the reviewer App's. Three things make that so, and the
# repository's own renovate.json asks for the merge ("automerge": true):
#
#   1. allow_auto_merge on the repository (repos.tf, or repos_imported.tf).
#   2. The reviewer App's id and key as Actions secrets of that repository. Its
#      renovate-approve.yml, the three-line caller of this repository's workflow of the same
#      name, mints a token from them and approves a pull request whose author is Renovate's App
#      and whose branch is renovate/*.
#   3. The ruleset below: nobody but Renovate's App and an organisation owner creates, moves or
#      deletes a branch renovate/*. Without it the approval would be worth nothing: whatever
#      else can push a branch (an agent's token, the agents' App) could add a commit to a pull
#      request of Renovate's and have it approved and merged, which is the one thing the
#      required approval is there to prevent.
#
# The reviewer's key lies in the repository whose pull requests it approves, not here: a called
# workflow gets its secrets from the caller. A repository secret is given to a workflow run on
# any branch, so whoever can push a workflow file there can read it: people with write access
# and Renovate's App, not the tokens agents work with. What the key buys is an approval on the
# repositories the reviewer App is installed on; it pushes nothing (github-apps.json).

locals {
  # Only once Renovate's App exists: its id is the ruleset's bypass. scripts/github-tf.sh
  # refuses a plan that has lost the id while the state holds what was made with it.
  renovate_automerge = var.renovate_app_id == "" ? {} : { for k, v in var.repos : k => v if v.renovate_automerge }
  reviewer_secrets   = var.reviewer_app_id == "" ? {} : { for k, v in var.repos : k => v if v.renovate_automerge }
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
  for_each    = local.reviewer_secrets
  repository  = lookup(local.created_repos, each.key, each.key)
  secret_name = "REVIEWER_APP_ID"
  value       = var.reviewer_app_id
}

resource "github_actions_secret" "reviewer_app_private_key" {
  for_each    = local.reviewer_secrets
  repository  = lookup(local.created_repos, each.key, each.key)
  secret_name = "REVIEWER_APP_PRIVATE_KEY"
  value       = var.reviewer_app_private_key
}
