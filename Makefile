# Stryker's Run for the C64; see README.md. The BBC game whose data and rules it follows is the source of
# kieranhj/strykers-run, checked out beside this directory (UPSTREAM).
-include tools.cfg
tilde = $(patsubst ~%,$(HOME)%,$(1))
RAD_TOOLS ?= $(firstword $(wildcard ../tools/rad-tools ../../tools/rad-tools ../../../tools/rad-tools ../rad-tools))
override RAD_TOOLS := $(call tilde,$(RAD_TOOLS))
ifneq ($(strip $(CC65_HOME)),)
CC65_HOME := $(call tilde,$(CC65_HOME))
export CC65_HOME
CA65       ?= $(CC65_HOME)/bin/ca65
LD65       ?= $(CC65_HOME)/bin/ld65
endif
CA65       ?= ca65
LD65       ?= ld65
PYTHON     ?= python3
override CA65 := $(call tilde,$(CA65))
override LD65 := $(call tilde,$(LD65))
UPSTREAM   ?= ../strykers-run
override UPSTREAM := $(call tilde,$(UPSTREAM))
export UPSTREAM

# The game is Redux (strykers-run's gameplay variations, all on). REDUX= (empty) on the command line builds the original
# rules instead: the headless tests do that to compare with the 1986 game; it is not a release.
REDUX ?= 1

# the colour scheme the program starts with: sky and hills, C64 colour numbers (keys 1 2 3 change it)
SKY   ?= 14
HILLS ?= 8

# make PROFILE=1 (its own directory): the border shows where the time goes
B   ?= build$(if $(filter 1,$(PROFILE)),/profile)
GEN  = $(B)/gen
SRC := $(wildcard src/*.s hal/c64/*.s)
PROFILE ?= 0
comma := ,

.PHONY: all test help clean zip release publish sizes
all: $(B)/strykers.d64

help:
	@echo "make              build/strykers.d64: the game (Redux), with the program it is made from, build/game.prg"
	@echo "make test         the headless checks (6502 simulator, no emulator)"
	@echo "make zip          build/strykers-run-c64.zip: the disk image, a VICE run script and README.md"
	@printf '%b\n' "$(RELEASE_HELP)"
	@echo "make clean        remove build/"
	@echo "./run.sh          build it and run it in VICE"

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
	$(RAD_D64) $@ "strykers run,01" $(B)/game.prg strykers \
	  $(foreach s,0 1 2 3,$(GEN)/s$(s) s$(s)) $(B)/game.prg.title $(if $(REDUX),r0,t0) $(GEN)/p0 p0

sizes: $(GEN)/world_data.s
	@cat $(GEN)/pack.txt

test:
	UPSTREAM="$(UPSTREAM)" bash tools/run_tests.sh

ZIP := $(B)/strykers-run-c64.zip

zip: $(B)/strykers.d64 tools/make_zip.py tools/dist_run.sh README.md
	$(PYTHON) -I tools/make_zip.py $(B) $(ZIP)

# --- Releases: the shared rules in rad-tools/release.mk (make release, make publish TAG=vX.Y.Z; see its header) ---
# release builds are isolated from normal builds
RELEASE_NAME      := Stryker's Run C64
RELEASE_BUILD     := build/release-build
RELEASE_ZIPS       = $(RELEASE_BUILD)/strykers-run-c64.zip
RELEASE_BUILD_CMD  = $(MAKE) -B B=$(RELEASE_BUILD) zip
-include $(RAD_TOOLS)/mk/port.mk
ifndef RAD_PORT_MK
release publish check-release:
	@echo "$@: needs rad-tools (RAD_TOOLS=/path/to/rad-tools in tools.cfg, or a tools/rad-tools folder beside the ports)" >&2; exit 1
endif
# the disk images are written by rad-tools c64/d64.py (the bytes c1541 writes)
RAD_D64 ?= $(error the disk image needs rad-tools with c64/d64.py (RAD_TOOLS=/path/to/rad-tools in tools.cfg))

clean:
	rm -rf build
