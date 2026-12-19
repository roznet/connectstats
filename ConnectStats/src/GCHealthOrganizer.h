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

#import <Foundation/Foundation.h>
#import "GCHealthMeasure.h"
#import "GCFields.h"
#import "GCField.h"
#import "GCHealthZone.h"

@class GCHealthZoneCalculator;
@class GCDerivedOrganizer;

extern NSString * kNotifyHealthLoadComplete;
extern NSString * kNotifyHealthLoadNewData;

@interface GCHealthOrganizer : NSObject

@property (nonatomic,retain) NSArray<GCHealthMeasure*> * measures;
@property (nonatomic,retain) NSDictionary<NSString*,GCHealthZoneCalculator*>* zones;
@property (nonatomic,retain) FMDatabase * db;
@property (nonatomic,retain) NSArray * sleepBlocks;
@property (nonatomic,retain) dispatch_queue_t worker;

-(instancetype)init;
-(GCHealthOrganizer*)initWithDb:(FMDatabase*)db andThread:(dispatch_queue_t)thread NS_DESIGNATED_INITIALIZER;

-(GCHealthOrganizer*)initTestModeWithDb:(FMDatabase*)db andThread:(dispatch_queue_t)thread;


/**
 * call this function when details should be loaded
 * typically when the ui is ready, it can be called multiple time
 * @return true if details already loaded, false if this actually triggered the load
 */
-(BOOL)ensureDetailsLoaded;


+(void)ensureDbStructure:(FMDatabase*)db;

-(BOOL)addHealthMeasure:(GCHealthMeasure*)one;
-(void)addSleepBlocks:(NSArray*)blocks;
-(GCHealthMeasure*)measureForId:(NSString*)aId andField:(GCField*)field;
-(GCStatsDataSerieWithUnit*)dataSerieWithUnitForHealthField:(GCField*)field;

-(NSArray<GCHealthMeasure*>*)measuresForDate:(NSDate*)aDate;
-(GCHealthMeasure*)measureOnSpecificDate:(NSDate*)aDate forField:(GCField*)aField andCalendar:(NSCalendar*)calendar;
-(GCHealthMeasure*)measureForDate:(NSDate*)aDate andField:(GCField*)aField NS_SWIFT_NAME(measure(for:field:));

-(void)updateForNewProfile;
-(void)clearAllMeasures;


/**
 Find zone calculator for field. Will try matching type or ALL type
 and use first preferred source, then manual, auto, and last the old garmin and
 strava rows, which nothing updates any more.
 */
-(GCHealthZoneCalculator*)zoneCalculatorForField:(GCField*)field;

/**
 Find zone calculator matching field and source only.
 */
-(GCHealthZoneCalculator*)zoneCalculatorForField:(GCField *)field andSource:(gcHealthZoneSource)source;
/**
 Register new zone data and save to db
 The keys of the dictionary needs to be build with [GCHealthZoneCalculator keyForField]
 */
-(void)registerZoneCalculators:(NSDictionary<NSString*,GCHealthZoneCalculator*>*)data;
-(NSArray<NSString*>*)availableZoneCalculatorsSources;
-(NSArray<GCHealthZoneCalculator*>*)availableZoneCalculatorsForSource:(gcHealthZoneSource)source;

-(BOOL)hasHealthData;
-(BOOL)hasZoneData;

/**
 Source the user chose, or if they never did: manual if there are manual zones, else auto.
 */
-(NSString*)preferredSourceKey;
-(void)setPreferredSourceKey:(NSString*)sourceKey;

/**
 Manual copy to edit: of the manual zones of the field if there are some, whatever source
 the zones were opened from, so an edit is never lost by starting again from automatic.
 */
-(GCHealthZoneCalculator*)editableCopyOfZoneCalculator:(GCHealthZoneCalculator*)calculator;
/**
 Save an edited copy and make manual the preferred source, so the edit applies.
 */
-(void)saveManualZoneCalculator:(GCHealthZoneCalculator*)calculator;
/**
 Delete the manual zones of the field, which goes back to zoneCalculatorWithoutManualForField:
 */
-(void)removeManualZonesForField:(GCField*)field;
/**
 The zones the field would use without its manual zones, nil if there are none.
 */
-(GCHealthZoneCalculator*)zoneCalculatorWithoutManualForField:(GCField*)field;

-(void)clearAllZones;
/**
 Rebuild the zones from the database and the history, then notify kNotifySettingsChange
 */
-(void)forceZoneRefresh;

#pragma mark Automatic zones

/**
 Maximum to anchor zones on, from the maximum of each activity: third highest from 10
 activities, second from 5, else the highest, so one sensor glitch doesn't move the zones.
 0 if there are no values.
 */
+(double)anchorMaxFromActivityMaximums:(GCStatsDataSerie*)serie;
/**
 95% of the best 20 minutes power over the 6 months to date, or else of all time.
 0 if there is no 20 minutes effort.
 */
+(double)functionalThresholdPowerForField:(GCField*)field inDerived:(GCDerivedOrganizer*)derived to:(NSDate*)date;
/**
 One zone between each consecutive percentages of the anchor, nil if the anchor is not positive
 */
+(GCHealthZoneCalculator*)autoZoneCalculatorForField:(GCField*)field
                                               anchor:(double)anchor
                                          percentages:(NSArray<NSNumber*>*)pcts;

//-(void)defaultZoneCalculatorFromHistory;
-(void)addDefaultZoneCalculatorTo:(NSMutableDictionary*)dict;

@end
