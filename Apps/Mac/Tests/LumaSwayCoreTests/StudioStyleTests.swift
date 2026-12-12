import AppKit
@testable import LumaSwayCore
import SwiftUI
import Testing

@Test @MainActor func monochromeSelectionInvertsAcrossAppearances() {
    for scheme in [ColorScheme.light, .dark] {
        var environment = EnvironmentValues()
        environment.colorScheme = scheme
        let ink = StudioStyle.tint.resolve(in: environment)
        let inverse = StudioStyle.onTint.resolve(in: environment)
        let panel = StudioStyle.panel.resolve(in: environment)
        #expect(abs(panel.red - panel.green) < 0.001 && abs(panel.green - panel.blue) < 0.001)
        #expect(panel.opacity == 1)
        #expect(abs(panel.red - ink.red) > 0.75)
        let value: Float = scheme == .light ? 0 : 1
        for (color, expected) in [(ink, value), (inverse, 1 - value)] {
            #expect(abs(color.red - expected) < 0.001)
            #expect(abs(color.green - expected) < 0.001)
            #expect(abs(color.blue - expected) < 0.001)
            #expect(color.opacity == 1)
        }
    }
}

@Test @MainActor func studioSymbolsResolveForTheLiveAdjustmentCatalog() throws {
    let controls = try RustSession.loadSchema().controls.filter { ["number", "lutRef", "maskRef"].contains($0.kind) }
    #expect(!controls.isEmpty)
    let symbols = controls.map { control in
        let symbol = AdjustmentIcon.symbol(for: control.id)
        #expect(symbol != AdjustmentIcon.symbol(for: ""), "Missing symbol for \(control.id)")
        return symbol
    }
    #expect(AgentRobotIcon.menuImage.isTemplate)
    #expect(!AgentRobotIcon.menuImage.representations.isEmpty)
    let navigation = InspectorTab.allCases.map(\.symbol)
        + CompositionGuide.allCases.map(\.symbol)
        + StudioAppearance.allCases.map(\.symbol)
    for symbol in Set(symbols + navigation) {
        #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil, "Unavailable SF Symbol \(symbol)")
    }
    #expect(AdjustmentIcon.symbol(for: "wb.kelvin") == AdjustmentIcon.symbol(for: "color.warmth"))
    #expect(AdjustmentIcon.symbol(for: "wb.tint") == AdjustmentIcon.symbol(for: "color.tint"))
}
