#import <UIKit/UIKit.h>
#define A15_DOMAIN  CFSTR("com.0utlier.arc15")
#define A15_CHANGED "com.0utlier.arc15/changed"
#define A15_SHOW    "com.0utlier.arc15/show"      // posted by Remote Companion
#define A15_BUTTON  "com.0utlier.arc15/button"    // posted to it, with the button number as state
#define A15_REMOTE_COUNT 8
#define A15_LOG     @"/var/mobile/Library/Logs/arc15.log"
#define A15_GUARD   @"/var/mobile/Library/Caches/com.0utlier.arc15.starting"

// type, title, SF Symbol
static inline NSArray<NSArray<NSString *> *> *A15ActionTable(void) {
    return @[
        @[@"app",        @"Open an App",          @"app.fill"],
        @[@"home",       @"Home",                 @"house.fill"],
        @[@"switcher",   @"App Switcher",         @"square.stack.fill"],
        @[@"previous",   @"Previous App",         @"arrow.uturn.left"],
        @[@"lock",       @"Lock",                 @"lock.fill"],
        @[@"control",    @"Control Center",       @"switch.2"],
        @[@"notifs",     @"Notification Center",  @"bell.badge.fill"],
        @[@"siri",       @"Siri",                 @"waveform"],
        @[@"screenshot", @"Screenshot",           @"camera.viewfinder"],
        @[@"record",     @"Screen Recording",     @"record.circle"],
        @[@"torch",      @"Flashlight",           @"flashlight.off.fill"],
        @[@"playpause",  @"Play/Pause",           @"playpause.fill"],
        @[@"mute",       @"Mute",                 @"bell.fill"],
        @[@"power",      @"Power Options",        @"power"],
        @[@"remote",     @"Remote Companion",     @"antenna.radiowaves.left.and.right"],
    ];
}
static inline NSArray<NSString *> *A15ActionInfo(NSString *type) {
    for (NSArray *a in A15ActionTable()) if ([a[0] isEqual:type]) return a;
    return nil;
}
static inline BOOL A15RemoteInstalled(void) {
    return [NSFileManager.defaultManager fileExistsAtPath:@"/var/jb/Library/MobileSubstrate/DynamicLibraries/RemoteCommand.dylib"];
}
static inline NSInteger A15RemoteNumber(NSDictionary *button) {
    id n = button[@"number"];
    NSInteger i = [n isKindOfClass:NSNumber.class] ? [n integerValue] : 0;
    return i >= 1 && i <= A15_REMOTE_COUNT ? i : 0;
}
static inline NSString *A15RemoteSymbol(NSInteger number) { return [NSString stringWithFormat:@"%ld.circle.fill", (long)number]; }
// id, title, SF Symbol
static inline NSArray<NSArray<NSString *> *> *A15PowerTable(void) {
    return @[
        @[@"respring",    @"Respring",            @"arrow.triangle.2.circlepath"],
        @[@"springboard", @"Restart SpringBoard", @"arrow.clockwise"],
        @[@"safemode",    @"Safe Mode",           @"shield.fill"],
        @[@"poweroff",    @"Power Off",           @"power"],
    ];
}
// The rows of the table above that this button offers, always in the table's order.
static inline NSArray<NSArray<NSString *> *> *A15PowerOptions(NSDictionary *button) {
    NSArray *chosen = [button[@"options"] isKindOfClass:NSArray.class] ? button[@"options"] : @[];
    NSMutableArray *rows = [NSMutableArray new];
    for (NSArray *row in A15PowerTable()) if ([chosen containsObject:row[0]]) [rows addObject:row];
    return rows;
}
// The picture chosen for a button, if any. It is stored with the button, already cropped and small.
static inline UIImage *A15CustomImage(NSDictionary *button) {
    NSData *d = button[@"image"];
    return [d isKindOfClass:NSData.class] && d.length ? [UIImage imageWithData:d] : nil;
}
static inline BOOL A15HasAlpha(UIImage *image) {
    CGImageAlphaInfo a = CGImageGetAlphaInfo(image.CGImage);
    return !(a == kCGImageAlphaNone || a == kCGImageAlphaNoneSkipFirst || a == kCGImageAlphaNoneSkipLast);
}
// A button read from settings or a backup file is only used if this says yes.
static inline BOOL A15ButtonValid(id b) {
    if (![b isKindOfClass:NSDictionary.class] || !A15ActionInfo(b[@"type"])) return NO;
    if ([b[@"type"] isEqual:@"app"]) return [b[@"bundleID"] isKindOfClass:NSString.class] && [b[@"bundleID"] length];
    if ([b[@"type"] isEqual:@"remote"]) return A15RemoteNumber(b) > 0;
    if ([b[@"type"] isEqual:@"power"]) return A15PowerOptions(b).count > 0;
    return YES;
}
static inline NSArray<NSDictionary *> *A15DefaultButtons(void) {
    return @[@{@"type":@"home"}, @{@"type":@"switcher"}, @{@"type":@"screenshot"},
             @{@"type":@"torch"}, @{@"type":@"lock"}];
}
@interface UIImage (A15Private)
+ (UIImage *)_applicationIconImageForBundleIdentifier:(NSString *)bid format:(int)format scale:(CGFloat)scale;
@end
static inline UIImage *A15AppIcon(NSString *bid, int format) {
    if (!bid.length || ![UIImage respondsToSelector:@selector(_applicationIconImageForBundleIdentifier:format:scale:)]) return nil;
    return [UIImage _applicationIconImageForBundleIdentifier:bid format:format scale:UIScreen.mainScreen.scale];
}
