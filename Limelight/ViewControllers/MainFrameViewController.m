//  MainFrameViewController.m
//  Moonlight
//
//  Created by Diego Waxemberg on 1/17/14.
//  Copyright (c) 2014 Moonlight Stream. All rights reserved.
//

@import ImageIO;

#import "MainFrameViewController.h"
#import "CryptoManager.h"
#import "HttpManager.h"
#import "Connection.h"
#import "StreamManager.h"
#import "Utils.h"
#import "UIComputerView.h"
#import "UIAppView.h"
#import "DataManager.h"
#import "TemporarySettings.h"
#import "WakeOnLanManager.h"
#import "AppListResponse.h"
#import "ServerInfoResponse.h"
#import "StreamFrameViewController.h"
#import "LoadingFrameViewController.h"
#import "ComputerScrollView.h"
#import "TemporaryApp.h"
#import "IdManager.h"
#import "ConnectionHelper.h"

#if !TARGET_OS_TV
#import "SettingsViewController.h"
#import "Moonlight-Swift.h"
#if DEBUG
#import "ScreenPreview.h"
#endif
#else
#import <sys/utsname.h>
#endif

#import <VideoToolbox/VideoToolbox.h>

#include <Limelight.h>

// Receives one entry of a menu: its title, an SF Symbol for the SwiftUI
// context menu (UIAlertController shows none), whether it is destructive, and
// what it does. The app and host menus are each built once through it, for
// their UIKit alert and for a SwiftUI context menu.
typedef void (^MenuItemSink)(NSString* title, NSString* systemImage, BOOL destructive, void (^handler)(void));

// A MenuItemSink that adds each entry to alert as an action
static MenuItemSink AlertMenuItemSink(UIAlertController* alert) {
    return ^(NSString* title, NSString* systemImage, BOOL destructive, void (^handler)(void)) {
        [alert addAction:[UIAlertAction actionWithTitle:title
                                                  style:destructive ? UIAlertActionStyleDestructive : UIAlertActionStyleDefault
                                                handler:^(UIAlertAction* action) {
            handler();
        }]];
    };
}

#if !TARGET_OS_TV
// How often the app library checks which app the host runs. Discovery updates
// it in the background without telling us; UIAppView's tiles checked on the
// same 1 s cycle (its REFRESH_CYCLE).
static const NSTimeInterval kAppLibraryRefreshInterval = 1.0;

// How often the Computers list reads the hosts again. Discovery changes a
// host's state and running app in place without calling updateHosts, and
// starts or stops without telling us; UIComputerView's tiles checked on a
// 2 s cycle (its REFRESH_CYCLE).
static const NSTimeInterval kComputersRefreshInterval = 2.0;

// The SwiftUI app library and Computers list call back through their delegates
@interface MainFrameViewController () <AppLibraryDelegate, ComputersDelegate>
@end
#endif

#if DEBUG && !TARGET_OS_TV
// The real-screen hook (see ScreenPreview.h) never contacts, wakes, pairs
// with, streams from or saves its sample hosts: an action that would is
// logged and skipped. Release builds compile it, and the hook, out.
#define SKIP_FOR_SAMPLE_HOSTS(usingSampleHosts, action) \
    if (usingSampleHosts) { \
        Log(LOG_I, @"Real-screen hook: %@ skipped for sample hosts", action); \
        return; \
    }
#else
#define SKIP_FOR_SAMPLE_HOSTS(usingSampleHosts, action)
#endif

@implementation MainFrameViewController {
    NSOperationQueue* _opQueue;
    TemporaryHost* _selectedHost;
    BOOL _showHiddenApps;
    NSString* _uniqueId;
    NSData* _clientCert;
    DiscoveryManager* _discMan;
    AppAssetManager* _appManager;
    StreamConfiguration* _streamConfig;
#if !TARGET_OS_TV
    // The app _streamConfig streams, for the connecting screen
    TemporaryApp* _streamApp;
#endif
    // The pairing UI: a SwiftUI sheet on iOS, an alert on tvOS
    UIViewController* _pairAlert;
    LoadingFrameViewController* _loadingFrame;
#if TARGET_OS_TV
    // The host list (UIComputerView tiles); the Computers list replaces it on iOS
    UIScrollView* hostScrollView;
#endif
    FrontViewPosition currentPosition;
    NSArray* _sortedAppList;
    NSCache* _boxArtCache;
    bool _background;
#if TARGET_OS_TV
    UITapGestureRecognizer* _menuRecognizer;
#else
    // The SwiftUI app library that shows the apps on iOS, and what it shows
    UIViewController* _appLibraryController;
    AppLibraryState* _appLibraryState;
    // Invisible view put over a tapped app tile or host card, so a sheet that
    // appClicked: or hostClicked:view: shows anchors on it on iPad
    UIView* _tileAnchor;
    NSTimer* _appLibraryRefreshTimer;
    // View size the library's stream resolution was computed for
    CGSize _appLibraryStreamModeSize;
    // The SwiftUI Computers list that shows the hosts on iOS, and what it shows
    UIViewController* _computersController;
    ComputersState* _computersState;
    NSTimer* _computersRefreshTimer;
    // Hosts (by uuid) that a card sent a wake packet to and that are still offline
    NSMutableSet<NSString*>* _wakeSentHostIDs;
    // Navigation bar items. Held strongly: updateNavigationItems takes them
    // off the bar and puts them back as the screen changes.
    UIBarButtonItem* _settingsItem;
    UIBarButtonItem* _addItem;
    UIBarButtonItem* _backItem;
#endif
#if DEBUG && !TARGET_OS_TV
    // The real-screen hook shows sample hosts in place of the saved ones
    BOOL _usingSampleHosts;
#endif
}
static NSMutableSet* hostList;

- (void)startPairing:(NSString *)PIN {
    // Needs to be synchronous to ensure the alert is shown before any potential
    // failure callback could be invoked.
    dispatch_sync(dispatch_get_main_queue(), ^{
        // Runs once Cancel has dismissed the pairing UI
        void (^cancelPairing)(void) = ^{
            self->_pairAlert = nil;
            [self->_discMan startDiscovery];
            [self hideLoadingFrame: ^{
                [self showHostSelectionView];
            }];
        };
#if TARGET_OS_TV
        UIAlertController* pairAlert = [UIAlertController alertControllerWithTitle:@"Pairing"
                                                                           message:[NSString stringWithFormat:@"Enter the following PIN on the host machine: %@\n\nIf your host PC is running Sunshine, navigate to the Sunshine web UI to enter the PIN.", PIN]
                                                                    preferredStyle:UIAlertControllerStyleAlert];
        [pairAlert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleDestructive handler:^(UIAlertAction* action) {
            cancelPairing();
        }]];
        self->_pairAlert = pairAlert;
#else
        self->_pairAlert = [MoonlightUI pairingViewControllerWithHostName:self->_selectedHost.name
                                                                      pin:PIN
                                                                  helpURL:troubleshootingUrl
                                                                 onCancel:cancelPairing];
#endif
        [[self activeViewController] presentViewController:self->_pairAlert animated:YES completion:nil];
    });
}

- (void)displayPairingFailureDialog:(NSString *)message {
    UIAlertController* failedDialog = [UIAlertController alertControllerWithTitle:@"Pairing Failed"
                                                                          message:message
                                                                   preferredStyle:UIAlertControllerStyleAlert];
    [Utils addHelpOptionToDialog:failedDialog];
    [failedDialog addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    
    [_discMan startDiscovery];
    
    [self hideLoadingFrame: ^{
        [self showHostSelectionView];
        [[self activeViewController] presentViewController:failedDialog animated:YES completion:nil];
    }];
}

- (void)pairFailed:(NSString *)message {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self->_pairAlert != nil) {
            [self->_pairAlert dismissViewControllerAnimated:YES completion:^{
                [self displayPairingFailureDialog:message];
            }];
            self->_pairAlert = nil;
        }
    });
}

- (void)pairSuccessful:(NSData*)serverCert {
    dispatch_async(dispatch_get_main_queue(), ^{
        // Store the cert from pairing with the host
        self->_selectedHost.serverCert = serverCert;
        
        [self->_pairAlert dismissViewControllerAnimated:YES completion:nil];
        self->_pairAlert = nil;
        
        [self->_discMan startDiscovery];
        [self alreadyPaired];
    });
}

- (void)disableUpButton {
#if !TARGET_OS_TV
    [self updateNavigationItems];
#endif
}

- (void)enableUpButton {
#if !TARGET_OS_TV
    [self updateNavigationItems];
#endif
}

- (void)updateTitle {
    if (_selectedHost != nil) {
        self.title = _selectedHost.name;
    }
#if !TARGET_OS_TV
    else {
        // The list itself says whether it is still looking for hosts
        self.title = @"Computers";
    }
#else
    else if ([hostList count] == 0) {
        self.title = @"Searching for PCs on your network...";
    }
    else {
        self.title = @"Select Host";
    }
#endif
}

- (void)alreadyPaired {
    BOOL usingCachedAppList = false;
    
    // Capture the host here because it can change once we
    // leave the main thread
    TemporaryHost* host = _selectedHost;
    if (host == nil) {
        [self hideLoadingFrame: nil];
        return;
    }
    
    if ([host.appList count] > 0) {
        usingCachedAppList = true;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (host != self->_selectedHost) {
                [self hideLoadingFrame: nil];
                return;
            }
            
            [self updateAppsForHost:host];
            [self hideLoadingFrame: nil];
        });
    }
    Log(LOG_I, @"Using cached app list: %d", usingCachedAppList);
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        // Exempt this host from discovery while handling the applist query
        [self->_discMan pauseDiscoveryForHost:host];
        
        AppListResponse* appListResp = [ConnectionHelper getAppListForHost:host];
        
        [self->_discMan resumeDiscoveryForHost:host];

        if (![appListResp isStatusOk] || [appListResp getAppList] == nil) {
            Log(LOG_W, @"Failed to get applist: %@", appListResp.statusMessage);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (host != self->_selectedHost) {
                    [self hideLoadingFrame: nil];
                    return;
                }
                
                UIAlertController* applistAlert = [UIAlertController alertControllerWithTitle:@"Connection Interrupted"
                                                                                      message:appListResp.statusMessage
                                                                               preferredStyle:UIAlertControllerStyleAlert];
                [Utils addHelpOptionToDialog:applistAlert];
                [applistAlert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
                [self hideLoadingFrame: ^{
                    [self showHostSelectionView];
                    [[self activeViewController] presentViewController:applistAlert animated:YES completion:nil];
                }];
                host.state = StateOffline;
            });
        } else {
            dispatch_async(dispatch_get_main_queue(), ^{
                [self updateApplist:[appListResp getAppList] forHost:host];

                if (host != self->_selectedHost) {
                    [self hideLoadingFrame: nil];
                    return;
                }
                
                [self updateAppsForHost:host];
                [self->_appManager stopRetrieving];
                [self->_appManager retrieveAssetsFromHost:host];
                [self hideLoadingFrame: nil];
            });
        }
    });
}

- (void) updateAppEntry:(TemporaryApp*)app forHost:(TemporaryHost*)host {
    DataManager* database = [[DataManager alloc] init];
    NSMutableSet* newHostAppList = [NSMutableSet setWithSet:host.appList];

    for (TemporaryApp* savedApp in newHostAppList) {
        if ([app.id isEqualToString:savedApp.id]) {
            savedApp.name = app.name;
            savedApp.hdrSupported = app.hdrSupported;
            savedApp.hidden = app.hidden;
            
            host.appList = newHostAppList;

            [database updateAppsForExistingHost:host];
            return;
        }
    }
}
    
- (void) updateApplist:(NSSet*) newList forHost:(TemporaryHost*)host {
    DataManager* database = [[DataManager alloc] init];
    NSMutableSet* newHostAppList = [NSMutableSet setWithSet:host.appList];
    
    for (TemporaryApp* app in newList) {
        BOOL appAlreadyInList = NO;
        for (TemporaryApp* savedApp in newHostAppList) {
            if ([app.id isEqualToString:savedApp.id]) {
                savedApp.name = app.name;
                savedApp.hdrSupported = app.hdrSupported;
                // Don't propagate hidden, because we want the local data to prevail
                appAlreadyInList = YES;
                break;
            }
        }
        if (!appAlreadyInList) {
            app.host = host;
            [newHostAppList addObject:app];
        }
    }
    
    BOOL appWasRemoved;
    do {
        appWasRemoved = NO;
        
        for (TemporaryApp* app in newHostAppList) {
            appWasRemoved = YES;
            for (TemporaryApp* mergedApp in newList) {
                if ([mergedApp.id isEqualToString:app.id]) {
                    appWasRemoved = NO;
                    break;
                }
            }
            if (appWasRemoved) {
                // Removing the app mutates the list we're iterating (which isn't legal).
                // We need to jump out of this loop and restart enumeration.
                
                [newHostAppList removeObject:app];
                
                // It's important to remove the app record from the database
                // since we'll have a constraint violation now that appList
                // doesn't have this app in it.
                [database removeApp:app];
                
                break;
            }
        }
        
        // Keep looping until the list is no longer being mutated
    } while (appWasRemoved);
    
    host.appList = newHostAppList;

    [database updateAppsForExistingHost:host];
    
    // This host may be eligible for a shortcut now that the app list
    // has been populated
    [self updateHostShortcuts];
}

- (void)showHostSelectionView {
#if TARGET_OS_TV
    // Remove the menu button intercept to allow the app to exit
    // when at the host selection view.
    [self.navigationController.view removeGestureRecognizer:_menuRecognizer];
#endif
    
    [_appManager stopRetrieving];
    _showHiddenApps = NO;
    _selectedHost = nil;
    _sortedAppList = nil;
    
    [self updateTitle];
    [self disableUpButton];
    
#if !TARGET_OS_TV
    [self hideAppLibrary];
#endif
    [self.collectionView reloadData];
#if TARGET_OS_TV
    [self.view addSubview:hostScrollView];
#else
    [self showComputers];
#endif
}

- (void) receivedAssetForApp:(TemporaryApp*)app {
    // Update the box art cache now so we don't have to do it
    // on the main thread
    [self updateBoxArtCacheForApp:app];
    
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.collectionView reloadData];
#if !TARGET_OS_TV
        [self updateAppLibraryTileForApp:app];
#endif
    });
}

- (void)displayDnsFailedDialog {
    UIAlertController* alert = [UIAlertController alertControllerWithTitle:@"Network Error"
                                                                   message:@"Failed to resolve host."
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [Utils addHelpOptionToDialog:alert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [[self activeViewController] presentViewController:alert animated:YES completion:nil];
}

- (void) hostClicked:(TemporaryHost *)host view:(UIView *)view {
#if DEBUG && !TARGET_OS_TV
    if (_usingSampleHosts && view != nil && host.state == StateOnline && host.pairState == PairStatePaired) {
        // Opens the app list the sample host holds, without asking it
        [self showAppsOfSampleHost:host];
        return;
    }
#endif
    SKIP_FOR_SAMPLE_HOSTS(_usingSampleHosts, @"opening a host")
    
    // Treat clicks on offline hosts to be long clicks
    // This shows the context menu with wake, delete, etc. rather
    // than just hanging for a while and failing as we would in this
    // code path.
    if (host.state != StateOnline && view != nil) {
        [self hostLongClicked:host view:view];
        return;
    }
    
    Log(LOG_D, @"Clicked host: %@", host.name);
    _selectedHost = host;
    [self updateTitle];
    [self enableUpButton];
    [self disableNavigation];
    
#if TARGET_OS_TV
    // Intercept the menu key to go back to the host page
    [self.navigationController.view addGestureRecognizer:_menuRecognizer];
#endif
    
    // If we are online, paired, and have a cached app list, skip straight
    // to the app grid without a loading frame. This is the fast path that users
    // should hit most. Check for a valid view because we don't want to hit the fast
    // path after coming back from streaming, since we need to fetch serverinfo too
    // so that our active game data is correct.
    if (host.state == StateOnline && host.pairState == PairStatePaired && host.appList.count > 0 && view != nil) {
        [self alreadyPaired];
        return;
    }
    
    [self showLoadingFrame: ^{
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            // Wait for the PC's status to be known
            while (host.state == StateUnknown) {
                sleep(1);
            }
            
            // Don't bother polling if the server is already offline
            if (host.state == StateOffline) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    [self hideLoadingFrame:^{
                        [self showHostSelectionView];
                    }];
                });
                return;
            }
            
            HttpManager* hMan = [[HttpManager alloc] initWithHost:host];
            ServerInfoResponse* serverInfoResp = [[ServerInfoResponse alloc] init];
            
            // Exempt this host from discovery while handling the serverinfo request
            [self->_discMan pauseDiscoveryForHost:host];
            [hMan executeRequestSynchronously:[HttpRequest requestForResponse:serverInfoResp withUrlRequest:[hMan newServerInfoRequest:false]
                                                                fallbackError:401 fallbackRequest:[hMan newHttpServerInfoRequest]]];
            [self->_discMan resumeDiscoveryForHost:host];
            
            if (![serverInfoResp isStatusOk]) {
                Log(LOG_W, @"Failed to get server info: %@", serverInfoResp.statusMessage);
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (host != self->_selectedHost) {
                        [self hideLoadingFrame:nil];
                        return;
                    }
                    
                    UIAlertController* applistAlert = [UIAlertController alertControllerWithTitle:@"Connection Failed"
                                                                            message:serverInfoResp.statusMessage
                                                                                   preferredStyle:UIAlertControllerStyleAlert];
                    [Utils addHelpOptionToDialog:applistAlert];
                    [applistAlert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
                    
                    // Only display an alert if this was the result of a real
                    // user action, not just passively entering the foreground again
                    [self hideLoadingFrame: ^{
                        [self showHostSelectionView];
                        if (view != nil) {
                            [[self activeViewController] presentViewController:applistAlert animated:YES completion:nil];
                        }
                    }];
                    
                    host.state = StateOffline;
                });
            } else {
                // Update the host object with this data
                [serverInfoResp populateHost:host];
                if (host.pairState == PairStatePaired) {
                    Log(LOG_I, @"Already Paired");
                    [self alreadyPaired];
                }
                // Only pair when this was the result of explicit user action
                else if (view != nil) {
                    Log(LOG_I, @"Trying to pair");
                    // Polling the server while pairing causes the server to screw up
                    [self->_discMan stopDiscoveryBlocking];
                    PairManager* pMan = [[PairManager alloc] initWithManager:hMan clientCert:self->_clientCert callback:self];
                    [self->_opQueue addOperation:pMan];
                }
                else {
                    // Not user action, so just return to host screen
                    dispatch_async(dispatch_get_main_queue(), ^{
                        [self hideLoadingFrame:^{
                            [self showHostSelectionView];
                        }];
                    });
                }
            }
        });
    }];
}

- (UIViewController*) activeViewController {
    // Prefer our own window, since there may not be a key window yet during launch
    UIWindow *window = self.view.window ?: [UIApplication sharedApplication].keyWindow;
    UIViewController *topController = window.rootViewController;

    while (topController.presentedViewController) {
        topController = topController.presentedViewController;
    }

    return topController;
}

// Whether a Wake-on-LAN packet can reach host: it needs the host's MAC address
- (BOOL)canWakeHost:(TemporaryHost*)host {
    return !(host.mac == nil || [host.mac isEqualToString:@"00:00:00:00:00:00"]);
}

// Sends host a Wake-on-LAN packet in the background. Returns NO, sending
// nothing, when its MAC address is unknown.
- (BOOL)sendWakeOnLanToHost:(TemporaryHost*)host {
    if (![self canWakeHost:host]) {
        return NO;
    }
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        [WakeOnLanManager wakeHost:host];
    });
    return YES;
}

// The host menu's Wake PC: sends the packet and says in an alert whether it went
- (void)wakeHostShowingResult:(TemporaryHost*)host {
    UIAlertController* wolAlert = [UIAlertController alertControllerWithTitle:@"Wake-On-LAN" message:@"" preferredStyle:UIAlertControllerStyleAlert];
    [wolAlert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    if (![self sendWakeOnLanToHost:host]) {
        wolAlert.message = @"Host MAC unknown, unable to send WOL Packet";
    } else {
        wolAlert.message = @"Successfully sent wake-up request. It may take a few moments for the PC to wake. If it never wakes up, ensure it's properly configured for Wake-on-LAN.";
    }
    [[self activeViewController] presentViewController:wolAlert animated:YES completion:nil];
}

// The host menu's View All Apps: opens host with its hidden apps shown
- (void)showAllAppsOfHost:(TemporaryHost*)host view:(UIView*)view {
    _showHiddenApps = YES;
    [self hostClicked:host view:view];
}

// The host menu's Test Network: tests whether this network blocks
// Moonlight's ports, behind the loading frame, and shows the result
- (void)testNetwork {
    [self showLoadingFrame:^{
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            // Perform the network test on a GCD worker thread. It may take a while.
            unsigned int portTestResult = LiTestClientConnectivity(CONN_TEST_SERVER, 443, ML_PORT_FLAG_ALL);
            dispatch_sync(dispatch_get_main_queue(), ^{
                [self hideLoadingFrame:^{
                    NSString* message;
                    
                    if (portTestResult == 0) {
                        message = @"This network does not appear to be blocking Moonlight. If you still have trouble connecting, check your PC's firewall settings.\n\nVisit the Moonlight Setup Guide on GitHub for additional setup help and troubleshooting steps.";
                    }
                    else if (portTestResult == ML_TEST_RESULT_INCONCLUSIVE) {
                        message = @"The network test could not be performed because none of Moonlight's connection testing servers were reachable. Check your Internet connection or try again later.";
                    }
                    else {
                        char blockedPorts[512];
                        LiStringifyPortFlags(portTestResult, "\n", blockedPorts, sizeof(blockedPorts));
                        message = [NSString stringWithFormat:@"Your current network connection seems to be blocking Moonlight. Streaming may not work while connected to this network.\n\nThe following network ports were blocked:\n%s", blockedPorts];
                    }
                    
                    UIAlertController* netTestAlert = [UIAlertController alertControllerWithTitle:@"Network Test Complete" message:message preferredStyle:UIAlertControllerStyleAlert];
                    [netTestAlert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
                    [[self activeViewController] presentViewController:netTestAlert animated:YES completion:nil];
                }];
            });
        });
    }];
}

// The host menu's Remove Host: forgets host at once, without confirmation
- (void)removeHost:(TemporaryHost*)host {
    [_discMan removeHostFromDiscovery:host];
    DataManager* dataMan = [[DataManager alloc] init];
    [dataMan removeHost:host];
    @synchronized(hostList) {
        [hostList removeObject:host];
        [self updateAllHosts:[hostList allObjects]];
    }
}

// The host menu of host: which items it offers, their titles, roles and
// conditions, in order, given to addItem. Returns the message shown above
// them. view is what View All Apps passes to hostClicked:view:.
// hostLongClicked:'s alert and the Computers list's context menu are both
// built from it.
- (NSString*)hostMenuForHost:(TemporaryHost*)host view:(UIView*)view addItem:(MenuItemSink)addItem {
    NSString* message;
    
    switch (host.state) {
        case StateOffline:
            message = @"Offline";
            break;
            
        case StateOnline:
            if (host.pairState == PairStatePaired) {
                message = @"Online - Paired";
            }
            else {
                message = @"Online - Not Paired";
            }
            break;
        
        case StateUnknown:
            message = @"Connecting";
            break;
            
        default:
            break;
    }
    
    if (host.state != StateOnline) {
        addItem(@"Wake PC", @"power", NO, ^{
            [self wakeHostShowingResult:host];
        });
    }
    else if (host.pairState == PairStatePaired) {
        addItem(@"View All Apps", @"eye", NO, ^{
            [self showAllAppsOfHost:host view:view];
        });
        
#if !TARGET_OS_TV
        if (host.isNvidiaServerSoftware) {
            addItem(@"NVIDIA GameStream End-of-Service", @"info.circle", NO, ^{
                [Utils launchUrl:gameStreamEndOfServiceUrl];
            });
        }
#endif
    }
    addItem(@"Test Network", @"network", NO, ^{
        [self testNetwork];
    });
#if !TARGET_OS_TV
    if (host.state != StateOnline) {
        addItem(@"NVIDIA GameStream End-of-Service", @"info.circle", NO, ^{
            [Utils launchUrl:gameStreamEndOfServiceUrl];
        });
        addItem(@"Connection Help", @"questionmark.circle", NO, ^{
            [Utils launchUrl:troubleshootingUrl];
        });
    }
#endif
    addItem(@"Remove Host", @"trash", YES, ^{
        [self removeHost:host];
    });
    
    return message;
}

- (void)hostLongClicked:(TemporaryHost *)host view:(UIView *)view {
    Log(LOG_D, @"Long clicked host: %@", host.name);
    SKIP_FOR_SAMPLE_HOSTS(_usingSampleHosts, @"the host menu")
    
    UIAlertController* longClickAlert = [UIAlertController alertControllerWithTitle:host.name message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    longClickAlert.message = [self hostMenuForHost:host view:view addItem:AlertMenuItemSink(longClickAlert)];
    [longClickAlert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    
    // these two lines are required for iPad support of UIAlertSheet
    longClickAlert.popoverPresentationController.sourceView = view;
    
    longClickAlert.popoverPresentationController.sourceRect = CGRectMake(view.bounds.size.width / 2.0, view.bounds.size.height / 2.0, 1.0, 1.0); // center of the view
    [[self activeViewController] presentViewController:longClickAlert animated:YES completion:nil];
}

- (void) addHostClicked {
    Log(LOG_D, @"Clicked add host");
    UIAlertController* alertController = [UIAlertController alertControllerWithTitle:@"Add Host Manually" message:@"If Moonlight doesn't find your local gaming PC automatically,\nenter the IP address of your PC" preferredStyle:UIAlertControllerStyleAlert];
    [alertController addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alertController addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:^(UIAlertAction* action){
        NSString* hostAddress = [((UITextField*)[[alertController textFields] objectAtIndex:0]).text trim];
        [self showLoadingFrame:^{
            dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
                [self->_discMan discoverHost:hostAddress withCallback:^(TemporaryHost* host, NSString* error){
                    if (host != nil) {
                        dispatch_async(dispatch_get_main_queue(), ^{
                            [self hideLoadingFrame:^{
                                @synchronized(hostList) {
                                    [hostList addObject:host];
                                }
                                [self updateHosts];
                            }];
                        });
                    } else {
                        unsigned int portTestResults = LiTestClientConnectivity(CONN_TEST_SERVER, 443,
                                                                                ML_PORT_FLAG_TCP_47984 | ML_PORT_FLAG_TCP_47989);
                        if (portTestResults != ML_TEST_RESULT_INCONCLUSIVE && portTestResults != 0) {
                            error = [error stringByAppendingString:@"\n\nYour device's network connection is blocking Moonlight. Streaming may not work while connected to this network."];
                        }
                        
                        UIAlertController* hostNotFoundAlert = [UIAlertController alertControllerWithTitle:@"Add Host Manually" message:error preferredStyle:UIAlertControllerStyleAlert];
                        [Utils addHelpOptionToDialog:hostNotFoundAlert];
                        [hostNotFoundAlert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
                        dispatch_async(dispatch_get_main_queue(), ^{
                            [self hideLoadingFrame:^{
                                [[self activeViewController] presentViewController:hostNotFoundAlert animated:YES completion:nil];
                            }];
                        });
                    }
                }];
            });
        }];
    }]];
    [alertController addTextFieldWithConfigurationHandler:nil];
    [[self activeViewController] presentViewController:alertController animated:YES completion:nil];
}

// Sets config's frame rate, width and height from streamSettings, for the
// display this view is on. prepareToStreamApp: streams with these values and
// the app library's Running now banner shows them, so both get them here.
// Returns whether the resolution follows the display (one of the match-display
// settings) rather than a fixed resolution.
- (BOOL)applyStreamModeFromSettings:(TemporarySettings*)streamSettings toConfig:(StreamConfiguration*)config {
    config.frameRate = [streamSettings.framerate intValue];
    if (@available(iOS 10.3, *)) {
        // Don't stream more FPS than the display can show. The main screen isn't
        // necessarily the one we're on (like with the inner display of iPhone Duo).
        UIScreen* screen = self.view.window.windowScene.screen ?: [UIScreen mainScreen];
        if (config.frameRate > screen.maximumFramesPerSecond) {
            config.frameRate = (int)screen.maximumFramesPerSecond;
            Log(LOG_W, @"Clamping FPS to maximum refresh rate: %d", config.frameRate);
        }
    }
    
    BOOL matchDisplay = [streamSettings.width intValue] == RESOLUTION_MATCH_DISPLAY_FULL ||
        [streamSettings.width intValue] == RESOLUTION_MATCH_DISPLAY_SAFE_AREA;
    if (matchDisplay) {
        // Match the display we're about to stream on
        CGSize displayResolution = [Utils getDisplayResolutionForWindow:self.view.window
                                                               safeArea:[streamSettings.width intValue] == RESOLUTION_MATCH_DISPLAY_SAFE_AREA];
        config.width = displayResolution.width;
        config.height = displayResolution.height;
        Log(LOG_I, @"Matching display resolution: %dx%d", config.width, config.height);
    }
    else {
        config.height = [streamSettings.height intValue];
        config.width = [streamSettings.width intValue];
    }
#if TARGET_OS_TV
    // Don't allow streaming 4K on the Apple TV HD
    struct utsname systemInfo;
    uname(&systemInfo);
    if (strcmp(systemInfo.machine, "AppleTV5,3") == 0 && config.height >= 2160) {
        Log(LOG_W, @"4K streaming not supported on Apple TV HD");
        config.width = 1920;
        config.height = 1080;
    }
#endif
    return matchDisplay;
}

- (void) prepareToStreamApp:(TemporaryApp *)app {
    _streamConfig = [[StreamConfiguration alloc] init];
#if !TARGET_OS_TV
    _streamApp = app;
#endif
    _streamConfig.host = app.host.activeAddress;
    _streamConfig.httpsPort = app.host.httpsPort;
    _streamConfig.appID = app.id;
    _streamConfig.appName = app.name;
    _streamConfig.serverCert = app.host.serverCert;
    
    DataManager* dataMan = [[DataManager alloc] init];
    TemporarySettings* streamSettings = [dataMan getSettings];
    
    [self applyStreamModeFromSettings:streamSettings toConfig:_streamConfig];
    
    _streamConfig.bitRate = [streamSettings.bitrate intValue];
    _streamConfig.optimizeGameSettings = streamSettings.optimizeGames;
    _streamConfig.playAudioOnPC = streamSettings.playAudioOnPC;
    _streamConfig.useFramePacing = streamSettings.useFramePacing;
    _streamConfig.swapABXYButtons = streamSettings.swapABXYButtons;
    
    // multiController must be set before calling getConnectedGamepadMask
    _streamConfig.multiController = streamSettings.multiController;
    _streamConfig.gamepadMask = [ControllerSupport getConnectedGamepadMask:_streamConfig];
    
    // Probe for supported channel configurations
    int physicalOutputChannels = (int)[AVAudioSession sharedInstance].maximumOutputNumberOfChannels;
    Log(LOG_I, @"Audio device supports %d channels", physicalOutputChannels);
    
    int numberOfChannels = MIN([streamSettings.audioConfig intValue], physicalOutputChannels);
    Log(LOG_I, @"Selected number of audio channels %d", numberOfChannels);
    if (numberOfChannels >= 8) {
        _streamConfig.audioConfiguration = AUDIO_CONFIGURATION_71_SURROUND;
    }
    else if (numberOfChannels >= 6) {
        _streamConfig.audioConfiguration = AUDIO_CONFIGURATION_51_SURROUND;
    }
    else {
        _streamConfig.audioConfiguration = AUDIO_CONFIGURATION_STEREO;
    }
    
    _streamConfig.serverCodecModeSupport = app.host.serverCodecModeSupport;
    
    switch (streamSettings.preferredCodec) {
        case CODEC_PREF_AV1:
#if defined(__IPHONE_16_0) || defined(__TVOS_16_0)
            if (VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1)) {
                _streamConfig.supportedVideoFormats |= VIDEO_FORMAT_AV1_MAIN8;
            }
#endif
            // Fall-through
            
        case CODEC_PREF_AUTO:
        case CODEC_PREF_HEVC:
            if (VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC)) {
                _streamConfig.supportedVideoFormats |= VIDEO_FORMAT_H265;
            }
            // Fall-through
            
        case CODEC_PREF_H264:
            _streamConfig.supportedVideoFormats |= VIDEO_FORMAT_H264;
            break;
    }
    
    // HEVC is supported if the user wants it (or it's required by the chosen resolution) and the SoC supports it
    if ((_streamConfig.width > 4096 || _streamConfig.height > 4096 || streamSettings.enableHdr) && VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC)) {
        _streamConfig.supportedVideoFormats |= VIDEO_FORMAT_H265;
        
        // HEVC Main10 is supported if the user wants it and the display supports it
        if (streamSettings.enableHdr && (AVPlayer.availableHDRModes & AVPlayerHDRModeHDR10) != 0) {
            _streamConfig.supportedVideoFormats |= VIDEO_FORMAT_H265_MAIN10;
        }
    }
    
#if defined(__IPHONE_16_0) || defined(__TVOS_16_0)
    // Add the AV1 Main10 format if AV1 and HDR are both enabled and supported
    if ((_streamConfig.supportedVideoFormats & VIDEO_FORMAT_MASK_AV1) && streamSettings.enableHdr &&
        VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1) && (AVPlayer.availableHDRModes & AVPlayerHDRModeHDR10) != 0) {
        _streamConfig.supportedVideoFormats |= VIDEO_FORMAT_AV1_MAIN10;
    }
#endif
}

// Asks runningApp's host to quit it, behind the loading frame. On failure it
// shows "Quitting App Failed" and hides the loading frame. On success it runs
// onSuccess on the main queue with the loading frame still up, so the caller
// decides what comes next and hides it. Used by the app menu and by the stream
// menu's Quit.
- (void)quitRunningApp:(TemporaryApp*)runningApp onSuccess:(void (^)(void))onSuccess {
    TemporaryHost* host = runningApp.host;
    Log(LOG_I, @"Quitting application: %@", runningApp.name);
    [self showLoadingFrame: ^{
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            HttpManager* hMan = [[HttpManager alloc] initWithHost:host];
            HttpResponse* quitResponse = [[HttpResponse alloc] init];
            HttpRequest* quitRequest = [HttpRequest requestForResponse: quitResponse withUrlRequest:[hMan newQuitAppRequest]];
            
            // Exempt this host from discovery while handling the quit operation
            [self->_discMan pauseDiscoveryForHost:host];
            [hMan executeRequestSynchronously:quitRequest];
            if (quitResponse.statusCode == 200) {
                ServerInfoResponse* serverInfoResp = [[ServerInfoResponse alloc] init];
                [hMan executeRequestSynchronously:[HttpRequest requestForResponse:serverInfoResp withUrlRequest:[hMan newServerInfoRequest:false]
                                                                    fallbackError:401 fallbackRequest:[hMan newHttpServerInfoRequest]]];
                if (![serverInfoResp isStatusOk] || [[serverInfoResp getStringTag:@"state"] hasSuffix:@"_SERVER_BUSY"]) {
                    // On newer GFE versions, the quit request succeeds even though the app doesn't
                    // really quit if another client tries to kill your app. We'll patch the response
                    // to look like the old error in that case, so the UI behaves.
                    quitResponse.statusCode = 599;
                }
                else if ([serverInfoResp isStatusOk]) {
                    // Update the host object with this info
                    [serverInfoResp populateHost:host];
                }
            }
            [self->_discMan resumeDiscoveryForHost:host];
            
            // If it fails, display an error and stop the current operation
            if (quitResponse.statusCode != 200) {
                UIAlertController* alert = [UIAlertController alertControllerWithTitle:@"Quitting App Failed"
                                                                            message:@"Failed to quit app. If this app was started by "
                                         "another device, you'll need to quit from that device."
                                                                     preferredStyle:UIAlertControllerStyleAlert];
                [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
                dispatch_async(dispatch_get_main_queue(), ^{
                    [self updateAppsForHost:host];
                    [self hideLoadingFrame: ^{
                        [[self activeViewController] presentViewController:alert animated:YES completion:nil];
                    }];
                });
            }
            else {
                host.currentGame = @"0";
                dispatch_async(dispatch_get_main_queue(), onSuccess);
            }
        });
    }];
}

// Runs before any app action: stops fetching box art and closes the settings
// panel, which saves the settings that prepareToStreamApp: then reads.
- (void)prepareForAppAction {
    [_appManager stopRetrieving];
    
#if !TARGET_OS_TV
    if (currentPosition != FrontViewPositionLeft) {
        // This must not be animated because we need the position
        // to change (and notify our callback to save settings data)
        // before we call prepareToStreamApp.
        [[self revealViewController] revealToggleAnimated:NO];
    }
#endif
}

// The app menu's Launch, Resume and Resume Running App action: resumes
// currentApp when the host runs one, otherwise launches app.
- (void)launchOrResumeApp:(TemporaryApp*)app runningApp:(TemporaryApp*)currentApp {
    if (currentApp != nil) {
        Log(LOG_I, @"Resuming application: %@", currentApp.name);
        [self prepareToStreamApp:currentApp];
    }
    else {
        Log(LOG_I, @"Launching application: %@", app.name);
        [self prepareToStreamApp:app];
    }

    [self performSegueWithIdentifier:@"createStreamFrame" sender:nil];
}

// The app menu's Quit App and Quit Running App and Start action: quits
// currentApp, then streams app unless app is currentApp itself.
- (void)quitRunningApp:(TemporaryApp*)currentApp thenStartApp:(TemporaryApp*)app {
    [self quitRunningApp:currentApp onSuccess:^{
        // If it succeeds and we're to start streaming, segue to the stream
        if (![app.id isEqualToString:currentApp.id]) {
            [self prepareToStreamApp:app];
            [self hideLoadingFrame: ^{
                [self performSegueWithIdentifier:@"createStreamFrame" sender:nil];
            }];
        }
        else {
            // Otherwise, just hide the loading icon
            [self hideLoadingFrame:nil];
        }
    }];
}

// The app menu's Hide App and Show App action.
- (void)toggleHiddenForApp:(TemporaryApp*)app {
    app.hidden = !app.hidden;
    [self updateAppEntry:app forHost:app.host];
    
    // Don't call updateAppsForHost because that will nuke this
    // app immediately if we're not showing hidden apps.
#if !TARGET_OS_TV
    // UIAppView picks the change up itself on tvOS; the library is told.
    [self updateAppLibraryTileForApp:app];
#endif
}

// The app menu of app: which items it offers, their titles, roles and
// conditions, in order, given to addItem. Returns the message shown above
// them. currentApp is the app the host runs, or nil. appLongClicked:'s alert
// and the app library's context menu are both built from it.
- (NSString*)appMenuForApp:(TemporaryApp*)app runningApp:(TemporaryApp*)currentApp addItem:(MenuItemSink)addItem {
    BOOL isRunningApp = [app.id isEqualToString:currentApp.id];
    NSString* message;
    
    if (currentApp == nil || isRunningApp) {
        if (app.hidden) {
            message = @"Hidden";
        }
        else {
            message = @"";
        }
    }
    else {
        message = [NSString stringWithFormat:@"%@ is currently running", currentApp.name];
    }
    
    addItem(currentApp == nil ? @"Launch App" : (isRunningApp ? @"Resume App" : @"Resume Running App"), @"play.fill", NO, ^{
        [self launchOrResumeApp:app runningApp:currentApp];
    });
    
    if (currentApp != nil) {
        addItem(isRunningApp ? @"Quit App" : @"Quit Running App and Start", @"xmark.circle", YES, ^{
            [self quitRunningApp:currentApp thenStartApp:app];
        });
    }
    
    if (currentApp == nil || !isRunningApp || app.hidden) {
        addItem(app.hidden ? @"Show App" : @"Hide App", app.hidden ? @"eye" : @"eye.slash", !app.hidden, ^{
            [self toggleHiddenForApp:app];
        });
    }
    
    return message;
}

- (void)appLongClicked:(TemporaryApp *)app view:(UIView *)view {
    Log(LOG_D, @"Long clicked app: %@", app.name);
    
    [self prepareForAppAction];

    TemporaryApp* currentApp = [self findRunningApp:app.host];
    
    UIAlertController* alertController = [UIAlertController
                                          alertControllerWithTitle: app.name
                                          message:nil
                                          preferredStyle:UIAlertControllerStyleActionSheet];
    alertController.message = [self appMenuForApp:app runningApp:currentApp addItem:AlertMenuItemSink(alertController)];
    
    [alertController addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];

    // these two lines are required for iPad support of UIAlertSheet
    alertController.popoverPresentationController.sourceView = view;
    
    alertController.popoverPresentationController.sourceRect = CGRectMake(view.bounds.size.width / 2.0, view.bounds.size.height / 2.0, 1.0, 1.0); // center of the view
    [[self activeViewController] presentViewController:alertController animated:YES completion:nil];
}

- (void) appClicked:(TemporaryApp *)app view:(UIView *)view {
    Log(LOG_D, @"Clicked app: %@", app.name);
    
    [self prepareForAppAction];
    
    if ([self findRunningApp:app.host]) {
        // If there's a running app, display a menu
        [self appLongClicked:app view:view];
    } else {
        [self prepareToStreamApp:app];
        [self performSegueWithIdentifier:@"createStreamFrame" sender:nil];
    }
}

- (TemporaryApp*) findRunningApp:(TemporaryHost*)host {
    for (TemporaryApp* app in host.appList) {
        if ([app.id isEqualToString:host.currentGame]) {
            return app;
        }
    }
    return nil;
}

#if DEBUG && !TARGET_OS_TV
#pragma mark - Real-screen hook

- (BOOL)usingSampleHosts {
    return _usingSampleHosts;
}

// Called by viewDidLoad once discovery exists. Pauses discovery for the
// sample hosts, so it never polls their addresses or saves what it learns
// (mDNS still looks for real hosts, as it always does), and opens the app
// library of the host that runs an app for RealApps. Returns whether the
// hook is running.
- (BOOL)startWithSampleHosts {
    if (!_usingSampleHosts) {
        return NO;
    }
    
    NSArray<TemporaryHost*>* sampleHosts;
    @synchronized(hostList) {
        sampleHosts = [hostList allObjects];
    }
    for (TemporaryHost* host in sampleHosts) {
        [_discMan pauseDiscoveryForHost:host];
    }
    
    if ([ScreenPreview realScreenShowsApps]) {
        for (TemporaryHost* host in sampleHosts) {
            if ([self findRunningApp:host] != nil) {
                [self showAppsOfSampleHost:host];
                return YES;
            }
        }
    }
    [self updateTitle];
    [self showComputers];
    return YES;
}

// What hostClicked:view: and alreadyPaired do for a paired host with a
// cached app list, minus every request: the library shows what host holds.
- (void)showAppsOfSampleHost:(TemporaryHost*)host {
    _selectedHost = host;
    [self updateTitle];
    [self enableUpButton];
    [self updateAppsForHost:host];
}
#endif

#if !TARGET_OS_TV
#pragma mark - App library

// Both SwiftUI screens, the Computers list and the app library, live in a
// container that is the collection view's backgroundView. This controller's
// root view is the collection view, so a plain subview would sit in its
// scrolled content and move with any scroll or content inset; the background
// view is laid out to fill the visible bounds whatever the collection view
// does. The collection view has no items on iOS, so its own scrolling is
// turned off for good and its pan never competes with the screens' scroll
// views. Each screen has its own hosting controller, a child of this one so it
// gets appearance and trait changes, rather than one root view switching
// between them: each keeps its own state and delegate, and showing one hides
// the other exactly where the host list and the app grid used to swap.
- (void)setUpSwiftUIScreens {
    UIView* container = [[UIView alloc] init];
    self.collectionView.backgroundView = container;
    self.collectionView.scrollEnabled = NO;
    
    _computersState = [[ComputersState alloc] init];
    _computersController = [MoonlightUI computersViewControllerWithState:_computersState delegate:self];
    [self embedSwiftUIScreen:_computersController inView:container];
    _wakeSentHostIDs = [NSMutableSet set];
    
    _appLibraryState = [[AppLibraryState alloc] init];
    _appLibraryController = [MoonlightUI appLibraryViewControllerWithState:_appLibraryState delegate:self];
    [self embedSwiftUIScreen:_appLibraryController inView:container];
    
    _tileAnchor = [[UIView alloc] init];
    _tileAnchor.userInteractionEnabled = NO;
    [container addSubview:_tileAnchor];
}

// Adds controller's view to container, filling it and hidden until shown
- (void)embedSwiftUIScreen:(UIViewController*)controller inView:(UIView*)container {
    [self addChildViewController:controller];
    controller.view.frame = container.bounds;
    controller.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    controller.view.hidden = YES;
    [container addSubview:controller.view];
    [controller didMoveToParentViewController:self];
}

// Moves _tileAnchor over frame (window coordinates), or to the middle of the
// screen when no frame is known yet, and returns it as the view to anchor on
- (UIView*)tileAnchorAtWindowFrame:(CGRect)frame {
    UIView* container = _tileAnchor.superview;
    if (CGRectIsEmpty(frame)) {
        // Anchor at the middle rather than at a corner
        _tileAnchor.frame = CGRectMake(CGRectGetMidX(container.bounds), CGRectGetMidY(container.bounds), 1, 1);
    }
    else {
        _tileAnchor.frame = [container convertRect:frame fromView:nil];
    }
    return _tileAnchor;
}

- (BOOL)isAppLibraryShown {
    return !_appLibraryController.view.hidden;
}

// Called by updateAppsForHost: with _sortedAppList freshly built
- (void)showAppLibrary {
    TemporaryHost* host = _selectedHost;
    NSMutableArray<AppLibraryTile*>* tiles = [NSMutableArray arrayWithCapacity:_sortedAppList.count];
    for (TemporaryApp* app in _sortedAppList) {
        [tiles addObject:[self appLibraryTileForApp:app]];
    }
    _appLibraryState.hostName = host.name;
    _appLibraryState.showHiddenApps = _showHiddenApps;
    _appLibraryState.tiles = tiles;
    [self updateAppLibraryCountsForHost:host];
    [self updateAppLibraryRunningApp];
    
    if (![self isAppLibraryShown]) {
        _appLibraryController.view.hidden = NO;
        [self updateAppLibraryStreamMode];
        [self updateAppLibraryRefreshTimer];
    }
}

// Called by showHostSelectionView
- (void)hideAppLibrary {
    [_appLibraryController.view endEditing:YES];
    _appLibraryController.view.hidden = YES;
    [self updateAppLibraryRefreshTimer];
    
    // The next host starts with an empty search; drop this host's box art
    _appLibraryState.searchText = @"";
    _appLibraryState.tiles = @[];
    _appLibraryState.runningApp = nil;
}

- (AppLibraryTile*)appLibraryTileForApp:(TemporaryApp*)app {
    // The same box art cache the UIKit tiles used, and the same fallback to
    // the name when there is no art or only GameStream's blank picture
    [self updateBoxArtCacheForApp:app];
    UIImage* boxArt = [_boxArtCache objectForKey:app];
    if ([AppAssetManager isPlaceholderBoxArt:boxArt]) {
        boxArt = nil;
    }
    return [[AppLibraryTile alloc] initWithAppID:app.id name:app.name boxArt:boxArt hidden:app.hidden];
}

- (void)updateAppLibraryCountsForHost:(TemporaryHost*)host {
    NSInteger hiddenCount = 0;
    for (TemporaryApp* app in host.appList) {
        if (app.hidden) {
            hiddenCount++;
        }
    }
    _appLibraryState.visibleAppCount = host.appList.count - hiddenCount;
    _appLibraryState.hiddenAppCount = hiddenCount;
}

// Replaces app's tile in place, after its box art arrived or it was hidden or
// shown. Like the UIKit grid, the list is not filtered again, so an app that
// was just hidden stays until the next updateAppsForHost:.
- (void)updateAppLibraryTileForApp:(TemporaryApp*)app {
    if (![self isAppLibraryShown] || app.host != _selectedHost) {
        return;
    }
    
    NSMutableArray<AppLibraryTile*>* tiles = [_appLibraryState.tiles mutableCopy];
    for (NSUInteger i = 0; i < tiles.count; i++) {
        if ([tiles[i].appID isEqualToString:app.id]) {
            tiles[i] = [self appLibraryTileForApp:app];
            _appLibraryState.tiles = tiles;
            break;
        }
    }
    if ([_appLibraryState.runningApp.appID isEqualToString:app.id]) {
        _appLibraryState.runningApp = [self appLibraryTileForApp:app];
    }
    [self updateAppLibraryCountsForHost:app.host];
}

// Shows the app findRunningApp: reports, if it changed
- (void)updateAppLibraryRunningApp {
    TemporaryApp* runningApp = [self findRunningApp:_selectedHost];
    AppLibraryTile* shown = _appLibraryState.runningApp;
    if (runningApp == nil && shown == nil) {
        return;
    }
    if (runningApp != nil && [runningApp.id isEqualToString:shown.appID]) {
        return;
    }
    _appLibraryState.runningApp = runningApp != nil ? [self appLibraryTileForApp:runningApp] : nil;
}

// The resolution and frame rate the next stream would use on this display,
// from the same method prepareToStreamApp: uses
- (void)updateAppLibraryStreamMode {
    if (![self isAppLibraryShown]) {
        return;
    }
    
    _appLibraryStreamModeSize = self.view.bounds.size;
    StreamConfiguration* config = [[StreamConfiguration alloc] init];
    TemporarySettings* streamSettings = [[[DataManager alloc] init] getSettings];
    BOOL fillsDisplay = [self applyStreamModeFromSettings:streamSettings toConfig:config];
    _appLibraryState.streamWidth = config.width;
    _appLibraryState.streamHeight = config.height;
    _appLibraryState.streamFrameRate = config.frameRate;
    _appLibraryState.streamFillsDisplay = fillsDisplay;
}

// Runs the running-app check while the library is on screen
- (void)updateAppLibraryRefreshTimer {
    BOOL needed = [self isAppLibraryShown] && self.view.window != nil;
    if (needed && _appLibraryRefreshTimer == nil) {
        __weak MainFrameViewController* weakSelf = self;
        _appLibraryRefreshTimer = [NSTimer scheduledTimerWithTimeInterval:kAppLibraryRefreshInterval repeats:YES block:^(NSTimer* timer) {
            [weakSelf updateAppLibraryRunningApp];
        }];
    }
    else if (!needed && _appLibraryRefreshTimer != nil) {
        [_appLibraryRefreshTimer invalidate];
        _appLibraryRefreshTimer = nil;
    }
}

- (TemporaryApp*)selectedHostAppWithID:(NSString*)appID {
    for (TemporaryApp* app in _selectedHost.appList) {
        if ([app.id isEqualToString:appID]) {
            return app;
        }
    }
    return nil;
}

- (void)appLibraryDidTapAppWithID:(NSString*)appID frame:(CGRect)frame {
    SKIP_FOR_SAMPLE_HOSTS(_usingSampleHosts, @"tapping an app")
    TemporaryApp* app = [self selectedHostAppWithID:appID];
    if (app == nil) {
        return;
    }
    
    [self appClicked:app view:[self tileAnchorAtWindowFrame:frame]];
}

- (void)appLibraryPerformAction:(AppLibraryAction)action appID:(NSString*)appID runningAppID:(NSString*)runningAppID {
    SKIP_FOR_SAMPLE_HOSTS(_usingSampleHosts, @"a Running now action")
    TemporaryApp* app = [self selectedHostAppWithID:appID];
    TemporaryApp* currentApp = runningAppID != nil ? [self selectedHostAppWithID:runningAppID] : nil;
    if (app == nil) {
        return;
    }
    
    [self prepareForAppAction];
    switch (action) {
        case AppLibraryActionLaunchOrResume:
            [self launchOrResumeApp:app runningApp:currentApp];
            break;
        case AppLibraryActionQuit:
            if (currentApp != nil) {
                [self quitRunningApp:currentApp thenStartApp:app];
            }
            break;
    }
}

// The app menu from appMenuForApp:, as SwiftUI items. Each item first runs
// the prelude appLongClicked: runs before it shows the alert.
- (ActionMenu*)appLibraryMenuForAppID:(NSString*)appID {
    TemporaryApp* app = [self selectedHostAppWithID:appID];
    if (app == nil) {
        return nil;
    }
    
    TemporaryApp* currentApp = [self findRunningApp:app.host];
    __weak MainFrameViewController* weakSelf = self;
    return [self actionMenuWithPrelude:^{
        [weakSelf prepareForAppAction];
    } build:^NSString*(MenuItemSink addItem) {
        return [weakSelf appMenuForApp:app runningApp:currentApp addItem:addItem];
    }];
}

// Collects a menu that build gives to a MenuItemSink into an ActionMenu for a
// SwiftUI context menu. Each item runs prelude before its own action.
- (ActionMenu*)actionMenuWithPrelude:(void (^)(void))prelude build:(NSString* (^)(MenuItemSink addItem))build {
    NSMutableArray<ActionMenuItem*>* items = [NSMutableArray array];
#if DEBUG
    __weak MainFrameViewController* weakSelf = self;
#endif
    NSString* message = build(^(NSString* title, NSString* systemImage, BOOL destructive, void (^handler)(void)) {
        [items addObject:[[ActionMenuItem alloc] initWithTitle:title systemImage:systemImage destructive:destructive perform:^{
            SKIP_FOR_SAMPLE_HOSTS([weakSelf usingSampleHosts], title)
            prelude();
            handler();
        }]];
    });
    return [[ActionMenu alloc] initWithMessage:message ?: @"" items:items];
}

- (void)appLibrarySetShowHiddenApps:(BOOL)show {
    _showHiddenApps = show;
    [self updateAppsForHost:_selectedHost];
}

#pragma mark - Computers

- (BOOL)areComputersShown {
    return !_computersController.view.hidden;
}

// Called where the UIKit host list was added to the screen
- (void)showComputers {
    _computersController.view.hidden = NO;
    [self updateComputers];
    [self updateComputersRefreshTimer];
}

// Called where the UIKit host list was removed from the screen
- (void)hideComputers {
    _computersController.view.hidden = YES;
    [self updateComputersRefreshTimer];
}

// Rebuilds the cards from hostList, in updateHosts' order. Called by
// updateHosts and every kComputersRefreshInterval while the list shows.
- (void)updateComputers {
    NSArray<TemporaryHost*>* sortedHostList;
    @synchronized (hostList) {
        sortedHostList = [[hostList allObjects] sortedArrayUsingSelector:@selector(compareName:)];
    }
    NSMutableArray<ComputerCard*>* cards = [NSMutableArray arrayWithCapacity:sortedHostList.count];
    for (TemporaryHost* host in sortedHostList) {
        [cards addObject:[self computerCardForHost:host]];
    }
    if (![cards isEqualToArray:_computersState.cards]) {
        _computersState.cards = cards;
    }
    
    BOOL discovering = [_discMan isDiscovering];
    if (discovering != _computersState.discovering) {
        _computersState.discovering = discovering;
    }
}

// What a card shows of host: only what Moonlight knows about it
- (ComputerCard*)computerCardForHost:(TemporaryHost*)host {
    ComputerStatus status;
    switch (host.state) {
        case StateOnline:
            status = ComputerStatusOnline;
            break;
        case StateOffline:
            status = ComputerStatusOffline;
            break;
        default:
            status = ComputerStatusChecking;
            break;
    }
    
    // A sent wake packet is only news while the host is still offline
    if (host.state != StateOffline && host.uuid != nil) {
        [_wakeSentHostIDs removeObject:host.uuid];
    }
    ComputerWake wake;
    if (![self canWakeHost:host]) {
        wake = ComputerWakeMacUnknown;
    }
    else if (host.uuid != nil && [_wakeSentHostIDs containsObject:host.uuid]) {
        wake = ComputerWakeSent;
    }
    else {
        wake = ComputerWakeAvailable;
    }
    
    // currentGame is only current while the host answers
    TemporaryApp* runningApp = host.state == StateOnline ? [self findRunningApp:host] : nil;
    
    return [[ComputerCard alloc] initWithHostID:host.uuid ?: @""
                                           name:host.name ?: @""
                                         status:status
                                         paired:host.pairState == PairStatePaired
                                 runningAppName:runningApp.name
                                        address:host.activeAddress ?: host.localAddress ?: host.address
                                           wake:wake];
}

// Runs the host check while the list is on screen
- (void)updateComputersRefreshTimer {
    BOOL needed = [self areComputersShown] && self.view.window != nil;
    if (needed && _computersRefreshTimer == nil) {
        __weak MainFrameViewController* weakSelf = self;
        _computersRefreshTimer = [NSTimer scheduledTimerWithTimeInterval:kComputersRefreshInterval repeats:YES block:^(NSTimer* timer) {
            [weakSelf updateComputers];
        }];
    }
    else if (!needed && _computersRefreshTimer != nil) {
        [_computersRefreshTimer invalidate];
        _computersRefreshTimer = nil;
    }
}

- (TemporaryHost*)hostWithID:(NSString*)hostID {
    @synchronized (hostList) {
        for (TemporaryHost* host in hostList) {
            if ([host.uuid isEqualToString:hostID]) {
                return host;
            }
        }
    }
    return nil;
}

// An offline card sends a wake packet and then says so; tapped again, it
// sends another. With the MAC address unknown it shows the host menu's Wake
// PC alert, which says so too. Any other card does what tapping the host's
// UIKit tile did: open the library, start pairing, or (still checking) show
// the host menu.
- (void)computersDidTapHostWithID:(NSString*)hostID frame:(CGRect)frame {
    TemporaryHost* host = [self hostWithID:hostID];
    if (host == nil) {
        return;
    }
    
    if (host.state == StateOffline) {
        SKIP_FOR_SAMPLE_HOSTS(_usingSampleHosts, @"Wake-on-LAN")
        if ([self sendWakeOnLanToHost:host]) {
            [_wakeSentHostIDs addObject:host.uuid];
            [self updateComputers];
        }
        else {
            [self wakeHostShowingResult:host];
        }
        return;
    }
    
    [self hostClicked:host view:[self tileAnchorAtWindowFrame:frame]];
}

// Resume on a card: the app library's Resume path for the app host runs
- (void)computersResumeHostWithID:(NSString*)hostID {
    SKIP_FOR_SAMPLE_HOSTS(_usingSampleHosts, @"Resume")
    TemporaryHost* host = [self hostWithID:hostID];
    TemporaryApp* runningApp = [self findRunningApp:host];
    if (runningApp == nil) {
        return;
    }
    
    [self prepareForAppAction];
    [self launchOrResumeApp:runningApp runningApp:runningApp];
}

// The host menu from hostMenuForHost:, as SwiftUI items. hostLongClicked:
// runs nothing before its alert, so neither do they.
- (ActionMenu*)computersMenuForHostWithID:(NSString*)hostID {
    TemporaryHost* host = [self hostWithID:hostID];
    if (host == nil) {
        return nil;
    }
    
    // View All Apps passes it to hostClicked:view:, which only needs a view
    UIView* anchor = _tileAnchor;
    __weak MainFrameViewController* weakSelf = self;
    return [self actionMenuWithPrelude:^{
    } build:^NSString*(MenuItemSink addItem) {
        return [weakSelf hostMenuForHost:host view:anchor addItem:addItem];
    }];
}

- (void)computersAddComputer {
    [self addHostClicked];
}

- (void)computersOpenSetupHelp {
    [Utils launchUrl:troubleshootingUrl];
}

#pragma mark - Navigation bar

// The items both screens use, made once. The storyboard's Settings item is
// kept (with its target) and gets a glyph; its up button gives way to a
// back control.
- (void)setUpNavigationItems {
    _settingsItem = _settingsButton;
    _settingsItem.title = nil;
    _settingsItem.image = [UIImage systemImageNamed:@"gearshape"];
    _settingsItem.accessibilityLabel = @"Settings";
    
    _addItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"plus"]
                                                style:UIBarButtonItemStylePlain
                                               target:self
                                               action:@selector(addHostClicked)];
    _addItem.accessibilityLabel = @"Add computer";
    
    // A chevron and a word, like a system back button; this screen has no
    // navigation stack to give it one
    UIButtonConfiguration* backConfiguration = [UIButtonConfiguration plainButtonConfiguration];
    backConfiguration.title = @"Computers";
    backConfiguration.image = [UIImage systemImageNamed:@"chevron.left"
                                      withConfiguration:[UIImageSymbolConfiguration configurationWithWeight:UIImageSymbolWeightSemibold]];
    backConfiguration.imagePadding = 4;
    __weak MainFrameViewController* weakSelf = self;
    UIButton* backButton = [UIButton buttonWithConfiguration:backConfiguration primaryAction:[UIAction actionWithHandler:^(UIAction* action) {
        [weakSelf showHostSelectionView];
    }]];
    backButton.accessibilityLabel = @"Computers";
    backButton.accessibilityHint = @"Goes back to all computers";
    _backItem = [[UIBarButtonItem alloc] initWithCustomView:backButton];
    _backItem.accessibilityLabel = @"Computers";
}

// The Computers list has Add and Settings on the right; the app library has
// the way back on the left and Settings on the right
- (void)updateNavigationItems {
    if (_selectedHost != nil) {
        self.navigationItem.leftBarButtonItem = _backItem;
        self.navigationItem.rightBarButtonItems = @[_settingsItem];
    }
    else {
        self.navigationItem.leftBarButtonItem = nil;
        // The first item is the rightmost
        self.navigationItem.rightBarButtonItems = @[_settingsItem, _addItem];
    }
}

- (void)revealController:(SWRevealViewController *)revealController didMoveToPosition:(FrontViewPosition)position {
    // If we moved back to the center position, we should save the settings
    if (position == FrontViewPositionLeft) {
        [(SettingsViewController*)[revealController rearViewController] saveSettings];
        // The stream resolution the library shows may have changed with them
        [self updateAppLibraryStreamMode];
    }
    
    currentPosition = position;
}
#endif

#if TARGET_OS_TV
- (void)collectionView:(UICollectionView *)collectionView didSelectItemAtIndexPath:(NSIndexPath *)indexPath {
    [self appClicked:_sortedAppList[indexPath.row] view:nil];
}
#endif

- (void)prepareForSegue:(UIStoryboardSegue *)segue sender:(id)sender {
    if ([segue.destinationViewController isKindOfClass:[StreamFrameViewController class]]) {
        StreamFrameViewController* streamFrame = segue.destinationViewController;
        streamFrame.streamConfig = _streamConfig;
#if !TARGET_OS_TV
        streamFrame.hostName = _streamApp.host.name;
        // The same test that puts the play overlay on the app's tile
        streamFrame.resumingApp = [_streamApp.id isEqualToString:_streamApp.host.currentGame];
        // Only box art already on this device; the connecting screen fetches nothing
        UIImage* boxArt = [_boxArtCache objectForKey:_streamApp] ?: [MainFrameViewController loadBoxArtForCaching:_streamApp];
        streamFrame.boxArt = [AppAssetManager isPlaceholderBoxArt:boxArt] ? nil : boxArt;
        // The stream menu's Quit uses the same quit request as the app menu
        TemporaryApp* streamApp = _streamApp;
        __weak MainFrameViewController* weakSelf = self;
        streamFrame.quitApp = ^{
            [weakSelf quitRunningApp:streamApp onSuccess:^{
                [weakSelf hideLoadingFrame:nil];
            }];
        };
#endif
    }
}

- (void) showLoadingFrame:(void (^)(void))completion {
    [_loadingFrame showLoadingFrame:completion];
}

- (void) hideLoadingFrame:(void (^)(void))completion {
    [self enableNavigation];
    [_loadingFrame dismissLoadingFrame:completion];
}

- (void)adjustScrollViewForSafeArea:(UIScrollView*)view {
    if (@available(iOS 11.0, *)) {
        if (self.view.safeAreaInsets.left >= 20 || self.view.safeAreaInsets.right >= 20) {
            view.contentInset = UIEdgeInsetsMake(0, 20, 0, 20);
        }
    }
}

// Adjust the subviews for the safe area on the iPhone X.
- (void)viewSafeAreaInsetsDidChange {
    [super viewSafeAreaInsetsDidChange];
    
    [self adjustScrollViewForSafeArea:self.collectionView];
#if TARGET_OS_TV
    [self adjustScrollViewForSafeArea:self->hostScrollView];
#endif
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];

#if TARGET_OS_TV
    // Our view can change size, so keep the host list sized to it and lay the
    // hosts out again if it changes. The Computers list on iOS lays itself out.
    CGRect hostFrame = CGRectMake(0, self.navigationController.navigationBar.frame.origin.y + self.navigationController.navigationBar.frame.size.height, self.view.frame.size.width, self.view.frame.size.height / 2);
    if (hostScrollView != nil && !CGSizeEqualToSize(hostScrollView.frame.size, hostFrame.size)) {
        hostScrollView.frame = hostFrame;
        [self updateHosts];
    }
#endif

#if !TARGET_OS_TV
    // The display, and so a match-display resolution, can change with the size
    if (!CGSizeEqualToSize(_appLibraryStreamModeSize, self.view.bounds.size)) {
        [self updateAppLibraryStreamMode];
    }
#endif
}

- (void)viewDidLoad
{
    [super viewDidLoad];
        
#if !TARGET_OS_TV
    // Set the side bar button action. When it's tapped, it'll show the sidebar.
    [_settingsButton setTarget:self.revealViewController];
    [_settingsButton setAction:@selector(revealToggle:)];
    
    // Add, Settings and the way back to the computers; disableUpButton puts
    // the Computers list's items on the bar
    [self setUpNavigationItems];
    [self disableUpButton];
    
    // Set the gesture
    [self.view addGestureRecognizer:self.revealViewController.panGestureRecognizer];
    
    // Get callbacks associated with the viewController
    [self.revealViewController setDelegate:self];
    
    // Disable bounce-back on reveal VC otherwise the settings will snap closed
    // if the user drags all the way off the screen opposite the settings pane.
    self.revealViewController.bounceBackOnOverdraw = NO;

    // The storyboards draw the bar light grey; the SwiftUI screens below it are
    // dark, as is the bar in the mockups
    [MoonlightUI styleNavigationBar:self.navigationController.navigationBar];
    
    // The navigation bar can sit below a reserved area at the top of the screen even
    // with the status bar hidden (like on iPhone Duo), so fill that area with the bar
    // color instead of leaving a band of another color above the bar.
    self.navigationController.view.backgroundColor = self.navigationController.navigationBar.barTintColor;
#else
    // The settings button will direct the user into the Settings app on tvOS
    [_settingsButton setTarget:self];
    [_settingsButton setAction:@selector(openTvSettings:)];
    
    // Restore focus on the selected app on view controller pop navigation
    self.restoresFocusAfterTransition = NO;
    self.collectionView.remembersLastFocusedIndexPath = YES;
    
    _menuRecognizer = [[UITapGestureRecognizer alloc] init];
    [_menuRecognizer addTarget:self action: @selector(showHostSelectionView)];
    _menuRecognizer.allowedPressTypes = [[NSArray alloc] initWithObjects:[NSNumber numberWithLong:UIPressTypeMenu], nil];
    
    self.navigationController.navigationBar.titleTextAttributes = [NSDictionary dictionaryWithObject:[UIColor whiteColor] forKey:NSForegroundColorAttributeName];
#endif
    
    _loadingFrame = [self.storyboard instantiateViewControllerWithIdentifier:@"loadingFrame"];
    
    // Set the current position to the center
    currentPosition = FrontViewPositionLeft;
    
    // Set up crypto
    [CryptoManager generateKeyPairUsingSSL];
    _uniqueId = [IdManager getUniqueId];
    _clientCert = [CryptoManager readCertFromFile];

    _appManager = [[AppAssetManager alloc] initWithCallback:self];
    _opQueue = [[NSOperationQueue alloc] init];
    
    // Only initialize the host picker list once
    if (hostList == nil) {
        hostList = [[NSMutableSet alloc] init];
    }
    
    _boxArtCache = [[NSCache alloc] init];
        
#if TARGET_OS_TV
    hostScrollView = [[ComputerScrollView alloc] init];
    hostScrollView.frame = CGRectMake(0, self.navigationController.navigationBar.frame.origin.y + self.navigationController.navigationBar.frame.size.height, self.view.frame.size.width, self.view.frame.size.height / 2);
    [hostScrollView setShowsHorizontalScrollIndicator:NO];
    hostScrollView.delaysContentTouches = NO;
#endif
    
    self.collectionView.delaysContentTouches = NO;
    self.collectionView.allowsMultipleSelection = NO;
#if !TARGET_OS_TV
    self.collectionView.multipleTouchEnabled = NO;
#else
    // This is the only way to get long press events on a UICollectionViewCell :(
    UILongPressGestureRecognizer* cellLongPress = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleCollectionViewLongPress:)];
    cellLongPress.delaysTouchesBegan = YES;
    [self.collectionView addGestureRecognizer:cellLongPress];
#endif
    
#if !TARGET_OS_TV
    [self setUpSwiftUIScreens];
#endif
    
    [self retrieveSavedHosts];
    _discMan = [[DiscoveryManager alloc] initWithHosts:[hostList allObjects] andCallback:self];
    
#if DEBUG && !TARGET_OS_TV
    if ([self startWithSampleHosts]) {
        return;
    }
#endif
        
    if ([hostList count] == 1) {
        [self hostClicked:[hostList anyObject] view:nil];
    }
    else {
        [self updateTitle];
#if TARGET_OS_TV
        [self.view addSubview:hostScrollView];
#else
        [self showComputers];
#endif
    }
}

#if TARGET_OS_TV
-(void)handleCollectionViewLongPress:(UILongPressGestureRecognizer *)gestureRecognizer
{
    // FIXME: Something is delaying touches so we only get to the Begin state
    // before we actually want to signal the long press.
    if (gestureRecognizer.state != UIGestureRecognizerStateBegan) {
        return;
    }
    
    CGPoint point = [gestureRecognizer locationInView:self.collectionView];
    NSIndexPath *indexPath = [self.collectionView indexPathForItemAtPoint:point];
    if (indexPath != nil) {
        [self appLongClicked:_sortedAppList[indexPath.row] view:nil];
    }
}

- (void)openTvSettings:(id)sender
{
    [[UIApplication sharedApplication] openURL:[NSURL URLWithString:UIApplicationOpenSettingsURLString] options:@{} completionHandler:nil];
}
#endif

-(void)beginForegroundRefresh
{
    if (!_background) {
        // This will kick off box art caching
        [self updateHosts];
        
        // Reset state first so we can rediscover hosts that were deleted before
        [_discMan resetDiscoveryState];
        [_discMan startDiscovery];
        
        // This will refresh the applist when a paired host is selected
        if (_selectedHost != nil && _selectedHost.pairState == PairStatePaired) {
            [self hostClicked:_selectedHost view:nil];
        }
    }
}

-(void)handlePendingShortcutAction
{
    // Check if we have a pending shortcut action
    AppDelegate* delegate = (AppDelegate*)[UIApplication sharedApplication].delegate;
    if (delegate.pcUuidToLoad != nil) {
        // Find the host it corresponds to
        TemporaryHost* matchingHost = nil;
        for (TemporaryHost* host in hostList) {
            if ([host.uuid isEqualToString:delegate.pcUuidToLoad]) {
                matchingHost = host;
                break;
            }
        }
        
        // Clear the pending shortcut action
        delegate.pcUuidToLoad = nil;
        
        // Complete the request
        if (delegate.shortcutCompletionHandler != nil) {
            delegate.shortcutCompletionHandler(matchingHost != nil);
            delegate.shortcutCompletionHandler = nil;
        }
        
        if (matchingHost != nil && _selectedHost != matchingHost) {
            // Navigate to the host page
            [self hostClicked:matchingHost view:nil];
        }
    }
}

-(void)handleReturnToForeground
{
    _background = NO;
    
    [self beginForegroundRefresh];
    
    // Check for a pending shortcut action when returning to foreground
    [self handlePendingShortcutAction];
}

-(void)handleEnterBackground
{
    _background = YES;
    
    [_discMan stopDiscovery];
}

- (void)viewDidAppear:(BOOL)animated
{
    [super viewDidAppear:animated];
    
#if !TARGET_OS_TV
    [[self revealViewController] setPrimaryViewController:self];
#endif
    
    [self.navigationController setNavigationBarHidden:NO animated:YES];
    
    // Hide 1px border line
    UIImage* fakeImage = [[UIImage alloc] init];
    [self.navigationController.navigationBar setShadowImage:fakeImage];
    [self.navigationController.navigationBar setBackgroundImage:fakeImage forBarPosition:UIBarPositionAny barMetrics:UIBarMetricsDefault];
    
    // Check for a pending shortcut action when appearing
    [self handlePendingShortcutAction];
    
#if DEBUG && !TARGET_OS_TV
    // -MoonlightUIPreview <Screen> shows a SwiftUI screen with sample data
    [ScreenPreview presentIfRequestedInScene:self.view.window.windowScene];
#endif
    
#if !TARGET_OS_TV
    // The window, and so the display a match-display resolution follows, is
    // known now
    [self updateAppLibraryStreamMode];
    [self updateAppLibraryRefreshTimer];
    [self updateComputersRefreshTimer];
#endif
    
    [[NSNotificationCenter defaultCenter] addObserver: self
                                             selector: @selector(handleReturnToForeground)
                                                 name: UIApplicationDidBecomeActiveNotification
                                               object: nil];
    
    [[NSNotificationCenter defaultCenter] addObserver: self
                                             selector: @selector(handleEnterBackground)
                                                 name: UIApplicationWillResignActiveNotification
                                               object: nil];
}

- (void)viewWillAppear:(BOOL)animated
{
    [super viewWillAppear:animated];
    
    // We can get here on home press while streaming
    // since the stream view segues to us just before
    // entering the background. We can't check the app
    // state here (since it's in transition), so we have
    // to use this function that will use our internal
    // state here to determine whether we're foreground.
    //
    // Note that this is neccessary here as we may enter
    // this view via an error dialog from the stream
    // view, so we won't get a return to active notification
    // for that which would normally fire beginForegroundRefresh.
    [self beginForegroundRefresh];
}

- (void)viewDidDisappear:(BOOL)animated
{
    [super viewDidDisappear:animated];
    
    // when discovery stops, we must create a new instance because
    // you cannot restart an NSOperation when it is finished
    [_discMan stopDiscovery];
    
    // Purge the box art cache
    [_boxArtCache removeAllObjects];
    
#if !TARGET_OS_TV
    // Stops the running-app and host checks while we're off screen
    [self updateAppLibraryRefreshTimer];
    [self updateComputersRefreshTimer];
#endif
    
    // Remove our lifetime observers to avoid triggering them
    // while streaming
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void) retrieveSavedHosts {
#if DEBUG && !TARGET_OS_TV
    NSArray<TemporaryHost*>* sampleHosts = [ScreenPreview realScreenSampleHosts];
    if (sampleHosts != nil) {
        // The real-screen hook: sample hosts in memory instead of the saved ones
        _usingSampleHosts = YES;
        @synchronized(hostList) {
            [hostList addObjectsFromArray:sampleHosts];
        }
        return;
    }
#endif
    DataManager* dataMan = [[DataManager alloc] init];
    NSArray* hosts = [dataMan getHosts];
    @synchronized(hostList) {
        [hostList addObjectsFromArray:hosts];
        
        // Initialize the non-persistent host state
        for (TemporaryHost* host in hostList) {
            if (host.activeAddress == nil) {
                host.activeAddress = host.localAddress;
            }
            if (host.activeAddress == nil) {
                host.activeAddress = host.externalAddress;
            }
            if (host.activeAddress == nil) {
                host.activeAddress = host.address;
            }
            if (host.activeAddress == nil) {
                host.activeAddress = host.ipv6Address;
            }
        }
    }
}

- (void) updateAllHosts:(NSArray *)hosts {
    // We must copy the array here because it could be modified
    // before our main thread dispatch happens.
    NSArray* hostsCopy = [NSArray arrayWithArray:hosts];
    dispatch_async(dispatch_get_main_queue(), ^{
        Log(LOG_D, @"New host list:");
        for (TemporaryHost* host in hostsCopy) {
            Log(LOG_D, @"Host: \n{\n\t name:%@ \n\t address:%@ \n\t localAddress:%@ \n\t externalAddress:%@ \n\t ipv6Address:%@ \n\t uuid:%@ \n\t mac:%@ \n\t pairState:%d \n\t online:%d \n\t activeAddress:%@ \n}", host.name, host.address, host.localAddress, host.externalAddress, host.ipv6Address, host.uuid, host.mac, host.pairState, host.state, host.activeAddress);
        }
        @synchronized(hostList) {
            [hostList removeAllObjects];
            [hostList addObjectsFromArray:hostsCopy];
        }
        [self updateHosts];
    });
}

- (void)updateHostShortcuts {
#if !TARGET_OS_TV
#if DEBUG
    if (_usingSampleHosts) {
        // iOS keeps shortcut items across launches; sample hosts must not
        // reach the Home Screen
        return;
    }
#endif
    NSMutableArray* quickActions = [[NSMutableArray alloc] init];
    
    @synchronized (hostList) {
        for (TemporaryHost* host in hostList) {
            // Pair state may be unknown if we haven't polled it yet, but the app list
            // count will persist from paired PCs
            if ([host.appList count] > 0) {
                UIApplicationShortcutItem* shortcut = [[UIApplicationShortcutItem alloc]
                                                       initWithType:@"PC"
                                                       localizedTitle:host.name
                                                       localizedSubtitle:nil
                                                       icon:[UIApplicationShortcutIcon iconWithType:UIApplicationShortcutIconTypePlay]
                                                       userInfo:[NSDictionary dictionaryWithObject:host.uuid forKey:@"UUID"]];
                [quickActions addObject: shortcut];
            }
        }
    }
    
    [UIApplication sharedApplication].shortcutItems = quickActions;
#endif
}

- (void)updateHosts {
    Log(LOG_I, @"Updating hosts...");
#if TARGET_OS_TV
    [[hostScrollView subviews] makeObjectsPerformSelector:@selector(removeFromSuperview)];
    UIComputerView* addComp = [[UIComputerView alloc] initForAddWithCallback:self];
    UIComputerView* compView;
    float prevEdge = -1;
#endif
    @synchronized (hostList) {
        // Sort the host list in alphabetical order
        NSArray* sortedHostList = [[hostList allObjects] sortedArrayUsingSelector:@selector(compareName:)];
        for (TemporaryHost* comp in sortedHostList) {
#if TARGET_OS_TV
            compView = [[UIComputerView alloc] initWithComputer:comp andCallback:self];
            compView.center = CGPointMake([self getCompViewX:compView addComp:addComp prevEdge:prevEdge], hostScrollView.frame.size.height / 2);
            prevEdge = compView.frame.origin.x + compView.frame.size.width;
            [hostScrollView addSubview:compView];
#endif
            
            // Start jobs to decode the box art in advance
            for (TemporaryApp* app in comp.appList) {
                dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
                    [self updateBoxArtCacheForApp:app];
                });
            }
        }
    }
    
    // Create or delete host shortcuts as needed
    [self updateHostShortcuts];
    
    // Update the title in case we now have a PC
    [self updateTitle];
    
#if TARGET_OS_TV
    prevEdge = [self getCompViewX:addComp addComp:addComp prevEdge:prevEdge];
    addComp.center = CGPointMake(prevEdge, hostScrollView.frame.size.height / 2);
    
    [hostScrollView addSubview:addComp];
    [hostScrollView setContentSize:CGSizeMake(prevEdge + addComp.frame.size.width, hostScrollView.frame.size.height)];
#else
    [self updateComputers];
#endif
}

#if TARGET_OS_TV
- (float) getCompViewX:(UIComputerView*)comp addComp:(UIComputerView*)addComp prevEdge:(float)prevEdge {
    float padding = 100;
    
    if (prevEdge == -1) {
        return hostScrollView.frame.origin.x + comp.frame.size.width / 2 + padding;
    } else {
        return prevEdge + comp.frame.size.width / 2 + padding;
    }
}
#endif

// This function forces immediate decoding of the UIImage, rather
// than the default lazy decoding that results in janky scrolling.
+ (UIImage*) loadBoxArtForCaching:(TemporaryApp*)app {
    UIImage* boxArt;
    
    NSData* imageData = [NSData dataWithContentsOfFile:[AppAssetManager boxArtPathForApp:app]];
    if (imageData == nil) {
        // No box art on disk
        return nil;
    }
    
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)imageData, NULL);
    CGImageRef cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil);
    
    size_t width = CGImageGetWidth(cgImage);
    size_t height = CGImageGetHeight(cgImage);
    
    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
    CGContextRef imageContext =  CGBitmapContextCreate(NULL, width, height, 8, width * 4, colorSpace,
                                                       kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(colorSpace);

    CGContextDrawImage(imageContext, CGRectMake(0, 0, width, height), cgImage);
    
    CGImageRef outputImage = CGBitmapContextCreateImage(imageContext);

    boxArt = [UIImage imageWithCGImage:outputImage];
    
    CGImageRelease(outputImage);
    CGContextRelease(imageContext);
    
    CGImageRelease(cgImage);
    CFRelease(source);
    
    return boxArt;
}

- (void) updateBoxArtCacheForApp:(TemporaryApp*)app {
    if ([_boxArtCache objectForKey:app] == nil) {
        UIImage* image = [MainFrameViewController loadBoxArtForCaching:app];
        if (image != nil) {
            // Add the image to our cache if it was present
            [_boxArtCache setObject:image forKey:app];
        }
    }
}

- (void) updateAppsForHost:(TemporaryHost*)host {
    if (host != _selectedHost) {
        Log(LOG_W, @"Mismatched host during app update");
        return;
    }
    
    _sortedAppList = [host.appList allObjects];
    _sortedAppList = [_sortedAppList sortedArrayUsingSelector:@selector(compareName:)];
    
    if (!_showHiddenApps) {
        NSMutableArray* visibleAppList = [NSMutableArray array];
        for (TemporaryApp* app in _sortedAppList) {
            if (!app.hidden) {
                [visibleAppList addObject:app];
            }
        }
        _sortedAppList = visibleAppList;
    }
    
#if TARGET_OS_TV
    [hostScrollView removeFromSuperview];
#else
    [self hideComputers];
#endif
    [self.collectionView reloadData];
#if !TARGET_OS_TV
    [self showAppLibrary];
#endif
}

- (UICollectionViewCell *)collectionView:(UICollectionView *)collectionView cellForItemAtIndexPath:(NSIndexPath *)indexPath {
    // Only tvOS has app cells; the app library shows the apps on iOS
    UICollectionViewCell* cell = [collectionView dequeueReusableCellWithReuseIdentifier:@"AppCell" forIndexPath:indexPath];
    
    TemporaryApp* app = _sortedAppList[indexPath.row];
    UIAppView* appView = [[UIAppView alloc] initWithApp:app cache:_boxArtCache andCallback:self];
    
    if (appView.bounds.size.width > 10.0) {
        CGFloat scale = cell.bounds.size.width / appView.bounds.size.width;
        [appView setCenter:CGPointMake(appView.bounds.size.width / 2 * scale, appView.bounds.size.height / 2 * scale)];
        appView.transform = CGAffineTransformMakeScale(scale, scale);
    }
    
    [cell.subviews.firstObject removeFromSuperview]; // Remove a view that was previously added
    [cell addSubview:appView];
    
    // Shadow opacity is controlled inside UIAppView based on whether the app
    // is hidden or not during the update cycle.
    UIBezierPath *shadowPath = [UIBezierPath bezierPathWithRect:cell.bounds];
    cell.layer.masksToBounds = NO;
    cell.layer.shadowColor = [UIColor blackColor].CGColor;
    cell.layer.shadowOffset = CGSizeMake(1.0f, 5.0f);
    cell.layer.shadowPath = shadowPath.CGPath;

    return cell;
}

- (NSInteger)numberOfSectionsInCollectionView:(UICollectionView *)collectionView {
    return 1; // App collection only
}

- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section {
#if !TARGET_OS_TV
    // The app library shows the apps on iOS
    return 0;
#else
    if (_selectedHost != nil && _sortedAppList != nil) {
        return _sortedAppList.count;
    }
    else {
        return 0;
    }
#endif
}

- (void)didReceiveMemoryWarning
{
    [super didReceiveMemoryWarning];
    
    // Purge the box art cache on low memory
    [_boxArtCache removeAllObjects];
}

- (void)touchesBegan:(NSSet *)touches withEvent:(UIEvent *)event {
    [self.view endEditing:YES];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    return YES;
}

#if !TARGET_OS_TV
- (BOOL)shouldAutorotate {
    return YES;
}
#endif

- (void) disableNavigation {
    [self setNavigationItemsEnabled:NO];
}

- (void) enableNavigation {
    [self setNavigationItemsEnabled:YES];
}

// Every bar item, since the Computers list has two on the right, and the
// control inside a custom-view item, which the item's own flag leaves alone
- (void)setNavigationItemsEnabled:(BOOL)enabled {
    UINavigationItem* topItem = self.navigationController.navigationBar.topItem;
    NSMutableArray<UIBarButtonItem*>* items = [NSMutableArray array];
    [items addObjectsFromArray:topItem.leftBarButtonItems ?: @[]];
    [items addObjectsFromArray:topItem.rightBarButtonItems ?: @[]];
    for (UIBarButtonItem* item in items) {
        item.enabled = enabled;
        if ([item.customView isKindOfClass:[UIControl class]]) {
            ((UIControl*)item.customView).enabled = enabled;
        }
    }
}

#if TARGET_OS_TV
- (BOOL)canBecomeFocused {
    return YES;
}
#endif

- (void)didUpdateFocusInContext:(UIFocusUpdateContext *)context withAnimationCoordinator:(UIFocusAnimationCoordinator *)coordinator {
    
#if !TARGET_OS_TV
    if (context.nextFocusedView != nil) {
        [context.nextFocusedView setAlpha:0.8];
    }
    [context.previouslyFocusedView setAlpha:1.0];
#endif
}

@end
