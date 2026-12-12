import AppKit
import Combine
import Foundation
import Observation

/// Live macOS removable volume & SD card (`DCIM`) monitor using `NSWorkspace` notifications.
@MainActor
@Observable
public final class SDCardVolumeMonitor {
    public var volumes: [RemovableMediaVolume] = []
    public var lastMountedVolume: RemovableMediaVolume?

    @ObservationIgnored private var observers = Set<AnyCancellable>()

    public init() {
        refresh()
        let center = NSWorkspace.shared.notificationCenter
        center.publisher(for: NSWorkspace.didMountNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] note in
                guard let self else { return }
                let mountedURL = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL
                self.refresh()
                if let mountedURL,
                   let match = self.volumes.first(where: { $0.volumeURL.standardizedFileURL == mountedURL.standardizedFileURL }) {
                    self.lastMountedVolume = match
                }
            }
            .store(in: &observers)

        center.publisher(for: NSWorkspace.didUnmountNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.refresh()
            }
            .store(in: &observers)
    }

    public func refresh() {
        let keys: [URLResourceKey] = [
            .volumeNameKey,
            .volumeIsRemovableKey,
            .volumeIsEjectableKey,
            .volumeIsInternalKey,
            .volumeIsLocalKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityKey
        ]
        guard let mounted = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: keys,
            options: [.skipHiddenVolumes]
        ) else {
            volumes = []
            return
        }

        var detected: [RemovableMediaVolume] = []
        for url in mounted {
            guard url.path != "/" else { continue }
            guard let vals = try? url.resourceValues(forKeys: Set(keys)) else { continue }
            let isLocal = vals.volumeIsLocal ?? true
            guard isLocal else { continue }

            let isRemovable = (vals.volumeIsRemovable ?? false) || (vals.volumeIsEjectable ?? false)
            let isExternal = !(vals.volumeIsInternal ?? true)
            let dcimURL = url.appendingPathComponent("DCIM", isDirectory: true)
            var isDir: ObjCBool = false
            let hasDCIM = FileManager.default.fileExists(atPath: dcimURL.path, isDirectory: &isDir) && isDir.boolValue

            guard isRemovable || isExternal || hasDCIM else { continue }
            let name = vals.volumeName ?? url.lastPathComponent
            // Skip Time Machine / macOS installer system volumes without DCIM
            if !hasDCIM && (name.localizedCaseInsensitiveContains("Time Machine") || name.localizedCaseInsensitiveContains("Recovery")) {
                continue
            }

            detected.append(
                RemovableMediaVolume(
                    id: url.path,
                    volumeURL: url,
                    scanURL: hasDCIM ? dcimURL : url,
                    name: name,
                    hasDCIM: hasDCIM,
                    isRemovable: isRemovable,
                    totalCapacityBytes: vals.volumeTotalCapacity.map { Int64($0) },
                    availableCapacityBytes: vals.volumeAvailableCapacity.map { Int64($0) }
                )
            )
        }

        // Prioritize volumes containing a camera DCIM directory, then alphabetical.
        detected.sort { lhs, rhs in
            if lhs.hasDCIM != rhs.hasDCIM { return lhs.hasDCIM }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
        volumes = detected
    }

    public func eject(_ volume: RemovableMediaVolume) throws {
        try NSWorkspace.shared.unmountAndEjectDevice(at: volume.volumeURL)
        refresh()
    }
}
