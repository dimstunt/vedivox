APP_NAME    := Vedivox
# The command's name, in one place with VedivoxMCP/Package.swift's `cliName`: the
# binaries are $(CLI_NAME) and $(CLI_NAME)-mcp.
CLI_NAME    := vedivox
MCP_NAME    := $(CLI_NAME)-mcp
# Where the commands sit inside the app bundle; links in $(MCP_BIN) and Homebrew's bin point here.
HELPERS     := Contents/Helpers/$(CLI_NAME) Contents/Helpers/$(MCP_NAME)
# Sparkle's nested code, inside out. Xcode signs it with the build identity; once the app is
# re-signed with a Developer ID, hardened runtime refuses a framework from another team and the
# app dies in dyld before main, so every Developer ID re-sign signs these first.
SPARKLE_FW  := Contents/Frameworks/Sparkle.framework
SPARKLE     := $(SPARKLE_FW)/Versions/B/XPCServices/Installer.xpc $(SPARKLE_FW)/Versions/B/XPCServices/Downloader.xpc \
               $(SPARKLE_FW)/Versions/B/Autoupdate $(SPARKLE_FW)/Versions/B/Updater.app $(SPARKLE_FW)
APP_DIR     := Vedivox
MCP_DIR     := VedivoxMCP
BUILD_DIR   := $(APP_DIR)/build
INSTALL_DIR := /Applications
MCP_BIN     := $(HOME)/.local/bin
# Falls back to 1 in a source archive without git history.
BUILD_NUMBER := $(shell git rev-list --count HEAD 2>/dev/null || echo 1)

LSREGISTER := /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
# One derivedData per checkout: parallel `make test` from several worktrees
# sharing one folder hit "database is locked" or tested another tree's build.
# A hash of the path, not its name — worktree names can be Cyrillic.
CHECKOUT_ID := $(shell printf '%s' '$(CURDIR)' | shasum | cut -c1-8)
# Every build cache sits in this one folder: a sandbox that may write to one
# exact path (no `vedivox-*` pattern) can then run the tests and the clean-up.
CACHE_DIR ?= $(HOME)/Library/Caches/vedivox
TEST_DERIVED := $(CACHE_DIR)/precommit-build-$(CHECKOUT_ID)
SMOKE_DERIVED := $(CACHE_DIR)/smoke-build-$(CHECKOUT_ID)
SNAPSHOT_DERIVED := $(CACHE_DIR)/snapshot-build-$(CHECKOUT_ID)
# Package checkouts are shared by every checkout instead: each derivedData used
# to clone FluidAudio, GRDB, swift-syntax and the rest again (~1.2 GB apiece).
# Resolving writes there, so it takes a lock; builds then only read it.
# $(call RESOLVE,<derivedData>): without one xcodebuild opens a folder in
# ~/Library/Developer/Xcode/DerivedData (and that takes a -scheme; any one
# resolves the whole project).
# shortcut: two checkouts with different Package.resolved building at the same
# time see each other's checkouts; give such a branch its own SPM_DIR.
# The clang module cache stays per checkout: its modules point at each
# checkout's generated module maps.
SPM_DIR ?= $(CACHE_DIR)/spm
SPM_FLAGS = -clonedSourcePackagesDirPath $(SPM_DIR) -disableAutomaticPackageResolution -skipPackageUpdates
RESOLVE = mkdir -p $(SPM_DIR) && lockf $(SPM_DIR).lock xcodebuild -resolvePackageDependencies \
	-project Vedivox.xcodeproj -scheme Vedivox -derivedDataPath $(1) -clonedSourcePackagesDirPath $(SPM_DIR) -quiet
# Nobody opens a test build in Xcode: the index store is write-only work there.
NO_INDEX := COMPILER_INDEX_STORE_ENABLE=NO

# Signing. project.yml carries the author's Apple Development team; anyone else
# overrides it per call: `make install TEAM=ABCDE12345` (your own team) or
# `TEAM=-` (ad-hoc, no Apple account — macOS then asks for the privacy
# permissions again after every rebuild, because the signature changes).
# Without TEAM and without a certificate of the author's team in the keychain
# the build signs ad hoc on its own, so `make test` works on a fresh machine.
AUTHOR_TEAM := $(shell sed -n 's/^    DEVELOPMENT_TEAM: *//p' $(APP_DIR)/project.yml)
ifeq ($(TEAM),)
ifeq ($(shell security find-certificate -a -c "Apple Development" 2>/dev/null | grep -c $(AUTHOR_TEAM)),0)
TEAM := -
$(info ⚠  no Apple Development certificate of team $(AUTHOR_TEAM) — signing ad hoc (TEAM=-); pass TEAM=<your team ID> to sign with yours)
endif
endif
ifeq ($(TEAM),-)
SIGN_FLAGS := CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM=
else ifneq ($(TEAM),)
SIGN_FLAGS := DEVELOPMENT_TEAM=$(TEAM)
endif

# Fails with a hint instead of "command not found" deep inside a recipe.
XCODEGEN = command -v xcodegen >/dev/null || { echo "✗ xcodegen is missing — brew install xcodegen"; exit 1; }; xcodegen

.PHONY: all app mcp install install-app install-mcp clean clean-stale open bench test test-mcp test-ui test-snapshots test-smoke screencast-frames screencast generate unregister-builds dist dist-stage dist-notarized appcast cask

# The default goal only builds. It used to install, and `make -p | grep VAR`
# (which runs the default goal while printing the database) replaced the
# installed app by accident. Installing is `make install`.
all: app mcp

# --- Build ---

app: $(BUILD_DIR)/Build/Products/Release/$(APP_NAME).app

$(BUILD_DIR)/Build/Products/Release/$(APP_NAME).app: $(shell find $(APP_DIR)/$(APP_DIR) -name '*.swift' -o -name '*.plist' -o -name '*.entitlements' -o -name '*.png') $(APP_DIR)/project.yml docs/GUIDE.md CHANGELOG.md $(MCP_DIR)/.build/release/$(MCP_NAME)
	cd $(APP_DIR) && $(XCODEGEN) generate
	@mkdir -p $(BUILD_DIR)
	@touch $(BUILD_DIR)/.metadata_never_index
	cd $(APP_DIR) && $(call RESOLVE,build)
	cd $(APP_DIR) && xcodebuild \
		-project Vedivox.xcodeproj \
		-scheme Vedivox \
		-configuration Release \
		-derivedDataPath build $(SPM_FLAGS) \
		CURRENT_PROJECT_VERSION=$(BUILD_NUMBER) $(SIGN_FLAGS) \
		build
	@# The commands ship inside the app, so an app update (Sparkle) updates them too;
	@# ~/.local/bin and Homebrew's bin hold links. Contents/Helpers, not MacOS: there
	@# `vedivox` would be `Vedivox` on a case-insensitive disk. Signed with the app's
	@# own identity (none: ad hoc), then the app again around them.
	rm -rf $@/Contents/Helpers && mkdir -p $@/Contents/Helpers
	cp $(MCP_DIR)/.build/release/$(CLI_NAME) $(MCP_DIR)/.build/release/$(MCP_NAME) $@/Contents/Helpers/
	id=$$(codesign -dvv $@ 2>&1 | sed -n 's/^Authority=//p' | head -1); \
	codesign --force --options runtime --timestamp=none -s "$${id:--}" $(HELPERS:%=$@/%) && \
	codesign --force --options runtime --timestamp=none -s "$${id:--}" --preserve-metadata=identifier,entitlements,requirements $@

mcp: $(MCP_DIR)/.build/release/$(MCP_NAME)

$(MCP_DIR)/.build/release/$(MCP_NAME): $(shell find $(MCP_DIR)/Sources $(MCP_DIR)/SourcesCLI $(MCP_DIR)/SourcesVedivoxMain $(MCP_DIR)/SourcesMCPMain -name '*.swift') $(MCP_DIR)/Package.swift
	cd $(MCP_DIR) && swift build -c release

# --- Distribution ---

# Unsigned-friendly zip for handing the app to another Mac: Vedivox.app + vedivox CLI
# + INSTALL.md (written for the recipient's Claude Code). ditto keeps the
# bundle signature and resource forks intact; the zip lands in the repo root.
DIST_VERSION := $(shell sed -n 's/.*MARKETING_VERSION: "\(.*\)".*/\1/p' $(APP_DIR)/project.yml)
DIST_NAME    := $(APP_NAME)-$(DIST_VERSION)

dist-stage: app mcp
	@rm -rf $(BUILD_DIR)/dist $(DIST_NAME).zip
	@mkdir -p $(BUILD_DIR)/dist/$(DIST_NAME)
	ditto $(BUILD_DIR)/Build/Products/Release/$(APP_NAME).app $(BUILD_DIR)/dist/$(DIST_NAME)/$(APP_NAME).app
	cp docs/INSTALL.md $(BUILD_DIR)/dist/$(DIST_NAME)/INSTALL.md
	cp docs/GUIDE.md $(BUILD_DIR)/dist/$(DIST_NAME)/GUIDE.md
	cp CHANGELOG.md $(BUILD_DIR)/dist/$(DIST_NAME)/CHANGELOG.md
	cp LICENSE $(BUILD_DIR)/dist/$(DIST_NAME)/LICENSE
	cp THIRD_PARTY_NOTICES.md $(BUILD_DIR)/dist/$(DIST_NAME)/THIRD_PARTY_NOTICES.md
	sed 's|@@GITHUB_REPO@@|$(GITHUB_REPO)|g' scripts/install.sh > $(BUILD_DIR)/dist/$(DIST_NAME)/install.sh
	cp scripts/cli_alias.sh $(BUILD_DIR)/dist/$(DIST_NAME)/cli_alias.sh
	mkdir -p $(BUILD_DIR)/dist/$(DIST_NAME)/skills
	cp -R skills/vedivox $(BUILD_DIR)/dist/$(DIST_NAME)/skills/vedivox
	cp -R skills/vedivox-live $(BUILD_DIR)/dist/$(DIST_NAME)/skills/vedivox-live
	cp -R skills/vedivox-enrich $(BUILD_DIR)/dist/$(DIST_NAME)/skills/vedivox-enrich

DIST_ZIP = ditto -c -k --norsrc --noextattr --noacl --keepParent $(BUILD_DIR)/dist/$(DIST_NAME) $(DIST_NAME).zip

dist: dist-stage
	$(DIST_ZIP)
	@rm -rf $(BUILD_DIR)/dist
	@echo "✓ $(DIST_NAME).zip"

# The same zip, signed with a Developer ID and notarized, so Gatekeeper opens it
# without the quarantine workaround. Needs a "Developer ID Application"
# certificate and a notarytool keychain profile, created once:
#   xcrun notarytool store-credentials vedivox-notary --apple-id … --team-id … --password …
#   make dist-notarized DEVELOPER_ID="Developer ID Application: Name (TEAMID)"
# The first zip is what Apple scans; the ticket is then stapled into Vedivox.app
# (the commands inside it included) and the folder is zipped again.
NOTARY_PROFILE ?= vedivox-notary
DIST_SIGN = codesign --force --options runtime --timestamp -s "$(DEVELOPER_ID)"

dist-notarized: dist-stage
	@test -n "$(DEVELOPER_ID)" || { echo '✗ DEVELOPER_ID is empty — pass DEVELOPER_ID="Developer ID Application: Name (TEAMID)"'; exit 1; }
	$(DIST_SIGN) $(HELPERS:%=$(BUILD_DIR)/dist/$(DIST_NAME)/$(APP_NAME).app/%)
	$(DIST_SIGN) --preserve-metadata=entitlements $(SPARKLE:%=$(BUILD_DIR)/dist/$(DIST_NAME)/$(APP_NAME).app/%)
	$(DIST_SIGN) --entitlements $(APP_DIR)/$(APP_DIR)/$(APP_DIR).entitlements $(BUILD_DIR)/dist/$(DIST_NAME)/$(APP_NAME).app
	$(DIST_ZIP)
	xcrun notarytool submit $(DIST_NAME).zip --keychain-profile $(NOTARY_PROFILE) --wait
	xcrun stapler staple $(BUILD_DIR)/dist/$(DIST_NAME)/$(APP_NAME).app
	@rm -f $(DIST_NAME).zip
	$(DIST_ZIP)
	@rm -rf $(BUILD_DIR)/dist
	@echo "✓ $(DIST_NAME).zip (notarized)"

# --- Sparkle ---

# Sparkle's tools come with its package, resolved by `make app`.
SPARKLE_BIN    ?= $(SPM_DIR)/artifacts/sparkle/Sparkle/bin
APPCAST        ?= site/appcast.xml
APPCAST_PREFIX ?= https://github.com/$(GITHUB_REPO)/releases/download/v$(DIST_VERSION)/
# Empty: the private EdDSA key in the login keychain (generate_keys, once per release Mac).
SPARKLE_KEY_FILE ?=
APPCAST_DIR    := $(BUILD_DIR)/appcast
# What Sparkle downloads: the app alone, because generate_appcast reads only an
# .app at the top of an archive (the release zip has it inside $(DIST_NAME)/).
UPDATE_NAME    := $(DIST_NAME)-update

# Repacks the app from the zip built by `make dist-notarized` into $(UPDATE_NAME).zip
# and adds that to $(APPCAST): signed with the EdDSA key, with this version's
# CHANGELOG section as the release notes. Upload $(UPDATE_NAME).zip next to
# $(DIST_NAME).zip as an asset of release v$(DIST_VERSION) before the feed goes live,
# which is when site/ is pushed to main. Deltas are off: only full zips are uploaded.
appcast:
	@test -f $(DIST_NAME).zip || { echo "✗ $(DIST_NAME).zip is missing — run make dist-notarized first"; exit 1; }
	@test -x $(SPARKLE_BIN)/generate_appcast || { echo "✗ no Sparkle tools in $(SPARKLE_BIN) — run make app first"; exit 1; }
	@rm -rf $(APPCAST_DIR) && mkdir -p $(APPCAST_DIR)
	cp $(APPCAST) $(APPCAST_DIR)/appcast.xml
	ditto -x -k $(DIST_NAME).zip $(BUILD_DIR)/appcast-unpacked
	ditto -c -k --sequesterRsrc --keepParent $(BUILD_DIR)/appcast-unpacked/$(DIST_NAME)/$(APP_NAME).app $(APPCAST_DIR)/$(UPDATE_NAME).zip
	@rm -rf $(BUILD_DIR)/appcast-unpacked
	awk -v v="$(DIST_VERSION)" '/^## /{p = ($$2 == v); next} p' CHANGELOG.md > $(APPCAST_DIR)/$(UPDATE_NAME).md
	@test -s $(APPCAST_DIR)/$(UPDATE_NAME).md || { echo "✗ CHANGELOG.md has no ## $(DIST_VERSION) section"; exit 1; }
	$(SPARKLE_BIN)/generate_appcast --download-url-prefix $(APPCAST_PREFIX) --embed-release-notes \
		--maximum-deltas 0 --maximum-versions 0 --link https://vedivox.com \
		$(if $(SPARKLE_KEY_FILE),--ed-key-file $(SPARKLE_KEY_FILE)) $(APPCAST_DIR)
	cp $(APPCAST_DIR)/appcast.xml $(APPCAST)
	mv $(APPCAST_DIR)/$(UPDATE_NAME).zip .
	@rm -rf $(APPCAST_DIR)
	@echo "✓ $(APPCAST) ← $(UPDATE_NAME).zip (upload it to release v$(DIST_VERSION))"

# --- Homebrew ---

# The public names, each in one place: the repository (owner/name) and the cask
# token. The app's copy of the repository is VedivoxLinks.repo; change both.
GITHUB_REPO ?= dimstunt/vedivox
CASK_TOKEN  ?= vedivox
CASK_OUT    := build/$(CASK_TOKEN).rb
CASK_CHECK  := $(BUILD_DIR)/cask-check

# Renders the cask for the zip already built by `make dist-notarized` (or
# `make dist`) into $(CASK_OUT), for the $(GITHUB_REPO) owner's homebrew-tap.
# Without a stapled ticket the caveats tell how to get past Gatekeeper.
# `brew style` and `brew audit` take only a tapped cask, so they run in the tap,
# after the file is copied into its Casks/. Never installs anything.
cask:
	@test -f $(DIST_NAME).zip || { echo "✗ $(DIST_NAME).zip is missing — run make dist-notarized first"; exit 1; }
	@mkdir -p $(dir $(CASK_OUT))
	@rm -rf $(CASK_CHECK) && ditto -x -k $(DIST_NAME).zip $(CASK_CHECK)
	@test -d $(CASK_CHECK)/$(DIST_NAME)/$(APP_NAME).app || { echo "✗ $(DIST_NAME).zip has no $(DIST_NAME)/$(APP_NAME).app"; exit 1; }
	@if xcrun stapler validate -q $(CASK_CHECK)/$(DIST_NAME)/$(APP_NAME).app >/dev/null 2>&1; then q=""; else \
		q="This build is not notarized, so macOS refuses to open it. Once, after installing:\n    System Settings → Privacy & Security → Open Anyway, or\n    xattr -dr com.apple.quarantine /Applications/Vedivox.app"; fi; \
	rm -rf $(CASK_CHECK); \
	VERSION=$(DIST_VERSION) SHA=$$(shasum -a 256 $(DIST_NAME).zip | cut -d' ' -f1) REPO=$(GITHUB_REPO) TOKEN=$(CASK_TOKEN) Q="$$q" \
	perl -0pe 's/\@\@VERSION\@\@/$$ENV{VERSION}/g; s/\@\@SHA256\@\@/$$ENV{SHA}/g; s/\@\@REPO\@\@/$$ENV{REPO}/g; \
		s/\@\@TOKEN\@\@/$$ENV{TOKEN}/g; \
		if ($$ENV{Q}) { (my $$q = $$ENV{Q}) =~ s/\\n/\n/g; s/\@\@QUARANTINE_CAVEAT\@\@/$$q/ } else { s/\n\n *\@\@QUARANTINE_CAVEAT\@\@// }' \
		packaging/homebrew/vedivox.rb.template > $(CASK_OUT)
	@echo "✓ $(CASK_OUT) ($(DIST_NAME).zip)"
	@echo "  check it in the tap (brew takes casks by name, not path): copy it to Casks/ there, then brew style and brew audit --cask --strict --online <owner>/tap/$(CASK_TOKEN)"

# --- Install ---

install: install-app install-mcp

# Developer ID: `make install DEVELOPER_ID="Developer ID Application: Name (TEAMID)"`
# signs the installed app and both commands the way dist-notarized does, without
# notarizing. Unlike Apple Development, that signature stays the same from one
# build to the next, so macOS keeps the privacy permissions across installs.
# Without DEVELOPER_ID, as before: the build's own signature, commands ad hoc.
# No DEVELOPER_ID given: the one in the keychain, if there is one. An install
# signed with anything else makes macOS drop the Accessibility and other
# permissions of the installed app, and a dictation in progress is lost.
ifndef DEVELOPER_ID
DEVELOPER_ID := $(shell security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -1)
endif
BIN_SIGN = $(if $(DEVELOPER_ID),$(DIST_SIGN),codesign -s - --force)

install-app: app unregister-builds
	@if [ -z "$(DEVELOPER_ID)" ] && codesign -dvv $(INSTALL_DIR)/$(APP_NAME).app 2>&1 | grep -q '^Authority=Developer ID'; then \
		echo "✗ $(APP_NAME) in $(INSTALL_DIR) is signed with a Developer ID and this build would not be: macOS would drop its permissions. Pass DEVELOPER_ID=… or run where the keychain is reachable (a sandbox hides it)."; exit 1; fi
	@rm -rf $(INSTALL_DIR)/$(APP_NAME).app
	cp -R $(BUILD_DIR)/Build/Products/Release/$(APP_NAME).app $(INSTALL_DIR)/
	$(if $(DEVELOPER_ID),$(DIST_SIGN) $(HELPERS:%=$(INSTALL_DIR)/$(APP_NAME).app/%))
	$(if $(DEVELOPER_ID),$(DIST_SIGN) --preserve-metadata=entitlements $(SPARKLE:%=$(INSTALL_DIR)/$(APP_NAME).app/%))
	$(if $(DEVELOPER_ID),$(DIST_SIGN) --entitlements $(APP_DIR)/$(APP_DIR)/$(APP_DIR).entitlements $(INSTALL_DIR)/$(APP_NAME).app)
	$(if $(DEVELOPER_ID),codesign --verify --strict $(INSTALL_DIR)/$(APP_NAME).app && codesign -dvv $(INSTALL_DIR)/$(APP_NAME).app 2>&1 | grep '^Authority=Developer ID')
	@echo "✓ $(APP_NAME).app → $(INSTALL_DIR)/"

# Drop build copies from the URL-scheme handler registry.
#
# Eleven copies were registered on 2026-08-14, and the system's pick changed
# after every rebuild — which is how a reprocess request reached a build
# directory instead of the running app. Correctness no longer depends on this
# (commands go to the data directory's socket), so this only lowers the noise
# and keeps `open vedivox://` on the installed app when nothing is running.
#
# Unregisters unconditionally, without checking the path exists: an entry whose
# build directory was deleted is still in the registry and still eligible to be
# chosen — five of the eleven entries found on 2026-08-14 were exactly that.
#
# NEVER unregisters $(INSTALL_DIR)/$(APP_NAME).app: that is the copy that has
# to stay reachable. Entries left by Xcode's own DerivedData are outside this
# list; clearing those takes a registry rebuild, which is too heavy to run on
# every install.
unregister-builds:
	@for path in \
		"$(CURDIR)/$(BUILD_DIR)/Build/Products/Debug/$(APP_NAME).app" \
		"$(CURDIR)/$(BUILD_DIR)/Build/Products/Release/$(APP_NAME).app" \
		"$(SMOKE_DERIVED)/Build/Products/Debug/$(APP_NAME).app"; do \
		$(LSREGISTER) -u "$$path" >/dev/null 2>&1 || true; \
	done
	@echo "✓ build copies unregistered from LaunchServices"

# Links, not copies: the commands live in the installed app (see the app rule).
install-mcp:
	@mkdir -p $(MCP_BIN)
	@for name in $(CLI_NAME) $(MCP_NAME); do \
		rm -f $(MCP_BIN)/$$name && ln -s $(INSTALL_DIR)/$(APP_NAME).app/Contents/Helpers/$$name $(MCP_BIN)/$$name && \
		echo "✓ $(MCP_BIN)/$$name → $(INSTALL_DIR)/$(APP_NAME).app/Contents/Helpers/$$name"; done
	@sh scripts/cli_alias.sh $(MCP_BIN) $(CLI_NAME) vox # rename:keep
	@sh scripts/cli_alias.sh $(MCP_BIN) $(MCP_NAME) vox-mcp # rename:keep
	@case ":$$PATH:" in *":$(MCP_BIN):"*) ;; *) echo "⚠  $(MCP_BIN) is not in PATH — add: export PATH=\"$(MCP_BIN):\$$PATH\"" ;; esac

# --- Utilities ---

generate:
	cd $(APP_DIR) && $(XCODEGEN) generate

# Headless logic suite (VedivoxCoreTests) — same gate as .githooks/pre-commit.
# derivedData lives OUTSIDE the repo: ~/Documents is TCC-protected and xctest
# bundles built there fail to load under non-interactive runs.
# A fresh VEDIVOX_DATA_DIR per run: the code under test logs and stores there, never
# in ~/Library/Application Support, and a VEDIVOX_DATA_DIR of the user's own loses.
test: generate
	@mkdir -p $(TEST_DERIVED)
	@touch $(TEST_DERIVED)/.metadata_never_index
	cd $(APP_DIR) && $(call RESOLVE,$(TEST_DERIVED))
	cd $(APP_DIR) && TEST_RUNNER_VEDIVOX_DATA_DIR=$$(mktemp -d -t vedivox-test) xcodebuild test \
		-project Vedivox.xcodeproj -scheme VedivoxCoreTests \
		-destination 'platform=macOS' -derivedDataPath $(TEST_DERIVED) $(SPM_FLAGS) $(NO_INDEX) $(SIGN_FLAGS) -quiet

# CLI and MCP package tests (VedivoxMCP/Tests). In-memory databases and a stubbed
# app: the suite refuses to talk to the live command socket, so it is safe next
# to a running Vedivox. Second half of the pre-commit gate (VedivoxMCP changes).
test-mcp:
	cd $(MCP_DIR) && swift test

# Snapshot + app-hosted tests (VedivoxTests). Not part of `make test`: they need the
# app built as a test host, so they cost a full app build. Reference images live
# in Vedivox/VedivoxTests/__Snapshots__ — a failure writes the actual image next to the
# reference for comparison.
test-ui: generate
	cd $(APP_DIR) && $(call RESOLVE,build)
	cd $(APP_DIR) && xcodebuild test \
		-project Vedivox.xcodeproj -scheme Vedivox \
		-destination 'platform=macOS' -derivedDataPath build $(SPM_FLAGS) \
		-only-testing:VedivoxTests $(SIGN_FLAGS) -quiet

# Offscreen snapshots of the main screens in every palette × theme
# (VedivoxSnapshotTests). Unhosted: no app process, no window, no
# activation, the xctest tool's defaults and a throwaway data directory — safe
# to run while Vedivox is in use: each run gets a fresh VEDIVOX_DATA_DIR under $$TMPDIR.
# References live in Vedivox/VedivoxSnapshotTests/__Snapshots__; RECORD=1 re-records them
# (the run then reports failures by design). scripts/snapshot_sheet.py lays them
# out on one contact sheet. Run explicitly, not a gate. A failed variant's
# actual image lands in $(SNAPSHOT_DERIVED)/failures, emptied every run (the
# library default, $$TMPDIR/ScreenSnapshotTests, mixes every worktree's runs).
# SNAPSHOT_DIR=<dir> reads and records the references there instead, e.g. one
# folder per design variant (`make test-snapshots RECORD=1 SNAPSHOT_DIR=/tmp/a`).
test-snapshots: generate
	@mkdir -p $(SNAPSHOT_DERIVED)
	@touch $(SNAPSHOT_DERIVED)/.metadata_never_index
	@rm -rf $(SNAPSHOT_DERIVED)/failures
	cd $(APP_DIR) && $(call RESOLVE,$(SNAPSHOT_DERIVED))
	cd $(APP_DIR) && TEST_RUNNER_VEDIVOX_DATA_DIR=$$(mktemp -d -t vedivox-snapshots) \
		TEST_RUNNER_SNAPSHOT_ARTIFACTS=$(SNAPSHOT_DERIVED)/failures \
		TEST_RUNNER_VEDIVOX_SNAPSHOT_RECORD=$(RECORD) TEST_RUNNER_VEDIVOX_SNAPSHOT_DIR=$(SNAPSHOT_DIR) xcodebuild test \
		-project Vedivox.xcodeproj -scheme VedivoxSnapshotTests \
		-destination 'platform=macOS' -derivedDataPath $(SNAPSHOT_DERIVED) $(SPM_FLAGS) $(NO_INDEX) $(SIGN_FLAGS) -quiet

# Screencast, run explicitly. screencast-frames draws the screens of
# test-snapshots as sequences (live text arriving, the playhead moving, the
# dictation HUD filling) and writes PNGs to $(SCREENCAST_FRAMES); same isolation
# as test-snapshots, safe while Vedivox is in use. screencast renders the film
# and the landing loops from those frames with headless Chrome and ffmpeg into
# $(SCREENCAST_OUT) (scripts/screencast/render.py; ONLY=<name> renders one).
SCREENCAST_FRAMES ?= $(CACHE_DIR)/screencast-frames
SCREENCAST_OUT ?= $(CACHE_DIR)/screencast
screencast-frames: generate
	@mkdir -p $(SNAPSHOT_DERIVED) $(SCREENCAST_FRAMES)
	@touch $(SNAPSHOT_DERIVED)/.metadata_never_index
	cd $(APP_DIR) && $(call RESOLVE,$(SNAPSHOT_DERIVED))
	cd $(APP_DIR) && TEST_RUNNER_VEDIVOX_DATA_DIR=$$(mktemp -d -t vedivox-snapshots) \
		TEST_RUNNER_VEDIVOX_SCREENCAST_DIR=$(SCREENCAST_FRAMES) xcodebuild test \
		-project Vedivox.xcodeproj -scheme VedivoxSnapshotTests \
		-only-testing:VedivoxSnapshotTests/ScreenSnapshotTests/testScreencastFrames \
		-destination 'platform=macOS' -derivedDataPath $(SNAPSHOT_DERIVED) $(SPM_FLAGS) $(NO_INDEX) $(SIGN_FLAGS) -quiet

screencast:
	uv run scripts/screencast/render.py --frames $(SCREENCAST_FRAMES) --out $(SCREENCAST_OUT) $(if $(ONLY),--only $(ONLY))

# Smoke UI tests (VedivoxUITests, XCUITest) over the main window paths. Each test
# runs the Debug app on a throwaway seeded data directory (VEDIVOX_DATA_DIR), never
# the live one. Two things are still shared with the installed app, so:
# - it refuses while Vedivox is running: XCUIApplication terminates any running
#   copy of the bundle id, and that could be a recording. Quit Vedivox first
#   (`vedivox status` says idle), relaunch it after;
# - the app writes UserDefaults (window frame and the like) into the same
#   com.dimstunt.Vedivox domain, so the domain is exported before and put back after.
# Needs Accessibility for the test runner (the first run may ask).
SMOKE_DEFAULTS := $(SMOKE_DERIVED)/defaults-backup.plist
test-smoke: generate
	@if pgrep -x $(APP_NAME) >/dev/null; then echo "✗ $(APP_NAME) is running — quit it first (check \`vedivox status\` is idle)"; exit 1; fi
	@mkdir -p $(SMOKE_DERIVED)
	@touch $(SMOKE_DERIVED)/.metadata_never_index
	cd $(APP_DIR) && $(call RESOLVE,$(SMOKE_DERIVED))
	defaults export com.dimstunt.Vedivox $(SMOKE_DEFAULTS)
	cd $(APP_DIR) && xcodebuild test \
		-project Vedivox.xcodeproj -scheme VedivoxUITests \
		-destination 'platform=macOS' -derivedDataPath $(SMOKE_DERIVED) $(SPM_FLAGS) $(NO_INDEX) $(SIGN_FLAGS) -quiet; \
		status=$$?; \
		test -s $(SMOKE_DEFAULTS) && defaults delete com.dimstunt.Vedivox && defaults import com.dimstunt.Vedivox $(SMOKE_DEFAULTS); \
		$(LSREGISTER) -u "$(SMOKE_DERIVED)/Build/Products/Debug/$(APP_NAME).app" >/dev/null 2>&1; \
		exit $$status

# Deterministic diarization bench (both modes), deterministic
# hashing pins the Swift dictionary iteration order in FluidAudio's
# SpeakerManager — the run-to-run nondeterminism source. See
# the private fixtures for the acceptance gate.
bench:
	cd $(APP_DIR) && $(XCODEGEN) generate
	cd $(APP_DIR) && $(call RESOLVE,build)
	cd $(APP_DIR) && TEST_RUNNER_SWIFT_DETERMINISTIC_HASHING=1 xcodebuild test \
		-project Vedivox.xcodeproj -scheme VedivoxBench \
		-only-testing:VedivoxBench/ScenarioBenchTests \
		-destination 'platform=macOS' -derivedDataPath build $(SPM_FLAGS) $(SIGN_FLAGS) -quiet

open: install-app
	open $(INSTALL_DIR)/$(APP_NAME).app

# Every cache a build leaves behind (~8 GB measured 2026-08-28): Release
# derivedData, test derivedData, SwiftPM builds, and the ANE compilation cache
# (each rebuilt binary leaves a stale Parakeet specialization in it).
ANE_CACHE := $(HOME)/Library/Caches/com.dimstunt.Vedivox/com.apple.e5rt.e5bundlecache
clean:
	rm -rf $(BUILD_DIR) $(TEST_DERIVED) $(SNAPSHOT_DERIVED) $(MCP_DIR)/.build transcribe-bench/.build $(ANE_CACHE)
	@echo "✓ Clean — next make install / make test rebuild from scratch (minutes); first launch recompiles Parakeet for the ANE (~30 s)"

# derivedData folders of checkouts that no longer exist (~2 GB each), run by
# .githooks/pre-commit. A folder is dead when the project its info.plist names
# (WorkspacePath) has lost its folder: that covers every worktree and clone, any
# hand-made -derivedDataPath, and the names from before the internal rename.
# A folder without info.plist (spm, screencast output) is never touched, nor
# one whose plist has no path. STALE_RM=echo for a dry run. The last two globs
# are the names from before $(CACHE_DIR): folders beside it, not inside.
STALE_RM ?= rm -rf
STALE_GLOBS := $(CACHE_DIR)/*-build-* $(HOME)/Library/Caches/vox-* $(HOME)/Library/Caches/vedivox-* # rename:keep
clean-stale:
	@for d in $(STALE_GLOBS); do \
		ws=$$(plutil -extract WorkspacePath raw -o - "$$d/info.plist" 2>/dev/null) && [ -n "$$ws" ] || continue; \
		[ -e "$$(dirname "$$ws")" ] && continue; \
		$(STALE_RM) "$$d" 2>/dev/null && echo "removed $$d"; \
	done
