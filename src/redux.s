; Redux: the BBC game's gameplay variations (strykers-run's decisions 43-69), each under its own GP_ flag (game.s).
; Ported from its shield.6502, shield_tick.6502 and the rest, with their names.
;
;   shield_tick   once a pass: the shield's wait and refill (and what else counts per pass)
;   shield_hit    the player hit on foot: carry set if the shield took it

SHIELD_UNIT  = 25               ; a unit: the refill's second, at the design speed's 25 passes
SHIELD_FULL  = 2 * SHIELD_UNIT
SHIELD_WAIT  = 125              ; passes without damage before it refills: 5 seconds
TIMER_LIMIT = $0900              ; 15 minutes, BCD seconds: the start counting down and the par counting up
SHIELD_FLASH = 12               ; passes the bar flashes after a hit
LIVES_START     = 3             ; Redux: lives at a game's start
RESPAWN_COLUMNS = 40            ; how far the view goes back: half a screen
RESPAWN_SAFE    = 50            ; passes of invulnerability after it (2 seconds)

.if GP_SHIELD

.segment "CODE"

; the sounds Redux adds ask for an effect here (A = the BBC's effect number + 1: 9 the shield's hit, 10 its refill
; starting); the SID's versions are in sound.s
shield_sound:
        jmp sound_redux

; the player hit on foot: what hit it is `hit_type`. Damage 2 units for an explosive (grenade, bomb, rocket, mine,
; shell), else 1, stopping at 0. Carry set: the shield took it (no life). Clear: the shield was at 0, the hit is the
; original's (a life), and the shield is full again
.proc shield_hit
        .if ::GP_LIVES
        lda invulnerable        ; decision 45: just respawned, nothing counts
        beq @counts
        sec
        rts
@counts:
        .endif
        lda hit_type
        and #$7f
        .if ::GP_OPTIONS
        ldx shield_unit         ; (the game rules screen's)
        .else
        ldx #SHIELD_UNIT
        .endif
        cmp #$10                ; a grenade
        bcc @damage
        cmp #$14                ; the tank: the grenade, bomb, rocket and mine below it
        bcc @double
        cmp #$1b                ; a shell
        bne @damage
@double:
        .if ::GP_OPTIONS
        ldx shield_unit2
        .else
        ldx #SHIELD_UNIT * 2
        .endif
@damage:
        stx shield_tmp
        .if ::GP_OPTIONS
        lda shield_recharge
        .else
        lda #SHIELD_WAIT
        .endif
        sta shield_wait
        lda #SHIELD_FLASH
        sta shield_flash
        lda shield
        beq @through
        sec
        sbc shield_tmp
        bcs @taken
        lda #0                  ; the damage stops at 0
@taken: sta shield
        lda #9
        jsr shield_sound
        sec
        rts
@through:
        lda #SHIELD_FULL        ; a life goes: the shield full again
        sta shield
        lda #0
        sta shield_wait
        clc
        rts
.endproc

; once a pass. Sets the shield up at a game's first pass; counts down the flash and the wait; refills a twenty-fifth of a
; unit a pass once the wait is over
.proc shield_tick
        lda shield_ready
        bne @ready
        lda #SHIELD_FULL
        sta shield
        lda #0
        sta shield_wait
        sta shield_flash
        lda #$ff
        sta shield_ready
        .if ::GP_LIVES
        lda #0
        sta respawn_left
        sta invulnerable
        .endif
        .if ::GP_TIMER
        lda #0
        sta time_up
        .endif
@ready:
        .if ::GP_TIMER
        lda time_up             ; counting down, the time is up: the skeleton, then the game is over
        beq @time_left
        jsr time_up_now
@time_left:
        .endif
        .if ::GP_LIVES
        lda invulnerable
        beq @safe_done
        dec invulnerable
@safe_done:
        .endif
        lda shield_flash
        beq @flash_done
        dec shield_flash
@flash_done:
        lda shield_wait
        beq @refill
        dec shield_wait
        bne @done
        lda #SHIELD_FULL        ; the wait is over: the refill's tone, over the passes it takes
        sec
        sbc shield
        beq @done
        lda #10
        jmp shield_sound
@refill:
        lda shield
        cmp #SHIELD_FULL
        bcs @done
        inc shield
@done:  rts
.endproc

.endif

.if GP_RUN
RUN_FULL   = 250                ; the meter full (a byte: 10 seconds a unit a pass)
RUN_TIME   = 5                  ; seconds of running, full to empty
RUN_CHARGE = 10                 ; seconds to refill, empty to full
RUN_DRAIN  = 2560 / RUN_TIME    ; what a pass of running takes (8.8) and a pass of not running gives back
RUN_REFILL = 2560 / RUN_CHARGE
.if GP_SHIELD                   ; (decision 69: their own sounds)
RUN_OUT_SOUND   = 11            ; effect 10: a low falling blip, the run is spent
RUN_READY_SOUND = 12            ; effect 11: a quick rising blip, it may run again
.endif

; the run key lasts RUN_TIME seconds of running, then the player is back to the original's pace until the meter has
; refilled past half; it refills whenever the player is not running
.proc run_tick
        lda run_state
        cmp #$7f                ; ran this pass: drain
        bne @not_running
        sec
        lda run_meter
        .if ::GP_OPTIONS
        sbc run_drain
        .else
        sbc #<RUN_DRAIN
        .endif
        sta run_meter
        lda run_meter + 1
        .if ::GP_OPTIONS
        sbc run_drain + 1
        .else
        sbc #>RUN_DRAIN
        .endif
        sta run_meter + 1
        bcc @spent
        lda #$80                ; may still run
        sta run_state
        rts
@spent: lda #0
        sta run_meter
        sta run_meter + 1
        sta run_state           ; tired until it is past half again
        .if ::GP_SHIELD
        lda #RUN_OUT_SOUND
        jmp sound_redux
        .else
        lda #$28                ; the player landing
        jmp sound
        .endif
@not_running:
        lda run_meter + 1       ; refill, up to full
        cmp #RUN_FULL
        bcs @full
        clc
        lda run_meter
        .if ::GP_OPTIONS
        adc run_charge
        .else
        adc #<RUN_REFILL
        .endif
        sta run_meter
        lda run_meter + 1
        .if ::GP_OPTIONS
        adc run_charge + 1
        .else
        adc #>RUN_REFILL
        .endif
        sta run_meter + 1
        cmp #RUN_FULL
        bcc @refilled
@full:  lda #RUN_FULL
        sta run_meter + 1
        ldx #0
        stx run_meter
@refilled:
        bit run_state           ; tired: may run again once past half
        bmi @done
        lda run_meter + 1
        cmp #RUN_FULL / 2 + 1
        bcc @done
        lda #$80
        sta run_state
        .if ::GP_SHIELD
        lda #RUN_READY_SOUND
        jmp sound_redux
        .else
        lda #$30                ; the player jumping
        jmp sound
        .endif
@done:  rts
.endproc
.endif

.if GP_TIMER
.segment "CODE"

; once a pass, after run_tick: the game's time in seconds of the design speed (25 passes), BCD. Counting up (mode 1)
; from 0, held at 999; counting down (mode 2) from the limit, and at 0 time_up
.proc timer_tick
        lda timer_ready
        bne @ready
        lda #0
        sta timer_hi
        sta timer_lo
        sta time_up
        lda timer_mode
        cmp #2
        bne @start_set
        lda timer_limit
        sta timer_hi
        lda timer_limit + 1
        sta timer_lo
@start_set:
        lda #0
        sta timer_frac
        lda #$ff
        sta timer_ready
        rts
@ready: lda timer_mode
        beq @done
        inc timer_frac
        lda timer_frac
        cmp #25                 ; a second of the design speed
        bcc @done
        lda #0
        sta timer_frac
        php
        sei                     ; (an interrupt does not clear decimal mode on this processor)
        sed
        lda timer_mode
        cmp #2
        bne @up
        lda timer_lo
        ora timer_hi
        beq @out                ; (already over)
        sec
        lda timer_lo
        sbc #1
        sta timer_lo
        lda timer_hi
        sbc #0
        sta timer_hi
        cld
        plp
        ora timer_lo
        bne @done
        dec time_up             ; time is up: shield_tick has the skeleton, then the game is over
        rts
@out:   cld
        plp
@done:  rts
@up:    clc
        lda timer_lo
        adc #1
        sta timer_lo
        lda timer_hi
        adc #0
        cmp #$10                ; held at 999
        bcs @held
        sta timer_hi
        cld
        plp
        rts
@held:  lda #$99
        sta timer_lo
        cld
        plp
        rts
.endproc

; the time is up counting down: the skeleton first, then the game over. A soldier on foot dies as at the last life
; (lives 1, the shield 0: the death takes it to 0, and the skeleton's end is the game over); otherwise (flying,
; dying, rewinding) the game is over at once
.proc time_up_now
        lda #0
        sta time_up
        lda craft
        ora exploding
        .if ::GP_LIVES
        ora respawn_left
        .endif
        ora player_type
        bne @over
        lda #1
        sta lives
        lda #0
        sta shield
        .if ::GP_LIVES
        sta invulnerable
        .endif
        ldy #0
        jmp kill_mover_y
@over:  lda #$ff                ; lives negative: the game over, after the cooldown
        sta lives
        lda #$50
        sta over_timer
        rts
.endproc

; the headquarters reached: 10 points a second, for each second under the par (counting up) or each second left
; (counting down)
.proc timer_bonus
        lda timer_mode
        beq @done
        cmp #2
        bne @up
@each:  lda timer_lo
        ora timer_hi
        beq @done
        php
        sei
        sed
        sec
        lda timer_lo
        sbc #1
        sta timer_lo
        lda timer_hi
        sbc #0
        sta timer_hi
        cld
        plp
        jsr add_ten
        jmp @each
@up:    lda timer_hi            ; until the time reaches the par
        cmp timer_limit
        bcc @under
        bne @done
        lda timer_lo
        cmp timer_limit + 1
        bcs @done
@under: php
        sei
        sed
        clc
        lda timer_lo
        adc #1
        sta timer_lo
        lda timer_hi
        adc #0
        sta timer_hi
        cld
        plp
        jsr add_ten
        jmp @up
@done:  rts
.endproc

; 10 points: the score's tens digit up one, carried (the units are never added to)
.proc add_ten
        ldx #4
@carry: lda score,x
        clc
        adc #1
        cmp #10
        bcc @store
        lda #0
        sta score,x
        dex
        bpl @carry
        rts
@store: sta score,x
        rts
.endproc
.endif

; ---- the HUD (decisions 67, 68): a row of the screen across the top, not scrolled (the rest of the screen's first row is
; left alone by the scrolling): the shield's bar, the score, the time MM:SS.t and the progress through the world as a
; percent. Its glyphs are interned once into the first character set (hud_init, after each view_draw) and held; its
; cells are written into both screens' row 0 when they change
.if GP_HUD
HUD_BAR    = 3                  ; the columns: six cells of the shield's bar
HUD_SCORE  = 10                 ; six digits
HUD_TIMER  = 17                 ; MM:SS.t
HUD_PCT    = 25                 ; up to three digits and the sign
HX_STEP    = 74                 ; columns a percent: the headquarters is 100
G_BLANK    = 10
G_PCT      = 11
G_COLON    = 12
G_POINT    = 13
G_BAR      = 14                 ; the bar's cells: 0 to 4 pixels filled, then all white (the flash)
NGLYPHS    = 20
BAR_PIXELS = 24

.segment "BSS"
hud_code:   .res NGLYPHS        ; the character code of each glyph
hud_shown:  .res 40             ; the glyph in each column of row 0, $ff unknown
hud_g:      .res 1
hud_i:      .res 1
hud_t:      .res 1
hud_r:      .res 1
hud_pct:    .res 1              ; progress, 0-100
hud_next:   .res 2              ; the column that makes it one more
hud_mins:   .res 1
hud_secs:   .res 1
hud_tenth:  .res 1

.segment "RODATA"
hud_font:                       ; five rows each, three pixels in bits 2-0
        .byte 7, 5, 5, 5, 7     ; 0
        .byte 2, 6, 2, 2, 7     ; 1
        .byte 7, 1, 7, 4, 7     ; 2
        .byte 7, 1, 7, 1, 7     ; 3
        .byte 5, 5, 7, 1, 1     ; 4
        .byte 7, 4, 7, 1, 7     ; 5
        .byte 7, 4, 7, 5, 7     ; 6
        .byte 7, 1, 1, 1, 1     ; 7
        .byte 7, 5, 7, 5, 7     ; 8
        .byte 7, 5, 7, 1, 7     ; 9
        .byte 0, 0, 0, 0, 0     ; blank
        .byte 5, 1, 2, 4, 5     ; %
        .byte 0, 2, 0, 2, 0     ; :
        .byte 0, 0, 0, 0, 2     ; .
hud_pixels:                     ; three pixels as a byte of multicolour pixels in black (code 1)
        .byte $00, $04, $10, $14, $40, $44, $50, $54
hud_bar:                        ; a bar cell with 0-4 pixels filled (green, code 2), the rest black; all white (code 3)
        .byte $55, $95, $a5, $a9, $aa, $ff

.segment "CODE"

; after the screens are made again: the glyphs into the cache, the row blank, the figures wanted
.proc hud_init
        ldx #0
@glyph: stx hud_g
        lda #0
        ldy #7
:       sta glyph,y
        dey
        bpl :-
        lda hud_g
        cmp #G_BAR
        bcs @bar
        asl
        asl
        clc
        adc hud_g
        tay                     ; 5 rows a glyph
        ldx #2                  ; from the third line of the cell down
:       lda hud_font,y
        stx hud_r
        tax
        lda hud_pixels,x
        ldx hud_r
        sta glyph,x
        iny
        inx
        cpx #7
        bne :-
        beq @make
@bar:   sec
        sbc #G_BAR
        tax
        lda hud_bar,x
        ldx #2
:       sta glyph,x
        inx
        cpx #6
        bne :-
@make:  lda #0
        sta zone
        jsr intern
        ldx hud_g
        sta hud_code,x
        inx
        cpx #NGLYPHS
        bne @glyph
        ldx #39                 ; the row blank on both screens, in the colour the cells are made with
        lda #0
:       sta SCREEN_A,x
        sta SCREEN_B,x
        sta hud_shown,x         ; (the blank glyph is not 0: unknown, as below)
        dex
        bpl :-
        ldx #39
        lda #9                  ; white, multicolour: what a cell of sky has
:       sta colmat_a,x
        sta colmat_b,x
        dex
        bpl :-
        ldx #39
        lda #$ff
:       sta hud_shown,x
        dex
        bpl :-
        .if ::GP_SHIELD
        lda #0
        sta hud_pct
        sta hud_next + 1
        lda #HX_STEP
        sta hud_next
        .endif
        rts
.endproc

; glyph A in column X of the row, if it is not there already
.proc hud_put
        cmp hud_shown,x
        beq @same
        sta hud_shown,x
        tay
        lda hud_code,y
        sta SCREEN_A,x
        sta SCREEN_B,x
@same:  rts
.endproc

; the digit pair of A (0-99) as two glyphs in columns X and X + 1: tens first (leading zero kept)
.proc hud_two
        ldy #0
:       cmp #10
        bcc @tens
        sbc #10
        iny
        bne :-
@tens:  pha
        tya
        jsr hud_put
        inx
        pla
        jmp hud_put
.endproc

; once a pass: what the row shows now
.proc hud_update
        ; ---- the shield's bar: 4 pixels a cell, 2 of the shield's 50 to a pixel; it flashes after a hit
        lda shield
        lsr
        cmp #BAR_PIXELS
        bcc :+
        lda #BAR_PIXELS
:       sta hud_g
        lda shield_flash        ; (the BBC's flash: the whole bar white, two passes on, two off; the bar keeps its length)
        and #2
        beq :+
        lda #$80
        sta hud_g
:       lda #0
        sta hud_i
@bar:   ldx hud_i
        lda hud_g
        bmi @white
        sec
        sbc @first,x
        bcs :+
        lda #0
:       cmp #5
        bcc :+
        lda #4
:       clc
        adc #G_BAR
        jmp @cell
@white: lda #G_BAR + 5
@cell:  sta hud_t
        lda hud_i
        clc
        adc #HUD_BAR
        tax
        lda hud_t
        jsr hud_put
        inc hud_i
        lda hud_i
        cmp #6
        bne @bar
        ; ---- the score
        lda #0
        sta hud_i
@score: ldx hud_i
        lda score,x
        sta hud_t
        txa
        clc
        adc #HUD_SCORE
        tax
        lda hud_t
        jsr hud_put
        inc hud_i
        lda hud_i
        cmp #6
        bne @score
        ; ---- progress: past the next threshold, a percent more (the player moves at most two columns a pass)
        lda hud_pct
        cmp #100
        bcs @show_pct
        .if ::GP_LIVES
        lda respawn_left        ; (the player is hidden while the view rewinds)
        bne @show_pct
        .endif
        lda player_x
        cmp hud_next
        lda player_x + 1
        sbc hud_next + 1
        bcc @show_pct
        inc hud_pct
        lda hud_next
        clc
        adc #HX_STEP
        sta hud_next
        bcc @show_pct
        inc hud_next + 1
@show_pct:
        ldx #HUD_PCT
        lda hud_pct
        cmp #100
        bcc @under
        lda #1
        jsr hud_put
        inx
        lda #0
        jsr hud_put
        inx
        lda #0
        jsr hud_put
        jmp @sign
@under: ldy #0
:       cmp #10
        bcc @split
        sbc #10
        iny
        bne :-
@split: pha
        lda #G_BLANK
        jsr hud_put             ; (the hundreds: blank)
        inx
        tya
        bne :+
        lda #G_BLANK
:       jsr hud_put
        inx
        pla
        jsr hud_put
@sign:  inx
        lda #G_PCT
        jsr hud_put
        .if ::GP_TIMER
        jsr hud_time
        .endif
        rts
@first: .byte 0, 4, 8, 12, 16, 20
.endproc

.if GP_TIMER
; the time as MM:SS.t. Counting up, the seconds and a tenth from the pass in the second; counting down, what is left
; (a second less once the second has begun, and the tenths of the passes left in it)
.proc hud_time
        lda timer_mode
        bne @go
        rts
@go:
        ; seconds: the BCD timer_hi, timer_lo as binary in hud_g (low) and hud_r (high)
        lda #0
        sta hud_g
        sta hud_r
        lda timer_hi
        and #$0f
        beq @tens
        tax
:       clc
        lda hud_g
        adc #100
        sta hud_g
        bcc :+
        inc hud_r
:       dex
        bne :--
@tens:  lda timer_lo
        lsr
        lsr
        lsr
        lsr
        beq @ones
        tax
:       clc
        lda hud_g
        adc #10
        sta hud_g
        bcc :+
        inc hud_r
:       dex
        bne :--
@ones:  lda timer_lo
        and #$0f
        clc
        adc hud_g
        sta hud_g
        bcc :+
        inc hud_r
:       ; the tenth, and a second less counting down once the second has begun
        lda timer_frac
        ldx timer_mode
        cpx #2
        bne @up
        beq @down
@up:    asl                     ; 2 * frac / 5
        jmp @tenth
@down:  lda timer_frac
        beq @whole
        lda hud_g
        ora hud_r
        beq @whole
        lda hud_g               ; a second less
        bne :+
        dec hud_r
:       dec hud_g
        lda #25
        sec
        sbc timer_frac
        asl
        jmp @tenth
@whole: lda #0
@tenth: ldy #0
:       cmp #5
        bcc :+
        sbc #5
        iny
        bne :-
:       sty hud_tenth
        ; minutes and seconds
        ldy #0
:       lda hud_r
        bne @sub
        lda hud_g
        cmp #60
        bcc @got
@sub:   lda hud_g
        sec
        sbc #60
        sta hud_g
        bcs :+
        dec hud_r
:       iny
        bne :--
@got:   tya
        ldx #HUD_TIMER
        jsr hud_two
        inx
        lda #G_COLON
        jsr hud_put
        inx
        lda hud_g
        jsr hud_two
        inx
        lda #G_POINT
        jsr hud_put
        inx
        lda hud_tenth
        jsr hud_put
@done:  rts
.endproc
.endif
.endif

; ---- the game rules (decisions 46, 50, 52, 55): what the player has chosen on the title's game rules screen, kept for the
; session (opt_*), and what a game works from, which the screen sets when a game starts (see title.s). Defaults at the
; program's start
.if GP_OPTIONS
.segment "BSS"
rules_vars:
opt_lives:     .res 1           ; 1-9, 10 infinite
opt_respawn:   .res 1           ; 40 / 80 / 120 / 160 columns
opt_timer:     .res 1           ; off, up, down
opt_hits:      .res 1           ; a full shield takes 1 / 2 / 3 / 4 / 6 bullets
opt_recharge:  .res 1           ; 2 / 5 / 8 / 10 seconds
opt_run_time:  .res 1           ; 5 / 10 / 15 / 20 seconds, or off
opt_run_charge: .res 1          ; 5 / 10 / 15 / 20 seconds
opt_limit:     .res 1           ; 3 / 5 / 8 / 10 / 15 minutes
start_lives:   .res 1
respawn_columns: .res 1
shield_unit:   .res 1           ; a bullet's damage; an explosive's twice
shield_unit2:  .res 1
shield_recharge: .res 1         ; passes without damage before it refills
run_drain:     .res 2           ; 8.8 a pass of running
run_charge:    .res 2           ; and of not running
timer_mode:    .res 1           ; 0 off, 1 counting up, 2 counting down
timer_limit:   .res 2           ; the start counting down and the par counting up, BCD seconds (hi, lo)
RULES_VARS = * - rules_vars

.segment "RODATA"
rules_default:
        .byte 3, 0, GP_TIMER, 1, 1, 0, 1, 4
        .byte 3, 40, 25, 50, 125
        .word 512, 256
        .byte GP_TIMER
        .byte $09, $00
.assert * - rules_default = RULES_VARS, error, "the defaults"

.segment "CODE"
rules_defaults:
        ldx #RULES_VARS - 1
:       lda rules_default,x
        sta rules_vars,x
        dex
        bpl :-
        rts
.endif
