import CLumaSway
import CoreImage
import Foundation

typealias ImportTiming = @Sendable (String, Duration) -> Void

/// Rust calls the renderer synchronously. Keep the image and its context alive until it returns.
private final class FrameRenderer {
    let job: ApplePhotoSource.LinearRenderJob
    let timing: ImportTiming?
    let started = ContinuousClock.now
    var renderedAt: ContinuousClock.Instant?

    init(image: CIImage, timing: ImportTiming?) throws {
        self.timing = timing
        do {
            job = try ApplePhotoSource.LinearRenderJob(image: image)
        } catch {
            #if os(iOS)
            throw BridgeError.imageConversionFailed
            #else
            throw error
            #endif
        }
    }

    static let callback: LumaSwayRenderLinearFrame = { context, pixels, count in
        guard let context, let pixels else { return false }
        #if os(iOS)
        guard !Task.isCancelled else { return false }
        #endif
        let renderer = Unmanaged<FrameRenderer>.fromOpaque(context).takeUnretainedValue()
        let job = renderer.job
        guard count == Int(job.bounds.width) * Int(job.bounds.height) * 4 else { return false }
        job.render(into: pixels)
        let now = ContinuousClock.now
        renderer.renderedAt = now
        renderer.timing?("apple-linear-pixels", renderer.started.duration(to: now))
        #if os(iOS)
        return !Task.isCancelled
        #else
        return true
        #endif
    }
}

extension RustSession {
    static func openAppleImage(_ image: CIImage, sourceKind: UInt32, projectDir: URL,
                               originalToImport: URL?, recordTiming: ImportTiming? = nil) throws -> RustSession {
        let renderer = try FrameRenderer(image: image, timing: recordTiming)
        let bounds = renderer.job.bounds
        let session = try withExtendedLifetime(renderer) {
            try openPlatformRendered(
                projectDir: projectDir, originalToImport: originalToImport,
                width: UInt32(bounds.width), height: UInt32(bounds.height), sourceKind: sourceKind,
                context: Unmanaged.passUnretained(renderer).toOpaque(), render: FrameRenderer.callback
            )
        }
        if let renderedAt = renderer.renderedAt {
            recordTiming?("open-rust-session", renderedAt.duration(to: .now))
        }
        return session
    }
}
