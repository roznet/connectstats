//  MIT Licence
//
//  Created on 24/12/2013.
//
//  Copyright (c) 2013 Brice Rosenzweig.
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

#import "GCDerivedOrganizer.h"
#import "GCAppGlobal.h"
#import "GCActivity+CalculatedTracks.h"
#import "GCActivitiesOrganizer.h"
#import "GCDerivedGroupedSeries.h"
#import "GCAppProfiles.h"
#import "GCDerivedQueueElement.h"

//Process Loop
//   Entry: Array Of Activities
//   X If allready a process queue, don't do anything
//   X set the queue for all activities not already processed
//   X Next: Take last object in queue and process
//   X  if no more in queue -> set queue to nil

//Process One activity
//    do all calculated tracks
//    loops (field,calctype) in calculated tracks
//     loop bucket in (year,month,all)
//        get current serieId & Serie for (bucket,atype,calctype,field)
//        check it wasn't processed
//        process
//        record it was processed: (SerieId -> ActivityId) in main db
//        save new serie

//Database Main
//   SerieId -> Serie Identifiers
//   Cache all SerieId Available.
//   Cache all SerieId -> ActivityId used

//Serie Identified
//      serieType: bestRollingProfile|timeInZone
//      activityType,
//      fieldName: WeightedMeanHeartRate|WeightedMeanPower|WeightedMeanSpeed
//      bucketKey:  all|MMMYY|YYYY

//Full Save:
//      serieType: bestRollingProfile|timeInZone
//      activityType,
//      fieldName: WeightedMeanHeartRate|WeightedMeanPower|WeightedMeanSpeed
//      timePeriod: month|year|overall
//      bucketStart
//      bucketEnd
//      uom
//

NSString * kNOTIFY_DERIVED_END = @"derived_end";
NSString * kNOTIFY_DERIVED_NEXT = @"derived_next";

// 4: BestEfforts of FitFileParser (#186). With a new version, the curves have to start again from empty: they are merged by
// maximum, so values that were too high would stay. That is what the files' names are for (GCAppProfiles).
static NSInteger kDerivedCurrentVersion = 4;
/// Activities calculated between two saves, by processSome.
static NSUInteger kDerivedBatchSize = 8;
static BOOL kDerivedEnabled = true;




@interface GCDerivedOrganizer ()
@property (nonatomic,retain) FMDatabase * db;
@property (nonatomic,retain) dispatch_queue_t worker;
@property (nonatomic,retain) NSMutableArray * queue;
@property (nonatomic,assign) GCWebConnect * web;
@property (nonatomic,retain) RZPerformance * performance;

@property (nonatomic,retain) NSMutableDictionary * processedActivities;

// Old style storage by hard coded series
@property (nonatomic,retain) NSMutableDictionary<NSString*,GCDerivedDataSerie*> * derivedSeries;
@property (nonatomic,retain) NSMutableDictionary * modifiedSeries;

// New style storage by time series database
@property (nonatomic,retain) NSMutableDictionary<NSDictionary*,GCStatsDataSerie*> * seriesByKeys;
@property (nonatomic,retain) NSMutableDictionary<NSDictionary*,GCStatsDataSerie*> * historicalSeriesByKeys;

@property (nonatomic, retain) NSString * useDerivedFilePrefix;
// The next two are used on the worker, and emptied by a profile switch on the main thread: always @synchronized(self).
/// Calculated, but without any curve to save: nothing in modifiedSeries says that they are done.
@property (nonatomic,retain) NSMutableSet<NSString*> * processedWithoutSerie;
/// Tried by processSome since the profile was loaded. What couldn't be recorded isn't tried again and again.
@property (nonatomic,retain) NSMutableSet<NSString*> * attemptedActivities;
/// processSome goes on until every recent activity is done.
@property (nonatomic,assign) BOOL continueProcessing;
@property (nonatomic,assign) NSUInteger continuedBatches;
/// The automatic power zones were made without the curves being calculated now.
@property (nonatomic,assign) BOOL zonesRequireRefresh;

@property (nonatomic, assign) BOOL loadDetailsNeeded;
@property (nonatomic, assign) BOOL loadDetailsCompleted;
@end

@implementation GCDerivedOrganizer

-(instancetype)init{
    return [self initWithDb:nil andThread:nil];
}

-(NSString*)description{
    return [NSString stringWithFormat:@"<%@:%lu series>", NSStringFromClass([self class]), (long unsigned)self.derivedSeries.count];
}

-(GCDerivedOrganizer*)initWithDb:(FMDatabase*)aDb thread:(dispatch_queue_t)thread andFilePrefix:(NSString*)filePrefix{
    self = [super init];
    if (self) {
        self.db = aDb;
        self.worker = thread;
        self.queue = nil;
        self.web = [GCAppGlobal web];
        [self.web attach:self];
        self.useDerivedFilePrefix = filePrefix;
        
    }
    return self;
}

-(GCDerivedOrganizer*)initWithDb:(FMDatabase*)aDb andThread:(dispatch_queue_t)thread{
    return [self initWithDb:aDb thread:thread andFilePrefix:nil];
}
-(GCDerivedOrganizer*)initTestModeWithDb:(FMDatabase*)aDb thread:(dispatch_queue_t)thread andFilePrefix:(NSString*)filePrefix{
    GCDerivedOrganizer * rv = [self initWithDb:aDb thread:thread andFilePrefix:filePrefix];
    [rv ensureDetailsLoaded];
    return rv;
}

-(void)dealloc{
    [self.web detach:self];
    [_modifiedSeries release];
    [_processedActivities release];
    [_processedWithoutSerie release];
    [_attemptedActivities release];
    [_db release];
    [_performance release];
    [_derivedSeries release];
    [_queue release];
    [_seriesByKeys release];
    [_historicalSeriesByKeys release];
    [_useDerivedFilePrefix release];

    [super dealloc];
}

-(BOOL)ensureDetailsLoaded{
    @synchronized (self) {
        self.loadDetailsNeeded = true;
        if( self.loadDetailsCompleted ){
            return true;
        }
    }
    if (self.worker==nil) {
        if( self.db ){
            [self loadFromDb];
        }else{
            self.derivedSeries= [NSMutableDictionary dictionary];
        }
        return true;
    }else{
        dispatch_async(self.worker,^(){
            [self loadFromDb];
        });
        return false;
    }
}


#pragma mark - Load Derived Series

-(NSString*)derivedFilePrefix{
    return self.useDerivedFilePrefix ? self.useDerivedFilePrefix : [[GCAppGlobal profile] currentDerivedFilePrefix];
}

-(void)loadFromDb{

    if ( kDerivedEnabled) {
        RZPerformance * perf = [RZPerformance start];
        FMDatabase * db = [self deriveddb];
        if( db ){
            NSMutableDictionary * newDerivedSeries = [NSMutableDictionary dictionaryWithCapacity:10];
            FMResultSet * res= [db executeQuery:@"SELECT * FROM gc_derived_series"];
            while ([res next]) {
                GCDerivedDataSerie * serie = [GCDerivedDataSerie derivedDataSerieFromResultSet:res];
                serie.fileNamePrefix = self.derivedFilePrefix;
                newDerivedSeries[serie.key] = serie;
            }
            @synchronized (self.derivedSeries) {
                self.derivedSeries = newDerivedSeries;
            }
            
            [self loadProcesseActivities];
            
            [self loadHistoricalFileSeries];
            
            for (GCUnit * xUnit in @[ GCUnit.second, GCUnit.meter ]) {
                NSString * tableName = [self standardSerieDatabaseNameFor:xUnit];
                if( [db tableExists:tableName]){
                    GCStatsDatabase * statsDb = [GCStatsDatabase database:db table:tableName];
                    if( self.seriesByKeys == nil ){
                        self.seriesByKeys = [NSMutableDictionary dictionaryWithDictionary:[statsDb loadByKeys]];
                    }else{
                        NSDictionary * next = [statsDb loadByKeys];
                        [self.seriesByKeys addEntriesFromDictionary:next];
                    }
                }
            }
            
            if( self.seriesByKeys.count > 0){
                RZLog(RZLogInfo, @"Loaded %d derived series and %@ series by key %@", (int)self.derivedSeries.count, @(self.seriesByKeys.count), perf);
            }else{
                RZLog(RZLogInfo, @"Loaded %d derived series", (int)self.derivedSeries.count);
            }
        }
    }
    self.loadDetailsCompleted = true;
}

-(void)loadHistoricalFileSeries{
    BOOL convert = ! [[self deriveddb] tableExists:@"gc_converted_historical_second"];
    
    GCStatsDatabase * statsDb = [GCStatsDatabase database:[self deriveddb] table:@"gc_converted_historical_second"];
    if( convert ){
        RZPerformance * perf = [RZPerformance start];
        for (NSString * key in self.derivedSeries) {
            GCDerivedDataSerie * serie = self.derivedSeries[key];
            if( serie.derivedPeriod == gcDerivedPeriodMonth){
                GCStatsDataSerieWithUnit * base = serie.serieWithUnit;
                if( [base.xUnit canConvertTo:[GCUnit second]] ){
                    GCStatsDataSerieWithUnit * standardSerie = [GCActivity standardSerieSampleForXUnit:base.xUnit];
                    // Make sure we reduce from a copy so we don't destroy the main serie
                    base = [GCStatsDataSerieWithUnit dataSerieWithOther:base];
                    [GCStatsDataSerie reduceToCommonRange:standardSerie.serie and:base.serie];
                    NSDictionary * keys = @{
                        @"date":serie.bucketStart,
                        @"field":serie.field.key,
                        @"activityType":serie.activityType
                    };
                    [statsDb save:base.serie keys:keys];
                }
            }
        }
        RZLog(RZLogInfo, @"Converted all in %@", perf);
    }
    self.historicalSeriesByKeys = [NSMutableDictionary dictionaryWithDictionary:[statsDb loadByKeys]];
}

#pragma mark - access Standardized Series

-(GCStatsSerieOfSerieWithUnits*)historicalTimeSeriesOfSeriesFor:(GCField*)field{
    GCStatsSerieOfSerieWithUnits * serieOfSerie = [GCStatsSerieOfSerieWithUnits serieOfSerieWithUnits:[GCUnit date]];
    for (NSDictionary * keys in self.historicalSeriesByKeys) {
        if( [keys[@"activityType"] isEqualToString:field.activityType] && [keys[@"field"] isEqualToString:field.key] ){
            NSNumber * dateNum = keys[@"date"];
            NSDate * date = [NSDate dateWithTimeIntervalSince1970:dateNum.doubleValue];
            
            GCStatsDataSerie * serie = self.historicalSeriesByKeys[keys];
            GCStatsDataSerieWithUnit * serieu=[GCStatsDataSerieWithUnit dataSerieWithUnit:[field unit] xUnit:[GCUnit second] andSerie:serie];
            [serieOfSerie addSerie:serieu forDate:date];
        }
    }
    return serieOfSerie;
}

-(GCStatsSerieOfSerieWithUnits*)timeserieOfSeriesFor:(GCField*)field inActivities:(NSArray<GCActivity*>*)activities{
    
    GCStatsSerieOfSerieWithUnits * serieOfSerie = [GCStatsSerieOfSerieWithUnits serieOfSerieWithUnits:[GCUnit date]];
    
    GCUnit * xUnit = field.fieldFlag == gcFieldFlagWeightedMeanSpeed ? GCUnit.meter : GCUnit.second;
    
    for (GCActivity * act in activities) {
        GCStatsDataSerie * serie = self.seriesByKeys[ @{ @"activityId": act.activityId, @"fieldKey":field.key}];
        if( serie ){
            GCStatsDataSerieWithUnit * serieu=[GCStatsDataSerieWithUnit dataSerieWithUnit:[act storeUnitForField:field] xUnit:xUnit andSerie:serie];
            [serieu convertToUnit:[act displayUnitForField:field]];
            [serieOfSerie addSerie:serieu forDate:act.date];
        }
    }
    return serieOfSerie;
}

-(NSDictionary<NSString*,NSArray<NSString*>*>*)availableActivitiesAndFieldsForTimeSeries{
    NSMutableDictionary * rv = [NSMutableDictionary dictionary];
    
    for (NSDictionary * dict in self.seriesByKeys) {
        NSString * aId = dict[@"activityId"];
        NSString * fieldKey = dict[@"fieldKey"];
        NSMutableArray * one = rv[aId];
        if( one == nil){
            rv[aId] = [NSMutableArray arrayWithObject:fieldKey];
        }else{
            if( ! [one containsObject:fieldKey]){
                [one addObject:fieldKey];
            }
        }
    }
    return rv;
}

-(GCStatsDataSerie*)serieFor:(GCDerivedDataSerie*)derivedSerie{
    return nil;
}

#pragma mark - access Aggregated Series

-(GCDerivedDataSerie*)derivedDataSerie:(gcDerivedType)type
                                 field:(GCField*)field
                                period:(gcDerivedPeriod)period
                               forDate:(NSDate*)date{
        GCDerivedDataSerie * serie = [GCDerivedDataSerie derivedDataSerie:type
                                                                    field:field
                                                                   period:period
                                                                  forDate:date];
        NSString * key = serie.key;

        GCDerivedDataSerie * existing = self.derivedSeries[key];
        if (!existing) {
            self.derivedSeries[key] = serie;
            existing = serie;
            [serie saveToDb:self.deriveddb];
        }
        if( existing.fileNamePrefix == nil){
            existing.fileNamePrefix = self.derivedFilePrefix;
        }
        
        return existing;
}

-(GCDerivedDataSerie*)derivedDataSerieForKey:(NSString*)key{
    // Read from the worker by the stats cards: same lock as groupedSeriesMatching:.
    GCDerivedDataSerie * rv = nil;
    @synchronized (self.derivedSeries) {
        rv = RZReturnAutorelease(RZReturnRetain(self.derivedSeries[key]));
    }
    return rv;
}

-(NSArray<GCDerivedGroupedSeries*>*)groupedSeriesMatching:(GCDerivedDataSerieMatchBlock)match{
    NSMutableArray * rv = [NSMutableArray array];

    NSMutableDictionary * byField = [NSMutableDictionary dictionary];

    @synchronized (self.derivedSeries) {
        for (NSString * key in self.derivedSeries) {
            GCDerivedDataSerie * serie = self.derivedSeries[key];
            if (!serie.isEmpty && match(serie)) {
                GCDerivedGroupedSeries * grouped = byField[serie.field];
                if (grouped == nil) {
                    grouped = [GCDerivedGroupedSeries groupedSeriesStartingWith:serie];
                    byField[serie.field] = grouped;
                }else{
                    [grouped addSerie:serie];
                }
            }
        }
    }
    NSArray * keys = [[byField allKeys] sortedArrayUsingComparator:^(GCField * f1, GCField * f2){
        // Reverse order from display field (we want power, hr, speed)
        return [f2 compare:f1];
    }];
    for (NSString * key in keys) {
        [rv addObject:byField[key]];
    }
    return rv;
}

-(void)clearModifiedSeries{
    self.modifiedSeries = [NSMutableDictionary dictionary];
}

-(void)recordModifiedSerie:(GCDerivedDataSerie*)serie withActivity:(GCActivity*)activity{
    NSString * key = serie.key;
    if (!self.modifiedSeries) {
        self.modifiedSeries = [NSMutableDictionary dictionary];
    }
    NSMutableDictionary * acts = self.modifiedSeries[key];
    if (!acts) {
        self.modifiedSeries[key] = [NSMutableDictionary dictionaryWithDictionary:@{ activity.activityId : @1 }];
    }else{
        self.modifiedSeries[key][activity.activityId] = @1;
    }
}

-(void)saveModifiedSeries{
    NSMutableDictionary * activities = [NSMutableDictionary dictionary];

    NSUInteger updateCount = 0;
    for (NSString * key in self.modifiedSeries) {
        GCDerivedDataSerie * serie = self.derivedSeries[key];
        if( [serie saveToFile] ){
            updateCount++;
            NSDictionary * activityIds = self.modifiedSeries[key];
            for (NSString * activityId in activityIds) {
                activities[activityId] = activityId;
            }
        }
    }
    if (updateCount > 0) {
        RZLog(RZLogInfo, @"Derived updated %lu series", (unsigned long)updateCount);
    }
    NSSet<NSString*> * withoutSerie = nil;
    @synchronized (self) {
        withoutSerie = [NSSet setWithSet:self.processedWithoutSerie ?: [NSSet set]];
    }
    for (NSString * activityId in withoutSerie) {
        activities[activityId] = activityId;
    }
    BOOL haserror = false;
    [self.deriveddb beginTransaction];
    for (NSString * aId in activities) {
        if (![self recordProcessedActivity:aId]){
            haserror = true;
        }
    }
    if( !haserror ){
        [self.deriveddb commit];
        self.modifiedSeries = [NSMutableDictionary dictionary];
        @synchronized (self) {
            [self.processedWithoutSerie minusSet:withoutSerie];
        }
    }
}

#pragma mark - rebuild

-(NSArray<GCField*>*)fieldsForActivity:(GCActivity*)activity{
    NSArray<GCField*>*fields = @[ [GCField fieldForFlag:gcFieldFlagWeightedMeanHeartRate andActivityType:activity.activityType],
                                  [GCField fieldForFlag:gcFieldFlagWeightedMeanSpeed andActivityType:activity.activityType],
                                  [GCField fieldForFlag:gcFieldFlagPower andActivityType:activity.activityType],
    ];
    NSMutableArray * rv = [NSMutableArray array];
    for (GCField * field in fields) {
        if( [activity hasField:field] && [activity canHaveBestEffortsFor:field] ){
            [rv addObject:field];
        }
    }
    return rv;
}

-(NSArray<GCDerivedDataSerie*>*)validDerivedSeriesForActivity:(GCActivity*)act type:(gcDerivedType)type andPeriod:(gcDerivedPeriod)period{
    NSArray<GCField*>*fields = [self fieldsForActivity:act];
    NSMutableArray * rv = [NSMutableArray array];
    for (GCField * field in fields) {
        [rv addObject:[self derivedDataSerie:type field:field period:period forDate:act.date]];
    }
    return rv;
}

-(void)clearDataForSerie:(GCDerivedDataSerie*)serie{
    [serie clearDataAndFile];
}

-(void)rebuildDependentDerivedDataSerie:(gcDerivedType)type
                   forActivity:(GCActivity*)act{
    gcDerivedPeriod period = gcDerivedPeriodMonth;

    NSArray<GCDerivedDataSerie*> * series = [self validDerivedSeriesForActivity:act type:type andPeriod:period];

    // Redo Years with the months
    NSMutableArray * years = [NSMutableArray array];
    for (GCDerivedDataSerie * child in series) {
        for (GCDerivedDataSerie * serie in self.derivedSeries.allValues) {
            if( serie.derivedPeriod == gcDerivedPeriodYear && [serie dependsOnSerie:child] ){
                [years addObject:serie];
            }
        }
    }
    for (GCDerivedDataSerie * serie in years) {
        gcStatsOperand operand = serie.serieWithUnit.unit.betterIsMin ? gcStatsOperandMin : gcStatsOperandMax;
        [serie reset];
        for (GCDerivedDataSerie * one in self.derivedSeries.allValues) {
            if( one.derivedPeriod == gcDerivedPeriodMonth && [serie dependsOnSerie:one] ){
                RZLog( RZLogInfo, @"rebuild %@ using(%@) %@", serie.key, operand == gcStatsOperandMin ? @"min" : @"max", one.key);
                [serie operate:operand with:one.serieWithUnit from:act];
            }
        }
    }
    // Then Redo All with the years
    NSMutableArray * all = [NSMutableArray array];
    for (GCDerivedDataSerie * child in series) {
        for (GCDerivedDataSerie * serie in self.derivedSeries.allValues) {
            if( serie.derivedPeriod == gcDerivedPeriodAll && [serie dependsOnSerie:child] ){
                [all addObject:serie];
            }
        }
    }
    for (GCDerivedDataSerie * serie in all) {
        gcStatsOperand operand = serie.serieWithUnit.unit.betterIsMin ? gcStatsOperandMin : gcStatsOperandMax;
        [serie reset];
        for (GCDerivedDataSerie * one in self.derivedSeries.allValues) {
            if( one.derivedPeriod == gcDerivedPeriodYear && [serie dependsOnSerie:one] ){
                RZLog( RZLogInfo, @"rebuild %@ using(%@) %@", serie.key, operand == gcStatsOperandMin ? @"min" : @"max", one.key);
                [serie operate:operand with:one.serieWithUnit from:act];
            }
        }
    }
}

-(void)rebuildDerivedDataSerie:(gcDerivedType)type
                   forActivity:(GCActivity*)act
                  inActivities:(NSArray<GCActivity*>*)activities{
    
    // rebuild month, then we'll rebuild the other
    
    gcDerivedPeriod period = gcDerivedPeriodMonth;
    NSArray<GCDerivedDataSerie*> * series = [self validDerivedSeriesForActivity:act type:type andPeriod:period];

    NSMutableArray * toProcess = [NSMutableArray array];
    for (GCActivity * act in activities) {
        for (GCDerivedDataSerie * serie in series) {
            if( [serie containsActivity:act] ){
                [toProcess addObject:act];
                break;
            }
        }
    }
    
    for (GCActivity * activity in toProcess) {
        [self forceReprocessActivity:activity.activityId];
    }
    for (GCDerivedDataSerie * serie in series) {
        RZLog(RZLogInfo,@"rebuild %@ using %@/%@ activities (for %@)", serie.key,  @(toProcess.count), @(activities.count), act);
        [self clearDataForSerie:serie];
    }
    [self processActivities:toProcess rebuild:act];
    
}


#pragma mark - Processed Activities

-(void)loadProcesseActivities{
    FMDatabase * db = [self deriveddb];
    FMResultSet * res = [db executeQuery:@"SELECT * FROM gc_derived_activity_processed"];
    NSMutableDictionary * newProcessedActivities = [NSMutableDictionary dictionary];
    while ([res next]) {
        newProcessedActivities[ [res stringForColumn:@"activityId"] ] = @([res intForColumn:@"version"]);
    }
    self.processedActivities = newProcessedActivities;
}

-(BOOL)recordProcessedActivity:(NSString*)aId{
    BOOL rv = true;
    if (!self.processedActivities) {
        [self loadProcesseActivities];
    }
    self.processedActivities[ aId] = @(kDerivedCurrentVersion);
    if(! [self.deriveddb executeUpdate:@"INSERT OR REPLACE INTO gc_derived_activity_processed (activityId,version) VALUES (?,?)", aId, @(kDerivedCurrentVersion)]){
        rv = false;
        RZLog(RZLogError, @"db error %@", [self.deriveddb lastErrorMessage]);
    };
    return rv;
}

-(void)forceReprocessActivity:(NSString*)aId{
    if (!self.processedActivities) {
        [self loadProcesseActivities];
    }
    if( self.processedActivities[aId]){
        [self.processedActivities removeObjectForKey:aId];
        if(! [self.deriveddb executeUpdate:@"DELETE FROM gc_derived_activity_processed WHERE activityId = ?", aId]){
            RZLog(RZLogError, @"db error %@", [self.deriveddb lastErrorMessage]);
        };

    }

}

-(BOOL)activityAlreadyProcessed:(GCActivity*)activity{

    if (!self.processedActivities) {
        [self loadProcesseActivities];
    }
    return [self.processedActivities[ activity.activityId ] integerValue] >= kDerivedCurrentVersion;
}

-(BOOL)activityRequireProcessing:(GCActivity*)activity{
    // check if already in database
    if (![activity.activityType isEqualToString:GC_TYPE_RUNNING] && ![activity.activityType isEqualToString:GC_TYPE_CYCLING]) {
        return false;
    }
    return (![activity ignoreForStats:gcIgnoreModeActivityFocus]) &&
        [activity trackPointsRequireDownload] == false &&
        ![self activityAlreadyProcessed:activity] ;
}

/// The first day of the month, 12 months ago. The curves aren't calculated by themselves for what is before: only when
/// their month is rebuilt.
+(NSDate*)automaticProcessingStartFrom:(NSDate*)date{
    NSCalendar * calendar = [GCAppGlobal calculationCalendar];
    NSDate * start = nil;
    [calendar rangeOfUnit:NSCalendarUnitMonth startDate:&start interval:nil forDate:date];
    return [calendar dateByAddingUnit:NSCalendarUnitMonth value:-12 toDate:start options:0];
}

-(BOOL)isInAutomaticProcessingRange:(GCActivity*)activity{
    return [activity.date compare:[GCDerivedOrganizer automaticProcessingStartFrom:[NSDate date]]] != NSOrderedAscending;
}

-(NSArray<GCActivity*>*)activitiesToKeepUpToDate{
    return [[GCAppGlobal organizer] activities];
}

-(NSSet<NSString*>*)attemptedActivitiesSnapshot{
    @synchronized (self) {
        return [NSSet setWithSet:self.attemptedActivities ?: [NSSet set]];
    }
}

-(NSArray*)activitiesRequiringProcessingIn:(NSArray*)activities limit:(NSUInteger)limit{
    NSMutableArray * rv = [NSMutableArray arrayWithCapacity:limit < activities.count ? limit : activities.count];
    NSSet<NSString*> * attempted = [self attemptedActivitiesSnapshot];
    for (GCActivity * act in activities) {
        if ([self isInAutomaticProcessingRange:act] && ![attempted containsObject:act.activityId] && [self activityRequireProcessing:act]) {
            [rv addObject:act];
        }
        if (rv.count>=limit) {
            break;
        }
    }
    return rv;
}


#pragma mark - Reconstruction

-(NSArray<GCDerivedDataSerie*>*)bestMatchingDerivedSerieFor:(GCDerivedDataSerie *)serie completion:(GCDerivedDidCompleteBestMatchingSeriesBlock)handler{
    NSArray<GCDerivedDataSerie*>* rv =  nil;
    if( self.worker && handler ){
        if( self.worker && handler ){
            dispatch_async(self.worker, ^(){
                handler( [self bestMatchingDerivedSerieFor:serie] );
            });
        }
    }else{
        rv = [self bestMatchingDerivedSerieFor:serie];
        if( handler ){
            handler( rv );
        }
    }
    return rv;
}

-(NSArray<GCActivity*>*)bestMatchingActivitySerieFor:(GCDerivedDataSerie*)serie within:(NSArray<GCActivity*>*)activities completion:(GCDerivedDidCompleteBestMatchingActivitiesBlock)handler{
    NSArray<GCActivity*> * rv = nil;
    if( self.worker && handler ){
        dispatch_async(self.worker, ^(){
            handler( [self bestMatchingActivitySerieFor:serie within:activities] );
        });
    }else{
        rv = [self bestMatchingActivitySerieFor:serie within:activities];
        if( handler){
            handler( rv );
        }
    }
    return rv;
}

-(NSArray<GCDerivedDataSerie*>*)bestMatchingDerivedSerieFor:(GCDerivedDataSerie *)serie{
    // don't go further that current serie
    NSUInteger count = serie.serieWithUnit.count;
    
    NSMutableArray<GCDerivedDataSerie*>* rv = [NSMutableArray arrayWithCapacity:count];
    BOOL betterIsMin = serie.serieWithUnit.unit.betterIsMin;
    
    for (GCDerivedDataSerie * one in self.derivedSeries.allValues) {
        if( one.derivedPeriod == gcDerivedPeriodMonth && [serie dependsOnSerie:one] ){
            if( rv.count == 0){
                // first round, just put activity everywhere
                for( NSUInteger idx = 0; idx < count; idx++){
                    // fill all with first, even is size of one is too small, we'll be careful later
                    [rv addObject:one];
                }
            }else{
                GCStatsDataSerieWithUnit * oneBest = one.serieWithUnit;

                for (NSUInteger idx = 0; idx < MIN(count,oneBest.count); idx ++ ) {
                    GCDerivedDataSerie * currentBestSerie = rv[idx];
                    GCStatsDataSerieWithUnit * currentBest = currentBestSerie.serieWithUnit;
                    
                    if( idx < currentBest.count ){
                        double y_best = [currentBest dataPointAtIndex:idx].y_data;
                        double check_y_best = [oneBest dataPointAtIndex:idx].y_data;
                        if( betterIsMin ){
                            if( check_y_best < y_best ){
                                rv[idx] = one;
                            }
                        }else{
                            if( check_y_best > y_best ){
                                rv[idx] = one;
                            }
                        }
                    }else{
                        // current is going further that last best ,fill with this one.
                        rv[idx] = one;
                    }
                }
            }
        }
    }
    return rv;
}


-(NSArray<GCActivity*>*)bestMatchingActivitySerieFor:(GCDerivedDataSerie*)serie within:(NSArray<GCActivity*>*)activities{
    // don't go further that current serie
    NSUInteger count = serie.serieWithUnit.count;
    
    NSArray<GCActivity*>* relevantActivities = [serie containedActivitiesIn:activities];
    
    NSMutableArray<GCActivity*>* rv = [NSMutableArray arrayWithCapacity:count];
    BOOL betterIsMin = serie.serieWithUnit.unit.betterIsMin;
    
    for (GCActivity * act in relevantActivities) {
        if( [serie containsActivity:act] ){
            if( rv.count == 0){
                // first round, just put activity everywhere
                for( NSUInteger idx = 0; idx < count; idx++){
                    // We may add act beyond the size of that act's best serie.
                    [rv addObject:act];
                }
            }else{
                if( ![act trackPointsRequireDownload]){
                    GCStatsDataSerieWithUnit * actBest = [act calculatedSerieForField:serie.field.correspondingBestRollingField thread:nil];
                    for (NSUInteger idx = 0; idx < MIN(count,actBest.count); idx ++ ) {
                        GCActivity * currrentBestActivity = rv[idx];
                        GCStatsDataSerieWithUnit * currentBest = [currrentBestActivity calculatedSerieForField:serie.field.correspondingBestRollingField thread:nil];
                        if( idx < currentBest.count){
                            double y_best = [currentBest dataPointAtIndex:idx].y_data;
                            double check_y_best = [actBest dataPointAtIndex:idx].y_data;
                            if( betterIsMin ){
                                if( check_y_best < y_best ){
                                    rv[idx] = act;
                                }
                            }else{
                                if( check_y_best > y_best ){
                                    rv[idx] = act;
                                }
                            }
                        }else{
                            // If idx is beyond the size of current best, fill with current act, which is going further
                            rv[idx] = act;
                        }
                    }
                }
            }
        }
    }
    return rv;
}


#pragma mark - Processing

-(NSString*)standardSerieDatabaseNameFor:(GCUnit*)unit{
    return [NSString stringWithFormat:@"gc_derived_standard_serie_%@", unit.key];
}


-(void)processStandardizedSerieForActivity:(GCActivity*)activity andField:(GCField*)field{
    GCStatsDataSerieWithUnit * standard = [activity standardizedBestRollingTrack:field thread:nil];
    if( standard && standard.count > 0){
        GCStatsDatabase * statsDb = [GCStatsDatabase database:self.db table:[self standardSerieDatabaseNameFor:standard.xUnit]];
        NSDictionary * keys = @{
            @"activityId" : activity.activityId,
            @"fieldKey" : field.key,
        };
        
        // Before we save if applicable, convert to store unit
        NSArray * storeUnits = @[
            [GCUnit unitForKey:STOREUNIT_DISTANCE],
            [GCUnit unitForKey:STOREUNIT_SPEED],
            [GCUnit unitForKey:STOREUNIT_ELAPSED]
        ];
        for (GCUnit * unit in storeUnits) {
            if( [standard.xUnit canConvertTo:unit] ){
                [standard convertToXUnit:unit];
            }
            if( [standard.unit canConvertTo:unit] ){
                [standard convertToUnit:unit];
            }
        }
        
        RZLog(RZLogInfo, @"derived standard[%@]: %@ %@ %@", standard.xUnit.key, activity.activityId, field.key, standard );
        [statsDb save:standard.serie keys:keys];
        if( ! self.seriesByKeys){
            self.seriesByKeys = [NSMutableDictionary dictionary];
        }
        self.seriesByKeys[keys] = standard.serie;
    }
}

/// Returns false if the activity has no curve for the field.
-(BOOL)processAggregatedSerieForActivity:(GCActivity*)activity derivedType:(gcDerivedType)derivedType andField:(GCField*)field{
    // no worker here, this function should already be on worker
    GCStatsDataSerieWithUnit * serie =  [activity calculatedSerieForField:field.correspondingBestRollingField thread:nil];
    if( serie.count == 0 ){
        return false;
    }

    for (NSNumber * num in @[ @(gcDerivedPeriodAll),@(gcDerivedPeriodMonth),@(gcDerivedPeriodYear)]) {
        gcDerivedPeriod period = num.intValue;
        GCDerivedDataSerie * derivedserie = [self derivedDataSerie:derivedType
                                                             field:field
                                                            period:period
                                                           forDate:activity.date];
        gcStatsOperand operand = [derivedserie.serieWithUnit.unit betterIsMin] ? gcStatsOperandMin : gcStatsOperandMax;
        [derivedserie operate:operand with:serie from:activity];
        [self recordModifiedSerie:derivedserie withActivity:activity];
    }
    return true;
}

-(void)processActivities:(NSArray<GCActivity*>*)activities{
    [self processActivities:activities rebuild:nil];
}


-(void)processActivities:(NSArray<GCActivity*>*)activities rebuild:(GCActivity*)rebuildAct{
    NSMutableArray<GCDerivedQueueElement*> * toProcess = [NSMutableArray array];
    
    if( rebuildAct != nil){
        // Add at the beginning as queue process from last to first
        [toProcess addObject:[GCDerivedQueueElement elementRebuildFor:rebuildAct]];
    }
    
    for (GCActivity * activity in activities) {
        if ([self activityRequireProcessing:activity]) {
            if ([activity.activityType isEqualToString:GC_TYPE_RUNNING] || [activity.activityType isEqualToString:GC_TYPE_CYCLING]){
                // Flag Last on the "First" activity because queue is processed from end of the array
                
                NSArray<GCField*>*fields = [self fieldsForActivity:activity];
                [toProcess addObject:[GCDerivedQueueElement elementAdd:activity fields:fields andType:gcQueueElementTypeBestRolling]];
            }
        }
    }
    
    [self processQueue:toProcess];
}

-(void)processQueueElement:(GCDerivedQueueElement*)element{
    RZPerformance * performance = [RZPerformance start];
    
    switch (element.elementType) {
        case gcQueueElementTypeRebuild:
        {
            for (GCActivity * activity in element.activities) {
                [self rebuildDependentDerivedDataSerie:gcDerivedTypeBestRolling forActivity:activity];
            }
            if ([performance significant]) {
                RZLog(RZLogInfo, @"rebuild %@ heavy: %@", @(element.activities.count), performance);
            }
            break;
        }
            
        case gcQueueElementTypeBestRolling:
        {
            for (GCActivity * activity in element.activities) {
                BOOL obsolete = [activity trackdbIsObsolete:activity.trackdb];
                BOOL hasCurve = false;
                for (GCField * field in element.fields) {
                    if (!obsolete && [activity hasField:field]) {
                        if( [self processAggregatedSerieForActivity:activity derivedType:gcDerivedTypeBestRolling andField:field] ){
                            hasCurve = true;
                            [self processStandardizedSerieForActivity:activity andField:field];
                        }
                    }
                }
                // Its track was read and gives nothing (or it has no field to read): done. A track that couldn't be read may come later.
                BOOL read = element.fields.count == 0 || ( [activity trackpointsReadyNoLoad] && activity.trackpoints.count > 0 );
                if( !obsolete && !hasCurve && read ){
                    @synchronized (self) {
                        if( self.processedWithoutSerie == nil ){
                            self.processedWithoutSerie = [NSMutableSet set];
                        }
                        [self.processedWithoutSerie addObject:activity.activityId];
                    }
                }
                // Not the one on screen
                if (activity != [[GCAppGlobal organizer] currentActivity]) {
                    [activity purgeCache];
                }
            }
            
            if ([performance significant]) {
                RZLog(RZLogInfo, @"%@ heavy: %@", @(element.activities.count), performance);
            }

            break;
        }
            
    }
}

-(void)processQueue:(NSArray<GCDerivedQueueElement*>*)toProcess{
    NSUInteger count = 0;
    if( self.queue ){
        @synchronized (self.queue) {
            [self.queue addObjectsFromArray:toProcess];
            count = self.queue.count;
        }
    }else{
        self.queue = [NSMutableArray arrayWithArray:toProcess];
        count = self.queue.count;
    }
    
    if( self.pauseCalculation ){
        return;
    }
    
    if (count) {
        RZLog( RZLogInfo, @"queue start %d elements", (int)count);
        self.performance= [RZPerformance start];
    }else{
        [self notifyForString:kNOTIFY_DERIVED_END];
        self.queue = nil;
    }
    
    if( self.worker ){
        dispatch_async(self.worker,^(){
            [self processNext];
        });
    }else{
        // Process from last to first, same order as process Next
        while( self.queue.count > 0){
            GCDerivedQueueElement * element = self.queue.lastObject;
            [self notifyForString:kNOTIFY_DERIVED_NEXT];
            @autoreleasepool {
                [self processQueueElement:element];
            }
            [self.queue removeLastObject];
        }
        [self processDone];
        self.queue = nil;
    }
}

-(void)processNext{
    if (self.queue) {
        [self notifyForString:kNOTIFY_DERIVED_NEXT];

        // Process from last to first element in the array
        // so "last" flag for an activity should be tagged accordingly
        GCDerivedQueueElement * element = nil;
        BOOL lastElement = false;
        
        @synchronized (self.queue) {
            element = self.queue.lastObject;
            [element retain];
            [self.queue removeLastObject];
            lastElement = (self.queue.count == 0);
        }

        // The next block follows without a break, so the worker's own pool isn't emptied: 5 MB per activity would stay
        // until the last one.
        @autoreleasepool {
            [self processQueueElement:element];
        }
        
        [element release];
        
        if (lastElement) {
            self.queue = nil;
            // Process Next is only called when worker != nil
            dispatch_async(self.worker,^(){
                [self processDone];
            });
        }else{
            if (self.performance.significant) {
                RZLog(RZLogInfo, @"queue next %d elements %@", (int)self.queue.count, self.performance);
                [self.performance reset];
            }
            dispatch_async(self.worker,^(){
                [self processNext];
            });
        }
    }
}

-(void)processDone{
    RZLog(RZLogInfo, @"queue end %@", self.performance);
    [self saveModifiedSeries];
    [self notifyForString:kNOTIFY_DERIVED_END];
    if( self.continueProcessing ){
        self.continuedBatches += 1;
        // After what is already waiting for the worker, so that a long catch up doesn't hold it
        dispatch_async(self.worker, ^(){
            [self processNextBatch];
        });
    }
}

/// The next activities of the catch up, nothing if a queue is already running: its end comes back here.
-(void)processNextBatch{
    if( !self.continueProcessing || self.queue ){
        return;
    }
    NSArray<GCActivity*> * toProcess = [self activitiesRequiringProcessingIn:[self activitiesToKeepUpToDate] limit:kDerivedBatchSize];
    if( toProcess.count == 0 ){
        self.continueProcessing = false;
        NSUInteger notRecorded = 0;
        for (NSString * activityId in [self attemptedActivitiesSnapshot]) {
            if( [self.processedActivities[activityId] integerValue] < kDerivedCurrentVersion ){
                notRecorded += 1;
            }
        }
        if( notRecorded > 0 ){
            RZLog(RZLogInfo, @"best efforts: %@ activities tried but not recorded, tried again at the next launch", @(notRecorded));
        }
        if( self.zonesRequireRefresh || self.continuedBatches > 1 ){
            RZLog(RZLogInfo, @"best efforts up to date after %@ batches", @(self.continuedBatches));
            self.zonesRequireRefresh = false;
            dispatch_async(dispatch_get_main_queue(), ^(){
                [[GCAppGlobal health] forceZoneRefresh];
            });
        }
        return;
    }
    [self processBatch:toProcess];
}

-(void)processBatch:(NSArray<GCActivity*>*)activities{
    @synchronized (self) {
        if( self.attemptedActivities == nil ){
            self.attemptedActivities = [NSMutableSet set];
        }
        for (GCActivity * activity in activities) {
            [self.attemptedActivities addObject:activity.activityId];
        }
    }
    [self processActivities:activities];
}

#pragma mark - Database and notify

-(FMDatabase*)deriveddb{
    if (!self.db) {
        self.db = [FMDatabase databaseWithPath:[RZFileOrganizer writeableFilePath:[[GCAppGlobal profile] currentDerivedDatabasePath]]];
        [self.db open];
        [GCDerivedOrganizer ensureDbStructure:self.db];
    }
    return self.db;
}

-(BOOL)processesAutomatically{
    return [GCAppGlobal connectStatsVersion] && !self.skipAutomaticProcessing;
}

-(void)processSome{
    if (!kDerivedEnabled) {
        [self notifyForString:kNOTIFY_DERIVED_END];
        return;
    }

    // The first ones now, the others by themselves after (processDone), most recent first. What was saved stays done when
    // the app is closed in the middle, and the next refresh goes on.
    if( self.continueProcessing && self.queue ){
        return; // already running: its next end answers the caller
    }
    self.continuedBatches = 0;
    if( self.processedActivities.count == 0 ){
        self.zonesRequireRefresh = true;
    }
    self.continueProcessing = self.worker != nil && self.processesAutomatically;
    [self processBatch:[self activitiesRequiringProcessingIn:[self activitiesToKeepUpToDate] limit:kDerivedBatchSize]];

}
-(void)notifyCallBack:(id)theParent info:(RZDependencyInfo *)theInfo{
}

+(void)ensureDbStructure:(FMDatabase*)db{

    if (![db tableExists:@"gc_derived_version"]) {
        /*
        for (NSString * table in @[ @"gc_derived_series_files", @"gc_derived_activity_processed",@"gc_derived_series", @"gc_derived_series_data", @"gc_derived_series_unit"]) {
            RZEXECUTEUPDATE(db, [NSString stringWithFormat:@"DROP TABLE IF EXISTS %@", table]);
        }*/
        RZEXECUTEUPDATE(db, @"CREATE TABLE gc_derived_version (version INTEGER)");
        RZEXECUTEUPDATE(db, @"INSERT INTO gc_derived_version (version) VALUES (1)");
    }

    [GCDerivedDataSerie ensureDbStructure:db];
    if (![db tableExists:@"gc_derived_series_files"]) {
        RZEXECUTEUPDATE(db, @"CREATE TABLE gc_derived_series_files (serieId INTEGER PRIMARY KEY, filename TEXT, modified TIMESTAMP DEFAULT CURRENT_TIMESTAMP)");
    }
    if (![db tableExists:@"gc_derived_activity_processed"]) {
        RZEXECUTEUPDATE(db, @"CREATE TABLE gc_derived_activity_processed (activityId TEXT UNIQUE, version INTEGER, modified TIMESTAMP DEFAULT CURRENT_TIMESTAMP)");
    }
}
//
-(void)updateForNewProfile{
    self.continueProcessing = false;
    @synchronized (self) {
        self.attemptedActivities = nil;
        self.processedWithoutSerie = nil;
    }
    self.processedActivities = [NSMutableDictionary dictionary];
    self.derivedSeries = [NSMutableDictionary dictionary];
    self.modifiedSeries = [NSMutableDictionary dictionary];
    self.seriesByKeys = [NSMutableDictionary dictionary];
    self.historicalSeriesByKeys = [NSMutableDictionary dictionary];
    self.useDerivedFilePrefix = nil;
    self.db = nil;
    
    if( self.worker ){
        dispatch_async(self.worker, ^(){
            [self loadFromDb];
        });
    }else{
        [self loadFromDb];
    }
}

-(NSUInteger)cleanAllEmpty{
    RZPerformance * perf = [RZPerformance start];
    NSUInteger count = 0;
    
    for (NSString * key in self.derivedSeries) {
        if( [self.derivedSeries[key] removeFromDbIfEmpty:self.db] ){
            count += 1;
            if( count < 5){
                RZLog(RZLogInfo, @"removing empty %@", self.derivedSeries[key]);
            }
        }
    }
    RZLog(RZLogInfo, @"Removed %@ empty series %@", @(count), perf);
    // Reload
    [self loadFromDb];
    
    return count;
}

@end
