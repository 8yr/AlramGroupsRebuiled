TARGET := iphone:clang:16.5:14.0
ARCHS := arm64 arm64e
INSTALL_TARGET_PROCESSES = MobileTimer
THEOS_PACKAGE_SCHEME = rootless

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = AlramGroupsRebuiled
AlramGroupsRebuiled_FILES = Tweak.x
AlramGroupsRebuiled_CFLAGS = -fobjc-arc
AlramGroupsRebuiled_FRAMEWORKS = UIKit Foundation

include $(THEOS_MAKE_PATH)/tweak.mk

after-install::
	install.exec "killall -9 MobileTimer || true"
