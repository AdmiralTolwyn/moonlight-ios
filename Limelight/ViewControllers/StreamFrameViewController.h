//
//  StreamFrameViewController.h
//  Moonlight
//
//  Created by Diego Waxemberg on 1/18/14.
//  Copyright (c) 2015 Moonlight Stream. All rights reserved.
//

#import "Connection.h"
#import "StreamConfiguration.h"
#import "StreamView.h"

#import <UIKit/UIKit.h>

#if TARGET_OS_TV
@import GameController;

@interface StreamFrameViewController : GCEventViewController <ConnectionCallbacks, ControllerSupportDelegate, UserInteractionDelegate, UIScrollViewDelegate>
#else
@interface StreamFrameViewController : UIViewController <ConnectionCallbacks, ControllerSupportDelegate, UserInteractionDelegate, UIScrollViewDelegate>
#endif
@property (nonatomic) StreamConfiguration* streamConfig;

#if !TARGET_OS_TV
// Shown on the connecting screen; set together with streamConfig
@property (nonatomic) NSString* hostName;
// The app's box art from the local cache, or nil for a placeholder tile
@property (nonatomic) UIImage* boxArt;
// Whether the app list shows the app as running, so the stream resumes it
@property (nonatomic) BOOL resumingApp;
#endif

-(void)updatePreferredDisplayMode:(BOOL)streamActive;

@end
