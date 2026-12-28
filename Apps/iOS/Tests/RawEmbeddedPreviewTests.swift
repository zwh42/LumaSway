import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import LumaSway

final class RawEmbeddedPreviewTests: XCTestCase {
    func testCanonTrackProvidesLargeReviewAndPreservesOrientation() throws {
        let sample = URL.documentsDirectory.appending(path: "LumaSway QA/RAW Corpus/cr3-canon-r6m2-craw.cr3")
        guard FileManager.default.fileExists(atPath: sample.path) else { throw XCTSkip("Stage the pinned Canon R6 II CR3.") }
        let data = try Data(contentsOf: sample)
        let range = try XCTUnwrap(CameraJPEG.range(in: data))
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data.subdata(in: range) as CFData, nil))
        let properties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        XCTAssertEqual(properties[kCGImagePropertyPixelWidth] as? Int, 6000)
        XCTAssertEqual(properties[kCGImagePropertyPixelHeight] as? Int, 4000)
        let frame = try XCTUnwrap(RawEmbeddedPreview.thumbnail(sample, maxEdge: 3072))
        XCTAssertEqual(max(frame.image.width, frame.image.height), 3072)
        let jpeg = try sampleJPEG()
        let synthetic = canonContainer(jpeg: jpeg, declaredLength: jpeg.count) + box("mdat", data.subdata(in: range))
        let file = try temporaryCR3(synthetic)
        defer { try? FileManager.default.removeItem(at: file) }
        let portrait = try XCTUnwrap(RawEmbeddedPreview.thumbnail(file, maxEdge: 2048))
        XCTAssertEqual(max(portrait.image.width, portrait.image.height), 2048)
        XCTAssertEqual(portrait.orientation, .right)
    }

    func testCanonPreviewUsesRawOrientationWhenJPEGDoesNotSupplyIt() throws {
        let jpeg = try sampleJPEG()
        let data = canonContainer(jpeg: jpeg, declaredLength: jpeg.count)
        let file = try temporaryCR3(data)
        defer { try? FileManager.default.removeItem(at: file) }

        let frame = try XCTUnwrap(RawEmbeddedPreview.thumbnail(file, maxEdge: 600))
        XCTAssertEqual(frame.orientation, .right)
        XCTAssertEqual(max(frame.image.width, frame.image.height), 600)
    }

    func testCanonPreviewRejectsJPEGLargerThanItsBox() throws {
        let jpeg = try sampleJPEG()
        let data = canonContainer(jpeg: jpeg, declaredLength: jpeg.count + 1)
        let file = try temporaryCR3(data)
        defer { try? FileManager.default.removeItem(at: file) }

        XCTAssertNil(RawEmbeddedPreview.thumbnail(file, maxEdge: 600))
    }

    func testSonyCanReadItsEmbeddedPreviewWhenCorpusIsStaged() throws {
        let sample = URL.documentsDirectory.appending(path: "LumaSway QA/RAW Corpus/arw-sony-a7c2-aps-c.arw")
        guard FileManager.default.fileExists(atPath: sample.path) else {
            throw XCTSkip("Stage the pinned Sony ARW fixture in Documents/LumaSway QA/RAW Corpus.")
        }
        let frame = try XCTUnwrap(RawEmbeddedPreview.thumbnail(sample, maxEdge: 1200))
        XCTAssertEqual(max(frame.image.width, frame.image.height), 1200)
    }

    func testTruncationCheckAcceptsCompleteCorpusAndRejectsTruncatedPayloads() throws {
        struct Corpus: Decodable {
            struct Sample: Decodable { let id: String; let filename: String }
            let samples: [Sample]
        }
        let location = URL.documentsDirectory.appending(path: "LumaSway QA/RAW Corpus")
        guard FileManager.default.fileExists(atPath: location.path) else {
            throw XCTSkip("Stage verified RAW corpus files in Documents/LumaSway QA/RAW Corpus.")
        }
        let manifest = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "raw-corpus", withExtension: "json"))
        let corpus = try JSONDecoder().decode(Corpus.self, from: Data(contentsOf: manifest))
        let available = corpus.samples.filter {
            FileManager.default.fileExists(atPath: location.appending(path: $0.filename).path)
        }
        XCTAssertFalse(available.isEmpty)
        for sample in available {
            let bytes = try Data(contentsOf: location.appending(path: sample.filename), options: .alwaysMapped)
            XCTAssertFalse(RawEmbeddedPreview.hasTruncatedPayload(in: bytes), sample.id)
            XCTAssertTrue(RawEmbeddedPreview.hasTruncatedPayload(in: bytes.prefix(bytes.count / 2)), sample.id)
        }
        print("RAW PAYLOAD MATRIX \(available.count)/\(corpus.samples.count)")
    }

    func testCanonTruncationCheckUsesExtendedAndOpenEndedBoxSizes() {
        let header = box("ftyp", Data("crx ".utf8) + integer(0))
        let extendedLength = withUnsafeBytes(of: UInt64(17).bigEndian) { Data($0) }
        let media = integer(1) + Data("mdat".utf8) + extendedLength
        XCTAssertTrue(RawEmbeddedPreview.hasTruncatedPayload(in: header + media))
        XCTAssertFalse(RawEmbeddedPreview.hasTruncatedPayload(in: header + media + Data([0])))
        XCTAssertTrue(RawEmbeddedPreview.hasTruncatedPayload(in: header + media.prefix(9)))
        XCTAssertFalse(RawEmbeddedPreview.hasTruncatedPayload(in: header + integer(0) + Data("mdat".utf8) + Data([0])))
        XCTAssertFalse(RawEmbeddedPreview.hasTruncatedPayload(in: Data([0, 1, 2, 3])))
    }

    private func sampleJPEG() throws -> Data {
        let sample = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(sample as CFURL, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let buffer = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(
            buffer, UTType.jpeg.identifier as CFString, 1, nil
        ))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return buffer as Data
    }

    private func temporaryCR3(_ contents: Data) throws -> URL {
        let output = URL.temporaryDirectory.appending(path: UUID().uuidString).appendingPathExtension("cr3")
        try contents.write(to: output)
        return output
    }

    private func canonContainer(jpeg: Data, declaredLength: Int) -> Data {
        let metadataUUID = Data([0x85, 0xc0, 0xb6, 0x87, 0x82, 0x0f, 0x11, 0xe0,
                                 0x81, 0x11, 0xf4, 0xce, 0x46, 0x2b, 0x6a, 0x48])
        let previewUUID = Data([0xea, 0xf4, 0x2b, 0x5e, 0x1c, 0x98, 0x4b, 0x88,
                                0xb9, 0xfb, 0xb7, 0xdc, 0x40, 0x6e, 0x4d, 0x16])
        // One little-endian TIFF IFD entry with EXIF orientation 6.
        let tiff = Data([0x49, 0x49, 0x2a, 0, 8, 0, 0, 0, 1, 0,
                         0x12, 0x01, 3, 0, 1, 0, 0, 0, 6, 0, 0, 0, 0, 0, 0, 0])
        let metadata = box("moov", box("uuid", metadataUUID + box("CMT1", tiff)))
        let image = box("PRVW", Data(repeating: 0, count: 12) + integer(UInt32(declaredLength)) + jpeg)
        let preview = box("uuid", previewUUID + Data(repeating: 0, count: 8) + image)
        return box("ftyp", Data("crx ".utf8) + integer(0)) + metadata + preview
    }

    private func box(_ type: String, _ payload: Data) -> Data {
        integer(UInt32(payload.count + 8)) + Data(type.utf8) + payload
    }

    private func integer(_ value: UInt32) -> Data {
        withUnsafeBytes(of: value.bigEndian) { Data($0) }
    }
}
