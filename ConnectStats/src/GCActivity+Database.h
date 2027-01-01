//  MIT Licence
//
//  Created on 16/03/2014.
//
//  Copyright (c) 2014 Brice Rosenzweig.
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

#import "GCActivity.h"

@interface GCActivity (Database)

+(GCActivity*)activityWithId:(NSString*)aId andDb:(FMDatabase*)db;

-(void)loadFromDb:(FMDatabase*)aDb;// for init only
-(void)saveToDb:(FMDatabase*)aDb;

-(void)loadFromResultSet:(FMResultSet*)res;

-(BOOL)isActivityValid;

+(BOOL)activityExists:(NSString*)aId;
+(void)ensureDbStructure:(FMDatabase*)db;

-(void)loadSummaryData;
-(void)loadSummaryDataProcess;
-(void)loadSummaryDataFrom:(FMDatabase*)db;

/**
 #159: min fields computed from trackpoints before the fix were half the first sample.
 Migration 14 queues every existing activity in gc_activities_recompute_min. When the
 track of a queued activity loads, its Min* fields are recomputed from the trackpoints,
 overwriting the saved ones, the activity is saved and leaves the queue.
 Must run on the thread that owns self.db (the worker).

 @return true if a summary value changed
 */
-(BOOL)recomputeMinFieldsFromTrackpointsIfPending;
-(BOOL)minFieldsRecomputePending;
-(void)markMinFieldsRecomputed;

/**
 Totals of multisport activities saved before #244 were wrong. Migration 16 queues those of
 ConnectStats in gc_activities_recompute_multisport, an activity leaves the queue when its
 FIT file was read again (GCActivity+MultisportTotals.swift, GCConnectStatsRequestFitFile).
 On the thread that owns the db (the worker).
 */
+(NSArray<NSString*>*)activityIdsWithMultisportTotalsPendingIn:(FMDatabase*)db NS_SWIFT_NAME(activityIds(withMultisportTotalsPendingIn:));
+(void)removeMultisportTotalsPendingForId:(NSString*)activityId in:(FMDatabase*)db NS_SWIFT_NAME(removeMultisportTotalsPending(forId:in:));
-(void)markMultisportTotalsRecomputed;


/**
 Convenience Function to set summary data from dictionary of keys instead of fields
 Typically in the database we only store the key as string.

 @param v dictionary as read from the db
 */
-(void)setSummaryDataFromKeyDict:(NSDictionary<NSString*,GCActivitySummaryValue*>*)v;

-(void)fullSaveToDb:(FMDatabase*)db;
+(GCActivity*)fullLoadFromDb:(FMDatabase*)db;
+(GCActivity*)fullLoadFromDbPath:(NSString*)dbname;

@end
