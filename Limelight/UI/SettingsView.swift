//
//  SettingsView.swift
//  Moonlight
//
//  Copyright (c) 2026 Moonlight Stream. All rights reserved.
//

import SwiftUI
import UIKit

/// A stream resolution Settings offers. The raw values index
/// SettingsController's resolution table.
@objc(SettingsResolution)
enum SettingsResolution: Int {
    case p360
    case p720
    case p1080
    case p2160
    /// The safe area of the display the stream starts on.
    case safeArea
    /// The whole display the stream starts on.
    case fullDisplay
    /// A size typed in by hand.
    case custom

    var name: String {
        switch self {
        case .p360: return "360p"
        case .p720: return "720p"
        case .p1080: return "1080p"
        case .p2160: return "4K"
        case .safeArea: return "Fill the safe area"
        case .fullDisplay: return "Fill this display"
        case .custom: return "Custom"
        }
    }
}

/// A resolution Settings offers on this device, with the size it streams at.
@objc(SettingsResolutionOption)
final class SettingsResolutionOption: NSObject {
    @objc let resolution: SettingsResolution
    /// In pixels. For the display-matching resolutions, the size on the
    /// display Settings is shown on. Zero for a custom resolution that was
    /// never entered.
    @objc let width: Int
    @objc let height: Int

    @objc init(resolution: SettingsResolution, width: Int, height: Int) {
        self.resolution = resolution
        self.width = width
        self.height = height
    }

    /// "Fill this display · 2852×2006".
    var label: String {
        "\(resolution.name) · \(width)×\(height)"
    }
}

/// The preferred video codec. SettingsController maps it to the saved
/// `CODEC_PREF_*` value.
@objc(SettingsCodec)
enum SettingsCodec: Int {
    case automatic
    case h264
    case hevc
    case av1

    var name: String {
        switch self {
        case .automatic: return "Automatic"
        case .h264: return "H.264"
        case .hevc: return "HEVC"
        case .av1: return "AV1"
        }
    }
}

/// What Settings shows: the saved settings while they are edited, and what
/// this device supports.
///
/// SettingsController fills it from the saved settings and saves it on Done.
/// The switches and pickers that need no rule change it directly.
@MainActor
@objc(SettingsState)
final class SettingsState: NSObject, ObservableObject {
    /// The bitrates the slider stops at, in kbps.
    static let bitrateSteps = [
        500, 1000, 1500, 2000, 2500, 3000, 4000, 5000, 6000, 7000, 8000, 9000, 10000,
        12000, 15000, 18000, 20000, 30000, 40000, 50000, 60000, 70000, 80000,
        100000, 120000, 150000,
    ]

    /// Where the slider sits for `bitrate`: the first step at or above it, or
    /// the last step.
    static func bitrateStepIndex(for bitrate: Int) -> Int {
        bitrateSteps.firstIndex { bitrate <= $0 } ?? bitrateSteps.count - 1
    }

    /// The step the slider sits on for `bitrate`, so a saved bitrate can be
    /// moved onto a notch.
    @objc(bitrateStepForBitrate:)
    static func bitrateStep(for bitrate: Int) -> Int {
        bitrateSteps[bitrateStepIndex(for: bitrate)]
    }

    // MARK: Video

    /// The resolutions this device offers, in the old panel's order. The
    /// custom one is always last.
    @objc var resolutionOptions: [SettingsResolutionOption] = [] {
        willSet { objectWillChange.send() }
    }

    @objc var resolution = SettingsResolution.p720 {
        willSet { objectWillChange.send() }
    }

    /// The frame rates this display can show, in fps.
    @objc var frameRates: [Int] = [30, 60] {
        willSet { objectWillChange.send() }
    }

    @objc var frameRate = 60 {
        willSet { objectWillChange.send() }
    }

    /// In kbps. Moving the slider puts it on a step; choosing a resolution or
    /// frame rate sets it to `recommendedBitrate`, which may lie between steps.
    @objc var bitrate = 10000 {
        willSet { objectWillChange.send() }
    }

    /// The default bitrate for the chosen resolution and frame rate, in kbps.
    @objc var recommendedBitrate = 10000 {
        willSet { objectWillChange.send() }
    }

    @objc var optimizeGames = false {
        willSet { objectWillChange.send() }
    }

    /// The device can decode HEVC and show HDR10.
    @objc var hdrAvailable = false {
        willSet { objectWillChange.send() }
    }

    @objc var hdrEnabled = false {
        willSet { objectWillChange.send() }
    }

    /// Codecs other than Automatic and H.264 that the device decodes in
    /// hardware, and so offers.
    @objc var hevcAvailable = false {
        willSet { objectWillChange.send() }
    }

    @objc var av1Available = false {
        willSet { objectWillChange.send() }
    }

    @objc var codec = SettingsCodec.automatic {
        willSet { objectWillChange.send() }
    }

    /// Frame pacing: smoothest video rather than lowest latency.
    @objc var smoothestVideo = false {
        willSet { objectWillChange.send() }
    }

    @objc var statisticsOverlay = false {
        willSet { objectWillChange.send() }
    }

    // MARK: Controls and touch

    /// Absolute touch: the finger is the pointer. Forces the on-screen
    /// controls off.
    @objc var touchscreenMode = false {
        willSet { objectWillChange.send() }
    }

    /// `OnScreenControlsLevel` raw value.
    @objc var onScreenControlsLevel = OnScreenControlsLevel.auto.rawValue {
        willSet { objectWillChange.send() }
    }

    /// Multi-controller mode Auto rather than Single.
    @objc var multiController = true {
        willSet { objectWillChange.send() }
    }

    @objc var swapABXYButtons = false {
        willSet { objectWillChange.send() }
    }

    @objc var citrixX1Mouse = false {
        willSet { objectWillChange.send() }
    }

    // MARK: Audio

    @objc var playAudioOnPC = false {
        willSet { objectWillChange.send() }
    }

    // MARK: About and help

    /// Opened by Setup help. Pass Utils' `troubleshootingUrl`.
    @objc var setupHelpURL = "" {
        willSet { objectWillChange.send() }
    }

    /// Opened by About custom resolutions.
    @objc var customResolutionHelpURL = "" {
        willSet { objectWillChange.send() }
    }

    /// The black bars help is open over the settings.
    @objc var showingBlackBars = false {
        willSet { objectWillChange.send() }
    }

    /// The option of `resolution` among `resolutionOptions`.
    func option(_ resolution: SettingsResolution) -> SettingsResolutionOption? {
        resolutionOptions.first { $0.resolution == resolution }
    }
}

/// What Settings' controls do beyond changing `SettingsState`.
/// SettingsController implements it with the old settings panel's rules.
@MainActor
@objc(SettingsDelegate)
protocol SettingsDelegate: AnyObject {
    /// A resolution was chosen. For `custom` it asks for the size first, and
    /// only then changes the state.
    @objc(settingsChooseResolution:)
    func settingsChooseResolution(_ resolution: SettingsResolution)

    /// A frame rate was chosen.
    @objc(settingsChooseFrameRate:)
    func settingsChooseFrameRate(_ frameRate: Int)

    /// The screen changed size, as when an iPhone Duo is folded or unfolded,
    /// so the display-matching resolutions may have new sizes.
    @objc(settingsDisplayDidChange)
    func settingsDisplayDidChange()

    /// Done: save the settings and close.
    @objc(settingsDone)
    func settingsDone()
}

/// Settings (`Settings.dc.html`): a sidebar of sections beside the chosen
/// section's page. Narrower than `Theme.settingsSidebarMinimumWidth` it shows
/// one page at a time with a way back to the section list
/// (`SettingsOuter.dc.html`), and opens on Video.
///
/// Presented full screen; create it through
/// `MoonlightUI.settingsViewController`.
struct SettingsView: View {
    @ObservedObject var state: SettingsState
    /// Weak, because the delegate owns the controller that hosts this view.
    weak var delegate: SettingsDelegate?

    @State private var section = SettingsSection.video
    /// In the narrow layout: the section list rather than a page.
    @State private var showingSectionList = false

    var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.width < Theme.settingsSidebarMinimumWidth
            ZStack {
                Group {
                    if compact {
                        compactLayout
                    } else {
                        sidebarLayout
                    }
                }
                .accessibilityHidden(state.showingBlackBars)

                if state.showingBlackBars {
                    let display = state.option(.fullDisplay)
                    BlackBarsView(displayWidth: display?.width ?? 0,
                                  displayHeight: display?.height ?? 0,
                                  compact: compact) {
                        state.showingBlackBars = false
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.25), value: state.showingBlackBars)
            // Runs when the size changes (and once at first, which changes
            // nothing): iOS 15 has no onChange that iOS 17 does not deprecate
            .task(id: proxy.size) {
                delegate?.settingsDisplayDidChange()
            }
        }
        .background(Theme.screenBackground.ignoresSafeArea())
        .foregroundStyle(Theme.label)
        .tint(Theme.accent)
    }

    // MARK: - Layouts

    /// The sidebar beside the page.
    private var sidebarLayout: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 252)
            Rectangle()
                .fill(Theme.groupedBackground)
                .frame(width: 1)
                .accessibilityHidden(true)
            VStack(spacing: 12) {
                HStack {
                    Text(section.title)
                        .font(.system(size: 22, weight: .bold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 12)
                    doneButton
                }
                .frame(height: Theme.minimumTapTarget)
                ScrollView {
                    page(compact: false)
                        .padding(.bottom, 16)
                }
            }
            .padding(.top, 14)
            .padding(.leading, 28)
            .padding(.trailing, 32)
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Settings")
                .font(.system(size: 30, weight: .bold))
                .padding(.leading, 12)
                .padding(.bottom, 14)
                .accessibilityAddTraits(.isHeader)
            ForEach(SettingsSection.allCases) { item in
                Button {
                    section = item
                } label: {
                    HStack(spacing: 12) {
                        SectionIcon(section: item)
                        Text(item.title)
                            .font(.system(size: 16))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: Theme.minimumTapTarget)
                    .background(section == item ? Theme.fill : Color.clear,
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(section == item ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 18)
        .padding(.leading, 16)
        .padding(.trailing, 12)
        .padding(.bottom, 12)
    }

    /// One page at a time, or the section list, under a bar with Done.
    private var compactLayout: some View {
        VStack(spacing: 4) {
            ZStack {
                Text(showingSectionList ? "Settings" : section.title)
                    .font(.system(size: 17, weight: .semibold))
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                HStack {
                    if !showingSectionList {
                        Button {
                            showingSectionList = true
                        } label: {
                            HStack(spacing: 2) {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 20, weight: .semibold))
                                Text("Settings")
                                    .font(.system(size: 17))
                            }
                            .foregroundStyle(Theme.accent)
                            .frame(minWidth: Theme.minimumTapTarget, minHeight: Theme.minimumTapTarget)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Settings")
                        .accessibilityHint("Goes back to all settings sections")
                    }
                    Spacer()
                    doneButton
                }
            }
            .frame(height: Theme.minimumTapTarget)

            ScrollView {
                if showingSectionList {
                    sectionList
                        .padding(.top, 8)
                } else {
                    page(compact: true)
                        .padding(.bottom, 16)
                }
            }
        }
        .padding(.top, 4)
        .padding(.horizontal, 16)
    }

    private var sectionList: some View {
        VStack(spacing: 0) {
            ForEach(Array(SettingsSection.allCases.enumerated()), id: \.element) { index, item in
                if index > 0 {
                    SettingsSeparator(leading: 58)
                }
                Button {
                    section = item
                    showingSectionList = false
                } label: {
                    HStack(spacing: 12) {
                        SectionIcon(section: item)
                        Text(item.title)
                            .font(.system(size: 16))
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.detailLabel)
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .background(Theme.groupedBackground, in: groupShape)
    }

    private var doneButton: some View {
        Button {
            delegate?.settingsDone()
        } label: {
            Text("Done")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(minWidth: Theme.minimumTapTarget, minHeight: Theme.minimumTapTarget, alignment: .trailing)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Saves the settings and closes them")
    }

    // MARK: - Pages

    @ViewBuilder
    private func page(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 12 : 16) {
            switch section {
            case .video:
                videoPage(compact: compact)
            case .controls:
                controlsPage
            case .audio:
                audioPage
            case .about:
                aboutPage
            }
        }
    }

    @ViewBuilder
    private func videoPage(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsGroup("Stream") {
                resolutionRow
                SettingsSeparator()
                SettingsToggleRow(title: "Optimize game settings",
                                  subtitle: "Lets Sunshine change the PC's display mode to match this screen.",
                                  isOn: $state.optimizeGames)
                SettingsSeparator()
                frameRateRow(compact: compact)
                SettingsSeparator()
                bitrateRow(compact: compact)
            }
            Text("\"Fill this display\" follows the screen you start the stream on. If the stream moves to another display, the picture scales to fit it.")
                .font(.system(size: 13))
                .foregroundStyle(Theme.detailLabel)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
                .padding(.top, 6)
            Button {
                state.showingBlackBars = true
            } label: {
                HStack(spacing: 4) {
                    Text("Why are there black bars?")
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .bold))
                        .accessibilityHidden(true)
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 16)
                .frame(minHeight: Theme.minimumTapTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }

        SettingsGroup("Picture") {
            SettingsToggleRow(title: "HDR",
                              subtitle: state.hdrAvailable ? nil : "Not supported on this device",
                              isOn: $state.hdrEnabled,
                              enabled: state.hdrAvailable)
            SettingsSeparator()
            SettingsMenuRow(title: "Video codec", value: state.codec.name) {
                Picker("Video codec", selection: $state.codec) {
                    ForEach(availableCodecs, id: \.self) { codec in
                        Text(codec.name).tag(codec)
                    }
                }
            }
            SettingsSeparator()
            SettingsMenuRow(title: "Frame pacing", value: Self.framePacingName(state.smoothestVideo)) {
                Picker("Frame pacing", selection: $state.smoothestVideo) {
                    Text(Self.framePacingName(false)).tag(false)
                    Text(Self.framePacingName(true)).tag(true)
                }
            }
            SettingsSeparator()
            SettingsToggleRow(title: "Statistics overlay", isOn: $state.statisticsOverlay)
        }
    }

    private var controlsPage: some View {
        Group {
            SettingsGroup("Touch") {
                SettingsMenuRow(title: "Touch mode", value: Self.touchModeName(state.touchscreenMode)) {
                    Picker("Touch mode", selection: $state.touchscreenMode) {
                        Text(Self.touchModeName(false)).tag(false)
                        Text(Self.touchModeName(true)).tag(true)
                    }
                }
                SettingsSeparator()
                if state.touchscreenMode {
                    // Explained rather than hidden, as in the stream menu
                    HStack(spacing: 12) {
                        SettingsRowTitle(title: "On-screen controls",
                                         subtitle: OnScreenControlsLevel.unavailableInTouchscreenMode,
                                         enabled: false)
                        Spacer(minLength: 12)
                        Text(OnScreenControlsLevel.name(of: OnScreenControlsLevel.off.rawValue))
                            .font(.system(size: 16))
                            .foregroundStyle(Theme.pendingLabel)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .frame(minHeight: 60)
                    .accessibilityElement(children: .combine)
                } else {
                    SettingsMenuRow(title: "On-screen controls",
                                    value: OnScreenControlsLevel.name(of: state.onScreenControlsLevel)) {
                        Picker("On-screen controls", selection: $state.onScreenControlsLevel) {
                            ForEach(OnScreenControlsLevel.choices, id: \.rawValue) { level in
                                Text(OnScreenControlsLevel.name(of: level.rawValue)).tag(level.rawValue)
                            }
                        }
                    }
                }
            }
            SettingsGroup("Controllers") {
                SettingsMenuRow(title: "Multi-controller mode", value: Self.multiControllerName(state.multiController)) {
                    Picker("Multi-controller mode", selection: $state.multiController) {
                        Text(Self.multiControllerName(false)).tag(false)
                        Text(Self.multiControllerName(true)).tag(true)
                    }
                }
                SettingsSeparator()
                SettingsToggleRow(title: "Swap A/B and X/Y buttons", isOn: $state.swapABXYButtons)
            }
            SettingsGroup("Mouse") {
                SettingsToggleRow(title: "Citrix X1 mouse support", isOn: $state.citrixX1Mouse)
            }
        }
    }

    private var audioPage: some View {
        SettingsGroup(nil) {
            SettingsToggleRow(title: "Play audio on PC", isOn: $state.playAudioOnPC)
        }
    }

    private var aboutPage: some View {
        Group {
            SettingsGroup(nil) {
                HStack(spacing: 12) {
                    Text("Version")
                        .font(.system(size: 16))
                    Spacer(minLength: 12)
                    Text(Self.appVersion)
                        .font(.system(size: 16))
                        .foregroundStyle(Theme.secondaryLabel)
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 50)
                .accessibilityElement(children: .combine)
            }
            SettingsGroup("Help") {
                SettingsLinkRow(title: "Setup help", url: URL(string: state.setupHelpURL))
                SettingsSeparator()
                SettingsLinkRow(title: "About custom resolutions", url: URL(string: state.customResolutionHelpURL))
            }
        }
    }

    // MARK: - Video rows

    private var resolutionRow: some View {
        let selected = state.option(state.resolution)
        let custom = state.option(.custom)
        return SettingsMenuRow(title: "Resolution",
                               value: selected?.label ?? state.resolution.name,
                               accessibilityValue: selected.map { "\($0.resolution.name), \($0.width) by \($0.height)" }) {
            Picker("Resolution", selection: Binding(get: { state.resolution },
                                                    set: { delegate?.settingsChooseResolution($0) })) {
                ForEach(state.resolutionOptions.filter { $0.resolution != .custom }, id: \.resolution) { option in
                    Text(option.label).tag(option.resolution)
                }
            }
            // Always asks for a size, also to change the one already chosen
            Button {
                delegate?.settingsChooseResolution(.custom)
            } label: {
                let title = custom.map { $0.width > 0 ? "\($0.label)…" : "Custom…" } ?? "Custom…"
                if state.resolution == .custom {
                    Label(title, systemImage: "checkmark")
                } else {
                    Text(title)
                }
            }
        }
    }

    private func frameRateRow(compact: Bool) -> some View {
        HStack(spacing: 12) {
            Text("Frame rate")
                .font(.system(size: 16))
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                ForEach(state.frameRates, id: \.self) { frameRate in
                    let chosen = state.frameRate == frameRate
                    Button {
                        delegate?.settingsChooseFrameRate(frameRate)
                    } label: {
                        Text("\(frameRate)")
                            .font(.system(size: 14, weight: .semibold))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(chosen ? Theme.selectedSegment : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .padding(.vertical, 4)
                            .padding(.horizontal, 3)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(frameRate) frames per second")
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                }
            }
            // The mockups' width holds 30, 60 and 120
            .frame(width: CGFloat(state.frameRates.count) * (compact ? 190 : 210) / 3,
                   height: Theme.minimumTapTarget)
            .background(Theme.fill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .padding(.horizontal, 16)
        .frame(minHeight: compact ? 48 : 52)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Frame rate")
    }

    @ViewBuilder
    private func bitrateRow(compact: Bool) -> some View {
        let value = Text(Self.megabits(state.bitrate))
            .font(.system(size: 16))
            .foregroundStyle(Theme.secondaryLabel)
            .monospacedDigit()
            .accessibilityHidden(true)
        if compact {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 14) {
                    Text("Bitrate")
                        .font(.system(size: 16))
                        .accessibilityHidden(true)
                    bitrateSlider
                    value
                }
                recommendation
            }
            .padding(.horizontal, 16)
            .padding(.top, 2)
            .padding(.bottom, 8)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text("Bitrate")
                        .font(.system(size: 16))
                        .accessibilityHidden(true)
                    Spacer(minLength: 12)
                    value
                }
                bitrateSlider
                recommendation
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 10)
        }
    }

    private var bitrateSlider: some View {
        Slider(value: Binding(get: { Double(SettingsState.bitrateStepIndex(for: state.bitrate)) },
                              set: { state.bitrate = SettingsState.bitrateSteps[Int($0.rounded())] }),
               in: 0...Double(SettingsState.bitrateSteps.count - 1),
               step: 1)
            .frame(minHeight: Theme.minimumTapTarget)
            .accessibilityLabel("Bitrate")
            .accessibilityValue(Self.megabits(state.bitrate, spoken: true))
    }

    /// "Recommended for 2852×2006 at 60 fps: 58 Mbps".
    private var recommendation: some View {
        let size = state.option(state.resolution).map { "\($0.width)×\($0.height)" } ?? state.resolution.name
        return Text("Recommended for \(size) at \(state.frameRate) fps: \(Self.megabits(state.recommendedBitrate))")
            .font(.system(size: 12))
            .foregroundStyle(Theme.detailLabel)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Names

    private var availableCodecs: [SettingsCodec] {
        var codecs = [SettingsCodec.automatic, .h264]
        if state.hevcAvailable {
            codecs.append(.hevc)
        }
        if state.av1Available {
            codecs.append(.av1)
        }
        return codecs
    }

    private static func framePacingName(_ smoothestVideo: Bool) -> String {
        smoothestVideo ? "Smoothest video" : "Lowest latency"
    }

    private static func touchModeName(_ touchscreen: Bool) -> String {
        touchscreen ? "Touchscreen" : "Touchpad"
    }

    private static func multiControllerName(_ auto: Bool) -> String {
        auto ? "Auto" : "Single"
    }

    /// "40 Mbps", "1.5 Mbps"; spoken, "40 megabits per second".
    private static func megabits(_ kbps: Int, spoken: Bool = false) -> String {
        let mbps = Double(kbps) / 1000
        let number = mbps == mbps.rounded() ? String(Int(mbps)) : String(format: "%.1f", mbps)
        return spoken ? "\(number) megabits per second" : "\(number) Mbps"
    }

    /// "2.4 (1234)": the version and build of the app.
    private static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? ""
        guard let build = info?["CFBundleVersion"] as? String, build != version else {
            return version
        }
        return "\(version) (\(build))"
    }

    private var groupShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
    }
}

// MARK: - Sections

/// The pages of Settings, in sidebar order. The mockups' Network section is
/// left out: Moonlight has no network setting to put on it.
private enum SettingsSection: CaseIterable, Identifiable {
    case video
    case controls
    case audio
    case about

    var id: Self { self }

    var title: String {
        switch self {
        case .video: return "Video"
        case .controls: return "Controls and touch"
        case .audio: return "Audio"
        case .about: return "About and help"
        }
    }

    var icon: String {
        switch self {
        case .video: return "play.rectangle"
        case .controls: return "gamecontroller"
        case .audio: return "speaker.wave.2"
        case .about: return "info.circle"
        }
    }

    var iconBackground: Color {
        switch self {
        case .video: return Theme.accent
        case .controls: return Theme.controlsIconBackground
        case .audio: return Theme.audioIconBackground
        case .about: return Theme.aboutIconBackground
        }
    }

    var iconColor: Color {
        self == .video ? Theme.onAccent : Theme.label
    }
}

private struct SectionIcon: View {
    let section: SettingsSection

    var body: some View {
        Image(systemName: section.icon)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(section.iconColor)
            .frame(width: 30, height: 30)
            .background(section.iconBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityHidden(true)
    }
}

// MARK: - Rows

/// A titled group of rows on a rounded background.
private struct SettingsGroup<Content: View>: View {
    let title: String?
    let content: Content

    init(_ title: String?, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                Text(title)
                    .font(.system(size: 13))
                    .kerning(0.4)
                    .textCase(.uppercase)
                    .foregroundStyle(Theme.detailLabel)
                    .padding(.horizontal, 16)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(spacing: 0) {
                content
            }
            .background(Theme.groupedBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}

/// The line between two rows of a group.
private struct SettingsSeparator: View {
    var leading: CGFloat = 16

    var body: some View {
        Rectangle()
            .fill(Theme.rowSeparator)
            .frame(height: 1)
            .padding(.leading, leading)
            .accessibilityHidden(true)
    }
}

/// A row's title, with an optional explanation below it.
private struct SettingsRowTitle: View {
    let title: String
    var subtitle: String?
    var enabled = true

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 16))
                .foregroundStyle(enabled ? Theme.label : Theme.pendingLabel)
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.detailLabel)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct SettingsToggleRow: View {
    let title: String
    var subtitle: String?
    @Binding var isOn: Bool
    var enabled = true

    var body: some View {
        Toggle(isOn: $isOn) {
            SettingsRowTitle(title: title, subtitle: subtitle, enabled: enabled)
        }
        .toggleStyle(SwitchToggleStyle(tint: Theme.switchOnTrack))
        .disabled(!enabled)
        .padding(.horizontal, 16)
        .padding(.vertical, subtitle == nil ? 0 : 8)
        .frame(minHeight: subtitle == nil ? 50 : 60)
    }
}

/// A row that opens a menu of choices, showing the current one.
private struct SettingsMenuRow<Choices: View>: View {
    let title: String
    let value: String
    var accessibilityValue: String?
    let choices: Choices

    init(title: String, value: String, accessibilityValue: String? = nil, @ViewBuilder choices: () -> Choices) {
        self.title = title
        self.value = value
        self.accessibilityValue = accessibilityValue
        self.choices = choices()
    }

    var body: some View {
        Menu {
            choices
        } label: {
            HStack(spacing: 12) {
                Text(title)
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.label)
                Spacer(minLength: 12)
                HStack(spacing: 6) {
                    Text(value)
                        .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 13, weight: .semibold))
                }
                .font(.system(size: 16))
                .foregroundStyle(Theme.secondaryLabel)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 50)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(title)
        .accessibilityValue(accessibilityValue ?? value)
    }
}

/// A row that opens a web page.
private struct SettingsLinkRow: View {
    let title: String
    let url: URL?

    var body: some View {
        if let url {
            Link(destination: url) {
                HStack(spacing: 12) {
                    Text(title)
                        .font(.system(size: 16))
                        .foregroundStyle(Theme.label)
                    Spacer(minLength: 12)
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.detailLabel)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 50)
                .contentShape(Rectangle())
            }
            .accessibilityHint("Opens the page in your browser")
        }
    }
}
