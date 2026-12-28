# Bootstrap — setting this repository up, once

Recreating the organisation's setup from nothing. `plan` and `apply` have run as written here.
Not yet exercised: `adopt`, `import-repos`, the App script's network paths, the Actions secrets,
`renovate.yml`, and the wrapper's state encryption on this root (the same configuration was
run on a scratch root: a plaintext state migrates, and is refused without the fallback).

Everything below runs on your own machine, as an owner of the organisation.

## Order

1. Create the public repository `.github` in the organisation by hand, empty (no README: it
   holds the tofu, so it cannot create itself) and push this directory to its `main`. This first
   push is direct: the rule that forbids it arrives with step 5.
2. `devbox install`, then `devbox run validate`.
3. Create the admin token and its wallet: "The admin token" below.
4. Check `var.repos` in `tofu/github/variables.tf`: every repository listed must exist or be
   declared in `tofu/github/repos.tf`, which creates it (`mobile-id-mock` is: the first apply
   creates it with a README and the MIT licence), and one not listed gets no ruleset. Approvals and code-owner
   review are off by default; a repository that turns `require_code_owner_review` on needs its
   `CODEOWNERS` committed first.
5. `devbox run github-tofu plan`, read it, `devbox run github-tofu apply`. After a successful
   apply the wrapper turns on private vulnerability reporting for every public repository, which
   is the channel `SECURITY.md` names.
6. Check the gate: `gh api repos/Test-Government/<repo>/rules/branches/<default branch>` lists a
   `pull_request` rule for you too (`admin_bypass_mode = "pull_request"`: an owner lands a change
   through a pull request, never by a direct push). `[]` would mean you bypass outright.
7. Not now: the App. It is for unsupervised workers, and none run today; supervised sessions
   use a maintainer's own repository-scoped tokens, held outside the session. When the day
   comes: `scripts/github-app.sh test-government-agents manifest`, then `catch`, one Create
   click, one Install click ("Only select repositories": the mock repositories, **not**
   `.github`), then `install-id`, `verify` and `register`, as for Renovate's App below.
8. Renovate's App, `test-government-renovate`. First the state passphrase ("The state
   passphrase" below) and **Secrets** on the admin token. Then `scripts/github-app.sh
   test-government-renovate manifest`, `catch`, one Create click, one Install click ("Only
   select repositories": the ones that have a `renovate.json`, **not** `.github`), `install-id`,
   `verify` and `register`. `register` copies the App's id and key into the admin wallet
   ("The App's key" below): until it has run, the directory `catch` wrote is the only place
   the key is. Then `devbox run github-tofu plan` shows two Actions secrets of `.github` to
   add (`RENOVATE_APP_ID`, `RENOVATE_APP_PRIVATE_KEY`); apply. In the browser: Actions →
   renovate → Run workflow, "dry run" ticked; read its log.
9. The reviewer App, `test-government-reviewer`, once a repository has `renovate_automerge`
   (`tofu/github/variables.tf`): `devbox run github-app test-government-reviewer manifest`,
   `catch`, one Create click, one Install click ("Only select repositories": the ones with
   `renovate_automerge`, **not** `.github`), `install-id`, `verify` and `register`. Then
   `devbox run github-tofu plan` shows two Actions secrets of `.github` (`REVIEWER_APP_ID`,
   `REVIEWER_APP_PRIVATE_KEY`) and, for each such repository, the ruleset `renovate-branches`
   and whatever else changed with it (`allow_auto_merge`, required checks); apply. Proof: the
   next run of `renovate.yml` ends with a job `approve` whose summary names the pull requests
   it approved as `test-government-reviewer[bot]`, and each merges when its checks are green.
10. Optional: `devbox run github-tofu import-repos` imports every repository in `var.repos` that
   `repos.tf` does not already declare and writes `tofu/github/repos_imported.tf` from its current
   settings, so adopting them changes nothing. Edit the generated file as the notes in
   `scripts/github-tf.sh` say, commit, plan (imports, no change), apply. From then on `.github`
   itself and the others have their settings in tofu.

## The admin token

One token, used by `scripts/github-tf.sh` and nothing else. It is a fine-grained personal access
token, because that kind is bound to one organisation. Not `gh auth token`: it lacks the
permission, and widening it with classic scopes (`admin:org`, `repo`) covers every organisation
you belong to.

1. github.com → your avatar → Settings → Developer settings → Personal access tokens →
   Fine-grained tokens → Generate new token.
2. **Resource owner:** `Test-Government`. If the organisation is not offered, fine-grained tokens
   are not enabled for it: Organisation settings → Personal access tokens → Settings.
3. **Expiration:** GitHub caps it (a year at most, less if the organisation sets a limit). Note
   the date; nothing here reminds you.
4. **Repository access:** All repositories. (Selected repositories also works, but then every new
   repository has to be added to the token as well as to `var.repos`.)
5. **Repository permissions:** **Administration: Read and write**. Metadata: Read is added by
   GitHub. **Secrets: Read and write**, for the two Actions secrets of `.github` that each of the
   Renovate App and the reviewer App has.
   Nothing else, and no organisation permission: the rulesets are repository rulesets.
6. Generate. If the organisation requires approval of fine-grained tokens, the token is pending
   until an owner approves it: Organisation settings → Personal access tokens → Pending requests.

What that permission is used for: creating and changing repository rulesets, reading and changing
repository settings, and switching on private vulnerability reporting; Secrets for the two
Actions secrets in `tofu/github/actions_secrets.tf`. If a plan fails with a 403
on some repository read, the response header `x-accepted-github-permissions` names the permission
the endpoint wants; add that one, as Read, and record it here. (Not seen yet: no plan has run with such a token.)

Store it in a KeePass wallet of its own. The token is read from the prompt, so it is in no shell
history:

```sh
# once, in the KeePassXC window: new database ~/Documents/test-government-admin.kdbx, no password,
# "Add additional protection" → Challenge-Response with the hardware key (the CLI cannot create one)
keepassxc-cli add -y 2:<serial> --no-password -p ~/Documents/test-government-admin.kdbx github-test-government-admin
cp github-tf.local.example github-tf.local && chmod 600 github-tf.local         # then set GH_ADMIN_KP_YUBIKEY=2:<serial> in it
```

`github-tf.local` is gitignored and holds where the token is (wallet path, entry, key slot),
never the token; nothing goes into your shell profile. It may also sit in the directory above the
clone. The wrapper then opens the wallet with a touch; `github-tf.local.example` lists the
keyfile, password and other-wallet alternatives. If the touch never comes under `devbox run`, set
`KEEPASSXC_CLI` there to your system's `keepassxc-cli`.

To rotate: generate a new token the same way, `keepassxc-cli edit … -p` on the same entry, delete
the old token on GitHub.

## The state passphrase

tofu encrypts its state file with it (`scripts/github-tf.sh`): the state holds the Renovate App's
private key once the secrets are applied, and the clone is where agent sessions work. Letters,
digits and `_+/=.-`, at least 16 characters; a second entry of the admin wallet:

```sh
keepassxc-cli add -y 2:<serial> --no-password -g -L 40 ~/Documents/test-government-admin.kdbx tofu-state-passphrase
TOFU_STATE_ENC_FALLBACK=1 devbox run github-tofu apply   # once: reads the plaintext state, writes it encrypted
```

After that run no plaintext state is accepted and none is written. Losing the passphrase loses
nothing that `adopt` and one apply do not bring back.

## What is still open

`NEXT.md` for the next steps, `ROADMAP.md` for the rest.

## Origin and licence

Derived from the GitHub governance of `teststuffstash/homelab` and relicensed here, by its
copyright holder, from AGPL-3.0 to MIT (`LICENSE`), like the organisation's other repositories.

## The App's key

The admin wallet is the one store of an App's id and private key: an entry `<slug>-app`, whose
user name is the App id and whose attachment `private-key.pem` is the key
(`scripts/admin-wallet.sh`). `scripts/github-app.sh <slug> register` puts them there from the
directory `catch` wrote, compares what the wallet gives back with the file, and can be run
again: what is equal is left alone. With a hardware key it is one touch when nothing changes
and four for a new entry with a new key; it says before each why it opens the wallet, waits a
second after each change, and asks a key that answers "Resource busy" again.

That directory, `~/.config/test-government/<slug>/`, is a cache from then on. Delete it when
you like. Whatever needs the files writes the missing ones from the wallet first:
`devbox run github-tofu plan` and `apply`, in the one open of the wallet that also reads the
token and the passphrase, and `install-id`, `verify` and `token` of `scripts/github-app.sh`,
with one open of their own. Where KeePassXC's export names the attachment and does not carry
it, the key takes one more open, and the script says so. To have them back without doing anything else:

```sh
scripts/github-app.sh test-government-renovate rebuild
```

A file that is there is never overwritten. So after a key was rotated on GitHub and saved
here, the new file is the key in use, and `register` is what replaces the wallet's copy; it
says `REPLACED` when it does.

A plan cannot quietly remove an App's Actions secrets: when the state holds them and neither
the cache nor the wallet has the id and key, `devbox run github-tofu plan` stops and says so.
`RENOVATE_SECRETS_REMOVE=1` and `REVIEWER_SECRETS_REMOVE=1` are for the day they are meant to
go. With Renovate's id gone, the rulesets `renovate-branches` would go too: the same refusal
stands before that.
