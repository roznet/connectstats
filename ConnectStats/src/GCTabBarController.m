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
@import RZExternal;
#import "GCViewIcons.h"
#import "GCWebConnect+Requests.h"
#import "GCService.h"
#import "ConnectStats-Swift.h"

// Tabs the modern screens swap: their position in the viewControllers set in loadView.
static const NSUInteger kTabIndexList = 0;
static const NSUInteger kTabIndexDetail = 1;
static const NSUInteger kTabIndexStats = 2;
static const NSUInteger kTabIndexCalendar = 3;
static const NSUInteger kTabIndexSettings = 4;

@interface GCTabBarController ()
@property (nonatomic,retain)  GCActivityListViewController * activityListViewController;
@property (nonatomic,retain)  GCActivityDetailViewController * activityDetailViewController;
@property (nonatomic,retain)  KalViewController * calendarViewController;
@property (nonatomic,retain)  GCStatsMultiFieldViewController * fieldListViewController;
@property (nonatomic,retain)  GCSettingsViewController * settingsViewController;
@property (nonatomic,retain)  GCCalendarDataSource * calendarDataSource;

@property (nonatomic,retain) UITabBarItem * settingsItem;

@property (nonatomic,assign) BOOL started;
@end

@implementation GCTabBarController

-(void)dealloc{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_activityDetailViewController release];
    [_activityListViewController release];
    [_calendarViewController release];
    [_fieldListViewController release];
    [_settingsViewController release];
    [_calendarDataSource release];
    [_settingsItem release];
    
    [super dealloc];
}

-(void)startWorkflow{
    if ([GCAppGlobal connectStatsVersion]) {
        [self startWorkflowConnectStats];
    }else{
        [self startWorkflowHealthStats];
    }
}

-(void)startWorkflowHealthStats{
    NSInteger last_version = [GCAppGlobal configGetInt:CONFIG_LAST_USED_VERSION defaultValue:0];
    if (last_version == 0) {
        [GCAppGlobal configSet:CONFIG_LAST_USED_VERSION intVal:1];
    }

    if (![[GCAppGlobal profile] configGetBool:CONFIG_HEALTHKIT_SOURCE_CHECKED defaultValue:false]) {
        [[GCAppGlobal web] healthStoreCheckSource];
        [GCAppGlobal saveSettings];
        self.selectedIndex = 4;
        [self showSettingsServices];
    }else{
        if ([[GCAppGlobal profile] profileRequireSetup]) {
            self.selectedIndex = 4;
            [self showSettingsServices];
        }else{
            self.selectedIndex = 2;
        }
    }
}

-(void)startWorkflowConnectStats{
    NSInteger last_version = [GCAppGlobal configGetInt:CONFIG_LAST_USED_VERSION defaultValue:0];
    if (last_version == 0) {
        RZLog(RZLogInfo,@"First run, presenting service page");
        NSString * msg = NSLocalizedString(@"Setup your service, enter your user name and password to start downloading your activities", @"Initial");

        [self presentSimpleAlertWithTitle:NSLocalizedString(@"Welcome", @"Initial") message:msg];

        [GCAppGlobal configSet:CONFIG_LAST_USED_VERSION intVal:1];
        [GCAppGlobal saveSettings];
        self.selectedIndex = 4;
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

            self.selectedIndex = 4;
            [self showSettingsServices];
        }
    }
}

-(void)loadView{
    [super loadView];
    
    self.delegate = self;

    _activityListViewController = [[GCActivityListViewController		alloc] init];
    _activityDetailViewController = [[GCActivityDetailViewController alloc] init];
    _activityListViewController.detailController = _activityDetailViewController;
    _calendarViewController = [[KalViewController alloc] init];
    _calendarDataSource = [[GCCalendarDataSource alloc] init];
    _calendarDataSource.presentingViewController = _calendarViewController;
    _calendarViewController.dataSource = _calendarDataSource;
    _calendarViewController.delegate = _calendarDataSource;
    _fieldListViewController = [[GCStatsMultiFieldViewController alloc] initWithStyle:UITableViewStylePlain];
    _settingsViewController = [[GCSettingsViewController alloc] initWithStyle:UITableViewStyleGrouped];
    
    UIImage * activityImg = [GCViewIcons tabBarIconFor:gcIconTabList];
    UIImage * detailImg   = [GCViewIcons tabBarIconFor:gcIconTabMap];
    UIImage * calendarImg = [GCViewIcons tabBarIconFor:gcIconTabCalendar];
    UIImage * statsImg    = [GCViewIcons tabBarIconFor:gcIconTabStats];
    UIImage * configImg   = [GCViewIcons tabBarIconFor:gcIconTabSettings];

    NSString * detailsTitle = NSLocalizedString(@"Details",     @"TabBar Title");
    NSString * activityTitle = NSLocalizedString(@"Activities",  @"TabBar Title");

    UITabBarItem * activityItem	= [[UITabBarItem alloc] initWithTitle:activityTitle                                         image:activityImg tag:0];
    UITabBarItem * detailItem	= [[UITabBarItem alloc] initWithTitle:detailsTitle                                          image:detailImg tag:0];
    UITabBarItem * calendarItem	= [[UITabBarItem alloc] initWithTitle:NSLocalizedString(@"Calendar",    @"TabBar Title")	image:calendarImg tag:0];
    UITabBarItem * statsItem	= [[UITabBarItem alloc] initWithTitle:NSLocalizedString(@"Stats",       @"TabBar Title")	image:statsImg tag:0];
    UITabBarItem * settingsItem	= [[UITabBarItem alloc] initWithTitle:NSLocalizedString(@"Config",      @"TabBar Title")	image:configImg tag:0];
    self.settingsItem = settingsItem;
    
    // Tab factory: modern list when the modern UI is on (the default). The legacy list
    // controller is still created, since GCAppActionDelegate callers reach it directly.
    UINavigationController *activityNav	= [[UINavigationController alloc] initWithRootViewController:[self activityListRootViewController]];
    UINavigationController *detailNav	= [[UINavigationController alloc] initWithRootViewController:[self activityDetailRootViewController]];
    UINavigationController *calendarNav	= [[UINavigationController alloc] initWithRootViewController:[self calendarRootViewController]];
    UINavigationController *statsNav	= [[UINavigationController alloc] initWithRootViewController:[self statsRootViewController]];
    UINavigationController *settingsNav	= [[UINavigationController alloc] initWithRootViewController:[self settingsRootViewController]];

    (statsNav.navigationBar).titleTextAttributes = @{NSFontAttributeName:[GCViewConfig boldSystemFontOfSize:16.]};

    detailNav.delegate = self;

    UIBarStyle style = UIBarStyleDefault;

    activityNav.navigationBar.barStyle						= style;
    detailNav.navigationBar.barStyle						= style;
    calendarNav.navigationBar.barStyle                      = style;
    statsNav.navigationBar.barStyle                         = style;
    settingsNav.navigationBar.barStyle                      = style;

    [detailNav setNavigationBarHidden:NO animated:YES];
    [activityNav setNavigationBarHidden:NO animated:YES];
    [statsNav setNavigationBarHidden:NO animated:YES];
    [settingsNav setNavigationBarHidden:NO animated:YES];
    [calendarNav setNavigationBarHidden:NO animated:YES];

    // Identifiers for the UI tests (issue #152): the titles are localized.
    activityItem.accessibilityIdentifier = @"tab.activities";
    detailItem.accessibilityIdentifier = @"tab.details";
    calendarItem.accessibilityIdentifier = @"tab.calendar";
    statsItem.accessibilityIdentifier = @"tab.stats";
    settingsItem.accessibilityIdentifier = @"tab.settings";
    activityNav.tabBarItem	= activityItem;
    detailNav.tabBarItem = detailItem;
    calendarNav.tabBarItem = calendarItem;
    statsNav.tabBarItem = statsItem;
    settingsNav.tabBarItem = settingsItem;

    self.view.autoresizesSubviews = YES;
    self.view.autoresizingMask = (UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight);

    self.viewControllers = @[activityNav,detailNav,statsNav,calendarNav,settingsNav];

    [GCViewConfig setupViewController:_fieldListViewController];
    [GCViewConfig setupViewController:_activityListViewController];
    [GCViewConfig setupViewController:_activityDetailViewController];
    [GCViewConfig setupViewController:_calendarViewController];
    [GCViewConfig setupViewController:_settingsViewController];

    [activityItem release];
    [detailItem release];
    [calendarItem release];
    [statsItem release];
    [settingsItem release];

    [activityNav release];
    [detailNav release];
    [calendarNav release];
    [statsNav release];
    [settingsNav release];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(modernUISettingMayHaveChanged) name:kNotifySettingsChange object:nil];
}

#pragma mark - Modern UI switch

-(UIViewController*)activityListRootViewController{
    if (GCModernUI.isEnabled) {
        return RZReturnAutorelease([[GCModernActivityListViewController alloc] init]);
    }
    return self.activityListViewController;
}

/// The detail tab's root: the modern detail when the modern UI is on (the default).
/// The legacy detail controller is still created: the legacy list and iPad use it.
-(UIViewController*)activityDetailRootViewController{
    if (GCModernUI.isEnabled) {
        return RZReturnAutorelease([[GCModernActivityDetailViewController alloc] init]);
    }
    return self.activityDetailViewController;
}

/// The stats tab's root: the modern stats screen when the modern UI is on (the
/// default; the iPad split view opens its own from the list). The legacy controller is still
/// created and set up, as for the list and the detail.
-(UIViewController*)statsRootViewController{
    if (GCModernUI.isEnabled) {
        return RZReturnAutorelease([[GCModernStatsViewController alloc] init]);
    }
    return self.fieldListViewController;
}

/// The calendar tab's root: the modern calendar when the modern UI is on (the
/// default). The legacy Kal controller is still created and set up.
-(UIViewController*)calendarRootViewController{
    if (GCModernUI.isEnabled) {
        return RZReturnAutorelease([[GCModernCalendarViewController alloc] init]);
    }
    return self.calendarViewController;
}

/// The settings tab's root: the modern settings when the modern UI is on (the
/// default). The legacy controller is still created: the first-run flow uses it in legacy mode.
-(UIViewController*)settingsRootViewController{
    if (GCModernUI.isEnabled) {
        return RZReturnAutorelease([[GCModernSettingsViewController alloc] init]);
    }
    return self.settingsViewController;
}

/// First run or incomplete profile: the services screen, from the settings tab on screen.
-(void)showSettingsServices{
    UINavigationController * nav = self.viewControllers.count > kTabIndexSettings ? self.viewControllers[kTabIndexSettings] : nil;
    UIViewController * root = [nav isKindOfClass:[UINavigationController class]] ? nav.viewControllers.firstObject : nil;
    if ([root isKindOfClass:[GCModernSettingsViewController class]]) {
        [(GCModernSettingsViewController*)root showServices];
    }else{
        [self.settingsViewController showServices];
    }
}

/// Swap the list, detail, stats, calendar and settings tabs when the modern UI switch in Settings > Advanced changed,
/// without a restart.
-(void)modernUISettingMayHaveChanged{
    [self swapTabAtIndex:kTabIndexList
              wantModern:GCModernUI.isEnabled
             modernClass:[GCModernActivityListViewController class]
                    root:^UIViewController *{ return [self activityListRootViewController]; }];
    [self swapTabAtIndex:kTabIndexDetail
              wantModern:GCModernUI.isEnabled
             modernClass:[GCModernActivityDetailViewController class]
                    root:^UIViewController *{ return [self activityDetailRootViewController]; }];
    [self swapTabAtIndex:kTabIndexStats
              wantModern:GCModernUI.isEnabled
             modernClass:[GCModernStatsViewController class]
                    root:^UIViewController *{ return [self statsRootViewController]; }];
    [self swapTabAtIndex:kTabIndexCalendar
              wantModern:GCModernUI.isEnabled
             modernClass:[GCModernCalendarViewController class]
                    root:^UIViewController *{ return [self calendarRootViewController]; }];
    [self swapTabAtIndex:kTabIndexSettings
              wantModern:GCModernUI.isEnabled
             modernClass:[GCModernSettingsViewController class]
                    root:^UIViewController *{ return [self settingsRootViewController]; }];
}

-(void)swapTabAtIndex:(NSUInteger)index wantModern:(BOOL)wantModern modernClass:(Class)modernClass root:(UIViewController*(^)(void))root{
    if (index >= self.viewControllers.count) {
        return;
    }
    UINavigationController * tabNav = self.viewControllers[index];
    if (![tabNav isKindOfClass:[UINavigationController class]]) {
        return;
    }
    BOOL isModern = [tabNav.viewControllers.firstObject isKindOfClass:modernClass];
    if (wantModern != isModern) {
        // A fresh navigation controller, so the bar appearance set by the modern screen
        // does not leak into the legacy one (and the other way round). Release the old
        // root first: a view controller can only sit in one navigation stack.
        tabNav.viewControllers = @[ RZReturnAutorelease([[UIViewController alloc] init]) ];
        UINavigationController * nav = RZReturnAutorelease([[UINavigationController alloc] initWithRootViewController:root()]);
        nav.tabBarItem = tabNav.tabBarItem;
        nav.navigationBar.barStyle = tabNav.navigationBar.barStyle;
        nav.delegate = tabNav.delegate;
        NSMutableArray<UIViewController*> * controllers = [NSMutableArray arrayWithArray:self.viewControllers];
        controllers[index] = nav;
        BOOL wasSelected = self.selectedIndex == index;
        self.viewControllers = controllers;
        if (wasSelected) {
            self.selectedIndex = index;
        }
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

-(void)updateBadge:(NSUInteger)count{
    dispatch_async(dispatch_get_main_queue(), ^(){
        if([GCAppGlobal configGetBool:CONFIG_ENABLE_REMOTE_STATUS defaultValue:TRUE]){
            self.settingsItem.badgeValue = count > 0 ? [@(count) stringValue] : nil;
        }else{
            self.settingsItem.badgeValue = nil;
        }
        [self.view setNeedsDisplay];
    });
}

/// The modern list when it is the root of the list tab, else nil.
-(GCModernActivityListViewController*)modernActivityList{
    UINavigationController * activityNav = self.viewControllers.firstObject;
    if ([activityNav isKindOfClass:[UINavigationController class]]) {
        UIViewController * root = activityNav.viewControllers.firstObject;
        if ([root isKindOfClass:[GCModernActivityListViewController class]]) {
            return (GCModernActivityListViewController*)root;
        }
    }
    return nil;
}

/// The modern detail when it is the root of the detail tab, else nil.
-(GCModernActivityDetailViewController*)modernActivityDetail{
    UINavigationController * detailNav = [self detailNavigationController];
    UIViewController * root = detailNav.viewControllers.firstObject;
    if ([root isKindOfClass:[GCModernActivityDetailViewController class]]) {
        return (GCModernActivityDetailViewController*)root;
    }
    return nil;
}

/// The detail tab's navigation controller, whichever detail is its root.
-(UINavigationController*)detailNavigationController{
    if (self.viewControllers.count > kTabIndexDetail && [self.viewControllers[kTabIndexDetail] isKindOfClass:[UINavigationController class]]) {
        return (UINavigationController*)self.viewControllers[kTabIndexDetail];
    }
    return nil;
}

/// Show the detail tab on the current activity, for the legacy or the modern detail.
/// `reloadFirst`: the legacy detail reloads before the pop (focusOnActivityId) or after
/// it (focusOnActivityAtIndex), as each did before the modern detail.
-(void)showDetailForCurrentActivityReloadFirst:(BOOL)reloadFirst{
    UINavigationController * detailNav = [self detailNavigationController];
    GCModernActivityDetailViewController * modern = [self modernActivityDetail];
    if (modern) {
        [detailNav popToRootViewControllerAnimated:YES];
        self.selectedIndex = kTabIndexDetail;
        [detailNav setNavigationBarHidden:NO animated:YES];
        [modern showCurrentActivity];
    }else{
        if (reloadFirst) {
            [self.activityDetailViewController notifyCallBack:nil info:nil];
        }
        [detailNav popToRootViewControllerAnimated:YES];
        self.selectedIndex = kTabIndexDetail;
        [detailNav setNavigationBarHidden:YES animated:YES];
        if (!reloadFirst) {
            [self.activityDetailViewController notifyCallBack:nil info:nil];
        }
    }
}

-(void)beginRefreshing{
    self.selectedIndex = 0;
    //[[GCAppGlobal web] garminLogin];
    [self.activityListViewController beginRefreshing];
    [[self modernActivityList] beginRefreshing];
}

-(void)login{
    self.selectedIndex = 0;
    [[GCAppGlobal web] garminLogin];
    [self.activityListViewController beginRefreshing];
    [[self modernActivityList] beginRefreshing];
    [self.activityListViewController refreshData];
}

-(void)logout{
    self.selectedIndex = 0;
    [[GCAppGlobal web] garminLogout];
    [self.activityListViewController beginRefreshing];
    [[self modernActivityList] beginRefreshing];
    //[activityListViewController refreshData];
}

-(void)focusOnActivityAtIndex:(NSUInteger)aIdx{
    GCActivitiesOrganizer * organizer = [GCAppGlobal organizer];
    organizer.currentActivityIndex = aIdx;
    [self showDetailForCurrentActivityReloadFirst:NO];
    [organizer notifyOnMainThread:NOTIFY_CHANGE];
}

-(void)focusOnActivityId:(NSString*)aId{
    GCActivitiesOrganizer * organizer = [GCAppGlobal organizer];
    [organizer setCurrentActivityId:aId];
    [self showDetailForCurrentActivityReloadFirst:YES];
}
-(void)focusOnListWithFilter:(NSString*)aFilter{
    GCModernActivityListViewController * modern = [self modernActivityList];
    if (modern) {
        // The modern list owns the organizer filter while it is on.
        [modern focusOnFilter:aFilter];
    }else{
        [self.activityListViewController setupFilterForString:aFilter];
    }
    [self setSelectedIndex:0];
}
-(void)focusOnActivityList{
    self.selectedIndex = 0;
}
-(void)focusOnStatsSummary{
    self.selectedIndex = kTabIndexStats;
}

- (void)navigationController:(UINavigationController *)navigationController
      willShowViewController:(UIViewController *)viewController animated:(BOOL)animated {
}

- (void)navigationController:(UINavigationController *)navigationController
       didShowViewController:(UIViewController *)viewController animated:(BOOL)animated {
    if (viewController == self.activityDetailViewController) {
        [navigationController setNavigationBarHidden:YES animated:YES];
    }
}

- (void)tabBarController:(UITabBarController *)tabBarController didSelectViewController:(UIViewController *)viewController{
    if (viewController == self.calendarViewController.navigationController) {
        if ([[GCAppGlobal organizer] countOfActivities]) {
            [self.calendarViewController showAndSelectDate:[[GCAppGlobal organizer] currentActivity].date];
        }
    }else if ([viewController isKindOfClass:[UINavigationController class]]){
        UIViewController * root = ((UINavigationController*)viewController).viewControllers.firstObject;
        if ([root isKindOfClass:[GCModernCalendarViewController class]]) {
            [(GCModernCalendarViewController*)root showCurrentActivity];
        }
    }
}

- (BOOL)tabBarController:(UITabBarController *)tabBarController shouldSelectViewController:(UIViewController *)viewController{
    return TRUE;
}
-(UINavigationController*)currentNavigationController{
    UIViewController * vc = self.selectedViewController;
    if ([vc isKindOfClass:[UINavigationController class]]) {
        return (UINavigationController*)vc;
    }
    return vc.navigationController;
}


@end
