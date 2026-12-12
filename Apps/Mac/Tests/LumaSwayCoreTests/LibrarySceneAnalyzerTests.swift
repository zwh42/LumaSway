import Foundation
@testable import LumaSwayCore
import Testing

@Test func libraryScenesAreDistinctAndOrderedAcrossVisionLabels() {
    let labels: [(String, Float)] = [
        ("plant", 0.79), ("arch", 0.61), ("alley", 0.48), ("street", 0.42),
        ("hill", 0.49), ("structure", 0.63), ("sky", 0.57), ("foliage", 0.49)
    ]
    #expect(LibrarySceneAnalyzer.scenes(labels, hasFace: false) == [.street, .architecture, .plants])
    #expect(LibrarySceneAnalyzer.scenes(labels.reversed(), hasFace: true)
            == [.street, .architecture, .people, .plants])
}

@Test func libraryScenesAcceptIndependentMatchesAndRecognizedFaces() {
    let labels: [(String, Float)] = [
        ("camera", 0.75), ("mountain", 0.62), ("animal", 0.99), ("bird", 0.99),
        ("food", 0.85), ("people", 0.72)
    ]
    #expect(LibrarySceneAnalyzer.scenes(labels, hasFace: true)
            == [.landscape, .people, .animals, .food, .stillLife])
    #expect(LibrarySceneAnalyzer.scenes([("people", 0.8)], hasFace: false) == [.people])
    #expect(LibrarySceneAnalyzer.scenes([], hasFace: true) == [.people])
}

@Test func libraryScenesIgnoreAmbiguousOrWeakEvidence() {
    let labels: [(String, Float)] = [
        ("structure", 0.96), ("outdoor", 0.93), ("sky", 0.92), ("water", 0.89),
        ("street", 0.39), ("flower", 0.26), ("stuffed_animals", 0.85), ("food", .nan)
    ]
    #expect(LibrarySceneAnalyzer.scenes(labels, hasFace: false).isEmpty)
    let wildflower: [(String, Float)] = [("dandelion", 0.927), ("food", 0.927), ("herb", 0.927)]
    #expect(LibrarySceneAnalyzer.scenes(wildflower, hasFace: false) == [.plants])
}

@Test func librarySceneAnalysisUsesTheReadableMemberOfAPair() throws {
    var repo = URL(fileURLWithPath: #filePath)
    for _ in 0..<5 { repo.deleteLastPathComponent() }
    let sample = repo.appendingPathComponent("docs/planning/ios-prototype/rainy-street.jpg")
    let missing = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    #expect(LibrarySceneAnalyzer.analyze(url: missing) == nil)
    // A system model update may change the actual scene list.
    let expected = try #require(LibrarySceneAnalyzer.analyze(url: sample))
    #expect(LibrarySceneAnalyzer.analyze(primary: missing, companion: sample) == expected)
    #expect(LibrarySceneAnalyzer.analyze(primary: sample, companion: missing) == expected)
}
