browser.commands.onCommand.addListener(async (command, tab) => {
  const windowId = tab?.windowId ?? (await browser.windows.getLastFocused()).id;
  if (command === "toggle-folders") {
    return browser.zenTabShortcuts.toggleFolders(windowId);
  }
  if (command === "toggle-pinned-section") {
    return browser.zenTabShortcuts.togglePinnedSection(windowId);
  }
  if (command === "first-regular-tab") {
    return browser.zenTabShortcuts.selectFirstRegularTab(windowId);
  }
});
