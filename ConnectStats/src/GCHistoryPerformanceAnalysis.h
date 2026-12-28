//  MIT Licence
//
//  Created on 01/08/2014.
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

#import <Foundation/Foundation.h>
#import "GCLagPeriod.h"

@class  GCStatsDataSerieWithUnit;
@class  GCStatsDataSerie;
@class  GCActivitiesOrganizer;
@class GCField;

@interface GCHistoryPerformanceAnalysis : NSObject

@property (nonatomic,retain) GCField * summableField;
@property (nonatomic,retain) GCField * scalingField;

@property (nonatomic,readonly,retain) NSString *seriesDescription;

@property (nonatomic,retain) GCLagPeriod * longTermPeriod;
@property (nonatomic,retain) GCLagPeriod * shortTermPeriod;

@property (nonatomic,assign) BOOL useFilter;
@property (nonatomic,retain) NSDate * fromDate;

@property (nonatomic,retain) GCStatsDataSerieWithUnit * serie;
@property (nonatomic,retain) GCStatsDataSerieWithUnit * longTermSerie;
@property (nonatomic,retain) GCStatsDataSerieWithUnit * shortTermSerie;

@property (nonatomic,readonly) NSString * activityType;

+(GCHistoryPerformanceAnalysis*)performanceAnalysisFromDate:(NSDate*)date
                                                   forField:(GCField *)field;

/// Simple moving averages, the long term shifted by the short one: the classic screens.
/// The modern ones average `loadPerActivity` exponentially (`PerformanceLoad`, issue #209).
-(void)calculate;

/// The load of each activity since `fromDate` (nil: all): the summable field multiplied by
/// the scaling field. An activity without one of the two has no point, see
/// `datesWithoutLoad`; when no activity has the scaling field, the summable one alone.
/// Sets `seriesDescription`. nil without any.
-(GCStatsDataSerieWithUnit*)loadPerActivity;

/// After `loadPerActivity`: the activities without a load, for want of one of its fields.
/// They count as a load of 0.
@property (nonatomic,readonly,retain) NSArray<NSDate*> * datesWithoutLoad;

/// Sum of the values of each calendar day of `calendar`, every day from the first to the
/// last: a day without a value is a no-value point (a load of 0 in the moving averages).
/// Each point is at the start of its calendar day. nil under two points.
+(GCStatsDataSerie*)dailySumsOf:(GCStatsDataSerie*)serie calendar:(NSCalendar*)calendar;

/// Moving average of daily points over each day and the `days` before it, whatever the
/// length of the days in between (daylight saving). 0 days: the serie itself.
+(GCStatsDataSerie*)dailyMovingAverageOf:(GCStatsDataSerie*)serie days:(NSUInteger)days;
-(BOOL)isEmpty;
// For Test purpose
-(void)useOrganizer:(GCActivitiesOrganizer*)organizer;
@end
