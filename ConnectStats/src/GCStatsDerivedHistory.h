//  MIT License
//
//  Created on 07/06/2020 for ConnectStats
//
//  Copyright (c) 2020 Brice Rosenzweig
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
#import "GCHistoryPerformanceAnalysis.h"
#import "GCLagPeriod.h"
#import "GCStatsMultiFieldConfig.h"
#import "GCStatsDerivedHistoryConfig.h"

@class GCDerivedOrganizer;

NS_ASSUME_NONNULL_BEGIN

/// which value to consider
/// for the analysis: absolute value of the best of or drop from the max
typedef NS_ENUM(NSUInteger,gcDerivedHistMode) {
    gcDerivedHistModeAbsolute,
    gcDerivedHistModeDrop,
};

typedef NS_ENUM(NSUInteger,gcDerivedHistSmoothing){
    gcDerivedHistSmoothingMax,
    gcDerivedHistSmoothingMovingAverage,
};

/// One plotted point of the derived history: the best value at x over time, smoothed over the
/// long term, and its short term companion. x of the series are dates.
@interface GCStatsDerivedHistoryLine : NSObject
/// The x of the best rolling curve (a duration, or a distance for speed).
@property (nonatomic,retain) GCNumberWithUnit * point;
@property (nonatomic,retain) GCStatsDataSerie * longTerm;
@property (nonatomic,retain) GCStatsDataSerie * shortTerm;
@property (nonatomic,retain) GCUnit * unit;
/// "CP 01:00", or "01:00 dCP" in drop mode.
@property (nonatomic,retain) NSString * legend;
@end

@interface GCStatsDerivedHistory : NSObject
@property (nonatomic,retain) GCStatsDerivedHistoryConfig * derivedAnalysisConfig;

@property (nonatomic,assign) gcDerivedHistSmoothing longTermSmoothing;
@property (nonatomic,assign) gcDerivedHistSmoothing shortTermSmoothing;
@property (nonatomic,assign) gcDerivedHistMode mode;
@property (nonatomic,retain) GCLagPeriod * longTermPeriod;
@property (nonatomic,retain) GCLagPeriod * shortTermPeriod;

@property (nonatomic,retain,nullable) GCNumberWithUnit * longTermX;
@property (nonatomic,retain,nullable) GCNumberWithUnit * shortTermX;

/// Method for UI/String setup
@property (nonatomic,retain) NSString * method;
/// Method need to be on of string in array or default will be set
@property (nonatomic,readonly) NSArray<NSString*>*methods;

@property (nonatomic,readonly) NSDate * fromDate;
@property (nonatomic,retain) GCLagPeriod * lookbackPeriod;

@property (nonatomic,readonly) GCField * field;
@property (nonatomic,readonly) GCDerivedDataSerie * currentDerivedDataSerie;

/// An array of number corresponding to the X to display
/// by default @[ @0, @60, @1800 ] which are seconds.
@property (nonatomic,readonly) NSArray<GCNumberWithUnit*>*pointsForGraphs;

+(GCStatsDerivedHistory*)analysisWith:(GCStatsDerivedHistoryConfig*)derivedConfig;

-(GCCellSimpleGraph*)tableView:(UITableView *)tableView derivedHistCellForRowAtIndexPath:(NSIndexPath *)indexPath with:(GCDerivedOrganizer*)derived;

-(GCStatsSerieOfSerieWithUnits*)serieOfSeries:(GCDerivedOrganizer*)derived;

/// The lines the graph plots, for the first `maxPoints` of `pointsForGraphs`. The first
/// point is only the reference of the drop mode and is not plotted.
-(NSArray<GCStatsDerivedHistoryLine*>*)linesFor:(GCStatsSerieOfSerieWithUnits*)serieOfSeries maxPoints:(NSUInteger)maxPoints;
/// "Power 2 weeks Trend", "2 weeks Max Power".
-(NSString*)titleForField:(GCField*)field;

@end

NS_ASSUME_NONNULL_END
