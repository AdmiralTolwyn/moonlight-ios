//
//  ActionMenu.swift
//  Moonlight
//
//  Copyright (c) 2026 Moonlight Stream. All rights reserved.
//

import SwiftUI

/// One entry of a menu that MainFrameViewController builds once, with the
/// same items, titles, roles and conditions as its UIKit alert.
@objc(ActionMenuItem)
final class ActionMenuItem: NSObject {
    @objc let title: String
    /// SF Symbol beside the title. The UIKit alert shows none.
    @objc let systemImage: String?
    /// Shown in the destructive style, as the alert's action is.
    @objc let destructive: Bool
    /// Runs the action the alert's button runs.
    let perform: () -> Void

    @objc init(title: String, systemImage: String?, destructive: Bool, perform: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.destructive = destructive
        self.perform = perform
    }
}

/// A menu with the message the UIKit alert shows above its buttons (empty
/// for none) and its items in order.
@objc(ActionMenu)
final class ActionMenu: NSObject {
    @objc let message: String
    @objc let items: [ActionMenuItem]

    @objc init(message: String, items: [ActionMenuItem]) {
        self.message = message
        self.items = items
    }
}

/// The content of a `.contextMenu` for `menu`: the message as a section
/// header, which cannot be tapped, then one button per item.
struct ActionMenuContent: View {
    let menu: ActionMenu

    var body: some View {
        if menu.message.isEmpty {
            buttons
        } else {
            Section {
                buttons
            } header: {
                Text(menu.message)
            }
        }
    }

    private var buttons: some View {
        ForEach(Array(menu.items.enumerated()), id: \.offset) { _, item in
            Button(role: item.destructive ? .destructive : nil, action: item.perform) {
                if let systemImage = item.systemImage {
                    Label(item.title, systemImage: systemImage)
                } else {
                    Text(item.title)
                }
            }
        }
    }
}
