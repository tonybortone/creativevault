# Contributing to CreativeVault

Thank you for helping. Bug reports, ideas, docs and code are all welcome.

Everyone who takes part follows the [code of conduct](CODE_OF_CONDUCT.md).

## Report a bug or ask for a feature

Open an [issue](https://github.com/tonybortone/creativevault/issues/new/choose) and pick a form: Bug report or Feature request. Search the open issues first, in case someone asked already.

A security problem never goes in a public issue. Report it privately, as [`SECURITY.md`](SECURITY.md) explains.

## How a change gets in

Only the maintainer, [@tonybortone](https://github.com/tonybortone), can push to this repository and merge. Everyone else works in a fork and opens a pull request.

1. Fork the repository on GitHub, then clone your fork.
2. Turn on the `pre-push` hook once: `npm run hooks`. Before each push it runs the checks for the parts you changed.
3. Make a branch from `main` for one change: `git switch -c fix/receipt-wording`.
4. Make the change, with tests. Keep it to one subject.
5. Run `npm run check` until it is green. If you touched the extension, also run `npm run check -- e2e`.
6. Commit with [Conventional Commits](https://www.conventionalcommits.org): `feat:`, `fix:`, `docs:`, `chore:`, `style:`, `refactor:`, `test:`.
7. Push to your fork and open one pull request into `main`. Fill in the template.

Then:

- Every pull request needs the approval of the code owner (see `.github/CODEOWNERS`) and green checks.
- Checks on a pull request from a fork run with read only access and no secrets. A first time contributor waits until the maintainer starts them.
- The maintainer may ask for changes, and merges when it is ready.

## Build and test

You need a Mac with macOS 14 or later, Node 24 (the version CI uses) or Node 22.13 or later in the 22 line, and Swift 6 (Xcode, or the Command Line Tools). The test tools do not run on Node 23 or 25.

```bash
git clone https://github.com/<you>/creativevault.git
cd creativevault
npm run check
```

`npm run check` runs every check CI runs, and installs what each part needs the first time. `npm run check -- --list` shows the parts. [`docs/structure.md`](docs/structure.md) says which folder does what and where to start for each kind of change.

Tests and app runs never touch your real library. In debug builds, `CREATIVEVAULT_SUPPORT_DIR`, `CREATIVEVAULT_HOME` and `CREATIVEVAULT_LIBRARY` point the app and its helpers at other folders, AI app settings included. See [`apps/mac/README.md`](apps/mac/README.md).

## Writing rules

These apply to code comments, docs, interface text and commit messages.

- English only.
- No dashes as punctuation: no em dash, no en dash, and no hyphen used as a connector between words. Rewrite the sentence with a comma, a colon or a full stop. Code identifiers, file names, flags and URLs are fine. The docs check fails on em and en dashes in Markdown.
- Short, plain sentences. One idea per sentence.

The full rules, the product rules and the design rules are in [`CLAUDE.md`](CLAUDE.md). The short version:

- The library is a plain folder the person owns. Nothing leaves the Mac unless the person asks for it. There is no AI inside the app.
- Colours come from the tokens in `packages/tokens`, never raw values in interface code.
- The app uses SF Pro, the system font, and Phosphor icons through `AppIconImage`.
- Text contrast is at least WCAG AA, no text is under 12 px, and every action works with the keyboard.
- A contract changes first, then every part that uses it, in the same pull request: `schema/save.schema.json`, `docs/messaging.md`, `docs/spec.md`.

## Licence of your contribution

CreativeVault is licensed under the GNU GPL, version 3 or later ([`LICENSE`](LICENSE)). When you open a pull request, you agree that your contribution is licensed the same way. There is no contributor licence agreement, and you keep the copyright of what you wrote.

Add only code, icons, pictures, fonts and media that may ship under the GPL. Record every third party notice in [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md). Never add font files (SF Pro may not be passed on) or copies of real websites: their copy, code, screenshots or pictures. Add no logos of other companies. The only ones are the Simple Icons brand marks listed in the notices, which the app draws to show where a save came from.

Tests and examples use invented people, handles and words, such as Northwind and `example.com`. A real site's name and address, or a book's title and author, may appear where a test needs one, but never their text.

## Releases

Only the maintainer releases. The steps are in [`docs/structure.md`](docs/structure.md#releases).
