//
//  ScreenPreview.h
//  Moonlight
//
//  Copyright (c) 2026 Moonlight Stream. All rights reserved.
//

#if DEBUG

/// Debug builds only: shows one SwiftUI screen with sample data, so it can be
/// seen in the simulator without a PC. Launch with the argument pair
/// `-MoonlightUIPreview <Screen>`, where Screen is `Pairing`, `Connecting`,
/// `ConnectingWaiting` (connected, waiting for the first frame),
/// `StreamMenuHandle` (the button that opens the stream menu), `StreamMenu`, `StreamMenuQuit` (the stream menu asking to confirm Quit),
/// `Apps` (the app library), `AppsHidden` (the app library showing hidden
/// apps), `Hosts` (the Computers list with the mockup's four hosts),
/// `HostsWake` (its wake-sent, MAC-unknown and checking cards),
/// `HostsEmpty` (no hosts yet), `Settings` or `BlackBars` (Settings with the
/// black bars help open). The two Settings screens show this device's real
/// settings rather than sample data, and Done saves them.
///
/// Two more screens are the real-screen hook: `RealHosts` (the computers)
/// and `RealApps` (the app library of the first sample host). They run the
/// real MainFrameViewController in its navigation controller, with sample
/// hosts and apps held in memory only. MainFrameViewController never saves
/// them, pauses discovery for them, and logs any action that would contact,
/// wake, pair with or stream from one instead of running it. Their
/// addresses are TEST-NET (192.0.2.x).
///
/// The DEBUG macro compiles it out of Release builds. It is Objective-C
/// because Swift had no DEBUG condition when it was written; Swift code can
/// now use `#if DEBUG` as well.
@class TemporaryHost;

@interface ScreenPreview : NSObject

/// Presents the requested screen in its own window over `scene`, once per
/// launch. Does nothing when the launch argument is absent or names a
/// real-screen hook.
+ (void)presentIfRequestedInScene:(UIWindowScene*)scene;

/// The sample hosts for the real-screen hook, the first one being the host
/// `RealApps` opens. Nil when no real-screen hook was requested.
+ (NSArray<TemporaryHost*>*)realScreenSampleHosts;

/// Whether the real-screen hook opens the first sample host's app library.
+ (BOOL)realScreenShowsApps;

@end

#endif
