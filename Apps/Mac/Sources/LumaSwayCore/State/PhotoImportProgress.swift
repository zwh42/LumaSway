import Observation

/// A fresh instance for each phase keeps late callbacks from a previous scan
/// or copy from updating the current operation.
@MainActor
@Observable
final class PhotoImportProgress {
    enum Phase {
        case reading, copying, saving, trashing, deleting
    }

    let phase: Phase
    private(set) var completed = 0
    private(set) var total: Int

    init(_ phase: Phase, total: Int = 0) {
        self.phase = phase
        self.total = total
    }

    func update(_ count: Int, total: Int) {
        guard total > 0, count >= completed, count <= total else { return }
        self.total = total
        completed = count
    }

    var callback: @Sendable (Int, Int) -> Void {
        { [weak self] count, total in
            Task { @MainActor [weak self] in self?.update(count, total: total) }
        }
    }
}
