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

#import "GCHistoryPerformanceAnalysis.h"
#import "GCAppGlobal.h"
#import "GCActivitiesOrganizer.h"

static const NSTimeInterval kOneDayTimeInterval = 24.*60.*60.;

@interface GCHistoryPerformanceAnalysis ()
@property (nonatomic,retain) GCActivitiesOrganizer * organizer;
@property (nonatomic,retain) NSArray * series;
@property (nonatomic,retain) NSString * seriesDescription;
@property (nonatomic,retain) NSArray<NSDate*> * datesWithoutLoad;
/// Start of every activity read, with or without the fields.
@property (nonatomic,retain) NSSet<NSNumber*> * activityDates;
@end

@implementation GCHistoryPerformanceAnalysis

+(GCHistoryPerformanceAnalysis*)performanceAnalysisFromDate:(NSDate*)date forField:(GCField *)field{
    GCHistoryPerformanceAnalysis * rv = RZReturnAutorelease([[GCHistoryPerformanceAnalysis alloc] init]);
    if (rv) {
        NSString * activityType = field.activityType;
        if ([field canSum]) {
            rv.summableField = field;
            rv.scalingField = [GCField fieldForKey:@"WeightedMeanHeartRate" andActivityType:activityType] ;
        }else{
            rv.summableField = [GCField fieldForKey:@"SumDistance" andActivityType:activityType];
            rv.scalingField = field;
        }

        rv.shortTermPeriod = [GCLagPeriod periodFor:gcLagPeriodWeek];
        rv.longTermPeriod = [GCLagPeriod periodFor:gcLagPeriodMonth];

        rv.fromDate = date;
    }
    return rv;

}

-(void)dealloc{

    [_organizer release];
    [_fromDate release];

    [_summableField release];
    [_scalingField release];
    [_series release];
    [_seriesDescription release];
    [_datesWithoutLoad release];
    [_activityDates release];

    [_shortTermPeriod release];
    [_longTermPeriod release];
    
    [_longTermSerie release];
    [_shortTermSerie release];
    [_serie release];

    [super dealloc];
}

-(void)useOrganizer:(GCActivitiesOrganizer*)organizer{
    self.organizer = organizer;
}


#pragma mark - Main Calculations

-(NSString*)activityType{
    return self.summableField.activityType;
}

-(NSArray<GCField*>*)fields{
    if (self.scalingField) {
        return @[self.summableField,self.scalingField];
    }else{
        return @[self.summableField];
    }
}

-(void)loadFromOrganizer{
    if (self.organizer==nil) {
        self.organizer = [GCAppGlobal organizer];
    }
    GCActivityMatchBlock filter = nil;
    BOOL checkActivityType = ![self.activityType isEqualToString:GC_TYPE_ALL];
    NSDate * filterDate = nil;
    if(self.fromDate) {
        // substract longTermPeriod for the moving average and short Term Period to account for the shift
        filterDate = [self.longTermPeriod applyToDate:self.fromDate];
        filterDate = [self.shortTermPeriod applyToDate:filterDate];
    }

    if (checkActivityType || filterDate!=nil) {
        filter = ^(GCActivity*act){
            BOOL keep = !checkActivityType || [act.activityType isEqualToString:self.activityType];
            if (filterDate) {
                keep = keep && ([filterDate compare:act.date] == NSOrderedAscending);
            }
            return keep;
        };
    }

    gcIgnoreMode ignoreMode = [self.activityType isEqualToString:GC_TYPE_DAY] ? gcIgnoreModeDayFocus : gcIgnoreModeActivityFocus;
    NSDictionary * series = [self.organizer fieldsSeries:self.fields matching:filter useFiltered:self.useFilter ignoreMode:ignoreMode];
    NSMutableArray * seriesArray = [NSMutableArray arrayWithCapacity:self.fields.count];
    NSUInteger minimumPoints = 0;
    for (GCField * field in self.fields) {
        GCStatsDataSerieWithUnit * serie = series[field];
        GCStatsDataSerieFilter * seriefilter = [self.organizer standardFilterForField:field];
        if (seriefilter) {
            serie = [seriefilter filteredSerieWithUnitFrom:serie];
        }
        if (serie && serie.count > minimumPoints) {
            [seriesArray addObject:serie];
        }else{
            RZLog(RZLogInfo, @"Not enough points for performance %@: %lu < 30", self.activityType, serie.count);
        }
    }

    self.series = [NSArray arrayWithArray:seriesArray];

    NSMutableSet<NSNumber*> * dates = [NSMutableSet set];
    for (GCActivity * act in self.useFilter ? [self.organizer filteredActivities] : [self.organizer activities]) {
        if (![act ignoreForStats:ignoreMode] && (filter == nil || filter(act))) {
            [dates addObject:@(act.date.timeIntervalSinceReferenceDate)];
        }
    }
    self.activityDates = dates;
}

+(GCStatsDataSerie*)dailySumsOf:(GCStatsDataSerie*)serie calendar:(NSCalendar*)calendar{
    // As summedSerieByUnit:fillMethod: did (nil under two points), but by calendar day.
    if (serie.count < 2 || calendar == nil) {
        return nil;
    }
    [serie sortByX];
    NSDate * firstDay = [calendar startOfDayForDate:[serie dataPointAtIndex:0].date];
    NSDate * lastDay = [calendar startOfDayForDate:[serie dataPointAtIndex:serie.count-1].date];
    NSInteger days = [calendar components:NSCalendarUnitDay fromDate:firstDay toDate:lastDay options:0].day;
    if (days < 0) {
        return nil;
    }
    size_t range = (size_t)days + 1;
    NSMutableData * buffer = [NSMutableData dataWithLength:range * sizeof(double)];
    if (buffer == nil) {
        return nil;
    }
    double * values = (double*)buffer.mutableBytes;
    for (GCStatsDataPoint * point in serie) {
        NSDate * day = [calendar startOfDayForDate:point.date];
        NSInteger index = [calendar components:NSCalendarUnitDay fromDate:firstDay toDate:day options:0].day;
        if (index >= 0 && (size_t)index < range) {
            values[index] += point.y_data;
        }
    }
    GCStatsDataSerie * rv = RZReturnAutorelease([[GCStatsDataSerie alloc] init]);
    for (size_t i = 0; i < range; i++) {
        // The start of each calendar day (23 or 25 h apart around a daylight saving
        // change). A day with no activity is a load of 0 (no value point), as before.
        NSDate * day = [calendar dateByAddingUnit:NSCalendarUnitDay value:(NSInteger)i toDate:firstDay options:0];
        double x = day.timeIntervalSinceReferenceDate;
        if (values[i] != 0.) {
            [rv addDataPointWithX:x andY:values[i]];
        }else{
            [rv addDataPointNoValueWithX:x];
        }
    }
    return rv;
}

+(GCStatsDataSerie*)dailyMovingAverageOf:(GCStatsDataSerie*)serie days:(NSUInteger)days{
    if (days == 0) {
        return [serie movingAverageForUnit:0.];
    }
    // The window was days x 24 h on points exactly 24 h apart: each day and the `days`
    // before it. Calendar days are 23 to 25 h long, so half a day of slack keeps exactly
    // those days in the window on either side of a daylight saving change.
    return [serie movingAverageForUnit:days * kOneDayTimeInterval + kOneDayTimeInterval / 2.];
}

-(GCStatsDataSerie*)adjustSerie:(GCStatsDataSerie*)serie shift:(GCLagPeriod*)period{
    NSCalendar * calendar = [GCAppGlobal calculationCalendar];
    // From the start of the day of fromDate: the daily points are at the start of their day.
    double from_x = self.fromDate ? [calendar startOfDayForDate:self.fromDate].timeIntervalSinceReferenceDate : 0.;
    double to_x = (serie.lastObject).x_data;
    NSUInteger shift = period ? period.numberOfDays : 0;
    GCStatsDataSerie * rv = [[[GCStatsDataSerie alloc] init] autorelease];
    for (GCStatsDataPoint * point in serie) {
        // Shifted by calendar days, so a shifted point is still the start of a day.
        double x_data = point.x_data;
        if (shift > 0) {
            x_data = [calendar dateByAddingUnit:NSCalendarUnitDay value:(NSInteger)shift toDate:point.date options:0].timeIntervalSinceReferenceDate;
        }
        if (x_data >= from_x && x_data <= to_x) {
            [rv addDataPointWithX:x_data andY:point.y_data];
        }
    }

    return rv;
}

-(BOOL)isEmpty{
    return self.series.count == 0 || (self.series.count > 0 && [self.series[0] count] ==0 );
}
-(GCStatsDataSerieWithUnit*)loadPerActivity{
    [self loadFromOrganizer];

    GCStatsDataSerieWithUnit * serie = nil;
    NSString * scaleDesc = [self.scalingField displayName];
    NSString * sumdesc   = [self.summableField displayName];

    if (self.series.count == 1) {
        serie = self.series[0];
        self.seriesDescription = sumdesc;
    }else if (self.series.count == 2){
        GCStatsDataSerie * s1 = ((GCStatsDataSerieWithUnit*)self.series[0]).serie;
        GCStatsDataSerie * s2 = ((GCStatsDataSerieWithUnit*)self.series[1]).serie;
        [s1 sortByX];
        [s2 sortByX];
        self.seriesDescription = [NSString stringWithFormat:@"%@ x %@", sumdesc, scaleDesc];
        serie = [GCStatsDataSerieWithUnit dataSerieWithUnit:[GCUnit unitForKey:@"dimensionless"] andSerie:[s1 operate:gcStatsOperandMultiply with:s2]];
    }else if( self.series.count != 0){
        RZLog(RZLogError, @"Invalid number of series %lu", (unsigned long)self.series.count);
    }

    NSMutableSet<NSNumber*> * dates = [NSMutableSet setWithSet:self.activityDates];
    for (GCStatsDataPoint * point in serie.serie) {
        [dates removeObject:@(point.x_data)];
    }
    NSMutableArray<NSDate*> * without = [NSMutableArray arrayWithCapacity:dates.count];
    for (NSNumber * x in dates) {
        [without addObject:[NSDate dateWithTimeIntervalSinceReferenceDate:x.doubleValue]];
    }
    self.datesWithoutLoad = without;
    return serie;
}

-(void)calculate{
    GCStatsDataSerieWithUnit * serie = [self loadPerActivity];
    if (serie) {
        // Daily load by calendar day of the stats calendar. Was bucketed from the first
        // activity's time of day, so the days moved with the lookback.
        serie.serie = [GCHistoryPerformanceAnalysis dailySumsOf:serie.serie calendar:[GCAppGlobal calculationCalendar]];
        self.serie = serie;
        
        self.longTermSerie = [GCStatsDataSerieWithUnit dataSerieWithUnit:serie.unit andSerie:[GCHistoryPerformanceAnalysis dailyMovingAverageOf:serie.serie days:self.longTermPeriod.numberOfDays]];
        self.shortTermSerie = [GCStatsDataSerieWithUnit dataSerieWithUnit:serie.unit andSerie:[GCHistoryPerformanceAnalysis dailyMovingAverageOf:serie.serie days:self.shortTermPeriod.numberOfDays]];
        self.longTermSerie.serie = [self adjustSerie:self.longTermSerie.serie shift:self.shortTermPeriod];
        self.shortTermSerie.serie= [self adjustSerie:self.shortTermSerie.serie shift:nil];
    }
}
@end
