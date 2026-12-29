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



#import "GCConnectStatsRequest.h"
#import "GCAppGlobal.h"
#import "GCWebUrl.h"
#import "ConnectStats-Swift.h"

@import RZUtils;
@import RZExternal;
@import WebKit;

@interface GCConnectStatsRequest ()
@property (nonatomic,retain) NSString * oauthTokenSecret;
@property (nonatomic,retain) NSString * oauthToken;
@property (nonatomic,assign) NSUInteger tokenId;
@property (nonatomic,assign) NSUInteger userId;
@property (nonatomic,retain) OAuth1Controller * oauth1Controller;
@property (nonatomic,retain) WKWebView * webView;
// From a new OAuth 2.0 login. If there is one requests use Bearer, otherwise they are signed with OAuth 1.0
@property (nonatomic,retain) NSString * serverToken;
@property (nonatomic,retain) GCGarminOAuth2Login * oauth2Login;
@end

// Keyed by token_id, which is in the profile config: a server token is only found for the current login of
// a profile, and not after a reinstall, which clears the config but not the keychain.
static GCAppPasswordManager * serverTokenKeychain(NSUInteger tokenId){
    return [[[GCAppPasswordManager alloc] initForService:@"ConnectStatsServerToken" andUsername:@(tokenId).stringValue] autorelease];
}

@implementation GCConnectStatsRequest

-(instancetype)init{
    self = [super init];
    if( self ){
        [self checkToken];
    }
    return self;
}

-(instancetype)initNextWith:(GCConnectStatsRequest*)current{
    if( self = [super init] ){
        self.oauth1Controller = current.oauth1Controller;
        self.oauthToken = current.oauthToken;
        self.userId = current.userId;
        self.tokenId = current.tokenId;
        self.oauthTokenSecret = current.oauthTokenSecret;
        self.serverToken = current.serverToken;
        self.webView = nil;
        self.navigationController = nil;
    }
    return self;
}
-(void)dealloc{
    [_customMessage release];
    [_oauthToken release];
    [_oauthTokenSecret release];
    [_oauth1Controller release];
    [_webView release];
    [_serverToken release];
    [_oauth2Login release];
    
    [super dealloc];
}

-(void)checkToken{
    self.oauthToken = [[GCAppGlobal profile] configGetString:CONFIG_CONNECTSTATS_TOKEN defaultValue:@""];
    self.oauthTokenSecret = [[GCAppGlobal profile] currentPasswordForService:gcServiceConnectStats];
    
    self.userId = [[GCAppGlobal profile] configGetInt:CONFIG_CONNECTSTATS_USER_ID defaultValue:0];
    self.tokenId = [[GCAppGlobal profile] configGetInt:CONFIG_CONNECTSTATS_TOKEN_ID defaultValue:0];
    
    self.serverToken = [GCConnectStatsRequest serverTokenForTokenId:self.tokenId];

    if( self.serverToken ){
        self.oauthToken = nil;
        self.oauthTokenSecret = nil;
        RZLog(RZLogInfo,@"valid serverToken %@", [self debugDescription]);
    }else if ((self.oauthTokenSecret).length==0) {
        RZLog(RZLogInfo,@"missing oauthTokenSecret %@", [self debugDescription]);
        self.oauthTokenSecret = nil;
        self.oauthToken = nil;
        self.userId = 0;
        self.tokenId = 0;
    }else{
        RZLog(RZLogInfo,@"valid oauthTokenSecret %@", [self debugDescription]);
    }
}


+(NSString*)serverTokenForTokenId:(NSUInteger)tokenId{
    NSString * serverToken = tokenId != 0 ? [serverTokenKeychain(tokenId) retrievePassword] : nil;
    return serverToken.length > 0 ? serverToken : nil;
}

+(void)signout{
    NSUInteger tokenId = [[GCAppGlobal profile] configGetInt:CONFIG_CONNECTSTATS_TOKEN_ID defaultValue:0];
    if( tokenId != 0 ){
        [serverTokenKeychain(tokenId) clearPassword];
    }
    [GCAccountDeletion rememberUser];
    [[GCAppGlobal profile] configSet:CONFIG_CONNECTSTATS_USER_ID intVal:0];
    [[GCAppGlobal profile] configSet:CONFIG_CONNECTSTATS_TOKEN_ID intVal:0];
    [[GCAppGlobal profile] setPassword:@"" forService:gcServiceConnectStats];
    [[GCAppGlobal profile] serviceSuccess:gcServiceConnectStats set:false];
    [[GCAppGlobal profile] serviceNeedsHistoryPermission:gcServiceConnectStats set:false];
    [GCAppGlobal saveSettings];
}

+(void)allowHistoricalData{
    // Garmin's page is the only place to allow it, and opens with a new login. Garmin isn't told
    // of the sign out; our server is, which ends Claude's access: it has to be connected again.
    RZLog(RZLogInfo, @"New Garmin login to allow historical data");
    [GCConnectStatsRequest logoutWithCompletion:nil];
    [GCAppGlobal searchRecentActivities];
}

-(void)recordHistoryPermissionNeeded:(BOOL)needed{
    dispatch_async(dispatch_get_main_queue(), ^(){
        GCAppProfiles * profile = [GCAppGlobal profile];
        // signed out, or other login or profile, since the request was sent
        if( self.tokenId == 0 || (NSInteger)self.tokenId != [profile configGetInt:CONFIG_CONNECTSTATS_TOKEN_ID defaultValue:0] ){
            return;
        }
        if( [profile serviceNeedsHistoryPermission:gcServiceConnectStats] != needed ){
            RZLog(RZLogInfo, @"Garmin historical data permission %@", needed ? @"needed" : @"no longer needed");
            [profile serviceNeedsHistoryPermission:gcServiceConnectStats set:needed];
            [GCAppGlobal saveSettings];
        }
    });
}

-(NSURLSession*)sharedSession{
    static NSURLSession * _shared = nil;
    if(_shared == nil){
        _shared = [NSURLSession sessionWithConfiguration:[[NSURLSession sharedSession] configuration] delegate:self delegateQueue:nil];
    }
    return _shared;
}

-(void)URLSession:(NSURLSession *)session didReceiveChallenge:(NSURLAuthenticationChallenge *)challenge completionHandler:(void (^)(NSURLSessionAuthChallengeDisposition, NSURLCredential * _Nullable))completionHandler{
    bool isTesting = false;
    
#if TARGET_IPHONE_SIMULATOR
    if( [challenge.protectionSpace.host isEqualToString:@"localhost"] ||
       [challenge.protectionSpace.host isEqualToString:@"roznet.ro-z.me"] ){
        isTesting = true;
    }
#endif
    if( isTesting ){
        completionHandler(NSURLSessionAuthChallengeUseCredential, [NSURLCredential credentialForTrust:challenge.protectionSpace.serverTrust]);
    }else{
        completionHandler(NSURLSessionAuthChallengePerformDefaultHandling, [NSURLCredential credentialForTrust:challenge.protectionSpace.serverTrust]);
    }
}

-(BOOL)checkNoErrors{
    if( self.delegate.lastStatusCode == 401){
        self.status = GCWebStatusLoginFailed;
        [GCAccountDeletion loginRefused:self.tokenId];
        // force login next time. Only on the phone: the server would refuse this login's logout too
        [GCConnectStatsRequest signout];
    }
    return self.status == GCWebStatusOK;
}
-(BOOL)isSignedIn{
    // Always check token first as it's possible a previous req in the queue did log in and
    // we don't want to present a second time.
    if( !self.serverToken && (!self.oauthToken || self.oauthToken.length == 0) ){
        [self checkToken];
    }
    if( self.serverToken ){
        return self.userId != 0 && self.tokenId != 0;
    }
    BOOL rv = self.oauthToken != nil && self.oauthTokenSecret != nil && self.userId != 0 && self.tokenId != 0;
        
    //If signed in, we will still need an oauth1controller
    // if not signed in, will be created in the sign in process
    if( rv && ! self.oauth1Controller){
        [self buildOAuthController];
    }
    return rv;
}

-(void)signIn{
    if (self.oauthToken) {
        if( self.userId == 0 || self.tokenId == 0){
            [self signInNewLogin];
        }else{
            [self signInConnectStatsStep];
        }
    }else{
        [self signInNewLogin];
    }
}

-(void)signInNewLogin{
    [GCGarminLoginSetting resolveUseOAuth2WithSession:[self sharedSession] completion:^(BOOL useOAuth2){
        if( useOAuth2 ){
            [self signInOAuth2Step];
        }else{
            [self signInGarminStep];
        }
    }];
}

-(void)failOAuth2Login:(NSError*)error{
    RZLog(RZLogError, @"ConnectStats OAuth2 login failed %@", error);
    self.status = GCWebStatusLoginFailed;
    [[GCAppGlobal profile] serviceSuccess:gcServiceConnectStats set:NO];
    if( [GCAccountDeletion isStillDeleting:error] ){
        [self.navigationController presentSimpleAlertWithTitle:NSLocalizedString(@"ui.deleteaccount.wait.title", @"Garmin Login")
                                                       message:NSLocalizedString(@"ui.deleteaccount.wait.message", @"Garmin Login")];
    }
    [self processDone];
}

-(void)signInOAuth2Step{
    RZLog(RZLogInfo,@"starting garmin oauth2 step %@", [self debugDescription]);
    self.oauth2Login = [GCGarminOAuth2Login forCurrentConfigWithSession:[self sharedSession]];
    if( self.oauth2Login == nil ){
        [self failOAuth2Login:nil];
        return;
    }
    [self.oauth2Login startWithAnchor:self.navigationController.view.window completion:^(GCGarminOAuth2Credentials * credentials, NSError * error){
        self.oauth2Login = nil;
        if( credentials == nil ){
            [self failOAuth2Login:error];
        }else if( ![self completeOAuth2Login:credentials] ){
            [self failOAuth2Login:nil];
        }else{
            [self processDone];
        }
    }];
}

-(BOOL)completeOAuth2Login:(GCGarminOAuth2Credentials*)credentials{
    // Save the token first: if that fails, nothing else should say we're logged in
    if( ![serverTokenKeychain(credentials.tokenId) savePassword:credentials.serverToken] ){
        return false;
    }
    GCAppProfiles * profile = [GCAppGlobal profile];
    [profile configSet:CONFIG_CONNECTSTATS_TOKEN_ID intVal:credentials.tokenId];
    [profile configSet:CONFIG_CONNECTSTATS_USER_ID intVal:credentials.userId];
    [GCAccountDeletion signedInAsUser:credentials.userId];
    // No OAuth 1.0 credentials for this login, make sure none remain from an earlier one
    [profile configSet:CONFIG_CONNECTSTATS_TOKEN stringVal:@""];
    [profile setPassword:@"" forService:gcServiceConnectStats];
    [profile serviceSuccess:gcServiceConnectStats set:YES];
    [profile serviceNeedsHistoryPermission:gcServiceConnectStats set:credentials.historyPermissionNeeded];

    self.serverToken = credentials.serverToken;
    self.tokenId = credentials.tokenId;
    self.userId = credentials.userId;
    self.oauthToken = nil;
    self.oauthTokenSecret = nil;
    RZLog(RZLogInfo, @"Successfully logged in with OAuth2 userid=%@ tokenId=%@ activityExport=%@ historyPermissionNeeded=%@", @(self.userId), @(self.tokenId), @(credentials.activityExport), @(credentials.historyPermissionNeeded));

    if( profile.pushNotificationEnabled ){
        [GCConnectStatsRequestRegisterNotifications registerWithPrompt:YES];
        [[GCAppGlobal web] addRequest:RZReturnAutorelease([[GCConnectStatsRequestRegisterNotifications alloc] init])];
    }
    switch( credentials.notice ){
        case GCGarminLoginNoticeNone:
            break;
        case GCGarminLoginNoticeActivitySharingOff:
            [self.navigationController presentSimpleAlertWithTitle:NSLocalizedString(@"Activity Sharing is Off", @"Garmin Login")
                                                           message:NSLocalizedString(@"Garmin Connect is not sharing your activities with ConnectStats, so no activities will arrive. To receive them, allow activity sharing for ConnectStats in Garmin Connect.", @"Garmin Login")];
            break;
        case GCGarminLoginNoticeHistoryPermission:
            [self presentHistoryPermissionAlert];
            break;
    }
    [GCAppGlobal saveSettings];
    return true;
}

-(void)presentHistoryPermissionAlert{
    if( self.navigationController == nil ){
        RZLog(RZLogWarning, @"No navigation controller for the historical data alert, only the settings row will show it");
        return;
    }
    UIAlertController * alert = [UIAlertController alertControllerWithTitle:NSLocalizedString(@"ui.services.history.title", @"Garmin Login")
                                                                    message:NSLocalizedString(@"ui.services.history.message", @"Garmin Login")
                                                             preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"ui.services.history.later", @"Garmin Login") style:UIAlertActionStyleCancel handler:nil]];
    UIAlertAction * allow = [UIAlertAction actionWithTitle:NSLocalizedString(@"ui.services.history.allow", @"Garmin Login") style:UIAlertActionStyleDefault handler:^(UIAlertAction * action){
        [GCConnectStatsRequest allowHistoricalData];
    }];
    [alert addAction:allow];
    alert.preferredAction = allow;
    [self.navigationController presentViewController:alert animated:YES completion:nil];
}

-(void)signInConnectStatsStep{
    gcWebConnectStatsConfig config = [GCAppGlobal webConnectsStatsConfig];
    NSURLRequest * request = [NSURLRequest requestWithURL:[NSURL URLWithString:GCWebConnectStatsRegisterUser(config, self.oauthToken, self.oauthTokenSecret)]];
    RZLog(RZLogInfo, @"ConnectStats Step with token %@", self.oauthToken);
    
    [[[self sharedSession] dataTaskWithRequest:request completionHandler:
      ^(NSData * _Nullable data,
        NSURLResponse * _Nullable response,
        NSError * _Nullable error) {
          if( error ){
              RZLog(RZLogError, @"Error %@", error);
              
          }else{
              NSDictionary * response = [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingAllowFragments error:nil];
              if( [response isKindOfClass:[NSDictionary class]]){
                  NSNumber * responseTokenId = response[@"token_id"];
                  if( [responseTokenId respondsToSelector:@selector(integerValue)] ){
                      self.tokenId = responseTokenId.integerValue;
                  }else{
                      RZLog(RZLogWarning, @"Invalid token_id");
                      self.tokenId = 0;
                  }
                  
                  NSNumber * responseUserId = response[@"cs_user_id"];
                  if( [responseUserId respondsToSelector:@selector(integerValue)] ){
                      self.userId = responseUserId.integerValue;
                  }else{
                      RZLog(RZLogWarning, @"Invalid cs_user_id");
                      self.userId = 0;
                  }
                  if( self.userId == 0 || self.tokenId == 0){
                  }
                  
                  [[GCAppGlobal profile] configSet:CONFIG_CONNECTSTATS_TOKEN_ID intVal:self.tokenId];
                  [[GCAppGlobal profile] configSet:CONFIG_CONNECTSTATS_USER_ID intVal:self.userId];
                  
                  if( self.userId != 0 && self.tokenId !=0){
                      RZLog(RZLogInfo, @"Successfully logged in userid=%@ tokenId=%@", @(self.userId), @(self.tokenId));
                      [[GCAppGlobal profile] serviceSuccess:gcServiceConnectStats set:YES];
                      [GCAccountDeletion signedInAsUser:self.userId];
                      if( [GCAppGlobal profile].pushNotificationEnabled){
                          [[GCAppGlobal web] addRequest:RZReturnAutorelease([[GCConnectStatsRequestRegisterNotifications alloc] init])];
                      }

                  }else{
                      RZLog(RZLogWarning, @"Invalid response %@", response);
                  }
                  [GCAppGlobal saveSettings];
              }
          }
          [self processDone];
          
      }] resume];
    
}

-(void)buildOAuthController{
    if( self.oauth1Controller == nil){
        RZLog(RZLogInfo,@"building oauth controller %@", [self debugDescription]);
        NSError * error = nil;
        NSData * credentials = [NSData dataWithContentsOfFile:[RZFileOrganizer bundleFilePath:@"credentials.json"] options:0 error:&error];
        if( ! credentials ){
            RZLog(  RZLogError,@"Failed to read credentials.json %@", error);
        }
        NSString * serviceName = @"garmin";
        gcWebConnectStatsConfig config = [GCAppGlobal webConnectsStatsConfig];
        if( config == gcWebConnectStatsConfigRemoteDevTesting || config == gcWebConnectStatsConfigLocalDevTesting){
            serviceName = @"garmin_dev";
            RZLog(RZLogInfo, @"Using credentials for garmin_dev");
        }
        
        NSDictionary * params = [OAuth1Controller serviceParametersFromJson:credentials forServiceName:serviceName];
        
        if( !params[@"consumer_secret"] || [params[@"consumer_secret"] isEqualToString:@"***"]){
            RZLog( RZLogError, @"Credentials not initialized properly, no consumer_secret");
        }
        
        self.oauth1Controller = [[[OAuth1Controller alloc] initWithServiceParameters:params] autorelease];
    }else{
        RZLog(RZLogInfo,@"Already has oauthcontroller");
    }
}

-(void)signInGarminStep{
    RZLog(RZLogInfo,@"starting garmin step %@", [self debugDescription]);
    UIViewController * webCont = [[UIViewController alloc] initWithNibName:nil bundle:nil];
    WKWebView * webView = [[WKWebView alloc] initWithFrame:self.navigationController.view.frame];
    // keep hold so we can clear the delegate.

    // Transfer cookie to avoid second password entry if existing login exists
    NSHTTPCookieStorage * store = [NSHTTPCookieStorage sharedHTTPCookieStorage];
    for( NSHTTPCookie * cookie in store.cookies){
        [webView.configuration.websiteDataStore.httpCookieStore setCookie:cookie completionHandler:nil];
    }
    
    self.webView = webView;
    webCont.view = webView;
    [self.navigationController pushViewController:webCont animated:YES];
    [webCont release];
    [webView release];
    [self buildOAuthController];
    [self.oauth1Controller loginWithWebView:webView completion:^(NSDictionary *oauthTokens, NSError *error) {
        if (error != nil) {
            RZLog(RZLogError, @"ConnectStats identification error %@", error);
            self.status = GCWebStatusLoginFailed;
            [[GCAppGlobal profile] serviceSuccess:gcServiceConnectStats set:NO];
            [self processDone];
        } else {
            self.oauthToken = oauthTokens[@"oauth_token"];
            self.oauthTokenSecret = oauthTokens[@"oauth_token_secret"];
            [[GCAppGlobal profile] configSet:CONFIG_CONNECTSTATS_TOKEN stringVal:self.oauthToken];
            [[GCAppGlobal profile] setPassword:self.oauthTokenSecret forService:gcServiceConnectStats];
            dispatch_async(dispatch_get_main_queue(), ^(){
                [GCAppGlobal saveSettings];
            });
            if( [GCAppGlobal profile].pushNotificationEnabled){
                // if first time/new login and notification enabled, register
                [GCConnectStatsRequestRegisterNotifications registerWithPrompt:YES];
            }
            dispatch_async([GCAppGlobal worker], ^(){
                [self signInConnectStatsStep];
            });
        }
        
        dispatch_async(dispatch_get_main_queue(), ^(){
            [self.navigationController popViewControllerAnimated:YES];
        });
    }];
}

-(NSURLRequest*)preparedUrlRequest:(NSString*)path params:(NSDictionary*)parameters{
    if( self.serverToken ){
        NSString * url = path;
        if( parameters.count > 0 ){
            url = [path stringByAppendingFormat:@"?%@", CHQueryStringFromParametersWithEncoding(parameters, NSUTF8StringEncoding)];
        }
        NSMutableURLRequest * request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:url]];
        request.HTTPMethod = @"GET";
        [request setValue:[NSString stringWithFormat:@"Bearer %@", self.serverToken] forHTTPHeaderField:@"Authorization"];
        return request;
    }
    if( self.oauth1Controller == nil){
        if(self.navigationController){
            [self buildOAuthController];
            if( self.oauth1Controller){
                RZLog(RZLogInfo, @"Built oauth1Controller to prepare url %@", path);
            }else{
                RZLog(RZLogError, @"%@ Failed to build oauth1Controller to prepare url %@", self, path);
            }
        }else{
            RZLog(RZLogError, @"no oauth1Controller built and not navigation controller to prepare url %@", path);
        }
    }
    NSURLRequest *preparedRequest = [self.oauth1Controller preparedRequestForPath:path
                                                                       parameters:parameters
                                                                       HTTPmethod:@"GET"
                                                                       oauthToken:self.oauthToken
                                                                      oauthSecret:self.oauthTokenSecret];
    return preparedRequest;
}

-(gcWebService)service{
    return gcWebServiceConnectStats;
}
@end
