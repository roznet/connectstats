//  MIT License
//
//  Created on 04/12/2026 for ConnectStats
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

#import "GCModernSettingsBridge.h"
#import "GCAppGlobal.h"
#import "GCAppConstants.h"
#import "GCViewConfig.h"
#import "GCService.h"
#import "GCField.h"
#import "GCActivityType.h"
#import "GCActivitiesCacheManagement.h"
#import "GCSettingsBugReportViewController.h"
#import "GCHealthOrganizer.h"
#import "GCHealthZoneCalculator.h"
#import "GCHealthZone.h"
#import "GCAppProfiles.h"
#import "GCActivitiesOrganizer.h"
#import "GCWebConnect+Requests.h"
#import "GCDebugActionsTableViewController.h"
#import "ConnectStats-Swift.h"
@import RZUtils;
@import RZExternal;

@implementation GCModernSettingsBridge

#pragma mark - Choices

/// Same lists as GCSettingsFilterViewController.
+(NSArray<NSNumber*>*)minimumSpeedChoices:(GCActivityType*)activityType{
    if ( [activityType hasSamePrimaryType:GCActivityType.swimming] ){
        return @[@0., @0.1, @0.15, @0.2, @0.3, @0.4, @0.5];
    }else{
        return @[@0., @0.5, @1.,@1.5,@1.75,@2.,@2.25, @2.6, @3., @3.25 ];
    }
}

+(NSArray<NSNumber*>*)maximumPowerChoices{
    return @[ @500., @750., @1000., @1500., @2000., @2500., @(CONFIG_FILTER_DISABLED_POWER)];
}

/// First choice at or above `value`, else the last (as the legacy filter screen).
+(NSInteger)indexOf:(double)value in:(NSArray<NSNumber*>*)choices{
    NSUInteger idx = 0;
    for (idx=0; idx<choices.count; idx++) {
        if (value <= choices[idx].doubleValue) {
            break;
        }
    }
    return idx == choices.count ? (NSInteger)choices.count - 1 : (NSInteger)idx;
}

+(NSArray<NSString*>*)speedDescriptions:(GCActivityType*)activityType{
    NSArray<NSNumber*> * sp = [self minimumSpeedChoices:activityType];
    NSMutableArray * ar = [NSMutableArray arrayWithCapacity:sp.count];
    GCUnit * unit = [[GCField fieldForFlag:gcFieldFlagWeightedMeanSpeed andActivityTypeDetail:activityType].unit unitForGlobalSystem];
    for (NSNumber * v in sp) {
        double mps = v.doubleValue;
        if (mps == 0.) {
            [ar addObject:NSLocalizedString(@"ui.settings.none", @"Settings")];
        }else{
            NSString * msg = [unit formatDouble:[unit convertDouble:mps fromUnit:[GCUnit unitForKey:STOREUNIT_SPEED]]];
            if (!msg) {
                msg = [[GCUnit unitForKey:STOREUNIT_SPEED] formatDouble:mps];
            }
            [ar addObject:msg ?: @"-"];
        }
    }
    return ar;
}

+(NSArray<NSString*>*)powerDescriptions{
    NSArray<NSNumber*> * sp = [self maximumPowerChoices];
    NSMutableArray * ar = [NSMutableArray arrayWithCapacity:sp.count];
    GCUnit * unit = [GCUnit unitForKey:@"watt"];
    for (NSNumber * v in sp) {
        if (v.doubleValue == CONFIG_FILTER_DISABLED_POWER) {
            [ar addObject:NSLocalizedString(@"ui.settings.none", @"Settings")];
        }else{
            [ar addObject:[unit formatDouble:v.doubleValue]];
        }
    }
    return ar;
}

+(NSArray<NSString*>*)choicesFor:(gcModernSettingsChoice)choice{
    switch (choice) {
        case gcModernSettingsChoiceUnits: return [GCViewConfig unitSystemDescriptions];
        case gcModernSettingsChoiceFirstDay: return [GCViewConfig weekStartDescriptions];
        case gcModernSettingsChoicePeriod: return [GCViewConfig periodDescriptions];
        case gcModernSettingsChoiceStride: return [GCUnit strideStyleDescriptions];
        case gcModernSettingsChoiceLanguage: return [GCViewConfig languageSettingChoices];
        case gcModernSettingsChoiceLaps: return @[ NSLocalizedString( @"Actual Time", @"Moving Elapsed" ),
                                                   NSLocalizedString( @"Time Moving", @"Moving Elapsed" ) ];
        case gcModernSettingsChoiceMinRunSpeed: return [self speedDescriptions:GCActivityType.running];
        case gcModernSettingsChoiceMinSwimSpeed: return [self speedDescriptions:GCActivityType.swimming];
        case gcModernSettingsChoiceMaxPower: return [self powerDescriptions];
    }
    return @[];
}

+(NSInteger)selectedIndexFor:(gcModernSettingsChoice)choice{
    switch (choice) {
        case gcModernSettingsChoiceUnits:
            return [GCAppGlobal configGetInt:CONFIG_UNIT_SYSTEM defaultValue:gcUnitSystemDefault];
        case gcModernSettingsChoiceFirstDay:
            return [GCViewConfig weekDayIndex:[GCAppGlobal configGetInt:CONFIG_FIRST_DAY_WEEK defaultValue:1]];
        case gcModernSettingsChoicePeriod:
            return [GCAppGlobal configGetInt:CONFIG_PERIOD_TYPE defaultValue:0];
        case gcModernSettingsChoiceStride:
            return [GCAppGlobal configGetInt:CONFIG_STRIDE_STYLE defaultValue:GCUnitStrideSameFoot];
        case gcModernSettingsChoiceLanguage:
            return [GCAppGlobal configGetInt:CONFIG_LANGUAGE_SETTING defaultValue:gcLanguageSettingAsDownloaded];
        case gcModernSettingsChoiceLaps:
            return [GCAppGlobal configGetBool:CONFIG_USE_MOVING_ELAPSED defaultValue:false] ? 1 : 0;
        case gcModernSettingsChoiceMinRunSpeed:
            return [self indexOf:[GCAppGlobal configGetDouble:CONFIG_FILTER_SPEED_BELOW defaultValue:1.0]
                              in:[self minimumSpeedChoices:GCActivityType.running]];
        case gcModernSettingsChoiceMinSwimSpeed:
            return [self indexOf:[GCAppGlobal configGetDouble:CONFIG_FILTER_SPEED_BELOW_SWIM defaultValue:0.2]
                              in:[self minimumSpeedChoices:GCActivityType.swimming]];
        case gcModernSettingsChoiceMaxPower:
            return [self indexOf:[GCAppGlobal configGetDouble:CONFIG_FILTER_POWER_ABOVE defaultValue:CONFIG_FILTER_DISABLED_POWER]
                              in:[self maximumPowerChoices]];
    }
    return 0;
}

+(void)select:(NSInteger)index for:(gcModernSettingsChoice)choice{
    NSArray * labels = [self choicesFor:choice];
    if (index < 0 || index >= (NSInteger)labels.count) {
        return;
    }
    switch (choice) {
        case gcModernSettingsChoiceUnits:
            [GCAppGlobal configSet:CONFIG_UNIT_SYSTEM intVal:index];
            [GCUnit setGlobalSystem:(gcUnitSystem)index];
            // the push text uses the units: tell the server
            [GCConnectStatsRequestRegisterNotifications registerIfChanged];
            break;
        case gcModernSettingsChoiceFirstDay:
            [GCAppGlobal configSet:CONFIG_FIRST_DAY_WEEK intVal:[GCViewConfig weekDayValue:index]];
            [NSDate cc_setCalculationCalendar:[GCAppGlobal calculationCalendar]];
            break;
        case gcModernSettingsChoicePeriod:
            [GCAppGlobal configSet:CONFIG_PERIOD_TYPE intVal:index];
            break;
        case gcModernSettingsChoiceStride:
            [GCAppGlobal configSet:CONFIG_STRIDE_STYLE intVal:index];
            [GCUnit setStrideStyle:(GCUnitStrideStyle)index];
            break;
        case gcModernSettingsChoiceLanguage:
            [GCAppGlobal configSet:CONFIG_LANGUAGE_SETTING intVal:index];
            [GCAppGlobal setupFieldCache];
            break;
        case gcModernSettingsChoiceLaps:
            [GCAppGlobal configSet:CONFIG_USE_MOVING_ELAPSED boolVal:index == 1];
            break;
        case gcModernSettingsChoiceMinRunSpeed:
            [GCAppGlobal configSet:CONFIG_FILTER_SPEED_BELOW doubleVal:[self minimumSpeedChoices:GCActivityType.running][index].doubleValue];
            break;
        case gcModernSettingsChoiceMinSwimSpeed:
            [GCAppGlobal configSet:CONFIG_FILTER_SPEED_BELOW_SWIM doubleVal:[self minimumSpeedChoices:GCActivityType.swimming][index].doubleValue];
            break;
        case gcModernSettingsChoiceMaxPower:
            [GCAppGlobal configSet:CONFIG_FILTER_POWER_ABOVE doubleVal:[self maximumPowerChoices][index].doubleValue];
            break;
    }
    [GCAppGlobal saveSettings];
}

#pragma mark - Toggles

+(BOOL)isOn:(gcModernSettingsToggle)toggle{
    switch (toggle) {
        case gcModernSettingsToggleRefreshOnStartup:
            return [[GCAppGlobal profile] configGetBool:CONFIG_REFRESH_STARTUP defaultValue:[GCAppGlobal healthStatsVersion]];
        case gcModernSettingsToggleToDateLastActivity:
            return [[GCAppGlobal profile] configGetBool:CONFIG_TODATE_LAST_ACTIVITY defaultValue:true];
        case gcModernSettingsToggleIncludeData:
            return [GCAppGlobal configGetBool:CONFIG_BUG_INCLUDE_DATA defaultValue:true];
        case gcModernSettingsToggleInlineGraphs:
            return [GCAppGlobal configGetBool:CONFIG_STATS_INLINE_GRAPHS defaultValue:true];
        case gcModernSettingsToggleLapOverlay:
            return [GCAppGlobal configGetBool:CONFIG_GRAPH_LAP_OVERLAY defaultValue:true];
        case gcModernSettingsToggleFastMap:
            return [GCAppGlobal configGetBool:CONFIG_FASTER_MAPS defaultValue:true];
        case gcModernSettingsToggleContinueOnError:
            return [GCAppGlobal configGetBool:CONFIG_CONTINUE_ON_ERROR defaultValue:false];
        case gcModernSettingsToggleDerived:
            return [[GCAppGlobal profile] configGetBool:CONFIG_ENABLE_DERIVED defaultValue:[GCAppGlobal connectStatsVersion]];
        case gcModernSettingsToggleModernUI:
            return GCModernUI.isEnabled;
        case gcModernSettingsToggleDebugMode:
            return [[GCAppGlobal configGetString:CONFIG_ENABLE_DEBUG defaultValue:CONFIG_ENABLE_DEBUG_OFF] isEqualToString:CONFIG_ENABLE_DEBUG_ON];
        case gcModernSettingsToggleFilterBadValues:
            return [GCAppGlobal configGetBool:CONFIG_FILTER_BAD_VALUES defaultValue:YES];
        case gcModernSettingsToggleFilterBadAccel:
            return [GCAppGlobal configGetBool:CONFIG_FILTER_BAD_ACCEL defaultValue:YES];
        case gcModernSettingsToggleFilterAdjustLap:
            return [GCAppGlobal configGetBool:CONFIG_FILTER_ADJUST_FOR_LAP defaultValue:NO];
        case gcModernSettingsToggleNightRows:
            return [GCAppGlobal configGetBool:CONFIG_LIST_NIGHT_ROWS defaultValue:YES];
    }
    return false;
}

+(void)set:(gcModernSettingsToggle)toggle on:(BOOL)on{
    switch (toggle) {
        case gcModernSettingsToggleRefreshOnStartup:
            [[GCAppGlobal profile] configSet:CONFIG_REFRESH_STARTUP boolVal:on];
            break;
        case gcModernSettingsToggleToDateLastActivity:
            [[GCAppGlobal profile] configSet:CONFIG_TODATE_LAST_ACTIVITY boolVal:on];
            break;
        case gcModernSettingsToggleIncludeData:
            [GCAppGlobal configSet:CONFIG_BUG_INCLUDE_DATA boolVal:on];
            break;
        case gcModernSettingsToggleInlineGraphs:
            [GCAppGlobal configSet:CONFIG_STATS_INLINE_GRAPHS boolVal:on];
            break;
        case gcModernSettingsToggleLapOverlay:
            [GCAppGlobal configSet:CONFIG_GRAPH_LAP_OVERLAY boolVal:on];
            break;
        case gcModernSettingsToggleFastMap:
            [GCAppGlobal configSet:CONFIG_FASTER_MAPS boolVal:on];
            break;
        case gcModernSettingsToggleContinueOnError:
            [GCAppGlobal configSet:CONFIG_CONTINUE_ON_ERROR boolVal:on];
            break;
        case gcModernSettingsToggleDerived:
            [[GCAppGlobal profile] configSet:CONFIG_ENABLE_DERIVED boolVal:on];
            break;
        case gcModernSettingsToggleModernUI:
            // saveSettings posts kNotifySettingsChange; the tab bar swaps the screens.
            GCModernUI.isEnabled = on;
            if (!on) {
                // The modern list owned the organizer filter; the legacy list starts with
                // an empty search, so stats "use filter" must not keep the old one.
                [[GCAppGlobal organizer] clearFilter];
            }
            break;
        case gcModernSettingsToggleDebugMode:
            RZLog(RZLogInfo, @"Turning %@ debug", on ? @"ON" : @"OFF");
            [GCAppGlobal configSet:CONFIG_ENABLE_DEBUG stringVal:on ? CONFIG_ENABLE_DEBUG_ON : CONFIG_ENABLE_DEBUG_OFF];
            break;
        case gcModernSettingsToggleFilterBadValues:
            [GCAppGlobal configSet:CONFIG_FILTER_BAD_VALUES boolVal:on];
            break;
        case gcModernSettingsToggleFilterBadAccel:
            [GCAppGlobal configSet:CONFIG_FILTER_BAD_ACCEL boolVal:on];
            break;
        case gcModernSettingsToggleFilterAdjustLap:
            [GCAppGlobal configSet:CONFIG_FILTER_ADJUST_FOR_LAP boolVal:on];
            break;
        case gcModernSettingsToggleNightRows:
            [GCAppGlobal configSet:CONFIG_LIST_NIGHT_ROWS boolVal:on];
            break;
    }
    [GCAppGlobal saveSettings];
}

#pragma mark - Status

+(NSString*)servicesStatus{
    NSMutableArray * statuses = [NSMutableArray arrayWithCapacity:3];
    for (NSNumber * service in @[ @(gcServiceConnectStats), @(gcServiceGarmin), @(gcServiceStrava) ]) {
        NSString * status = [[GCService service:(gcService)service.integerValue] statusDescription];
        if (status.length > 0) {
            [statuses addObject:status];
        }
    }
    return [statuses componentsJoinedByString:@", "];
}

+(NSString*)currentProfileName{
    return [[GCAppGlobal profile] currentProfileName] ?: @"";
}

+(NSInteger)countOfProfiles{
    return (NSInteger)[[GCAppGlobal profile] countOfProfiles];
}

+(NSInteger)countOfBlogMessages{
    return (NSInteger)[GCAppGlobal recentRemoteMessages].count;
}

+(NSString*)latestBlogMessage{
    NSString * desc = [GCAppGlobal recentRemoteMessages].lastObject[@"description"];
    return [desc isKindOfClass:[NSString class]] ? desc : nil;
}

+(NSURL*)openBlogMessages{
    NSURL * url = [NSURL URLWithString:@"https://ro-z.net"];
    NSArray * messages = [GCAppGlobal recentRemoteMessages];
    if( messages.count > 0){
        NSDictionary * latest = messages.lastObject;
        if( [latest isKindOfClass:[NSDictionary class]] ){
            if( [latest[@"url"] isKindOfClass:[NSString class]]){
                url = [NSURL URLWithString:latest[@"url"]] ?: url;
            }
            if( [latest[@"status_id"] isKindOfClass:[NSNumber class]]){
                RZLog(RZLogInfo, @"Blog message %@ with URL: %@", latest[@"status_id"], latest[@"url"]);
            }
        }
        [GCAppGlobal recentRemoteMessagesReceived];
    }
    return url;
}

+(NSString*)versionText{
    return [NSString stringWithFormat:@"%@ %@", NSLocalizedString(@"ui.settings.version", @"Settings"),
            [NSBundle mainBundle].infoDictionary[@"CFBundleShortVersionString"]];
}

+(NSString*)buildText{
    return @(__DATE__);
}

+(BOOL)isFullVersion{
    return [GCAppGlobal connectStatsVersion];
}

+(BOOL)hasDiagnostics{
    return RZLogCheckStatus().exists;
}

+(BOOL)hasErrorFiles{
    return [GCActivitiesCacheManagement errorFiles].count > 0;
}

#pragma mark - Profiles

+(NSArray<NSString*>*)profileNames{
    GCAppProfiles * profile = [GCAppGlobal profile];
    NSMutableArray * rv = [NSMutableArray arrayWithCapacity:profile.countOfProfiles];
    for (NSUInteger idx = 0; idx < profile.countOfProfiles; idx++) {
        [rv addObject:[profile profileNameForIdx:idx] ?: @""];
    }
    return rv;
}

+(NSArray<NSNumber*>*)profileActivityCounts{
    GCAppProfiles * profile = [GCAppGlobal profile];
    NSMutableArray * rv = [NSMutableArray arrayWithCapacity:profile.countOfProfiles];
    for (NSUInteger idx = 0; idx < profile.countOfProfiles; idx++) {
        [rv addObject:@([profile activitiesCountForIdx:idx])];
    }
    return rv;
}

+(NSInteger)currentProfileIndex{
    return (NSInteger)[GCAppGlobal profile].currentProfile;
}

+(void)addOrSelectProfile:(NSString*)name{
    if (name.length == 0) {
        return;
    }
    [GCAppGlobal addOrSelectProfile:name];
}

+(BOOL)renameCurrentProfile:(NSString*)name{
    if (name.length == 0) {
        return false;
    }
    BOOL success = [[GCAppGlobal profile] setProfileName:name];
    if (success) {
        [GCAppGlobal saveSettings];
    }
    return success;
}

+(void)deleteCurrentProfile{
    [[GCAppGlobal profile] deleteProfile:[[GCAppGlobal profile] currentProfileName]];
    [GCAppGlobal saveSettings];
}

+(NSInteger)countOfRecentActivitiesToDelete{
    return (NSInteger)[GCAppGlobal organizer].currentActivityIndex + 1;
}

+(void)deleteRecentActivities{
    [[GCAppGlobal organizer] deleteActivityUpToIndex:[GCAppGlobal organizer].currentActivityIndex];
}

+(void)deleteAllActivities{
    [[GCAppGlobal organizer] deleteAllActivities];
}

+(void)computeBestForOlderActivities{
    [[GCAppGlobal web] derivedComputations:16];
    [GCAppGlobal beginRefreshing];
}

+(void)downloadMissingDetails{
    [[GCAppGlobal web] downloadMissingActivityDetails:30];
}

#pragma mark - Health zones

+(NSArray<NSString*>*)zoneSourceKeys{
    return [[GCAppGlobal health] availableZoneCalculatorsSources] ?: @[];
}

+(NSString*)zoneSourceDescription:(NSString*)sourceKey{
    return [GCHealthZone zoneSourceDescription:[GCHealthZone zoneSourceFromKey:sourceKey]] ?: sourceKey;
}

+(NSString*)preferredZoneSourceKey{
    return [[GCAppGlobal health] preferredSourceKey] ?: @"auto";
}

+(void)setPreferredZoneSourceKey:(NSString*)sourceKey{
    [[GCAppGlobal health] setPreferredSourceKey:sourceKey];
    [GCAppGlobal saveSettings];
}

+(NSArray<GCHealthZoneCalculator*>*)zoneCalculatorsForSourceKey:(NSString*)sourceKey{
    return [[GCAppGlobal health] availableZoneCalculatorsForSource:[GCHealthZone zoneSourceFromKey:sourceKey]] ?: @[];
}

+(NSString*)zoneCalculatorTitle:(GCHealthZoneCalculator*)calc{
    NSString * desc = calc.field.displayName;
    if (desc==nil && calc.field.fieldFlag == gcFieldFlagPower) {
        desc = NSLocalizedString(@"Power", @"Health View Controller");
    }
    GCActivityType * type = [GCActivityType activityTypeForKey:calc.activityType];
    NSString * typeName = type.displayName ?: calc.activityType;
    return typeName.length > 0 ? [NSString stringWithFormat:@"%@ · %@", desc ?: @"", typeName] : (desc ?: @"");
}

+(NSString*)zoneCalculatorSummary:(GCHealthZoneCalculator*)calc{
    NSMutableArray * z = [NSMutableArray arrayWithCapacity:(calc.zones).count];
    BOOL first = true;
    for (GCHealthZone * zone in calc.zones) {
        [z addObject:first ? [zone ceilingLabel] : [zone ceilingLabelNoUnits]];
        first = false;
    }
    return [z componentsJoinedByString:@", "];
}

+(BOOL)isZoneCalculatorInUse:(GCHealthZoneCalculator*)calculator{
    return [[GCAppGlobal health] zoneCalculatorForField:calculator.field] == calculator;
}

+(GCHealthZoneCalculator*)manualZoneCalculatorFrom:(GCHealthZoneCalculator*)calculator{
    return [[GCAppGlobal health] editableCopyOfZoneCalculator:calculator] ?: [GCHealthZoneCalculator manualZoneCalculatorFrom:calculator];
}

+(void)saveManualZoneCalculator:(GCHealthZoneCalculator*)calculator{
    if (calculator.key) {
        [[GCAppGlobal health] saveManualZoneCalculator:calculator];
        [GCAppGlobal saveSettings];
    }
}

+(BOOL)hasManualZones:(GCHealthZoneCalculator*)calculator{
    return [[GCAppGlobal health] zoneCalculatorForField:calculator.field andSource:gcHealthZoneSourceManual] != nil;
}

+(NSString*)sourceWithoutManualZones:(GCHealthZoneCalculator*)calculator{
    GCHealthZoneCalculator * other = [[GCAppGlobal health] zoneCalculatorWithoutManualForField:calculator.field];
    return other ? [GCHealthZone zoneSourceDescription:other.source] : nil;
}

+(void)removeManualZones:(GCHealthZoneCalculator*)calculator{
    [[GCAppGlobal health] removeManualZonesForField:calculator.field];
    [GCAppGlobal saveSettings];
}

+(void)refreshZones{
    [[GCAppGlobal health] forceZoneRefresh];
    [[GCAppGlobal web] servicesSearchRecentActivities];
}

#pragma mark - Debug actions

+(NSArray<NSString*>*)debugActionNames{
    GCDebugActionsTableViewController * actions = RZReturnAutorelease([[GCDebugActionsTableViewController alloc] initWithStyle:UITableViewStylePlain]);
    return [[actions listActions] sortedArrayUsingSelector:@selector(compare:)];
}

+(NSString*)debugActionTitle:(NSString*)name{
    return [name fromCamelCaseToSeparatedByString:@" "];
}

+(void)runDebugAction:(NSString*)name{
    // performSelector:afterDelay: retains the controller until the action has run.
    GCDebugActionsTableViewController * actions = RZReturnAutorelease([[GCDebugActionsTableViewController alloc] initWithStyle:UITableViewStylePlain]);
    // Only the listed actions: the name becomes a selector.
    if (![[actions listActions] containsObject:name]) {
        RZLog(RZLogWarning, @"Unknown debug action %@", name);
        return;
    }
    [actions runAction:name];
}

#pragma mark - Bug report

+(UIViewController*)bugReportControllerIncludingErrorFiles:(BOOL)includeErrors{
    GCSettingsBugReportViewController * bug = RZReturnAutorelease([[GCSettingsBugReportViewController alloc] initWithNibName:nil bundle:nil]);
    bug.includeErrorFiles = includeErrors;
    if ([GCAppGlobal configGetBool:CONFIG_BUG_INCLUDE_DATA defaultValue:true]) {
        bug.includeErrorFiles=true;
        bug.includeActivityFiles=true;
    }
    return bug;
}

@end
