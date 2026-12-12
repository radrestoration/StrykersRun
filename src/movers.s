; Everything that moves but the player's own walking: strykers-run's add_new_movers and trigger points, update_movers
; and update_mover, enemy and allied fire, update_projectiles, the one collision test and what comes of a collision.
; With the BBC's names and order of events. No hardware.
;
; Slots are the BBC's: 0 the player (kept by `player_slot`), 1-9 the ground movers, 10-11 the enemy helicopters,
; 12-23 the projectiles, 24-33 the craft the player can board. x high $ff: nothing there.
;
;   movers_reset        the start of the game
;   movers_scrolled     after the view has moved a column: A = 1 right, 2 left; player_x = the player's new column
;   projectiles_pass    once a pass, before movers_pass: update_projectiles
;   movers_pass         once a pass: three of the nine. view_left, view_right = the view's first and last column
;   add_player_bullet, add_player_grenade
;   collide             slot `self` moved to (bx, by): carry set if something it cannot pass is there (hostile_mover)

; ORIGINAL_RULES (for the comparison with the BBC game): keep the original's fault where a friend standing in front
; of an enemy let the player walk into the enemy, and both then stayed stuck while the player lost a life a pass
.ifndef ORIGINAL_RULES
ORIGINAL_RULES = 0
.endif
; LAYER5: the BBC build's own fixes of the original's rules (strykers-run's BUGS #13), in all its builds: the player
; walks through explosions and skeletons, a projectile run into is spent, and skeletons and explosions animate even
; with the player on them. On by default; LAYER5=0 is the 1986 game's rules, to compare with its disc.
.ifndef LAYER5
LAYER5 = 1
.endif

SLOTS       = 34
ARMOUR_HITS = 3         ; Redux: hits a vehicle takes before the one that wrecks it
HIT_SLOTS   = 24        ; what can be run into or shot: not the parked craft
FIRST_HELICOPTER = 10
FIRST_CRAFT = 24
FIRST_PROJECTILE = 12
GRENADE     = 12        ; the player's
BULLET      = 17        ; the player's
ENEMY_GRENADES = 13     ; .. 16
ENEMY_BULLETS  = 18     ; .. 20
ALLY_BULLETS   = 21     ; .. 23
F_SHOOTING_AT  = 6      ; a mover firing; 7: crouched
F_GUN_DOWN  = 8
F_THROWING  = 12
F_CROUCHING = 13
T_SOLDIERS  = 5         ; types below this are people
T_SKELETON  = $0d
T_EXPLOSION = $0e
T_BULLET    = $0f
T_SAM       = $0c
T_MINE      = $13
T_TANK      = $14
NONE        = $ff

.segment "ZEROPAGE"
self:   .res 1
bx:     .res 2          ; the box being tried: left, ...
bxmax:  .res 2
by:     .res 1          ; ... bottom,
bymax:  .res 1          ; top
cx2:    .res 2
reach:  .res 1          ; how far left of bxmax a thing can start and still be in the box, + 1

.segment "BSS"
movers_type:  .res SLOTS        ; bit 7: enemy
movers_x_lo:  .res SLOTS
movers_x_hi:  .res SLOTS
movers_y:     .res SLOTS
movers_frame: .res SLOTS        ; and flip (bit 7: facing left)
movers_flags: .res SLOTS        ; $00 stands, $80 stands and lifts its gun, else patrols
movers_min:   .res SLOTS        ; patrol limits, low bytes only
movers_max:   .res SLOTS
movers_moved: .res SLOTS        ; movers_raster_y as far as it matters: 0 until the slot has ever moved
movers_cool:  .res SLOTS        ; passes before a mover may fire again
movers_fuel:  .res SLOTS        ; the craft's, high byte
heli_max:     .res 2            ; the enemy helicopters' patrol limits (low bytes): .. facing right ..
heli_min:     .res 2            ; .. and left. Indexed together as the BBC does
x_delta:      .res 1            ; of a mover's move: bit 7 leftwards, bit 0 a column
y_delta:      .res 1            ; bit 7 downwards, the rest rows
proj_xv:      .res SLOTS        ; bit 7 leftwards; the rest columns a pass
proj_yv:      .res SLOTS        ; bit 7 falling
proj_ttl:     .res SLOTS
proj_rocket:  .res SLOTS
firing_frame: .res 1            ; the last one set: a thrown grenade starts at that picture's height
faf:          .res 1            ; frame_and_flip, which several routines share
rnd_lo:       .res 1            ; stand in for the BBC's two VIA timer bytes
rnd_hi:       .res 1
view_left:    .res 2
aim:       .res 1
fire_type:    .res 1
trigger_offset:    .res 1
new_movers_offset: .res 1       ; which three slots the next group takes: 1-3
update_base:       .res 1
hostile_mover:     .res 1       ; what the last move ran into, or $ff
lives:        .res 1     ; $ff: game over
score:        .res 6     ; a digit each, the first first
vehicle_hits: .res 10    ; Redux: the hits each player vehicle has taken, by slot 24-33
over_timer:   .res 1     ; frames the world goes on after the last life, counted down by the platform
player_x:     .res 2
view_right:   .res 2
group:        .res 1
record:       .res 1
pindex:       .res 1            ; movers_pass's own
slot:         .res 1
order:        .res 3
todo:         .res 1
facing:       .res 1
victim:       .res 1
width2:       .res 1

.segment "CODE"

.proc movers_reset
        ldx #SLOTS - 1
        lda #0
@clear: sta movers_type,x
        sta movers_x_lo,x
        sta movers_y,x
        sta movers_frame,x
        sta movers_flags,x
        sta movers_moved,x
        sta movers_cool,x
        pha
        lda #NONE
        sta movers_x_hi,x
        pla
        dex
        bpl @clear
        sta trigger_offset
        sta firing_frame
        sta faf
        lda #NONE
        sta hostile_mover
        ldx #5
        lda #0
@score: sta score,x
        dex
        bpl @score
        .if ::GP_OPTIONS
        lda start_lives         ; (Redux: the game rules screen's)
        .elseif ::GP_LIVES
        lda #LIVES_START
        .else
        lda #9
        .endif
        sta lives
        lda #1
        sta new_movers_offset
        sta update_base
        ldx #9                  ; the craft to board, parked, fuelled
@craft: lda craft_type,x
        sta movers_type + FIRST_CRAFT,x
        lda craft_x_low,x
        sta movers_x_lo + FIRST_CRAFT,x
        lda craft_x_high,x
        sta movers_x_hi + FIRST_CRAFT,x
        lda #2
        sta movers_fuel + FIRST_CRAFT,x
        lda #$18
        sta movers_y + FIRST_CRAFT,x
        lda #0
        sta vehicle_hits,x      ; (only Redux counts them)
        dex
        bpl @craft
        lda #0
        .if ::GP_SHIELD
        sta shield_ready        ; (Redux: the shield is set up at the game's first pass)
        .endif
        .if ::GP_TIMER
        sta timer_ready
        .if ::GP_OPTIONS = 0
        pha
        lda #::GP_TIMER
        sta timer_mode
        lda #>TIMER_LIMIT
        sta timer_limit
        lda #<TIMER_LIMIT
        sta timer_limit + 1
        pla
        .endif
        .endif
        .if ::GP_RUN
        sta run_meter           ; full, and may run
        lda #RUN_FULL
        sta run_meter + 1
        lda #$80
        sta run_state
        lda #0
        .endif
        sta heli_max
        sta heli_max + 1
        sta heli_min
        sta heli_min + 1
        sta group
        sta view_right + 1
        jsr add_enemy_helicopters       ; the first page's, as the BBC's scroll into the world does
        lda #0
        sta group
@add:   lda group
        jsr add_new_movers
        inc group
        lda group
        cmp #3
        bcc @add
        rts
.endproc

; A = group: its three movers into slots n, n + 3, n + 6
.proc add_new_movers
        sta record
        asl
        clc
        adc record
        tay                     ; group * 3
        ldx new_movers_offset
        txa
        clc
        adc #1
        cmp #4
        bcc :+
        lda #1
:       sta new_movers_offset
@one:   lda new_movers_high,y
        and #$c0
        sta movers_flags,x
        lda new_movers_low,y
        sta movers_x_lo,x
        sec
        sbc #$1e
        bcs :+
        lda #0
:       sta movers_min,x
        clc
        adc #$3c
        bcc :+
        lda #$ff
:       sta movers_max,x
        lda new_movers_type,y
        sta movers_type,x
        lda new_movers_high,y
        and #$3f
        sta movers_x_hi,x
        lda #0
        sta movers_frame,x
        lda #$18
        sta movers_y,x
        iny
        inx
        inx
        inx
        cpx #10
        bcc @one
        rts
.endproc

.proc previous_offset
        dec new_movers_offset
        bne :+
        lda #3
        sta new_movers_offset
:       rts
.endproc

; A = the page (view_right's high byte): the two helicopters it brings
.proc add_enemy_helicopters
        sta record
        ldx #0
@one:   lda helicopter_data,x           ; the level data's first bytes: where, then (further in) which kinds
        sta movers_x_lo + FIRST_HELICOPTER,x
        sec
        sbc #$28
        sta heli_min,x
        clc
        adc #$64
        sta heli_max,x
        lda record
        sta movers_x_hi + FIRST_HELICOPTER,x
        txa
        clc
        adc #FIRST_HELICOPTER
        adc record
        tay
        lda helicopter_data,y
        and #7
        tay
        lda helicopter_types,y
        sta movers_type + FIRST_HELICOPTER,x
        lda rnd_lo
        and #$1f
        clc
        adc #$73
        sta movers_y + FIRST_HELICOPTER,x
        lda #0
        sta movers_frame + FIRST_HELICOPTER,x
        inx
        cpx #2
        bne @one
        rts
.endproc

.proc movers_scrolled
        pha
        lda player_x                    ; the view's right edge: 41 columns on from the player
        clc
        adc #41
        sta view_right
        lda player_x + 1
        adc #0
        sta view_right + 1
        pla
        pha
        cmp #1
        bne @leftwards
        lda view_right
        bne @none                       ; into a new page rightwards
        beq @add
@leftwards:
        lda view_right
        cmp #$ff
        bne @none
@add:   lda view_right + 1
        jsr add_enemy_helicopters
@none:  pla
        cmp #1
        bne left
        ; ---- right: at trigger trigger_offset + 1, group trigger + 2 comes
        ldx trigger_offset
        inx
        lda trigger_low,x
        cmp player_x
        bne done
        lda trigger_high,x
        cmp player_x + 1
        bne done
        stx trigger_offset
        txa
        clc
        adc #2
        jmp add_new_movers
left:   ; ---- left: a column before trigger trigger_offset, the group it replaced comes back
        ldx trigger_offset
        ldy trigger_low,x
        dey
        cpy player_x
        bne done
        lda trigger_high,x
        cmp player_x + 1
        bne done
        jsr previous_offset
        dex
        stx trigger_offset
        txa
        jsr add_new_movers
        jmp previous_offset
done:   rts
.endproc

; ---------------------------------------------------------------- the one collision test

; X = slot -> A = its height (a crouching figure is 17 high)
.proc height_of
        lda movers_frame,x
        and #$7f
        cmp #F_CROUCHING
        bne @table
        lda #$11
        rts
@table: lda movers_type,x
        and #$7f
        tay
        lda type_height,y
        rts
.endproc

; bx, by = where; X = whose size
.proc set_box
        jsr height_of
        clc
        adc by
        sta bymax
        lda movers_type,x
        and #$7f
        tay
        lda type_width,y
        clc
        adc bx
        sta bxmax
        lda bx + 1
        adc #0
        sta bxmax + 1
        rts
.endproc

MAX_WIDTH = 11          ; the widest type_width

; for a loop over the slots: `reach` from the box. (A box and its reach are always far less than 256 columns)
.macro SET_REACH
        lda bxmax
        sec
        sbc bx
        clc
        adc #MAX_WIDTH + 1
        sta reach
.endmacro
; most slots are nowhere near: those start right of bxmax or more than the box and a width left of it. The low bytes
; are enough to tell (what they let through, `overlaps` settles)
.macro NEAR_OR next
        lda bxmax
        sec
        sbc movers_x_lo,x
        cmp reach
        bcs next
.endmacro

; carry set if slot X overlaps the box (X kept)
.proc overlaps
        lda movers_x_hi,x       ; (an empty slot's $ff is beyond everything)
        cmp bxmax + 1
        bcc @left
        bne no
        lda bxmax
        cmp movers_x_lo,x
        bcc no
@left:  lda movers_type,x
        and #$7f
        tay
        lda movers_x_lo,x
        clc
        adc type_width,y
        sta cx2
        lda movers_x_hi,x
        adc #0
        cmp bx + 1
        bcc no
        bne @y
        lda cx2
        cmp bx
        bcc no
@y:     lda movers_y,x
        cmp bymax
        bcs no
        jsr height_of
        clc
        adc movers_y,x
        cmp by
        bcc no
        rts                     ; carry set
no:     clc
        rts
.endproc

; carry set: slot Y's picture and the player overlap (check_for_player_collision_with_mover_Y). X and Y are lost
.proc player_collides
        lda movers_x_lo,y
        sta bx
        lda movers_x_hi,y
        sta bx + 1
        lda movers_y,y
        sta by
        tya
        tax
        jsr set_box
        ldx #0
        jmp overlaps
.endproc

; slot `self` wants to be at (bx, by). The first thing found there, from the highest slot down, settles it:
; carry set, hostile_mover = it, if it is something this one cannot pass
.proc collide
.ifdef AUTOKEYS
        lda self                ; the emulator's timed runs must keep going: the player walks through everything
        bne :+
        clc
        rts
:
.endif
        ldx self
        jsr set_box
        SET_REACH
        ldx #HIT_SLOTS - 1
each:   NEAR_OR next
        cpx self
        beq next
        jsr overlaps
        bcs found
next:   dex
        bpl each
        clc
        rts
found:  lda self
        bne @not_player
        ; the player passes friends; everything else is hostile but an enemy SAM
        lda movers_type,x
        .if ::LAYER5
        cmp #T_BULLET           ; (skeletons and explosions are walked through)
        .else
        cmp #T_SKELETON
        .endif
        bcc friend
        cmp #$80 | T_SAM
        beq passes
        bne hostile
@not_player:
        cmp #FIRST_PROJECTILE
        bcc hostile             ; a mover is stopped by anything
        lda movers_type,x       ; a projectile goes through skeletons, explosions and other projectiles
        and #$7f
        cmp #T_MINE
        bcs hostile
        cmp #T_SAM
        bcs passes
hostile:
        stx hostile_mover
        sec
        rts
friend:                         ; the player passes it, and looks at what else is there
.if ::ORIGINAL_RULES
        jmp passes
.else
        jmp collide::next
.endif
passes: clc
        rts
.endproc

; ---------------------------------------------------------------- dying

; the same, for what the player has just run into: dies even if already overlapping, so no one can stay stuck
.proc kill_run_into
        lda movers_type,y
        and #$7f
        cmp #T_MINE
        bcs :+
        cmp #T_SAM
        bcs done
:       jmp kill_mover_y
done:   rts
.endproc

; kill_mover: Y = slot. Not the things a hit does nothing to, nor one the player is touching
.proc kill_mover
        cpy #0
        bne :+
        lda exploding
        bne done
:       lda movers_type,y
        and #$7f
        cmp #T_MINE
        bcs @can
        cmp #T_SAM
        bcs done
@can:   cpy #0
        beq kill_mover_y
        sty victim
        jsr player_collides
        ldy victim
        bcs done
        jmp kill_mover_y
done:   rts
.endproc

; kill_mover_Y: soldiers become skeletons, other things explode. The player loses a life
.proc kill_mover_y
        .if ::GP_SHIELD
        cpy #0                  ; Redux (decision 44): the player hit on foot: the shield first
        bne @unshielded
        lda craft
        bne @unshielded
        jsr shield_hit
        bcc @death
        rts                     ; it took the hit: no death, no sounds of its own
@death:
        .if ::GP_OPTIONS
        lda lives               ; infinite lives (10): the life this death takes is given back
        cmp #10
        bne @unshielded
        inc lives
        .endif
@unshielded:
        .endif
        .if ::GP_ARMOUR
        cpy #0                  ; Redux (decision 62): the player in a vehicle: it takes ARMOUR_HITS hits before the
        bne @unarmoured         ; first that wrecks it, each with a bullet's impact and nothing more
        ldx craft
        beq @unarmoured
        lda vehicle_hits - FIRST_CRAFT,x
        cmp #ARMOUR_HITS
        bcs @unarmoured
        inc vehicle_hits - FIRST_CRAFT,x
        lda #$38
        jmp sound
@unarmoured:
        .endif
        lda #$00                ; a bang, rising for a soldier, falling for anything else
        jsr sound
        lda movers_type,y
        and #$7f
        cmp #5
        lda #$10
        bcc :+
        lda #$08
:       jsr sound
        cpy #0
        bne @other
        lda craft
        beq :+
        jmp kill_craft          ; in a craft, that is what is hit (player.s)
:       dec lives
        .if ::GP_LIVES = 0      ; (Redux, decision 45: every death is the skeleton, and with lives left a respawn)
        bne @alive
        .endif
        ; the last of them: a skeleton, which falls to the ground and lies down
        lda #T_SKELETON
        sta player_type
        sta movers_type
        lda frame_flip
        and #$80
        eor #$80
        ora #3
        sta frame_flip
        sta movers_frame
@alive: rts
@other: lda movers_type,y
        and #$7f
        cmp #5
        lda #T_SKELETON
        ldx #3
        bcc @set
        lda #T_EXPLOSION
        ldx #4
@set:   sta movers_type,y
        stx facing
        lda movers_frame,y
        and #$80
        eor #$80
        ora facing
        sta movers_frame,y
        ; gone at once if the player is there
        sty victim
        jsr player_collides
        ldy victim
        bcc @done
        lda #NONE
        sta movers_x_hi,y
@done:  rts
.endproc

; increase_score_for_killing_enemy: Y = the slot hit (kept)
.proc add_score
        lda movers_type,y
        and #$7f
        cmp #11
        bcc @add
        cmp #21
        bcc @done               ; nothing for the things between the machine gun and the heavy gun
        sbc #10
@add:   tax
        lda score + 3
        clc
        adc score_hundreds,x
        sta score + 3
        lda score + 4
        clc
        adc score_tens,x
        sta score + 4
        sty victim
        ldx #5
        ldy #0                  ; the carry
@digit: tya
        clc
        adc score,x
        ldy #0
        cmp #10
        bcc :+
        sbc #10
        iny
:       sta score,x
        dex
        bpl @digit
        ldy victim
@done:  rts
.endproc

; ---------------------------------------------------------------- projectiles

; X = the first slot, Y = one past the last: X = a free one, carry clear; carry set if none
.proc free_slot
        sty record
@each:  lda movers_x_hi,x
        cmp #NONE
        beq @found
        inx
        cpx record
        bne @each
        sec
        rts
@found: clc
        rts
.endproc

; add_new_projectile: X = the slot, fire_type = the firer's type, `self` the firer, A = what it is, Y = the type's
; height offset for it; proj_yv already set. A bullet's caller then doubles its speed
.proc add_projectile
        sta movers_type,x
        sty width2
        ldy self
        lda #0
        ldx fire_type
        cpx #T_SOLDIERS
        bcs @no_stance
        ldx firing_frame
        lda sprites_y,x
@no_stance:
        clc
        adc width2
        adc movers_y,y
        sec
        sbc #10
        ldx victim              ; (the slot, kept there by the caller)
        sta movers_y,x
        lda movers_frame,y
        and #$80
        sta movers_frame,x
        sta facing
        lda #0
        sta proj_rocket,x
        ldy fire_type
        cpy #T_SAM
        bne @not_rocket
        lda #1
        sta proj_rocket,x
        lda #5
        sta width2
        lda #0                  ; (1 xor 1: a rocket has no speed across)
        jmp @velocity
@not_rocket:
        lda type_width,y
        clc
        adc #2
        sta width2
        lda #1
@velocity:
        eor facing
        sta proj_xv,x
        ; across from the firer
        ldy self
        lda fire_type
        cmp #T_SAM
        beq @ahead
        lda facing
        bmi @behind
@ahead: lda movers_x_lo,y
        clc
        adc width2
        sta movers_x_lo,x
        lda movers_x_hi,y
        adc #0
        sta movers_x_hi,x
        jmp @ttl
@behind:
        lda movers_x_lo,y
        sec
        sbc #4
        sta movers_x_lo,x
        lda movers_x_hi,y
        sbc #0
        sta movers_x_hi,x
@ttl:   lda #14                 ; soldiers further left in the world have a shorter reach
        ldy fire_type
        cpy #T_SOLDIERS
        bcs @set
        lda view_left + 1
        lsr
        cmp #4
        bcs @far
        and #3
        clc
        adc #10
        bne @set
@far:   lda #14
@set:   sta proj_ttl,x
        rts
.endproc

; the bullet of fire_type's kind into slot X (kept in victim), from `self`. Carry set: that type has none
.proc add_bullet
        stx victim
        ldy fire_type
        lda bullet_type,y
        bne :+
        sec
        rts
:       pha
        lda bullet_y_velocity,y
        sta proj_yv,x
        lda bullet_y_offset,y
        tay
        pla
        jsr add_projectile
        ldx victim
        inc proj_xv,x
        clc
        rts
.endproc

; a grenade, bomb or rocket of fire_type's kind into slot X. Carry set: that type has none
.proc add_grenade
        stx victim
        ldy fire_type
        lda grenade_y_velocity,y
        sta proj_yv,x
        lda grenade_type,y
        bne :+
        sec
        rts
:       pha
        lda grenade_y_offset,y
        tay
        pla
        jsr add_projectile
        lda #$18                ; thrown
        jsr sound
        clc
        rts
.endproc

.proc add_player_bullet
        lda #0
        sta self
        lda movers_type         ; what the player is riding fires
        and #$7f
        sta fire_type
        lda #F_SHOOTING_AT
        sta firing_frame
        ldx #BULLET
        jsr add_bullet
        bcs :+
        lda #$20
        jsr sound
:       lda #12
        sta proj_ttl + BULLET
        rts
.endproc

; carry set: no grenade (one is in the air)
.proc add_player_grenade
        lda movers_x_hi + GRENADE
        cmp #NONE
        beq :+
        sec
        rts
:       lda #0
        sta self
        lda movers_type
        and #$7f
        sta fire_type
        ldx #GRENADE
        jmp add_grenade
.endproc

.proc projectiles_pass
        ldx #HIT_SLOTS - 1
@each:  stx slot
        lda movers_x_hi,x
        cmp #NONE
        beq @next
        jsr update_projectile
@next:  ldx slot
        dex
        cpx #FIRST_PROJECTILE
        bcs @each
        rts
.endproc

.proc update_projectile
        lda movers_type,x
        cmp #T_EXPLOSION
        bne fly
        dec movers_frame,x
        bpl @on
        lda #NONE
        sta movers_x_hi,x
@on:    rts
fly:    ; rockets speed up, bullets fly level, grenades and bombs fall
        lda proj_rocket,x
        beq @not_rocket
        lda proj_yv,x
        clc
        adc #1
        cmp #10
        bcc @velocity
        lda #10
        bne @velocity
@not_rocket:
        lda proj_yv,x
        cpx #BULLET
        bcs @velocity
        cmp #$80
        bcs @falling
        sec
        sbc #1
        bne @velocity
        lda #$80
        bne @velocity
@falling:
        clc
        adc #1
        cmp #$86
        bcc @velocity
        lda #$86
@velocity:
        sta proj_yv,x
        lda proj_xv,x
        and #$80
        sta movers_frame,x
        stx self
        lda #NONE
        sta hostile_mover
        ; up or down, if the way is clear
        lda movers_x_lo,x
        sta bx
        lda movers_x_hi,x
        sta bx + 1
        lda proj_yv,x
        bmi @down
        clc
        adc movers_y,x
        jmp @try_y
@down:  and #$7f
        sta width2
        lda movers_y,x
        sec
        sbc width2
@try_y: sta by
        jsr collide
        ldx self
        bcs :+
        lda by
        sta movers_y,x
:       ; and across
        lda movers_y,x
        sta by
        lda movers_x_hi,x
        sta bx + 1
        lda proj_xv,x
        and #$7f
        sta width2
        lda proj_xv,x
        bmi @left
        lda movers_x_lo,x
        clc
        adc width2
        sta bx
        bcc @try_x
        inc bx + 1
        bne @try_x
@left:  lda movers_x_lo,x
        sec
        sbc width2
        sta bx
        bcs @try_x
        dec bx + 1
@try_x: jsr collide
        ldx self
        bcs :+
        lda bx
        sta movers_x_lo,x
        lda bx + 1
        sta movers_x_hi,x
:       lda hostile_mover
        cmp #NONE
        bne hit
        lda movers_y,x
        cmp #$19
        bcc burst               ; into the ground
        ldy movers_type,x
        cpy #T_BULLET
        beq :+
        cmp #$ae
        bcs burst               ; a rocket at the top of the screen
:       cpx #BULLET
        bcc done
        dec proj_ttl,x
        beq burst
done:   rts
hit:    tay                     ; what was hit
        cpx #BULLET             ; the player's own score points
        beq @mine
        cpx #GRENADE
        bne @not_mine
@mine:  jsr add_score
        ldx self
@not_mine:
        lda movers_type,x
        cmp #T_BULLET
        bne @kills
        lda movers_type,y
        and #$7f
        cmp #T_TANK             ; bullets do nothing to the tank
        beq burst
@kills: cpy #0
        beq @kill
        .if ::GP_SHIELD = 0     ; (Redux, decision 49: the mover hit takes it, never the player through it)
        sty aim
        jsr player_collides     ; one the player touches: it is the player who is hurt
        ldy #0
        bcs @kill
        ldy aim
        .endif
@kill:  ldx slot
        lda movers_type,x       ; (what hit the player, should it be the player: for Redux's shield)
        sta hit_type
        jsr kill_mover
        jmp explode             ; (what was hit has made the noise)
burst:  ldx slot                ; burst on its own: a small one for a bullet
        cpx #BULLET
        bcc :+
        lda #$38
        bne @one
:       lda #$00
        jsr sound
        lda #$08
@one:   jsr sound
explode:
        ldx slot
        lda #4                  ; grenades and bombs burst big
        cpx #BULLET
        bcc :+
        lda #0
:       sta movers_frame,x
        lda #T_EXPLOSION
        sta movers_type,x
        ldy slot
.if ::ORIGINAL_RULES
        ; the original's slip: where the burst's low x byte is 0 it looks at everything, not only the player
        lda movers_x_lo,y
        bne @player
        sty self
        lda movers_x_hi,y
        sta bx + 1
        lda #0
        sta bx
        lda movers_y,y
        sta by
        lda hostile_mover       ; (collide may note something: nothing reads it again here)
        pha
        ldx self
        jsr set_box
        ldx #HIT_SLOTS - 1
@any:   cpx self
        beq @not
        jsr overlaps
        bcs @found
@not:   dex
        bpl @any
        clc
@found: pla
        sta hostile_mover
        jmp @answered
@player:
.endif
        jsr player_collides
@answered:
        bcc @done
        ldx slot
        lda #NONE
        sta movers_x_hi,x
@done:  rts
.endproc

; ---------------------------------------------------------------- firing

; carry set unless any of slot X's picture, `self` aside, is on the screen. A = its type
.proc on_screen
        lda view_right + 1
        cmp movers_x_hi,x
        bcc off
        bne @left
        lda view_right
        cmp movers_x_lo,x
        bcc off
@left:  lda movers_type,x
        and #$7f
        tay
        lda movers_x_lo,x
        clc
        adc type_width,y
        sta cx2
        lda movers_x_hi,x
        adc #0
        cmp view_left + 1
        bcc off
        bne on
        lda cx2
        cmp view_left
        bcc off
on:     clc
        rts
off:    sec
        rts
.endproc

; the box reaches A columns the way faf faces, from bx (calculate_mover_x_max_from_offset)
.proc box_across
        sta width2
        bit faf
        bmi @left
        lda bx
        clc
        adc width2
        sta bxmax
        lda bx + 1
        adc #0
        sta bxmax + 1
        rts
@left:  lda bx
        sta bxmax
        lda bx + 1
        sta bxmax + 1
        lda bx
        sec
        sbc width2
        sta bx
        bcs :+
        dec bx + 1
:       rts
.endproc

.proc self_here
        ldx self
        lda movers_x_lo,x
        sta bx
        lda movers_x_hi,x
        sta bx + 1
        lda movers_y,x
        sta by
        rts
.endproc

; carry set if slot X is on the same side as `self` (a skeleton counts as that)
.proc friendly
        lda movers_type,x
        cmp #T_SKELETON
        beq @yes
        ldy self
        eor movers_type,y
        bmi @no
@yes:   sec
        rts
@no:    clc
        rts
.endproc

; search_for_target: the box is bx (from the mover's x), by, bymax, reaching A columns the way faf faces. Carry
; clear if the nearest thing that way is an enemy; target = it
.proc search_box
        jsr box_across
        lda #NONE
        sta aim
        SET_REACH
        ldx #11
each:   NEAR_OR next
        cpx self
        beq next
        jsr overlaps
        bcc next
        ldy aim
        bmi better
        ; keep the nearer of the two
        lda movers_x_hi,y
        cmp movers_x_hi,x
        bne @which
        lda movers_x_lo,y
        cmp movers_x_lo,x
@which: bit faf
        bmi @left
        bcc next
        bcs better
@left:  bcs next
better: stx aim
next:   dex
        bpl each
        ldx aim
        bmi none
        jmp friendly            ; carry clear: an enemy
none:   sec
        rts
.endproc

; search_for_target_with_offset: A = how far. For one on screen, 64 rows up
.proc search
        pha
        jsr self_here
        ldx self
        jsr on_screen
        bcs none
        lda by
        clc
        adc #$40
        sta bymax
        pla
        jmp search_box
none:   pla
        sec
        rts
.endproc

.proc own_faf
        ldx self
        lda movers_frame,x
        sta faf
        rts
.endproc

; replot_mover: A = the picture, facing as faf
.proc take_picture
        sta width2
        lda faf
        and #$80
        ora width2
        ldx self
        sta movers_frame,x
        rts
.endproc

; consider_mover_firing_bullet: carry clear if it fired (or turned to fire)
.proc fire_bullet
        ldx self
        lda movers_cool,x
        beq ready
        dec movers_cool,x
        beq ready
        jsr own_faf             ; (the BBC leaves whatever was there: see the notes in the README)
        sec
        rts
ready:  jsr own_faf
        lda #$22                ; anyone in front?
        jsr search
        php
        ldx self
        lda movers_type,x
        and #$7f
        sta fire_type
        plp
        bcc ahead
        lda faf                 ; or behind?
        eor #$80
        sta faf
        lda #$28
        jsr search
        bcc @turn
        jsr own_faf
        sec
        rts
@turn:  lda fire_type
        cmp #T_SOLDIERS
        bcs @as_is
        lda #F_GUN_DOWN
        jsr take_picture
        clc
        rts
@as_is: ldx self
        lda faf
        sta movers_frame,x
        clc
        rts
ahead:  lda rnd_lo              ; more often further to the right
        and #7
        sta width2
        lda view_left + 1
        clc
        adc #4
        sta record
        lda width2
        cmp record
        bcs no
        ldx #F_SHOOTING_AT
        lda rnd_hi              ; and more often crouched
        and #$0f
        cmp view_left + 1
        bcs :+
        inx
:       stx firing_frame
        ; an enemy's bullets and an ally's have their own slots
        ldx self
        ldy #ALLY_BULLETS + 3
        lda movers_type,x
        bpl @ally
        ldx #ENEMY_BULLETS
        ldy #ENEMY_BULLETS + 3
        bne @find
@ally:  ldx #ALLY_BULLETS
@find:  jsr free_slot
        bcs no
        jsr add_bullet
        bcs no
        lda #$20
        jsr sound
        ldx self
        ldy fire_type
        lda max_cooldown,y
        sta movers_cool,x
        jsr own_faf
        lda fire_type
        cmp #T_SOLDIERS
        bcs @fired
        lda firing_frame
        jsr take_picture
@fired: clc
        rts
no:     sec
        rts
.endproc

; consider_mover_firing_grenade: carry clear if it threw (or fired) one
.proc fire_grenade
        jsr self_here
        ldx self
        jsr on_screen
        bcs no
        lda movers_type,x
        and #$7f
        sta fire_type
        jsr own_faf
        lda #$0f
        jsr box_across
        lda fire_type
        cmp #T_SAM
        bne @ground
        lda faf
        eor #$80
        sta faf
        lda #$3c
        bne @height
@ground:
        lda #$0a
@height:
        sta by
        clc
        adc #$78
        sta bymax
        lda #$0a
        jsr box_across
        jsr own_faf
        ; only with an enemy in there
        ldx #11
@each:  cpx self
        beq @next
        jsr overlaps
        bcc @next
        jsr friendly
        bcc enemy_seen
@next:  dex
        bpl @each
no:     sec
        rts
enemy_seen: lda view_left + 1
        clc
        adc #4
        sta record
        lda rnd_lo
        and #$3f
        cmp record
        bcs no
        ldx #ENEMY_GRENADES
        ldy #ENEMY_GRENADES + 4
        jsr free_slot
        bcs no
        jmp add_grenade
.endproc

; ---------------------------------------------------------------- the ground movers

; three of the nine in turn. Of those three, the ones whose slot has never moved go first (the BBC sorts them by
; their place on the screen, which it only knows once they have moved)
.proc movers_pass
        ldx update_base
        ldy #0
@take:  txa
        sta order,y
        inx
        cpx #10
        bcc :+
        ldx #1
:       iny
        cpy #3
        bne @take
        stx update_base
        lda #0
        sta todo                ; first pass: never moved; second: moved
@round: lda #0
        sta pindex
@each:  ldy pindex
        ldx order,y
        stx slot
        lda movers_moved,x
        cmp todo
        bne @not
        jsr update_mover
        ldx slot
        lda movers_moved,x
        cmp todo
        beq @not
        lda #$80                ; moved just now: not to be taken again in the second round
        sta movers_moved,x
@not:   inc pindex
        lda pindex
        cmp #3
        bne @each
        inc todo
        lda todo
        cmp #2
        bne @round
        ldx #9
@tidy:  lda movers_moved,x
        beq :+
        lda #1
        sta movers_moved,x
:       dex
        bne @tidy
        lda parity
        eor #1
        clc
        adc #FIRST_HELICOPTER
        sta slot
        jmp update_helicopter
.endproc

; check_if_mover_can_be_updated: carry set if slot has no turn (and a skeleton or explosion has had its picture
; changed)
.proc may_act
        ldy slot                ; not while the player is touching it
        lda movers_x_hi,y
        cmp #NONE
        beq out
        .if ::LAYER5
        cpy #FIRST_HELICOPTER   ; (only the ground movers: the helicopters keep the original's order)
        bcc @later
        .endif
        jsr player_collides
        bcs out
@later: ldx slot
        ; not beyond 10 columns right of the view
        lda view_right
        clc
        adc #10
        tay
        lda view_right + 1
        adc #0
        cmp movers_x_hi,x
        bcc out
        bne @near
        tya
        cmp movers_x_lo,x
        bcc out
@near:  lda movers_type,x
        and #$7f
        cmp #T_MINE             ; (mines, the tank, heavy guns act like the living)
        bcs alive
        cmp #T_SKELETON
        bcc alive
        ; ---- a skeleton or an explosion: its next picture, then gone
        lda movers_frame,x
        and #$7f
        bne next_picture
        lda #NONE
        sta movers_x_hi,x
out:    sec
        rts
next_picture:
        dec movers_frame,x
        sec
        rts
alive:  .if ::LAYER5
        ldy slot                ; not while the player is touching it (a ground mover: tested here, past the dead)
        cpy #FIRST_HELICOPTER
        bcs @go
        jsr player_collides
        bcs out
        .endif
@go:    clc
        rts
.endproc

.proc update_mover
        jsr may_act
        bcc :+
        rts
:       ldx slot
        stx self
        jsr fire_bullet
        bcc stay
        jsr fire_grenade
        bcs moving
        jsr own_faf
        lda fire_type
        cmp #T_SOLDIERS
        bcs moving
        lda #F_THROWING
        jmp take_picture
moving: ldx slot
        lda movers_type,x
        and #$7f
        tay                     ; the type
        lda movers_flags,x
        beq stay
        cmp #$80
        bne patrol
        ; ---- lifts its gun now and then
        lda rnd_hi
        and #$20
        bne stay
        stx self
        lda #F_GUN_DOWN
        jmp take_picture
stay:   rts

patrol: ; turn round at a limit (low bytes only). The BBC compares not the mover's x but where the grenade check left
        ; its box: for one on screen facing left, 25 columns further left. So those turn early; kept as it is
        lda faf
        bmi @leftwards
        lda bx
        cmp movers_max,x
        bne @right
        beq @left
@leftwards:
        lda bx
        cmp movers_min,x
        bne @left
@right: lda #0
        beq @step
@left:  lda #$80
@step:  sta facing
        ora #1
        sta x_delta
        lda #0
        sta y_delta
        jmp move_actor
.endproc

; move_and_replot_mover: slot `slot` (type's frames, x_delta, y_delta), and what comes of running into something
.proc move_actor
        ldx slot
        stx self
        lda x_delta
        and #$80
        sta facing
        lda movers_type,x
        and #$7f
        tay
        lda movers_frame,x
        and #$7f
        clc
        adc #1
        cmp mover_frames,y
        bcc :+
        lda #0
:       ora facing
        sta movers_frame,x
        lda #NONE
        sta hostile_mover
        ; up or down first (even by nothing: what is already there counts), then across
        jsr self_here
        lda y_delta
        bmi @down
        clc
        adc by
        jmp @try_y
@down:  and #$7f
        sta width2
        lda by
        sec
        sbc width2
@try_y: sta by
        jsr collide
        ldx slot
        bcs :+
        lda by
        sta movers_y,x
:       jsr self_here
        lda x_delta
        and #$7f
        beq @try_x
        lda facing
        bmi @back
        inc bx
        bne @try_x
        inc bx + 1
        bne @try_x
@back:  lda bx
        bne :+
        dec bx + 1
:       dec bx
@try_x: jsr collide
        ldx slot
        lda #1
        sta movers_moved,x
        bcs :+
        lda bx
        sta movers_x_lo,x
        lda bx + 1
        sta movers_x_hi,x
:       jsr own_faf
        ldy hostile_mover
        cpy #NONE
        beq done
        ; a friend (a skeleton counts as one): turn round. An enemy: both die
        lda movers_type,y
        cmp #T_SKELETON
        beq @friend
        ldx slot
        eor movers_type,x
        bpl @friend
        lda movers_type,y
        and #$7f
        cmp #T_TANK
        beq :+
        ldx slot                ; (Redux: the shield's damage, if it is the player: by what moved into it)
        lda movers_type,x
        sta hit_type
        jsr kill_mover
:       ldy slot
        lda movers_type,y
        and #$7f
        cmp #T_TANK
        beq done
        jmp kill_mover_y
@friend:
        ldx slot
        lda faf
        eor #$80
        sta movers_frame,x
done:   rts
.endproc

; update_enemy_helicopter: `slot` = 10 or 11
.proc update_helicopter
        jsr may_act
        bcc :+
        rts
:       ldx slot
        stx self
        jsr own_faf
        jsr look_about          ; carry clear: an enemy in the air ahead, X = it
        ldy slot
        bcs behind
        lda movers_y,x          ; towards its height
        sec
        sbc movers_y,y
        php
        bcs :+
        eor #$7f
:       and #$83
        sta y_delta
        ldx movers_y,y
        plp
        bcc @down
        cpx #$a0                ; not off the top of the screen
        bcc across
        bcs level
@down:  cpx #$69                ; nor below the mountains' tops
        bcs across
        bcc level
behind: lda faf
        eor #$80
        sta faf
        jsr self_here           ; behind, only from its own height up (not the band it looked in ahead)
        lda #$b0
        sta bymax
        lda #$3c
        jsr search_box
        bcc level               ; someone behind: stay turned that way
        jsr own_faf
level:  lda #0
        sta y_delta
across: ; at the end of its patrol it turns back, unless it sees someone: then it hovers
        lda faf
        and #$80
        sta facing
        asl                     ; carry: facing left
        lda #0
        rol
        asl                     ; 2 if left
        sta width2
        lda slot
        and #1
        eor width2
        tax
        jsr self_here           ; (keeps X? no: reloaded below)
        lda slot
        and #1
        eor width2
        tax
        lda bx
        cmp heli_max,x          ; 0-1: heli_max, 2-3: heli_min
        bne @on
        lda facing
        pha
        lda #$b0
        sta bymax
        lda #$3c
        jsr search_box
        pla
        sta facing
        bcc @hover
        eor #$80
        sta facing
@on:    lda facing
        ora #1
        bne @move
@hover: lda facing
@move:  sta x_delta
        jsr move_actor
        ; a bomb, then a shot
        ldx slot
        stx self
        jsr fire_grenade
        ldx slot
        stx self
        jmp fire_bullet

; the air about, 60 columns the way faf faces
look_about:
        jsr self_here
        lda #$55
        sta by
        lda #$b0
        sta bymax
        lda #$3c
        jmp search_box
.endproc
        .assert heli_min = heli_max + 2, error, "indexed together"
