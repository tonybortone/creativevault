/**
 * Card E: Keyboard first. Two key caps, a copy of the app's Kbd (Buttons.swift, the large style) at twice its size:
 * medium weight in the tertiary text colour, the raised surface, a hairline and 8 pt corners, all doubled.
 * Both shortcuts exist in the app on integration: ⌘K opens Search (CreativeVaultApp.swift, the Library menu) and
 * Space opens Quick Look on the selected save (SaveViews.swift). Quick Look needs a picture (AppModel.swift: the
 * original image, the preview or the screenshot), so colour and font saves show a toast instead: the card's line
 * says only "Space opens Quick Look", never "on any save". Still: only the card's reveal moves.
 */
const KEYS = ["⌘ K", "Space"];

export function Keyboard() {
  return (
    <div className="absolute inset-0 flex items-center justify-center gap-3">
      {KEYS.map((key) => (
        <span
          key={key}
          className="rounded-[16px] border border-hairline bg-raised px-5 py-2.5 text-[30px] font-medium leading-9 text-fg-3"
        >
          {key}
        </span>
      ))}
    </div>
  );
}
