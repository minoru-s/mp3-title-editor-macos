APP_NAME := MP3 タイトル編集.app
APP_DIR := build/$(APP_NAME)
CONTENTS_DIR := $(APP_DIR)/Contents
MACOS_DIR := $(CONTENTS_DIR)/MacOS
RESOURCES_DIR := $(CONTENTS_DIR)/Resources
EXECUTABLE := $(MACOS_DIR)/MP3TitleEditor

.PHONY: all app icon verify smoke-test clean

all: app

app:
	mkdir -p "$(MACOS_DIR)" "$(RESOURCES_DIR)"
	cp Info.plist "$(CONTENTS_DIR)/Info.plist"
	cp resources/AppIcon.icns "$(RESOURCES_DIR)/AppIcon.icns"
	xcrun clang -fobjc-arc -fmodules-cache-path=build/module-cache -framework Cocoa -framework UniformTypeIdentifiers src/main.m -o "$(EXECUTABLE)"
	codesign --force --deep --sign - "$(APP_DIR)"

icon:
	./scripts/regenerate-icon.sh

smoke-test:
	./scripts/smoke-test.sh

verify: app smoke-test
	plutil -lint "$(CONTENTS_DIR)/Info.plist"
	codesign --verify --deep --strict "$(APP_DIR)"
	file "$(EXECUTABLE)"

clean:
	rm -rf build
