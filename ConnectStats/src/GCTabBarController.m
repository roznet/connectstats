//  MIT Licence
//
//  Created on 02/09/2012.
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

#import "GCTabBarController.h"
#import "GCAppGlobal.h"
#import "GCViewIcons.h"
#import "GCWebConnect+Requests.h"
#import "GCService.h"
#import "ConnectStats-Swift.h"

// Position of each tab in the viewControllers set in loadView.
static const NSUInteger kTabIndexList = 0;
static const NSUInteger kTabIndexDetail = 1;
static const NSUInteger kTabIndexStats = 2;
static const NSUInteger kTabIndexSettings = 4;

@interface GCTabBarController ()
@property (nonatomic,retain) GCModernActivityListViewController * listViewController;
@property (nonatomic,retain) GCModernActivityDetailViewController * detailViewController;
@property (nonatomic,retain) GCModernStatsViewController * statsViewController;
@property (nonatomic,retain) GCModernCalendarViewController * calendarViewController;
@property (nonatomic,retain) GCModernSettingsViewController * settingsViewController;

@property (nonatomic,assign) BOOL started;
@end

@implementation GCTabBarController

-(void)dealloc{
    [_listViewController release];
    [_detailViewController release];
    [_statsViewController release];
    [_calendarViewController release];
    [_settingsViewController release];

    [super dealloc];
}

-(void)startWorkflow{
    NSInteger last_version = [GCAppGlobal configGetInt:CONFIG_LAST_USED_VERSION defaultValue:0];
    if (last_version == 0) {
        RZLog(RZLogInfo,@"First run, presenting service page");
        NSString * msg = NSLocalizedString(@"Setup your service, enter your user name and password to start downloading your activities", @"Initial");

        [self presentSimpleAlertWithTitle:NSLocalizedString(@"Welcome", @"Initial") message:msg];

        [GCAppGlobal configSet:CONFIG_LAST_USED_VERSION intVal:1];
        [GCAppGlobal saveSettings];
        self.selectedIndex = kTabIndexSettings;
        [self.settingsViewController showServices];

    }else{
        // A UI test fixture has no service on purpose (no sign in, no download).
        if ([[GCAppGlobal profile] profileRequireSetup] && ![GCUITestFixture isActive]) {
            RZLog(RZLogInfo,@"Incomplete profile, presenting service page");
            for (gcService service=0; service<gcServiceEnd; service++) {
                GCService * serviceObj = [GCService service:service];
                if ([[GCAppGlobal profile] serviceEnabled:service]) {
                    RZLog(RZLogInfo, @"Enabled:  %@", [serviceObj statusDescription] );
                }
            }
            RZLog(RZLogInfo,@"Garmin: %@", [[GCAppGlobal profile] serviceIncomplete:gcServiceGarmin] ? @"Incomplete" : @"Complete");

            self.selectedIndex = kTabIndexSettings;
            [self.settingsViewController showServices];
        }
    }
}

/// A tab: `root` in its navigation controller. The identifier is for the UI tests (issue #152):
/// the titles are localized.
-(UINavigationController*)tabWithRoot:(UIViewController*)root title:(NSString*)title icon:(gcIconTab)icon identifier:(NSString*)identifier{
    UINavigationController * nav = RZReturnAutorelease([[UINavigationController alloc] initWithRootViewController:root]);
    UITabBarItem * item = RZReturnAutorelease([[UITabBarItem alloc] initWithTitle:title image:[GCViewIcons tabBarIconFor:icon] tag:0]);
    item.accessibilityIdentifier = identifier;
    nav.tabBarItem = item;
    return nav;
}

-(void)loadView{
    [super loadView];

    self.delegate = self;

    self.listViewController = RZReturnAutorelease([[GCModernActivityListViewController alloc] init]);
    self.detailViewController = RZReturnAutorelease([[GCModernActivityDetailViewController alloc] init]);
    self.statsViewController = RZReturnAutorelease([[GCModernStatsViewController alloc] init]);
    self.calendarViewController = RZReturnAutorelease([[GCModernCalendarViewController alloc] init]);
    self.settingsViewController = RZReturnAutorelease([[GCModernSettingsViewController alloc] init]);

    self.view.autoresizesSubviews = YES;
    self.view.autoresizingMask = (UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight);

    self.viewControllers = @[
        [self tabWithRoot:self.listViewController title:NSLocalizedString(@"Activities", @"TabBar Title")
                     icon:gcIconTabList identifier:@"tab.activities"],
        [self tabWithRoot:self.detailViewController title:NSLocalizedString(@"Details", @"TabBar Title")
                     icon:gcIconTabMap identifier:@"tab.details"],
        [self tabWithRoot:self.statsViewController title:NSLocalizedString(@"Stats", @"TabBar Title")
                     icon:gcIconTabStats identifier:@"tab.stats"],
        [self tabWithRoot:self.calendarViewController title:NSLocalizedString(@"Calendar", @"TabBar Title")
                     icon:gcIconTabCalendar identifier:@"tab.calendar"],
        [self tabWithRoot:self.settingsViewController title:NSLocalizedString(@"Config", @"TabBar Title")
                     icon:gcIconTabSettings identifier:@"tab.settings"],
    ];
}

-(void)viewWillAppear:(BOOL)animated{
    [super viewWillAppear:animated];
    if( ! self.started ){
        [self startWorkflow];
        self.started = true;
    };
}

-(void)viewDidAppear:(BOOL)animated{

    [super viewDidAppear:animated];
    
    [GCAppGlobal startSuccessful];

}

-(void)updateBadge:(NSUInteger)count{
    dispatch_async(dispatch_get_main_queue(), ^(){
        if([GCAppGlobal configGetBool:CONFIG_ENABLE_REMOTE_STATUS defaultValue:TRUE]){
            self.settingsViewController.navigationController.tabBarItem.badgeValue = count > 0 ? [@(count) stringValue] : nil;
        }else{
            self.settingsViewController.navigationController.tabBarItem.badgeValue = nil;
        }
        [self.view setNeedsDisplay];
    });
}

#pragma mark - GCAppActionDelegate

/// The detail tab on the current activity, back to its root.
-(void)showDetailForCurrentActivity{
    UINavigationController * nav = self.detailViewController.navigationController;
    [nav popToRootViewControllerAnimated:YES];
    self.selectedIndex = kTabIndexDetail;
    [nav setNavigationBarHidden:NO animated:YES];
    [self.detailViewController showCurrentActivity];
}

-(void)beginRefreshing{
    self.selectedIndex = kTabIndexList;
    [self.listViewController beginRefreshing];
}

-(void)login{
    self.selectedIndex = kTabIndexList;
    [[GCAppGlobal web] garminLogin];
    [self.listViewController beginRefreshing];
    dispatch_async([GCAppGlobal worker], ^(){
        [GCAppGlobal searchRecentActivities];
    });
}

-(void)logout{
    self.selectedIndex = kTabIndexList;
    [[GCAppGlobal web] garminLogout];
    [self.listViewController beginRefreshing];
}

-(void)focusOnActivityAtIndex:(NSUInteger)aIdx{
    GCActivitiesOrganizer * organizer = [GCAppGlobal organizer];
    organizer.currentActivityIndex = aIdx;
    [self showDetailForCurrentActivity];
    [organizer notifyOnMainThread:NOTIFY_CHANGE];
}

-(void)focusOnActivityId:(NSString*)aId{
    [[GCAppGlobal organizer] setCurrentActivityId:aId];
    [self showDetailForCurrentActivity];
}

-(void)focusOnListWithFilter:(NSString*)aFilter{
    [self.listViewController focusOnFilter:aFilter];
    self.selectedIndex = kTabIndexList;
}

-(void)focusOnActivityList{
    self.selectedIndex = kTabIndexList;
}

-(void)focusOnStatsSummary{
    self.selectedIndex = kTabIndexStats;
}

-(UINavigationController*)currentNavigationController{
    UIViewController * vc = self.selectedViewController;
    if ([vc isKindOfClass:[UINavigationController class]]) {
        return (UINavigationController*)vc;
    }
    return vc.navigationController;
}

#pragma mark - UITabBarControllerDelegate

- (void)tabBarController:(UITabBarController *)tabBarController didSelectViewController:(UIViewController *)viewController{
    if (viewController == self.calendarViewController.navigationController) {
        [self.calendarViewController showCurrentActivity];
    }
}

@end
