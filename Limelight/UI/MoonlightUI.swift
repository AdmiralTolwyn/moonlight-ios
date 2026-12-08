//
//  MoonlightUI.swift
//  Moonlight
//
//  Copyright (c) 2026 Moonlight Stream. All rights reserved.
//

import SwiftUI
import UIKit

/// Objective-C entry point to the SwiftUI screens of the redesign.
///
/// Each screen gets one factory that returns a ready-to-present view
/// controller. The UIKit caller presents it and dismisses it again with
/// `-dismissViewControllerAnimated:completion:`, so the returned controller is
/// also the handle the caller keeps.
@MainActor
@objc(MoonlightUI)
final class MoonlightUI: NSObject {
    /// The pairing sheet for `hostName`, showing `pin`.
    ///
    /// - Parameters:
    ///   - helpURL: Opened by "Pairing help". Pass Utils' `troubleshootingUrl`.
    ///   - onCancel: Runs after Cancel has dismissed the sheet. That is the point
    ///     where UIAlertController runs an action's handler, so a caller moving
    ///     from an alert keeps the same order of events.
    @objc(pairingViewControllerWithHostName:pin:helpURL:onCancel:)
    static func pairingViewController(hostName: String,
                                      pin: String,
                                      helpURL: String,
                                      onCancel: @escaping () -> Void) -> UIViewController {
        let controller = sheetController(rootView: PairingView(hostName: hostName,
                                                               pin: pin,
                                                               helpURL: URL(string: helpURL),
                                                               onCancel: {}))
        controller.rootView.onCancel = { [weak controller] in
            // Ignore Cancel once the sheet is on its way out, whether from an
            // earlier tap or from the pairing result dismissing it.
            guard let controller, controller.presentingViewController != nil, !controller.isBeingDismissed else {
                return
            }
            controller.dismiss(animated: true, completion: onCancel)
        }
        return controller
    }

    /// Hosts `rootView` as a sheet that draws its own scrim over the screen
    /// that presents it.
    private static func sheetController<Content: View>(rootView: Content) -> UIHostingController<Content> {
        let controller = UIHostingController(rootView: rootView)
        controller.view.backgroundColor = .clear
        controller.modalPresentationStyle = .overFullScreen
        controller.modalTransitionStyle = .crossDissolve
        // The mockups are dark only.
        controller.overrideUserInterfaceStyle = .dark
        return controller
    }
}
