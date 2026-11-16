// JXA: prints the window number and bounds of the largest normal window of a process, as JSON.
//   osascript -l JavaScript capture/window.js <pid>
// Reads only the window list (CGWindowListCopyWindowInfo); it does not capture anything.
ObjC.import('CoreGraphics');
ObjC.import('Foundation');

// osascript calls run() itself.
// eslint-disable-next-line @typescript-eslint/no-unused-vars
function run(argv) {
  const pid = Number(argv[0]);
  const list = ObjC.deepUnwrap(ObjC.castRefToObject($.CGWindowListCopyWindowInfo($.kCGWindowListOptionOnScreenOnly | $.kCGWindowListExcludeDesktopElements, $.kCGNullWindowID))) || [];
  const mine = list
    .filter((w) => w.kCGWindowOwnerPID === pid && w.kCGWindowLayer === 0)
    .map((w) => ({ id: w.kCGWindowNumber, x: w.kCGWindowBounds.X, y: w.kCGWindowBounds.Y, w: w.kCGWindowBounds.Width, h: w.kCGWindowBounds.Height, name: w.kCGWindowName || '' }))
    .sort((a, b) => b.w * b.h - a.w * a.h);
  return JSON.stringify(mine[0] || null);
}
