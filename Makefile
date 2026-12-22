SOURCES := $(wildcard Sources/*.swift)
FLAGS := -swift-version 5 -target $(shell uname -m)-apple-macosx14.0 -module-cache-path .build/cache -parse-as-library
APP := Pano.app
SIGN_IDENTITY ?= $(if $(wildcard .signing-identity),$(shell cat .signing-identity),Pano Local Code Signing)
OPTIMIZATION ?= -O
BIN := $(APP)/Contents/MacOS/Pano
.PHONY: all run test
all: $(BIN)
$(BIN): $(SOURCES) Info.plist Makefile $(wildcard .signing-identity) .build/Pano.icns
	@test -n "$(SIGN_IDENTITY)" && test "$(SIGN_IDENTITY)" != "-" || { echo "Kalıcı imzalama kimliği gerekli."; exit 1; }
	@set -eu; \
	stage=$$(mktemp -d .build/package.XXXXXXXX); \
	trap 'rm -rf "$$stage"' EXIT; \
	bundle="$$stage/Pano.app"; \
	mkdir -p "$$bundle/Contents/MacOS" "$$bundle/Contents/Resources"; \
	swiftc $(FLAGS) $(OPTIMIZATION) $(SOURCES) -o "$$bundle/Contents/MacOS/Pano"; \
	cp .build/Pano.icns "$$bundle/Contents/Resources/"; \
	cp Info.plist "$$bundle/Contents/"; \
	codesign --force --sign "$(SIGN_IDENTITY)" --options runtime "$$bundle"; \
	codesign --verify --strict "$$bundle"; \
	ditto "$$bundle" "$(APP)"
	codesign --verify --strict "$(APP)"
run: all
	open $(APP)
test: .build/checks
	.build/checks
.build/checks: $(SOURCES) Tests/Checks.swift Makefile
	mkdir -p .build
	swiftc $(FLAGS) $(filter-out Sources/App.swift,$(SOURCES)) Tests/*.swift -o .build/checks
.build/Pano.icns: Tools/Icon.swift
	mkdir -p .build
	swift -module-cache-path .build/cache Tools/Icon.swift
	iconutil -c icns .build/Pano.iconset -o $@
