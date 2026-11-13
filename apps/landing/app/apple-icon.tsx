import { ImageResponse } from "next/og";

/** Home screen icon, 180 x 180, rendered at build time. Brand gradient from Figma. */
export const dynamic = "force-static";
export const size = { width: 180, height: 180 };
export const contentType = "image/png";

export default function AppleIcon() {
  return new ImageResponse(
    (
      <div
        style={{
          width: "100%",
          height: "100%",
          display: "flex",
          position: "relative",
          background: "linear-gradient(135deg, #6ccbfa 8%, #5856d6 92%)",
        }}
      >
        <div style={{ position: "absolute", left: 49, top: 40, width: 81, height: 101, borderRadius: 16, background: "#ffffff" }} />
      </div>
    ),
    size,
  );
}
