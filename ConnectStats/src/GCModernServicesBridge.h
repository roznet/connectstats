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

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// An account the services screen signs in and out of.
typedef NS_ENUM(NSInteger, gcModernServicesAccount) {
    gcModernServicesAccountConnectStats,
    gcModernServicesAccountStrava,
};

/// One on/off setting of the services screen.
typedef NS_ENUM(NSInteger, gcModernServicesToggle) {
    gcModernServicesToggleGarminDownload,
    gcModernServicesToggleStravaDownload,
    gcModernServicesToggleHealthKitEnable,
    gcModernServicesToggleHealthKitDaily,
    gcModernServicesToggleHealthKitWorkout,
    gcModernServicesToggleDownloadDetails,
    gcModernServicesToggleDuplicateImport,
    gcModernServicesToggleDuplicateLoad,
};

/// One choice of the services screen.
typedef NS_ENUM(NSInteger, gcModernServicesChoice) {
    gcModernServicesChoiceGarminSource,
    gcModernServicesChoiceNotifications,
    gcModernServicesChoiceConnectStatsConfig,
    gcModernServicesChoiceDebugKey,
};

/// The modern services screen's access to the services settings and accounts
/// (`designs/ui-modernization.md` §5.5). Every read, write and sign in or out is the call
/// `GCSettingsServicesViewController` makes, unchanged: the screen only rebuilds the UI.
@interface GCModernServicesBridge : NSObject

// Which rows to show.
+(BOOL)showsDebugRows;
+(BOOL)hasDebugKeys;
+(BOOL)showsGarminCredentials;
+(BOOL)showsConnectStatsAccount;
+(BOOL)showsHealthKit;
+(BOOL)healthKitSupported;
/// The Garmin source can be chosen only while Garmin download is on.
+(BOOL)garminSourceEditable;

// Status lines ("Connected Successfully", "Tap to setup", ...).
+(NSString*)garminStatus;
+(NSString*)stravaStatus;
+(NSString*)healthKitStatus;

+(BOOL)isOn:(gcModernServicesToggle)toggle NS_SWIFT_NAME(isOn(_:));
+(void)set:(gcModernServicesToggle)toggle on:(BOOL)on NS_SWIFT_NAME(set(_:on:));
/// A short explanation under a toggle for its current value, or nil.
+(nullable NSString*)detailFor:(gcModernServicesToggle)toggle NS_SWIFT_NAME(detail(for:));

+(NSArray<NSString*>*)choicesFor:(gcModernServicesChoice)choice NS_SWIFT_NAME(choices(for:));
+(NSInteger)selectedIndexFor:(gcModernServicesChoice)choice NS_SWIFT_NAME(selectedIndex(for:));
/// The text for the current value, as the legacy screen shows it.
+(NSString*)selectedTextFor:(gcModernServicesChoice)choice NS_SWIFT_NAME(selectedText(for:));
+(void)select:(NSInteger)index for:(gcModernServicesChoice)choice NS_SWIFT_NAME(select(_:for:));

// Accounts.
+(BOOL)isSignedIn:(gcModernServicesAccount)account NS_SWIFT_NAME(isSignedIn(_:));
/// ConnectStats only: Garmin direct is on and its credentials are missing.
+(BOOL)needsGarminCredentials;
+(NSString*)accountTitle:(gcModernServicesAccount)account NS_SWIFT_NAME(accountTitle(_:));
+(NSString*)accountSubtitle:(gcModernServicesAccount)account NS_SWIFT_NAME(accountSubtitle(_:));
+(NSString*)accountDisplayName:(gcModernServicesAccount)account NS_SWIFT_NAME(accountDisplayName(_:));
/// Starts a sign in (the legacy tap on a signed out account).
+(void)signIn:(gcModernServicesAccount)account NS_SWIFT_NAME(signIn(_:));
/// Signs out, after the screen's confirmation.
+(void)signOut:(gcModernServicesAccount)account NS_SWIFT_NAME(signOut(_:));

/// ConnectStats only: signed in, but Garmin shares no past activities until the user allows it.
+(BOOL)needsHistoryPermission;
/// Starts a new Garmin login, where historical data can be allowed.
+(void)allowHistoricalData;

// Garmin direct credentials.
+(NSString*)garminLoginName;
+(NSString*)garminPassword;
/// Saves what changed and logs in when anything did.
+(void)setGarminLoginName:(NSString*)name password:(NSString*)password NS_SWIFT_NAME(setGarminLogin(name:password:));

// HealthKit source.
+(NSArray<NSString*>*)healthKitSourceIds;
+(NSString*)healthKitSourceName:(NSString*)sourceId NS_SWIFT_NAME(healthKitSourceName(_:));
+(NSString*)currentHealthKitSourceId;
/// The current source's name, "Not Set", or "Analysing" while the sources load.
+(NSString*)healthKitSourceText;
+(void)selectHealthKitSource:(NSString*)sourceId NS_SWIFT_NAME(selectHealthKitSource(_:));

/// Downloads the full history again from every signed in service.
+(void)forceReloadOldActivities;
+(NSURL*)helpURL;

@end

NS_ASSUME_NONNULL_END
