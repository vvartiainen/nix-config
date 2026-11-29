// Usage: quick-access.js visible|hide PID
// visible prints 1 while the panel of the quick access process PID is on
// screen. hide waits for the panel to leave the screen, then hides the app.
ObjC.import('AppKit');
ObjC.import('CoreGraphics');

function panelOnScreen(pid) {
  const windows = ObjC.castRefToObject(
    $.CGWindowListCopyWindowInfo($.kCGWindowListOptionOnScreenOnly, 0),
  ).js;
  return windows.some(
    (w) => w.js.kCGWindowOwnerPID.js === pid && w.js.kCGWindowLayer.js > 0,
  );
}

function run(argv) {
  const [mode, pidText] = argv;
  const pid = Number(pidText);
  if (mode === 'visible') return panelOnScreen(pid) ? '1' : '0';
  if (mode !== 'hide') throw new Error(`unknown mode: ${mode}`);

  for (let i = 0; i < 20 && panelOnScreen(pid); i++) delay(0.05);
  $.NSRunningApplication.runningApplicationWithProcessIdentifier(pid).hide;
  return '';
}
