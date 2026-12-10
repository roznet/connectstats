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

#import "GCModernStatsAnalysesBridge.h"
#import "GCAppGlobal.h"
#import "GCActivity.h"
#import "GCField.h"
#import "GCDerivedOrganizer.h"
#import "GCDerivedDataSerie.h"
#import "GCDerivedGroupedSeries.h"
#import "GCHistoryFieldDataSerie.h"
#import "GCHistoryFieldDataSerieConfig.h"
#import "GCStatsMultiFieldConfig.h"
#import "GCStatsCalendarAggregationConfig.h"
#import "GCHistoryPerformanceAnalysis.h"
#import "GCStatsDerivedHistory.h"
#import "GCStatsDerivedHistoryConfig.h"
#import "GCActivitiesOrganizer.h"
#import "GCWebConnect.h"
#import "GCWebRequest.h"
@import RZUtils;

@implementation GCModernDerivedHistoryOptions
-(instancetype)init{
    self = [super init];
    if( self ){
        // As GCStatsDerivedHistory analysisWith:
        _longTermSmoothing = gcDerivedHistSmoothingMax;
        _shortTermSmoothing = gcDerivedHistSmoothingMovingAverage;
        _drop = false;
        _longTermPeriod = gcLagPeriodTwoWeeks;
        _shortTermPeriod = gcLagPeriodNone;
        _lookbackPeriod = gcLagPeriodSixMonths;
    }
    return self;
}
-(void)dealloc{
    [_shortTermX release];
    [_longTermX release];
    [super dealloc];
}
@end

@implementation GCModernDerivedHistoryResult
-(instancetype)init{
    self = [super init];
    if( self ){
        _analysis = [[GCModernStatsAnalysis alloc] init];
        _availableXs = [@[] retain];
        _points = [@[] retain];
    }
    return self;
}
-(void)dealloc{
    [_analysis release];
    [_availableXs release];
    [_points release];
    [super dealloc];
}
@end

#pragma mark - Rebuild

@interface GCModernBestRollingRebuild ()
@property (nonatomic,retain) GCField * field;
@property (nonatomic,retain) NSDate * month;
@property (nonatomic,retain) NSArray<GCActivity*>* activities;
@property (nonatomic,readwrite) gcModernRebuildStage stage;
@property (nonatomic,assign) BOOL attached;
/// The month's activities whose tracks this rebuild asked to download.
@property (nonatomic,retain) NSArray<GCActivity*>* downloading;
@end

@implementation GCModernBestRollingRebuild

-(instancetype)initWithField:(GCField*)field month:(NSDate*)month activities:(NSArray<GCActivity*>*)activities{
    self = [super init];
    if( self ){
        _field = [field retain];
        _month = [month retain];
        _activities = [activities retain];
        _stage = gcModernRebuildStageIdle;
    }
    return self;
}

-(void)dealloc{
    [self detach];
    if( _stage == gcModernRebuildStageDownload ){
        // Never leave the derived calculation paused.
        [GCAppGlobal derived].pauseCalculation = false;
    }
    [_onStage release];
    [_field release];
    [_month release];
    [_activities release];
    [_downloading release];
    [super dealloc];
}

-(void)detach{
    if( self.attached ){
        [[GCAppGlobal derived] detach:self];
        [[GCAppGlobal web] detach:self];
        self.attached = false;
    }
}

/// The month's registered curve: never created here.
-(GCDerivedDataSerie*)monthSerie{
    GCDerivedDataSerie * probe = [GCDerivedDataSerie derivedDataSerie:gcDerivedTypeBestRolling
                                                                field:self.field
                                                               period:gcDerivedPeriodMonth
                                                              forDate:self.month];
    return [[GCAppGlobal derived] derivedDataSerieForKey:probe.key];
}

-(void)moveTo:(gcModernRebuildStage)stage{
    self.stage = stage;
    if( self.onStage ){
        self.onStage(stage);
    }
}

-(void)start{
    if( self.stage == gcModernRebuildStageDownload || self.stage == gcModernRebuildStageCalculate ){
        return;
    }
    GCDerivedDataSerie * serie = [self monthSerie];
    if( serie == nil ){
        RZLog(RZLogWarning, @"rebuild %@ %@: no curve", self.field, self.month);
        [self moveTo:gcModernRebuildStageDone];
        return;
    }
    if( ! self.attached ){
        [[GCAppGlobal derived] attach:self];
        [[GCAppGlobal web] attach:self];
        self.attached = true;
    }
    [self moveTo:gcModernRebuildStageDownload];
    [GCAppGlobal derived].pauseCalculation = true;
    RZLog(RZLogInfo, @"rebuild %@: download stage", serie.key);
    NSArray<GCActivity*>*contained = [serie containedActivitiesIn:self.activities];
    NSMutableArray<GCActivity*>* downloading = [NSMutableArray array];
    for (GCActivity * act in contained) {
        if( [act trackPointsRequireDownload] ){
            [downloading addObject:act];
        }
    }
    self.downloading = downloading;
    for (GCActivity * act in downloading) {
        // Starts the download, as the legacy screen.
        [act trackpoints];
    }
    if( downloading.count == 0 ){
        [self calculate];
    }
}

-(void)calculate{
    [self moveTo:gcModernRebuildStageCalculate];
    [GCAppGlobal derived].pauseCalculation = false;
    GCDerivedDataSerie * serie = [self monthSerie];
    NSArray<GCActivity*>*contained = serie ? [serie containedActivitiesIn:self.activities] : @[];
    RZLog(RZLogInfo, @"rebuild %@: calculate stage, %@ activities", serie.key, @(contained.count));
    if( contained.count > 0 ){
        // Ends with kNOTIFY_DERIVED_END, possibly before this returns.
        [[GCAppGlobal derived] rebuildDerivedDataSerie:gcDerivedTypeBestRolling
                                           forActivity:contained.firstObject
                                          inActivities:contained];
    }else{
        [self finish];
    }
}

-(void)finish{
    if( self.stage == gcModernRebuildStageDone ){
        return;
    }
    [self detach];
    [GCAppGlobal derived].pauseCalculation = false;
    [self moveTo:gcModernRebuildStageDone];
}

-(void)notifyCallBack:(id)theParent info:(RZDependencyInfo *)theInfo{
    NSString * info = theInfo.stringInfo;
    BOOL derivedEnd = [theParent isKindOfClass:[GCDerivedOrganizer class]] && [info isEqualToString:kNOTIFY_DERIVED_END];
    BOOL webEnd = [theParent isKindOfClass:[GCWebConnect class]] && ([info isEqualToString:NOTIFY_END] || [info isEqualToString:NOTIFY_ERROR]);
    if( !derivedEnd && !webEnd ){
        return;
    }
    // Retained until the block ran: the store may drop the rebuild once it is done.
    RZRetain(self);
    dispatch_async(dispatch_get_main_queue(), ^(){
        if( self.stage == gcModernRebuildStageDownload && webEnd && [self downloadsOver] ){
            [self calculate];
        }else if( self.stage == gcModernRebuildStageCalculate && derivedEnd ){
            [self finish];
        }
        RZRelease(self);
    });
}

/// The tracks this rebuild asked for are all there, or the web queue is idle so none
/// still missing will arrive (a failed download): calculate with the tracks there are.
/// Any other request ending while ours are queued leaves the rebuild downloading.
-(BOOL)downloadsOver{
    NSUInteger missing = 0;
    for (GCActivity * act in self.downloading) {
        if( [act trackPointsRequireDownload] ){
            missing++;
        }
    }
    if( missing == 0 ){
        return true;
    }
    if( ! [[GCAppGlobal web] isProcessing] ){
        RZLog(RZLogWarning, @"rebuild %@ %@: %@ of %@ tracks not downloaded, calculating without them",
              self.field, self.month, @(missing), @(self.downloading.count));
        return true;
    }
    return false;
}

@end

#pragma mark - Bridge

@implementation GCModernStatsAnalysesBridge

+(NSArray<NSDate*>*)bestRollingMonthsForField:(GCField*)field{
    NSArray<GCDerivedGroupedSeries*>* grouped = [[GCAppGlobal derived] groupedSeriesMatching:^(GCDerivedDataSerie * serie){
        return (BOOL)(serie.derivedType == gcDerivedTypeBestRolling &&
                      serie.derivedPeriod == gcDerivedPeriodMonth &&
                      [serie.activityType isEqualToString:field.activityType] &&
                      [serie.field isEqualToField:field]);
    }];
    NSMutableArray<NSDate*>* rv = [NSMutableArray array];
    for (GCDerivedGroupedSeries * one in grouped) {
        for (GCDerivedDataSerie * serie in one.series) {
            if( serie.bucketStart && ![rv containsObject:serie.bucketStart] ){
                [rv addObject:serie.bucketStart];
            }
        }
    }
    [rv sortUsingComparator:^(NSDate * a, NSDate * b){
        return [b compare:a];
    }];
    return rv;
}

+(GCStatsDataSerieWithUnit*)bestRollingAllTimeForField:(GCField*)field{
    return [GCModernStatsBridge bestRollingAllTimeForFieldFlag:field.fieldFlag activityType:field.activityType];
}

/// The registered curve of the period, never created.
+(nullable GCDerivedDataSerie*)existingSerieForField:(GCField*)field period:(gcDerivedPeriod)period date:(NSDate*)date{
    if( period == gcDerivedPeriodAll ){
        NSArray<GCDerivedGroupedSeries*>* grouped = [[GCAppGlobal derived] groupedSeriesMatching:^(GCDerivedDataSerie * serie){
            return (BOOL)(serie.derivedType == gcDerivedTypeBestRolling &&
                          serie.derivedPeriod == gcDerivedPeriodAll &&
                          serie.fieldFlag == field.fieldFlag &&
                          [serie.activityType isEqualToString:field.activityType]);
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
    GCDerivedDataSerie * probe = [GCDerivedDataSerie derivedDataSerie:gcDerivedTypeBestRolling field:field period:period forDate:date];
    return [[GCAppGlobal derived] derivedDataSerieForKey:probe.key];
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

+(GCActivity*)bestRollingActivityForField:(GCField*)field period:(gcDerivedPeriod)period date:(NSDate*)date atX:(double)x within:(NSArray<GCActivity*>*)activities{
    GCDerivedDataSerie * serie = [self existingSerieForField:field period:period date:date];
    if (serie == nil || serie.isEmpty) {
        return nil;
    }
    GCDerivedOrganizer * derived = [GCAppGlobal derived];
    GCDerivedDataSerie * month = serie;
    if( period != gcDerivedPeriodMonth ){
        NSUInteger index = [self indexIn:serie.serieWithUnit nearestX:x];
        // bestMatchingDerivedSerieFor: returns, at index i, the month serie that holds
        // the best of the curve at its point i (GCDerivedOrganizer.h): same indexes.
        NSArray<GCDerivedDataSerie*>* months = [derived bestMatchingDerivedSerieFor:serie completion:nil];
        if (index == NSNotFound || index >= months.count) {
            RZLog(RZLogWarning, @"best rolling %@ at %@: no month serie for point %@ of %@", serie.key, @(x), @(index), @(months.count));
            return nil;
        }
        month = months[index];
    }
    NSUInteger monthIndex = [self indexIn:month.serieWithUnit nearestX:x];
    NSArray<GCActivity*>* best = [derived bestMatchingActivitySerieFor:month within:activities completion:nil];
    if (monthIndex == NSNotFound || monthIndex >= best.count) {
        RZLog(RZLogWarning, @"best rolling %@ at %@: no activity for point %@ of %@", month.key, @(x), @(monthIndex), @(best.count));
        return nil;
    }
    return best[monthIndex];
}

+(GCModernStatsAnalysis*)cumulativeForField:(GCField*)field config:(GCStatsMultiFieldConfig*)config organizer:(GCActivitiesOrganizer*)organizer calendarUnit:(NSCalendarUnit)requested{
    GCModernStatsAnalysis * rv = RZReturnAutorelease([[GCModernStatsAnalysis alloc] init]);
    GCHistoryFieldDataSerieConfig * serieConfig = [GCHistoryFieldDataSerieConfig configWithFilter:config.useFilter field:field];
    GCHistoryFieldDataSerie * fieldserie = [GCHistoryFieldDataSerie historyFieldDataSerieLoadedFromConfig:serieConfig andOrganizer:organizer];
    if (fieldserie == nil || [fieldserie isEmpty]) {
        return rv;
    }
    NSCalendarUnit unit = requested;
    if( unit == 0 ){
        // As the legacy summary card (GCStatsMultiFieldViewController): per year, per
        // month under a year of data, then GCSimpleGraphCachedDataSource calendarView:.
        unit = NSCalendarUnitYear;
        gcStatsRange range = [fieldserie.history.serie range];
        if (range.x_max - range.x_min < 3600.*24.*365.) {
            unit = NSCalendarUnitMonth;
        }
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

+(GCModernStatsAnalysis*)performanceForSummableField:(GCField*)summable
                                        scalingField:(GCField*)scaling
                                            lookback:(gcLagPeriod)lookback
                                            longTerm:(gcLagPeriod)longTerm
                                           shortTerm:(gcLagPeriod)shortTerm
                                           organizer:(GCActivitiesOrganizer*)organizer{
    GCModernStatsAnalysis * rv = RZReturnAutorelease([[GCModernStatsAnalysis alloc] init]);
    NSDate * last = [organizer lastActivity].date;
    if (last == nil || summable == nil) {
        return rv;
    }
    NSDate * from = lookback == gcLagPeriodNone ? nil : [[GCLagPeriod periodFor:lookback] applyToDate:last];
    GCHistoryPerformanceAnalysis * analysis = [GCHistoryPerformanceAnalysis performanceAnalysisFromDate:from forField:summable];
    // performanceAnalysisFromDate: picks the scaling field (heart rate for a summable
    // field): set every option explicitly.
    analysis.summableField = summable;
    analysis.scalingField = scaling;
    analysis.longTermPeriod = [GCLagPeriod periodFor:longTerm];
    analysis.shortTermPeriod = [GCLagPeriod periodFor:shortTerm];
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

+(GCModernDerivedHistoryResult*)derivedHistoryForField:(GCField*)field options:(GCModernDerivedHistoryOptions*)options{
    GCModernDerivedHistoryResult * rv = RZReturnAutorelease([[GCModernDerivedHistoryResult alloc] init]);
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
    analysis.longTermSmoothing = options.longTermSmoothing == gcDerivedHistSmoothingMovingAverage ? gcDerivedHistSmoothingMovingAverage : gcDerivedHistSmoothingMax;
    analysis.shortTermSmoothing = options.shortTermSmoothing == gcDerivedHistSmoothingMovingAverage ? gcDerivedHistSmoothingMovingAverage : gcDerivedHistSmoothingMax;
    analysis.mode = options.drop ? gcDerivedHistModeDrop : gcDerivedHistModeAbsolute;
    analysis.longTermPeriod = [GCLagPeriod periodFor:options.longTermPeriod];
    analysis.shortTermPeriod = [GCLagPeriod periodFor:options.shortTermPeriod];
    analysis.lookbackPeriod = [GCLagPeriod periodFor:options.lookbackPeriod];
    analysis.shortTermX = options.shortTermX;
    analysis.longTermX = options.longTermX;

    NSArray<GCNumberWithUnit*>* points = analysis.pointsForGraphs;
    if( points.count > 1 ){
        rv.points = [points subarrayWithRange:NSMakeRange(1, points.count - 1)];
    }
    GCStatsSerieOfSerieWithUnits * serieOfSeries = [analysis serieOfSeries:[GCAppGlobal derived]];
    if (serieOfSeries == nil) {
        return rv;
    }
    rv.availableXs = [serieOfSeries allXs] ?: @[];
    // Same lines as the legacy graph, which has one colour per point of pointsForGraphs.
    NSMutableArray<GCModernStatsLine*>* lines = [NSMutableArray array];
    for (GCStatsDerivedHistoryLine * one in [analysis linesFor:serieOfSeries maxPoints:points.count]) {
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
    rv.analysis.lines = lines;
    rv.analysis.title = [analysis titleForField:field];
    return rv;
}

@end
