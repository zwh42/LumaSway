@testable import LumaSwayCore
import Testing

@Test @MainActor func guideSearchUsesLiveBilingualCatalogAndInputClass() throws {
    let controls = try RustSession.loadSchema().controls
    func ids(_ terms: String, raw: Bool? = nil) -> [String] {
        StudioGuide.results(controls, query: terms, raw: raw).map(\.id)
    }
    #expect(ids("  ").count == 5)
    #expect(ids("曝光").contains("light.exposure"))
    #expect(ids("POINT.2 hue").contains("point.2.hue"))
    #expect(ids("wb.kelvin", raw: false).isEmpty)
    #expect(ids("wb.kelvin", raw: true) == ["wb.kelvin"])
    #expect(ids("local.3.enabled") == ["local.3.enabled"])
}
