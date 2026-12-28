#!/bin/sh
# github-tf.sh — run tofu against tofu/github with the organisation admin token.
#
#     devbox run github-tofu plan | apply | <any tofu subcommand>
#     devbox run github-tofu adopt      # rebuild local state from the rulesets and declared repositories that already exist
#     devbox run github-tofu import-repos   # once: write repos_imported.tf from the repositories' CURRENT settings
#
# Run by an organisation owner on their own machine, never in an agent session.
#
# GITHUB_TOKEN: a fine-grained PAT, resource owner = the organisation, the repositories in
# var.repos, Repository permissions Administration: read and write (Metadata comes with it) and
# Secrets: read and write (the Actions secrets of the Renovate App and of the reviewer App).
# Not `gh auth token`: it lacks the permission, and widening it with classic scopes covers every
# organisation you belong to.
#
# Settings come from github-tf.local: gitignored, yours, created from github-tf.local.example
# (cp github-tf.local.example github-tf.local && chmod 600 github-tf.local). It is looked for at
# the repository root, then in the directory above the clone, and nowhere else. It holds where the
# token is, never the token: nothing here needs your shell profile. A variable already in the
# environment is replaced by the file's line of the same name.
#
# Where the token comes from, first match wins:
#   1. GITHUB_TOKEN already exported (a one-off; do not put a token in github-tf.local).
#   2. GITHUB_TOKEN_CMD: a command that prints it (another wallet tool).
#   3. A dedicated KeePass wallet holding only this organisation's admin token:
#        GH_ADMIN_KP_DB       default ~/Documents/test-government-admin.kdbx
#        GH_ADMIN_KP_ENTRY    default github-test-government-admin (the token is its Password field)
#        GH_ADMIN_KP_YUBIKEY  <slot>:<serial>, e.g. 2:12345678: the wallet opens with the hardware
#                             key's challenge-response (a touch), no password. `keepassxc-cli`
#                             needs to reach the key's OTP interface: Yubico's udev rule
#                             (69-yubikey.rules) and an unconfined KeePassXC (not the snap).
#        GH_ADMIN_KP_KEY      a keyfile, default ~/Documents/test-government-admin.keyx if present
#      With neither a hardware key nor a keyfile, keepassxc-cli asks for the password.
#        KEEPASSXC_CLI        default keepassxc-cli (the devbox one under `devbox run`); point it
#                             at your system's if that is the one that reaches the hardware key
# The token is in no file of this repository and is never printed.
#
# The Renovate App's id and private key become Actions secrets of this repository
# (tofu/github/actions_secrets.tf). Their store is the admin wallet, entry
# `test-government-renovate-app` (scripts/admin-wallet.sh; `scripts/github-app.sh
# test-government-renovate register` puts them there). This script reads them as files:
#        RENOVATE_CRED_DIR    default ~/.config/test-government/test-government-renovate
#                             (app-id, private-key.pem)
# That directory is a cache. A file that is missing is written from the wallet first, in the
# same open that reads the token and the passphrase; a file that is there is used as it is.
# Delete the directory whenever you like.
# When the files are missing and the wallet cannot supply them:
#   - the state holds the two secrets: REFUSED, because the plan would remove them.
#     RENOVATE_SECRETS_REMOVE=1 lets it through, for the day they are meant to go;
#   - the state holds none: the two variables stay empty and nothing is planned for them.
#
# The reviewer App's id and private key, the same way: Actions secrets of this repository once
# a repository has renovate_automerge (tofu/github/renovate_automerge.tf), wallet entry
# `test-government-reviewer-app`, and
#        REVIEWER_CRED_DIR    default ~/.config/test-government/test-government-reviewer
#        REVIEWER_SECRETS_REMOVE=1   lets a plan through that removes its secrets
#
# State is LOCAL, gitignored and ENCRYPTED by tofu (state encryption, AES-GCM): once the Renovate
# secrets are applied it holds the App's private key, and the clone is where agent sessions
# work. The passphrase is never in the clone. Where it comes from, first match wins:
#   1. TOFU_STATE_PASSPHRASE already exported (a one-off).
#   2. TOFU_STATE_PASSPHRASE_CMD: a command that prints it.
#   3. The admin wallet: GH_ADMIN_KP_STATE_ENTRY, default tofu-state-passphrase (its Password
#      field; read in the same open as the token: one touch for a run).
# TOFU_STATE_ENC_FALLBACK=1, for one run only, lets tofu read a state that is still plaintext and
# write it back encrypted; `devbox run github-tofu apply` with it is the migration.
# Rulesets and repositories are rebuilt from GitHub with `adopt`, so any owner can apply from a
# fresh clone with a passphrase of their own. One applier at a time: there is no lock.
set -eu
ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
DIR="$ROOT/tofu/github"

# The value tofu console answers an expression with, and nothing else: a string or a
# jsonencode() comes as one quoted line, and tofu writes what it has to say about the state lock
# and the state's encryption to the same stream.
console_value() { tofu -chdir="$DIR" console | grep -x '".*"' | tail -n 1; }

# The admin wallet: github-tf.local, kp_get, and the cache of an App's id and key.
WHO=github-tf
# shellcheck source=scripts/admin-wallet.sh
. "$ROOT/scripts/admin-wallet.sh"
wallet_settings || exit 1

# The root applies from THIS checkout, so it has to be the default branch as it is on the remote:
#   - behind it (tofu/github commits on the remote this checkout lacks): a merged change would read
#     as "nothing to change", or be reverted. Refused for plan, apply, destroy and adopt.
#     GITHUB_TF_ALLOW_STALE=1 overrides.
#   - ahead of it (tofu/github commits here that are not on the remote's default branch): an
#     unmerged change would go live unreviewed. Refused for apply and destroy; a plan from a
#     branch is how a change is read before it merges, so plan only warns.
#     GITHUB_TF_ALLOW_UNMERGED=1 overrides.
#   - uncommitted changes under tofu/github: the same, with the same override.
case "${1:-}" in
  plan|apply|destroy|adopt)
    def=$(git -C "$ROOT" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null | sed 's#^origin/##') || def=""
    if git -C "$ROOT" fetch -q origin "${def:-main}" 2>/dev/null; then
      missing=$(git -C "$ROOT" rev-list --count HEAD..FETCH_HEAD -- tofu/github)
      if [ "$missing" -gt 0 ] && [ "${GITHUB_TF_ALLOW_STALE:-}" != 1 ]; then
        echo "github-tf: REFUSED: this checkout lacks $missing commit(s) on origin/${def:-main} touching tofu/github. Pull first." >&2
        exit 1
      fi
      unmerged=$(git -C "$ROOT" rev-list --count FETCH_HEAD..HEAD -- tofu/github)
      dirty=$(git -C "$ROOT" status --porcelain -- tofu/github | wc -l)
      if [ "$unmerged" -gt 0 ] || [ "$dirty" -gt 0 ]; then
        what="$unmerged commit(s) not on origin/${def:-main} and $dirty uncommitted file(s) under tofu/github"
        case "$1" in
          apply|destroy)
            if [ "${GITHUB_TF_ALLOW_UNMERGED:-}" != 1 ]; then
              echo "github-tf: REFUSED: $what. Merge first, then apply from the default branch." >&2
              exit 1
            fi ;;
          *) echo "github-tf: NOTE: $what: this $1 is of an unmerged change." >&2 ;;
        esac
      fi
    else
      echo "github-tf: WARN: could not fetch origin/${def:-main}; currency of tofu/github unchecked." >&2
    fi ;;
esac

if [ -n "${GITHUB_TOKEN:-}" ] && [ -n "${GITHUB_TOKEN_CMD:-}" ]; then
  echo "github-tf: GITHUB_TOKEN and GITHUB_TOKEN_CMD are both set: keep one" >&2; exit 1
fi
if [ -z "${GITHUB_TOKEN:-}" ] && [ -n "${GITHUB_TOKEN_CMD:-}" ]; then
  GITHUB_TOKEN=$(sh -c "$GITHUB_TOKEN_CMD")
fi
# What this run needs from the admin wallet, in ONE open: the token and the state's passphrase,
# unless they came another way, and whichever of the two Apps' files is missing, for the
# subcommands that plan or change resources. Nothing needed, nothing opened.
if [ -n "${TOFU_STATE_PASSPHRASE:-}" ] && [ -n "${TOFU_STATE_PASSPHRASE_CMD:-}" ]; then
  echo "github-tf: TOFU_STATE_PASSPHRASE and TOFU_STATE_PASSPHRASE_CMD are both set: keep one" >&2; exit 1
fi
if [ -z "${TOFU_STATE_PASSPHRASE:-}" ] && [ -n "${TOFU_STATE_PASSPHRASE_CMD:-}" ]; then
  TOFU_STATE_PASSPHRASE=$(sh -c "$TOFU_STATE_PASSPHRASE_CMD")
fi
GH_ADMIN_KP_ENTRY="${GH_ADMIN_KP_ENTRY:-github-test-government-admin}"
GH_ADMIN_KP_STATE_ENTRY="${GH_ADMIN_KP_STATE_ENTRY:-tofu-state-passphrase}"
RENOVATE_CRED_DIR="${RENOVATE_CRED_DIR:-$HOME/.config/test-government/test-government-renovate}"
REVIEWER_CRED_DIR="${REVIEWER_CRED_DIR:-$HOME/.config/test-government/test-government-reviewer}"
# The Apps whose id and key become Actions secrets, by the name their variables and resources
# carry in tofu/github (renovate_app_id, github_actions_secret.renovate_app_id, ...).
APPS="renovate reviewer"
app_slug() { echo "test-government-$1"; }
app_dir() { case "$1" in renovate) echo "$RENOVATE_CRED_DIR" ;; reviewer) echo "$REVIEWER_CRED_DIR" ;; esac; }
app_title() { case "$1" in renovate) echo "the Renovate App" ;; reviewer) echo "the reviewer App" ;; esac; }
app_remove() { case "$1" in renovate) echo "${RENOVATE_SECRETS_REMOVE:-}" ;; reviewer) echo "${REVIEWER_SECRETS_REMOVE:-}" ;; esac; }
picked_all=""
# read_needs SUBCOMMAND: in a function, for a list of requests of its own.
read_needs() {
  _rn_sub=$1; set --
  what=""
  if [ -z "${GITHUB_TOKEN:-}" ]; then set -- "$@" --password "$GH_ADMIN_KP_ENTRY"; what="the admin token"; fi
  if [ -z "${TOFU_STATE_PASSPHRASE:-}" ]; then set -- "$@" --password "$GH_ADMIN_KP_STATE_ENTRY"; what="${what:+$what, }the state's passphrase"; fi
  case "$_rn_sub" in
    plan|apply|destroy|refresh|import)
      for _rn_app in $APPS; do
        if ! wallet_app_cached "$(app_dir "$_rn_app")"; then
          set -- "$@" --cache "$(app_slug "$_rn_app")-app" "$(app_dir "$_rn_app")"; what="${what:+$what, }$(app_title "$_rn_app")'s id and key"
        fi
      done ;;
  esac
  [ -n "$what" ] || return 0
  if picked_all=$(wallet_read "$what" "$@"); then
    printf '%s\n' "$picked_all" | wallet_fetch_unexported
    return 0
  fi
  # Without the wallet a run can still go on when the token and the passphrase came another
  # way: what the missing id and key mean is decided below, from the state.
  [ -n "${GITHUB_TOKEN:-}" ] && [ -n "${TOFU_STATE_PASSPHRASE:-}" ]
}
read_needs "${1:-}" || exit 1
if [ -z "${GITHUB_TOKEN:-}" ]; then GITHUB_TOKEN=$(printf '%s\n' "$picked_all" | picked password "$GH_ADMIN_KP_ENTRY"); fi
if [ -z "${TOFU_STATE_PASSPHRASE:-}" ]; then TOFU_STATE_PASSPHRASE=$(printf '%s\n' "$picked_all" | picked password "$GH_ADMIN_KP_STATE_ENTRY"); fi
unset picked_all
[ -n "${GITHUB_TOKEN:-}" ] || { echo "github-tf: the admin token is empty (wallet entry '${GH_ADMIN_KP_ENTRY:-}' has no password?)" >&2; exit 1; }
export GITHUB_TOKEN

# The state is encrypted by tofu itself, with a passphrase that is not in this clone. Without
# TF_ENCRYPTION tofu refuses an encrypted state, and nothing here writes a plaintext one.
# It goes into a quoted string of tofu's configuration language: letters, digits and _+/=.- only.
case "$TOFU_STATE_PASSPHRASE" in
  *[!A-Za-z0-9_+/=.-]*|'') echo "github-tf: the state passphrase is empty or has a character outside A-Za-z0-9_+/=.- (BOOTSTRAP.md, \"The state passphrase\")" >&2; exit 1 ;;
esac
[ "${#TOFU_STATE_PASSPHRASE}" -ge 16 ] || { echo "github-tf: the state passphrase is shorter than 16 characters" >&2; exit 1; }
enc_migrate=""; enc_fallback=""
if [ "${TOFU_STATE_ENC_FALLBACK:-0}" = 1 ]; then
  enc_migrate='method "unencrypted" "migrate" {}'
  enc_fallback='fallback { method = method.unencrypted.migrate }'
fi
TF_ENCRYPTION=$(cat <<EOT
key_provider "pbkdf2" "wallet" {
  passphrase = "$TOFU_STATE_PASSPHRASE"
}
method "aes_gcm" "primary" {
  keys = key_provider.pbkdf2.wallet
}
$enc_migrate
state {
  method = method.aes_gcm.primary
  $enc_fallback
}
plan {
  method = method.aes_gcm.primary
  $enc_fallback
}
EOT
)
export TF_ENCRYPTION
unset TOFU_STATE_PASSPHRASE

tofu -chdir="$DIR" init -input=false >&2

# The two Apps' ids and keys, only for the subcommands that plan or change resources. The
# wallet was asked for them above; whether their absence matters is read from the state, so
# after init.
case "${1:-}" in
  plan|apply|destroy|refresh|import)
    for a in $APPS; do
      dir=$(app_dir "$a"); title=$(app_title "$a"); flag=$(printf '%s' "$a" | tr '[:lower:]' '[:upper:]')_SECRETS_REMOVE
      if ! wallet_app_cached "$dir"; then
        if tofu -chdir="$DIR" state list 2>/dev/null | grep -q "^github_actions_secret\\.${a}_app_"; then
          if [ "$(app_remove "$a")" = 1 ]; then
            echo "github-tf: WARN: $flag=1: this $1 removes $title's Actions secrets." >&2
          else
            echo "github-tf: REFUSED: the state holds $title's Actions secrets, and neither $dir nor the wallet has the App's id and key: this $1 would remove the secrets. Put them back (scripts/github-app.sh $(app_slug "$a") register, where the files are), or set $flag=1 to remove them on purpose." >&2
            exit 1
          fi
        else
          echo "github-tf: NOTE: no id and key of $title, and no secrets of it in the state: nothing is planned for them (BOOTSTRAP.md)." >&2
        fi
      fi
      if wallet_app_cached "$dir"; then
        id=$(cat "$dir/app-id"); key=$(cat "$dir/private-key.pem")
        case "$a" in
          renovate) TF_VAR_renovate_app_id=$id; TF_VAR_renovate_app_private_key=$key
                    export TF_VAR_renovate_app_id TF_VAR_renovate_app_private_key ;;
          reviewer) TF_VAR_reviewer_app_id=$id; TF_VAR_reviewer_app_private_key=$key
                    export TF_VAR_reviewer_app_id TF_VAR_reviewer_app_private_key ;;
        esac
        unset id key
      fi
    done ;;
esac

# GitHub API call with the admin token. The header goes to curl on stdin, so the token is not on
# a command line for the process list to show. Usage: gh_api [curl options] <url>
gh_api() {
  printf 'Authorization: Bearer %s\n' "$GITHUB_TOKEN" |
    curl -fsS -H @- -H 'Accept: application/vnd.github+json' "$@"
}

if [ "${1:-}" = adopt ]; then
  org=$(echo 'var.org' | console_value | tr -d '"')
  repos=$(echo 'jsonencode(keys(var.repos))' | console_value | jq -r 'fromjson[]')
  tagged=$(echo 'jsonencode([for k, v in var.repos : k if v.protect_tags])' | console_value | jq -r 'fromjson[]')
  in_words() { for w in $2; do [ "$w" = "$1" ] && return 0; done; return 1; }
  for r in $repos; do
    # A repository this root declares (created by repos.tf, or imported) goes back into state too:
    # without it the next plan would try to create a repository that exists.
    raddr=$(printf '%s' "$r" | sed 's/^\./dot_/; s/[^A-Za-z0-9_]/_/g')
    if grep -qs "^resource \"github_repository\" \"$raddr\"" "$DIR"/*.tf \
      && ! tofu -chdir="$DIR" state show "github_repository.$raddr" >/dev/null 2>&1; then
      tofu -chdir="$DIR" import "github_repository.$raddr" "$r"
    fi
    list=$(gh_api "https://api.github.com/repos/$org/$r/rulesets?includes_parents=false") \
      || { echo "github-tf: cannot list rulesets of $org/$r" >&2; exit 1; }
    for pair in default_branch:default-branch tags:tags; do
      addr="github_repository_ruleset.${pair%%:*}[\"$r\"]"
      id=$(printf '%s' "$list" | jq -r --arg n "${pair##*:}" '.[] | select(.name==$n and .source_type=="Repository") | .id')
      [ -n "$id" ] || continue
      # A ruleset GitHub has and this root does not declare for the repository (protect_tags =
      # false): nothing to import it into. Say so and go on; it stays until someone deletes it.
      if [ "${pair%%:*}" = tags ] && ! in_words "$r" "$tagged"; then
        echo "github-tf: WARN: $org/$r has a 'tags' ruleset ($id) that tofu does not declare (protect_tags = false). Not adopted." >&2
        continue
      fi
      tofu -chdir="$DIR" state show "$addr" >/dev/null 2>&1 && continue
      tofu -chdir="$DIR" import "$addr" "$r:$id"
    done
  done
  exit 0
fi

# Once, to bring the repositories that already existed under tofu WITHOUT changing them: an import
# block per repository in var.repos that no .tf file declares yet (repos.tf holds the ones this
# root created), then tofu writes repos_imported.tf from what GitHub reports. Nothing is applied.
# Then edit repos_imported.tf before committing; these are the provider's known rough edges, each one
# measured in teststuffstash/homelab's tofu/github history:
#   - has_downloads: deprecated. Declared, it warns; omitted, it diffs true -> false on every plan.
#     Delete the line and add to each repository:  lifecycle { ignore_changes = [has_downloads] }
#   - vulnerability_alerts, default_branch, private: deprecated or computed. Delete the lines
#     (visibility says what private said).
#   - allow_forking: a public repository is always forkable; GitHub ignores false. Keep true.
#   - archive_on_destroy = true: add it, so a `tofu destroy` or a removed block archives the
#     repository instead of deleting it.
# `tofu validate` names anything else that conflicts. Commit both files, then plan: it must show
# the imports and no change. From then on a setting changes by editing repos_imported.tf.
if [ "${1:-}" = import-repos ]; then
  [ ! -e "$DIR/repos_imported.tf" ] || { echo "github-tf: $DIR/repos_imported.tf exists; the existing repositories are already declared" >&2; exit 1; }
  echo 'jsonencode(keys(var.repos))' | console_value | jq -r 'fromjson[]' | while read -r r; do
    addr=$(printf '%s' "$r" | sed 's/^\./dot_/; s/[^A-Za-z0-9_]/_/g')
    if grep -qs "^resource \"github_repository\" \"$addr\"" "$DIR"/*.tf; then continue; fi   # created here: already declared
    printf 'import {\n  to = github_repository.%s\n  id = "%s"\n}\n\n' "$addr" "$r"
  done > "$DIR/repos_import.tf"
  [ -s "$DIR/repos_import.tf" ] || { rm -f "$DIR/repos_import.tf"; echo "github-tf: every repository in var.repos is already declared; nothing to import" >&2; exit 0; }
  exec tofu -chdir="$DIR" plan -generate-config-out=repos_imported.tf
fi

[ "${1:-}" = apply ] || exec tofu -chdir="$DIR" "$@"
tofu -chdir="$DIR" "$@" || exit $?

# After a successful apply: private vulnerability reporting ON for every public, unarchived
# repository of the organisation. SECURITY.md sends reporters to it, and there is no provider
# resource for it. The PUT is idempotent and is never turned off here.
org=$(echo 'var.org' | console_value | tr -d '"')
# Two steps, not a pipe: in a pipe the status would be jq's, and a failed listing would read as
# "no repositories". One page of 100: say so when it is full, instead of stopping silently.
listing=$(gh_api "https://api.github.com/orgs/$org/repos?type=public&per_page=100") \
  || { echo "github-tf: listing public repositories failed; vulnerability reporting NOT checked" >&2; exit 1; }
repos=$(printf '%s' "$listing" | jq -r '.[] | select(.archived | not) | .full_name') \
  || { echo "github-tf: the repository listing is not the JSON expected" >&2; exit 1; }
if [ "$(printf '%s' "$listing" | jq 'length')" -ge 100 ]; then
  echo "github-tf: WARN: 100 or more public repositories; only the first 100 are handled here" >&2
fi
for r in $repos; do
  if gh_api -o /dev/null -X PUT "https://api.github.com/repos/$r/private-vulnerability-reporting"; then echo "github-tf: vulnerability reporting on: $r" >&2
  else echo "github-tf: WARN: could not enable vulnerability reporting on $r (is it in the admin token's repository list?)" >&2; fi
done
