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
evmask: .res 1                  ; the columns an interrupt is dealing with, a bit each (column 0 is bit 0)
pc:     .res 1                  ; (pick: the line being tried, and when it would really come)
peff:   .res 1
spaced: .res 1
y2_new: .res 1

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
col_key_o:  .res COLUMNS        ; what the other pair of blocks holds (the rotor's other picture, one pass old), if it is still there
col_dy_o:   .res COLUMNS
col_high_o: .res COLUMNS
col_two:    .res COLUMNS        ; non-zero: in the air, taller than a sprite: two parts, handed over by an interrupt of its own
col_tall:   .res COLUMNS        ; its rows (those of a two-part picture)
want_two:   .res 1
rows_end:   .res 1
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
col_bit:    .byte 1, 2, 4, 8, 16, 32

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
        lda #0                  ; in the air and more than 21 rows: its lower rows are a second sprite, handed over at
        sta want_two            ; a raster line of its own
        lda want_high
        beq :+
        lda want_top
        cmp #32 - 21
        bcs :+
        inc want_two
:       lda movers_frame,x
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
        and #3                  ; (bit 7: a craft's rotor picture, see make_blocks)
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
        sta col_key_o,x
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
@make:  stx column
        lda col_key_o,x         ; the other pair of blocks has it already (a rotor turns back and forth: the picture
        cmp want_key            ; wanted now is the one that was shown two passes ago): only change over
        bne @draw
        lda col_dy_o,x
        cmp want_dy
        bne @draw
        lda col_high_o,x
        cmp want_high
        bne @draw
        jsr change_over
        jmp @made
@draw:  jsr make_blocks
@made:  ldx column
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
; the column's place and colour for want_key's picture (pic_at), and part, mirrored
.proc set_header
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
        rts
.endproc

.proc make_blocks
        jsr set_header
        jsr spare_blocks        ; dst
        jsr clear_pair
        ; mirrored, the columns change places
        lda mirrored
        beq @pieces
        lda pcols
        clc
        sbc part
        sta part
@pieces:
        ldy #0
        lda (pic_at),y
        bmi @composed
        jsr piece_rows          ; the picture: its rows (5 bytes of header on) to the feet
        jmp mb_copied
        ; a craft with two rotor pictures: its own top rows, then the body, which the two share
        ; (its header: columns + 128, 3 as any picture's, the first row, how many rows, the body's picture)
@composed:
        ldy #6
        lda (pic_at),y
        pha
        ldy #4
        lda (pic_at),y
        clc
        ldy #5
        adc (pic_at),y
        sta rows_end
        lda #7
        jsr piece_rows_at
        pla
        tax
        lda figure_lo,x
        sta pic_at
        lda figure_hi,x
        sta pic_at + 1
        jsr piece_rows
        jmp mb_copied

; pic_at = a picture, with 5 bytes of header: its rows to the feet; or, piece_rows_at, the rows from A bytes on, to
; row rows_end - 1
piece_rows:
        lda #32
        sta rows_end
        lda #5
piece_rows_at:
        ldy #4
        pha
        lda (pic_at),y          ; its first row
        sta row
        pla
        clc
        adc pic_at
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
@rows:  ; byte numbers in the block pair: from the first row (never above where the picture was made to start:
        ; want_dy is at most that), to the end of the last
        lda row
        sec
        sbc want_dy
        sta target
        asl
        clc
        adc target
        sta xs
        lda rows_end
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
        rts
mb_mirror:
        SET16 mr_s0, pic_at, 0
        SET16 mr_s1, pic_at, 1
        SET16 mr_s2, pic_at, 2
        SET16 mr_d0, dst, 0
        SET16 mr_d1, dst, 1
        SET16 mr_d2, dst, 2
        DRIVE mr_loop, mr_lim, mr_st
        rts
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
        lda col_key,x           ; (what they held stays in the other pair, for the picture that comes back)
        sta col_key_o,x
        lda col_dy,x
        sta col_dy_o,x
        lda col_high,x
        sta col_high_o,x
        lda want_key
        sta col_key,x
        lda want_dy
        sta col_dy,x
        lda want_high
        sta col_high,x
        lda want_two
        sta col_two,x
        lda #32
        sec
        sbc want_top
        sta col_tall,x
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

; the other pair of blocks already has the picture: show those
.proc change_over
        jsr set_header
        jmp make_blocks::mb_show
.endproc

; ---- in the interrupt, below the figures: set up sprites 2-7 for the next frame
.proc sprites_place
        lda #0
        sta on_mask
        sta msb_mask
        sta new_n
        lda #$3f
        sta new_st              ; the columns the fixed interrupts deal with: all, but those with interrupts of their own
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
        bne @goff               ; left of the screen, or far right
        lda irq_sx
        cmp #<344
        bcs @goff
        lda msb_mask
        ora bit_of,x
        sta msb_mask
        jmp @shown
@goff:  jmp off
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
        sta y1
        lda col_two,x
        beq @one
        jsr dyn_add             ; the lower rows: a second sprite, and the interrupts that hand over to it
        jmp @height_done
@one:   lda #0                  ; no second sprite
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
        beq @next_block         ; on the ground: the lower block is the next
        ldy col_two,x
        beq :+                  ; one sprite: its picture stays
@next_block:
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
        jmp dyn_install
.endproc

.segment "BSS"
irq_sx: .res 2
irq_dx: .res 2

.segment "CODE"
; ---- the second sprites. Columns on the ground and the ones that are one sprite high are handed over by the fixed
; interrupts, all at once (st_mask); a column that is two sprites high in the air is handed over by an interrupt at a
; raster line of its own, made each frame (dyn_*): while its first sprite shows its rows 14-20 (copies of those the second
; block has), the second sprite's Y and picture; and, once the second sprite is past the picture's last row and before
; its rows 14-20, which copy the first's, its picture is blanked.
.segment "BSS"
y1:         .res 1              ; the first sprite's y, for dyn_add
ev_l:       .res 1
ev_k:       .res 1
pl:         .res 1
ph:         .res 1
new_n:      .res 1              ; the interrupts being made for the next frame: how many, and each one's line,
new_st:     .res 1              ; kind (0 second sprites, 1 blanks) and columns
nl:         .res 9
nt:         .res 9
nm:         .res 9
dyn_i:      .res 1              ; the interrupts of this frame: the next one,
st_mask:    .res 1              ; the fixed interrupts' columns,
dyn_line:   .res 9              ; lines (ended by $ff),
dyn_type:   .res 9
dyn_mask:   .res 9
top_done:   .res 1              ; the top interrupt has come: it is too late to change this frame's list
pend_line:  .res 1              ; the next fixed interrupt, while one of these may come first
pend_lo:    .res 1
pend_hi:    .res 1

LAST_LINE = 245                 ; no interrupt of ours after this: the bottom one is at 250

; The fixed interrupts (game.s), which ours must fit round. Ours takes about two lines, so it may not start in the two lines
; before a fixed one's (it would make that one late). One whose line comes while a fixed one is still busy (from its
; line until it sets up the next: fx_end, measured in VICE) is done when the fixed one has finished, by arm_choose: at
; that later line, which must still be in its range.
.segment "RODATA"
fx_at:      .byte TOP_LINE, SPLIT_1 - 3, SKY_LINE, SPLIT_2 - 3, MUX_LINE, BLANK_LINE
fx_end:     .byte TOP_LINE + 3, SPLIT_1 + 1, SKY_LINE + 1, SPLIT_2 + 1, MUX_LINE + 4, BLANK_LINE + 4
FIXED = 6

.segment "CODE"
.segment "CODE"
; a line from pl to ph for one of our interrupts: not in the two lines before a fixed one's, and coming (after any fixed
; one that is busy then) no later than ph; with spaced, also at least three lines from those already made, so that each
; has its own interrupt. Carry clear: A = the line; set: none
.proc pick
        lda pl
        sta pc
@try:   lda ph
        cmp pc
        bcc @none
        lda pc
        sta peff
        ldy #FIXED - 1
@fx:    lda fx_at,y
        sec
        sbc pc                  ; the fixed line - ours
        beq @busy
        bcc @after
        cmp #3
        bcc @bad                ; one or two lines before it
        bcs @nfx
@after: lda pc                  ; after the fixed line: while it is busy, done at its end
        cmp fx_end,y
        bcs @nfx
@busy:  lda fx_end,y
        sta peff
@nfx:   dey
        bpl @fx
        lda ph
        cmp peff
        bcc @bad                ; too late then
        lda spaced
        beq @ok
        ldy new_n
@near:  dey
        bmi @ok
        lda nl,y
        sec
        sbc peff
        bcs :+
        eor #$ff                ; (|difference|: carry is clear)
        adc #1
:       cmp #3
        bcc @bad
        bcs @near
@ok:    lda pc
        clc
        rts
@bad:   inc pc
        bne @try
@none:  sec
        rts
.endproc

; X = the column, ev_k = the kind, pl to ph its lines: join an interrupt of that kind already in those lines, or make one
; (carry set: no room)
.proc ev_place
        ldy new_n
@join:  dey
        bmi @new
        lda nt,y
        cmp ev_k
        bne @join
        lda nl,y
        cmp pl
        bcc @join
        lda ph
        cmp nl,y
        bcc @join
        lda nm,y
        ora col_bit,x
        sta nm,y
        clc
        rts
@new:   lda new_n
        cmp #8
        bcs @full
        lda #1
        sta spaced
        jsr pick
        bcc @add
        lda #0
        sta spaced
        jsr pick
        bcs @full
@add:   cmp #LAST_LINE
        bcs @full
        ldy new_n
        sta nl,y
        lda ev_k
        sta nt,y
        lda col_bit,x
        sta nm,y
        inc new_n
        clc
        rts
@full:  sec
        rts
.endproc

; X = a column that is two sprites high, y1 = its first sprite's y
.proc dyn_add
        lda #0
        sta col_y2,x
        lda y1
        clc
        adc #21
        bcs @none               ; (too low on the screen)
        sta y2_new
        lda y1
        adc #14                 ; the handover: while the first sprite shows its rows 14-20
        sta pl
        adc #6
        sta ph
        lda #0
        sta ev_k
        jsr ev_place
        bcs @none
        lda y1                  ; the blank: after the second sprite's last row and before its rows 14-20
        clc
        adc col_tall,x
        bcs @none
        sta pl
        lda y1
        clc
        adc #34
        bcs @none
        sta ph
        lda #1
        sta ev_k
        jsr ev_place
        bcs @none
        lda y2_new
        sta col_y2,x
        lda col_bit,x
        eor #$ff
        and new_st
        sta new_st
@none:  rts
.endproc

; the lists made for the next frame, sorted by line, become this frame's (too late for it if the top interrupt has been)
.proc dyn_install
        ldx #1                  ; insertion sort: each entry goes before those with later lines
@next:  cpx new_n
        bcs @sorted
        lda nl,x
        sta ev_l
        lda nt,x
        sta ev_k
        lda nm,x
        sta pl
        txa
        tay
@back:  dey
        bmi @put
        lda nl,y
        cmp ev_l
        bcc @put
        sta nl + 1,y
        lda nt,y
        sta nt + 1,y
        lda nm,y
        sta nm + 1,y
        jmp @back
@put:   iny
        lda ev_l
        sta nl,y
        lda ev_k
        sta nt,y
        lda pl
        sta nm,y
        inx
        jmp @next
@sorted:
        php
        sei
        lda top_done
        beq @fresh
        lda #0                  ; this frame's lines are mostly gone: none of the new ones
        sta new_n
@fresh: ldx #0
@copy:  cpx new_n
        bcs @end
        lda nl,x
        sta dyn_line,x
        lda nt,x
        sta dyn_type,x
        lda nm,x
        sta dyn_mask,x
        inx
        bne @copy
@end:   lda #$ff
        sta dyn_line,x
        lda #0
        sta dyn_i
        lda new_st
        sta st_mask
        plp
        rts
.endproc

; the next interrupt is the earlier of the next of these and the fixed one at pend_line (which it remembers)
; A = its vector's low byte, X = the high, Y = its line
arm_next:
        sta pend_lo
        stx pend_hi
        sty pend_line
arm_choose:
@look:  ldx dyn_i
        lda dyn_line,x
        cmp pend_line
        bcs @fixed              ; the fixed one first (and the list's end, $ff)
        sec
        sbc $d012
        bcc @now                ; its line has passed (a fixed one was busy then): now
        cmp #2
        bcs @arm
@now:   lda evmask              ; (this may be in the middle of a fixed interrupt's work)
        pha
        jsr dyn_event
        pla
        sta evmask
        jmp @look
@arm:   asl $d019               ; (first: acknowledged after the line was set, its interrupt was lost if that line had
        lda dyn_line,x          ; come meanwhile, and nothing came until it did again a frame later)
        sta $d012
        lda #<irq_dyn
        sta $fffe
        lda #>irq_dyn
        sta $ffff
        rts
@fixed: lda pend_line
        sec
        sbc $d012
        beq @late
        bcs @on
@late:  asl $d019
        ldx $d012               ; (one of ours ran into its line, which pick should prevent): as soon as can be
        inx
        stx $d012
        jmp @vec
@on:    asl $d019
        lda pend_line
        sta $d012
@vec:   lda pend_lo
        sta $fffe
        lda pend_hi
        sta $ffff
        rts

; the second sprites of the columns in evmask: Y and picture
second_body:
        .repeat 6, I
        lsr evmask
        bcc :+
        lda col_y2 + I
        sta $d005 + 2 * I
        lda low_ptr + I
        sta SCREEN_A + $3fa + I
        sta SCREEN_B + $3fa + I
        :
        .endrepeat
        rts

; those columns blanked
blank_body:
        lda #SPR_BLANK
        .repeat 6, I
        lsr evmask
        bcc :+
        sta SCREEN_A + $3fa + I
        sta SCREEN_B + $3fa + I
        :
        .endrepeat
        rts

; while the first sprites show their rows 14-20: the second ones' Y and pictures (the fixed interrupt)
.proc sprites_second
        lda st_mask
        sta evmask
        jmp second_body
.endproc

; after row 10 of the second sprites: nothing more
.proc sprites_blank
        lda st_mask
        sta evmask
        jmp blank_body
.endproc

; an interrupt of the dynamic list (see arm_choose)
.proc dyn_event
        ldx dyn_i
        lda dyn_mask,x
        sta evmask
        lda dyn_type,x
        inc dyn_i
        cmp #1
        bcs blank_body          ; (kind 1)
        jmp second_body
.endproc
