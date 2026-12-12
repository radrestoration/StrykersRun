; The scrolling display: two screens (and their colour copies). The one not shown is made from the shown one moved a
; character along, with the new edge column built and interned, before it is needed.
;   view_draw       the whole view at char column `front_c` into screen `front`, from nothing
;   prepare         A = 1 (right) or 2 (left): make the back screen
;   discard         forget a prepared back screen
;   swap            show the prepared one (the interrupt takes it up: `want`)
;   release_stale   after the interrupt took it: let go of the column that left

SCREEN_A = $c000
SCREEN_B = $c400

.segment "ZEROPAGE"
front_c: .res 2         ; the world character column at the left of the shown screen
tmpc:    .res 2
scol:    .res 1         ; screen column being filled
srow:    .res 1
scrp:    .res 2
colp:    .res 2
from:    .res 2
to:      .res 2

.segment "BSS"
front:     .res 1       ; 0 / 1: which screen is shown
prepared:  .res 1       ; 0 none, 1 made for a step right, 2 for a step left
making:    .res 1
stale:     .res 1       ; 0 none, else the direction last swapped in
; per row, how many cells differ from the row's usual content (blank; white, or red on the ground rows):
; a row with none, on both screens, need not be moved
chars_n:   .res 50      ; screen A's 25, then B's
cols_n:    .res 50
ram_n:     .res 25      ; the same for colour RAM
leaving:   .res 1
srcx:      .res 1
dstx:      .res 1
src_n:     .res 1
dst_n:     .res 1
cram_x:    .res 1
cram_row:  .res 1
cram_page: .res 1
dsty:      .res 1
codes:     .res 25      ; the characters of the column about to be placed, interned (they hold a use each)
pc_screen: .res 1
pend_dir:  .res 1       ; 0, or the direction a column has been made ahead for (in codes), while the screens were busy
pend_col:  .res 2       ; ... and which world column


.segment "TABLES"
        .align 256
colmat_a:  .res 1024
colmat_b:  .res 1024

.segment "RODATA"
screen_hi: .byte >SCREEN_A, >SCREEN_B
colmat_hi: .byte >colmat_a, >colmat_b
row_lo:
        .repeat 25, R
        .byte <(40 * R)
        .endrepeat
row_hi:
        .repeat 25, R
        .byte >(40 * R)
        .endrepeat
row_zone:
        .repeat 25, R
        .byte (R >= ZONE1) + (R >= ZONE2)
        .endrepeat

default_colour:
        .repeat 22
        .byte 9
        .endrepeat
        .byte 10, 10, 10
screen_base: .byte 0, 25

.segment "CODE"

; make world column tmpc: its characters (interned) in `codes`, its colours in colbuf
.proc build_codes
        lda tmpc
        sta colx
        lda tmpc + 1
        sta colx + 1
        jsr build_column
        lda #0
        sta srow
@row:   ldy srow
        lda row_zone,y
        sta zone
        tya
        asl
        asl
        asl
        tax
        lda pixbuf,x
        .repeat 7, I
        ora pixbuf + 1 + I,x
        .endrepeat
        beq @blank
        .repeat 8, I
        lda pixbuf + I,x
        sta glyph + I
        .endrepeat
        jsr intern
@blank: ldy srow
        sta codes,y
        inc srow
        lda srow
        cmp #25
        beq :+
        jmp @row
:       rts
.endproc

; put `codes` and colbuf in column `scol` of screen X (0 / 1)
.proc place_codes
        stx pc_screen
        lda #HUD_ROWS           ; (Redux: row 0 is the HUD's, not scrolled)
        sta srow
@row:   ldx pc_screen
        ldy srow
        lda row_lo,y
        clc
        adc scol
        sta scrp
        sta colp
        lda row_hi,y
        adc #0
        pha
        adc screen_hi,x
        sta scrp + 1
        pla
        adc colmat_hi,x
        sta colp + 1
        stx dstx
        ldy screen_base,x
        sty dsty
        ldy #0
        ldx srow
        lda codes,x
        sta (scrp),y
        beq @counted
        lda dsty
        clc
        adc srow
        tax
        inc chars_n,x
@counted:
        ldx srow
        lda colbuf,x
        ora #8          ; multicolour
        sta (colp),y
        cmp default_colour,x
        beq @usual
        lda dsty
        clc
        adc srow
        tax
        inc cols_n,x
@usual:
        inc srow
        lda srow
        cmp #25
        beq :+
        jmp @row
:       rts
.endproc

; build world column tmpc and put it in column `scol` of screen X (0 / 1)
.proc put_column
        stx pc_screen
        jsr build_codes
        ldx pc_screen
        jmp place_codes
.endproc

; let go of the characters of a column made ahead
.proc drop_pending
        lda #0
        sta pend_dir
        sta srow
@row:   ldy srow
        lda row_zone,y
        sta zone
        lda codes,y
        jsr release
        inc srow
        lda srow
        cmp #25
        bne @row
        rts
.endproc

; A = 1 (right) or 2 (left): the column the step brings in, and where it goes
.proc set_target
        cmp #1
        bne @left
        lda #0
        sta leaving
        lda #39
        sta scol
        lda front_c
        clc
        adc #40
        sta tmpc
        lda front_c + 1
        adc #0
        sta tmpc + 1
        rts
@left:  lda #39
        sta leaving
        lda #0
        sta scol
        lda front_c
        sec
        sbc #1
        sta tmpc
        lda front_c + 1
        sbc #0
        sta tmpc + 1
        rts
.endproc

; the main loop's spare time (while the screen shown is the one to be rebuilt): make the next column ahead
.proc pre_column
        lda prepared
        cmp direction
        beq @done
        lda direction
        cmp pend_dir
        beq @done
        cmp #1
        bne @left
        lda front_c
        cmp #<(WORLD_CHARS - 40)
        lda front_c + 1
        sbc #>(WORLD_CHARS - 40)
        bcs @done
        bcc @go
@left:  lda front_c
        ora front_c + 1
        beq @done
@go:    lda pend_dir
        beq :+
        jsr drop_pending
:       lda direction
        pha
        jsr set_target
        jsr build_codes
        pla
        sta pend_dir
        lda tmpc
        sta pend_col
        lda tmpc + 1
        sta pend_col + 1
@done:  rts
.endproc

.proc view_draw
        jsr chars_reset
        ; the screen being drawn counts from nothing; the other one, and colour RAM, are unknown
        ldx #49
@unknown:
        lda #40
        sta chars_n,x
        sta cols_n,x
        dex
        bpl @unknown
        ldx #24
@ram:   sta ram_n,x
        dex
        bpl @ram
        ldy front
        ldx screen_base,y
        ldy #25
        lda #0
@zero:  sta chars_n,x
        sta cols_n,x
        inx
        dey
        bne @zero
        lda #0
        sta prepared
        sta stale
        sta pend_dir
        sta scol
@col:   lda front_c
        clc
        adc scol
        sta tmpc
        lda front_c + 1
        adc #0
        sta tmpc + 1
        ldx front
        jsr put_column
        inc scol
        lda scol
        cmp #40
        bne @col
        .if ::GP_HUD
        jmp hud_init
        .else
        rts
        .endif
.endproc

; ---- 39 bytes from `from` to `to`
.proc move_row
        ldy #0
        .repeat 39, I
        lda (from),y
        sta (to),y
        .if I < 38
        iny
        .endif
        .endrepeat
        rts
.endproc

; Rows LOW_ROWS on (mountains and ground) change at almost every step: they are always moved, together, which is
; half the cost a byte of a row at a time. One copy of each for the four ways round
LOW_ROWS = 13
.macro LOW_LEFT src, dst
        .local loop
        ldx #0
loop:   .repeat 25 - LOW_ROWS, R
        lda src + 40 * (LOW_ROWS + R) + 1,x
        sta dst + 40 * (LOW_ROWS + R),x
        .endrepeat
        inx
        cpx #39
        beq :+
        jmp loop
:       rts
.endmacro
.macro LOW_RIGHT src, dst
        .local loop
        ldx #38
loop:   .repeat 25 - LOW_ROWS, R
        lda src + 40 * (LOW_ROWS + R),x
        sta dst + 40 * (LOW_ROWS + R) + 1,x
        .endrepeat
        dex
        bmi :+
        jmp loop
:       rts
.endmacro
low_left_ab:  LOW_LEFT SCREEN_A, SCREEN_B
low_left_ba:  LOW_LEFT SCREEN_B, SCREEN_A
low_right_ab: LOW_RIGHT SCREEN_A, SCREEN_B
low_right_ba: LOW_RIGHT SCREEN_B, SCREEN_A

; from / to = the start of row srow in the buffers whose pages are A (from) and X (to)
.proc point_rows
        sta from + 1
        stx to + 1
        ldy srow
        lda row_lo,y
        sta from
        sta to
        lda row_hi,y
        pha
        clc
        adc from + 1
        sta from + 1
        pla
        clc
        adc to + 1
        sta to + 1
        rts
.endproc

; step past the leaving cell: the picture moves left (leaving column 0) or right (39). Rows start on multiples of 8,
; so adding 1 to a low byte never carries
.proc shift_pointers
        lda leaving
        bne @right
        inc from
        rts
@right: inc to
        rts
.endproc

; move every row that needs it from the shown screen to the other; `leaving` = the column that scrolls off
.proc move_screens
        ldx front
        lda screen_base,x
        sta srcx
        txa
        eor #1
        tax
        lda screen_base,x
        sta dstx
        lda #HUD_ROWS
        sta srow
row:    ; most rows above the mountains are clean sky on both screens: past those quickly
        ldy srow
        lda srcx
        clc
        adc srow
        tax
        lda cols_n,x
        bne @slow
        lda dstx
        clc
        adc srow
        tax
        lda cols_n,x
        bne @slow
        cpy #LOW_ROWS
        bcs @past
        lda chars_n,x
        bne @slow
        lda srcx
        clc
        adc srow
        tax
        lda chars_n,x
        bne @slow
@past:  jmp next
@slow:  lda srcx
        clc
        adc srow
        sta src_n
        lda dstx
        clc
        adc srow
        sta dst_n
        ; ---- characters (the upper rows; the others are moved below)
        lda srow
        cmp #LOW_ROWS
        bcs colours
        ldx src_n
        ldy dst_n
        lda chars_n,x
        ora chars_n,y
        bne chars
        sta chars_n,y
        beq colours
chars:  ldx front
        ldy screen_hi,x
        txa
        eor #1
        tax
        lda screen_hi,x
        tax
        tya
        jsr point_rows
        ldx src_n
        lda chars_n,x
        ldy leaving
        pha
        lda (from),y
        beq @blank
        pla
        sec
        sbc #1
        pha
@blank: pla
        ldx dst_n
        sta chars_n,x
        jsr shift_pointers
        jsr move_row
colours:
        ldx src_n
        ldy dst_n
        lda cols_n,x
        ora cols_n,y
        bne colour
        sta cols_n,y
        beq next
colour: ldx front
        ldy colmat_hi,x
        txa
        eor #1
        tax
        lda colmat_hi,x
        tax
        tya
        jsr point_rows
        ldx src_n
        lda cols_n,x
        ldx srow
        ldy leaving
        pha
        lda (from),y
        cmp default_colour,x
        beq @usual
        pla
        sec
        sbc #1
        pha
@usual: pla
        ldx dst_n
        sta cols_n,x
        jsr shift_pointers
        jsr move_row
next:   inc srow
        lda srow
        cmp #25
        beq :+
        jmp row
:
        lda leaving
        bne @right
        lda front
        bne @lba
        jmp low_left_ab
@lba:   jmp low_left_ba
@right: lda front
        bne @rba
        jmp low_right_ab
@rba:   jmp low_right_ba
.endproc

.proc prepare
        sta making
        jsr set_target
        lda pend_dir            ; made ahead, and still the right one?
        cmp making
        bne @make
        lda pend_col
        cmp tmpc
        bne @make
        lda pend_col + 1
        cmp tmpc + 1
        beq @have
@make:  lda pend_dir
        beq :+
        jsr drop_pending
:       jsr build_codes
@have:  lda #0
        sta pend_dir
        jsr move_screens
        lda front
        eor #1
        tax
        jsr place_codes
        lda making          ; last: from now the interrupt may show it
        sta prepared
        rts
.endproc

; ---- the colours of screen shown_screen to colour RAM (in the interrupt), only the rows that can differ.
; From the top down, each row written well ahead of the beam
.proc copy_colours
        ldx shown_screen
        lda screen_base,x
        sta cram_x
        lda colmat_hi,x
        sta cram_page
        lda #0
        sta cram_row
row:    lda cram_x
        clc
        adc cram_row
        tax
        ldy cram_row
        lda cols_n,x
        tax
        ora ram_n,y
        beq next
        txa
        sta ram_n,y
        lda row_lo,y
        sta cram_src + 1
        sta cram_dst + 1
        lda row_hi,y
        clc
        adc cram_page
        sta cram_src + 2
        lda row_hi,y
        clc
        adc #$d8
        sta cram_dst + 2
        ldx #39
cram_src:
        lda $ffff,x
cram_dst:
        sta $ffff,x
        dex
        bpl cram_src
next:   inc cram_row
        lda cram_row
        cmp #25
        bne row
        rts
.endproc

; let go of every cell of column A of screen X
.proc release_column
        sta scrp
        lda screen_hi,x
        sta scrp + 1
        lda #0
        sta srow
@row:   ldy srow
        lda row_zone,y
        sta zone
        ldy #0
        lda (scrp),y
        jsr release
        lda scrp
        clc
        adc #40
        sta scrp
        bcc :+
        inc scrp + 1
:       inc srow
        lda srow
        cmp #25
        bne @row
        rts
.endproc

; A = what had been prepared (the caller has already cleared `prepared`)
.proc discard
        cmp #0
        beq @done
        cmp #1
        beq @right
        lda #0
        beq @go
@right: lda #39
@go:    pha
        lda front
        eor #1
        tax
        pla
        jmp release_column
@done:  rts
.endproc

.proc swap
        lda prepared
        sta stale
        cmp #1
        bne @left
        inc front_c
        bne @show
        inc front_c + 1
        jmp @show
@left:  lda front_c
        bne :+
        dec front_c + 1
:       dec front_c
@show:  lda #0
        sta prepared
        lda front
        eor #1
        sta front
        rts
.endproc

; the screen no longer shown still holds the column that scrolled off: column 0 after a step right, 39 after left
.proc release_stale
        lda stale
        beq @done
        cmp #1
        beq @right
        lda #39
        bne @go
@right: lda #0
@go:    pha
        lda front
        eor #1
        tax
        pla
        jsr release_column
        lda #0
        sta stale
@done:  rts
.endproc
