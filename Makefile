ARCHS = armv7
TARGET = iphone:clang:9.3:9.0
THEOS_PACKAGE_SCHEME =
include $(THEOS)/makefiles/common.mk
APPLICATION_NAME = SmartAssistant
LIK_MODULES = Core Network Secrets UI
include vendor/Legacy-iOS-Kit/kit.mk
SmartAssistant_FILES = app/main.m app/SAOffline.m offline/llm.c $(LIK_FILES)
SmartAssistant_FRAMEWORKS = UIKit AVFoundation QuartzCore $(LIK_FRAMEWORKS)
SmartAssistant_CFLAGS = $(LIK_CFLAGS) -marm -fno-optimize-sibling-calls -DSA_EMBEDDED=1 -I$(CURDIR)/app/generated
SmartAssistant_LDFLAGS = -lc++
SmartAssistant_INSTALL_PATH = /Applications
include $(THEOS_MAKE_PATH)/application.mk
