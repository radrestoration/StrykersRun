; Stryker's Run for the C64: the program's root file. So far: the player running, jumping and crouching in the
; scrolling world, with no enemies, vehicles, shooting or sound.
;   joystick port 2, or Z X K M: left, right, jump (on release, as the BBC), crouch
;   fire or L: shoot. W: grenade. SPACE: a column every pass on foot (a test aid, not the BBC's)
;   RETURN: board or leave a craft.   : / /  : 200 columns back / on
;   1 2 3: colour schemes (faithful, day, dusk)
; The ground movers are sprites 2-7 (sprites.s); the player is sprites 0 and 1.
;   4 5: 16.7 passes a second (as the BBC original ran) or 25 (what it was designed for)
;
; An update is the BBC's pass: 25 a second. The view is `view`, a BBC byte column (4 hires pixels): the screen holds
; whole characters from view / 2, the odd column is the VIC-II's fine scroll.

.ifndef SKY
SKY = 14
.endif
.ifndef HILLS
HILLS = 8
.endif
.ifndef REDUX
REDUX = 0                   ; 1: the gameplay variations of the BBC "Redux" (decisions 43-69 of strykers-run)
.endif
.macro REDUX_FEATURE name
        .ifndef name
        name = REDUX
        .endif
.endmacro
; each variation has its own flag, as the BBC build's GAMEPLAY_* ones (so each can be checked against a BBC build with
; just that one): make GP=JUMP,FIRE ...; REDUX=1 turns all on
REDUX_FEATURE GP_SHIELD
REDUX_FEATURE GP_LIVES
REDUX_FEATURE GP_TIMER
REDUX_FEATURE GP_OPTIONS
REDUX_FEATURE GP_RUN
REDUX_FEATURE GP_JUMP
REDUX_FEATURE GP_FIRE
REDUX_FEATURE GP_ARMOUR
REDUX_FEATURE GP_HUD            ; the row of lives, shield, score, time and progress at the top
HUD_ROWS = GP_HUD               ; screen rows it takes from the scrolling
.ifndef TEST_AIDS
TEST_AIDS = 1 - REDUX           ; keys that are not the game's: the column jumps (: and /) and SPACE to run (off in Redux)
.endif
.ifndef PROFILE
PROFILE = 0                 ; 1: the border shows the time spent (white update, red preparing, green colour copy)
.endif

SPRITES    = $d000          ; the player's, in the RAM under the I/O area, which the VIC-II sees
SPRITE_PTR = $40
; raster lines (screen row r is line 51 + r)
SPLIT_1  = 51 + ZONE1 * 8   ; first line of the second character set
SPLIT_2  = 51 + ZONE2 * 8   ; and of the third
LIVES_X  = 24 + 8           ; the lives digit: top left, clear of the 38-column edge
LIVES_Y  = 50 - 13          ; the digit is in the sprite's last 8 rows (13-20), so that the sprite is finished with
TOP_LINE = 59               ; here, and sprite 0 becomes the player's. (Changed sooner, its other rows showed him)
MUX_LINE = 209              ; the movers' second sprites are set up (see sprites.s)
BLANK_LINE = 226            ; and blanked
SKY_LINE = 51 + 116         ; sky colour to hills colour: rows 111-121 are solid mountain, so the moment cannot show
PLAYER_X = 24 + 38 * 4 + 4  ; the player stays at the view's column + 38
PLAYER_Y = 50 + 175 - 27    ; his top row: feet on BBC row 24
VIEW_MAX = (WORLD_CHARS - 40) * 2 + 1   ; the player at column 7405, headquarters, where the BBC's game ends
JUMP     = 200

KEY_LSHIFT = 15
KEY_RSHIFT = 52
K_UP    = 1                 ; the first four are the BBC's keys_pressed_bitmap
K_DOWN  = 2
K_RIGHT = 4
K_LEFT  = 8
K_FIRE  = 16
K_GRENADE = 32
K_ENTER = 64                ; (the 200 column jumps are not in `keys`: read_input sets teleport)
K_BACK  = 64                ; values `teleport` takes
K_ON    = 128

.include "world_data.s"

.include "column.s"
.include "chars.s"
.include "movers.s"
.include "sprites.s"
.include "scroll.s"
.include "load.s"
.include "ending.s"
.include "sound.s"
.include "title.s"
.include "title_data.s"
.include "player.s"
.include "redux.s"

.segment "ZEROPAGE"
view:     .res 2
newview:  .res 2
pass_due: .res 1            ; a pass waits for the colour copy it came in the middle of (irq_zone1). (Here: the
                            ; variables have no byte left)

.segment "BSS"
sky_col:  .res 1
hill_col: .res 1
want:     .res 1            ; the interrupt is to take up show_*
show_d016: .res 1
show_screen: .res 1
show_colour: .res 1         ; and copy the colours (the characters moved)
colour_now: .res 1
in_show:  .res 1
d016_now: .res 1
busy:     .res 1            ; the screen is being redrawn: no passes
keymap:   .res 9            ; the game's keys (see read_input)
teleport: .res 1
restart:  .res 1
pass_count: .res 1
stalls:   .res 1            ; passes the view waited for the next screen
clock:    .res 1
rate:     .res 1            ; frames a second: 50 or 60
rate3:    .res 1            ; three times that
pass_rate: .res 1           ; three times the passes a second: 50 (16.7, the BBC original's speed) or 75 (25)
keys:     .res 1
saved:    .res PLAYER_STATE
.ifdef AUTOKEYS
TEST_PASSES = 1500
t_passes: .res 2
t_stalls: .res 2
t_frames: .res 2
t_missed: .res 2
t_over:   .res 2
t_early:  .res 2
t_bot:    .res 2
t_wait:   .res 2
t_lp:   .res 2
.endif
direction: .res 1           ; of the last move: 1 right, 2 left
pass_busy: .res 1
p0_ptr:    .res 1            ; sprite 0 as the player's top half
p0_x:      .res 1
p0_y:      .res 1
paused:    .res 1
sprites_for: .res 1          ; the pass whose movers the sprite pictures are for
shown_screen: .res 1      ; the screen on display now (show_screen: the one wanted)

.segment "LOADADDR"
        .word $0801

.segment "STUB"
        .word @next
        .word 2026
        .byte $9e, "2064", 0
@next:  .word 0

.macro BORDER colour
.if PROFILE
        pha
        lda #colour
        sta $d020
        pla
.endif
.endmacro

.import __RODATA_LOAD__, __RODATA_SIZE__, __TABLES_RUN__, __XPICS_LOAD__, __XPICS_RUN__, __XPICS_SIZE__, __XPICS2_LOAD__, __XPICS2_RUN__, __XPICS2_SIZE__
        .assert __RODATA_LOAD__ + __RODATA_SIZE__ <= $7880, lderror, "the program runs into the variables"
        .assert __RODATA_LOAD__ + __RODATA_SIZE__ + __XPICS_SIZE__ + __XPICS2_SIZE__ + PLAYER_BLOCKS * 64 <= $a800, lderror, "the program file is too long"
        .assert SECTION_BUF + SECTION_SIZE <= __TABLES_RUN__, lderror, "the section buffer runs into the work tables"
.import __BSS_RUN__, __BSS_SIZE__
        .assert __BSS_RUN__ + __BSS_SIZE__ <= $7e00, lderror, "the variables run into the title screen's"


.segment "BOOT"
        .assert * = $0810, error, "SYS address"
        jmp start

.segment "CODE"
start:
        sei
        cld
        ldx #$ff
        txs
        jsr copy_sprites    ; before anything else: what it copies lies where the variables and work tables go
        lda $ba             ; the drive we were loaded from (none if the program was put there another way)
        cmp #8
        bcs :+
        lda #8
:       sta device
        ldx #31             ; the KERNAL's vectors as the machine had them: a cartridge may have put its own disc routines
:       lda $0314,x         ; there (the Kung Fu Flash does), and the loader must not put the standard ones back
        sta vector_save,x
        dex
        bpl :-
        lda #$7f
        sta $dc0d
        sta $dd0d
        lda $dc0d
        lda $dd0d
        lda #$35
        sta $01
        lda #$0b
        sta $d011           ; blank while we start
        lda #0
        sta $d020
        sta $d015
        jsr detect_rate
        lda #$ff
        sta section
        jsr column_init
        lda $dd00
        and #$fc            ; VIC bank 3
        sta $dd00
        lda #<nmi
        sta $fffa
        lda #>nmi
        sta $fffb
        lda #0
        sta hs_ready
        sta music_off
        sta sound_off
        jsr movers_reset    ; (no score yet)
.if GP_OPTIONS
        jsr rules_defaults
.endif
        ldx #8              ; the keys as they come
:       lda key_default,x
        sta keymap,x
        dex
        bpl :-
.ifndef AUTOKEYS
        jsr show_title      ; (the emulator's test builds go straight into the game)
.endif
        jsr game_init
.ifdef AUTOSEED                 ; (emulator timing runs: a different start, so that no chance alignment decides)
        lda #AUTOSEED * 53
        sta rnd_lo
        sta pass_count
        ldy #AUTOSEED * 7
@seed:  ldx #0
:       dex
        bne :-
        dey
        bne @seed
.endif
        lda #0
        sta $d022           ; black
        lda #5
        sta $d023           ; green
        jsr sound_reset
        jsr lives_init
        jsr lives_picture
        jsr sprite_init
        jsr redraw
        lda #<irq_bottom
        sta $fffe
        lda #>irq_bottom
        sta $ffff
        lda #<nmi
        sta $fffa
        lda #>nmi
        sta $fffb
        lda #250
        sta $d012
        lda #1
        sta $d01a
        asl $d019
        cli

; ---- the main loop only gets screens ready. The game's passes run in the interrupt, 25 a second, and never wait:
; if the next screen is not ready when a character boundary comes, the view stays put for that pass
main:   lda ending
        beq :+
        jsr end_game
        jmp main
:       jsr lives_picture
        .if TEST_AIDS
        lda restart
        beq :+
        jsr start_over
        jmp main
:       lda teleport
        beq @ready
        jsr jump_about
        jmp main
        .endif
@ready: jsr get_ready
        jmp main

nmi:    rti

game_init:
        lda #0
        sta view
        sta view + 1
        sta front_c
        sta front_c + 1
        sta front
        sta want
        sta busy
        sta teleport
        sta restart
        sta stalls
        sta pass_busy
        sta pass_due
        sta in_show
        sta shown_screen
        sta paused
        sta ending
.ifdef AUTOKEYS
        ldx #17
:       sta t_passes,x
        dex
        bpl :-
.endif
        sta clock
        sta keys
        lda #1
        sta direction
        lda #75
        sta pass_rate
        lda #SKY
        sta sky_col
        lda #HILLS
        sta hill_col
        jsr player_reset
        jsr movers_reset
        jsr sprites_reset
        jsr ensure_section
        jmp view_draw

; PAL has 312 raster lines, NTSC fewer
detect_rate:
        ldx #60
@wait1: lda $d011
        bpl @wait1          ; lines 256 on
        ldy #0
@top:   lda $d012
        cmp #40             ; only PAL gets to line 256 + 40
        bcc :+
        ldx #50
:       lda $d011
        bmi @top
        stx rate
        txa
        asl
        clc
        adc rate
        sta rate3
        rts

copy_sprites:
        php
        sei
        lda #$34
        sta $01
        lda #<player_data
        sta tp
        lda #>player_data
        sta tp + 1
        lda #<SPRITES
        sta chp
        lda #>SPRITES
        sta chp + 1
        ldx #>(PLAYER_BLOCKS * 64)
        .assert SPRITES + PLAYER_BLOCKS * 64 <= $e000, error, "sprites run into the characters"
        ldy #0
@copy:  lda (tp),y
        sta (chp),y
        iny
        bne @copy
        inc tp + 1
        inc chp + 1
        dex
        bne @copy
        .assert <(PLAYER_BLOCKS * 64) = 0, error, "whole pages"
        lda #<__XPICS_LOAD__    ; the pictures kept in the free RAM beside the sprite blocks
        sta tp
        lda #>__XPICS_LOAD__
        sta tp + 1
        lda #<__XPICS_RUN__
        sta chp
        lda #>__XPICS_RUN__
        sta chp + 1
        ldx #>__XPICS_SIZE__
        lda #<__XPICS_SIZE__
        jsr copy_block
        lda #<__XPICS2_LOAD__   ; and below the vectors
        sta tp
        lda #>__XPICS2_LOAD__
        sta tp + 1
        lda #<__XPICS2_RUN__
        sta chp
        lda #>__XPICS2_RUN__
        sta chp + 1
        ldx #>__XPICS2_SIZE__
        lda #<__XPICS2_SIZE__
        jsr copy_block
        lda #$35
        sta $01
        plp
        rts

; X whole pages and A bytes more, from tp to chp
copy_block:
        sta hash                ; (a zero page byte: the variables' RAM still holds this file)
        ldy #0
        txa
        beq @rest
@pg:    lda (tp),y
        sta (chp),y
        iny
        bne @pg
        inc tp + 1
        inc chp + 1
        dex
        bne @pg
@rest:  cpy hash
        beq @done
        lda (tp),y
        sta (chp),y
        iny
        bne @rest
@done:  rts
; multicolour sprites: 0 and 1 the player, 2-7 the movers. Black and yellow are shared by all
sprite_init:
        lda #$03
        sta $d015
        lda #$ff
        sta $d01c
        lda #0
        sta $d01b
        sta $d017
        sta $d01d
        sta $d010
        sta $d025           ; black
        lda #7
        sta $d026           ; yellow
        lda #5
        sta $d027
        sta $d028
        jmp set_player

; the player's picture and position, in both screens' sprite pointers
set_player:
        lda frame_flip
        and #$0f
        tax
        lda frame_block,x
        bit frame_flip
        bpl :+
        clc
        adc #PLAYER_FACING
:       clc
        adc #SPRITE_PTR
        sta p0_ptr          ; (sprite 0 is the lives digit until the top interrupt)
        adc #1
        sta SCREEN_A + $3f9
        sta SCREEN_B + $3f9
        lda #PLAYER_X
        bit frame_flip
        bpl :+
        lda #PLAYER_X + 4
:       sta p0_x
        sta $d002
        lda #PLAYER_Y + GROUND_Y    ; higher up the screen as player_y grows
        sec
        sbc player_y
        sta p0_y
        clc
        adc #21
        sta $d003
        rts

; blank, make the whole view at `view`, show it
redraw:
        lda #$0b
        sta $d011
        jsr ensure_section  ; (the sprites are placed again below)
        lda view + 1
        lsr
        sta front_c + 1
        lda view
        ror
        sta front_c
        jsr sprites_reset
        jsr view_draw
        jsr sprites_prepare
        php
        sei
        jsr ask_show
        lda #1
        sta show_colour
        jsr show
        plp
        lda #$1b
        sta $d011
        rts

; fill in show_* for the present view
ask_show:
        lda view
        and #1
        eor #1
        asl
        asl                 ; even column: 4, odd: 0
        ora #$10            ; multicolour, 38 columns
        sta show_d016
        lda front
        sta show_screen
        rts

; take up show_* (in the lower or the upper border). What it was asked for is taken and cleared first: a pass may ask
; again while the colours are being copied (they can take longer than the border), and that must not be lost. Not
; while another show is still copying: it stays asked for
show:
        jsr show_regs
        bne show_colours
        rts

; the first part of show: the screen, its scroll and the player. A = 0 (Z set) if another show is still copying (then
; nothing is done and show_colours must not be called); otherwise the colours are left to show_colours
show_regs:
        php
        sei
        lda in_show
        beq :+
        plp
        lda #0
        rts
:       inc in_show
        lda show_screen
        sta shown_screen
        lda show_d016
        sta d016_now
        .if GP_HUD
        lda #$10            ; (Redux: the HUD's row is not scrolled: the real scroll from the line below it)
        .endif
        sta $d016
        lda show_colour
        sta colour_now
        lda #0
        sta show_colour
        sta want
        plp
        jsr set_zone0
        jsr set_player
        lda #1
        rts

; the second part: the colours, if the new screen's differ
show_colours:
        lda colour_now
        beq @done
        BORDER 5
        jsr copy_colours
        BORDER 0
@done:  lda #0
        sta in_show
        rts

; each frame: is a pass due?
tick:
.ifdef AUTOKEYS
        inc t_frames
        bne :+
        inc t_frames + 1
:
.endif
        lda busy
        ora ending
        bne @done
        lda lives           ; after the last life the world goes on a moment
        bpl @playing
        dec over_timer
        bpl @playing
        lda #1
        sta ending
        rts
@playing:
        lda clock           ; passes a second, times 3, against frames a second, times 3
        clc
        adc pass_rate
        sta clock
        cmp rate3
        bcc @done
        sbc rate3
        sta clock
        jsr read_input
        lda paused          ; P stopped the game: any of the game's keys goes on
        beq :+
        lda keys
        beq @done
        lda #0
        sta paused
:       jmp update
@done:  rts

; one pass of the game: the player's rules, then the view. If the view has to move to a screen that is not ready,
; the whole pass is taken back and tried again at the next one
update:
        lda lives
        bpl :+
        lda parity          ; (the original's count of passes goes on)
        eor #1
        sta parity
        jmp world
:       ldx #PLAYER_STATE - 1
@save:  lda player_state,x
        sta saved,x
        dex
        bpl @save
        .if GP_SHIELD
        jsr shield_tick     ; (Redux: before the player's turn, as the BBC loop has it)
        .endif
        .if GP_RUN
        jsr run_tick
        .endif
        .if GP_TIMER
        jsr timer_tick
        .endif
        .if GP_LIVES
        lda respawn_left    ; Redux: after a death, the view goes back a column a pass
        beq @alive
        jmp rewind_pass
@alive:
        .endif
        lda keys            ; which way to have the next screen ready
        and #K_LEFT | K_RIGHT
        cmp #K_RIGHT
        bne :+
        lda #1
        sta direction
:       cmp #K_LEFT
        bne :+
        lda #2
        sta direction
:       lda view
        ora view + 1
        beq :+
        lda #0
        beq :++
:       lda #1
:       sta at_left_edge
        jsr where           ; the player's column, for its slot
        lda keys
        jsr player_pass
        lda move_x
        beq passed
        ldx #1
        cmp #1
        beq :+
        ldx #2
:       stx direction
        lda view            ; to see whether it moves (it may not, at the end of the world)
        pha
        lda direction
        pha
        jsr step
        pla
        tax
        pla
        bcs late
        cmp view
        beq passed
        stx todo
        jsr where
        lda todo
        jsr movers_scrolled
passed: jsr where
        jsr player_after
        jsr player_slot
        lda view            ; the headquarters: the mission is done
        cmp #<VIEW_MAX
        bne world
        lda view + 1
        cmp #>VIEW_MAX
        bne world
        lda lives
        bmi world
        .if GP_TIMER
        jsr timer_bonus     ; (Redux: ten points for each second under the par, or left)
        .endif
        lda #2
        sta ending
        rts
world:  jsr where
        jsr projectiles_pass
        jsr where
        lda $d012           ; stand in for the BBC's two VIA timer bytes
        eor view
        sta rnd_hi
        lda $dc04           ; a CIA timer, running free
        eor rnd_lo
        adc pass_count
        sta rnd_lo
        inc pass_count
        jsr movers_pass
        jmp refresh
late:   inc stalls
.ifdef AUTOKEYS
        inc t_stalls
        bne :+
        inc t_stalls + 1
:
.endif
        ldx #PLAYER_STATE - 1
@back:  lda saved,x
        sta player_state,x
        dex
        bpl @back
        rts

        .if GP_LIVES
; a pass of the respawn's rewind (decision 45): the view a column back, the player hidden, the movers and projectiles
; standing still; when it has gone back as far as it is to, or to the world's start, the player is back
rewind_pass:
        lda view
        ora view + 1
        beq @arrived
        lda #2
        sta direction
        jsr step
        bcc :+
        jmp late            ; the screen it needs is not ready: this pass is taken back
:       dec respawn_left
        bne @on
@arrived:
        jsr where
        jsr respawn
@on:    jsr where
        jmp refresh

respawn:
        lda #0
        sta respawn_left
        sta player_type
        sta frame_flip
        sta y_velocity
        sta jump_dir
        sta fire_wait
        lda #SHIELD_FULL
        sta shield
        lda #0
        sta shield_wait
        lda #RESPAWN_SAFE
        sta invulnerable
        sta shield_flash
        jmp player_slot
        .endif

; the columns the movers' rules want: the player's, and the view's last
where:  lda view
        sta view_left
        lda view + 1
        sta view_left + 1
        lda view
        clc
        adc #38
        sta player_x
        lda view + 1
        adc #0
        sta player_x + 1
        lda view
        clc
        adc #79
        sta view_right
        lda view + 1
        adc #0
        sta view_right + 1
        rts

; show the fine scroll and the player as they now are
refresh:
        .if GP_HUD
        jsr hud_update
        .endif
        jsr ask_show
        lda #1
        sta want
        rts

; the view one BBC column the way `direction` says. Carry set: the screen it needs is not ready
step:
        lda direction
        cmp #1
        bne @left
        lda view
        cmp #<VIEW_MAX
        lda view + 1
        sbc #>VIEW_MAX
        bcs @stop
        lda view
        clc
        adc #1
        sta newview
        lda view + 1
        adc #0
        sta newview + 1
        jmp @go
@left:  lda view
        ora view + 1
        beq @stop
        lda view
        sec
        sbc #1
        sta newview
        lda view + 1
        sbc #0
        sta newview + 1
@go:    ; does it move the characters?
        lda newview + 1
        lsr
        tax
        lda newview
        ror
        cmp front_c
        bne @chars
        cpx front_c + 1
        bne @chars
        jsr take_view
        clc
        rts
@chars: lda stale           ; the last screen not yet let go, or the next not made
        bne @late
        lda prepared
        cmp direction
        bne @late
        jsr swap
        jsr take_view
        lda #1
        sta show_colour
@stop:  clc
        rts
@late:  sec
        rts

take_view:
        lda newview
        sta view
        lda newview + 1
        sta view + 1
        rts

; the main loop's work: let go of what scrolled off, and make the next screen
get_ready:
        jsr section_check   ; the view has gone into another part of the world: stop and fetch it
        bcc :+
        inc busy
        lda #0
        sta want
        jsr redraw
        lda #0
        sta busy
        rts
:       lda pass_count      ; the sprites only change when the game has moved on
        cmp sprites_for
        beq :+
        sta sprites_for
        jsr sprites_prepare
:
        jsr pre_column      ; (the screen cannot be touched until the interrupt has shown the new one)
        sei                 ; a screen swapped away is still showing until the interrupt has put up the new one
        ldx stale
        lda want
        cli
        bne @wait           ; not yet: leave both screens alone
        txa
        beq :+
        jsr release_stale
:       sei                 ; the interrupt must not take a screen we are about to throw away
        lda want
        ora stale           ; it took one since: let that go first
        bne @keep
        lda prepared
        cmp direction
        beq @keep
        ldx #0
        stx prepared
        cli
        jsr discard         ; A = what it was
        lda direction
        cmp #1
        bne @left
        lda front_c
        cmp #<(WORLD_CHARS - 40)
        lda front_c + 1
        sbc #>(WORLD_CHARS - 40)
        bcs @done
        bcc @make
@left:  lda front_c
        ora front_c + 1
        beq @done
@make:  BORDER 2
        lda direction
        jsr prepare
        BORDER 0
@done:  rts
@keep:  cli
        rts
@wait:
.ifdef AUTOKEYS
        inc t_wait
        bne :+
        inc t_wait + 1
:
.endif
        rts

        .if TEST_AIDS
start_over:
        inc busy
        lda #0
        sta view
        sta view + 1
        sta want
        jsr redraw
        lda #0
        sta restart
        sta busy
        rts

; up or down: somewhere else, with the screen blank
jump_about:
        inc busy
        lda teleport
        and #K_BACK
        beq @on
        lda view
        sec
        sbc #JUMP
        sta view
        lda view + 1
        sbc #0
        sta view + 1
        bcs @draw
        lda #0
        sta view
        sta view + 1
        beq @draw
@on:    lda view
        clc
        adc #<JUMP
        sta view
        bcc :+
        inc view + 1
:       lda view
        cmp #<VIEW_MAX
        lda view + 1
        sbc #>VIEW_MAX
        bcc @draw
        lda #<VIEW_MAX
        sta view
        lda #>VIEW_MAX
        sta view + 1
@draw:  jsr player_reset
        lda #0
        sta want
        jsr redraw
        lda #0
        sta teleport
        sta busy
        rts
        .endif

read_input:
.ifdef AUTOKEYS
        ; a test build for the emulator: these keys held for ever (+32: UP tapped as well, so it jumps;
        ; +64: 16.7 passes a second). It counts, and calls `test_done` after TEST_PASSES passes
        lda #AUTOKEYS & $0f
        sta keys
        lda #(AUTOKEYS & 16) >> 4       ; +16: the fast run
        sta run_fast
        lda #9                          ; and no dying: the runs must go on
        sta lives
.if AUTOKEYS & 128
        lda keys                        ; +128: fire and grenade held too
        ora #K_FIRE | K_GRENADE
        sta keys
.endif
.if AUTOKEYS & 32
        lda t_passes
        and #$10
        beq :+
        lda keys
        ora #K_UP
        sta keys
:
.endif
.if AUTOKEYS & 64
        lda #50
        sta pass_rate
.endif
        inc t_passes
        bne :+
        inc t_passes + 1
:       lda t_passes
        cmp #<TEST_PASSES
        bne :+
        lda t_passes + 1
        cmp #>TEST_PASSES
        bne :+
        jsr test_done
:       rts
test_done:
        rts
.endif
        lda #$ff
        sta $dc02
        lda #0
        sta $dc03
        lda #$ff
        sta $dc00
        lda $dc00           ; joystick port 2, active low: up down left right fire
        eor #$ff
        and #$1f
        tax                 ; up down left right fire as the keys' (up down right left fire): left and right swap
        and #$13
        sta keys
        txa
        and #4
        asl
        ora keys
        sta keys
        txa
        and #8
        lsr
        ora keys
        sta keys
 ; the game's keys, as the player has set them (the title's define controls): up (jump), down (duck), right, left,
        ; fire, grenade, enter, pause, and run: each a key number, column * 8 + row of the keyboard matrix
        ldx #6
@key:   lda keymap,x
        jsr key_is_down
        bcc @next
        lda keys
        ora action_bit,x
        sta keys
@next:  dex
        bpl @key
        .if GP_RUN
        lda #0              ; Redux: the run key (SHIFT, either, unless it has been changed)
        sta run_held
        lda keymap + 8
        jsr key_is_down
        bcc :+
        lda #$80
        sta run_held
:       lda keymap + 8
        cmp #KEY_LSHIFT
        bne :+
        lda #KEY_RSHIFT
        jsr key_is_down
        bcc :+
        lda #$80
        sta run_held
:
        .endif
        .if TEST_AIDS
        lda #0
        sta run_fast
        lda #%01111111      ; space
        sta $dc00
        lda $dc01
        and #%00010000
        bne :+
        inc run_fast
:
        .endif
        lda keymap + 7      ; pause
        jsr key_is_down
        bcc :+
        lda #1
        sta paused
:
        .if TEST_AIDS
        lda #%11011111      ; : 200 columns back
        sta $dc00
        lda $dc01
        and #%00100000
        bne :+
        lda #K_BACK
        sta teleport
:       lda #%10111111      ; / on
        sta $dc00
        lda $dc01
        and #%10000000
        bne :+
        lda #K_ON
        sta teleport
:
        .endif
        lda #%11111101      ; 4: 16.7 passes a second
        sta $dc00
        lda $dc01
        and #%00001000
        bne :+
        lda #50
        sta pass_rate
:       lda #%11111011      ; 5: 25
        sta $dc00
        lda $dc01
        and #%00000001
        bne :+
        lda #75
        sta pass_rate
:       lda #%01111111      ; 1 and 2
        sta $dc00
        lda $dc01
        tax
        and #%00000001
        bne :+
        lda #3
        ldy #4
        bne @colours
:       txa
        and #%00001000
        bne :+
        lda #14
        ldy #8
        bne @colours
:       lda #%11111101      ; 3
        sta $dc00
        lda $dc01
        and #%00000001
        bne @none
        lda #6
        ldy #11
@colours:
        sta sky_col
        sty hill_col
@none:  rts

; A = a key, column * 8 + row of the matrix: carry set if it is down. Keeps X
key_is_down:
        pha
        lsr
        lsr
        lsr
        tay
        lda col_select,y
        sta $dc00
        pla
        and #7
        tay
        lda $dc01
        and row_bit,y
        beq @down           ; (a key down reads 0)
        clc
        rts
@down:  sec
        rts

col_select: .byte $fe, $fd, $fb, $f7, $ef, $df, $bf, $7f
row_bit:    .byte 1, 2, 4, 8, 16, 32, 64, 128
action_bit: .byte K_UP, K_DOWN, K_RIGHT, K_LEFT, K_FIRE, K_GRENADE, K_ENTER
key_default:                    ; K M X Z L W RETURN P, and left shift
        .byte 37, 36, 23, 12, 42, 9, 1, 41, KEY_LSHIFT

; ---- the raster interrupts: bottom border (new picture, set 0), the two later sets, the hills colour
set_zone0:
        .if GP_HUD
        lda #$10            ; (Redux: every frame, not only when a picture is put up: the HUD's row stays where it is
        sta $d016           ; and irq_top gives the real fine scroll from the line below it)
        .endif
        ldx shown_screen
        lda d018_0,x
        sta $d018
        lda sky_col
        sta $d021
        lda overflow        ; a red border: a character set ran out
        beq :+
        lda #2
        sta $d020
:       rts

d018_0: .byte $08, $18
d018_1: .byte $0a, $1a
d018_2: .byte $0c, $1c

; (on the stack, not in fixed places: the splits interrupt the bottom interrupt's work)
.macro IRQ_IN
        pha
        txa
        pha
        tya
        pha
.endmacro
.macro IRQ_OUT
        pla
        tay
        pla
        tax
        pla
        rti
.endmacro
.macro IRQ_NEXT handler, line
        lda #<handler
        ldx #>handler
        ldy #line
        jsr arm_next        ; (or an interrupt of sprites.s's list first)
        IRQ_OUT
.endmacro
; wait for the line before `line`, then to its right hand end, and change the character set there. If the interrupt
; came late (another one was busy) and that line has begun or passed, change it now: waiting for the line to come round
; again held every interrupt off for a whole frame, and the next picture's top had this set and the hills colour
.macro CHARSET_AT line, table
        ldx shown_screen
        ldy table,x
        lda $d012
        cmp #line - 1
        bcs :++
        lda #line - 1
:       cmp $d012
        bne :-
:       ldx #10
:       dex
        bne :-
        sty $d018
.endmacro

; Below the picture: put up what the last pass made. Not much else may happen here: on NTSC the top of the next
; picture is only 60 lines away
irq_bottom:
        IRQ_IN
        lda #0
        sta top_done
        lda #<irq_top
        sta $fffe
        lda #>irq_top
        sta $ffff
        lda #TOP_LINE
        sta $d012
        asl $d019
        lda #LIVES_X        ; sprite 0, for the top of the next picture: the lives
        sta $d000
        lda #LIVES_Y
        sta $d001
        lda #LIVES_PTR
        sta SCREEN_A + $3f8
        sta SCREEN_B + $3f8
        lda #0
        sta $d027
        cli                 ; the splits must happen on time however long this takes
.ifdef AUTOKEYS
        lda pass_busy       ; still in a pass at the bottom: its picture comes a frame late
        beq @counted
        inc t_over
        bne @counted
        inc t_over + 1
@counted:
.endif
        lda want
        beq @none
.ifdef AUTOKEYS
        inc t_bot
        bne @shown
        inc t_bot + 1
@shown:
.endif
        jsr show_regs       ; the new screen, then the sprites, and only then its colours: the copy can run past the
        bne :+              ; top of the picture, and sprites set up after it came too late to be drawn (a craft in
        jsr set_zone0       ; the air vanished for the frame each time the view moved on). If another show is still
        lda #0              ; copying, this one waits a frame and the picture is set up as it was
:       pha
        jsr sprites_place
        pla
        beq @out
        jsr show_colours
        lda pass_due        ; the pass that came while the copy was going on, now that it is done
        beq @out
        lda #0
        sta pass_due
        inc pass_busy
        jsr tick
        sei
        dec pass_busy
@out:   IRQ_OUT
@none:  jsr set_zone0
        jsr sprites_place   ; every frame: the second sprites' registers were changed last time
        IRQ_OUT

; Under the lives digit: sprite 0 back to the player (out of the way when a column draws him)
irq_top:
        IRQ_IN
        inc top_done        ; (the list of lines for this frame is now in use)
        .if GP_HUD
        lda d016_now        ; the fine scroll, from the row below the HUD's
        sta $d016
        .endif
        lda p0_ptr
        sta SCREEN_A + $3f8
        sta SCREEN_B + $3f8
        lda p0_x
        sta $d000
        ldx p0_y
        lda player_type
        beq :+
        ldx #0              ; (hidden by the border there)
:       stx $d001
        lda #5
        sta $d027
        lda #<irq_zone1     ; the next interrupt (or one of sprites.s's first: a craft high in the sky)
        ldx #>irq_zone1
        ldy #SPLIT_1 - 3
        jsr arm_next
        cli                 ; and the sound, which they may interrupt: there is time to spare here
        jsr sound_frame
        IRQ_OUT

; The first split, and then the game: a pass has the most to do, so it starts here, mid-picture, lets the later
; interrupts through, and is normally done by the bottom of the same frame
irq_zone1:
        IRQ_IN
        CHARSET_AT SPLIT_1, d018_1
        lda #<irq_hills
        ldx #>irq_hills
        ldy #SKY_LINE
        jsr arm_next
        lda pass_busy
        beq :+
.ifdef AUTOKEYS
        inc t_missed        ; the last pass took more than a frame
        bne @out
        inc t_missed + 1
.endif
@out:   IRQ_OUT
:       lda in_show         ; under a colour copy (the bottom interrupt's): the pass would hold up the rest of it
        beq :+              ; past the next picture's bottom, and that picture missed its set-up. The bottom
        inc pass_due        ; interrupt starts it as soon as the copy is done
        IRQ_OUT
:       inc pass_busy
        cli
        jsr tick
        sei
        dec pass_busy
        IRQ_OUT
irq_hills:
        IRQ_IN
        lda hill_col
        sta $d021
        IRQ_NEXT irq_zone2, SPLIT_2 - 3
irq_zone2:
        IRQ_IN
        CHARSET_AT SPLIT_2, d018_2
        IRQ_NEXT irq_second, MUX_LINE
irq_second:
        IRQ_IN
        jsr sprites_second
        IRQ_NEXT irq_blank, BLANK_LINE
irq_blank:
        IRQ_IN
        jsr sprites_blank
        IRQ_NEXT irq_bottom, 250
; (the second and blank interrupts of the two-sprite-high columns come between these: sprites.s)
irq_dyn:
        IRQ_IN
        lda evmask          ; (it may have come in the middle of the top interrupt's sound)
        pha
        jsr dyn_event
        jsr arm_choose
        pla
        sta evmask
        IRQ_OUT

