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

// Legacy screens, pushed until they are rewritten.
+(UIViewController*)servicesController;
+(UIViewController*)profilesController;
+(UIViewController*)healthController;
+(UIViewController*)helpController;
+(UIViewController*)logController;
+(UIViewController*)debugActionsController;
+(UIViewController*)bugReportControllerIncludingErrorFiles:(BOOL)includeErrors NS_SWIFT_NAME(bugReportController(includingErrorFiles:));

@end

NS_ASSUME_NONNULL_END
