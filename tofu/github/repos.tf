# Repositories this root CREATES. A repository that already existed is not declared here: its
# settings come under tofu through `devbox run github-tofu import-repos`, which writes
# repos_imported.tf and skips everything declared in this file.
#
# A new repository: add a block here AND an entry in var.repos (the rulesets), then
# local.created_repos below, so its rulesets wait for it. Creating needs the admin token to cover
# "All repositories".

# Mobile-ID RP API mock. Created with one commit (README and licence) so the default branch exists:
# the code then arrives by pull request, like every later change, and the default-branch ruleset
# never has to be bypassed for a first push.
resource "github_repository" "mobile_id_mock" {
  name        = "mobile-id-mock"
  description = "Mock of the Mobile-ID REST API (MID DEMO replacement) for local and CI testing"
  visibility  = "public"

  auto_init        = true
  license_template = "mit" # as the organisation's other repositories

  has_issues   = true
  has_projects = false
  has_wiki     = false

  allow_merge_commit     = true
  allow_squash_merge     = true
  allow_rebase_merge     = true
  delete_branch_on_merge = true
  # GitHub's auto-merge, which Renovate asks for on its pull requests: the merge happens when the
  # ruleset's approval and required checks are there (renovate_automerge in variables.tf).
  allow_auto_merge = true

  archive_on_destroy = true # a removed block or a destroy archives; it never deletes

  lifecycle {
    ignore_changes = [has_downloads] # deprecated; omitted, it diffs true -> false on every plan
  }
}

# The lab: the mocks, the test PKI and the trust list server deployed together on one cluster,
# with one smoke test. Public so that it can be read without membership of the organisation.
# It publishes nothing. Its owners push to its default branch directly (var.repos:
# admin_bypass_mode "always"); everybody and everything else goes through a pull request.
# Neither App is installed on it: an App's key there could add a workflow file.
# Created empty: the first push brings the history, licence included, and names the default
# branch, so the clone it comes from is made with `git init -b main`.
resource "github_repository" "test_government_lab" {
  name        = "test-government-lab"
  description = "The Test-Government eID test doubles deployed together on Kubernetes, with a smoke test"
  visibility  = "public"

  has_issues   = true
  has_projects = false
  has_wiki     = false

  allow_merge_commit     = true
  allow_squash_merge     = true
  allow_rebase_merge     = true
  delete_branch_on_merge = true

  archive_on_destroy = true # a removed block or a destroy archives; it never deletes

  # Direct pushes to a public repository: GitHub refuses a push that carries a secret it knows.
  security_and_analysis {
    secret_scanning {
      status = "enabled"
    }
    secret_scanning_push_protection {
      status = "enabled"
    }
  }

  lifecycle {
    ignore_changes = [has_downloads] # deprecated; omitted, it diffs true -> false on every plan
  }
}

locals {
  # name => the created resource's name. The rulesets read a repository's name through this map,
  # which is what makes them wait for the repository to exist.
  created_repos = {
    "mobile-id-mock"      = github_repository.mobile_id_mock.name
    "test-government-lab" = github_repository.test_government_lab.name
  }
}
