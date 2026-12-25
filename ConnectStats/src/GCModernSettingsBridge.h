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

#import <UIKit/UIKit.h>

@class GCHealthZoneCalculator;

NS_ASSUME_NONNULL_BEGIN

/// One choice setting (units, first day of week, ...): its labels and the selected index.
typedef NS_ENUM(NSInteger, gcModernSettingsChoice) {
    gcModernSettingsChoiceUnits,
    gcModernSettingsChoiceFirstDay,
    gcModernSettingsChoicePeriod,
    gcModernSettingsChoiceStride,
    gcModernSettingsChoiceLanguage,
    gcModernSettingsChoiceLaps,
    gcModernSettingsChoiceMinRunSpeed,
    gcModernSettingsChoiceMinSwimSpeed,
    gcModernSettingsChoiceMaxPower,
};

/// One on/off setting of the main settings screen.
typedef NS_ENUM(NSInteger, gcModernSettingsToggle) {
    gcModernSettingsToggleRefreshOnStartup,
    gcModernSettingsToggleToDateLastActivity,
    gcModernSettingsToggleIncludeData,
    gcModernSettingsToggleInlineGraphs,
    gcModernSettingsToggleLapOverlay,
    gcModernSettingsToggleFastMap,
    gcModernSettingsToggleContinueOnError,
    gcModernSettingsToggleDerived,
    gcModernSettingsToggleModernUI,
    gcModernSettingsToggleDebugMode,
    gcModernSettingsToggleFilterBadValues,
    gcModernSettingsToggleFilterBadAccel,
    gcModernSettingsToggleFilterAdjustLap,
    gcModernSettingsToggleNightRows,
};

/// The modern settings screen's access to the settings (`designs/ui-modernization.md` §5.5).
/// Every read and write, with its side effects (unit system, calendar, field cache), is the
/// one `GCSettingsViewController` does, so the two screens can never disagree.
@interface GCModernSettingsBridge : NSObject

+(NSArray<NSString*>*)choicesFor:(gcModernSettingsChoice)choice NS_SWIFT_NAME(choices(for:));
+(NSInteger)selectedIndexFor:(gcModernSettingsChoice)choice NS_SWIFT_NAME(selectedIndex(for:));
+(void)select:(NSInteger)index for:(gcModernSettingsChoice)choice NS_SWIFT_NAME(select(_:for:));

+(BOOL)isOn:(gcModernSettingsToggle)toggle NS_SWIFT_NAME(isOn(_:));
+(void)set:(gcModernSettingsToggle)toggle on:(BOOL)on NS_SWIFT_NAME(set(_:on:));

/// "ConnectStats: user, Strava: user", the services' status, or empty.
+(NSString*)servicesStatus;
+(NSString*)currentProfileName;
+(NSInteger)countOfProfiles;
/// Blog messages not read yet, and the latest one's text.
+(NSInteger)countOfBlogMessages;
+(nullable NSString*)latestBlogMessage;
/// The latest message's link (or the blog), and marks the messages read.
+(NSURL*)openBlogMessages;
+(NSString*)versionText;
+(NSString*)buildText;

/// Full settings (ConnectStats) or the reduced set.
+(BOOL)isFullVersion;
+(BOOL)hasDiagnostics;
+(BOOL)hasErrorFiles;

// Profiles (same calls as GCSettingsProfilesViewController).
+(NSArray<NSString*>*)profileNames;
+(NSArray<NSNumber*>*)profileActivityCounts;
+(NSInteger)currentProfileIndex;
/// Switches to the profile, or creates it when the name is new.
+(void)addOrSelectProfile:(NSString*)name NS_SWIFT_NAME(addOrSelectProfile(_:));
/// False when the name is taken.
+(BOOL)renameCurrentProfile:(NSString*)name NS_SWIFT_NAME(renameCurrentProfile(_:));
+(void)deleteCurrentProfile;
/// Activities from the most recent to the current one (`currentActivityIndex + 1`).
+(NSInteger)countOfRecentActivitiesToDelete;
+(void)deleteRecentActivities;
+(void)deleteAllActivities;
+(void)computeBestForOlderActivities;
+(void)downloadMissingDetails;

// Health zones (same calls as GCHealthViewController).
+(NSArray<NSString*>*)zoneSourceKeys;
+(NSString*)zoneSourceDescription:(NSString*)sourceKey NS_SWIFT_NAME(zoneSourceDescription(_:));
+(NSString*)preferredZoneSourceKey;
+(void)setPreferredZoneSourceKey:(NSString*)sourceKey NS_SWIFT_NAME(setPreferredZoneSourceKey(_:));
+(NSArray<GCHealthZoneCalculator*>*)zoneCalculatorsForSourceKey:(NSString*)sourceKey NS_SWIFT_NAME(zoneCalculators(forSourceKey:));
/// The field name ("Power" when the field has none) and the zone ceilings.
+(NSString*)zoneCalculatorTitle:(GCHealthZoneCalculator*)calculator NS_SWIFT_NAME(zoneCalculatorTitle(_:));
+(NSString*)zoneCalculatorSummary:(GCHealthZoneCalculator*)calculator NS_SWIFT_NAME(zoneCalculatorSummary(_:));
/// These zones are the ones their field uses.
+(BOOL)isZoneCalculatorInUse:(GCHealthZoneCalculator*)calculator NS_SWIFT_NAME(isZoneCalculatorInUse(_:));
/// The copy to edit, of the field's manual zones if there are some.
+(GCHealthZoneCalculator*)manualZoneCalculatorFrom:(GCHealthZoneCalculator*)calculator NS_SWIFT_NAME(manualZoneCalculator(from:));
/// The field has an edit that can be removed.
+(BOOL)hasManualZones:(GCHealthZoneCalculator*)calculator NS_SWIFT_NAME(hasManualZones(_:));
/// Name of the source the field goes back to without its edit, nil if it has no other zones.
+(nullable NSString*)sourceWithoutManualZones:(GCHealthZoneCalculator*)calculator NS_SWIFT_NAME(sourceWithoutManualZones(_:));
+(void)removeManualZones:(GCHealthZoneCalculator*)calculator NS_SWIFT_NAME(removeManualZones(_:));
/// Saves edited zones as the manual zones of their field.
+(void)saveManualZoneCalculator:(GCHealthZoneCalculator*)calculator NS_SWIFT_NAME(saveManualZoneCalculator(_:));
+(void)refreshZones;

// Debug actions (GCDebugActionsTableViewController's action methods).
+(NSArray<NSString*>*)debugActionNames;
+(NSString*)debugActionTitle:(NSString*)name NS_SWIFT_NAME(debugActionTitle(_:));
+(void)runDebugAction:(NSString*)name NS_SWIFT_NAME(runDebugAction(_:));

// The bug report form is a web page: the legacy controller that hosts it is kept.
+(UIViewController*)bugReportControllerIncludingErrorFiles:(BOOL)includeErrors NS_SWIFT_NAME(bugReportController(includingErrorFiles:));

@end

NS_ASSUME_NONNULL_END
