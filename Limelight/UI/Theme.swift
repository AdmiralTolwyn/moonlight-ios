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

    /// Details under a screen title, such as the host and stream format.
    static let detailLabel = Color(rgb: 0x98989F)

    /// Steps not reached yet, and the ring that marks them.
    static let pendingLabel = Color(rgb: 0x8E8E93)

    /// Text in a tip callout.
    static let calloutLabel = Color(rgb: 0xD1D1D6)

    /// Mark of a finished step.
    static let success = Color(rgb: 0x30D158)

    /// Circle behind the mark of a finished step.
    static let successBackground = Color(rgb: 0x0F3A1E)

    /// Tile shown in place of box art that is not cached on this device.
    static let artPlaceholder = Color(rgb: 0x23324A)

    /// App name on the box art placeholder tile.
    static let artPlaceholderLabel = Color(rgb: 0xCFE0FF)

    /// Dims the stream behind the stream menu. Lighter than `scrim`, so the
    /// stream and its statistics stay readable.
    static let streamScrim = Color.black.opacity(0.45)

    /// Background of the stream menu panel: `groupedBackground`, nearly opaque.
    static let menuBackground = groupedBackground.opacity(0.96)

    /// A group of rows in the stream menu.
    static let menuGroupBackground = Color.white.opacity(0.06)

    /// Line between rows of a group.
    static let menuSeparator = Color.white.opacity(0.1)

    /// Fill of a key button in the stream menu.
    static let menuChip = Color.white.opacity(0.12)

    /// Destructive actions, such as quitting the app on the PC.
    static let destructive = Color(rgb: 0xFF6961)

    /// A poor connection.
    static let warning = Color(rgb: 0xFF9F0A)

    /// Muted background of a destructive button that sits beside a primary
    /// one, such as Quit next to Resume in the app library.
    static let destructiveFill = Color(rgb: 0x3A1715)

    /// Text and glyphs on an accent-filled button.
    static let onAccent = Color(rgb: 0x120F2A)

    /// Glyph on the box art placeholder, such as the display in the app
    /// library's Running now banner.
    static let artPlaceholderIcon = Color(rgb: 0x9EC1FF)

    /// App names under the box art in the app library. The mockups use the
    /// tip callout's colour for them, so it is the same value.
    static let appNameLabel = calloutLabel

    /// Track of a switch that is on.
    static let switchOnTrack = Color(rgb: 0x248A3D)

    /// Square behind the display glyph of a paired host that is online: the
    /// accent, darkened.
    static let accentIconBackground = Color(rgb: 0x2A2550)

    /// Square behind the display glyph of an offline host.
    static let offlineIconBackground = Color(rgb: 0x1F1F22)

    /// A card or row while it is pressed.
    static let pressedBackground = Color(rgb: 0x242427)

    /// Line between the rows of a grouped list.
    static let rowSeparator = Color(rgb: 0x38383A)

    /// Dashed outline of an add row.
    static let outline = Color(rgb: 0x636366)

    /// Behind the full-screen screens (Computers, app library) and their
    /// navigation bar, as in the mockups. Same value as `insetBackground`,
    /// which is the pairing sheet's PIN well; the two roles may diverge.
    static let screenBackground = Color.black

    /// Square behind the Controls and touch icon in Settings. Same value as
    /// `switchOnTrack`, as in the mockups; the two roles may diverge.
    static let controlsIconBackground = Color(rgb: 0x248A3D)

    /// Square behind the Audio icon in Settings.
    static let audioIconBackground = Color(rgb: 0xC93400)

    /// Square behind the About and help icon in Settings.
    static let aboutIconBackground = Color(rgb: 0x48484A)

    /// The chosen segment of a segmented control, such as Settings' frame
    /// rate. Same value as `outline`; the two roles may diverge.
    static let selectedSegment = Color(rgb: 0x636366)

    /// The black bars help's drawing of a desktop: its background, two
    /// windows and the taskbar.
    static let diagramDesktop = Color(rgb: 0x2B3647)
    static let diagramWindow = Color(rgb: 0x3E4D68)
    static let diagramSecondWindow = Color(rgb: 0x46577A)
    static let diagramTaskbar = Color(rgb: 0x1A2130)

    /// Smallest tappable height and width, from the Human Interface Guidelines.
    static let minimumTapTarget: CGFloat = 44

    /// Corner radius of an inset panel.
    static let insetCornerRadius: CGFloat = 16

    /// Below this available height a screen uses its two-column layout, so it
    /// fits the iPhone Duo outer display (466 pt) without scrolling.
    static let compactHeightThreshold: CGFloat = 500

    /// Below this available width Settings shows its sections as a list that
    /// opens one page at a time, as on the iPhone Duo outer display (594 pt
    /// beside the system strip), instead of a sidebar beside the page: the
    /// 252 pt sidebar plus 480 pt, the narrowest page whose rows keep the
    /// mockup's 210 pt frame rate control beside its label.
    static let settingsSidebarMinimumWidth: CGFloat = 732
}

private extension Color {
    /// A colour written as 0xRRGGBB, the way the mockups state it.
    init(rgb: UInt32) {
        self.init(red: Double((rgb >> 16) & 0xFF) / 255,
                  green: Double((rgb >> 8) & 0xFF) / 255,
                  blue: Double(rgb & 0xFF) / 255)
    }
}
