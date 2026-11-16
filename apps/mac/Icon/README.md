# App icon

| File | What it is |
| --- | --- |
| `AppIcon.icon` | The source: an Icon Composer document (`icon.json` and `Assets/`). Icon Composer can open and edit it. |
| `xcode-major` | The major version of the Icon Composer format `AppIcon.icon` is written in. Compiling needs actool from that Xcode or later. |
| `Assets.car` | `AppIcon.icon` compiled by `../scripts/compile-icon.sh`. macOS 26 and later draw the icon stack; macOS 14 and 15 use the images actool generates from it. |
| `Assets.car.source-sha256` | Which `AppIcon.icon` the car was compiled from. `swift test` fails when they differ. |
| `AppIcon.icns` | Read only when a bundle has no `Assets.car`. Exported by `packages/tokens/assets/icon/make-icon.sh`. |

`AppIcon.icon` was written by hand in the format Icon Composer 26 saves, because no Mac here has Icon Composer. The keys follow Icon Composer 26 documents in public repositories; Apple publishes the settings, not the file format. The CI job Compile the app icon compiles it with actool from Xcode 26 (the newest Xcode on the `macos-26` runner).

| Setting | Value | In `icon.json` |
| --- | --- | --- |
| Document | macOS Only, watchOS off | `supported-platforms.squares: ["macOS"]`, no `circles` |
| Layer `glyph` | `Assets/icon-glyph-flat.svg` (a copy of `packages/tokens/assets/icon/icon-glyph-flat.svg`), x 0, y 0, scale 100 percent, Liquid Glass Effects on | `image-name`, `position` (scale 1, translation 0, 0), `glass: true` |
| Background fill | Solid #FFFFFF, Dark Solid #000000 | document `fill-specializations` |
| Glyph fill | Solid #000000, Dark Solid #FFFFFF, Mono Automatic | layer `fill-specializations`, no tinted entry |
| Group Liquid Glass | Mode Combined, Specular Off, Blur off, Translucency off, Shadow Neutral 50 percent | no `lighting` (Combined is the default), `specular: false`, `blur-material: null`, `translucency.enabled: false`, `shadow` neutral 0.5 |
| Refraction | Off | not written: the Icon Composer 26 format has no refraction, and it has no effect before macOS 27 |

After changing `AppIcon.icon` or `icon-glyph-flat.svg`: copy the SVG into `AppIcon.icon/Assets/` again, then run `../scripts/compile-icon.sh` with that Xcode, or push and take `Assets.car` and `Assets.car.source-sha256` from the `AppIcon-Assets` artifact of the job Compile the app icon. Commit both.
