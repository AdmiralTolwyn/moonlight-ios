//
//  SettingsController.h
//  Moonlight
//
//  Created by Diego Waxemberg on 10/27/14.
//  Copyright (c) 2014 Moonlight Stream. All rights reserved.
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

// Runs the Settings screen (SwiftUI): reads the saved settings, applies the
// rules behind them (the resolutions, frame rates and codecs this device
// offers, and the default bitrate for a stream), and saves them on Done.
// The screen holds it weakly, so the caller keeps it until onDone runs.
@interface SettingsController : NSObject

// window is the one Settings will cover; the resolutions that match the
// display are sized from it until Settings is on screen, then from the
// window Settings is in.
// onDone runs once Done has saved the settings and dismissed the screen.
- (instancetype)initWithWindow:(UIWindow*)window onDone:(void (^)(void))onDone;
- (instancetype)init NS_UNAVAILABLE;

// The screen, to present. It dismisses itself on Done.
@property (nonatomic, readonly) UIViewController* viewController;

#if DEBUG
// Opens the black bars help over the settings, for the screen previews
- (void)showBlackBarsHelp;
#endif

@end

NS_ASSUME_NONNULL_END
