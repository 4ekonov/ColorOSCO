#import <UIKit/UIKit.h>
extern NSString *const OPCCNotifsChanged;

@interface OPCCNotif : NSObject
@property (nonatomic, copy) NSString *ident, *bundleID, *appName, *title, *message;
@property (nonatomic, strong) NSDate *date;
@property (nonatomic, strong) id request;
@property (nonatomic, strong) NSArray *actions;   // дополнительные действия («Прочитано», «Ответить»…)
@property (nonatomic, strong) id defaultAction;
@end

// Хранилище уведомлений: наполняется хуками в Tweak.xm
@interface OPCCNotifStore : NSObject
+ (NSArray<OPCCNotif *> *)all;
+ (void)post:(id)request;
+ (void)withdraw:(id)request;
+ (void)clear:(OPCCNotif *)n;
+ (void)clearAll;
+ (BOOL)testMode;
+ (void)setTestMode:(BOOL)on;       // тестовые уведомления для проверки всех функций
+ (void)runAction:(id)action;          // выполнить действие уведомления
+ (void)openNotif:(OPCCNotif *)n;      // открыть уведомление (действие по умолчанию или приложение)
@end

// Панель уведомлений в стиле ColorOS: встраивается в стандартную шторку (стандартный жест и анимацию ведёт система) + список на экране блокировки
@interface OPCCNotifPanel : NSObject
+ (BOOL)isShown;
+ (void)hide;                                              // закрыть шторку уведомлений (через обработчик из Tweak.xm)
+ (void)setDismissHandler:(void (^)(void))block;
+ (void)attachPanelTo:(UIView *)host;                      // встроить панель в стандартную шторку (CSCoverSheetViewController.view)
+ (void)detachPanel;
+ (BOOL)lockOverlayVisible;
+ (void)attachLockListTo:(UIView *)host above:(UIView *)ref capsuleTop:(CGFloat)top capsuleBottom:(CGFloat)bottom;   // встроить наш список в экран блокировки; top/bottom — рамка капсулы Now Bar в координатах окна (0 — капсулы нет): список идёт под неё, а у низа мягко размывается
+ (void)detachLockList;
@end

// Всплывающие уведомления (капсулы поверх всего)
@interface OPCCBanner : NSObject
+ (void)show:(OPCCNotif *)n;
+ (void)show:(OPCCNotif *)n force:(BOOL)force;
+ (BOOL)isVisible;
@end
