//
//  KeyboardSupport.h
//  Moonlight
//
//  Created by Diego Waxemberg on 8/25/18.
//  Copyright © 2018 Moonlight Game Streaming Project. All rights reserved.
//

#import <Foundation/Foundation.h>

@interface KeyboardSupport : NSObject

struct KeyEvent {
    u_short keycode;
    u_short modifierKeycode;
    u_char modifier;
};

+ (BOOL)sendKeyEventForPress:(UIPress*)press down:(BOOL)down API_AVAILABLE(ios(13.4));
+ (BOOL)sendKeyEvent:(UIKey*)key down:(BOOL)down API_AVAILABLE(ios(13.4));
+ (struct KeyEvent) translateKeyEvent:(unichar) inputChar withModifierFlags:(UIKeyModifierFlags)modifierFlags;

// Presses keyCodes (Windows virtual-key codes) in order, holds them briefly,
// then releases them in reverse order. A single key is one key press. Used by
// the keyboard toolbar's keys and the stream menu's Send keys. It sleeps on
// the calling thread while the keys are held.
+ (void)sendKeyCombination:(NSArray<NSNumber*>*)keyCodes;

@end
