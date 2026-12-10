//  MIT Licence
//
//  Created on 26/11/2012.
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

#import "GCSplitViewController.h"
#import "GCAppGlobal.h"
#import "GCWebConnect+Requests.h"
#import "ConnectStats-Swift.h"
@import RZExternal;

@interface GCSplitViewController ()

@property (nonatomic,retain) GCActivityListViewController * activityListViewController;
@property (nonatomic,retain) GCActivityDetailViewController * activityDetailViewController;
@property (nonatomic,retain) KalViewController * calendarViewController;
@property (nonatomic,retain) GCCalendarDataSource * calendarDataSource;
@property (nonatomic,retain) GCStatsMultiFieldViewController * fieldListViewController;
@property (nonatomic,retain) GCSettingsViewController * settingsViewController;
/// The modern calendar, stats and settings, created on first use while the modern UI is
/// on and dropped when it is turned off. Kept, so each keeps its state between visits.
@property (nonatomic,retain) GCModernCalendarViewController * modernCalendarViewController;
@property (nonatomic,retain) GCModernStatsViewController * modernStatsViewController;
@property (nonatomic,retain) GCModernSettingsViewController * modernSettingsViewController;
/// The two columns' navigation controllers, kept here: when the split collapses (narrow
/// window) `viewControllers` holds only the primary one.
@property (nonatomic,retain) UINavigationController * primaryNavigationController;
@property (nonatomic,retain) UINavigationController * secondaryNavigationController;

@end

@implementation GCSplitViewController

-(void)dealloc{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_activityDetailViewController release];
    [_activityListViewController release];
    [_calendarDataSource release];
    [_calendarViewController release];
    [_fieldListViewController release];
    [_settingsViewController release];
    [_modernCalendarViewController release];
    [_modernStatsViewController release];
    [_modernSettingsViewController release];
    [_primaryNavigationController release];
    [_secondaryNavigationController release];

    [super dealloc];
}

- (instancetype)initWithNibName:(NSString *)nibNameOrNil bundle:(NSBundle *)nibBundleOrNil
{
    self = [super initWithNibName:nibNameOrNil bundle:nibBundleOrNil];
    if (self) {
        // The legacy controllers are always created: the legacy list reaches them through
        // the split view, and GCAppActionDelegate callers use them in legacy mode.
        _activityListViewController = [[GCActivityListViewController		alloc] init];
        _activityDetailViewController = [[GCActivityDetailViewController alloc] init];
        _activityListViewController.detailController = _activityDetailViewController;
        _calendarViewController = [[KalViewController alloc] init];
        _calendarDataSource = [[GCCalendarDataSource alloc] init];
        _calendarViewController.dataSource = _calendarDataSource;
        _calendarViewController.delegate = _calendarDataSource;
        _fieldListViewController = [[GCStatsMultiFieldViewController alloc] init];
        _settingsViewController = [[GCSettingsViewController alloc] initWithStyle:UITableViewStyleGrouped];

        _activityDetailViewController.navigationItem.leftBarButtonItem = self.displayModeButtonItem;

        [self installColumnsModern:GCModernUI.isEnabled];
        self.preferredDisplayMode = UISplitViewControllerDisplayModeAutomatic;
        self.presentsWithGesture = true;

        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(modernUISettingMayHaveChanged) name:kNotifySettingsChange object:nil];
    }
    return self;
}

#pragma mark - Modern UI switch

/// The two columns: the modern list and detail when the modern UI is on (the default,
/// `ui-modern-foundation.md`), else the legacy ones. With the modern UI, the modern
/// calendar, stats and settings open from the list's bar buttons (`GCSplitPlacement`).
-(NSArray<UIViewController*>*)columnsModern:(BOOL)modern{
    UIViewController * listRoot = self.activityListViewController;
    UIViewController * detailRoot = self.activityDetailViewController;
    if (modern) {
        GCModernActivityListViewController * list = RZReturnAutorelease([[GCModernActivityListViewController alloc] init]);
        list.navigationItem.leftBarButtonItems = [self modernListBarButtons];
        GCModernActivityDetailViewController * detail = RZReturnAutorelease([[GCModernActivityDetailViewController alloc] init]);
        detail.navigationItem.leftBarButtonItem = self.displayModeButtonItem;
        detail.navigationItem.leftItemsSupplementBackButton = YES;
        listRoot = list;
        detailRoot = detail;
    }
    UINavigationController *activityNav	= RZReturnAutorelease([[UINavigationController alloc] initWithRootViewController:listRoot]);
    UINavigationController *detailNav	= RZReturnAutorelease([[UINavigationController alloc] initWithRootViewController:detailRoot]);

    if (!modern) {
        // The modern screens set their own bar appearance (Theme).
        (detailNav.navigationBar).titleTextAttributes = @{NSFontAttributeName:[GCViewConfig boldSystemFontOfSize:16.]};
        (activityNav.navigationBar).titleTextAttributes = @{NSFontAttributeName:[GCViewConfig boldSystemFontOfSize:16.]};
    }
    activityNav.navigationBar.barStyle = UIBarStyleDefault;
    detailNav.navigationBar.barStyle = UIBarStyleDefault;

    [detailNav setNavigationBarHidden:NO animated:YES];
    [activityNav setNavigationBarHidden:NO animated:YES];
    return @[activityNav,detailNav];
}

-(void)installColumnsModern:(BOOL)modern{
    NSArray<UIViewController*> * columns = [self columnsModern:modern];
    self.primaryNavigationController = (UINavigationController*)columns.firstObject;
    self.secondaryNavigationController = (UINavigationController*)columns.lastObject;
    self.viewControllers = columns;
}

-(NSArray<UIBarButtonItem*>*)modernListBarButtons{
    UIBarButtonItem * calendar = RZReturnAutorelease([[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"calendar"]
                                                                                       style:UIBarButtonItemStylePlain
                                                                                      target:self action:@selector(modernSelectCalendar)]);
    calendar.accessibilityLabel = NSLocalizedString(@"Calendar", @"TabBar Title");
    calendar.accessibilityIdentifier = @"tab.calendar";
    UIBarButtonItem * stats = RZReturnAutorelease([[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"chart.bar"]
                                                                                    style:UIBarButtonItemStylePlain
                                                                                   target:self action:@selector(focusOnStatsSummary)]);
    stats.accessibilityLabel = NSLocalizedString(@"Stats", @"TabBar Title");
    stats.accessibilityIdentifier = @"tab.stats";
    UIBarButtonItem * settings = RZReturnAutorelease([[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"gearshape"]
                                                                                       style:UIBarButtonItemStylePlain
                                                                                      target:self action:@selector(modernSelectSettings)]);
    settings.accessibilityLabel = NSLocalizedString(@"Config", @"TabBar Title");
    settings.accessibilityIdentifier = @"tab.settings";
    return @[calendar, stats, settings];
}

-(BOOL)isShowingModern{
    return [self modernActivityList] != nil;
}

/// Swap both columns when the modern UI switch in Settings > Advanced changed, without a
/// restart (as `GCTabBarController`). Deferred to the next run loop: the notification comes
/// from the settings switch, which sits in the column being replaced.
-(void)modernUISettingMayHaveChanged{
    if (GCModernUI.isEnabled == [self isShowingModern]) {
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^(){
        [self swapColumns];
    });
}

-(void)swapColumns{
    BOOL wantModern = GCModernUI.isEnabled;
    if (wantModern == [self isShowingModern]) {
        return;
    }
    // The switch is in Settings (legacy or modern), pushed in the list column: show the
    // settings of the new mode again after the swap.
    NSArray<UIViewController*> * primaryStack = [self primaryNavigationController].viewControllers;
    BOOL settingsShown = [primaryStack containsObject:self.settingsViewController] ||
        (self.modernSettingsViewController != nil && [primaryStack containsObject:self.modernSettingsViewController]);
    // Empty the old stacks first: a view controller can only sit in one navigation stack,
    // and the legacy list, detail and settings are reused.
    self.primaryNavigationController.viewControllers = @[ RZReturnAutorelease([[UIViewController alloc] init]) ];
    self.secondaryNavigationController.viewControllers = @[ RZReturnAutorelease([[UIViewController alloc] init]) ];
    // Fresh modern screens next time the modern UI is on; none kept while it is off.
    self.modernCalendarViewController = nil;
    self.modernStatsViewController = nil;
    self.modernSettingsViewController = nil;
    [self installColumnsModern:wantModern];
    if (settingsShown) {
        UIViewController * settings = wantModern ? [self modernSettings] : self.settingsViewController;
        [[self primaryNavigationController] pushViewController:settings animated:NO];
    }
}

/// The modern list when it is the root of the primary column, else nil.
-(GCModernActivityListViewController*)modernActivityList{
    UIViewController * root = [self primaryNavigationController].viewControllers.firstObject;
    return [root isKindOfClass:[GCModernActivityListViewController class]] ? (GCModernActivityListViewController*)root : nil;
}

/// The modern detail when it is the root of the secondary column, else nil.
-(GCModernActivityDetailViewController*)modernActivityDetail{
    UIViewController * root = [self secondaryNavigationController].viewControllers.firstObject;
    return [root isKindOfClass:[GCModernActivityDetailViewController class]] ? (GCModernActivityDetailViewController*)root : nil;
}

/// Push onto `nav`, or pop back to `controller` if it is already in the stack (pushing a
/// controller twice raises).
-(void)show:(UIViewController*)controller in:(UINavigationController*)nav{
    if ([nav.viewControllers containsObject:controller]) {
        [nav popToViewController:controller animated:YES];
    }else{
        [nav pushViewController:controller animated:YES];
    }
}

#pragma mark - Modern calendar, stats and settings

-(GCModernCalendarViewController*)modernCalendar{
    if (self.modernCalendarViewController == nil) {
        self.modernCalendarViewController = RZReturnAutorelease([[GCModernCalendarViewController alloc] init]);
    }
    return self.modernCalendarViewController;
}

-(GCModernStatsViewController*)modernStats{
    if (self.modernStatsViewController == nil) {
        GCModernStatsViewController * stats = RZReturnAutorelease([[GCModernStatsViewController alloc] init]);
        // In the detail column, with the button that shows or hides the list column.
        stats.navigationItem.leftBarButtonItem = self.displayModeButtonItem;
        stats.navigationItem.leftItemsSupplementBackButton = YES;
        self.modernStatsViewController = stats;
    }
    return self.modernStatsViewController;
}

-(GCModernSettingsViewController*)modernSettings{
    if (self.modernSettingsViewController == nil) {
        self.modernSettingsViewController = RZReturnAutorelease([[GCModernSettingsViewController alloc] init]);
    }
    return self.modernSettingsViewController;
}

-(UINavigationController*)navigationControllerForColumn:(GCSplitColumn)column{
    return column == GCSplitColumnPrimary ? [self primaryNavigationController] : [self secondaryNavigationController];
}

/// A modern screen in its column (`GCSplitPlacement`): calendar and settings in the list
/// column, stats in the detail column, everything in the list column when collapsed.
-(void)showModern:(UIViewController*)controller screen:(GCSplitScreen)screen animated:(BOOL)animated{
    GCSplitColumn column = [GCSplitPlacement columnFor:screen collapsed:self.isCollapsed];
    [GCSplitPlacement show:controller in:[self navigationControllerForColumn:column] animated:animated];
}

-(void)modernSelectCalendar{
    GCModernCalendarViewController * calendar = [self modernCalendar];
    // As the calendar tab on iPhone: open on the current activity's day.
    [calendar showCurrentActivity];
    [self showModern:calendar screen:GCSplitScreenCalendar animated:YES];
}

-(void)modernSelectSettings{
    [self showModern:[self modernSettings] screen:GCSplitScreenSettings animated:YES];
}

/// First run or incomplete profile: the services screen of the settings on screen.
-(void)showSettingsServices{
    if ([self isShowingModern]) {
        GCModernSettingsViewController * settings = [self modernSettings];
        [self showModern:settings screen:GCSplitScreenSettings animated:NO];
        [settings showServices];
    }else{
        [self show:_settingsViewController in:[self primaryNavigationController]];
        [_settingsViewController showServices];
    }
}

#pragma mark - Life cycle

-(void)viewDidAppear:(BOOL)animated{
    [super viewDidAppear:animated];

    [GCAppGlobal startSuccessful];
}
- (void)viewDidLoad
{
    [super viewDidLoad];
    [self startWorkflow];

	// Do any additional setup after loading the view.
}

- (void)didReceiveMemoryWarning
{
    [super didReceiveMemoryWarning];
    // Dispose of any resources that can be recreated.
}
-(void)updateBadge:(NSUInteger)count{

}

#pragma mark - GCAppActionDelegate

/// The current activity in the modern detail: back to its root, then reload.
-(void)showModernDetail:(GCModernActivityDetailViewController*)modern{
    UINavigationController * detailNav = [self secondaryNavigationController];
    if (self.isCollapsed) {
        // Collapsed, the detail column's navigation controller sits in the list column's
        // stack when on screen. Bring it back on top (above a calendar or stats pushed over
        // it), or show it again if it was popped.
        UINavigationController * primary = [self primaryNavigationController];
        if ([primary.viewControllers containsObject:detailNav]) {
            [primary popToViewController:detailNav animated:YES];
        }else{
            [self showDetailViewController:detailNav sender:self];
        }
    }
    [detailNav popToRootViewControllerAnimated:YES];
    [detailNav setNavigationBarHidden:NO animated:YES];
    [modern showCurrentActivity];
}

-(void)focusOnActivityAtIndex:(NSUInteger)aIdx{
    GCActivitiesOrganizer * organizer = [GCAppGlobal organizer];
    organizer.currentActivityIndex = aIdx;
    GCModernActivityDetailViewController * modern = [self modernActivityDetail];
    if (modern) {
        [self showModernDetail:modern];
        [organizer notifyOnMainThread:NOTIFY_CHANGE];
        return;
    }
    [_activityDetailViewController.navigationController popToRootViewControllerAnimated:YES];
    [_activityDetailViewController.navigationController setNavigationBarHidden:NO animated:YES];
    [_activityDetailViewController notifyCallBack:nil info:nil];
    [organizer notifyOnMainThread:NOTIFY_CHANGE];
    [_activityListViewController ipadSetupStatButton];

}

-(void)focusOnActivityId:(NSString*)aId{
    GCActivitiesOrganizer * organizer = [GCAppGlobal organizer];
    [organizer setCurrentActivityId:aId];
    GCModernActivityDetailViewController * modern = [self modernActivityDetail];
    if (modern) {
        [self showModernDetail:modern];
        return;
    }
    [_activityDetailViewController notifyCallBack:nil info:nil];
    [_activityDetailViewController.navigationController popToRootViewControllerAnimated:YES];
    [_activityDetailViewController.navigationController setNavigationBarHidden:NO animated:YES];
    [_activityListViewController ipadSetupStatButton];
}
-(void)focusOnListWithFilter:(NSString*)aFilter{
    GCModernActivityListViewController * modern = [self modernActivityList];
    if (modern) {
        // The modern list owns the organizer filter while it is on.
        [modern focusOnFilter:aFilter];
    }else{
        [_activityListViewController setupFilterForString:aFilter];
    }
    [self focusOnActivityList];
}

/// A no-op on the legacy iPad (it has no stats summary entry). With the modern UI the
/// list's stats button and "this week" card land here: the modern stats, in the detail
/// column as the legacy iPad stats button does.
-(void)focusOnStatsSummary{
    if ([self isShowingModern]) {
        [self showModern:[self modernStats] screen:GCSplitScreenStats animated:YES];
    }
}
-(void)focusOnActivityList{
    [[self primaryNavigationController] popToRootViewControllerAnimated:YES];
}

-(void)login{
    [[self primaryNavigationController] popToRootViewControllerAnimated:YES];
    [[GCAppGlobal web] garminLogin];
    [_activityListViewController beginRefreshing];
    [[self modernActivityList] beginRefreshing];
    [_activityListViewController refreshData];
}
-(void)beginRefreshing{
    [[self primaryNavigationController] popToRootViewControllerAnimated:YES];
    [_activityListViewController beginRefreshing];
    [[self modernActivityList] beginRefreshing];
}
-(void)logout{
    [[self primaryNavigationController] popToRootViewControllerAnimated:YES];
    [[GCAppGlobal web] garminLogout];
    [_activityListViewController beginRefreshing];
    [[self modernActivityList] beginRefreshing];
}

-(void)startWorkflow{
    NSInteger last_version = [GCAppGlobal configGetInt:CONFIG_LAST_USED_VERSION defaultValue:0];
    if (last_version == 0) {
        NSString * msg = NSLocalizedString(@"Setup your service, enter your user name and password to start downloading your activities", @"Initial");

        [self presentSimpleAlertWithTitle:NSLocalizedString(@"Welcome", @"Welcome") message:msg];

        [GCAppGlobal configSet:CONFIG_LAST_USED_VERSION intVal:1];
        [GCAppGlobal saveSettings];
        [self showSettingsServices];
    }else{
        // A UI test fixture has no service on purpose (no sign in, no download).
        if ([[GCAppGlobal profile] profileRequireSetup] && ![GCUITestFixture isActive]) {
            [self showSettingsServices];
        }
    }
}

/// Where requests present (Strava's OAuth page) or push (sign-in web pages): the detail
/// column. With the modern UI, a collapsed split (slide over) shows only the list column,
/// so that one.
-(UINavigationController*)currentNavigationController{
    if (self.isCollapsed && [self isShowingModern]) {
        return [self primaryNavigationController];
    }
    return [self secondaryNavigationController];
}
- (UISplitViewControllerDisplayMode)targetDisplayModeForActionInSplitViewController:(UISplitViewController *)svc {
#if __IPHONE_14_0
    if (svc.displayMode == UISplitViewControllerDisplayModeOneOverSecondary || svc.displayMode == UISplitViewControllerDisplayModeSecondaryOnly) {
        return UISplitViewControllerDisplayModeOneBesideSecondary;
    }
    return UISplitViewControllerDisplayModeSecondaryOnly;
#else
    if (svc.displayMode == UISplitViewControllerDisplayModePrimaryOverlay || svc.displayMode == UISplitViewControllerDisplayModePrimaryHidden) {
        return UISplitViewControllerDisplayModeAllVisible;
    }
    return UISplitViewControllerDisplayModePrimaryHidden;
#endif
}
@end
