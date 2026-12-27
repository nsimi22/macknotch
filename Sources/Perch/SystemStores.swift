import AudioToolbox
import CoreAudio
import Foundation
import IOKit.ps
import IOKit.pwr_mgt
import Observation
import PerchCore

/// Processor, memory, storage, and battery readings.
@MainActor
@Observable
final class SystemStore {
    var cpu = 0.0
    var memoryUsed = 0.0
    var memoryTotal = Double(ProcessInfo.processInfo.physicalMemory)
    var diskFree = 0.0
    var diskTotal = 0.0
    var battery: Double?

    @ObservationIgnored private var lastTicks: (busy: Double, total: Double)?

    func sample() {
        if let ticks = Self.cpuTicks() {
            if let lastTicks, ticks.total > lastTicks.total {
                cpu = (ticks.busy - lastTicks.busy) / (ticks.total - lastTicks.total)
            }
            lastTicks = ticks
        }
        memoryUsed = Self.usedMemory() ?? memoryUsed
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
        if let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys) {
            diskFree = Double(values.volumeAvailableCapacityForImportantUsage ?? 0)
            diskTotal = Double(values.volumeTotalCapacity ?? 0)
        }
        battery = Self.batteryLevel()
    }

    private static func cpuTicks() -> (busy: Double, total: Double)? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return nil }
        // In order: user, system, idle, nice.
        let ticks = info.cpu_ticks
        let busy = Double(ticks.0) + Double(ticks.1) + Double(ticks.3)
        return (busy, busy + Double(ticks.2))
    }

    /// App, wired, and compressed memory, as Activity Monitor counts it.
    private static func usedMemory() -> Double? {
        var info = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return nil }
        let pages = Double(info.internal_page_count) - Double(info.purgeable_count)
            + Double(info.wire_count) + Double(info.compressor_page_count)
        return pages * Double(sysconf(_SC_PAGESIZE))
    }

    private static func batteryLevel() -> Double? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            if let details = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
               let level = details[kIOPSCurrentCapacityKey] as? Int, let full = details[kIOPSMaxCapacityKey] as? Int,
               full > 0 {
                return Double(level) / Double(full)
            }
        }
        return nil
    }
}

@MainActor
@Observable
final class DevicesStore {
    var devices: [BluetoothDevice] = []
    var hasLoaded = false

    func refresh() async {
        let result = await runTool("/usr/sbin/system_profiler", ["SPBluetoothDataType", "-json"])
        devices = BluetoothDevice.parse(result.output)
        hasLoaded = true
    }
}

/// Claude Code sessions from the last day. Read-only.
@MainActor
@Observable
final class AgentsStore {
    var sessions: [AgentSession] = []

    func refresh() async {
        sessions = await Task.detached(priority: .utility) { Self.scan() }.value
    }

    nonisolated private static func scan() -> [AgentSession] {
        let files = FileManager.default
        let root = files.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
        let folders = (try? files.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        let logs = folders
            .flatMap {
                (try? files.contentsOfDirectory(at: $0, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            }
            .filter { $0.pathExtension == "jsonl" }
            .compactMap { file -> (URL, Date)? in
                let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
                return date.map { (file, $0) }
            }
            .filter { $0.1 > Date().addingTimeInterval(-24 * 3600) }
            .sorted { $0.1 > $1.1 }
        return logs.prefix(12).compactMap { file, date in
            AgentSession(id: file.lastPathComponent, start: logStart(file), log: logTail(file), updatedAt: date)
        }
    }
}

@MainActor
@Observable
final class QuickToggles {
    private(set) var keepsAwake = false

    @ObservationIgnored private var assertion = IOPMAssertionID(0)

    func toggleKeepAwake() {
        if keepsAwake {
            IOPMAssertionRelease(assertion)
            keepsAwake = false
        } else {
            let status = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "\(AppInfo.name) Keep Awake" as CFString, &assertion
            )
            keepsAwake = status == kIOReturnSuccess
        }
    }

    func toggleDarkMode() {
        Task {
            _ = await runAppleScript(
                "tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode"
            )
        }
    }

    func sleepDisplay() {
        Task { _ = await runTool("/usr/bin/pmset", ["displaysleepnow"]) }
    }
}

/// Calls back when the output volume changes.
@MainActor
final class VolumeMonitor {
    private let onChange: (_ level: Double, _ isMuted: Bool) -> Void
    private var device = AudioDeviceID(0)
    private var watched: Set<AudioDeviceID> = []
    private var last: (level: Double, isMuted: Bool)?

    init(onChange: @escaping (Double, Bool) -> Void) {
        self.onChange = onChange
        var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.followDefaultDevice() }
        }
        followDefaultDevice()
    }

    private static func address(
        _ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private func followDefaultDevice() {
        var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        var found = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &found)
        device = found
        last = read()
        guard watched.insert(found).inserted else { return }
        for selector in [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyMute] {
            var address = Self.address(selector, kAudioDevicePropertyScopeOutput)
            AudioObjectAddPropertyListenerBlock(found, &address, .main) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.changed(found) }
            }
        }
    }

    /// Returns false for devices without a volume of their own, such as many monitors.
    func step(up: Bool, fine: Bool) -> Bool {
        guard let now = read() else { return false }
        var level = Float32(MediaKey.level(now.level, up: up, fine: fine))
        var address = Self.address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput)
        guard AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &level) == noErr
        else { return false }
        if now.isMuted { _ = setMuted(false) }
        report()
        return true
    }

    func toggleMute() -> Bool {
        guard let now = read(), setMuted(!now.isMuted) else { return false }
        report()
        return true
    }

    private func setMuted(_ isMuted: Bool) -> Bool {
        var muted = UInt32(isMuted ? 1 : 0)
        var address = Self.address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
        return AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &muted) == noErr
    }

    /// Shows the level even at the ends, where nothing changes.
    private func report() {
        guard let now = read() else { return }
        last = now
        onChange(now.level, now.isMuted)
    }

    private func changed(_ source: AudioDeviceID) {
        guard source == device, let now = read() else { return }
        if let last, abs(last.level - now.level) < 0.005, last.isMuted == now.isMuted { return }
        last = now
        onChange(now.level, now.isMuted)
    }

    private func read() -> (level: Double, isMuted: Bool)? {
        var address = Self.address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput)
        var volume = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &volume) == noErr else { return nil }
        address = Self.address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
        var muted = UInt32(0)
        size = UInt32(MemoryLayout<UInt32>.size)
        AudioObjectGetPropertyData(device, &address, 0, nil, &size, &muted)
        return (Double(volume), muted != 0)
    }
}
