# Roadmap

## Aim

One repository set up completely, as the example the others copy. Two or three mocks taken only
as far as publishing their container images and Helm charts needs. Everything else stays as it
is until someone who uses it needs more: the table says what each repository lacks, and the
example shows how to add it.

## Where each repository stands

An empty cell is work not done; "n/a" is work that does not exist for that repository.

| Repository | Rulesets | `devbox run ci` | Calls shared CI | Image published | Helm chart | Dependency updates | Agent file |
|---|---|---|---|---|---|---|---|
| `.github` | yes | yes | yes (`ci-self.yml`) | n/a | n/a | | `AGENTS.md` |
| `mobile-id-mock` | yes | yes | yes | GHCR | yes | Renovate, once the App is installed | `AGENTS.md` |
| `SID-mock` | yes | | own workflows | GHCR, Docker Hub | yes | Dependabot | |
| `smart-id-mock` | | | own workflow | | | | `CLAUDE.md` |
| `ee-eid-test-pki` | yes | yes | yes, beside its own image job | GHCR | yes | | `CLAUDE.md` |
| `TSL-test-server` | | yes | yes, beside its own image job | GHCR | yes | | |
| `DD4J-test-application` | | | | | | | |
| `mock-ocsp` | | | | Docker Hub, old | | | |

- `smart-id-mock`: `main` holds only the licence and the code is on `develop`. A ruleset follows
  the default branch, so settle the trunk before the repository goes into `var.repos`.
- `mock-ocsp` is legacy (`ee-eid-test-pki` has its own OCSP) and its `controllable` branch was
  never merged. Whether it is kept or archived is undecided.
- `nordic-testing-days-2024-talk` is a talk's material, not a tool, and outside this plan. Its
  Apache-2.0 licence names no copyright holder and does not cover the logo and slide images.

## Entries, in order

### 1. The organisation
Rulesets are applied on three repositories. The next joins by an entry in `var.repos`, once it
has a `ci` to require. Until a repository is listed there, nothing on GitHub keeps a branch push
off its default branch: whoever pushes to it has to hold that line themselves.

### 2. Take over what was built outside the organisation
Work on the mocks was done in the projects that use them and now moves here, each piece by pull
request in its own repository: the Mobile-ID mock (the whole project, into `mobile-id-mock`); a
Helm chart for `SID-mock`; a `SID-mock` change (the status poll waits on a timer, certificates
come from the test PKI); a delegated OCSP responder for `ee-eid-test-pki`. Only the mock's own
code crosses: nothing of the project it was written in.

### 3. The example: `mobile-id-mock`
Every column of the table filled, in this order: a `devbox.json` with a `ci` script
(the tools are in `CONTRIBUTING.md`, "Checks"; gitleaks needs an allow-list for the committed
test keys and certificates); the CI caller from `templates/`; an `AGENTS.md`; then image and
chart. It is new, so nothing has to be migrated, and a ruleset change is tried on it first.

### 4. Publishing images and charts
For the mocks that need it. Two release models are in use, and a repository has one of them:
- an owner creates a tag and the tag publishes (`ee-eid-test-pki`, `smart-id-mock`): tags are
  protected;
- a merge to the default branch publishes and the workflow creates the tag (`SID-mock`,
  `mobile-id-mock`):
  creating a tag is open (`workflow_creates_tags = true`), existing tags stay immutable, and the
  merged pull request is the release decision.

No `latest` tag: an image is published under its version, and whoever consumes it pins one.

Before a repository's images or charts are relied on:
- its publish job must run only for a push, and only on the first attempt: a hand-started run
  or a re-run of an old one must not publish;
- its publishing workflow must not be startable by hand on a branch (`workflow_dispatch` without
  an environment or a branch condition);
- the Workflows permission stays withheld from the tokens agent sessions use;
- check whether a new GHCR package is private under a public repository, and correct
  `README.md`, "What stays a click";
- write the two placeholder sections of `CONTRIBUTING.md`: tests, and releases and versions.

### 5. Dependency updates on one repository
Renovate, on `mobile-id-mock` first. It runs in this repository (`renovate.yml`) as the
organisation's own App `test-government-renovate`, not as a hosted App: the App has the Workflows
permission, which agents here do not get, so that a bump of a pinned action can be proposed; its
key is a secret of this repository alone. A repository joins by a `renovate.json` and the App's
installation on it. Nothing merges by itself: automerge is each repository's own later decision.
actionlint does not check a bumped SHA-pinned action; `ci-self.yml` runs the bumped job.

### 6. Agent instructions in every repository
A clone of a mock does not contain this repository, so each needs its own short `AGENTS.md`
from a template in `templates/`. Where a `CLAUDE.md` exists, it has to import the `AGENTS.md`.

## Parked

- The agents App for unsupervised workers: declared in `github-apps.json`, not created
  (`BOOTSTRAP.md` step 7).
- Repository settings under tofu: `devbox run github-tofu import-repos` (`BOOTSTRAP.md` step 8).
- A written code style: it needs the existing code mined first. `CONTRIBUTING.md` lists linters.
