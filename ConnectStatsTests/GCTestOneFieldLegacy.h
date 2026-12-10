//  MIT License
//
//  Created on 10/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

#import <Foundation/Foundation.h>

@class GCField;
@class GCStatsMultiFieldConfig;
@class GCActivitiesOrganizer;
@class GCStatsDataSerie;

NS_ASSUME_NONNULL_BEGIN

/// What the legacy one-field screen (`GCStatsOneFieldViewController`) shows, read the way it
/// reads it (`GCStatsOneFieldConfig`, the `GCSimpleGraphCachedDataSource` templates), as text
/// lines for the golden file of `GCTestModernOneField`. Recorded before the screen moved.
@interface GCTestOneFieldLegacy : NSObject

/// "n=… first=x,y last=x,y sum=…" over the points with a value. Dated: x is a
/// `GCStatsDataPoint` date (seconds since the reference date), written in ISO 8601.
+(NSString*)summary:(GCStatsDataSerie*)serie dated:(BOOL)dated;

/// The history chart's series (`dataSourceForFieldDataSerie:`), unique and sorted.
+(NSArray<NSString*>*)historyFor:(GCField*)field config:(GCStatsMultiFieldConfig*)config
                       organizer:(GCActivitiesOrganizer*)organizer;
/// The scatter (`scatterPlotCacheFrom:` on the `historyConfigXY` serie): points, then the
/// regression line.
+(NSArray<NSString*>*)scatterFor:(GCField*)field xField:(GCField*)xField config:(GCStatsMultiFieldConfig*)config
                       organizer:(GCActivitiesOrganizer*)organizer;
/// The histogram (`fieldHistoryHistogramFrom:width:` at 375 points).
+(NSString*)histogramFor:(GCField*)field config:(GCStatsMultiFieldConfig*)config
               organizer:(GCActivitiesOrganizer*)organizer;
/// Long term then short term (`GCHistoryPerformanceAnalysis`, six months to the last activity).
+(NSArray<NSString*>*)performanceFor:(GCField*)field organizer:(GCActivitiesOrganizer*)organizer;
/// One line per period row, the statistics of the legacy cell in its order.
+(NSArray<NSString*>*)periodsFor:(GCField*)field xField:(nullable GCField*)xField
                          config:(GCStatsMultiFieldConfig*)config
                       organizer:(GCActivitiesOrganizer*)organizer;

@end

NS_ASSUME_NONNULL_END
