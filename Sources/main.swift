// SharpSpace 1440 — fake-1440p workspace for a real 1080p panel.
//
// Built for: Samsung C27R50 / LC27R500 (27", 1920x1080 @ 60Hz, HDMI)
//            + MacBook Air M4 (base).
//
// How it works:
//   1. Creates a virtual display (Apple's private CGVirtualDisplay,
//      the same mechanism Sidecar/BetterDisplay/DeskPad use) at a
//      bigger logical size, e.g. 2560x1440, rendered HiDPI at 2x.
//   2. Mirrors the real Samsung onto that virtual display.
//   3. macOS renders the big desktop and downscales it to the
//      Samsung's real 1920x1080 signal. More workspace, smoother
//      text than a plain low-DPI upscale — but the panel still has
//      exactly 1920x1080 physical pixels. Nothing can change that.
//
// Quitting the app removes the virtual display and macOS returns
// the Samsung to normal on its own. "Off" in the menu does it cleanly.

import AppKit
import CoreGraphics
import ServiceManagement
import SwiftUI

// MARK: - Presets

struct Preset: Identifiable, Equatable {
    let id: String
    let title: String
    let shortTitle: String
    let symbol: String
    let logicalWidth: Int
    let logicalHeight: Int
    let hiDPI: Bool
    let note: String
    // Fixed per preset. (String.hashValue is randomised every launch,
    // so it must never be used as a display serial.)
    let serial: UInt32

    var backingWidth: Int { hiDPI ? logicalWidth * 2 : logicalWidth }
    var backingHeight: Int { hiDPI ? logicalHeight * 2 : logicalHeight }
    var workspaceGain: String {
        let gain = (Double(logicalWidth * logicalHeight) / Double(1920 * 1080) - 1.0) * 100.0
        if gain < 1 { return "same space as now" }
        return String(format: "+%.0f%% workspace", gain)
    }
}

let presets: [Preset] = [
    Preset(id: "sharp1080", title: "Sharpest — same size", shortTitle: "Sharp", symbol: "sparkles",
           logicalWidth: 1920, logicalHeight: 1080, hiDPI: true,
           note: "1920×1080 HiDPI (rendered 3840×2160). UI size unchanged, text smoothest.", serial: 14401),
    Preset(id: "balanced2048", title: "Balanced — recommended", shortTitle: "Balanced", symbol: "checkmark.seal",
           logicalWidth: 2048, logicalHeight: 1152, hiDPI: true,
           note: "2048×1152 HiDPI. A bit more space, UI only ~6% smaller. Best for 6-hour days.", serial: 14402),
    Preset(id: "plus2304", title: "More space+", shortTitle: "Roomy", symbol: "rectangle.on.rectangle",
           logicalWidth: 2304, logicalHeight: 1296, hiDPI: true,
           note: "2304×1296 HiDPI. UI ~17% smaller than now.", serial: 14403),
    Preset(id: "fake1440", title: "Fake 1440p — max space", shortTitle: "1440p", symbol: "arrow.up.left.and.arrow.down.right",
           logicalWidth: 2560, logicalHeight: 1440, hiDPI: true,
           note: "2560×1440 HiDPI (rendered 5120×2880). UI 25% smaller, heaviest on GPU/battery.", serial: 14404),
    Preset(id: "fake1440light", title: "Fake 1440p — light", shortTitle: "1440p Light", symbol: "feather",
           logicalWidth: 2560, logicalHeight: 1440, hiDPI: false,
           note: "2560×1440 at 1x. Same space as above, lighter, text less smooth.", serial: 14405),
]

// MARK: - Display manager

final class DisplayManager: ObservableObject {
    static let shared = DisplayManager()

    @Published var status: String = "Off. Samsung runs at its real 1920×1080."
    @Published var activePresetID: String? = nil
    @Published var detectedMonitor: String = "No external monitor detected yet."
    @Published var settingsTab: SettingsTab = .display
    @Published var monitorName: String = UserDefaults.standard.string(forKey: "lastMonitorName") ?? "External display"
    var activePreset: Preset? { presets.first { $0.id == activePresetID } }
    var statusShort: String {
        if let preset = activePreset { return "\(preset.logicalWidth)×\(preset.logicalHeight)" }
        return "1920×1080"
    }
    @Published var launchAtLogin: Bool = (SMAppService.mainApp.status == .enabled)
    @Published var autoRestore: Bool = UserDefaults.standard.object(forKey: "autoRestore") as? Bool ?? true {
        didSet { UserDefaults.standard.set(autoRestore, forKey: "autoRestore") }
    }

    private var savedPresetID: String? {
        get { UserDefaults.standard.string(forKey: "lastPresetID") }
        set {
            if let newValue { UserDefaults.standard.set(newValue, forKey: "lastPresetID") }
            else { UserDefaults.standard.removeObject(forKey: "lastPresetID") }
        }
    }
    private var lastApplyStarted = Date.distantPast
    private var screenChangeWork: DispatchWorkItem?

    private var virtualDisplay: CGVirtualDisplay?
    private var physicalID: CGDirectDisplayID = 0

    private init() {
        refreshDetection()
        // Re-apply after HDMI reconnect / wake if the mirror dropped.
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main) { [weak self] _ in
            self?.scheduleRestoreCheck()
        }
        // Launch at login alone only opens the menu icon; without this,
        // every restart silently returns the Samsung to plain 1080p.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            self?.restoreSavedPresetIfNeeded()
        }
    }

    private func scheduleRestoreCheck() {
        screenChangeWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.restoreSavedPresetIfNeeded()
        }
        screenChangeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: work)
    }

    private func restoreSavedPresetIfNeeded() {
        guard autoRestore,
              Date().timeIntervalSince(lastApplyStarted) > 5,
              let id = savedPresetID,
              let preset = presets.first(where: { $0.id == id }),
              let physical = findPhysicalDisplay() else { return }
        // Already mirroring our virtual display: nothing to do.
        if let vd = virtualDisplay,
           CGDisplayMirrorsDisplay(physical.id) == vd.displayID { return }
        log("Auto-restoring saved preset \(id)")
        apply(preset)
    }

    // MARK: Detection

    func refreshDetection() {
        if let preset = activePreset {
            detectedMonitor = "\(monitorName) · \(preset.logicalWidth)×\(preset.logicalHeight) → 1920×1080"
        } else if let found = findPhysicalDisplay() {
            detectedMonitor = found.name
        } else {
            detectedMonitor = "No external monitor — connect HDMI"
        }
    }

    private func findPhysicalDisplay() -> (id: CGDirectDisplayID, name: String)? {
        var candidates: [(id: CGDirectDisplayID, name: String)] = []
        for screen in NSScreen.screens {
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            else { continue }
            let id = CGDirectDisplayID(number.uint32Value)
            if CGDisplayIsBuiltin(id) != 0 { continue }
            if let vd = virtualDisplay, vd.displayID == id { continue }
            candidates.append((id: id, name: screen.localizedName))
        }
        if let samsung = candidates.first(where: {
            let n = $0.name.lowercased()
            return n.contains("samsung") || n.contains("c27") || n.contains("lc27")
        }) { return samsung }
        if let first = candidates.first { return first }
        // A mirrored display vanishes from NSScreen.screens; the online
        // list still sees it. (v1 wrongly said "no monitor" while On.)
        var count: UInt32 = 0
        CGGetOnlineDisplayList(0, nil, &count)
        guard count > 0 else { return nil }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetOnlineDisplayList(count, &ids, &count)
        for id in ids {
            if CGDisplayIsBuiltin(id) != 0 { continue }
            if let vd = virtualDisplay, vd.displayID == id { continue }
            return (id: id, name: monitorName)
        }
        return nil
    }

    // MARK: Apply / remove

    func apply(_ preset: Preset) {
        lastApplyStarted = Date()
        if virtualDisplay != nil {
            turnOff()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
                self?.apply(preset)
            }
            return
        }

        guard let physical = findPhysicalDisplay() else {
            status = "Samsung not found. Connect it over HDMI, then try again."
            refreshDetection()
            return
        }
        physicalID = physical.id
        monitorName = physical.name
        UserDefaults.standard.set(physical.name, forKey: "lastMonitorName")

        let descriptor = CGVirtualDisplayDescriptor()
        descriptor.queue = DispatchQueue.global(qos: .userInteractive)
        descriptor.name = "SharpSpace \(preset.logicalWidth)×\(preset.logicalHeight)"
        // 27" 16:9 panel area, so macOS computes a sane DPI.
        descriptor.sizeInMillimeters = CGSize(width: 597, height: 336)
        descriptor.maxPixelsWide = UInt32(preset.backingWidth)
        descriptor.maxPixelsHigh = UInt32(preset.backingHeight)
        descriptor.vendorID = 0x5348 // "SH"
        descriptor.productID = 0x1440
        // Distinct serial per preset so macOS remembers each mode cleanly.
        descriptor.serialNum = preset.serial
        // sRGB primaries + D65 white, matching the Samsung's gamut.
        descriptor.redPrimary = CGPoint(x: 0.64, y: 0.33)
        descriptor.greenPrimary = CGPoint(x: 0.30, y: 0.60)
        descriptor.bluePrimary = CGPoint(x: 0.15, y: 0.06)
        descriptor.whitePoint = CGPoint(x: 0.3127, y: 0.3290)

        guard let display = CGVirtualDisplay(descriptor: descriptor), display.displayID != 0 else {
            status = "Could not create the virtual display. This macOS may have changed the private API."
            log("CGVirtualDisplay init failed for \(preset.id)")
            return
        }

        let settings = CGVirtualDisplaySettings()
        settings.hiDPI = preset.hiDPI ? 1 : 0
        var modes: [CGVirtualDisplayMode] = []
        if preset.hiDPI {
            // Anchor (2x backing) mode first, then the logical mode.
            modes.append(CGVirtualDisplayMode(width: UInt32(preset.backingWidth),
                                              height: UInt32(preset.backingHeight),
                                              refreshRate: 60))
        }
        modes.append(CGVirtualDisplayMode(width: UInt32(preset.logicalWidth),
                                          height: UInt32(preset.logicalHeight),
                                          refreshRate: 60))
        settings.modes = modes

        guard display.apply(settings) else {
            status = "Virtual display created but settings were rejected."
            log("applySettings failed for \(preset.id)")
            return
        }
        virtualDisplay = display
        let virtualID = display.displayID
        status = "Switching the Samsung to \(preset.logicalWidth)×\(preset.logicalHeight)…"

        // Give WindowServer a moment to register the new display,
        // then pin its mode and mirror the Samsung onto it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
            guard let self = self, self.virtualDisplay != nil else { return }
            self.setMode(displayID: virtualID,
                         logicalWidth: preset.logicalWidth,
                         logicalHeight: preset.logicalHeight,
                         pixelWidth: preset.backingWidth,
                         pixelHeight: preset.backingHeight)
            let origin = CGDisplayBounds(self.physicalID).origin
            let ok = self.configure { config in
                CGConfigureDisplayOrigin(config, virtualID, Int32(origin.x), Int32(origin.y))
                CGConfigureDisplayMirrorOfDisplay(config, self.physicalID, virtualID)
            }
            if ok && CGDisplayMirrorsDisplay(self.physicalID) == virtualID {
                self.activePresetID = preset.id
                self.savedPresetID = preset.id
                let mode = CGDisplayCopyDisplayMode(virtualID)
                let readback = mode.map { "\($0.width)×\($0.height) @ \($0.pixelWidth)×\($0.pixelHeight) backing" } ?? "unknown"
                self.status = "On: \(preset.title). Desktop \(readback), shown on the Samsung's 1920×1080 panel."
                self.log("Applied \(preset.id), readback \(readback)")
            } else {
                self.status = "Mirror failed. Use Off, then try the Balanced preset."
                self.log("Mirror failed for \(preset.id), ok=\(ok)")
            }
            self.refreshDetection()
        }
    }

    func turnOff(clearSaved: Bool = false) {
        if clearSaved { savedPresetID = nil }
        if physicalID != 0 {
            _ = configure { config in
                CGConfigureDisplayMirrorOfDisplay(config, physicalID, kCGNullDirectDisplay)
            }
        }
        virtualDisplay = nil
        activePresetID = nil
        status = "Off. Samsung back to its real 1920×1080."
        // Restore the native mode in case mirroring left a scaled one.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self = self, self.physicalID != 0 else { return }
            self.setMode(displayID: self.physicalID,
                         logicalWidth: 1920, logicalHeight: 1080,
                         pixelWidth: 1920, pixelHeight: 1080)
            self.refreshDetection()
        }
        log("Turned off")
    }

    // MARK: Helpers

    private func configure(_ body: (CGDisplayConfigRef) -> Void) -> Bool {
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config = config else { return false }
        body(config)
        let err = CGCompleteDisplayConfiguration(config, .forSession)
        if err != .success { CGCancelDisplayConfiguration(config) }
        return err == .success
    }

    @discardableResult
    private func setMode(displayID: CGDirectDisplayID,
                         logicalWidth: Int, logicalHeight: Int,
                         pixelWidth: Int, pixelHeight: Int) -> Bool {
        guard let modes = CGDisplayCopyAllDisplayModes(displayID, nil) as? [CGDisplayMode] else { return false }
        let exact = modes.first {
            $0.width == logicalWidth && $0.height == logicalHeight
                && $0.pixelWidth == pixelWidth && $0.pixelHeight == pixelHeight
        }
        let fallback = modes.first { $0.width == logicalWidth && $0.height == logicalHeight }
        guard let mode = exact ?? fallback else { return false }
        return CGDisplaySetDisplayMode(displayID, mode, nil) == .success
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            log("Launch-at-login change failed: \(error)")
        }
        launchAtLogin = (SMAppService.mainApp.status == .enabled)
    }

    func openLog() {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/SharpSpace1440.log")
        NSWorkspace.shared.open(url)
    }

    func resetSavedPreset() {
        savedPresetID = nil
        status = "Saved preset cleared."
    }

    private func log(_ message: String) {
        let line = "\(Date()) \(message)\n"
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/SharpSpace1440.log")
        if let data = line.data(using: .utf8) {
            if FileManager.default.fileExists(atPath: url.path),
               let handle = try? FileHandle(forWritingTo: url) {
                handle.seekToEndOfFile()
                handle.write(data)
                try? handle.close()
            } else {
                try? data.write(to: url)
            }
        }
    }
}

// MARK: - Liquid Glass (native, same pattern as Mega Muse)
//
// Apple's real Liquid Glass on macOS 26+, soft material fallback below.
// Glass is for controls/navigation only, never body content.

let brandBlue = Color(red: 0.0, green: 0.51, blue: 0.98) // #0083FA

struct GlassShape: ViewModifier {
    let radius: CGFloat
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular, in: RoundedRectangle(cornerRadius: radius))
        } else {
            content.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius))
        }
    }
}

extension View {
    func glassCard(_ radius: CGFloat = 16) -> some View { modifier(GlassShape(radius: radius)) }
    func glassPrimary() -> AnyView {
        if #available(macOS 26.0, *) {
            return AnyView(self.buttonStyle(.glassProminent).tint(brandBlue))
        } else {
            return AnyView(self.buttonStyle(.borderedProminent).tint(brandBlue))
        }
    }
    func glassButton() -> AnyView {
        if #available(macOS 26.0, *) {
            return AnyView(self.buttonStyle(.glass))
        } else {
            return AnyView(self.buttonStyle(.bordered))
        }
    }
}

// MARK: - Menu bar (minimal: pick a size, nothing else)

struct MenuView: View {
    @ObservedObject var manager: DisplayManager
    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(presets) { preset in presetCard(preset) }
                offCard
            }
            footer
        }
        .padding(14)
        .frame(width: 308)
        .onAppear { manager.refreshDetection() }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "display")
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 34, height: 34)
                .glassCard(11)
            VStack(alignment: .leading, spacing: 1) {
                Text("SharpSpace").font(.headline)
                HStack(spacing: 5) {
                    Circle()
                        .fill(manager.activePreset == nil ? Color.secondary : Color.green)
                        .frame(width: 6, height: 6)
                    Text("\(manager.monitorName) · \(manager.statusShort)")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
        }
    }

    private func presetCard(_ preset: Preset) -> some View {
        let selected = manager.activePresetID == preset.id
        return Button { manager.apply(preset) } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: preset.symbol).font(.system(size: 13, weight: .semibold))
                    Spacer()
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(brandBlue).font(.system(size: 13))
                    }
                }
                Text(preset.shortTitle).font(.subheadline.weight(.semibold))
                Text("\(preset.logicalWidth)×\(preset.logicalHeight)")
                    .font(.caption2).foregroundStyle(.secondary).monospacedDigit()
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .glassCard(16)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(selected ? brandBlue.opacity(0.85) : Color.primary.opacity(0.06),
                        lineWidth: selected ? 1.5 : 1)
        )
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: selected)
    }

    private var offCard: some View {
        let selected = manager.activePresetID == nil
        return Button { manager.turnOff(clearSaved: true) } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: "power").font(.system(size: 13, weight: .semibold))
                    Spacer()
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(brandBlue).font(.system(size: 13))
                    }
                }
                Text("Off").font(.subheadline.weight(.semibold))
                Text("1920×1080 native")
                    .font(.caption2).foregroundStyle(.secondary).monospacedDigit()
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .glassCard(16)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(selected ? brandBlue.opacity(0.85) : Color.primary.opacity(0.06),
                        lineWidth: selected ? 1.5 : 1)
        )
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Button {
                SettingsWindowController.show(manager: manager)
            } label: {
                Label("Settings", systemImage: "gearshape")
            }
            .glassButton()
            Spacer()
            Button { NSApp.terminate(nil) } label: {
                Image(systemName: "xmark.circle")
            }
            .glassButton()
            .help("Quit SharpSpace")
        }
        .controlSize(.small)
    }
}

// MARK: - Settings window (detailed, only when needed)

enum SettingsTab: String, CaseIterable, Identifiable {
    case display, general, about
    var id: String { rawValue }
    var title: String {
        switch self {
        case .display: return "Display"
        case .general: return "General"
        case .about: return "About"
        }
    }
    var symbol: String {
        switch self {
        case .display: return "display"
        case .general: return "gearshape"
        case .about: return "info.circle"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var manager: DisplayManager
    private var tab: Binding<SettingsTab?> {
        Binding(get: { manager.settingsTab },
                set: { manager.settingsTab = $0 ?? .display })
    }

    var body: some View {
        NavigationSplitView(columnVisibility: .constant(.all)) {
            List(SettingsTab.allCases, selection: tab) { item in
                Label(item.title, systemImage: item.symbol).tag(item)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 220)
        } detail: {
            switch manager.settingsTab {
            case .display: DisplayPane(manager: manager)
            case .general: GeneralPane(manager: manager)
            case .about: AboutPane()
            }
        }
        .navigationTitle("SharpSpace")
        .navigationSplitViewStyle(.balanced)
        .frame(minWidth: 640, minHeight: 460)
    }
}

struct DisplayPane: View {
    @ObservedObject var manager: DisplayManager

    var body: some View {
        Form {
            Section {
                LabeledContent("Monitor", value: manager.monitorName)
                LabeledContent("Panel", value: "1920×1080 @ 60 Hz")
                LabeledContent("Desktop", value: manager.statusShort)
            }
            Section("Workspace") {
                ForEach(presets) { preset in
                    Button { manager.apply(preset) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: manager.activePresetID == preset.id
                                  ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(manager.activePresetID == preset.id
                                                 ? brandBlue : Color.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(preset.title)
                                Text(preset.note).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(preset.workspaceGain)
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Button(role: .destructive) { manager.turnOff(clearSaved: true) } label: {
                    Label("Off — back to native 1080p", systemImage: "power")
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .contentMargins(.top, 8, for: .scrollContent)
        .onAppear { manager.refreshDetection() }
    }
}

struct GeneralPane: View {
    @ObservedObject var manager: DisplayManager

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(
                    get: { manager.launchAtLogin },
                    set: { manager.setLaunchAtLogin($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Launch at login")
                        Text("Menu-bar icon only, no Dock icon.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Toggle(isOn: $manager.autoRestore) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Restore last workspace")
                        Text("On launch, wake and HDMI reconnect.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Section {
                HStack(spacing: 8) {
                    Button("Open Log") { manager.openLog() }
                    Button("Forget Saved Workspace") { manager.resetSavedPreset() }
                }
                .controlSize(.small)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .contentMargins(.top, 8, for: .scrollContent)
    }
}

struct AboutPane: View {
    var body: some View {
        Form {
            Section {
                VStack(spacing: 8) {
                    Image(systemName: "display")
                        .font(.system(size: 34, weight: .light))
                        .frame(width: 72, height: 72)
                        .glassCard(20)
                    Text("SharpSpace 1440").font(.title3.weight(.semibold))
                    Text("Version 2.0.1").font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            Section {
                Text("A bigger, HiDPI-rendered desktop, downscaled to a real "
                     + "1080p panel. More workspace, smoother text — the panel "
                     + "itself always shows 1920×1080 physical pixels.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .contentMargins(.top, 8, for: .scrollContent)
    }
}

// MARK: - Settings window controller
// NSWindow with .fullSizeContentView is what gives macOS 26 the
// Liquid Glass window chrome; a SwiftUI Window scene cannot.

@MainActor
enum AppActivationPolicy {
    private static var count = 0
    static func enter() {
        count += 1
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
    static func leave() {
        count = max(0, count - 1)
        guard count == 0 else { return }
        Task { @MainActor in NSApp.setActivationPolicy(.accessory) }
    }
}

final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private static var shared: SettingsWindowController?

    static func show(manager: DisplayManager) {
        if shared == nil { shared = SettingsWindowController(manager: manager) }
        AppActivationPolicy.enter()
        shared?.showWindow(nil)
        shared?.window?.makeKeyAndOrderFront(nil)
    }

    init(manager: DisplayManager) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 500),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.title = "SharpSpace"
        window.titlebarAppearsTransparent = true
        window.toolbar = NSToolbar(identifier: "SharpSpaceSettings")
        window.toolbarStyle = .unified
        window.minSize = NSSize(width: 640, height: 460)
        window.isReleasedWhenClosed = false
        window.setFrameAutosaveName("SharpSpaceSettings")
        window.contentView = NSHostingView(rootView: SettingsView(manager: manager))
        super.init(window: window)
        window.delegate = self
        window.center()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func windowWillClose(_ notification: Notification) {
        AppActivationPolicy.leave()
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillTerminate(_ notification: Notification) {
        // Clean unmirror; saved workspace stays, so reopening restores it.
        DisplayManager.shared.turnOff()
    }
}

@main
struct SharpSpaceApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var manager = DisplayManager.shared

    var body: some Scene {
        MenuBarExtra("SharpSpace", systemImage: "display") {
            MenuView(manager: manager)
        }
        .menuBarExtraStyle(.window)
    }
}
