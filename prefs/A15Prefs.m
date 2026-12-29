#import "../tweak/A15Common.h"
#import <objc/message.h>
#import <notify.h>
#import <PhotosUI/PhotosUI.h>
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
- (UITableView *)table;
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
    if ([b[@"type"] isEqual:@"power"] && A15PowerOptions(b).count == 1) return A15PowerOptions(b)[0][1];
    return A15ActionInfo(b[@"type"])[1];
}

#pragma mark Button pictures

static const CGFloat kPictureSide = 192;   // enough for a selected button on a 3x screen

// Draws part of an image into the small square that gets stored with a button.
static NSData *pictureData(UIImage *image, CGRect part) {
    UIGraphicsImageRendererFormat *f = [UIGraphicsImageRendererFormat new];
    f.scale = 1;
    f.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
    f.opaque = !A15HasAlpha(image);
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(kPictureSide, kPictureSide) format:f];
    CGFloat k = kPictureSide / part.size.width;
    void (^draw)(UIGraphicsImageRendererContext *) = ^(UIGraphicsImageRendererContext *_) {
        [image drawInRect:CGRectMake(-part.origin.x * k, -part.origin.y * k, image.size.width * k, image.size.height * k)];
    };
    return f.opaque ? [r JPEGDataWithCompressionQuality:0.9 actions:draw] : [r PNGDataWithActions:draw];
}
// Pictures from a backup are redrawn, so SpringBoard only ever loads files made here.
static NSData *pictureFromBackup(id text) {
    NSData *d = [text isKindOfClass:NSString.class] && [text length] < 2000000 ? [[NSData alloc] initWithBase64EncodedString:text options:0] : nil;
    UIImage *i = d ? [UIImage imageWithData:d] : nil;
    if (!i || i.size.width < 1 || i.size.width > 1024 || i.size.width != i.size.height) return nil;
    return pictureData(i, (CGRect){CGPointZero, i.size});
}
static UIImage *rowImage(NSDictionary *b) {
    UIImage *custom = A15CustomImage(b);
    if (custom) {
        CGRect box = CGRectMake(0, 0, 29, 29);
        return [[[UIGraphicsImageRenderer alloc] initWithSize:box.size] imageWithActions:^(UIGraphicsImageRendererContext *_) {
            UIBezierPath *circle = [UIBezierPath bezierPathWithOvalInRect:box];
            [circle addClip];
            [[UIColor colorWithWhite:0.17 alpha:1] setFill];
            [circle fill];
            [custom drawInRect:box];
        }];
    }
    UIImage *icon = [b[@"type"] isEqual:@"app"] ? A15AppIcon(b[@"bundleID"], 0) : nil;
    NSString *symbol = [b[@"type"] isEqual:@"remote"] ? A15RemoteSymbol(A15RemoteNumber(b)) : A15ActionInfo(b[@"type"])[2];
    return icon ?: [UIImage systemImageNamed:symbol ?: @"questionmark"];
}

// Drag and pinch the picture under a fixed circle.
@interface A15CropController : UIViewController <UIScrollViewDelegate>
@property (nonatomic, copy) void (^done)(NSData *picture);   // nil when cancelled
@end
@implementation A15CropController {
    UIImage *_image;
    UIScrollView *_scroll;
    UIImageView *_picture;
    CAShapeLayer *_shade;
    CGSize _laidOutFor;
}
- (instancetype)initWithImage:(UIImage *)image {
    if ((self = [super init])) _image = image;
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Move and Scale";
    self.view.backgroundColor = UIColor.blackColor;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel target:self action:@selector(cancel)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Use" style:UIBarButtonItemStyleDone target:self action:@selector(use)];
    _scroll = [UIScrollView new];
    _scroll.delegate = self;
    _scroll.showsVerticalScrollIndicator = _scroll.showsHorizontalScrollIndicator = NO;
    _scroll.alwaysBounceVertical = _scroll.alwaysBounceHorizontal = YES;
    _scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _picture = [[UIImageView alloc] initWithImage:_image];
    [_scroll addSubview:_picture];
    [self.view addSubview:_scroll];
    _shade = [CAShapeLayer layer];
    _shade.fillRule = kCAFillRuleEvenOdd;
    _shade.fillColor = [UIColor colorWithWhite:0 alpha:0.65].CGColor;
    [self.view.layer addSublayer:_shade];
}
- (CGRect)circle {
    CGSize s = self.view.bounds.size;
    CGFloat d = fmin(s.width, s.height) * 0.75;
    return CGRectMake((s.width - d) / 2, (s.height - d) / 2, d, d);
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect all = self.view.bounds, c = [self circle];
    if (CGSizeEqualToSize(all.size, _laidOutFor)) return;
    _laidOutFor = all.size;
    _scroll.zoomScale = 1;
    _scroll.frame = all;
    _scroll.contentSize = _image.size;
    _scroll.contentInset = UIEdgeInsetsMake(c.origin.y, c.origin.x, c.origin.y, c.origin.x);
    CGFloat fit = c.size.width / fmin(_image.size.width, _image.size.height);
    _scroll.minimumZoomScale = fit;
    _scroll.maximumZoomScale = fit * 8;
    _scroll.zoomScale = fit;
    _scroll.contentOffset = CGPointMake((_image.size.width * fit - all.size.width) / 2, (_image.size.height * fit - all.size.height) / 2);
    UIBezierPath *path = [UIBezierPath bezierPathWithRect:all];
    [path appendPath:[UIBezierPath bezierPathWithOvalInRect:c]];
    _shade.frame = all;
    _shade.path = path.CGPath;
}
- (UIView *)viewForZoomingInScrollView:(UIScrollView *)s { return _picture; }
- (void)cancel { if (_done) _done(nil); }
- (void)use {
    CGRect c = [self circle];
    CGFloat z = _scroll.zoomScale, side = c.size.width / z;
    CGPoint o = _scroll.contentOffset;
    CGFloat x = fmin(fmax((o.x + c.origin.x) / z, 0), fmax(_image.size.width - side, 0));
    CGFloat y = fmin(fmax((o.y + c.origin.y) / z, 0), fmax(_image.size.height - side, 0));
    if (_done) _done(pictureData(_image, CGRectMake(x, y, side, side)));
}
@end

#pragma mark Power options

@interface A15PowerPicker : UITableViewController
@property (nonatomic, copy) NSArray<NSString *> *chosen;
@property (nonatomic, copy) void (^done)(NSArray<NSString *> *options);
@end
@implementation A15PowerPicker {
    NSMutableSet<NSString *> *_on;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Power Options";
    _on = [NSMutableSet setWithArray:_chosen ?: @[]];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(finish)];
}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return A15PowerTable().count; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [t dequeueReusableCellWithIdentifier:@"p"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"p"];
    NSArray *row = A15PowerTable()[ip.row];
    c.textLabel.text = row[1];
    c.imageView.image = [UIImage systemImageNamed:row[2]];
    c.accessoryType = [_on containsObject:row[0]] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    NSString *option = A15PowerTable()[ip.row][0];
    if ([_on containsObject:option]) [_on removeObject:option]; else [_on addObject:option];
    [t reloadRowsAtIndexPaths:@[ip] withRowAnimation:UITableViewRowAnimationAutomatic];
}
- (void)finish {
    NSMutableArray *options = [NSMutableArray new];
    for (NSArray *row in A15PowerTable()) if ([_on containsObject:row[0]]) [options addObject:row[0]];
    if (_done) _done(options);
}
@end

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
@property (nonatomic, copy) NSArray<NSString *> *powerOptions;   // already chosen, if there is a power button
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
    c.accessoryType = [@[@"app", @"remote", @"power"] containsObject:a[0]] ? UITableViewCellAccessoryDisclosureIndicator : UITableViewCellAccessoryNone;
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
    if ([type isEqual:@"power"]) {
        A15PowerPicker *w = [[A15PowerPicker alloc] initWithStyle:UITableViewStyleInsetGrouped];
        w.chosen = _powerOptions;
        w.done = ^(NSArray *options) { if (cb) cb(@{@"type":@"power", @"options":options}); };
        [self.navigationController pushViewController:w animated:YES];
        return;
    }
    if (![type isEqual:@"app"]) { if (cb) cb(@{@"type":type}); return; }
    A15AppPicker *p = [[A15AppPicker alloc] initWithStyle:UITableViewStylePlain];
    p.picked = ^(NSString *bid) { if (cb) cb(@{@"type":@"app", @"bundleID":bid}); };
    [self.navigationController pushViewController:p animated:YES];
}
@end

#pragma mark Button list

@interface A15ButtonsController : PSViewController <UITableViewDataSource, UITableViewDelegate, PHPickerViewControllerDelegate>
@end
@implementation A15ButtonsController {
    UITableView *_table;
    NSMutableArray<NSDictionary *> *_buttons;
    NSInteger _editing;   // row whose picture is being chosen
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
        c.editingAccessoryType = UITableViewCellAccessoryNone;
        return c;
    }
    NSDictionary *b = _buttons[ip.row];
    c.textLabel.textColor = UIColor.labelColor;
    c.textLabel.text = buttonTitle(b);
    c.imageView.image = rowImage(b);
    c.editingAccessoryType = UITableViewCellAccessoryDisclosureIndicator;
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
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    if (ip.section == 0) { [self editRow:ip]; return; }
    A15ActionPicker *p = [[A15ActionPicker alloc] initWithStyle:UITableViewStyleInsetGrouped];
    __weak typeof(self) weak = self;
    p.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel target:self action:@selector(closeSheet)];
    p.picked = ^(NSDictionary *b) { [weak add:b]; };
    NSUInteger power = [self powerRow];
    if (power != NSNotFound) p.powerOptions = _buttons[power][@"options"];
    [self presentViewController:[[UINavigationController alloc] initWithRootViewController:p] animated:YES completion:nil];
}
- (void)closeSheet { [self dismissViewControllerAnimated:YES completion:nil]; }
- (NSUInteger)powerRow {
    return [_buttons indexOfObjectPassingTest:^BOOL(NSDictionary *b, NSUInteger i, BOOL *stop) { return [b[@"type"] isEqual:@"power"]; }];
}
- (void)add:(NSDictionary *)b {
    if ([b[@"type"] isEqual:@"power"]) [self setPowerOptions:b[@"options"] atRow:[self powerRow]];
    else [_buttons addObject:b];
    [self changed];
    [self closeSheet];
}
// There is one power button. Choosing nothing for it takes it off the arc.
- (void)setPowerOptions:(NSArray *)options atRow:(NSUInteger)row {
    if (row == NSNotFound) {
        if (options.count) [_buttons addObject:@{@"type":@"power", @"options":options}];
    } else if (options.count) {
        [self setValue:options forKey:@"options" inRow:row];
    } else {
        [_buttons removeObjectAtIndex:row];
    }
}
- (void)setValue:(id)value forKey:(NSString *)key inRow:(NSUInteger)row {
    NSMutableDictionary *b = [_buttons[row] mutableCopy];
    b[key] = value;
    _buttons[row] = b;
}
- (void)changed {
    saveButtons(_buttons);
    [_table reloadData];
}

- (void)editRow:(NSIndexPath *)ip {
    NSDictionary *b = _buttons[ip.row];
    NSInteger row = ip.row;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:buttonTitle(b) message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    if ([b[@"type"] isEqual:@"power"])
        [a addAction:[UIAlertAction actionWithTitle:@"Power Options" style:UIAlertActionStyleDefault handler:^(UIAlertAction *_) { [self editPowerRow:row]; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Choose Image" style:UIAlertActionStyleDefault handler:^(UIAlertAction *_) { [self choosePictureForRow:row]; }]];
    if (b[@"image"])
        [a addAction:[UIAlertAction actionWithTitle:@"Use Original Icon" style:UIAlertActionStyleDefault handler:^(UIAlertAction *_) {
            [self setValue:nil forKey:@"image" inRow:row];
            [self changed];
        }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    UITableViewCell *cell = [_table cellForRowAtIndexPath:ip];
    a.popoverPresentationController.sourceView = cell ?: _table;
    a.popoverPresentationController.sourceRect = (cell ?: _table).bounds;
    [self presentViewController:a animated:YES completion:nil];
}
- (void)editPowerRow:(NSInteger)row {
    A15PowerPicker *p = [[A15PowerPicker alloc] initWithStyle:UITableViewStyleInsetGrouped];
    p.chosen = _buttons[row][@"options"];
    p.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel target:self action:@selector(closeSheet)];
    __weak typeof(self) weak = self;
    p.done = ^(NSArray *options) {
        [weak setPowerOptions:options atRow:row];
        [weak changed];
        [weak closeSheet];
    };
    [self presentViewController:[[UINavigationController alloc] initWithRootViewController:p] animated:YES completion:nil];
}
// The system picker runs outside Settings, so no photo permission is needed.
- (void)choosePictureForRow:(NSInteger)row {
    _editing = row;
    PHPickerConfiguration *cfg = [PHPickerConfiguration new];
    cfg.filter = PHPickerFilter.imagesFilter;
    PHPickerViewController *p = [[PHPickerViewController alloc] initWithConfiguration:cfg];
    p.delegate = self;
    [self presentViewController:p animated:YES completion:nil];
}
- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [self closeSheet];
    NSItemProvider *item = results.firstObject.itemProvider;
    if (!item) return;
    [item loadObjectOfClass:UIImage.class completionHandler:^(id<NSItemProviderReading> object, NSError *error) {
        UIImage *full = (UIImage *)object;
        CGFloat longest = fmax(full.size.width, full.size.height) * full.scale;
        UIImage *image = longest > 2048 ? [full imageByPreparingThumbnailOfSize:CGSizeMake(full.size.width * 2048 / longest * full.scale, full.size.height * 2048 / longest * full.scale)] ?: full : full;
        dispatch_async(dispatch_get_main_queue(), ^{ [self cropImage:image]; });
    }];
}
- (void)cropImage:(UIImage *)image {
    if (!image || image.size.width < 1 || image.size.height < 1) {
        UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Couldn't Open Image" message:@"Try a different one." preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:a animated:YES completion:nil];
        return;
    }
    NSInteger row = _editing;
    A15CropController *c = [[A15CropController alloc] initWithImage:image];
    __weak typeof(self) weak = self;
    c.done = ^(NSData *picture) {
        if (picture) { [weak setValue:picture forKey:@"image" inRow:row]; [weak changed]; }
        [weak closeSheet];
    };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:c];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    nav.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    void (^show)(void) = ^{ [weak presentViewController:nav animated:YES completion:nil]; };
    id<UIViewControllerTransitionCoordinator> moving = self.presentedViewController.transitionCoordinator;
    if (moving) [moving animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> _) { show(); }];
    else show();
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
- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.titleView = [UIView new];   // the header below shows the name instead
    if (![self respondsToSelector:@selector(table)]) return;
    UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage imageNamed:@"icon" inBundle:[NSBundle bundleForClass:A15RootListController.class] compatibleWithTraitCollection:nil]];
    UILabel *name = [UILabel new];
    name.text = @"ARC15";
    name.font = [UIFont systemFontOfSize:28 weight:UIFontWeightBold];
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[icon, name]];
    row.spacing = 8;
    row.alignment = UIStackViewAlignmentCenter;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    UITableView *table = [self table];
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, table.bounds.size.width, 56)];
    [header addSubview:row];
    [NSLayoutConstraint activateConstraints:@[
        [row.centerXAnchor constraintEqualToAnchor:header.centerXAnchor],
        [row.centerYAnchor constraintEqualToAnchor:header.centerYAnchor constant:4],
    ]];
    table.tableHeaderView = header;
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
             @"maxDragDistance": @[@20, @120], @"sensitivity": @[@1, @5],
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
    NSMutableArray *buttons = [NSMutableArray new];
    for (NSDictionary *b in loadButtons()) {
        NSMutableDictionary *m = [b mutableCopy];
        if ([m[@"image"] isKindOfClass:NSData.class]) m[@"image"] = [m[@"image"] base64EncodedStringWithOptions:0];   // JSON has no raw data
        else [m removeObjectForKey:@"image"];
        [buttons addObject:m];
    }
    NSDictionary *backup = @{@"arc15": @1, @"buttons": buttons, @"settings": settings};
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
        NSMutableDictionary *m = [b mutableCopy];
        m[@"image"] = pictureFromBackup(b[@"image"]);
        [keep addObject:m];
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
