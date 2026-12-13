import AppKit
import Observation
import SwiftUI

final class DesktopWidgetWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@Observable
@MainActor
final class DesktopWidgetController: NSObject, NSWindowDelegate {
    static let shared = DesktopWidgetController()

    private(set) var isVisible: Bool = false
    private var window: DesktopWidgetWindow?
    private var screenObserver: NSObjectProtocol?
    private var isAdjustingFrame = false

    private let topInset: CGFloat = 12
    private let rightInset: CGFloat = 12
    private let minWidgetWidth: CGFloat = 280
    private let maxWidgetWidth: CGFloat = 720
    private let minVisibleRows: Int = 4
    private let maxWidgetHeight: CGFloat = 1041 // 153 + 24 * 37

    private override init() {
        super.init()
    }

    func start() {
        if window == nil {
            createWindow()
        }
        show()

        if screenObserver == nil {
            screenObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.snapToTopRight()
                }
            }
        }
    }

    func toggleVisibility() {
        if isVisible {
            hide()
        } else {
            show()
        }
    }

    func show() {
        if window == nil {
            createWindow()
        }
        guard let window else { return }
        snapToTopRight()
        window.orderFront(nil)
        isVisible = true
    }

    func hide() {
        window?.orderOut(nil)
        isVisible = false
    }

    func snapToTopRight() {
        guard let window else { return }
        let store = TodoStore.shared
        let maxHeight = maxAllowedHeightForScreen()
        let snappedWidth = max(minWidgetWidth, min(maxWidgetWidth, CGFloat(store.windowWidth)))
        let snappedHeight = BrutalistLayout.quantizedHeight(
            for: CGFloat(store.windowHeight),
            taskRowBottomOffsets: store.taskRowBottomOffsets,
            minRows: minVisibleRows,
            maxAvailableHeight: maxHeight
        )
        let size = NSSize(width: snappedWidth, height: snappedHeight)
        let anchor = topRightAnchorPoint()
        let frame = NSRect(
            x: anchor.x - size.width,
            y: anchor.y - size.height,
            width: size.width,
            height: size.height
        )
        isAdjustingFrame = true
        window.setFrame(frame, display: true)
        isAdjustingFrame = false
    }

    func resnapHeightForContentChange() {
        guard let window, !window.inLiveResize else { return }
        let store = TodoStore.shared
        let maxHeight = maxAllowedHeightForScreen()
        let currentHeight = window.frame.height
        let quantized = BrutalistLayout.quantizedHeight(
            for: currentHeight,
            taskRowBottomOffsets: store.taskRowBottomOffsets,
            minRows: minVisibleRows,
            maxAvailableHeight: maxHeight
        )
        guard abs(quantized - currentHeight) > 0.5 else { return }
        let anchor = topRightAnchorPoint()
        let newFrame = NSRect(
            x: anchor.x - window.frame.width,
            y: anchor.y - quantized,
            width: window.frame.width,
            height: quantized
        )
        isAdjustingFrame = true
        window.setFrame(newFrame, display: true)
        isAdjustingFrame = false
        store.updateWindowSize(width: Double(newFrame.width), height: Double(newFrame.height))
    }

    private func createWindow() {
        let store = TodoStore.shared
        let maxHeight = maxAllowedHeightForScreen()
        let initialWidth = max(minWidgetWidth, min(maxWidgetWidth, CGFloat(store.windowWidth)))
        let initialHeight = BrutalistLayout.quantizedHeight(
            for: CGFloat(store.windowHeight),
            taskRowBottomOffsets: store.taskRowBottomOffsets,
            minRows: minVisibleRows,
            maxAvailableHeight: maxHeight
        )
        let initialSize = NSSize(width: initialWidth, height: initialHeight)
        let anchor = topRightAnchorPoint()
        let initialRect = NSRect(
            x: anchor.x - initialSize.width,
            y: anchor.y - initialSize.height,
            width: initialSize.width,
            height: initialSize.height
        )

        let widgetWindow = DesktopWidgetWindow(
            contentRect: initialRect,
            styleMask: [.borderless, .resizable],
            backing: .buffered,
            defer: false
        )

        let desktopLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        widgetWindow.level = desktopLevel
        widgetWindow.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        widgetWindow.isMovable = false
        widgetWindow.isMovableByWindowBackground = false
        widgetWindow.hasShadow = false
        widgetWindow.isOpaque = true
        widgetWindow.backgroundColor = BrutalistTheme.backgroundNS
        widgetWindow.minSize = NSSize(
            width: minWidgetWidth,
            height: BrutalistLayout.quantizedHeight(
                for: 0,
                taskRowBottomOffsets: [],
                minRows: minVisibleRows,
                maxAvailableHeight: maxHeight
            )
        )
        widgetWindow.maxSize = NSSize(width: maxWidgetWidth, height: maxHeight)
        widgetWindow.isReleasedWhenClosed = false
        widgetWindow.delegate = self

        let hostingView = NSHostingView(rootView: ContentView())
        hostingView.wantsLayer = true
        hostingView.layer?.cornerRadius = 0
        hostingView.layer?.masksToBounds = true
        widgetWindow.contentView = hostingView

        self.window = widgetWindow
    }

    private func topRightAnchorPoint() -> NSPoint {
        let screen = NSScreen.screens.first ?? NSScreen.main
        guard let visibleFrame = screen?.visibleFrame else {
            return NSPoint(x: 1200, y: 800)
        }
        return NSPoint(
            x: visibleFrame.maxX - rightInset,
            y: visibleFrame.maxY - topInset
        )
    }

    private func maxAllowedHeightForScreen() -> CGFloat {
        let screen = NSScreen.screens.first ?? NSScreen.main
        let visibleHeight = screen?.visibleFrame.height ?? maxWidgetHeight
        return min(maxWidgetHeight, max(300, visibleHeight - (topInset * 2)))
    }

    // MARK: - NSWindowDelegate

    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        let clampedWidth = max(minWidgetWidth, min(maxWidgetWidth, frameSize.width))
        let snappedHeight = BrutalistLayout.quantizedHeight(
            for: frameSize.height,
            taskRowBottomOffsets: TodoStore.shared.taskRowBottomOffsets,
            minRows: minVisibleRows,
            maxAvailableHeight: maxAllowedHeightForScreen()
        )
        return NSSize(width: clampedWidth, height: snappedHeight)
    }

    func windowDidResize(_ notification: Notification) {
        guard !isAdjustingFrame, let window else { return }
        let anchor = topRightAnchorPoint()
        let size = window.frame.size
        let expectedOrigin = NSPoint(x: anchor.x - size.width, y: anchor.y - size.height)

        if abs(window.frame.origin.x - expectedOrigin.x) > 0.5 ||
           abs(window.frame.origin.y - expectedOrigin.y) > 0.5 {
            isAdjustingFrame = true
            window.setFrameOrigin(expectedOrigin)
            isAdjustingFrame = false
        }
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        guard let window else { return }
        let size = window.frame.size
        TodoStore.shared.updateWindowSize(width: Double(size.width), height: Double(size.height))
        snapToTopRight()
    }

    func windowDidMove(_ notification: Notification) {
        guard !isAdjustingFrame, let window else { return }
        let anchor = topRightAnchorPoint()
        let size = window.frame.size
        let expectedOrigin = NSPoint(x: anchor.x - size.width, y: anchor.y - size.height)
        if abs(window.frame.origin.x - expectedOrigin.x) > 0.5 ||
           abs(window.frame.origin.y - expectedOrigin.y) > 0.5 {
            isAdjustingFrame = true
            window.setFrameOrigin(expectedOrigin)
            isAdjustingFrame = false
        }
    }
}
