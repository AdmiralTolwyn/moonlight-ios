//
//  Theme.swift
//  Moonlight
//
//  Copyright (c) 2026 Moonlight Stream. All rights reserved.
//

import SwiftUI

/// Colours and metrics shared by the SwiftUI screens of the redesign.
///
/// The values come from the approved mockups. Only tokens that a shipped screen
/// uses live here; each later screen adds its own when it needs them.
enum Theme {
    /// Brand accent for actions, links and progress (`{{accent}}` in the mockups).
    static let accent = Color(rgb: 0x9D8CFF)

    /// Dims the UIKit screen behind a centred sheet.
    static let scrim = Color.black.opacity(0.55)

    /// Background of a sheet.
    static let groupedBackground = Color(rgb: 0x1C1C1E)

    /// Inset panel inside a sheet, such as the pairing steps.
    static let insetBackground = Color.black

    /// Fill of buttons, PIN digit boxes and step numbers.
    static let fill = Color(rgb: 0x2C2C2E)

    /// Titles, button labels and PIN digits.
    static let label = Color.white

    /// Body text on an inset panel.
    static let bodyLabel = Color(rgb: 0xE5E5EA)

    /// Status text.
    static let secondaryLabel = Color(rgb: 0xAEAEB2)

    /// Smallest tappable height and width, from the Human Interface Guidelines.
    static let minimumTapTarget: CGFloat = 44

    /// Corner radius of an inset panel.
    static let insetCornerRadius: CGFloat = 16
}

private extension Color {
    /// A colour written as 0xRRGGBB, the way the mockups state it.
    init(rgb: UInt32) {
        self.init(red: Double((rgb >> 16) & 0xFF) / 255,
                  green: Double((rgb >> 8) & 0xFF) / 255,
                  blue: Double(rgb & 0xFF) / 255)
    }
}
