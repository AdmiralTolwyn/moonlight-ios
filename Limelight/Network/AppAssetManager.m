//
//  AppManager.m
//  Moonlight
//
//  Created by Diego Waxemberg on 10/25/14.
//  Copyright (c) 2014 Moonlight Stream. All rights reserved.
//

#import "AppAssetManager.h"
#import "CryptoManager.h"
#import "Utils.h"
#import "HttpResponse.h"
#import "AppAssetRetriever.h"

@implementation AppAssetManager {
    NSOperationQueue* _opQueue;
    id<AppAssetCallback> _callback;
}

static const int MAX_REQUEST_COUNT = 4;

+ (NSString*) boxArtPathForApp:(TemporaryApp*)app {
    NSArray *paths = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
    NSString *filePath = [paths objectAtIndex:0];
    
    // Keep app assets separate by host UUID
    filePath = [filePath stringByAppendingPathComponent:app.host.uuid];
    
    // Use the app ID as the file name
    filePath = [filePath stringByAppendingPathComponent:app.id];
    
    // Add a png extension
    filePath = [filePath stringByAppendingPathExtension:@"png"];
    
    return filePath;
}

+ (BOOL) isPlaceholderBoxArt:(UIImage*)image {
    // These image sizes might be the blank image received from GameStream.
    // TODO: Improve no-app image detection
    return (image.size.width == 130.f && image.size.height == 180.f) || // GFE 2.0
           (image.size.width == 628.f && image.size.height == 888.f);   // GFE 3.0
}

- (id) initWithCallback:(id<AppAssetCallback>)callback {
    self = [super init];
    _callback = callback;
    _opQueue = [[NSOperationQueue alloc] init];
    [_opQueue setMaxConcurrentOperationCount:MAX_REQUEST_COUNT];
    
    return self;
}

- (void) retrieveAssetsFromHost:(TemporaryHost*)host {
    for (TemporaryApp* app in host.appList) {
        if (![[NSFileManager defaultManager] fileExistsAtPath:[AppAssetManager boxArtPathForApp:app]]) {
            AppAssetRetriever* retriever = [[AppAssetRetriever alloc] init];
            retriever.app = app;
            retriever.host = host;
            retriever.callback = _callback;
            
            [_opQueue addOperation:retriever];
        }
    }
}

- (void) stopRetrieving {
    [_opQueue cancelAllOperations];
}

- (void) sendCallBackForApp:(TemporaryApp*)app {
    [_callback receivedAssetForApp:app];
}

@end
