//
//  AppLibraryView.swift
//  Moonlight
//
//  Copyright (c) 2026 Moonlight Stream. All rights reserved.
//

import SwiftUI
import UIKit

/// The app menu actions the library offers. Each one runs the
/// MainFrameViewController method that the long-press alert uses for it.
@objc(AppLibraryAction)
enum AppLibraryAction: Int {
    /// Launch App, Resume App or Resume Running App (`launchOrResumeApp:runningApp:`).
    case launchOrResume
    /// Quit App or Quit Running App and Start (`quitRunningApp:thenStartApp:`).
    case quit
    /// Hide App or Show App (`toggleHiddenForApp:`).
    case toggleHidden
}

/// What the app library's controls do. MainFrameViewController implements it
/// with the code paths the UIKit app grid used; the library only decides
/// when to call them.
@MainActor
@objc(AppLibraryDelegate)
protocol AppLibraryDelegate: AnyObject {
    /// A tile was tapped: `appClicked:view:`. `frame` is the tile in window
    /// coordinates, for anchoring the choice sheet on iPad.
    @objc(appLibraryDidTapAppWithID:frame:)
    func appLibraryDidTapApp(withID appID: String, frame: CGRect)

    /// Run `action` on the app `appID`. `runningAppID` is the running app the
    /// library showed when the action was chosen (nil for none), which is the
    /// app the long-press alert would have captured.
    @objc(appLibraryPerformAction:appID:runningAppID:)
    func appLibraryPerform(_ action: AppLibraryAction, appID: String, runningAppID: String?)

    /// The Show hidden apps switch changed.
    @objc(appLibrarySetShowHiddenApps:)
    func appLibrarySetShowHiddenApps(_ show: Bool)
}

/// One app as the library shows it. Immutable: the caller makes new tiles
/// when an app changes.
@objc(AppLibraryTile)
final class AppLibraryTile: NSObject {
    @objc let appID: String
    @objc let name: String
    /// Box art from the local cache; nil (no art, or the blank GameStream
    /// picture) shows the app name on a placeholder instead.
    @objc let boxArt: UIImage?
    @objc let hidden: Bool

    @objc init(appID: String, name: String, boxArt: UIImage?, hidden: Bool) {
        self.appID = appID
        self.name = name
        self.boxArt = boxArt
        self.hidden = hidden
    }
}

/// What the app library shows.
///
/// MainFrameViewController owns it, fills it from the selected host and
/// updates it on the main thread.
@MainActor
@objc(AppLibraryState)
final class AppLibraryState: NSObject, ObservableObject {
    @objc var hostName = "" {
        willSet { objectWillChange.send() }
    }

    /// The apps in the grid, in order. Hidden apps are included only while
    /// the switch is on, and an app hidden from the grid stays until the list
    /// is rebuilt, as in the UIKit grid.
    @objc var tiles: [AppLibraryTile] = [] {
        willSet { objectWillChange.send() }
    }

    /// The app the host runs, from any of its apps, hidden or not.
    @objc var runningApp: AppLibraryTile? {
        willSet {
            objectWillChange.send()
            if newValue?.appID != runningApp?.appID {
                confirmingQuit = false
            }
        }
    }

    /// Apps on the host that are not hidden, and apps that are.
    @objc var visibleAppCount = 0 {
        willSet { objectWillChange.send() }
    }
    @objc var hiddenAppCount = 0 {
        willSet { objectWillChange.send() }
    }

    @objc var showHiddenApps = false {
        willSet { objectWillChange.send() }
    }

    /// The resolution and frame rate the next stream would use, in pixels,
    /// computed the way the stream computes them. Zero while unknown, which
    /// hides the line.
    @objc var streamWidth = 0 {
        willSet { objectWillChange.send() }
    }
    @objc var streamHeight = 0 {
        willSet { objectWillChange.send() }
    }
    @objc var streamFrameRate = 0 {
        willSet { objectWillChange.send() }
    }
    /// Whether that resolution comes from a match-display setting.
    @objc var streamFillsDisplay = false {
        willSet { objectWillChange.send() }
    }

    /// Filters the grid by name. Client-side only and not saved.
    @objc var searchText = "" {
        willSet { objectWillChange.send() }
    }

    /// Whether the banner asks to confirm quitting the running app.
    var confirmingQuit = false {
        willSet { objectWillChange.send() }
    }
}

/// The apps of the selected host: what it runs now, a search field, the
/// Show hidden apps switch and a grid of box art.
///
/// The UIKit navigation bar above it keeps the host name, the way back to the
/// computers and Settings. Create it through `MoonlightUI.appLibraryViewController`.
struct AppLibraryView: View {
    @ObservedObject var state: AppLibraryState
    /// Weak, because the delegate owns the controller that hosts this view.
    weak var delegate: AppLibraryDelegate?

    /// Tile frames for anchoring the iPad choice sheet. Not observed: a
    /// scroll updates them without redrawing anything.
    @State private var tileFrames = TileFrames()

    var body: some View {
        GeometryReader { proxy in
            let metrics = proxy.size.height < Theme.compactHeightThreshold ? Metrics.compact : Metrics.regular
            VStack(alignment: .leading, spacing: metrics.rowSpacing) {
                if let runningApp = state.runningApp {
                    banner(runningApp, metrics: metrics)
                }
                toolbar(metrics: metrics)
                grid(metrics: metrics)
            }
            .padding(.top, metrics.topPadding)
            .padding(.leading, metrics.leadingPadding)
            .padding(.trailing, metrics.trailingPadding)
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
        }
        .background(Color.black.ignoresSafeArea())
        .tint(Theme.accent)
    }

    // MARK: - Running now

    /// The running app with Quit and Resume. Quit asks for confirmation in
    /// place of the buttons, as the stream menu does.
    private func banner(_ app: AppLibraryTile, metrics: Metrics) -> some View {
        HStack(spacing: metrics.bannerSpacing) {
            bannerArt(app, metrics: metrics)
            if state.confirmingQuit {
                quitConfirmation(app, metrics: metrics)
            } else {
                VStack(alignment: .leading, spacing: metrics.bannerTextSpacing) {
                    HStack(spacing: 5) {
                        Image(systemName: "play.fill")
                            .font(.system(size: metrics.runningNowSize - 2))
                            .accessibilityHidden(true)
                        Text("Running now")
                            .font(.system(size: metrics.runningNowSize, weight: .semibold))
                            .kerning(0.4)
                            .textCase(.uppercase)
                    }
                    .foregroundStyle(Theme.success)
                    Text(app.name)
                        .font(.system(size: metrics.bannerTitleSize, weight: .semibold))
                        .foregroundStyle(Theme.label)
                        .lineLimit(1)
                    if let streamDetails = streamDetails(metrics: metrics) {
                        Text(streamDetails)
                            .font(.system(size: metrics.bannerDetailSize))
                            .foregroundStyle(Theme.detailLabel)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)

                Button {
                    state.confirmingQuit = true
                } label: {
                    Text("Quit")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.destructive)
                        .padding(.horizontal, metrics.bannerButtonPadding)
                        .frame(minWidth: Theme.minimumTapTarget, minHeight: Theme.minimumTapTarget)
                        .background(Theme.destructiveFill, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Quit \(app.name)")
                .accessibilityHint("Asks for confirmation first")

                Button {
                    delegate?.appLibraryPerform(.launchOrResume, appID: app.appID, runningAppID: app.appID)
                } label: {
                    HStack(spacing: metrics.resumeIconSpacing) {
                        Image(systemName: "play.fill")
                            .font(.system(size: metrics.resumeIconSize))
                        Text("Resume")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .foregroundStyle(Theme.onAccent)
                    .padding(.horizontal, metrics.resumeButtonPadding)
                    .frame(minHeight: Theme.minimumTapTarget)
                    .background(Theme.accent, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Resume \(app.name)")
            }
        }
        .padding(.vertical, metrics.bannerVerticalPadding)
        .padding(.leading, metrics.bannerVerticalPadding)
        .padding(.trailing, metrics.bannerTrailingPadding)
        .background(Theme.groupedBackground,
                    in: RoundedRectangle(cornerRadius: metrics.bannerCornerRadius, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    /// The app's box art, or a display glyph on the placeholder colour. The
    /// name stands next to it, so it is not repeated here.
    private func bannerArt(_ app: AppLibraryTile, metrics: Metrics) -> some View {
        Group {
            if let boxArt = app.boxArt {
                // Box art is a 3:4 cover; shown whole rather than cropped to
                // the placeholder's landscape slot.
                Image(uiImage: boxArt)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: metrics.bannerArtHeight * 3 / 4, height: metrics.bannerArtHeight)
            } else {
                Image(systemName: "display")
                    .font(.system(size: metrics.bannerArtIconSize, weight: .light))
                    .foregroundStyle(Theme.artPlaceholderIcon)
                    .frame(width: metrics.bannerArtWidth, height: metrics.bannerArtHeight)
                    .background(Theme.artPlaceholder)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: metrics.bannerArtCornerRadius, style: .continuous))
        .accessibilityHidden(true)
    }

    private func quitConfirmation(_ app: AppLibraryTile, metrics: Metrics) -> some View {
        Group {
            VStack(alignment: .leading, spacing: 2) {
                Text("Quit \(app.name)?")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.label)
                    .lineLimit(1)
                Text("\(app.name) closes on \(state.hostName). Anything not saved in it is lost.")
                    .font(.system(size: metrics.bannerDetailSize))
                    .foregroundStyle(Theme.secondaryLabel)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)

            Button {
                state.confirmingQuit = false
            } label: {
                Text("Cancel")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.label)
                    .padding(.horizontal, metrics.bannerButtonPadding)
                    .frame(minHeight: Theme.minimumTapTarget)
                    .background(Theme.fill, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)

            Button {
                state.confirmingQuit = false
                delegate?.appLibraryPerform(.quit, appID: app.appID, runningAppID: app.appID)
            } label: {
                Text("Quit")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.label)
                    .padding(.horizontal, metrics.bannerButtonPadding)
                    .frame(minHeight: Theme.minimumTapTarget)
                    .background(Theme.destructive, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Quit \(app.name)")
        }
    }

    /// "W×H · fps" of the next stream, with "to fill this display" when the
    /// resolution follows the display. Nil until known.
    private func streamDetails(metrics: Metrics) -> String? {
        guard state.streamWidth > 0, state.streamHeight > 0, state.streamFrameRate > 0 else {
            return nil
        }
        let resolution = "\(state.streamWidth)×\(state.streamHeight)"
        let fill = state.streamFillsDisplay ? " to fill this display" : ""
        // The inner display's mockup has room for "Streams at"; the outer
        // display's leaves it out.
        let prefix = metrics.isCompact ? "" : "Streams at "
        return "\(prefix)\(resolution)\(fill) · \(state.streamFrameRate) fps"
    }

    // MARK: - Count, search and switch

    private func toolbar(metrics: Metrics) -> some View {
        HStack(spacing: metrics.toolbarSpacing) {
            Text(countLabel)
                .font(.system(size: 13, weight: .semibold))
                .kerning(0.4)
                .textCase(.uppercase)
                .foregroundStyle(Theme.detailLabel)
                .lineLimit(1)
                .fixedSize()
            Spacer(minLength: 0)
            searchField
                .frame(maxWidth: metrics.searchWidth)
            Toggle(isOn: Binding(get: { state.showHiddenApps },
                                 set: { delegate?.appLibrarySetShowHiddenApps($0) })) {
                HStack(spacing: metrics.switchLabelSpacing) {
                    // Left out on the outer display, so the search field
                    // keeps room for its placeholder; the words carry the meaning.
                    if !metrics.isCompact {
                        Image(systemName: "eye.slash")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(Theme.secondaryLabel)
                            .accessibilityHidden(true)
                    }
                    Text("Show hidden apps")
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.label)
                        .lineLimit(1)
                }
            }
            .toggleStyle(SwitchToggleStyle(tint: Theme.switchOnTrack))
            .fixedSize()
            .frame(minHeight: Theme.minimumTapTarget)
        }
    }

    /// "All apps · N", and "· M hidden" while hidden apps are shown.
    private var countLabel: String {
        var label = "All apps · \(state.visibleAppCount)"
        if state.showHiddenApps {
            label += " · \(state.hiddenAppCount) hidden"
        }
        return label
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.detailLabel)
                .accessibilityHidden(true)
            TextField("", text: $state.searchText, prompt: Text("Search apps").foregroundColor(Theme.detailLabel))
                .font(.system(size: 16))
                .foregroundStyle(Theme.label)
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
                .submitLabel(.search)
                .accessibilityLabel("Search apps")
            if !state.searchText.isEmpty {
                Button {
                    state.searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.detailLabel)
                        .frame(width: Theme.minimumTapTarget, height: Theme.minimumTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, -12)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: Theme.minimumTapTarget)
        .background(Theme.groupedBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - Grid

    /// The tiles that match the search, case-insensitively.
    private var filteredTiles: [AppLibraryTile] {
        let query = state.searchText.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else {
            return state.tiles
        }
        return state.tiles.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    @ViewBuilder
    private func grid(metrics: Metrics) -> some View {
        let tiles = filteredTiles
        if tiles.isEmpty {
            emptyResult
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: metrics.minimumTileWidth),
                                             spacing: metrics.tileColumnSpacing,
                                             alignment: .top)],
                          spacing: metrics.tileRowSpacing) {
                    ForEach(tiles, id: \.appID) { tile in
                        tileButton(tile)
                    }
                }
                .padding(.top, 4)
                .padding(.bottom, metrics.gridBottomPadding)
            }
            .onPreferenceChange(TileFrameKey.self) { frames in
                tileFrames.frames.merge(frames) { $1 }
            }
        }
    }

    /// What the grid says when nothing is in it: every app is hidden, the
    /// search matches nothing, or the host has no apps.
    @ViewBuilder
    private var emptyResult: some View {
        VStack(spacing: 6) {
            if state.tiles.isEmpty && !state.showHiddenApps && state.hiddenAppCount > 0 {
                Text("All apps on \(state.hostName) are hidden")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.label)
                Text("Turn on Show hidden apps to see them.")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.secondaryLabel)
            } else if state.tiles.isEmpty {
                Text("\(state.hostName) has no apps")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.label)
            } else {
                Text("No apps match “\(state.searchText.trimmingCharacters(in: .whitespaces))”")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.label)
            }
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .combine)
    }

    private func tileButton(_ tile: AppLibraryTile) -> some View {
        let running = tile.appID == state.runningApp?.appID
        return Button {
            delegate?.appLibraryDidTapApp(withID: tile.appID, frame: tileFrames.frames[tile.appID] ?? .zero)
        } label: {
            AppTile(tile: tile, running: running)
        }
        .buttonStyle(TileButtonStyle())
        .background(GeometryReader { proxy in
            Color.clear.preference(key: TileFrameKey.self, value: [tile.appID: proxy.frame(in: .global)])
        })
        .contextMenu {
            contextMenuItems(for: tile)
        }
        // The name, then the states the badges show. The placeholder art
        // repeats the name, so the tile is read as one element.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(for: tile, running: running))
        .accessibilityAddTraits(.isButton)
    }

    private func accessibilityLabel(for tile: AppLibraryTile, running: Bool) -> String {
        var label = tile.name
        if running {
            label += ", running"
        }
        if tile.hidden {
            label += ", hidden"
        }
        return label
    }

    /// The long-press menu: the same items, titles and conditions as
    /// `appLongClicked:view:` in MainFrameViewController, which is the
    /// canonical list (tvOS and the tap's choice sheet still use it). A change
    /// there must be made here too.
    @ViewBuilder
    private func contextMenuItems(for tile: AppLibraryTile) -> some View {
        let runningApp = state.runningApp
        let isRunningApp = tile.appID == runningApp?.appID

        Button {
            delegate?.appLibraryPerform(.launchOrResume, appID: tile.appID, runningAppID: runningApp?.appID)
        } label: {
            Label(runningApp == nil ? "Launch App" : (isRunningApp ? "Resume App" : "Resume Running App"),
                  systemImage: "play.fill")
        }

        if runningApp != nil {
            Button(role: .destructive) {
                delegate?.appLibraryPerform(.quit, appID: tile.appID, runningAppID: runningApp?.appID)
            } label: {
                Label(isRunningApp ? "Quit App" : "Quit Running App and Start", systemImage: "xmark.circle")
            }
        }

        if runningApp == nil || !isRunningApp || tile.hidden {
            if tile.hidden {
                Button {
                    delegate?.appLibraryPerform(.toggleHidden, appID: tile.appID, runningAppID: runningApp?.appID)
                } label: {
                    Label("Show App", systemImage: "eye")
                }
            } else {
                Button(role: .destructive) {
                    delegate?.appLibraryPerform(.toggleHidden, appID: tile.appID, runningAppID: runningApp?.appID)
                } label: {
                    Label("Hide App", systemImage: "eye.slash")
                }
            }
        }
    }
}

// MARK: - Layout metrics

private extension AppLibraryView {
    /// Measurements from `Apps.dc.html` (regular) and `AppsOuter.dc.html`
    /// (compact, below `Theme.compactHeightThreshold`).
    struct Metrics {
        let isCompact: Bool
        let topPadding: CGFloat
        let leadingPadding: CGFloat
        let trailingPadding: CGFloat
        let rowSpacing: CGFloat
        let bannerSpacing: CGFloat
        let bannerVerticalPadding: CGFloat
        let bannerTrailingPadding: CGFloat
        let bannerCornerRadius: CGFloat
        let bannerArtWidth: CGFloat
        let bannerArtHeight: CGFloat
        let bannerArtCornerRadius: CGFloat
        let bannerArtIconSize: CGFloat
        let bannerTextSpacing: CGFloat
        let runningNowSize: CGFloat
        let bannerTitleSize: CGFloat
        let bannerDetailSize: CGFloat
        let bannerButtonPadding: CGFloat
        let resumeButtonPadding: CGFloat
        let resumeIconSize: CGFloat
        let resumeIconSpacing: CGFloat
        let toolbarSpacing: CGFloat
        let switchLabelSpacing: CGFloat
        /// Nil lets the field take the room left in the row.
        let searchWidth: CGFloat?
        /// The mockups' tiles are 122 pt (6 columns) and 130 pt (4 columns)
        /// wide; columns are added or dropped around that as the width changes.
        let minimumTileWidth: CGFloat
        let tileColumnSpacing: CGFloat
        let tileRowSpacing: CGFloat
        let gridBottomPadding: CGFloat

        static let regular = Metrics(isCompact: false,
                                     topPadding: 14,
                                     leadingPadding: 24,
                                     trailingPadding: 32,
                                     rowSpacing: 16,
                                     bannerSpacing: 16,
                                     bannerVerticalPadding: 14,
                                     bannerTrailingPadding: 16,
                                     bannerCornerRadius: 20,
                                     bannerArtWidth: 112,
                                     bannerArtHeight: 68,
                                     bannerArtCornerRadius: 12,
                                     bannerArtIconSize: 30,
                                     bannerTextSpacing: 4,
                                     runningNowSize: 12,
                                     bannerTitleSize: 20,
                                     bannerDetailSize: 13,
                                     bannerButtonPadding: 20,
                                     resumeButtonPadding: 22,
                                     resumeIconSize: 13,
                                     resumeIconSpacing: 8,
                                     toolbarSpacing: 16,
                                     switchLabelSpacing: 12,
                                     searchWidth: 230,
                                     minimumTileWidth: 116,
                                     tileColumnSpacing: 16,
                                     tileRowSpacing: 20,
                                     gridBottomPadding: 8)

        static let compact = Metrics(isCompact: true,
                                     topPadding: 8,
                                     leadingPadding: 16,
                                     trailingPadding: 20,
                                     rowSpacing: 10,
                                     bannerSpacing: 12,
                                     bannerVerticalPadding: 10,
                                     bannerTrailingPadding: 12,
                                     bannerCornerRadius: 18,
                                     bannerArtWidth: 72,
                                     bannerArtHeight: 48,
                                     bannerArtCornerRadius: 10,
                                     bannerArtIconSize: 22,
                                     bannerTextSpacing: 1,
                                     runningNowSize: 11,
                                     bannerTitleSize: 17,
                                     bannerDetailSize: 12,
                                     bannerButtonPadding: 18,
                                     resumeButtonPadding: 18,
                                     resumeIconSize: 12,
                                     resumeIconSpacing: 7,
                                     toolbarSpacing: 10,
                                     switchLabelSpacing: 8,
                                     searchWidth: nil,
                                     minimumTileWidth: 116,
                                     tileColumnSpacing: 12,
                                     tileRowSpacing: 16,
                                     gridBottomPadding: 12)
    }
}

// MARK: - Tile

/// Box art (3:4) with its badges, and the name below it.
private struct AppTile: View {
    let tile: AppLibraryTile
    let running: Bool

    private static let cornerRadius: CGFloat = 14
    /// The running ring is drawn inside the art's edge: the mockup draws it
    /// just outside, where the grid's scroll view would clip it.
    private static let ringWidth: CGFloat = 2

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            art
                .overlay {
                    if running {
                        RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                            .strokeBorder(Theme.success, lineWidth: Self.ringWidth)
                    }
                }
                .overlay(alignment: .topLeading) {
                    VStack(alignment: .leading, spacing: 4) {
                        if running {
                            TileBadge(title: "Running", foreground: Theme.success, background: Theme.successBackground) {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 8))
                            }
                        }
                        if tile.hidden {
                            TileBadge(title: "Hidden", foreground: Theme.label, background: Theme.fill) {
                                Image(systemName: "eye.slash")
                                    .font(.system(size: 9, weight: .bold))
                            }
                        }
                    }
                    .padding(8)
                }
            Text(tile.name)
                .font(.system(size: 13))
                .foregroundStyle(Theme.appNameLabel)
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }

    private var art: some View {
        Color.clear
            .aspectRatio(3 / 4, contentMode: .fit)
            .overlay {
                if let boxArt = tile.boxArt {
                    Image(uiImage: boxArt)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    Theme.artPlaceholder
                        .overlay(alignment: .bottomLeading) {
                            Text(tile.name)
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(Theme.artPlaceholderLabel)
                                .multilineTextAlignment(.leading)
                                .lineLimit(5)
                                .padding(12)
                        }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
    }
}

/// A capsule badge on a tile: a small glyph and a word.
private struct TileBadge<Icon: View>: View {
    let title: String
    let foreground: Color
    let background: Color
    @ViewBuilder let icon: () -> Icon

    var body: some View {
        HStack(spacing: 4) {
            icon()
            Text(title)
                .font(.system(size: 11, weight: .bold))
        }
        .foregroundStyle(foreground)
        .padding(.vertical, 3)
        .padding(.leading, 6)
        .padding(.trailing, 8)
        .background(background, in: Capsule())
    }
}

/// Dims the art while a tile is pressed. Opacity only marks the press; a
/// hidden app is never dimmed.
private struct TileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Rectangle())
    }
}

/// Frames of the tiles in window coordinates, by app id.
private final class TileFrames {
    var frames: [String: CGRect] = [:]
}

private struct TileFrameKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]

    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}
