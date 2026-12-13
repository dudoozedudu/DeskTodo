import AppKit
import ServiceManagement
import SwiftUI

private final class TrackingOverlayNSView: NSView {
    var onMouseEntered: (() -> Void)?
    var onMouseExited: (() -> Void)?
    private var trackingArea: NSTrackingArea?

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        onMouseEntered?()
    }

    override func mouseExited(with event: NSEvent) {
        onMouseExited?()
    }
}

@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    static let shared = MenuBarController()

    private var statusItem: NSStatusItem?
    private var trackingOverlay: TrackingOverlayNSView?
    private var hudPanel: NSPanel?
    private var hudHostingView: NSHostingView<MenuBarHoverHUDView>?

    private override init() {
        super.init()
    }

    func start() {
        guard statusItem == nil else { return }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            if let image = NSImage(named: "MenuBarIcon") {
                image.isTemplate = true
                button.image = image
            } else {
                button.title = "DT"
            }
            button.toolTip = "DeskTodo"
            button.target = self
            button.action = #selector(handleStatusButtonClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])

            let overlay = TrackingOverlayNSView(frame: button.bounds)
            overlay.autoresizingMask = [.width, .height]
            overlay.onMouseEntered = { [weak self] in
                Task { @MainActor in
                    self?.showHoverHUD()
                }
            }
            overlay.onMouseExited = { [weak self] in
                Task { @MainActor in
                    self?.hideHoverHUD()
                }
            }
            button.addSubview(overlay)
            self.trackingOverlay = overlay
        }

        self.statusItem = item
        setupHUDPanel()
    }

    private func setupHUDPanel() {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 260, height: 52),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hasShadow = false
        panel.isOpaque = true
        panel.backgroundColor = BrutalistTheme.backgroundNS
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false

        let hostingView = NSHostingView(rootView: MenuBarHoverHUDView())
        hostingView.wantsLayer = true
        hostingView.layer?.cornerRadius = 0
        hostingView.layer?.masksToBounds = true
        panel.contentView = hostingView

        self.hudPanel = panel
        self.hudHostingView = hostingView
    }

    private func showHoverHUD() {
        guard let button = statusItem?.button,
              let buttonWindow = button.window,
              let panel = hudPanel,
              let hostingView = hudHostingView else { return }

        hostingView.rootView = MenuBarHoverHUDView()
        hostingView.layoutSubtreeIfNeeded()
        let fitting = hostingView.fittingSize
        let hudWidth = max(200, min(320, ceil(fitting.width)))
        let hudHeight = max(36, ceil(fitting.height))

        let buttonRectInWindow = button.convert(button.bounds, to: nil)
        let buttonScreenRect = buttonWindow.convertToScreen(buttonRectInWindow)
        let screen = buttonWindow.screen ?? NSScreen.screens.first(where: { $0.frame.contains(buttonScreenRect.origin) }) ?? NSScreen.main
        let screenFrame = screen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        var originX = buttonScreenRect.midX - (hudWidth / 2)
        originX = max(screenFrame.minX + 8, min(screenFrame.maxX - hudWidth - 8, originX))
        let originY = buttonScreenRect.minY - hudHeight - 4

        panel.setFrame(NSRect(x: originX, y: originY, width: hudWidth, height: hudHeight), display: true)
        panel.orderFrontRegardless()
    }

    private func hideHoverHUD() {
        hudPanel?.orderOut(nil)
    }

    @objc private func handleStatusButtonClick(_ sender: NSStatusBarButton) {
        hideHoverHUD()
        let event = NSApp.currentEvent
        let isRightClick = (event?.type == .rightMouseUp) || (event?.modifierFlags.contains(.control) == true)

        if isRightClick {
            presentContextMenu()
        } else {
            DesktopWidgetController.shared.toggleVisibility()
        }
    }

    private func presentContextMenu() {
        guard let statusItem else { return }
        let menu = NSMenu()
        menu.delegate = self

        let toggleTitle = DesktopWidgetController.shared.isVisible
            ? "Hide Desktop Widget"
            : "Show Desktop Widget"
        let toggleItem = NSMenuItem(title: toggleTitle, action: #selector(menuToggleWidget), keyEquivalent: "")
        toggleItem.target = self
        menu.addItem(toggleItem)

        let snapItem = NSMenuItem(title: "Snap to Top-Right", action: #selector(menuSnapTopRight), keyEquivalent: "")
        snapItem.target = self
        menu.addItem(snapItem)

        menu.addItem(NSMenuItem.separator())

        let loginItem = NSMenuItem(title: "Launch at Login", action: #selector(menuToggleLaunchAtLogin), keyEquivalent: "")
        loginItem.target = self
        loginItem.state = (SMAppService.mainApp.status == .enabled) ? .on : .off
        menu.addItem(loginItem)

        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(title: "Quit DeskTodo", action: #selector(menuQuitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func menuToggleWidget() {
        DesktopWidgetController.shared.toggleVisibility()
    }

    @objc private func menuSnapTopRight() {
        if !DesktopWidgetController.shared.isVisible {
            DesktopWidgetController.shared.show()
        } else {
            DesktopWidgetController.shared.snapToTopRight()
        }
    }

    @objc private func menuToggleLaunchAtLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            NSLog("DeskTodo failed to update Launch at Login: \(error.localizedDescription)")
        }
    }

    @objc private func menuQuitApp() {
        NSApplication.shared.terminate(nil)
    }
}

private struct MenuBarHoverHUDView: View {
    private let store = TodoStore.shared

    var body: some View {
        let nextTask = store.firstIncompleteTodayTask
        let tag = nextTask.flatMap { store.tag(for: $0.tagID) }

        VStack(alignment: .leading, spacing: 6) {
            Text("TODAY · NEXT")
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(BrutalistTheme.muted)

            if let nextTask {
                HStack(alignment: .top, spacing: 10) {
                    if let tag {
                        TagChipView(tag: tag)
                            .fixedSize()
                    }

                    Text(nextTask.title)
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundStyle(BrutalistTheme.foreground)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text("ALL TASKS DONE")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(BrutalistTheme.foreground)
            }
        }
        .padding(10)
        .frame(minWidth: 200, maxWidth: 320, alignment: .leading)
        .background(BrutalistTheme.background)
        .overlay(
            Rectangle()
                .strokeBorder(BrutalistTheme.foreground, lineWidth: BrutalistTheme.borderWidth)
        )
        .clipShape(Rectangle())
    }
}
