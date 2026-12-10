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

#import <Foundation/Foundation.h>
#import "GCModernStatsBridge.h"
#import "GCDerivedDataSerie.h"
#import "GCLagPeriod.h"

@class GCActivity;
@class GCField;
@class GCActivitiesOrganizer;
@class GCStatsMultiFieldConfig;
@class GCNumberWithUnit;

NS_ASSUME_NONNULL_BEGIN

/// Every option of the legacy derived history (`GCStatsDerivedHistory`), as plain values
/// for the modern screen. The defaults are the legacy ones (`analysisWith:`).
@interface GCModernDerivedHistoryOptions : NSObject
/// `gcDerivedHistSmoothing`: max (0) or moving average (1).
@property (nonatomic,assign) NSUInteger longTermSmoothing;
@property (nonatomic,assign) NSUInteger shortTermSmoothing;
/// Drop mode: each point minus the first one (`gcDerivedHistModeDrop`).
@property (nonatomic,assign) BOOL drop;
@property (nonatomic,assign) gcLagPeriod longTermPeriod;
@property (nonatomic,assign) gcLagPeriod shortTermPeriod;
@property (nonatomic,assign) gcLagPeriod lookbackPeriod;
/// The x of the short and long lines (a duration, or a distance for speed); nil for the
/// legacy defaults (60 s and 30 min, 1 km and 5 km).
@property (nonatomic,retain,nullable) GCNumberWithUnit * shortTermX;
@property (nonatomic,retain,nullable) GCNumberWithUnit * longTermX;
@end

/// The derived history of a field with its options, and the xs it offers.
@interface GCModernDerivedHistoryResult : NSObject
@property (nonatomic,retain) GCModernStatsAnalysis * analysis;
/// Every x of the curves read (what the legacy x pickers list).
@property (nonatomic,retain) NSArray<GCNumberWithUnit*>* availableXs;
/// The x of the short and long lines as used (`pointsForGraphs`, minus the first).
@property (nonatomic,retain) NSArray<GCNumberWithUnit*>* points;
@end

/// Stage of a best rolling rebuild, as the legacy derived analysis screen.
typedef NS_ENUM(NSUInteger, gcModernRebuildStage) {
    gcModernRebuildStageIdle,
    gcModernRebuildStageDownload,
    gcModernRebuildStageCalculate,
    gcModernRebuildStageDone,
};

/// "Rebuild analysis" of the legacy derived analysis screen for one month: download the
/// tracks the month's activities miss (derived calculation paused), then recalculate the
/// month's best rolling curves (and the year and all time built from them). Driven by
/// the web and derived notifications, on main. Unlike the legacy screen, a notification
/// only moves a rebuild that is running.
@interface GCModernBestRollingRebuild : NSObject<RZChildObject>
@property (nonatomic,readonly) gcModernRebuildStage stage;
/// Called on main at every stage change.
@property (nonatomic,copy,nullable) void (^onStage)(gcModernRebuildStage stage);

-(instancetype)initWithField:(GCField*)field month:(NSDate*)month activities:(NSArray<GCActivity*>*)activities;
/// Main. Does nothing when the month has no curve.
-(void)start;
@end

/// The modern analysis screens (`designs/ui-modern-foundation.md`, stats, part 2 step 2):
/// the legacy summary analyses with every option of their legacy screens, as data.
/// Never creates a derived curve (`derivedDataSerie:` would add and save one).
@interface GCModernStatsAnalysesBridge : NSObject

/// The months with a best rolling curve of the field, newest first. Never creates one.
+(NSArray<NSDate*>*)bestRollingMonthsForField:(GCField*)field
    NS_SWIFT_NAME(bestRollingMonths(field:));

/// The all-time best rolling curve of the field, if one was computed. Worker.
+(nullable GCStatsDataSerieWithUnit*)bestRollingAllTimeForField:(GCField*)field
    NS_SWIFT_NAME(bestRollingAllTime(field:));

/// The activity that set the best at x of a curve: the month or year holding date, or
/// all time (`gcDerivedPeriodAll`, date ignored). Reads the tracks of one month of
/// activities: worker only, on demand.
+(nullable GCActivity*)bestRollingActivityForField:(GCField*)field
                                            period:(gcDerivedPeriod)period
                                              date:(NSDate*)date
                                               atX:(double)x
                                            within:(NSArray<GCActivity*>*)activities
    NS_SWIFT_NAME(bestRollingActivity(field:period:date:x:within:));

/// The cumulative graph of a field by calendar unit (week, month or year), lines newest
/// first. A unit of 0 is the summary card's choice (year, month under a year of data).
/// Worker.
+(GCModernStatsAnalysis*)cumulativeForField:(GCField*)field
                                     config:(GCStatsMultiFieldConfig*)config
                                  organizer:(GCActivitiesOrganizer*)organizer
                               calendarUnit:(NSCalendarUnit)unit
    NS_SWIFT_NAME(cumulative(field:config:organizer:calendarUnit:));

/// `GCHistoryPerformanceAnalysis` with its every option: the summable field, scaled
/// (multiplied) by another field or not, from lookback before the last activity (none:
/// all), long and short term periods. Empty when not enough points. Worker.
+(GCModernStatsAnalysis*)performanceForSummableField:(GCField*)summable
                                        scalingField:(nullable GCField*)scaling
                                            lookback:(gcLagPeriod)lookback
                                            longTerm:(gcLagPeriod)longTerm
                                           shortTerm:(gcLagPeriod)shortTerm
                                           organizer:(GCActivitiesOrganizer*)organizer
    NS_SWIFT_NAME(performance(summable:scaling:lookback:longTerm:shortTerm:organizer:));

/// `GCStatsDerivedHistory` of a field with options. Reads the derived curves of the
/// activities: worker only.
+(GCModernDerivedHistoryResult*)derivedHistoryForField:(GCField*)field
                                               options:(GCModernDerivedHistoryOptions*)options
    NS_SWIFT_NAME(derivedHistory(field:options:));

@end

NS_ASSUME_NONNULL_END
