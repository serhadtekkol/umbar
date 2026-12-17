//
//  BrightnessCore.swift
//  boringNotch
//
//  Pure pieces of the per-display brightness tile: the last-value-wins
//  write gate behind the slider's ~60 ms write coalescing, and the rule that pairs a
//  CoreGraphics display with the DDC service the registry lists for it.
//

import Foundation

/// Coalesces a slider drag into at most one write per flush window, with
/// the last value always winning. `submit` reports whether the caller must
/// schedule a flush (none pending yet); `flush` hands over the newest value.
/// During a drag the monitor follows every ~60 ms instead of only when the
/// pointer stops. The caller owns the clock, so tests need no sleeps.
///
/// `generation` counts submits; a DDC read that started before a submit
/// compares it to tell that its value is stale and must not move the slider.
struct CoalescingWriteGate<Value> {
    private(set) var generation: UInt64 = 0
    private var pending: Value?
    private var flushScheduled = false

    /// Stores `value` as the one to write. Returns true when the caller must
    /// schedule a `flush`; false when one is already scheduled.
    mutating func submit(_ value: Value) -> Bool {
        generation &+= 1
        pending = value
        if flushScheduled { return false }
        flushScheduled = true
        return true
    }

    /// The newest submitted value, consumed; nil when nothing is pending.
    mutating func flush() -> Value? {
        flushScheduled = false
        defer { pending = nil }
        return pending
    }
}

/// The identity both CoreGraphics (`CGDisplayVendorNumber` etc.) and the
/// framebuffer's `DisplayAttributes.ProductAttributes` (LegacyManufacturerID,
/// ProductID, SerialNumber) report for one monitor.
struct DisplayIdentity: Hashable {
    let vendor: UInt32
    let model: UInt32
    let serial: UInt32
}

enum DisplayMatch {
    /// Index of the candidate that is `display`: an exact vendor/model/serial
    /// match, else the only candidate with the same vendor and model (some
    /// monitors report serial 0 on one side). Two identical monitors without
    /// serials stay unmatched rather than risk driving the wrong one.
    static func index(of display: DisplayIdentity, in candidates: [DisplayIdentity]) -> Int? {
        if let exact = candidates.firstIndex(of: display) { return exact }
        let sameModel = candidates.indices.filter {
            candidates[$0].vendor == display.vendor && candidates[$0].model == display.model
        }
        return sameModel.count == 1 ? sameModel[0] : nil
    }
}
