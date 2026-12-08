//
//  BlackBarsView.swift
//  Moonlight
//
//  Copyright (c) 2026 Moonlight Stream. All rights reserved.
//

import SwiftUI
import UIKit

/// "Why are there black bars?" (`BlackBars.dc.html`): a sheet over Settings
/// that explains why a stream shows black bars and what the PC side can do
/// about them.
///
/// It states only what this device knows: its display's size and shape. The
/// ultrawide desktop in the drawing is an example, not the PC's display.
struct BlackBarsView: View {
    /// Pixels of this display, the size "Fill this display" streams at. Zero
    /// when unknown, which leaves the numbers out.
    let displayWidth: Int
    let displayHeight: Int
    /// The narrow layout: a smaller drawing, the two ways stacked.
    let compact: Bool
    let onDone: () -> Void

    /// The shape of the example desktop.
    private static let exampleAspectRatio: CGFloat = 21 / 9

    var body: some View {
        ZStack(alignment: .bottom) {
            Theme.scrim
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture(perform: onDone)
                // Done does the same for VoiceOver.
                .accessibilityHidden(true)
            sheet
        }
    }

    private var sheet: some View {
        VStack(spacing: 4) {
            ZStack {
                Text("Why are there black bars?")
                    .font(.system(size: 17, weight: .semibold))
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                HStack {
                    Spacer()
                    Button(action: onDone) {
                        Text("Done")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                            .frame(minWidth: Theme.minimumTapTarget, minHeight: Theme.minimumTapTarget, alignment: .trailing)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(height: 52)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    diagram
                    Text("Sunshine captures the PC's desktop at the shape of the PC's display, scales it to the stream size, and fills the leftover space with black when the two shapes differ. An ultrawide desktop is wider than this \(deviceName), so the picture fits the width and black bars fill the top and bottom.")
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.bodyLabel)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Moonlight can't remove the bars by itself. The PC side has to match this \(deviceName)'s shape, in one of two ways:")
                        .font(.system(size: 15, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    ways
                }
                .padding(.bottom, 16)
            }
        }
        .padding(.horizontal, compact ? 16 : 24)
        .padding(.top, 4)
        .frame(maxWidth: 740, maxHeight: .infinity, alignment: .top)
        .background(TopRoundedRectangle(radius: 26)
            .fill(Theme.groupedBackground)
            .ignoresSafeArea(edges: .bottom))
        .padding(.top, 12)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, onDone)
    }

    // MARK: - Drawing

    private var diagram: some View {
        let desktopWidth: CGFloat = compact ? 170 : 230
        let deviceHeight: CGFloat = compact ? 80 : 107
        return HStack(spacing: compact ? 14 : 22) {
            VStack(spacing: 8) {
                DesktopPicture(width: desktopWidth)
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Theme.outline, lineWidth: 2))
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                caption("PC desktop · ultrawide 21:9")
            }
            VStack(spacing: 6) {
                Arrow()
                    .stroke(Theme.secondaryLabel, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .frame(width: 64, height: 20)
                caption("Sunshine scales it to the stream size")
            }
            .frame(width: compact ? 96 : 120)
            VStack(spacing: 8) {
                device(height: deviceHeight)
                caption(aspectRatio.map { "This \(deviceName) · \($0):1" } ?? "This \(deviceName)")
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity)
        .background(Theme.insetBackground, in: RoundedRectangle(cornerRadius: Theme.insetCornerRadius, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(diagramDescription)
    }

    /// This display at its shape, with the example desktop fitted into it.
    private func device(height: CGFloat) -> some View {
        let shape = displayShape ?? Self.exampleAspectRatio
        let border: CGFloat = 2
        let width = height * shape
        let inner = CGSize(width: width - 2 * border, height: height - 2 * border)
        // Fit the example into the display, the way the stream is fitted
        let pictureWidth = min(inner.width, inner.height * Self.exampleAspectRatio)
        let barHeight = (inner.height - pictureWidth / Self.exampleAspectRatio) / 2
        let cornerRadius = height * 16 / 107
        return ZStack {
            Color.black
            VStack(spacing: 0) {
                bar(height: barHeight)
                DesktopPicture(width: pictureWidth)
                bar(height: barHeight)
            }
        }
        .frame(width: inner.width, height: inner.height)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius - border, style: .continuous))
        .padding(border)
        .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .strokeBorder(Theme.outline, lineWidth: border))
    }

    /// A black bar, labelled when there is room for the words.
    @ViewBuilder
    private func bar(height: CGFloat) -> some View {
        if height > 0 {
            Text(height >= 14 ? "black bar" : "")
                .font(.system(size: 10))
                .foregroundStyle(Theme.pendingLabel)
                .frame(maxWidth: .infinity)
                .frame(height: height)
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(Theme.secondaryLabel)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var diagramDescription: String {
        let screen = aspectRatio.map { "this \(deviceName)'s \($0):1 screen" } ?? "this \(deviceName)'s screen"
        let bars = (displayShape ?? 0) < Self.exampleAspectRatio ? "above and below" : "at the sides"
        return "Diagram: a wide 21:9 PC desktop is scaled down to fit \(screen), leaving black bars \(bars)."
    }

    // MARK: - The two ways

    @ViewBuilder
    private var ways: some View {
        let first = way(number: 1,
                        title: "Let Sunshine switch the display",
                        text: Text("In Sunshine's web page, set the display device options to change the resolution automatically, and turn on ")
                            + Text("Optimize game settings").bold().foregroundColor(Theme.label)
                            + Text(" here. This only works if the PC's monitor accepts this \(deviceName)'s shape. Ultrawide monitors usually refuse it, and then the bars stay."))
        let second = way(number: 2,
                         title: "Use a virtual display",
                         text: Text("Set up a virtual display on the PC at \(resolutionPhrase) and let Sunshine stream that display. Windows and games then need to open on it instead of on the monitor."))
        if compact {
            VStack(spacing: 12) {
                first
                second
            }
        } else {
            HStack(alignment: .top, spacing: 12) {
                first
                second
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func way(number: Int, title: String, text: Text) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("\(number)")
                    .font(.system(size: 12, weight: .bold))
                    .frame(width: 22, height: 22)
                    .background(Color.black, in: Circle())
                    .accessibilityHidden(true)
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .accessibilityLabel("Way \(number): \(title)")
                    .accessibilityAddTraits(.isHeader)
            }
            text
                .font(.system(size: 14))
                .foregroundColor(Theme.calloutLabel)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - This device

    /// "iPhone" or "iPad".
    private var deviceName: String {
        UIDevice.current.model
    }

    /// Width over height of this display, when known.
    private var displayShape: CGFloat? {
        guard displayWidth > 0, displayHeight > 0 else {
            return nil
        }
        return CGFloat(displayWidth) / CGFloat(displayHeight)
    }

    /// "1.42", as in "1.42:1".
    private var aspectRatio: String? {
        displayShape.map { String(format: "%.2f", Double($0)) }
    }

    /// "this display's resolution (2852×2006)".
    private var resolutionPhrase: String {
        guard displayWidth > 0, displayHeight > 0 else {
            return "this display's resolution"
        }
        return "this display's resolution (\(displayWidth)×\(displayHeight))"
    }
}

/// A desktop with two windows and a taskbar, at the example's 21:9 shape.
/// Drawn at `width`; the mockup draws it 230 pt wide.
private struct DesktopPicture: View {
    let width: CGFloat

    var body: some View {
        let scale = width / 230
        ZStack(alignment: .topLeading) {
            Theme.diagramDesktop
            RoundedRectangle(cornerRadius: 3 * scale)
                .fill(Theme.diagramWindow)
                .frame(width: 80 * scale, height: 50 * scale)
                .offset(x: 22 * scale, y: 14 * scale)
            RoundedRectangle(cornerRadius: 3 * scale)
                .fill(Theme.diagramSecondWindow)
                .frame(width: 74 * scale, height: 46 * scale)
                .offset(x: 120 * scale, y: 26 * scale)
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                Theme.diagramTaskbar
                    .frame(height: 10 * scale)
            }
        }
        .frame(width: width, height: width * 9 / 21)
    }
}

/// A long arrow pointing right, in a 64 × 20 box.
private struct Arrow: Shape {
    func path(in rect: CGRect) -> Path {
        let x = rect.width / 64
        let y = rect.height / 20
        var path = Path()
        path.move(to: CGPoint(x: 2 * x, y: 10 * y))
        path.addLine(to: CGPoint(x: 60 * x, y: 10 * y))
        path.move(to: CGPoint(x: 52 * x, y: 3 * y))
        path.addLine(to: CGPoint(x: 60 * x, y: 10 * y))
        path.addLine(to: CGPoint(x: 52 * x, y: 17 * y))
        return path
    }
}

/// A rectangle with its top corners rounded, for a sheet that rises from the
/// bottom edge. iOS 15 has no shape for it.
private struct TopRoundedRectangle: Shape {
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        Path(UIBezierPath(roundedRect: rect,
                          byRoundingCorners: [.topLeft, .topRight],
                          cornerRadii: CGSize(width: radius, height: radius)).cgPath)
    }
}
