//  MIT License
//
//  Created on 29/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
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

#import "GCConnectStatsServerFields.h"
#import "GCFields.h"
@import RZUtils;

@implementation GCConnectStatsServerFields

+(NSDictionary<NSString*,NSArray*>*)summaryDefinitions{
    static NSDictionary * defs = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        defs = RZReturnRetain((@{
            @"durationInSeconds":                   @[ @"SumDuration",             @(gcFieldFlagSumDuration),           @"second"],
            @"averageHeartRateInBeatsPerMinute":    @[ @"WeightedMeanHeartRate",   @(gcFieldFlagWeightedMeanHeartRate), @"bpm"],
            @"averageSpeedInMetersPerSecond":       @[ @"WeightedMeanSpeed",       @(gcFieldFlagWeightedMeanSpeed),     @"mps"],
            @"activeKilocalories":                  @[ @"SumEnergy",               @"",                                 @"kilocalorie"],
            @"distanceInMeters":                    @[ @"SumDistance",             @(gcFieldFlagSumDistance),           @"meter"],
            @"maxHeartRateInBeatsPerMinute":        @[ @"MaxHeartRate",            @"",                                 @"bpm"],
            @"maxSpeedInMetersPerSecond":           @[ @"MaxSpeed",                @"",                                 @"mps"],
            @"totalElevationGainInMeters":          @[ @"GainElevation",           @"",                                 @"meter"],
            @"totalElevationLossInMeters":          @[ @"LossElevation",           @"",                                 @"meter"],

            @"averageBikeCadenceInRoundsPerMinute": @[ @"WeightedMeanBikeCadence", @(gcFieldFlagCadence),               @"rpm"],
            @"averageRunCadenceInStepsPerMinute":   @[ @"WeightedMeanRunCadence",  @(gcFieldFlagCadence),               @"doubleStepsPerMinute"],

            @"maxBikeCadenceInRoundsPerMinute":     @[ @"MaxBikeCadence",          @(gcFieldFlagCadence),               @"rpm"],
            @"maxRunCadenceInStepsPerMinute":       @[ @"MaxRunCadence",           @(gcFieldFlagCadence),               @"doubleStepsPerMinute"],
        }));
    });
    return defs;
}

+(NSString*)fieldKeyForSummaryKey:(NSString*)key{
    return [self summaryDefinitions][key][0];
}

+(NSString*)unitNameForSummaryKey:(NSString*)key{
    return [self summaryDefinitions][key][2];
}

+(BOOL)historyPermissionNeededInAnswer:(NSDictionary*)json{
    id backfill = json[@"backfill"];
    return [backfill isKindOfClass:[NSString class]] && [backfill isEqualToString:@"needs_permission"];
}

@end
