// visible prints 1 if PID's panel is on screen; wait-hidden waits up to 1s.
ObjC.import("CoreGraphics");

function panelOnScreen(pid) {
  const windows = ObjC.castRefToObject(
    $.CGWindowListCopyWindowInfo($.kCGWindowListOptionOnScreenOnly, 0),
  ).js;
  return windows.some((w) => w.js.kCGWindowOwnerPID.js === pid && w.js.kCGWindowLayer.js > 0);
}

function run(argv) {
  const [mode, pidText] = argv;
  const pid = Number(pidText);
  if (mode === "visible") return panelOnScreen(pid) ? "1" : "0";
  if (mode !== "wait-hidden") throw new Error(`unknown mode: ${mode}`);

  for (let i = 0; i < 20 && panelOnScreen(pid); i++) delay(0.05);
  return "";
}
