TARGET := iphone:clang:27.2:26.0
INSTALL_TARGET_PROCESSES = TrollStoreLite
ARCHS = arm64e

TARGET_PRIVATE_FRAMEWORK_PATH = $(THEOS)/sdks/iPhoneOS16.5.sdk/System/Library/PrivateFrameworks
TARGET_PRIVATE_FRAMEWORK_INCLUDE_PATH = $(THEOS)/sdks/iPhoneOS16.5.sdk/System/Library/PrivateFrameworks

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = TrollStoreLite

TrollStoreLite_FILES = $(wildcard ../TrollStore/*.m) $(wildcard ../TrollStore/*.swift) $(wildcard ../Shared/*.m)
TrollStoreLite_SWIFT_BRIDGING_HEADER = ../TrollStore/TrollStoreLite-Bridging-Header.h
TrollStoreLite_FRAMEWORKS = UIKit CoreGraphics CoreServices CoreTelephony
TrollStoreLite_PRIVATE_FRAMEWORKS = Preferences MobileIcons MobileContainerManager
TrollStoreLite_LIBRARIES = archive
TrollStoreLite_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -I../Shared -I$(shell brew --prefix)/opt/libarchive/include -DTROLLSTORE_LITE -F$(THEOS)/sdks/iPhoneOS16.5.sdk/System/Library/PrivateFrameworks
TrollStoreLite_SWIFTFLAGS = -plugin-path $(shell xcrun --sdk iphoneos --show-sdk-platform-path)/Developer/usr/lib/swift/host/plugins -plugin-path $(shell xcrun --sdk iphonesimulator --show-sdk-platform-path)/Developer/usr/lib/swift/host/plugins
TrollStoreLite_LDFLAGS = -L$(shell xcrun --sdk iphoneos --show-sdk-path)/usr/lib/swift -lswiftUIKit -Wl,'-U,__swift_FORCE_LOAD_$$swiftUIKit'
TrollStoreLite_CODESIGN_FLAGS = -Sentitlements.plist

include $(THEOS_MAKE_PATH)/application.mk
