//  MIT License
//
//  Created on 01/12/2026 for ConnectStats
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

#import "GCModernDetailBridge.h"
#import "GCActivity.h"
#import "GCActivityLapViewController.h"
#import "GCActivitySwimLapViewController.h"
#import "GCActivityTrackGraphViewController.h"
#import "GCTrackStats.h"
#import "GCActivity+Fields.h"
@import RZUtils;
@import RZUtilsTouch;

@implementation GCModernDetailBridge

+(NSArray<NSArray<GCField*>*>*)groupedPrimaryFieldsForActivity:(GCActivity*)activity{
    return [activity groupedFields].groupedPrimaryFields ?: @[];
}

+(UIViewController*)lapViewControllerForActivity:(GCActivity*)activity lapIndex:(NSUInteger)lapIndex{
    // Same as GCActivityDetailViewController didSelectRowAtIndexPath, laps section.
    GCActivityLapViewController * lapView = nil;
    if (activity.garminSwimAlgorithm) {
        lapView = RZReturnAutorelease([[GCActivitySwimLapViewController alloc] initWithStyle:UITableViewStylePlain]);
    }else{
        lapView = RZReturnAutorelease([[GCActivityLapViewController alloc] initWithStyle:UITableViewStylePlain]);
    }
    lapView.activity = activity;
    lapView.lapIndex = lapIndex;
    if ([UIViewController useIOS7Layout]) {
        [UIViewController setupEdgeExtendedLayout:lapView];
    }
    return lapView;
}

+(UIViewController*)trackGraphViewControllerForActivity:(GCActivity*)activity field:(GCField*)afield{
    // Same as GCActivityDetailViewController showTrackGraph:, without the inline graph's
    // track stats to copy the configuration from: a fresh GCTrackStats.
    GCField * field = afield;
    if (field.fieldFlag == gcFieldFlagSumDistance) {
        field = [GCField fieldForFlag:gcFieldFlagAltitudeMeters andActivityType:activity.activityType];
    }
    if (field == nil || ![activity hasTrackForField:field]) {
        return nil;
    }
    GCTrackStats * ts = RZReturnAutorelease([[GCTrackStats alloc] init]);
    ts.activity = activity;
    [ts setupForField:field xField:nil andLField:nil];

    GCActivityTrackGraphViewController * graphViewController = RZReturnAutorelease([[GCActivityTrackGraphViewController alloc] initWithNibName:nil bundle:nil]);
    graphViewController.trackStats = ts;
    graphViewController.activity = activity;
    graphViewController.field = field;
    [UIViewController setupEdgeExtendedLayout:graphViewController];
    return graphViewController;
}

@end
