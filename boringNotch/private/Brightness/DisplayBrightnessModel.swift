//
//  DisplayBrightnessModel.swift
//  boringNotch
//
//  One row per connected display for the Araçlar brightness tile. The
//  built-in panel goes through BrightnessManager (DisplayServices in the XPC
//  helper, the same path as the brightness keys); external monitors go
//  through DDC/CI. A monitor that does not answer DDC (no DDC/CI support, it
//  is switched off in the monitor's menu, or an adapter drops it) is listed
//  with a note instead of a slider.
//

import AppKit
import Combine
import Defaults

@MainActor
final class DisplayBrightnessModel: ObservableObject {
    static let shared = DisplayBrightnessModel()

    enum Control: Equatable {
        case loading
        case builtIn
        case ddc(maximum: UInt16)
        case unsupported
    }

    struct Row: Identifiable, Equatable {
        let id: CGDirectDisplayID
        let name: String
        var control: Control
        /// 0…1; meaningful only for `.builtIn` and `.ddc`.
        var fraction: Double
    }

    @Published private(set) var rows: [Row] = []

    /// The DDC writes run this often at most while a slider is dragged.
    private let writeInterval: Duration = .milliseconds(60)
    private var gates: [CGDirectDisplayID: CoalescingWriteGate<UInt16>] = [:]
    private var cancellables: Set<AnyCancellable> = []

    private init() {
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &cancellables)
        // Follows the brightness keys and the HUD on the built-in panel.
        BrightnessManager.shared.$rawBrightness
            .receive(on: DispatchQueue.main)
            .sink { [weak self] value in self?.updateBuiltIn(Double(value)) }
            .store(in: &cancellables)
    }

    /// Rebuilds the list from the connected screens and re-reads every
    /// value. Call when the tile appears; screen changes call it themselves.
    func refresh() {
        #if DEBUG
        // The page renderer draws fixtures; it must not touch real monitors.
        if UserDefaults.standard.string(forKey: "UmbarRenderPages") != nil {
            rows = [Row(id: 1, name: "LG ULTRAWIDE", control: .ddc(maximum: 100), fraction: 0.7),
                    Row(id: 2, name: "JDP AIR", control: .unsupported, fraction: 0)]
            return
        }
        #endif
        let previous = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
        let main = CGMainDisplayID()
        rows = NSScreen.screens.compactMap { screen -> Row? in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            else { return nil }
            let id = CGDirectDisplayID(number.uint32Value)
            if CGDisplayIsBuiltin(id) != 0 {
                // shortcut: the helper's DisplayServices calls target the main
                // display only, so a built-in panel that is not main gets no
                // slider; pass the display ID through the XPC protocol to lift it.
                return Row(id: id, name: screen.localizedName, control: id == main ? .builtIn : .unsupported,
                           fraction: Double(BrightnessManager.shared.rawBrightness))
            }
            return previous[id] ?? Row(id: id, name: screen.localizedName, control: .loading, fraction: 0)
        }
        if rows.contains(where: { $0.control == .builtIn }) { BrightnessManager.shared.refresh() }

        let external = rows.filter { CGDisplayIsBuiltin($0.id) == 0 }.map(\.id)
        guard !external.isEmpty else { return }
        let started = Dictionary(uniqueKeysWithValues: external.map { ($0, gates[$0]?.generation ?? 0) })
        DDCService.shared.readAll(external) { [weak self] values in
            MainActor.assumeIsolated { self?.apply(values, startedAt: started) }
        }
    }

    /// Moves a display's slider and sends the value to the display.
    func set(_ fraction: Double, for id: CGDirectDisplayID) {
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
        let clamped = min(1, max(0, fraction))
        rows[index].fraction = clamped
        switch rows[index].control {
        case .builtIn:
            BrightnessManager.shared.setAbsolute(value: Float(clamped))
        case .ddc(let maximum):
            let raw = DDCPacket.raw(fraction: clamped, maximum: maximum)
            guard gates[id, default: CoalescingWriteGate()].submit(raw) else { return }
            Task { [weak self, writeInterval] in
                try? await Task.sleep(for: writeInterval)
                guard let self, let value = self.gates[id]?.flush() else { return }
                DDCService.shared.write(value, to: id)
            }
        case .loading, .unsupported:
            break
        }
    }

    private func apply(_ values: [CGDirectDisplayID: DDCPacket.VCPValue],
                       startedAt started: [CGDirectDisplayID: UInt64]) {
        for (id, generation) in started {
            guard let index = rows.firstIndex(where: { $0.id == id }) else { continue }
            guard let value = values[id] else {
                rows[index].control = .unsupported
                continue
            }
            rows[index].control = .ddc(maximum: value.maximum)
            // A drag that began after the read keeps its own value.
            if (gates[id]?.generation ?? 0) == generation {
                rows[index].fraction = DDCPacket.fraction(raw: value.current, maximum: value.maximum)
            }
        }
    }

    private func updateBuiltIn(_ value: Double) {
        guard let index = rows.firstIndex(where: { $0.control == .builtIn }) else { return }
        rows[index].fraction = value
    }
}
