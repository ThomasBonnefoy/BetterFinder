import AppKit
import BetterFinderCore

/// BetterFinder's menu on the Finder's icon, when that icon is the only one in
/// the Dock: what a right click on BetterFinder's own would show, and the way
/// to what an app without a menu bar cannot offer elsewhere.
@MainActor
enum DockMenu {
    private static var open: NSMenu?

    /// Shows the menu beside the icon under `point`, which has its origin at
    /// the top left of the main screen. Returns once the menu is closed.
    static func show(at point: CGPoint) {
        // Windows count from the bottom of the main screen, the first one.
        guard let main = NSScreen.screens.first else { return }
        let icon = DockIcon.frame(at: point) ?? CGRect(origin: point, size: .zero)
        let flipped = CGRect(x: icon.minX, y: main.frame.maxY - icon.maxY, width: icon.width, height: icon.height)
        let center = CGPoint(x: flipped.midX, y: flipped.midY)
        let screen = NSScreen.screens.first { $0.frame.contains(center) } ?? main

        let menu = make()
        open = menu
        defer { open = nil }
        menu.popUp(
            positioning: nil,
            at: DockClick.menuOrigin(size: menu.size, icon: flipped, screen: screen.frame),
            in: nil)
    }

    /// Closes the menu. False when it was not open.
    static func close() -> Bool {
        guard let open else { return false }
        open.cancelTracking()
        return true
    }

    static func make() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        let windows = TabSpringLoading.browserWindows
        for window in windows {
            let item = ActionItem(window.title) {
                window.makeKeyAndOrderFront(nil)
                DockClicks.comeToFront()
            }
            if window === NSApp.mainWindow {
                item.state = .on
            } else if window.isMiniaturized {
                // The Dock marks them with a diamond too.
                item.state = .mixed
            }
            menu.addItem(item)
        }
        if !windows.isEmpty { menu.addItem(.separator()) }

        menu.addItem(ActionItem("Nouvelle fenêtre") {
            // With no window, coming to the front opens one.
            if !windows.isEmpty { pressMenuBarItem(key: "n") }
            DockClicks.comeToFront()
        })
        menu.addItem(.separator())

        for url in FavoriteStore.shared.urls {
            menu.addItem(folder(url, title: DisplayName.of(url)))
        }
        menu.addItem(folder(BrowserModel.normalized(TrashFolder.url), title: DisplayName.trash))
        menu.addItem(.separator())

        menu.addItem(ActionItem("Réglages…") {
            pressMenuBarItem(key: ",")
            NSApp.activate()
        })
        menu.addItem(ActionItem("Ouvrir le Finder") {
            guard let finder = NSWorkspace.shared.urlForApplication(withBundleIdentifier: FinderReplacement.finderBundleID)
            else { return }
            NSWorkspace.shared.openApplication(at: finder, configuration: NSWorkspace.OpenConfiguration())
        })
        menu.addItem(ActionItem("Quitter BetterFinder") { NSApp.terminate(nil) })
        return menu
    }

    private static func folder(_ url: URL, title: String) -> NSMenuItem {
        ActionItem(title) {
            // Built by hand, as for the Trash: a drive may not answer now.
            ExternalOpen.receive([OpenRequest(folder: url)])
            DockClicks.comeToFront()
        }
    }

    /// Does what the item of the menu bar with the shortcut Command-`key`
    /// does. SwiftUI makes these items and offers no other way to them; they
    /// exist even while the menu bar is not shown.
    private static func pressMenuBarItem(key: String) {
        for menu in NSApp.mainMenu?.items.compactMap(\.submenu) ?? [] {
            menu.update()
            if let index = menu.items.firstIndex(where: {
                $0.keyEquivalent == key && $0.keyEquivalentModifierMask == .command
            }) {
                menu.performActionForItem(at: index)
                return
            }
        }
    }
}

private final class ActionItem: NSMenuItem {
    private let run: @MainActor () -> Void

    init(_ title: String, run: @escaping @MainActor () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(runAction), keyEquivalent: "")
        target = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    @objc private func runAction() {
        MainActor.assumeIsolated(run)
    }
}
