import CryptoKit
import Foundation
import os
import UIKit
import XCTest
@testable import LumaSway

@MainActor final class CameraImportTests: XCTestCase {
    func testSonyCameraImportPerformance() async throws {
        let samples = [
            ("arw-sony-a7c2-aps-c.arw", "002c86d38a16b08a2438780728b4fda8efcc745fa6c26231dad6af67b383b11e"),
            ("arw-sony-a7m4-lossless-m.arw", "d453005714327addd75bcb99c1c6223173dc92f2a59542d82e6761ef0e0e7571")
        ]
        let corpus = URL.documentsDirectory.appending(path: "LumaSway QA/RAW Corpus")
        guard samples.allSatisfy({ FileManager.default.fileExists(atPath: corpus.appending(path: $0.0).path) }) else {
            throw XCTSkip("Stage both pinned Sony ARW files in the RAW corpus.")
        }
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = ProjectLibrary(root: root.appending(path: "library"))
        let opener = ProjectOpener(library: library)
        let (stream, events) = AsyncStream.makeStream(of: CameraPhotoReceiver.Event.self)
        let receiver = CameraPhotoReceiver(folder: root.appending(path: "inbox"), host: "127.0.0.1") { events.yield($0) }
        receiver.start()
        do {
            var iterator = stream.makeAsyncIterator()
            guard case .listening(let address) = await iterator.next() else { throw ReceiverError.unexpectedEvent }
            let client = try FTPTestClient(port: address.port)
            try client.expect("220")
            try client.signIn(username: CameraTransferAddress.username, password: address.password)
            for (filename, digest) in samples {
                let source = corpus.appending(path: filename)
                XCTAssertEqual(try sha256(source), digest)
                var preparedImports: [Duration] = []
                var eagerImports: [Duration] = []
                for run in 0...5 {
                    let start = ContinuousClock.now
                    try client.store(source, name: "\(run)-\(filename)", extendedPassive: true)
                    let acknowledged = ContinuousClock.now
                    var receipt: ReceivedCameraPhoto?
                    while let event = await iterator.next() {
                        if case .received(let photo) = event { receipt = photo; break }
                    }
                    let photo = try XCTUnwrap(receipt)
                    let received = ContinuousClock.now
                    let staged = await photo.preparation?.value
                    let ready = ContinuousClock.now
                    XCTAssertNotNil(staged)
                    var added: MobileProject?
                    let failures = await LocalPhotoBatch.run([.camera(photo)], opener: opener,
                                                             isCurrent: { true }) { _, project in added = project }
                    let published = ContinuousClock.now
                    XCTAssertTrue(failures.isEmpty)
                    let project = try XCTUnwrap(added)
                    let opened = try await opener.resume(project)
                    let editable = ContinuousClock.now
                    let info = opened.inspection.project
                    XCTAssertEqual(info.classification, "linearRaw")
                    XCTAssertEqual(info.originalSha256, digest)
                    XCTAssertEqual(try sha256(project.directory.appending(path: info.originalPath)), digest)
                    XCTAssertEqual(info.currentRevision, 0)
                    XCTAssertEqual(library.thumbnailRevision(for: project), 0)
                    let milliseconds = { (a: ContinuousClock.Instant, b: ContinuousClock.Instant) in
                        Double(a.duration(to: b) / .microseconds(1)) / 1_000
                    }
                    print("SONY-PERF \(filename) run=\(run) ftp=\(milliseconds(start, acknowledged)) receive=\(milliseconds(start, received)) " +
                          "prepare=\(milliseconds(received, ready)) import=\(milliseconds(ready, published)) open=\(milliseconds(published, editable)) " +
                          "toLibrary=\(milliseconds(start, published)) toEditor=\(milliseconds(start, editable))")
                    try await opener.remove(project)
                    // The ordinary file-import path still builds the full session. Compare the same receipt
                    // and the same durable project outcome, outside the FTP-to-editor measurement.
                    let referenceStart = ContinuousClock.now
                    let eager = try await opener.importIntoLibrary(photo.file, scoped: false)
                    let referenceTime = referenceStart.duration(to: .now)
                    try await opener.remove(eager)
                    if run > 0 {
                        preparedImports.append(ready.duration(to: published))
                        eagerImports.append(referenceTime)
                    }
                    try FileManager.default.removeItem(at: photo.file.deletingLastPathComponent())
                }
                let speedup = eagerImports.sorted()[2] / preparedImports.sorted()[2]
                print("SONY-PREPARED-P50 \(filename) eager/prepared=\(speedup)")
                XCTAssertGreaterThanOrEqual(speedup, 100, "Prepared camera import versus eager import of the same ARW")
            }
        } catch {
            await receiver.stop()
            throw error
        }
        await receiver.stop()
    }

    func testCameraReceptionRestoresTheOriginalIdleTimerSetting() {
        let application = UIApplication.shared
        let startingSetting = application.isIdleTimerDisabled
        defer { application.isIdleTimerDisabled = startingSetting }

        for existingSetting in [false, true] {
            application.isIdleTimerDisabled = existingSetting
            var screen = CameraTransferScreenWake()
            screen.setTransferActive(false)
            XCTAssertEqual(application.isIdleTimerDisabled, existingSetting)

            screen.setTransferActive(true)
            screen.setTransferActive(true)
            XCTAssertTrue(application.isIdleTimerDisabled)

            screen.setTransferActive(false)
            screen.setTransferActive(false)
            XCTAssertEqual(application.isIdleTimerDisabled, existingSetting)
        }
    }

    func testCameraReceiverPreservesFinishedPhotosWhenWiFiAddressChanges() async throws {
        let jpeg = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let raw = URL.documentsDirectory.appending(path: "LumaSway QA/RAW Corpus/arw-sony-a7c2-aps-c.arw")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: raw.path), "Stage the pinned Sony α7C II ARW.")
        let inbox = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: inbox) }
        let (stream, events) = AsyncStream.makeStream(of: CameraPhotoReceiver.Event.self)
        let (observations, started) = AsyncStream.makeStream(of: (@Sendable (String?) -> Void).self)
        let cancellations = OSAllocatedUnfairLock(initialState: 0)
        let receiver = CameraPhotoReceiver(folder: inbox, observeWiFi: { queue, update in
            started.yield { host in queue.async { update(host) } }
            return { cancellations.withLock { $0 += 1 } }
        }) { events.yield($0) }
        let timeout = Task {
            do { try await Task.sleep(for: .seconds(30)) } catch { return }
            events.finish()
            started.finish()
        }
        defer { timeout.cancel() }

        var wifi = observations.makeAsyncIterator()
        var received = stream.makeAsyncIterator()
        let host = "127.0.0.1"
        let rawName = "DSC00001.ARW"
        do {
            receiver.start()
            let unavailable = await wifi.next()
            try XCTUnwrap(unavailable)(nil)
            guard case .failed(.needsWiFi) = await received.next() else { throw ReceiverError.unexpectedEvent }
            XCTAssertEqual(cancellations.withLock { $0 }, 1)

            receiver.start()
            let selectedWiFi = await wifi.next()
            let changeAddress = try XCTUnwrap(selectedWiFi)
            changeAddress(host)
            guard case .listening(let address) = await received.next() else { throw ReceiverError.unexpectedEvent }
            XCTAssertEqual(address.host, host)
            changeAddress(host)
            let camera = try FTPTestClient(port: address.port)
            try camera.expect("220")
            try camera.signIn(username: CameraTransferAddress.username, password: address.password)
            try camera.store(jpeg, name: "DSC00001.JPG", extendedPassive: false)
            let data = try camera.dataChannel(extended: true)
            try camera.send("STOR \(rawName)")
            try camera.expect("150")
            let source = try FileHandle(forReadingFrom: raw)
            defer { try? source.close() }
            let prefix = try XCTUnwrap(source.read(upToCount: 16_384))
            try data.sendBytes(prefix)

            var jpegReceipt: ReceivedCameraPhoto?
            var receivedPrefix = false
            while let event = await received.next() {
                if case .received(let photo) = event { jpegReceipt = photo }
                if case .transfer(.receiving(let name, let bytes)) = event, name == rawName, bytes == prefix.count {
                    receivedPrefix = true
                    break
                }
            }
            XCTAssertTrue(receivedPrefix)
            let jpegPhoto = try XCTUnwrap(jpegReceipt)
            changeAddress("127.0.0.2")
            guard case .transfer(.interrupted(let failed, _)) = await received.next(), failed == rawName,
                  case .connected(false) = await received.next(),
                  case .failed(.wifiAddressChanged) = await received.next() else {
                throw ReceiverError.unexpectedEvent
            }
            XCTAssertEqual(cancellations.withLock { $0 }, 2)
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: inbox.path), [jpegPhoto.id.uuidString])
            XCTAssertEqual(try sha256(jpegPhoto.file), try sha256(jpeg))

            receiver.start()
            let recovered = await wifi.next()
            changeAddress(nil)
            try XCTUnwrap(recovered)(host)
            guard case .listening(let retry) = await received.next() else { throw ReceiverError.unexpectedEvent }
            let retryCamera = try FTPTestClient(port: retry.port)
            try retryCamera.expect("220")
            try retryCamera.signIn(username: CameraTransferAddress.username, password: retry.password)
            try retryCamera.store(jpeg, name: "DSC00001.JPG", extendedPassive: true)
            try retryCamera.store(raw, name: rawName, extendedPassive: true)
            try retryCamera.send("QUIT")
            try retryCamera.expect("221")

            var retried: [ReceivedCameraPhoto] = []
            retryEvents: while let event = await received.next() {
                switch event {
                case .received(let photo): retried.append(photo)
                case .connected(false): break retryEvents
                case .failed: throw ReceiverError.unexpectedEvent
                default: break
                }
            }
            XCTAssertEqual(retried.map(\.name), [rawName])
            let rawPhoto = try XCTUnwrap(retried.first)
            XCTAssertEqual(try sha256(rawPhoto.file), try sha256(raw))
            let library = ProjectLibrary(root: inbox.appending(path: "library"))
            let imported = try library.createLibraryItem(from: rawPhoto.file)
            let original = imported.project.directory.appending(path: imported.info.originalPath)
            XCTAssertEqual(try sha256(original), try sha256(raw))
            print("CAMERA Wi-Fi change kept the JPEG, interrupted the unfinished RAW, and verified the retried original")
        } catch {
            await receiver.stop()
            throw error
        }
        await receiver.stop()
        XCTAssertEqual(cancellations.withLock { $0 }, 3)
    }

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

    func testActiveCameraTransfersPreserveRAWAndJPEG() async throws {
        let jpeg = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let raw = URL.documentsDirectory.appending(path: "LumaSway QA/RAW Corpus/arw-sony-a7c2-aps-c.arw")
        try XCTSkipUnless(FileManager.default.isReadableFile(atPath: raw.path), "Stage the pinned Sony ARW.")
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = ProjectLibrary(root: root.appending(path: "library"))
        let (stream, events) = AsyncStream.makeStream(of: CameraPhotoReceiver.Event.self)
        let receiver = CameraPhotoReceiver(folder: root.appending(path: "inbox"), host: "127.0.0.1") {
            events.yield($0)
        }
        receiver.start()
        let photos: [ReceivedCameraPhoto]
        do {
            var iterator = stream.makeAsyncIterator()
            guard case .listening(let address) = await iterator.next() else { throw ReceiverError.unexpectedEvent }
            let client = try FTPTestClient(port: address.port, timeout: 15)
            try client.expect("220")
            try client.send("PORT 127,0,0,1,160,1")
            try client.expect("530")
            try client.signIn(username: CameraTransferAddress.username, password: address.password)
            for (command, code) in [("PORT 127,0,0,2,160,1", "504"), ("PORT 127,0,0,1,0,21", "504"),
                                    ("PORT 127,0,0,1,256,1", "501"), ("EPRT |2|::1|40961|", "522"),
                                    ("EPRT |1|127.0.0.2|40961|", "504"), ("EPRT |1|127.0.0.1|+40961|", "501")] {
                try client.send(command)
                try client.expect(code)
            }
            try client.send("STOR rejected.JPG")
            try client.expect("425")

            try client.expectUnavailableActiveUpload(name: "UNAVAILABLE.JPG")
            XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: root.appending(path: "inbox").path).isEmpty)
            try client.storeActive(jpeg, name: "DCIM/100MSDCF/ACTIVE.JPG", extended: false)
            try client.send("STOR stale-port.JPG")
            try client.expect("425")
            try client.storeActive(raw, name: "ACTIVE.ARW", extended: true)
            try client.send("EPSV ALL")
            try client.expect("200")
            for command in ["PORT 127,0,0,1,160,1", "EPRT |1|127.0.0.1|40961|", "PASV"] {
                try client.send(command)
                try client.expect("501")
            }
            try client.store(jpeg, name: "PASSIVE.JPG", extendedPassive: true)
            try client.send("QUIT")
            try client.expect("221")

            var received: [ReceivedCameraPhoto] = []
            receipts: while let event = await iterator.next() {
                switch event {
                case .received(let photo): received.append(photo)
                case .connected(false): break receipts
                case .failed: throw ReceiverError.unexpectedEvent
                default: break
                }
            }
            photos = received
        } catch {
            await receiver.stop()
            throw error
        }
        await receiver.stop()
        XCTAssertEqual(photos.map(\.name), ["ACTIVE.JPG", "ACTIVE.ARW", "PASSIVE.JPG"])
        XCTAssertTrue(try library.list().isEmpty)
        let opener = ProjectOpener(library: library)
        for photo in photos {
            let isRAW = photo.name.hasSuffix(".ARW")
            let expected = try sha256(isRAW ? raw : jpeg)
            XCTAssertEqual(try sha256(photo.file), expected)
            let opened = try await opener.importFile(photo.file, scoped: false)
            let info = opened.inspection.project
            XCTAssertEqual(info.classification, isRAW ? "linearRaw" : "raster")
            XCTAssertEqual(try sha256(opened.project.directory.appending(path: info.originalPath)), expected)
        }
        XCTAssertEqual(try library.list().count, 3)
    }

    func testTruncatedSonyRAWWithoutDeclaredLengthCanBeResent() async throws {
        let source = URL.documentsDirectory.appending(path: "LumaSway QA/RAW Corpus/arw-sony-a7c2-aps-c.arw")
        guard FileManager.default.fileExists(atPath: source.path) else {
            throw XCTSkip("Stage the pinned Sony α7C II ARW in the test app’s RAW Corpus.")
        }
        let original = try Data(contentsOf: source, options: .mappedIfSafe)
        let prefix = original.prefix(original.count / 2)
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let partial = root.appending(path: "partial.ARW")
        try prefix.write(to: partial)
        XCTAssertNotNil(RawEmbeddedPreview.thumbnail(partial, maxEdge: 192), "The embedded JPEG can survive a truncated RAW.")
        try FileManager.default.removeItem(at: partial)

        let inbox = root.appending(path: "inbox")
        let (stream, events) = AsyncStream.makeStream(of: CameraPhotoReceiver.Event.self)
        let receiver = CameraPhotoReceiver(folder: inbox, host: "127.0.0.1") { events.yield($0) }
        receiver.start()
        do {
            var iterator = stream.makeAsyncIterator()
            guard case .listening(let address) = await iterator.next() else { throw ReceiverError.unexpectedEvent }
            let control = try FTPTestClient(port: address.port)
            try control.expect("220")
            try control.signIn(username: CameraTransferAddress.username, password: address.password)
            let name = "DSC00001.ARW"
            let data = try control.dataChannel(extended: true)
            try control.send("STOR \(name)")
            try control.expect("150")
            try data.sendBytes(prefix)
            data.finishSending()
            try control.expect("426")
            XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: inbox.path).isEmpty)

            try control.store(source, name: name, extendedPassive: true)
            try control.send("QUIT")
            try control.expect("221")
            var failures: [String] = []
            var photos: [ReceivedCameraPhoto] = []
            receipts: while let event = await iterator.next() {
                switch event {
                case .transfer(.interrupted(let name, _)): failures.append(name)
                case .received(let photo): photos.append(photo)
                case .connected(false): break receipts
                default: break
                }
            }
            XCTAssertEqual(failures, [name])
            XCTAssertEqual(photos.map(\.name), [name])
            let photo = try XCTUnwrap(photos.first)
            let pinned = "002c86d38a16b08a2438780728b4fda8efcc745fa6c26231dad6af67b383b11e"
            XCTAssertEqual(try sha256(photo.file), pinned)
            let library = ProjectLibrary(root: root.appending(path: "library"))
            let project = try library.createLibraryItem(from: photo.file)
            XCTAssertEqual(try sha256(project.project.directory.appending(path: project.info.originalPath)), pinned)
        } catch {
            await receiver.stop()
            throw error
        }
        await receiver.stop()
    }

    func testMixedCameraRAWFormatsCanBeReceivedAndReopened() async throws {
        struct Corpus: Decodable {
            struct Sample: Decodable {
                let id: String
                let filename: String
                let sha256: String
            }
            let samples: [Sample]
        }
        let manifest = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "raw-corpus", withExtension: "json"))
        let corpus = try JSONDecoder().decode(Corpus.self, from: Data(contentsOf: manifest))
        let ids: Set<String> = ["canon-r6m2-craw", "nikon-zf-nef-he", "fuji-xt5-raf-xtrans", "olympus-em10iii-orf"]
        let samples = corpus.samples.filter { ids.contains($0.id) }
        XCTAssertEqual(samples.count, ids.count)
        let fixtures = URL.documentsDirectory.appending(path: "LumaSway QA/RAW Corpus")
        let inputs = samples.map { fixtures.appending(path: $0.filename) }
        guard inputs.allSatisfy({ FileManager.default.fileExists(atPath: $0.path) }) else {
            throw XCTSkip("Stage the Canon, Nikon, Fujifilm and Olympus files from the pinned RAW corpus.")
        }

        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = root.appending(path: "inbox")
        let library = ProjectLibrary(root: root.appending(path: "library"))
        let (stream, events) = AsyncStream.makeStream(of: CameraPhotoReceiver.Event.self)
        let receiver = CameraPhotoReceiver(folder: inbox, host: "127.0.0.1") { events.yield($0) }
        receiver.start()
        do {
            var iterator = stream.makeAsyncIterator()
            guard case .listening(let address) = await iterator.next() else { throw ReceiverError.unexpectedEvent }
            let client = try FTPTestClient(port: address.port)
            try client.expect("220")
            try client.signIn(username: CameraTransferAddress.username, password: address.password)
            for (index, input) in inputs.enumerated() {
                let extended = index.isMultiple(of: 2)
                let bytes = try Data(contentsOf: input, options: .alwaysMapped)
                let partial = try client.dataChannel(extended: extended)
                try client.send("STOR \(input.lastPathComponent)")
                try client.expect("150")
                try partial.sendBytes(bytes.prefix(bytes.count / 2))
                partial.finishSending()
                try client.expect("426")
                try client.storeActive(input, name: input.lastPathComponent, extended: extended)
            }
            try client.send("QUIT")
            try client.expect("221")

            var photos: [ReceivedCameraPhoto] = []
            var incomplete: [String] = []
            receipts: while let event = await iterator.next() {
                switch event {
                case .received(let photo): photos.append(photo)
                case .transfer(.interrupted(let name, _)): incomplete.append(name)
                case .connected(false): break receipts
                case .failed: throw ReceiverError.unexpectedEvent
                default: break
                }
            }
            XCTAssertEqual(photos.map(\.name), samples.map(\.filename))
            XCTAssertEqual(incomplete, samples.map(\.filename))
            XCTAssertTrue(try library.list().isEmpty)
            for (photo, sample) in zip(photos, samples) {
                XCTAssertEqual(photo.format, "RAW")
                let thumbnail = try XCTUnwrap(photo.thumbnail, sample.id)
                XCTAssertLessThanOrEqual(max(thumbnail.image.width, thumbnail.image.height), 192)
                let preview = try XCTUnwrap(photo.preview(), sample.id)
                let previewEdge = max(preview.image.width, preview.image.height)
                if sample.filename.lowercased().hasSuffix(".cr3") {
                    XCTAssertEqual(previewEdge, 3072, sample.id)
                } else {
                    XCTAssertLessThanOrEqual(previewEdge, 1600, sample.id)
                }
                XCTAssertEqual(try sha256(photo.file), sample.sha256)
                let project = try await ProjectOpener(library: library).importCameraPhoto(photo)
                let reopened = try library.open(project: project)
                let info = reopened.inspection.project
                let validClasses: Set<String> = ["linearRaw", "mosaicRaw", "embeddedPreview"]
                XCTAssertTrue(validClasses.contains(info.classification), "\(sample.id): \(info.classification)")
                XCTAssertEqual(try sha256(project.directory.appending(path: info.originalPath)), sample.sha256)
                print("CAMERA RAW \(sample.id) \(info.classification) \(info.width)x\(info.height) \(info.originalSha256)")
            }
            XCTAssertEqual(try library.list().count, samples.count)
        } catch {
            await receiver.stop()
            throw error
        }
        await receiver.stop()
    }

    func testDeclaredLengthRejectsPartialTransferAndKeepsCompletedPhotos() async throws {
        let file = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let size = try XCTUnwrap(file.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        let inbox = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: inbox) }
        let (stream, events) = AsyncStream.makeStream(of: CameraPhotoReceiver.Event.self)
        let receiver = CameraPhotoReceiver(folder: inbox, host: "127.0.0.1") { events.yield($0) }
        receiver.start()
        do {
            var iterator = stream.makeAsyncIterator()
            guard case .listening(let address) = await iterator.next() else { throw ReceiverError.unexpectedEvent }
            let control = try FTPTestClient(port: address.port)
            try control.expect("220")
            try control.signIn(username: CameraTransferAddress.username, password: address.password)

            try control.send("ALLO \(size) R 1024")
            try control.expect("200")
            try control.store(file, name: "first.JPG", extendedPassive: false)

            try control.send("ALLO \(size * 2)")
            try control.expect("200")
            let short = try control.dataChannel(extended: true)
            try control.send("STOR interrupted.ARW")
            try control.expect("150")
            try short.send("partial RAW")
            short.finishSending()
            try control.expect("426")

            try control.send("ALLO 1")
            try control.expect("200")
            let long = try control.dataChannel(extended: false)
            try control.send("STOR too-long.ARW")
            try control.expect("150")
            try long.send("longer than one byte")
            long.finishSending()
            try control.expect("426")

            try control.store(file, name: "retry.JPG", extendedPassive: true)
            try control.send("QUIT")
            try control.expect("221")

            var photos: [ReceivedCameraPhoto] = []
            var interrupted: [String] = []
            receipts: while let event = await iterator.next() {
                switch event {
                case .received(let photo): photos.append(photo)
                case .transfer(.interrupted(let name, let reason)):
                    XCTAssertEqual(reason, .other)
                    interrupted.append(name)
                case .connected(false): break receipts
                default: break
                }
            }
            XCTAssertEqual(photos.map(\.name), ["first.JPG", "retry.JPG"])
            XCTAssertEqual(interrupted, ["interrupted.ARW", "too-long.ARW"])
            let hash = try sha256(file)
            for photo in photos { XCTAssertEqual(try sha256(photo.file), hash) }
            XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: inbox.path)),
                           Set(photos.map { $0.id.uuidString }))
        } catch {
            await receiver.stop()
            throw error
        }
        await receiver.stop()
    }

    func testStorageFailureKeepsCompletedPhotosAndPermitsRawRetry() async throws {
        let jpeg = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let raw = URL.documentsDirectory.appending(path: "LumaSway QA/RAW Corpus/arw-sony-a7c2-aps-c.arw")
        guard FileManager.default.fileExists(atPath: raw.path) else {
            throw XCTSkip("Stage the pinned Sony α7C II ARW in the test app’s RAW Corpus.")
        }
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let inbox = root.appending(path: "camera")
        defer { try? FileManager.default.removeItem(at: root) }
        let (stream, events) = AsyncStream.makeStream(of: CameraPhotoReceiver.Event.self)
        let failNextWrite = OSAllocatedUnfairLock(initialState: false)
        let receiver = CameraPhotoReceiver(folder: inbox, host: "127.0.0.1", writeChunk: { writer, data in
            let shouldFail = failNextWrite.withLock { flag in
                defer { flag = false }
                return flag
            }
            if shouldFail { throw POSIXError(.ENOSPC) }
            try writer.write(contentsOf: data)
        }) { events.yield($0) }
        receiver.start()
        do {
            var iterator = stream.makeAsyncIterator()
            guard case .listening(let address) = await iterator.next() else { throw ReceiverError.unexpectedEvent }
            let control = try FTPTestClient(port: address.port)
            try control.expect("220")
            try control.signIn(username: CameraTransferAddress.username, password: address.password)
            try control.store(jpeg, name: "first.JPG", extendedPassive: false)

            let rawName = "DSC00001.ARW"
            let data = try control.dataChannel(extended: true)
            try control.send("STOR \(rawName)")
            try control.expect("150")
            let rawPrefix = try FileHandle(forReadingFrom: raw)
            defer { try? rawPrefix.close() }
            let prefix = try XCTUnwrap(rawPrefix.read(upToCount: 16_384))
            try data.sendBytes(prefix)
            var firstPhoto: ReceivedCameraPhoto?
            var wrotePrefix = false
            progress: while let event = await iterator.next() {
                switch event {
                case .received(let photo): firstPhoto = photo
                case .transfer(.receiving(let name, let bytes)) where name == rawName && bytes == prefix.count:
                    wrotePrefix = true
                    break progress
                case .transfer(.interrupted), .connected(false), .failed:
                    throw ReceiverError.unexpectedEvent
                default: break
                }
            }
            XCTAssertTrue(wrotePrefix)
            let previouslyReceived = try XCTUnwrap(firstPhoto)
            failNextWrite.withLock { $0 = true }
            try data.sendBytes(try XCTUnwrap(rawPrefix.read(upToCount: 256)))
            try control.expect("452")
            guard case .transfer(.interrupted(let failedName, let reason)) = await iterator.next() else {
                throw ReceiverError.unexpectedEvent
            }
            XCTAssertEqual(failedName, rawName)
            XCTAssertEqual(reason, .notEnoughStorage)
            XCTAssertEqual(CameraPhotoReceiver.FailureReason(CocoaError(.fileWriteOutOfSpace)), .notEnoughStorage)
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: inbox.path), [previouslyReceived.id.uuidString])
            XCTAssertEqual(try sha256(previouslyReceived.file), try sha256(jpeg))

            try control.store(raw, name: rawName, extendedPassive: true)
            try control.send("QUIT")
            try control.expect("221")
            var retriedPhoto: ReceivedCameraPhoto?
            var completed = false
            receipts: while let event = await iterator.next() {
                switch event {
                case .received(let photo): retriedPhoto = photo
                case .transfer(.completed(let name)) where name == rawName: completed = true
                case .connected(false): break receipts
                default: break
                }
            }
            XCTAssertTrue(completed)
            let received = try XCTUnwrap(retriedPhoto)
            let expectedSHA = "002c86d38a16b08a2438780728b4fda8efcc745fa6c26231dad6af67b383b11e"
            XCTAssertEqual(try sha256(received.file), expectedSHA)
            let library = ProjectLibrary(root: root.appending(path: "library"))
            let imported = try library.createLibraryItem(from: received.file)
            XCTAssertEqual(imported.info.originalSha256, expectedSHA)
            XCTAssertEqual(try sha256(imported.project.directory.appending(path: imported.info.originalPath)), expectedSHA)
            XCTAssertEqual(try sha256(previouslyReceived.file), try sha256(jpeg))
        } catch {
            await receiver.stop()
            throw error
        }
        await receiver.stop()
    }

    func testRetransmissionAfterReconnectPreservesUniqueOriginals() async throws {
        let source = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let inbox = folder.appending(path: "inbox")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let revised = folder.appending(path: "revised.jpg")
        var bytes = try Data(contentsOf: source)
        bytes.insert(contentsOf: [0xff, 0xfe, 0, 5, 0x71, 0x61, 0x31], at: 2)
        try bytes.write(to: revised)

        let (stream, events) = AsyncStream.makeStream(of: CameraPhotoReceiver.Event.self)
        let receiver = CameraPhotoReceiver(folder: inbox, host: "127.0.0.1") { events.yield($0) }
        receiver.start()
        do {
            var iterator = stream.makeAsyncIterator()
            guard case .listening(let address) = await iterator.next() else { throw ReceiverError.unexpectedEvent }
            let original = try FTPTestClient(port: address.port)
            try original.expect("220")
            try original.signIn(username: CameraTransferAddress.username, password: address.password)
            let data = try original.dataChannel(extended: false)
            try original.send("STOR IMG.JPG")
            try original.expect("150")
            try data.sendFile(source)
            data.finishSending()
            // Disconnect after the file is on disk without reading the completion reply.
            var photos: [ReceivedCameraPhoto] = []
            while let event = await iterator.next() {
                if case .received(let photo) = event {
                    photos.append(photo)
                    break
                }
            }
            original.finishSending()
            while let event = await iterator.next() {
                if case .connected(false) = event { break }
            }

            let retry = try FTPTestClient(port: address.port)
            try retry.expect("220")
            try retry.signIn(username: CameraTransferAddress.username, password: address.password)
            try retry.store(source, name: "IMG.JPG", extendedPassive: true)
            try retry.store(revised, name: "IMG.JPG", extendedPassive: false)
            try retry.store(source, name: "COPY.JPG", extendedPassive: true)
            try retry.send("QUIT")
            try retry.expect("221")

            receipts: while let event = await iterator.next() {
                switch event {
                case .received(let photo): photos.append(photo)
                case .connected(false): break receipts
                default: break
                }
            }
            XCTAssertEqual(photos.map(\.name), ["IMG.JPG", "IMG.JPG", "COPY.JPG"])
            let sourceHash = try sha256(source)
            XCTAssertEqual(try photos.map { try sha256($0.file) }, [sourceHash, try sha256(revised), sourceHash])
            XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: inbox.path)),
                           Set(photos.map { $0.id.uuidString }))
        } catch {
            await receiver.stop()
            throw error
        }
        await receiver.stop()
    }

    func testPhysicalWiFiReceiverWithExternalSender() async throws {
        guard let ticket = ProcessInfo.processInfo.environment["CAMERA_LAN_TICKET"].flatMap(UUID.init(uuidString:)) else {
            throw XCTSkip("Run the physical Wi-Fi test with the Mac sender.")
        }
        #if targetEnvironment(simulator)
        throw XCTSkip("Use a physical iPhone for the Wi-Fi test.")
        #else
        if ProcessInfo.processInfo.environment["CAMERA_LAN_STAGE_RAW_CORPUS"] == "1" {
            try await stageRawCorpusOverWiFi(ticket: ticket)
            return
        }
        let jpeg = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let raw = URL.documentsDirectory.appending(path: "LumaSway QA/RAW Corpus/arw-sony-a7c2-aps-c.arw")
        let originals = ["CAMERA_QA.JPG": try sha256(jpeg), "CAMERA_QA.ARW": try sha256(raw)]
        let root = URL.temporaryDirectory.appending(path: ticket.uuidString, directoryHint: .isDirectory)
        let inbox = root.appending(path: "inbox")
        let sessionFile = URL.temporaryDirectory.appending(path: "camera-lan-\(ticket.uuidString).json")
        let library = ProjectLibrary(root: root.appending(path: "library"))
        defer {
            if FileManager.default.fileExists(atPath: sessionFile.path) {
                try? FileManager.default.removeItem(at: sessionFile)
            }
            try? FileManager.default.removeItem(at: root)
        }

        let (stream, events) = AsyncStream.makeStream(of: CameraPhotoReceiver.Event.self)
        let receiver = CameraPhotoReceiver(folder: inbox, port: CameraTransferAddress.cameraPort) { events.yield($0) }
        receiver.start()
        let photos: [ReceivedCameraPhoto]
        do {
            photos = try await Self.waitForExternalPhotos(stream, sessionFile: sessionFile)
        } catch {
            await receiver.stop()
            throw error
        }
        await receiver.stop()

        XCTAssertEqual(Set(photos.map(\.name)), Set(originals.keys))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: inbox.path).count, 2)
        XCTAssertTrue(try library.list().isEmpty)
        let opener = ProjectOpener(library: library)
        for photo in photos {
            let expected = try XCTUnwrap(originals[photo.name])
            XCTAssertEqual(try sha256(photo.file), expected)
            let project = try await opener.importFile(photo.file, scoped: false)
            let inspection = project.inspection.project
            XCTAssertEqual(inspection.classification, photo.format == "RAW" ? "linearRaw" : "raster")
            let original = project.project.directory.appending(path: inspection.originalPath)
            XCTAssertEqual(try sha256(original), expected)
            print("CAMERA LAN \(photo.format) \(inspection.classification) \(inspection.width)x\(inspection.height), original SHA-256 matched")
        }
        #endif
    }

    private func stageRawCorpusOverWiFi(ticket: UUID) async throws {
        struct Corpus: Decodable {
            struct Sample: Decodable { let filename, sha256: String }
            let samples: [Sample]
        }
        let manifest = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "raw-corpus", withExtension: "json"))
        let samples = try JSONDecoder().decode(Corpus.self, from: Data(contentsOf: manifest)).samples
        let expected = Dictionary(uniqueKeysWithValues: samples.map { ($0.filename, $0.sha256) })
        let inbox = URL.temporaryDirectory.appending(path: ticket.uuidString, directoryHint: .isDirectory)
        let sessionFile = URL.temporaryDirectory.appending(path: "camera-lan-\(ticket.uuidString).json")
        let (stream, events) = AsyncStream.makeStream(of: CameraPhotoReceiver.Event.self)
        let receiver = CameraPhotoReceiver(folder: inbox, port: CameraTransferAddress.cameraPort) { events.yield($0) }
        defer {
            try? FileManager.default.removeItem(at: inbox)
            if FileManager.default.fileExists(atPath: sessionFile.path) {
                try? FileManager.default.removeItem(at: sessionFile)
            }
        }

        receiver.start()
        let photos: [ReceivedCameraPhoto]
        do {
            photos = try await Self.waitForExternalPhotos(stream, sessionFile: sessionFile, expectedCount: expected.count)
        } catch {
            await receiver.stop()
            throw error
        }
        await receiver.stop()
        guard Set(photos.map(\.name)) == Set(expected.keys),
              try photos.allSatisfy({ try sha256($0.file) == expected[$0.name] }) else {
            throw ReceiverError.unexpectedEvent
        }

        let destination = URL.documentsDirectory.appending(path: "LumaSway QA/RAW Corpus", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        for photo in photos {
            let file = destination.appending(path: photo.name)
            try Data(contentsOf: photo.file, options: .mappedIfSafe).write(to: file, options: .atomic)
            XCTAssertEqual(try sha256(file), expected[photo.name])
        }
        print("CAMERA LAN staged \(photos.count) pinned RAW originals with matching SHA-256")
    }

    private nonisolated static func waitForExternalPhotos(_ events: AsyncStream<CameraPhotoReceiver.Event>,
                                                          sessionFile: URL,
                                                          expectedCount: Int = 2) async throws -> [ReceivedCameraPhoto] {
        try await withThrowingTaskGroup(of: [ReceivedCameraPhoto].self) { tasks in
            tasks.addTask {
                var photos: [ReceivedCameraPhoto] = []
                for await event in events {
                    switch event {
                    case .listening(let address):
                        let credentials: [String: Any] = ["host": address.host, "port": address.port,
                                                          "password": address.password]
                        try JSONSerialization.data(withJSONObject: credentials).write(to: sessionFile, options: .atomic)
                        print("CAMERA LAN ready for external sender")
                    case .received(let photo):
                        photos.append(photo)
                    case .transfer(.interrupted(let name, let reason)):
                        print("CAMERA LAN interrupted \(name) reason=\(reason)")
                    case .connected(false) where photos.count == expectedCount:
                        return photos
                    case .failed(let reason):
                        print("CAMERA LAN receiver unavailable: \(reason)")
                        throw ReceiverError.receiverFailed(reason)
                    default: break
                    }
                }
                throw CancellationError()
            }
            tasks.addTask {
                try await Task.sleep(for: .seconds(180))
                throw ReceiverError.externalTransferTimedOut
            }
            defer { tasks.cancelAll() }
            guard let photos = try await tasks.next() else { throw ReceiverError.unexpectedEvent }
            return photos
        }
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
        guard case .signInRejected = await iterator.next() else { throw ReceiverError.unexpectedEvent }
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

        guard case .connected(true) = await iterator.next() else { throw ReceiverError.unexpectedEvent }
        let storedName = cameraName.split(separator: "/").last.map(String.init)
        var received: ReceivedCameraPhoto?
        var interruptedNames = [String]()
        var reportedBytes = [Int]()
        var returnedToIdle = false
        events: while let event = await iterator.next() {
            switch event {
            case .transfer(.interrupted(let name, _)):
                interruptedNames.append(name)
            case .transfer(.receiving(let name, let bytes)) where name == storedName:
                reportedBytes.append(bytes)
            case .transfer(.completed(let name)) where name == storedName:
                returnedToIdle = true
            case .received(let photo):
                received = photo
            case .connected(false):
                break events
            default: break
            }
        }
        let photo = try XCTUnwrap(received)
        XCTAssertEqual(interruptedNames, ["interrupted.JPG"])
        XCTAssertEqual(reportedBytes.first, 0)
        let bytesOnDisk = try source.resourceValues(forKeys: [.fileSizeKey]).fileSize
        XCTAssertEqual(reportedBytes.last, bytesOnDisk)
        XCTAssertEqual(reportedBytes, reportedBytes.sorted())
        XCTAssertTrue(returnedToIdle)
        XCTAssertEqual(photo.name, cameraName.split(separator: "/").last.map(String.init))
        XCTAssertEqual(photo.format, extendedPassive ? "RAW" : "JPEG")
        if !extendedPassive { XCTAssertNotNil(photo.thumbnail) }
        let preview = try XCTUnwrap(photo.preview())
        XCTAssertGreaterThan(max(preview.image.width, preview.image.height), 192)
        XCTAssertLessThanOrEqual(max(preview.image.width, preview.image.height), 1600)
        XCTAssertEqual(try sha256(photo.file), try sha256(source))
        let inbox = photo.file.deletingLastPathComponent().deletingLastPathComponent()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: inbox.path), [photo.id.uuidString])
        XCTAssertTrue(try library.list().isEmpty)

        let opener = ProjectOpener(library: library)
        // Confirm immediately, including when background validation is still running.
        let card = try await opener.importCameraPhoto(photo)
        XCTAssertNotNil(photo.preparation)
        let savedThumbnail = await ProjectLibrary.loadThumbnail(at: card.thumbnail)
        XCTAssertNotNil(savedThumbnail)
        XCTAssertNil(library.thumbnailRevision(for: card))
        let project = try await opener.resume(card)
        let inspection = project.inspection.project
        XCTAssertTrue(expectedClasses.contains(inspection.classification), inspection.classification)
        XCTAssertEqual(try sha256(card.directory.appending(path: inspection.originalPath)), try sha256(source))
        XCTAssertEqual(try library.list().map(\.id), [card.id])
        XCTAssertEqual(library.thumbnailRevision(for: card), 0)
        let reference = try ProjectLibrary(root: library.root.appending(path: "reference")).create(from: source)
        XCTAssertEqual(inspection.recipe, reference.inspection.project.recipe)
        XCTAssertEqual(inspection.width, reference.inspection.project.width)
        XCTAssertEqual(inspection.height, reference.inspection.project.height)
        XCTAssertEqual(inspection.decoder, reference.inspection.project.decoder)
        let pixels = try XCTUnwrap(project.frame.dataProvider?.data) as Data
        let referencePixels = try XCTUnwrap(reference.frame.dataProvider?.data) as Data
        XCTAssertEqual(SHA256.hash(data: pixels), SHA256.hash(data: referencePixels))

        // Cancelling after publication discards the card; the same inbox file is still retryable.
        await opener.discardImport(card)
        let retry = try await opener.importCameraPhoto(photo)
        XCTAssertEqual(try library.list().map(\.id), [retry.id])
        try Data("changed receipt".utf8).write(to: photo.file, options: .atomic)
        do {
            _ = try await opener.importCameraPhoto(photo)
            XCTFail("An altered receipt must not reuse the digest recorded at reception.")
        } catch ProjectTransferError.checksumMismatch { }
        XCTAssertEqual(try library.list().map(\.id), [retry.id])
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
        case externalTransferTimedOut
        case receiverFailed(CameraPhotoReceiver.FailureReason)
    }
}
