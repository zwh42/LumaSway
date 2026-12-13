import Foundation
import Testing
@testable import LumaSwayCore

@Test func comparisonRetainsGridOrderAndLimitsSelection() {
    let photos = (0..<5).map { index in
        let url = URL(fileURLWithPath: "/tmp/\(index).jpg")
        return LibraryPhoto(id: url.path, primaryURL: url, previewURL: url, displayName: url.lastPathComponent,
                            isRaw: false, isRawJpegPair: false, imported: nil, projectURL: nil,
                            isEdited: false, isAvailable: index != 1, folderURL: url.deletingLastPathComponent())
    }
    for count in 0...5 {
        let subset = Array(photos.reversed().prefix(count))
        let selection = LibraryComparison(subset)
        if (2...4).contains(count) {
            #expect(selection?.photos == subset)
        } else {
            #expect(selection == nil)
        }
    }
}

@Test func comparisonKeepsZoomAndPanInBounds() {
    var view = ComparisonViewport()
    let cell = CGSize(width: 400, height: 300)
    let drag = CGSize(width: 100, height: -300)
    #expect(view.panned(by: drag, in: cell) == view)
    view.setZoom(2)
    #expect(view.panned(by: drag, in: .zero) == view)
    view = view.panned(by: drag, in: cell)
    #expect(view.center == CGPoint(x: 0.375, y: 0.75))
    view.setZoom(9)
    #expect(view.zoom == 6)
    view.setZoom(-1)
    #expect(view == ComparisonViewport())
}
