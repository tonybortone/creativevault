import { readFile } from "node:fs/promises";
import path from "node:path";
import { ImageResponse } from "next/og";

/*
 * Open Graph and social card, rendered once at build time into the static export.
 * Colours are the Landing collection and Theme Dark values from Figma, written out because
 * the image renderer cannot read CSS variables.
 */
export const dynamic = "force-static";
export const alt = "CreativeVault: save sections, animations and colours from any website, ready for your AI.";
export const size = { width: 1200, height: 630 };
export const contentType = "image/png";

const CANVAS = "#121212";
const LINE = "#3a3a3a";
const TEXT = "#f5f5f5";
const TEXT_2 = "#c8c8c8";

export default async function OpenGraphImage() {
  const library = await readFile(path.join(process.cwd(), "assets/og/library.png"));
  const librarySrc = `data:image/png;base64,${library.toString("base64")}`;

  return new ImageResponse(
    (
      <div style={{ width: "100%", height: "100%", display: "flex", background: CANVAS, position: "relative" }}>
        <div style={{ display: "flex", flexDirection: "column", padding: "72px 0 0 80px", width: 620, gap: 28 }}>
          <div style={{ display: "flex", alignItems: "center", gap: 14 }}>
            <div
              style={{
                width: 44,
                height: 44,
                borderRadius: 11,
                background: "linear-gradient(135deg, #6ccbfa 8%, #5856d6 92%)",
                display: "flex",
                position: "relative",
              }}
            >
              <div style={{ position: "absolute", left: 12, top: 10, width: 20, height: 25, borderRadius: 4, background: "#ffffff" }} />
            </div>
            <div style={{ fontSize: 30, color: TEXT, fontWeight: 600, letterSpacing: -0.5 }}>CreativeVault</div>
          </div>
          <div style={{ fontSize: 58, lineHeight: 1.1, color: TEXT, fontWeight: 700, letterSpacing: -1.5 }}>
            Save any part of any website for your AI.
          </div>
          <div style={{ fontSize: 26, lineHeight: 1.4, color: TEXT_2 }}>
            Sections, animations and colours, with their code and motion, in a private library on your Mac.
          </div>
          <div style={{ display: "flex", fontSize: 22, color: TEXT_2, marginTop: 8 }}>Free for 20 saves. Then 49 €, once.</div>
        </div>
        <div
          style={{
            position: "absolute",
            left: 740,
            top: 96,
            width: 760,
            height: 475,
            display: "flex",
            borderRadius: 16,
            overflow: "hidden",
            border: `1px solid ${LINE}`,
            boxShadow: "0 40px 90px rgba(0,0,0,0.55)",
          }}
        >
          <img src={librarySrc} width={760} height={475} alt="" />
        </div>
      </div>
    ),
    size,
  );
}
