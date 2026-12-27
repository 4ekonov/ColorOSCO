# ColorOSCC = Центр управления + Уведомления (rootless, iOS 16)
THEOS_PACKAGE_SCHEME = rootless
TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = ColorOSCC

# Tweak.xm            — хаб (запуск, панель уведомлений в стандартной шторке, список на локскрине, подмена Центра управления, сбор уведомлений)
# ControlCenter/      — Центр управления
# Notifications/      — панель уведомлений, баннеры, экран блокировки
ColorOSCC_FILES = Tweak.xm \
	ControlCenter/OPCCView.m ControlCenter/OPCCActions.m \
	Notifications/OPCCNotifStore.m Notifications/OPCCNotifPanel.m

ColorOSCC_FRAMEWORKS = UIKit QuartzCore MediaPlayer AVFoundation CoreLocation AudioToolbox
ColorOSCC_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-unused-variable -Wno-unused-function -Wno-unguarded-availability-new -Wno-error \
	-I. -IControlCenter -INotifications

include $(THEOS_MAKE_PATH)/tweak.mk

# Страховка от остатков старых файлов в репозитории: пакет не должен содержать ничего от отдельного твика NowBarX
# (иначе dpkg отказывается ставить: «trying to overwrite ... NowBarX.plist, which is also in package com.nowbarx.tweak»)
before-package::
	$(ECHO_NOTHING)rm -f $(THEOS_STAGING_DIR)$(THEOS_PACKAGE_INSTALL_PREFIX)/Library/PreferenceLoader/Preferences/NowBarX.plist$(ECHO_END)
	$(ECHO_NOTHING)rm -rf $(THEOS_STAGING_DIR)$(THEOS_PACKAGE_INSTALL_PREFIX)/Library/PreferenceBundles/nowbarxprefs.bundle$(ECHO_END)
