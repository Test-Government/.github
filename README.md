# .github — Test-Government's organisation defaults, rulesets and agent App

The organisation's governance in one repository: the defaults GitHub shows on every repository,
the branch and tag protection as code, and the declared permissions of the App that agents work
through. First-time setup, or recreating it from nothing: [BOOTSTRAP.md](BOOTSTRAP.md).

## The rules it enforces

- **Agents push branches, people merge.** Supervised agent sessions push branches and open pull
  requests with a maintainer's own repository-scoped tokens, held outside the session; landing a
  pull request is a person's click.
- **Tokens for an agent session: two, never one, and neither inside the session.** The rulesets
  alone do not make "people merge" true: with no required approvals, whoever can merge a pull
  request can merge their own, and an owner's token carries the owner's bypass of the tag rule.
  What makes it true is the tokens and whatever holds them:
  - a git token with Contents read and write, usable only for `git push` of branches: no API,
    no tags;
  - an API token with Pull requests, Issues and Actions read and write, and Contents **read**.
    Without Contents write GitHub itself refuses a merge, a tag and a release;
  - the holder of the tokens refuses what the API token's permissions still allow and a person
    should decide: starting a workflow by hand, an approving review.

  One token with Contents and Pull requests write, handed to an agent, undoes all of it. A
  repository gets agent access only once it is in `var.repos`: without a ruleset, a branch push
  reaches its default branch.
- **Default branch** of every repository: changes arrive by pull request only, no force-push, no
  deletion, optional required checks. Approvals and code-owner review are off by default
  (`required_approvals`, `require_code_owner_review` per repository): with a couple of
  maintainers, a rule that needs a second person stops the work. A repository whose merge
  publishes without a tag (`mobile-id-mock`) requires one approval: nothing but an owner, who
  bypasses the rule through the pull request, lands a change there alone.
- **Tags:** only organisation owners create, move or delete them. A tag is what publishes, so a
  release stays a person's decision. The exception is a repository that releases on merge: its
  workflow creates the tag after a merge to the default branch, so creating a tag is open there
  (`workflow_creates_tags = true`) and the merged pull request is the release decision. Moving
  or deleting an existing tag stays with owners.
- **Organisation owners** bypass the tag rule, and the default-branch rule only through a pull
  request (`admin_bypass_mode`): nobody pushes to a default branch directly. The one exception
  is `test-government-lab`, which publishes nothing: its owners push to `main` directly, and
  everybody else needs a pull request and an approval there.
- **The agents App** (`github-apps.json`, `scripts/github-app.sh`) is declared for unsupervised
  workers and is not in use: nothing mints its tokens today.
- **Workflow files:** the tokens agents work with have no Workflows permission, so changes under
  `.github/workflows/` are pushed by a person. That is rare by design: a repository's daily work, CI included, lives
  under `devbox run`, in files agents can change. Only what is specific to GitHub (triggers,
  publishing, secrets) is in a workflow file.
- **This repository** is owned by a person throughout (`CODEOWNERS`) and the App is not installed
  on it: an author able to edit the gate unreviewed is not gated.

## What is where

| Path | What it is |
|---|---|
| `AGENTS.md` | where a person or an agent starts: how to continue the work, and the rules |
| `NEXT.md`, `docs/follow-ups.md`, `ROADMAP.md` | the state of the work: the next steps, deferred work, the plan across repositories |
| `docs/adr/` | decisions, one file each |
| `scripts/follow-ups-lint.sh`, `.claude/` | what keeps the follow-ups honest: the lint (`devbox run follow-ups-lint`), a hook that holds a new item once against the tracker's bar, and the `/fu-sweep` skill |
| `SECURITY.md`, `CONTRIBUTING.md` | shown on every repository of the organisation that has no file of its own. Displayed only, never copied into clones |
| `profile/README.md` | the organisation's front page |
| `tofu/github/` | the rulesets (`rulesets.tf`), the repositories tofu creates (`repos.tf`), and the settings of the older ones once `repos_imported.tf` exists |
| `github-apps.json` | the App's declared permissions, each with its reason, and the decided non-grants |
| `scripts/github-tf.sh` | runs tofu with the admin token from its wallet (`devbox run github-tofu`) |
| `scripts/github-app.sh` | creates and verifies an App, keeps its id and key in the admin wallet (`register`, `rebuild`), and mints its tokens |
| `scripts/admin-wallet.sh`, `scripts/admin-wallet-read.py` | the admin wallet for those two: the token, the state's passphrase, and an App's id and key, of which the directory on disk is only a cache. A run opens the wallet once and takes what it needs from that one export (`scripts/admin-wallet-test.sh` tests it) |
| `.github/workflows/ci.yml` | the one CI job every repository calls: it runs that repository's `devbox run ci` and nothing else |
| `.github/workflows/ci-self.yml` | this repository's own CI: calls `ci.yml` from the same checkout, so a change to the shared job or a bump of its pinned actions runs before it merges |
| `.github/workflows/renovate.yml` | Renovate, every hour, as the App `test-government-renovate`, over every repository that App is installed on; each has its own `renovate.json` |
| `tofu/github/actions_secrets.tf` | that App's id and key as Actions secrets of this repository |
| `.github/workflows/renovate-approve.yml` | called from a repository whose Renovate pull requests merge by themselves: the App `test-government-reviewer` approves a pull request of Renovate's, from a branch `renovate/*`, once per head commit |
| `tofu/github/renovate_automerge.tf` | what such a repository gets: the ruleset that keeps `renovate/*` Renovate's, and the reviewer App's id and key as its Actions secrets |
| `templates/CODEOWNERS`, `templates/ci-caller.yml` | what each repository starts from |

Not inherited from here, so each repository keeps its own: `LICENSE`, `CODEOWNERS`, and formatter
and editor configuration. There is no style guide; `CONTRIBUTING.md` lists the checks.

## Day to day

Everything runs on an owner's own machine, never in an agent session.

```sh
devbox run ci                       # the gate: validate, shellcheck, actionlint, follow-ups-lint, the wallet tests, gitleaks; no token needed
devbox run validate                 # tofu init, validate and fmt check only
devbox run github-tofu plan         # opens the admin wallet, once
devbox run github-app <slug> check  # scripts/github-app.sh with jq, python3 and keepassxc-cli from devbox.json
devbox run github-tofu apply
```

- **A new repository:** declare it in `tofu/github/repos.tf` and add it to `var.repos` in
  `tofu/github/variables.tf`, then apply: it is created with its rulesets already on. (One created
  by hand is unprotected until it is in `var.repos` and applied.) Only after that add it to the
  tokens agent sessions work with (a click in each token's settings).
- **A required check:** add the job name to the repository's `required_checks`, only once it
  reports on `pull_request`. A check that never reports blocks every merge.
- **A ruleset change:** edit the tofu and apply. A change made in the UI or through the API is
  reverted by the next apply.
- **An App permission:** change `github-apps.json` first, with its reason; then click it in the
  App's settings and approve the update on the installation; then
  `scripts/github-app.sh <slug> verify`, which also fails when the App is installed on all
  repositories.
- **Renovate on another repository:** a `renovate.json` there, then install the App
  `test-government-renovate` on it (Organisation settings → GitHub Apps → Configure →
  Repository access). Actions → renovate → Run workflow with "dry run" ticked shows what it
  would do.
- **Renovate's pull requests merge by themselves on another repository:** its required checks
  have reported and are in `required_checks`; `renovate_automerge = true` in `var.repos` and
  `allow_auto_merge = true` on the repository's resource; the App `test-government-reviewer`
  installed on it; apply. Then, in the repository, the caller that the head of
  `.github/workflows/renovate-approve.yml` shows, and `"automerge": true` in its
  `renovate.json`. In that order: auto-merge without a required check merges a pull request
  the moment it is opened.
- **A token for an agent:** `scripts/github-app.sh test-government-agents token <repo>…` prints a
  one-hour token for those repositories alone.
- **A fresh clone:** state is local, gitignored and encrypted with a passphrase from the admin
  wallet. `devbox run github-tofu adopt` rebuilds rulesets and repositories from GitHub; the
  two Actions secrets are put again by the next apply, with the App's id and key from the same
  wallet (`BOOTSTRAP.md`, "The App's key"). There is no lock: one applier at a time.
- **Rollback:** `devbox run github-tofu apply -var enforcement=disabled` turns the rulesets off.
  There is no dry run: `evaluate` enforcement is Enterprise-only.
- **Your bypass:** `gh api repos/Test-Government/<repo>/rules/branches/<default branch>` returns
  `[]` when you bypass, and a `pull_request` rule object when you are held to it.
- **The admin token** expires within a year. Rotation is in [BOOTSTRAP.md](BOOTSTRAP.md).

## What stays a click

- Which repositories an App is installed on: the API for it wants a user's OAuth token of the
  App itself, which no token here is.
- Possibly a GHCR package's visibility. Not verified: a new package may be private even under a
  public repository, or may follow the repository's visibility. Check at the first release and
  correct this line.
- Creating a GitHub App, and creating the admin token.
- Approving an OAuth app for the organisation. Third-party application access is restricted, so
  a tool that logs in through the browser (an IDE's GitHub integration, the `gh` command line) is
  refused with a 403 until an owner grants it organisation access. SSH keys and personal access
  tokens are not affected: a clone with an SSH remote pushes without any approval.

## Known provider behaviour

- **`OrganizationAdmin` bypass `actor_id`** reads back as 0 or 1 for the identical write, so no
  literal converges. Both rulesets carry `ignore_changes = [bypass_actors[0].actor_id]`. It is by
  index: the admin block stays first.
- **`has_downloads`** on a repository diffs `true -> false` on every plan when omitted and warns
  when declared: ignore it (`lifecycle { ignore_changes = [has_downloads] }`).
- **`allow_forking = false`** on a public repository never applies.
- **Push rulesets** on a public repository are refused with a 422; none is declared.
