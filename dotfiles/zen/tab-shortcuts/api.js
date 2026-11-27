this.zenTabShortcuts = class extends ExtensionAPI {
  getAPI(context) {
    const { windowManager } = context.extension;
    const toggling = new WeakSet();

    return {
      zenTabShortcuts: {
        async toggleFolders(windowId) {
          const { window } = windowManager.get(windowId, context);
          const folders = window.gZenFolders;
          if (!folders?.activeSpaceFolders.length || toggling.has(window)) {
            return;
          }

          toggling.add(window);
          try {
            if (folders.activeSpaceFolders.some(folder => !folder.collapsed)) {
              await folders.collapseAllFolders();
            } else {
              await folders.expandAllFolders();
            }
          } finally {
            toggling.delete(window);
          }
        },

        async togglePinnedSection(windowId) {
          const { window } = windowManager.get(windowId, context);
          const workspaces = window.gZenWorkspaces;
          if (workspaces && !workspaces.privateWindowOrDisabled) {
            workspaces.activeWorkspaceElement?.collapsiblePins?.toggle();
          }
        },

        async selectFirstRegularTab(windowId) {
          const { window } = windowManager.get(windowId, context);
          const browser = window.gBrowser;
          const first = browser.visibleTabs.find(
            tab =>
              !tab.pinned &&
              !tab.hasAttribute("zen-essential") &&
              !tab.hasAttribute("zen-empty-tab")
          );
          if (first) {
            browser.selectedTab = first;
          }
        },
      },
    };
  }
};
