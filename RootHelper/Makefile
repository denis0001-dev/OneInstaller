TARGET := iphone:clang:27.2:14.0
ARCHS = arm64

TOOL_NAME = trollstorehelper_lite

TARGET_PRIVATE_FRAMEWORK_PATH = $(THEOS)/sdks/iPhoneOS16.5.sdk/System/Library/PrivateFrameworks
TARGET_PRIVATE_FRAMEWORK_INCLUDE_PATH = $(THEOS)/sdks/iPhoneOS16.5.sdk/System/Library/PrivateFrameworks

include $(THEOS)/makefiles/common.mk

$(TOOL_NAME)_FILES = $(wildcard *.m) $(wildcard *.c) $(wildcard ../Shared/*.m) $(wildcard macholib/*.c)
$(TOOL_NAME)_CODESIGN_FLAGS = -Sentitlements.plist

$(TOOL_NAME)_CFLAGS = -fobjc-arc -I../Shared $(shell pkg-config --cflags libcrypto) -Imacholib -I$(shell brew --prefix)/opt/libarchive/include -F$(THEOS)/sdks/iPhoneOS16.5.sdk/System/Library/PrivateFrameworks -DTROLLSTORE_LITE -DDISABLE_SIGNING=1

$(TOOL_NAME)_INSTALL_PATH = /usr/local/bin
$(TOOL_NAME)_LIBRARIES = archive
$(TOOL_NAME)_FRAMEWORKS = CoreTelephony
$(TOOL_NAME)_PRIVATE_FRAMEWORKS = SpringBoardServices BackBoardServices MobileContainerManager FrontBoardServices RunningBoardServices

include $(THEOS_MAKE_PATH)/tool.mk
