TWEAK_NAME = TikTokAccentColor

TikTokAccentColor_FILES = Tweak.x
TikTokAccentColor_CFLAGS = -fobjc-arc
TikTokAccentColor_CFLAGS = -fobjc-arc -Wno-error
TikTokAccentColor_FRAMEWORKS = UIKit CoreGraphics QuartzCore

include $(THEOS_MAKE_PATH)/tweak.mk
