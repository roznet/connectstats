//  MIT Licence
//
//  Created on 21/09/2012.
//
//  Copyright (c) 2012 Brice Rosenzweig.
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
#import "GCActivity.h"
#import <QuartzCore/QuartzCore.h>
#import "GCFields.h"
#import "GCAppConstants.h"
@import RZUtilsUniversal;
@import RZUtilsTouch;

typedef NS_ENUM(NSUInteger, gcViewChoice) {
    gcViewChoiceFields,
    gcViewChoiceCalendar,
    gcViewChoiceSummary
};

typedef NS_ENUM(NSUInteger, gcGraphChoice){
    gcGraphChoiceCumulative,
    gcGraphChoiceBarGraph,
    gcGraphChoiceDistribution,
    gcGraphChoiceLine
};

typedef NS_ENUM(NSUInteger, gcStatsViewConfig)  {
    gcStatsViewConfigAll,
    gcStatsViewConfigLast3M,
    gcStatsViewConfigLast6M,
    gcStatsViewConfigLast1Y,
    // Unused location is important as while iterating throuwh 6m,16,  todate, it checks
    // when unused is reach. new config should got after unused
    gcStatsViewConfigUnused
};

@class GCStatsCalendarAggregationConfig;

/// Choices and orders shared by the settings, the stats and the services.
@interface GCViewConfig : NSObject

+(NSArray*)languageSettingChoices;

+(GCField*)nextFieldForGraph:(GCField*)currField fieldOrder:(NSArray<GCField*>*)order differentFrom:(GCField*)avoid;
+(NSArray<GCField*>*)validChoicesForGraphIn:(NSArray<GCField*>*)choices;

+(NSString*)filterFor:(GCStatsCalendarAggregationConfig*)calendarConfig date:(NSDate*)date andActivityType:(NSString*)activityType;


+(NSArray*)unitSystemDescriptions;

+(NSArray*)weekStartDescriptions;
+(NSUInteger)weekDayValue:(NSUInteger)idx;
+(NSUInteger)weekDayIndex:(NSUInteger)idx;

+(void)setGarminDownloadSource:(gcGarminDownloadSource)source;
+(NSArray<NSString*>*)validChoicesForConnectStatsConfig;
+(NSArray<NSString*>*)validChoicesForConnectStatsNotificationType;
@end
