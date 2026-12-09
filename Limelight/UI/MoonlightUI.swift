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

    /// The connecting screen, showing `state`.
    ///
    /// The caller adds the returned controller as a child that covers its
    /// stream view, and removes it once the first frame arrives. It is not
    /// presented: a child leaves the caller's gesture recognisers (such as
    /// the left-edge swipe) working, and goes away without a dismissal.
    ///
    /// - Parameter onCancel: Runs when Cancel is tapped, or Disconnect once
    ///   connected and waiting for video.
    @objc(connectingViewControllerWithState:onCancel:)
    static func connectingViewController(state: ConnectingState,
                                         onCancel: @escaping () -> Void) -> UIViewController {
        hostingController(rootView: ConnectingView(state: state, onCancel: onCancel))
    }

    /// The stream menu, showing `state` and acting through `delegate`.
    ///
    /// Like the connecting screen, the caller adds the returned controller as
    /// a child covering its stream view, and removes it when `delegate` is
    /// asked to close the menu.
    ///
    /// - Parameter delegate: Held weakly; it is expected to own the controller.
    @objc(streamMenuViewControllerWithState:delegate:)
    static func streamMenuViewController(state: StreamMenuState,
                                         delegate: StreamMenuDelegate) -> UIViewController {
        hostingController(rootView: StreamMenuView(state: state, delegate: delegate))
    }

    /// The app library of the selected host, showing `state` and acting
    /// through `delegate`.
    ///
    /// The caller embeds the returned controller as a child and shows or
    /// hides its view with the host list; it is never presented.
    ///
    /// - Parameter delegate: Held weakly; it is expected to own the controller.
    @objc(appLibraryViewControllerWithState:delegate:)
    static func appLibraryViewController(state: AppLibraryState,
                                         delegate: AppLibraryDelegate) -> UIViewController {
        hostingController(rootView: AppLibraryView(state: state, delegate: delegate))
    }

    /// The Computers list, showing `state` and acting through `delegate`.
    ///
    /// Like the app library, the caller embeds the returned controller as a
    /// child and shows or hides its view; it is never presented.
    ///
    /// - Parameter delegate: Held weakly; it is expected to own the controller.
    @objc(computersViewControllerWithState:delegate:)
    static func computersViewController(state: ComputersState,
                                        delegate: ComputersDelegate) -> UIViewController {
        hostingController(rootView: ComputersView(state: state, delegate: delegate))
    }

    /// Settings, showing `state` and acting through `delegate`.
    ///
    /// The caller presents the returned controller full screen and dismisses
    /// it when `delegate` is told Done.
    ///
    /// - Parameter delegate: Held weakly; it is expected to own the controller.
    @objc(settingsViewControllerWithState:delegate:)
    static func settingsViewController(state: SettingsState,
                                       delegate: SettingsDelegate) -> UIViewController {
        let controller = hostingController(rootView: SettingsView(state: state, delegate: delegate))
        controller.modalPresentationStyle = .fullScreen
        return controller
    }

    /// Gives `navigationBar` the look of the redesigned screens below it: an
    /// opaque bar in `Theme.screenBackground` with a white title and items,
    /// where the storyboards draw it light grey. Also sets `barTintColor`,
    /// which MainFrameViewController reads to fill the area above the bar.
    @objc(styleNavigationBar:)
    static func styleNavigationBar(_ navigationBar: UINavigationBar) {
        let background = UIColor(Theme.screenBackground)
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = background
        appearance.titleTextAttributes = [.foregroundColor: UIColor(Theme.label)]
        navigationBar.standardAppearance = appearance
        navigationBar.scrollEdgeAppearance = appearance
        navigationBar.compactAppearance = appearance
        navigationBar.compactScrollEdgeAppearance = appearance
        navigationBar.barStyle = .black
        navigationBar.isTranslucent = false
        navigationBar.barTintColor = background
        navigationBar.tintColor = UIColor(Theme.label)
    }

    /// Hosts `rootView` as a sheet that draws its own scrim over the screen
    /// that presents it.
    private static func sheetController<Content: View>(rootView: Content) -> UIHostingController<Content> {
        let controller = hostingController(rootView: rootView)
        controller.modalPresentationStyle = .overFullScreen
        controller.modalTransitionStyle = .crossDissolve
        return controller
    }

    /// Hosts `rootView` in a transparent, dark-style controller. The SwiftUI
    /// view draws any background it needs.
    private static func hostingController<Content: View>(rootView: Content) -> UIHostingController<Content> {
        let controller = UIHostingController(rootView: rootView)
        controller.view.backgroundColor = .clear
        // The mockups are dark only.
        controller.overrideUserInterfaceStyle = .dark
        return controller
    }
}
