//
//  GCTestHealthZones.m
//  GarminConnect
//
//  Created by Brice Rosenzweig on 16/08/2016.
//  Copyright © 2016 Brice Rosenzweig. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "GCTestCase.h"
#import "GCDerivedOrganizer.h"
#import "GCDerivedDataSerie.h"
#import "GCHealthOrganizer.h"
#import "GCGarminUserJsonParser.h"
#import "GCHealthZoneCalculator.h"
#import "GCGarminHeartRateZoneParser.h"
#import "GCTestsHelper.h"
#import "GCAppGlobal.h"

@interface GCTestHealthZones : GCTestCase
@property (nonatomic,retain) GCTestsHelper * helper;
@end

@implementation GCTestHealthZones
-(void)dealloc{
    [_helper release];
    [super dealloc];
}

- (void)setUp {
    [super setUp];
    if( ! _helper){
        self.helper = [GCTestsHelper helper];
    }else{
        [self.helper setUp];
    }
    // Put setup code here. This method is called before the invocation of each test method in the class.
}

- (void)tearDown {
    [self.helper tearDown];
    // Put teardown code here. This method is called after the invocation of each test method in the class.
    [super tearDown];
}

-(void)testUserHealthZoneParsing{
    NSError * error = nil;
    
    NSString * fp = [RZFileOrganizer writeableFilePath:@"test_health_organizer.db"];
    [RZFileOrganizer removeEditableFile:@"test_health_organizer.db"];
    
    FMDatabase * db = [FMDatabase databaseWithPath:fp];
    [db open];
    [GCHealthOrganizer ensureDbStructure:db];
    GCHealthOrganizer * health = [[[GCHealthOrganizer alloc] initTestModeWithDb:db andThread:nil] autorelease];
    
    NSString * theString = [NSString stringWithContentsOfFile:[RZFileOrganizer bundleFilePath:@"user.json" forClass:[self class]] encoding:NSUTF8StringEncoding error:&error];
    XCTAssertNotNil(theString, @"Could read file without error %@", error);
    
    NSMutableDictionary * defaultZones = [NSMutableDictionary dictionary];
    [health addDefaultZoneCalculatorTo:defaultZones];
    
    GCGarminUserJsonParser * parser = [[[GCGarminUserJsonParser alloc] initWithString:theString andEncoding:NSUTF8StringEncoding] autorelease];
    XCTAssertTrue(parser.success);
    
    for (NSString * key in parser.data) {
        XCTAssertNil(health.zones[key], @"Should start without %@", key);
    }
    // Garmin rows are only used first if chosen
    [health setPreferredSourceKey:@"garmin"];
    [health registerZoneCalculators:parser.data];
    XCTAssertTrue(parser.success, @"JsonParser Success");
    GCHealthZoneCalculator * calculator = nil;
    GCHealthOrganizer * reloaded = [[[GCHealthOrganizer alloc] initTestModeWithDb:db andThread:nil] autorelease];
    
    // New format, but same zone for the last 5:
    NSData * data = [NSData dataWithContentsOfFile:[RZFileOrganizer bundleFilePath:@"user_hr_zones.json" forClass:[self class]]];
    GCGarminHeartRateZoneParser * hrParser = [GCGarminHeartRateZoneParser parserWithData:data];

    for (NSString * key in parser.data){
        calculator = parser.data[key];
        if (calculator.field.fieldFlag != gcFieldFlagWeightedMeanHeartRate) {
            continue;
        }
        void(^runOne)(double,NSUInteger)=^(double hr,NSUInteger z){
            NSUInteger computed=[[calculator zoneForNumber:[GCNumberWithUnit numberWithUnitName:@"bpm" andValue:hr]] zoneIndex];
            GCHealthZoneCalculator * recalc = [reloaded zoneCalculatorForField:calculator.field];

            NSUInteger recomp = [[recalc zoneForNumber:[GCNumberWithUnit numberWithUnitName:@"bpm" andValue:hr]] zoneIndex];
            XCTAssertEqual(z, computed, @"zone(%@)=%@ (exp %@)", @(hr), @(computed), @(z) );
            XCTAssertEqual(z, recomp, @"zone(%@)=%@ (exp %@) [Reloaded]", @(hr), @(computed), @(z));
            
            // New format, but same zone for the last 5, only check if > 0,
            // then should be equal to +1 (0 could be 0 or 1)
            if( z > 0){
                GCHealthZoneCalculator * newZoneCalc = hrParser.calculators[key];
                XCTAssertNotNil(newZoneCalc);
                if( newZoneCalc){
                    NSUInteger newZ = [[newZoneCalc zoneForNumber:[GCNumberWithUnit numberWithUnitName:@"bpm" andValue:hr]] zoneIndex];
                    XCTAssertEqual(z, newZ+1, @"zone(%@)=%@ (exp %@)", @(hr), @(computed), @(newZ+1) );
                }
            }
        };
        runOne(166.,3);
        runOne(133.,1);
        runOne(210.,5);
        runOne(-10.,0);
        runOne(20.,0);
    }
    GCField * runningHr = [GCField fieldForFlag:gcFieldFlagWeightedMeanHeartRate andActivityType:GC_TYPE_RUNNING];
    GCNumberWithUnit * nu = [GCNumberWithUnit numberWithUnitName:@"bpm" andValue:140.];

    [health setPreferredSourceKey:@"garmin"];
    GCHealthZoneCalculator * chosen = [health zoneCalculatorForField:runningHr];
    XCTAssertEqual(chosen.source, gcHealthZoneSourceGarmin );
    
    NSUInteger idx = [chosen zoneForNumber:nu].zoneIndex;
    XCTAssertEqual(idx, 1);
    
    // Now create a manual calculator and modify the zone containing nu
    GCHealthZoneCalculator * manual = [GCHealthZoneCalculator manualZoneCalculatorFrom:chosen];
    XCTAssertEqual(manual.source, gcHealthZoneSourceManual);
    XCTAssertEqual(manual.zones[idx].source, gcHealthZoneSourceManual);
    manual.zones[idx].ceiling = 139;
    manual.zones[idx+1].floor = 139;
    
    // Now Register Manual and switch to that
    [health registerZoneCalculators:@{ [GCHealthZoneCalculator keyForField:runningHr andSource:manual.source]: manual}];
    [health setPreferredSourceKey:@"manual"];
    chosen = [health zoneCalculatorForField:runningHr];
    XCTAssertEqual(chosen.source, gcHealthZoneSourceManual );
    idx = [chosen zoneForNumber:nu].zoneIndex;
    XCTAssertEqual(idx, 2);

    // Back to grmin, should be original zone
    [health setPreferredSourceKey:@"garmin"];
    chosen = [health zoneCalculatorForField:runningHr];
    XCTAssertEqual(chosen.source, gcHealthZoneSourceGarmin );
    idx = [chosen zoneForNumber:nu].zoneIndex;
    XCTAssertEqual(idx, 1);

    
    XCTAssertTrue(health.hasZoneData, @"Has Zone Data");
}

-(void)testSimpleZones{
    GCField * speed = [GCField fieldForFlag:gcFieldFlagWeightedMeanSpeed andActivityType:GC_TYPE_RUNNING];
    GCHealthZoneCalculator * calc = [GCHealthZoneCalculator zoneCalculatorForValues:@[ @0.0, @10.0, @20.]
                                                                             inUnit:[GCUnit unitForKey:@"mps"]
                                                                          withNames:@[@"SingleDigit", @"DoubleDigit"]
                                                                           field:speed forSource:gcHealthZoneSourceManual];
    XCTAssertEqual(calc.zones.count, 2);
    
    NSArray * expected = @[ @[ @(-1.), @5.],
                            @[ @10., @15., @30.]
                            ];
    NSUInteger expectedIndex = 0;
    for (NSArray<NSNumber*>*ones in expected) {
        for (NSNumber*one in ones) {
            GCHealthZone * zone = [calc zoneForNumber:[GCNumberWithUnit numberWithUnitName:@"mps" andValue:one.doubleValue]];
            XCTAssertEqual(zone.zoneIndex, expectedIndex);
        }
        expectedIndex++;
    }
}

#pragma mark - Source order

-(GCHealthOrganizer*)emptyHealthWithWorker:(dispatch_queue_t)worker{
    [RZFileOrganizer removeEditableFile:@"test_health_sources.db"];
    FMDatabase * db = [FMDatabase databaseWithPath:[RZFileOrganizer writeableFilePath:@"test_health_sources.db"]];
    [db open];
    [GCHealthOrganizer ensureDbStructure:db];
    GCHealthOrganizer * rv = [[[GCHealthOrganizer alloc] initTestModeWithDb:db andThread:nil] autorelease];
    rv.worker = worker;
    for (NSString * key in @[ CONFIG_ZONE_PREFERRED_SOURCE, CONFIG_ZONE_CHOSEN_SOURCE, CONFIG_ZONE_PREVIOUS_SOURCE ]) {
        [[GCAppGlobal profile] configSet:key stringVal:@""];
    }
    return rv;
}

-(GCHealthZoneCalculator*)calculatorFor:(GCField*)field source:(gcHealthZoneSource)source{
    return [GCHealthZoneCalculator zoneCalculatorForValues:@[ @100, @120, @140, @160 ] inUnit:[GCUnit bpm] withNames:@[]
                                                     field:field forSource:source];
}

-(void)testZoneSourceOrder{
    GCHealthOrganizer * health = [self emptyHealthWithWorker:nil];
    GCField * running = [GCField fieldForFlag:gcFieldFlagWeightedMeanHeartRate andActivityType:GC_TYPE_RUNNING];
    GCField * cycling = [GCField fieldForFlag:gcFieldFlagWeightedMeanHeartRate andActivityType:GC_TYPE_CYCLING];
    health.zones = @{};
    for (GCField * field in @[ running, cycling ]) {
        for (NSNumber * source in @[ @(gcHealthZoneSourceGarmin), @(gcHealthZoneSourceAuto) ]) {
            GCHealthZoneCalculator * calc = [self calculatorFor:field source:source.intValue];
            [health registerZoneCalculators:@{ calc.key : calc }];
        }
    }
    // Never chose: garmin in the old key was the default saved on first read, not a choice
    [[GCAppGlobal profile] configSet:CONFIG_ZONE_PREFERRED_SOURCE stringVal:@"garmin"];
    XCTAssertEqualObjects(health.preferredSourceKey, @"auto");
    XCTAssertEqual([health zoneCalculatorForField:running].source, gcHealthZoneSourceAuto);
    // Anything else there was chosen
    [[GCAppGlobal profile] configSet:CONFIG_ZONE_PREFERRED_SOURCE stringVal:@"strava"];
    XCTAssertEqualObjects(health.preferredSourceKey, @"strava");

    // Still selectable
    [health setPreferredSourceKey:@"garmin"];
    XCTAssertEqual([health zoneCalculatorForField:running].source, gcHealthZoneSourceGarmin);

    // Saving an edit applies it, and the other fields keep the source that was chosen
    GCHealthZoneCalculator * manual = [GCHealthZoneCalculator manualZoneCalculatorFrom:[health zoneCalculatorForField:running]];
    [health saveManualZoneCalculator:manual];
    XCTAssertEqualObjects(health.preferredSourceKey, @"manual");
    XCTAssertEqual([health zoneCalculatorForField:running].source, gcHealthZoneSourceManual);
    XCTAssertEqual([health zoneCalculatorForField:cycling].source, gcHealthZoneSourceGarmin);
    // A second save doesn't forget it
    [health saveManualZoneCalculator:manual];
    XCTAssertEqual([health zoneCalculatorForField:cycling].source, gcHealthZoneSourceGarmin);

    // A new choice replaces both
    [health setPreferredSourceKey:@"auto"];
    XCTAssertEqual([health zoneCalculatorForField:running].source, gcHealthZoneSourceAuto);
    XCTAssertEqual([health zoneCalculatorForField:cycling].source, gcHealthZoneSourceAuto);
    XCTAssertNil([[GCAppGlobal profile] configHasKey:CONFIG_ZONE_PREVIOUS_SOURCE], @"removed, not left empty");
}

/// Opened again from the automatic zones, the edit is there, and it is a copy.
-(void)testEditStartsFromExistingEdit{
    GCHealthOrganizer * health = [self emptyHealthWithWorker:nil];
    GCField * running = [GCField fieldForFlag:gcFieldFlagWeightedMeanHeartRate andActivityType:GC_TYPE_RUNNING];
    GCHealthZoneCalculator * automatic = [self calculatorFor:running source:gcHealthZoneSourceAuto];
    [health registerZoneCalculators:@{ automatic.key : automatic }];

    GCHealthZoneCalculator * edit = [health editableCopyOfZoneCalculator:automatic];
    XCTAssertEqual(edit.source, gcHealthZoneSourceManual);
    XCTAssertEqual(edit.zones[1].floor, 120.);
    edit.zones[1].floor = 125.;
    [health saveManualZoneCalculator:edit];

    GCHealthZoneCalculator * again = [health editableCopyOfZoneCalculator:automatic];
    XCTAssertEqual(again.zones[1].floor, 125.);
    again.zones[1].floor = 130.;
    XCTAssertEqual([health zoneCalculatorForField:running].zones[1].floor, 125., @"not changed before saving");
    XCTAssertEqual(automatic.zones[1].floor, 120.);

    NSArray * sources = @[ @"manual", @"auto" ];
    XCTAssertEqualObjects([health availableZoneCalculatorsSources], sources);
    [health setPreferredSourceKey:@"auto"];
    sources = @[ @"auto", @"manual" ];
    XCTAssertEqualObjects([health availableZoneCalculatorsSources], sources, @"preferred first");
}

/// Removing the edit of one field leaves the others, also after a reload.
-(void)testRemoveManualZones{
    GCHealthOrganizer * health = [self emptyHealthWithWorker:nil];
    GCField * running = [GCField fieldForFlag:gcFieldFlagWeightedMeanHeartRate andActivityType:GC_TYPE_RUNNING];
    GCField * cycling = [GCField fieldForFlag:gcFieldFlagWeightedMeanHeartRate andActivityType:GC_TYPE_CYCLING];
    health.zones = @{};
    for (GCField * field in @[ running, cycling ]) {
        GCHealthZoneCalculator * calc = [self calculatorFor:field source:gcHealthZoneSourceAuto];
        [health registerZoneCalculators:@{ calc.key : calc }];
        [health saveManualZoneCalculator:[health editableCopyOfZoneCalculator:calc]];
    }
    XCTAssertEqual([health zoneCalculatorWithoutManualForField:running].source, gcHealthZoneSourceAuto);
    [health removeManualZonesForField:running];
    XCTAssertEqual([health zoneCalculatorForField:running].source, gcHealthZoneSourceAuto);
    XCTAssertEqual([health zoneCalculatorForField:cycling].source, gcHealthZoneSourceManual);
    XCTAssertEqualObjects(health.preferredSourceKey, @"manual", @"cycling still has an edit");

    GCHealthOrganizer * reloaded = [[[GCHealthOrganizer alloc] initTestModeWithDb:health.db andThread:nil] autorelease];
    XCTAssertNil([reloaded zoneCalculatorForField:running andSource:gcHealthZoneSourceManual]);
    XCTAssertNotNil([reloaded zoneCalculatorForField:cycling andSource:gcHealthZoneSourceManual]);

    [health removeManualZonesForField:cycling];
    XCTAssertEqualObjects(health.preferredSourceKey, @"auto", @"no edit left to prefer");

    // With garmin chosen before the edit, that is what it goes back to
    GCHealthZoneCalculator * garmin = [self calculatorFor:running source:gcHealthZoneSourceGarmin];
    [health registerZoneCalculators:@{ garmin.key : garmin }];
    [health setPreferredSourceKey:@"garmin"];
    [health saveManualZoneCalculator:[health editableCopyOfZoneCalculator:garmin]];
    XCTAssertEqual([health zoneCalculatorWithoutManualForField:running].source, gcHealthZoneSourceGarmin);
    [health removeManualZonesForField:running];
    XCTAssertEqualObjects(health.preferredSourceKey, @"garmin");
    XCTAssertEqual([health zoneCalculatorForField:running].source, gcHealthZoneSourceGarmin);
}

/// An edit saved by an older version, which ignored it, applies if no source was chosen.
-(void)testZoneSourceOldManualEdit{
    GCHealthOrganizer * health = [self emptyHealthWithWorker:nil];
    GCField * running = [GCField fieldForFlag:gcFieldFlagWeightedMeanHeartRate andActivityType:GC_TYPE_RUNNING];
    [[GCAppGlobal profile] configSet:CONFIG_ZONE_PREFERRED_SOURCE stringVal:@"garmin"];
    health.zones = @{};
    for (NSNumber * source in @[ @(gcHealthZoneSourceGarmin), @(gcHealthZoneSourceAuto), @(gcHealthZoneSourceManual) ]) {
        GCHealthZoneCalculator * calc = [self calculatorFor:running source:source.intValue];
        [health registerZoneCalculators:@{ calc.key : calc }];
    }
    XCTAssertEqualObjects(health.preferredSourceKey, @"manual");
    XCTAssertEqual([health zoneCalculatorForField:running].source, gcHealthZoneSourceManual);
}

/// A manual set replaces the one before entirely, also with fewer zones numbered differently.
-(void)testManualZonesReplaced{
    GCHealthOrganizer * health = [self emptyHealthWithWorker:nil];
    GCField * running = [GCField fieldForFlag:gcFieldFlagWeightedMeanHeartRate andActivityType:GC_TYPE_RUNNING];
    GCHealthZoneCalculator * fromZero = [GCHealthZoneCalculator zoneCalculatorForValues:@[ @90, @100, @120, @140, @160 ] inUnit:[GCUnit bpm] withNames:@[]
                                                                                  field:running forSource:gcHealthZoneSourceGarmin];
    GCHealthZoneCalculator * fromOne = [GCHealthOrganizer autoZoneCalculatorForField:running anchor:200. percentages:@[ @0.5, @0.75, @1.0 ]];
    for (GCHealthZoneCalculator * calc in @[ fromZero, fromOne ]) {
        [health saveManualZoneCalculator:[GCHealthZoneCalculator manualZoneCalculatorFrom:calc]];
    }
    [health forceZoneRefresh];
    GCHealthOrganizer * reloaded = [[[GCHealthOrganizer alloc] initTestModeWithDb:health.db andThread:nil] autorelease];
    GCHealthZoneCalculator * manual = [reloaded zoneCalculatorForField:running andSource:gcHealthZoneSourceManual];
    XCTAssertEqual(manual.zones.count, 2);
    XCTAssertEqual(manual.zones[0].floor, 100.);
    XCTAssertEqual(manual.zones[1].floor, 150.);
}

#pragma mark - Refresh

-(void)testZoneRefreshRebuilds{
    for (id worker in @[ [NSNull null], dispatch_queue_create("test.zones", DISPATCH_QUEUE_SERIAL) ]) {
        GCHealthOrganizer * health = [self emptyHealthWithWorker:[worker isEqual:[NSNull null]] ? nil : worker];
        GCField * running = [GCField fieldForFlag:gcFieldFlagWeightedMeanHeartRate andActivityType:GC_TYPE_RUNNING];
        GCHealthZoneCalculator * garmin = [self calculatorFor:running source:gcHealthZoneSourceGarmin];
        [health registerZoneCalculators:@{ garmin.key : garmin }];

        [self expectationForNotification:kNotifySettingsChange object:nil handler:nil];
        [health forceZoneRefresh];
        // Saved while the worker rebuilds
        GCHealthZoneCalculator * manual = [GCHealthZoneCalculator manualZoneCalculatorFrom:garmin];
        [health saveManualZoneCalculator:manual];
        [self waitForExpectationsWithTimeout:10. handler:nil];

        XCTAssertNotNil(health.zones[garmin.key], @"from the database");
        XCTAssertNotNil(health.zones[manual.key], @"edit kept");
        GCField * day = [GCField fieldForFlag:gcFieldFlagCadence andActivityType:GC_TYPE_DAY];
        XCTAssertNotNil([health zoneCalculatorForField:day andSource:gcHealthZoneSourceAuto], @"automatic zones rebuilt");
        if( health.worker ){
            dispatch_sync(health.worker, ^(){}); // saves done before the next database
        }
    }
}

#pragma mark - Automatic zones

-(double)anchorMaxFor:(NSArray<NSNumber*>*)values{
    GCStatsDataSerie * serie = [[[GCStatsDataSerie alloc] init] autorelease];
    double x = 0.;
    for (NSNumber * value in values) {
        [serie addDataPointWithX:x++ andY:value.doubleValue];
    }
    return [GCHealthOrganizer anchorMaxFromActivityMaximums:serie];
}

-(void)testAnchorMaxIgnoresGlitch{
    XCTAssertEqual([self anchorMaxFor:@[]], 0.);
    XCTAssertEqual([self anchorMaxFor:(@[ @0, @0 ])], 0.);
    XCTAssertEqual([self anchorMaxFor:(@[ @170, @180, @160, @175 ])], 180., @"4: the highest");
    XCTAssertEqual([self anchorMaxFor:(@[ @170, @215, @160, @175, @180 ])], 180., @"5: second");
    XCTAssertEqual([self anchorMaxFor:(@[ @170, @215, @160, @175, @180, @0, @0, @0, @0, @0 ])], 180., @"zeros don't count");
    XCTAssertEqual([self anchorMaxFor:(@[ @170, @215, @160, @175, @180, @182, @185, @165, @150, @155 ])], 182., @"10: third");
}

-(void)testAutoZonesFromAnchor{
    GCField * power = [GCField fieldForFlag:gcFieldFlagPower andActivityType:GC_TYPE_CYCLING];
    NSArray * pcts = @[ @0., @0.55, @1.05, @2. ];
    XCTAssertNil([GCHealthOrganizer autoZoneCalculatorForField:power anchor:0. percentages:pcts]);
    GCHealthZoneCalculator * calc = [GCHealthOrganizer autoZoneCalculatorForField:power anchor:200. percentages:pcts];
    XCTAssertEqual(calc.zones.count, 3);
    XCTAssertEqual(calc.source, gcHealthZoneSourceAuto);
    XCTAssertEqualWithAccuracy(calc.zones[1].floor, 110., 1e-9);
    XCTAssertEqualWithAccuracy(calc.zones[1].ceiling, 210., 1e-9);
    // Above the top zone's ceiling is still the top zone
    XCTAssertEqual([calc zoneForNumber:[GCNumberWithUnit numberWithUnit:[GCUnit watt] andValue:900.]].zoneIndex, 3);
}

-(void)addCurveOf:(double)watts minutes:(double)minutes period:(gcDerivedPeriod)period date:(NSDate*)date to:(GCDerivedOrganizer*)derived{
    GCField * power = [GCField fieldForFlag:gcFieldFlagPower andActivityType:GC_TYPE_CYCLING];
    GCStatsDataSerie * serie = [[[GCStatsDataSerie alloc] init] autorelease];
    // Decreasing, with the given power at exactly 20 minutes
    for (double x=0.; x<=minutes*60.; x+=10.) {
        [serie addDataPointWithX:x andY:watts + (1200.-x)/10.];
    }
    GCStatsDataSerieWithUnit * curve = [GCStatsDataSerieWithUnit dataSerieWithUnit:[GCUnit watt] xUnit:[GCUnit second] andSerie:serie];
    [[derived derivedDataSerie:gcDerivedTypeBestRolling field:power period:period forDate:date] operate:gcStatsOperandMax with:curve from:nil];
}

-(void)testFunctionalThresholdPower{
    GCField * power = [GCField fieldForFlag:gcFieldFlagPower andActivityType:GC_TYPE_CYCLING];
    GCField * runningPower = [GCField fieldForFlag:gcFieldFlagPower andActivityType:GC_TYPE_RUNNING];
    GCDerivedOrganizer * derived = [self createEmptyDerived:@"derived_test_ftp"];
    NSDate * last = [NSDate dateForRFC3339DateTimeString:@"2026-08-31T10:00:00.000Z"];

    XCTAssertEqual([GCHealthOrganizer functionalThresholdPowerForField:power inDerived:derived to:last], 0., @"no curve");
    // Only 15 minutes: a sprint doesn't count
    [self addCurveOf:400. minutes:15. period:gcDerivedPeriodMonth date:last to:derived];
    XCTAssertEqual([GCHealthOrganizer functionalThresholdPowerForField:power inDerived:derived to:last], 0., @"curve too short");
    // No point near 20 minutes: not the power of a longer effort
    GCStatsDataSerie * sparse = [[[GCStatsDataSerie alloc] init] autorelease];
    for (NSNumber * x in @[ @0., @600., @1500. ]) {
        [sparse addDataPointWithX:x.doubleValue andY:250.];
    }
    GCDerivedOrganizer * coarse = [self createEmptyDerived:@"derived_test_ftp_sparse"];
    [[coarse derivedDataSerie:gcDerivedTypeBestRolling field:power period:gcDerivedPeriodMonth forDate:last]
        operate:gcStatsOperandMax with:[GCStatsDataSerieWithUnit dataSerieWithUnit:[GCUnit watt] xUnit:[GCUnit second] andSerie:sparse] from:nil];
    XCTAssertEqual([GCHealthOrganizer functionalThresholdPowerForField:power inDerived:coarse to:last], 0., @"gap at 20 minutes");
    // All time if nothing recent
    [self addCurveOf:300. minutes:60. period:gcDerivedPeriodAll date:nil to:derived];
    [self addCurveOf:300. minutes:60. period:gcDerivedPeriodMonth date:[NSDate dateForRFC3339DateTimeString:@"2025-12-10T10:00:00.000Z"] to:derived];
    XCTAssertEqualWithAccuracy([GCHealthOrganizer functionalThresholdPowerForField:power inDerived:derived to:last], 285., 1e-6);
    // The best of the last months, including a short one (February) seen from the 31st
    [self addCurveOf:220. minutes:30. period:gcDerivedPeriodMonth date:[NSDate dateForRFC3339DateTimeString:@"2026-06-10T10:00:00.000Z"] to:derived];
    XCTAssertEqualWithAccuracy([GCHealthOrganizer functionalThresholdPowerForField:power inDerived:derived to:last], 209., 1e-6);
    [self addCurveOf:240. minutes:20. period:gcDerivedPeriodMonth date:[NSDate dateForRFC3339DateTimeString:@"2026-02-10T10:00:00.000Z"] to:derived];
    XCTAssertEqualWithAccuracy([GCHealthOrganizer functionalThresholdPowerForField:power inDerived:derived to:last], 228., 1e-6);

    XCTAssertEqual([GCHealthOrganizer functionalThresholdPowerForField:runningPower inDerived:derived to:last], 0., @"per sport");
}

@end
