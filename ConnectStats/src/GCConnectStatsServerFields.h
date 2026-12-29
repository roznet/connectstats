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

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// What the fields of the ConnectStats server's answers mean. Compiled into ConnectStats and
/// FitFileExplorer, so that the phone and the Mac can't disagree: depends on nothing but GCFields.h
@interface GCConnectStatsServerFields : NSObject

/// Fields of an activity in a `search` answer (Garmin's activity summary): key to
/// `@[ field key, gcFieldFlag or @"", unit name ]`
+(NSDictionary<NSString*,NSArray*>*)summaryDefinitions;

/// Field key for a key of the summary, nil when it isn't a number to keep
+(nullable NSString*)fieldKeyForSummaryKey:(NSString*)key NS_SWIFT_NAME(fieldKey(forSummaryKey:));
/// Unit of the value in the summary, nil when it isn't a number to keep
+(nullable NSString*)unitNameForSummaryKey:(NSString*)key NS_SWIFT_NAME(unitName(forSummaryKey:));

/// `"backfill": "needs_permission"` at the top level of a search or login answer: past
/// activities can't be loaded until the user allows historical data on Garmin's page.
/// Absent, or any other value, means there is nothing to say.
+(BOOL)historyPermissionNeededInAnswer:(NSDictionary*)json NS_SWIFT_NAME(historyPermissionNeeded(inAnswer:));

@end

NS_ASSUME_NONNULL_END
