// Usage: quick-access.js visible|wait-hidden PID
// visible prints 1 while the panel of the quick access process PID is on
// screen. wait-hidden waits up to a second for the panel to leave the screen.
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
  if (mode !== 'wait-hidden') throw new Error(`unknown mode: ${mode}`);

  for (let i = 0; i < 20 && panelOnScreen(pid); i++) delay(0.05);
  return '';
}
