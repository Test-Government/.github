#!/usr/bin/env python3
"""Pick what was asked for out of ONE export of the admin wallet.

    keepassxc-cli export -f xml <wallet> | python3 -I admin-wallet-read.py REQUEST...

scripts/admin-wallet.sh calls it (wallet_read): a wallet that opens with a hardware key asks for
a touch at every open, so everything a run needs is read from one export. The export is the
whole wallet in clear text; it comes in on a pipe, is held in memory and goes to no file. Only
what a request names leaves this process.

Requests, any number, in any order:

  --password ENTRY          print "password<TAB>ENTRY<TAB>the entry's Password field"
  --cache ENTRY DIR         write DIR/app-id (the entry's user name) and DIR/private-key.pem
                            (its attachment of that name), each only when the file is missing:
                            files 600, DIR 700, a file is written whole or not at all
  --attachment ENTRY NAME FILE
                            print "user<TAB>ENTRY<TAB>the entry's user name" when the entry
                            exists, and write its attachment NAME to FILE (600) when it has one

An export can name an attachment without carrying its content (KeePassXC writes the content
into the XML for some wallets and versions and not for others). Then nothing is written and
"unexported<TAB>ENTRY<TAB>NAME<TAB>FILE" is printed: the caller fetches that one attachment
with `keepassxc-cli attachment-export`, a second open.

An entry is one of the wallet's top group, by its title: what `keepassxc-cli show <wallet> ENTRY`
finds. What the wallet lacks is said on stderr and is no error: the caller looks at what it got.
Exit 2: stdin was not an export of a wallet (the wallet did not open).
"""
import base64
import gzip
import os
import sys
import xml.etree.ElementTree as ET

who = os.environ.get("WHO", "admin-wallet")


def say(text):
    print(f"{who}: {text}", file=sys.stderr)


def requests(argv):
    wants = {"--password": 1, "--cache": 2, "--attachment": 3}
    out, i = [], 0
    while i < len(argv):
        n = wants.get(argv[i])
        if n is None or i + n >= len(argv):
            sys.exit(f"{who}: admin-wallet-read: bad request: {' '.join(argv[i:])}")
        out.append((argv[i], argv[i + 1 : i + 1 + n]))
        i += 1 + n
    return out


def write_whole(path, data):
    """Mode 600, under its name only when complete, and never over a file that is there."""
    tmp = f"{path}.{os.getpid()}.part"
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(data)
        os.link(tmp, path)  # fails when the file exists: no overwrite, whatever happened meanwhile
    finally:
        os.unlink(tmp)


UNEXPORTED = object()  # the entry has the attachment, the export has not its content


class Wallet:
    def __init__(self, text):
        root = ET.fromstring(text)
        if root.tag != "KeePassFile":
            raise ValueError("not a KeePass export")
        self.binaries = {b.get("ID"): b for b in root.findall("Meta/Binaries/Binary")}
        top = root.find("Root/Group")
        self.entries = {}
        for entry in top.findall("Entry") if top is not None else []:
            fields = {s.findtext("Key"): s.findtext("Value") or "" for s in entry.findall("String")}
            self.entries.setdefault(fields.get("Title", ""), (fields, entry))

    def field(self, title, key):
        found = self.entries.get(title)
        return None if found is None else found[0].get(key, "")

    def attachments(self, title):
        found = self.entries.get(title)
        return [] if found is None else [b.findtext("Key") or "" for b in found[1].findall("Binary")]

    def attachment(self, title, name):
        found = self.entries.get(title)
        if found is None:
            return None
        for binary in found[1].findall("Binary"):
            if binary.findtext("Key") == name:
                stored = self.binaries.get(binary.find("Value").get("Ref"))
                if stored is None or not (stored.text or "").strip():
                    return UNEXPORTED
                data = base64.b64decode(stored.text or "")
                return gzip.decompress(data) if stored.get("Compressed") == "True" else data
        return None


def main():
    asked = requests(sys.argv[1:])
    try:
        wallet = Wallet(sys.stdin.buffer.read())
    except (ET.ParseError, ValueError):
        sys.exit(2)

    for kind, args in asked:
        if kind == "--password":
            value = wallet.field(args[0], "Password")
            if value:
                print(f"password\t{args[0]}\t{value}")
            else:
                say(f"the wallet has no entry '{args[0]}' with a password")
        elif kind == "--cache":
            entry, directory = args
            os.makedirs(directory, mode=0o700, exist_ok=True)
            os.chmod(directory, 0o700)
            app_id = wallet.field(entry, "UserName")
            if not os.path.exists(f"{directory}/app-id"):
                if app_id and app_id.isdigit():
                    write_whole(f"{directory}/app-id", f"{app_id}\n".encode())
                    say(f"+ {directory}/app-id (from the wallet entry '{entry}')")
                else:
                    say(f"the wallet has no entry '{entry}' whose user name is an App id: {directory}/app-id not written")
            if not os.path.exists(f"{directory}/private-key.pem"):
                key = wallet.attachment(entry, "private-key.pem")
                if key is UNEXPORTED:
                    print(f"unexported\t{entry}\tprivate-key.pem\t{directory}/private-key.pem")
                elif key:
                    write_whole(f"{directory}/private-key.pem", key)
                    say(f"+ {directory}/private-key.pem (from the wallet entry '{entry}')")
                elif app_id is not None:
                    say(f"the wallet entry '{entry}' has no attachment private-key.pem: {directory}/private-key.pem not written")
        else:
            entry, name, path = args
            user = wallet.field(entry, "UserName")
            if user is not None:
                print(f"user\t{entry}\t{user}")
            data = wallet.attachment(entry, name)
            if data is None and user is not None:
                say(f"the wallet entry '{entry}' has no attachment {name}; it has: {', '.join(wallet.attachments(entry)) or 'none'}")
            if data is UNEXPORTED:
                print(f"unexported\t{entry}\t{name}\t{path}")
            elif data is not None:
                if os.path.exists(path):
                    os.unlink(path)
                write_whole(path, data)


if __name__ == "__main__":
    main()
