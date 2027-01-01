//  MIT License
//
//  Created on 17/06/2019 for ConnectStats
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



#import "GCConnectStatsRequestFitFile.h"
#import "GCWebUrl.h"
#import "GCActivity.h"
#import "GCService.h"
#import "ConnectStats-Swift.h"
#import "GCGarminActivityTrack13Request.h"
#import "GCConnectStatsActivityTCXParser.h"
#import "GCGarminLoginSSORequest.h"

@interface GCConnectStatsRequestFitFile ()
@property (nonatomic,retain) GCActivity * activity;
@property (nonatomic,assign) BOOL tryAlternativeService;
@property (nonatomic,assign) BOOL shouldCheckForAlternativeWhenEmpty;
@end

@implementation GCConnectStatsRequestFitFile

-(instancetype)initWithActivity:(GCActivity*)act{
    self = [super init];
    if( self ){
        self.activity = act;
    }
    return self;
}

+(GCConnectStatsRequestFitFile*)requestWithActivity:(GCActivity*)act andNavigationController:(UINavigationController*)nav{
    GCConnectStatsRequestFitFile * rv = RZReturnAutorelease([[GCConnectStatsRequestFitFile alloc] init]);
    if( rv ){
        rv.activity = act;
        rv.navigationController = nav;
        rv.shouldCheckForAlternativeWhenEmpty = true;
    }
    return rv;
}

-(GCConnectStatsRequestFitFile*)initNextWith:(GCConnectStatsRequestFitFile*)current{
    self = [super initNextWith:current];
    if( self ){
        self.activity = current.activity;
        self.tryAlternativeService = current.tryAlternativeService;
        self.shouldCheckForAlternativeWhenEmpty = ! self.tryAlternativeService;
        
    }
    return self;
}

#if !__has_feature(objc_arc)
-(void)dealloc{
    [_activity release];
    [super dealloc];
}
#endif

-(id<GCWebRequest>)nextReq{    
    if( self.navigationController ){
        return RZReturnAutorelease([[GCConnectStatsRequestFitFile alloc] initNextWith:self]);
    }
    else{
        if( self.shouldCheckForAlternativeWhenEmpty && [self validAlternativeService]){
            self.tryAlternativeService = true;
            return [GCGarminActivityTrack13Request requestWithActivity:self.activity];
        }
        return nil;
    }
}
-(NSString*)url{
    return nil;
}

-(NSString*)debugDescription{
    return [NSString stringWithFormat:@"<%@: %@ %@>",
            NSStringFromClass([self class]),
            self.activity.activityId,
            [self.urlDescription truncateIfLongerThan:192 ellipsis:@"..."] ];
}

-(NSString*)description{
    return [NSString stringWithFormat:NSLocalizedString(@"Downloading Activity... %@",@"Request Description"),[self.activity.date dateFormatFromToday]];
}

-(BOOL)validAlternativeService{
    BOOL rv = false;
    if( [GCGarminReqBase killSwitchTriggered]){
        return rv;
    }
    
    BOOL garminSuccess = [[GCAppGlobal profile] serviceSuccess:gcServiceGarmin];
    if( garminSuccess && self.activity.externalServiceActivityId) {
        GCService * service = [GCService serviceForActivityId:self.activity.externalServiceActivityId];
        if( service.service == gcServiceGarmin ){
            RZLog(RZLogInfo, @"%@ has garmin alternative %@, trying that", self.activity.activityId, self.activity.externalServiceActivityId);
            rv = true;
        }
    }
    return rv;
}
-(id<GCWebRequest>)remediationReq{
    if (self.status==GCWebStatusAccessDenied && self.tryAlternativeService == true) {
        self.status = GCWebStatusOK;
        self.stage = gcRequestStageDownload;
        RZLog(RZLogInfo, @"%@ garmin alternative %@ access denied, attempting login", self.activity.activityId, self.activity.externalServiceActivityId);

        return [GCGarminLoginSSORequest requestWithUser:[[GCAppGlobal profile] currentLoginNameForService:gcServiceGarmin]
                                                 andPwd:[[GCAppGlobal profile] currentPasswordForService:gcServiceGarmin]
                                             validation:^(){
            return [[GCAppGlobal profile] serviceEnabled:gcServiceGarmin];
        }];
    }
    return nil;
}

-(NSString*)urlDescription{
        NSString * path = GCWebConnectStatsFitFile([GCAppGlobal webConnectsStatsConfig]);
        GCService * service = self.activity.service;
        NSString * aid = [service serviceIdFromActivityId:self.activity.activityId ];
    
    return [NSString stringWithFormat:@"%@?activity_id=%@", path, aid];
}

-(NSURLRequest*)preparedUrlRequest{
    if( [self isSignedIn] ){
        self.navigationController = nil;
    }
    
    if (self.navigationController) {
        return nil;
    }else{
        if( self.tryAlternativeService ){
            NSString * path = GCWebActivityURLFitFile(self.activity.externalServiceActivityId);
            NSURLRequest * request = [NSURLRequest requestWithURL:[NSURL URLWithString:path]];
            return request;
        }
        
        NSString * path = GCWebConnectStatsFitFile([GCAppGlobal webConnectsStatsConfig]);
        GCService * service = self.activity.service;
        NSString * aid = [service serviceIdFromActivityId:self.activity.activityId ];
        
        NSDictionary *parameters = @{
                                     @"token_id" : @(self.tokenId),
                                     @"activity_id" : @(aid.integerValue)
                                     };
        
        return [self preparedUrlRequest:path params:parameters];
    }
}

-(NSString*)fitFileName{
    if( self.tryAlternativeService){
        return [NSString stringWithFormat:@"track_csalt_%@.fit", self.activity.externalServiceActivityId];
    }else{
        NSString * aid = [self.activity.service serviceIdFromActivityId:self.activity.activityId ];
        return [NSString stringWithFormat:@"track_cs_%@.fit", aid];
    }
}

-(void)process:(NSString*)theString encoding:(NSStringEncoding)encoding andDelegate:(id<GCWebRequestDelegate>)delegate{
    // Without a file the server answers an empty body as text/html, PHP's default, so it arrives here and not as data
    if( theString != nil && [self isNoFileReplyOfLength:theString.length from:delegate] ){
        self.delegate = delegate;
        [self processEmptyReply];
    }else{
        [super process:theString encoding:encoding andDelegate:delegate];
    }
}

-(BOOL)isNoFileReplyOfLength:(NSUInteger)length from:(id<GCWebRequestDelegate>)delegate{
    return length == 0 && delegate.lastStatusCode == 200 && !self.tryAlternativeService;
}

/// Nothing is written: a file of an earlier download stays.
-(void)processEmptyReply{
    self.stage = gcRequestStageParsing;
    dispatch_async([GCAppGlobal worker],^(){
        [self processParseData:[NSData data] filePath:[self fitFileName]];
        [self processDone];
    });
}

-(void)process:(NSData *)theData andDelegate:(id<GCWebRequestDelegate>)delegate{
    self.delegate = delegate;
    
    if (![self isSignedIn]) {
        dispatch_async(dispatch_get_main_queue(),^(){
            [self processNewStage];
            [self signIn];
        });
        
    }else if( [self isNoFileReplyOfLength:theData.length from:delegate] ){
        [self processEmptyReply];
    }else{
        NSString * fname = [self fitFileName];
        
        if( self.tryAlternativeService ){
            if( delegate.lastStatusCode == 403){
                self.status = GCWebStatusAccessDenied;
            }
            
            if( self.status == GCWebStatusOK && ![GCGarminActivityTrack13Request extractWithFitData:theData baseName:fname] ){
                NSString * string = RZReturnAutorelease([[NSString alloc] initWithData:theData encoding:NSUTF8StringEncoding]);
                if( [string hasPrefix:@"{\""] ){
                    if( [string rangeOfString:@"NotFoundException"].location != NSNotFound ){
                        RZLog(RZLogInfo, @"%@/%@ was deleted from alternate service: %@", self.activity.activityId, self.activity.externalServiceActivityId, string);
                    }else{
                        RZLog(RZLogWarning, @"Error from Alternate Service for %@/%@: %@", self.activity.activityId, self.activity.externalServiceActivityId, string);
                    }
                }else{
                    RZLog(RZLogError, @"Failed to save and process %@.", fname);
                }
            }
        }else{
            if(![theData writeToFile:[RZFileOrganizer writeableFilePath:fname] atomically:true]){
                RZLog(RZLogError, @"Failed to save %@.", fname);
            }
        }
        self.stage = gcRequestStageParsing;
        dispatch_async(dispatch_get_main_queue(), ^(){
            [self processNewStage];
        });

        dispatch_async([GCAppGlobal worker],^(){
            [self processParse:fname];
        });
    }
}

-(void)processParse:(NSString*)fileName{
    if( [self checkNoErrors]){
        NSString * fp = [[NSFileManager defaultManager] fileExistsAtPath:fileName] ? fileName : [RZFileOrganizer writeableFilePath:fileName];
        
        NSData * data = [NSData dataWithContentsOfFile:fp];
        [self processParseData:data filePath:fp];
    }
    [self processDone];
}

-(void)processParseData:(NSData*)data filePath:(NSString*)fp{
    NSDate * useStartDate = self.activity.parentId != nil ? self.activity.date : nil;

    const char * start = data.bytes;
    
    GCActivity * fitAct = nil;
    
    if( data.length > 5 && strncmp(start,"<?xml", 5 ) == 0 ){
        GCConnectStatsActivityTCXParser * parser = [GCConnectStatsActivityTCXParser activityTCXParserWithActivityId:self.activity.activityId andData:data];
        fitAct = parser.activity;
    }else if( data.length > 13 ){ // should check bytes
        NSString * activityId = self.activity.activityId;
        if( activityId == nil){
            activityId = [[fp lastPathComponent] stringByDeletingPathExtension];
        }
        fitAct = RZReturnAutorelease([[GCActivity alloc] initWithId:activityId fitFileData:data fitFilePath:fp startTime:useStartDate]);
    }
    if( fitAct ){ // check if we could parse. Could be no fit file available.
        if( self.activity == nil){
            self.activity = fitAct;
        }else{
            if( ![self.activity markCompleted:gcServicePhaseTrack for:gcServiceConnectStats] ){
                RZLog(RZLogInfo,@"%@: Marked completed connectstats/track", self.activity)
            }

            if( [fitAct.activityType isEqualToString:GC_TYPE_MULTISPORT] && ![self.activity.activityType isEqualToString:GC_TYPE_MULTISPORT] ){
                // Migration 16 finds the activities to recompute by type, so it missed this one
                RZLog(RZLogInfo, @"%@: file with several sessions for an activity of type %@", self.activity, self.activity.activityType);
            }
            [self.activity updateSummaryDataFromActivity:fitAct];
            [self.activity markMultisportTotalsRecomputed];
            [self.activity updateTrackpointsFromActivity:fitAct];
            [self.activity updateStrengthSetsFromActivity:fitAct];
            [self.activity saveTrackpoints:fitAct.trackpoints andLaps:fitAct.laps];
            [self.activity markTrackEmptyAt:nil];
            // don't go further if successful
            self.shouldCheckForAlternativeWhenEmpty = false;
        }
    }else if( data.length > 0 && self.activity != nil ){
        // FIT data received but could not be parsed. Create empty track db
        // to prevent re-downloading on every sync cycle.
        RZLog(RZLogWarning, @"%@: FIT data could not be parsed (%lu bytes), skipping track", self.activity, (unsigned long)data.length);
        [self.activity saveTrackpointsAndLapsToDb:self.activity.trackdb];
        [self.activity markCompleted:gcServicePhaseTrack for:gcServiceConnectStats];
        [self.activity markTrackEmptyAt:nil];
        if( [self replyWithoutError] ){ // not the page of an error
            [self.activity markMultisportTotalsRecomputed];
        }
        self.shouldCheckForAlternativeWhenEmpty = false;
    }else if( data.length == 0 && self.activity != nil && [self replyWithoutError] &&
             !( self.shouldCheckForAlternativeWhenEmpty && [self validAlternativeService] ) ){
        // The server has no file. Not final, it can come later: remember when it was asked (#176)
        RZLog(RZLogInfo, @"%@: no track file on the server", self.activity);
        [self.activity markTrackEmptyAt:[NSDate date]];
        [self.activity markMultisportTotalsRecomputed];
        [[GCAppGlobal organizer] notifyOnMainThread:self.activity.activityId];
    }
}

/// An error with an empty body says nothing on the track. No delegate when parsing without a request.
-(BOOL)replyWithoutError{
    id<GCWebRequestDelegate> delegate = self.delegate;
    return self.status == GCWebStatusOK && ( delegate == nil || delegate.lastStatusCode == 200 );
}


+(GCActivity*)testForActivity:(GCActivity*)act withFilesIn:(NSString*)path{
    
    GCConnectStatsRequestFitFile * req = [GCConnectStatsRequestFitFile requestWithActivity:act andNavigationController:nil];
    
    BOOL isDirectory = false;
    
    if( [[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&isDirectory]){
        NSString * fp = isDirectory ? [path stringByAppendingPathComponent:[req fitFileName]] : path;
        if( ! [[NSFileManager defaultManager] fileExistsAtPath:fp]) {
            return nil;
        }
        [req processParse:fp];
    }
    return req.activity;
}

@end
