SWIFT       := swift
CONFIG      := debug
INSTALL_DIR := $(HOME)/.local/bin

# Per-arch build output directories (deterministic, no shell invocation needed)
BIN_ARM  := .build/arm64-apple-macosx/$(CONFIG)
BIN_X86  := .build/x86_64-apple-macosx/$(CONFIG)
UNIV_DIR := .build/universal/$(CONFIG)

# The app bundle is assembled from the universal binaries
APP_BUNDLE := $(UNIV_DIR)/Enclave.app
APP_BINARY := $(APP_BUNDLE)/Contents/MacOS/Enclave
INFO_PLIST := Resources/Enclave-Info.plist
ICON       := Resources/AppIcon.icns

.PHONY: all build install run clean

## Default: build universal binaries and install enclavectl
all: build install

## Build for arm64 and x86_64, then lipo into universal binaries
build:
	$(SWIFT) build -c $(CONFIG) --arch arm64
	$(SWIFT) build -c $(CONFIG) --arch x86_64
	@mkdir -p $(UNIV_DIR)
	lipo -create $(BIN_ARM)/Enclave     $(BIN_X86)/Enclave     -output $(UNIV_DIR)/Enclave
	lipo -create $(BIN_ARM)/enclavectl  $(BIN_X86)/enclavectl  -output $(UNIV_DIR)/enclavectl
	@echo "Universal binaries → $(UNIV_DIR)/"

## Install enclavectl to $(INSTALL_DIR)
install: build
	@mkdir -p $(INSTALL_DIR)
	cp $(UNIV_DIR)/enclavectl $(INSTALL_DIR)/enclavectl
	codesign --force --sign - $(INSTALL_DIR)/enclavectl
	@echo "Installed enclavectl → $(INSTALL_DIR)/enclavectl"

## Assemble the app bundle, sign it, register it with LaunchServices, and launch it
run: build install
	@mkdir -p "$(APP_BUNDLE)/Contents/MacOS"
	@mkdir -p "$(APP_BUNDLE)/Contents/Resources"
	cp $(INFO_PLIST) "$(APP_BUNDLE)/Contents/Info.plist"
	cp $(UNIV_DIR)/Enclave "$(APP_BINARY)"
	cp $(UNIV_DIR)/enclavectl "$(APP_BUNDLE)/Contents/MacOS/enclavectl"
	cp $(ICON) "$(APP_BUNDLE)/Contents/Resources/AppIcon.icns"
	codesign --force --deep --sign - --identifier "com.mhds.enclave.app" "$(APP_BUNDLE)"
	/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
		-f "$(APP_BUNDLE)"
	-pkill -x Enclave 2>/dev/null; sleep 0.5
	open "$(APP_BUNDLE)"
	@echo "Enclave running from $(APP_BUNDLE)"

## Remove all build artifacts
clean:
	$(SWIFT) package clean
	rm -rf .build/universal
