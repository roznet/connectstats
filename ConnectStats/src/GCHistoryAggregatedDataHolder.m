//  MIT License
//
//  Created on 04/08/2020 for ConnectStats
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



#import "GCHistoryAggregatedDataHolder.h"
#import "GCActivity+Fields.h"

@interface GCHistoryAggregatedDataHolder ()
@property (nonatomic,assign) BOOL started;
@property (nonatomic,assign) double * stats;
@property (nonatomic,assign) BOOL * flags;
/// Per field: sum of value x duration and sum of duration, over the activities that have
/// a value for that field only, for `gcAggregatedWvg`.
@property (nonatomic,assign) double * timeWeightedSum;
@property (nonatomic,assign) double * timeWeight;

@property (nonatomic,retain) NSArray<GCField*>*fields;
@property (nonatomic,retain) NSMutableArray<GCUnit*>*units;
@property (nonatomic,assign) size_t indexForDurationField;
@property (nonatomic,assign) size_t indexForDistanceField;

@end

@implementation GCHistoryAggregatedDataHolder

-(GCHistoryAggregatedDataHolder*)init{
    return [self initForDate:[NSDate date] andFields:@[]];
}

-(GCHistoryAggregatedDataHolder*)initForDate:(NSDate*)adate andFields:(NSArray<GCField*>*)fields{
    self = [super init];
    if (self) {
        _stats = nil;
        _flags = nil;
        _timeWeightedSum = nil;
        _timeWeight = nil;
        self.date = adate;
        [self setupForFields:fields];
    }
    return self;

}
-(gcAggregatedType)preferredAggregatedTypeForField:(GCField*)field{
    if( field.canSum){
        return gcAggregatedSum;
    }else if( [GCHistoryAggregatedDataHolder isPowerField:field] ){
        // Power across activities is weighted by time, not by count
        // (stats-graphs-modernization.md S9).
        return gcAggregatedWvg;
    }else{
        return gcAggregatedAvg;
    }
}

+(BOOL)isPowerField:(GCField*)field{
    return field.isPower;
}

-(void)setupForFields:(NSArray<GCField*>*)fields{
    self.fields = fields;
    self.units = [NSMutableArray array];
    for (GCField * field in fields) {
        [self.units addObject:field.unit.referenceUnit ?: [GCUnit dimensionless]];
    }
    size_t n = gcAggregatedTypeEnd*fields.count;
    
    if( _stats ){
        free( _stats );
    }
    if( _flags ){
        free(_flags);
    }
    if( _timeWeightedSum ){
        free(_timeWeightedSum);
    }
    if( _timeWeight ){
        free(_timeWeight);
    }
    _stats = malloc(sizeof(double)*n);
    _flags = malloc(sizeof(BOOL)*fields.count);
    _timeWeightedSum = calloc(fields.count > 0 ? fields.count : 1, sizeof(double));
    _timeWeight = calloc(fields.count > 0 ? fields.count : 1, sizeof(double));
    
    for (size_t i=0; i<n; i++) {
        _stats[i] = 0.;
    }
    self.indexForDurationField = fields.count;
    self.indexForDistanceField = fields.count;
    
    for (size_t i=0; i<fields.count; i++) {
        GCField * field = fields[i];
        if( field.fieldFlag == gcFieldFlagSumDuration){
            self.indexForDurationField = i;
        }
        if( field.fieldFlag == gcFieldFlagSumDistance){
            self.indexForDistanceField = i;
        }
        _flags[i]=false;
    }
    _started = false;
}

-(void)dealloc{
    [_activityType release];
    if( _stats){
        free(_stats);
    }
    if( _flags){
        free(_flags);
    }
    if( _timeWeightedSum ){
        free(_timeWeightedSum);
    }
    if( _timeWeight ){
        free(_timeWeight);
    }
    [_date release];
    [_fields release];
    [_units release];
    [super dealloc];
}

-(NSString*)description{
    NSMutableString * rv = [NSMutableString stringWithFormat:@"<GCHistoryAggregatedDataHolder:%@>",
            [self.date dateShortFormat]];
    size_t n = self.fields.count;
    for (size_t i=0; i<n; i++) {
        GCField * field = self.fields[i];
        if (_flags[i]) {
            [rv appendFormat:@"\n  %@: cnt=%.0f sum=%.1f avg=%.0f (%@)",
             field,
             _stats[i*gcAggregatedTypeEnd+gcAggregatedCnt],
             _stats[i*gcAggregatedTypeEnd+gcAggregatedSum],
             _stats[i*gcAggregatedTypeEnd+gcAggregatedAvg],
             self.units[i]
             ];
        }else{
            [rv appendFormat:@"\n  %@: N/A", field];
        }
    }
    return rv;
}

-(NSArray<GCField*>*)availableFields{
    NSMutableArray<GCField*>*rv = [NSMutableArray array];
    for (size_t i=0; i<self.fields.count; i++) {
        if( self.flags[i]){
            [rv addObject:self.fields[i]];
        }
    }
    return rv;
}

-(void)aggregateActivity:(GCActivity*)act{
    size_t fieldEnd = self.fields.count;
    // don't bother if no fields
    if( fieldEnd == 0 ){
        return;
    }
    double data[fieldEnd];
    
    BOOL hasField[fieldEnd];;
    for( size_t i=0;i<fieldEnd;i++){
        GCNumberWithUnit * nu = [act numberWithUnitForField:self.fields[i]];
        if( nu.value == 0. && (!self.fields[i].isZeroValid) ){
            // power of zero means didn't record
            nu = nil;
        }

        if( self.fields[i].fieldFlag != gcFieldFlagNone && ( ( self.fields[i].fieldFlag & act.flags ) == 0) ){
            if( nu != nil){
                RZLog(RZLogInfo, @"counting missing %@ %@ %@", act, self.fields[i], nu);
            }
        }
        
        if( nu ){
            GCUnit * unit = self.units[i];
            data[i] = [unit convertDouble:nu.value fromUnit:nu.unit];
            if( isnan(data[i])){
                RZLog(RZLogInfo, @"%@ %@ %@ %@", act, self.fields[i], nu, @([unit convertDouble:nu.value fromUnit:nu.unit]));
            }
            hasField[i] = true;
        }else{
            hasField[i] = false;
        }
    }
    
    // Duration of this activity, the weight of each of its values in the time weighted
    // average. An activity with no duration does not count in it. It needs the duration
    // field among the aggregated fields (`defaultFieldsForActivityTypeDetail:` has it);
    // without it, wvg falls back to the count average in aggregateEnd.
    double activityDuration = 0.;
    if( self.indexForDurationField < fieldEnd && hasField[self.indexForDurationField] ){
        activityDuration = data[self.indexForDurationField];
    }
    for( size_t f=0; f<fieldEnd; f++){
        if( hasField[f] && activityDuration > 0. && isfinite(data[f]) ){
            _timeWeightedSum[f] += data[f] * activityDuration;
            _timeWeight[f] += activityDuration;
        }
    }

    if (_activityType==nil) {
        self.activityType = act.activityType;
    }else if (![_activityType isEqualToString:act.activityType]){
        // mixed activity become all
        self.activityType = GC_TYPE_ALL;
    }

    if (!_started) {
        // first round set everything to current data
        _started = true;
        for (size_t f = 0; f<fieldEnd; f++) {
            for (size_t s = 0; s<gcAggregatedTypeEnd; s++) {
                if (hasField[f]) {
                    self.flags[f] = true;
                    if (s == gcAggregatedCnt) {
                        _stats[f*gcAggregatedTypeEnd+s] = 1.;
                    }else if (s == gcAggregatedSsq){
                        _stats[f*gcAggregatedTypeEnd+s] = data[f]*data[f];
                    }else{
                        _stats[f*gcAggregatedTypeEnd+s] = data[f];
                    }
                }else{
                    if (s == gcAggregatedCnt) {
                        _stats[f*gcAggregatedTypeEnd+s] = 0.;
                    }else{
                        _stats[f*gcAggregatedTypeEnd+s] = 0.;
                    }
                }
            }
        }
    }else{
        for (size_t f =0; f<fieldEnd; f++) {
            if (hasField[f]) {
                _flags[f]=true;
                _stats[f*gcAggregatedTypeEnd+gcAggregatedSsq] += data[f]*data[f];
                _stats[f*gcAggregatedTypeEnd+gcAggregatedSum] += data[f];
                _stats[f*gcAggregatedTypeEnd+gcAggregatedAvg] += data[f];
                _stats[f*gcAggregatedTypeEnd+gcAggregatedCnt] += 1.;
                _stats[f*gcAggregatedTypeEnd+gcAggregatedMax] = MAX(data[f], _stats[f*gcAggregatedTypeEnd+gcAggregatedMax]);
                _stats[f*gcAggregatedTypeEnd+gcAggregatedMin] = MIN(data[f], _stats[f*gcAggregatedTypeEnd+gcAggregatedMin]);
            }
        }
    }
}

-(void)aggregateEnd:(NSDate*)adate{
    size_t fieldEnd = self.fields.count;
    int dummy = 0;
    for (size_t f =0;f<fieldEnd; f++) {
        
        if( self.fields[f].fieldFlag == gcFieldFlagPower ){
            dummy++;
        }

        double cnt = _stats[f*gcAggregatedTypeEnd+gcAggregatedCnt];
        double sum = _stats[f*gcAggregatedTypeEnd+gcAggregatedSum];
        double ssq = _stats[f*gcAggregatedTypeEnd+gcAggregatedSsq];

        if (cnt>0) {
            _stats[f*gcAggregatedTypeEnd+gcAggregatedAvg] /= cnt;
            _stats[f*gcAggregatedTypeEnd+gcAggregatedStd] = STDDEV(cnt, sum, ssq);
        }
        // Weighted by the duration of the activities that have the field only: the old
        // running average weighted by every activity's duration, so a week with a run
        // without power and a ride at 200 W showed 100 W.
        if( _timeWeight[f] > 0. ){
            _stats[f*gcAggregatedTypeEnd+gcAggregatedWvg] = _timeWeightedSum[f] / _timeWeight[f];
        }else{
            _stats[f*gcAggregatedTypeEnd+gcAggregatedWvg] = _stats[f*gcAggregatedTypeEnd+gcAggregatedAvg];
        }
    }
    if (adate) {
        self.date = adate;
    }
}

-(nullable GCNumberWithUnit*)preferredNumberWithUnit:(GCField*)field{
    gcAggregatedType type = [self preferredAggregatedTypeForField:field];
    
    if( [field.unit.referenceUnitKey isEqualToString:@"mps"] ){
        // Special case for speed, override
        GCNumberWithUnit * durationN = [self numberWithUnit:[GCField fieldForFlag:gcFieldFlagSumDuration andActivityType:field.activityType] statType:gcAggregatedSum];
        GCNumberWithUnit * distanceN = [self numberWithUnit:[GCField fieldForFlag:gcFieldFlagSumDistance andActivityType:field.activityType] statType:gcAggregatedSum];
        GCNumberWithUnit * rv = [GCNumberWithUnit numberWithUnitName:@"mps" andValue:[distanceN convertToUnitName:@"meter"].value/durationN.value];
        rv = [rv convertToUnit:field.unit];
        return rv;
    }else{
        return [self numberWithUnit:field statType:type];
    }
}

-(GCNumberWithUnit*)numberWithUnit:(GCField*)field statType:(gcAggregatedType)s{

    double val = 0.;
    GCUnit * displayUnit = field.unit;
    displayUnit = [displayUnit unitForGlobalSystem];
    GCUnit * unit = nil;
    size_t f = 0;
    
    for( ; f < self.fields.count; f++){
        if( [field matchesField:self.fields[f]] ){
            break;
        }
    }
    if(f*gcAggregatedTypeEnd+s<gcAggregatedTypeEnd*self.fields.count){
        val = _stats[f*gcAggregatedTypeEnd+s];
        switch (s) {
            case gcAggregatedCnt:
                return [GCNumberWithUnit numberWithUnit:[GCUnit dimensionless] andValue:val];
            default:
            {
                unit = self.units[f];
                if (![displayUnit isEqualToUnit:unit]) {
                    val = [displayUnit convertDouble:val fromUnit:unit];
                }
                return [GCNumberWithUnit numberWithUnit:displayUnit andValue:val];

            }
        }
    }else{
        return nil;
    }

}

-(BOOL)hasField:(GCField *)field{
    for (GCField * one in self.fields) {
        if( [field matchesField:one] ){
            return true;
        }
    }
    return false;
}

-(BOOL)isAfter:(NSDate*)after{
    return [after compare:self.date] != NSOrderedDescending;
}

-(NSString*)describe:(gcAggregatedType)type{
    switch (type) {
        case gcAggregatedAvg:
            return NSLocalizedString(@"Avg", "gcAggregatedType");
        case gcAggregatedCnt:
            return NSLocalizedString(@"Cnt", "gcAggregatedType");
        case gcAggregatedSum:
            return NSLocalizedString(@"Sum", "gcAggregatedType");
        case gcAggregatedMax:
            return NSLocalizedString(@"Max", "gcAggregatedType");
        case gcAggregatedMin:
            return NSLocalizedString(@"Min", "gcAggregatedType");
        default:
            return NSLocalizedString(@"", "gcAggregatedType");
            break;
    }
}
@end
