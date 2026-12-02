import { Folder } from "lucide-react";
import { ContentSlot } from "@/components/ui/content-slot";
import { STAGE_PANEL } from "@/components/bento/bento-card";
import { Picture } from "@/components/ui/picture";
import { CAPTURED } from "@/lib/captured";
import { cn } from "@/lib/cn";

/**
 * Card D: Yours to keep. The real top of the Inspiration space in the app, captured: its name, its counts and its
 * Heroes folder (public/images/real/folder-pocket, cut by crops.folderPocket), framed as a small window, with the
 * place the library lives in its own footer row under it, never over it. Under it, the place the app shows
 * for its default library. That text is not captured (a temporary library shows a temporary path); it is the app's
 * own unit test expectation, ModelTests.swift: AppPaths.shortDisplayName(for: AppPaths.defaultLibrary). A test
 * keeps the two equal. Still: only the card's reveal moves.
 * The copy stays neutral: plain files in a folder you own, which can live in iCloud Drive. Neither the title nor the
 * line says one library is shared by your Macs: sync between Macs has not been tried on real iCloud with two Macs.
 */
export const DEFAULT_LIBRARY = "iCloud Drive › CreativeVault";

export function YourMacs() {
  return (
    <div className="absolute inset-0 flex items-center justify-center px-4">
      <div className={cn(STAGE_PANEL, "w-[200px] overflow-hidden")}>
        {CAPTURED ? (
          <Picture name="real/folder-pocket" alt="" width={480} height={300} className="block w-full" />
        ) : (
          <span className="relative block aspect-[16/10] w-full">
            <ContentSlot />
          </span>
        )}
        <span className="flex items-center gap-1.5 border-t border-line px-2.5 py-1 text-[11px] leading-4 text-fg-2">
          <Folder size={12} strokeWidth={2} className="shrink-0 text-fg-3" />
          <span className="truncate">{DEFAULT_LIBRARY}</span>
        </span>
      </div>
    </div>
  );
}
