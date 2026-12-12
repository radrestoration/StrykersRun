; The player: strykers-run's update_player, move_mover and the gravity after them, on foot and in the craft he can
; board, with their names and order. No hardware.
;
;   player_reset
;   player_pass    in:  A = keys (the BBC's bits: up 1, down 2, right 4, left 8, fire 16, grenade 32, enter 64)
;                       at_left_edge: non-zero when the view is at column 0; run_fast: our test aid
;                  out: move_x: 0, 1 (a column right) or $ff (left)
;   player_after   after the view has followed: what running into something does, then gravity
;   player_slot    keep slot 0 of the movers (movers.s) as the player is
;
; What is in `player_state` is everything a pass changes, so a pass can be taken back.

GROUND_Y   = $18        ; movers_y on the ground (BBC rows up from the bottom of the screen)
F_PREJUMP  = 9
F_JUMPING  = 10
F_LANDING  = 11
F_SHOOTING = 6
F_CROUCH   = 13

.segment "BSS"
player_state:
frame_flip: .res 1      ; movers_frame_and_flip: bit 7 set facing left
player_y:   .res 1      ; movers_y
y_velocity: .res 1      ; player_y_velocity: bit 7 set falling
jump_dir:   .res 1      ; player_jump_direction
parity:     .res 1      ; helicopter_to_update bit 0: on the ground the player acts one pass in two
fire_wait:  .res 1      ; player_firing_cooldown
craft:      .res 1      ; player_helicopter: the slot boarded, 0 on foot
player_type: .res 1     ; 0, or the craft's type
fuel_lo:    .res 1
fuel_hi:    .res 1      ; bit 7: none left (or wrecked)
exploding:  .res 1      ; the wreck is going up
entering:   .res 1      ; bit 7: the enter key is still down from last time
.if GP_RUN
run_meter:    .res 2    ; Redux: 8.8, the high byte 0 to RUN_FULL
run_state:    .res 1    ; $80 the player may run; $7f: ran this pass; 0 tired
.endif
.if GP_TIMER
timer_ready:  .res 1    ; Redux: $ff once set up for this game
timer_hi:     .res 1    ; the seconds, BCD, three digits
timer_lo:     .res 1
timer_frac:   .res 1    ; passes into the second (0-24)
time_up:      .res 1    ; counting down, it has reached 0
.endif
.if GP_LIVES
respawn_left: .res 1    ; Redux: columns of the rewind still to go (0: none); the player is hidden while there are
invulnerable: .res 1    ; passes nothing hurts the player, after a respawn
.endif
.if GP_SHIELD
shield:       .res 1    ; Redux: 0 to SHIELD_FULL
shield_wait:  .res 1    ; passes before it refills
shield_flash: .res 1    ; passes the bar flashes
shield_ready: .res 1    ; $ff once set up for this game
.endif
PLAYER_STATE = * - player_state
shield_tmp:   .res 1
.if GP_OPTIONS = 0
timer_mode:   .res 1    ; Redux: 0 off, 1 counting up, 2 counting down
timer_limit:  .res 2    ; the start counting down and the par counting up, BCD seconds (hi, lo)
.endif
run_held:     .res 1    ; Redux: bit 7 set while the run key is down
hit_type:     .res 1    ; Redux: what hit the player (the shield's damage)

move_x:       .res 1
at_left_edge: .res 1
keys_now:     .res 1
x_delta_p:    .res 1    ; $01 right, $81 left; $00 / $80: not moving, facing that way
y_delta_p:    .res 1
key_frame:    .res 1    ; `frame`: $ff left or right held, else 0 or a stance
pflip:        .res 1
run_fast:     .res 1
moved:        .res 1    ; this pass got as far as move_mover

.segment "CODE"

.proc player_reset
        lda #0
        sta frame_flip
        sta y_velocity
        sta jump_dir
        sta parity
        sta move_x
        sta at_left_edge
        sta fire_wait
        sta craft
        sta player_type
        sta fuel_lo
        sta fuel_hi
        sta exploding
        sta entering
        sta run_fast
        sta moved
        lda #GROUND_Y
        sta player_y
        rts
.endproc

; slot 0 of the movers as the player now is; player_x must be right
.proc player_slot
        lda player_type
        sta movers_type
        lda player_x
        sta movers_x_lo
        lda player_x + 1
        .if ::GP_LIVES
        ldx respawn_left        ; (Redux: while the view rewinds the player is hidden: no mover in slot 0)
        beq :+
        lda #NONE
:
        .endif
        sta movers_x_hi
        lda player_y
        sta movers_y
        lda frame_flip
        sta movers_frame
        rts
.endproc

.proc player_pass
        sta keys_now
        lda #0
        sta move_x
        sta moved
        lda #NONE
        sta hostile_mover
        jsr player_slot
        jsr act
        lda parity
        eor #1
        sta parity
        rts
.endproc

.proc act
        lda exploding
        beq alive
        lda movers_x_hi + BULLET        ; wait for the blast to end, then out on foot
        cmp #NONE
        bne @wait
        lda #0
        sta exploding
        sta jump_dir
        jmp set_as_soldier
@wait:  rts
alive:  lda player_type
        cmp #T_SKELETON
        bne living
        lda player_y            ; the last life: fall, lie down, and that is the game
        cmp #GROUND_Y
        beq :+
        jmp consider_falling
:       lda frame_flip
        and #$7f
        beq @over
        dec frame_flip
        rts
@over:  .if ::GP_LIVES
        lda lives               ; Redux (decision 45): a respawn with lives left, else the game is over as below
        beq @gone
        .if ::GP_OPTIONS
        lda respawn_columns
        .else
        lda #RESPAWN_COLUMNS
        .endif
        sta respawn_left        ; the view goes back, the player hidden and the rest of the logic stopped
        rts
@gone:
        .endif
        lda #$50
        sta over_timer
        dec lives
        rts
living: lda fire_wait           ; the shot is on its way: nothing else until it is out
        beq ready
        dec fire_wait
        bne @wait
        jmp add_player_bullet
@wait:  rts
ready:  lda player_y
        cmp #GROUND_Y
        bne moving_keys
        lda keys_now
        and #$40
        beq @released
        lda entering
        bmi moving_keys
        lda #$ff
        sta entering
        jmp enter_or_leave
@released:
        sta entering
moving_keys:
        lda frame_flip
        and #$80
        sta pflip
        lda keys_now
        and #$0c
        ldy #$ff
        ldx #$01
        cmp #$04
        beq set_x
        ldx #$81
        cmp #$08
        beq set_x
        ldy #0          ; neither or both
        ldx pflip
set_x:  stx x_delta_p
        sty key_frame
        lda craft
        bne firing      ; a craft acts every pass
        lda player_y
        cmp #GROUND_Y
        beq :+
        jmp consider_falling
:       ; ---- is_soldier_on_ground: one pass in two, unless running (our test aid, not the BBC's)
        .if ::GP_RUN
        lda key_frame           ; Redux (decision 48): moving (bit 7) with the run key down: every pass, as in a jump
        and run_held
        bpl @gate
        bit run_state           ; (decision 52) while the run meter allows it
        bpl @gate
        dec run_state           ; $80 -> $7f: run_tick drains the meter for this pass
        jmp firing
        .endif
        .if ::TEST_AIDS
        lda run_fast
        beq @gate
        lda key_frame
        bmi firing
        .endif
@gate:  lda parity
        beq firing
        rts

firing: lda keys_now
        and #$30
        beq controls
        and #$10
        beq @grenade
        lda movers_x_hi + BULLET
        cmp #NONE
        bne @grenade            ; a bullet in the air already
        lda #F_SHOOTING
        sta key_frame
        sta firing_frame
        .if ::GP_FIRE = 0
        lda craft
        beq @wind_up
        .endif
        jsr add_player_bullet   ; a craft fires at once (and, in Redux, a soldier on the move: decision 54)
        jmp @armed
        .if ::GP_FIRE = 0
@wind_up:
        lda #4
        sta fire_wait
        bne @armed
        .endif
@grenade:
        lda keys_now
        and #$20
        beq @armed
        lda craft
        beq @throw
        lda player_y
        cmp #$30                ; too low to drop one
        bcc @armed
@throw: jsr add_player_grenade
        bcs @armed
        lda craft
        beq @thrown
        lda y_velocity          ; dropped from a falling craft, it falls with it
        bpl @thrown
        sta proj_yv + GRENADE
@thrown:
        lda #F_THROWING
        sta key_frame
@armed: lda craft
        bne controls            ; on foot, up and down wait
        jmp skip_vertical

controls:
        lda frame_flip
        and #$7f
        tax
        lda keys_now
        lsr
        bcc not_up
        ; ---- up: on foot the crouch before a jump; a craft climbs
        ldy player_type
        beq prepare_for_jump
        lda player_y
        cmp #$a4                ; the top of the screen
        bcc :+
        jmp consider_falling
:       lda fuel_hi
        bmi :+
        lda vertical_speed - 5,y
        sta y_velocity
:       jmp consider_falling
not_up: lda player_y
        cmp #GROUND_Y
        beq :+
        jmp consider_falling
:       lda keys_now
        and #2
        bne crouch
        cpx #F_PREJUMP
        bne skip_vertical
start_jump:                     ; UP was released (Redux: it was pressed the update before)
        lda x_delta_p
        sta jump_dir
        lda #$30
        jsr sound
        lda #6
        sta y_velocity
        jmp consider_falling
prepare_for_jump:
        .if ::GP_JUMP
        cpx #F_PREJUMP          ; Redux (decision 53): crouched the update before: jump now, not when UP is let go
        beq start_jump
        .endif
        lda #F_PREJUMP
        bne set_frame
crouch: lda #F_CROUCHING
set_frame:
        sta key_frame
        cpx key_frame
        bne skip_vertical
        rts
skip_vertical:
        lda key_frame
        bpl :+
        jmp consider_falling
:       ldy player_type
        bne @craft
        ora pflip
        sta frame_flip
        rts
@craft: cpy #T_TANK             ; the tank's tracks turn only as it goes
        beq @done
        jsr animate             ; a craft's rotors turn
@done:  rts

consider_falling:
        lda y_velocity
        sta y_delta_p
        lda craft
        beq @on_foot
        ; ---- is_descending_helicopter: fuel, and no going sideways on the ground
        lda fuel_hi
        bmi @no_way
        dec fuel_lo
        bne :+
        dec fuel_hi
:       lda craft
        cmp #33                 ; the tank drives
        bcs @x_kept
        lda player_y
        cmp #GROUND_Y
        bne @x_kept
@no_way:
        lda pflip
        sta x_delta_p
        jmp @x_kept
@on_foot:
        lda player_y
        cmp #GROUND_Y
        beq @x_kept
        lda jump_dir
        sta x_delta_p
@x_kept:
        lda x_delta_p
        cmp #$81
        bne move_mover
        lda at_left_edge
        beq move_mover
        lda #$80        ; stop at the left edge of the world
        sta x_delta_p

move_mover:
        lda x_delta_p
        and #$80
        sta pflip
        jsr animate
        ; up or down, if the way is clear
        lda #1
        sta moved
        lda #0
        sta self
        lda y_delta_p
        bmi @down
        clc
        adc player_y
        jmp @try_y
@down:  and #$7f
        sta y_delta_p
        lda player_y
        sec
        sbc y_delta_p
@try_y: sta by
        lda player_x
        sta bx
        lda player_x + 1
        sta bx + 1
        jsr player_slot         ; with its new picture
        jsr collide
        bcs :+
        lda by
        sta player_y
:       ; and across (tried even when not moving: standing in something counts)
        lda player_y
        sta by
        lda x_delta_p
        and #$7f
        beq @there
        ldx pflip
        beq @right
        lda bx
        bne :+
        dec bx + 1
:       dec bx
        jmp @there
@right: inc bx
        bne @there
        inc bx + 1
@there: jsr collide
        bcs @picture
        lda x_delta_p
        and #$7f
        beq @picture
        lda #1
        ldx pflip
        beq :+
        lda #$ff
:       sta move_x
@picture:
        lda player_type
        bne picture_kept
        lda player_y
        cmp #GROUND_Y
        bne @jumping
        lda y_velocity
        beq picture_kept
        lda #F_LANDING
        bne @frame
@jumping:
        lda #F_JUMPING
@frame: ora pflip
        sta frame_flip
picture_kept:
        rts
.endproc

; animate_mover for the player: the next of the type's frames, facing pflip; a dry craft stays as it is
.proc animate
        lda craft
        beq :+
        lda fuel_hi
        bmi done
:       ldy player_type
        cpy #T_SKELETON         ; (the dead stay as they fell: only the lying down counts the frame)
        beq done
        lda frame_flip
        and #$7f
        clc
        adc #1
        cmp mover_frames,y
        bcc :+
        lda #0
:       ora pflip
        sta frame_flip
done:   rts
.endproc

.proc set_as_soldier
        lda #0
        sta craft
        sta player_type
        jmp player_slot
.endproc

; enter_or_leave_helicopter
.proc enter_or_leave
        ldx craft
        beq board
        ; ---- out: the craft is left where we are
        lda player_x
        sta movers_x_lo,x
        lda player_x + 1
        sta movers_x_hi,x
        lda frame_flip
        sta movers_frame,x
        lda fuel_hi
        sta movers_fuel,x
        jmp set_as_soldier
board:  lda #0
        sta self
        lda frame_flip
        sta faf
        jsr self_here
        lda #1
        jsr box_across
        lda #$33
        sta bymax
        ldx #SLOTS - 1
@each:  jsr overlaps
        bcs @found
        dex
        cpx #FIRST_CRAFT
        bcs @each
        rts
@found: stx craft
        lda movers_type,x
        sta player_type
        lda movers_frame,x
        sta frame_flip
        lda #NONE
        sta movers_x_hi,x
        lda movers_fuel,x
        sta fuel_hi
        jmp player_slot
.endproc

; kill_player_helicopter: the first hit wrecks the craft, the next blows it up (the pilot walks away)
.proc kill_craft
        ldy player_type
        lda mover_frames,y      ; the frame after the last is the wreck
        cmp frame_flip
        beq blow_up
        sta frame_flip
        sta movers_frame
        lda #$ff
        sta fuel_hi
        rts
blow_up:
        lda #4
        sta frame_flip
        sta movers_frame
        ldx #BULLET
        jsr @blast
        ldx #GRENADE
        jsr @blast
        lda #T_EXPLOSION
        sta exploding
        rts
@blast: lda movers_x_lo
        sta movers_x_lo,x
        lda movers_x_hi
        sta movers_x_hi,x
        lda frame_flip
        sta movers_frame,x
        lda #T_EXPLOSION
        sta movers_type,x
        rts
.endproc

.proc player_after
        lda moved
        bne :+
        rts
:       jsr player_slot
        ldy hostile_mover       ; ran into something: it dies, and so does the player
        cpy #NONE
        beq gravity
        lda movers_type,y
        and #$7f
        pha
.if ::ORIGINAL_RULES
        jsr kill_mover
.else
        jsr kill_run_into
.endif
        pla
        sta hit_type            ; (Redux: what the shield is damaged by)
        cmp #T_SKELETON
        beq gravity
        ldx player_type
        cpx #T_SKELETON         ; a dead player is not killed again (what it ran into is)
        beq gravity
        ldx player_type         ; the tank shrugs off bullets, blasts and men on foot
        cpx #T_TANK
        bne :+
        cmp #T_BULLET
        beq gravity
        cmp #T_EXPLOSION
        beq gravity
        cmp #T_SOLDIERS
        bcc gravity
:       ldy #0
        jsr kill_mover_y
.if (::ORIGINAL_RULES = 0) .or ::LAYER5
        ldx hostile_mover       ; a projectile run into is spent (the original left it to hit again)
        cpx #FIRST_PROJECTILE
        bcc gravity
        lda #NONE
        sta movers_x_hi,x
.endif

gravity:
        lda player_y
        cmp #GROUND_Y
        bne @in_air
        lda y_velocity  ; end_jump, with a thump if there was a fall
        beq :+
        lda #0
        sta y_velocity
        lda #$28
        jsr sound
:       rts
@in_air:
        ldx y_velocity
        bne @moving
        ldx #$80        ; starting to fall
@moving:
        txa
        bmi @falling
        dex
        bne @store
        ldx #$7f        ; the top of the jump
@falling:
        lda player_y
        sec
        sbc #GROUND_Y   ; the height left
        cmp y_delta_p
        bcc @land
        beq @land
        inx
        cpx #$86
        bcc @store
        ldx #$86        ; the fastest fall
        bne @store
@land:  ora #$80        ; exactly to the ground next pass
        tax
@store: stx y_velocity
        rts
.endproc
