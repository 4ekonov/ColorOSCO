# ColorOSCC = Центр управления + Уведомления + Now Bar (rootless)
THEOS_PACKAGE_SCHEME = rootless
TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = ColorOSCC

# Tweak.xm            — хаб (запуск, жесты, перехват шторок, подмена Центра управления, сбор уведомлений)
# ControlCenter/      — Центр управления
# Notifications/      — панель уведомлений, баннеры, экран блокировки
# NowBar/             — Now Bar
ColorOSCC_FILES = Tweak.xm \
	ControlCenter/OPCCView.m ControlCenter/OPCCActions.m \
	Notifications/OPCCNotifStore.m Notifications/OPCCNotifPanel.m \
	NowBar/NBHooks.x NowBar/NBBarView.m NowBar/NBDataSource.m NowBar/NBAmbient.m NowBar/NBActions.m NowBar/NBSettings.m

ColorOSCC_FRAMEWORKS = UIKit QuartzCore MediaPlayer AVFoundation CoreLocation AudioToolbox
ColorOSCC_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-unused-variable -Wno-unused-function -Wno-unguarded-availability-new -Wno-error \
	-DNB_DEBUG=1 -I. -IControlCenter -INotifications -INowBar

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += nowbarxprefs
include $(THEOS_MAKE_PATH)/aggregate.mk
