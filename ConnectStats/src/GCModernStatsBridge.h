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

NS_ASSUME_NONNULL_BEGIN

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

@end

NS_ASSUME_NONNULL_END
