import AppKit
import Testing
@testable import LumaSwayCore

/// The candidate panel can become key while a Chinese input method is composing.
@MainActor private final class ShortcutWindow: NSWindow {
    var main = true
    var key = true
    var responder: NSResponder?
    override var isMainWindow: Bool { main }
    override var isKeyWindow: Bool { key }
    override var firstResponder: NSResponder? { responder }
}

@Test @MainActor func studioShortcutsYieldToEditorsAndInputMethodPanels() {
    _ = NSApplication.shared
    let window = ShortcutWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
    window.responder = NSView()
    #expect(StudioShortcutScope.acceptsKeys(in: window))
    window.responder = NSTextField()
    #expect(!StudioShortcutScope.acceptsKeys(in: window))
    window.responder = NSTextView()
    #expect(!StudioShortcutScope.acceptsKeys(in: window))
    window.responder = NSView()
    window.main = false
    #expect(!StudioShortcutScope.acceptsKeys(in: window))
    window.main = true
    window.key = false
    #expect(!StudioShortcutScope.acceptsKeys(in: window))
}
