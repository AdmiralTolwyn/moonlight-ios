//
//  StreamView.h
//  Moonlight
//
//  Created by Cameron Gutman on 10/19/14.
//  Copyright (c) 2014 Moonlight Stream. All rights reserved.
//

#import "ControllerSupport.h"
#import "OnScreenControls.h"
#import "Moonlight-Swift.h"
#import "StreamConfiguration.h"

@protocol UserInteractionDelegate <NSObject>

- (void) userInteractionBegan;
- (void) userInteractionEnded;

@end

#if TARGET_OS_TV
@interface StreamView : UIView <X1KitMouseDelegate, UITextFieldDelegate>
#else
@interface StreamView : UIView <X1KitMouseDelegate, UITextFieldDelegate, UIPointerInteractionDelegate>
#endif

- (void) setupStreamView:(ControllerSupport*)controllerSupport
     interactionDelegate:(id<UserInteractionDelegate>)interactionDelegate
                  config:(StreamConfiguration*)streamConfig;
- (void) showOnScreenControls;
- (OnScreenControlsLevel) getCurrentOscState;

// Opens the on-screen keyboard, as the three-finger tap does. Does nothing
// while it is open.
- (void) showKeyboard;

// While YES, nothing new from a hardware keyboard, Citrix X1 mouse or (through
// ControllerSupport's inputSuspended) gamepad or GCMouse reaches the host;
// releases still do. Setting it also closes the on-screen keyboard. The stream
// menu sets it while it is open; touches are held back by the menu itself.
@property (nonatomic) BOOL inputSuspended;

#if !TARGET_OS_TV
// Shows the on-screen controls at level for the rest of the stream, without
// changing settings. Auto follows the connected gamepads, as at stream start.
- (void) setOnScreenControlsLevel:(OnScreenControlsLevel)level;
#endif

#if !TARGET_OS_TV
- (void) updateCursorLocation:(CGPoint)location isMouse:(BOOL)isMouse;
#endif

@end
