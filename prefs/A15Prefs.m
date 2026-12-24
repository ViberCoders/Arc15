#import "../tweak/A15Common.h"
#import <objc/message.h>
#import <notify.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface PSSpecifier : NSObject
@end
@interface PSViewController : UIViewController
@end
@interface PSListController : PSViewController {
    NSArray *_specifiers;
}
- (NSArray *)loadSpecifiersFromPlistName:(NSString *)name target:(id)target;
- (void)reloadSpecifiers;
@end

static NSArray<NSDictionary *> *loadButtons(void) {
    CFPreferencesAppSynchronize(A15_DOMAIN);
    id v = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("buttons"), A15_DOMAIN));
    if (![v isKindOfClass:NSArray.class]) return A15DefaultButtons();
    NSMutableArray *ok = [NSMutableArray new];
    for (id b in v) if (A15ButtonValid(b)) [ok addObject:b];
    return ok;
}
static void saveButtons(NSArray *b) {
    CFPreferencesSetAppValue(CFSTR("buttons"), (__bridge CFArrayRef)b, A15_DOMAIN);
    CFPreferencesAppSynchronize(A15_DOMAIN);
    notify_post(A15_CHANGED);
}
static id obj(id o, NSString *sel) {
    SEL s = NSSelectorFromString(sel);
    return [o respondsToSelector:s] ? ((id (*)(id, SEL))objc_msgSend)(o, s) : nil;
}
static NSString *appName(NSString *bid) {
    Class c = NSClassFromString(@"LSApplicationProxy");
    SEL s = NSSelectorFromString(@"applicationProxyForIdentifier:");
    id p = [c respondsToSelector:s] ? ((id (*)(id, SEL, id))objc_msgSend)(c, s, bid) : nil;
    return obj(p, @"localizedName") ?: bid;
}

static BOOL appInstalled(NSString *bid) {
    id ws = obj(NSClassFromString(@"LSApplicationWorkspace"), @"defaultWorkspace");
    SEL s = NSSelectorFromString(@"applicationIsInstalled:");
    return ![ws respondsToSelector:s] || ((BOOL (*)(id, SEL, id))objc_msgSend)(ws, s, bid);
}
static NSString *buttonTitle(NSDictionary *b) {
    if ([b[@"type"] isEqual:@"app"]) return appName(b[@"bundleID"]);
    if ([b[@"type"] isEqual:@"remote"]) return [NSString stringWithFormat:@"Remote Companion: Button %ld", (long)A15RemoteNumber(b)];
    return A15ActionInfo(b[@"type"])[1];
}

#pragma mark App picker

@interface A15AppPicker : UITableViewController <UISearchResultsUpdating>
@property (nonatomic, copy) void (^picked)(NSString *bid);
@end
@implementation A15AppPicker {
    NSArray<NSArray<NSString *> *> *_all, *_shown;   // name, bundle ID
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Choose an App";
    UISearchController *sc = [[UISearchController alloc] initWithSearchResultsController:nil];
    sc.searchResultsUpdater = self;
    sc.obscuresBackgroundDuringPresentation = NO;
    self.navigationItem.searchController = sc;
    self.definesPresentationContext = YES;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSMutableArray *found = [NSMutableArray new];
        id ws = obj(NSClassFromString(@"LSApplicationWorkspace"), @"defaultWorkspace");
        for (id p in (NSArray *)obj(ws, @"allInstalledApplications")) {
            NSString *bid = obj(p, @"applicationIdentifier"), *name = obj(p, @"localizedName");
            NSArray *tags = obj(p, @"appTags");
            if (!bid.length || !name.length) continue;
            if ([tags isKindOfClass:NSArray.class] && [tags containsObject:@"hidden"]) continue;
            [found addObject:@[name, bid]];
        }
        [found sortUsingComparator:^(NSArray *a, NSArray *b) { return [a[0] localizedCaseInsensitiveCompare:b[0]]; }];
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_all = self->_shown = found;
            [self.tableView reloadData];
        });
    });
}
- (void)updateSearchResultsForSearchController:(UISearchController *)sc {
    NSString *q = sc.searchBar.text;
    _shown = !q.length ? _all : [_all filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSArray *a, id _) {
        return [a[0] localizedCaseInsensitiveContainsString:q] || [a[1] localizedCaseInsensitiveContainsString:q];
    }]];
    [self.tableView reloadData];
}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return _shown.count; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [t dequeueReusableCellWithIdentifier:@"a"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"a"];
    c.textLabel.text = _shown[ip.row][0];
    c.detailTextLabel.text = _shown[ip.row][1];
    c.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    c.imageView.image = A15AppIcon(_shown[ip.row][1], 0);
    return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip { if (_picked) _picked(_shown[ip.row][1]); }
@end

#pragma mark Remote Companion button picker

@interface A15RemotePicker : UITableViewController
@property (nonatomic, copy) void (^picked)(NSInteger number);
@end
@implementation A15RemotePicker
- (void)viewDidLoad { [super viewDidLoad]; self.title = @"Remote Companion"; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return A15_REMOTE_COUNT; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    return @"In Remote Companion, add the ARC15 trigger with the same number and give it any actions you like.";
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [t dequeueReusableCellWithIdentifier:@"r"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"r"];
    c.textLabel.text = [NSString stringWithFormat:@"Button %ld", (long)ip.row + 1];
    c.imageView.image = [UIImage systemImageNamed:A15RemoteSymbol(ip.row + 1)];
    return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip { if (_picked) _picked(ip.row + 1); }
@end

#pragma mark Action picker

@interface A15ActionPicker : UITableViewController
@property (nonatomic, copy) void (^picked)(NSDictionary *button);
@end
@implementation A15ActionPicker {
    NSArray<NSArray<NSString *> *> *_actions;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Add Button";
    BOOL remote = A15RemoteInstalled();
    _actions = [A15ActionTable() filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSArray *a, id _) {
        return remote || ![a[0] isEqual:@"remote"];
    }]];
}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return _actions.count; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [t dequeueReusableCellWithIdentifier:@"k"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"k"];
    NSArray *a = _actions[ip.row];
    c.textLabel.text = a[1];
    c.imageView.image = [UIImage systemImageNamed:a[2]];
    c.accessoryType = [@[@"app", @"remote"] containsObject:a[0]] ? UITableViewCellAccessoryDisclosureIndicator : UITableViewCellAccessoryNone;
    return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    NSString *type = _actions[ip.row][0];
    void (^cb)(NSDictionary *) = _picked;
    if ([type isEqual:@"remote"]) {
        A15RemotePicker *r = [[A15RemotePicker alloc] initWithStyle:UITableViewStyleInsetGrouped];
        r.picked = ^(NSInteger n) { if (cb) cb(@{@"type":@"remote", @"number":@(n)}); };
        [self.navigationController pushViewController:r animated:YES];
        return;
    }
    if (![type isEqual:@"app"]) { if (cb) cb(@{@"type":type}); return; }
    A15AppPicker *p = [[A15AppPicker alloc] initWithStyle:UITableViewStylePlain];
    p.picked = ^(NSString *bid) { if (cb) cb(@{@"type":@"app", @"bundleID":bid}); };
    [self.navigationController pushViewController:p animated:YES];
}
@end

#pragma mark Button list

@interface A15ButtonsController : PSViewController <UITableViewDataSource, UITableViewDelegate>
@end
@implementation A15ButtonsController {
    UITableView *_table;
    NSMutableArray<NSDictionary *> *_buttons;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Buttons";
    _buttons = [loadButtons() mutableCopy];
    _table = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleInsetGrouped];
    _table.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _table.dataSource = self;
    _table.delegate = self;
    _table.editing = YES;
    _table.allowsSelectionDuringEditing = YES;
    [self.view addSubview:_table];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return 2; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return s == 0 ? _buttons.count : 1; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [t dequeueReusableCellWithIdentifier:@"b"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"b"];
    if (ip.section == 1) {
        c.textLabel.text = @"Add Button";
        c.textLabel.textColor = UIColor.systemBlueColor;
        c.imageView.image = [UIImage systemImageNamed:@"plus"];
        return c;
    }
    NSDictionary *b = _buttons[ip.row];
    NSString *symbol = [b[@"type"] isEqual:@"remote"] ? A15RemoteSymbol(A15RemoteNumber(b)) : A15ActionInfo(b[@"type"])[2];
    c.textLabel.textColor = UIColor.labelColor;
    c.textLabel.text = buttonTitle(b);
    c.imageView.image = A15AppIcon(b[@"bundleID"], 0) ?: [UIImage systemImageNamed:symbol ?: @"questionmark"];
    return c;
}
- (BOOL)tableView:(UITableView *)t canEditRowAtIndexPath:(NSIndexPath *)ip { return ip.section == 0; }
- (BOOL)tableView:(UITableView *)t canMoveRowAtIndexPath:(NSIndexPath *)ip { return ip.section == 0; }
- (NSIndexPath *)tableView:(UITableView *)t targetIndexPathForMoveFromRowAtIndexPath:(NSIndexPath *)a toProposedIndexPath:(NSIndexPath *)b {
    return b.section == 0 ? b : [NSIndexPath indexPathForRow:_buttons.count - 1 inSection:0];
}
- (void)tableView:(UITableView *)t moveRowAtIndexPath:(NSIndexPath *)a toIndexPath:(NSIndexPath *)b {
    NSDictionary *d = _buttons[a.row];
    [_buttons removeObjectAtIndex:a.row];
    [_buttons insertObject:d atIndex:b.row];
    saveButtons(_buttons);
}
- (void)tableView:(UITableView *)t commitEditingStyle:(UITableViewCellEditingStyle)e forRowAtIndexPath:(NSIndexPath *)ip {
    if (e != UITableViewCellEditingStyleDelete) return;
    [_buttons removeObjectAtIndex:ip.row];
    [t deleteRowsAtIndexPaths:@[ip] withRowAnimation:UITableViewRowAnimationAutomatic];
    saveButtons(_buttons);
}
- (BOOL)tableView:(UITableView *)t shouldHighlightRowAtIndexPath:(NSIndexPath *)ip { return ip.section == 1; }
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    if (ip.section != 1) return;
    A15ActionPicker *p = [[A15ActionPicker alloc] initWithStyle:UITableViewStyleInsetGrouped];
    __weak typeof(self) weak = self;
    p.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel target:self action:@selector(closeSheet)];
    p.picked = ^(NSDictionary *b) { [weak add:b]; };
    [self presentViewController:[[UINavigationController alloc] initWithRootViewController:p] animated:YES completion:nil];
}
- (void)closeSheet { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)add:(NSDictionary *)b {
    [_buttons addObject:b];
    saveButtons(_buttons);
    [_table reloadData];
    [self closeSheet];
}
@end

#pragma mark Root

@interface A15RootListController : PSListController <UIDocumentPickerDelegate>
@end
@implementation A15RootListController
- (NSArray *)specifiers {
    if (!_specifiers) _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    return _specifiers;
}
- (void)say:(NSString *)title text:(NSString *)text {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:text preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}
- (void)copyLog {
    NSString *log = [NSString stringWithContentsOfFile:A15_LOG encoding:NSUTF8StringEncoding error:nil];
    if (!log.length) { [self say:@"No Log Yet" text:@"The tweak hasn't loaded since it was installed. Respring, then try again."]; return; }
    UIPasteboard.generalPasteboard.string = log;
    [self say:@"Log Copied" text:@"It lists the iOS version, the setup steps and the actions you've triggered, including the names of apps that failed to open."];
}

// Settings that go in a backup besides the buttons, with what each may hold:
// a list of allowed words, a [low, high] range, or a switch.
static NSDictionary *backupKeys(void) {
    return @{@"verticalPosition": @[@"bottom", @"top"], @"horizontalPosition": @[@"left", @"right"],
             @"maxDragDistance": @[@20, @120], @"activeAreaWidth": @[@5, @100], @"sensitivity": @[@1, @5],
             @"lockscreenOnly": NSNull.null};
}
static BOOL settingValid(id value, id rule) {
    if (![rule isKindOfClass:NSArray.class]) return [value isKindOfClass:NSNumber.class];
    if ([rule[0] isKindOfClass:NSString.class]) return [rule containsObject:value];
    return [value isKindOfClass:NSNumber.class] && [value doubleValue] >= [rule[0] doubleValue] && [value doubleValue] <= [rule[1] doubleValue];
}

- (void)exportPrefs {
    NSDictionary *rules = backupKeys();
    NSMutableDictionary *settings = [NSMutableDictionary new];
    CFPreferencesAppSynchronize(A15_DOMAIN);
    for (NSString *k in rules) {
        id v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)k, A15_DOMAIN));
        if (settingValid(v, rules[k])) settings[k] = v;
    }
    NSDictionary *backup = @{@"arc15": @1, @"buttons": loadButtons(), @"settings": settings};
    NSData *data = [NSJSONSerialization dataWithJSONObject:backup options:NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys error:nil];
    NSURL *file = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"ARC15 Backup.json"]];
    if (![data writeToURL:file atomically:YES]) { [self say:@"Couldn't Export" text:@"The backup file couldn't be written."]; return; }
    UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[file] applicationActivities:nil];
    share.popoverPresentationController.sourceView = self.view;
    share.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1);
    [self presentViewController:share animated:YES completion:nil];
}

- (void)importPrefs {
    UIDocumentPickerViewController *p = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeJSON] asCopy:YES];
    p.delegate = self;
    [self presentViewController:p animated:YES completion:nil];
}
- (void)documentPicker:(UIDocumentPickerViewController *)p didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSData *data = urls.firstObject ? [NSData dataWithContentsOfURL:urls.firstObject] : nil;
    NSDictionary *backup = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if (![backup isKindOfClass:NSDictionary.class] || !backup[@"arc15"] || ![backup[@"buttons"] isKindOfClass:NSArray.class]) {
        [self say:@"Couldn't Import" text:@"That file isn't an ARC15 backup. Nothing was changed."];
        return;
    }
    NSMutableArray *keep = [NSMutableArray new], *skipped = [NSMutableArray new];
    for (NSDictionary *b in backup[@"buttons"]) {
        if (!A15ButtonValid(b)) { [skipped addObject:@"an unknown button"]; continue; }
        if ([b[@"type"] isEqual:@"app"] && !appInstalled(b[@"bundleID"])) { [skipped addObject:b[@"bundleID"]]; continue; }
        if ([b[@"type"] isEqual:@"remote"] && !A15RemoteInstalled()) { [skipped addObject:buttonTitle(b)]; continue; }
        [keep addObject:b];
    }
    NSDictionary *rules = backupKeys(), *settings = backup[@"settings"];
    if ([settings isKindOfClass:NSDictionary.class])
        for (NSString *k in rules)
            if (settingValid(settings[k], rules[k])) CFPreferencesSetAppValue((__bridge CFStringRef)k, (__bridge CFPropertyListRef)settings[k], A15_DOMAIN);
    saveButtons(keep);
    [self reloadSpecifiers];
    NSString *text = [NSString stringWithFormat:@"%lu button%@ imported.", (unsigned long)keep.count, keep.count == 1 ? @"" : @"s"];
    if (skipped.count) text = [text stringByAppendingFormat:@"\n\nSkipped because they aren't available here:\n%@", [skipped componentsJoinedByString:@"\n"]];
    [self say:@"Import Finished" text:text];
}

- (void)resetAll {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Reset ARC15?" message:@"Your buttons and settings go back to the defaults." preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Reset" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *_) {
        NSArray *keys = CFBridgingRelease(CFPreferencesCopyKeyList(A15_DOMAIN, kCFPreferencesCurrentUser, kCFPreferencesAnyHost));
        for (NSString *k in keys) CFPreferencesSetAppValue((__bridge CFStringRef)k, NULL, A15_DOMAIN);
        CFPreferencesAppSynchronize(A15_DOMAIN);
        notify_post(A15_CHANGED);
        [self reloadSpecifiers];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}
@end
