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

#import <UIKit/UIKit.h>
#import "GCFieldsDefs.h"
#import "GCViewConfig.h"

@class GCActivity;
@class GCField;
@class GCStatsMultiFieldConfig;
@class GCHistoryFieldDataSerie;
@class GCStatsDataSerieWithUnit;
@class GCStatsDataSerie;
@class GCActivitiesOrganizer;
@class GCUnit;
@class GCNumberWithUnit;

NS_ASSUME_NONNULL_BEGIN

/// One line of a summary analysis, read from the legacy engine for the modern cards.
@interface GCModernStatsLine : NSObject
/// The calendar bucket of a cumulative line (its year or month).
@property (nonatomic,retain,nullable) NSDate * start;
/// The legacy legend: "Fitness", "CP 01:00".
@property (nonatomic,retain,nullable) NSString * label;
/// The x of a derived history line (a duration, or a distance for speed).
@property (nonatomic,retain,nullable) GCNumberWithUnit * point;
/// The short term companion of a derived history line, drawn lighter.
@property (nonatomic,assign) BOOL secondary;
/// Dates are seconds since the reference date (`GCStatsDataPoint`).
@property (nonatomic,retain) GCStatsDataSerie * serie;
@property (nonatomic,retain) GCUnit * unit;
@end

/// A summary analysis of the legacy stats screen, as data.
@interface GCModernStatsAnalysis : NSObject
/// The legacy title (derived history, performance).
@property (nonatomic,retain,nullable) NSString * title;
@property (nonatomic,retain) NSArray<GCModernStatsLine*>* lines;
/// Cumulative: the calendar unit of each line (year, or month under a year of data).
@property (nonatomic,assign) NSCalendarUnit calendarUnit;
@end


/// Obj-C side of the modern stats screen (`designs/ui-modern-foundation.md`, stats): the
/// legacy drill-down screens it pushes, and the derived best rolling curves it reads.
@interface GCModernStatsBridge : NSObject

/// The all-time best rolling curve of a field for an activity type, if one was computed.
/// Never creates one (`derivedDataSerie:` would add an empty serie to the database).
/// Loads the curve from its file: worker only.
+(nullable GCStatsDataSerieWithUnit*)bestRollingAllTimeForFieldFlag:(gcFieldFlag)flag
                                                       activityType:(NSString*)activityType
    NS_SWIFT_NAME(bestRollingAllTime(flag:activityType:));

/// The activity that holds the all-time best at x (a distance or a duration of the curve).
/// Finds the month first, then reads the curves of that month's activities, which loads
/// their tracks: worker only, and only on demand.
+(nullable GCActivity*)bestRollingActivityForFieldFlag:(gcFieldFlag)flag
                                          activityType:(NSString*)activityType
                                                   atX:(double)x
                                                within:(NSArray<GCActivity*>*)activities
    NS_SWIFT_NAME(bestRollingActivity(flag:activityType:x:within:));

/// The fields with best rolling curves by month for an activity type, in the order the
/// legacy summary cycles them (power, heart rate, speed). Never creates a curve.
+(NSArray<GCField*>*)bestRollingFieldsForActivityType:(NSString*)activityType
    NS_SWIFT_NAME(bestRollingFields(activityType:));

/// The best rolling curve of a field for the month (or the year) holding date, if one was
/// computed. Never creates one, unlike `derivedDataSerie:field:period:forDate:`. Loads the
/// curve from its file: worker only.
+(nullable GCStatsDataSerieWithUnit*)bestRollingForField:(GCField*)field
                                                   year:(BOOL)year
                                                   date:(NSDate*)date
    NS_SWIFT_NAME(bestRolling(field:year:date:));

/// The legacy summary's cumulative graph of a field: one line per year (per month under a
/// year of data), newest first, values accumulated as the legacy graph does (sum, max, min
/// or average by field). Reads every activity of the type: worker only.
+(GCModernStatsAnalysis*)cumulativeForField:(GCField*)field
                                     config:(GCStatsMultiFieldConfig*)config
                                  organizer:(GCActivitiesOrganizer*)organizer
    NS_SWIFT_NAME(cumulative(field:config:organizer:));

/// The legacy summary's performance analysis: distance over the six months to the last
/// activity, long term ("Fitness") and short term ("Fatigue"). Empty when not enough
/// points. Worker.
+(GCModernStatsAnalysis*)performanceForActivityType:(NSString*)activityType
                                          organizer:(GCActivitiesOrganizer*)organizer
    NS_SWIFT_NAME(performance(activityType:organizer:));

/// The legacy summary's derived history of a field: the best at two points of its best
/// rolling curve over six months, smoothed as the legacy default (max over two weeks).
/// Reads the derived curves of the activities: worker only.
+(GCModernStatsAnalysis*)derivedHistoryForField:(GCField*)field
    NS_SWIFT_NAME(derivedHistory(field:));

/// One field over history, loaded from the organizer as the legacy stats screen does. Worker.
+(GCHistoryFieldDataSerie*)historyFieldDataSerieForConfig:(GCStatsMultiFieldConfig*)config
                                                    field:(GCField*)field
    NS_SWIFT_NAME(historyFieldDataSerie(config:field:));

/// The legacy one-field screen (history, histogram, performance, per-period rows).
+(UIViewController*)fieldStatisticsControllerForConfig:(GCStatsMultiFieldConfig*)config
                                                 field:(GCField*)field
                                             allFields:(NSArray<GCField*>*)allFields
    NS_SWIFT_NAME(fieldStatisticsController(config:field:allFields:));

/// The legacy full screen graph of one field over history (cumulative or bars).
+(UIViewController*)historyGraphControllerForSerie:(GCHistoryFieldDataSerie*)serie
                                            config:(GCStatsMultiFieldConfig*)config
                                       graphChoice:(gcGraphChoice)graphChoice
    NS_SWIFT_NAME(historyGraphController(serie:config:graphChoice:));

/// The legacy stats screen on its summary page: cumulative, performance analysis, best
/// rolling and derived history graphs, with their long-press screens (derived analysis,
/// derived history). Pushed, so it keeps a back button.
+(UIViewController*)analysesControllerForConfig:(GCStatsMultiFieldConfig*)config
    NS_SWIFT_NAME(analysesController(config:));

/// The activity list search that selects one period (what the legacy calendar rows use).
+(NSString*)listFilterForConfig:(GCStatsMultiFieldConfig*)config date:(NSDate*)date
    NS_SWIFT_NAME(listFilter(config:date:));

/// The activity list search that selects the week or month containing `date` for one
/// activity type (what the legacy calendar's summary rows used).
+(NSString*)listFilterForCalendarUnit:(NSCalendarUnit)unit date:(NSDate*)date activityType:(NSString*)activityType
    NS_SWIFT_NAME(listFilter(calendarUnit:date:activityType:));

@end

NS_ASSUME_NONNULL_END
