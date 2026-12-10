//  MIT License
//
//  Created on 10/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

#import "GCTestOneFieldLegacy.h"
#import "GCField.h"
#import "GCActivity.h"
#import "GCActivitiesOrganizer.h"
#import "GCStatsMultiFieldConfig.h"
#import "GCStatsOneFieldConfig.h"
#import "GCStatsCalendarAggregationConfig.h"
#import "GCHistoryFieldDataSerie.h"
#import "GCHistoryFieldDataSerieConfig.h"
#import "GCHistoryAggregatedStats.h"
#import "GCHistoryAggregatedDataHolder.h"
#import "GCHistoryPerformanceAnalysis.h"
#import "GCSimpleGraphCachedDataSource+Templates.h"
@import RZUtils;
@import RZUtilsTouch;

@implementation GCTestOneFieldLegacy

+(NSString*)x:(double)x dated:(BOOL)dated{
    if (dated) {
        NSISO8601DateFormatter * formatter = RZReturnAutorelease([[NSISO8601DateFormatter alloc] init]);
        return [formatter stringFromDate:[NSDate dateWithTimeIntervalSinceReferenceDate:x]];
    }
    return [NSString stringWithFormat:@"%.4f", x];
}

+(NSString*)summary:(GCStatsDataSerie*)serie dated:(BOOL)dated{
    NSUInteger n = 0;
    double sum = 0.;
    GCStatsDataPoint * first = nil;
    GCStatsDataPoint * last = nil;
    for (GCStatsDataPoint * point in serie) {
        if (!point.hasValue || !isfinite(point.y_data)) {
            continue;
        }
        n++;
        sum += point.y_data;
        if (first == nil) {
            first = point;
        }
        last = point;
    }
    if (n == 0) {
        return @"n=0";
    }
    return [NSString stringWithFormat:@"n=%lu first=%@,%.4f last=%@,%.4f sum=%.4f", (unsigned long)n,
            [self x:first.x_data dated:dated], first.y_data, [self x:last.x_data dated:dated], last.y_data, sum];
}

+(GCStatsOneFieldConfig*)oneField:(GCField*)field xField:(GCField*)xField config:(GCStatsMultiFieldConfig*)config{
    return [GCStatsOneFieldConfig configFromMultiFieldConfig:config forY:field andX:xField];
}

+(NSArray<NSString*>*)historyFor:(GCField*)field config:(GCStatsMultiFieldConfig*)config organizer:(GCActivitiesOrganizer*)organizer{
    GCStatsOneFieldConfig * one = [self oneField:field xField:nil config:config];
    GCHistoryFieldDataSerie * serie = [GCHistoryFieldDataSerie historyFieldDataSerieLoadedFromConfig:one.historyConfig andOrganizer:organizer];
    GCSimpleGraphCachedDataSource * cache = [one.multiFieldConfig dataSourceForFieldDataSerie:serie];
    BOOL dated = one.multiFieldConfig.graphChoice == gcGraphChoiceBarGraph;
    NSMutableSet<NSString*>* rv = [NSMutableSet set];
    for (GCSimpleGraphDataHolder * holder in cache.series) {
        [rv addObject:[self summary:holder.dataSerie dated:dated]];
    }
    return [rv.allObjects sortedArrayUsingSelector:@selector(compare:)];
}

+(NSArray<NSString*>*)scatterFor:(GCField*)field xField:(GCField*)xField config:(GCStatsMultiFieldConfig*)config organizer:(GCActivitiesOrganizer*)organizer{
    GCStatsOneFieldConfig * one = [self oneField:field xField:xField config:config];
    GCHistoryFieldDataSerie * serie = [GCHistoryFieldDataSerie historyFieldDataSerieLoadedFromConfig:one.historyConfig andOrganizer:organizer];
    // GCStatsOneFieldViewController calculateXY
    GCHistoryFieldDataSerieConfig * configXY = one.historyConfigXY;
    configXY.fromDate = [one.multiFieldConfig selectAfterDateFrom:serie.lastDate];
    GCHistoryFieldDataSerie * xy = [GCHistoryFieldDataSerie historyFieldDataSerieLoadedFromConfig:configXY andOrganizer:organizer];
    GCSimpleGraphCachedDataSource * cache = [GCSimpleGraphCachedDataSource scatterPlotCacheFrom:xy];
    NSMutableArray<NSString*>* rv = [NSMutableArray array];
    for (GCSimpleGraphDataHolder * holder in cache.series) {
        [rv addObject:[self summary:holder.dataSerie dated:NO]];
    }
    // The points summed on x too: the y sum alone would not see a wrong pairing.
    double sumX = 0.;
    for (GCStatsDataPoint * point in [xy dataSerie:0]) {
        sumX += point.x_data;
    }
    [rv addObject:[NSString stringWithFormat:@"sumX=%.4f %@ %@", sumX, [xy xUnit].key, [xy yUnit:0].key]];
    return rv;
}

+(NSString*)histogramFor:(GCField*)field config:(GCStatsMultiFieldConfig*)config organizer:(GCActivitiesOrganizer*)organizer{
    GCStatsOneFieldConfig * one = [self oneField:field xField:nil config:config];
    GCHistoryFieldDataSerie * serie = [GCHistoryFieldDataSerie historyFieldDataSerieLoadedFromConfig:one.historyConfig andOrganizer:organizer];
    GCSimpleGraphCachedDataSource * cache = [GCSimpleGraphCachedDataSource fieldHistoryHistogramFrom:serie width:375.];
    return [self summary:cache.series.firstObject.dataSerie dated:NO];
}

+(NSArray<NSString*>*)performanceFor:(GCField*)field organizer:(GCActivitiesOrganizer*)organizer{
    NSDate * from = [[organizer lastActivity].date dateByAddingGregorianComponents:[NSDateComponents dateComponentsFromString:@"-6m"]];
    GCHistoryPerformanceAnalysis * analysis = [GCHistoryPerformanceAnalysis performanceAnalysisFromDate:from forField:field];
    [analysis useOrganizer:organizer];
    [analysis calculate];
    if ([analysis isEmpty]) {
        return @[ @"none" ];
    }
    return @[ [self summary:analysis.longTermSerie.serie dated:YES], [self summary:analysis.shortTermSerie.serie dated:YES] ];
}

+(NSString*)stat:(gcAggregatedType)type{
    switch (type) {
        case gcAggregatedSum: return @"sum";
        case gcAggregatedAvg: return @"avg";
        case gcAggregatedWvg: return @"wvg";
        case gcAggregatedMax: return @"max";
        case gcAggregatedCnt: return @"cnt";
        case gcAggregatedMin: return @"min";
        default: return @"?";
    }
}

+(NSArray<NSString*>*)periodsFor:(GCField*)field xField:(GCField*)xField config:(GCStatsMultiFieldConfig*)config organizer:(GCActivitiesOrganizer*)organizer{
    GCStatsOneFieldConfig * one = [self oneField:field xField:xField config:config];
    // GCStatsOneFieldViewController calculate
    GCStatsCalendarAggregationConfig * calendarConfig = one.calendarConfig;
    GCHistoryAggregatedStats * stats = [GCHistoryAggregatedStats aggregatedStatsForActivityTypeSelection:one.multiFieldConfig.activityTypeSelection];
    [stats setActivities:organizer.activities andFields:one.fieldsForAggregation];
    [stats aggregate:calendarConfig.calendarUnit
       referenceDate:calendarConfig.referenceDate
              cutOff:calendarConfig.cutOff
          ignoreMode:one.multiFieldConfig.activityTypeDetail.ignoreMode];
    NSISO8601DateFormatter * formatter = RZReturnAutorelease([[NSISO8601DateFormatter alloc] init]);
    NSMutableArray<NSString*>* rv = [NSMutableArray array];
    // GCCellGrid setupAggregatedComparison: the statistics and their filter.
    for (GCHistoryAggregatedDataHolder * holder in stats) {
        gcAggregatedType preferred = [holder preferredAggregatedTypeForField:field];
        NSArray<NSNumber*>* order = preferred == gcAggregatedWvg ? @[ @(preferred), @(gcAggregatedMax), @(gcAggregatedCnt), @(gcAggregatedMin) ]
            : @[ @(preferred), @(gcAggregatedMax), @(gcAggregatedCnt), @(gcAggregatedWvg), @(gcAggregatedMin) ];
        NSMutableArray<NSString*>* parts = [NSMutableArray arrayWithObject:holder.date ? [formatter stringFromDate:holder.date] : @"-"];
        for (NSNumber * one in order) {
            gcAggregatedType type = one.integerValue;
            GCNumberWithUnit * nu = type == preferred ? [holder preferredNumberWithUnit:field] : [holder numberWithUnit:field statType:type];
            if (nu && [nu isValidValue] && nu.value != 0.0) {
                [parts addObject:[NSString stringWithFormat:@"%@=%.4f %@", [self stat:type], nu.value, nu.unit.key]];
            }
        }
        [rv addObject:[parts componentsJoinedByString:@" "]];
    }
    return rv;
}

@end
