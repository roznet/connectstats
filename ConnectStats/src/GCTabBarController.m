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

@interface GCTabBarController ()
@property (nonatomic,retain) GCModernActivityListViewController * listViewController;
@property (nonatomic,retain) GCModernActivityDetailViewController * detailViewController;
@property (nonatomic,retain) GCModernStatsViewController * statsViewController;
@property (nonatomic,retain) GCModernCalendarViewController * calendarViewController;
@property (nonatomic,retain) GCModernSettingsViewController * settingsViewController;
/// iPad only: the Activities tab, the list beside the activity. nil on iPhone, where each has its tab.
@property (nonatomic,retain) GCActivitiesSplitController * activitiesSplitController;

@property (nonatomic,assign) BOOL started;
@end

@implementation GCTabBarController

-(void)dealloc{
    [_listViewController release];
    [_detailViewController release];
    [_statsViewController release];
    [_calendarViewController release];
    [_settingsViewController release];
    [_activitiesSplitController release];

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
        [self showSettingsServices];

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

            [self showSettingsServices];
        }
    }
}

/// First run or incomplete profile: the services screen.
-(void)showSettingsServices{
    [self selectTabOf:self.settingsViewController];
    [self.settingsViewController showServices];
}

/// `controller` as a tab. The identifier is for the UI tests (issue #152): the titles are localized.
-(UIViewController*)tabWith:(UIViewController*)controller title:(NSString*)title icon:(gcIconTab)icon identifier:(NSString*)identifier{
    UITabBarItem * item = RZReturnAutorelease([[UITabBarItem alloc] initWithTitle:title image:[GCViewIcons tabBarIconFor:icon] tag:0]);
    item.accessibilityIdentifier = identifier;
    controller.tabBarItem = item;
    return controller;
}

-(UINavigationController*)navigationWithRoot:(UIViewController*)root{
    return RZReturnAutorelease([[UINavigationController alloc] initWithRootViewController:root]);
}

/// The tab of a screen that is the root of its navigation controller (not the list or the
/// detail: see `showList` and `showDetailForCurrentActivity`).
-(void)selectTabOf:(UIViewController*)screen{
    self.selectedViewController = screen.navigationController;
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

    UIViewController * stats = [self tabWith:[self navigationWithRoot:self.statsViewController]
                                       title:NSLocalizedString(@"Stats", @"TabBar Title")
                                        icon:gcIconTabStats identifier:@"tab.stats"];
    UIViewController * calendar = [self tabWith:[self navigationWithRoot:self.calendarViewController]
                                          title:NSLocalizedString(@"Calendar", @"TabBar Title")
                                           icon:gcIconTabCalendar identifier:@"tab.calendar"];
    UIViewController * settings = [self tabWith:[self navigationWithRoot:self.settingsViewController]
                                          title:NSLocalizedString(@"Config", @"TabBar Title")
                                           icon:gcIconTabSettings identifier:@"tab.settings"];
    NSString * activitiesTitle = NSLocalizedString(@"Activities", @"TabBar Title");

    // The one choice made by device: everything else follows the width of the window.
    if (UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad) {
        // A plain tab bar: with the tab sidebar there would be two sidebar buttons, one for the
        // tabs and one for the list.
        self.mode = UITabBarControllerModeTabBar;
        self.activitiesSplitController = RZReturnAutorelease([[GCActivitiesSplitController alloc] initWithList:self.listViewController
                                                                                                        detail:self.detailViewController]);
        self.viewControllers = @[
            [self tabWith:self.activitiesSplitController title:activitiesTitle icon:gcIconTabList identifier:@"tab.activities"],
            stats, calendar, settings,
        ];
    }else{
        self.viewControllers = @[
            [self tabWith:[self navigationWithRoot:self.listViewController] title:activitiesTitle
                     icon:gcIconTabList identifier:@"tab.activities"],
            [self tabWith:[self navigationWithRoot:self.detailViewController] title:NSLocalizedString(@"Details", @"TabBar Title")
                     icon:gcIconTabMap identifier:@"tab.details"],
            stats, calendar, settings,
        ];
    }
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

/// The tab's item is the navigation controller's (`tabWith:`), not the one of the settings screen.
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

-(void)showList{
    if (self.activitiesSplitController) {
        self.selectedViewController = self.activitiesSplitController;
        [self.activitiesSplitController showList];
    }else{
        [self selectTabOf:self.listViewController];
    }
}

/// The detail on the current activity, back to its root.
-(void)showDetailForCurrentActivity{
    UINavigationController * nav = self.detailViewController.navigationController;
    if (self.activitiesSplitController) {
        self.selectedViewController = self.activitiesSplitController;
        [self.activitiesSplitController showActivity];
    }else{
        [nav popToRootViewControllerAnimated:YES];
        self.selectedViewController = nav;
    }
    [nav setNavigationBarHidden:NO animated:YES];
    [self.detailViewController showCurrentActivity];
}

-(void)beginRefreshing{
    [self showList];
    [self.listViewController beginRefreshing];
}

-(void)login{
    [self showList];
    [[GCAppGlobal web] garminLogin];
    [self.listViewController beginRefreshing];
    dispatch_async([GCAppGlobal worker], ^(){
        [GCAppGlobal searchRecentActivities];
    });
}

-(void)logout{
    [self showList];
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
    [self showList];
}

-(void)focusOnActivityList{
    [self showList];
}

-(void)focusOnStatsSummary{
    [self selectTabOf:self.statsViewController];
}

-(UINavigationController*)currentNavigationController{
    UIViewController * vc = self.selectedViewController;
    if (vc == self.activitiesSplitController && vc != nil) {
        return self.activitiesSplitController.currentNavigationController;
    }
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
