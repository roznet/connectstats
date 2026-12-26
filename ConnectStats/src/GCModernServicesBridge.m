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

#import "GCModernServicesBridge.h"
#import "GCAppGlobal.h"
#import "GCAppConstants.h"
#import "GCAppProfiles.h"
#import "GCViewConfig.h"
#import "GCService.h"
#import "GCWebUrl.h"
#import "GCWebConnect+Requests.h"
#import "GCActivitiesOrganizer.h"
#import "GCHealthKitRequest.h"
#import "GCHealthKitSourcesRequest.h"
#import "GCDebugServiceKeys.h"
#import "GCConnectStatsRequest.h"
#import "GCGarminRequest.h"
#import "ConnectStats-Swift.h"

@implementation GCModernServicesBridge

#pragma mark - Rows

+(BOOL)showsDebugRows{
    return [[GCAppGlobal configGetString:CONFIG_ENABLE_DEBUG defaultValue:CONFIG_ENABLE_DEBUG_OFF] isEqualToString:CONFIG_ENABLE_DEBUG_ON];
}

+(BOOL)hasDebugKeys{
    return [GCDebugServiceKeys serviceKeys].hasDebugKeys;
}

+(BOOL)showsGarminCredentials{
    return ![GCGarminReqBase killSwitchTriggered] && [[GCAppGlobal profile] serviceEnabled:gcServiceGarmin];
}

+(BOOL)showsConnectStatsAccount{
    return [[GCAppGlobal profile] serviceEnabled:gcServiceConnectStats];
}

+(BOOL)showsHealthKit{
    return [GCAppGlobal healthKitStore] != nil;
}

+(BOOL)healthKitSupported{
    return [GCHealthKitRequest isSupported];
}

#pragma mark - Status

+(NSString*)statusForService:(gcService)service{
    NSString * rv = NSLocalizedString(@"Tap to setup", @"Service Status");
    if ([[GCAppGlobal profile] serviceEnabled:service]) {
        if ([[GCAppGlobal profile] serviceSuccess:service]) {
            rv = NSLocalizedString(@"Connected Successfully", @"Service status");
        }else if ([[GCAppGlobal profile] serviceIncomplete:service]){
            rv = NSLocalizedString(@"Needs More Inputs", @"Service status");
        }else{
            rv = NSLocalizedString(@"Enabled", @"Service status");
        }
    }
    return rv;
}

+(NSString*)garminStatus{
    return [self statusForService:gcServiceConnectStats];
}

+(NSString*)stravaStatus{
    return [self statusForService:gcServiceStrava];
}

+(NSString*)healthKitStatus{
    return [self statusForService:gcServiceHealthKit];
}

#pragma mark - Toggles

+(NSString*)configKeyFor:(gcModernServicesToggle)toggle{
    switch (toggle) {
        case gcModernServicesToggleStravaDownload:   return CONFIG_STRAVA_ENABLE;
        case gcModernServicesToggleHealthKitEnable:  return CONFIG_HEALTHKIT_ENABLE;
        case gcModernServicesToggleHealthKitDaily:   return CONFIG_HEALTHKIT_DAILY;
        case gcModernServicesToggleHealthKitWorkout: return CONFIG_HEALTHKIT_WORKOUT;
        case gcModernServicesToggleDownloadDetails:  return CONFIG_WIFI_DOWNLOAD_DETAILS;
        case gcModernServicesToggleGarminDownload:   return CONFIG_CONNECTSTATS_ENABLE;
    }
    return @"";
}

+(BOOL)defaultFor:(gcModernServicesToggle)toggle{
    switch (toggle) {
        case gcModernServicesToggleHealthKitEnable:
        case gcModernServicesToggleHealthKitDaily:
        case gcModernServicesToggleHealthKitWorkout:
            return [GCAppGlobal healthStatsVersion];
        default:
            return false;
    }
}

+(BOOL)isOn:(gcModernServicesToggle)toggle{
    return [[GCAppGlobal profile] configGetBool:[self configKeyFor:toggle] defaultValue:[self defaultFor:toggle]];
}

+(void)set:(gcModernServicesToggle)toggle on:(BOOL)on{
    if( toggle == gcModernServicesToggleGarminDownload ){
        [self setGarminDownload:on];
        return;
    }
    // The legacy screen toggles; only act when the value changes, so a repeated set is harmless.
    if( [self isOn:toggle] == on ){
        return;
    }
    [[GCAppGlobal profile] configToggleBool:[self configKeyFor:toggle]];
    switch (toggle) {
        case gcModernServicesToggleStravaDownload:
            RZLog(RZLogInfo, @"Strava: %@", on ? @"Enabled" : @"Disabled");
            [GCAppGlobal saveSettings];
            if ([[GCAppGlobal profile] configGetBool:CONFIG_STRAVA_ENABLE defaultValue:NO] &&
                ![[GCAppGlobal profile] serviceSuccess:gcServiceStrava]) {
                // user just turned Strava on: start the sign in now (sync never prompts on its own)
                [GCStravaRequestBase requestSignIn];
                [GCAppGlobal searchRecentActivities];
            }
            return;
        case gcModernServicesToggleHealthKitEnable:
            if( on ){
                [[GCAppGlobal web] addRequest:[GCHealthKitSourcesRequest request]];
            }
            RZLog(RZLogInfo, @"Healthkit: %@", on ? @"Enabled" : @"Disabled");
            break;
        case gcModernServicesToggleHealthKitWorkout:
            RZLog(RZLogInfo, @"Healthkit: Workout %@", on ? @"Enabled" : @"Disabled");
            break;
        case gcModernServicesToggleHealthKitDaily:
            RZLog(RZLogInfo, @"Healthkit: Daily %@", on ? @"Enabled" : @"Disabled");
            break;
        default:
            break;
    }
    [GCAppGlobal saveSettings];
}

+(void)setGarminDownload:(BOOL)on{
    [GCViewConfig setGarminDownloadSource:on ? gcGarminDownloadSourceConnectStats : gcGarminDownloadSourceEnd];
    RZLog(RZLogInfo, @"Garmin: %@", on ? @"Enabled" : @"Disabled");
    [GCAppGlobal saveSettings];
}

+(NSString*)detailFor:(gcModernServicesToggle)toggle{
    BOOL on = [self isOn:toggle];
    switch (toggle) {
        case gcModernServicesToggleHealthKitDaily:
            return on ? NSLocalizedString(@"Use full daily details",@"Include Daily Steps")
                      : NSLocalizedString(@"Only use weight information",@"Include Daily Steps");
        case gcModernServicesToggleDownloadDetails:
            return on ? NSLocalizedString(@"Download additional activities details", @"Other Service")
                      : NSLocalizedString(@"Download details only as required", @"Other Service");
        default:
            return nil;
    }
}

#pragma mark - Choices

+(NSArray<NSString*>*)choicesFor:(gcModernServicesChoice)choice{
    switch (choice) {
        case gcModernServicesChoiceNotifications:       return [GCViewConfig validChoicesForConnectStatsNotificationType];
        case gcModernServicesChoiceConnectStatsConfig:  return [GCViewConfig validChoicesForConnectStatsConfig];
        case gcModernServicesChoiceDebugKey:            return [GCDebugServiceKeys serviceKeys].displayAvailableKeys ?: @[];
    }
    return @[];
}

+(NSInteger)selectedIndexFor:(gcModernServicesChoice)choice{
    switch (choice) {
        case gcModernServicesChoiceNotifications:
            return [GCAppGlobal profile].pushNotificationType;
        case gcModernServicesChoiceConnectStatsConfig:
            return [GCAppGlobal webConnectsStatsConfig];
        case gcModernServicesChoiceDebugKey:
        {
            NSArray<NSString*>*display = [GCDebugServiceKeys serviceKeys].displayAvailableKeys;
            NSUInteger index = 0;
            NSUInteger current_token_id = [[GCAppGlobal profile] configGetInt:CONFIG_CONNECTSTATS_TOKEN_ID defaultValue:0];
            for (NSString * one in display) {
                if( one.integerValue == current_token_id){
                    break;
                }
                index++;
            }
            return index < display.count ? index : 0;
        }
    }
    return 0;
}

+(NSString*)selectedTextFor:(gcModernServicesChoice)choice{
    switch (choice) {
        case gcModernServicesChoiceDebugKey:
        {
            NSUInteger userId = [[GCAppGlobal profile] configGetInt:CONFIG_CONNECTSTATS_USER_ID defaultValue:0];
            NSUInteger tokenId = [[GCAppGlobal profile] configGetInt:CONFIG_CONNECTSTATS_TOKEN_ID defaultValue:0];
            return [NSString stringWithFormat:@"token_id=%lu user_id=%lu", (unsigned long)tokenId, (unsigned long)userId];
        }
        case gcModernServicesChoiceNotifications:
        case gcModernServicesChoiceConnectStatsConfig:
        {
            NSArray<NSString*>*choices = [self choicesFor:choice];
            NSInteger index = [self selectedIndexFor:choice];
            if( index >= 0 && index < (NSInteger)choices.count ){
                return choices[index];
            }
            return NSLocalizedString(@"Unknown",@"Login Method");
        }
    }
    return @"";
}

+(void)select:(NSInteger)index for:(gcModernServicesChoice)choice{
    if( index < 0 || index >= (NSInteger)[self choicesFor:choice].count ){
        return;
    }
    switch (choice) {
        case gcModernServicesChoiceNotifications:
        {
            [[GCAppGlobal profile] setPushNotificationType:index];
            RZLog(RZLogInfo, @"ConnectStats: Changed Notification to %@ : %@", @(index), [self choicesFor:choice][index]);
            [GCAppGlobal saveSettings];
            if( [GCAppGlobal profile].pushNotificationEnabled){
                [GCConnectStatsRequestRegisterNotifications registerWithPrompt:YES];
            }else{
                // tell the server now, not at the next sync
                [[GCAppGlobal web] addRequest:RZReturnAutorelease([[GCConnectStatsRequestRegisterNotifications alloc] init])];
            }
            break;
        }
        case gcModernServicesChoiceConnectStatsConfig:
            [[GCAppGlobal profile] configSet:CONFIG_CONNECTSTATS_CONFIG intVal:index];
            [GCAppGlobal saveSettings];
            break;
        case gcModernServicesChoiceDebugKey:
        {
            GCDebugServiceKeys * debugKeys = [GCDebugServiceKeys serviceKeys];
            NSArray * available = debugKeys.availableTokenIds;
            if( index < (NSInteger)available.count ){
                [debugKeys useKeyForTokenId:available[index]];
            }
            break;
        }
    }
}

#pragma mark - Accounts

+(gcService)serviceFor:(gcModernServicesAccount)account{
    return account == gcModernServicesAccountStrava ? gcServiceStrava : gcServiceConnectStats;
}

+(BOOL)isSignedIn:(gcModernServicesAccount)account{
    return [[GCAppGlobal profile] serviceSuccess:[self serviceFor:account]];
}

+(BOOL)needsGarminCredentials{
    return [[GCAppGlobal profile] serviceEnabled:gcServiceGarmin] && [[GCAppGlobal profile] serviceIncomplete:gcServiceGarmin];
}

+(NSString*)accountDisplayName:(gcModernServicesAccount)account{
    return [GCService service:[self serviceFor:account]].displayName;
}

+(NSString*)accountTitle:(gcModernServicesAccount)account{
    if( account == gcModernServicesAccountConnectStats && [self needsGarminCredentials] ){
        return NSLocalizedString(@"Please enter credentials above", @"service");
    }
    GCService * service = [GCService service:[self serviceFor:account]];
    if( [[GCAppGlobal profile] serviceSuccess:service.service] ){
        return NSLocalizedString(@"Successfully Logged in - Tap to logout",@"Services");
    }
    if( [[GCAppGlobal organizer] serviceSummary][ service.displayName ] ){
        return NSLocalizedString(@"Previously Logged in - Tap to start again", @"Service" );
    }
    return NSLocalizedString(@"Never Logged in - Tap to start", @"Service" );
}

+(NSString*)accountSubtitle:(gcModernServicesAccount)account{
    if( account == gcModernServicesAccountConnectStats && [self needsGarminCredentials] ){
        return @"";
    }
    GCService * service = [GCService service:[self serviceFor:account]];
    GCService * secondary = account == gcModernServicesAccountConnectStats ? [GCService service:gcServiceGarmin] : nil;
    NSDictionary * summaryDict = [[GCAppGlobal organizer] serviceSummary];
    NSDictionary * details = summaryDict[ service.displayName ];
    if( details == nil ){
        return NSLocalizedString(@"No activities", @"Service Summary");
    }
    if( secondary != nil && summaryDict[ secondary.displayName ] ){
        NSDictionary * secondDetails = summaryDict[ secondary.displayName ];
        return [NSString stringWithFormat:NSLocalizedString(@"ui.services.account.count.two", @"Service Summary"), details[@"count"], secondDetails[@"count"], [details[@"latest"] dateShortFormat]];
    }
    return [NSString stringWithFormat:NSLocalizedString(@"ui.services.account.count", @"Service Summary"), details[@"count"], [details[@"latest"] dateShortFormat]];
}

// Same calls as -[GCSettingsServicesViewController toggleLoginLogout:reqClass:].
+(void)signIn:(gcModernServicesAccount)account{
    RZLog(RZLogInfo, @"Sign in to %@", [self accountDisplayName:account]);
    if( account == gcModernServicesAccountStrava ){
        [GCStravaRequestBase signout];
        [GCStravaRequestBase requestSignIn];
    }else{
        // A login may be left over: leaving it for a new one, maybe another user's, is a logout
        [GCConnectStatsRequest logoutWithCompletion:nil];
    }
    [GCAppGlobal searchRecentActivities];
}

+(void)signOut:(gcModernServicesAccount)account{
    RZLog(RZLogInfo, @"Log out of %@", [self accountDisplayName:account]);
    if( account == gcModernServicesAccountStrava ){
        [GCStravaRequestBase signout];
    }else{
        [GCConnectStatsRequest logoutWithCompletion:nil];
    }
}

+(BOOL)needsHistoryPermission{
    return [self isSignedIn:gcModernServicesAccountConnectStats] && [[GCAppGlobal profile] serviceNeedsHistoryPermission:gcServiceConnectStats];
}

+(void)allowHistoricalData{
    [GCConnectStatsRequest allowHistoricalData];
}

#pragma mark - Garmin credentials

+(NSString*)garminLoginName{
    return [[GCAppGlobal profile] currentLoginNameForService:gcServiceGarmin] ?: @"";
}

+(NSString*)garminPassword{
    return [[GCAppGlobal profile] currentPasswordForService:gcServiceGarmin] ?: @"";
}

+(void)setGarminLoginName:(NSString*)name password:(NSString*)password{
    BOOL changed = false;
    if( ![name isEqualToString:[self garminLoginName]] ){
        [[GCAppGlobal profile] configSet:PROFILE_NAME_PWD_SUCCESS boolVal:false];
        [[GCAppGlobal profile] setLoginName:name forService:gcServiceGarmin];
        RZLog(RZLogInfo, @"Garmin: Changed Username");
        changed = true;
    }
    if( ![password isEqualToString:[self garminPassword]] ){
        [[GCAppGlobal profile] configSet:PROFILE_NAME_PWD_SUCCESS boolVal:false];
        [[GCAppGlobal profile] setPassword:password forService:gcServiceGarmin];
        RZLog(RZLogInfo, @"Garmin: Changed Password");
        changed = true;
    }
    [GCAppGlobal saveSettings];
    if( changed && name.length > 0 && password.length > 0 ){
        [GCAppGlobal login];
    }
}

#pragma mark - HealthKit source

+(NSArray<NSString*>*)healthKitSourceIds{
    return [[GCAppGlobal profile] availableSources] ?: @[];
}

+(NSString*)healthKitSourceName:(NSString*)sourceId{
    return [[GCAppGlobal profile] sourceName:sourceId] ?: NSLocalizedString(@"ui.services.source.unknown", @"Source");
}

+(NSString*)currentHealthKitSourceId{
    return [[GCAppGlobal profile] currentSource] ?: @"";
}

+(NSString*)healthKitSourceText{
    NSString * source = [[GCAppGlobal profile] configGetString:PROFILE_CURRENT_SOURCE defaultValue:@""];
    if (source.length == 0) {
        if([[GCAppGlobal profile] configGetBool:CONFIG_HEALTHKIT_SOURCE_CHECKED defaultValue:false]){
            return NSLocalizedString(@"Not Set", @"Source");
        }
        return NSLocalizedString(@"Analysing, please wait...", @"Source");
    }
    return [[GCAppGlobal profile] sourceName:source] ?: NSLocalizedString(@"ui.services.source.unknown", @"Source");
}

+(void)selectHealthKitSource:(NSString*)sourceId{
    [[GCAppGlobal profile] setCurrentSource:sourceId];
    [GCAppGlobal saveSettings];
}

#pragma mark - Actions

+(void)forceReloadOldActivities{
    gcService services[] = { gcServiceConnectStats,gcServiceGarmin,gcServiceStrava,gcServiceHealthKit};
    size_t n = sizeof(services)/sizeof(gcService);
    for (size_t i=0; i<n; i++) {
        GCService * service = [GCService service:services[i]];
        if( [[GCAppGlobal profile] serviceSuccess:service.service]){
            RZLog(RZLogInfo,@"Force full download %@", service);
            [[GCAppGlobal profile] serviceAnchor:service.service set:kServiceNoAnchor];
            [[GCAppGlobal profile] serviceCompletedFull:service.service set:false];
        }
    }
    [GCAppGlobal saveSettings];
}

+(NSURL*)helpURL{
    return [NSURL URLWithString:@"https://ro-z.net/blog/connectstats/services-for-garmin-data"];
}

@end
