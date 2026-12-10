# Security policy

## Supported versions

Only the latest release gets security fixes. Update to it before you report, if you can.

| Version | Supported |
| --- | --- |
| The [latest release](https://github.com/tonybortone/creativevault/releases/latest) | Yes |
| Older releases | No |
| The `main` branch | Yes, fixes land here first |

## Report a vulnerability

Please report it privately. Never open a public issue, discussion or pull request about it.

Use GitHub's private vulnerability reporting: [report a vulnerability](https://github.com/tonybortone/creativevault/security/advisories/new). Only the maintainer, [@tonybortone](https://github.com/tonybortone), sees the report.

Include:

- The part: the Mac app, the Chrome host (`creativevault-host`), the Chrome extension or the landing page.
- The version (Settings, then About, in the app), your macOS version and your browser.
- What an attacker can do, and what they need first.
- Steps to reproduce it, and a proof of concept if you have one.
- A fix you would suggest, if you have one.

## What to expect

- The maintainer aims to answer within 7 days, and to keep you posted until it is settled.
- A confirmed problem is fixed on `main` and shipped in a new release. Then a GitHub security advisory describes it.
- The advisory credits you, if you want to be named.
- Please give us a fair time to ship the fix before you talk about it in public.

## Good to know

- Your saves never leave the Mac through CreativeVault. The app has no account, no server and no analytics. Saves are plain files in a folder the person chose. A folder in iCloud Drive or Dropbox syncs through that service.
- The app's only network calls go to Open Library (openlibrary.org and covers.openlibrary.org). It searches there only when you type in New Book, or when you tick the lookup while importing highlights (then it sends each new book's title and first author). It downloads the cover of the book you pick. Nothing else from your library is sent.
- The extension talks to the app only through Chrome native messaging. Nothing listens on a network port. The messages are in [`docs/messaging.md`](docs/messaging.md).
- Chrome lets in only the extension ids listed in the host manifest. The app writes the unpacked id there: the public key in `apps/extension/public/manifest.json` gives every unpacked copy, including one you build yourself, the id `mlpepodlbdlfobmbcnfmamochhhnohgg`. Once the Chrome Web Store item exists, it also writes the id the Store gave that copy ([`docs/chrome-web-store.md`](docs/chrome-web-store.md)). It keeps any id another tool added there, such as `apps/mac/scripts/install-host.sh <id>`. Whatever the id, the host only allows what any copy of the extension may do: list and create spaces, open the app's own links, and write saves into the library.
- Release builds are signed ad hoc and are not notarized by Apple. Check a download against `SHA256SUMS.txt` on its release page, or build it yourself from the tag.
