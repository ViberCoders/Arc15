// Every private call is looked up at run time and checked before use, so a
// method missing on some iOS version turns into a log line, not a crash.
#import "A15Actions.h"
#import "A15Common.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <notify.h>
#import <spawn.h>
#import <mach/mach_time.h>
#import <sys/utsname.h>

#pragma mark Logging

void A15LogReset(void) { [NSFileManager.defaultManager removeItemAtPath:A15_LOG error:nil]; }

void A15Log(NSString *format, ...) {
    va_list args; va_start(args, format);
    NSString *msg = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    NSLog(@"[ARC15] %@", msg);
    NSString *line = [NSString stringWithFormat:@"%@  %@\n", NSDate.date, msg];
    FILE *f = fopen(A15_LOG.fileSystemRepresentation, "a");
    if (f) { fputs(line.UTF8String, f); fclose(f); }
}

#pragma mark Dynamic helpers

static BOOL can(id o, SEL s) { return o && [o respondsToSelector:s]; }
#define CALL(ret, ...) ((ret (*)(id, SEL, ##__VA_ARGS__))objc_msgSend)

static id shared(NSString *cls) {
    Class c = NSClassFromString(cls);
    SEL s = @selector(sharedInstance);
    if (!can(c, s)) return nil;
    return CALL(id)(c, s);
}
static id getObj(id o, NSString *sel) {
    SEL s = NSSelectorFromString(sel);
    return can(o, s) ? CALL(id)(o, s) : nil;
}
static BOOL getBool(id o, NSString *sel) {
    SEL s = NSSelectorFromString(sel);
    return can(o, s) ? CALL(BOOL)(o, s) : NO;
}
static BOOL runVoid(id o, NSString *sel) {
    SEL s = NSSelectorFromString(sel);
    if (!can(o, s)) return NO;
    CALL(void)(o, s);
    return YES;
}
static void loadFramework(NSString *path) {
    if (!dlopen(path.fileSystemRepresentation, RTLD_NOW)) A15Log(@"could not load %@", path.lastPathComponent);
}

BOOL A15DeviceLocked(void) { return getBool(UIApplication.sharedApplication, @"isLocked"); }

#pragma mark Actions

static BOOL doHome(void) {
    id app = UIApplication.sharedApplication;
    if (runVoid(app, @"_simulateHomeButtonPress")) return YES;
    SEL s = NSSelectorFromString(@"_simulateHomeButtonPressWithCompletion:");
    if (!can(app, s)) return NO;
    CALL(void, id)(app, s, nil);
    return YES;
}

static id switcher(void) {
    return shared(@"SBMainSwitcherViewController") ?: shared(@"SBMainSwitcherControllerCoordinator");
}
static BOOL doSwitcher(void) {
    id sw = switcher();
    SEL s = NSSelectorFromString(@"toggleMainSwitcherNoninteractivelyWithSource:animated:");
    if (can(sw, s)) { CALL(BOOL, long long, BOOL)(sw, s, 1, YES); return YES; }
    s = NSSelectorFromString(@"activateMainSwitcherNoninteractivelyWithSource:animated:");
    if (can(sw, s)) { CALL(BOOL, long long, BOOL)(sw, s, 1, YES); return YES; }
    return NO;
}

static BOOL openApp(NSString *bid) {
    if (!bid.length) return NO;
    Class optC = NSClassFromString(@"FBSOpenApplicationOptions");
    Class reqC = NSClassFromString(@"FBSystemServiceOpenApplicationRequest");
    id workspace = shared(@"SBMainWorkspace"), service = shared(@"FBSystemService");
    id process = getObj(shared(@"FBProcessManager"), @"systemApplicationProcess");
    SEL mk = NSSelectorFromString(@"optionsWithDictionary:");
    SEL handle = NSSelectorFromString(@"systemService:handleOpenApplicationRequest:withCompletion:");
    SEL sBid = NSSelectorFromString(@"setBundleIdentifier:"), sOpt = NSSelectorFromString(@"setOptions:");
    SEL sTru = NSSelectorFromString(@"setTrusted:"), sCli = NSSelectorFromString(@"setClientProcess:");
    if (reqC && process && service && can(optC, mk) && can(workspace, handle) &&
        [reqC instancesRespondToSelector:sBid] && [reqC instancesRespondToSelector:sOpt] &&
        [reqC instancesRespondToSelector:sTru] && [reqC instancesRespondToSelector:sCli]) {
        NSDictionary *d = @{@"__PromptUnlockDevice":@YES, @"__UnlockDevice":@YES};
        id req = [reqC new];
        CALL(void, id)(req, sOpt, CALL(id, id)(optC, mk, d));
        CALL(void, id)(req, sBid, bid);
        CALL(void, BOOL)(req, sTru, YES);
        CALL(void, id)(req, sCli, process);
        void (^done)(id) = ^(id error) { if (error) A15Log(@"open %@: %@", bid, error); };
        CALL(void, id, id, id)(workspace, handle, service, req, done);
        return YES;
    }
    id ls = getObj(NSClassFromString(@"LSApplicationWorkspace"), @"defaultWorkspace");
    SEL open = NSSelectorFromString(@"openApplicationWithBundleID:");
    if (!can(ls, open)) return NO;
    A15Log(@"using LaunchServices fallback to open an app");
    return CALL(BOOL, id)(ls, open, bid);
}

static BOOL doPrevious(void) {
    id sw = switcher();
    NSArray *layouts = getObj(sw, @"recentAppLayouts");
    if (![layouts isKindOfClass:NSArray.class]) return NO;
    NSString *front = getObj(getObj(UIApplication.sharedApplication, @"_accessibilityFrontMostApplication"), @"bundleIdentifier");
    for (id layout in layouts) {
        id items = getObj(layout, @"allItems");
        if (![items conformsToProtocol:@protocol(NSFastEnumeration)]) return NO;
        for (id item in items) {
            NSString *bid = getObj(item, @"bundleIdentifier");
            if ([bid isKindOfClass:NSString.class] && bid.length && ![bid isEqual:front]) return openApp(bid);
        }
    }
    A15Log(@"no previous app to go to");
    return YES;
}

static BOOL toggleBoolAnimated(id o, NSString *show, NSString *hide) {
    SEL s = NSSelectorFromString(getBool(o, @"isPresented") ? hide : show);
    if (!can(o, s)) return NO;
    CALL(void, BOOL)(o, s, YES);
    return YES;
}

static BOOL doNotifications(void) {
    if (A15DeviceLocked()) return YES;   // already looking at it
    id m = shared(@"SBCoverSheetPresentationManager");
    SEL s = NSSelectorFromString(@"setCoverSheetPresented:animated:withCompletion:");
    if (!can(m, s)) return NO;
    CALL(void, BOOL, BOOL, id)(m, s, !getBool(m, @"isPresented"), YES, nil);
    return YES;
}

static BOOL doSiri(void) {
    loadFramework(@"/System/Library/PrivateFrameworks/AccessibilityPhysicalInteraction.framework/AccessibilityPhysicalInteraction");
    if (runVoid(shared(@"AXPISystemActionHelper"), @"activateSiri")) return YES;
    loadFramework(@"/System/Library/PrivateFrameworks/AccessibilityUtilities.framework/AccessibilityUtilities");
    return runVoid(getObj(NSClassFromString(@"AXSpringBoardServer"), @"server"), @"openSiri");
}

static id recorder(void) {
    loadFramework(@"/System/Library/Frameworks/ReplayKit.framework/ReplayKit");
    return getObj(NSClassFromString(@"RPScreenRecorder"), @"sharedRecorder");
}
static BOOL doRecord(void) {
    id r = recorder();
    void (^done)(NSError *) = ^(NSError *e) { if (e) A15Log(@"screen recording: %@", e); };
    if (getBool(r, @"isRecording")) {
        SEL s = NSSelectorFromString(@"stopSystemRecording:");
        if (!can(r, s)) return NO;
        CALL(void, id)(r, s, done);
        return YES;
    }
    SEL s = NSSelectorFromString(@"startSystemRecordingWithMicrophoneEnabled:handler:");
    if (!can(r, s)) return NO;
    CALL(void, BOOL, id)(r, s, NO, done);
    return YES;
}

static id torch(void) { return shared(@"SBUIFlashlightController"); }
static BOOL torchOn(void) {
    SEL s = @selector(level);
    return can(torch(), s) && CALL(unsigned long long)(torch(), s) > 0;
}
static BOOL doTorch(void) {
    id t = torch();
    SEL s = NSSelectorFromString(torchOn() ? @"turnFlashlightOffForReason:" : @"turnFlashlightOnForReason:");
    if (!can(t, s)) return NO;
    CALL(void, id)(t, s, @"ARC15");
    return YES;
}

static BOOL doPlayPause(void) {
    void *h = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
    Boolean (*send)(int, id) = h ? dlsym(h, "MRMediaRemoteSendCommand") : NULL;
    if (!send) return NO;
    send(2 /* toggle play/pause */, nil);
    return YES;
}

static uint64_t ringerState(void) {   // 1 = ringing, 0 = silenced
    static int token; static BOOL ok; static dispatch_once_t once;
    dispatch_once(&once, ^{ ok = notify_register_check("com.apple.springboard.ringerstate", &token) == NOTIFY_STATUS_OK; });
    uint64_t v = 1;
    if (ok) notify_get_state(token, &v);
    return v;
}
static BOOL doMute(void) {
    void *h = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW);
    if (!h) return NO;
    CFTypeRef (*mkClient)(CFAllocatorRef) = dlsym(h, "IOHIDEventSystemClientCreate");
    CFTypeRef (*mkKey)(CFAllocatorRef, uint64_t, uint32_t, uint32_t, Boolean, uint32_t) = dlsym(h, "IOHIDEventCreateKeyboardEvent");
    void (*setSender)(CFTypeRef, uint64_t) = dlsym(h, "IOHIDEventSetSenderID");
    void (*dispatchEvent)(CFTypeRef, CFTypeRef) = dlsym(h, "IOHIDEventSystemClientDispatchEvent");
    if (!mkClient || !mkKey || !setSender || !dispatchEvent) return NO;
    static CFTypeRef client;
    if (!client) client = mkClient(kCFAllocatorDefault);
    uint64_t before = ringerState();
    CFTypeRef e = client ? mkKey(kCFAllocatorDefault, mach_absolute_time(), 0x0B, 0x2E, before == 0, 0) : NULL;
    if (!e) return NO;
    setSender(e, 0x10000029DULL);       // same event the physical switch produces
    dispatchEvent(client, e);
    CFRelease(e);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{
        if (ringerState() == before) A15Log(@"mute: switch event sent but the ringer state did not change");
    });
    return YES;
}

// Remote Companion runs whatever the user attached to this button number over there.
static BOOL doRemote(NSDictionary *button) {
    NSInteger number = A15RemoteNumber(button);
    static int token = NOTIFY_TOKEN_INVALID;
    if (token == NOTIFY_TOKEN_INVALID) notify_register_check(A15_BUTTON, &token);   // kept open so the state lasts
    if (!number || token == NOTIFY_TOKEN_INVALID) return NO;
    if (!A15RemoteInstalled()) A15Log(@"Remote Companion is not installed, nothing will respond");
    notify_set_state(token, (uint64_t)number);
    return notify_post(A15_BUTTON) == NOTIFY_STATUS_OK;
}

#pragma mark Power

extern char **environ;

// Straight to the kernel: no exit handlers that could crash on the way out and be taken for a
// tweak crash, and no SIGTERM, which ElleKit reads as "leave safe mode".
static void restartSpringBoard(void) { _exit(0); }

static void respring(void) {
    const char *tool = "/var/jb/usr/bin/sbreload";
    char *const argv[] = { (char *)"sbreload", NULL };
    pid_t pid;
    BOOL started = posix_spawn(&pid, tool, NULL, NULL, argv, environ) == 0;
    // Still here well after it should have worked? Then restart the plain way.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, started ? 8 * NSEC_PER_SEC : 0), dispatch_get_main_queue(), ^{ restartSpringBoard(); });
}

static BOOL safeMode(void) {
    if (![NSFileManager.defaultManager fileExistsAtPath:@"/var/jb/usr/lib/ellekit/MobileSafety.dylib"]) return NO;
    if (![NSData.data writeToFile:@"/var/mobile/.eksafemode" atomically:YES]) return NO;   // ElleKit's own marker
    restartSpringBoard();
    return YES;
}

static BOOL powerOff(void) {
    id manager = getObj(UIApplication.sharedApplication, @"restartManager");
    SEL s = NSSelectorFromString(@"shutdownForReason:");
    if (can(manager, s)) { CALL(void, id)(manager, s, @"ARC15"); return YES; }
    id service = shared(@"FBSystemService");
    s = NSSelectorFromString(@"shutdownAndReboot:");
    if (!can(service, s)) return NO;
    CALL(void, BOOL)(service, s, NO);
    return YES;
}

void A15PerformPower(NSString *option) {
    A15Log(@"power: %@", option);
    // This restart is on purpose, so it must not count towards the crash guard.
    [NSFileManager.defaultManager removeItemAtPath:A15_GUARD error:nil];
    BOOL ok = YES;
    @try {
        if      ([option isEqual:@"respring"])    respring();
        else if ([option isEqual:@"springboard"]) restartSpringBoard();
        else if ([option isEqual:@"safemode"])    ok = safeMode();
        else if ([option isEqual:@"poweroff"])    ok = powerOff();
    } @catch (NSException *e) {
        A15Log(@"power %@ threw %@: %@", option, e.name, e.reason);
    }
    if (!ok) A15Log(@"power %@ is UNAVAILABLE here", option);
}

#pragma mark Run a button

void A15Perform(NSDictionary *button) {
    NSString *t = button[@"type"];
    BOOL ok = NO;
    @try {
        if      ([t isEqual:@"home"])       ok = doHome();
        else if ([t isEqual:@"switcher"])   ok = doSwitcher();
        else if ([t isEqual:@"previous"])   ok = doPrevious();
        else if ([t isEqual:@"app"])        ok = openApp(button[@"bundleID"]);
        else if ([t isEqual:@"lock"])       ok = runVoid(UIApplication.sharedApplication, @"_simulateLockButtonPress");
        else if ([t isEqual:@"control"])    ok = toggleBoolAnimated(shared(@"SBControlCenterController"), @"presentAnimated:", @"dismissAnimated:");
        else if ([t isEqual:@"notifs"])     ok = doNotifications();
        else if ([t isEqual:@"siri"])       ok = doSiri();
        else if ([t isEqual:@"screenshot"]) ok = runVoid(UIApplication.sharedApplication, @"takeScreenshot");
        else if ([t isEqual:@"record"])     ok = doRecord();
        else if ([t isEqual:@"torch"])      ok = doTorch();
        else if ([t isEqual:@"playpause"])  ok = doPlayPause();
        else if ([t isEqual:@"mute"])       ok = doMute();
        else if ([t isEqual:@"remote"])     ok = doRemote(button);
        A15Log(@"action %@: %@", t, ok ? @"sent" : @"UNAVAILABLE on this iOS version");
    } @catch (NSException *e) {
        A15Log(@"action %@ threw %@: %@", t, e.name, e.reason);
    }
}

NSString *A15SymbolForButton(NSDictionary *button) {
    NSString *t = button[@"type"];
    if ([t isEqual:@"torch"] && torchOn()) return @"flashlight.on.fill";
    if ([t isEqual:@"mute"] && ringerState() == 0) return @"bell.slash.fill";
    if ([t isEqual:@"playpause"]) {
        id mc = shared(@"SBMediaController");
        if (can(mc, @selector(isPlaying))) return getBool(mc, @"isPlaying") ? @"pause.fill" : @"play.fill";
    }
    if ([t isEqual:@"remote"]) return A15RemoteSymbol(A15RemoteNumber(button));
    if ([t isEqual:@"power"]) {
        NSArray *rows = A15PowerOptions(button);
        if (rows.count == 1) return rows[0][2];
    }
    return A15ActionInfo(t)[2] ?: @"questionmark";
}

void A15LogEnvironment(void) {
    struct utsname u; uname(&u);
    A15Log(@"ARC15 " A15_VERSION @" on %s, iOS %@", u.machine, UIDevice.currentDevice.systemVersion);
    NSDictionary *need = @{
        @"SBMainSwitcherViewController": @[@"toggleMainSwitcherNoninteractivelyWithSource:animated:", @"recentAppLayouts"],
        @"SBMainWorkspace": @[@"systemService:handleOpenApplicationRequest:withCompletion:"],
        @"SBControlCenterController": @[@"presentAnimated:", @"dismissAnimated:", @"isPresented"],
        @"SBCoverSheetPresentationManager": @[@"setCoverSheetPresented:animated:withCompletion:", @"isPresented"],
        @"SBUIFlashlightController": @[@"turnFlashlightOnForReason:", @"turnFlashlightOffForReason:", @"level"],
        @"SpringBoard": @[@"_simulateLockButtonPress", @"_simulateHomeButtonPress", @"takeScreenshot", @"isLocked", @"activeInterfaceOrientation"],
        @"SBScreenEdgePanGestureRecognizer": @[@"_setEdgeRegionSize:", @"_setBottomEdgeRegionSize:"],
        @"_UISystemGestureManager": @[@"addGestureRecognizer:toDisplayWithIdentity:"],
    };
    for (NSString *c in need) {
        Class k = NSClassFromString(c);
        if (!k) { A15Log(@"missing class %@", c); continue; }
        for (NSString *s in need[c])
            if (![k instancesRespondToSelector:NSSelectorFromString(s)]) A15Log(@"missing -[%@ %@]", c, s);
    }
}
