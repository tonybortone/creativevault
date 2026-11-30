import { Folder } from "lucide-react";
import { ContentSlot } from "@/components/ui/content-slot";
import { SourceChip } from "@/components/ui/kind-tag";
import { Picture } from "@/components/ui/picture";
import { CAPTURED } from "@/lib/captured";

/**
 * Card D: Yours to keep. The real top of the Inspiration space in the app, captured: its name, its counts and its
 * Heroes folder (public/images/real/folder-pocket, cut by crops.folderPocket), scaled to fit the 152 px stage. Under it, the place the app shows
 * for its default library. That text is not captured (a temporary library shows a temporary path); it is the app's
 * own unit test expectation, ModelTests.swift: AppPaths.shortDisplayName(for: AppPaths.defaultLibrary). A test
 * keeps the two equal. Still: only the card's reveal moves.
 * The copy stays neutral: plain files in a folder you own, which can live in iCloud Drive. Neither the title nor the
 * line says one library is shared by your Macs: sync between Macs has not been tried on real iCloud with two Macs.
 */
export const DEFAULT_LIBRARY = "iCloud Drive › CreativeVault";

export function YourMacs() {
  return (
    <div className="absolute inset-0">
      <div className="absolute inset-x-0 top-2 flex justify-center">
        {CAPTURED ? (
          <Picture name="real/folder-pocket" alt="" width={480} height={300} className="w-[168px]" />
        ) : (
          <span className="relative block h-[105px] w-[168px]">
            <ContentSlot />
          </span>
        )}
      </div>
      <SourceChip className="absolute bottom-3 left-1/2 -translate-x-1/2">
        <Folder size={12} strokeWidth={2} className="shrink-0 text-fg-3" />
        <span className="truncate">{DEFAULT_LIBRARY}</span>
      </SourceChip>
    </div>
  );
}
