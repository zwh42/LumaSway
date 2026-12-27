import LumaSwayCore
import ScreenCaptureKit
import SwiftUI

// Run from capture_mac_store.sh. The host supplies the real store views with
// the built-in demo and drives the same public editing actions as the toolbar.
@main
struct StoreCapture: App {
    @State private var vm = EditorViewModel()
    @State private var started = false

    var body: some Scene {
        WindowGroup(vm.strings.darkroomTitle) {
            MainWorkspaceView(vm: vm)
                .navigationTitle(vm.hasProject && !vm.showHome ? vm.strings.darkroomTitle : vm.strings.photoLibrary)
                .frame(minWidth: 880, minHeight: 580)
                .task {
                    guard !started else { return }
                    started = true
                    do {
                        try await capture()
                        exit(EXIT_SUCCESS)
                    } catch {
                        print("Capture failed:", error)
                        exit(EXIT_FAILURE)
                    }
                }
        }
        .windowStyle(.automatic)
        .defaultSize(width: 1220, height: 770)
    }

    enum Problem: Error { case noWindow, invalidFrame, missingContent, captureFailed }

    private func capture() async throws {
        guard let output = ProcessInfo.processInfo.environment["LUMASWAY_CAPTURE_DIR"] else {
            throw Problem.captureFailed
        }
        let folder = URL(fileURLWithPath: output, isDirectory: true)
        UserDefaults.standard.set("dark", forKey: "studioAppearance")
        vm.language = folder.lastPathComponent == "zh-Hans" ? .zhCN : .en
        try await Task.sleep(for: .milliseconds(500))
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) else {
            throw Problem.noWindow
        }
        window.setFrame(CGRect(origin: window.frame.origin, size: CGSize(width: 1440, height: 900)), display: true)
        window.center()
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        vm.loadBuiltInDemo()
        for _ in 0..<120 {
            if vm.isEditing && vm.canvas.renderedImage != nil { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        guard vm.isEditing, vm.inspect?.originalPath.hasSuffix("rainy-street.jpg") == true,
              vm.canvas.renderedImage != nil else { throw Problem.missingContent }
        try await Task.sleep(for: .milliseconds(250))
        if let content = window.contentView { resizeInspector(content, width: 412) }

        vm.selectTool(.basic)
        vm.histogramExpanded = true
        vm.commitScalarChange(id: "light.exposure", value: 0.15)
        vm.commitScalarChange(id: "light.shadows", value: 12)
        vm.commitScalarChange(id: "light.highlights", value: -24)
        vm.commitScalarChange(id: "color.vibrance", value: 15)
        try await shot(window, folder, "01-darkroom")

        if let content = window.contentView { resizeInspector(content, width: 370) }
        vm.selectTool(.presets)
        vm.histogramExpanded = false
        guard let preset = vm.presets.first(where: { $0.id == "platinum-print" }) else {
            throw Problem.missingContent
        }
        vm.stagePresetIntoAgent(preset)
        guard let id = vm.activeTurnId else { throw Problem.missingContent }
        vm.showSplitCompare = true
        try await Task.sleep(for: .seconds(2))
        guard let content = window.contentView, scrollInspector(in: content, gallery: true) else {
            throw Problem.missingContent
        }
        try await shot(window, folder, "02-presets")

        vm.discardTurn(id: id)
        vm.showSplitCompare = false
        if let content = window.contentView { resizeInspector(content, width: 412) }
        vm.histogramExpanded = true
        UserDefaults.standard.set("light", forKey: "studioAppearance")
        vm.selectTool(.curves)
        vm.commitCurve(channel: .master, points: [[0, 0], [0.25, 0.19], [0.5, 0.51], [0.76, 0.83], [1, 1]])
        try await shot(window, folder, "03-curves")

        vm.selectTool(.color)
        vm.histogramExpanded = false
        vm.commitColorGradingWheel(zone: .shadows, hue: 210, sat: 20)
        try await Task.sleep(for: .milliseconds(900))
        guard let content = window.contentView, scrollInspector(in: content, gallery: false) else {
            throw Problem.missingContent
        }
        try await shot(window, folder, "04-color")
    }

    // Use the native splitter to fit more contact-sheet rows in the gallery.
    private func resizeInspector(_ view: NSView, width: CGFloat) {
        if let split = view as? NSSplitView, split.isVertical, split.arrangedSubviews.count == 2 {
            split.setPosition(split.bounds.width - split.dividerThickness - width, ofDividerAt: 0)
            return
        }
        view.subviews.forEach { resizeInspector($0, width: width) }
    }

    // Scroll the inspector just as a user would, without moving the photo canvas.
    private func scrollInspector(in view: NSView, gallery: Bool) -> Bool {
        if let scroll = view as? NSScrollView, let document = scroll.documentView,
           let width = scroll.window?.contentView?.bounds.width,
           scroll.convert(scroll.bounds, to: nil).midX > width / 2,
           scroll.contentView.bounds.height > 200,
           document.bounds.height > scroll.contentView.bounds.height {
            // At 370 pt, move the clipped first pair of monochrome looks fully into view.
            let topRow = scroll.contentView.bounds.minY + (document.isFlipped ? -123 : 123)
            let bottom = document.isFlipped ? document.bounds.maxY - scroll.contentView.bounds.height : 0
            scroll.contentView.scroll(to: NSPoint(x: 0, y: gallery ? topRow : bottom))
            scroll.reflectScrolledClipView(scroll.contentView)
            return true
        }
        return view.subviews.contains { scrollInspector(in: $0, gallery: gallery) }
    }

    private func shot(_ window: NSWindow, _ folder: URL, _ name: String) async throws {
        // The gallery renders visible tiles serially, after the full-size preview.
        try await Task.sleep(for: .seconds(name == "02-presets" ? 15 : 3))
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        try await Task.sleep(for: .milliseconds(300))
        guard vm.errorMessage == nil, vm.statusMessage == nil, vm.canvas.isHiRes, vm.isEditing else {
            throw Problem.missingContent
        }
        let content = try await SCShareableContent.currentProcess
        guard let target = content.windows.first(where: {
            $0.windowID == CGWindowID(window.windowNumber) && $0.owningApplication?.processID == getpid()
        }) else { throw Problem.noWindow }
        guard target.frame.size == CGSize(width: 1440, height: 900) else { throw Problem.invalidFrame }
        let config = SCStreamConfiguration()
        config.width = 1440
        config.height = 900
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        let image = try await SCScreenshotManager.captureImage(
            contentFilter: SCContentFilter(desktopIndependentWindow: target), configuration: config
        )

        // Flatten just the transparent window corners and encode an opaque sRGB PNG.
        guard let dest = CGContext(data: nil, width: 1440, height: 900, bitsPerComponent: 8, bytesPerRow: 0,
                                   space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                   bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw Problem.captureFailed
        }
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        dest.setFillColor((dark ? NSColor.black : NSColor.white).cgColor)
        let rect = CGRect(origin: .zero, size: target.frame.size)
        dest.fill(rect)
        dest.draw(image, in: rect)
        let file = folder.appendingPathComponent(name + ".png")
        guard let pic = dest.makeImage(),
              let writer = CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil) else {
            throw Problem.captureFailed
        }
        CGImageDestinationAddImage(writer, pic, nil)
        guard CGImageDestinationFinalize(writer) else { throw Problem.captureFailed }
        print("Captured", folder.lastPathComponent, name)
    }
}
