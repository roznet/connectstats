//  MIT License
//
//  Created on 03/12/2026 for ConnectStats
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

#import "GCModernStatsBridge.h"
#import "GCAppGlobal.h"
#import "GCActivity.h"
#import "GCField.h"
#import "GCFields.h"
#import "GCDerivedOrganizer.h"
#import "GCDerivedDataSerie.h"
#import "GCDerivedGroupedSeries.h"
#import "GCHistoryFieldDataSerie.h"
#import "GCHistoryFieldDataSerieConfig.h"
#import "GCStatsMultiFieldConfig.h"
#import "GCStatsMultiFieldViewController.h"
#import "GCStatsOneFieldConfig.h"
#import "GCStatsOneFieldViewController.h"
#import "GCStatsOneFieldGraphViewController.h"
#import "GCStatsCalendarAggregationConfig.h"
#import "GCHistoryPerformanceAnalysis.h"
#import "GCStatsDerivedHistory.h"
#import "GCStatsDerivedHistoryConfig.h"
#import "GCActivitiesOrganizer.h"
@import RZUtils;
@import RZUtilsTouch;

@implementation GCModernStatsLine
-(void)dealloc{
    [_start release];
    [_label release];
    [_point release];
    [_serie release];
    [_unit release];
    [super dealloc];
}
@end

@implementation GCModernStatsAnalysis
-(instancetype)init{
    self = [super init];
    if( self ){
        _lines = [@[] retain];
        _calendarUnit = NSCalendarUnitYear;
    }
    return self;
}
-(void)dealloc{
    [_title release];
    [_lines release];
    [super dealloc];
}
@end

@implementation GCModernStatsBridge

+(nullable GCDerivedDataSerie*)existingAllTimeSerie:(gcFieldFlag)flag activityType:(NSString*)activityType{
    NSArray<GCDerivedGroupedSeries*>* grouped = [[GCAppGlobal derived] groupedSeriesMatching:^(GCDerivedDataSerie * serie){
        return (BOOL)(serie.derivedType == gcDerivedTypeBestRolling &&
                      serie.derivedPeriod == gcDerivedPeriodAll &&
                      serie.fieldFlag == flag &&
                      [serie.activityType isEqualToString:activityType]);
    }];
    for (GCDerivedGroupedSeries * one in grouped) {
        for (GCDerivedDataSerie * serie in one.series) {
            if (serie.derivedPeriod == gcDerivedPeriodAll) {
                return serie;
            }
        }
    }
    return nil;
}

+(GCStatsDataSerieWithUnit*)bestRollingAllTimeForFieldFlag:(gcFieldFlag)flag activityType:(NSString*)activityType{
    GCDerivedDataSerie * serie = [self existingAllTimeSerie:flag activityType:activityType];
    if (serie == nil || serie.isEmpty) {
        return nil;
    }
    return serie.serieWithUnit;
}

/// Index of the point of the serie nearest to x.
+(NSUInteger)indexIn:(GCStatsDataSerieWithUnit*)serie nearestX:(double)x{
    NSUInteger best = NSNotFound;
    double bestDistance = INFINITY;
    for (NSUInteger i = 0; i < serie.count; i++) {
        double d = fabs([serie dataPointAtIndex:i].x_data - x);
        if (d < bestDistance) {
            bestDistance = d;
            best = i;
        }
    }
    return best;
}

+(GCActivity*)bestRollingActivityForFieldFlag:(gcFieldFlag)flag activityType:(NSString*)activityType atX:(double)x within:(NSArray<GCActivity*>*)activities{
    GCDerivedDataSerie * all = [self existingAllTimeSerie:flag activityType:activityType];
    if (all == nil || all.isEmpty) {
        return nil;
    }
    GCDerivedOrganizer * derived = [GCAppGlobal derived];
    NSUInteger index = [self indexIn:all.serieWithUnit nearestX:x];
    if (index == NSNotFound) {
        return nil;
    }
    // bestMatchingDerivedSerieFor: returns, at index i, the month serie that holds the
    // best of the all-time curve at its point i (GCDerivedOrganizer.h): same indexes.
    NSArray<GCDerivedDataSerie*>* months = [derived bestMatchingDerivedSerieFor:all completion:nil];
    if (index >= months.count) {
        RZLog(RZLogWarning, @"best rolling %@ %@ at %@: no month serie for point %@ of %@",
              @(flag), activityType, @(x), @(index), @(months.count));
        return nil;
    }
    GCDerivedDataSerie * month = months[index];
    NSUInteger monthIndex = [self indexIn:month.serieWithUnit nearestX:x];
    if (monthIndex == NSNotFound) {
        return nil;
    }
    NSArray<GCActivity*>* best = [derived bestMatchingActivitySerieFor:month within:activities completion:nil];
    if (monthIndex >= best.count) {
        RZLog(RZLogWarning, @"best rolling %@ %@ at %@: no activity for point %@ of %@",
              @(flag), activityType, @(x), @(monthIndex), @(best.count));
        return nil;
    }
    return best[monthIndex];
}

#pragma mark - Summary analyses

+(NSArray<GCField*>*)bestRollingFieldsForActivityType:(NSString*)activityType{
    // As GCStatsDerivedHistoryConfig availableDataSeries, which the legacy summary cycles.
    NSArray<GCDerivedGroupedSeries*>* grouped = [[GCAppGlobal derived] groupedSeriesMatching:^(GCDerivedDataSerie * serie){
        return (BOOL)(serie.derivedType == gcDerivedTypeBestRolling &&
                      serie.derivedPeriod == gcDerivedPeriodMonth &&
                      [serie.activityType isEqualToString:activityType]);
    }];
    NSMutableArray<GCField*>* rv = [NSMutableArray arrayWithCapacity:grouped.count];
    for (GCDerivedGroupedSeries * one in grouped) {
        if( one.field ){
            [rv addObject:one.field];
        }
    }
    return rv;
}

+(GCStatsDataSerieWithUnit*)bestRollingForField:(GCField*)field year:(BOOL)year date:(NSDate*)date{
    // A serie that is not registered gives its key only: the organizer's is the one with data.
    GCDerivedDataSerie * probe = [GCDerivedDataSerie derivedDataSerie:gcDerivedTypeBestRolling
                                                                field:field
                                                               period:year ? gcDerivedPeriodYear : gcDerivedPeriodMonth
                                                              forDate:date];
    GCDerivedDataSerie * serie = [[GCAppGlobal derived] derivedDataSerieForKey:probe.key];
    if (serie == nil || serie.isEmpty) {
        return nil;
    }
    GCStatsDataSerieWithUnit * rv = serie.serieWithUnit;
    return rv.serie.count > 0 ? rv : nil;
}

+(GCModernStatsAnalysis*)cumulativeForField:(GCField*)field config:(GCStatsMultiFieldConfig*)config organizer:(GCActivitiesOrganizer*)organizer{
    GCModernStatsAnalysis * rv = RZReturnAutorelease([[GCModernStatsAnalysis alloc] init]);
    GCHistoryFieldDataSerieConfig * serieConfig = [GCHistoryFieldDataSerieConfig configWithFilter:config.useFilter field:field];
    GCHistoryFieldDataSerie * fieldserie = [GCHistoryFieldDataSerie historyFieldDataSerieLoadedFromConfig:serieConfig andOrganizer:organizer];
    if (fieldserie == nil || [fieldserie isEmpty]) {
        return rv;
    }
    // As the legacy summary card (GCStatsMultiFieldViewController): per year, per month
    // under a year of data, then GCSimpleGraphCachedDataSource calendarView:.
    NSCalendarUnit unit = NSCalendarUnitYear;
    gcStatsRange range = [fieldserie.history.serie range];
    if (range.x_max - range.x_min < 3600.*24.*365.) {
        unit = NSCalendarUnitMonth;
    }
    GCStatsCalendarAggregationConfig * calendarConfig = [config.calendarConfig equivalentConfigFor:unit];
    NSDictionary<NSDate*,GCStatsDataSerie*>* dict = [fieldserie.history.serie rescaleWithinCalendarUnit:unit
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
    rv.lines = lines;
    rv.calendarUnit = unit;
    return rv;
}

+(GCModernStatsAnalysis*)performanceForActivityType:(NSString*)activityType organizer:(GCActivitiesOrganizer*)organizer{
    GCModernStatsAnalysis * rv = RZReturnAutorelease([[GCModernStatsAnalysis alloc] init]);
    NSDate * last = [organizer lastActivity].date;
    GCField * field = [GCField fieldForFlag:gcFieldFlagSumDistance andActivityType:activityType];
    if (last == nil || field == nil) {
        return rv;
    }
    // As the legacy summary card: six months to the last activity, distance.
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

+(GCModernStatsAnalysis*)derivedHistoryForField:(GCField*)field{
    GCModernStatsAnalysis * rv = RZReturnAutorelease([[GCModernStatsAnalysis alloc] init]);
    GCStatsDerivedHistoryConfig * config = [GCStatsDerivedHistoryConfig configForActivityType:field.activityType];
    // Select the field by cycling: setCurrentDerivedDataSerie: does not stop on a field it
    // does not find.
    NSUInteger available = [config availableDataSeries].count;
    for (NSUInteger i = 0; i < available; i++) {
        if ([config.currentDerivedDataSerie.field isEqualToField:field]) {
            break;
        }
        [config nextDerivedSerieField];
    }
    GCDerivedDataSerie * current = config.currentDerivedDataSerie;
    if (current == nil || ![current.field isEqualToField:field]) {
        return rv;
    }
    GCStatsDerivedHistory * analysis = [GCStatsDerivedHistory analysisWith:config];
    GCStatsSerieOfSerieWithUnits * serieOfSeries = [analysis serieOfSeries:[GCAppGlobal derived]];
    if (serieOfSeries == nil) {
        return rv;
    }
    // Same lines as the legacy card, which has one colour per point of pointsForGraphs.
    NSMutableArray<GCModernStatsLine*>* lines = [NSMutableArray array];
    for (GCStatsDerivedHistoryLine * one in [analysis linesFor:serieOfSeries maxPoints:analysis.pointsForGraphs.count]) {
        GCModernStatsLine * longTerm = RZReturnAutorelease([[GCModernStatsLine alloc] init]);
        longTerm.label = one.legend;
        longTerm.point = one.point;
        longTerm.serie = one.longTerm;
        longTerm.unit = one.unit;
        GCModernStatsLine * shortTerm = RZReturnAutorelease([[GCModernStatsLine alloc] init]);
        shortTerm.label = one.legend;
        shortTerm.point = one.point;
        shortTerm.serie = one.shortTerm;
        shortTerm.unit = one.unit;
        shortTerm.secondary = true;
        [lines addObject:longTerm];
        [lines addObject:shortTerm];
    }
    rv.lines = lines;
    rv.title = [analysis titleForField:field];
    return rv;
}

+(GCHistoryFieldDataSerie*)historyFieldDataSerieForConfig:(GCStatsMultiFieldConfig*)config field:(GCField*)field{
    GCHistoryFieldDataSerieConfig * serieConfig = [GCHistoryFieldDataSerieConfig configWithFilter:config.useFilter field:field];
    return [GCHistoryFieldDataSerie historyFieldDataSerieLoadedFromConfig:serieConfig andOrganizer:[GCAppGlobal organizer]];
}

+(UIViewController*)fieldStatisticsControllerForConfig:(GCStatsMultiFieldConfig*)config field:(GCField*)field allFields:(NSArray<GCField*>*)allFields{
    // As the legacy fields view: x is the next graphable field.
    GCField * xfield = [GCViewConfig nextFieldForGraph:nil fieldOrder:[GCViewConfig validChoicesForGraphIn:allFields] differentFrom:field];
    GCStatsOneFieldViewController * controller = RZReturnAutorelease([[GCStatsOneFieldViewController alloc] initWithStyle:UITableViewStylePlain]);
    controller.fieldOrder = [GCFields categorizeAndOrderFields:allFields];
    [controller setupForFieldListConfig:[GCStatsOneFieldConfig configFromMultiFieldConfig:config forY:field andX:xfield]];
    [UIViewController setupEdgeExtendedLayout:controller];
    return controller;
}

+(UIViewController*)historyGraphControllerForSerie:(GCHistoryFieldDataSerie*)serie config:(GCStatsMultiFieldConfig*)config graphChoice:(gcGraphChoice)graphChoice{
    GCStatsOneFieldGraphViewController * graph = RZReturnAutorelease([[GCStatsOneFieldGraphViewController alloc] initWithNibName:nil bundle:nil]);
    [graph setupForHistoryField:serie
                    graphChoice:graphChoice
                      andConfig:[GCStatsOneFieldConfig configFromMultiFieldConfig:config forY:serie.activityField andX:nil]];
    [graph setCanSum:true];
    [UIViewController setupEdgeExtendedLayout:graph];
    return graph;
}

+(UIViewController*)analysesControllerForConfig:(GCStatsMultiFieldConfig*)config{
    GCStatsMultiFieldViewController * controller = RZReturnAutorelease([[GCStatsMultiFieldViewController alloc] initWithStyle:UITableViewStylePlain]);
    GCStatsMultiFieldConfig * summary = [GCStatsMultiFieldConfig fieldListConfigFrom:config];
    summary.viewChoice = gcViewChoiceSummary;
    [controller startPushedWithConfig:summary];
    return controller;
}

+(NSString*)listFilterForConfig:(GCStatsMultiFieldConfig*)config date:(NSDate*)date{
    return [GCViewConfig filterFor:config.calendarConfig date:date andActivityType:config.activityType];
}

+(NSString*)listFilterForCalendarUnit:(NSCalendarUnit)unit date:(NSDate*)date activityType:(NSString*)activityType{
    return [GCViewConfig filterFor:[GCStatsCalendarAggregationConfig configFor:unit calendar:[GCAppGlobal calculationCalendar]] date:date andActivityType:activityType];
}

@end
