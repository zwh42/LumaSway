import CryptoKit
import Foundation
import ImageIO
@testable import LumaSwayCore
import Testing

@Test func hdrGainMapVerifiesBothNativeContainersAndRejectsAbsentHeadroom() throws {
    var repo = URL(fileURLWithPath: #filePath)
    for _ in 0..<5 { repo.deleteLastPathComponent() }
    let input = repo.appending(path: "docs/planning/ios-prototype/rainy-street.jpg")
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let project = dir.appending(path: "image.photoproj")
    let session = try RustSession.create(inputURL: input, projectDir: project)
    let initial = try session.inspect(includeStats: false).project
    let rejected = dir.appending(path: "no-headroom.jpg")
    #expect(throws: HDRGainMap.Failure.self) {
        _ = try session.exportGainMap(to: rejected, format: "jpeg-hdr",
                                      colorSpace: "display-p3", quality: 92, maxEdge: 600)
    }
    #expect(!FileManager.default.fileExists(atPath: rejected.path))
    let plan = EditPlanPayload(
        schemaVersion: 1, assetId: initial.assetId, baseRevision: 0, requestId: "headroom",
        summary: nil, intentUnderstanding: nil, operations: [
            EditOperationPayload(op: "set", id: "light.exposure", value: .number(2.5)),
            EditOperationPayload(op: "set", id: "light.rolloff", value: .number(75))
        ]
    )
    _ = try session.applyPlan(plan, strength: 1)
    for format in ["jpeg-hdr", "heic-hdr"] {
        let result = dir.appending(path: format)
        let report = try session.exportGainMap(to: result, format: format, colorSpace: "display-p3",
                                               quality: 92, maxEdge: 600)
        #expect(report.width == 480 && report.height == 600)
        let source = try #require(CGImageSourceCreateWithURL(result as CFURL, nil))
        let gain = CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, kCGImageAuxiliaryDataTypeISOGainMap)
        let apple = CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, kCGImageAuxiliaryDataTypeHDRGainMap)
        #expect(gain != nil || apple != nil)
        let data = try Data(contentsOf: result)
        print(format, SHA256.hash(data: data))
        #expect(throws: (any Error).self) {
            _ = try session.exportGainMap(to: result, format: format, colorSpace: "display-p3",
                                          quality: 92, maxEdge: 300)
        }
        #expect(try Data(contentsOf: result) == data)
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["LUMASWAY_RAW_CORPUS"] != nil))
func gainMapFromAppleDecodedSonyRAW() throws {
    let root = try #require(ProcessInfo.processInfo.environment["LUMASWAY_RAW_CORPUS"])
    let input = URL(fileURLWithPath: root).appending(path: "arw-sony-a7c2-aps-c.arw")
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let original = try SHA256.hash(data: Data(contentsOf: input))
    let project = dir.appending(path: "sony.photoproj")
    let session = try #require(try MacAppleImageDecoder.createSessionIfNeeded(inputURL: input, projectDir: project))
    let info = try session.inspect(includeStats: false).project
    try #require(info.isRaw && info.decoder == "apple-raw")
    let plan = EditPlanPayload(
        schemaVersion: 1, assetId: info.assetId, baseRevision: 0, requestId: "raw-hdr",
        summary: nil, intentUnderstanding: nil, operations: [
            EditOperationPayload(op: "set", id: "light.exposure", value: .number(2)),
            EditOperationPayload(op: "set", id: "light.rolloff", value: .number(50))
        ]
    )
    _ = try session.applyPlan(plan)
    let dest = dir.appending(path: "sony.heic")
    let result = try session.exportGainMap(to: dest, format: "heic-hdr", colorSpace: "display-p3",
                                           quality: 92, maxEdge: 960)
    #expect(max(result.width, result.height) == 960)
    #expect(try SHA256.hash(data: Data(contentsOf: input)) == original)
    #expect(try session.undo().recipe == info.recipe)
}
