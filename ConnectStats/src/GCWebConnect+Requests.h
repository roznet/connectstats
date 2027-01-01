//  MIT Licence
//
//  Created on 01/03/2014.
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

#import "GCWebConnect.h"
#import "GCAppConstants.h"

@class GCActivity;

@interface GCWebConnect (Requests)


/// Search recent actiivites from all services enabled
/// If a service already has fully completed will only try to get the most recent
/// activities
-(void)servicesSearchRecentActivities;
/// Search all activities for all services
-(void)servicesSearchAllActivities;

/// Start background upgrade, return true if started, false if nothing was possible/required
-(BOOL)servicesBackgroundUpdate;

-(void)servicesResetLogin; // when profile switch
-(void)servicesLogin; // add necessary login requests

-(BOOL)downloadMissingActivityDetails:(NSUInteger)n;

/**
 @return True if a track can be asked from this service now: it is switched on or, except for Strava, was signed in to.
         False for a service the app doesn't download tracks from. The track downloads below use it too, so that no
         screen waits for a request that is never sent (#234).
 */
+(BOOL)canDownloadTracksFromService:(gcService)service;

// Garmin
-(void)garminDownloadActivityTrackPoints13:(GCActivity*)act;
-(void)garminDownloadActivitySummary:(NSString*)aId;

// ConnectStats
-(void)connectStatsDownloadActivityTrackpoints:(GCActivity*)act;
-(void)connectStatsDownloadWeather:(GCActivity*)act;

// Strava
-(void)stravaDownloadActivityTrackPoints:(GCActivity*)act;

// GarminLogin
-(void)garminTestLogin;// should not use only for testing
-(void)garminLogin;
-(void)garminLogout;

// HealthKti
-(void)healthStoreDayDetails:(NSDate * )day;
-(void)healthStoreCheckSource;

//Derived
-(void)derivedComputations:(NSUInteger)n;

@end
