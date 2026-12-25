// yabai does not track windows above the normal layer, such as auth prompts.
ObjC.import("AppKit");
ObjC.import("CoreGraphics");

const owners = /^(1Password.*|coreautha|SecurityAgent)$/;
const windows = ObjC.castRefToObject(
  $.CGWindowListCopyWindowInfo($.kCGWindowListOptionOnScreenOnly, 0),
).js;
const prompt = windows.find((w) => {
  const owner = w.js.kCGWindowOwnerName;
  return owner && owners.test(owner.js) && w.js.kCGWindowLayer.js > 0;
});

if (prompt) {
  $.NSRunningApplication.runningApplicationWithProcessIdentifier(
    prompt.js.kCGWindowOwnerPID.js,
  ).activateWithOptions($.NSApplicationActivateIgnoringOtherApps);
}
