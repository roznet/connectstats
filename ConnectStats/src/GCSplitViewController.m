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
    [_primaryNavigationController release];
    [_secondaryNavigationController release];

    [super dealloc];
}

- (instancetype)initWithNibName:(NSString *)nibNameOrNil bundle:(NSBundle *)nibBundleOrNil
{
    self = [super initWithNibName:nibNameOrNil bundle:nibBundleOrNil];
    if (self) {
        // The legacy controllers are always created: calendar, stats and settings stay
        // legacy in both modes, and GCAppActionDelegate callers reach them.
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

/// The two columns: the modern list and detail when the modern UI is on (tester builds
/// only, `ui-modern-foundation.md`), else the legacy ones. Calendar, stats and settings
/// are the legacy screens in both modes; with the modern UI they open from the list's
/// bar buttons.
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
    UIBarButtonItem * stats = RZReturnAutorelease([[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"chart.bar"]
                                                                                    style:UIBarButtonItemStylePlain
                                                                                   target:self action:@selector(focusOnStatsSummary)]);
    stats.accessibilityLabel = NSLocalizedString(@"Stats", @"TabBar Title");
    UIBarButtonItem * settings = RZReturnAutorelease([[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"gearshape"]
                                                                                       style:UIBarButtonItemStylePlain
                                                                                      target:self action:@selector(modernSelectSettings)]);
    settings.accessibilityLabel = NSLocalizedString(@"Config", @"TabBar Title");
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
    // The switch is in Settings, pushed in the list column: show it again after the swap.
    BOOL settingsShown = [[self primaryNavigationController].viewControllers containsObject:self.settingsViewController];
    // Empty the old stacks first: a view controller can only sit in one navigation stack,
    // and the legacy list, detail and settings are reused.
    self.primaryNavigationController.viewControllers = @[ RZReturnAutorelease([[UIViewController alloc] init]) ];
    self.secondaryNavigationController.viewControllers = @[ RZReturnAutorelease([[UIViewController alloc] init]) ];
    [self installColumnsModern:wantModern];
    if (settingsShown) {
        [[self primaryNavigationController] pushViewController:self.settingsViewController animated:NO];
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

-(void)modernSelectCalendar{
    [self.calendarViewController showAndSelectDate:[[[GCAppGlobal organizer] currentActivity] date] ?: [NSDate date]];
    [self show:self.calendarViewController in:[self primaryNavigationController]];
}

-(void)modernSelectSettings{
    [self show:self.settingsViewController in:[self primaryNavigationController]];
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
/// list's stats button and "this week" card land here: the legacy stats, in the detail
/// column as the legacy iPad stats button does.
-(void)focusOnStatsSummary{
    if ([self isShowingModern]) {
        [self show:self.fieldListViewController in:[self secondaryNavigationController]];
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
        [self show:_settingsViewController in:[self primaryNavigationController]];
        [_settingsViewController showServices];
    }else{
        if ([[GCAppGlobal profile] profileRequireSetup]) {
            [self show:_settingsViewController in:[self primaryNavigationController]];
            [_settingsViewController showServices];
        }
    }
}

-(UINavigationController*)currentNavigationController{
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
