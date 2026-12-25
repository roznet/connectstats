//  MIT Licence
//
//  Created on 01/01/2016.
//
//  Copyright (c) 2016 Brice Rosenzweig.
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

#import "GCField.h"
#import "GCFieldsCategory.h"
#import "GCHealthMeasure.h"
#import "GCFieldCache.h"
#import "GCActivityType.h"
#import <os/lock.h>

#define GC_TYPE_NULL @"<NULL>"

static NSMutableDictionary<id<NSCopying>,NSMutableDictionary*> * _cache = nil;
static GCFieldCache * _fieldCache = nil;

// Fields are looked up, and so registered, from any thread: the lists and stats are built off main,
// sometimes two at once. Only held around the dictionaries, never while calling anything else.
static os_unfair_lock _cacheLock = OS_UNFAIR_LOCK_INIT;

static GCField * cachedField(id<NSCopying> key, NSString * activityType){
    os_unfair_lock_lock(&_cacheLock);
    // Retained under the lock: another thread can replace it in the cache
    GCField * rv = _cache[key][activityType ?: GC_TYPE_NULL];
    RZRetain(rv);
    os_unfair_lock_unlock(&_cacheLock);
    return RZReturnAutorelease(rv);
}

static void registerInCache(GCField*field){
    NSString * aType = field.activityType ?: GC_TYPE_NULL;
    GCField * before = nil;

    os_unfair_lock_lock(&_cacheLock);
    if (_cache == nil) {
        _cache = [[NSMutableDictionary alloc] init];
    }
    NSMutableDictionary * dict = _cache[field.key];
    if (!dict) {
        dict = [NSMutableDictionary dictionary];
        _cache[field.key] = dict;
    }
    dict[aType] = field;

    if (field.fieldFlag != gcFieldFlagNone) {
        dict = _cache[@(field.fieldFlag)];
        if (!dict) {
            dict = [NSMutableDictionary dictionary];
            _cache[@(field.fieldFlag)] = dict;
        }
        before = dict[aType];
        RZRetain(before);
        dict[aType] = field;
    }
    os_unfair_lock_unlock(&_cacheLock);

    if( field.fieldFlag == gcFieldFlagCadence && [field.key isEqualToString:@"WeightedMeanCadence"]){
        RZLog(RZLogWarning, @"Registering %@ for cadence", field);
    }
    // The same field is only two threads that registered it at the same time
    if (before && ![before isEqualToField:field]) {
        RZLog(RZLogWarning, @"Duplicate now:%@, before:%@", field, before);
    }
    RZRelease(before);
}
@interface GCField ()

@property (nonatomic,retain) NSString * key;
@property (nonatomic,retain) NSString * activityType;
@property (nonatomic,assign) gcFieldFlag fieldFlag;

@end

#define kGCFieldKey @"fieldKey"
#define kGCActivityType @"activityType"
#define kGCFieldFlag @"fieldFlag"
#define kGCVersion @"version"

@implementation GCField

+(GCFieldCache*)fieldCache{
    return _fieldCache;
}
+(void)setFieldCache:(GCFieldCache*)cache{
    if (cache != _fieldCache) {
        RZRelease(_fieldCache);
        _fieldCache = cache;
        RZRetain(cache);
    }
}
+(BOOL)supportsSecureCoding{
    return YES;
}
-(instancetype)initWithCoder:(NSCoder *)aDecoder{
    self = [super init];
    if (self) {
        self.key = [aDecoder decodeObjectOfClass:[NSString class] forKey:kGCFieldKey];
        self.activityType = [aDecoder decodeObjectOfClass:[NSString class] forKey:kGCActivityType];
        self.fieldFlag = (gcFieldFlag)[aDecoder decodeInt64ForKey:kGCFieldFlag];
    }
    return self;
}

-(void)encodeWithCoder:(NSCoder *)aCoder{
    [aCoder encodeInt:1 forKey:kGCVersion];
    [aCoder encodeObject:self.key forKey:kGCFieldKey];
    [aCoder encodeObject:self.activityType forKey:kGCActivityType];
    [aCoder encodeInt64:self.fieldFlag forKey:kGCFieldFlag];
}

#pragma mark - NSDictionary key

-(instancetype)copyWithZone:(NSZone *)zone{
    GCField * rv = [[[self class] alloc] init];
    if (rv) {
        rv.key = RZReturnAutorelease([self.key copyWithZone:zone]);
        rv.activityType = RZReturnAutorelease([self.activityType copyWithZone:zone]);
        rv.fieldFlag = self.fieldFlag;
    }
    return  rv;
}

-(NSUInteger)hash{
    return [[self.key stringByAppendingString:self.activityType ?: GC_TYPE_NULL] hash];
}

-(BOOL)isEqualToField:(GCField*)other{
    return self.fieldFlag == other.fieldFlag && RZNilOrEqualToString(self.key, other.key) && RZNilOrEqualToString(self.activityType, other.activityType);
}

-(BOOL)matchesField:(GCField*)other{
    BOOL rv = [self isEqualToField:other];
    if( rv == false && ([other.activityType isEqualToString:GC_TYPE_ALL] || [self.activityType isEqualToString:GC_TYPE_ALL])){
        rv = self.fieldFlag == other.fieldFlag && RZNilOrEqualToString(self.key, other.key);
    }
    return rv;
}

-(BOOL)isEqual:(id)object{
    if ([object isKindOfClass:[GCField class]]) {
        return [self isEqualToField:object];
    }else{
        return false;
    }
}



+(id)field:(id)field forActivityType:(NSString*)activityType{
    if ([field isKindOfClass:[GCField class]]) {
        return field;
    }else if ([field isKindOfClass:[NSString class]]){
        return [GCField fieldForKey:field andActivityType:activityType];
    }else if ([field isKindOfClass:[NSNumber class]]){
        return [GCField fieldForFlag:[field integerValue] andActivityType:activityType];
    }else if ([field isKindOfClass:[NSArray class]]){
        NSArray * inputArray = field;
        if (inputArray.count>0) {
            NSMutableArray * rv = [NSMutableArray arrayWithCapacity:inputArray.count];
            for (id one in inputArray) {
                id oneOut = [GCField field:one forActivityType:activityType];
                if (oneOut) {
                    [rv addObject:oneOut];
                }
            }
            if (rv.count) {
                return [NSArray arrayWithArray:rv];
            }
        }
    }
    return nil;
}

+(GCField*)fieldForKey:(NSString*)field andActivityTypeDetail:(GCActivityType*)activityType{
    return [GCField fieldForKey:field andActivityType:activityType.primaryActivityType.key];
}
+(GCField*)fieldForFlag:(gcFieldFlag)fieldFlag andActivityTypeDetail:(GCActivityType *)activityType{
    return [GCField fieldForFlag:fieldFlag andActivityType:activityType.primaryActivityType.key];

}

+(GCField*)fieldForKey:(NSString*)field andActivityType:(NSString*)activityType{
    if (field == nil) {
        return nil;
    }

    GCField * rv = cachedField(field, activityType);
    if (!rv) {
        rv = RZReturnAutorelease([[GCField alloc] init]);
        if (rv) {
            rv.key = field;
            rv.activityType = activityType;
            rv.fieldFlag = [rv derivedFieldFlag];
            registerInCache(rv);
        }

    }

    return rv;
}

+(GCField*)fieldForFlag:(gcFieldFlag)fieldFlag andActivityType:(NSString *)activityType{
    if (fieldFlag == gcFieldFlagNone) {
        return nil;
    }
    GCField * rv = cachedField(@(fieldFlag), activityType);

    if (!rv) {
        rv = RZReturnAutorelease([[GCField alloc] init]);
        if (rv) {
            rv.fieldFlag = fieldFlag;
            rv.activityType = activityType;
            rv.key = [GCFields activityFieldFromTrackField:fieldFlag andActivityType:activityType];
            registerInCache(rv);
        }
    }
    return rv;
}


//NEWTRACKFIELD EDIT HERE
-(gcFieldFlag)derivedFieldFlag{
    gcFieldFlag rv = gcFieldFlagNone;
    static NSDictionary * dict = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        dict = @{GC_TYPE_RUNNING:@{ @"WeightedMeanPace":@(gcFieldFlagWeightedMeanSpeed),
                                    @"WeightedMeanSpeed":@(gcFieldFlagNone),// not preferred
                                    @"WeightedMeanRunCadence":          @(gcFieldFlagCadence),
                                    @"WeightedMeanCadence":          @(gcFieldFlagCadence),
                                    },
                 GC_TYPE_HIKING:@{ @"WeightedMeanPace":@(gcFieldFlagWeightedMeanSpeed),
                                             @"WeightedMeanSpeed":@(gcFieldFlagNone),// not preferred
                                             @"WeightedMeanRunCadence":          @(gcFieldFlagCadence),
                                             @"WeightedMeanCadence":          @(gcFieldFlagCadence),
                                             },
                 GC_TYPE_WALKING:@{ @"WeightedMeanPace":@(gcFieldFlagWeightedMeanSpeed),
                                             @"WeightedMeanSpeed":@(gcFieldFlagNone),// not preferred
                                             @"WeightedMeanRunCadence":          @(gcFieldFlagCadence),
                                             @"WeightedMeanCadence":          @(gcFieldFlagCadence),
                                             },

                 GC_TYPE_CYCLING:@{ @"WeightedMeanBikeCadence":         @(gcFieldFlagCadence),
                                    @"WeightedMeanCadence":          @(gcFieldFlagCadence),
                                    @"WeightedMeanPace":                @(gcFieldFlagNone), // not preferred
                                    },
                 GC_TYPE_SWIMMING:@{ @"WeightedMeanSpeed":          @(gcFieldFlagNone),
                                     @"WeightedMeanPace":@(gcFieldFlagWeightedMeanSpeed),
                                     @"WeightedMeanSwimCadence": @(gcFieldFlagCadence),
                                     @"WeightedMeanCadence": @(gcFieldFlagCadence),
                                     },
                 GC_TYPE_ALL:@{@"SumDistance":                     @(gcFieldFlagSumDistance),
                               @"SumDuration":                     @(gcFieldFlagSumDuration),
                               @"WeightedMeanHeartRate":           @(gcFieldFlagWeightedMeanHeartRate),
                               @"WeightedMeanSpeed":               @(gcFieldFlagWeightedMeanSpeed),
                               @"GainElevation":                   @(gcFieldFlagAltitudeMeters),
                               @"WeightedMeanPower":               @(gcFieldFlagPower),
                               @"SumStep":                         @(gcFieldFlagSumStep),
                               @"WeightedMeanGroundContactTime":   @(gcFieldFlagGroundContactTime),
                               @"WeightedMeanVerticalOscillation": @(gcFieldFlagVerticalOscillation),
                               },
                 GC_TYPE_SKI_XC: @{@"WeightedMeanCadence": @(gcFieldFlagCadence)},
                 };
        RZRetain(dict);
    });
    if (self.activityType && self.key) {
        NSNumber * found = dict[self.activityType][self.key];
        if (!found) {
            found = dict[GC_TYPE_ALL][self.key];
        }
        if (found) {
            rv = [found integerValue];
        }
    }
    return rv;
}


#if !__has_feature(objc_arc)
-(void)dealloc{
    [_key release];
    [_activityType release];

    [super dealloc];
}
#endif
-(NSString*)description{
    NSString * key = self.fieldFlag != gcFieldFlagNone ? [NSString stringWithFormat:@"%@(%lu)", self.key, (unsigned long)self.fieldFlag] : self.key;

    return [NSString stringWithFormat:@"<%@:%@:%@>", NSStringFromClass([self class]), key, self.activityType?:GC_TYPE_NULL];
}

#pragma mark

-(BOOL)isHealthField{
    return [self.key hasPrefix:GC_HEALTH_PREFIX];
}
-(BOOL)isCalculatedField{
    return [self.key hasPrefix:CALC_PREFIX];
}
-(BOOL)isInternal{
    return [self.key hasPrefix:INTERNAL_PREFIX];
}
-(BOOL)isBestRollingField{
    return [self.key hasPrefix:CALC_BESTROLLING_PREFIX];
}

-(BOOL)isNoisy{
    if ([self.activityType isEqualToString:GC_TYPE_SWIMMING]) {
        return false;
    }
    gcFieldFlag aTrackField = self.fieldFlag;
    
    return aTrackField == gcFieldFlagCadence ||
        aTrackField == gcFieldFlagWeightedMeanSpeed ||
        aTrackField == gcFieldFlagPower ||
        aTrackField == gcFieldFlagVerticalOscillation ||
        aTrackField == gcFieldFlagGroundContactTime;

}
-(BOOL)isValidForActivityType:(NSString*)activityType{
    return [self.activityType isEqualToString:activityType] || [self.activityType isEqualToString:GC_TYPE_ALL];
}
-(BOOL)canSum{
    NSString * field = self.key;
    
    if ([field isEqualToString:@"SumTrainingEffect"] || [field isEqualToString:@"SumIntensityFactor"]) {
        return NO;
    }
    return [field hasPrefix:@"Sum"] || [field isEqualToString:@"GainElevation"] || [field isEqualToString:@"LossElevation"] || [field isEqualToString:@"shots"];
}

-(BOOL)isPower{
    // Called per field and per activity when aggregating: look up watt once.
    static GCUnit * watt = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        watt = [GCUnit unitForKey:@"watt"];
        RZRetain(watt);
    });
    // A max or min power is a peak, not an average to weight by time.
    if( self.isMax || self.isMin ){
        return false;
    }
    GCUnit * unit = self.unit;
    return unit != nil && watt != nil && [unit canConvertTo:watt];
}

-(GCUnitSumWeightBy)sumWeightBy{
    if( self.isPower ){
        return GCUnitSumWeightByTime;
    }
    GCUnit * unit = self.unit;
    return unit ? unit.sumWeightBy : GCUnitSumWeightByCount;
}

-(BOOL)validForGraph{
    if( self.isInternal ){
        return false;
    }
    
    if (self.fieldFlag == gcFieldFlagSumDistance || self.fieldFlag == gcFieldFlagSumDuration) {
        return false;
    }
    // special case
    if( self.fieldFlag == gcFieldFlagAltitudeMeters){
        return true;
    }
    if( self.fieldFlag != gcFieldFlagNone){
        return self.isWeightedAverage;
    }
    return !self.isMax && !self.isMin;
}

-(BOOL)isWeightedAverage{
    return [self.key hasPrefix:@"WeightedMean"];
}
-(BOOL)isSpeedOrPace{
    return self.fieldFlag == gcFieldFlagWeightedMeanSpeed || [self.key isEqualToString:@"WeightedMeanSpeed"] || [self.key isEqualToString:@"WeightedMeanPace"];
}

-(BOOL)isMax{
    return [self.key hasPrefix:@"Max"];
}
-(BOOL)isMin{
    return [self.key hasPrefix:@"Min"];
}

-(BOOL)isZeroValid{
    if( [self.key hasSuffix:@"Elevation"] || self.fieldFlag == gcFieldFlagSumDistance || self.fieldFlag == gcFieldFlagSumDuration ){
        return true;
    }
    return false;
}
-(GCField*)fieldBySwappingPrefix:(NSString*)oldPrefix for:(NSString*)newPrefix{
    if( [self.key hasPrefix:oldPrefix]){
        NSString * guess = [NSString stringWithFormat:@"%@%@", newPrefix, [self.key substringFromIndex:[oldPrefix length]]];
        return [GCField fieldForKey:guess andActivityType:self.activityType];
    }
    return nil;
}
-(GCField*)fieldBySwappingSuffix:(NSString*)oldSuffix for:(NSString*)newSuffix{
    if( [self.key hasSuffix:oldSuffix]){
        NSString * guess = [NSString stringWithFormat:@"%@%@", [self.key substringToIndex:(self.key.length-oldSuffix.length)], newSuffix];
        return [GCField fieldForKey:guess andActivityType:self.activityType];
    }
    return nil;
}

-(GCField*)correspondingBestRollingField{
    NSString * subkey = [CALC_BESTROLLING_PREFIX stringByAppendingString:self.key];
    return [GCField fieldForKey:subkey andActivityType:self.activityType];
}
-(GCField*)correspondingUnderlyingField{
    if( [self.key hasPrefix:CALC_BESTROLLING_PREFIX] ){
        return [self fieldBySwappingPrefix:CALC_BESTROLLING_PREFIX for:@""];
    }
    return self;
}



-(GCField*)correspondingPaceOrSpeedField{
    GCField * rv = nil;
    if( [self.key hasSuffix:@"Speed"] ){
        rv = [self fieldBySwappingSuffix:@"Speed" for:@"Pace"];
    }else if([self.key hasSuffix:@"Pace"]){
        rv = [self fieldBySwappingSuffix:@"Pace" for:@"Speed"];
    }
    return rv;
}
-(GCField*)correspondingMaxField{
    GCField * rv = [self fieldBySwappingPrefix:@"WeightedMean" for:@"Max"];
    return rv;
}
-(GCField*)correspondingMinField{
    GCField * rv = [self fieldBySwappingPrefix:@"WeightedMean" for:@"Min"];
    return rv;
}

-(GCField*)correspondingWeightedMeanField{
    GCField * rv = nil;
    if( [self hasPrefix:@"Max"] ){
        rv = [self fieldBySwappingPrefix:@"Max" for:@"WeightedMean"];
    }else if ([self hasPrefix:@"Min"]){
        rv = [self fieldBySwappingPrefix:@"Min" for:@"WeightedMean"];
    }else if ([self hasPrefix:@"WeightedMean"]){
        rv = self;
    }
    return rv;
}
-(GCField*)correspondingFieldTypeAll{
    return [GCField fieldForKey:self.key andActivityType:GC_TYPE_ALL];
}
-(GCField*)correspondingFieldForActivityType:(NSString*)activityType{
    if( [self.activityType isEqualToString:activityType]){
        return self;
    }else{
          return [GCField fieldForKey:self.key andActivityType:activityType];
    }
}
-(BOOL)hasSuffix:(NSString*)suf{
    return [self.key hasSuffix:suf];
}
-(BOOL)hasPrefix:(NSString*)pref{
    return [self.key hasPrefix:pref];
}

#pragma mark

+(NSString*)displayNameImpliedByFieldKey:(NSString *)afield{
    if( [afield rangeOfString:@"_"].location == NSNotFound){
        NSString * rv = [afield fromCamelCaseToCapitalizedSeparatedByString:@" "];
        if( [rv hasPrefix:@"Weighted Mean "]){
            rv = [rv stringByReplacingOccurrencesOfString:@"Weighted Mean " withString:@""];
        }
        if( [rv hasPrefix:@"Direct "]){
            rv = [rv stringByReplacingOccurrencesOfString:@"Direct " withString:@""];
        }
        if( [rv hasPrefix:@"Sum "]){
            rv = [rv stringByReplacingOccurrencesOfString:@"Sum " withString:@""];
        }

        return rv;
    }else{
        return [afield dashSeparatedToSpaceCapitalized];
    }
}

-(NSString*)displayName{
    return [[_fieldCache infoForField:self] displayName] ?: [GCField displayNameImpliedByFieldKey:self.key];
}

-(NSString*)displayNameWithPrimary:(GCField*)primary{
    if( primary == nil){
        return self.displayName;
    }
    
    NSString * primaryDisplay = [primary displayName];
    NSString * display = [[self displayName] stringByReplacingOccurrencesOfString:primaryDisplay withString:@""];
    
    if( [primaryDisplay hasPrefix:@"Avg "] ){
        NSString * primaryBase = [primaryDisplay stringByReplacingOccurrencesOfString:@"Avg " withString:@""];
        display = [display stringByReplacingOccurrencesOfString:primaryBase withString:@""];
    }
    if( [primaryDisplay hasPrefix:@"Elevation "]){
        display = [display stringByReplacingOccurrencesOfString:@"Elevation " withString:@""];
        display = [display stringByReplacingOccurrencesOfString:@" Elevation" withString:@""];
    }
    
    return display;
}

-(GCUnit*)unit{
    return [[_fieldCache infoForField:self] unit];
}

-(NSString*)displayNameAndUnits{
    return [self displayNameWithUnits:[self unit]];
}
-(NSString*)displayNameWithUnits:(GCUnit*)unit{
    if (!unit) {
        return [self displayName];
    }
    NSString * unitAbbr = unit.abbr;
    if (unitAbbr && unitAbbr.length) {
        unitAbbr = [NSString stringWithFormat:@" (%@)", unitAbbr];
    }

    NSString * title = [NSString stringWithFormat:@"%@%@",
                        [self displayName],
                        unitAbbr];
    return title;
}

-(NSArray*)fieldCategoryAndOrder{
    static NSMutableDictionary * cache = nil;
    static os_unfair_lock lock = OS_UNFAIR_LOCK_INIT;

    NSString * activityType = self.activityType ?: GC_TYPE_ALL;
    os_unfair_lock_lock(&lock);
    // The tables themselves don't change once they are in the cache
    NSMutableDictionary * rv = cache[ activityType ];
    RZRetain(rv);
    os_unfair_lock_unlock(&lock);
    RZAutorelease(rv);

    if (!rv) {
        FMDatabase * fdb = [FMDatabase databaseWithPath:[RZFileOrganizer bundleFilePath:@"fields.db"]];
        [fdb open];

        rv = [NSMutableDictionary dictionary];
        FMResultSet * res = [fdb executeQuery:@"SELECT * FROM gc_fields_order WHERE activity_type is NULL"];
        while ([res next]) {
            NSString * field = [res stringForColumn:@"field"];
            NSString * category = [res stringForColumn:@"category"];
            int order = [res intForColumn:@"field_order"];

            if (order <= 0) {
                category = GC_CATEGORY_IGNORE;
            }
            rv[field] = @[category,@(order)];
        }
        if (activityType != nil) {
            res = [fdb executeQuery:@"SELECT * FROM gc_fields_order WHERE activity_type = ?", activityType];
            while ([res next]) {
                NSString * field = [res stringForColumn:@"field"];
                NSString * category = [res stringForColumn:@"category"];
                int order = [res intForColumn:@"field_order"];

                if (order <= 0) {
                    category = GC_CATEGORY_IGNORE;
                }
                rv[field] = @[category,@(order)];
            }

        }

        [fdb close];
        os_unfair_lock_lock(&lock);
        if (!cache) {
            cache = [[NSMutableDictionary alloc] init];
        }
        cache[activityType] = rv;
        os_unfair_lock_unlock(&lock);
    }
    return rv[self.key];
}


-(NSString*)category{
    NSString * rv = nil;
    NSArray * categoryAndOrder = [self fieldCategoryAndOrder];

    if (categoryAndOrder.count > 0) {
        rv = categoryAndOrder[0];
    }
    return  rv ?: GC_CATEGORY_OTHER;
}

-(NSInteger)sortOrder{
    NSInteger rv = 0;
    NSArray * categoryAndOrder = [self fieldCategoryAndOrder];

    if (categoryAndOrder.count > 1) {
        rv = [categoryAndOrder[1] integerValue];
    }
    return rv;
}

-(NSComparisonResult)compare:(id)other{
    NSComparisonResult rv = NSOrderedSame;

    if ([other isKindOfClass:[GCField class]]) {
        GCField * fother = other;
        NSString * cat1 = self.category;
        NSString * cat2 = fother.category;

        if ([cat1 isEqualToString:cat2]) {
            NSInteger order1 = self.sortOrder;
            NSInteger order2 = fother.sortOrder;

            rv = order1 == order2 ? NSOrderedSame : (order1 < order2 ? NSOrderedAscending : NSOrderedDescending);
        }else{
            NSDictionary * categoryOrder = [GCFieldsCategory categoryOrder];

            NSNumber * order1 = categoryOrder[cat1];
            NSNumber * order2 = categoryOrder[cat2];

            return [order1 compare:order2];
        }
    }
    return rv;
}

-(NSArray<GCField*>*)relatedFields{
    NSArray<NSString*> * prefixes = @[@"WeightedMean", @"WeightedMeanMoving", @"Max", @"Min"];
    static NSArray<NSArray<NSString*>*> * _groups = nil;
    static NSArray<NSString*> * _exceptions = nil;
    
    if (_groups==nil) {
        _groups = @[
                    @[@"SumDuration", @"SumElapsedDuration", @"SumMovingDuration" ],
                    @[@"GainElevation", @"LossElevation", @"MaxElevation"],
                    @[@"SumEnergy",   @"SumTrainingEffect",  CALC_ENERGY],
                    
                    @[@"SumIntensityFactor",          @"SumTrainingStressScore"],
                    @[@"WeightedMeanNormalizedPower", CALC_NONZERO_POWER, @"WeightedMeanLeftBalance", @"WeightedMeanRightBalance"],
                    @[@"WeightedMeanRunCadence",      @"MaxRunCadence",           CALC_STRIDE_LENGTH],
                    @[@"WeightedMeanBikeCadence",     @"MaxBikeCadence",          CALC_DEVELOPMENT],
                    @[CALC_NORMALIZED_POWER,          CALC_NONZERO_POWER],
                    @[CALC_ALTITUDE_GAIN,             CALC_ALTITUDE_LOSS],
                    //@[@"WeightedMeanVerticalOscillation", @"WeightedMeanGroundContactTime"],
                    @[@"DirectVO2Max", @"DirectLactateThresholdHeartRate"],
                    @[@"WeightedMeanVerticalRatio",@"WeightedMeanGroundContactBalanceLeft"],
                    @[CALC_ASCENT_SPEED, CALC_MAX_ASCENT_SPEED],
                    @[CALC_DESCENT_SPEED, CALC_MAX_DESCENT_SPEED],
                    @[CALC_VERTICAL_SPEED, CALC_ASCENT_SPEED, CALC_DESCENT_SPEED],
                    @[ CALC_RUNNING_EFFECTIVENESS, CALC_METABOLIC_EFFICIENCY, CALC_EFFICIENCY_FACTOR],
                    
                    ];
        RZRetain(_groups);
        NSMutableArray * found = [NSMutableArray arrayWithCapacity:5];
        for (NSArray * one in _groups) {
            for (NSString * str in one) {
                for (NSString * prefix in prefixes) {
                    if ([str hasPrefix:prefix]) {
                        [found addObject:str];
                    }
                }
            }
        }
        _exceptions = RZReturnRetain(found);
    }
    
    NSMutableArray<GCField*> * rv = nil;
    
    NSString * suffix = nil;
    // Exception without min/max
    if (![_exceptions containsObject:self.key]) {
        for (NSString * prefix in prefixes) {
            if ([self.key hasPrefix:prefix]) {
                suffix = [self.key substringFromIndex:prefix.length];
                break;
            }
        }
    }
    if (suffix) {
        rv = [NSMutableArray arrayWithCapacity:prefixes.count];
        // special case
        if ([suffix isEqualToString:@"Power"]) {
            [rv addObject:[GCField fieldForKey:@"MaxPowerTwentyMinutes" andActivityType:self.activityType ]];
        }
        for (NSString * prefix in prefixes) {
            NSString * newF=[prefix stringByAppendingString:suffix];
            if (![newF isEqualToString:self.key]) {
                [rv addObject:[GCField fieldForKey:newF andActivityType:self.activityType]];
            }
        }
    }else{
        NSArray * groups = _groups;
        
        for (NSArray * group in groups) {
            if ([group containsObject:self.key]) {
                rv = [NSMutableArray arrayWithCapacity:group.count];
                for (NSString * f in group) {
                    if (![f isEqualToString:self.key]) {
                        [rv addObject:[GCField fieldForKey:f andActivityType:self.activityType]];
                    }
                }
                break;
            }
        }
    }
    return rv;
}
@end
