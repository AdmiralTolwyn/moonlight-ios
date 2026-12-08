//
//  PairingView.swift
//  Moonlight
//
//  Copyright (c) 2026 Moonlight Stream. All rights reserved.
//

import SwiftUI
import UIKit

/// The sheet shown while the host waits for the user to enter the pairing PIN.
///
/// MainFrameViewController presents it from `startPairing:` and dismisses it
/// from `pairSuccessful:` or `pairFailed:`. The only way the user leaves it is
/// Cancel. Create it through `MoonlightUI.pairingViewController`.
struct PairingView: View {
    let hostName: String
    let pin: String
    /// Opened by "Pairing help"; the link is hidden if this is nil.
    let helpURL: URL?
    var onCancel: () -> Void

    /// Below this available height the sheet uses two columns, so that it fits
    /// the iPhone Duo outer display (466 pt) without scrolling.
    private static let twoColumnHeightThreshold: CGFloat = 500

    var body: some View {
        GeometryReader { proxy in
            let layout: Layout = proxy.size.height < Self.twoColumnHeightThreshold ? .twoColumn : .singleColumn
            sheet(layout)
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .background(Theme.scrim.ignoresSafeArea())
        .tint(Theme.accent)
    }

    // MARK: - Sheet

    private func sheet(_ layout: Layout) -> some View {
        VStack(spacing: layout.spacing) {
            header

            switch layout.style {
            case .singleColumn:
                VStack(spacing: 14) {
                    pinDigits(layout)
                    copyButton
                }
                steps(layout)
                HStack(spacing: 0) {
                    status(layout)
                    Spacer(minLength: 0)
                    helpLink
                        .padding(.leading, 12)
                }

            case .twoColumn:
                HStack(alignment: .center, spacing: 20) {
                    VStack(spacing: 12) {
                        pinDigits(layout)
                        copyButton
                        status(layout)
                            .padding(.top, 2)
                    }
                    .frame(width: 236)

                    VStack(alignment: .leading, spacing: 4) {
                        steps(layout)
                        helpLink
                            .padding(.leading, 4)
                            .padding(.trailing, 8)
                    }
                }
            }
        }
        .padding(layout.padding)
        .frame(maxWidth: layout.maxWidth)
        .background(Theme.groupedBackground,
                    in: RoundedRectangle(cornerRadius: layout.cornerRadius, style: .continuous))
        .shadow(color: .black.opacity(0.6), radius: 40, y: 30)
        .padding(layout.outerPadding)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }

    private var header: some View {
        ZStack {
            Text("Pair with \(hostName)")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.label)
                .lineLimit(1)
                .truncationMode(.middle)
                // Keep a long host name clear of Cancel.
                .padding(.horizontal, 72)
                .accessibilityAddTraits(.isHeader)

            HStack {
                Button(action: onCancel) {
                    Text("Cancel")
                        .font(.system(size: 17))
                        .frame(minWidth: Theme.minimumTapTarget, minHeight: Theme.minimumTapTarget,
                               alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.accent)

                Spacer(minLength: 0)
            }
        }
        .frame(height: 52)
    }

    private func pinDigits(_ layout: Layout) -> some View {
        HStack(spacing: layout.digitSpacing) {
            ForEach(Array(pin.enumerated()), id: \.offset) { _, digit in
                Text(String(digit))
                    .font(.system(size: layout.digitFontSize, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Theme.label)
                    .frame(width: layout.digitSize.width, height: layout.digitSize.height)
                    .background(Theme.fill,
                                in: RoundedRectangle(cornerRadius: layout.digitCornerRadius, style: .continuous))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("PIN \(pin.map(String.init).joined(separator: " "))")
    }

    private var copyButton: some View {
        Button {
            UIPasteboard.general.string = pin
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 15))
                Text("Copy PIN")
            }
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(Theme.label)
            .padding(.horizontal, 18)
            .frame(height: Theme.minimumTapTarget)
            .background(Theme.fill, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func steps(_ layout: Layout) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            step(1, Text("On \(hostName), open the Sunshine web page and go to the \(Text("PIN").bold()) tab."))
            step(2, Text("Enter this PIN and a name for this \(UIDevice.current.model), then press \(Text("Send").bold())."))
            step(3, Text("This sheet closes by itself when pairing is done."))
        }
        .padding(layout.stepsPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.insetBackground,
                    in: RoundedRectangle(cornerRadius: Theme.insetCornerRadius, style: .continuous))
    }

    private func step(_ number: Int, _ text: Text) -> some View {
        // Baseline alignment puts the number circle where the mockup has it:
        // centred on the first line of the step.
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(verbatim: String(number))
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Theme.label)
                .frame(width: 24, height: 24)
                .background(Theme.fill, in: Circle())
                .accessibilityHidden(true)

            text
                .font(.system(size: 15))
                // 15 pt text on a 20 pt line, as in the mockup.
                .lineSpacing(2)
                .foregroundStyle(Theme.bodyLabel)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func status(_ layout: Layout) -> some View {
        HStack(spacing: layout.statusSpacing) {
            ProgressView()
                .controlSize(.small)
                .tint(Theme.accent)
            Text("Waiting for \(hostName)…")
                .font(.system(size: layout.statusFontSize))
                .foregroundStyle(Theme.secondaryLabel)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var helpLink: some View {
        if let helpURL {
            Link(destination: helpURL) {
                Text("Pairing help")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(minHeight: Theme.minimumTapTarget)
                    .contentShape(Rectangle())
            }
            .foregroundStyle(Theme.accent)
        }
    }
}

// MARK: - Layout

private extension PairingView {
    /// Metrics of the two layouts in the mockups: `Pairing.dc.html` (iPhone Duo
    /// inner display) and `PairingOuter.dc.html` (outer display).
    struct Layout {
        enum Style {
            case singleColumn
            case twoColumn
        }

        let style: Style
        /// Widest the sheet gets; it is centred in the remaining space.
        let maxWidth: CGFloat
        /// Space between the sheet and the safe area.
        let outerPadding: CGFloat
        let cornerRadius: CGFloat
        let padding: EdgeInsets
        let spacing: CGFloat
        let digitSize: CGSize
        let digitCornerRadius: CGFloat
        let digitFontSize: CGFloat
        let digitSpacing: CGFloat
        let stepsPadding: EdgeInsets
        let statusFontSize: CGFloat
        let statusSpacing: CGFloat

        static let singleColumn = Layout(style: .singleColumn,
                                         maxWidth: 560,
                                         outerPadding: 0,
                                         cornerRadius: 26,
                                         padding: EdgeInsets(top: 8, leading: 28, bottom: 20, trailing: 28),
                                         spacing: 18,
                                         digitSize: CGSize(width: 64, height: 78),
                                         digitCornerRadius: 14,
                                         digitFontSize: 40,
                                         digitSpacing: 12,
                                         stepsPadding: EdgeInsets(top: 16, leading: 18, bottom: 16, trailing: 18),
                                         statusFontSize: 15,
                                         statusSpacing: 10)

        static let twoColumn = Layout(style: .twoColumn,
                                      maxWidth: .infinity,
                                      outerPadding: 8,
                                      cornerRadius: 24,
                                      padding: EdgeInsets(top: 4, leading: 20, bottom: 20, trailing: 20),
                                      spacing: 12,
                                      digitSize: CGSize(width: 52, height: 64),
                                      digitCornerRadius: 12,
                                      digitFontSize: 34,
                                      digitSpacing: 8,
                                      stepsPadding: EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16),
                                      statusFontSize: 14,
                                      statusSpacing: 8)
    }
}
