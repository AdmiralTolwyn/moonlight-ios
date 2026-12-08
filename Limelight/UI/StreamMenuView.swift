//
//  StreamMenuView.swift
//  Moonlight
//
//  Copyright (c) 2026 Moonlight Stream. All rights reserved.
//

import SwiftUI
import UIKit

/// What the stream menu's items do. StreamFrameViewController implements it
/// with the code paths the stream already had; the menu only decides when
/// to call them.
@MainActor
@objc(StreamMenuDelegate)
protocol StreamMenuDelegate: AnyObject {
    /// Close the menu and go back to the stream.
    @objc(streamMenuClose)
    func streamMenuClose()

    /// End the stream and leave the app running on the PC, as the left-edge
    /// swipe did before the menu existed.
    @objc(streamMenuDisconnect)
    func streamMenuDisconnect()

    /// End the stream and quit the app on the PC. The menu has already asked
    /// for confirmation.
    @objc(streamMenuQuitApp)
    func streamMenuQuitApp()

    /// Close the menu and open the on-screen keyboard.
    @objc(streamMenuShowKeyboard)
    func streamMenuShowKeyboard()

    /// Use `level` (an `OnScreenControlsLevel`: Off, Auto, Simple or Full)
    /// for the rest of this stream. Settings are not changed.
    @objc(streamMenuSetOnScreenControlsLevel:)
    func streamMenuSetOnScreenControlsLevel(_ level: Int)

    /// Show or hide the statistics overlay for the rest of this stream.
    /// Settings are not changed.
    @objc(streamMenuSetStatisticsEnabled:)
    func streamMenuSetStatisticsEnabled(_ enabled: Bool)

    /// Press `keyCodes` (Windows virtual-key codes) together, then release them.
    @objc(streamMenuSendKeyCombination:)
    func streamMenuSendKeyCombination(_ keyCodes: [NSNumber])
}

/// What the stream menu shows.
///
/// StreamFrameViewController creates it when the menu opens and updates it on
/// the main thread when the stream's state changes.
@MainActor
@objc(StreamMenuState)
final class StreamMenuState: NSObject, ObservableObject {
    let appName: String
    let hostName: String
    /// False in Touchscreen touch mode, where the stream forces the on-screen
    /// controls off.
    let onScreenControlsAvailable: Bool

    /// Whether the connection last reported itself as poor (CONN_STATUS_POOR).
    /// The connection reports nothing finer than good or poor.
    @objc var connectionPoor = false {
        willSet { objectWillChange.send() }
    }

    /// The on-screen controls level chosen for this stream, as an
    /// `OnScreenControlsLevel` raw value: Off, Auto, Simple or Full. With Auto,
    /// the level actually shown depends on the connected gamepads.
    @objc var onScreenControlsLevel = OnScreenControlsLevel.off.rawValue {
        willSet { objectWillChange.send() }
    }

    /// Whether the statistics overlay is on.
    @objc var statisticsEnabled = false {
        willSet { objectWillChange.send() }
    }

    /// Whether the menu asks to confirm quitting the app, after Quit was tapped.
    @objc var confirmingQuit = false {
        willSet { objectWillChange.send() }
    }

    @objc init(appName: String, hostName: String, onScreenControlsAvailable: Bool) {
        self.appName = appName
        self.hostName = hostName
        self.onScreenControlsAvailable = onScreenControlsAvailable
    }
}

/// The menu opened by the left-edge swipe during a stream: the app and its
/// connection, Disconnect and Quit, the keyboard, on-screen controls and
/// statistics, and keys a touch keyboard cannot send.
///
/// It covers the stream, so no touch reaches the stream while it is open.
/// Tapping outside the panel closes it. Create it through
/// `MoonlightUI.streamMenuViewController`.
struct StreamMenuView: View {
    @ObservedObject var state: StreamMenuState
    /// Weak, because the delegate owns the controller that hosts this view.
    weak var delegate: StreamMenuDelegate?

    @AccessibilityFocusState private var quitQuestionFocused: Bool

    /// Height of the compact panel's content, measured, so the panel can be
    /// as tall as its content rather than the whole screen.
    @State private var compactContentHeight: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.height < Theme.compactHeightThreshold
            let margin: CGFloat = compact ? 8 : 12
            ZStack(alignment: .topLeading) {
                Theme.streamScrim
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { delegate?.streamMenuClose() }
                    // The Close button does the same for VoiceOver.
                    .accessibilityHidden(true)

                panel(compact: compact, maxHeight: proxy.size.height - 2 * margin)
                    .padding(margin)
            }
        }
        .tint(Theme.accent)
        .accessibilityAction(.escape) { delegate?.streamMenuClose() }
    }

    // MARK: - Layouts

    /// `Stream.dc.html` on the inner display: one column, the full height of
    /// the screen. `StreamOuter.dc.html` below the compact height threshold:
    /// Disconnect, Quit and the settings on the left, the keys on the right,
    /// as tall as that content and scrolling only past `maxHeight`.
    ///
    /// Disconnect comes first in both, so that leaving the stream stays one
    /// swipe and one tap (owner decision for this menu; the mockups put it last).
    private func panel(compact: Bool, maxHeight: CGFloat) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                if compact {
                    HStack(alignment: .top, spacing: 10) {
                        VStack(spacing: 14) {
                            streamActions
                            settings
                        }
                        .frame(width: 236)
                        sendKeys(columns: 1)
                    }
                } else {
                    streamActions
                    settings
                    sendKeys(columns: 2)
                }
            }
            .padding(.vertical, compact ? 16 : 18)
            .padding(.horizontal, compact ? 12 : 14)
            .background(GeometryReader { content in
                Color.clear.preference(key: MenuContentHeightKey.self, value: content.size.height)
            })
        }
        .onPreferenceChange(MenuContentHeightKey.self) { compactContentHeight = $0 }
        // iOS 15 has no way to size a ScrollView to its content, so the
        // measured height is applied, capped at the room there is
        .frame(width: compact ? 452 : 310,
               height: compact && compactContentHeight > 0 ? min(compactContentHeight, maxHeight) : nil)
        .background(Theme.menuBackground, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: .black.opacity(0.5), radius: 30, y: 20)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Stream menu")
        .accessibilityAddTraits(.isModal)
    }

    // MARK: - Parts

    private var header: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(state.appName)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Theme.label)
                    .lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 6) {
                    Circle()
                        .fill(state.connectionPoor ? Theme.warning : Theme.success)
                        .frame(width: 7, height: 7)
                        .accessibilityHidden(true)
                    // The words carry the state; the dot only repeats it.
                    Text("\(state.hostName) · connection \(state.connectionPoor ? "poor" : "good")")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.secondaryLabel)
                        .lineLimit(1)
                }
                .accessibilityElement(children: .combine)
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                delegate?.streamMenuClose()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.secondaryLabel)
                    .frame(width: 30, height: 30)
                    .background(Theme.menuChip, in: Circle())
                    .frame(width: Theme.minimumTapTarget, height: Theme.minimumTapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, -6)
            .accessibilityLabel("Close menu")
            .accessibilityHint("Returns to the stream")
        }
    }

    /// Disconnect, then Quit. Quit asks for confirmation in place of both, so
    /// the panel keeps its height and fits the outer display.
    private var streamActions: some View {
        VStack(spacing: 0) {
            if state.confirmingQuit {
                quitConfirmation
            } else {
                Button {
                    delegate?.streamMenuDisconnect()
                } label: {
                    MenuRow(icon: "rectangle.portrait.and.arrow.right",
                            iconColor: Theme.label,
                            title: "Disconnect",
                            subtitle: "\(state.appName) keeps running",
                            minHeight: 54)
                }
                .buttonStyle(MenuRowButtonStyle())
                separator
                Button {
                    state.confirmingQuit = true
                } label: {
                    MenuRow(icon: "xmark.circle",
                            iconColor: Theme.destructive,
                            title: "Quit \(state.appName)",
                            titleColor: Theme.destructive)
                }
                .buttonStyle(MenuRowButtonStyle())
                .accessibilityHint("Asks for confirmation first")
            }
        }
        .background(Theme.menuGroupBackground, in: groupShape)
        .clipShape(groupShape)
    }

    private var quitConfirmation: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Quit \(state.appName)?")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.label)
                Text("\(state.appName) closes on \(state.hostName). Anything not saved in it is lost.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.secondaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityFocused($quitQuestionFocused)
            // VoiceOver reads the question as soon as it replaces Quit
            .onAppear { quitQuestionFocused = true }

            HStack(spacing: 8) {
                Button {
                    state.confirmingQuit = false
                } label: {
                    Text("Cancel")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.label)
                        .frame(maxWidth: .infinity, minHeight: Theme.minimumTapTarget)
                        .background(Theme.menuChip, in: chipShape)
                        .contentShape(chipShape)
                }
                .buttonStyle(.plain)

                Button {
                    delegate?.streamMenuQuitApp()
                } label: {
                    Text("Quit")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .frame(maxWidth: .infinity, minHeight: Theme.minimumTapTarget)
                        .background(Theme.destructive, in: chipShape)
                        .contentShape(chipShape)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Quit \(state.appName)")
            }
        }
        .padding(14)
    }

    /// Keyboard, on-screen controls and statistics.
    private var settings: some View {
        VStack(spacing: 0) {
            Button {
                delegate?.streamMenuShowKeyboard()
            } label: {
                MenuRow(icon: "keyboard", title: "Keyboard")
            }
            .buttonStyle(MenuRowButtonStyle())
            separator
            onScreenControlsRow
            separator
            Button {
                delegate?.streamMenuSetStatisticsEnabled(!state.statisticsEnabled)
            } label: {
                MenuRow(icon: "chart.bar",
                        title: "Statistics",
                        value: state.statisticsEnabled ? "On" : "Off",
                        valueColor: state.statisticsEnabled ? Theme.success : Theme.secondaryLabel)
            }
            .buttonStyle(MenuRowButtonStyle())
            .accessibilityHint("Shows or hides the stream statistics")
        }
        .background(Theme.menuGroupBackground, in: groupShape)
        .clipShape(groupShape)
    }

    @ViewBuilder
    private var onScreenControlsRow: some View {
        if state.onScreenControlsAvailable {
            Menu {
                Picker("On-screen controls", selection: Binding(
                    get: { state.onScreenControlsLevel },
                    set: { delegate?.streamMenuSetOnScreenControlsLevel($0) })) {
                    ForEach(OnScreenControlsLevel.choices, id: \.rawValue) { level in
                        Text(OnScreenControlsLevel.name(of: level.rawValue)).tag(level.rawValue)
                    }
                }
            } label: {
                MenuRow(icon: "gamecontroller",
                        title: "On-screen controls",
                        value: OnScreenControlsLevel.name(of: state.onScreenControlsLevel))
            }
        } else {
            // Explained rather than hidden, so the item is where people
            // expect it
            MenuRow(icon: "gamecontroller",
                    iconColor: Theme.pendingLabel,
                    title: "On-screen controls",
                    titleColor: Theme.pendingLabel,
                    subtitle: OnScreenControlsLevel.unavailableInTouchscreenMode,
                    value: "Off")
                .accessibilityElement(children: .combine)
        }
    }

    /// Keys and combinations a touch keyboard cannot send.
    private func sendKeys(columns: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("SEND KEYS")
                .font(.system(size: 12, weight: .semibold))
                .kerning(0.4)
                .foregroundStyle(Theme.detailLabel)
                .padding(.leading, 2)
                .accessibilityAddTraits(.isHeader)
                .accessibilityLabel("Send keys")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns),
                      alignment: .leading,
                      spacing: 8) {
                ForEach(SendKey.allCases, id: \.self) { key in
                    Button {
                        delegate?.streamMenuSendKeyCombination(key.keyCodes)
                    } label: {
                        Text(key.title)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.label)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, minHeight: Theme.minimumTapTarget)
                            .background(Theme.menuChip, in: chipShape)
                            .contentShape(chipShape)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Send \(key.spokenName)")
                }
            }
        }
        .padding(.horizontal, 4)
    }

    private var separator: some View {
        Theme.menuSeparator
            .frame(height: 1)
            .padding(.leading, 46)
    }

    private var groupShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
    }

    private var chipShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
    }
}

// MARK: - Send keys

private extension StreamMenuView {
    /// In the menu's order: two per row in the two-column layout, so the
    /// task keys sit beside each other.
    enum SendKey: CaseIterable {
        case ctrlAltDelete
        case taskManager
        case altTab
        case taskView
        case windows
        case escape

        var title: String {
            switch self {
            case .ctrlAltDelete: return "Ctrl+Alt+Del"
            case .taskManager: return "Task Manager"
            case .taskView: return "Task View"
            case .windows: return "Win"
            case .altTab: return "Alt+Tab"
            case .escape: return "Esc"
            }
        }

        var spokenName: String {
            switch self {
            case .ctrlAltDelete: return "Control Alt Delete"
            case .taskManager: return "Control Shift Escape, Task Manager"
            case .taskView: return "Windows Tab, Task View"
            case .windows: return "Windows key"
            case .altTab: return "Alt Tab"
            case .escape: return "Escape"
            }
        }

        /// Windows virtual-key codes, pressed in this order. The same codes
        /// the keyboard toolbar sends (StreamView): left Control 0xA2, left
        /// Alt 0xA4, left Shift 0xA0, Delete 0x2E, left Windows 0x5B,
        /// Tab 0x09, Escape 0x1B. Task Manager is Ctrl+Shift+Esc, which opens
        /// it directly; Task View is Win+Tab, which shows every window to
        /// pick from, where Alt+Tab only flips to the previous one.
        var keyCodes: [NSNumber] {
            switch self {
            case .ctrlAltDelete: return [0xA2, 0xA4, 0x2E]
            case .taskManager: return [0xA2, 0xA0, 0x1B]
            case .taskView: return [0x5B, 0x09]
            case .windows: return [0x5B]
            case .altTab: return [0xA4, 0x09]
            case .escape: return [0x1B]
            }
        }
    }
}

// MARK: - Rows

/// One row of a stream menu group: an icon, a title with an optional second
/// line, and an optional value on the right.
private struct MenuRow: View {
    let icon: String
    var iconColor: Color = Theme.accent
    let title: String
    var titleColor: Color = Theme.label
    var subtitle: String?
    var value: String?
    var valueColor: Color = Theme.secondaryLabel
    var minHeight: CGFloat = 46

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(iconColor)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 15))
                    .foregroundStyle(titleColor)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.secondaryLabel)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            if let value {
                Text(value)
                    .font(.system(size: 15))
                    .foregroundStyle(valueColor)
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: max(minHeight, Theme.minimumTapTarget))
        .contentShape(Rectangle())
    }
}

/// Highlights a row while it is pressed.
private struct MenuRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Theme.menuGroupBackground : Color.clear)
    }
}

/// Height of the stream menu's content, read by the compact layout.
private struct MenuContentHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
