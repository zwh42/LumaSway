import CryptoKit
import Foundation
import XCTest
@testable import LumaSway

@MainActor final class CameraImportTests: XCTestCase {
    func testCameraReceiverJPEGUsesExistingImportPipeline() async throws {
        let sample = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        try await transferAndImport(sample, cameraName: "DCIM/100MSDCF/DSC00001.JPG",
                                    extendedPassive: false, expectedClasses: ["raster"])
    }

    func testSonyA7CIIARWTransfersAsOriginal() async throws {
        let sample = URL.documentsDirectory.appending(path: "LumaSway QA/RAW Corpus/arw-sony-a7c2-aps-c.arw")
        guard FileManager.default.fileExists(atPath: sample.path) else {
            throw XCTSkip("Stage the pinned Sony α7C II ARW in the test app’s RAW Corpus.")
        }
        let expected = "002c86d38a16b08a2438780728b4fda8efcc745fa6c26231dad6af67b383b11e"
        XCTAssertEqual(try sha256(sample), expected)
        try await transferAndImport(sample, cameraName: "DSC00001.ARW", extendedPassive: true,
                                    expectedClasses: ["linearRaw", "mosaicRaw"])
    }

    private func transferAndImport(_ source: URL, cameraName: String, extendedPassive: Bool,
                                   expectedClasses: Set<String>) async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let inbox = root.appending(path: "inbox")
        let library = ProjectLibrary(root: root.appending(path: "library"))
        defer { try? FileManager.default.removeItem(at: root) }

        let (stream, events) = AsyncStream.makeStream(of: CameraPhotoReceiver.Event.self)
        let receiver = CameraPhotoReceiver(folder: inbox, host: "127.0.0.1") { events.yield($0) }
        receiver.start()
        do {
            try await verifyTransfer(source, cameraName: cameraName, extendedPassive: extendedPassive,
                                     expectedClasses: expectedClasses, stream: stream, library: library)
        } catch {
            await receiver.stop()
            throw error
        }
        await receiver.stop()
    }

    private func verifyTransfer(_ source: URL, cameraName: String, extendedPassive: Bool,
                                expectedClasses: Set<String>, stream: AsyncStream<CameraPhotoReceiver.Event>,
                                library: ProjectLibrary) async throws {
        var iterator = stream.makeAsyncIterator()
        guard case .listening(let address) = await iterator.next() else { throw ReceiverError.unexpectedEvent }
        let control = try FTPTestClient(port: address.port)
        try control.expect("220")
        try control.send("STOR no-auth.jpg")
        try control.expect("530")
        try control.send("USER camera")
        try control.expect("331")
        try control.send("PASS wrong-password")
        try control.expect("530")
        try control.send("PASS \(address.password)")
        try control.expect("230")
        try control.send("TYPE I")
        try control.expect("200")
        try control.send("CWD /DCIM/100MSDCF")
        try control.expect("250")

        _ = try control.dataChannel(extended: extendedPassive)
        try control.send("STOR unsupported.MP4")
        try control.expect("553")

        let interrupted = try control.dataChannel(extended: extendedPassive)
        try control.send("STOR interrupted.JPG")
        try control.expect("150")
        try interrupted.send("unfinished data")
        try control.send("ABOR")
        try control.expect("226")

        try control.store(source, name: cameraName, extendedPassive: extendedPassive)
        try control.send("RETR \(cameraName)")
        try control.expect("502")
        try control.send("QUIT")
        try control.expect("221")

        guard case .connected(true) = await iterator.next(),
              case .transferring(true) = await iterator.next(),
              case .transferring(false) = await iterator.next(),
              case .transferring(true) = await iterator.next(),
              case .received(let photo) = await iterator.next() else { throw ReceiverError.unexpectedEvent }
        XCTAssertEqual(photo.name, cameraName.split(separator: "/").last.map(String.init))
        XCTAssertEqual(photo.format, extendedPassive ? "RAW" : "JPEG")
        if !extendedPassive { XCTAssertNotNil(photo.thumbnail) }
        XCTAssertEqual(try sha256(photo.file), try sha256(source))
        let inbox = photo.file.deletingLastPathComponent().deletingLastPathComponent()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: inbox.path), [photo.id.uuidString])
        XCTAssertTrue(try library.list().isEmpty)

        let project = try await ProjectOpener(library: library).importFile(photo.file, scoped: false)
        let inspection = project.inspection.project
        XCTAssertTrue(expectedClasses.contains(inspection.classification), inspection.classification)
        XCTAssertEqual(try sha256(project.project.directory.appending(path: inspection.originalPath)), try sha256(source))
        XCTAssertEqual(try library.list().map(\.id), [project.project.id])
        print("CAMERA IMPORT \(photo.format) \(inspection.classification) \(inspection.width)x\(inspection.height)")
    }

    private func sha256(_ url: URL) throws -> String {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var hash = SHA256()
        while let data = try file.read(upToCount: 1024 * 1024), !data.isEmpty {
            hash.update(data: data)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private enum ReceiverError: Error {
        case unexpectedEvent
    }
}
