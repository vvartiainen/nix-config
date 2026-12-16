async function moveTabsToAdjacentSpace(window, offset) {
  const workspaces = window.gZenWorkspaces;
  if (
    !workspaces?.workspaceEnabled ||
    workspaces.privateWindowOrDisabled ||
    workspaces.isChangingWorkspace
  ) {
    return;
  }

  const spaces = workspaces.getWorkspaces();
  const currentId = workspaces.activeWorkspace;
  const index = spaces.findIndex((space) => space.uuid === currentId);
  if (index === -1 || spaces.length < 2) {
    return;
  }

  const nextIndex = index + offset;
  const destination = workspaces.shouldWrapAroundNavigation
    ? spaces[(nextIndex + spaces.length) % spaces.length]
    : spaces[nextIndex];
  if (!destination) {
    return;
  }

  const browser = window.gBrowser;
  const activeTab = browser.selectedTab;
  if (!activeTab) {
    return;
  }

  const selectedTabs = activeTab.multiselected ? browser.selectedTabs : [activeTab];
  const tabs = selectedTabs.filter(
    (tab) =>
      !tab.closing &&
      !tab.hasAttribute("zen-essential") &&
      !tab.hasAttribute("zen-empty-tab") &&
      tab.getAttribute("zen-workspace-id") === currentId,
  );
  const tabToFocus = tabs.includes(activeTab) ? activeTab : tabs[0];
  if (!tabToFocus) {
    return;
  }

  workspaces.moveTabsToWorkspace(tabs, destination.uuid);
  workspaces.lastSelectedWorkspaceTabs[destination.uuid] =
    window.gZenGlanceManager.getTabOrGlanceParent(tabToFocus);
  await workspaces.changeWorkspace(destination);
}

// Firefox moves the tab past the next visible tab with the same pinned state. Zen hides the
// tabs of other Spaces, so the tab stays in its Space and section.
function moveTabWithinSpace(window, offset) {
  const browser = window.gBrowser;
  const tab = browser.selectedTab;
  if (!tab || tab.hasAttribute("zen-essential") || tab.hasAttribute("zen-empty-tab")) {
    return;
  }
  if (offset < 0) {
    browser.moveTabBackward();
  } else {
    browser.moveTabForward();
  }
}

this.zenTabShortcuts = class extends ExtensionAPI {
  onStartup() {
    const { ExtensionParent } = ChromeUtils.importESModule(
      "resource://gre/modules/ExtensionParent.sys.mjs",
    );
    if (ExtensionParent.PlatformInfo.os !== "mac") {
      return;
    }

    // WebExtension commands accept at most two modifiers.
    const { windowTracker } = ExtensionParent.apiManager.global;
    const keysets = new WeakMap();
    const register = (window) => {
      if (keysets.has(window)) {
        return;
      }

      const { document } = window;
      const keyset = document.createXULElement("keyset");
      let moving = false;
      for (const [letter, offset] of [
        ["H", -1],
        ["L", 1],
      ]) {
        const key = document.createXULElement("key");
        key.setAttribute("key", letter);
        key.setAttribute("modifiers", "accel,control,shift");
        key.addEventListener("command", async () => {
          if (moving) {
            return;
          }
          moving = true;
          try {
            await moveTabsToAdjacentSpace(window, offset);
          } catch (error) {
            console.error("Zen Tab Shortcuts could not move tabs", error);
          } finally {
            moving = false;
          }
        });
        keyset.appendChild(key);
      }
      for (const [letter, offset] of [
        ["K", -1],
        ["J", 1],
      ]) {
        const key = document.createXULElement("key");
        key.setAttribute("key", letter);
        key.setAttribute("modifiers", "accel,alt,shift");
        key.addEventListener("command", () => {
          try {
            moveTabWithinSpace(window, offset);
          } catch (error) {
            console.error("Zen Tab Shortcuts could not reorder the tab", error);
          }
        });
        keyset.appendChild(key);
      }

      document.documentElement.appendChild(keyset);
      keysets.set(window, keyset);
    };

    windowTracker.addOpenListener(register);
    this.extension.callOnClose({
      close() {
        windowTracker.removeOpenListener(register);
        for (const window of windowTracker.browserWindows()) {
          keysets.get(window)?.remove();
        }
      },
    });
    for (const window of windowTracker.browserWindows()) {
      register(window);
    }
  }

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
            if (folders.activeSpaceFolders.some((folder) => !folder.collapsed)) {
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
            (tab) =>
              !tab.pinned &&
              !tab.hasAttribute("zen-essential") &&
              !tab.hasAttribute("zen-empty-tab"),
          );
          if (first) {
            browser.selectedTab = first;
          }
        },
      },
    };
  }
};
