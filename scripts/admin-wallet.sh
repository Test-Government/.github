#!/bin/sh
# admin-wallet.sh — the organisation's admin wallet, for scripts/github-tf.sh and
# scripts/github-app.sh. Sourced, never run: it defines functions and reads no argument.
#
# The wallet is the STORE of what an owner's machine needs for this repository: the admin token,
# the passphrase of the tofu state, and the id and private key of each GitHub App. What a tool
# needs as a file (an App's `app-id` and `private-key.pem`) is exported from the wallet into a
# directory that is only a CACHE: written when a file is missing, never overwritten, and safe to
# delete at any time.
#
# An App is one entry, `<slug>-app`: its user name is the App id, its attachment
# `private-key.pem` is the key. Nothing else of an App is kept: the installation id is resolved
# again with `scripts/github-app.sh <slug> install-id`, and the slug is the App's name.
#
# The caller sets ROOT (the repository's root) and WHO (the name its messages start with), then
# calls wallet_settings once.
#
# Where the wallet is and how it opens comes from github-tf.local (github-tf.local.example):
#   GH_ADMIN_KP_DB       default ~/Documents/test-government-admin.kdbx
#   GH_ADMIN_KP_YUBIKEY  <slot>:<serial>: a hardware key's challenge-response, no password
#   GH_ADMIN_KP_KEY      a keyfile, default ~/Documents/test-government-admin.keyx if present
#   KEEPASSXC_CLI        default keepassxc-cli
# With neither a hardware key nor a keyfile, keepassxc-cli asks for the password.
#
# Every call of kp opens the wallet once: with a hardware key that is one touch. So whatever a
# run reads, it reads from ONE export of the wallet (wallet_read, scripts/admin-wallet-read.py),
# and nothing is opened for a file that is already there. Only a change of the wallet (register)
# opens it again, once per change, with a pause after each: a hardware key that is asked again
# at once answers "Resource busy". A busy key is asked again, up to four times.
#   GH_ADMIN_KP_PAUSE    seconds to wait after a change of the wallet, default 1

# wallet_settings: read github-tf.local, the owner's own settings, from the repository's root or
# the directory above the clone. A variable already in the environment is replaced by the file's
# line of the same name.
wallet_settings() {
  _ws_local=""
  for _ws_f in "$ROOT/github-tf.local" "$ROOT/../github-tf.local"; do
    if [ -f "$_ws_f" ]; then _ws_local=$_ws_f; break; fi
  done
  if [ -n "$_ws_local" ]; then
    if git -C "$ROOT" ls-files --error-unmatch -- "$_ws_local" >/dev/null 2>&1; then
      echo "$WHO: REFUSED: $_ws_local is tracked by git. It is a local file: git rm --cached it." >&2
      return 1
    fi
    # The user's own file, not in the repository: nothing for shellcheck to follow.
    set -a
    # shellcheck source=/dev/null
    . "$_ws_local"
    set +a
  fi
  # The defaults, here and once: every function below names the wallet, some of them inside
  # $(…) or a pipe, where a default set on the way would be lost to the caller.
  GH_ADMIN_KP_DB="${GH_ADMIN_KP_DB:-$HOME/Documents/test-government-admin.kdbx}"
  GH_ADMIN_KP_KEY="${GH_ADMIN_KP_KEY-$HOME/Documents/test-government-admin.keyx}"
  KEEPASSXC_CLI="${KEEPASSXC_CLI:-keepassxc-cli}"
}

# kp_ready FOR: the wallet and the CLI are there, or a message that names what FOR was wanted.
kp_ready() {
  [ -f "$GH_ADMIN_KP_DB" ] || { echo "$WHO: no wallet at $GH_ADMIN_KP_DB for $1 (set GH_ADMIN_KP_DB in github-tf.local, see github-tf.local.example)" >&2; return 1; }
  command -v "$KEEPASSXC_CLI" >/dev/null 2>&1 || { echo "$WHO: $KEEPASSXC_CLI not found (keepassxc is in devbox.json: run through devbox, or set KEEPASSXC_CLI)" >&2; return 1; }
}

# kp SUBCOMMAND [options] ARGUMENTS: one open of the wallet by keepassxc-cli. The database is the
# first of the arguments, as keepassxc-cli wants it. It makes sure of the wallet itself
# (kp_ready): a caller that ran kp_ready inside $(…) has its defaults there, not here.
# What keepassxc-cli writes to stderr is shown as it comes (the request to touch the key is
# there) and kept, to tell a key that was busy from an answer: only the first is tried again.
kp() {
  kp_ready "$1" || return 1
  _kp_err=$(mktemp "${TMPDIR:-/tmp}/admin-wallet-kp.XXXXXX") || return 1
  _kp_n=0
  while :; do
    _kp_n=$((_kp_n + 1))
    { { _kp_rc=0; kp_once "$@" 2>&1 1>&3 3>&- || _kp_rc=$?; echo "$_kp_rc" > "$_kp_err.rc"; } | tee "$_kp_err" >&2; } 3>&1
    _kp_rc=$(cat "$_kp_err.rc" 2>/dev/null) || _kp_rc=1
    if [ "$_kp_rc" != 0 ] && [ "$_kp_n" -lt 4 ] && grep -qi 'resource busy\|could not find interface for hardware key' "$_kp_err"; then
      echo "$WHO: the hardware key was busy: asking again in 2 s (attempt $((_kp_n + 1)) of 4)" >&2
      sleep 2
      continue
    fi
    break
  done
  rm -f "$_kp_err" "$_kp_err.rc"
  return "$_kp_rc"
}
kp_once() {
  _kp_cmd=$1; shift
  _kp_kf=""; if [ -n "$GH_ADMIN_KP_KEY" ] && [ -f "$GH_ADMIN_KP_KEY" ]; then _kp_kf=1; fi
  if   [ -n "${GH_ADMIN_KP_YUBIKEY:-}" ] && [ -n "$_kp_kf" ]; then "$KEEPASSXC_CLI" "$_kp_cmd" -q --no-password -y "$GH_ADMIN_KP_YUBIKEY" -k "$GH_ADMIN_KP_KEY" "$@"
  elif [ -n "${GH_ADMIN_KP_YUBIKEY:-}" ];                     then "$KEEPASSXC_CLI" "$_kp_cmd" -q --no-password -y "$GH_ADMIN_KP_YUBIKEY" "$@"
  elif [ -n "$_kp_kf" ];                                      then "$KEEPASSXC_CLI" "$_kp_cmd" -q --no-password -k "$GH_ADMIN_KP_KEY" "$@"
  else                                                             "$KEEPASSXC_CLI" "$_kp_cmd" -q "$@"
  fi
}
# kp_change: a kp that changes the wallet, and the pause the key needs before it is asked again.
kp_change() { kp "$@" || return 1; sleep "${GH_ADMIN_KP_PAUSE:-1}"; }

# wallet_read FOR REQUEST...: ONE open of the wallet, and from it everything the requests name
# (scripts/admin-wallet-read.py: --password ENTRY, --cache ENTRY DIR, --attachment ENTRY NAME
# FILE). Passwords and user names come on stdout, one "kind<TAB>entry<TAB>value" per line; files
# are written where the request says. Returns 1 when the wallet did not open.
wallet_read() {
  _wr_for=$1; shift
  kp_ready "$_wr_for" || return 1
  command -v python3 >/dev/null 2>&1 || { echo "$WHO: python3 not found: it picks what is asked for out of the wallet's export" >&2; return 1; }
  echo "$WHO: opening the admin wallet $GH_ADMIN_KP_DB once, to read $_wr_for (a hardware key wants its touch now)" >&2
  kp export -f xml "$GH_ADMIN_KP_DB" | WHO="$WHO" python3 -I "$ROOT/scripts/admin-wallet-read.py" "$@" \
    || { echo "$WHO: the admin wallet did not open" >&2; return 1; }
}
# wallet_fetch_unexported: for each "unexported" line of wallet_read's output on stdin, fetch
# that attachment with keepassxc-cli itself, one more open each: an export that names an
# attachment and does not carry it. A file that is there is left; a file is written whole.
wallet_fetch_unexported() {
  _fu_tab=$(printf '\t')
  while IFS=$_fu_tab read -r _fu_kind _fu_entry _fu_name _fu_file; do
    [ "$_fu_kind" = unexported ] || continue
    [ ! -f "$_fu_file" ] || continue
    echo "$WHO: the export does not carry $_fu_entry/$_fu_name: opening the wallet once more, to read it" >&2
    sleep "${GH_ADMIN_KP_PAUSE:-1}"
    rm -f "$_fu_file.part"
    if ( umask 077; kp attachment-export "$GH_ADMIN_KP_DB" "$_fu_entry" "$_fu_name" "$_fu_file.part" </dev/null ) && [ -s "$_fu_file.part" ]; then
      chmod 600 "$_fu_file.part" && mv "$_fu_file.part" "$_fu_file"
      case "$_fu_file" in
        */.wallet-copy.*) ;; # register's copy for the comparison: it says itself what became of it
        *) echo "$WHO: + $_fu_file (from the wallet entry '$_fu_entry')" >&2 ;;
      esac
    else
      rm -f "$_fu_file.part"
      echo "$WHO: could not export $_fu_entry/$_fu_name" >&2
    fi
  done
}

# picked KIND ENTRY: the value of one line of wallet_read's output, read from stdin.
picked() { awk -F '\t' -v k="$1" -v e="$2" '$1 == k && $2 == e { sub(/^[^\t]*\t[^\t]*\t/, ""); print; exit }'; }

# wallet_app_cached DIR: both files of an App are in its cache directory.
wallet_app_cached() { [ -f "$1/app-id" ] && [ -f "$1/private-key.pem" ]; }

# wallet_app_rebuild SLUG DIR: write whichever of DIR/app-id and DIR/private-key.pem is missing,
# from the wallet entry <SLUG>-app. A file that is there is left as it is, whatever the wallet
# holds: a key rotated on this machine stays in use until `register` has put it into the wallet.
# Files 600, the directory 700. One open, none when both files are there.
# Returns 0 when both files are there afterwards; otherwise 1, after saying what is missing.
wallet_app_rebuild() {
  if wallet_app_cached "$2"; then return 0; fi
  _rb_got=$(wallet_read "the id and key of $1" --cache "$1-app" "$2") || return 1
  kp_ready "the key of $1" || return 1
  printf '%s\n' "$_rb_got" | wallet_fetch_unexported
  wallet_app_cached "$2"
}

# wallet_app_register SLUG DIR: copy DIR/app-id and DIR/private-key.pem into the wallet entry
# <SLUG>-app, and show that the wallet's key is the file's, byte for byte. It can be run again:
# what is already there and equal is left alone. A key in the wallet that differs from the file
# is replaced by the file's, and said so: the file is the key in use.
# Opens: 1 when nothing changes; one more per change (the entry, the key) and one to read the
# key back, so 4 for a new entry with a new key.
wallet_app_register() {
  _rg_slug=$1; _rg_dir=$2; _rg_entry="$1-app"
  wallet_app_cached "$_rg_dir" || { echo "$WHO: nothing to register: $_rg_dir lacks app-id or private-key.pem" >&2; return 1; }
  _rg_id=$(cat "$_rg_dir/app-id")
  case "$_rg_id" in ''|*[!0-9]*) echo "$WHO: $_rg_dir/app-id is not an App id" >&2; return 1 ;; esac
  # Here, not only inside the read below: that one runs in $(…), and the changes after it name
  # the wallet themselves.
  kp_ready "the entry '$_rg_entry'" || return 1

  # What the wallet holds: the entry's user name on stdout, its key in a file of the cache
  # directory (700), which is compared there and removed whatever happens.
  _rg_tmp="$_rg_dir/.wallet-copy.$$"
  rm -f "$_rg_tmp"
  _rg_got=$(wallet_read "the entry '$_rg_entry'" --attachment "$_rg_entry" private-key.pem "$_rg_tmp") || { rm -f "$_rg_tmp"; return 1; }
  printf '%s\n' "$_rg_got" | wallet_fetch_unexported
  _rg_same=0; _rg_had=0
  if [ -f "$_rg_tmp" ]; then
    _rg_had=1
    if cmp -s "$_rg_tmp" "$_rg_dir/private-key.pem"; then
      _rg_same=1
    else
      echo "$WHO: the wallet's private-key.pem ($(wc -c < "$_rg_tmp" | tr -d ' ') bytes) is not $_rg_dir/private-key.pem ($(wc -c < "$_rg_dir/private-key.pem" | tr -d ' ') bytes)" >&2
    fi
  fi
  rm -f "$_rg_tmp"

  if ! printf '%s\n' "$_rg_got" | grep -q '^user'; then
    echo "$WHO: writing to the wallet: a new entry '$_rg_entry'" >&2
    kp_change add -u "$_rg_id" "$GH_ADMIN_KP_DB" "$_rg_entry" >/dev/null || { echo "$WHO: could not create the wallet entry '$_rg_entry'" >&2; return 1; }
    echo "$WHO: + wallet entry '$_rg_entry' (App id $_rg_id)" >&2
  else
    _rg_have=$(printf '%s\n' "$_rg_got" | picked user "$_rg_entry")
    if [ "$_rg_have" = "$_rg_id" ]; then
      echo "$WHO: = wallet entry '$_rg_entry' (App id $_rg_id)" >&2
    else
      kp_change edit -u "$_rg_id" "$GH_ADMIN_KP_DB" "$_rg_entry" >/dev/null || return 1
      echo "$WHO: ~ wallet entry '$_rg_entry': user name was '${_rg_have}', is now the App id $_rg_id" >&2
    fi
  fi

  echo "$WHO: the wallet's key was compared with the file as a copy in $_rg_dir, and the copy is removed" >&2
  if [ "$_rg_same" = 1 ]; then
    echo "$WHO: = wallet key '$_rg_entry'/private-key.pem: equal to $_rg_dir/private-key.pem, byte for byte" >&2
    return 0
  fi
  echo "$WHO: writing to the wallet: the key of '$_rg_entry'" >&2
  kp_change attachment-import -f "$GH_ADMIN_KP_DB" "$_rg_entry" private-key.pem "$_rg_dir/private-key.pem" >/dev/null \
    || { echo "$WHO: could not import the key into the wallet entry '$_rg_entry'" >&2; return 1; }
  _rg_got=$(wallet_read "the key just imported, to compare it" --attachment "$_rg_entry" private-key.pem "$_rg_tmp") || { rm -f "$_rg_tmp"; return 1; }
  printf '%s\n' "$_rg_got" | wallet_fetch_unexported
  if [ -f "$_rg_tmp" ] && cmp -s "$_rg_tmp" "$_rg_dir/private-key.pem"; then
    rm -f "$_rg_tmp"
    if [ "$_rg_had" = 1 ]; then
      echo "$WHO: ~ wallet key '$_rg_entry'/private-key.pem REPLACED: the wallet held another key than $_rg_dir/private-key.pem. It now equals the file, byte for byte" >&2
    else
      echo "$WHO: + wallet key '$_rg_entry'/private-key.pem: equal to $_rg_dir/private-key.pem, byte for byte" >&2
    fi
  else
    rm -f "$_rg_tmp"
    echo "$WHO: the key was imported, and what the wallet gives back is NOT the file. Do not delete $_rg_dir" >&2
    return 1
  fi
}
