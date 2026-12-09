//
//  ConnectingView.swift
//  Moonlight
//
//  Copyright (c) 2026 Moonlight Stream. All rights reserved.
//

import SwiftUI
import UIKit

/// The steps the connecting screen lists, in order.
///
/// StreamFrameViewController maps the real progress of a connection onto
/// them; the mapping is documented beside `connectingStepForStage` there.
@objc(ConnectingStep)
enum ConnectingStep: Int, CaseIterable {
    case contactingHost
    case startingApp
    case settingUpVideo
    case startingAudioAndInput
    /// Connected, but no picture yet. The screen stays until the first frame
    /// arrives, so a host that never sends one leaves the user here, with
    /// Disconnect, rather than in front of a black stream.
    case waitingForVideo
}

/// What the connecting screen shows.
///
/// StreamFrameViewController creates it from the stream configuration and
/// updates it on the main thread as the connection callbacks arrive.
@MainActor
@objc(ConnectingState)
final class ConnectingState: NSObject, ObservableObject {
    let appName: String
    let hostName: String
    /// The app's box art from the local cache; nil shows a placeholder tile.
    let boxArt: UIImage?
    /// Stream resolution in pixels and frame rate, as requested from the host.
    let width: Int
    let height: Int
    let frameRate: Int

    /// Whether the host already runs the app, so the stream resumes it.
    @objc var resuming: Bool {
        willSet { objectWillChange.send() }
    }

    /// The step in progress. Earlier steps show as done, later ones as pending.
    @objc var step: ConnectingStep = .contactingHost {
        willSet { objectWillChange.send() }
    }

    /// Name of the video codec, nil until the client and host have agreed on
    /// one. It is negotiated during the connection, so the stream
    /// configuration cannot say in advance which codec will be used.
    @objc var codec: String? {
        willSet { objectWillChange.send() }
    }

    @objc init(appName: String,
               hostName: String,
               boxArt: UIImage?,
               width: Int,
               height: Int,
               frameRate: Int,
               resuming: Bool) {
        self.appName = appName
        self.hostName = hostName
        self.boxArt = boxArt
        self.width = width
        self.height = height
        self.frameRate = frameRate
        self.resuming = resuming
    }
}

/// The screen shown while a stream starts: the app, where and how it streams,
/// the connection steps, Cancel, and how to leave the stream later.
///
/// It covers the stream view until the first frame of video arrives. Create it through
/// `MoonlightUI.connectingViewController`.
struct ConnectingView: View {
    @ObservedObject var state: ConnectingState
    let onCancel: () -> Void

    var body: some View {
        GeometryReader { proxy in
            Group {
                if proxy.size.height < Theme.compactHeightThreshold {
                    twoColumn
                } else {
                    singleColumn
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .background(Theme.screenBackground.ignoresSafeArea())
        .tint(Theme.accent)
        .accessibilityElement(children: .contain)
    }

    // MARK: - Layouts

    /// `Connecting.dc.html`: everything in one centred column.
    private var singleColumn: some View {
        VStack(spacing: 26) {
            VStack(spacing: 6) {
                artwork
                title(size: 24)
                    .padding(.top, 10)
                Text("on \(state.hostName) · \(streamDetails)")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.detailLabel)
            }
            .multilineTextAlignment(.center)

            checklist
                .frame(maxWidth: 340)
            cancelButton
            tip(fillsWidth: false)
        }
        .padding(.vertical, 16)
        .padding(.horizontal, 24)
    }

    /// `ConnectingOuter.dc.html`: the app and Cancel on the left, the steps
    /// and the tip on the right.
    private var twoColumn: some View {
        HStack(spacing: 24) {
            VStack(spacing: 6) {
                artwork
                title(size: 22)
                    .padding(.top, 8)
                Text("on \(state.hostName)\n\(streamDetails)")
                    .font(.system(size: 14))
                    // 14 pt text on a 19 pt line, as in the mockup.
                    .lineSpacing(2)
                    .foregroundStyle(Theme.detailLabel)
                cancelButton
                    .padding(.top, 14)
            }
            .multilineTextAlignment(.center)
            .frame(width: 220)

            VStack(alignment: .leading, spacing: 14) {
                checklist
                tip(fillsWidth: true)
            }
            .frame(maxWidth: 300)
        }
        .padding(.vertical, 16)
        .padding(.horizontal, 20)
    }

    // MARK: - Parts

    /// "W×H · fps" from the stream configuration, then the codec once known.
    private var streamDetails: String {
        var details = "\(state.width)×\(state.height) · \(state.frameRate) fps"
        if let codec = state.codec {
            details += " · \(codec)"
        }
        return details
    }

    private var artwork: some View {
        Group {
            if let boxArt = state.boxArt {
                Image(uiImage: boxArt)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Theme.artPlaceholder
                    .overlay(alignment: .bottomLeading) {
                        Text(state.appName)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Theme.artPlaceholderLabel)
                            .multilineTextAlignment(.leading)
                            .lineLimit(4)
                            .padding(8)
                    }
            }
        }
        .frame(width: 72, height: 96)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        // The title names the app.
        .accessibilityHidden(true)
    }

    private func title(size: CGFloat) -> some View {
        Text(state.resuming ? "Resuming \(state.appName)" : "Starting \(state.appName)")
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(Theme.label)
            .lineLimit(2)
            .accessibilityAddTraits(.isHeader)
    }

    private var checklist: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(ConnectingStep.allCases, id: \.self) { step in
                stepRow(step)
            }
        }
        .padding(.vertical, 18)
        .padding(.horizontal, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.groupedBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Connection progress")
    }

    private func stepRow(_ step: ConnectingStep) -> some View {
        let status = StepStatus(step, current: state.step)
        let label = self.label(for: step, status: status)
        return HStack(spacing: 12) {
            indicator(status)
                .frame(width: 22, height: 22)
            Text(label)
                .font(.system(size: 15, weight: status == .inProgress ? .semibold : .regular))
                .foregroundStyle(status == .pending ? Theme.pendingLabel : Theme.label)
                .multilineTextAlignment(.leading)
        }
        .frame(minHeight: 30)
        // The state is spoken, not only shown by colour and icon.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label), \(status.spokenName)")
    }

    private func label(for step: ConnectingStep, status: StepStatus) -> String {
        let done = status == .done
        switch step {
        case .contactingHost:
            return done ? "Found \(state.hostName)" : "Contacting \(state.hostName)"
        case .startingApp:
            if state.resuming {
                return done ? "Resumed \(state.appName)" : "Resuming \(state.appName)"
            }
            return done ? "Started \(state.appName)" : "Starting \(state.appName)"
        case .settingUpVideo:
            return done ? "Set up video" : "Setting up video"
        case .startingAudioAndInput:
            return done ? "Started audio and input" : "Starting audio and input"
        case .waitingForVideo:
            return done ? "Video arrived" : "Waiting for video from \(state.hostName)"
        }
    }

    @ViewBuilder
    private func indicator(_ status: StepStatus) -> some View {
        switch status {
        case .done:
            Image(systemName: "checkmark")
                .font(.system(size: 11, weight: .heavy))
                .foregroundStyle(Theme.success)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.successBackground, in: Circle())
        case .inProgress:
            ProgressView()
                .controlSize(.small)
                .tint(Theme.accent)
        case .pending:
            Circle()
                .strokeBorder(Theme.pendingLabel, lineWidth: 2)
        }
    }

    private var cancelButton: some View {
        Button(action: onCancel) {
            // Once connected, the button ends a stream rather than an attempt
            Text(state.step == .waitingForVideo ? "Disconnect" : "Cancel")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.label)
                .padding(.horizontal, 26)
                .frame(height: Theme.minimumTapTarget)
                .background(Theme.fill, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    /// - Parameter fillsWidth: Stretch to the column, as next to the steps in
    ///   the two-column layout, rather than fit the text.
    private func tip(fillsWidth: Bool) -> some View {
        HStack(spacing: 12) {
            EdgeSwipeIcon()
                .stroke(Theme.accent, style: StrokeStyle(lineWidth: EdgeSwipeIcon.lineWidth(forSize: 22),
                                                         lineCap: .round,
                                                         lineJoin: .round))
                .frame(width: 22, height: 22)
                .accessibilityHidden(true)
            // Once the stream runs, the button at the top (StreamMenuHandle)
            // and the left-edge swipe (StreamFrameViewController's
            // edgeSwiped) open the stream menu. Until then the swipe cancels,
            // like the Cancel button above.
            Text("Tip: once the stream starts, tap ••• at the top or swipe in from the left edge to open the stream menu.")
                .font(.system(size: 14))
                // 14 pt text on a 19 pt line, as in the mockup.
                .lineSpacing(2)
                .foregroundStyle(Theme.calloutLabel)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: fillsWidth ? .infinity : nil, alignment: .leading)
        .padding(.vertical, 10)
        .padding(.horizontal, 16)
        .background(Theme.groupedBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Step status

private extension ConnectingView {
    enum StepStatus {
        case done
        case inProgress
        case pending

        init(_ step: ConnectingStep, current: ConnectingStep) {
            if step.rawValue < current.rawValue {
                self = .done
            } else if step == current {
                self = .inProgress
            } else {
                self = .pending
            }
        }

        /// Read by VoiceOver after the step's label.
        var spokenName: String {
            switch self {
            case .done: return "done"
            case .inProgress: return "in progress"
            case .pending: return "pending"
            }
        }
    }
}

/// The edge-swipe glyph from the mockups: the screen edge, and an arrow
/// moving away from it.
private struct EdgeSwipeIcon: Shape {
    /// The mockup draws the glyph on a 24-unit grid.
    private static let gridSize: CGFloat = 24
    /// Stroke width on that grid.
    private static let gridLineWidth: CGFloat = 2

    /// Stroke width that keeps the mockup's proportions at `size` points.
    static func lineWidth(forSize size: CGFloat) -> CGFloat {
        gridLineWidth * size / gridSize
    }

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / Self.gridSize
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * scale, y: rect.minY + y * scale)
        }

        var path = Path()
        // The edge
        path.move(to: point(4, 4))
        path.addLine(to: point(4, 20))
        // The arrow's shaft and head
        path.move(to: point(9, 12))
        path.addLine(to: point(20, 12))
        path.move(to: point(15, 7))
        path.addLine(to: point(20, 12))
        path.addLine(to: point(15, 17))
        return path
    }
}
