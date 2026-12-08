//
//  SettingsController.m
//  Moonlight
//
//  Created by Diego Waxemberg on 10/27/14.
//  Copyright (c) 2014 Moonlight Stream. All rights reserved.
//

#import "SettingsController.h"
#import "TemporarySettings.h"
#import "DataManager.h"
#import "Utils.h"
#import "Moonlight-Swift.h"

#import <VideoToolbox/VideoToolbox.h>
#import <AVFoundation/AVFoundation.h>

// Explains custom resolutions; opened from About and help
static NSString* const customResolutionUrl = @"https://moonlight-stream.org/custom-resolution";

// One entry per SettingsResolution; the custom one is last
#define RESOLUTION_TABLE_SIZE (SettingsResolutionCustom + 1)

@interface SettingsController () <SettingsDelegate>
@end

@implementation SettingsController {
    SettingsState* _state;
    UIViewController* _viewController;
    UIWindow* _window;
    void (^_onDone)(void);
    CGSize _resolutionTable[RESOLUTION_TABLE_SIZE];
    CGSize _resolutionTableWindowSize;
}

- (instancetype)initWithWindow:(UIWindow*)window onDone:(void (^)(void))onDone {
    self = [super init];
    if (self == nil) {
        return nil;
    }
    _window = window;
    _onDone = onDone;
    _state = [[SettingsState alloc] init];
    _state.setupHelpURL = troubleshootingUrl;
    _state.customResolutionHelpURL = customResolutionUrl;
    [self loadSettings];
    _viewController = [MoonlightUI settingsViewControllerWithState:_state delegate:self];
    return self;
}

- (UIViewController*)viewController {
    return _viewController;
}

#if DEBUG
- (void)showBlackBarsHelp {
    _state.showingBlackBars = YES;
}
#endif

// The window Settings is on once shown, and the one it will cover before
- (UIWindow*)window {
    return _viewController.viewIfLoaded.window ?: _window;
}

#pragma mark - Resolutions

// The safe area and full screen resolutions depend on the display we're
// shown on, which can change while we're alive (like when an iPhone Duo is
// folded or unfolded), so we recompute them whenever our window size changes.
// Returns whether they changed.
- (BOOL)updateDisplayResolutions {
    UIWindow *window = [self window];
    CGSize windowSize = window != nil ? window.bounds.size : CGSizeZero;
    if (_resolutionTable[SettingsResolutionFullDisplay].width > 0 &&
        CGSizeEqualToSize(windowSize, _resolutionTableWindowSize)) {
        return NO;
    }
    _resolutionTableWindowSize = windowSize;

    _resolutionTable[SettingsResolutionSafeArea] = [Utils getDisplayResolutionForWindow:window safeArea:YES];
    _resolutionTable[SettingsResolutionFullDisplay] = [Utils getDisplayResolutionForWindow:window safeArea:NO];
    return YES;
}

- (BOOL)isCustomResolution:(CGSize)res {
    // Also excludes the special display-matching values, which are negative
    if (res.width <= 0 || res.height <= 0) {
        return NO;
    }

    // Only compare against the fixed resolutions, since a custom resolution
    // can match the display-dependent ones on some displays but not others
    for (int i = 0; i < SettingsResolutionSafeArea; i++) {
        if (res.width == _resolutionTable[i].width && res.height == _resolutionTable[i].height) {
            return NO;
        }
    }

    return YES;
}

// Older versions saved the safe area and full screen resolutions as the size of
// the display they were chosen on, computed from the window size and UI scale.
- (BOOL)isLegacyDisplayResolution:(CGSize)res safeArea:(BOOL)safeArea {
    UIWindow *window = [self window];
    CGFloat width = window.frame.size.width;
    if (safeArea) {
        width -= window.safeAreaInsets.left + window.safeAreaInsets.right;
    }
    return window != nil &&
        (NSInteger)res.width == (NSInteger)(width * window.screen.scale) &&
        (NSInteger)res.height == (NSInteger)(window.frame.size.height * window.screen.scale);
}

// Only enable the 4K option for "recent" devices. We'll judge that by whether
// they support HEVC decoding (A9 or later).
- (BOOL)isResolutionAvailable:(SettingsResolution)resolution {
    switch (resolution) {
        case SettingsResolutionP2160:
            return VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC);
        default:
            return YES;
    }
}

- (void)updateResolutionOptions {
    NSMutableArray<SettingsResolutionOption*>* options = [NSMutableArray arrayWithCapacity:RESOLUTION_TABLE_SIZE];
    for (NSInteger i = 0; i < RESOLUTION_TABLE_SIZE; i++) {
        if ([self isResolutionAvailable:i]) {
            [options addObject:[[SettingsResolutionOption alloc] initWithResolution:i
                                                                             width:_resolutionTable[i].width
                                                                            height:_resolutionTable[i].height]];
        }
    }
    _state.resolutionOptions = options;
}

#pragma mark - Reading the settings

- (void)loadSettings {
    DataManager* dataMan = [[DataManager alloc] init];
    TemporarySettings* currentSettings = [dataMan getSettings];

    // Ensure we pick a bitrate that falls exactly onto a slider notch
    _state.bitrate = [SettingsState bitrateStepForBitrate:[currentSettings.bitrate intValue]];

    _resolutionTable[SettingsResolutionP360] = CGSizeMake(640, 360);
    _resolutionTable[SettingsResolutionP720] = CGSizeMake(1280, 720);
    _resolutionTable[SettingsResolutionP1080] = CGSizeMake(1920, 1080);
    _resolutionTable[SettingsResolutionP2160] = CGSizeMake(3840, 2160);
    [self updateDisplayResolutions]; // safe area and full screen
    _resolutionTable[SettingsResolutionCustom] = CGSizeMake([currentSettings.width integerValue], [currentSettings.height integerValue]); // custom initial value

    // Treat display sizes saved by older versions as the display-matching options
    // they were chosen from, so they're saved as such and follow the display
    CGSize saved = _resolutionTable[SettingsResolutionCustom];
    BOOL legacyFull = [self isCustomResolution:saved] && [self isLegacyDisplayResolution:saved safeArea:NO];
    BOOL legacySafeArea = [self isCustomResolution:saved] && !legacyFull && [self isLegacyDisplayResolution:saved safeArea:YES];

    // Don't populate the custom entry unless we have a custom resolution
    if (![self isCustomResolution:saved] || legacyFull || legacySafeArea) {
        _resolutionTable[SettingsResolutionCustom] = CGSizeMake(0, 0);
    }

    SettingsResolution resolution = SettingsResolutionP720;
    if ([currentSettings.width intValue] == RESOLUTION_MATCH_DISPLAY_SAFE_AREA || legacySafeArea) {
        resolution = SettingsResolutionSafeArea;
    }
    else if ([currentSettings.width intValue] == RESOLUTION_MATCH_DISPLAY_FULL || legacyFull) {
        resolution = SettingsResolutionFullDisplay;
    }
    else if ([self isCustomResolution:_resolutionTable[SettingsResolutionCustom]]) {
        resolution = SettingsResolutionCustom;
    }
    else {
        for (int i = 0; i < SettingsResolutionSafeArea; i++) {
            if ((int) _resolutionTable[i].height == [currentSettings.height intValue]
                && (int) _resolutionTable[i].width == [currentSettings.width intValue]
                && [self isResolutionAvailable:i]) {
                resolution = i;
                break;
            }
        }
    }
    _state.resolution = resolution;
    [self updateResolutionOptions];

    // Only show the 120 FPS option if we have a > 60-ish Hz display
    UIScreen* screen = [self window].windowScene.screen ?: UIScreen.mainScreen;
    _state.frameRates = screen.maximumFramesPerSecond > 62 ? @[@30, @60, @120] : @[@30, @60];
    NSInteger framerate = [currentSettings.framerate integerValue];
    _state.frameRate = [_state.frameRates containsObject:@(framerate)] ? framerate : 60;

    // Only offer the codecs this device decodes in hardware
    _state.hevcAvailable = VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC);
#if defined(__IPHONE_16_0) || defined(__TVOS_16_0)
    _state.av1Available = VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1);
#endif
    switch (currentSettings.preferredCodec) {
        case CODEC_PREF_AUTO:
            _state.codec = SettingsCodecAutomatic;
            break;

        case CODEC_PREF_AV1:
            _state.codec = _state.av1Available ? SettingsCodecAv1 : SettingsCodecAutomatic;
            break;

        case CODEC_PREF_HEVC:
            _state.codec = _state.hevcAvailable ? SettingsCodecHevc : SettingsCodecAutomatic;
            break;

        case CODEC_PREF_H264:
            _state.codec = SettingsCodecH264;
            break;
    }

    _state.hdrAvailable = VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC) && (AVPlayer.availableHDRModes & AVPlayerHDRModeHDR10);
    _state.hdrEnabled = _state.hdrAvailable && currentSettings.enableHdr;

    _state.touchscreenMode = currentSettings.absoluteTouchMode;
    _state.statisticsOverlay = currentSettings.statsOverlay;
    _state.citrixX1Mouse = currentSettings.btMouseSupport;
    _state.optimizeGames = currentSettings.optimizeGames;
    _state.smoothestVideo = currentSettings.useFramePacing;
    _state.multiController = currentSettings.multiController;
    _state.swapABXYButtons = currentSettings.swapABXYButtons;
    _state.playAudioOnPC = currentSettings.playAudioOnPC;
    _state.onScreenControlsLevel = [currentSettings.onscreenControls integerValue];

    [self updateRecommendedBitrate];
}

#pragma mark - Bitrate

- (NSInteger)chosenStreamWidth {
    return _resolutionTable[_state.resolution].width;
}

- (NSInteger)chosenStreamHeight {
    return _resolutionTable[_state.resolution].height;
}

- (void)updateRecommendedBitrate {
    NSInteger fps = _state.frameRate;
    NSInteger width = [self chosenStreamWidth];
    NSInteger height = [self chosenStreamHeight];
    NSInteger defaultBitrate;

    // This logic is shamelessly stolen from Moonlight Qt:
    // https://github.com/moonlight-stream/moonlight-qt/blob/master/app/settings/streamingpreferences.cpp

    // Don't scale bitrate linearly beyond 60 FPS. It's definitely not a linear
    // bitrate increase for frame rate once we get to values that high.
    float frameRateFactor = (fps <= 60 ? fps : (sqrtf(fps / 60.f) * 60.f)) / 30.f;

    // TODO: Collect some empirical data to see if these defaults make sense.
    // We're just using the values that the Shield used, as we have for years.
    struct {
        NSInteger pixels;
        int factor;
    } resTable[] = {
        { 640 * 360, 1 },
        { 854 * 480, 2 },
        { 1280 * 720, 5 },
        { 1920 * 1080, 10 },
        { 2560 * 1440, 20 },
        { 3840 * 2160, 40 },
        { -1, -1 }
    };

    // Calculate the resolution factor by linear interpolation of the resolution table
    float resolutionFactor;
    NSInteger pixels = width * height;
    for (int i = 0;; i++) {
        if (pixels == resTable[i].pixels) {
            // We can bail immediately for exact matches
            resolutionFactor = resTable[i].factor;
            break;
        }
        else if (pixels < resTable[i].pixels) {
            if (i == 0) {
                // Never go below the lowest resolution entry
                resolutionFactor = resTable[i].factor;
            }
            else {
                // Interpolate between the entry greater than the chosen resolution (i) and the entry less than the chosen resolution (i-1)
                resolutionFactor = ((float)(pixels - resTable[i-1].pixels) / (resTable[i].pixels - resTable[i-1].pixels)) * (resTable[i].factor - resTable[i-1].factor) + resTable[i-1].factor;
            }
            break;
        }
        else if (resTable[i].pixels == -1) {
            // Never go above the highest resolution entry
            resolutionFactor = resTable[i-1].factor;
            break;
        }
    }

    defaultBitrate = round(resolutionFactor * frameRateFactor) * 1000;
    _state.recommendedBitrate = MIN(defaultBitrate, 100000);
}

// A new resolution or frame rate starts from its default bitrate, as in the
// old settings panel
- (void)streamModeChanged {
    [self updateRecommendedBitrate];
    _state.bitrate = _state.recommendedBitrate;
}

#pragma mark - SettingsDelegate

- (void)settingsChooseResolution:(SettingsResolution)resolution {
    if (resolution == SettingsResolutionCustom) {
        [self promptCustomResolutionDialog];
        return;
    }
    _state.resolution = resolution;
    [self streamModeChanged];
}

- (void)settingsChooseFrameRate:(NSInteger)frameRate {
    _state.frameRate = frameRate;
    [self streamModeChanged];
}

- (void)settingsDisplayDidChange {
    // The sizes shown follow the display; the bitrate stays as chosen
    if ([self updateDisplayResolutions]) {
        [self updateResolutionOptions];
        [self updateRecommendedBitrate];
    }
}

- (void)settingsDone {
    if (_viewController.presentingViewController == nil || _viewController.isBeingDismissed) {
        return;
    }
    [self saveSettings];
    [_viewController dismissViewControllerAnimated:YES completion:_onDone];
}

#pragma mark - Custom resolution

- (void) promptCustomResolutionDialog {
    UIAlertController *alertController = [UIAlertController alertControllerWithTitle:@"Enter Custom Resolution" message:nil preferredStyle:UIAlertControllerStyleAlert];
    CGSize current = _resolutionTable[SettingsResolutionCustom];

    [alertController addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.placeholder = @"Video Width";
        textField.clearButtonMode = UITextFieldViewModeAlways;
        textField.borderStyle = UITextBorderStyleRoundedRect;
        textField.keyboardType = UIKeyboardTypeNumberPad;

        if (current.width == 0) {
            textField.text = @"";
        }
        else {
            textField.text = [NSString stringWithFormat:@"%d", (int) current.width];
        }
    }];

    [alertController addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.placeholder = @"Video Height";
        textField.clearButtonMode = UITextFieldViewModeAlways;
        textField.borderStyle = UITextBorderStyleRoundedRect;
        textField.keyboardType = UIKeyboardTypeNumberPad;

        if (current.height == 0) {
            textField.text = @"";
        }
        else {
            textField.text = [NSString stringWithFormat:@"%d", (int) current.height];
        }
    }];

    __weak SettingsController* weakSelf = self;
    [alertController addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSArray * textfields = alertController.textFields;
        UITextField *widthField = textfields[0];
        UITextField *heightField = textfields[1];

        long width = [widthField.text integerValue];
        long height = [heightField.text integerValue];
        if (width <= 0 || height <= 0) {
            // Keep the previous choice
            return;
        }

        // H.264 maximum
        int maxResolutionDimension = 4096;
        if (VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC)) {
            // HEVC maximum
            maxResolutionDimension = 8192;
        }

        // Cap to maximum valid dimensions
        width = MIN(width, maxResolutionDimension);
        height = MIN(height, maxResolutionDimension);

        // Cap to minimum valid dimensions
        width = MAX(width, 256);
        height = MAX(height, 256);

        // Video encoders require even dimensions
        width &= ~1;
        height &= ~1;

        [weakSelf chooseCustomResolution:CGSizeMake(width, height)];
    }]];

    // Cancel keeps the previous choice
    [alertController addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];

    [_viewController presentViewController:alertController animated:YES completion:nil];
}

- (void)chooseCustomResolution:(CGSize)size {
    _resolutionTable[SettingsResolutionCustom] = size;
    [self updateResolutionOptions];
    _state.resolution = SettingsResolutionCustom;
    [self streamModeChanged];

    UIAlertController *alertController = [UIAlertController alertControllerWithTitle:@"Custom Resolution Selected" message: @"Custom resolutions are not officially supported by GeForce Experience, so it will not set your host display resolution. You will need to set it manually while in game.\n\nResolutions that are not supported by your client or host PC may cause streaming errors." preferredStyle:UIAlertControllerStyleAlert];
    [alertController addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [_viewController presentViewController:alertController animated:YES completion:nil];
}

#pragma mark - Saving the settings

- (uint32_t) chosenCodecPreference {
    switch (_state.codec) {
        case SettingsCodecH264:
            return CODEC_PREF_H264;
        case SettingsCodecHevc:
            return CODEC_PREF_HEVC;
        case SettingsCodecAv1:
            return CODEC_PREF_AV1;
        case SettingsCodecAutomatic:
        default:
            return CODEC_PREF_AUTO;
    }
}

- (void) saveSettings {
    DataManager* dataMan = [[DataManager alloc] init];
    NSInteger height = [self chosenStreamHeight];
    NSInteger width = [self chosenStreamWidth];

    // Save the safe area and full screen options as special values, so they will
    // match whichever display the stream is started on rather than this one
    if (_state.resolution == SettingsResolutionSafeArea) {
        width = height = RESOLUTION_MATCH_DISPLAY_SAFE_AREA;
    }
    else if (_state.resolution == SettingsResolutionFullDisplay) {
        width = height = RESOLUTION_MATCH_DISPLAY_FULL;
    }

    [dataMan saveSettingsWithBitrate:_state.bitrate
                           framerate:_state.frameRate
                              height:height
                               width:width
                         audioConfig:2 // Stereo
                    onscreenControls:_state.onScreenControlsLevel
                       optimizeGames:_state.optimizeGames
                     multiController:_state.multiController
                     swapABXYButtons:_state.swapABXYButtons
                           audioOnPC:_state.playAudioOnPC
                      preferredCodec:[self chosenCodecPreference]
                      useFramePacing:_state.smoothestVideo
                           enableHdr:_state.hdrAvailable && _state.hdrEnabled
                      btMouseSupport:_state.citrixX1Mouse
                   absoluteTouchMode:_state.touchscreenMode
                        statsOverlay:_state.statisticsOverlay];
}

@end
