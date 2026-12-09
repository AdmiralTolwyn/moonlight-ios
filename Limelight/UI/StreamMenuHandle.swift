//
//  StreamMenuHandle.swift
//  Moonlight
//
//  Copyright (c) 2026 Moonlight Stream. All rights reserved.
//

import SwiftUI
import UIKit

/// The button that floats at the top of a running stream and opens the
/// stream menu (Disconnect, Quit, the keyboard and the stream settings).
///
/// The left-edge swipe opens the same menu, but nothing on screen showed it,
/// so there was no visible way out of a stream. Like the connection bar of a
/// remote desktop client, the button can be dragged sideways along the top
/// edge, away from whatever it covers, and fades once left alone.
///
/// StreamFrameViewController adds it when the first frame arrives and calls
/// `updatePosition()` whenever its view lays out. It is UIKit rather than
/// SwiftUI because it is a small view moved around over the stream, with its
/// own tap and drag recognisers.
@MainActor
@objc(StreamMenuHandle)
final class StreamMenuHandle: UIView {
    /// The touch area: the visible pill plus a margin, at least the minimum
    /// tap target tall.
    private static let size = CGSize(width: 68, height: Theme.minimumTapTarget)
    private static let pillSize = CGSize(width: 52, height: 28)
    /// Gap between the top of the safe area and the touch area.
    private static let topMargin: CGFloat = 2
    /// Opacity once the button has been left alone, so it covers less of the
    /// picture while staying findable.
    private static let idleAlpha: CGFloat = 0.4
    private static let idleDelay: TimeInterval = 3

    private let onTap: () -> Void
    private let pill = UIView()
    /// Where the button sits along the top edge, from 0 (left end of the safe
    /// area) to 1 (right end). A fraction rather than points, so it keeps its
    /// place when the view resizes (rotation, folding, iPad multitasking).
    private var position: CGFloat = 0.5
    private var fadeWork: DispatchWorkItem?

    /// - Parameter onTap: Opens the stream menu.
    @objc(initWithOnTap:)
    init(onTap: @escaping () -> Void) {
        self.onTap = onTap
        super.init(frame: CGRect(origin: .zero, size: Self.size))

        pill.frame = CGRect(x: (Self.size.width - Self.pillSize.width) / 2,
                            y: (Self.size.height - Self.pillSize.height) / 2,
                            width: Self.pillSize.width,
                            height: Self.pillSize.height)
        pill.backgroundColor = UIColor(Theme.menuBackground)
        pill.layer.cornerRadius = Self.pillSize.height / 2
        pill.layer.borderWidth = 1
        pill.layer.borderColor = UIColor(Theme.menuSeparator).cgColor
        pill.isUserInteractionEnabled = false
        addSubview(pill)

        let icon = UIImageView(image: UIImage(systemName: "ellipsis",
                                              withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .bold)))
        icon.tintColor = UIColor(Theme.label)
        icon.center = CGPoint(x: Self.pillSize.width / 2, y: Self.pillSize.height / 2)
        pill.addSubview(icon)

        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(dragged(_:))))

        isAccessibilityElement = true
        accessibilityLabel = "Stream menu"
        accessibilityHint = "Disconnect, quit, the keyboard and stream settings."
        accessibilityTraits = .button

        scheduleFade()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    /// Places the button along the top of its superview's safe area, at its
    /// remembered position.
    @objc func updatePosition() {
        guard let superview else {
            return
        }
        let range = horizontalRange(in: superview)
        center = CGPoint(x: range.lowerBound + position * (range.upperBound - range.lowerBound),
                         y: superview.safeAreaInsets.top + Self.topMargin + Self.size.height / 2)
    }

    override func accessibilityActivate() -> Bool {
        onTap()
        return true
    }

    // MARK: - Private

    /// The x positions the button's centre may take in `superview`.
    private func horizontalRange(in superview: UIView) -> ClosedRange<CGFloat> {
        let insets = superview.safeAreaInsets
        let minX = insets.left + Self.size.width / 2
        let maxX = superview.bounds.width - insets.right - Self.size.width / 2
        return minX...max(minX, maxX)
    }

    @objc private func tapped() {
        wake()
        onTap()
    }

    @objc private func dragged(_ recognizer: UIPanGestureRecognizer) {
        guard let superview else {
            return
        }
        wake()
        let range = horizontalRange(in: superview)
        let x = min(max(recognizer.location(in: superview).x, range.lowerBound), range.upperBound)
        let span = range.upperBound - range.lowerBound
        position = span > 0 ? (x - range.lowerBound) / span : 0.5
        updatePosition()
    }

    /// Back to full opacity, then fade again after a while.
    private func wake() {
        alpha = 1
        scheduleFade()
    }

    private func scheduleFade() {
        fadeWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            UIView.animate(withDuration: 0.3) {
                self?.alpha = Self.idleAlpha
            }
        }
        fadeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.idleDelay, execute: work)
    }
}
