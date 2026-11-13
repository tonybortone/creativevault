# Chrome extension

TypeScript, Manifest V3. Captures parts of a page and sends them to the Mac app.

Planned layout:

```
src/
  background.ts      service worker: screenshots, native messaging
  content.ts         element picker and capture
  popup/             the toolbar popup (design: Screens › 27 Extension / Popup)
manifest.json
```

Not started yet. First task: the technical test in `docs/scope.md`.
