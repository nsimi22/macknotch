import AppKit
import AVFoundation
import PerchCore
import SwiftUI

// MARK: Clipboard

struct ClipboardView: View {
    let clipboard: ClipboardStore

    var body: some View {
        if !clipboard.isEnabled {
            Placeholder(
                symbol: "doc.on.clipboard",
                text: "Keep the last things you copied. They are never saved to disk,\nand passwords from password managers are skipped.",
                actionTitle: "Turn On"
            ) { clipboard.isEnabled = true }
        } else if clipboard.history.items.isEmpty {
            Placeholder(symbol: "doc.on.clipboard", text: "Text you copy shows up here.", actionTitle: "Turn Off") {
                clipboard.isEnabled = false
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(clipboard.history.items, id: \.self) { item in
                            Button { clipboard.copy(item) } label: {
                                Text(item.trimmingCharacters(in: .whitespacesAndNewlines))
                                    .lineLimit(1)
                                    .padding(.horizontal, 10)
                                    .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("Copy again")
                        }
                    }
                }
                HStack {
                    Button("Clear") { clipboard.history.removeAll() }
                    Button("Turn Off") { clipboard.isEnabled = false }
                }
            }
        }
    }
}

// MARK: System

struct SystemView: View {
    let system: SystemStore
    let isPreview: Bool

    var body: some View {
        HStack(spacing: 10) {
            gauge("Processor", "cpu", system.cpu, "\(percent(system.cpu))")
            gauge(
                "Memory", "memorychip", system.memoryUsed / max(1, system.memoryTotal),
                "\(size(system.memoryUsed)) of \(size(system.memoryTotal))"
            )
            gauge(
                "Storage", "internaldrive", 1 - system.diskFree / max(1, system.diskTotal),
                "\(size(system.diskFree)) free"
            )
            if let battery = system.battery {
                gauge(
                    "Battery", "battery.75percent", battery, "\(percent(battery))",
                    warnsWhenFull: false
                )
            }
        }
        .refresh(every: 2, unless: isPreview) { system.sample() }
    }

    private func size(_ bytes: Double) -> String { Int64(bytes).formatted(.byteCount(style: .memory)) }

    private func percent(_ value: Double) -> String { value.formatted(.percent.precision(.fractionLength(0))) }

    private func gauge(
        _ title: LocalizedStringKey, _ symbol: String, _ value: Double, _ detail: LocalizedStringKey, warnsWhenFull: Bool = true
    ) -> some View {
        VStack(spacing: 12) {
            ZStack {
                Ring(value: value, color: warnsWhenFull && value > 0.9 ? .red : .green)
                Image(systemName: symbol).font(.title2)
            }
            .frame(width: 80, height: 80)
            Text(title).fontWeight(.semibold)
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

// MARK: Bluetooth

struct DevicesView: View {
    let devices: DevicesStore
    let isPreview: Bool

    var body: some View {
        Group {
            if devices.devices.isEmpty {
                Placeholder(
                    symbol: "headphones",
                    text: devices.hasLoaded ? "No Bluetooth devices are connected." : "Looking for devices…"
                )
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) { ForEach(devices.devices) { device in card(device) } }
                }
            }
        }
        .refresh(every: 30, unless: isPreview) { await devices.refresh() }
    }

    private func card(_ device: BluetoothDevice) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: device.symbolName).font(.title)
            Text(device.name).fontWeight(.semibold).lineLimit(1)
            if device.batteries.isEmpty {
                Text("Battery not reported").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(device.batteries, id: \.part) { battery in
                HStack {
                    if !battery.part.isEmpty { Text(LocalizedStringKey(battery.part)).frame(width: 36, alignment: .leading) }
                    ProgressBar(
                        value: Double(battery.percent) / 100, color: battery.percent <= 20 ? .red : .green, label: "Battery"
                    )
                    Text("\(battery.percent)%").monospacedDigit()
                }
                .font(.caption)
            }
        }
        .card()
        .frame(width: 180)
    }
}

// MARK: Teleprompter

struct PrompterView: View {
    @Bindable var model: AppModel
    @State private var startedAt: Date?
    @State private var speed = 30.0

    var body: some View {
        VStack(spacing: 8) {
            if let startedAt {
                TimelineView(.animation(minimumInterval: 1 / 60)) { context in
                    GeometryReader { proxy in
                        Text(model.prompterText)
                            .font(.system(size: 24, weight: .medium))
                            .multilineTextAlignment(.center)
                            .frame(width: proxy.size.width)
                            .fixedSize(horizontal: false, vertical: true)
                            .offset(y: proxy.size.height * 0.4 - context.date.timeIntervalSince(startedAt) * speed)
                    }
                    .clipped()
                }
            } else {
                TextEditor(text: $model.prompterText)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                    .overlay {
                        if model.prompterText.isEmpty {
                            Text("Paste your script here").foregroundStyle(.secondary).allowsHitTesting(false)
                        }
                    }
            }
            HStack {
                Button(startedAt == nil ? "Start" : "Stop") { startedAt = startedAt == nil ? Date() : nil }
                    .disabled(model.prompterText.isEmpty)
                Slider(value: $speed, in: 10...90) { Text("Speed") }
                    .frame(width: 220)
                    .disabled(startedAt != nil)
                Spacer()
                Text("Pin the notch to keep it open while you read.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: Mirror

struct MirrorView: View {
    @State private var isOn = false
    @State private var isDenied = false

    var body: some View {
        if isOn {
            CameraPreview()
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .bottomTrailing) { Button("Turn Off") { isOn = false } }
        } else if isDenied {
            Placeholder(
                symbol: "lock", text: "\(AppInfo.name) needs access to your camera.", actionTitle: "Open System Settings"
            ) { openPrivacySettings("Privacy_Camera") }
        } else {
            Placeholder(symbol: "web.camera", text: "Check how you look before a call.", actionTitle: "Turn On Camera") {
                Task {
                    isOn = await AVCaptureDevice.requestAccess(for: .video)
                    isDenied = !isOn
                }
            }
        }
    }
}

/// The camera runs only while this view exists.
private struct CameraPreview: NSViewRepresentable {
    final class Coordinator {
        let session = AVCaptureSession()
        /// Starting and stopping a session blocks, so both stay off the main thread.
        let queue = DispatchQueue(label: "perch.camera")
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let session = context.coordinator.session
        if let camera = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: camera),
           session.canAddInput(input) {
            session.addInput(input)
        }
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.connection?.automaticallyAdjustsVideoMirroring = false
        layer.connection?.isVideoMirrored = true
        let view = NSView()
        view.layer = layer
        view.wantsLayer = true
        context.coordinator.queue.async { session.startRunning() }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        let session = coordinator.session
        coordinator.queue.async { session.stopRunning() }
    }
}
