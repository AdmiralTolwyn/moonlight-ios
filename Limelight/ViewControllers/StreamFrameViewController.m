//
//  StreamFrameViewController.m
//  Moonlight
//
//  Created by Diego Waxemberg on 1/18/14.
//  Copyright (c) 2015 Moonlight Stream. All rights reserved.
//

#import "StreamFrameViewController.h"
#import "MainFrameViewController.h"
#import "VideoDecoderRenderer.h"
#import "StreamManager.h"
#import "ControllerSupport.h"
#import "DataManager.h"
#import "KeyboardSupport.h"

#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <Limelight.h>

#if TARGET_OS_TV
#import <AVFoundation/AVDisplayCriteria.h>
#import <AVKit/AVDisplayManager.h>
#import <AVKit/UIWindow.h>
#endif

@interface AVDisplayCriteria()
@property(readonly) int videoDynamicRange;
@property(readonly, nonatomic) float refreshRate;
- (id)initWithRefreshRate:(float)arg1 videoDynamicRange:(int)arg2;
@end

@implementation StreamFrameViewController {
    ControllerSupport *_controllerSupport;
    StreamManager *_streamMan;
    TemporarySettings *_settings;
    NSTimer *_inactivityTimer;
    NSTimer *_statsUpdateTimer;
    UITapGestureRecognizer *_menuTapGestureRecognizer;
    UITapGestureRecognizer *_menuDoubleTapGestureRecognizer;
    UITapGestureRecognizer *_playPauseTapGestureRecognizer;
    UITextView *_overlayView;
    // The last status the connection reported (CONN_STATUS_*)
    int _connectionStatus;
#if TARGET_OS_TV
    UILabel *_stageLabel;
    UILabel *_tipLabel;
    UIActivityIndicatorView *_spinner;
#else
    // The connecting screen, from viewDidLoad until the stream is connected
    // and its first frame has arrived, in either order
    ConnectingState *_connectingState;
    UIViewController *_connectingController;
    BOOL _connectionStarted;
    BOOL _videoShown;
    // The button at the top that opens the stream menu, once the stream shows
    StreamMenuHandle *_menuHandle;
    // The stream menu, while it is open
    StreamMenuState *_streamMenuState;
    UIViewController *_streamMenuController;
    // The on-screen controls level chosen at stream start or in the stream
    // menu: Off, Auto, Simple or Full
    OnScreenControlsLevel _onScreenControlsLevel;
#endif
    StreamView *_streamView;
    UIScrollView *_scrollView;
    BOOL _userIsInteracting;
    CGSize _keyboardSize;
    
#if !TARGET_OS_TV
    UIScreenEdgePanGestureRecognizer *_exitSwipeRecognizer;
#endif
}

- (void)viewDidAppear:(BOOL)animated
{
    [super viewDidAppear:animated];
    
#if !TARGET_OS_TV
    [[self revealViewController] setPrimaryViewController:self];
#endif
}

#if TARGET_OS_TV
- (void)controllerPauseButtonPressed:(id)sender { }
- (void)controllerPauseButtonDoublePressed:(id)sender {
    Log(LOG_I, @"Menu double-pressed -- backing out of stream");
    [self returnToMainFrame];
}
- (void)controllerPlayPauseButtonPressed:(id)sender {
    Log(LOG_I, @"Play/Pause button pressed -- backing out of stream");
    [self returnToMainFrame];
}
#endif


- (void)viewDidLoad
{
    [super viewDidLoad];
    
    [self.navigationController setNavigationBarHidden:YES animated:YES];
    
    [UIApplication sharedApplication].idleTimerDisabled = YES;
    
    _settings = [[[DataManager alloc] init] getSettings];
    _connectionStatus = CONN_STATUS_OKAY;
#if !TARGET_OS_TV
    // StreamView applies the same rule when it sets the controls up
    _onScreenControlsLevel = _settings.absoluteTouchMode ? OnScreenControlsLevelOff : (OnScreenControlsLevel)[_settings.onscreenControls integerValue];
#endif
    
#if TARGET_OS_TV
    _stageLabel = [[UILabel alloc] init];
    [_stageLabel setUserInteractionEnabled:NO];
    [_stageLabel setText:[NSString stringWithFormat:@"Starting %@...", self.streamConfig.appName]];
    [_stageLabel sizeToFit];
    _stageLabel.textAlignment = NSTextAlignmentCenter;
    _stageLabel.textColor = [UIColor whiteColor];
    _stageLabel.center = CGPointMake(self.view.frame.size.width / 2, self.view.frame.size.height / 2);
    
    _spinner = [[UIActivityIndicatorView alloc] init];
    [_spinner setUserInteractionEnabled:NO];
    [_spinner setActivityIndicatorViewStyle:UIActivityIndicatorViewStyleWhiteLarge];
    [_spinner sizeToFit];
    [_spinner startAnimating];
    _spinner.center = CGPointMake(self.view.frame.size.width / 2, self.view.frame.size.height / 2 - _stageLabel.frame.size.height - _spinner.frame.size.height);
#endif
    
    _controllerSupport = [[ControllerSupport alloc] initWithConfig:self.streamConfig delegate:self];
    _inactivityTimer = nil;
    
    _streamView = [[StreamView alloc] initWithFrame:self.view.frame];
    [_streamView setupStreamView:_controllerSupport interactionDelegate:self config:self.streamConfig];
    
#if TARGET_OS_TV
    if (!_menuTapGestureRecognizer || !_menuDoubleTapGestureRecognizer || !_playPauseTapGestureRecognizer) {
        _menuTapGestureRecognizer = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(controllerPauseButtonPressed:)];
        _menuTapGestureRecognizer.allowedPressTypes = @[@(UIPressTypeMenu)];

        _playPauseTapGestureRecognizer = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(controllerPlayPauseButtonPressed:)];
        _playPauseTapGestureRecognizer.allowedPressTypes = @[@(UIPressTypePlayPause)];
        
        _menuDoubleTapGestureRecognizer = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(controllerPauseButtonDoublePressed:)];
        _menuDoubleTapGestureRecognizer.numberOfTapsRequired = 2;
        [_menuTapGestureRecognizer requireGestureRecognizerToFail:_menuDoubleTapGestureRecognizer];
        _menuDoubleTapGestureRecognizer.allowedPressTypes = @[@(UIPressTypeMenu)];
    }
    
    [self.view addGestureRecognizer:_menuTapGestureRecognizer];
    [self.view addGestureRecognizer:_menuDoubleTapGestureRecognizer];
    [self.view addGestureRecognizer:_playPauseTapGestureRecognizer];

#else
    _exitSwipeRecognizer = [[UIScreenEdgePanGestureRecognizer alloc] initWithTarget:self action:@selector(edgeSwiped:)];
    _exitSwipeRecognizer.edges = UIRectEdgeLeft;
    _exitSwipeRecognizer.delaysTouchesBegan = NO;
    _exitSwipeRecognizer.delaysTouchesEnded = NO;
    
    [self.view addGestureRecognizer:_exitSwipeRecognizer];
#endif
    
#if TARGET_OS_TV
    _tipLabel = [[UILabel alloc] init];
    [_tipLabel setUserInteractionEnabled:NO];
    
    [_tipLabel setText:@"Tip: Tap the Play/Pause button on the Apple TV Remote to disconnect from your PC"];
    
    [_tipLabel sizeToFit];
    _tipLabel.textColor = [UIColor whiteColor];
    _tipLabel.textAlignment = NSTextAlignmentCenter;
    _tipLabel.center = CGPointMake(self.view.frame.size.width / 2, self.view.frame.size.height * 0.9);
#endif
    
    _streamMan = [[StreamManager alloc] initWithConfig:self.streamConfig
                                            renderView:_streamView
                                   connectionCallbacks:self];
    NSOperationQueue* opQueue = [[NSOperationQueue alloc] init];
    [opQueue addOperation:_streamMan];
    
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(applicationWillResignActive:)
                                                 name:UIApplicationWillResignActiveNotification
                                               object:nil];
    
    [[NSNotificationCenter defaultCenter] addObserver: self
                                             selector: @selector(applicationDidBecomeActive:)
                                                 name: UIApplicationDidBecomeActiveNotification
                                               object: nil];
    
    [[NSNotificationCenter defaultCenter] addObserver: self
                                             selector: @selector(applicationDidEnterBackground:)
                                                 name: UIApplicationDidEnterBackgroundNotification
                                               object: nil];

#if 0
    // FIXME: This doesn't work reliably on iPad for some reason. Showing and hiding the keyboard
    // several times in a row will not correctly restore the state of the UIScrollView.
    [[NSNotificationCenter defaultCenter] addObserver: self
                                             selector: @selector(keyboardWillShow:)
                                                 name: UIKeyboardWillShowNotification
                                               object: nil];
    
    [[NSNotificationCenter defaultCenter] addObserver: self
                                             selector: @selector(keyboardWillHide:)
                                                 name: UIKeyboardWillHideNotification
                                               object: nil];
#endif
    
    // Only enable scroll and zoom in absolute touch mode
    if (_settings.absoluteTouchMode) {
        _scrollView = [[UIScrollView alloc] initWithFrame:self.view.frame];
#if !TARGET_OS_TV
        [_scrollView.panGestureRecognizer setMinimumNumberOfTouches:2];
#endif
        [_scrollView setShowsHorizontalScrollIndicator:NO];
        [_scrollView setShowsVerticalScrollIndicator:NO];
        [_scrollView setDelegate:self];
        [_scrollView setMaximumZoomScale:10.0f];
        
        // Add StreamView inside a UIScrollView for absolute mode
        [_scrollView addSubview:_streamView];
        [self.view addSubview:_scrollView];
    }
    else {
        // Add StreamView directly in relative mode
        [self.view addSubview:_streamView];
    }
    
#if TARGET_OS_TV
    [self.view addSubview:_stageLabel];
    [self.view addSubview:_spinner];
    [self.view addSubview:_tipLabel];
#else
    [self showConnectingScreen];
#endif
}

#if !TARGET_OS_TV
// The connecting screen lists five steps. The connection reports its progress
// through StreamManager (launchStarting:) and the moonlight-common-c stage
// callbacks (stageStarting:), which map onto the steps like this:
//
//  1. Contacting / Found <host>: StreamManager's serverinfo request and the
//     pairing check, from viewDidLoad until launchStarting:.
//  2. Starting / Started <app> (Resuming / Resumed when the host already runs
//     it): the launch or resume request, from launchStarting: until the first
//     stage starts.
//  3. Setting up video: STAGE_PLATFORM_INIT through STAGE_VIDEO_STREAM_START.
//     The time goes into the RTSP handshake, which negotiates the video
//     format, and into starting the video stream. The other stages in between
//     (name resolution and the audio, control and input initialisation) are
//     local and take milliseconds, so they get no step of their own.
//  4. Starting audio and input: STAGE_AUDIO_STREAM_START and
//     STAGE_INPUT_STREAM_START, until connectionStarted.
//  5. Waiting for video from <host>: from connectionStarted until the first
//     frame (videoContentShown), which removes the screen. A frame can also
//     arrive before connectionStarted; then this step never shows.
static ConnectingStep connectingStepForStage(const char* stageName) {
    // The callbacks pass LiGetStageName()'s string; look its number up through
    // the same function rather than restating the names here
    for (int stage = STAGE_PLATFORM_INIT; stage < STAGE_MAX; stage++) {
        if (strcmp(stageName, LiGetStageName(stage)) == 0) {
            return stage >= STAGE_AUDIO_STREAM_START ? ConnectingStepStartingAudioAndInput : ConnectingStepSettingUpVideo;
        }
    }
    
    // Any stage at all means the app was launched
    return ConnectingStepSettingUpVideo;
}

- (void)showConnectingScreen {
    _connectingState = [[ConnectingState alloc] initWithAppName:self.streamConfig.appName
                                                       hostName:self.hostName ?: self.streamConfig.host
                                                         boxArt:self.boxArt
                                                          width:self.streamConfig.width
                                                         height:self.streamConfig.height
                                                      frameRate:self.streamConfig.frameRate
                                                       resuming:self.resumingApp];
    
    __weak StreamFrameViewController* weakSelf = self;
    _connectingController = [MoonlightUI connectingViewControllerWithState:_connectingState onCancel:^{
        // Leave the same way as the left-edge swipe does
        [weakSelf returnToMainFrame];
    }];
    
    // Embedded rather than presented, so the left-edge swipe keeps working
    // while it is shown. It is on top of the stream view, so it gets the
    // touches until the stream starts.
    [self addChildViewController:_connectingController];
    _connectingController.view.frame = self.view.bounds;
    _connectingController.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_connectingController.view];
    [_connectingController didMoveToParentViewController:self];
}

- (void)removeConnectingScreen {
    [_connectingController willMoveToParentViewController:nil];
    [_connectingController.view removeFromSuperview];
    [_connectingController removeFromParentViewController];
    _connectingController = nil;
    _connectingState = nil;
}

// Swaps the connecting screen for the stream once it is both connected and
// showing video
- (void)revealStreamIfReady {
    if (!_connectionStarted || !_videoShown || _connectingController == nil) {
        return;
    }
    
    // Take the connecting screen away, so it stops taking touches meant for
    // the stream
    [self removeConnectingScreen];
    
    __weak StreamFrameViewController* weakSelf = self;
    _menuHandle = [[StreamMenuHandle alloc] initWithOnTap:^{
        [weakSelf openStreamMenuIfClosed];
    }];
    [self.view addSubview:_menuHandle];
    [self keepStreamChromeOnTop];
    [_menuHandle updatePosition];
}

// The statistics overlay goes under the views that cover the stream or float
// over it; this restores that order after a view is added
- (void)keepStreamChromeOnTop {
    if (_menuHandle != nil) {
        [self.view bringSubviewToFront:_menuHandle];
    }
    if (_connectingController != nil) {
        [self.view bringSubviewToFront:_connectingController.view];
    }
    if (_streamMenuController != nil) {
        [self.view bringSubviewToFront:_streamMenuController.view];
    }
}

- (void)advanceConnectingScreenToStep:(ConnectingStep)step {
    // Progress only moves forward, whatever order callbacks arrive in
    if (step > _connectingState.step) {
        _connectingState.step = step;
    }
}
#endif

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];

    // Our view can change size mid-stream (rotation, iPad multitasking, or
    // folding and unfolding a foldable like iPhone Duo), so keep the stream
    // filling it. The StreamView will adapt the video and on-screen controls.
    CGRect bounds = self.view.bounds;
    if (_scrollView != nil) {
        if (!CGRectEqualToRect(_scrollView.frame, bounds)) {
            [_scrollView setZoomScale:1.0f animated:NO];
            _scrollView.frame = bounds;
            _streamView.frame = bounds;
            _scrollView.contentSize = bounds.size;
        }
    }
    else if (!CGRectEqualToRect(_streamView.frame, bounds)) {
        _streamView.frame = bounds;
    }

#if TARGET_OS_TV
    _stageLabel.center = CGPointMake(bounds.size.width / 2, bounds.size.height / 2);
    _spinner.center = CGPointMake(bounds.size.width / 2, bounds.size.height / 2 - _stageLabel.frame.size.height - _spinner.frame.size.height);
    _tipLabel.center = CGPointMake(bounds.size.width / 2, bounds.size.height * 0.9);
#endif
    if (_overlayView != nil) {
        _overlayView.center = CGPointMake(bounds.size.width / 2, _overlayView.frame.size.height / 2);
    }
#if !TARGET_OS_TV
    [_menuHandle updatePosition];
#endif
}

- (UIView *)viewForZoomingInScrollView:(UIScrollView *)scrollView {
    return _streamView;
}

- (void)willMoveToParentViewController:(UIViewController *)parent {
    // Only cleanup when we're being destroyed
    if (parent == nil) {
        [_controllerSupport cleanup];
        [UIApplication sharedApplication].idleTimerDisabled = NO;
        [_streamMan stopStream];
        if (_inactivityTimer != nil) {
            [_inactivityTimer invalidate];
            _inactivityTimer = nil;
        }
        [[NSNotificationCenter defaultCenter] removeObserver:self];
    }
}

#if 0
- (void)keyboardWillShow:(NSNotification *)notification {
    _keyboardSize = [[[notification userInfo] objectForKey:UIKeyboardFrameBeginUserInfoKey] CGRectValue].size;

    [UIView animateWithDuration:0.3 animations:^{
        CGRect frame = self->_scrollView.frame;
        frame.size.height -= self->_keyboardSize.height;
        self->_scrollView.frame = frame;
    }];
}

-(void)keyboardWillHide:(NSNotification *)notification {
    // NOTE: UIKeyboardFrameEndUserInfoKey returns a different keyboard size
    // than UIKeyboardFrameBeginUserInfoKey, so it's unsuitable for use here
    // to undo the changes made by keyboardWillShow.
    
    [UIView animateWithDuration:0.3 animations:^{
        CGRect frame = self->_scrollView.frame;
        frame.size.height += self->_keyboardSize.height;
        self->_scrollView.frame = frame;
    }];
}
#endif

- (void)updateStatsOverlay {
    NSString* overlayText = [self->_streamMan getStatsOverlayText];
    
    dispatch_async(dispatch_get_main_queue(), ^{
        // The overlay may have been turned off since the timer fired
        if (self->_statsUpdateTimer != nil) {
            [self updateOverlayText:overlayText];
        }
    });
}

- (void)updateOverlayText:(NSString*)text {
    if (_overlayView == nil) {
        _overlayView = [[UITextView alloc] init];
#if !TARGET_OS_TV
        [_overlayView setEditable:NO];
#endif
        [_overlayView setUserInteractionEnabled:NO];
        [_overlayView setSelectable:NO];
        [_overlayView setScrollEnabled:NO];
        
        // HACK: If not using stats overlay, center the text
        if (_statsUpdateTimer == nil) {
            [_overlayView setTextAlignment:NSTextAlignmentCenter];
        }
        
        [_overlayView setTextColor:[UIColor lightGrayColor]];
        [_overlayView setBackgroundColor:[UIColor blackColor]];
#if TARGET_OS_TV
        [_overlayView setFont:[UIFont systemFontOfSize:24]];
#else
        [_overlayView setFont:[UIFont systemFontOfSize:12]];
#endif
        [_overlayView setAlpha:0.5];
        [self.view addSubview:_overlayView];
#if !TARGET_OS_TV
        // Under the stream menu, the connecting screen and the menu button
        [self keepStreamChromeOnTop];
#endif
    }
    
    if (text != nil) {
        // We set our bounds to the maximum width in order to work around a bug where
        // sizeToFit interacts badly with the UITextView's line breaks, causing the
        // width to get smaller and smaller each time as more line breaks are inserted.
        [_overlayView setBounds:CGRectMake(self.view.frame.origin.x,
                                           _overlayView.frame.origin.y,
                                           self.view.frame.size.width,
                                           _overlayView.frame.size.height)];
        [_overlayView setText:text];
        [_overlayView sizeToFit];
        [_overlayView setCenter:CGPointMake(self.view.frame.size.width / 2, _overlayView.frame.size.height / 2)];
        [_overlayView setHidden:NO];
    }
    else {
        [_overlayView setHidden:YES];
    }
}

- (void) returnToMainFrame {
    // Reset display mode back to default
    [self updatePreferredDisplayMode:NO];
    
    [_statsUpdateTimer invalidate];
    _statsUpdateTimer = nil;
    
    [self.navigationController popToRootViewControllerAnimated:YES];
}

// This will fire if the user opens control center or gets a low battery message
- (void)applicationWillResignActive:(NSNotification *)notification {
    if (_inactivityTimer != nil) {
        [_inactivityTimer invalidate];
    }
    
#if !TARGET_OS_TV
    // Terminate the stream if the app is inactive for 60 seconds
    Log(LOG_I, @"Starting inactivity termination timer");
    _inactivityTimer = [NSTimer scheduledTimerWithTimeInterval:60
                                                      target:self
                                                    selector:@selector(inactiveTimerExpired:)
                                                    userInfo:nil
                                                     repeats:NO];
#endif
}

- (void)inactiveTimerExpired:(NSTimer*)timer {
    Log(LOG_I, @"Terminating stream after inactivity");

    [self returnToMainFrame];
    
    _inactivityTimer = nil;
}

- (void)applicationDidBecomeActive:(NSNotification *)notification {
    // Stop the background timer, since we're foregrounded again
    if (_inactivityTimer != nil) {
        Log(LOG_I, @"Stopping inactivity timer after becoming active again");
        [_inactivityTimer invalidate];
        _inactivityTimer = nil;
    }
}

// This fires when the home button is pressed
- (void)applicationDidEnterBackground:(UIApplication *)application {
    Log(LOG_I, @"Terminating stream immediately for backgrounding");

    if (_inactivityTimer != nil) {
        [_inactivityTimer invalidate];
        _inactivityTimer = nil;
    }
    
    [self returnToMainFrame];
}

#if !TARGET_OS_TV
- (void)edgeSwiped:(UIScreenEdgePanGestureRecognizer*)recognizer {
    // Act once per swipe, as soon as it is recognised
    if (recognizer.state != UIGestureRecognizerStateBegan) {
        return;
    }
    
    if (_connectingController != nil) {
        // Until the stream runs, the swipe cancels, like the connecting
        // screen's Cancel button
        Log(LOG_I, @"User swiped to end stream");
        [self returnToMainFrame];
    }
    else {
        [self openStreamMenuIfClosed];
    }
}

- (void)openStreamMenuIfClosed {
    if (_streamMenuController == nil) {
        [self showStreamMenu];
    }
}

#pragma mark - Stream menu

- (void)showStreamMenu {
    Log(LOG_I, @"Opening the stream menu");
    
    _streamMenuState = [[StreamMenuState alloc] initWithAppName:self.streamConfig.appName
                                                       hostName:self.hostName ?: self.streamConfig.host
                                      onScreenControlsAvailable:!_settings.absoluteTouchMode];
    _streamMenuState.connectionPoor = _connectionStatus == CONN_STATUS_POOR;
    _streamMenuState.onScreenControlsLevel = _onScreenControlsLevel;
    _streamMenuState.statisticsEnabled = _statsUpdateTimer != nil;
    _streamMenuController = [MoonlightUI streamMenuViewControllerWithState:_streamMenuState delegate:self];
    
    // A child covering the stream, like the connecting screen, so no touch
    // reaches the stream while the menu is open
    [self addChildViewController:_streamMenuController];
    _streamMenuController.view.frame = self.view.bounds;
    _streamMenuController.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _streamMenuController.view.alpha = 0;
    [self.view addSubview:_streamMenuController.view];
    [_streamMenuController didMoveToParentViewController:self];
    
    UIViewController* menu = _streamMenuController;
    [UIView animateWithDuration:0.2 animations:^{
        menu.view.alpha = 1;
    }];
    
    // The menu covers the stream for touches; hardware input is held back
    // too, and a locked mouse pointer is freed so it can use the menu
    [self updateStreamMenuInput];
}

- (void)streamMenuClose {
    UIViewController* menu = _streamMenuController;
    if (menu == nil) {
        return;
    }
    
    Log(LOG_I, @"Closing the stream menu");
    _streamMenuController = nil;
    _streamMenuState = nil;
    [self updateStreamMenuInput];
    
    [menu willMoveToParentViewController:nil];
    // Stop taking touches at once, so the stream gets them during the fade
    menu.view.userInteractionEnabled = NO;
    [UIView animateWithDuration:0.2 animations:^{
        menu.view.alpha = 0;
    } completion:^(BOOL finished) {
        [menu.view removeFromSuperview];
        [menu removeFromParentViewController];
    }];
}

// Suspends the stream's input and unlocks the pointer while the menu is open
- (void)updateStreamMenuInput {
    _streamView.inputSuspended = _streamMenuController != nil;
    if (@available(iOS 14.0, *)) {
        [self setNeedsUpdateOfPrefersPointerLocked];
    }
}

- (void)streamMenuDisconnect {
    Log(LOG_I, @"User disconnected from the stream menu");
    
    [self returnToMainFrame];
}

- (void)streamMenuQuitApp {
    Log(LOG_I, @"User quit %@ from the stream menu", self.streamConfig.appName);
    
    void (^quitApp)(void) = self.quitApp;
    UINavigationController* navigationController = self.navigationController;
    [self returnToMainFrame];
    if (quitApp == nil) {
        return;
    }
    
    // The quit shows the main frame's loading frame and any error, so it waits
    // until the main frame is back on screen
    id<UIViewControllerTransitionCoordinator> coordinator = navigationController.transitionCoordinator;
    if (coordinator != nil) {
        [coordinator animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
            dispatch_async(dispatch_get_main_queue(), quitApp);
        }];
    }
    else {
        quitApp();
    }
}

- (void)streamMenuShowKeyboard {
    [self streamMenuClose];
    [_streamView showKeyboard];
}

- (void)streamMenuSetOnScreenControlsLevel:(NSInteger)level {
    Log(LOG_I, @"On-screen controls set to %d from the stream menu", (int)level);
    
    _onScreenControlsLevel = (OnScreenControlsLevel)level;
    [_streamView setOnScreenControlsLevel:_onScreenControlsLevel];
    _streamMenuState.onScreenControlsLevel = level;
    
    // The home indicator hides only while the controls are off
    [self setNeedsUpdateOfHomeIndicatorAutoHidden];
}

- (void)streamMenuSetStatisticsEnabled:(BOOL)enabled {
    Log(LOG_I, @"Statistics %@ from the stream menu", enabled ? @"on" : @"off");
    
    [self setStatsOverlayEnabled:enabled];
    _streamMenuState.statisticsEnabled = enabled;
}

- (void)streamMenuSendKeyCombination:(NSArray<NSNumber*>*)keyCodes {
    [KeyboardSupport sendKeyCombination:keyCodes];
}
#endif

// Starts or stops the statistics overlay, which updates once a second. While
// it is on, it takes the overlay's place from connection warnings.
- (void)setStatsOverlayEnabled:(BOOL)enabled {
    [_statsUpdateTimer invalidate];
    _statsUpdateTimer = nil;
    
    if (enabled) {
        _statsUpdateTimer = [NSTimer scheduledTimerWithTimeInterval:1.0f
                                                             target:self
                                                           selector:@selector(updateStatsOverlay)
                                                           userInfo:nil
                                                            repeats:YES];
        // An overlay created for a connection warning is centred; statistics
        // keep the alignment they get when they are on from the start
        [_overlayView setTextAlignment:NSTextAlignmentNatural];
    }
    else {
        [_overlayView setTextAlignment:NSTextAlignmentCenter];
        // Back to the connection warning, if there is one
        [self showConnectionStatus:_connectionStatus];
    }
}

- (void) connectionStarted {
    Log(LOG_I, @"Connection started");
    dispatch_async(dispatch_get_main_queue(), ^{
#if TARGET_OS_TV
        // Leave the spinner spinning until it's obscured by
        // the first frame of video.
        self->_stageLabel.hidden = YES;
        self->_tipLabel.hidden = YES;
#else
        // The connecting screen stays until video arrives too
        self->_connectionStarted = YES;
        [self advanceConnectingScreenToStep:ConnectingStepWaitingForVideo];
        [self revealStreamIfReady];
#endif
        
        [self->_streamView showOnScreenControls];
        
        [self->_controllerSupport connectionEstablished];
        
        if (self->_settings.statsOverlay) {
            [self setStatsOverlayEnabled:YES];
        }
    });
}

- (void)connectionTerminated:(int)errorCode {
    Log(LOG_I, @"Connection terminated: %d", errorCode);
    
    unsigned int portFlags = LiGetPortFlagsFromTerminationErrorCode(errorCode);
    unsigned int portTestResults = LiTestClientConnectivity(CONN_TEST_SERVER, 443, portFlags);
    
    dispatch_async(dispatch_get_main_queue(), ^{
        // Allow the display to go to sleep now
        [UIApplication sharedApplication].idleTimerDisabled = NO;
        
        NSString* title;
        NSString* message;
        
        if (portTestResults != ML_TEST_RESULT_INCONCLUSIVE && portTestResults != 0) {
            title = @"Connection Error";
            message = @"Your device's network connection is blocking Moonlight. Streaming may not work while connected to this network.";
        }
        else {
            switch (errorCode) {
                case ML_ERROR_GRACEFUL_TERMINATION:
                    [self returnToMainFrame];
                    return;
                    
                case ML_ERROR_NO_VIDEO_TRAFFIC:
                    title = @"Connection Error";
                    message = @"No video received from host.";
                    if (portFlags != 0) {
                        char failingPorts[256];
                        LiStringifyPortFlags(portFlags, "\n", failingPorts, sizeof(failingPorts));
                        message = [message stringByAppendingString:[NSString stringWithFormat:@"\n\nCheck your firewall and port forwarding rules for port(s):\n%s", failingPorts]];
                    }
                    break;
                    
                case ML_ERROR_NO_VIDEO_FRAME:
                    title = @"Connection Error";
                    message = @"Your network connection isn't performing well. Reduce your video bitrate setting or try a faster connection.";
                    break;
                    
                case ML_ERROR_UNEXPECTED_EARLY_TERMINATION:
                case ML_ERROR_PROTECTED_CONTENT:
                    title = @"Connection Error";
                    message = @"Something went wrong on your host PC when starting the stream.\n\nMake sure you don't have any DRM-protected content open on your host PC. You can also try restarting your host PC.\n\nIf the issue persists, try reinstalling your GPU drivers and GeForce Experience.";
                    break;
                    
                case ML_ERROR_FRAME_CONVERSION:
                    title = @"Connection Error";
                    message = @"The host PC reported a fatal video encoding error.\n\nTry disabling HDR mode, changing the streaming resolution, or changing your host PC's display resolution.";
                    break;
                    
                default:
                {
                    NSString* errorString;
                    if (abs(errorCode) > 1000) {
                        // We'll assume large errors are hex values
                        errorString = [NSString stringWithFormat:@"%08X", (uint32_t)errorCode];
                    }
                    else {
                        // Smaller values will just be printed as decimal (probably errno.h values)
                        errorString = [NSString stringWithFormat:@"%d", errorCode];
                    }
                    
                    title = @"Connection Terminated";
                    message = [NSString stringWithFormat: @"The connection was terminated\n\nError code: %@", errorString];
                    break;
                }
            }
        }
        
        UIAlertController* conTermAlert = [UIAlertController alertControllerWithTitle:title
                                                                              message:message
                                                                       preferredStyle:UIAlertControllerStyleAlert];
        [Utils addHelpOptionToDialog:conTermAlert];
        [conTermAlert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:^(UIAlertAction* action){
            [self returnToMainFrame];
        }]];
        [self presentViewController:conTermAlert animated:YES completion:nil];
    });

    [_streamMan stopStream];
}

- (void) stageStarting:(const char*)stageName {
    Log(LOG_I, @"Starting %s", stageName);
#if TARGET_OS_TV
    dispatch_async(dispatch_get_main_queue(), ^{
        NSString* lowerCase = [NSString stringWithFormat:@"%s in progress...", stageName];
        NSString* titleCase = [[[lowerCase substringToIndex:1] uppercaseString] stringByAppendingString:[lowerCase substringFromIndex:1]];
        [self->_stageLabel setText:titleCase];
        [self->_stageLabel sizeToFit];
        self->_stageLabel.center = CGPointMake(self.view.frame.size.width / 2, self->_stageLabel.center.y);
    });
#else
    ConnectingStep step = connectingStepForStage(stageName);
    dispatch_async(dispatch_get_main_queue(), ^{
        [self advanceConnectingScreenToStep:step];
    });
#endif
}

- (void) stageComplete:(const char*)stageName {
#if !TARGET_OS_TV
    // The decoder is set up with the negotiated format as the video stream
    // starts, so this is the first point where the codec is known
    if (strcmp(stageName, LiGetStageName(STAGE_VIDEO_STREAM_START)) == 0) {
        NSString* codec = [_streamMan getActiveCodecName];
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_connectingState.codec = codec;
        });
    }
#endif
}

- (void) launchStarting:(BOOL)resuming {
    Log(LOG_I, @"%@ %@", resuming ? @"Resuming" : @"Launching", self.streamConfig.appName);
#if !TARGET_OS_TV
    dispatch_async(dispatch_get_main_queue(), ^{
        // The host's own state decides between launch and resume, so it wins
        // over what the app list showed
        self->_connectingState.resuming = resuming;
        [self advanceConnectingScreenToStep:ConnectingStepStartingApp];
    });
#endif
}

- (void) stageFailed:(const char*)stageName withError:(int)errorCode portTestFlags:(int)portTestFlags {
    Log(LOG_I, @"Stage %s failed: %d", stageName, errorCode);
    
    unsigned int portTestResults = LiTestClientConnectivity(CONN_TEST_SERVER, 443, portTestFlags);

    dispatch_async(dispatch_get_main_queue(), ^{
        // Allow the display to go to sleep now
        [UIApplication sharedApplication].idleTimerDisabled = NO;
        
        NSString* message = [NSString stringWithFormat:@"%s failed with error %d", stageName, errorCode];
        if (portTestFlags != 0) {
            char failingPorts[256];
            LiStringifyPortFlags(portTestFlags, "\n", failingPorts, sizeof(failingPorts));
            message = [message stringByAppendingString:[NSString stringWithFormat:@"\n\nCheck your firewall and port forwarding rules for port(s):\n%s", failingPorts]];
        }
        if (portTestResults != ML_TEST_RESULT_INCONCLUSIVE && portTestResults != 0) {
            message = [message stringByAppendingString:@"\n\nYour device's network connection is blocking Moonlight. Streaming may not work while connected to this network."];
        }
        
        UIAlertController* alert = [UIAlertController alertControllerWithTitle:@"Connection Failed"
                                                                       message:message
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [Utils addHelpOptionToDialog:alert];
        [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:^(UIAlertAction* action){
            [self returnToMainFrame];
        }]];
        [self presentViewController:alert animated:YES completion:nil];
    });
    
    [_streamMan stopStream];
}

- (void) launchFailed:(NSString*)message {
    Log(LOG_I, @"Launch failed: %@", message);
    
    dispatch_async(dispatch_get_main_queue(), ^{
        // Allow the display to go to sleep now
        [UIApplication sharedApplication].idleTimerDisabled = NO;
        
        UIAlertController* alert = [UIAlertController alertControllerWithTitle:@"Connection Error"
                                                                       message:message
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [Utils addHelpOptionToDialog:alert];
        [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:^(UIAlertAction* action){
            [self returnToMainFrame];
        }]];
        [self presentViewController:alert animated:YES completion:nil];
    });
}

- (void)rumble:(unsigned short)controllerNumber lowFreqMotor:(unsigned short)lowFreqMotor highFreqMotor:(unsigned short)highFreqMotor {
    Log(LOG_I, @"Rumble on gamepad %d: %04x %04x", controllerNumber, lowFreqMotor, highFreqMotor);
    
    [_controllerSupport rumble:controllerNumber lowFreqMotor:lowFreqMotor highFreqMotor:highFreqMotor];
}

- (void) rumbleTriggers:(uint16_t)controllerNumber leftTrigger:(uint16_t)leftTrigger rightTrigger:(uint16_t)rightTrigger {
    Log(LOG_I, @"Trigger rumble on gamepad %d: %04x %04x", controllerNumber, leftTrigger, rightTrigger);
    
    [_controllerSupport rumbleTriggers:controllerNumber leftTrigger:leftTrigger rightTrigger:rightTrigger];
}

- (void) setMotionEventState:(uint16_t)controllerNumber motionType:(uint8_t)motionType reportRateHz:(uint16_t)reportRateHz {
    Log(LOG_I, @"Set motion state on gamepad %d: %02x %u Hz", controllerNumber, motionType, reportRateHz);
    
    [_controllerSupport setMotionEventState:controllerNumber motionType:motionType reportRateHz:reportRateHz];
}

- (void) setControllerLed:(uint16_t)controllerNumber r:(uint8_t)r g:(uint8_t)g b:(uint8_t)b {
    Log(LOG_I, @"Set controller LED on gamepad %d: l%02x%02x%02x", controllerNumber, r, g, b);
    
    [_controllerSupport setControllerLed:controllerNumber r:r g:g b:b];
}

- (void)connectionStatusUpdate:(int)status {
    Log(LOG_W, @"Connection status update: %d", status);
    
    dispatch_async(dispatch_get_main_queue(), ^{
        self->_connectionStatus = status;
#if !TARGET_OS_TV
        self->_streamMenuState.connectionPoor = status == CONN_STATUS_POOR;
#endif
        
        // The stats overlay takes precedence over these warnings
        if (self->_statsUpdateTimer == nil) {
            [self showConnectionStatus:status];
        }
    });
}

// Shows a warning in the overlay for a poor connection, and hides it otherwise
- (void)showConnectionStatus:(int)status {
    switch (status) {
        case CONN_STATUS_OKAY:
            [self updateOverlayText:nil];
            break;
            
        case CONN_STATUS_POOR:
            if (_streamConfig.bitRate > 5000) {
                [self updateOverlayText:@"Slow connection to PC\nReduce your bitrate"];
            }
            else {
                [self updateOverlayText:@"Poor connection to PC"];
            }
            break;
    }
}

- (void) updatePreferredDisplayMode:(BOOL)streamActive {
#if TARGET_OS_TV
    if (@available(tvOS 11.2, *)) {
        UIWindow* window = [[[UIApplication sharedApplication] delegate] window];
        AVDisplayManager* displayManager = [window avDisplayManager];
        
        // This logic comes from Kodi and MrMC
        if (streamActive) {
            int dynamicRange;
            
            if (LiGetCurrentHostDisplayHdrMode()) {
                dynamicRange = 2; // HDR10
            }
            else {
                dynamicRange = 0; // SDR
            }
            
            AVDisplayCriteria* displayCriteria = [[AVDisplayCriteria alloc] initWithRefreshRate:[_settings.framerate floatValue]
                                                                              videoDynamicRange:dynamicRange];
            displayManager.preferredDisplayCriteria = displayCriteria;
        }
        else {
            // Switch back to the default display mode
            displayManager.preferredDisplayCriteria = nil;
        }
    }
#endif
}

- (void) setHdrMode:(bool)enabled {
    Log(LOG_I, @"HDR is now: %s", enabled ? "active" : "inactive");
    dispatch_async(dispatch_get_main_queue(), ^{
        [self updatePreferredDisplayMode:YES];
    });
}

- (void) videoContentShown {
#if TARGET_OS_TV
    [_spinner stopAnimating];
#else
    // Called from the decoder on every IDR frame
    dispatch_async(dispatch_get_main_queue(), ^{
        self->_videoShown = YES;
        [self revealStreamIfReady];
    });
#endif
    [self.view setBackgroundColor:[UIColor blackColor]];
}

- (void)didReceiveMemoryWarning
{
    [super didReceiveMemoryWarning];
    // Dispose of any resources that can be recreated.
}

- (void)gamepadPresenceChanged {
#if !TARGET_OS_TV
    if (@available(iOS 11.0, *)) {
        [self setNeedsUpdateOfHomeIndicatorAutoHidden];
    }
#endif
}

- (void)mousePresenceChanged {
#if !TARGET_OS_TV
    if (@available(iOS 14.0, *)) {
        [self setNeedsUpdateOfPrefersPointerLocked];
    }
#endif
}

- (void) streamExitRequested {
    Log(LOG_I, @"Gamepad combo requested stream exit");
    
    [self returnToMainFrame];
}

- (void)userInteractionBegan {
    // Disable hiding home bar when user is interacting.
    // iOS will force it to be shown anyway, but it will
    // also discard our edges deferring system gestures unless
    // we willingly give up home bar hiding preference.
    _userIsInteracting = YES;
#if !TARGET_OS_TV
    if (@available(iOS 11.0, *)) {
        [self setNeedsUpdateOfHomeIndicatorAutoHidden];
    }
#endif
}

- (void)userInteractionEnded {
    // Enable home bar hiding again if conditions allow
    _userIsInteracting = NO;
#if !TARGET_OS_TV
    if (@available(iOS 11.0, *)) {
        [self setNeedsUpdateOfHomeIndicatorAutoHidden];
    }
#endif
}

#if !TARGET_OS_TV
// Require a confirmation when streaming to activate a system gesture
- (UIRectEdge)preferredScreenEdgesDeferringSystemGestures {
    return UIRectEdgeAll;
}

- (BOOL)prefersHomeIndicatorAutoHidden {
    if ([_controllerSupport getConnectedGamepadCount] > 0 &&
        [_streamView getCurrentOscState] == OnScreenControlsLevelOff &&
        _userIsInteracting == NO) {
        // Autohide the home bar when a gamepad is connected
        // and the on-screen controls are disabled. We can't
        // do this all the time because any touch on the display
        // will cause the home indicator to reappear, and our
        // preferredScreenEdgesDeferringSystemGestures will also
        // be suppressed (leading to possible errant exits of the
        // stream).
        return YES;
    }
    
    return NO;
}

- (BOOL)shouldAutorotate {
    return YES;
}

#if defined(__IPHONE_27_1) && !TARGET_OS_TV
- (UIVerticalBarBehavior)preferredVerticalBarBehavior API_AVAILABLE(ios(27.1)) {
    // The stream is fullscreen video, so keep the vertical bar on
    // displays like the inner display of iPhone Duo out of the way
    return UIVerticalBarBehaviorDisabled;
}
#endif

- (BOOL)prefersPointerLocked {
    // Pointer lock breaks the UIKit mouse APIs, which is a problem because
    // GCMouse is horribly broken on iOS 14.0 for certain mice. Only lock
    // the cursor if there is a GCMouse present. The stream menu needs the
    // pointer, so it is free while the menu is open.
    return _streamMenuController == nil && [GCMouse mice].count > 0;
}
#endif

@end
