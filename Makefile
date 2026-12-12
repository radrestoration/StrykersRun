# Stryker's Run for the C64; see README.md. The BBC game whose data and rules it follows is the source of
# kieranhj/strykers-run, checked out beside this directory (UPSTREAM).
-include tools.cfg
tilde = $(patsubst ~%,$(HOME)%,$(1))
ifneq ($(strip $(CC65_HOME)),)
CC65_HOME := $(call tilde,$(CC65_HOME))
export CC65_HOME
CA65       ?= $(CC65_HOME)/bin/ca65
LD65       ?= $(CC65_HOME)/bin/ld65
endif
CA65       ?= ca65
LD65       ?= ld65
PYTHON     ?= python3
C1541      ?= c1541
override CA65 := $(call tilde,$(CA65))
override LD65 := $(call tilde,$(LD65))
UPSTREAM   ?= ../strykers-run
override UPSTREAM := $(call tilde,$(UPSTREAM))
export UPSTREAM

# the colour scheme the program starts with: sky and hills, C64 colour numbers (keys 1 2 3 change it)
SKY   ?= 14
HILLS ?= 8

# make PROFILE=1 (its own directory): the border shows where the time goes
B   ?= build/c64$(if $(filter 1,$(PROFILE)),-profile)
GEN  = $(B)/gen
SRC := $(wildcard src/*.s hal/c64/*.s)
PROFILE ?= 0
comma := ,

.PHONY: all test help clean zip release publish sizes redux disk
all: $(B)/game.prg $(B)/strykers.d64

help:
	@echo "make              build/c64/game.prg and strykers.d64 (so far: running through the world)"
	@echo "make test         the headless checks (6502 simulator, no emulator)"
	@echo "make PROFILE=1    border timing bars, in build/c64-profile"
	@echo "make redux        build/redux/game.prg: the Redux program (REDUX=1)"
	@echo "make disk         build/disk/strykers.d64: Redux, the released disk (make gives the original locally)"
	@echo "make sizes        what the packed data takes"
	@echo "make zip          build/c64/strykers-run-c64.zip: the disk image, the PRG, a VICE run script and README.md"
	@echo "make release      build a versioned zip and SHA256SUMS from a clean committed tree"
	@echo "make publish TAG=v1.0.0 [DRY=1]  create and publish a GitHub release"
	@echo "make clean        remove build/"

$(GEN)/world_data.s: tools/pack.py tools/bbcdata.py $(wildcard $(UPSTREAM)/src/*.6502)
	@test -d "$(UPSTREAM)/src" || { echo "The BBC source is not at $(UPSTREAM): git clone https://github.com/kieranhj/strykers-run $(UPSTREAM)" >&2; exit 1; }
	$(PYTHON) -I tools/pack.py $(GEN) $(if $(REDUX),--hills)

$(GEN)/p0: tools/pack_loading.py
	$(PYTHON) -I tools/pack_loading.py $@

$(GEN)/title_data.s: tools/pack_title.py tools/bbcdata.py
	$(PYTHON) -I tools/pack_title.py $@

$(B)/game.o: $(SRC) $(GEN)/world_data.s $(GEN)/title_data.s
	$(CA65) -g -DSKY=$(SKY) -DHILLS=$(HILLS) -DPROFILE=$(PROFILE) $(if $(AUTOKEYS),-DAUTOKEYS=$(AUTOKEYS)) $(if $(AUTOSEED),-DAUTOSEED=$(AUTOSEED)) $(if $(REDUX),-DREDUX=$(REDUX)) $(foreach f,$(subst $(comma), ,$(GP)),-DGP_$(f)=1) $(if $(TIMERMODE),-DGP_TIMER=$(TIMERMODE)) $(if $(ORIGINAL),-DORIGINAL_RULES=1) $(if $(LAYER5),-DLAYER5=$(LAYER5)) -I $(GEN) -I src -I hal/c64 hal/c64/game.s -o $@ -l $(B)/game.lst

$(B)/game.prg: $(B)/game.o hal/c64/c64.cfg
	$(LD65) -C hal/c64/c64.cfg $< -o $@ -Ln $(B)/game.lbl -m $(B)/game.map

# the program, the scenery's section files it loads as it goes, and the title screen's (made by the link)
$(B)/strykers.d64: $(B)/game.prg $(GEN)/p0
	$(C1541) -format "strykers run,01" d64 $@ -write $(B)/game.prg strykers \
	  $(foreach s,0 1 2 3,-write $(GEN)/s$(s) s$(s)) -write $(B)/game.prg.title $(if $(REDUX),r0,t0) -write $(GEN)/p0 p0 >/dev/null

# Redux (the gameplay variations): the same source with REDUX=1, in its own directory (its own program on the disk)
REDUXDIR = build/redux
redux:
	@$(MAKE) -s REDUX=1 B=$(REDUXDIR) $(REDUXDIR)/game.prg

# the disk (what is released): Redux alone, as "strykers", with the files it loads. The original is built locally
# (make; build/c64/strykers.d64, ./run.sh original)
DISKDIR = build/disk
disk: redux
	@mkdir -p $(DISKDIR)
	$(C1541) -format "strykers run,01" d64 $(DISKDIR)/strykers.d64 -write $(REDUXDIR)/game.prg strykers \
	  $(foreach s,0 1 2 3,-write $(GEN)/s$(s) s$(s)) -write $(REDUXDIR)/game.prg.title r0 -write $(GEN)/p0 p0 >/dev/null

sizes: $(GEN)/world_data.s
	@cat $(GEN)/pack.txt

test: $(B)/game.prg
	UPSTREAM="$(UPSTREAM)" bash tools/run_tests.sh $(B)

ZIP := $(DISKDIR)/strykers-run-c64.zip

zip: disk tools/make_zip.py tools/dist_run.sh README.md
	$(PYTHON) -I tools/make_zip.py $(DISKDIR) $(ZIP)

# Release builds are isolated from normal builds.
RELEASE_VERSION ?= $(shell git describe --tags --always 2>/dev/null)
RELEASE_BUILD := build/release-build
RELEASE_DIR := build/release
export TAG RELEASE_VERSION
NOTES = awk -v t="$$TAG" '$$0 == "\#\# " t || $$0 == "\#\# [" t "]" {p=1; next} /^\#\# /{p=0} p' CHANGELOG.md

release:
	@status=$$(git status --porcelain --untracked-files=normal) || exit 1; \
	  test -z "$$status" || { echo "release: uncommitted changes - commit first" >&2; exit 1; }
	@printf '%s\n' "$$RELEASE_VERSION" | grep -Eq '^[A-Za-z0-9][A-Za-z0-9._-]*$$' || { echo "release: invalid version" >&2; exit 1; }
	$(MAKE) -B B=$(RELEASE_BUILD) zip
	@mkdir -p $(RELEASE_DIR)
	@printf '%s\n' "Stryker's Run C64 $$RELEASE_VERSION" "commit $$(git rev-parse HEAD)" "built $$(date -u +%Y-%m-%dT%H:%MZ)" > $(RELEASE_DIR)/VERSION.txt
	@cp $(RELEASE_BUILD)/strykers-run-c64.zip "$(RELEASE_DIR)/strykers-run-c64-$$RELEASE_VERSION.zip"
	@zip -j -X -q "$(RELEASE_DIR)/strykers-run-c64-$$RELEASE_VERSION.zip" $(RELEASE_DIR)/VERSION.txt
	@cd $(RELEASE_DIR) && sha256sum "strykers-run-c64-$$RELEASE_VERSION.zip" > SHA256SUMS
	@ls -l "$(RELEASE_DIR)/strykers-run-c64-$$RELEASE_VERSION.zip" $(RELEASE_DIR)/SHA256SUMS

publish:
	@printf '%s\n' "$$TAG" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+(-[A-Za-z0-9][A-Za-z0-9.-]*)?$$' || { echo "publish: TAG=vX.Y.Z[-suffix] required" >&2; exit 1; }
	@status=$$(git status --porcelain --untracked-files=normal) || exit 1; \
	  test -z "$$status" || { echo "publish: uncommitted changes - commit first" >&2; exit 1; }
	@! git rev-parse -q --verify "refs/tags/$$TAG" >/dev/null || { echo "publish: tag $$TAG already exists" >&2; exit 1; }
	@$(NOTES) | grep -q '[^[:space:]]' || { echo "publish: no release notes for $$TAG in CHANGELOG.md" >&2; exit 1; }
	@if [ -n "$(DRY)" ]; then \
	  echo "would: build release, tag $$TAG, push to origin, and create GitHub release"; \
	  echo "---- release notes ----"; $(NOTES); \
	else \
	  $(MAKE) release RELEASE_VERSION="$$TAG" && $(NOTES) > $(RELEASE_DIR)/NOTES.md && \
	  git tag "$$TAG" && git push origin "$$TAG" && \
	  gh release create "$$TAG" "$(RELEASE_DIR)/strykers-run-c64-$$TAG.zip" $(RELEASE_DIR)/SHA256SUMS --title "$$TAG" --notes-file $(RELEASE_DIR)/NOTES.md $$(case "$$TAG" in *-*) echo --prerelease;; esac); \
	fi

clean:
	rm -rf build
