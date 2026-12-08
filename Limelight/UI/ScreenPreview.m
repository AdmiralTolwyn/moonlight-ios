//
//  ScreenPreview.m
//  Moonlight
//
//  Copyright (c) 2026 Moonlight Stream. All rights reserved.
//

#if DEBUG

#import "ScreenPreview.h"
#import "Utils.h"
#import "Moonlight-Swift.h"

// Launch arguments of the form "-Key Value" land in NSUserDefaults' argument
// domain, which is never written to disk.
static NSString* const kScreenPreviewArgument = @"MoonlightUIPreview";

// The preview gets a window of its own. Presented from the main window, it sat
// on top of the loading frame shown at launch and went away when that frame
// was dismissed. The window is never made key, because the loading frame
// presents itself from the key window.
static UIWindow* previewWindow;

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
    return nil;
}

@end

#endif
