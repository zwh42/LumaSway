import SwiftUI
import Testing
@testable import LumaSwayCore

#if !LUMASWAY_LOCAL_ADVISOR_ONLY
@Test @MainActor func streamingLineKeepsItsHeightAtCompactSidebarWidth() {
    let vm = EditorViewModel()
    vm.isGeneratingAI = true
    for language in AppLanguage.allCases {
        vm.language = language
        // 258 pt inspector minus composer padding.
        let view = NSHostingView(rootView: AgentStatusLine(vm: vm).frame(width: 230))
        vm.streamingOutputText = ""
        let waiting = view.fittingSize
        vm.streamingOutputText = String(repeating: "Recover highlights.\n保留暗部层次。\n", count: 40)
        vm.streamingChunkCount += 1
        #expect(view.fittingSize == waiting)
        #expect(waiting.height <= 24)
    }
}
#endif
