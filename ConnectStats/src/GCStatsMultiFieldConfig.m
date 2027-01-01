//  MIT Licence
//
//  Created on 13/07/2014.
//
//  Copyright (c) 2014 Brice Rosenzweig.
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

#import "GCStatsMultiFieldConfig.h"
#import "GCAppGlobal.h"
#import "ConnectStats-Swift.h"

@interface GCStatsMultiFieldConfig ()
@property (nonatomic,retain) GCStatsCalendarAggregationConfig * calendarConfig;
@end

@implementation GCStatsMultiFieldConfig

-(GCStatsMultiFieldConfig*)init{
    self = [super init];
    if( self ){
        self.viewConfig = gcStatsViewConfigAll;
        self.viewChoice = gcViewChoiceSummary;
        self.calendarConfig = [GCStatsCalendarAggregationConfig globalConfigFor:NSCalendarUnitWeekOfYear];
        self.activityTypeSelection = RZReturnAutorelease([[GCActivityTypeSelection alloc] initWithActivityTypeDetail:GCActivityType.all matchPrimaryType:true]);
    }
    return self;
}

-(void)dealloc{
    [_activityTypeSelection release];
    [_calendarConfig release];
    [super dealloc];
}

+(GCStatsMultiFieldConfig*)fieldListConfigFrom:(GCStatsMultiFieldConfig*)other{
    GCStatsMultiFieldConfig * rv = [[[GCStatsMultiFieldConfig alloc] init] autorelease];
    if (rv) {
        if (other!=nil) {
            rv.activityTypeSelection = RZReturnAutorelease([[GCActivityTypeSelection alloc] initWithSelection:other.activityTypeSelection]);
            rv.viewChoice = other.viewChoice;
            rv.useFilter = other.useFilter;
            rv.viewConfig = other.viewConfig;
            rv.graphChoice = other.graphChoice;
            rv.comparisonMetric = other.comparisonMetric;
            rv.calendarConfig = [GCStatsCalendarAggregationConfig configFrom:other.calendarConfig];
        }else{
            rv.viewConfig = gcStatsViewConfigUnused;
            rv.viewChoice = gcViewChoiceSummary;
            rv.graphChoice = gcGraphChoiceBarGraph;
            rv.comparisonMetric = gcComparisonMetricNone;
            rv.calendarConfig = [GCStatsCalendarAggregationConfig globalConfigFor:kCalendarUnitNone];
            rv.activityTypeSelection = RZReturnAutorelease([[GCActivityTypeSelection alloc] initWithActivityTypeDetail:[[[GCAppGlobal organizer] currentActivity] activityTypeDetail]
                                                                                                      matchPrimaryType:true]);
        }
    }
    return rv;
}

-(GCActivityType*)activityTypeDetail {
    return self.activityTypeSelection.activityTypeDetail;
}

-(NSString*)description{
    return [NSString stringWithFormat:@"<%@: %@ view:%@ calUnit:%@ config:%@ period:%@ gr:%@ comp:%@>", NSStringFromClass([self class]),
            self.activityType,
            self.viewChoiceKey,
            self.calendarConfig.calendarUnitKey,
            self.viewConfigKey,
            self.calendarConfig.periodTypeKey,
            self.graphChoiceKey,
            self.comparisonMetricKey
            ];
}

-(NSString*)activityType{
    return self.activityTypeDetail.primaryActivityType.key;
}

-(BOOL)isEqual:(GCStatsMultiFieldConfig*)object{
    if( [object isKindOfClass:[GCStatsMultiFieldConfig class]]){
        return [self isEqualToConfig:object];
    }else{
        return FALSE;
    }
}

-(BOOL)isEqualToConfig:(GCStatsMultiFieldConfig*)other{
    return(
           [self.activityTypeSelection isEqualToSelection:other.activityTypeSelection] &&
           self.viewChoice==other.viewChoice &&
           self.useFilter == other.useFilter &&
           self.viewConfig==other.viewConfig &&
           self.historyStats==other.historyStats &&
           self.graphChoice == other.graphChoice &&
           self.comparisonMetric == other.comparisonMetric &&
           [self.calendarConfig isEqualToConfig:other.calendarConfig]
           );
}

-(gcHistoryStats)historyStats{
    return self.calendarConfig.historyStats;
}

-(NSString*)viewChoiceKey{
    switch (self.viewChoice) {
        case gcViewChoiceFields:
            return @"all";
        case gcViewChoiceCalendar:
            return @"calendar";
        case gcViewChoiceSummary:
            return @"summary";
    }
    return nil;
}

-(NSString*)viewConfigKey{
    switch(self.viewConfig){
        case gcStatsViewConfigAll:
            return @"all";
        case gcStatsViewConfigLast3M:
            return @"last3m";
        case gcStatsViewConfigLast6M:
            return @"last6m";
        case gcStatsViewConfigLast1Y:
            return @"last1y";
        case gcStatsViewConfigUnused:
            return @"unused";
    }
    return nil;
}

-(NSString*)comparisonMetricKey{
    switch( self.comparisonMetric ){
        case gcComparisonMetricValue:
            return @"value";
        case gcComparisonMetricPercent:
            return @"percent";
        case gcComparisonMetricValueDifference:
            return @"valuediff";
        case gcComparisonMetricNone:
        default:
            return @"none";
    }
}

-(NSString*)graphChoiceKey{
    return self.graphChoice == gcGraphChoiceCumulative ? @"cum" : @"bar";
}


-(NSDate*)selectAfterDateFrom:(NSDate*)lastDate{
    NSDate * afterDate = nil;
    NSString * compstr = nil;
    if (self.viewChoice == gcViewChoiceFields ||self.viewChoice == gcViewChoiceSummary) {
        switch (self.historyStats) {
            case gcHistoryStatsMonth:
                compstr = @"-1Y";
                break;
            case gcHistoryStatsWeek:
                compstr = @"-3M";
                break;
            case gcHistoryStatsYear:
                compstr = @"-5Y";
                break;
            case gcHistoryStatsAll:
            case gcHistoryStatsEnd:
                compstr = nil;
                break;
        }
    }else{
        switch (self.viewConfig) {
            case gcStatsViewConfigLast1Y:
                compstr = @"-1Y";
                break;
            case gcStatsViewConfigLast3M:
                compstr = @"-3M";
                break;
            case gcStatsViewConfigLast6M:
                compstr = @"-6M";
                break;
            case gcStatsViewConfigAll:
            case gcStatsViewConfigUnused:
                break;
        }
    }
    if (compstr) {
        afterDate = [lastDate dateByAddingGregorianComponents:[NSDateComponents dateComponentsFromString:compstr]];
    }
    return afterDate;
}

@end
