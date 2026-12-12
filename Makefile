TARGET := iphone:clang:latest:13.0
ARCHS = arm64

include $(THEOS)/makefiles/common.mk

LIBRARY_NAME = TikTokAccent
TikTokAccent_FILES = Tweak.m
TikTokAccent_CFLAGS = -fobjc-arc
TikTokAccent_FRAMEWORKS = UIKit QuartzCore

include $(THEOS_MAKE_PATH)/library.mk
