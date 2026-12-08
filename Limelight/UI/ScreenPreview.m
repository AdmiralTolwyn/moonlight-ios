//
//  ScreenPreview.m
//  Moonlight
//
//  Copyright (c) 2026 Moonlight Stream. All rights reserved.
//

#if DEBUG

#import "ScreenPreview.h"
#import "Utils.h"
#import "OnScreenControls.h"
#import "Moonlight-Swift.h"

// Launch arguments of the form "-Key Value" land in NSUserDefaults' argument
// domain, which is never written to disk.
static NSString* const kScreenPreviewArgument = @"MoonlightUIPreview";

// The preview gets a window of its own. Presented from the main window, it sat
// on top of the loading frame shown at launch and went away when that frame
// was dismissed. The window is never made key, because the loading frame
// presents itself from the key window.
static UIWindow* previewWindow;

// Stands in for StreamFrameViewController behind the stream menu preview: the
// menu's own state changes take effect, actions that need a stream are logged.
@interface StreamMenuPreviewDelegate : NSObject <StreamMenuDelegate>
@property (nonatomic) StreamMenuState* state;
@end

// The menu holds its delegate weakly
static StreamMenuPreviewDelegate* streamMenuPreviewDelegate;

@implementation ScreenPreview

+ (void)presentIfRequestedInScene:(UIWindowScene*)scene {
    static BOOL presented = NO;
    NSString* screen = [[NSUserDefaults standardUserDefaults] stringForKey:kScreenPreviewArgument];
    if (presented || screen == nil || scene == nil) {
        return;
    }
    presented = YES;
    
    UIViewController* preview = [self viewControllerForScreen:screen];
    if (preview == nil) {
        Log(LOG_W, @"Unknown screen preview: %@", screen);
        return;
    }
    
    previewWindow = [[UIWindow alloc] initWithWindowScene:scene];
    previewWindow.windowLevel = UIWindowLevelNormal + 1;
    previewWindow.rootViewController = [[UIViewController alloc] init];
    previewWindow.hidden = NO;
    
    // Present once the new window is in the view hierarchy
    dispatch_async(dispatch_get_main_queue(), ^{
        [previewWindow.rootViewController presentViewController:preview animated:YES completion:nil];
    });
}

+ (void)closePreview {
    previewWindow.hidden = YES;
    previewWindow = nil;
}

// One case per SwiftUI screen, each with sample data.
+ (UIViewController*)viewControllerForScreen:(NSString*)screen {
    if ([screen isEqualToString:@"Pairing"]) {
        return [MoonlightUI pairingViewControllerWithHostName:@"LIVING-ROOM"
                                                          pin:@"4817"
                                                      helpURL:troubleshootingUrl
                                                     onCancel:^{
            [ScreenPreview closePreview];
        }];
    }
    if ([screen isEqualToString:@"Connecting"]) {
        // One step done and one in progress. No box art, so the placeholder
        // tile shows. The codec is shown although a real connection only
        // learns it later, so the longest details line gets laid out.
        ConnectingState* state = [[ConnectingState alloc] initWithAppName:@"Desktop"
                                                                 hostName:@"GAMING-PC"
                                                                   boxArt:nil
                                                                    width:2852
                                                                   height:2006
                                                                frameRate:60
                                                                 resuming:NO];
        state.step = ConnectingStepStartingApp;
        state.codec = @"HEVC";
        UIViewController* connecting = [MoonlightUI connectingViewControllerWithState:state onCancel:^{
            [ScreenPreview closePreview];
        }];
        // The stream view controller embeds this screen; shown on its own it
        // needs to cover the whole window the same way.
        connecting.modalPresentationStyle = UIModalPresentationFullScreen;
        return connecting;
    }
    if ([screen isEqualToString:@"StreamMenu"] || [screen isEqualToString:@"StreamMenuQuit"]) {
        // Statistics on and Full controls, as in the mockup
        StreamMenuState* state = [[StreamMenuState alloc] initWithAppName:@"Desktop"
                                                                 hostName:@"GAMING-PC"
                                                onScreenControlsAvailable:YES];
        state.onScreenControlsLevel = OnScreenControlsLevelFull;
        state.statisticsEnabled = YES;
        state.confirmingQuit = [screen isEqualToString:@"StreamMenuQuit"];
        streamMenuPreviewDelegate = [[StreamMenuPreviewDelegate alloc] init];
        streamMenuPreviewDelegate.state = state;
        
        // The stream view controller embeds the menu over the video; here a
        // plain background stands in for the video
        UIViewController* stream = [[UIViewController alloc] init];
        stream.view.backgroundColor = [UIColor colorWithRed:0x1B / 255.0 green:0x24 / 255.0 blue:0x33 / 255.0 alpha:1];
        stream.modalPresentationStyle = UIModalPresentationFullScreen;
        UIViewController* menu = [MoonlightUI streamMenuViewControllerWithState:state delegate:streamMenuPreviewDelegate];
        [stream addChildViewController:menu];
        menu.view.frame = stream.view.bounds;
        menu.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [stream.view addSubview:menu.view];
        [menu didMoveToParentViewController:stream];
        return stream;
    }
    return nil;
}

@end

@implementation StreamMenuPreviewDelegate

- (void)streamMenuClose {
    [ScreenPreview closePreview];
}

- (void)streamMenuDisconnect {
    Log(LOG_I, @"Stream menu preview: Disconnect");
    [ScreenPreview closePreview];
}

- (void)streamMenuQuitApp {
    Log(LOG_I, @"Stream menu preview: Quit");
    [ScreenPreview closePreview];
}

- (void)streamMenuShowKeyboard {
    Log(LOG_I, @"Stream menu preview: Keyboard");
}

- (void)streamMenuSetOnScreenControlsLevel:(NSInteger)level {
    self.state.onScreenControlsLevel = level;
}

- (void)streamMenuSetStatisticsEnabled:(BOOL)enabled {
    self.state.statisticsEnabled = enabled;
}

- (void)streamMenuSendKeyCombination:(NSArray<NSNumber*>*)keyCodes {
    Log(LOG_I, @"Stream menu preview: send keys %@", keyCodes);
}

@end

#endif
