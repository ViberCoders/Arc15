#import "A15Common.h"
#import "A15Actions.h"
#import "A15Geometry.h"
#import <UIKit/UIGestureRecognizerSubclass.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <notify.h>

@interface UIScreenEdgePanGestureRecognizer (A15Private)
- (double)_edgeRegionSize;
- (void)_setEdgeRegionSize:(double)s;
- (double)_bottomEdgeRegionSize;
- (void)_setBottomEdgeRegionSize:(double)s;
@end

#pragma mark Settings

static id pref(NSString *key, id fallback) {
    id v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, A15_DOMAIN));
    return v ?: fallback;
}
static double prefNum(NSString *key, double fallback, double lo, double hi) {
    id v = pref(key, @(fallback));
    double d = [v respondsToSelector:@selector(doubleValue)] ? [v doubleValue] : fallback;
    return fmin(fmax(d, lo), hi);
}

#pragma mark Button

@interface A15ButtonView : UIView
@property (nonatomic, copy) NSDictionary *info;
@property (nonatomic) BOOL selected;
@end
@implementation A15ButtonView {
    UIVisualEffectView *_blur;
    UIImageView *_icon;
    BOOL _isPicture;
}
- (instancetype)initWithInfo:(NSDictionary *)info size:(CGFloat)size {
    if (!(self = [super initWithFrame:CGRectMake(0, 0, size, size)])) return nil;
    _info = [info copy];
    self.userInteractionEnabled = NO;
    self.layer.cornerRadius = size / 2;
    self.clipsToBounds = YES;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;

    UIImage *custom = A15CustomImage(info);
    UIImage *picture = custom ?: ([info[@"type"] isEqual:@"app"] ? A15AppIcon(info[@"bundleID"], 2) : nil);
    _isPicture = picture != nil;
    _icon = [[UIImageView alloc] initWithImage:picture];
    _icon.tintColor = UIColor.whiteColor;
    if (!picture || (custom && A15HasAlpha(custom))) {   // see-through pictures get the dark circle too
        _blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterialDark]];
        _blur.frame = self.bounds;
        [self addSubview:_blur];
    }
    _icon.contentMode = UIViewContentModeScaleAspectFit;
    CGFloat inset = _isPicture ? 0 : size * 0.27;
    _icon.frame = CGRectInset(self.bounds, inset, inset);
    [self addSubview:_icon];
    [self refresh];
    return self;
}
- (void)refresh {
    if (_isPicture) return;
    NSString *name = [_info[@"type"] isEqual:@"cancel"] ? @"xmark" : A15SymbolForButton(_info);
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:30 weight:UIImageSymbolWeightMedium];
    _icon.image = [UIImage systemImageNamed:name withConfiguration:cfg] ?: [UIImage systemImageNamed:@"questionmark" withConfiguration:cfg];
}
@end

#pragma mark Power list

@interface A15MenuView : UIView
@end
@implementation A15MenuView
- (instancetype)initWithRows:(NSArray<NSArray<NSString *> *> *)rows picked:(void (^)(NSString *option))picked {
    const CGFloat width = 260, rowHeight = 50;
    NSArray *all = [rows arrayByAddingObject:@[@"", @"Cancel", @""]];
    if (!(self = [super initWithFrame:CGRectMake(0, 0, width, rowHeight * all.count)])) return nil;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.layer.cornerRadius = 14;
    self.clipsToBounds = YES;
    UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterialDark]];
    blur.frame = self.bounds;
    [self addSubview:blur];
    for (NSUInteger i = 0; i < all.count; i++) {
        NSArray<NSString *> *row = all[i];
        BOOL cancel = !row[0].length;
        UIButtonConfiguration *cfg = UIButtonConfiguration.plainButtonConfiguration;
        cfg.title = row[1];
        cfg.image = cancel ? nil : [UIImage systemImageNamed:row[2]];
        cfg.imagePadding = 12;
        cfg.contentInsets = NSDirectionalEdgeInsetsMake(0, 18, 0, 18);
        cfg.baseForegroundColor = [row[0] isEqual:@"poweroff"] ? UIColor.systemRedColor : cancel ? UIColor.secondaryLabelColor : UIColor.whiteColor;
        UIButton *b = [UIButton buttonWithConfiguration:cfg primaryAction:[UIAction actionWithHandler:^(UIAction *_) { picked(cancel ? nil : row[0]); }]];
        b.frame = CGRectMake(0, rowHeight * i, width, rowHeight);
        b.contentHorizontalAlignment = cancel ? UIControlContentHorizontalAlignmentCenter : UIControlContentHorizontalAlignmentLeading;
        [blur.contentView addSubview:b];
        if (!i) continue;
        UIView *line = [[UIView alloc] initWithFrame:CGRectMake(0, rowHeight * i, width, 1 / UIScreen.mainScreen.scale)];
        line.backgroundColor = UIColor.separatorColor;
        [blur.contentView addSubview:line];
    }
    return self;
}
@end

#pragma mark Window

// Touches pass straight through, except while the arc is held open for tapping.
@interface A15Window : UIWindow
@property (nonatomic) BOOL takesTouches;
@end
@implementation A15Window
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e { return _takesTouches ? [super hitTest:p withEvent:e] : nil; }
- (BOOL)_shouldCreateContextAsSecure { return YES; }                     // visible on the Lock Screen
- (BOOL)_canBecomeKeyWindow { return NO; }
- (BOOL)_canAffectStatusBarAppearance { return NO; }
@end

@interface A15PanelController : UIViewController <UIGestureRecognizerDelegate>
- (BOOL)acceptsTouch:(UITouch *)touch;
@end

#pragma mark Corner gesture

// SpringBoard's edge swipe with the corner check built in. A delegate can't do this: system
// gestures don't reliably ask it. Failing on touch-down also frees Control Center at once.
static __weak A15PanelController *gateOwner;
static Class cornerPanClass;

static void cornerTouchesBegan(UIGestureRecognizer *self, SEL _cmd, NSSet<UITouch *> *touches, UIEvent *event) {
    if (self.state == UIGestureRecognizerStatePossible && self.numberOfTouches == 0 && ![gateOwner acceptsTouch:touches.anyObject]) {
        self.state = UIGestureRecognizerStateFailed;
        return;
    }
    struct objc_super up = { self, class_getSuperclass(cornerPanClass) };
    ((void (*)(struct objc_super *, SEL, id, id))objc_msgSendSuper)(&up, _cmd, touches, event);
}
static Class makeCornerPanClass(void) {
    if (cornerPanClass) return cornerPanClass;
    Class base = NSClassFromString(@"SBScreenEdgePanGestureRecognizer") ?: UIScreenEdgePanGestureRecognizer.class;
    Class c = objc_allocateClassPair(base, "A15CornerPanGestureRecognizer", 0);
    if (!c) return base;
    SEL began = @selector(touchesBegan:withEvent:);
    class_addMethod(c, began, (IMP)cornerTouchesBegan, method_getTypeEncoding(class_getInstanceMethod(base, began)));
    objc_registerClassPair(c);
    return cornerPanClass = c;
}

#pragma mark Panel
@implementation A15PanelController {
    A15Window *_window;
    UIView *_canvas;                       // rotated to match the frontmost app
    UIScreenEdgePanGestureRecognizer *_pan;
    double _baseEdge, _baseBottomEdge;
    NSMutableArray<A15ButtonView *> *_buttons;
    A15ButtonView *_cancel;
    A15MenuView *_menu;
    A15Layout _layout;
    BOOL _bottom, _left, _lockOnly, _active, _expanded, _pinned;
    double _dragDistance, _sensitivity, _progress, _builtFor;
    UIImpactFeedbackGenerator *_haptic;
    NSArray<NSDictionary *> *_infos;
    NSInteger _selected;                   // -1 cancel, -2 nothing yet
    NSUInteger _generation, _logged;
}

- (BOOL)_canShowWhileLocked { return YES; }
- (BOOL)shouldAutorotate { return NO; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskPortrait; }

- (void)install {
    _buttons = [NSMutableArray new];
    _window = [[A15Window alloc] initWithFrame:UIScreen.mainScreen.bounds];
    if (!_window.windowScene) {
        for (UIScene *s in UIApplication.sharedApplication.connectedScenes)
            if ([s isKindOfClass:UIWindowScene.class] && ((UIWindowScene *)s).screen == UIScreen.mainScreen) {
                _window.windowScene = (UIWindowScene *)s;
                break;
            }
    }
    A15Log(@"window scene: %@", _window.windowScene ? NSStringFromClass(_window.windowScene.class) : @"none");
    _window.windowLevel = UIWindowLevelAlert - 1;
    _window.backgroundColor = UIColor.clearColor;
    _window.rootViewController = self;
    self.view.backgroundColor = UIColor.clearColor;
    _canvas = [[UIView alloc] initWithFrame:self.view.bounds];
    [self.view addSubview:_canvas];
    [_canvas addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapped:)]];
    _haptic = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
    _window.hidden = YES;

    [self installGesture];
    [self reload];
    int changed, show;
    notify_register_dispatch(A15_CHANGED, &changed, dispatch_get_main_queue(), ^(int t) { [self reload]; });
    notify_register_dispatch(A15_SHOW, &show, dispatch_get_main_queue(), ^(int t) { [self togglePinned]; });
}

- (void)installGesture {
    gateOwner = self;
    _pan = [[makeCornerPanClass() alloc] initWithTarget:self action:@selector(panned:)];
    _pan.delegate = self;
    _pan.edges = UIRectEdgeBottom;
    if ([_pan respondsToSelector:@selector(_edgeRegionSize)]) _baseEdge = [_pan _edgeRegionSize];
    if ([_pan respondsToSelector:@selector(_bottomEdgeRegionSize)]) _baseBottomEdge = [_pan _bottomEdgeRegionSize];
    A15Log(@"default edge regions: %.1f / bottom %.1f", _baseEdge, _baseBottomEdge);

    Class sbC = NSClassFromString(@"SBSystemGestureManager");
    SEL main = NSSelectorFromString(@"mainDisplayManager");
    id sb = [sbC respondsToSelector:main] ? ((id (*)(id, SEL))objc_msgSend)(sbC, main) : nil;
    id identity = [self ivar:"_displayIdentity" of:sb];
    Class uiC = NSClassFromString(@"_UISystemGestureManager");
    id ui = [uiC respondsToSelector:@selector(sharedInstance)] ? ((id (*)(id, SEL))objc_msgSend)(uiC, @selector(sharedInstance)) : nil;
    SEL add = NSSelectorFromString(@"addGestureRecognizer:toDisplayWithIdentity:");
    if (!identity || ![ui respondsToSelector:add]) {
        A15Log(@"FAILED to register the gesture (manager %@, display %@)", ui, identity);
        return;
    }
    ((void (*)(id, SEL, id, id))objc_msgSend)(ui, add, _pan, identity);

    // Inside our corner, the system's own edge swipes wait until ours has failed.
    NSUInteger n = 0;
    id others = [self ivar:"_touchGestures" of:sb];
    if ([others isKindOfClass:NSSet.class])
        for (UIGestureRecognizer *g in [others copy])
            if (g != _pan && [g isKindOfClass:UIScreenEdgePanGestureRecognizer.class]) { [g requireGestureRecognizerToFail:_pan]; n++; }
    A15Log(@"gesture registered, ahead of %lu system edge gestures", (unsigned long)n);
}
- (id)ivar:(const char *)name of:(id)o {
    Ivar v = o ? class_getInstanceVariable(object_getClass(o), name) : NULL;
    return v ? object_getIvar(o, v) : nil;
}

- (void)reload {
    CFPreferencesAppSynchronize(A15_DOMAIN);
    if (_active) [self finishPerforming:NO];
    _logged = 0;
    _bottom = ![pref(@"verticalPosition", @"bottom") isEqual:@"top"];
    _left = [pref(@"horizontalPosition", @"right") isEqual:@"left"];
    _lockOnly = [pref(@"lockscreenOnly", @NO) boolValue];
    _dragDistance = prefNum(@"maxDragDistance", 60, 20, 120);
    _sensitivity = prefNum(@"sensitivity", 3, 1, 5);

    NSMutableArray *ok = [NSMutableArray new];
    id stored = pref(@"buttons", A15DefaultButtons());
    if (![stored isKindOfClass:NSArray.class]) stored = A15DefaultButtons();
    for (NSDictionary *d in stored)
        if (A15ButtonValid(d)) [ok addObject:d];
    _infos = ok;
    _builtFor = 0;

    // Changing edges makes UIKit recompute the region sizes, so set those last.
    _pan.edges = _bottom ? UIRectEdgeBottom : UIRectEdgeTop;
    if (_baseEdge > 0 && [_pan respondsToSelector:@selector(_setEdgeRegionSize:)]) [_pan _setEdgeRegionSize:_baseEdge * _sensitivity];
    if (_baseBottomEdge > 0 && [_pan respondsToSelector:@selector(_setBottomEdgeRegionSize:)]) [_pan _setBottomEdgeRegionSize:_baseBottomEdge * _sensitivity];
    A15Log(@"corner: %@ %@, sensitivity %.1f, swipes start within %.0f pt", _bottom ? @"bottom" : @"top", _left ? @"left" : @"right",
           _sensitivity, A15CornerReach(_sensitivity, UIScreen.mainScreen.bounds.size.width));
}

#pragma mark Geometry

- (void)matchOrientation {
    UIInterfaceOrientation o = UIInterfaceOrientationPortrait;
    SEL s = NSSelectorFromString(@"activeInterfaceOrientation");
    id app = UIApplication.sharedApplication;
    if ([app respondsToSelector:s]) o = (UIInterfaceOrientation)((long long (*)(id, SEL))objc_msgSend)(app, s);
    CGSize p = UIScreen.mainScreen.fixedCoordinateSpace.bounds.size;
    CGFloat angle = o == UIInterfaceOrientationLandscapeLeft ? -M_PI_2 : o == UIInterfaceOrientationLandscapeRight ? M_PI_2
                  : o == UIInterfaceOrientationPortraitUpsideDown ? M_PI : 0;
    BOOL land = UIInterfaceOrientationIsLandscape(o);
    _window.frame = (CGRect){CGPointZero, p};
    _canvas.transform = CGAffineTransformIdentity;
    _canvas.bounds = CGRectMake(0, 0, land ? p.height : p.width, land ? p.width : p.height);
    _canvas.center = CGPointMake(p.width / 2, p.height / 2);
    _canvas.transform = CGAffineTransformMakeRotation(angle);
}
// Canvas point <-> distance from the active corner.
- (CGPoint)flip:(CGPoint)p {
    CGSize s = _canvas.bounds.size;
    return CGPointMake(_left ? p.x : s.width - p.x, _bottom ? s.height - p.y : p.y);
}

#pragma mark Gesture

// Where a touch went down, as a distance from the active corner. Worked out from the screen's
// fixed coordinates because the arc's own window is hidden at this point.
- (CGPoint)cornerPointForTouch:(UITouch *)t {
    CGPoint p = [t locationInView:nil];
    if (t.window) p = [t.window convertPoint:p toCoordinateSpace:UIScreen.mainScreen.fixedCoordinateSpace];
    p = CGPointApplyAffineTransform(CGPointMake(p.x - _canvas.center.x, p.y - _canvas.center.y), CGAffineTransformInvert(_canvas.transform));
    CGSize s = _canvas.bounds.size;
    return [self flip:CGPointMake(p.x + s.width / 2, p.y + s.height / 2)];
}
- (double)reach { return A15CornerReach(_sensitivity, _canvas.bounds.size.width); }

- (BOOL)acceptsTouch:(UITouch *)t {
    if (!_infos.count || _active || _menu || !t || (_lockOnly && !A15DeviceLocked())) return NO;
    [self matchOrientation];
    CGPoint p = [self cornerPointForTouch:t];
    BOOL ok = p.x <= [self reach];
    if (p.y < 40 && _logged < 30) {   // a few edge touches are enough to diagnose with
        _logged++;
        A15Log(@"touch %.0f across, %.0f up from the corner: %@", p.x, p.y, ok ? @"accepted" : @"left alone");
    }
    return ok;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other {
    return g == _pan && [other isKindOfClass:UIScreenEdgePanGestureRecognizer.class];
}

- (void)panned:(UIScreenEdgePanGestureRecognizer *)g {
    @try {
        switch (g.state) {
            case UIGestureRecognizerStateBegan: {
                // Second check, on where the swipe really came from, with room for the first few points of travel.
                [self matchOrientation];
                CGPoint now = [self flip:[g locationInView:_canvas]], moved = [g translationInView:_canvas];
                double from = now.x - (_left ? moved.x : -moved.x);
                if (from > [self reach] + 25) {
                    A15Log(@"ignored a swipe from %.0f pt across", from);
                    g.enabled = NO; g.enabled = YES;
                    break;
                }
                [self begin]; [self update:g];
                break;
            }
            case UIGestureRecognizerStateChanged:   [self update:g]; break;
            case UIGestureRecognizerStateEnded:     [self update:g]; [self finishPerforming:YES]; break;
            case UIGestureRecognizerStateCancelled:
            case UIGestureRecognizerStateFailed:    [self finishPerforming:NO]; break;
            default: break;
        }
    } @catch (NSException *e) {
        A15Log(@"gesture threw %@: %@", e.name, e.reason);
        _active = NO;
        _window.hidden = YES;
    }
}

// The views are kept between swipes, so opening the arc costs nothing but moving them.
- (void)buildButtons {
    CGSize s = _canvas.bounds.size;
    double shortSide = fmin(s.width, s.height);
    if (_builtFor == shortSide) {
        for (A15ButtonView *b in _buttons) [b refresh];
        return;
    }
    _builtFor = shortSide;
    for (UIView *v in _canvas.subviews) [v removeFromSuperview];
    [_buttons removeAllObjects];
    _layout = A15MakeLayout((int)_infos.count, shortSide);
    _cancel = [[A15ButtonView alloc] initWithInfo:@{@"type":@"cancel"} size:44];
    [_canvas addSubview:_cancel];
    for (NSDictionary *info in _infos) {
        A15ButtonView *b = [[A15ButtonView alloc] initWithInfo:info size:_layout.size];
        [_buttons addObject:b];
        [_canvas addSubview:b];
    }
}

- (void)begin {
    _generation++;
    for (UIView *v in _canvas.subviews) v.hidden = NO;
    _active = YES; _expanded = NO; _pinned = NO; _selected = -2; _progress = 0;
    [self matchOrientation];
    [self buildButtons];
    [_haptic prepare];
    [UIView performWithoutAnimation:^{ [self layoutAt:0]; }];
    _window.hidden = NO;
}

- (void)layoutAt:(double)p {
    for (NSUInteger i = 0; i < _buttons.count; i++) {
        double x, y; A15Center(_layout, (int)i, _bottom, p, &x, &y);
        _buttons[i].center = [self flip:CGPointMake(x, y)];
    }
    double c = _layout.radius * 0.24 * p;
    _cancel.center = [self flip:CGPointMake(c, c)];
    [self scaleAt:p];
    self.view.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45 * p];
}
- (void)scaleAt:(double)p {
    CGFloat base = fmax(p, 0.01);
    for (NSUInteger i = 0; i < _buttons.count; i++) {
        CGFloat k = base * ((NSInteger)i == _selected ? 1.5 : 1);
        _buttons[i].transform = CGAffineTransformMakeScale(k, k);
    }
    CGFloat k = base * (_selected == -1 ? 1.5 : 1);
    _cancel.transform = CGAffineTransformMakeScale(k, k);
}

// The arc follows the finger directly, both ways, until it is fully open. Only the
// growing and shrinking of the chosen button is animated.
- (void)update:(UIPanGestureRecognizer *)g {
    if (!_active || _pinned) return;
    if (!_expanded) {
        CGPoint t = [g translationInView:_canvas];
        double inX = fmax(_left ? t.x : -t.x, 0), inY = fmax(_bottom ? -t.y : t.y, 0);
        _progress = fmin(hypot(inX, inY) / A15Travel(_layout, _dragDistance), 1);
        [self layoutAt:_progress];
        if (_progress < 1) return;
        _expanded = YES;
    }
    CGPoint p = [self flip:[g locationInView:_canvas]];
    NSInteger hit = A15HitIndex(_layout, p.x, p.y, _bottom);
    if (hit != _selected) [self chooseIndex:hit];
}
- (void)chooseIndex:(NSInteger)hit {
    _selected = hit;
    [_canvas bringSubviewToFront:hit >= 0 ? _buttons[hit] : _cancel];
    [_haptic impactOccurred];
    [_haptic prepare];
    [UIView animateWithDuration:0.4 delay:0 usingSpringWithDamping:0.5 initialSpringVelocity:0.3
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{ [self scaleAt:1]; } completion:nil];
}

- (void)finishPerforming:(BOOL)perform {
    if (!_active) return;
    _active = NO; _pinned = NO;
    _window.takesTouches = NO;
    NSDictionary *chosen = perform && _expanded && _selected >= 0 && _selected < (NSInteger)_buttons.count ? _buttons[_selected].info : nil;
    _selected = -2;
    NSUInteger gen = _generation;
    // Screenshots and recordings must not catch the arc, so those wait for it to go.
    BOOL wait = [chosen[@"type"] isEqual:@"screenshot"] || [chosen[@"type"] isEqual:@"record"];
    [UIView animateWithDuration:fmax(0.3 * _progress, 0.05) delay:0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionCurveEaseOut
                     animations:^{ [self layoutAt:0]; }
                     completion:^(BOOL done) { if (gen == self->_generation) self->_window.hidden = YES; }];
    if (!chosen) return;
    if ([chosen[@"type"] isEqual:@"power"]) {
        NSArray *rows = A15PowerOptions(chosen);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 320 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            if (rows.count == 1) A15PerformPower(rows[0][0]);
            else if (rows.count && !self->_active && !self->_menu) [self showMenu:rows];
        });
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, wait ? 400 * NSEC_PER_MSEC : 0), dispatch_get_main_queue(), ^{ A15Perform(chosen); });
}

#pragma mark Power list

- (void)showMenu:(NSArray *)rows {
    NSUInteger gen = ++_generation;
    [self matchOrientation];
    for (UIView *v in _canvas.subviews) v.hidden = YES;   // the closed arc, tucked in the corner
    __weak typeof(self) weak = self;
    _menu = [[A15MenuView alloc] initWithRows:rows picked:^(NSString *option) {
        [weak closeMenu];
        if (!option) return;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 200 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ A15PerformPower(option); });
    }];
    CGSize s = _canvas.bounds.size;
    _menu.center = CGPointMake(s.width / 2, s.height / 2);
    _menu.alpha = 0;
    [_canvas addSubview:_menu];
    _window.takesTouches = YES;
    _window.hidden = NO;
    [UIView animateWithDuration:0.2 animations:^{
        self->_menu.alpha = 1;
        self.view.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
    }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 15 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (gen == self->_generation) [self closeMenu];
    });
}
- (void)closeMenu {
    if (!_menu) return;
    A15MenuView *menu = _menu;
    _menu = nil;
    _window.takesTouches = NO;
    NSUInteger gen = _generation;
    [UIView animateWithDuration:0.15 animations:^{
        menu.alpha = 0;
        self.view.backgroundColor = UIColor.clearColor;
    } completion:^(BOOL done) {
        [menu removeFromSuperview];
        for (UIView *v in self->_canvas.subviews) v.hidden = NO;
        if (gen == self->_generation) self->_window.hidden = YES;
    }];
}

#pragma mark Held open for tapping (Remote Companion's "Open ARC15")

- (void)togglePinned {
    if (_menu) { [self closeMenu]; return; }
    if (_active) { if (_pinned) [self finishPerforming:NO]; return; }
    if (!_infos.count) { A15Log(@"nothing to open, no buttons chosen"); return; }
    [self begin];
    _pinned = _expanded = YES;
    _progress = 1;
    _window.takesTouches = YES;
    [UIView animateWithDuration:0.3 delay:0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction
                     animations:^{ [self layoutAt:1]; } completion:nil];
    NSUInteger gen = _generation;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (gen == self->_generation && self->_pinned) [self finishPerforming:NO];
    });
}
- (void)tapped:(UITapGestureRecognizer *)g {
    if (_menu) {
        if (!CGRectContainsPoint(_menu.frame, [g locationInView:_canvas])) [self closeMenu];
        return;
    }
    if (!_pinned) return;
    CGPoint p = [self flip:[g locationInView:_canvas]];
    _selected = fabs(hypot(p.x, p.y) - _layout.radius) <= fmax(_layout.size, 44) ? A15HitIndex(_layout, p.x, p.y, _bottom) : -1;
    [self finishPerforming:YES];
}
@end

#pragma mark Start-up

static A15PanelController *panel;

static void start(void) {
    @try {
        A15LogEnvironment();
        panel = [A15PanelController new];
        [panel install];
        A15Log(@"ready");
    } @catch (NSException *e) {
        A15Log(@"start-up threw %@: %@", e.name, e.reason);
        panel = nil;
    }
}

__attribute__((constructor)) static void A15Init(void) {
    @autoreleasepool {
        if (![NSBundle.mainBundle.bundleIdentifier isEqual:@"com.apple.springboard"]) return;
        // Crash guard: two launches in a row that die early and we sit the next one out.
        NSInteger failed = [NSString stringWithContentsOfFile:A15_GUARD encoding:NSUTF8StringEncoding error:nil].integerValue;
        if (failed >= 2) {
            [NSFileManager.defaultManager removeItemAtPath:A15_GUARD error:nil];
            A15Log(@"SpringBoard stopped early twice, staying off until the next respring");
            return;
        }
        if (failed == 0) A15LogReset();
        [[NSString stringWithFormat:@"%ld", (long)failed + 1] writeToFile:A15_GUARD atomically:YES encoding:NSUTF8StringEncoding error:nil];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidFinishLaunchingNotification object:nil
                                                         queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
            dispatch_async(dispatch_get_main_queue(), ^{ start(); });
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 8 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                [NSFileManager.defaultManager removeItemAtPath:A15_GUARD error:nil];
            });
        }];
    }
}
