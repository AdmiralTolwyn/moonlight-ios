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
#import "TemporaryHost.h"
#import "TemporaryApp.h"
#import "SettingsController.h"
#import "Moonlight-Swift.h"

// Launch arguments of the form "-Key Value" land in NSUserDefaults' argument
// domain, which is never written to disk.
static NSString* const kScreenPreviewArgument = @"MoonlightUIPreview";

// The real-screen hook's screens, which MainFrameViewController shows itself
static NSString* const kRealHostsScreen = @"RealHosts";
static NSString* const kRealAppsScreen = @"RealApps";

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

// Lays the menu button out the way StreamFrameViewController does
@interface StreamMenuHandlePreviewController : UIViewController
@end

// Stands in for MainFrameViewController behind the app library preview: the
// switch changes the sample, the app actions are logged.
@interface AppLibraryPreviewDelegate : NSObject <AppLibraryDelegate>
@property (nonatomic) AppLibraryState* state;
// Every sample app, hidden or not, in grid order
@property (nonatomic) NSArray<AppLibraryTile*>* allTiles;
- (void)showTiles;
@end

// The library holds its delegate weakly
static AppLibraryPreviewDelegate* appLibraryPreviewDelegate;

// Stands in for MainFrameViewController behind the Computers preview: the
// actions are logged.
@interface ComputersPreviewDelegate : NSObject <ComputersDelegate>
@end

// The list holds its delegate weakly
static ComputersPreviewDelegate* computersPreviewDelegate;

// Settings hold their controller weakly
static SettingsController* settingsPreviewController;

@implementation ScreenPreview

+ (void)presentIfRequestedInScene:(UIWindowScene*)scene {
    static BOOL presented = NO;
    NSString* screen = [[NSUserDefaults standardUserDefaults] stringForKey:kScreenPreviewArgument];
    if (presented || screen == nil || scene == nil ||
        [screen isEqualToString:kRealHostsScreen] || [screen isEqualToString:kRealAppsScreen]) {
        return;
    }
    presented = YES;
    
    UIViewController* preview = [self viewControllerForScreen:screen scene:scene];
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

// One case per SwiftUI screen, each with sample data. scene is the app's,
// which the preview window will join.
+ (UIViewController*)viewControllerForScreen:(NSString*)screen scene:(UIWindowScene*)scene {
    if ([screen isEqualToString:@"Pairing"]) {
        return [MoonlightUI pairingViewControllerWithHostName:@"LIVING-ROOM"
                                                          pin:@"4817"
                                                      helpURL:troubleshootingUrl
                                                     onCancel:^{
            [ScreenPreview closePreview];
        }];
    }
    if ([screen isEqualToString:@"Connecting"] || [screen isEqualToString:@"ConnectingWaiting"]) {
        // One step done and one in progress, or connected and waiting for
        // video. No box art, so the placeholder tile shows. The codec is
        // shown although a real connection only learns it later, so the
        // longest details line gets laid out.
        ConnectingState* state = [[ConnectingState alloc] initWithAppName:@"Desktop"
                                                                 hostName:@"GAMING-PC"
                                                                   boxArt:nil
                                                                    width:2852
                                                                   height:2006
                                                                frameRate:60
                                                                 resuming:NO];
        state.step = [screen isEqualToString:@"ConnectingWaiting"] ? ConnectingStepWaitingForVideo : ConnectingStepStartingApp;
        state.codec = @"HEVC";
        UIViewController* connecting = [MoonlightUI connectingViewControllerWithState:state onCancel:^{
            [ScreenPreview closePreview];
        }];
        // The stream view controller embeds this screen; shown on its own it
        // needs to cover the whole window the same way.
        connecting.modalPresentationStyle = UIModalPresentationFullScreen;
        return connecting;
    }
    if ([screen isEqualToString:@"StreamMenuHandle"]) {
        // The menu button over a plain background standing in for the video.
        // Its tap closes the preview, as no menu is wired up here.
        UIViewController* stream = [[StreamMenuHandlePreviewController alloc] init];
        stream.view.backgroundColor = [UIColor colorWithRed:0x1B / 255.0 green:0x24 / 255.0 blue:0x33 / 255.0 alpha:1];
        stream.modalPresentationStyle = UIModalPresentationFullScreen;
        return stream;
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
    if ([screen isEqualToString:@"Apps"] || [screen isEqualToString:@"AppsHidden"]) {
        return [self appLibraryPreviewShowingHiddenApps:[screen isEqualToString:@"AppsHidden"]];
    }
    if ([screen isEqualToString:@"Hosts"] || [screen isEqualToString:@"HostsWake"] || [screen isEqualToString:@"HostsEmpty"]) {
        return [self computersPreviewForScreen:screen];
    }
    if ([screen isEqualToString:@"Settings"] || [screen isEqualToString:@"BlackBars"]) {
        // The real screen with this device's saved settings and display, not
        // sample data. Done saves them, as it does in the app.
        settingsPreviewController = [[SettingsController alloc] initWithWindow:scene.windows.firstObject onDone:^{
            settingsPreviewController = nil;
            [ScreenPreview closePreview];
        }];
        if ([screen isEqualToString:@"BlackBars"]) {
            [settingsPreviewController showBlackBarsHelp];
        }
        return settingsPreviewController.viewController;
    }
    return nil;
}

// Hosts: Main.dc.html's four hosts (running, idle, not paired, offline).
// HostsWake: the states the mockup does not draw: a wake packet sent, a MAC
// address unknown and a host still being checked. HostsEmpty: no hosts while
// discovery looks for some.
+ (UIViewController*)computersPreviewForScreen:(NSString*)screen {
    ComputersState* state = [[ComputersState alloc] init];
    state.discovering = YES;
    if ([screen isEqualToString:@"Hosts"]) {
        state.cards = @[
            [[ComputerCard alloc] initWithHostID:@"1" name:@"GAMING-PC" status:ComputerStatusOnline paired:YES
                                  runningAppName:@"Desktop" address:@"192.168.1.42" wake:ComputerWakeAvailable],
            [[ComputerCard alloc] initWithHostID:@"2" name:@"STUDIO-PC" status:ComputerStatusOnline paired:YES
                                  runningAppName:nil address:@"192.168.1.57" wake:ComputerWakeAvailable],
            [[ComputerCard alloc] initWithHostID:@"3" name:@"LIVING-ROOM" status:ComputerStatusOnline paired:NO
                                  runningAppName:nil address:@"192.168.1.60" wake:ComputerWakeAvailable],
            [[ComputerCard alloc] initWithHostID:@"4" name:@"OFFICE-PC" status:ComputerStatusOffline paired:YES
                                  runningAppName:nil address:@"192.168.1.73" wake:ComputerWakeAvailable],
        ];
    }
    else if ([screen isEqualToString:@"HostsWake"]) {
        state.discovering = NO;
        state.cards = @[
            [[ComputerCard alloc] initWithHostID:@"1" name:@"MEDIA-PC" status:ComputerStatusChecking paired:YES
                                  runningAppName:nil address:@"192.168.1.20" wake:ComputerWakeAvailable],
            [[ComputerCard alloc] initWithHostID:@"2" name:@"NAS-PC" status:ComputerStatusOffline paired:YES
                                  runningAppName:nil address:@"192.168.1.31" wake:ComputerWakeMacUnknown],
            [[ComputerCard alloc] initWithHostID:@"3" name:@"OFFICE-PC" status:ComputerStatusOffline paired:YES
                                  runningAppName:nil address:@"192.168.1.73" wake:ComputerWakeSent],
        ];
    }
    computersPreviewDelegate = [[ComputersPreviewDelegate alloc] init];
    
    // MainFrameViewController shows the list below its navigation bar, with
    // Add and Settings on the right
    UIViewController* computers = [MoonlightUI computersViewControllerWithState:state delegate:computersPreviewDelegate];
    computers.title = @"Computers";
    computers.navigationItem.rightBarButtonItems = @[
        [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"gearshape"] style:UIBarButtonItemStylePlain target:nil action:nil],
        [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"plus"] style:UIBarButtonItemStylePlain target:nil action:nil],
    ];
    return [self previewNavigationControllerWithRoot:computers];
}

// A navigation controller with MainFrameViewController's bar. The preview
// window lies over the app's own window, which must not show through the bar
// or around the screen.
+ (UINavigationController*)previewNavigationControllerWithRoot:(UIViewController*)root {
    UINavigationController* navigation = [[UINavigationController alloc] initWithRootViewController:root];
    [MoonlightUI styleNavigationBar:navigation.navigationBar];
    navigation.view.backgroundColor = navigation.navigationBar.barTintColor;
    navigation.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    navigation.modalPresentationStyle = UIModalPresentationFullScreen;
    return navigation;
}

+ (NSString*)requestedScreen {
    return [[NSUserDefaults standardUserDefaults] stringForKey:kScreenPreviewArgument];
}

+ (BOOL)realScreenShowsApps {
    return [[self requestedScreen] isEqualToString:kRealAppsScreen];
}

// The four hosts of Main.dc.html: GAMING-PC running Desktop, STUDIO-PC idle,
// LIVING-ROOM not paired and OFFICE-PC offline. GAMING-PC has the app
// library sample's apps; no app has box art on disk.
+ (NSArray<TemporaryHost*>*)realScreenSampleHosts {
    NSString* screen = [self requestedScreen];
    if (![screen isEqualToString:kRealHostsScreen] && ![screen isEqualToString:kRealAppsScreen]) {
        return nil;
    }
    
    TemporaryHost* gaming = [self sampleHostNamed:@"GAMING-PC" address:@"192.0.2.42" state:StateOnline pairState:PairStatePaired];
    NSArray* gamingApps = @[ @[@"1", @"Desktop", @NO], @[@"2", @"Steam Big Picture", @NO], @[@"3", @"Cyber Drift", @NO],
                             @[@"4", @"Hollow Peaks", @NO], @[@"5", @"Old Launcher", @YES],
                             @[@"6", @"Star Haulers: The Long Way Round", @NO], @[@"7", @"Tool Box", @YES],
                             @[@"8", @"Velocity Rally", @NO] ];
    [self addSampleApps:gamingApps toHost:gaming];
    gaming.currentGame = @"1";
    
    TemporaryHost* studio = [self sampleHostNamed:@"STUDIO-PC" address:@"192.0.2.57" state:StateOnline pairState:PairStatePaired];
    [self addSampleApps:@[ @[@"1", @"Desktop", @NO], @[@"2", @"Steam Big Picture", @NO] ] toHost:studio];
    
    TemporaryHost* livingRoom = [self sampleHostNamed:@"LIVING-ROOM" address:@"192.0.2.60" state:StateOnline pairState:PairStateUnpaired];
    
    TemporaryHost* office = [self sampleHostNamed:@"OFFICE-PC" address:@"192.0.2.73" state:StateOffline pairState:PairStatePaired];
    // A locally administered address, so it names no real network card
    office.mac = @"02:00:00:00:00:73";
    [self addSampleApps:@[ @[@"1", @"Desktop", @NO] ] toHost:office];
    
    return @[ gaming, studio, livingRoom, office ];
}

+ (TemporaryHost*)sampleHostNamed:(NSString*)name address:(NSString*)address state:(State)state pairState:(PairState)pairState {
    TemporaryHost* host = [[TemporaryHost alloc] init];
    host.name = name;
    host.uuid = [@"sample-" stringByAppendingString:name.lowercaseString];
    host.address = address;
    host.localAddress = address;
    host.activeAddress = address;
    host.state = state;
    host.pairState = pairState;
    return host;
}

// apps holds [id, name, hidden] triples
+ (void)addSampleApps:(NSArray<NSArray*>*)apps toHost:(TemporaryHost*)host {
    NSMutableSet* appList = [NSMutableSet set];
    for (NSArray* entry in apps) {
        TemporaryApp* app = [[TemporaryApp alloc] init];
        app.id = entry[0];
        app.name = entry[1];
        app.hidden = [entry[2] boolValue];
        app.host = host;
        [appList addObject:app];
    }
    host.appList = appList;
}

// Box art stand-in: a 3:4 cover in color with the title on it
+ (UIImage*)sampleBoxArtWithTitle:(NSString*)title color:(UIColor*)color {
    CGSize size = CGSizeMake(300, 400);
    UIGraphicsImageRenderer* renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext* context) {
        [color setFill];
        [context fillRect:CGRectMake(0, 0, size.width, size.height)];
        [[UIColor colorWithWhite:0 alpha:0.35] setFill];
        [context fillRect:CGRectMake(0, size.height * 0.62, size.width, size.height * 0.38)];
        NSDictionary* attributes = @{ NSFontAttributeName: [UIFont systemFontOfSize:44 weight:UIFontWeightHeavy],
                                      NSForegroundColorAttributeName: [UIColor whiteColor] };
        [title drawInRect:CGRectMake(20, size.height * 0.66, size.width - 40, size.height * 0.34)
           withAttributes:attributes];
    }];
}

// 8 apps: Desktop running (no art), 2 hidden, 3 without art. The switch
// starts off for Apps and on for AppsHidden.
+ (UIViewController*)appLibraryPreviewShowingHiddenApps:(BOOL)showHiddenApps {
    NSArray<AppLibraryTile*>* tiles = @[
        [[AppLibraryTile alloc] initWithAppID:@"1" name:@"Desktop" boxArt:nil hidden:NO],
        [[AppLibraryTile alloc] initWithAppID:@"2" name:@"Steam Big Picture" boxArt:nil hidden:NO],
        [[AppLibraryTile alloc] initWithAppID:@"3" name:@"Cyber Drift"
                                       boxArt:[self sampleBoxArtWithTitle:@"CYBER DRIFT" color:[UIColor systemPinkColor]] hidden:NO],
        [[AppLibraryTile alloc] initWithAppID:@"4" name:@"Hollow Peaks"
                                       boxArt:[self sampleBoxArtWithTitle:@"HOLLOW PEAKS" color:[UIColor systemTealColor]] hidden:NO],
        [[AppLibraryTile alloc] initWithAppID:@"5" name:@"Old Launcher" boxArt:nil hidden:YES],
        [[AppLibraryTile alloc] initWithAppID:@"6" name:@"Star Haulers: The Long Way Round"
                                       boxArt:[self sampleBoxArtWithTitle:@"STAR HAULERS" color:[UIColor systemIndigoColor]] hidden:NO],
        [[AppLibraryTile alloc] initWithAppID:@"7" name:@"Tool Box"
                                       boxArt:[self sampleBoxArtWithTitle:@"TOOL BOX" color:[UIColor systemGrayColor]] hidden:YES],
        [[AppLibraryTile alloc] initWithAppID:@"8" name:@"Velocity Rally" boxArt:nil hidden:NO],
    ];
    
    AppLibraryState* state = [[AppLibraryState alloc] init];
    state.hostName = @"GAMING-PC";
    state.runningApp = tiles.firstObject;
    state.showHiddenApps = showHiddenApps;
    // What a match-display setting gives on the display the preview is on
    CGSize displayResolution = [Utils getDisplayResolutionForWindow:nil safeArea:NO];
    state.streamWidth = displayResolution.width;
    state.streamHeight = displayResolution.height;
    state.streamFrameRate = 60;
    state.streamFillsDisplay = YES;
    
    appLibraryPreviewDelegate = [[AppLibraryPreviewDelegate alloc] init];
    appLibraryPreviewDelegate.state = state;
    appLibraryPreviewDelegate.allTiles = tiles;
    [appLibraryPreviewDelegate showTiles];
    
    // MainFrameViewController shows the library below its navigation bar,
    // with the host name as the title
    UIViewController* library = [MoonlightUI appLibraryViewControllerWithState:state delegate:appLibraryPreviewDelegate];
    library.title = state.hostName;
    library.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"chevron.left"] style:UIBarButtonItemStylePlain target:nil action:nil];
    library.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"gearshape"] style:UIBarButtonItemStylePlain target:nil action:nil];
    return [self previewNavigationControllerWithRoot:library];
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

@implementation AppLibraryPreviewDelegate

- (void)showTiles {
    NSMutableArray<AppLibraryTile*>* shown = [NSMutableArray array];
    NSInteger hiddenCount = 0;
    for (AppLibraryTile* tile in self.allTiles) {
        if (tile.hidden) {
            hiddenCount++;
        }
        if (!tile.hidden || self.state.showHiddenApps) {
            [shown addObject:tile];
        }
    }
    self.state.tiles = shown;
    self.state.visibleAppCount = self.allTiles.count - hiddenCount;
    self.state.hiddenAppCount = hiddenCount;
}

- (void)appLibraryDidTapAppWithID:(NSString*)appID frame:(CGRect)frame {
    Log(LOG_I, @"App library preview: tapped %@ at %@", appID, NSStringFromCGRect(frame));
}

- (void)appLibraryPerformAction:(AppLibraryAction)action appID:(NSString*)appID runningAppID:(NSString*)runningAppID {
    Log(LOG_I, @"App library preview: action %ld on %@ (running %@)", (long)action, appID, runningAppID);
}

- (ActionMenu*)appLibraryMenuForAppID:(NSString*)appID {
    // The menu comes from MainFrameViewController's app menu, which needs
    // real apps; the real-screen hook shows it. The sample has none.
    return nil;
}

- (void)appLibrarySetShowHiddenApps:(BOOL)show {
    self.state.showHiddenApps = show;
    [self showTiles];
}

@end

@implementation ComputersPreviewDelegate

- (void)computersDidTapHostWithID:(NSString*)hostID frame:(CGRect)frame {
    Log(LOG_I, @"Computers preview: tapped %@ at %@", hostID, NSStringFromCGRect(frame));
}

- (void)computersResumeHostWithID:(NSString*)hostID {
    Log(LOG_I, @"Computers preview: Resume on %@", hostID);
}

- (ActionMenu*)computersMenuForHostWithID:(NSString*)hostID {
    // The menu comes from MainFrameViewController's host menu, which needs
    // real hosts; the real-screen hook shows it. The sample has none.
    return nil;
}

- (void)computersAddComputer {
    Log(LOG_I, @"Computers preview: Add computer");
}

- (void)computersOpenSetupHelp {
    Log(LOG_I, @"Computers preview: Setup help");
}

@end

@implementation StreamMenuHandlePreviewController {
    StreamMenuHandle* _handle;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _handle = [[StreamMenuHandle alloc] initWithOnTap:^{
        [ScreenPreview closePreview];
    }];
    [self.view addSubview:_handle];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [_handle updatePosition];
}

@end

#endif
