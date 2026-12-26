// ============================================================================
//  ColorOSCC — единый твик (iOS 16, rootless). Карта файлов: см. STRUCTURE.md
//   ControlCenter/   — «Центр управления» (шторка с кнопками, ползунками, плеером)
//   Notifications/   — панель уведомлений (встроена в стандартную шторку), баннеры, список на экране блокировки
//   NowBar/          — Now Bar (капсула на экране блокировки + боковые кнопки)
//   Tweak.xm         — «хаб»: общий запуск, встраивание панели в стандартную шторку, список на локскрине,
//                      скрытие стандартных баннеров, подмена Центра управления, сбор уведомлений
//  Системные жесты НЕ трогаем: шторки открывает и двигает сама система.
// ============================================================================
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <QuartzCore/QuartzCore.h>
#import "ControlCenter/OPCCView.h"
#import "ControlCenter/OPCCActions.h"
#import "Notifications/OPCCNotifications.h"

@interface SBControlCenterController : NSObject
+ (id)sharedInstance;
- (void)dismissAnimated:(BOOL)a;
- (BOOL)isPresented;
@end
@interface SBCoverSheetPresentationManager : NSObject
+ (id)sharedInstance; - (void)setCoverSheetPresented:(BOOL)p animated:(BOOL)a withCompletion:(id)c;
@end
@interface SBLockScreenManager : NSObject
+ (id)sharedInstance; - (BOOL)isUILocked;
@end
@interface CCUIModularControlCenterOverlayViewController : UIViewController
- (void)opcc_sync;
@end
@interface SpringBoard : UIApplication - (void)_simulateHomeButtonPress; @end
@interface CSCoverSheetViewController : UIViewController @end

// Now Bar (модуль NowBar/NBHooks.x)
// Tweak.xm компилируется как Objective-C++, а NowBar/NBHooks.x — как Objective-C: имена функций должны быть в стиле C
#ifdef __cplusplus
extern "C" {
#endif
extern void NBInstall(void);
extern BOOL NBCapsuleRectInWindow(CGRect *outR);
#ifdef __cplusplus
}
#endif

static const void *kOPCC = &kOPCC;
static BOOL gShadeVisible = NO;   // Центр управления показан
static BOOL gDismissing = NO;     // идёт закрытие Центра управления — повторное открытие в этот момент ломало статус-бар

#pragma mark - журнал и диагностика
static void OPCCLog(NSString *line) {
    static int n = 0; if (n++ > 200) return;
    NSString *path = @"/var/mobile/Documents/OPCC_gestures.txt";
    NSString *old = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil] ?: @"";
    [[old stringByAppendingFormat:@"%@\n", line] writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
}
static void OPCCDumpNames(void) {
    NSString *path = @"/var/mobile/Documents/OPCC_classes.txt";
    if ([[NSFileManager defaultManager] fileExistsAtPath:path]) return;
    unsigned n = 0; Class *cl = objc_copyClassList(&n); NSMutableString *o = [NSMutableString string];
    for (unsigned i = 0; i < n; i++) {
        NSString *nm = NSStringFromClass(cl[i]);
        if ([nm hasPrefix:@"NCNotification"] || [nm hasPrefix:@"CSCoverSheet"] || [nm hasPrefix:@"SBCoverSheet"] || [nm hasPrefix:@"CSNotification"]) [o appendFormat:@"%@\n", nm];
    }
    free(cl); [o writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
}
static void OPCCDumpNames2(void) {
    NSString *path = @"/var/mobile/Documents/OPCC_classes2.txt";
    if ([[NSFileManager defaultManager] fileExistsAtPath:path]) return;
    unsigned n = 0; Class *cl = objc_copyClassList(&n); NSMutableString *o = [NSMutableString string];
    for (unsigned i = 0; i < n; i++) {
        NSString *nm = NSStringFromClass(cl[i]);
        if ([nm containsString:@"Banner"] || [nm hasPrefix:@"PL"] || [nm hasPrefix:@"NCNotification"] || [nm containsString:@"CoverSheet"] || [nm hasPrefix:@"CSNotification"]) [o appendFormat:@"%@\n", nm];
    }
    free(cl); [o writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
}
static void OPCCDump(void) {
    OPCCDumpNames2();
    OPCCDumpNames();
}
// Дерево видов стандартной шторки (чтобы подгонять подмену под конкретную версию iOS): /var/mobile/Documents/OPCC_tree.txt
static void OPCCTreeLine(UIView *v, int depth, NSMutableString *o) {
    if (depth > 5) return;
    [o appendFormat:@"%*s%@ frame=%@ hidden=%d alpha=%.2f\n", depth * 2, "", NSStringFromClass([v class]), NSStringFromCGRect(v.frame), v.hidden, v.alpha];
    for (UIView *s in v.subviews) OPCCTreeLine(s, depth + 1, o);
}
static void OPCCDumpTree(UIView *root) {
    static BOOL done = NO; if (done || !root) return; done = YES;
    NSMutableString *o = [NSMutableString stringWithFormat:@"Дерево видов CSCoverSheetViewController.view (iOS %@)\n", [UIDevice currentDevice].systemVersion];
    OPCCTreeLine(root, 0, o); [o writeToFile:@"/var/mobile/Documents/OPCC_tree.txt" atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

#pragma mark - общие помощники
static BOOL OPCCLocked(void) {
    id l = [objc_getClass("SBLockScreenManager") sharedInstance];
    if ([l respondsToSelector:@selector(isUILocked)]) return [l isUILocked];
    SEL s = NSSelectorFromString(@"isLockScreenVisible");
    if ([l respondsToSelector:s]) return ((BOOL (*)(id, SEL))objc_msgSend)(l, s);
    return NO;
}
static BOOL OPCCCCPresented(void) { id c = [objc_getClass("SBControlCenterController") sharedInstance]; return [c respondsToSelector:@selector(isPresented)] && [c isPresented]; }
// Закрыть стандартную шторку (по «✕», тапу по пустому месту, открытию приложения из карточки)
static void OPCCDismissCover(BOOL animated) {
    id cs = [objc_getClass("SBCoverSheetPresentationManager") sharedInstance];
    if ([cs respondsToSelector:@selector(setCoverSheetPresented:animated:withCompletion:)]) { [cs setCoverSheetPresented:NO animated:animated withCompletion:nil]; return; }
    SpringBoard *sb = (SpringBoard *)[UIApplication sharedApplication];
    if ([sb respondsToSelector:@selector(_simulateHomeButtonPress)]) [sb _simulateHomeButtonPress];      // запасной способ
}
static void OPCCWalk(UIView *v, void (^blk)(UIView *)) { blk(v); for (UIView *s in v.subviews) OPCCWalk(s, blk); }
static NSArray *OPCCAllWindows(void) {
    NSArray *wins = nil; SEL ws = NSSelectorFromString(@"allWindowsIncludingInternalWindows:onlyVisibleWindows:");
    if ([UIWindow respondsToSelector:ws]) wins = ((id (*)(id, SEL, BOOL, BOOL))objc_msgSend)([UIWindow class], ws, YES, NO);
    return wins ?: [UIApplication sharedApplication].windows;
}

#pragma mark - уведомления на экране блокировки (наш список поверх стандартного)
// Стандартный список уведомлений на экране блокировки (самый большой NCNotificationList* scroll/collection view)
static UIView *OPCCFindStockList(void) {
    __block UIView *best = nil; __block CGFloat bestA = 0;
    for (UIWindow *w in OPCCAllWindows()) {
        if ([NSStringFromClass([w class]) hasPrefix:@"OPCC"]) continue;
        OPCCWalk(w, ^(UIView *v) {
            NSString *c = NSStringFromClass([v class]);
            if ([c containsString:@"NCNotificationList"] && [v isKindOfClass:[UIScrollView class]]) { CGFloat a = v.bounds.size.width * v.bounds.size.height; if (a > bestA) { bestA = a; best = v; } }
        });
    }
    return best;
}
static __weak UIView *gStockList; static BOOL gStockHidden;
// Прячем маской слоя: alpha, hidden, рамка, число ячеек у списка не меняются — твики, которые следят за уведомлениями (например часы, уменьшающиеся при их появлении), продолжают их «видеть»
static void OPCCHideStockNotifList(BOOL hide) {
    if (hide) {
        UIView *v = OPCCFindStockList();
        if (v) {
            if (!v.layer.mask) v.layer.mask = [CALayer layer];     // пустая маска = ничего не видно
            if (!gStockHidden) OPCCLog([NSString stringWithFormat:@"стандартный список скрыт маской: %@", NSStringFromClass([v class])]);
            gStockList = v; gStockHidden = YES;
        }
    } else if (gStockHidden) { gStockList.layer.mask = nil; gStockHidden = NO; }
}
static void OPCCLockTick(void) {
    BOOL lk = OPCCLocked();
    BOOL want = lk && [OPCCNotifStore all].count > 0 && [OPCCActions boolPref:@"customNotifications" def:YES] && [OPCCActions boolPref:@"lockNotifications" def:YES];
    if (!want) { [OPCCNotifPanel detachLockList]; OPCCHideStockNotifList(NO); return; }
    UIView *stock = OPCCFindStockList();
    if (stock.superview) {
        CGRect cap = CGRectZero; CGFloat ct = 0, cb = 0;
        if (NBCapsuleRectInWindow(&cap)) { ct = cap.origin.y - 20; cb = CGRectGetMaxY(cap); }      // 20 — «выглядывающие» карточки стопки Now Bar
        [OPCCNotifPanel attachLockListTo:stock.superview above:stock capsuleTop:ct capsuleBottom:cb];
        OPCCHideStockNotifList(YES);
    }
    else OPCCHideStockNotifList(NO);          // не нашли стандартный список — ничего не прячем
}

#pragma mark - всплывающие баннеры: стандартные прячем, вместо них свои (OPCCBanner)
static void OPCCBannerTick(void) {
    if (![OPCCActions boolPref:@"customNotifications" def:YES] || ![OPCCActions boolPref:@"customBanners" def:YES]) return;
    for (UIWindow *w in OPCCAllWindows()) {
        NSString *c = NSStringFromClass([w class]), *rc = w.rootViewController ? NSStringFromClass([w.rootViewController class]) : @"";
        if ([c hasPrefix:@"OPCC"]) continue;
        if ([c containsString:@"Banner"] || [rc containsString:@"Banner"]) {
            if (w.alpha != 0) { w.alpha = 0; OPCCLog([NSString stringWithFormat:@"стандартный баннер скрыт: окно %@ / %@", c, rc]); }
        }
    }
}

#pragma mark - панель уведомлений: встроена в стандартную шторку
// Стандартный жест «шторка сверху» остаётся нетронутым — система сама тянет шторку за пальцем. Мы только заменяем её содержимое:
// кладём поверх свою панель (размытие, шапка, карточки, «✕») и прячем стандартное содержимое.
static __weak UIViewController *gCoverVC; static BOOL gPanelOn;
static CFTimeInterval gUnlockedAt = 0; static BOOL gWasLocked = YES;
static NSHashTable *gHiddenByUs;
static void OPCCHideStockChildren(UIView *host) {
    if (!gHiddenByUs) gHiddenByUs = [NSHashTable weakObjectsHashTable];
    for (UIView *s in host.subviews) {
        NSString *cn = NSStringFromClass([s class]);
        if ([cn hasPrefix:@"OPCC"] || [cn hasPrefix:@"NB"]) continue;       // наша панель и Now Bar остаются
        if (!s.hidden) { s.hidden = YES; [gHiddenByUs addObject:s]; }
    }
}
static void OPCCRestoreStockChildren(void) { for (UIView *s in gHiddenByUs.allObjects) s.hidden = NO; [gHiddenByUs removeAllObjects]; }
static void OPCCPanelAttach(void) {
    UIView *host = gCoverVC.viewIfLoaded; if (gPanelOn || !host) return;
    OPCCDumpTree(host);
    [OPCCNotifPanel attachPanelTo:host]; OPCCHideStockChildren(host); gPanelOn = YES;
    OPCCLog(@"панель уведомлений встроена в шторку");
}
static void OPCCPanelDetach(void) {
    if (!gPanelOn) return; gPanelOn = NO;
    [OPCCNotifPanel detachPanel]; OPCCRestoreStockChildren();
}
static void OPCCCoverWillAppear(UIViewController *vc) {
    gCoverVC = vc;
    if (![OPCCActions boolPref:@"customNotifications" def:YES]) return;
    if (OPCCLocked() || gShadeVisible || gDismissing) return;                 // экран блокировки — работает список на локскрине
    if (CACurrentMediaTime() - gUnlockedAt < 1.5) return;                      // анимация разблокировки
    OPCCPanelAttach();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (OPCCLocked()) OPCCPanelDetach(); });   // это была блокировка телефона, а не шторка
}

#pragma mark - запуск таймеров
static void OPCCStart(void) {
    [OPCCNotifPanel setDismissHandler:^{ OPCCDismissCover(YES); }];
    [NSTimer scheduledTimerWithTimeInterval:0.05 repeats:YES block:^(NSTimer *tm) {         // состояние блокировки
        if (OPCCLocked()) { gWasLocked = YES; return; }
        if (gWasLocked) { gWasLocked = NO; gUnlockedAt = CACurrentMediaTime(); OPCCHideStockNotifList(NO); }
        [OPCCNotifPanel detachLockList];                                                      // разблокировали — наш список на экране блокировки убираем сразу
    }];
    [NSTimer scheduledTimerWithTimeInterval:0.1 repeats:YES block:^(NSTimer *tm) {          // система может заново показать стандартное содержимое шторки
        if (gPanelOn && gCoverVC.viewIfLoaded) OPCCHideStockChildren(gCoverVC.view);
    }];
    [NSTimer scheduledTimerWithTimeInterval:0.4 repeats:YES block:^(NSTimer *tm) {
        [OPCCActions syncPrefs]; [OPCCNotifStore setTestMode:[OPCCActions boolPref:@"testNotifs" def:NO]];
        OPCCLockTick();
        if (!OPCCCCPresented()) gShadeVisible = NO;
    }];
    [NSTimer scheduledTimerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *tm) { OPCCBannerTick(); }];
}

#pragma mark - сбор уведомлений для своей панели
%hook NCNotificationDispatcher
- (void)postNotificationWithRequest:(id)r { %orig; [OPCCNotifStore post:r]; }
- (void)modifyNotificationWithRequest:(id)r { %orig; [OPCCNotifStore post:r]; }
- (void)withdrawNotificationWithRequest:(id)r { %orig; [OPCCNotifStore withdraw:r]; }
%end
%hook NCNotificationMasterList
- (void)insertNotificationRequest:(id)r { %orig; [OPCCNotifStore post:r]; }
- (void)modifyNotificationRequest:(id)r { %orig; [OPCCNotifStore post:r]; }
- (void)removeNotificationRequest:(id)r { %orig; [OPCCNotifStore withdraw:r]; }
%end

%hook SpringBoard
- (void)applicationDidFinishLaunching:(id)app {
    %orig;
    dispatch_async(dispatch_get_main_queue(), ^{ OPCCStart(); OPCCDump(); });
}
%end

#pragma mark - переключатель звука
%hook SBRingerControl
- (id)init { id r = %orig; OPCCRingerControl = r; return r; }
- (BOOL)isRingerMuted { OPCCRingerControl = self; return %orig; }
- (void)setRingerMuted:(BOOL)m { OPCCRingerControl = self; %orig; }
%end

#pragma mark - подмена Центра управления
%hook CCUIModularControlCenterOverlayViewController

- (void)viewDidLoad {
    %orig;
    __weak UIViewController *weakSelf = self;
    OPCCView *v = [[OPCCView alloc] initWithFrame:self.view.bounds];
    v.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    v.dismissBlock = ^{
        gDismissing = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ gDismissing = NO; });   // страховка
        id cc = [objc_getClass("SBControlCenterController") sharedInstance];
        // наша шторка к этому моменту уже уехала, поэтому системное закрытие делаем мгновенным — так окно «ожидания» минимально
        if ([cc respondsToSelector:@selector(dismissAnimated:)]) [cc dismissAnimated:NO];
        else [weakSelf dismissViewControllerAnimated:YES completion:nil];
    };
    v.presentBlock = ^(UIViewController *vc) { [weakSelf presentViewController:vc animated:YES completion:nil]; };
    objc_setAssociatedObject(self, kOPCC, v, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [self.view addSubview:v];
}

- (void)viewDidLayoutSubviews { %orig; [self opcc_sync]; }

%new
- (void)opcc_sync {
    OPCCView *v = objc_getAssociatedObject(self, kOPCC);
    if (!v) return;
    for (UIView *s in self.view.subviews) if (s != v) s.hidden = YES;   // прячем оригинальный iOS CC
    self.view.backgroundColor = [UIColor clearColor];
    UIView *host = v.superview ?: self.view;
    v.frame = host.bounds;
    [host bringSubviewToFront:v];
    // Системные тап-жесты «закрыть по касанию» срабатывали на наших кнопках — отключаем их
    // Стандартный Центр управления закрывается тапом вне своих модулей (например по «⋯» вверху) — отключаем такие жесты по всей цепочке до окна
    for (UIView *h = self.view; h; h = h.superview) {
        if (h == v) continue;
        for (UIGestureRecognizer *g in h.gestureRecognizers) {
            NSString *gc = NSStringFromClass([g class]);
            if ([g isKindOfClass:[UITapGestureRecognizer class]] || [gc containsString:@"Dismiss"] || [gc containsString:@"Tap"]) g.enabled = NO;
        }
    }
}

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    gShadeVisible = YES;
    OPCCView *v = objc_getAssociatedObject(self, kOPCC);
    UIWindow *w = self.view.window;
    if (w && v.superview != w) {            // кладём нашу шторку прямо в окно, чтобы она не ехала снизу вместе со стоковой
        [w addSubview:v]; v.frame = w.bounds;
    }
    [self opcc_sync];
    [v present];
}

- (void)viewWillDisappear:(BOOL)animated {
    %orig;
    if (self.presentedViewController) return;     // поверх показано другое окно — шторку не закрываем
    gDismissing = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ gDismissing = NO; });   // страховка, если закрытие отменили
    [(OPCCView *)objc_getAssociatedObject(self, kOPCC) closeForSystemDismiss];
}

- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    gDismissing = NO; gShadeVisible = NO;
    OPCCView *v = objc_getAssociatedObject(self, kOPCC);
    [v stop];
    if (v.superview != self.view) { [self.view addSubview:v]; v.frame = self.view.bounds; }
}

%end

#pragma mark - панель уведомлений в стандартной шторке (хук экрана блокировки/шторки)
%hook CSCoverSheetViewController
- (void)viewWillAppear:(BOOL)animated { %orig; OPCCCoverWillAppear(self); }
- (void)viewDidDisappear:(BOOL)animated { %orig; OPCCPanelDetach(); }
%end

#pragma mark - инициализация
// Классы уведомлений лежат в приватных фреймворках, которые могут быть ещё не загружены к моменту старта твика —
// тогда хуки на них молча не ставились.
%ctor {
    NSArray *fw = @[@"UserNotificationsKit", @"UserNotificationsUIKit", @"PlatterKit", @"MaterialKit", @"CoverSheet", @"BannerKit", @"SpringBoardUIServices", @"ControlCenterUI"];
    for (NSString *n in fw) dlopen([[NSString stringWithFormat:@"/System/Library/PrivateFrameworks/%@.framework/%@", n, n] UTF8String], RTLD_LAZY);
    %init;
    NBInstall();      // Now Bar: свои хуки (группа NowBarHooks) и запуск источников данных
}
