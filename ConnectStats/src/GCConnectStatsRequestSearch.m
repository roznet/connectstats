//  MIT License
//
//  Created on 28/05/2019 for ConnectStats
//
//  Copyright (c) 2019 Brice Rosenzweig
//
//  Permission is hereby granted, free of charge, to any person obtaining a copy
//  of this software and associated documentation files (the "Software"), to deal
//  in the Software without restriction, including without limitation the rights
//  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
//  copies of the Software, and to permit persons to whom the Software is
//  furnished to do so, subject to the following conditions:
//
//  The above copyright notice and this permission notice shall be included in all
//  copies or substantial portions of the Software.
//
//  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
//  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
//  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
//  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
//  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
//  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
//  SOFTWARE.
//



#import "GCConnectStatsRequestSearch.h"
#import "GCWebUrl.h"
#import "GCAppGlobal.h"
#import "ConnectStats-Swift.h"
#import "GCConnectStatsSearchJsonParser.h"
#import "GCActivitiesOrganizerListRegister.h"
#import "GCService.h"
#import "GCActivity.h"

static const NSUInteger kActivityRequestCount = 20;
/// Server maximum for `after_activity_id` requests
static const NSUInteger kCursorRequestCount = 100;

@interface GCConnectStatsRequestSearch ()

@property (nonatomic,assign) BOOL reloadAll;
@property (nonatomic,assign) NSUInteger start;

@property (nonatomic,retain) NSDate * lastFoundDate;
@property (nonatomic,assign) BOOL searchMore;

/// true: `after_activity_id` request (sync cursor), false: offset paging (`start`)
@property (nonatomic,assign) BOOL cursorMode;
@property (nonatomic,assign) NSInteger afterActivityId;
/// The answer carried `paging.max_activity_id`: the server supports the cursor
@property (nonatomic,assign) BOOL cursorSupported;
/// `paging.max_activity_id` of the answer, the next `after_activity_id`
@property (nonatomic,assign) NSInteger nextCursor;
@end

@implementation GCConnectStatsRequestSearch

+(GCConnectStatsRequestSearch*)requestWithStart:(NSUInteger)aStart mode:(BOOL)aMode andNavigationController:(UINavigationController*)nav{
    GCConnectStatsRequestSearch * rv = RZReturnAutorelease([[GCConnectStatsRequestSearch alloc] init]);
    if( rv ){
        rv.start = aStart;
        rv.reloadAll = aMode;
        rv.stage = gcRequestStageDownload;
        rv.status = GCWebStatusOK;
        rv.lastFoundDate = [NSDate date];
        rv.navigationController = nav;
    }
    return rv;
}

-(GCConnectStatsRequestSearch*)initNextWith:(GCConnectStatsRequestSearch*)current{
    self = [super initNextWith:current];
    if (self) {
        self.reloadAll = current.reloadAll;
        self.lastFoundDate = current.lastFoundDate;
        self.cursorMode = current.cursorMode;
        self.afterActivityId = current.afterActivityId;
        self.stage = gcRequestStageDownload;
        self.status = GCWebStatusOK;
        // If we had navigation controller, we tried to login first, next will
        // start at same point, else go further
        if( current.navigationController ){
            self.start = current.start;
        }else{
            self.start = current.start + kActivityRequestCount;
        }
        // Next is always without navigationController, only first one in the chain can have it
        self.navigationController = nil;
    }
    return self;
}

/// The cursor request that follows current: after `after`, never with a navigation controller
-(GCConnectStatsRequestSearch*)initCursorNextWith:(GCConnectStatsRequestSearch*)current after:(NSInteger)after{
    self = [self initNextWith:current];
    if( self ){
        self.cursorMode = true;
        self.afterActivityId = after;
        self.start = 0;
    }
    return self;
}

-(void)dealloc{
    [_lastFoundDate release];
    [super dealloc];
}

-(NSString*)debugDescription{
    NSString * info = self.start == 0 ? @"first" : [NSString stringWithFormat:@"%@[%@]", [self.lastFoundDate YYYYMMDD], @(self.start)];
    if( self.cursorMode ){
        info = [NSString stringWithFormat:@"after %@", @(self.afterActivityId)];
    }
    
    if(self.reloadAll){
        info = [NSString stringWithFormat:@"%@/all", info];
    }
    
    return [NSString stringWithFormat:@"<%@: %@ %@>",
            NSStringFromClass([self class]),
            info,
            [self.urlDescription truncateIfLongerThan:192 ellipsis:@"..."]];
}

-(NSString*)description{
    return [NSString stringWithFormat:NSLocalizedString(@"Downloading ConnectStats History... %@",@"Request Description"),[self.lastFoundDate dateFormatFromToday]];
}
-(NSString*)url{
    return nil;
}
-(NSString*)urlDescription{
    return GCWebConnectStatsSearch([GCAppGlobal webConnectsStatsConfig]);
}
-(NSURLRequest*)preparedUrlRequest{
    if( [self isSignedIn] ){
        self.navigationController = nil;
    }
    
    if (self.navigationController) {
        return nil;
    }else{
        NSString * path = GCWebConnectStatsSearch([GCAppGlobal webConnectsStatsConfig]);
        NSDictionary *parameters = nil;
        if( self.cursorMode ){
            parameters = @{
                @"token_id" : @(self.tokenId),
                @"after_activity_id" : @(self.afterActivityId),
                @"limit" : @(kCursorRequestCount),
            };
        }else{
            parameters = @{
                @"token_id" : @(self.tokenId),
                @"start" : @(self.start),
                @"limit" : @(kActivityRequestCount),
            };
        }
        
        return [self preparedUrlRequest:path params:parameters];
    }
}

-(NSString*)searchFileNameForPage:(int)page{
    return  [NSString stringWithFormat:@"last_connectstats_search_%d.json", page];
}

-(void)process{
    if (![self isSignedIn]) {
        dispatch_async(dispatch_get_main_queue(),^(){
            [self processNewStage];
            [self signIn];
        });
        
    }else{
#if TARGET_IPHONE_SIMULATOR
        NSError * e;
        NSString * fname = self.cursorMode ? @"last_connectstats_search_cursor.json" : [self searchFileNameForPage:(int)_start];
        if(![self.theString writeToFile:[RZFileOrganizer writeableFilePath:fname] atomically:true encoding:kRequestDebugFileEncoding error:&e]){
            RZLog(RZLogError, @"Failed to save %@. %@", fname, e.localizedDescription);
        }
#endif
        self.stage = gcRequestStageParsing;
        dispatch_async(dispatch_get_main_queue(), ^(){
            [self processNewStage];
        });
        dispatch_async([GCAppGlobal worker],^(){
            [self processParse];
        });
    }
}

-(void)addActivitiesFromParser:(GCConnectStatsSearchJsonParser*)parser
                   toOrganizer:(GCActivitiesOrganizer*)organizer{
    self.cursorSupported = parser.cursorSupported;
    self.nextCursor = parser.maxActivityId.integerValue;

    if( self.cursorMode ){
        // Ordered by server id, not by date: an old activity that arrived late comes
        // in here. Not first, and no delete check, which needs date order.
        GCActivitiesOrganizerListRegister * listRegister = [GCActivitiesOrganizerListRegister activitiesOrganizerListRegister:parser.activities from:[GCService service:gcServiceConnectStats] isFirst:NO];
        listRegister.detectDeletes = false;
        [listRegister addToOrganizer:organizer];
        // more, and only if the cursor moved: never ask the same page twice
        self.searchMore = self.cursorSupported && parser.more && self.nextCursor > self.afterActivityId;
        return;
    }

    GCActivitiesOrganizerListRegister * listRegister = [GCActivitiesOrganizerListRegister activitiesOrganizerListRegister:parser.activities from:[GCService service:gcServiceConnectStats] isFirst:(self.start==0)];
    listRegister.earlierActivityId = [GCAccountDeletion earlierActivityId];
    [listRegister addToOrganizer:organizer];

    NSDate * newDate = parser.activities.lastObject.date;
    if(newDate){
        self.lastFoundDate = newDate;
    }
    self.searchMore = [listRegister shouldSearchForMoreWith:kActivityRequestCount reloadAll:self.reloadAll];
}

-(void)processParse{
    if ([self checkNoErrors]) {
        NSData * data = [self.theString dataUsingEncoding:self.encoding];
        if( data ){
            GCConnectStatsSearchJsonParser * parser = [[[GCConnectStatsSearchJsonParser alloc] initWithData:data] autorelease];
            if (parser.success) {
                GCActivitiesOrganizer * organizer = [GCAppGlobal organizer];
                
                [[GCAppGlobal profile] serviceSuccess:gcServiceConnectStats set:true];
                self.stage = gcRequestStageSaving;
                dispatch_async(dispatch_get_main_queue(), ^(){
                    [self processNewStage];
                });

                [self addActivitiesFromParser:parser toOrganizer:organizer];
                [self recordHistoryPermissionNeeded:parser.historyPermissionNeeded];
                if( self.cursorMode ){
                    // Store the cursor once its page is registered. A server without the
                    // cursor (rolled back) clears it: the next sync seeds it again.
                    NSInteger cursor = self.cursorSupported ? self.nextCursor : 0;
                    dispatch_async(dispatch_get_main_queue(), ^(){
                        [[GCAppGlobal profile] serviceCursor:gcServiceConnectStats set:cursor];
                        [GCAppGlobal saveSettings];
                    });
                }
            }
            else{
                self.status = GCWebStatusParsingFailed;
                if( self.cursorMode ){
                    // The cursor is not stored: the next sync asks again from this one
                    RZLog(RZLogWarning, @"ConnectStats cursor page after %@ failed to parse", @(self.afterActivityId));
                }
                NSError * e = nil;
                NSString * fname = self.cursorMode ? @"error_last_search_cs_cursor.json" : [NSString stringWithFormat:@"error_last_search_cs_%d.json", (int)_start];
                if(![self.theString writeToFile:[RZFileOrganizer writeableFilePath:fname] atomically:true encoding:self.encoding error:&e]){
                    RZLog(RZLogError, @"Failed to save %@. %@", fname, e.localizedDescription);
                }
            }
        }
    }
    
    [self processDone];
}

+(NSInteger)cursorSeedForOrganizer:(GCActivitiesOrganizer*)organizer{
    GCService * service = [GCService service:gcServiceConnectStats];
    NSInteger rv = 0;
    for (GCActivity * act in organizer.activities) {
        if( [GCService serviceForActivityId:act.activityId].service == gcServiceConnectStats ){
            NSInteger serverId = [[service serviceIdFromActivityId:act.activityId] integerValue];
            if( serverId > rv ){
                rv = serverId;
            }
        }
    }
    return rv;
}

/// The first cursor request of a sync: after the stored cursor, or the seed when none
-(GCConnectStatsRequestSearch*)firstCursorRequest{
    NSInteger after = [[GCAppGlobal profile] serviceCursor:gcServiceConnectStats];
    if( after <= 0 ){
        after = [GCConnectStatsRequestSearch cursorSeedForOrganizer:[GCAppGlobal organizer]];
        RZLog(RZLogInfo, @"ConnectStats cursor seeded at %@", @(after));
    }
    return [[[GCConnectStatsRequestSearch alloc] initCursorNextWith:self after:after] autorelease];
}

-(id<GCWebRequest>)nextReq{
    // later check logic to see if reach existing.
    if( self.navigationController ){
        return [[[GCConnectStatsRequestSearch alloc] initNextWith:self] autorelease];
    }else if( self.cursorMode ){
        if( self.searchMore ){
            return [[[GCConnectStatsRequestSearch alloc] initCursorNextWith:self after:self.nextCursor] autorelease];
        }
    }else{
        // A sync starts with one offset page, newest first: it detects activities
        // deleted on the server and downloads tracks of the newest. Then, if the server
        // supports it, everything new comes by cursor, whatever its date. A full reload
        // keeps walking the offset pages to the end first.
        if( self.cursorSupported && !self.reloadAll ){
            return [self firstCursorRequest];
        }
        if( self.searchMore ){
            if( self.reloadAll ){
                dispatch_async(dispatch_get_main_queue(), ^(){
                    [[GCAppGlobal profile] serviceAnchor:gcServiceConnectStats set:self.start];
                    [GCAppGlobal saveSettings];
                });
            }
            
            GCWebValidateNextSearch validate = [GCAppGlobal web].validateNextSearch;
            if( validate ){
                if( ! validate( self.lastFoundDate, self.start)){
                    return nil;
                }
            }
            
            return [[[GCConnectStatsRequestSearch alloc] initNextWith:self] autorelease];
        }else{
            if( self.reloadAll ){
                [[GCAppGlobal profile] serviceCompletedFull:gcServiceConnectStats set:YES];
                [GCAppGlobal saveSettings];
            }
            if( self.cursorSupported ){
                return [self firstCursorRequest];
            }
        }
    }
    return nil;
}

+(GCActivitiesOrganizer*)testForOrganizer:(GCActivitiesOrganizer*)organizer withCursorPageData:(NSData*)data{
    GCConnectStatsRequestSearch * search = [GCConnectStatsRequestSearch requestWithStart:0 mode:false andNavigationController:nil];
    search.cursorMode = true;
    GCConnectStatsSearchJsonParser * parser = [[[GCConnectStatsSearchJsonParser alloc] initWithData:data] autorelease];
    [search addActivitiesFromParser:parser toOrganizer:organizer];
    return organizer;
}

+(GCActivitiesOrganizer*)testForOrganizer:(GCActivitiesOrganizer*)organizer withFilesInPath:(NSString*)path{
    return [self testForOrganizer:organizer withFilesInPath:path start:0];
}
+(GCActivitiesOrganizer*)testForOrganizer:(GCActivitiesOrganizer*)organizer withFilesInPath:(NSString*)path start:(NSUInteger)start{
    
    GCConnectStatsRequestSearch * search = [GCConnectStatsRequestSearch requestWithStart:start mode:false andNavigationController:nil];
    
    BOOL isDirectory = false;
    if( [[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&isDirectory]){
        NSString * fn = isDirectory ? [path stringByAppendingPathComponent:[search searchFileNameForPage:(int)start]] : path;
        
        NSData * info = [NSData dataWithContentsOfFile:fn];
    
        GCConnectStatsSearchJsonParser * parser = [[[GCConnectStatsSearchJsonParser alloc] initWithData:info] autorelease];
        [search addActivitiesFromParser:parser toOrganizer:organizer];
    }
    
    return organizer;
}

@end
