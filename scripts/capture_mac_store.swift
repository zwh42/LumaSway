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
        window.makeKeyAndOrderFront(nil)
        vm.loadBuiltInDemo()
        for _ in 0..<120 {
            if vm.isEditing && vm.canvas.renderedImage != nil { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        guard vm.isEditing, vm.inspect?.originalPath.hasSuffix("rainy-street.jpg") == true,
              vm.canvas.renderedImage != nil else { throw Problem.missingContent }
        try await Task.sleep(for: .milliseconds(250))
        if let content = window.contentView { widenInspector(content) }

        vm.selectTool(.basic)
        vm.histogramExpanded = true
        vm.commitScalarChange(id: "light.exposure", value: 0.15)
        vm.commitScalarChange(id: "light.shadows", value: 12)
        vm.commitScalarChange(id: "light.highlights", value: -24)
        vm.commitScalarChange(id: "color.vibrance", value: 15)
        try await shot(window, folder, "01-darkroom")

        vm.selectTool(.presets)
        vm.histogramExpanded = false
        guard let preset = vm.presets.first(where: { $0.id == "platinum-print" }) else {
            throw Problem.missingContent
        }
        vm.stagePresetIntoAgent(preset)
        guard let id = vm.activeTurnId else { throw Problem.missingContent }
        vm.showSplitCompare = true
        try await shot(window, folder, "02-presets")

        vm.discardTurn(id: id)
        vm.showSplitCompare = false
        vm.histogramExpanded = true
        UserDefaults.standard.set("light", forKey: "studioAppearance")
        vm.selectTool(.curves)
        vm.commitCurve(channel: .master, points: [[0, 0], [0.25, 0.19], [0.5, 0.51], [0.76, 0.83], [1, 1]])
        try await shot(window, folder, "03-curves")

        vm.selectTool(.color)
        vm.histogramExpanded = false
        vm.commitColorGradingWheel(zone: .shadows, hue: 210, sat: 20)
        try await shot(window, folder, "04-color")
    }

    // Use the full 412 pt width available by dragging the native splitter.
    private func widenInspector(_ view: NSView) {
        if let split = view as? NSSplitView, split.isVertical, split.arrangedSubviews.count == 2 {
            split.setPosition(split.bounds.width - split.dividerThickness - 412, ofDividerAt: 0)
            return
        }
        view.subviews.forEach { widenInspector($0) }
    }

    private func shot(_ window: NSWindow, _ folder: URL, _ name: String) async throws {
        // Allow the preview, preset thumbnails and transient banners to settle.
        try await Task.sleep(for: .seconds(3))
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
