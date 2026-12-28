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



#import "GCConnectStatsSearchJsonParser.h"
#import "GCActivity+Import.h"
#import "GCService.h"

@implementation GCConnectStatsSearchJsonParser

-(instancetype)initWithData:(NSData*)jsonData{
    self = [super init];
    if (self) {
        NSError *e = nil;
        
        NSMutableDictionary *json = [NSJSONSerialization JSONObjectWithData:jsonData options:NSJSONReadingMutableContainers error:&e];
        
        if (json==nil) {
            self.activities = @[];
            self.success = false;
            RZLog(RZLogError, @"parsing failed %@", e);
        }else{
            NSArray * activityList = json[@"activityList"];
            NSMutableArray * found = [NSMutableArray array];
            if ([activityList isKindOfClass:[NSArray class]]) {
                for (NSDictionary * one in activityList) {
                    if ([one isKindOfClass:[NSDictionary class]]) {
                        if( one[@"cs_activity_id"] ){
                            NSString * aId = [[GCService service:gcServiceConnectStats] activityIdFromServiceId:one[@"cs_activity_id"]];
                            if ([aId isKindOfClass:[NSString class]]) {
                                GCActivity * act = [[GCActivity alloc] initWithId:aId andConnectStatsData:one];
                                if( one[@"cs_parent_activity_id"]){
                                    act.parentId = [[GCService service:gcServiceConnectStats] activityIdFromServiceId:one[@"cs_parent_activity_id"]];
                                }
                                [found addObject:act];
                                [act release];
                            }
                        }else{
                            RZLog(RZLogInfo, @"No activity Id %@", one);
                        }
                    }
                }
                self.success = true;
            }
            self.activities = found;
            self.historyPermissionNeeded = [GCConnectStatsSearchJsonParser historyPermissionNeededInAnswer:json];
            id health = json[@"health"];
            self.healthStatus = [health isKindOfClass:[NSString class]] ? health : nil;
            id healthHistory = json[@"health_history"];
            self.healthHistoryStatus = [healthHistory isKindOfClass:[NSString class]] ? healthHistory : nil;

            NSDictionary * paging = json[@"paging"];
            if( [paging isKindOfClass:[NSDictionary class]] ){
                id maxId = paging[@"max_activity_id"];
                // integer from the server, accept a string too
                if( [maxId isKindOfClass:[NSNumber class]] || [maxId isKindOfClass:[NSString class]] ){
                    self.maxActivityId = @([maxId integerValue]);
                }
                id more = paging[@"more"];
                if( [more isKindOfClass:[NSNumber class]] || [more isKindOfClass:[NSString class]] ){
                    self.more = [more boolValue];
                }
            }
        }
    }
    return self;
}

+(BOOL)historyPermissionNeededInAnswer:(NSDictionary*)json{
    id backfill = json[@"backfill"];
    return [backfill isKindOfClass:[NSString class]] && [backfill isEqualToString:@"needs_permission"];
}

-(NSString*)description{
    return [NSString stringWithFormat:@"<%@: %@ %@ activities%@>",
            NSStringFromClass([self class]),
            self.success ? @"success" : @"failed",
            @(self.activities.count),
            self.maxActivityId ? [NSString stringWithFormat:@" max_activity_id=%@%@", self.maxActivityId, self.more ? @" more" : @""] : @""
            ];
}

-(BOOL)cursorSupported{
    return self.maxActivityId != nil;
}

-(void)dealloc{
    [_activities release];
    [_maxActivityId release];
    [_healthStatus release];
    [_healthHistoryStatus release];
    [super dealloc];
}

-(NSUInteger)parsedCount{
    return self.activities.count;
}

@end
