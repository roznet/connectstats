//  MIT Licence
//
//  Created on 21/09/2012.
//
//  Copyright (c) 2012 Brice Rosenzweig.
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

#import "GCViewConfig.h"
#import "GCGarminRequest.h"
#import "GCAppGlobal.h"
#import "GCFieldCache.h"
#import "GCStatsCalendarAggregationConfig.h"

static NSArray * _unitSystems = nil;

@implementation GCViewConfig



#pragma mark - Fields




+(NSDictionary<NSString*,NSString*>*)validFieldsDefaultMap{
    return  @{
             @"backhands"            : @"heatmap_backhands_center",
             @"backhands_flat"       : @"heatmap_backhands_center" ,
             @"backhands_lifted"     : @"heatmap_backhands_center" ,
             @"backhands_sliced"     : @"heatmap_backhands_center" ,
             @"first_serves"         : @"heatmap_serves_center",
             @"first_serves_effect"  : @"heatmap_serves_center",
             @"first_serves_flat"    : @"heatmap_serves_center",
             @"forehands"            : @"heatmap_forehands_center",
             @"forehands_flat"       : @"heatmap_forehands_center",
             @"forehands_lifted"     : @"heatmap_forehands_center",
             @"heatmap_all_center"   : @"forehands",
             @"heatmap_backhands_center":@"backhands",
             @"heatmap_forehands_center":@"forehands",
             @"heatmap_serves_center":@"serves",
             @"heatmap_smash_center" :@"serves",
             @"second_serves"        :@"heatmap_serves_center",
             @"second_serves_effect" :@"heatmap_serves_center",
             @"second_serves_flat"   :@"heatmap_serves_center",
             @"serves"               :@"heatmap_serves_center",
             @"serves_effect"        :@"heatmap_serves_center",
             @"serves_flat"          :@"heatmap_serves_center",
             @"shots"                :@"SumDuration",
             @"smash"                :@"heatmap_smash_center"
             };


}

//NEWTRACKFIELD EDIT HERE to ensure displayed in the right order
+(NSArray<GCField*>*)validChoicesForGraphIn:(NSArray<GCField*>*)choices{
    NSDictionary * valid = @{@"WeightedMeanPace":               @1,
                             @"WeightedMeanHeartRate":          @2,
                             @"WeightedMeanRunCadence":         @3,
                             @"SumDistance":                    @20,
                             @"SumDuration":                    @30,
                             @"WeightedMeanBikeCadence":        @10,
                             @"WeightedMeanPower":              @11,
                             @"WeightedMeanSwimCadence":        @12,
                             @"WeightedMeanVerticalOscillation":@13,
                             @"WeightedMeanGroundContactTime":  @14,
                             @"__healthweight":                 @150
                             };
    NSDictionary<NSString*,NSString*> * validmap = [GCViewConfig validFieldsDefaultMap];

    NSMutableArray * rv = [NSMutableArray arrayWithCapacity:valid.count];
    for (GCField * one in choices) {
        if ([one isKindOfClass:[GCField class]]){
            if (valid[one.key] || validmap[one.key]) {
                [rv addObject:one];
            }
        }else {
            RZLog(RZLogError, @"Got invalid input %@", one);
        }
    }
    [rv sortUsingComparator:^(GCField * o1, GCField * o2){
        int i1 = [valid[o1.key] intValue];
        int i2 = [valid[o2.key] intValue];

        NSString * m1 = validmap[o1.key];
        NSString * m2 = validmap[o2.key];

        if (m1) {
            i1 = -1;
        }
        if (m2) {
            i2 = -1;
        }

        if (i1 == i2) {
            return  [o1 compare:o2];
        }
        if (i1 == 0) {
            return NSOrderedDescending;
        }else if(i2 == 0){
            return NSOrderedAscending;
        }
        return (NSComparisonResult)(i1 > i2 ? NSOrderedDescending : NSOrderedAscending);
    }];

    return rv;
}

+(GCField*)nextFieldForGraph:(GCField*)currField fieldOrder:(NSArray<GCField*>*)choices differentFrom:(GCField*)avoid{
    // special override defaults
    NSDictionary<NSString*,NSString*> * defaultMap = [GCViewConfig validFieldsDefaultMap];

    if (currField==nil && defaultMap[avoid.key]) {
        GCField * rv = [GCField fieldForKey:defaultMap[avoid.key] andActivityType:avoid.activityType];
        if ([choices containsObject:rv]) {
            return rv;
        }
    }

    NSUInteger i = 0;
    if (currField) {
        for (i=0; i<choices.count; i++) {
            if ([currField isEqualToField:choices[i]]) {
                break;
            }
        }
        if (i<choices.count-1) {
            i++;
        }else{
            i=0;
        }
    }
    NSUInteger n = 0;
    GCField * nextX = nil;

    GCField * avoid2 = nil;
    if( avoid && [avoid.key hasSuffix:@"Speed"] ){
        avoid2 = [GCField fieldForFlag:gcFieldFlagWeightedMeanSpeed andActivityType:avoid.activityType];
    }else if ( avoid && [avoid.key hasSuffix:@"Pace"]){
        avoid2 = [GCField fieldForFlag:gcFieldFlagWeightedMeanSpeed andActivityType:avoid.activityType];
    }

    while (nextX==nil && n<choices.count) {
        n++;
        GCField * candidate = choices[i];
        if ( (avoid &&[candidate isEqualToField:avoid]) || (avoid2 && [candidate isEqualToField:avoid2]) ) {
            if (i<choices.count-1) {
                i++;
            }else{
                i=0;
            }
        }else{
            nextX = candidate;
        }
    }
    return nextX;
}

#pragma mark - Other


+(NSArray*)languageSettingChoices{
    NSMutableArray * rv = [NSMutableArray arrayWithArray:@[
                                                           NSLocalizedString(@"As Downloaded", @"Language Choice"),
                                                           NSLocalizedString(@"System", @"Language Choice"),
                                                           ]];
    [rv addObjectsFromArray:[GCFieldCache availableLanguagesNames]];
    return rv;
}


+(NSArray*)weekStartDescriptions{
    return @[ @"Sunday", @"Monday" ];
}

+(NSUInteger)weekDayValue:(NSUInteger)idx{
    return idx+1;
}
+(NSUInteger)weekDayIndex:(NSUInteger)idx{
    if (idx > 0) {
        return idx-1;
    }
    return 1;
}


+(NSArray*)unitSystemDescriptions{
    if (_unitSystems == nil) {
        _unitSystems = @[NSLocalizedString(@"Default", @"Unit system name"),
                            NSLocalizedString(@"Metric", @"Unit system name"),
                            NSLocalizedString(@"Imperial", @"Unit system name")];
        [_unitSystems retain];
    }
    return _unitSystems;
}


+(NSString*)filterFor:(GCStatsCalendarAggregationConfig*)calendarConfig date:(NSDate*)date andActivityType:(NSString*)activityType{
    NSString * filter = nil;
    NSDateFormatter * dateFormatter = calendarConfig.dateFormatter;
    NSString * typeStr = [activityType isEqualToString:GC_TYPE_ALL] ? @"" : [NSString stringWithFormat:@"%@ ", activityType];

    if (calendarConfig.calendarUnit != NSCalendarUnitWeekOfYear) {
        filter = [NSString stringWithFormat:@"%@%@",typeStr,[dateFormatter stringFromDate:date]];
    }else{
        filter = [NSString stringWithFormat:@"%@weekof %@",typeStr,[dateFormatter stringFromDate:date]];
    }
    return filter;
}

+(void)setGarminDownloadSource:(gcGarminDownloadSource)source{
    BOOL garminOn = false;
    BOOL connectStatsOn = false;
    switch (source) {
        case gcGarminDownloadSourceGarminWeb:
            {
                garminOn = true;
                connectStatsOn = false;
                break;
            }
        case gcGarminDownloadSourceBoth:
            {
                garminOn = true;
                connectStatsOn = true;
                break;
            }
        case gcGarminDownloadSourceConnectStats:
            {
                garminOn = false;
                connectStatsOn = true;
                break;
            }
        case gcGarminDownloadSourceEnd:
            {
                garminOn = false;
                connectStatsOn = false;
                break;
            }
    }
    if( [GCGarminReqBase killSwitchTriggered] ){
        // Any source is ConnectStats, so a last source saved as the website can't block it
        garminOn = false;
        connectStatsOn = source != gcGarminDownloadSourceEnd;
    }
    [[GCAppGlobal profile] configSet:CONFIG_CONNECTSTATS_ENABLE boolVal:connectStatsOn];
    [[GCAppGlobal profile] configSet:CONFIG_GARMIN_ENABLE boolVal:garminOn];
}

+(NSArray*)validChoicesForConnectStatsNotificationType{
    static NSArray * rv = nil;
    if( rv==nil){
        rv = @[
            NSLocalizedString(@"Disabled", @"Notifications"),
            NSLocalizedString(@"New Activities", @"Notifications"),
        ];
        [rv retain];
    }
    return rv;
}

+(NSArray*)validChoicesForConnectStatsConfig{
    static NSArray * rv = nil;
    
    /*
     gcWebConnectStatsConfigProductionRozNet,
     gcWebConnectStatsConfigProductionConnectStatsApp,
     gcWebConnectStatsConfigRemoteTesting,
     gcWebConnectStatsConfigLocalProdTesting,
     gcWebConnectStatsConfigLocalDevTesting,
     gcWebConnectStatsConfigEnd
     */
    if( rv==nil){
        
        rv = @[ NSLocalizedString(@"Production roznet", @"ConnectStats Config"),
                NSLocalizedString(@"Production csapp", @"ConnectStats Config"),
                NSLocalizedString(@"Remote Testing", @"ConnectStats Config"),
                NSLocalizedString(@"Local Prod Testing", @"ConnectStats Config"),
                NSLocalizedString(@"Local Dev Testing", @"ConnectStats Config"),
                ];
        [rv retain];
    }
    return rv;
}

@end
