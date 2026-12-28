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
| `mobile-id-mock` | yes | yes | yes | GHCR | yes | Renovate | `AGENTS.md` |
| `SID-mock` | yes | yes | yes, beside its own tests | GHCR, Docker Hub | yes | Dependabot | |
| `smart-id-mock` | yes | yes | yes, beside its own image job | GHCR | yes | | `AGENTS.md` |
| `ee-eid-test-pki` | yes | yes | yes, beside its own image job | GHCR | yes | | `CLAUDE.md` |
| `TSL-test-server` | | yes | yes, beside its own image job | GHCR | yes | | |
| `DD4J-test-application` | | | | | | | |
| `mock-ocsp` | | | | Docker Hub, old | | | |

- `mock-ocsp` is legacy (`ee-eid-test-pki` has its own OCSP) and its `controllable` branch was
  never merged. Whether it is kept or archived is undecided.
- `nordic-testing-days-2024-talk` is a talk's material, not a tool, and outside this plan. Its
  Apache-2.0 licence names no copyright holder and does not cover the logo and slide images.

## Entries, in order

### 1. The organisation
Rulesets are applied on six repositories: the five of the table and `test-government-lab`,
which publishes nothing and is outside this plan. The next joins by an entry in `var.repos`, once it has a `ci` to require. Until a
repository is listed there, nothing on GitHub keeps a branch push off its default branch:
whoever pushes to it has to hold that line themselves.

### 2. Take over what was built outside the organisation
Nothing is left outside: the Mobile-ID mock, the chart and the status-poll change of `SID-mock`
and the delegated OCSP responder of `ee-eid-test-pki` are on their default branches.

### 3. The example: `mobile-id-mock`
Open: its checks as required checks in `var.repos`.

### 4. Publishing images and charts
For the mocks that need it. Three release models are in use, and a repository has one of them:
- an owner creates a tag and the tag publishes (`ee-eid-test-pki`, `smart-id-mock`,
  `TSL-test-server`). Tags are protected where the repository is in `var.repos`;
- a merge to the default branch publishes and the workflow creates the tag (`SID-mock`):
  creating a tag is open (`workflow_creates_tags = true`), existing tags stay immutable, and the
  merged pull request is the release decision;
- a merge to the default branch publishes a version and nothing is tagged (`mobile-id-mock`):
  tags stay an owner's, and the merge takes an approval (`required_approvals = 1`).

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
installation on it. actionlint does not check a bumped SHA-pinned action; `ci-self.yml` runs the
bumped job.

Whether its pull requests merge by themselves is each repository's own decision
(`docs/adr/0003-renovate-merges-on-green.md`). Where they do, the repository has
`renovate_automerge` in `tofu/github/variables.tf`, its required checks decide, and the App
`test-government-reviewer` gives the approval its default branch requires (the job `approve`
of `renovate.yml`). `mobile-id-mock` is the first.

### 6. Agent instructions in every repository
A clone of a mock does not contain this repository, so each needs its own short `AGENTS.md`
from a template in `templates/`. Where a `CLAUDE.md` exists, it has to import the `AGENTS.md`.

## Parked

- The agents App for unsupervised workers: declared in `github-apps.json`, not created
  (`BOOTSTRAP.md` step 7).
- Repository settings under tofu: `devbox run github-tofu import-repos` (`BOOTSTRAP.md` step 9).
- A written code style: it needs the existing code mined first. `CONTRIBUTING.md` lists linters.
