//  MIT License
//
//  Created on 08/06/2019 for ConnectStats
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



#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@class GCActivity;

@interface GCConnectStatsSearchJsonParser : NSObject

@property (nonatomic,assign) BOOL success;
@property (nonatomic,retain) NSArray<GCActivity*> * activities;
@property (nonatomic,readonly) NSUInteger parsedCount;

/// `paging.max_activity_id` of the answer: the sync cursor to store and send as the
/// next `after_activity_id`. nil when the server predates the cursor (it omits it).
@property (nonatomic,retain,nullable) NSNumber * maxActivityId;
/// `paging.more`: more activities after `maxActivityId`. Only meaningful for a cursor
/// request (`after_activity_id`), false when absent.
@property (nonatomic,assign) BOOL more;
/// The server supports the sync cursor (`after_activity_id`): its answer carries
/// `paging.max_activity_id`, in every search answer, offset ones included.
@property (nonatomic,readonly) BOOL cursorSupported;

/// The answer says `"backfill": "needs_permission"`
@property (nonatomic,assign) BOOL historyPermissionNeeded;
/// `health` of the answer (`GCGarminHealth`), nil when it has none
@property (nonatomic,retain,nullable) NSString * healthStatus;
/// `health_history` of the answer (`GCGarminHealth`), nil when it has none
@property (nonatomic,retain,nullable) NSString * healthHistoryStatus;

-(instancetype)initWithData:(NSData*)theData;

/// `"backfill": "needs_permission"` at the top level of a search or login answer: past
/// activities can't be loaded until the user allows historical data on Garmin's page.
/// Absent, or any other value, means there is nothing to say.
+(BOOL)historyPermissionNeededInAnswer:(NSDictionary*)json NS_SWIFT_NAME(historyPermissionNeeded(inAnswer:));

@end

NS_ASSUME_NONNULL_END
