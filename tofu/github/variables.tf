variable "org" {
  description = "GitHub organisation that owns the repositories."
  type        = string
  default     = "Test-Government"
}

variable "enforcement" {
  description = "Ruleset enforcement: active or disabled. (evaluate is Enterprise-only: accepted by the API, then inert.)"
  type        = string
  default     = "active"
  validation {
    condition     = contains(["active", "disabled"], var.enforcement)
    error_message = "enforcement must be active or disabled."
  }
}

variable "admin_bypass_mode" {
  description = "How organisation owners bypass the default-branch ruleset: pull_request (owners also go through a PR, and may merge it without the required review and checks) or always (direct pushes to the default branch work). pull_request is what keeps a seat's git token, which pushes as its owner, off the default branch."
  type        = string
  default     = "pull_request"
  validation {
    condition     = contains(["always", "pull_request"], var.admin_bypass_mode)
    error_message = "admin_bypass_mode must be always or pull_request."
  }
}

variable "repos" {
  description = "Repositories under the rulesets. required_checks: only job names that report on pull_request; a check that never reports leaves every PR unmergeable."
  type = map(object({
    required_checks           = optional(list(string), [])
    checks_up_to_date         = optional(bool, true)  # the required checks must have run on a branch that has the default branch in it
    required_approvals        = optional(number, 0)   # a maintainer merges their own PR; raise it when a second reviewer exists
    require_code_owner_review = optional(bool, false) # with it on, an owner's own PR needs another owner
    protect_tags              = optional(bool, true)  # false: no tag ruleset at all
    admin_bypass_mode         = optional(string)      # "always": owners push to this default branch directly; unset: var.admin_bypass_mode
    workflow_creates_tags     = optional(bool, false) # release on merge: anyone with write may CREATE a tag; moving and deleting stay with owners
    renovate_automerge        = optional(bool, false) # Renovate's pull requests merge by themselves on green: renovate_automerge.tf says what that creates
  }))
  # Starting small: a repository not listed here has no ruleset and is untouched. Removing an
  # entry deletes that repository's rulesets. required_checks: fill one in only once its job
  # has reported on a pull request, under the name the run shows.
  # Not yet under rules: TSL-test-server, mock-ocsp, DD4J-test-application,
  # nordic-testing-days-2024-talk.
  default = {
    # this repository. The check is ci-self.yml's job: caller job / called job.
    ".github" = { required_checks = ["ci / ci"] }
    # Smart-ID v2 only: no new work, fixed if it breaks for someone (default branch master).
    # Its workflow releases on every merge to master and creates the version tag itself, with the
    # workflow's token: creating a tag is open there, moving and deleting one are not.
    SID-mock = { workflow_creates_tags = true }
    # Created by repos.tf; where a ruleset change is tried first. Every merge to its main is
    # published as a version (image and chart; no tag is made, so tags stay an owner's). The
    # merge is the release, so it takes an approval, which an author cannot give themselves: an
    # App or an agent's token cannot land its own pull request. An owner merges their own through
    # the owner's bypass (admin_bypass_mode). Renovate's pull requests get their approval from
    # the reviewer App and merge on green (renovate_automerge.tf); the two checks are the jobs
    # of its ci.yml and e2e.yml (caller job / called job), and both have reported.
    mobile-id-mock = {
      required_approvals = 1
      required_checks    = ["ci / ci", "e2e / ci"]
      renovate_automerge = true
      # A pull request that is green merges, also when main has moved since its checks ran.
      # With "up to date" required, every merge would put the other open updates behind, each
      # waiting for Renovate's next run to rebuild it: one merge a night. What it would have
      # proved, that the updates work together, is proved on main instead: publish.yml runs
      # ci and e2e again there, and publishes nothing when they fail.
      checks_up_to_date = false
    }
    # The test PKI. Its ci.yml has two jobs that report on a pull request: `test` (the image,
    # built and run) and the shared gate (caller job / called job). Tags are an owner's: a v* tag
    # publishes a version.
    ee-eid-test-pki = { required_checks = ["test", "gate / ci"] }
    # Smart-ID v3. One job of its ci.yml reports on a pull request: the shared gate (caller job /
    # called job), which builds and tests the mock as well. Its `publish` and `chart` jobs are
    # skipped on a pull request and are not required. Tags are an owner's: a v* tag publishes a
    # version. A merge to main publishes a `sha-<commit>` build as well, as ee-eid-test-pki's
    # does, and takes no approval, as there.
    smart-id-mock = { required_checks = ["gate / ci"] }
    # The lab (repos.tf). It publishes nothing and its owners push to main directly, which is
    # the owners' bypass here and nobody else's: any other identity, an App or an agent's token
    # that came to cover this repository included, needs a pull request and an approval it
    # cannot give itself. Tags are an owner's.
    test-government-lab = { admin_bypass_mode = "always", required_approvals = 1 }
  }
}

variable "renovate_app_id" {
  description = "App id of test-government-renovate. Empty until the App exists; scripts/github-tf.sh sets it from the owner's machine."
  type        = string
  default     = ""
}

variable "renovate_app_private_key" {
  description = "Private key (PEM) of test-government-renovate. Set by scripts/github-tf.sh, never written in a file of this repository."
  type        = string
  default     = ""
  sensitive   = true
}


variable "reviewer_app_id" {
  description = "App id of test-government-reviewer. Empty until the App exists; scripts/github-tf.sh sets it from the owner's machine."
  type        = string
  default     = ""
}

variable "reviewer_app_private_key" {
  description = "Private key (PEM) of test-government-reviewer. Set by scripts/github-tf.sh, never written in a file of this repository."
  type        = string
  default     = ""
  sensitive   = true
}
