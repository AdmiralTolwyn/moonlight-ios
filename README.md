# Moonlight iOS/tvOS

## About this fork: Moonlight vNext

This is an unofficial fork of Moonlight for iOS with a redesigned iPhone and
iPad interface. It is designed for the iPhone Duo's two displays, the small
outer one (678×466 points) and the large inner one, and also works on other
iPhones and iPads. The tvOS app is unchanged.

The work is on the [`feature/ui-redesign`](https://github.com/AdmiralTolwyn/moonlight-ios/tree/feature/ui-redesign)
branch. It starts from upstream `master` plus Jeongryeol Yu's UIScene life
cycle changes from upstream
[PR #730](https://github.com/moonlight-stream/moonlight-ios/pull/730), which
let the app use the Duo's full displays. Builds are on internal TestFlight
only and have not yet been tested on a real stream on Duo hardware.

### What changed

The iOS screens are rebuilt in SwiftUI inside the existing UIKit app. Streaming,
pairing, input and the saved settings are upstream's code.

| Screen | Change |
| --- | --- |
| Computers | A list with each PC's state and address. Resume, Pair and Wake buttons sit on the row. |
| App library | A searchable grid. The running app is shown on top with Resume and Quit. A switch shows hidden apps. |
| Pairing | A sheet with the PIN, a Copy button and the steps to do on the PC. |
| Connecting | The connection steps as they happen, then "Waiting for video" until the first frame arrives, with Cancel or Disconnect. |
| Stream menu | Opened by the ••• button at the top of the stream or by swiping in from the left edge. It has Disconnect, Quit, the keyboard, on-screen controls, statistics, and keys to send: Ctrl+Alt+Del, Task Manager, Alt+Tab, Task View, Win and Esc. |
| Settings | A full screen with Video, Controls and touch, Audio and About pages instead of the side panel. "Fill this display" streams at the screen's own resolution. "Why are there black bars?" explains letterboxing and how to fix it on the PC. |

### Screenshots

iPhone Duo, outer display:

| | | |
| --- | --- | --- |
| ![Computers](docs/screenshots/duo-outer-hosts.png) | ![App library](docs/screenshots/duo-outer-apps.png) | ![Pairing](docs/screenshots/duo-outer-pairing.png) |
| Computers | App library | Pairing |
| ![Connecting](docs/screenshots/duo-outer-connecting.png) | ![Waiting for video](docs/screenshots/duo-outer-connecting-waiting.png) | ![Stream menu button](docs/screenshots/duo-outer-stream-menu-handle.png) |
| Connecting | Waiting for video | Stream menu button (•••) |
| ![Stream menu](docs/screenshots/duo-outer-stream-menu.png) | ![Settings](docs/screenshots/duo-outer-settings.png) | ![Black bars help](docs/screenshots/duo-outer-black-bars.png) |
| Stream menu | Settings | Black bars help |

iPhone 18 Pro Max, landscape:

| | | |
| --- | --- | --- |
| ![App library](docs/screenshots/iphone-apps.png) | ![Stream menu](docs/screenshots/iphone-stream-menu.png) | ![Settings](docs/screenshots/iphone-settings.png) |
| App library | Stream menu | Settings |

The screenshots come from the simulator with sample PCs and apps. In a Debug
build, launch the app with `-MoonlightUIPreview <Screen>` to open one of these
screens without a PC (see `Limelight/UI/ScreenPreview.h` for the list).

## Upstream Moonlight

[![CI](https://github.com/moonlight-stream/moonlight-ios/actions/workflows/ci.yml/badge.svg)](https://github.com/moonlight-stream/moonlight-ios/actions/workflows/ci.yml)

[Moonlight for iOS/tvOS](https://moonlight-stream.org) is an open source client for [Sunshine](https://github.com/LizardByte/Sunshine) and NVIDIA GameStream. Moonlight for iOS/tvOS allows you to stream your full collection of games and apps from your powerful desktop computer to your iOS device or Apple TV.

Moonlight also has a [PC client](https://github.com/moonlight-stream/moonlight-qt) and [Android client](https://github.com/moonlight-stream/moonlight-android).

Check out [the Moonlight wiki](https://github.com/moonlight-stream/moonlight-docs/wiki) for more detailed project information, setup guide, or troubleshooting steps.

[![Moonlight for iOS and tvOS](https://moonlight-stream.org/images/App_Store_Badge_135x40.svg)](https://apps.apple.com/us/app/moonlight-game-streaming/id1000551566)

## Building
* Install Xcode from the [App Store page](https://apps.apple.com/us/app/xcode/id497799835)
* Run `git clone --recursive https://github.com/moonlight-stream/moonlight-ios.git`
  *  If you've already clone the repo without `--recursive`, run `git submodule update --init --recursive`
* Open Moonlight.xcodeproj in Xcode
* To run on a real device, you will need to locally modify the signing options:
    * Click on "Moonlight" at the top of the left sidebar
    * Click on the "Signing & Capabilities" tab
    * Under "Targets", select "Moonlight" (for iOS/iPadOS) or "Moonlight TV" (for tvOS)
    * In the "Team" dropdown, select your name. If your name doesn't appear, you may need to sign into Xcode with your Apple account.
    * Change the "Bundle Identifier" to something different. You can add your name or some random letters to make it unique.
    * Now you can select your Apple device in the top bar as a target and click the Play button to run.
