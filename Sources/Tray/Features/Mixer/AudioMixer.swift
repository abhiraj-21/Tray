import AppKit
import CoreAudio

struct MixerApp: Identifiable, Equatable {
    let id: String          // bundle identifier of the owning app
    let name: String
    let icon: NSImage?
    var processObjects: [AudioObjectID]
    var isOutputting: Bool

    static func == (lhs: MixerApp, rhs: MixerApp) -> Bool {
        lhs.id == rhs.id && lhs.processObjects == rhs.processObjects && lhs.isOutputting == rhs.isOutputting
    }
}

/// Lists apps that are producing audio and gives each an independent volume/mute control.
///
/// A process tap is only created once an app's volume leaves 100% (or it is muted), and is
/// torn down again when it returns to normal, so untouched apps are never intercepted.
@MainActor
final class AudioMixer: ObservableObject {
    @Published private(set) var apps: [MixerApp] = []
    @Published private(set) var volumes: [String: Float] = [:]
    @Published private(set) var muted: Set<String> = []
    @Published private(set) var errorMessage: String?

    private var taps: [String: ProcessTap] = [:]
    private var timer: Timer?
    private var deviceListener: AudioObjectPropertyListenerBlock?
    private let system = AudioObjectID(kAudioObjectSystemObject)

    // MARK: Lifecycle

    func setActive(_ active: Bool) {
        if active {
            refresh()
            guard timer == nil else { return }
            timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        } else {
            timer?.invalidate()
            timer = nil
        }
    }

    func shutdown() {
        timer?.invalidate()
        taps.values.forEach { $0.stop() }
        taps.removeAll()
    }

    // MARK: Process discovery

    func refresh() {
        let running = NSWorkspace.shared.runningApplications
        let ownPID = ProcessInfo.processInfo.processIdentifier
        var grouped: [String: MixerApp] = [:]

        for object in CoreAudioProps.objectIDs(system, kAudioHardwarePropertyProcessObjectList) {
            let pid: pid_t = CoreAudioProps.value(object, kAudioProcessPropertyPID, default: -1)
            guard pid > 0, pid != ownPID else { continue }
            let outputting: UInt32 = CoreAudioProps.value(object, kAudioProcessPropertyIsRunningOutput, default: 0)
            let bundleID = CoreAudioProps.string(object, kAudioProcessPropertyBundleID)

            guard let owner = Self.owningApp(pid: pid, bundleID: bundleID, running: running),
                  let ownerID = owner.bundleIdentifier else { continue }

            if var existing = grouped[ownerID] {
                existing.processObjects.append(object)
                existing.isOutputting = existing.isOutputting || outputting != 0
                grouped[ownerID] = existing
            } else {
                grouped[ownerID] = MixerApp(id: ownerID,
                                            name: owner.localizedName ?? ownerID,
                                            icon: owner.icon,
                                            processObjects: [object],
                                            isOutputting: outputting != 0)
            }
        }

        // Keep only apps that are audible, plus any we're currently adjusting.
        let visible = grouped.values
            .filter { $0.isOutputting || taps[$0.id] != nil || volumes[$0.id] != nil }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

        if visible != apps { apps = visible }

        // Rebuild taps whose process set changed (e.g. a browser spawned a new helper).
        for app in visible {
            if let tap = taps[app.id], tap.processObjects != Set(app.processObjects) {
                applyTap(for: app)
            }
        }
    }

    private static func owningApp(pid: pid_t, bundleID: String?, running: [NSRunningApplication]) -> NSRunningApplication? {
        if let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular {
            return app
        }
        // Helper processes (e.g. "com.google.Chrome.helper") belong to the app whose id prefixes theirs.
        guard let bundleID else { return nil }
        return running
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil }
            .filter { bundleID.hasPrefix($0.bundleIdentifier!) }
            .max { $0.bundleIdentifier!.count < $1.bundleIdentifier!.count }
    }

    // MARK: Controls

    func volume(for app: MixerApp) -> Float { volumes[app.id] ?? 1.0 }
    func isMuted(_ app: MixerApp) -> Bool { muted.contains(app.id) }

    func setVolume(_ value: Float, for app: MixerApp) {
        volumes[app.id] = value
        applyTap(for: app)
    }

    func toggleMute(for app: MixerApp) {
        if muted.contains(app.id) { muted.remove(app.id) } else { muted.insert(app.id) }
        applyTap(for: app)
    }

    private func effectiveGain(for id: String) -> Float {
        muted.contains(id) ? 0 : (volumes[id] ?? 1.0)
    }

    private func applyTap(for app: MixerApp) {
        let gain = effectiveGain(for: app.id)

        // Back to normal: release the tap so the app plays untouched.
        if gain >= 0.999 {
            taps[app.id]?.stop()
            taps[app.id] = nil
            volumes[app.id] = nil
            errorMessage = nil
            return
        }

        if let tap = taps[app.id], tap.processObjects == Set(app.processObjects) {
            tap.setGain(gain)
            return
        }
        taps[app.id]?.stop()
        taps[app.id] = nil

        guard let outputUID = CoreAudioProps.defaultOutputDeviceUID() else {
            errorMessage = ProcessTapError.noOutputDevice.localizedDescription
            return
        }
        do {
            taps[app.id] = try ProcessTap(processObjects: app.processObjects, outputUID: outputUID, gain: gain)
            errorMessage = nil
            installDeviceListenerIfNeeded()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: Output device changes

    private func installDeviceListenerIfNeeded() {
        guard deviceListener == nil else { return }
        var addr = CoreAudioProps.address(kAudioHardwarePropertyDefaultOutputDevice)
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.rebuildAllTaps() }
            }
        }
        deviceListener = block
        AudioObjectAddPropertyListenerBlock(system, &addr, DispatchQueue.main, block)
    }

    private func rebuildAllTaps() {
        let current = apps.filter { taps[$0.id] != nil }
        taps.values.forEach { $0.stop() }
        taps.removeAll()
        current.forEach { applyTap(for: $0) }
    }
}
