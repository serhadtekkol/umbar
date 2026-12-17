//
//  BrightnessDefaults.swift
//  boringNotch
//
//  Defaults key for the per-display brightness sliders on Araçlar.
//

import Defaults

extension Defaults.Keys {
    /// One slider per display on Araçlar. Default on: reading brightness
    /// needs no permission, and a monitor without DDC only shows a note.
    static let displayBrightnessEnabled = Key<Bool>("displayBrightnessEnabled", default: true)
}
