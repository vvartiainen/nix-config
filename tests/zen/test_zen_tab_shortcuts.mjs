import assert from "node:assert/strict";
import fs from "node:fs";
import vm from "node:vm";

const source = fs.readFileSync(
  new URL("../../dotfiles/zen/tab-shortcuts/background.js", import.meta.url),
  "utf8",
);
for (const tab of [undefined, { windowId: 17 }]) {
  let listener;
  const calls = [];
  let windowLookups = 0;
  const context = vm.createContext({
    browser: {
      commands: {
        onCommand: {
          addListener(callback) {
            listener = callback;
          },
        },
      },
      windows: {
        async getLastFocused() {
          windowLookups++;
          return { id: 42 };
        },
      },
      zenTabShortcuts: {
        toggleFolders: (id) => calls.push(["folders", id]),
        togglePinnedSection: (id) => calls.push(["pins", id]),
        selectFirstRegularTab: (id) => calls.push(["first", id]),
      },
    },
  });
  vm.runInContext(source, context);
  for (const command of ["toggle-folders", "toggle-pinned-section", "first-regular-tab"]) {
    await listener(command, tab);
  }
  const expectedWindow = tab ? 17 : 42;
  assert.deepEqual(calls, [
    ["folders", expectedWindow],
    ["pins", expectedWindow],
    ["first", expectedWindow],
  ]);
  assert.equal(windowLookups, tab ? 0 : 3);
}
