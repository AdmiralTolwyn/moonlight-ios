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
/// `StreamMenu`, `StreamMenuQuit` (the stream menu asking to confirm Quit),
/// `Apps` (the app library) or `AppsHidden` (the app library showing hidden
/// apps).
/// The DEBUG macro compiles it out of Release builds. It is Objective-C
/// because Swift had no DEBUG condition when it was written; Swift code can
/// now use `#if DEBUG` as well.
@interface ScreenPreview : NSObject

/// Presents the requested screen in its own window over `scene`, once per
/// launch. Does nothing when the launch argument is absent.
+ (void)presentIfRequestedInScene:(UIWindowScene*)scene;

@end

#endif
