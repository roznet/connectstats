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
#import "GCViewConfig.h"

@class GCField;
@class GCStatsMultiFieldConfig;
@class GCHistoryFieldDataSerie;
@class GCHistoryAggregatedStats;
@class GCActivitiesOrganizer;
@class GCStatsDataSerie;
@class GCModernStatsAnalysis;

NS_ASSUME_NONNULL_BEGIN

/// Obj-C side of the modern one-field screen (`designs/ui-modern-foundation.md`, one-field
/// screen): the numbers of the legacy `GCStatsOneFieldViewController`, computed by the same
/// legacy calls, as data. Every method reads activities: worker only.
///
/// The config is a one-field config (`GCStatsOneFieldConfig configFromMultiFieldConfig:`):
/// calendar view, its calendar unit, lookback (`viewConfig`), period type and graph choice.
@interface GCModernOneFieldBridge : NSObject

/// The legacy x of a field when the screen opens: the next graphable field after it.
+(nullable GCField*)defaultXFieldFor:(GCField*)field allFields:(NSArray<GCField*>*)allFields
    NS_SWIFT_NAME(defaultXField(for:allFields:));

/// The fields the x picker offers, in the Fields view order, without the y field.
+(NSArray<GCField*>*)xFieldChoicesFor:(GCField*)field allFields:(NSArray<GCField*>*)allFields
    NS_SWIFT_NAME(xFieldChoices(for:allFields:));

/// The field over history (`GCStatsOneFieldConfig historyConfig`): every activity of the
/// field's type, in the global unit system.
+(GCHistoryFieldDataSerie*)historyForField:(GCField*)field
                                    config:(GCStatsMultiFieldConfig*)config
                                 organizer:(GCActivitiesOrganizer*)organizer
    NS_SWIFT_NAME(history(field:config:organizer:));

/// The field against x (`historyConfigXY`) from the lookback before the last activity of
/// `history`, as the legacy scatter cell. `dataSerie:0` holds x and y, `gradientSerie` the
/// date of each point (same order). Nil without an x field.
+(nullable GCHistoryFieldDataSerie*)scatterForField:(GCField*)field
                                             xField:(nullable GCField*)xField
                                             config:(GCStatsMultiFieldConfig*)config
                                            history:(GCHistoryFieldDataSerie*)history
                                          organizer:(GCActivitiesOrganizer*)organizer
    NS_SWIFT_NAME(scatter(field:xField:config:history:organizer:));

/// The legacy least-squares line of a scatter, at its points, sorted by x. Nil under two points.
+(nullable GCStatsDataSerie*)regressionFor:(GCHistoryFieldDataSerie*)scatter
    NS_SWIFT_NAME(regression(scatter:));

/// The history graph (`GCStatsMultiFieldConfig dataSourceForFieldDataSerie:` in the calendar
/// view). Bars: one line of the sum (summable field) or the average per calendar unit from
/// the lookback, dates as `GCStatsDataPoint` x. Cumulative: one line per period, newest
/// first, x within the period, accumulated as the legacy graph. To date: the lines cut at
/// `cutOff` within each period, then the full ones marked `secondary` (drawn behind).
+(GCModernStatsAnalysis*)historyGraphFor:(GCHistoryFieldDataSerie*)history
                                  config:(GCStatsMultiFieldConfig*)config
                                  cutOff:(nullable NSDate*)cutOff
    NS_SWIFT_NAME(historyGraph(history:config:cutOff:));

/// The legacy histogram of the history (`fieldHistoryHistogramFrom:width:`): 24 buckets
/// on a screen wider than 320 points, else 16. x is the start of a bucket in the field's
/// unit, y a count. Nil under two activities.
+(nullable GCStatsDataSerie*)histogramFor:(GCHistoryFieldDataSerie*)history buckets:(NSUInteger)buckets
    NS_SWIFT_NAME(histogram(history:buckets:));

/// The legacy one-field performance analysis: the field (or distance scaled by it, when it
/// does not sum) over the six months to the last activity, long term ("Fitness") and short
/// term ("Fatigue"). Empty when not enough points.
+(GCModernStatsAnalysis*)performanceForField:(GCField*)field organizer:(GCActivitiesOrganizer*)organizer
    NS_SWIFT_NAME(performance(field:organizer:));

/// The per-period rows: every activity of the selection aggregated per calendar unit, with
/// the field, x, distance, duration and the field's related fields, as the legacy screen.
/// Rolling periods end at the config's reference date; `cutOff` (to date) is passed in
/// because the legacy config reads it from the app's organizer.
+(GCHistoryAggregatedStats*)periodsForField:(GCField*)field
                                     xField:(nullable GCField*)xField
                                     config:(GCStatsMultiFieldConfig*)config
                                     cutOff:(nullable NSDate*)cutOff
                                  organizer:(GCActivitiesOrganizer*)organizer
    NS_SWIFT_NAME(periods(field:xField:config:cutOff:organizer:));

@end

NS_ASSUME_NONNULL_END
