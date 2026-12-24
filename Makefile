SWIFT       := swift
CONFIG      := debug
INSTALL_DIR := $(HOME)/.local/bin
USER_APPS   := $(HOME)/Applications

UNIV_DIR    := .build/universal/$(CONFIG)
STAGED_APP  := $(UNIV_DIR)/Enclave.app
APP_BUNDLE  := $(USER_APPS)/Enclave.app
INFO_PLIST  := Resources/Enclave-Info.plist
ICON        := Resources/AppIcon.icns

# Auto-detect a real Apple codesigning identity in Keychain (preferring Developer ID Application
# so local installs match notarized GitHub Releases seamlessly for auto-updates).
# Falls back to Apple Development, then ad-hoc "-" if no signing identity is present.
CODESIGN_ID := $(shell security find-identity -v -p codesigning 2>/dev/null \
	| awk -F '"' '/Developer ID Application:/ { print $$2; exit }')
ifeq ($(strip $(CODESIGN_ID)),)
CODESIGN_ID := $(shell security find-identity -v -p codesigning 2>/dev/null \
	| awk -F '"' '/Apple Development:/ { print $$2; exit }')
endif
ifeq ($(strip $(CODESIGN_ID)),)
CODESIGN_ID := -
endif

.PHONY: all build install icon run clean

## Default: build universal binaries and install enclavectl
all: build install

## Regenerate AppIcon.icns and enclave-logo.png from vector generator
icon:
	$(SWIFT) scripts/generate-icon.swift

## Build universal binaries (arm64 + x86_64) via SwiftPM and stage into $(UNIV_DIR)
build:
	$(SWIFT) build -c $(CONFIG) --arch arm64 --arch x86_64
	@BIN_DIR="$$($(SWIFT) build -c $(CONFIG) --arch arm64 --arch x86_64 --show-bin-path)" && \
	mkdir -p "$(UNIV_DIR)" && \
	cp "$$BIN_DIR/Enclave"    "$(UNIV_DIR)/Enclave" && \
	cp "$$BIN_DIR/enclavectl" "$(UNIV_DIR)/enclavectl"
	@echo "Universal binaries → $(UNIV_DIR)/"

## Install enclavectl to $(INSTALL_DIR)
install: build
	@mkdir -p "$(INSTALL_DIR)"
	cp "$(UNIV_DIR)/enclavectl" "$(INSTALL_DIR)/enclavectl"
	codesign --force --sign "$(CODESIGN_ID)" "$(INSTALL_DIR)/enclavectl"
	@echo "Installed enclavectl → $(INSTALL_DIR)/enclavectl"

## Assemble Enclave.app into ~/Applications/Enclave.app, sign with real identity, and launch
run: build install
	@mkdir -p "$(STAGED_APP)/Contents/MacOS"
	@mkdir -p "$(STAGED_APP)/Contents/Resources"
	cp "$(INFO_PLIST)" "$(STAGED_APP)/Contents/Info.plist"
	cp "$(UNIV_DIR)/Enclave" "$(STAGED_APP)/Contents/MacOS/Enclave"
	cp "$(UNIV_DIR)/enclavectl" "$(STAGED_APP)/Contents/MacOS/enclavectl"
	cp "$(ICON)" "$(STAGED_APP)/Contents/Resources/AppIcon.icns"
	codesign --force --sign "$(CODESIGN_ID)" "$(STAGED_APP)/Contents/MacOS/enclavectl"
	codesign --force --sign "$(CODESIGN_ID)" --identifier "com.mhds.enclave.app" "$(STAGED_APP)"
	@mkdir -p "$(USER_APPS)"
	@rm -rf "$(APP_BUNDLE)"
	cp -R "$(STAGED_APP)" "$(APP_BUNDLE)"
	/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
		-f "$(APP_BUNDLE)"
	-pkill -x Enclave 2>/dev/null; sleep 0.5
	open "$(APP_BUNDLE)"
	@echo "Enclave signed with '$(CODESIGN_ID)' and running from $(APP_BUNDLE)"

## Remove all build artifacts
clean:
	$(SWIFT) package clean
	rm -rf .build/universal
