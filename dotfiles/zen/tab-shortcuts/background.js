browser.commands.onCommand.addListener((command, tab) => {
  if (!tab) {
    return;
  }
  if (command === "toggle-folders") {
    return browser.zenTabShortcuts.toggleFolders(tab.windowId);
  }
  if (command === "toggle-pinned-section") {
    return browser.zenTabShortcuts.togglePinnedSection(tab.windowId);
  }
  if (command === "first-regular-tab") {
    return browser.zenTabShortcuts.selectFirstRegularTab(tab.windowId);
  }
});
