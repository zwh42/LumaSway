import Foundation
@testable import LumaSwayCore
import Testing

#if !LUMASWAY_MAC_APP_STORE
private func exchange(_ token: String, _ action: String, _ asset: String, mcp: Bool = false) async throws -> Data {
    try await Task.detached {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = root.appending(path: "target/release/lumasway")
        process.arguments = mcp ? ["mcp"] : ["window", "--request", "-", "--json"]
        process.standardInput = input
        process.standardOutput = output
        let request: [String: Any] = ["session": token, "action": action, "baseRevision": 0,
            "assetId": asset, "strength": action == "strength" ? 0.5 : 1.0,
            "operations": [["op": "set", "id": "light.exposure", "value": 3.0]]]
        let rpc: [String: Any] = ["jsonrpc": "2.0", "id": 1, "method": "tools/call",
                                 "params": ["name": "window_agent", "arguments": request] as [String: Any]]
        try process.run()
        try input.fileHandleForWriting.write(contentsOf: JSONSerialization.data(withJSONObject: mcp ? rpc : request) + Data([10]))
        try input.fileHandleForWriting.close()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return data
    }.value
}

@Test @MainActor func windowSessionUsesRealCliAndMcpAndNeverAutoCommits() async throws {
    let vm = EditorViewModel()
    vm.loadBuiltInDemo()
    for _ in 0..<400 {
        if vm.isEditing && vm.inspect != nil { break }
        try await Task.sleep(for: .milliseconds(25))
    }
    let project = try #require(vm.inspect)
    let folder = URL(fileURLWithPath: project.projectPath).deletingLastPathComponent()
    try #require(folder.lastPathComponent.hasPrefix("LumaSwayDemo-"))
    defer { vm.windowAgent.stop(vm); try? FileManager.default.removeItem(at: folder) }
    try vm.windowAgent.start(vm, control: true)
    let token = try #require(vm.windowAgent.id)
    let id = project.assetId
    let incorrect = String(token.dropLast()) + (token.last == "f" ? "0" : "f")
    let rejected = try await exchange(incorrect, "state", id)
    #expect(!String(decoding: rejected, as: UTF8.self).contains(id))
    let state = try await exchange(token, "state", id)
    #expect(String(decoding: state, as: UTF8.self).contains(id))
    #expect(!String(decoding: state, as: UTF8.self).contains(project.originalPath))
    _ = try await exchange(token, "stage", "wrong")
    #expect(vm.activeTurn == nil)
    _ = try await exchange(token, "stage", id, mcp: true)
    let turn = try #require(vm.activeTurn)
    let review = try await exchange(token, "review", id)
    #expect(String(decoding: review, as: UTF8.self).contains("nearWhite"))
    _ = try await exchange(token, "apply", id)
    #expect(vm.windowAgent.applying != nil)
    #expect(vm.inspect?.currentRevision == 0)
    vm.windowAgent.applying = nil
    _ = try await exchange(token, "strength", id)
    #expect(vm.activeTurn?.strength == 0.5)
    _ = try await exchange(token, "stop", id)
    #expect(vm.activeTurn == nil && vm.windowAgent.id == nil)
    _ = try await exchange(token, "stage", id)
    #expect(vm.activeTurn == nil)
    try vm.windowAgent.start(vm, control: false)
    let second = try #require(vm.windowAgent.id)
    vm.requestExport()
    try #require(vm.canSaveExport)
    let busy = try await exchange(second, "stage", id)
    #expect(String(decoding: busy, as: UTF8.self).contains("wrong_revision_or_busy"))
    #expect(vm.activeTurnId == nil)
    vm.showExportSheet = false
    _ = try await exchange(second, "stage", id)
    #expect(vm.windowAgent.id == nil)
    let next = try #require(vm.activeTurn)
    #expect(next.id != turn.id)
    vm.applyTurn(id: next.id)
    let approval = try #require(vm.checks.pending)
    #expect(vm.inspect?.currentRevision == 0)
    vm.applyReviewedTurn(id: next.id, approved: approval)
    #expect(vm.inspect?.currentRevision == 1)
    vm.undo()
    #expect(vm.inspect?.recipe == project.recipe)
}
#endif
