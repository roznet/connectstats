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



#import "GCWebRequestStandard.h"

@class GCGarminOAuth2Credentials;

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSUInteger, gcWebConnectStatsMode) {
    gcWebConnectStatsModeDefault,
    gcWebConnectStatsModeReloadAll,
    gcWebConnectStatsModeBackgroundFetch
};

@interface GCConnectStatsRequest : GCWebRequestStandard<NSURLSessionDelegate>

// Set a navigation Controller to present the login web from
@property (nonatomic,weak) UINavigationController * navigationController;
@property (nonatomic,readonly) NSString * oauthToken;
@property (nonatomic,readonly) NSUInteger tokenId;
@property (nonatomic,readonly) NSUInteger userId;
@property (nonatomic,retain) NSString * customMessage;

-(instancetype)initNextWith:(GCConnectStatsRequest*)current;

-(BOOL)isSignedIn;
-(void)signIn;
/// Forgets the login on this phone only. For a user's logout, or before a new login, call
/// `logoutWithCompletion:` (GCClaudeLogout.swift): it also ends Claude's access on the server.
+(void)signout;
/// The token of an OAuth 2.0 login, nil for an OAuth 1.0 one or when signed out.
+(nullable NSString*)serverTokenForTokenId:(NSUInteger)tokenId NS_SWIFT_NAME(serverToken(forTokenId:));
// Save the result of a new OAuth 2.0 login, returns false if it could not be saved
-(BOOL)completeOAuth2Login:(GCGarminOAuth2Credentials*)credentials;

/// Remember whether the last answer asked for Garmin's historical data permission, for the
/// settings row. Never prompts. From any thread. Ignored if the login changed meanwhile.
-(void)recordHistoryPermissionNeeded:(BOOL)needed;
/// "Allow access": a new Garmin login, where the user can turn on historical data.
+(void)allowHistoricalData;

-(NSURLRequest*)preparedUrlRequest:(NSString*)path params:(NSDictionary*)parameters;

@end

NS_ASSUME_NONNULL_END
