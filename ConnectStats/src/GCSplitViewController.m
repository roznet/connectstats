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

@interface GCSplitViewController ()

@property (nonatomic,retain) GCModernActivityListViewController * listViewController;
@property (nonatomic,retain) GCModernActivityDetailViewController * detailViewController;
/// Created on first use, then kept, so each keeps its state between visits.
@property (nonatomic,retain) GCModernCalendarViewController * calendarViewController;
@property (nonatomic,retain) GCModernStatsViewController * statsViewController;
@property (nonatomic,retain) GCModernSettingsViewController * settingsViewController;
/// The two columns' navigation controllers, kept here: when the split collapses (narrow
/// window) `viewControllers` holds only the primary one.
@property (nonatomic,retain) UINavigationController * primaryNavigationController;
@property (nonatomic,retain) UINavigationController * secondaryNavigationController;

@end

@implementation GCSplitViewController

-(void)dealloc{
    [_listViewController release];
    [_detailViewController release];
    [_calendarViewController release];
    [_statsViewController release];
    [_settingsViewController release];
    [_primaryNavigationController release];
    [_secondaryNavigationController release];

    [super dealloc];
}

- (instancetype)initWithNibName:(NSString *)nibNameOrNil bundle:(NSBundle *)nibBundleOrNil
{
    self = [super initWithNibName:nibNameOrNil bundle:nibBundleOrNil];
    if (self) {
        self.listViewController = RZReturnAutorelease([[GCModernActivityListViewController alloc] init]);
        self.listViewController.navigationItem.leftBarButtonItems = [self listBarButtons];
        self.detailViewController = RZReturnAutorelease([[GCModernActivityDetailViewController alloc] init]);
        self.detailViewController.navigationItem.leftBarButtonItem = self.displayModeButtonItem;
        self.detailViewController.navigationItem.leftItemsSupplementBackButton = YES;

        self.primaryNavigationController = RZReturnAutorelease([[UINavigationController alloc] initWithRootViewController:self.listViewController]);
        self.secondaryNavigationController = RZReturnAutorelease([[UINavigationController alloc] initWithRootViewController:self.detailViewController]);
        self.viewControllers = @[ self.primaryNavigationController, self.secondaryNavigationController ];

        self.preferredDisplayMode = UISplitViewControllerDisplayModeAutomatic;
        self.presentsWithGesture = true;
    }
    return self;
}

-(NSArray<UIBarButtonItem*>*)listBarButtons{
    UIBarButtonItem * calendar = RZReturnAutorelease([[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"calendar"]
                                                                                       style:UIBarButtonItemStylePlain
                                                                                      target:self action:@selector(selectCalendar)]);
    calendar.accessibilityLabel = NSLocalizedString(@"Calendar", @"TabBar Title");
    calendar.accessibilityIdentifier = @"tab.calendar";
    UIBarButtonItem * stats = RZReturnAutorelease([[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"chart.bar"]
                                                                                    style:UIBarButtonItemStylePlain
                                                                                   target:self action:@selector(focusOnStatsSummary)]);
    stats.accessibilityLabel = NSLocalizedString(@"Stats", @"TabBar Title");
    stats.accessibilityIdentifier = @"tab.stats";
    UIBarButtonItem * settings = RZReturnAutorelease([[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"gearshape"]
                                                                                       style:UIBarButtonItemStylePlain
                                                                                      target:self action:@selector(selectSettings)]);
    settings.accessibilityLabel = NSLocalizedString(@"Config", @"TabBar Title");
    settings.accessibilityIdentifier = @"tab.settings";
    return @[calendar, stats, settings];
}

#pragma mark - Calendar, stats and settings

-(GCModernCalendarViewController*)calendarViewController{
    if (_calendarViewController == nil) {
        _calendarViewController = [[GCModernCalendarViewController alloc] init];
    }
    return _calendarViewController;
}

-(GCModernStatsViewController*)statsViewController{
    if (_statsViewController == nil) {
        _statsViewController = [[GCModernStatsViewController alloc] init];
        // In the detail column, with the button that shows or hides the list column.
        _statsViewController.navigationItem.leftBarButtonItem = self.displayModeButtonItem;
        _statsViewController.navigationItem.leftItemsSupplementBackButton = YES;
    }
    return _statsViewController;
}

-(GCModernSettingsViewController*)settingsViewController{
    if (_settingsViewController == nil) {
        _settingsViewController = [[GCModernSettingsViewController alloc] init];
    }
    return _settingsViewController;
}

/// A screen in its column (`GCSplitPlacement`): calendar and settings in the list column,
/// stats in the detail column, everything in the list column when collapsed.
-(void)show:(UIViewController*)controller screen:(GCSplitScreen)screen animated:(BOOL)animated{
    GCSplitColumn column = [GCSplitPlacement columnFor:screen collapsed:self.isCollapsed];
    UINavigationController * nav = column == GCSplitColumnPrimary ? self.primaryNavigationController : self.secondaryNavigationController;
    [GCSplitPlacement show:controller in:nav animated:animated];
}

-(void)selectCalendar{
    // As the calendar tab on iPhone: open on the current activity's day.
    [self.calendarViewController showCurrentActivity];
    [self show:self.calendarViewController screen:GCSplitScreenCalendar animated:YES];
}

-(void)selectSettings{
    [self show:self.settingsViewController screen:GCSplitScreenSettings animated:YES];
}

/// First run or incomplete profile: the services screen.
-(void)showSettingsServices{
    [self show:self.settingsViewController screen:GCSplitScreenSettings animated:NO];
    [self.settingsViewController showServices];
}

#pragma mark - Life cycle

-(void)viewDidAppear:(BOOL)animated{
    [super viewDidAppear:animated];

    [GCAppGlobal startSuccessful];
}

-(void)viewDidLoad{
    [super viewDidLoad];
    [self startWorkflow];
}

-(void)updateBadge:(NSUInteger)count{

}

#pragma mark - GCAppActionDelegate

/// The current activity in the detail column: back to its root, then reload.
-(void)showDetailForCurrentActivity{
    UINavigationController * detailNav = self.secondaryNavigationController;
    if (self.isCollapsed) {
        // Collapsed, the detail column's navigation controller sits in the list column's
        // stack when on screen. Bring it back on top (above a calendar or stats pushed over
        // it), or show it again if it was popped.
        UINavigationController * primary = self.primaryNavigationController;
        if ([primary.viewControllers containsObject:detailNav]) {
            [primary popToViewController:detailNav animated:YES];
        }else{
            [self showDetailViewController:detailNav sender:self];
        }
    }
    [detailNav popToRootViewControllerAnimated:YES];
    [detailNav setNavigationBarHidden:NO animated:YES];
    [self.detailViewController showCurrentActivity];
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
    [self focusOnActivityList];
}

/// The list's stats button and "this week" card land here.
-(void)focusOnStatsSummary{
    [self show:self.statsViewController screen:GCSplitScreenStats animated:YES];
}

-(void)focusOnActivityList{
    [self.primaryNavigationController popToRootViewControllerAnimated:YES];
}

-(void)login{
    [self focusOnActivityList];
    [[GCAppGlobal web] garminLogin];
    [self.listViewController beginRefreshing];
    dispatch_async([GCAppGlobal worker], ^(){
        [GCAppGlobal searchRecentActivities];
    });
}

-(void)beginRefreshing{
    [self focusOnActivityList];
    [self.listViewController beginRefreshing];
}

-(void)logout{
    [self focusOnActivityList];
    [[GCAppGlobal web] garminLogout];
    [self.listViewController beginRefreshing];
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
/// column. A collapsed split (slide over) shows only the list column, so that one.
-(UINavigationController*)currentNavigationController{
    return self.isCollapsed ? self.primaryNavigationController : self.secondaryNavigationController;
}

- (UISplitViewControllerDisplayMode)targetDisplayModeForActionInSplitViewController:(UISplitViewController *)svc {
    if (svc.displayMode == UISplitViewControllerDisplayModeOneOverSecondary || svc.displayMode == UISplitViewControllerDisplayModeSecondaryOnly) {
        return UISplitViewControllerDisplayModeOneBesideSecondary;
    }
    return UISplitViewControllerDisplayModeSecondaryOnly;
}
@end
