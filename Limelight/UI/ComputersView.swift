//
//  ComputersView.swift
//  Moonlight
//
//  Copyright (c) 2026 Moonlight Stream. All rights reserved.
//

import SwiftUI
import UIKit

/// Whether a host answers, as `TemporaryHost.state` says.
@objc(ComputerStatus)
enum ComputerStatus: Int {
    /// `StateUnknown`: not polled yet.
    case checking
    case online
    case offline
}

/// What Wake-on-LAN can do for an offline host.
@objc(ComputerWake)
enum ComputerWake: Int {
    /// Its MAC address is known, so a wake packet can be sent.
    case available
    /// A wake packet was sent from the card and the host is still offline.
    case sent
    /// Its MAC address is unknown, so no wake packet can be sent.
    case macUnknown
}

/// One host as the Computers list shows it: only what Moonlight knows.
/// Immutable; MainFrameViewController makes new cards when a host changes.
@objc(ComputerCard)
final class ComputerCard: NSObject {
    /// The host's uuid.
    @objc let hostID: String
    @objc let name: String
    @objc let status: ComputerStatus
    /// Paired with this device. Shown only while the host is online, when
    /// the pair state is current.
    @objc let paired: Bool
    /// The app the host runs, when its app list knows it.
    @objc let runningAppName: String?
    /// The address Moonlight uses for the host.
    @objc let address: String?
    @objc let wake: ComputerWake

    @objc init(hostID: String, name: String, status: ComputerStatus, paired: Bool,
               runningAppName: String?, address: String?, wake: ComputerWake) {
        self.hostID = hostID
        self.name = name
        self.status = status
        self.paired = paired
        self.runningAppName = runningAppName
        self.address = address
        self.wake = wake
    }

    /// Cards are compared on every refresh, so an unchanged list redraws nothing.
    override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? ComputerCard else {
            return false
        }
        return hostID == other.hostID && name == other.name && status == other.status &&
            paired == other.paired && runningAppName == other.runningAppName &&
            address == other.address && wake == other.wake
    }

    override var hash: Int {
        hostID.hash
    }

    /// What the card does when tapped.
    fileprivate var kind: Kind {
        switch status {
        case .checking:
            return .checking
        case .offline:
            return .offline
        case .online:
            if !paired {
                return .notPaired
            }
            return runningAppName != nil ? .running : .ready
        }
    }

    fileprivate enum Kind {
        /// Opens the app library; Resume is a separate button.
        case running
        /// Opens the app library.
        case ready
        /// Starts pairing.
        case notPaired
        /// Sends a wake packet.
        case offline
        /// Keeps the host list's old tap: the host menu.
        case checking
    }
}

/// What the Computers list shows.
///
/// MainFrameViewController owns it and updates it on the main thread.
@MainActor
@objc(ComputersState)
final class ComputersState: NSObject, ObservableObject {
    /// The hosts, in the host list's order.
    @objc var cards: [ComputerCard] = [] {
        willSet { objectWillChange.send() }
    }

    /// Discovery is running, so more hosts may appear.
    @objc var discovering = false {
        willSet { objectWillChange.send() }
    }
}

/// What the Computers list's controls do. MainFrameViewController implements
/// it with the code paths the UIKit host list used.
@MainActor
@objc(ComputersDelegate)
protocol ComputersDelegate: AnyObject {
    /// A card was tapped. `frame` is the card in window coordinates, for
    /// anchoring a sheet on iPad.
    @objc(computersDidTapHostWithID:frame:)
    func computersDidTapHost(withID hostID: String, frame: CGRect)

    /// Resume was tapped on the card of a host that runs an app.
    @objc(computersResumeHostWithID:)
    func computersResumeHost(withID hostID: String)

    /// The long-press menu of the host, built by the method that builds the
    /// UIKit host menu. Nil shows no menu.
    @objc(computersMenuForHostWithID:)
    func computersMenu(forHostWithID hostID: String) -> ActionMenu?

    /// Add computer manually.
    @objc(computersAddComputer)
    func computersAddComputer()

    /// Setup help.
    @objc(computersOpenSetupHelp)
    func computersOpenSetupHelp()
}

/// The hosts on this network as cards (`Main.dc.html`), or as rows when the
/// height is short (`HostsOuter.dc.html`), with Add computer manually and
/// Setup help.
///
/// The UIKit navigation bar above it has the title, Add and Settings. Create
/// it through `MoonlightUI.computersViewController`.
struct ComputersView: View {
    @ObservedObject var state: ComputersState
    /// Weak, because the delegate owns the controller that hosts this view.
    weak var delegate: ComputersDelegate?

    /// Card frames for anchoring the iPad sheet. Not observed: a scroll
    /// updates them without redrawing anything.
    @State private var cardFrames = CardFrames()

    var body: some View {
        GeometryReader { proxy in
            let metrics = proxy.size.height < Theme.compactHeightThreshold ? Metrics.compact : Metrics.regular
            ScrollView {
                VStack(alignment: .leading, spacing: metrics.sectionSpacing) {
                    sectionHeader(metrics: metrics)
                    if state.cards.isEmpty {
                        emptyState(metrics: metrics)
                    } else if metrics.isCompact {
                        rows
                    } else {
                        cardGrid(metrics: metrics)
                    }
                    addComputer(metrics: metrics)
                    Spacer(minLength: 0)
                    footer
                }
                .padding(.top, metrics.topPadding)
                .padding(.leading, metrics.leadingPadding)
                .padding(.trailing, metrics.trailingPadding)
                .padding(.bottom, metrics.bottomPadding)
                // The footer sits at the bottom when everything fits
                .frame(minHeight: proxy.size.height, alignment: .top)
            }
            .onPreferenceChange(CardFrameKey.self) { frames in
                cardFrames.frames.merge(frames) { $1 }
            }
        }
        .background(Theme.screenBackground.ignoresSafeArea())
        .tint(Theme.accent)
    }

    // MARK: - Section header, add, footer

    private func sectionHeader(metrics: Metrics) -> some View {
        HStack(spacing: 8) {
            if state.discovering {
                ProgressView()
                    .controlSize(.small)
                    .tint(Theme.detailLabel)
                    .accessibilityHidden(true)
            }
            Text(state.discovering ? "On this network · looking for more" : "On this network")
                .font(.system(size: 13, weight: .semibold))
                .kerning(0.4)
                .textCase(.uppercase)
                .foregroundStyle(Theme.detailLabel)
                .lineLimit(1)
        }
        .padding(.leading, metrics.isCompact ? 4 : 0)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private func addComputer(metrics: Metrics) -> some View {
        Button {
            delegate?.computersAddComputer()
        } label: {
            if metrics.isCompact {
                HStack(spacing: 10) {
                    Image(systemName: "plus")
                        .font(.system(size: 17, weight: .semibold))
                    Text("Add computer manually")
                        .font(.system(size: 16, weight: .semibold))
                }
                .foregroundStyle(Theme.accent)
                .padding(.leading, 6)
                .padding(.trailing, 8)
                .frame(minHeight: Theme.minimumTapTarget)
                .contentShape(Rectangle())
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "plus")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                    Text("Add computer manually")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.label)
                    Text("By IP address or host name")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.detailLabel)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 56)
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Theme.outline, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])))
                .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Add computer manually")
        .accessibilityHint("By IP address or host name")
        .accessibilityAddTraits(.isButton)
    }

    private var footer: some View {
        HStack(alignment: .center, spacing: 12) {
            Text("Computers running Sunshine on this Wi-Fi appear here automatically.")
                .font(.system(size: 13))
                .foregroundStyle(Theme.detailLabel)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button {
                delegate?.computersOpenSetupHelp()
            } label: {
                Text("Setup help")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .padding(.leading, 12)
                    .padding(.trailing, 4)
                    .frame(minHeight: Theme.minimumTapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    /// No hosts yet: what is happening and what to do.
    private func emptyState(metrics: Metrics) -> some View {
        HStack(spacing: 14) {
            HostIcon(style: .offline, size: metrics.iconSize, cornerRadius: metrics.iconCornerRadius)
            VStack(alignment: .leading, spacing: 3) {
                Text(state.discovering ? "Looking for computers" : "No computers found")
                    .font(.system(size: metrics.nameSize, weight: .semibold))
                    .foregroundStyle(Theme.label)
                Text("Start Sunshine on your PC, or add it by its address.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.secondaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(Theme.groupedBackground, in: RoundedRectangle(cornerRadius: metrics.groupCornerRadius, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    // MARK: - Cards (inner display)

    private func cardGrid(metrics: Metrics) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: Metrics.minimumCardWidth), spacing: 16, alignment: .top)],
                  spacing: 16) {
            ForEach(state.cards, id: \.hostID) { card in
                cardView(card)
                    .background(frameReader(for: card))
                    .contextMenu {
                        if let menu = delegate?.computersMenu(forHostWithID: card.hostID) {
                            ActionMenuContent(menu: menu)
                        }
                    }
            }
        }
    }

    @ViewBuilder
    private func cardView(_ card: ComputerCard) -> some View {
        if card.kind == .running {
            // The card opens the library; Resume is its own button beside
            // it, never inside it.
            VStack(spacing: 0) {
                Button {
                    tap(card)
                } label: {
                    cardBody(card)
                }
                .buttonStyle(CardButtonStyle())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(accessibilityLabel(for: card))
                .accessibilityAddTraits(.isButton)

                cardFooter {
                    HStack(spacing: 7) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.success)
                        Text("\(card.runningAppName ?? "") running")
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.label)
                            .lineLimit(1)
                    }
                    .accessibilityHidden(true)
                } trailing: {
                    resumeButton(card, compact: false)
                }
            }
            .background(Theme.groupedBackground)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        } else {
            Button {
                tap(card)
            } label: {
                VStack(spacing: 0) {
                    cardBody(card)
                    cardFooter {
                        footerNote(card)
                    } trailing: {
                        trailingLabel(card)
                    }
                }
            }
            .buttonStyle(CardButtonStyle())
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityLabel(for: card))
            .accessibilityAddTraits(.isButton)
        }
    }

    /// Icon, name, status and address, with a chevron when it opens the library.
    private func cardBody(_ card: ComputerCard) -> some View {
        HStack(spacing: 14) {
            HostIcon(style: HostIcon.Style(card), size: 44, cornerRadius: 12)
            VStack(alignment: .leading, spacing: 3) {
                Text(card.name)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(card.status == .offline ? Theme.calloutLabel : Theme.label)
                    .lineLimit(1)
                statusLine(card)
                if let address = card.address {
                    Text(address)
                        .font(.system(size: 13).monospacedDigit())
                        .foregroundStyle(Theme.detailLabel)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if card.kind == .running || card.kind == .ready {
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Theme.detailLabel)
            }
        }
        .padding(.top, 16)
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func statusLine(_ card: ComputerCard) -> some View {
        HStack(spacing: 6) {
            switch card.status {
            case .online where card.paired:
                Circle()
                    .fill(Theme.success)
                    .frame(width: 8, height: 8)
                Text("Online · Paired")
                    .foregroundStyle(Theme.calloutLabel)
            case .online:
                Image(systemName: "lock")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.warning)
                Text("Online · Not paired")
                    .foregroundStyle(Theme.warning)
            case .offline:
                Circle()
                    .strokeBorder(Theme.pendingLabel, lineWidth: 1.5)
                    .frame(width: 8, height: 8)
                Text("Offline")
                    .foregroundStyle(Theme.secondaryLabel)
            case .checking:
                ProgressView()
                    .controlSize(.mini)
                    .tint(Theme.secondaryLabel)
                Text("Checking…")
                    .foregroundStyle(Theme.secondaryLabel)
            }
        }
        .font(.system(size: 13))
        .lineLimit(1)
    }

    private func cardFooter<Note: View, Trailing: View>(@ViewBuilder note: () -> Note,
                                                        @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: 12) {
            note()
            Spacer(minLength: 0)
            trailing()
        }
        .frame(minHeight: Theme.minimumTapTarget)
        .padding(.top, 10)
        .padding(.bottom, 14)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Theme.fill)
                .frame(height: 1)
        }
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private func footerNote(_ card: ComputerCard) -> some View {
        switch card.kind {
        case .running:
            EmptyView()
        case .ready:
            HStack(spacing: 7) {
                Image(systemName: "play.circle")
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.accent)
                Text("Ready to stream")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.label)
            }
        case .notPaired:
            note("Pair once to stream")
        case .offline:
            switch card.wake {
            case .available:
                note("Wakes over the network")
            case .sent:
                note("Wake packet sent · waiting")
            case .macUnknown:
                note("Can't wake: MAC address unknown")
            }
        case .checking:
            note("Waiting for it to answer")
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 14))
            .foregroundStyle(Theme.detailLabel)
            .lineLimit(1)
    }

    /// The card's action as a label: it is not a control of its own.
    @ViewBuilder
    private func trailingLabel(_ card: ComputerCard) -> some View {
        switch card.kind {
        case .notPaired:
            HStack(spacing: 4) {
                Text("Pair")
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
            }
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Theme.accent)
        case .offline where card.wake != .macUnknown:
            HStack(spacing: 6) {
                Image(systemName: "power")
                    .font(.system(size: 13, weight: .bold))
                Text(card.wake == .sent ? "Send again" : "Wake")
            }
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Theme.accent)
        default:
            EmptyView()
        }
    }

    private func resumeButton(_ card: ComputerCard, compact: Bool) -> some View {
        Button {
            delegate?.computersResumeHost(withID: card.hostID)
        } label: {
            HStack(spacing: compact ? 7 : 8) {
                Image(systemName: "play.fill")
                    .font(.system(size: compact ? 11 : 12))
                Text("Resume")
                    .font(.system(size: 15, weight: .semibold))
            }
            .foregroundStyle(Theme.onAccent)
            .padding(.horizontal, compact ? 16 : 20)
            .frame(minHeight: Theme.minimumTapTarget)
            .background(Theme.accent, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Resume \(card.runningAppName ?? "") on \(card.name)")
    }

    // MARK: - Rows (outer display)

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(Array(state.cards.enumerated()), id: \.element.hostID) { index, card in
                if index > 0 {
                    Rectangle()
                        .fill(Theme.rowSeparator)
                        .frame(height: 1)
                        .padding(.leading, 70)
                }
                row(card)
                    .background(frameReader(for: card))
                    .contextMenu {
                        if let menu = delegate?.computersMenu(forHostWithID: card.hostID) {
                            ActionMenuContent(menu: menu)
                        }
                    }
            }
        }
        .background(Theme.groupedBackground)
        .clipShape(RoundedRectangle(cornerRadius: Metrics.compact.groupCornerRadius, style: .continuous))
    }

    private func row(_ card: ComputerCard) -> some View {
        HStack(spacing: 0) {
            Button {
                tap(card)
            } label: {
                HStack(spacing: 14) {
                    HostIcon(style: HostIcon.Style(card), size: 42, cornerRadius: 11)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(card.name)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(card.status == .offline ? Theme.calloutLabel : Theme.label)
                            .lineLimit(1)
                        rowSubtitle(card)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if card.kind == .running || card.kind == .ready {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Theme.detailLabel)
                    } else {
                        trailingLabel(card)
                    }
                }
                .padding(.leading, 14)
                .padding(.trailing, card.kind == .running ? 10 : 14)
                .frame(minHeight: 62)
                .contentShape(Rectangle())
            }
            .buttonStyle(CardButtonStyle(background: .clear))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityLabel(for: card))
            .accessibilityAddTraits(.isButton)

            if card.kind == .running {
                resumeButton(card, compact: true)
                    .padding(.trailing, 14)
            }
        }
    }

    /// One line: status, what it does or runs, and the address.
    private func rowSubtitle(_ card: ComputerCard) -> some View {
        var parts: [Text] = []
        switch card.kind {
        case .running:
            parts = [Text("Online"), Text("\(card.runningAppName ?? "") running")]
        case .ready:
            parts = [Text("Online"), Text("Ready to stream")]
        case .notPaired:
            parts = [Text("Not paired").foregroundColor(Theme.warning)]
        case .offline:
            switch card.wake {
            case .available:
                parts = [Text("Offline")]
            case .sent:
                parts = [Text("Wake packet sent · waiting")]
            case .macUnknown:
                parts = [Text("Offline · MAC address unknown")]
            }
        case .checking:
            parts = [Text("Checking…")]
        }
        if let address = card.address {
            parts.append(Text(address))
        }
        let line = parts.dropFirst().reduce(parts[0]) { $0 + Text(" · ") + $1 }
        return HStack(spacing: 5) {
            if card.status == .online && card.paired {
                Circle()
                    .fill(Theme.success)
                    .frame(width: 7, height: 7)
            }
            line
                .font(.system(size: 13).monospacedDigit())
                .foregroundStyle(Theme.detailLabel)
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }

    // MARK: - Shared

    private func tap(_ card: ComputerCard) {
        delegate?.computersDidTapHost(withID: card.hostID, frame: cardFrames.frames[card.hostID] ?? .zero)
    }

    private func frameReader(for card: ComputerCard) -> some View {
        GeometryReader { proxy in
            Color.clear.preference(key: CardFrameKey.self, value: [card.hostID: proxy.frame(in: .global)])
        }
    }

    /// Like the mockups' aria-labels: name, state, then what a tap does.
    private func accessibilityLabel(for card: ComputerCard) -> String {
        switch card.kind {
        case .running:
            return "\(card.name), online, paired, \(card.runningAppName ?? "") running. Open app library"
        case .ready:
            return "\(card.name), online, paired, ready to stream. Open app library"
        case .notPaired:
            return "\(card.name), online, not paired. Pair"
        case .offline:
            switch card.wake {
            case .available:
                return "\(card.name), offline. Wake"
            case .sent:
                return "\(card.name), offline, wake packet sent. Send again"
            case .macUnknown:
                return "\(card.name), offline, MAC address unknown, can't wake"
            }
        case .checking:
            return "\(card.name), checking. Show options"
        }
    }
}

// MARK: - Layout metrics

private extension ComputersView {
    /// Measurements from `Main.dc.html` (regular) and `HostsOuter.dc.html`
    /// (compact, below `Theme.compactHeightThreshold`).
    struct Metrics {
        let isCompact: Bool
        let topPadding: CGFloat
        let leadingPadding: CGFloat
        let trailingPadding: CGFloat
        let bottomPadding: CGFloat
        let sectionSpacing: CGFloat
        let iconSize: CGFloat
        let iconCornerRadius: CGFloat
        let nameSize: CGFloat
        let groupCornerRadius: CGFloat

        /// Cards are at least this wide: 2 columns on the inner display.
        static let minimumCardWidth: CGFloat = 270

        static let regular = Metrics(isCompact: false, topPadding: 16, leadingPadding: 24, trailingPadding: 32,
                                     bottomPadding: 6, sectionSpacing: 14, iconSize: 44, iconCornerRadius: 12,
                                     nameSize: 19, groupCornerRadius: 20)

        static let compact = Metrics(isCompact: true, topPadding: 12, leadingPadding: 16, trailingPadding: 20,
                                     bottomPadding: 4, sectionSpacing: 10, iconSize: 42, iconCornerRadius: 11,
                                     nameSize: 17, groupCornerRadius: 16)
    }
}

/// The display glyph on a rounded square: accent for a paired online host,
/// plain for one to pair or still checking, dimmed for an offline one.
private struct HostIcon: View {
    enum Style {
        case paired
        case plain
        case offline

        init(_ card: ComputerCard) {
            switch card.status {
            case .online:
                self = card.paired ? .paired : .plain
            case .checking:
                self = .plain
            case .offline:
                self = .offline
            }
        }
    }

    let style: Style
    let size: CGFloat
    let cornerRadius: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        Image(systemName: "display")
            .font(.system(size: size * 0.5, weight: .regular))
            .foregroundStyle(foreground)
            .frame(width: size, height: size)
            .background(background, in: shape)
            .overlay {
                if style == .offline {
                    shape.strokeBorder(Theme.fill, lineWidth: 1)
                }
            }
            .accessibilityHidden(true)
    }

    private var foreground: Color {
        switch style {
        case .paired:
            return Theme.accent
        case .plain:
            return Theme.label
        case .offline:
            return Theme.pendingLabel
        }
    }

    private var background: Color {
        switch style {
        case .paired:
            return Theme.accentIconBackground
        case .plain:
            return Theme.fill
        case .offline:
            return Theme.offlineIconBackground
        }
    }
}

/// A card's background, lighter while pressed.
private struct CardButtonStyle: ButtonStyle {
    var background: Color = Theme.groupedBackground

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Theme.pressedBackground : background)
            .contentShape(Rectangle())
    }
}

/// Frames of the cards in window coordinates, by host id.
private final class CardFrames {
    var frames: [String: CGRect] = [:]
}

private struct CardFrameKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]

    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}
