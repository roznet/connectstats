//  MIT Licence
//
//  Created on 26/02/2013.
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

#import "GCHealthOrganizer.h"
#import "GCAppGlobal.h"
#import "GCHealthZoneCalculator.h"
#import "GCHealthZone.h"
#import "GCHealthSleepBlock.h"
#import "GCField.h"
#import "GCActivitiesOrganizer.h"
#import "GCDerivedOrganizer.h"
#import "GCDerivedDataSerie.h"

NSString * kNotifyHealthLoadComplete = @"kNotifyHealthLoadComplete";
NSString * kNotifyHealthLoadNewData = @"kNotifyHealthLoadNewData";

@interface GCHealthOrganizer ()

@property (nonatomic,assign) BOOL loadDetailsCompleted;
@end

@implementation GCHealthOrganizer

-(instancetype)init{
    return [self initWithDb:nil andThread:nil];
}

-(void)dealloc{
    [_measures release];
    [_db release];
    [_zones release];
    [_sleepBlocks release];
    [_worker release];

    [super dealloc];
}

+(void)ensureDbStructure:(FMDatabase*)db{
    [GCHealthMeasure ensureDbStructure:db];
    [GCHealthZone ensureDbStructure:db];
    [GCHealthSleepBlock ensureDbStructure:db];
}

-(GCHealthOrganizer*)initWithDb:(FMDatabase*)db andThread:(dispatch_queue_t)thread{
    self = [super init];
    if (self) {
        self.db = db;
        self.worker = thread;
    }
    return self;
}

-(GCHealthOrganizer*)initTestModeWithDb:(FMDatabase*)db andThread:(dispatch_queue_t)thread{
    GCHealthOrganizer * rv = [self initWithDb:db andThread:thread];
    [self ensureDetailsLoaded];
    return rv;
}

-(BOOL)ensureDetailsLoaded{
    @synchronized (self) {
        if( self.loadDetailsCompleted ){
            return true;
        }
    }
    if( self.worker ){
        dispatch_async(self.worker,^(){
            [self loadFromDb];
        });
        return false;
    }else{
        [self loadFromDb];
    }
    return true;
    
}

-(void)updateForNewProfile{
    self.db = [GCAppGlobal db];
    if (self.worker) {
        dispatch_async(self.worker,^(){
            [self loadFromDb];
        });
    }else{
        [self loadFromDb];
    }
}
-(void)clearAllMeasures{
    if (![self.db executeQuery:@"DELETE FROM gc_health_measures"]) {
        RZLog(RZLogError, @"db error");
    }else{
        self.measures = nil;
    }
}
/// Zones saved in the database plus the automatic ones, which are never saved.
-(NSDictionary<NSString*,GCHealthZoneCalculator*>*)buildZones{
    NSMutableDictionary * zon = [NSMutableDictionary dictionaryWithCapacity:5];
    FMResultSet * res = [self.db executeQuery:@"SELECT * FROM gc_health_zones ORDER BY zoneNumber"];
    while ([res next]) {
        GCHealthZone * one = [GCHealthZone zoneWithResultSet:res];
        if( one){
            NSString * key = [GCHealthZoneCalculator keyForField:one.field andSource:one.source];
            NSMutableArray * arr = zon[key];
            if (!arr) {
                arr = [NSMutableArray arrayWithCapacity:5];
                zon[key] = arr;
            }
            [arr addObject:one];
        }
    }
    NSMutableDictionary * dict = [NSMutableDictionary dictionaryWithCapacity:zon.count];
    for (NSString * key in zon) {
        NSMutableArray * arr = zon[key];
        if (arr.count>0) {
            GCHealthZone * first = arr[0];
            GCHealthZoneCalculator * calc = [GCHealthZoneCalculator zoneCalculatorForZones:arr andField:first.field];
            dict[key] = calc;
        }
    }
    [self addDefaultZoneCalculatorTo:dict];

    return dict;
}

-(void)loadFromDb{
    RZPerformance * perf = [RZPerformance start];
    if( self.db == nil){
        NSMutableDictionary * dict = [NSMutableDictionary dictionary];
        [self addDefaultZoneCalculatorTo:dict];
        self.zones = dict;
        return;
    }
    
    NSMutableArray * meas = [NSMutableArray arrayWithCapacity:100];
    FMResultSet * res = [self.db executeQuery:@"SELECT * FROM gc_health_measures ORDER BY measureDate DESC"];
    if (res == nil) {
        RZLog(RZLogError, @"db error: %@", [self.db lastErrorMessage]);
    }
    NSMutableDictionary<NSString*,NSNumber*> * summary = [NSMutableDictionary dictionary];
    NSUInteger n = 0;
    while ([res next]) {
        GCHealthMeasure * one = [GCHealthMeasure healthMeasureFromResultSet:res];
        if (one) {
            n++;
            [meas addObject:one];
            NSString * key = [res stringForColumn:@"measureType"];
            NSNumber * count = summary[key];
            if( count == nil){
                summary[key] = @1;
            }else{
                summary[key] = @(1 + count.integerValue);
            }
        }
    }
    self.measures = [NSArray arrayWithArray:meas];
    
    self.zones = [self buildZones];

    NSMutableArray * blocks = [NSMutableArray arrayWithCapacity:20];
    res = [self.db executeQuery:@"SELECT * FROM gc_health_sleep_blocks ORDER BY startTime"];
    while ([res next]) {
        [blocks addObject:[GCHealthSleepBlock blockWithResultSet:res]];
    }
    self.sleepBlocks = [blocks sortedArrayUsingSelector:@selector(compare:)];

    RZLog(RZLogInfo,@"Loaded %lu health measures (%@ types) %@", (unsigned long)n, @(summary.count), perf);
    @synchronized (self) {
        self.loadDetailsCompleted = true;
    }
    dispatch_async(dispatch_get_main_queue(), ^(){
        [[NSNotificationCenter defaultCenter] postNotificationName:kNotifyHealthLoadComplete object:nil];
    });

}

-(BOOL)hasHealthData{
    return (self.measures).count>0;
}
-(BOOL)hasZoneData{
    return (self.zones).count>0;
}

#pragma mark - Health Data
-(void)addSleepBlocks:(NSArray*)blocks{

    NSMutableArray * newBlocks= [NSMutableArray arrayWithArray:self.sleepBlocks];

    for (GCHealthSleepBlock *one in blocks) {
        NSUInteger newIndex = [newBlocks indexOfObject:one
                                     inSortedRange:(NSRange){0, newBlocks.count}
                                           options:NSBinarySearchingInsertionIndex
                                       usingComparator:^(GCHealthSleepBlock*o1,GCHealthSleepBlock*o2){
                                           return [o1 compare:o2];
                                       }];
        GCHealthSleepBlock * existing = newIndex < newBlocks.count ? newBlocks[newIndex] : nil;
        if (existing && [existing compare:one] == NSOrderedSame) {
            continue;
        }
        [newBlocks insertObject:one atIndex:newIndex];
        [one saveToDb:self.db];
    }
    self.sleepBlocks = newBlocks;

}
-(BOOL)addHealthMeasure:(GCHealthMeasure*)one{
    if (one && [self measureForId:one.measureId andField:one.field]==nil) {
        [one saveToDb:self.db];
        NSMutableArray * measnew= [NSMutableArray arrayWithArray:self.measures];
        [measnew addObject:one];
        [measnew sortUsingComparator:^(GCHealthMeasure* obj1,GCHealthMeasure* obj2){
            return [obj2.date compare:obj1.date];
        }];
        self.measures = [NSArray arrayWithArray:measnew];
        return true;
    }
    return false;
}
-(GCHealthMeasure*)measureForId:(NSString*)aId andField:(GCField*)field{
    for (GCHealthMeasure * one in self.measures) {
        if ([one.measureId isEqualToString:aId] && [one.field isEqualToField:field]){
            return one;
        }
    }
    return nil;
}



-(GCStatsDataSerieWithUnit*)dataSerieWithUnitForHealthField:(GCField*)field{
    GCUnit * unit = field.unit;
    GCStatsDataSerieWithUnit * rv = [GCStatsDataSerieWithUnit dataSerieWithUnit:unit];
    for (GCHealthMeasure * one in self.measures) {
        if ([one.field isEqualToField:field]) {
            [rv addNumberWithUnit:one.value forDate:one.date];
        }
    }
    return rv;
}

-(NSArray<GCHealthMeasure*>*)measuresForDate:(NSDate*)aDate{
    NSMutableDictionary * dict = [NSMutableDictionary dictionary];
    for (GCHealthMeasure * one in self.measures) {
        if ([one.date compare:aDate]==NSOrderedAscending) {
            GCHealthMeasure * found = dict[one.field];
            if (!found) {
                dict[one.field] = one;
            }
        }
    }
    return [dict allValues];
}

-(GCHealthMeasure*)measureForDate:(NSDate*)aDate andField:(GCField*)aField{
    for (GCHealthMeasure * one in self.measures) {
        if ([one.field matchesField:aField] && [one.date compare:aDate]==NSOrderedAscending) {
            return one;
        }
    }
    return nil;
}

-(GCHealthMeasure*)measureOnSpecificDate:(NSDate*)aDate forField:(GCField*)aField andCalendar:(NSCalendar*)calendar{
    for (GCHealthMeasure * one in self.measures) {
        if ([one.field isEqualToField:aField] && [one.date isSameCalendarDay:aDate calendar:calendar]) {
            return one;
        }
    }
    return nil;
}

#pragma mark - Zones


-(void)deleteZonesFromDbForField:(GCField*)field andSource:(gcHealthZoneSource)source{
    if( ![self.db executeUpdate:@"DELETE FROM gc_health_zones WHERE activityType = ? AND field = ? AND source = ?",
          field.activityType, field.key, [GCHealthZone zoneSourceToKey:source]] ){
        RZLog(RZLogError, @"db error: %@", [self.db lastErrorMessage]);
    }
}

-(void)saveCalculatorsToDb:(NSDictionary<NSString*,GCHealthZoneCalculator*>*)data{
    [self.db setShouldCacheStatements:YES];
    for (NSString * key in data) {
        GCHealthZoneCalculator * calc = data[key];
        // All of them: the set replaced may have more zones, or be numbered from 0 and not 1
        [self deleteZonesFromDbForField:calc.field andSource:calc.source];
        for (GCHealthZone * zone in calc.zones) {
            [zone saveToDb:self.db];
        }
    }
    //[self.db setShouldCacheStatements:NO];
}

-(void)registerZoneCalculators:(NSDictionary<NSString*,GCHealthZoneCalculator*>*)data{
    self.zones = [(self.zones ?: @{}) dictionaryByAddingEntriesFromDictionary:data];
    if(self.worker){
        dispatch_async(self.worker, ^(){
            [self saveCalculatorsToDb:data];
        });
    }
    else{
        [self saveCalculatorsToDb:data];
    }
}
-(GCHealthZoneCalculator*)zoneCalculatorForField:(GCField *)field andSource:(gcHealthZoneSource)source{
    GCHealthZoneCalculator * rv = nil;
    rv = (self.zones)[[GCHealthZoneCalculator keyForField:field andSource:source]];
    return rv;
}
-(GCHealthZoneCalculator*)zoneCalculatorForField:(GCField*)field{
    return [self zoneCalculatorForField:field ignoringKey:nil];
}

-(GCHealthZoneCalculator*)zoneCalculatorWithoutManualForField:(GCField*)field{
    return [self zoneCalculatorForField:field ignoringKey:[GCHealthZoneCalculator keyForField:field andSource:gcHealthZoneSourceManual]];
}

-(GCHealthZoneCalculator*)zoneCalculatorForField:(GCField*)field ignoringKey:(NSString*)ignoredKey{
    GCHealthZoneCalculator * rv = nil;

    NSMutableArray<NSNumber*> * sourceOrder = [NSMutableArray arrayWithObject:@([GCHealthZone zoneSourceFromKey:self.preferredSourceKey])];
    NSString * previous = [[GCAppGlobal profile] configHasKey:CONFIG_ZONE_PREVIOUS_SOURCE];
    if( previous.length > 0 ){
        [sourceOrder addObject:@([GCHealthZone zoneSourceFromKey:previous])];
    }
    // garmin and strava last: nothing has updated them for years
    [sourceOrder addObjectsFromArray:@[ @(gcHealthZoneSourceManual), @(gcHealthZoneSourceAuto), @(gcHealthZoneSourceGarmin), @(gcHealthZoneSourceStrava)]];

    for (NSNumber * sourceVal in sourceOrder) {
        gcHealthZoneSource source = [sourceVal intValue];
        NSString * key = [GCHealthZoneCalculator keyForField:field andSource:source];
        rv = [key isEqualToString:ignoredKey] ? nil : self.zones[key];
        if (!rv) {
            rv = (self.zones)[[GCHealthZoneCalculator keyForField:[GCField fieldForKey:field.key andActivityType:GC_TYPE_ALL] andSource:source]];
        }
        // use the first one found.
        if( rv ){
            break;
        }
    }

    return rv;
}
/// Source the user really chose, nil if they never did. Not through configGetString, which
/// saves the default it returns: that is why garmin in the old key doesn't mean a choice.
-(NSString*)chosenSourceKey{
    NSString * chosen = [[GCAppGlobal profile] configHasKey:CONFIG_ZONE_CHOSEN_SOURCE];
    if( chosen.length > 0 ){
        return chosen;
    }
    NSString * old = [[GCAppGlobal profile] configHasKey:CONFIG_ZONE_PREFERRED_SOURCE];
    if( old.length > 0 && ![old isEqualToString:[GCHealthZone zoneSourceToKey:gcHealthZoneSourceGarmin]] ){
        return old;
    }
    return nil;
}

-(NSString*)preferredSourceKey{
    NSString * chosen = [self chosenSourceKey];
    NSString * manualKey = [GCHealthZone zoneSourceToKey:gcHealthZoneSourceManual];
    if( chosen && ![chosen isEqualToString:manualKey] ){
        return chosen;
    }
    if( [self availableZoneCalculatorsForSource:gcHealthZoneSourceManual].count > 0 ){
        return manualKey;
    }
    // Never chose, or manual with every edit removed: what was chosen before, or automatic
    NSString * previous = [[GCAppGlobal profile] configHasKey:CONFIG_ZONE_PREVIOUS_SOURCE];
    return previous.length > 0 ? previous : [GCHealthZone zoneSourceToKey:gcHealthZoneSourceAuto];
}

-(void)setPreferredSourceKey:(NSString*)sourceKey{
    [[GCAppGlobal profile] configSet:CONFIG_ZONE_CHOSEN_SOURCE stringVal:sourceKey];
    [[GCAppGlobal profile] configSet:CONFIG_ZONE_PREVIOUS_SOURCE stringVal:nil]; // removes it
}

-(GCHealthZoneCalculator*)editableCopyOfZoneCalculator:(GCHealthZoneCalculator*)calculator{
    GCHealthZoneCalculator * existing = [self zoneCalculatorForField:calculator.field andSource:gcHealthZoneSourceManual];
    return [GCHealthZoneCalculator manualZoneCalculatorFrom:existing ?: calculator];
}

-(void)saveManualZoneCalculator:(GCHealthZoneCalculator*)calculator{
    NSString * key = calculator.key;
    if( key == nil ){
        return;
    }
    NSString * manualKey = [GCHealthZone zoneSourceToKey:gcHealthZoneSourceManual];
    // The choice is for all fields: those without a manual copy must keep the source they had.
    // garmin in the old key is not a choice (chosenSourceKey), so on purpose it isn't remembered.
    NSString * chosen = [self chosenSourceKey];
    if( ![chosen isEqualToString:manualKey] ){
        [self setPreferredSourceKey:manualKey];
        if( chosen ){
            [[GCAppGlobal profile] configSet:CONFIG_ZONE_PREVIOUS_SOURCE stringVal:chosen];
        }
    }
    [self registerZoneCalculators:@{ key : calculator }];
}

-(void)removeManualZonesForField:(GCField*)field{
    NSMutableDictionary * zones = [NSMutableDictionary dictionaryWithDictionary:self.zones ?: @{}];
    [zones removeObjectForKey:[GCHealthZoneCalculator keyForField:field andSource:gcHealthZoneSourceManual]];
    self.zones = zones;
    if( self.worker ){
        dispatch_async(self.worker, ^(){
            [self deleteZonesFromDbForField:field andSource:gcHealthZoneSourceManual];
        });
    }else{
        [self deleteZonesFromDbForField:field andSource:gcHealthZoneSourceManual];
    }
}

-(NSArray<NSString*>*)availableZoneCalculatorsSources{
    NSMutableDictionary * dict = [NSMutableDictionary dictionary];
    for (NSString * key in self.zones) {
        GCHealthZoneCalculator * calc = self.zones[key];
        dict[[GCHealthZone zoneSourceToKey:calc.source]] = @(1);
    }
    // The preferred one first, then in the order they are used
    NSMutableArray<NSString*> * rv = [NSMutableArray arrayWithCapacity:dict.count];
    for (NSString * key in @[ self.preferredSourceKey, @"manual", @"auto", @"garmin", @"strava" ]) {
        if( dict[key] && ![rv containsObject:key] ){
            [rv addObject:key];
        }
    }
    return rv;
}
-(NSArray<GCHealthZoneCalculator*>*)availableZoneCalculatorsForSource:(gcHealthZoneSource)source{
    NSMutableDictionary * dict = [NSMutableDictionary dictionary];
    for (NSString * key in self.zones) {
        GCHealthZoneCalculator * calc = self.zones[key];
        NSString * sourceKey = [GCHealthZone zoneSourceToKey:calc.source];
        NSMutableArray * allForSource = dict[sourceKey];
        if(allForSource == nil){
            allForSource = [NSMutableArray arrayWithObject:calc];
            dict[sourceKey] = allForSource;
        }else{
            [allForSource addObject:calc];
        }
    }
    NSString * inputKey = [GCHealthZone zoneSourceToKey:source];
    return dict[inputKey];

}

-(void)forceZoneRefresh{
    if( self.worker == nil ){
        self.zones = [self buildZones];
        [[NSNotificationCenter defaultCenter] postNotificationName:kNotifySettingsChange object:nil];
        return;
    }
    FMDatabase * db = self.db;
    dispatch_async(self.worker, ^(){
        NSDictionary<NSString*,GCHealthZoneCalculator*> * built = [self buildZones];
        // Replaced on the main thread, where the screens read them.
        dispatch_async(dispatch_get_main_queue(), ^(){
            if( db != self.db ){
                return; // a profile switch opens another db (updateForNewProfile) and loads its own zones
            }
            // An edit may have been saved or removed while the zones were being built: the
            // manual ones in memory are right, except if nothing was loaded yet.
            NSMutableDictionary * zones = [NSMutableDictionary dictionaryWithDictionary:built];
            for (NSString * key in built) {
                GCHealthZoneCalculator * calc = built[key];
                if( self.zones && calc.source == gcHealthZoneSourceManual ){
                    [zones removeObjectForKey:key];
                }
            }
            for (NSString * key in self.zones) {
                GCHealthZoneCalculator * calc = self.zones[key];
                if( calc.source == gcHealthZoneSourceManual ){
                    zones[key] = calc;
                }
            }
            self.zones = zones;
            [[NSNotificationCenter defaultCenter] postNotificationName:kNotifySettingsChange object:nil];
        });
    });
}

-(void)clearAllZones{
    self.zones = @{};
}
#pragma mark - Automatic Zones
// 5:30 ->  4:30, 4:45, 5:00, 5:30, 6:00
// 5:00 ->  4:00, 4:15, 4:30, 5:00, 5:30

// 8:00 ->  7:00, 7:15, 7:30, 8:00, 8:30
// 9:00 ->  8:00, 8:15, 8:30, 9:00, 9:30

-(GCHealthZoneCalculator*)createCalculatorFromMaxField:(GCField*)field
                                                 since:(NSDate*)from
                                           percentages:(NSArray<NSNumber*>*)pcts
{
    GCHealthZoneCalculator * rv = nil;

    GCField * maxField = [field correspondingMaxField];

    if(maxField){
        GCActivityMatchBlock typeAct = ^(GCActivity*act){
            BOOL rv = [act.activityType isEqualToString:field.activityType] && ([act.date compare:from] == NSOrderedDescending);
            return rv;
        };
        NSDictionary * series = [[GCAppGlobal organizer] fieldsSeries:@[ maxField ]
                                                             matching:typeAct
                                                          useFiltered:NO
                                                           ignoreMode:[field.activityType isEqualToString:GC_TYPE_DAY] ? gcIgnoreModeDayFocus : gcIgnoreModeActivityFocus];
        GCStatsDataSerieWithUnit * serie = series[maxField];
        if (serie) {
            double max = [GCHealthOrganizer anchorMaxFromActivityMaximums:serie.serie];
            rv = [GCHealthOrganizer autoZoneCalculatorForField:field anchor:max percentages:pcts];
        }
    }
    return rv;
}

+(double)anchorMaxFromActivityMaximums:(GCStatsDataSerie*)serie{
    NSMutableArray<NSNumber*> * values = [NSMutableArray arrayWithCapacity:serie.count];
    for (GCStatsDataPoint * point in serie) {
        if( point.y_data > 0. ){ // zero is a missing value
            [values addObject:@(point.y_data)];
        }
    }
    if( values.count == 0 ){
        return 0.;
    }
    [values sortUsingSelector:@selector(compare:)];
    NSUInteger skip = values.count >= 10 ? 2 : (values.count >= 5 ? 1 : 0);
    return values[values.count - 1 - skip].doubleValue;
}

/// Power at 20 minutes on a best rolling curve, 0 if the curve is shorter.
+(double)best20MinutesPowerIn:(GCDerivedDataSerie*)derivedSerie{
    if( derivedSerie == nil || derivedSerie.isEmpty ){
        return 0.;
    }
    GCStatsDataSerieWithUnit * curve = derivedSerie.serieWithUnit;
    double rv = 0.;
    // The curves have a point at 20 minutes (GCActivity.bestEffortSizes). Take the first one at or
    // after 20 minutes: an earlier one would be a shorter, higher effort.
    for (GCStatsDataPoint * point in curve.serie) {
        if( point.x_data >= 20.*60. ){
            if( point.x_data <= 21.*60. && point.y_data > 0. ){
                rv = [curve.unit convertDouble:point.y_data toUnit:[GCUnit watt]];
            }else{
                RZLog(RZLogWarning, @"%@ no power at 20 minutes, next point %.0f W at %.0f s", derivedSerie.key, point.y_data, point.x_data);
            }
            break;
        }
    }
    return rv;
}

+(double)functionalThresholdPowerForField:(GCField*)field inDerived:(GCDerivedOrganizer*)derived to:(NSDate*)date{
    double best = 0.;
    if( date ){
        // The curves are per calendar month: the month of date and the 6 before.
        for (int i=0; i<=6; i++) {
            NSDate * month = i == 0 ? date : [date dateByAddingGregorianComponents:[NSDateComponents dateComponentsFromString:[NSString stringWithFormat:@"-%dm", i]]];
            NSString * key = [GCDerivedDataSerie derivedDataSerie:gcDerivedTypeBestRolling field:field period:gcDerivedPeriodMonth forDate:month].key;
            best = MAX(best, [self best20MinutesPowerIn:[derived derivedDataSerieForKey:key]]);
        }
    }
    if( best == 0. ){
        NSString * key = [GCDerivedDataSerie derivedDataSerie:gcDerivedTypeBestRolling field:field period:gcDerivedPeriodAll forDate:nil].key;
        best = [self best20MinutesPowerIn:[derived derivedDataSerieForKey:key]];
    }
    return best * 0.95;
}

+(GCHealthZoneCalculator*)autoZoneCalculatorForField:(GCField*)field
                                               anchor:(double)anchor
                                          percentages:(NSArray<NSNumber*>*)pcts{
    if( !(anchor > 0.) ){
        return nil;
    }
    NSMutableArray<GCHealthZone*> * zones = [NSMutableArray arrayWithCapacity:pcts.count];
    for (NSUInteger idx=1; idx<pcts.count; idx++) {
        [zones addObject:[GCHealthZone zoneForField:field
                                               from:pcts[idx-1].doubleValue*anchor
                                                 to:pcts[idx].doubleValue*anchor
                                             inUnit:field.unit
                                              index:idx
                                               name:[NSString stringWithFormat:@"Zone %lu", (long unsigned)idx]
                                          andSource:gcHealthZoneSourceAuto]];
    }
    return [GCHealthZoneCalculator zoneCalculatorForZones:zones andField:field];
}

-(GCHealthZoneCalculator *)createCalculatorForField:(GCField*)field
                                       unit:(NSString*)unitkey
                                    offsets:(double*)zoneOffset
                                   noffsets:(int)noffset
                                defaultHalf:(double)defaultHalf
                                 defaultInc:(double)defaultInc
{
    GCHealthZoneCalculator * rv = nil;

    GCActivityMatchBlock typeAct = ^(GCActivity*act){
        return [act.activityType isEqualToString:field.activityType];
    };
    NSDictionary * series = [[GCAppGlobal organizer] fieldsSeries:@[ field ]
                                                         matching:typeAct
                                                      useFiltered:NO
                                                       ignoreMode:[field.activityType isEqualToString:GC_TYPE_DAY] ? gcIgnoreModeDayFocus : gcIgnoreModeActivityFocus];
    GCStatsDataSerieWithUnit * serie = series[field];
    if (serie) {
        GCStatsDataSerie * qrt = [serie.serie quantiles:2];
        GCUnit * unit = [GCUnit unitForKey:unitkey];
        double half = defaultHalf;
        double inc  = defaultInc;
        if (qrt && [qrt count]> 1) {
            GCStatsDataPoint * halfPoint = [qrt dataPointAtIndex:1];
            half = [serie.unit convertDouble:halfPoint.y_data toUnit:unit];
        }
        half = round( half/inc )*inc;
        // half+1.,half+0.5,half,half-0.5,half-0.75,half-1.
        NSMutableArray * zones = [NSMutableArray arrayWithCapacity:5];

        for (size_t i=0; i<noffset-1; i++) {
            double from = zoneOffset[i];
            double to   = zoneOffset[i+1];
            to += half;
            from += half;
            GCHealthZone * zone = [GCHealthZone zoneForField:field
                                                        from:from
                                                          to:to
                                                      inUnit:field.unit
                                                       index:i
                                                        name:[NSString stringWithFormat:@"Zone %d", (int)i]
                                                   andSource:gcHealthZoneSourceAuto];

            [zones addObject:zone];
        }
        rv = [GCHealthZoneCalculator zoneCalculatorForZones:zones andField:field];
    }
    return rv;
}

-(void)addDefaultZoneCalculatorTo:(NSMutableDictionary*)dict{
    [self addDefaultZoneCalculatorForHealthTo:dict];
    [self addDefaultZoneCalculatorFromHistoryTo:dict];

    /*
    NSArray * hrZoneNames = @[ NSLocalizedString(@"Warm up", @"HR Zones"),
                               NSLocalizedString(@"Easy", @"HR Zones"),
                               NSLocalizedString(@"Aerobic", @"HR Zones"),
                               NSLocalizedString(@"Threshold", @"HR Zones"),
                               NSLocalizedString(@"Maximum", @"HR Zones") ];

    for (NSString  * key in self.zones) {
        GCHealthZoneCalculator * calc = self.zones[key];
        if (calc.field.fieldFlag == gcFieldFlagWeightedMeanHeartRate) {
            if (calc.zones.count <= hrZoneNames.count+1) {
                for (NSUInteger i=0; i<hrZoneNames.count; i++) {
                    NSUInteger zonesIdx = calc.zones.count-1-i;
                    NSUInteger nameIdx  = hrZoneNames.count-1-i;
                    GCHealthZone * zone = calc.zones[zonesIdx];
                    if ([zone.zoneName hasPrefix:@"Zone "]) {
                        zone.zoneName = hrZoneNames[nameIdx];
                    }
                }
            }
        }
    }*/
}

/*
 http://www.ontherunevents.com/ns0060.htm

 WALKING PACE CHART

 LEVEL 1: VERY INACTIVE:	80-100 steps per minute = 2 mph (30 minute mile)
 LEVEL 2: LIGHTLY ACTIVE:	120 steps per minute = 3 mph (20 minute mile)
 LEVEL 3: MODERATELY ACTIVE: 130 steps per minute = 3.5 mph (17-18 minute mile)
 LEVEL 4: ACTIVE:	140 steps per minute = 4 mph (15 minute mile)
 LEVEL 5: VERY ACTIVE:	150 steps per minute = 4.3 mph (14 minute mile)
 LEVEL 6: EXCEPTIONALLY ACTIVE: 160 steps per minute = 4.6 mph (13 minute mile)
 LEVEL 7: ATHLETE:	170 steps per minute = 5 mph (12 minute mile)
 LEVEL 8: ATHLETE	:	180 steps per minute = 5.5 mph (11 minute mile)
 LEVEL 9: ATHLETE:	190 steps per minute = 6.0 mph (9-10 minute mile)

 RUNNING PACE CHART (RECREATIONAL TO ATHLETE)

 LEVEL 5: VERY ACTIVE:	150 steps per minute = 6.0 mph (10-11 minute mile)
 LEVEL 6: EXCEPTIONALLY ACTIVE: 160 steps per minute = 6.7 mph (9 minute mile)
 LEVEL 7: ATHLETE	170 steps per minute = 7.5 mph (8 minute mile)
 LEVEL 8: ATHLETE	180 steps per minute = 8.8 mph (7 minute mile)
 LEVEL 9: ATHLETE	190 steps per minute = 10-12 mph (5-6 minute mile)

 CYCLING PACE CHART

 LEVEL 1: VERY INACTIVE:	50 rpm (100 beats or steps per minute)
 LEVEL 2: LIGHTLY ACTIVE:	60 rpm (120 beats or steps per minute)
 LEVEL 3: MODERATELY ACTIVE:	65 rpm (130 beats or steps per minute)
 LEVEL 4: ACTIVE:	70 rpm (140 beats or steps per minute)
 LEVEL 5: VERY ACTIVE:	75 rpm (150 beats or steps per minute)
 LEVEL 6: EXCEPTIONALLY ACTIVE:	80 rpm (160 beats or steps per minute)
 LEVEL 7: ATHLETE:	85 rpm (170 beats or steps per minute)
 LEVEL 8: ATHLETE:	90 rpm (180 beats or steps per minute)
 LEVEL 9: ATHLETE	:	95 rpm (190 beats or steps per minute)

 */

-(void)addDefaultZoneCalculatorForHealthTo:(NSMutableDictionary*)zones{

    GCHealthZoneCalculator * (^buildOne)(NSArray*defs,GCField*field,GCUnit*unit) = ^(NSArray*defs,GCField*field,GCUnit*unit){
        NSMutableArray * healthZones = [NSMutableArray arrayWithCapacity:defs.count];
        NSUInteger idx = 0;
        for (NSArray * dict in defs) {
            GCHealthZone * zone = [GCHealthZone zoneForField:field
                                                        from:[dict[0] doubleValue]
                                                          to:[dict[1] doubleValue]
                                                      inUnit:unit
                                                       index:idx
                                                        name:dict[2]
                                                   andSource:gcHealthZoneSourceAuto];
            [healthZones addObject:zone];
        }
        return [GCHealthZoneCalculator zoneCalculatorForZones:healthZones andField:field];
    };

    GCField * daySpeed = [GCField fieldForFlag:gcFieldFlagWeightedMeanSpeed andActivityType:GC_TYPE_DAY];

    if ( !zones[[GCHealthZoneCalculator keyForField:daySpeed andSource:gcHealthZoneSourceAuto]]) {
        // in MPH
        NSArray<NSArray*> * defs = @[
                           @[ @(4.5), @(30.), @"Very Active"],
                           @[ @(3.0), @(4.5), @"Moderately Active"],
                           @[ @(0.0), @(3.0), @"Lightly Active"],
                           ];

        GCHealthZoneCalculator * z = buildOne(defs, daySpeed, [GCUnit unitForKey:@"mph"] );
        if (z) {
            [zones setValue:z forKey:[GCHealthZoneCalculator keyForField:daySpeed andSource:gcHealthZoneSourceAuto]];
        }
    }
    
    GCField * dayCadence = [GCField fieldForFlag:gcFieldFlagCadence andActivityType:GC_TYPE_DAY];
    if ( !zones[[GCHealthZoneCalculator keyForField:dayCadence andSource:gcHealthZoneSourceAuto]]) {
        // in step/min
        NSArray * defs = @[
                           @[ @(70.), @(300.), @"Very Active"],
                           @[ @(50.), @(70.), @"Moderately Active"],
                           @[ @(0.0), @(50.), @"Lightly Active"],

                           ];

        GCHealthZoneCalculator * z = buildOne(defs, dayCadence, [GCUnit unitForKey:@"stepsPerMinute"]);
        if (z) {
            [zones setValue:z forKey:[GCHealthZoneCalculator keyForField:dayCadence andSource:gcHealthZoneSourceAuto]];
        }
    }

}

-(void)addDefaultZoneCalculatorFromHistoryTo:(NSMutableDictionary*)zones{

    GCField * runningSpeed = [GCField fieldForFlag:gcFieldFlagWeightedMeanSpeed andActivityType:GC_TYPE_RUNNING];
    if (!(zones)[[GCHealthZoneCalculator keyForField:runningSpeed andSource:gcHealthZoneSourceAuto]]) {
        GCUnit * unit = [[GCUnit unitForKey:@"minperkm"] unitForGlobalSystem];
        double half = [unit.key isEqualToString:@"minperkm"] ? 5.  : 8.;//default 5min/km or 8min/miles
        double inc  = [unit.key isEqualToString:@"minperkm"] ? 0.5 : 0.5;
        double zoneOffset[6] = { -1., -0.75,-0.5, 0., 0.5, 1.0 };

        GCHealthZoneCalculator * z = [self createCalculatorForField:runningSpeed
                                                               unit:unit.key
                                                            offsets:zoneOffset
                                                           noffsets:6
                                                        defaultHalf:half
                                                         defaultInc:inc];
        if (z) {
            [zones setValue:z forKey:[GCHealthZoneCalculator keyForField:runningSpeed andSource:gcHealthZoneSourceAuto]];
        }
    }

    GCField * cyclingSpeed = [GCField fieldForFlag:gcFieldFlagWeightedMeanSpeed andActivityType:GC_TYPE_CYCLING];
    if (!zones[[GCHealthZoneCalculator keyForField:cyclingSpeed andSource:gcHealthZoneSourceAuto]]) {
        GCUnit * unit = [[GCUnit unitForKey:@"kph"] unitForGlobalSystem];
        double half = [unit.key isEqualToString:@"kph"] ? 20.  : 15.;//default 5min/km or 8min/miles
        double inc  = [unit.key isEqualToString:@"kph"] ? 5. : 5.;
        double zoneOffset[7] = { -15., -10., -5., 0., 5., 7.5, 10. };

        GCHealthZoneCalculator * z = [self createCalculatorForField:cyclingSpeed unit:unit.key offsets:zoneOffset noffsets:7 defaultHalf:half defaultInc:inc];
        if (z) {
            [zones setValue:z forKey:[GCHealthZoneCalculator keyForField:cyclingSpeed andSource:gcHealthZoneSourceAuto]];
        }
    }

    GCField * runningHr = [GCField fieldForFlag:gcFieldFlagWeightedMeanHeartRate andActivityType:GC_TYPE_RUNNING];
    if(!zones[ [GCHealthZoneCalculator keyForField:runningHr andSource:gcHealthZoneSourceAuto]]){
        NSDate *from=[[[GCAppGlobal organizer] lastActivity].date dateByAddingGregorianComponents:[NSDateComponents dateComponentsFromString:@"-6m"]];
        NSArray<NSNumber*>*pcts = @[ @(0.5), @(0.6), @(0.7), @(0.8), @(0.9), @(1.0) ];
        GCHealthZoneCalculator * z = [self createCalculatorFromMaxField:runningHr since:from percentages:pcts];
        if(z) {
            [zones setValue:z forKey:[GCHealthZoneCalculator keyForField:runningHr andSource:gcHealthZoneSourceAuto]];
        }
    }
    GCField * cyclingHr = [GCField fieldForFlag:gcFieldFlagWeightedMeanHeartRate andActivityType:GC_TYPE_CYCLING];
    if(!zones[ [GCHealthZoneCalculator keyForField:cyclingHr andSource:gcHealthZoneSourceAuto]]){
        NSDate *from=[[[GCAppGlobal organizer] lastActivity].date dateByAddingGregorianComponents:[NSDateComponents dateComponentsFromString:@"-6m"]];
        NSArray<NSNumber*>*pcts = @[ @(0.5), @(0.6), @(0.7), @(0.8), @(0.9), @(1.0) ];
        GCHealthZoneCalculator * z = [self createCalculatorFromMaxField:cyclingHr since:from percentages:pcts];
        if(z) {
            [zones setValue:z forKey:[GCHealthZoneCalculator keyForField:cyclingHr andSource:gcHealthZoneSourceAuto]];
        }
    }

    // Coggan's zones on FTP. The last percentage only closes the top zone, which has no limit.
    NSArray<NSNumber*>*ftpPcts = @[ @(0.), @(0.55), @(0.75), @(0.90), @(1.05), @(1.20), @(1.50), @(2.0) ];
    for (NSString * activityType in @[ GC_TYPE_RUNNING, GC_TYPE_CYCLING ]) {
        GCField * power = [GCField fieldForFlag:gcFieldFlagPower andActivityType:activityType];
        NSString * key = [GCHealthZoneCalculator keyForField:power andSource:gcHealthZoneSourceAuto];
        if( zones[key] == nil ){
            double ftp = [GCHealthOrganizer functionalThresholdPowerForField:power
                                                                   inDerived:[GCAppGlobal derived]
                                                                          to:[[GCAppGlobal organizer] lastActivity].date];
            // No 20 minutes effort, no zones: max power, a sprint, would put them in the wrong place.
            GCHealthZoneCalculator * z = [GCHealthOrganizer autoZoneCalculatorForField:power anchor:ftp percentages:ftpPcts];
            if( z ){
                zones[key] = z;
            }
        }
    }
}

@end
