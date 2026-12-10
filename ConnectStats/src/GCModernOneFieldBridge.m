//  MIT License
//
//  Created on 10/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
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

#import "GCModernOneFieldBridge.h"
#import "GCModernStatsBridge.h"
#import "GCActivity.h"
#import "GCField.h"
#import "GCFields.h"
#import "GCFieldsForCategory.h"
#import "GCHistoryFieldDataSerie.h"
#import "GCHistoryFieldDataSerieConfig.h"
#import "GCHistoryAggregatedStats.h"
#import "GCHistoryPerformanceAnalysis.h"
#import "GCStatsMultiFieldConfig.h"
#import "GCStatsCalendarAggregationConfig.h"
#import "GCActivitiesOrganizer.h"
#import "ConnectStats-Swift.h"
@import RZUtils;

@implementation GCModernOneFieldBridge

#pragma mark - Fields

+(nullable GCField*)defaultXFieldFor:(GCField*)field allFields:(NSArray<GCField*>*)allFields{
    // As GCModernStatsBridge fieldStatisticsControllerForConfig: (the legacy fields view).
    return [GCViewConfig nextFieldForGraph:nil fieldOrder:[GCViewConfig validChoicesForGraphIn:allFields] differentFrom:field];
}

+(NSArray<GCField*>*)xFieldChoicesFor:(GCField*)field allFields:(NSArray<GCField*>*)allFields{
    // The legacy full screen scatter cycles validChoicesForGraphIn: over the fields in the
    // order of the Fields view (GCStatsMultiFieldGraphViewController nextConfig).
    NSMutableArray<GCField*>* ordered = [NSMutableArray arrayWithCapacity:allFields.count];
    for (GCFieldsForCategory * category in [GCFields categorizeAndOrderFields:allFields]) {
        [ordered addObjectsFromArray:category.fields];
    }
    NSMutableArray<GCField*>* rv = [NSMutableArray arrayWithCapacity:ordered.count];
    for (GCField * one in [GCViewConfig validChoicesForGraphIn:ordered]) {
        if (![one isEqualToField:field]) {
            [rv addObject:one];
        }
    }
    return rv;
}

#pragma mark - Series

+(GCHistoryFieldDataSerie*)historyForField:(GCField*)field config:(GCStatsMultiFieldConfig*)config organizer:(GCActivitiesOrganizer*)organizer{
    // GCStatsOneFieldConfig historyConfig
    GCHistoryFieldDataSerieConfig * serieConfig = [GCHistoryFieldDataSerieConfig configWithField:field xField:nil filter:config.useFilter fromDate:nil];
    return [GCHistoryFieldDataSerie historyFieldDataSerieLoadedFromConfig:serieConfig andOrganizer:organizer];
}

+(nullable GCHistoryFieldDataSerie*)scatterForField:(GCField*)field
                                             xField:(nullable GCField*)xField
                                             config:(GCStatsMultiFieldConfig*)config
                                            history:(GCHistoryFieldDataSerie*)history
                                          organizer:(GCActivitiesOrganizer*)organizer{
    if (xField == nil) {
        return nil;
    }
    // GCStatsOneFieldViewController calculateXY: historyConfigXY from the lookback.
    GCHistoryFieldDataSerieConfig * serieConfig = [GCHistoryFieldDataSerieConfig configWithField:field xField:xField filter:config.useFilter fromDate:nil];
    serieConfig.fromDate = [config selectAfterDateFrom:history.lastDate];
    return [GCHistoryFieldDataSerie historyFieldDataSerieLoadedFromConfig:serieConfig andOrganizer:organizer];
}

+(nullable GCStatsDataSerie*)regressionFor:(GCHistoryFieldDataSerie*)scatter{
    // GCSimpleGraphCachedDataSource scatterPlotCacheFrom:
    GCStatsDataSerie * points = [scatter dataSerie:0];
    if (points.count < 2) {
        return nil;
    }
    GCStatsLinearFunction * reg = [points regression];
    GCStatsDataSerie * line = [reg valueForXIn:points];
    [line sortByX];
    return line;
}

#pragma mark - History graph

/// GCSimpleGraphCachedDataSource barGraphView:calendarConfig:after: (the points; the legacy
/// pads empty periods with points without value, which a bar chart does not need).
+(GCModernStatsLine*)barsFor:(GCHistoryFieldDataSerie*)fieldserie
              calendarConfig:(GCStatsCalendarAggregationConfig*)calendarConfig
                       after:(nullable NSDate*)afterdate{
    NSDictionary * dict = [fieldserie.history.serie aggregatedStatsByCalendarUnit:calendarConfig.calendarUnit
                                                                    referenceDate:calendarConfig.referenceDate
                                                                      andCalendar:calendarConfig.calendar];
    GCStatsDataSerie * serie = nil;
    if ([fieldserie.config.activityField canSum]) {
        serie = dict[STATS_SUM];
    }else{
        serie = dict[STATS_AVG];
    }
    NSMutableArray<GCStatsDataPoint*>* kept = [NSMutableArray arrayWithCapacity:serie.count];
    for (GCStatsDataPoint * point in serie) {
        if (afterdate && [point.date compare:afterdate] == NSOrderedAscending) {
            continue;
        }
        [kept addObject:point];
    }
    GCModernStatsLine * line = RZReturnAutorelease([[GCModernStatsLine alloc] init]);
    line.serie = [GCStatsDataSerie dataSerieWithPoints:kept];
    line.unit = fieldserie.history.unit;
    return line;
}

/// GCSimpleGraphCachedDataSource calendarView:calendarConfig:graphChoice: for a y only
/// serie: one line per period, newest first, accumulated.
+(NSArray<GCModernStatsLine*>*)cumulativeFor:(GCHistoryFieldDataSerie*)fieldserie
                              calendarConfig:(GCStatsCalendarAggregationConfig*)calendarConfig{
    NSDictionary<NSDate*,GCStatsDataSerie*>* dict = [fieldserie.history.serie rescaleWithinCalendarUnit:calendarConfig.calendarUnit
                                                                                                  merged:NO
                                                                                           referenceDate:calendarConfig.referenceDate
                                                                                             andCalendar:calendarConfig.calendar];
    gcStatsRunning which = gcStatsRunningAvg;
    if( [fieldserie.field canSum] ){
        which = gcStatsRunningSum;
    }else if( [fieldserie.field isMax] ){
        which = gcStatsRunningMax;
    }else if( [fieldserie.field isMin] ){
        which = gcStatsRunningMin;
    }
    NSArray<NSDate*>* keys = [dict.allKeys sortedArrayUsingComparator:^(NSDate * a, NSDate * b){
        return [b compare:a];
    }];
    NSMutableArray<GCModernStatsLine*>* lines = [NSMutableArray arrayWithCapacity:keys.count];
    for (NSDate * key in keys) {
        GCModernStatsLine * line = RZReturnAutorelease([[GCModernStatsLine alloc] init]);
        line.start = key;
        line.serie = [dict[key] running:which];
        line.unit = fieldserie.history.unit;
        [lines addObject:line];
    }
    return lines;
}

+(NSArray<GCModernStatsLine*>*)historyLinesFor:(GCHistoryFieldDataSerie*)fieldserie
                                calendarConfig:(GCStatsCalendarAggregationConfig*)calendarConfig
                                   graphChoice:(gcGraphChoice)graphChoice
                                         after:(nullable NSDate*)afterdate{
    if (graphChoice == gcGraphChoiceBarGraph) {
        return @[ [self barsFor:fieldserie calendarConfig:calendarConfig after:afterdate] ];
    }
    // The legacy cumulative graph ignores the lookback.
    return [self cumulativeFor:fieldserie calendarConfig:calendarConfig];
}

+(GCModernStatsAnalysis*)historyGraphFor:(GCHistoryFieldDataSerie*)history
                                  config:(GCStatsMultiFieldConfig*)config
                                  cutOff:(nullable NSDate*)cutOff{
    GCModernStatsAnalysis * rv = RZReturnAutorelease([[GCModernStatsAnalysis alloc] init]);
    if (history == nil || [history isEmpty]) {
        return rv;
    }
    // GCStatsMultiFieldConfig dataSourceForFieldDataSerie:, calendar view.
    NSCalendarUnit calunit = config.calendarConfig.calendarUnit;
    gcGraphChoice choice = config.graphChoice == gcGraphChoiceCumulative ? gcGraphChoiceCumulative : gcGraphChoiceBarGraph;
    NSDate * afterdate = [config selectAfterDateFrom:history.lastDate];
    NSArray<GCModernStatsLine*>* full = [self historyLinesFor:history
                                               calendarConfig:[config.calendarConfig equivalentConfigFor:calunit]
                                                  graphChoice:choice
                                                        after:afterdate];
    rv.calendarUnit = calunit;
    if (config.calendarConfig.periodType == gcPeriodToDate && cutOff != nil) {
        GCHistoryFieldDataSerie * cut = [history serieWithCutOff:cutOff inCalendarUnit:calunit withReferenceDate:nil];
        NSArray<GCModernStatsLine*>* main = [self historyLinesFor:cut
                                                   calendarConfig:config.calendarConfig
                                                      graphChoice:choice
                                                            after:afterdate];
        for (GCModernStatsLine * line in full) {
            line.secondary = true;
        }
        rv.lines = [main arrayByAddingObjectsFromArray:full];
    }else{
        rv.lines = full;
    }
    return rv;
}

+(nullable GCStatsDataSerie*)histogramFor:(GCHistoryFieldDataSerie*)history buckets:(NSUInteger)buckets{
    return [[history dataSerie:0] histogramWith:buckets];
}

+(GCModernStatsAnalysis*)performanceForField:(GCField*)field organizer:(GCActivitiesOrganizer*)organizer{
    GCModernStatsAnalysis * rv = RZReturnAutorelease([[GCModernStatsAnalysis alloc] init]);
    NSDate * last = [organizer lastActivity].date;
    if (last == nil) {
        return rv;
    }
    // GCStatsOneFieldViewController secondaryGraphCell: six months to the last activity.
    NSDate * from = [last dateByAddingGregorianComponents:[NSDateComponents dateComponentsFromString:@"-6m"]];
    GCHistoryPerformanceAnalysis * analysis = [GCHistoryPerformanceAnalysis performanceAnalysisFromDate:from forField:field];
    [analysis useOrganizer:organizer];
    [analysis calculate];
    if ([analysis isEmpty]) {
        return rv;
    }
    GCModernStatsLine * fitness = RZReturnAutorelease([[GCModernStatsLine alloc] init]);
    fitness.label = NSLocalizedString(@"Fitness", @"Performance");
    fitness.serie = analysis.longTermSerie.serie;
    fitness.unit = analysis.longTermSerie.unit;
    GCModernStatsLine * fatigue = RZReturnAutorelease([[GCModernStatsLine alloc] init]);
    fatigue.label = NSLocalizedString(@"Fatigue", @"Performance");
    fatigue.serie = analysis.shortTermSerie.serie;
    fatigue.unit = analysis.shortTermSerie.unit;
    fatigue.secondary = true;
    rv.lines = @[ fitness, fatigue ];
    rv.title = [NSString stringWithFormat:NSLocalizedString(@"Performance %@", @"Graph Title"), analysis.seriesDescription];
    return rv;
}

#pragma mark - Periods

+(GCHistoryAggregatedStats*)periodsForField:(GCField*)field
                                     xField:(nullable GCField*)xField
                                     config:(GCStatsMultiFieldConfig*)config
                                     cutOff:(nullable NSDate*)cutOff
                                  organizer:(GCActivitiesOrganizer*)organizer{
    // GCStatsOneFieldConfig fieldsForAggregation
    NSString * activityType = config.activityType;
    NSMutableArray<GCField*>* fields = [NSMutableArray arrayWithObject:field];
    if (xField) {
        [fields addObject:xField];
    }
    GCField * distance = [GCField fieldForFlag:gcFieldFlagSumDistance andActivityType:activityType];
    GCField * duration = [GCField fieldForFlag:gcFieldFlagSumDuration andActivityType:activityType];
    if (distance) {
        [fields addObject:distance];
    }
    if (duration) {
        [fields addObject:duration];
    }
    [fields addObjectsFromArray:field.relatedFields];

    // GCStatsOneFieldViewController calculate: every activity, not the list search.
    GCStatsCalendarAggregationConfig * calendarConfig = config.calendarConfig;
    GCHistoryAggregatedStats * stats = [GCHistoryAggregatedStats aggregatedStatsForActivityTypeSelection:config.activityTypeSelection];
    [stats setActivities:organizer.activities andFields:fields];
    [stats aggregate:calendarConfig.calendarUnit
       referenceDate:calendarConfig.referenceDate
              cutOff:calendarConfig.periodType == gcPeriodToDate ? cutOff : nil
          ignoreMode:config.activityTypeDetail.ignoreMode];
    return stats;
}

@end
