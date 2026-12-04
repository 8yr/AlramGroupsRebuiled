#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <unistd.h>

#pragma mark - Private interfaces

@interface MTAlarm : NSObject
- (NSString *)alarmIDString;
- (NSString *)title;
- (NSUInteger)hour;
- (NSUInteger)minute;
- (BOOL)isEnabled;
- (instancetype)initWithHour:(NSUInteger)hour minute:(NSUInteger)minute;
- (void)setTitle:(NSString *)title;
- (void)setEnabled:(BOOL)enabled;
@end

@interface MTAAlarmTableViewController : UITableViewController
@property (nonatomic, strong) id dataSource;
- (void)ag_installGroupsButton;
- (void)ag_installGroupsHeader;
- (void)ag_logState:(NSString *)where;
- (void)ag_showGroups:(id)sender;
- (void)ag_pickGroupForAlarmID:(NSString *)aid;
- (void)ag_newGroupThenAddAlarm:(NSString *)aid;
@end

#pragma mark - Model

@interface AGGroup : NSObject
@property (nonatomic, copy) NSString *gid;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, strong) NSMutableArray<NSString *> *alarmIDs;
@property (nonatomic, assign) BOOL enabled;
+ (instancetype)groupWithTitle:(NSString *)title;
+ (instancetype)groupFromDictionary:(NSDictionary *)d;
- (NSDictionary *)dictionaryRepresentation;
@end

@implementation AGGroup
+ (instancetype)groupWithTitle:(NSString *)title {
    AGGroup *g = [AGGroup new];
    g.gid = [[NSUUID UUID] UUIDString];
    g.title = title;
    g.alarmIDs = [NSMutableArray array];
    g.enabled = YES;
    return g;
}
+ (instancetype)groupFromDictionary:(NSDictionary *)d {
    AGGroup *g = [AGGroup new];
    g.gid = d[@"gid"] ?: [[NSUUID UUID] UUIDString];
    g.title = d[@"title"] ?: @"Group";
    g.alarmIDs = [NSMutableArray arrayWithArray:(d[@"alarmIDs"] ?: @[])];
    g.enabled = d[@"enabled"] ? [d[@"enabled"] boolValue] : YES;
    return g;
}
- (NSDictionary *)dictionaryRepresentation {
    return @{ @"gid": self.gid ?: @"",
              @"title": self.title ?: @"Group",
              @"enabled": @(self.enabled),
              @"alarmIDs": self.alarmIDs ?: @[] };
}
@end

@interface AGGroupsManager : NSObject
@property (nonatomic, strong) NSMutableArray<AGGroup *> *groups;
+ (instancetype)shared;
- (void)load;
- (void)save;
- (AGGroup *)createGroupWithTitle:(NSString *)title;
- (void)deleteGroup:(AGGroup *)group;
- (AGGroup *)groupForAlarmID:(NSString *)alarmID;
- (void)addAlarmID:(NSString *)alarmID toGroup:(AGGroup *)group;
- (void)removeAlarmID:(NSString *)alarmID;
@end

@implementation AGGroupsManager
+ (instancetype)shared {
    static AGGroupsManager *m; static dispatch_once_t once;
    dispatch_once(&once, ^{ m = [AGGroupsManager new]; [m load]; });
    return m;
}
- (void)load {
    NSArray *raw = [[NSUserDefaults standardUserDefaults] arrayForKey:@"AG16Groups"];
    self.groups = [NSMutableArray array];
    for (NSDictionary *d in raw) {
        if ([d isKindOfClass:[NSDictionary class]]) [self.groups addObject:[AGGroup groupFromDictionary:d]];
    }
}
- (void)save {
    NSMutableArray *arr = [NSMutableArray array];
    for (AGGroup *g in self.groups) [arr addObject:[g dictionaryRepresentation]];
    [[NSUserDefaults standardUserDefaults] setObject:arr forKey:@"AG16Groups"];
    [[NSUserDefaults standardUserDefaults] synchronize];
}
- (AGGroup *)createGroupWithTitle:(NSString *)title {
    AGGroup *g = [AGGroup groupWithTitle:title];
    [self.groups addObject:g];
    [self save];
    return g;
}
- (void)deleteGroup:(AGGroup *)group {
    if (group) [self.groups removeObject:group];
    [self save];
}
- (AGGroup *)groupForAlarmID:(NSString *)alarmID {
    if (!alarmID) return nil;
    for (AGGroup *g in self.groups) if ([g.alarmIDs containsObject:alarmID]) return g;
    return nil;
}
- (void)addAlarmID:(NSString *)alarmID toGroup:(AGGroup *)group {
    if (!alarmID || !group) return;
    [self removeAlarmID:alarmID];
    [group.alarmIDs addObject:alarmID];
    [self save];
}
- (void)removeAlarmID:(NSString *)alarmID {
    if (!alarmID) return;
    for (AGGroup *g in self.groups) [g.alarmIDs removeObject:alarmID];
    [self save];
}
@end

#pragma mark - Helpers

static NSArray *AGAlarmsFromVC(id vc) {
    @try {
        id ds = [vc valueForKey:@"dataSource"];
        id alarms = [ds valueForKey:@"alarms"];
        if ([alarms isKindOfClass:[NSArray class]]) return alarms;
    } @catch (__unused NSException *e) {}
    return @[];
}

static NSArray *AGSectionsFromVC(id vc) {
    Ivar iv = class_getInstanceVariable([vc class], "_sections");
    id secs = iv ? object_getIvar(vc, iv) : nil;
    return [secs isKindOfClass:[NSArray class]] ? secs : nil;
}

// The alarms list is the last section and its row count equals the alarms count.
static BOOL AGIsAlarmsSection(id vc, NSInteger section) {
    NSArray *secs = AGSectionsFromVC(vc);
    NSArray *alarms = AGAlarmsFromVC(vc);
    if (!secs || alarms.count == 0) return NO;
    return (section == (NSInteger)secs.count - 1);
}

@interface AGDisplayItem : NSObject
@property (nonatomic, assign) BOOL isHeader;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, assign) NSInteger alarmIndex;
@end
@implementation AGDisplayItem @end

static NSArray<AGDisplayItem *> *AGBuildItems(id vc) {
    NSArray *alarms = AGAlarmsFromVC(vc);
    AGGroupsManager *m = [AGGroupsManager shared];
    NSMutableArray<AGDisplayItem *> *items = [NSMutableArray array];
    NSMutableSet<NSNumber *> *used = [NSMutableSet set];

    for (AGGroup *g in m.groups) {
        NSMutableArray<NSNumber *> *rows = [NSMutableArray array];
        for (NSInteger i = 0; i < (NSInteger)alarms.count; i++) {
            MTAlarm *a = alarms[i];
            NSString *aid = [a alarmIDString];
            if ([g.alarmIDs containsObject:aid]) { [rows addObject:@(i)]; [used addObject:@(i)]; }
        }
        if (rows.count == 0) continue;
        AGDisplayItem *h = [AGDisplayItem new]; h.isHeader = YES; h.title = g.title ?: @"Group";
        [items addObject:h];
        for (NSNumber *n in rows) {
            AGDisplayItem *it = [AGDisplayItem new]; it.alarmIndex = n.integerValue; it.title = g.title; [items addObject:it];
        }
    }
    for (NSInteger i = 0; i < (NSInteger)alarms.count; i++) {
        if ([used containsObject:@(i)]) continue;
        AGDisplayItem *it = [AGDisplayItem new]; it.alarmIndex = i; [items addObject:it];
    }
    return items;
}

static UITableViewCell *AGHeaderCell(UITableView *tv, NSString *title) {
    static NSString *cid = @"AGHeaderCell";
    UITableViewCell *c = [tv dequeueReusableCellWithIdentifier:cid];
    if (!c) {
        c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cid];
        c.selectionStyle = UITableViewCellSelectionStyleNone;
        c.backgroundColor = [UIColor clearColor];
        c.textLabel.font = [UIFont boldSystemFontOfSize:13];
        c.textLabel.textColor = [UIColor secondaryLabelColor];
    }
    c.textLabel.text = [title uppercaseString];
    return c;
}

static NSString *AGAlarmTitle(MTAlarm *a) {
    NSString *t = nil;
    @try { t = [a title]; } @catch (__unused NSException *e) {}
    if (t.length == 0) t = [NSString stringWithFormat:@"%02lu:%02lu", (unsigned long)[a hour], (unsigned long)[a minute]];
    return t;
}
static NSString *AGAlarmTime(MTAlarm *a) {
    return [NSString stringWithFormat:@"%02lu:%02lu", (unsigned long)[a hour], (unsigned long)[a minute]];
}

static NSArray *AGAllAlarms(id mgr, id vc) {
    @try {
        id a = [mgr valueForKey:@"alarms"];
        if ([a isKindOfClass:[NSArray class]] && [a count] > 0) return a;
    } @catch (__unused NSException *e) {}
    return AGAlarmsFromVC(vc);
}

#pragma mark - Generate UI

@interface AGGenerateViewController : UIViewController <UIPickerViewDataSource, UIPickerViewDelegate>
@property (nonatomic, strong) AGGroup *group;
@property (nonatomic, weak) id alarmVC;
@property (nonatomic, strong) UIDatePicker *timePicker;
@property (nonatomic, strong) UIPickerView *picker;
@property (nonatomic, strong) UITextField *labelField;
@property (nonatomic, copy) NSArray<NSNumber *> *intervals;
- (instancetype)initWithGroup:(AGGroup *)g alarmVC:(id)vc;
@end

@implementation AGGenerateViewController
- (instancetype)initWithGroup:(AGGroup *)g alarmVC:(id)vc {
    self = [super init];
    if (self) {
        _group = g;
        _alarmVC = vc;
        _intervals = @[@5, @10, @15, @20, @30, @45, @60, @90, @120];
    }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Generate Alarms";
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel target:self action:@selector(cancel)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Generate" style:UIBarButtonItemStyleDone target:self action:@selector(generate)];

    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]]];

    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 8;
    stack.alignment = UIStackViewAlignmentFill;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:scroll.topAnchor constant:16],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.trailingAnchor constant:-16],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.bottomAnchor constant:-16],
        [stack.widthAnchor constraintEqualToAnchor:scroll.widthAnchor constant:-32]]];

    UILabel *l1 = [UILabel new]; l1.text = @"Label"; l1.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold]; l1.textColor = [UIColor secondaryLabelColor];
    self.labelField = [[UITextField alloc] init];
    self.labelField.borderStyle = UITextBorderStyleRoundedRect;
    self.labelField.placeholder = self.group.title;
    self.labelField.text = self.group.title;
    [stack addArrangedSubview:l1];
    [stack addArrangedSubview:self.labelField];
    [stack setCustomSpacing:16 afterView:self.labelField];

    UILabel *l2 = [UILabel new]; l2.text = @"First alarm time"; l2.font = l1.font; l2.textColor = [UIColor secondaryLabelColor];
    self.timePicker = [[UIDatePicker alloc] init];
    self.timePicker.datePickerMode = UIDatePickerModeTime;
    if (@available(iOS 14.0, *)) self.timePicker.preferredDatePickerStyle = UIDatePickerStyleWheels;
    NSDateComponents *dc = [[NSDateComponents alloc] init]; dc.hour = 7; dc.minute = 0;
    NSDate *def = [[NSCalendar currentCalendar] dateFromComponents:dc];
    if (def) self.timePicker.date = def;
    [stack addArrangedSubview:l2];
    [stack addArrangedSubview:self.timePicker];
    [stack setCustomSpacing:16 afterView:self.timePicker];

    UILabel *l3 = [UILabel new]; l3.text = @"Repetitions      •      Interval (minutes)"; l3.font = l1.font; l3.textColor = [UIColor secondaryLabelColor];
    self.picker = [[UIPickerView alloc] init];
    self.picker.dataSource = self;
    self.picker.delegate = self;
    [self.picker.heightAnchor constraintEqualToConstant:130].active = YES;
    [stack addArrangedSubview:l3];
    [stack addArrangedSubview:self.picker];
}
- (void)cancel { [self dismissViewControllerAnimated:YES completion:nil]; }
- (NSInteger)numberOfComponentsInPickerView:(UIPickerView *)p { return 2; }
- (NSInteger)pickerView:(UIPickerView *)p numberOfRowsInComponent:(NSInteger)c { return c == 0 ? 51 : (NSInteger)self.intervals.count; }
- (NSString *)pickerView:(UIPickerView *)p titleForRow:(NSInteger)row forComponent:(NSInteger)c {
    if (c == 0) return [NSString stringWithFormat:@"%ld rep%@", (long)row, row == 1 ? @"" : @"s"];
    return [NSString stringWithFormat:@"%ld min", (long)[self.intervals[row] integerValue]];
}
- (CGFloat)pickerView:(UIPickerView *)p widthForComponent:(NSInteger)c { return 150; }
- (void)generate {
    NSDateComponents *c = [[NSCalendar currentCalendar] components:(NSCalendarUnitHour | NSCalendarUnitMinute) fromDate:self.timePicker.date];
    NSInteger hour = c.hour, minute = c.minute;
    NSInteger reps = [self.picker selectedRowInComponent:0];
    NSInteger interval = [self.intervals[[self.picker selectedRowInComponent:1]] integerValue];
    if (interval <= 0) interval = 10;
    NSString *label = self.labelField.text.length ? self.labelField.text : self.group.title;
    id alarmManager = [self.alarmVC valueForKey:@"alarmManager"];
    NSInteger start = hour * 60 + minute;
    NSInteger made = 0;
    for (NSInteger i = 0; i <= reps; i++) {
        NSInteger total = start + i * interval;
        NSUInteger h = (NSUInteger)((total / 60) % 24);
        NSUInteger m = (NSUInteger)(total % 60);
        Class MTAlarmClass = NSClassFromString(@"MTAlarm");
        id alloced = ((id (*)(id, SEL))objc_msgSend)(MTAlarmClass, @selector(alloc));
        MTAlarm *al = ((id (*)(id, SEL, NSUInteger, NSUInteger))objc_msgSend)(alloced, @selector(initWithHour:minute:), h, m);
        [al setTitle:label];
        [al setEnabled:YES];
        if ([alarmManager respondsToSelector:@selector(addAlarm:)])
            ((id (*)(id, SEL, id))objc_msgSend)(alarmManager, @selector(addAlarm:), al);
        @try {
            NSString *aid = [al alarmIDString];
            if (aid.length) [self.group.alarmIDs addObject:aid];
        } @catch (__unused NSException *e) {}
        made++;
    }
    [[AGGroupsManager shared] save];
    @try { [[self.alarmVC valueForKey:@"dataSource"] performSelector:@selector(reloadAlarms)]; } @catch (__unused NSException *e) {}
    id avc = self.alarmVC;
    [self dismissViewControllerAnimated:YES completion:^{
        if ([avc respondsToSelector:@selector(tableView)]) [[(UITableViewController *)avc tableView] reloadData];
        UIAlertController *done = [UIAlertController alertControllerWithTitle:@"Done" message:[NSString stringWithFormat:@"Created %ld alarms.", (long)made] preferredStyle:UIAlertControllerStyleAlert];
        [done addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
        [avc presentViewController:done animated:YES completion:nil];
    }];
}
@end

#pragma mark - Groups UI

@interface AGGroupsViewController : UITableViewController
@property (nonatomic, weak) id alarmVC;
- (instancetype)initWithAlarmVC:(id)vc;
- (void)generateAlarmsForGroup:(AGGroup *)g;
- (void)toggleGroup:(AGGroup *)g;
- (void)deleteGroupAndAlarms:(AGGroup *)g;
- (BOOL)groupAnyEnabled:(AGGroup *)g;
- (void)setGroup:(AGGroup *)g enabled:(BOOL)enabled;
- (void)groupSwitchChanged:(UISwitch *)sw;
@end

@implementation AGGroupsViewController
- (instancetype)initWithAlarmVC:(id)vc {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (self) _alarmVC = vc;
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Groups";
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(done)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(addGroup)];
    self.tableView.allowsMultipleSelectionDuringEditing = NO;
}
- (void)done { [self dismissViewControllerAnimated:YES completion:nil]; }
- (AGGroupsManager *)mgr { return [AGGroupsManager shared]; }
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return [self mgr].groups.count; }
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    static NSString *cid = @"AGGroupCell";
    UITableViewCell *c = [tv dequeueReusableCellWithIdentifier:cid];
    if (!c) c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cid];
    AGGroup *g = [self mgr].groups[ip.row];
    NSArray *all = AGAllAlarms([self.alarmVC valueForKey:@"alarmManager"], self.alarmVC);
    NSInteger count = 0;
    for (MTAlarm *a in all) {
        if ([g.alarmIDs containsObject:[a alarmIDString]]) count++;
    }
    c.textLabel.text = g.title;
    c.detailTextLabel.text = [NSString stringWithFormat:@"%ld alarm%@  •  %@", (long)count, count == 1 ? @"" : @"s", g.enabled ? @"On" : @"Off"];
    UISwitch *sw = [[UISwitch alloc] init];
    sw.on = g.enabled;
    sw.tag = ip.row;
    [sw addTarget:self action:@selector(groupSwitchChanged:) forControlEvents:UIControlEventValueChanged];
    c.accessoryView = sw;
    return c;
}
- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    AGGroup *g = [self mgr].groups[ip.row];
    BOOL anyEnabled = g.enabled;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:g.title message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [a addAction:[UIAlertAction actionWithTitle:@"View Alarms" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){ [self showAlarmsForGroup:g]; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Generate Alarms…" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){ [self generateAlarmsForGroup:g]; }]];
    [a addAction:[UIAlertAction actionWithTitle:(anyEnabled ? @"Disable Group" : @"Enable Group") style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){ [self toggleGroup:g]; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Rename" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){ [self renameGroup:g]; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Remove All Alarms" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x){ [g.alarmIDs removeAllObjects]; [[self mgr] save]; [self refresh]; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Delete Group & Alarms" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x){ [self deleteGroupAndAlarms:g]; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.sourceView = self.view;
    a.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width/2, self.view.bounds.size.height/2, 1, 1);
    [self presentViewController:a animated:YES completion:nil];
}
- (void)tableView:(UITableView *)tv commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)ip {
    if (style == UITableViewCellEditingStyleDelete) {
        AGGroup *g = [self mgr].groups[ip.row];
        [self deleteGroupAndAlarms:g];
    }
}
- (void)addGroup {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"New Group" message:nil preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *tf){ tf.placeholder = @"Group name"; }];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Create" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){
        NSString *t = a.textFields.firstObject.text;
        if (t.length == 0) t = @"Group";
        [[self mgr] createGroupWithTitle:t];
        [self refresh];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}
- (void)renameGroup:(AGGroup *)g {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Rename Group" message:nil preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *tf){ tf.text = g.title; }];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Save" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){
        NSString *t = a.textFields.firstObject.text; if (t.length == 0) return;
        g.title = t; [[self mgr] save]; [self refresh];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}
- (void)showAlarmsForGroup:(AGGroup *)g {
    NSMutableArray *list = [NSMutableArray array];
    for (MTAlarm *a in AGAlarmsFromVC(self.alarmVC)) {
        if ([g.alarmIDs containsObject:[a alarmIDString]]) [list addObject:a];
    }
    UIAlertController *a = [UIAlertController alertControllerWithTitle:g.title message:(list.count ? [NSString stringWithFormat:@"%ld alarms", (long)list.count] : @"No alarms yet") preferredStyle:UIAlertControllerStyleActionSheet];
    for (MTAlarm *al in list) {
        NSString *t = [NSString stringWithFormat:@"%@  •  %@", AGAlarmTime(al), AGAlarmTitle(al)];
        NSString *aid = [al alarmIDString];
        [a addAction:[UIAlertAction actionWithTitle:t style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){
            [g.alarmIDs removeObject:aid]; [[self mgr] save]; [self refresh];
        }]];
    }
    [a addAction:[UIAlertAction actionWithTitle:@"Close" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.sourceView = self.view;
    a.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width/2, self.view.bounds.size.height/2, 1, 1);
    [self presentViewController:a animated:YES completion:nil];
}
- (void)refresh {
    [self.tableView reloadData];
    if ([self.alarmVC respondsToSelector:@selector(tableView)]) {
        UITableView *tv = [(UITableViewController *)self.alarmVC tableView];
        [tv reloadData];
    }
}
- (void)generateAlarmsForGroup:(AGGroup *)g {
    AGGenerateViewController *vc = [[AGGenerateViewController alloc] initWithGroup:g alarmVC:self.alarmVC];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)toggleGroup:(AGGroup *)g { [self setGroup:g enabled:!g.enabled]; [self.tableView reloadData]; }

- (void)deleteGroupAndAlarms:(AGGroup *)g {
    id alarmManager = [self.alarmVC valueForKey:@"alarmManager"];
    NSArray *all = AGAllAlarms(alarmManager, self.alarmVC);
    for (MTAlarm *al in all) {
        if ([g.alarmIDs containsObject:[al alarmIDString]]) {
            @try {
                if ([alarmManager respondsToSelector:@selector(removeAlarm:)])
                    ((id (*)(id, SEL, id))objc_msgSend)(alarmManager, @selector(removeAlarm:), al);
            } @catch (__unused NSException *e) {}
        }
    }
    [[self mgr] deleteGroup:g];
    @try { [[self.alarmVC valueForKey:@"dataSource"] performSelector:@selector(reloadAlarms)]; } @catch (__unused NSException *e) {}
    [self refresh];
}

- (BOOL)groupAnyEnabled:(AGGroup *)g {
    for (MTAlarm *al in AGAllAlarms([self.alarmVC valueForKey:@"alarmManager"], self.alarmVC)) {
        if ([g.alarmIDs containsObject:[al alarmIDString]] && [al isEnabled]) return YES;
    }
    return NO;
}

- (void)setGroup:(AGGroup *)g enabled:(BOOL)enabled {
    g.enabled = enabled;
    [[self mgr] save];
    id alarmManager = [self.alarmVC valueForKey:@"alarmManager"];
    id dataSource = [self.alarmVC valueForKey:@"dataSource"];
    for (MTAlarm *al in AGAllAlarms(alarmManager, self.alarmVC)) {
        if (![g.alarmIDs containsObject:[al alarmIDString]]) continue;
        @try {
            if ([al isEnabled] == enabled) continue;
            id m = ((id (*)(id, SEL))objc_msgSend)(al, @selector(mutableCopy));
            ((void (*)(id, SEL, BOOL))objc_msgSend)(m, @selector(setEnabled:), enabled);
            if ([dataSource respondsToSelector:@selector(updateAlarm:reload:)])
                ((id (*)(id, SEL, id, BOOL))objc_msgSend)(dataSource, @selector(updateAlarm:reload:), m, YES);
            else if ([alarmManager respondsToSelector:@selector(updateAlarm:)])
                ((id (*)(id, SEL, id))objc_msgSend)(alarmManager, @selector(updateAlarm:), m);
        } @catch (__unused NSException *e) {}
    }
    @try { [dataSource performSelector:@selector(reloadAlarms)]; } @catch (__unused NSException *e) {}
    if ([self.alarmVC respondsToSelector:@selector(tableView)]) [[(UITableViewController *)self.alarmVC tableView] reloadData];
}

- (void)groupSwitchChanged:(UISwitch *)sw {
    if (sw.tag < 0 || sw.tag >= (NSInteger)[self mgr].groups.count) return;
    AGGroup *g = [self mgr].groups[sw.tag];
    [self setGroup:g enabled:sw.on];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tv trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)ip {
    AGGroup *g = [self mgr].groups[ip.row];
    UIContextualAction *del = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:@"Delete" handler:^(UIContextualAction *ac, UIView *v, void (^completion)(BOOL)) {
        [self deleteGroupAndAlarms:g];
        completion(YES);
    }];
    return [UISwipeActionsConfiguration configurationWithActions:@[del]];
}
@end

#pragma mark - Hooks

%ctor {
    NSString *p = [NSTemporaryDirectory() stringByAppendingPathComponent:@"ag16_loaded.txt"];
    [[NSString stringWithFormat:@"loaded pid=%d", getpid()] writeToFile:p atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

%hook MTAAlarmTableViewController

%new - (void)ag_installGroupsButton {
    UIBarButtonItem *btn = [[UIBarButtonItem alloc] initWithTitle:@"Groups" style:UIBarButtonItemStylePlain target:self action:@selector(ag_showGroups:)];
    btn.enabled = YES;
    self.navigationItem.leftBarButtonItem = btn;
}

%new - (void)ag_installGroupsHeader {
    UIView *hv = self.tableView.tableHeaderView;
    if (hv && hv.tag == 0x41473136) return; // already installed
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.tag = 0x41473136;
    b.frame = CGRectMake(0, 0, self.tableView.bounds.size.width, 46);
    [b setTitle:@"  Alarm Groups  ›" forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    if (@available(iOS 13.0, *)) {
        b.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    }
    [b addTarget:self action:@selector(ag_showGroups:) forControlEvents:UIControlEventTouchUpInside];
    self.tableView.tableHeaderView = b;
}

%new - (void)ag_logState:(NSString *)where {
    NSString *s = [NSString stringWithFormat:@"%@ vc=%@ navCtrl=%@ hidden=%d left=%@ right=%@ header=%@",
        where,
        NSStringFromClass([self class]),
        self.navigationController ? NSStringFromClass([self.navigationController class]) : @"nil",
        self.navigationController ? (int)self.navigationController.navigationBar.hidden : -1,
        self.navigationItem.leftBarButtonItem.title ?: @"nil",
        self.navigationItem.rightBarButtonItem.title ?: @"nil",
        self.tableView.tableHeaderView ? NSStringFromClass([self.tableView.tableHeaderView class]) : @"nil"];
    NSString *p = [NSTemporaryDirectory() stringByAppendingPathComponent:@"ag16_state.txt"];
    NSString *old = [NSString stringWithContentsOfFile:p encoding:NSUTF8StringEncoding error:nil] ?: @"";
    [[old stringByAppendingFormat:@"%@\n", s] writeToFile:p atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

- (void)viewDidLoad { %orig; [self ag_installGroupsButton]; [self ag_installGroupsHeader]; }
- (void)viewWillAppear:(BOOL)animated { %orig; [self ag_installGroupsButton]; [self ag_installGroupsHeader]; }
- (void)viewDidAppear:(BOOL)animated { %orig; [self ag_installGroupsButton]; [self ag_installGroupsHeader]; [self ag_logState:@"viewDidAppear"]; }

%new - (void)ag_showGroups:(id)sender {
    AGGroupsViewController *vc = [[AGGroupsViewController alloc] initWithAlarmVC:self];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    [self presentViewController:nav animated:YES completion:nil];
}

%new - (void)ag_pickGroupForAlarmID:(NSString *)aid {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Group" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    for (AGGroup *g in [AGGroupsManager shared].groups) {
        [sheet addAction:[UIAlertAction actionWithTitle:g.title style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){
            [[AGGroupsManager shared] addAlarmID:aid toGroup:g];
            [self.tableView reloadData];
        }]];
    }
    AGGroup *cur = [[AGGroupsManager shared] groupForAlarmID:aid];
    if (cur) {
        [sheet addAction:[UIAlertAction actionWithTitle:@"Remove from Group" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x){
            [[AGGroupsManager shared] removeAlarmID:aid];
            [self.tableView reloadData];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"New Group…" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){
        [self ag_newGroupThenAddAlarm:aid];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = self.view;
    sheet.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width/2, self.view.bounds.size.height/2, 1, 1);
    [self presentViewController:sheet animated:YES completion:nil];
}

%new - (void)ag_newGroupThenAddAlarm:(NSString *)aid {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"New Group" message:nil preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *tf){ tf.placeholder = @"Group name"; }];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Create" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){
        NSString *t = a.textFields.firstObject.text; if (t.length == 0) t = @"Group";
        AGGroup *g = [[AGGroupsManager shared] createGroupWithTitle:t];
        [[AGGroupsManager shared] addAlarmID:aid toGroup:g];
        [self.tableView reloadData];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)section {
    if (AGIsAlarmsSection(self, section)) return (NSInteger)AGBuildItems(self).count;
    return %orig;
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    if (AGIsAlarmsSection(self, ip.section)) {
        NSArray<AGDisplayItem *> *items = AGBuildItems(self);
        if (ip.row >= 0 && ip.row < (NSInteger)items.count) {
            AGDisplayItem *it = items[ip.row];
            if (it.isHeader) return AGHeaderCell(tv, it.title);
            return %orig(tv, [NSIndexPath indexPathForRow:it.alarmIndex inSection:ip.section]);
        }
    }
    return %orig;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    if (AGIsAlarmsSection(self, ip.section)) {
        NSArray<AGDisplayItem *> *items = AGBuildItems(self);
        if (ip.row >= 0 && ip.row < (NSInteger)items.count) {
            AGDisplayItem *it = items[ip.row];
            [tv deselectRowAtIndexPath:ip animated:NO];
            if (it.isHeader) return;
            %orig(tv, [NSIndexPath indexPathForRow:it.alarmIndex inSection:ip.section]);
            return;
        }
    }
    %orig;
}

- (BOOL)tableView:(UITableView *)tv canEditRowAtIndexPath:(NSIndexPath *)ip {
    if (AGIsAlarmsSection(self, ip.section)) {
        NSArray<AGDisplayItem *> *items = AGBuildItems(self);
        if (ip.row >= 0 && ip.row < (NSInteger)items.count) {
            AGDisplayItem *it = items[ip.row];
            if (it.isHeader) return NO;
            return %orig(tv, [NSIndexPath indexPathForRow:it.alarmIndex inSection:ip.section]);
        }
    }
    return %orig;
}

- (UITableViewCellEditingStyle)tableView:(UITableView *)tv editingStyleForRowAtIndexPath:(NSIndexPath *)ip {
    if (AGIsAlarmsSection(self, ip.section)) {
        NSArray<AGDisplayItem *> *items = AGBuildItems(self);
        if (ip.row >= 0 && ip.row < (NSInteger)items.count) {
            AGDisplayItem *it = items[ip.row];
            if (it.isHeader) return UITableViewCellEditingStyleNone;
            return %orig(tv, [NSIndexPath indexPathForRow:it.alarmIndex inSection:ip.section]);
        }
    }
    return %orig;
}

- (void)tableView:(UITableView *)tv commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)ip {
    if (AGIsAlarmsSection(self, ip.section)) {
        NSArray<AGDisplayItem *> *items = AGBuildItems(self);
        if (ip.row >= 0 && ip.row < (NSInteger)items.count) {
            AGDisplayItem *it = items[ip.row];
            if (it.isHeader) return;
            %orig(tv, style, [NSIndexPath indexPathForRow:it.alarmIndex inSection:ip.section]);
            return;
        }
    }
    %orig;
}

%new
- (UIContextMenuConfiguration *)tableView:(UITableView *)tv contextMenuConfigurationForRowAtIndexPath:(NSIndexPath *)ip point:(CGPoint)pt {
    if (!AGIsAlarmsSection(self, ip.section)) return nil;
    NSArray<AGDisplayItem *> *items = AGBuildItems(self);
    if (ip.row < 0 || ip.row >= (NSInteger)items.count) return nil;
    AGDisplayItem *it = items[ip.row];
    if (it.isHeader) return nil;
    MTAlarm *alarm = AGAlarmsFromVC(self)[it.alarmIndex];
    NSString *aid = [alarm alarmIDString];
    return [UIContextMenuConfiguration configurationWithIdentifier:nil previewProvider:nil actionProvider:^UIMenu *(NSArray<UIMenuElement *> *suggested) {
        UIAction *act = [UIAction actionWithTitle:@"Add to Group" image:nil identifier:nil handler:^(UIAction *a){
            [self ag_pickGroupForAlarmID:aid];
        }];
        return [UIMenu menuWithTitle:@"" children:@[act]];
    }];
}

%end
