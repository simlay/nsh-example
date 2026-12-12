EMULATOR='booted'
DEVICE_ID=aoeu
TEAM_ID=aoeu

WRAPPER_ID=com.simlay.net.Dinghy
XCWRAPPER_ID=com.simlay.net.DinghyUITests.xctrunner

GET_CONTAINER=xcrun simctl get_app_container $(EMULATOR)
DINGHY_CONTAINER_CMD=$(GET_CONTAINER) $(WRAPPER_ID)
DINGHY_CONTAINER=$(shell $(DINGHY_CONTAINER_CMD) data)

XCTEST_CONTAINER_CMD=$(GET_CONTAINER) $(XCWRAPPER_ID)
XCTEST_CONTAINER=$(shell $(XCTEST_CONTAINER_CMD) data)
LAUNCH=xcrun simctl launch --terminate-running-process $(EMULATOR)

#LLVM_COV=xcrun llvm-cov
#LLVM_PROFDATA=xcrun llvm-profdata

LLVM_COV=$(shell rustc --print sysroot)/lib/rustlib/aarch64-apple-darwin/bin/llvm-cov
LLVM_PROFDATA=$(shell rustc --print sysroot)/lib/rustlib/aarch64-apple-darwin/bin/llvm-profdata

COV_IGNORE_LIST=--ignore-filename-regex='/.cargo/registry' --ignore-filename-regex='/.rustup' --ignore-filename-regex='/objc2'

COV_REPORT=$(LLVM_COV) report -Xdemangler=rustfilt --use-color   $(COV_IGNORE_LIST) -instr-profile
COV_EXPORT=$(LLVM_COV) export -Xdemangler=rustfilt --format lcov $(COV_IGNORE_LIST) -instr-profile


build:
	cargo build --target aarch64-apple-ios-sim --all --all-targets

bundle: build
	cp ./target/aarch64-apple-ios-sim/debug/nsh-app-nsh-example ./RustWrapper.app/simple

install: bundle
	xcrun simctl install $(EMULATOR) ./RustWrapper.app/

run: install
	SIMCTL_CHILD_LLVM_PROFILE_FILE="$(DINGHY_CONTAINER)/Documents/dinghy.profraw" $(LAUNCH) $(WRAPPER_ID)

debug: install
	./openDebug.scpt $(shell xcrun simctl launch --stdout=$(PWD)/stdout.txt --stderr=$(PWD)/stderr.txt --terminate-running-process $(EMULATOR) $(WRAPPER_ID) | awk '{print $$2}')

debug-wait: install
	xcrun simctl launch --wait-for-debugger --console --terminate-running-process $(EMULATOR) $(WRAPPER_ID)


watch-swap:
	cargo watch -s 'make run-no-wait' -w ./src -w ./Cargo.toml -w ./examples/

watch:
	cargo watch -s 'make run' -w ./src -w ./Cargo.toml -w ./examples/

screenshot: install
	xcrun simctl launch --stdout=$(PWD)/stdout.txt --stderr=$(PWD)/stderr.txt --terminate-running-process $(EMULATOR) $(WRAPPER_ID)
	sleep 2
	xcrun simctl io $(EMULATOR) screenshot screenshot.png
	#sips -Z 1278 screenshot.png

record-and-stop: install
	xcrun simctl launch --stdout=$(PWD)/stdout.txt --stderr=$(PWD)/stderr.txt --terminate-running-process $(EMULATOR) $(WRAPPER_ID) --record
	xcrun simctl io $(EMULATOR) recordVideo -f record.mp4 &
	sleep 2
	ps | grep 'simctl io $(EMULATOR)  recordVideo' | grep -v grep | awk '{print $$1}' | xargs kill -s SIGINT

record:
	xcrun simctl io $(EMULATOR) recordVideo -f record.mp4

compress-recording:
	ffmpeg -i record.mp4 -c:v libx264 -crf 30 record-compressed.mp4

gh-summary:
	@touch stdout.txt stderr.txt
	echo "## APP STDOUT" > Summary.md
	echo \`\`\` >> Summary.md
	cat stdout.txt >> Summary.md
	echo \`\`\` >> Summary.md
	echo "## APP STDERR" >> Summary.md
	echo \`\`\` >> Summary.md
	cat stderr.txt >> Summary.md
	echo \`\`\` >> Summary.md
	echo "## SCREENSHOT" >> Summary.md
	echo "![Screenshot](${SCREENSHOT_URL})" >> Summary.md

device-build:
	cargo build --target aarch64-apple-ios --all --all-targets

device-bundle: device-build device-add-entitlements
	cp ./target/aarch64-apple-ios/debug/examples/simple ./RustWrapper.app/
	cp ./target/aarch64-apple-ios/debug/ui_tests ./RustUITests-Runner.app/PlugIns/DinghyUITests.xctest/

device-install: sign-bundle
	xcrun devicectl device install app --device $(DEVICE_ID) ./RustWrapper.app/

device-run: sign-bundle device-install
	xcrun devicectl device  process launch --device $(DEVICE_ID) $(WRAPPER_ID)

device-clear-entitlements:
	/usr/libexec/PlistBuddy -x -c "Delete :application-identifier"              ./RustWrapper.app/entitlements.plist || true
	/usr/libexec/PlistBuddy -x -c "Delete :com.apple.developer.team-identifier" ./RustWrapper.app/entitlements.plist || true
	/usr/libexec/PlistBuddy -x -c "Delete :application-identifier"              ./RustUITests-Runner.app/entitlements.plist || true
	/usr/libexec/PlistBuddy -x -c "Delete :com.apple.developer.team-identifier" ./RustUITests-Runner.app/entitlements.plist || true

device-add-entitlements: device-clear-entitlements
	/usr/libexec/PlistBuddy -x -c "Add :application-identifier string $(TEAM_ID).$(WRAPPER_ID)" ./RustWrapper.app/entitlements.plist
	/usr/libexec/PlistBuddy -x -c "Add :com.apple.developer.team-identifier string $(TEAM_ID)"  ./RustWrapper.app/entitlements.plist
	/usr/libexec/PlistBuddy -x -c "Add :application-identifier string $(TEAM_ID).$(XCWRAPPER_ID)" ./RustUITests-Runner.app/entitlements.plist
	/usr/libexec/PlistBuddy -x -c "Add :com.apple.developer.team-identifier string $(TEAM_ID)"  ./RustUITests-Runner.app/entitlements.plist

sign-bundle: device-bundle device-add-entitlements
	codesign -vvv -f -s "sebastian.imlay@gmail.com" --entitlements ./RustWrapper.app/entitlements.plist ./RustWrapper.app/
	codesign -vvv -d  --entitlements - --xml ./RustWrapper.app/
	codesign -vvv -f -s "sebastian.imlay@gmail.com" --entitlements ./RustUITests-Runner.app/entitlements.plist ./RustUITests-Runner.app/
	codesign -vvv -d  --entitlements - --xml ./RustUITests-Runner.app/

ui-tests-build:
	cargo build --target aarch64-apple-ios-sim -p ui_tests

ui-tests-bundle-tools: ui-tests-build
	cp $(shell xcode-select --print-path)/Platforms/IPhoneSimulator.platform/Developer/Library/Xcode/Agents/XCTRunner.app/XCTRunner                ./RustUITests-Runner.app/
	cp -r $(shell xcode-select --print-path)/Platforms/IPhoneSimulator.platform/Developer/Library/Frameworks                                       ./RustUITests-Runner.app/
	cp -r $(shell xcode-select --print-path)/Platforms/IPhoneSimulator.platform/Developer/Library/PrivateFrameworks/XCTestCore.framework           ./RustUITests-Runner.app/Frameworks/
	cp -r $(shell xcode-select --print-path)/Platforms/IPhoneSimulator.platform/Developer/Library/PrivateFrameworks/XCTestSupport.framework        ./RustUITests-Runner.app/Frameworks/
	#cp -r $(shell xcode-select --print-path)/Platforms/IPhoneSimulator.platform/Developer/Library/PrivateFrameworks/XCUnit.framework               ./RustUITests-Runner.app/Frameworks/
	cp -r $(shell xcode-select --print-path)/Platforms/IPhoneSimulator.platform/Developer/Library/PrivateFrameworks/XCTAutomationSupport.framework ./RustUITests-Runner.app/Frameworks/
	cp $(shell xcode-select --print-path)/Platforms/IPhoneSimulator.platform/Developer/usr/lib/lib_TestingInterop.dylib ./RustUITests-Runner.app/Frameworks/
	rm -r RustUITests-Runner.app/Frameworks/_Testing_CoreTransferable.framework

ui-tests-bundle: ui-tests-bundle-tools
	cp ./target/aarch64-apple-ios-sim/debug/ui_tests  ./RustUITests-Runner.app/Plugins/DinghyUITests.xctest/

ui-tests-install: ui-tests-bundle
	#@xcrun simctl uninstall $(EMULATOR) $(XCWRAPPER_ID)
	@xcrun simctl install $(EMULATOR) RustUITests-Runner.app/

ui-tests-xctest-configuration: ui-tests-install
	cat ui_tests/ui_tests.xctestconfiguration.base | \
		sed "s:UI_TEST_WRAPPER_CONTAINER:$(shell $(XCTEST_CONTAINER_CMD)):g" | \
		sed "s:WRAPPER_APP_CONTAINER:$(shell $(DINGHY_CONTAINER_CMD)):g" | \
		sed "s:WRAPPER_APP_ID:$(WRAPPER_ID):g" \
		> ui_tests/ui_tests.xctestconfiguration

ui-tests-run: install ui-tests-install ui-tests-xctest-configuration
	SIMCTL_CHILD_DINGHY_LLVM_PROFILE_FILE="$(DINGHY_CONTAINER)/Documents/dinghy.profraw" SIMCTL_CHILD_LLVM_PROFILE_FILE="$(XCTEST_CONTAINER)/Documents/xctrunner.profraw" $(LAUNCH) $(XCWRAPPER_ID) 2>&1 | tee $(PWD)/stdout.txt
	sleep 5
	make ui-tests-cp-screenshot

ui-tests-cp-screenshot:
	@mkdir -p ui_screenshots
	@XCTEST_DIR="$(XCTEST_CONTAINER)/Documents"; \
	for f in "$$XCTEST_DIR"/*.png; do \
		[ -f "$$f" ] && cp "$$f" "ui_screenshots/"; \
	done
	@for f in ui_screenshots/*.png; do sips -Z 1278 "$$f" > /dev/null; done

ui-tests-cov: ui-tests-run
	mkdir -p target/cov
	cp "$(XCTEST_CONTAINER)/Documents/xctrunner.profraw" ./target/cov/xctrunner.profraw
	cp "$(DINGHY_CONTAINER)/Documents/dinghy.profraw" ./target/cov/dinghy.profraw
	du -hs ./target/cov/*.profraw
	$(LLVM_PROFDATA)  merge -sparse ./target/cov/xctrunner.profraw -o ./target/cov/xctrunner.profdata
	$(LLVM_PROFDATA)  merge -sparse    ./target/cov/dinghy.profraw -o ./target/cov/dinghy.profdata
	$(COV_REPORT) ./target/cov/xctrunner.profdata ./target/aarch64-apple-ios-sim/debug/ui_tests
	$(COV_REPORT) ./target/cov/dinghy.profdata    ./target/aarch64-apple-ios-sim/debug/examples/simple
	$(COV_EXPORT) ./target/cov/xctrunner.profdata ./target/aarch64-apple-ios-sim/debug/ui_tests        > ./target/cov/xctrunner-lcov.info
	$(COV_EXPORT) ./target/cov/dinghy.profdata    ./target/aarch64-apple-ios-sim/debug/examples/simple > ./target/cov/dinghy-lcov.info
	genhtml ./target/cov/dinghy-lcov.info ./target/cov/xctrunner-lcov.info -o ./target/cov/
	# This could be for merging test coverage from `cargo test`
	#cp "$(shell xcrun simctl get_app_container $(EMULATOR) Dinghy data)/Documents/tests.profraw" ./target/cov/tests.profraw
	#xcrun llvm-profdata merge -sparse    ./target/cov/tests.profraw  -o ./target/cov/tests.profdata
	#$(COV_REPORT) ./target/cov/tests.profdata    ./target/dinghy/ferris_ui-51928494b02468a5/ferris-ui/Dinghy.app/Dinghy

install-swift:
	make -C ./swift-example/ install

ui-tests-run-swift: install-swift ui-tests-install ui-tests-xctest-configuration
	SIMCTL_CHILD_XCTestConfigurationFilePath=$(PWD)/ui_tests/ui_tests.xctestconfiguration \
		xcrun simctl launch --console $(EMULATOR) $(XCWRAPPER_ID) 2>&1 | tee $(PWD)/stdout.txt
	make ui-tests-cp-screenshot

# ---------------------------------------------------------------------------
# Android (nsh runtime bundled via Gradle, built with cargo + the NDK -- no
# nsh CLI involved).
#
# `make android-build` compiles the app's rust cdylib for every supported ABI
# and drops each into the app module's `jniLibs/<abi>/` directory, renamed to
# `libnsh.so` so the runtime's `System.loadLibrary("nsh")` finds it. The
# Gradle modules live in `android/`.
# ---------------------------------------------------------------------------

ANDROID_DIR=android
# The Gradle project lives in android/; the nsh runtime is provided by the
# nsh.aar from the nsh-embed-android release package (android/runtime/libs/).
# Override ANDROID_HOME in the shell to relocate the SDK/NDK.
ANDROID_HOME ?= /opt/projects/Android/Sdk
ANDROID_NDK ?= $(shell for v in 29 27 26; do d=$$(ls -d $(ANDROID_HOME)/ndk/$$v.* 2>/dev/null | head -1); test -n "$$d" && echo "$$d" && exit 0; done; echo $(ANDROID_HOME)/ndk/26.3.11579264)
# Gradle's default user home (~/.gradle) may be read-only in sandboxes, so
# keep the wrapper dist cache and build state in a project-local dir.
GRADLE_USER_HOME ?= $(ANDROID_DIR)/.gradle-home

# <cargo triple> <abi dir> <ndk clang wrapper>
ANDROID_TRIPLES := aarch64-linux-android:arm64-v8a:aarch64-linux-android26-clang \
                   x86_64-linux-android:x86_64:x86_64-linux-android26-clang \
                   armv7-linux-androideabi:armeabi-v7a:armv7a-linux-androideabi26-clang

# Compute the adb device serial (prefer emulator, else first attached device).
# Returns empty string if no device is found.
ANDROID_SERIAL := $(shell \
    SERIAL=$$(adb devices -l 2>/dev/null | grep -E "^emulator-" | head -n 1 | awk '{print $$1}'); \
    if [ -z "$$SERIAL" ]; then \
        SERIAL=$$(adb devices 2>/dev/null | grep -E "[[:space:]]device$$" | head -n 1 | awk '{print $$1}'); \
    fi; \
    echo "$$SERIAL" \
)
APP_PACKAGE := com.example.nshexample
MAIN_ACTIVITY := com.longbridge.nsh.AppActivity
APK := $(ANDROID_DIR)/app/build/outputs/apk/debug/app-debug.apk

# The nsh runtime AAR is downloaded from GitHub releases.
#
# By default the version is derived from Cargo.lock -- the resolved
# `nsh-platform-android` that the app is compiled against -- so bumping
# `nsh-*` in Cargo.toml propagates the matching runtime automatically:
# no manual NSH_VERSION edits and a cache that cannot go stale, since
# downloads are keyed by version. Override to pin a release explicitly,
# e.g.:
#   make NSH_VERSION=0.7.1 android-build
# or pass NSH_VERSION=latest to track the newest stable release.
NSH_VERSION ?= $(shell \
    awk '/^\[\[package\]\]/{in_pkg=0} \
              /^name = "nsh-platform-android"$$/{in_pkg=1} \
              in_pkg && /^version = "/{gsub(/"/, "", $$3); print $$3; exit}' \
        Cargo.lock)
ifeq ($(strip $(NSH_VERSION)),)
$(error Could not find the resolved nsh-platform-android version in Cargo.lock. Run `cargo generate-lockfile` first, or pass NSH_VERSION explicitly.)
endif
NSH_CACHE := $(ANDROID_DIR)/.cache
NSH_EMBED_ZIP := $(NSH_CACHE)/nsh-embed-android-v$(NSH_VERSION).zip
NSH_AAR := $(ANDROID_DIR)/runtime/libs/nsh.aar

# Release URL for the zip + its pinned .sha256 checksum.
NSH_RELEASE_URL := https://github.com/longbridge/nsh/releases/download/$(if $(filter latest,$(NSH_VERSION)),latest,v$(NSH_VERSION))
NSH_VERSION_LABEL := $(if $(filter latest,$(NSH_VERSION)),latest,v$(NSH_VERSION))

# sha256 tool: GNU coreutils provides `sha256sum` (Linux), macOS ships
# `shasum` (via perl). Detect whichever is present at make-parse time.
SHA256_TOOL := $(shell if command -v sha256sum >/dev/null 2>&1; then echo sha256sum; else echo "shasum -a 256"; fi)

# Fetch the nsh-embed-android.zip for $(NSH_VERSION) and verify it against the
# checksum the release publishes. The .tmp staging name means a failed or
# interrupted download never leaves a corrupt file behind that would satisfy
# the file-target check on a later run.
$(NSH_EMBED_ZIP):
	@mkdir -p $(NSH_CACHE)
	@echo "==> downloading nsh-embed-android.zip $(NSH_VERSION_LABEL)"
	@curl -fsSL $(NSH_RELEASE_URL)/nsh-embed-android.zip -o $@.tmp
	@curl -fsSL $(NSH_RELEASE_URL)/nsh-embed-android.zip.sha256 -o $@.sha256
	@EXPECTED=$$(awk '{print $$1}' $@.sha256); \
	ACTUAL=$$($(SHA256_TOOL) $@.tmp | awk '{print $$1}'); \
	if [ "$$EXPECTED" != "$$ACTUAL" ]; then \
		echo "==> checksum mismatch for nsh-embed-android $(NSH_VERSION_LABEL):"; \
		echo "     expected $$EXPECTED"; \
		echo "     actual   $$ACTUAL"; \
		rm -f $@.tmp $@.sha256; \
		exit 1; \
	fi; \
	mv $@.tmp $@; \
	rm -f $@.sha256

# Extract the nsh.aar from the verified zip. Re-runs whenever the versioned
# zip (i.e. the nsh version) changes. Extraction is per-version so nothing
# stale can linger from an older release.
NSH_AAR_EXTRACT_DIR := $(NSH_CACHE)/nsh-embed-android-v$(NSH_VERSION)
$(NSH_AAR): $(NSH_EMBED_ZIP)
	@mkdir -p $$(dirname $(NSH_AAR)) $(NSH_AAR_EXTRACT_DIR)
	unzip -o $(NSH_EMBED_ZIP) "nsh-embed-android/nsh.aar" -d $(NSH_AAR_EXTRACT_DIR)
	cp $(NSH_AAR_EXTRACT_DIR)/nsh-embed-android/nsh.aar $(NSH_AAR)

android-build: $(NSH_AAR)
	@set -e; \
	NDK=$(ANDROID_NDK); \
	OS_NAME=$$(echo "$$(uname -s)" | tr '[:upper:]' '[:lower:]'); \
	CLANG=$$NDK/toolchains/llvm/prebuilt/$$OS_NAME-x86_64/bin; \
	echo "==> building all Android ABIs"; \
	env \
		"CC_aarch64_linux_android=$$CLANG/aarch64-linux-android26-clang" \
		"AR_aarch64_linux_android=$$CLANG/llvm-ar" \
		"CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER=$$CLANG/aarch64-linux-android26-clang" \
		"CC_x86_64_linux_android=$$CLANG/x86_64-linux-android26-clang" \
		"AR_x86_64_linux_android=$$CLANG/llvm-ar" \
		"CARGO_TARGET_X86_64_LINUX_ANDROID_LINKER=$$CLANG/x86_64-linux-android26-clang" \
		"CC_armv7_linux_androideabi=$$CLANG/armv7a-linux-androideabi26-clang" \
		"AR_armv7_linux_androideabi=$$CLANG/llvm-ar" \
		"CARGO_TARGET_ARMV7_LINUX_ANDROIDEABI_LINKER=$$CLANG/armv7a-linux-androideabi26-clang" \
		ANDROID_NDK_ROOT=$$NDK \
		BINDGEN_EXTRA_CLANG_ARGS=--sysroot=$$CLANG/../sysroot \
		cargo build --release \
			--target aarch64-linux-android \
			--target x86_64-linux-android \
			--target armv7-linux-androideabi \
			--lib \
			--features nsh-platform-android/dev; \
	mkdir -p $(ANDROID_DIR)/app/src/main/jniLibs/arm64-v8a; \
	cp target/aarch64-linux-android/release/libnsh_app_nsh_example.so $(ANDROID_DIR)/app/src/main/jniLibs/arm64-v8a/libnsh.so; \
	echo "    -> $(ANDROID_DIR)/app/src/main/jniLibs/arm64-v8a/libnsh.so"; \
	mkdir -p $(ANDROID_DIR)/app/src/main/jniLibs/x86_64; \
	cp target/x86_64-linux-android/release/libnsh_app_nsh_example.so $(ANDROID_DIR)/app/src/main/jniLibs/x86_64/libnsh.so; \
	echo "    -> $(ANDROID_DIR)/app/src/main/jniLibs/x86_64/libnsh.so"; \
	mkdir -p $(ANDROID_DIR)/app/src/main/jniLibs/armeabi-v7a; \
	cp target/armv7-linux-androideabi/release/libnsh_app_nsh_example.so $(ANDROID_DIR)/app/src/main/jniLibs/armeabi-v7a/libnsh.so; \
	echo "    -> $(ANDROID_DIR)/app/src/main/jniLibs/armeabi-v7a/libnsh.so"

android-apk: android-build
	# Build APK with ABI splits - each APK contains only the native lib for one ABI
	GRADLE_USER_HOME=$(GRADLE_USER_HOME) ANDROID_HOME=$(ANDROID_HOME) $(ANDROID_DIR)/gradlew -p $(ANDROID_DIR) :app:assembleDebug

android-install: android-apk
	@TARGET_ABI=$$(adb -s $(ANDROID_SERIAL) shell getprop ro.product.cpu.abi 2>/dev/null || echo "arm64-v8a"); \
	case "$$TARGET_ABI" in \
		arm64-v8a) APK_FILE="app-arm64-v8a-debug.apk" ;; \
		armeabi-v7a) APK_FILE="app-armeabi-v7a-debug.apk" ;; \
		x86_64) APK_FILE="app-x86_64-debug.apk" ;; \
		*) APK_FILE="app-arm64-v8a-debug.apk" ;; \
	 esac; \
	adb -s $(ANDROID_SERIAL) install -r "$(ANDROID_DIR)/app/build/outputs/apk/debug/$$APK_FILE" || { \
		adb -s $(ANDROID_SERIAL) uninstall com.example.nshexample >/dev/null 2>&1; \
		adb -s $(ANDROID_SERIAL) install -r "$(ANDROID_DIR)/app/build/outputs/apk/debug/$$APK_FILE"; \
	}

android-run: android-install
	adb -s $(ANDROID_SERIAL) shell am start -n $(APP_PACKAGE)/$(MAIN_ACTIVITY)

android-uninstall:
	adb -s $(ANDROID_SERIAL) uninstall com.example.nshexample

# Take per-view screenshots of the app by driving it through the `dev` host.
#
# `android-run` builds the app (with the `dev` feature), installs and launches
# it, then this builds the host-side `android-ui-tests` driver and runs it: it
# starts a dev server, points the app's `DevActivity` at it over `adb reverse`,
# drives a short scripted sequence, and writes the frame-synced screenshots to
# `android/snapshots/`. No nsh CLI is used.
#
# `android-ui-tests` is a member of the root workspace, so it builds into the
# shared target/ dir and is built only for the host target (the root workspace's
# iOS default target is overridden by --target below). The cargo registry is
android-ui-tests: android-run
	HOST_TARGET=$(shell rustc --print host-tuple); \
	cargo build --release --target $$HOST_TARGET -p android-ui-tests; \
	$(PWD)/target/$$HOST_TARGET/release/android-ui-tests \
		$(ANDROID_DIR)/snapshots --device $(ANDROID_SERIAL)

android-screenshot: android-run
	sleep 5
	adb -s $(ANDROID_SERIAL) exec-out screencap -p > android/screenshot.png

# Environment variables for iOS targets (Android targets use ANDROID_*)
EXPORT_ALL_VARIABLES:
SIMCTL_CHILD_RUST_BACKTRACE=full
SIMCTL_CHILD_RUST_LOG=trace
SIMCTL_CHILD_XCTestConfigurationFilePath=$(PWD)/ui_tests/ui_tests.xctestconfiguration
SIMCTL_CHILD_LLVM_PROFILE_VERBOSE_ERRORS=1

# Web target, via the nsh CLI (nsh.json "root": the Rust app runs in the
# browser with no JavaScript). The crate builds for wasm32, which needs a
# clang that targets WebAssembly: Homebrew's llvm is keg-only, so point
# CC/AR at it. `nsh package --target web` writes a static site instead.
LLVM ?= /opt/homebrew/opt/llvm

web:
	CARGO_HOME=$(PWD)/.cargo-home \
	CC_wasm32_unknown_unknown=$(LLVM)/bin/clang \
	AR_wasm32_unknown_unknown=$(LLVM)/bin/llvm-ar \
	nsh run --target web
