# Simple Icons

Brand marks for the sites saves come from (X, Instagram, YouTube, TikTok, Threads, Substack, Pinterest, Dribbble, Behance, Reddit, Facebook, Vimeo, Medium, Bluesky, Mastodon), shown as small app icon tiles in the app.

- Source: Simple Icons, https://simpleicons.org, npm package `simple-icons`
- Version: 16.37.0 (pinned)
- Licence: CC0 1.0, see `LICENSE.md` here. Simple Icons asks users to read `DISCLAIMER.md`: the brands are trademarks of their owners, and some owners publish their own brand guidelines. The app shows a mark only to name where a save came from.
- Used: the 24 by 24 SVG path and the brand colour of each icon, copied into `Sources/CreativeVaultCore/Brands/BrandGlyphs.swift` by `generate.py`. Nothing from the package runs in the app.
- LinkedIn is not in Simple Icons (removed at LinkedIn's request), so the app shows LinkedIn's own saved favicon instead of a drawn mark.

To update: unpack another pinned version with `npm pack simple-icons@<version> --ignore-scripts` and `tar -xzf`, then run

```bash
python3 ThirdParty/simple-icons/generate.py <unpacked>/package Sources/CreativeVaultCore/Brands/BrandGlyphs.swift <version>
```

and record the new version here and in `docs/decisions.md`.
