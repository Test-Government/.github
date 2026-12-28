#!/bin/sh
# Tests of the admin wallet as the store of an App's id and key: scripts/admin-wallet.sh, the
# `register` and `rebuild` of scripts/github-app.sh, and what scripts/github-tf.sh does with a
# missing cache. `devbox run ci` runs it.
#
# Nothing of a real wallet, key or App is touched, and nothing leaves the machine. Everything is
# in a sandbox under $TMPDIR: copies of the scripts, a wallet made here that opens with a
# keyfile, a stand-in for a key (random bytes in PEM armour), a stand-in for tofu that records
# how it was called, and a HOME of its own. keepassxc-cli is the real one from devbox.json,
# behind a shim that counts its calls: with a hardware key each call is one touch, so the
# counts held here are the touches a run costs. The shim can also answer as a hardware key
# that is busy does.
#
# Not covered, because only an owner's machine has them: a wallet that opens with a hardware
# key (-y), KeePassXC in the version of that machine, install-id, verify and token (they call
# GitHub), and a real plan.
set -eu
here=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
real_cli=$(command -v keepassxc-cli) || { echo "admin-wallet-test: keepassxc-cli not found (devbox.json has it: devbox run ci)" >&2; exit 1; }

work=$(mktemp -d "${TMPDIR:-/tmp}/admin-wallet-test.XXXXXX")
trap 'rm -rf "$work"' EXIT INT TERM
repo=$work/repo; state=$work/state; bin=$work/bin
HOME=$work/home; export HOME
mkdir -p "$repo/scripts" "$repo/tofu/github" "$state" "$bin" "$HOME"
cp "$here/scripts/admin-wallet.sh" "$here/scripts/admin-wallet-read.py" "$here/scripts/github-app.sh" "$here/scripts/github-tf.sh" "$repo/scripts/"
cp "$here/github-apps.json" "$repo/"

slug=test-government-renovate
entry=$slug-app
cache=$HOME/.config/test-government/$slug
# The wallet and its keyfile are where the scripts look without being told, in this HOME:
# github-tf.local names neither, as an owner's need not.
mkdir -p "$HOME/Documents"
db=$HOME/Documents/test-government-admin.kdbx; keyfile=$HOME/Documents/test-government-admin.keyx

# The shim: one line per call, then the real CLI.
cat > "$bin/kp-shim" << EOF
#!/bin/sh
echo "\$1" >> "$state/kp.calls"
if [ -s "$state/busy" ]; then
  n=\$(cat "$state/busy"); if [ "\$n" -gt 1 ]; then echo \$((n - 1)) > "$state/busy"; else rm -f "$state/busy"; fi
  echo 'Hardware key USB error: Resource busy' >&2
  exit 1
fi
# An export that names the attachments and does not carry them.
if [ "\$1" = export ] && [ -e "$state/no-binaries" ]; then
  "$real_cli" "\$@" | sed '/<Binaries>/,/<\\/Binaries>/d'
  exit 0
fi
exec "$real_cli" "\$@"
EOF
# tofu: records the call; `state list` answers from a file; a plan notes what it was given.
cat > "$bin/tofu" << EOF
#!/bin/sh
shift # -chdir=...
echo "\$*" >> "$state/tofu.calls"
case "\$1" in
  state) [ ! -f "$state/state-list" ] || cat "$state/state-list" ;;
  plan|apply)
    printf '%s' "\${TF_VAR_renovate_app_id:-}" > "$state/var-id"
    printf '%s' "\${TF_VAR_renovate_app_private_key:-}" > "$state/var-key"
    printf '%s' "\${TF_VAR_reviewer_app_id:-}" > "$state/var-reviewer-id" ;;
esac
EOF
chmod +x "$bin/kp-shim" "$bin/tofu"
PATH=$bin:$PATH; export PATH

fails=0; cases=0
ok()   { cases=$((cases + 1)); printf 'ok    %s\n' "$1"; }
bad()  { cases=$((cases + 1)); fails=$((fails + 1)); printf 'FAIL  %s\n' "$1"; [ -z "${2:-}" ] || printf '      %s\n' "$2"; }
check() { if "$@" >/dev/null 2>&1; then ok "$name"; else bad "$name" "not true: $*"; fi; }
calls()  { if [ -f "$state/kp.calls" ]; then wc -l < "$state/kp.calls" | tr -d ' '; else echo 0; fi; }
reset()  { rm -f "$state/kp.calls" "$state/tofu.calls" "$state/var-id" "$state/var-key" "$state/var-reviewer-id" "$state/out"; }
kpx()    { _c=$1; shift; "$real_cli" "$_c" -q --no-password -k "$keyfile" "$@"; }
sha()    { sha256sum "$1" | cut -d' ' -f1; }
mode()   { stat -c %a "$1"; }
# The armour is put together from parts: written out, the line would look like a key to the
# secret scan of this repository.
new_key() { _k='PRIVATE KEY'; { echo "-----BEGIN RSA $_k-----"; head -c 1200 /dev/urandom | base64; echo "-----END RSA $_k-----"; } > "$1"; chmod 600 "$1"; }
fill_cache() { rm -rf "$cache"; ( umask 077; mkdir -p "$cache" ); echo 6400001 > "$cache/app-id"; new_key "$cache/private-key.pem"; echo "$slug" > "$cache/slug"; }
new_wallet() {
  rm -f "$db" "$keyfile"
  "$real_cli" db-create -q --set-key-file "$keyfile" "$db" >/dev/null
  printf 'stand-in-admin-token\n' | kpx add -p "$db" github-test-government-admin >/dev/null
  printf 'stand-in-passphrase-0123456789\n' | kpx add -p "$db" tofu-state-passphrase >/dev/null
}
app() { ( cd "$repo" && bash scripts/github-app.sh "$slug" "$@" ) > "$state/out" 2>&1; }
tf()  { ( cd "$repo" && sh scripts/github-tf.sh "$@" ) > "$state/out" 2>&1; }
said() { grep -q -- "$1" "$state/out"; }

cat > "$repo/github-tf.local" << EOF
KEEPASSXC_CLI="$bin/kp-shim"
GH_ADMIN_KP_PAUSE=0
EOF

# --- register --------------------------------------------------------------------------------
new_wallet; fill_cache; original=$(sha "$cache/private-key.pem")

reset; name="register: a wallet without the entry gets the entry and the key"
if app register && said "+ wallet entry '$entry' (App id 6400001)" && said "+ wallet key"; then ok "$name"; else bad "$name" "$(cat "$state/out")"; fi
name="register: the entry's user name is the App id"
check [ "$(kpx show -a UserName "$db" "$entry")" = 6400001 ]
name="register: the wallet's attachment is the file, byte for byte"
kpx attachment-export "$db" "$entry" private-key.pem "$work/exported.pem" >/dev/null
check cmp -s "$work/exported.pem" "$cache/private-key.pem"
name="register: a new entry and a new key are 4 opens: read, the entry, the key, read back"
check [ "$(calls)" = 4 ]
name="register: no copy of the key is left beside the cache's files"
check [ "$(find "$cache" -name '.*' -type f | wc -l)" = 0 ]

reset; before=$(sha "$db"); name="register again: nothing changes, and it says so twice"
if app register && [ "$(grep -c ': = wallet' "$state/out")" = 2 ] && [ "$(sha "$db")" = "$before" ]; then ok "$name"; else bad "$name" "$(cat "$state/out")"; fi
name="register again: 1 open"
check [ "$(calls)" = 1 ]

new_wallet
kpx add -u 6400001 "$db" "$entry" >/dev/null
kpx attachment-import "$db" "$entry" private-key.pem "$cache/private-key.pem" >/dev/null
reset; before=$(sha "$db"); name="register: an entry made by hand in that layout is left as it is, 1 open"
if app register && [ "$(grep -c ': = wallet' "$state/out")" = 2 ] && [ "$(sha "$db")" = "$before" ] && [ "$(calls)" = 1 ]; then ok "$name"; else bad "$name" "$(cat "$state/out")"; fi

kpx edit -u someone "$db" "$entry" >/dev/null
reset; name="register: an entry with another user name gets the App id"
if app register && said "is now the App id 6400001" && [ "$(kpx show -a UserName "$db" "$entry")" = 6400001 ]; then ok "$name"; else bad "$name" "$(cat "$state/out")"; fi

rm -rf "$cache"
reset; name="register: without the files there is nothing to register, and the wallet is not opened"
if ! app register && said "nothing to register" && [ "$(calls)" = 0 ]; then ok "$name"; else bad "$name" "$(cat "$state/out")"; fi

# --- rebuild ---------------------------------------------------------------------------------
reset; name="rebuild: a deleted cache comes back from the wallet, the key byte for byte"
if app rebuild && [ "$(sha "$cache/private-key.pem")" = "$original" ] && [ "$(cat "$cache/app-id")" = 6400001 ]; then ok "$name"; else bad "$name" "$(cat "$state/out")"; fi
name="rebuild: files 600 in a directory 700"
check [ "$(mode "$cache")/$(mode "$cache/private-key.pem")/$(mode "$cache/app-id")" = 700/600/600 ]
name="rebuild: an empty cache is 1 open"
check [ "$(calls)" = 1 ]

reset; name="rebuild: a cache that is there is 0 opens"
if app rebuild && [ "$(calls)" = 0 ]; then ok "$name"; else bad "$name" "$(cat "$state/out")"; fi

rm -f "$cache/private-key.pem"
reset; name="rebuild: only the key missing is 1 open, and the id is left alone"
if app rebuild && [ "$(calls)" = 1 ] && [ "$(sha "$cache/private-key.pem")" = "$original" ]; then ok "$name"; else bad "$name" "$(cat "$state/out")"; fi

# --- a key rotated on this machine -----------------------------------------------------------
new_key "$cache/private-key.pem"; rotated=$(sha "$cache/private-key.pem")
reset; name="rotated: rebuild does not overwrite a file that differs from the wallet"
if app rebuild && [ "$(sha "$cache/private-key.pem")" = "$rotated" ] && [ "$(calls)" = 0 ]; then ok "$name"; else bad "$name" "$(cat "$state/out")"; fi
reset; name="rotated: a plan is given the file's key, not the wallet's"
if tf plan && [ "$(sha "$state/var-key")" = "$(printf '%s' "$(cat "$cache/private-key.pem")" | sha256sum | cut -d' ' -f1)" ]; then ok "$name"; else bad "$name" "$(cat "$state/out")"; fi
reset; name="rotated: register replaces the wallet's key by the file's and says REPLACED"
kpx attachment-export "$db" "$entry" private-key.pem "$work/before.pem" >/dev/null
if app register && said "REPLACED" && kpx attachment-export "$db" "$entry" private-key.pem "$work/after.pem" >/dev/null \
   && [ "$(sha "$work/after.pem")" = "$rotated" ] && [ "$(sha "$work/before.pem")" = "$original" ]; then ok "$name"; else bad "$name" "$(cat "$state/out")"; fi

# --- the tofu wrapper: touches, and a cache that is missing ----------------------------------
reset; name="plan, the cache there: 1 open for the token and the passphrase, and the id and key are given"
if tf plan && [ "$(calls)" = 1 ] && [ "$(cat "$state/var-id")" = 6400001 ] && [ -s "$state/var-key" ]; then ok "$name"; else bad "$name" "calls $(calls): $(cat "$state/out")"; fi

rm -rf "$cache"
reset; name="plan, the cache deleted: rebuilt from the wallet in the same 1 open, and the plan has the id and key"
if tf plan && [ "$(calls)" = 1 ] && [ "$(cat "$state/var-id")" = 6400001 ] && [ "$(sha "$cache/private-key.pem")" = "$rotated" ]; then ok "$name"; else bad "$name" "calls $(calls): $(cat "$state/out")"; fi

reset; name="validate and other subcommands do not look for the id and key"
rm -rf "$cache"
if tf validate && [ "$(calls)" = 1 ] && [ ! -e "$cache" ]; then ok "$name"; else bad "$name" "calls $(calls): $(cat "$state/out")"; fi

reset; name="plan, token and passphrase from the environment, the cache of both Apps there: the wallet is not opened"
tf plan >/dev/null 2>&1 || true
other=$HOME/.config/test-government/test-government-reviewer
( umask 077; mkdir -p "$other" ); echo 6400002 > "$other/app-id"; new_key "$other/private-key.pem"
reset
if GITHUB_TOKEN=stand-in TOFU_STATE_PASSPHRASE=stand-in-passphrase-0123456789 tf plan && [ "$(calls)" = 0 ] && [ "$(cat "$state/var-id")" = 6400001 ] && [ "$(cat "$state/var-reviewer-id")" = 6400002 ]; then ok "$name"; else bad "$name" "calls $(calls): $(cat "$state/out")"; fi
rm -rf "$other"
reset; name="the same without the reviewer's cache: one open, to look for it, and the plan runs without it"
if GITHUB_TOKEN=stand-in TOFU_STATE_PASSPHRASE=stand-in-passphrase-0123456789 tf plan && [ "$(calls)" = 1 ] && said "NOTE: no id and key of the reviewer App" && [ ! -s "$state/var-reviewer-id" ]; then ok "$name"; else bad "$name" "calls $(calls): $(cat "$state/out")"; fi

# --- an export without the attachments' content -----------------------------------------------
: > "$state/no-binaries"
rm -rf "$cache"
reset; name="export without content: rebuild fetches the key with a second open, byte for byte"
if app rebuild && [ "$(calls)" = 2 ] && [ "$(sha "$cache/private-key.pem")" = "$rotated" ] && [ "$(mode "$cache/private-key.pem")" = 600 ]; then ok "$name"; else bad "$name" "calls $(calls): $(cat "$state/out")"; fi
reset; before=$(sha "$db"); name="export without content: register again changes nothing, 2 opens"
if app register && [ "$(grep -c ': = wallet' "$state/out")" = 2 ] && [ "$(sha "$db")" = "$before" ] && [ "$(calls)" = 2 ]; then ok "$name"; else bad "$name" "calls $(calls): $(cat "$state/out")"; fi
rm -rf "$cache"
reset; name="export without content: a plan with the cache deleted is 2 opens and has the key"
if tf plan && [ "$(calls)" = 2 ] && [ "$(sha "$cache/private-key.pem")" = "$rotated" ] && [ -s "$state/var-key" ]; then ok "$name"; else bad "$name" "calls $(calls): $(cat "$state/out")"; fi
rm -f "$state/no-binaries"

# --- a hardware key that is busy -------------------------------------------------------------
rm -rf "$cache"; echo 2 > "$state/busy"
reset; name="busy: a key that answers \"Resource busy\" twice is asked a third time, and the rebuild succeeds"
if app rebuild && said "the hardware key was busy" && [ "$(calls)" = 3 ] && [ "$(sha "$cache/private-key.pem")" = "$rotated" ]; then ok "$name"; else bad "$name" "calls $(calls): $(cat "$state/out")"; fi
rm -rf "$cache"; echo 9 > "$state/busy"
reset; name="busy: after four attempts it gives up, says the wallet did not open, and writes nothing"
if ! app rebuild && said "did not open" && [ "$(calls)" = 4 ] && [ ! -e "$cache/private-key.pem" ]; then ok "$name"; else bad "$name" "calls $(calls): $(cat "$state/out")"; fi
rm -f "$state/busy"

# --- the wallet cannot supply them -----------------------------------------------------------
new_wallet; rm -rf "$cache"
reset; name="no entry: rebuild fails, names the entry, and writes no key"
if ! app rebuild && said "no entry '$entry'" && [ ! -e "$cache/private-key.pem" ] && [ ! -e "$cache/app-id" ]; then ok "$name"; else bad "$name" "$(cat "$state/out")"; fi

kpx add -u 6400001 "$db" "$entry" >/dev/null; rm -rf "$cache"
reset; name="an entry without the attachment: rebuild fails and leaves no key and no half-written file"
if ! app rebuild && said "no attachment private-key.pem" && [ ! -e "$cache/private-key.pem" ] && [ "$(find "$cache" -name '.*' -type f | wc -l)" = 0 ]; then ok "$name"; else bad "$name" "$(cat "$state/out")"; fi

new_wallet; rm -rf "$cache"
printf 'github_actions_secret.renovate_app_id[0]\ngithub_actions_secret.renovate_app_private_key[0]\ngithub_repository_ruleset.tags["x"]\n' > "$state/state-list"
for sub in plan apply; do
  reset; name="the state holds the secrets, no cache, no entry: $sub is REFUSED before tofu is asked to $sub"
  if ! tf "$sub" && said "REFUSED: the state holds the Renovate App's Actions secrets" && ! grep -q "^$sub" "$state/tofu.calls"; then ok "$name"; else bad "$name" "$(cat "$state/out")"; fi
done
reset; name="the same with RENOVATE_SECRETS_REMOVE=1: the plan runs, without id and key, and says what it removes"
if RENOVATE_SECRETS_REMOVE=1 tf plan && said "removes the Renovate App's Actions secrets" && grep -q '^plan' "$state/tofu.calls" && [ ! -s "$state/var-id" ]; then ok "$name"; else bad "$name" "$(cat "$state/out")"; fi

printf 'github_repository_ruleset.tags["x"]\n' > "$state/state-list"
reset; name="the state holds no secret of the App, no cache, no entry: the plan runs and notes it"
if tf plan && said "NOTE: no id and key of the Renovate App" && said "NOTE: no id and key of the reviewer App" && grep -q '^plan' "$state/tofu.calls" && [ ! -s "$state/var-id" ]; then ok "$name"; else bad "$name" "$(cat "$state/out")"; fi

rm -f "$db"
reset; name="no wallet at all, token and passphrase from the environment, the state holds the secrets: REFUSED"
printf 'github_actions_secret.renovate_app_id[0]\n' > "$state/state-list"
if ! GITHUB_TOKEN=stand-in TOFU_STATE_PASSPHRASE=stand-in-passphrase-0123456789 tf plan && said "no wallet at" && said "REFUSED"; then ok "$name"; else bad "$name" "$(cat "$state/out")"; fi

# --- the reviewer App, whose secrets lie in other repositories ---------------------------------
new_wallet; slug=test-government-reviewer; entry=$slug-app; cache=$HOME/.config/test-government/$slug
printf 'github_actions_secret.reviewer_app_id["mobile-id-mock"]\ngithub_actions_secret.reviewer_app_private_key["mobile-id-mock"]\n' > "$state/state-list"
reset; name="the state holds the reviewer's secrets, no cache, no entry: plan is REFUSED before tofu is asked to plan"
if ! tf plan && said "REFUSED: the state holds the reviewer App's Actions secrets" && ! grep -q '^plan' "$state/tofu.calls"; then ok "$name"; else bad "$name" "$(cat "$state/out")"; fi
reset; name="the same with REVIEWER_SECRETS_REMOVE=1: the plan runs and says what it removes"
if REVIEWER_SECRETS_REMOVE=1 tf plan && said "removes the reviewer App's Actions secrets" && grep -q '^plan' "$state/tofu.calls" && [ ! -s "$state/var-reviewer-id" ]; then ok "$name"; else bad "$name" "$(cat "$state/out")"; fi
fill_cache
reset; name="the reviewer's id and key in the cache: the plan is given the id, and the wallet is opened for the Renovate App's alone"
if tf plan && [ "$(cat "$state/var-reviewer-id")" = 6400001 ] && said "the Renovate App's id and key" && ! said "the reviewer App's id and key"; then ok "$name"; else bad "$name" "$(cat "$state/out")"; fi
rm -rf "$cache"; rm -f "$state/state-list"

# --- the other App -----------------------------------------------------------------------------
new_wallet; slug=test-government-agents; entry=$slug-app; cache=$HOME/.config/test-government/$slug
fill_cache; kept=$(sha "$cache/private-key.pem")
reset; name="the agents App: register, delete the cache, rebuild, by the same commands"
if app register && rm -rf "$cache" && app rebuild && [ "$(sha "$cache/private-key.pem")" = "$kept" ] && [ "$(kpx show -a UserName "$db" "$entry")" = 6400001 ]; then ok "$name"; else bad "$name" "$(cat "$state/out")"; fi

printf '\nadmin-wallet-test: %d cases, %d failed\n' "$cases" "$fails"
[ "$fails" = 0 ]
