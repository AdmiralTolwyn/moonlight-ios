//
//  OnScreenControlsNames.swift
//  Moonlight
//
//  Copyright (c) 2026 Moonlight Stream. All rights reserved.
//

/// How the screens that offer the on-screen controls name them: the stream
/// menu for the running stream, Settings for every stream.
extension OnScreenControlsLevel {
    /// The levels a person can choose, in the order they are offered. The
    /// automatic gamepad levels are only ever chosen by Auto.
    static let choices: [OnScreenControlsLevel] = [.off, .auto, .simple, .full]

    /// The name of the level with raw value `rawValue`. Values that are not
    /// one of `choices` read as Off.
    static func name(of rawValue: Int) -> String {
        switch OnScreenControlsLevel(rawValue: rawValue) {
        case .auto: return "Auto"
        case .simple: return "Simple"
        case .full: return "Full"
        default: return "Off"
        }
    }

    /// Why the controls cannot be chosen in Touchscreen touch mode, where the
    /// stream forces them off.
    static let unavailableInTouchscreenMode = "Off in Touchscreen mode"
}
