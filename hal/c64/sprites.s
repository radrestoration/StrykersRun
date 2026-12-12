; The ground movers as sprites: hardware sprites 2-7, six columns, each used twice down the screen. (The player has
; sprites 0 and 1.)
;
; A figure stands in screen rows 144-175. A column's first sprite starts at row 144 and its second at row 165:
;   top block      figure rows 0-20
;   bottom block   rows 0-10: figure rows 21-31; rows 11-13 blank; rows 14-20: figure rows 14-20 again
; So the interrupt may give the second sprite its Y and its picture at any time while the first is showing rows 14-20
; (what is left of the first sprite then comes from the bottom block, which has those rows too), and blank it during
; any of the three lines after row 10 of the second. (One blank row was not enough: the line there leaves the
; processor almost no time, and a write arriving late left a row of pixels under some feet.)
;
;   sprites_reset       no columns in use
;   sprites_prepare     the main loop: give visible movers columns, and put their pictures in the columns' blocks
;   sprites_place       the interrupt, below the figures: positions, pictures and colours for the next frame
; Each column has two pairs of blocks, so a picture is never changed while it is showing.
;
; A projectile that has left the figures' rows (a grenade at the top of its throw, a rocket) takes a column as one
; sprite at its own height, finished with before the interrupts below touch the column.

COLUMNS    = 6
FREE       = $ff
PLAYER_AT  = 38                 ; the player's column in the view, always
SPR_RAM    = $c800              ; 24 blocks: column * 4 + buffer * 2 + half; then a blank one
SPR_FIRST  = $20                ; its pointer
SPR_BLANK  = SPR_FIRST + COLUMNS * 4
TOP_Y      = 50 + 144
BOTTOM_Y   = TOP_Y + 21
SPRITE_X   = 24 + 4             ; of a mover's column at the view's left edge

.segment "ZEROPAGE"
pic_at: .res 2
dst:    .res 2

.segment "BSS"
col_slot:   .res COLUMNS        ; the mover's slot (0: the player, when he rides), FREE
col_part:   .res COLUMNS        ; 0, or 1 for the right half of a wide one
col_key:    .res COLUMNS        ; the picture in the current blocks, + 128 facing left; $ff none yet
col_buf:    .res COLUMNS        ; which pair of blocks is current
col_dx:     .res COLUMNS        ; pixels (signed) from the mover's left
col_colour: .res COLUMNS
slot_has:   .res SLOTS          ; columns this slot holds
col_dy:     .res COLUMNS        ; rows its picture was shifted up by when it was made
col_high:   .res COLUMNS        ; non-zero: one sprite at its own height, its y = col_top - the mover's y
col_top:    .res COLUMNS
col_y2:     .res COLUMNS        ; the second sprite's y this frame (0: none)
want_high:  .res 1
want_top:   .res 1
want_dy:    .res 1
target:     .res 1
low_ptr:    .res COLUMNS        ; the pictures for the second sprites, this frame
on_mask:    .res 1
msb_mask:   .res 1
want_pic:   .res 1
want_key:   .res 1
want_n:     .res 1
xs:         .res 1
xe:         .res 1
sslot:      .res 1
column:     .res 1
rows_left:  .res 1
row:        .res 1
mirrored:   .res 1
part:       .res 1
pcols:      .res 1
sx:         .res 2
seen_view:  .res 2

.segment "RODATA"
bit_of:     .byte 4, 8, 16, 32, 64, 128

.segment "CODE"

.proc sprites_reset
        ldx #COLUMNS - 1
@c:     lda #FREE
        sta col_slot,x
        lda #0
        sta col_buf,x
        dex
        bpl @c
        ldx #SLOTS - 1
@s:     sta slot_has,x
        dex
        bpl @s
        sta on_mask
        ldx #63                 ; the blank block
@b:     sta SPR_RAM + COLUMNS * 4 * 64,x
        dex
        bpl @b
        rts
.endproc

; -> carry set if slot sslot's mover shows; want_pic its picture, want_key that and its facing
.proc look_up
        ldx sslot
        lda movers_x_hi,x
        cmp #NONE
        bne :+
        jmp no
:
        ; in sight first (most things are not): x - view + 24 from 0 to 103
        php
        sei
        lda movers_x_lo,x
        sec
        sbc view
        sta sx
        lda movers_x_hi,x
        sbc view + 1
        sta sx + 1
        plp
        lda sx
        clc
        adc #24
        sta sx
        lda sx + 1
        adc #0
        beq :+
        jmp no
:
        lda sx
        cmp #24 + 80
        bcc :+
        jmp no
:
        lda movers_type,x
        bne :+
        jmp no
:
        and #$7f
        cmp #28
        bcc :+
        jmp no
:
        sta want_n              ; the type
        asl
        tay
        lda movers_type,x
        bpl :+
        iny
:       lda figure_first,y
        cmp #$ff
        bne :+
        jmp no
:
        sta want_pic
        ldy want_n
        lda picture_mode,y
        beq @one
        cmp #2
        beq @in_order
        bcs @craft
        lda movers_frame,x      ; a soldier: frames 0-8 in order, and 12 (throwing) after them
        and #$7f
        cmp #9
        bcc @add
        cmp #F_THROWING
        bne @one
        lda #9
        bne @add
@in_order:                      ; skeletons and explosions
        lda movers_frame,x
        and #$7f
        jmp @add
@craft: lda movers_frame,x      ; the wreck, or the first or the later half of its turning
        and #$7f
        cmp mover_frames,y
        bcs @wreck
        asl
        cmp mover_frames,y
        bcc @one
        lda #1
        bne @add
@wreck: lda #2
        bne @add
@one:   lda #0
@add:   clc
        adc want_pic
        sta want_pic
        ; how high: above the figures' rows, it goes up as a single sprite
        tay
        lda figure_lo,y
        sta pic_at
        lda figure_hi,y
        sta pic_at + 1
        ldy #4
        lda (pic_at),y          ; its first row when on the ground
        sta want_top
        lda movers_y,x
        sec
        sbc #$18
        bcs :+
        lda #0                  ; a blast a little below the ground is drawn on it
:       sta want_dy
        lda #0
        sta want_high
        lda want_top
        cmp want_dy
        bcs @fits
        inc want_high
        sta want_dy             ; made with its first row at the top of the block
@fits:
        lda movers_frame,x
        and #$80
        ora want_pic
        sta want_key
        sec
        rts
no:     clc
        rts
.endproc

.proc free_columns              ; those of slot sslot
        ldx #COLUMNS - 1
@c:     lda col_slot,x
        cmp sslot
        bne @next
        lda #FREE
        sta col_slot,x
@next:  dex
        bpl @c
        ldx sslot
        lda #0
        sta slot_has,x
        rts
.endproc

.proc sprites_prepare
        lda #0                  ; the player first, when he is riding something
        sta sslot
        lda player_type
        .if ::GP_LIVES
        ldx respawn_left        ; (Redux: the skeleton is gone while the view rewinds)
        beq :+
        lda #0
:       ora #0
        .endif
        bne slots
        ldx slot_has
        beq @empty
        jsr free_columns
@empty: lda #SLOTS - 1          ; then from the craft and projectiles down, so that those are the last to go unseen
        sta sslot
slots:  ldx sslot               ; most slots are empty: past those quickly
        lda movers_x_hi,x
        cmp #NONE
        bne :+
        lda slot_has,x
        bne :+
        jmp next
:       jsr look_up
        bcs @shows
        ldx sslot
        lda slot_has,x
        bne :+
        jmp next
:
        jsr free_columns
        jmp next
@shows: lda want_pic
        tax
        lda figure_lo,x
        sta pic_at
        lda figure_hi,x
        sta pic_at + 1
        ldy #0
        lda (pic_at),y
        sta pcols
        ldx sslot
        lda slot_has,x
        cmp pcols
        beq redo
        jsr free_columns
        ; take what it needs, if there are that many free
        lda #0
        sta part
        ldx #0
@take:  lda col_slot,x
        bpl @taken
        lda #$ff
        sta col_key,x
        lda part
        sta col_part,x
        php
        sei
        lda sslot
        sta col_slot,x
        plp
        ldy sslot
        lda slot_has,y
        clc
        adc #1
        sta slot_has,y
        inc part
        lda part
        cmp pcols
        beq redo
@taken: inx
        cpx #COLUMNS
        bne @take
        jsr free_columns        ; not enough: this one is not drawn
        jmp next
redo:   ldx #0
@mine:  lda col_slot,x
        cmp sslot
        bne @nx
        lda col_key,x
        cmp want_key
        bne @make
        lda col_dy,x
        cmp want_dy
        bne @make
        lda col_high,x
        cmp want_high
        beq @nx
@make:
        stx column
        jsr make_blocks
        ldx column
@nx:    inx
        cpx #COLUMNS
        bne @mine
next:   lda sslot
        bne @down
        lda #SLOTS - 1          ; after the player, from the top
        sta sslot
        jmp slots
@down:  dec sslot
        beq :+                  ; (slot 0 has been seen to)
        jmp slots
:       rts
.endproc

; dst = the blocks of `column` that are not current
.proc spare_blocks
        ldx column
        lda col_buf,x
        eor #1
        sta row                 ; (briefly: the spare buffer)
        txa
        asl
        asl
        clc
        adc row
        adc row                 ; column * 4 + buffer * 2
        sta row
        lda #0
        sta dst + 1
        lda row
        .repeat 6
        asl
        rol dst + 1
        .endrepeat
        sta dst
        lda dst + 1
        clc
        adc #>SPR_RAM
        sta dst + 1
        .assert <SPR_RAM = 0, error, "page aligned"
        rts
.endproc

; ---- clearing the pair of blocks at dst (128 bytes): four stores a time, their addresses put in first
clear_pair:
        lda dst + 1
        sta @c0 + 2
        sta @c1 + 2
        sta @c2 + 2
        sta @c3 + 2
        lda dst                 ; (0 or $80: nothing carries)
        sta @c0 + 1
        clc
        adc #32
        sta @c1 + 1
        adc #32
        sta @c2 + 1
        adc #32
        sta @c3 + 1
        ldx #31
        lda #0
@l:
@c0:    sta $ffff,x
@c1:    sta $ffff,x
@c2:    sta $ffff,x
@c3:    sta $ffff,x
        dex
        bpl @l
        rts

.macro SET16 target, from, add
        lda from
        clc
        adc #add
        sta target + 1
        lda from + 1
        adc #0
        sta target + 2
.endmacro

; The rows are copied by loops whose addresses are put in first (the picture's rows are 3 or 6 bytes apart; a
; block's, 3). X = the byte in the block pair, 3 a row; the top block's rows 14-20 are also the bottom block's, copied
; after. Rows 21 on are in the bottom block: its byte 1 + X, so those are done with X one more
plain_loop:
pl_r:
pl_s0:  lda $ffff,y
pl_d0:  sta $ffff,x
pl_s1:  lda $ffff,y
pl_d1:  sta $ffff,x
pl_s2:  lda $ffff,y
pl_d2:  sta $ffff,x
        inx
        inx
        inx
        tya
        clc
pl_st:  adc #3
        tay
pl_lim: cpx #63
        bne pl_r
        rts

; mirrored: the last byte first, and the pixels in each the other way round
        .assert <xform = 0, error, "the table's page"
mr_loop:
mr_r:
mr_s2:  lda $ffff,y
        sta mr_l0 + 1
mr_l0:  lda xform + 768
mr_d0:  sta $ffff,x
mr_s1:  lda $ffff,y
        sta mr_l1 + 1
mr_l1:  lda xform + 768
mr_d1:  sta $ffff,x
mr_s0:  lda $ffff,y
        sta mr_l2 + 1
mr_l2:  lda xform + 768
mr_d2:  sta $ffff,x
        inx
        inx
        inx
        tya
        clc
mr_st:  adc #3
        tay
mr_lim: cpx #63
        bne mr_r
        rts

.macro DRIVE loop, lim, st
        .local top, bottom, done
        lda pcols
        asl
        clc
        adc pcols
        sta st + 1
        ldx xs
        ldy #0
        cpx #63
        bcs bottom
        lda xe
        cmp #63
        bcc :+
        lda #63
:       sta lim + 1
        jsr loop
        cpx xe
        beq done
bottom: inx
        lda xe
        clc
        adc #1
        sta lim + 1
        jsr loop
done:
.endmacro

; put want_pic, facing as want_key says, into column's spare blocks, then make them current
.proc make_blocks
        jsr spare_blocks        ; dst
        jsr clear_pair
        ldx column
        lda want_key
        and #$80
        sta mirrored
        lda col_part,x
        sta part
        ldy #1
        lda mirrored
        beq :+
        iny
:       lda (pic_at),y          ; its place: pixels from the mover's left
        ldy part
        beq :+
        clc
        adc #12
:       sta col_dx,x
        ldy #3
        lda (pic_at),y
        sta col_colour,x
        iny
        lda (pic_at),y          ; the first row with anything
        sta row
        ; mirrored, the columns change places
        lda mirrored
        beq @which
        lda pcols
        clc
        sbc part
        sta part
@which: lda pic_at
        clc
        adc #5
        sta pic_at
        bcc :+
        inc pic_at + 1
:       lda part
        beq @rows
        lda pic_at              ; the right-hand column: 3 bytes on
        clc
        adc #3
        sta pic_at
        bcc @rows
        inc pic_at + 1
@rows:  ; byte numbers in the block pair: from the picture's first row (never above where it was made to start:
        ; want_dy is at most that), to the end of row 31
        lda row
        sec
        sbc want_dy
        sta target
        asl
        clc
        adc target
        sta xs
        lda #32
        sec
        sbc want_dy
        sta target
        asl
        clc
        adc target
        sta xe
        lda mirrored
        beq :+
        jmp mb_mirror
:
        SET16 pl_s0, pic_at, 0
        SET16 pl_s1, pic_at, 1
        SET16 pl_s2, pic_at, 2
        SET16 pl_d0, dst, 0
        SET16 pl_d1, dst, 1
        SET16 pl_d2, dst, 2
        DRIVE plain_loop, pl_lim, pl_st
        jmp mb_copied
mb_mirror:
        SET16 mr_s0, pic_at, 0
        SET16 mr_s1, pic_at, 1
        SET16 mr_s2, pic_at, 2
        SET16 mr_d0, dst, 0
        SET16 mr_d1, dst, 1
        SET16 mr_d2, dst, 2
        DRIVE mr_loop, mr_lim, mr_st
mb_copied:
        lda xe                  ; rows 14-20 of the top block again in the bottom one
        cmp #14 * 3 + 1
        bcc mb_show
        SET16 dup_s, dst, 14 * 3
        SET16 dup_d, dst, 64 + 14 * 3
        ldx #20
dup_s:  lda $ffff,x
dup_d:  sta $ffff,x
        dex
        bpl dup_s
mb_show:  ldx column
        lda col_buf,x
        eor #1
        php
        sei
        sta col_buf,x
        lda want_key
        sta col_key,x
        lda want_dy
        sta col_dy,x
        lda want_high
        sta col_high,x
        lda want_top
        clc
        adc #TOP_Y + $18
        sta col_top,x
        plp
        ; pic_at has moved: point at the picture again for its other column
        lda want_pic
        tax
        lda figure_lo,x
        sta pic_at
        lda figure_hi,x
        sta pic_at + 1
        rts
.endproc

; ---- in the interrupt, below the figures: set up sprites 2-7 for the next frame
.proc sprites_place
        lda #0
        sta on_mask
        sta msb_mask
        ldx #COLUMNS - 1
each:   ldy col_slot,x
        bpl :+
        jmp off
:       lda col_key,x
        cmp #$ff
        bne :+
        jmp off
:       ; hires x = (mover - view) * 4 + dx * 2 + SPRITE_X
        tya
        bne @mover
        sta irq_sx + 1          ; the player's craft does not move on the screen, whatever the view is doing
        lda #PLAYER_AT
        sta irq_sx
        bne @scale
@mover: lda movers_x_lo,y
        sec
        sbc view
        sta irq_sx
        lda movers_x_hi,y
        sbc view + 1
        sta irq_sx + 1
@scale: asl irq_sx
        rol irq_sx + 1
        asl irq_sx
        rol irq_sx + 1
        lda col_dx,x
        asl
        sta irq_dx
        lda #0
        bcc :+
        lda #$ff
:       sta irq_dx + 1
        lda irq_sx
        clc
        adc irq_dx
        sta irq_sx
        lda irq_sx + 1
        adc irq_dx + 1
        sta irq_sx + 1
        lda irq_sx
        clc
        adc #SPRITE_X
        sta irq_sx
        lda irq_sx + 1
        adc #0
        beq @shown
        cmp #1
        bne off                 ; left of the screen, or far right
        lda irq_sx
        cmp #<344
        bcs off
        lda msb_mask
        ora bit_of,x
        sta msb_mask
@shown: lda on_mask
        ora bit_of,x
        sta on_mask
        txa
        asl
        tay
        lda irq_sx
        sta $d004,y
        lda col_high,x
        beq @low
        sty irq_dx
        ldy col_slot,x
        lda col_top,x
        sec
        sbc movers_y,y
        ldy irq_dx
        sta $d005,y
        lda #0                  ; no second sprite
        sta col_y2,x
        beq @height_done
@low:   lda #TOP_Y
        sta $d005,y
        lda #BOTTOM_Y
        sta col_y2,x
@height_done:
        lda col_colour,x
        sta $d029,x
        txa
        asl
        asl
        sta irq_dx
        lda col_buf,x
        asl
        clc
        adc irq_dx
        adc #SPR_FIRST
        sta SCREEN_A + $3fa,x
        sta SCREEN_B + $3fa,x
        ldy col_high,x
        bne :+                  ; (one sprite: its picture stays)
        adc #1
:       sta low_ptr,x
        jmp next
off:    lda #SPR_BLANK
        sta SCREEN_A + $3fa,x
        sta SCREEN_B + $3fa,x
        sta low_ptr,x
next:   dex
        bmi :+
        jmp each
:       lda $d010
        and #3
        ora msb_mask
        sta $d010
        lda on_mask
        ora #1                  ; sprite 0 is always on: the lives digit
        ldx player_type
        bne :+                  ; riding (or a skeleton): drawn by the columns instead
        ora #2                  ; the player's lower half
:       sta $d015
        rts
.endproc

.segment "BSS"
irq_sx: .res 2
irq_dx: .res 2

.segment "CODE"
; while the first sprites show their rows 12-20: the second ones' Y and pictures
.proc sprites_second
        .repeat 6, I
        lda col_y2 + I
        sta $d005 + 2 * I
        .endrepeat
        .repeat 6, I
        lda low_ptr + I
        sta SCREEN_A + $3fa + I
        sta SCREEN_B + $3fa + I
        .endrepeat
        rts
.endproc

; after row 10 of the second sprites: nothing more
.proc sprites_blank
        lda #SPR_BLANK
        .repeat 6, I
        sta SCREEN_A + $3fa + I
        sta SCREEN_B + $3fa + I
        .endrepeat
        rts
.endproc
