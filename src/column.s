; Build one character column of the world from the packed scenery (tools/pack.py). Knows no hardware.
;
;   column_init     once: make the tables, point the layer cursors at the start
;   build_column    in:  colx (word), the world character column (two BBC byte columns), 0 .. WORLD_CHARS - 1
;                   out: pixbuf, 200 bytes top down (8 a character); colbuf, 25 cell colours (0-7)
;
; Layers as the BBC draws them: clouds, mountains, scenery two, scenery one, then the ground. Columns may be asked
; for in any order; the cursors walk from where they were (cheap for the next column either way).

.segment "ZEROPAGE"
colx:   .res 2
left:   .res 2          ; colx * 2: the BBC column of the left half
rec:    .res 2          ; the placement record being looked at
lstart: .res 2          ; the layer's first record
dptr:   .res 2
sptr:   .res 2
cptr:   .res 2
tmp:    .res 2
local:  .res 1
pic:    .res 1
flip:   .res 1
mode:   .res 1          ; 0 whole strip, 1 its right half to our left, 2 its left half to our right
strip:  .res 1
count:  .res 1
depth:  .res 1
val:    .res 1
cell:   .res 1
ncell:  .res 1
layer:  .res 1
half:   .res 1
hmask:  .res 1
gtype:  .res 1
last:   .res 1

; The work tables, made by column_init. The platform's linker script puts the three segments where it has room
.segment "PIXELS"
pixbuf: .res 256
.segment "HITABLES"     ; page aligned
keep:   .res 256        ; the pixels of the byte that are code 0, as pairs of 1 bits
xform:  .res 256 * 6    ; plain, to the left half, to the right half; then the same of the mirrored byte
.segment "TABLES"       ; page aligned
istok:  .res 256
tokl:   .res 256
tokr:   .res 256
colbuf: .res 25
cursor_lo: .res 3
cursor_hi: .res 3

XF_PLAIN = xform
XF_SHL   = xform + 256
XF_SHR   = xform + 512

.segment "RODATA"
layer_lo: .byte <place_clouds, <place_two, <place_one
layer_hi: .byte >place_clouds, >place_two, >place_one

.segment "CODE"

.proc column_init
        ldx #0
@tables:
        txa
        sta XF_PLAIN,x
        asl
        asl
        asl
        asl
        sta XF_SHL,x
        txa
        lsr
        lsr
        lsr
        lsr
        sta XF_SHR,x
        ; mirrored: the four pixel pairs in the other order
        stx tmp
        lda #0
        sta val
        ldy #4
@pair:  lsr tmp
        php
        lsr tmp
        rol val         ; high bit of the pair
        plp
        rol val         ; low bit
        dey
        bne @pair
        lda val
        sta xform + 768,x
        asl
        asl
        asl
        asl
        sta xform + 1024,x
        lda val
        lsr
        lsr
        lsr
        lsr
        sta xform + 1280,x
        ; keep: 11 where the pair is 00
        txa
        lsr
        ora XF_PLAIN,x
        and #$55
        sta tmp
        asl
        ora tmp
        eor #$ff
        sta keep,x
        lda #0
        sta istok,x
        inx
        bne @tables
        ldy #0
@pairs: ldx pair_code,y
        lda #1
        sta istok,x
        lda pair_left,y
        sta tokl,x
        lda pair_right,y
        sta tokr,x
        iny
        cpy #NPAIRS
        bne @pairs
        ldx #2
@cursors:
        lda layer_lo,x
        sta cursor_lo,x
        lda layer_hi,x
        sta cursor_hi,x
        dex
        bpl @cursors
        rts
.endproc

.proc build_column
        lda colx
        asl
        sta left
        lda colx + 1
        rol
        sta left + 1
        ldx #24
        lda #0
@clear: .repeat 8, I
        sta pixbuf + 25 * I,x
        .endrepeat
        dex
        bpl @clear
        ldx #24
        lda #1
@white: sta colbuf,x
        dex
        bpl @white
        lda #0
        jsr draw_layer
        jsr draw_mountain
        lda #1
        jsr draw_layer
        lda #2
        jsr draw_layer
        jmp draw_ground
.endproc

; ---- the mountains: six strips round and round, nothing under them but sky
.proc draw_mountain
        ; colx mod 6: 256 is 4 more than a multiple of 6
        lda colx + 1
        asl
        asl
        sta tmp         ; colx is under 4096, so this fits
        lda colx
@big:   cmp #6
        bcc @low
        sbc #6
        jmp @big
@low:   clc
        adc tmp
@mod:   cmp #6
        bcc @got
        sbc #6
        jmp @mod
@got:   tax
        lda mountain_lo,x
        sta src + 1
        lda mountain_hi,x
        sta src + 2
        ldy #MHEIGHT - 1
src:    lda $ffff,y
        sta pixbuf + MTOP,y
        dey
        cpy #$ff
        bne src
        txa             ; X * MCHGT
        ldy #MCHGT
        lda #0
        stx tmp
@mul:   clc
        adc tmp
        dey
        bne @mul
        tax
        ldy #0
@col:   lda mountain_colour,x
        cmp #8
        beq @none
        sta colbuf + MCTOP,y
@none:  inx
        iny
        cpy #MCHGT
        bne @col
        rts
.endproc

; ---- one layer of placements; A = 0 clouds, 1 scenery two, 2 scenery one
.proc draw_layer
        sta layer
        tax
        lda cursor_lo,x
        sta rec
        lda cursor_hi,x
        sta rec + 1
        lda layer_lo,x
        sta lstart
        lda layer_hi,x
        sta lstart + 1
back:   lda rec
        cmp lstart
        bne @earlier
        lda rec + 1
        cmp lstart + 1
        beq forward
@earlier:
        lda rec
        sec
        sbc #4
        sta rec
        bcs @nb
        dec rec + 1
@nb:    jsr past_end    ; carry set: that record ends at or before our column
        bcc back
        jsr next_rec
forward:
        ldy #1
        lda (rec),y
        cmp #$ff
        beq found
        jsr past_end
        bcc found
        jsr next_rec
        jmp forward
found:  ldx layer
        lda rec
        sta cursor_lo,x
        lda rec + 1
        sta cursor_hi,x
each:   ; local = left - origin; done when the origin is right of our two columns
        ldy #0
        lda left
        sec
        sbc (rec),y
        sta local
        iny
        lda left + 1
        sbc (rec),y
        beq @inside     ; 0 .. 255 columns in
        cmp #$ff
        bne done
        lda local       ; negative: only -1 reaches our right half
        cmp #$ff
        bne done
@inside:
        ldy #1          ; the end-of-list record
        lda (rec),y
        cmp #$ff
        beq done
        jsr past_end
        bcs @skip
        jsr draw_piece
@skip:  jsr next_rec
        jmp each
done:   rts
.endproc

.proc next_rec
        lda rec
        clc
        adc #4
        sta rec
        bcc :+
        inc rec + 1
:       rts
.endproc

; carry set if the record's strips end at or before column `left`
.proc past_end
        ldy #2
        lda (rec),y
        tax
        lda pic_ncc,x
        asl
        ldy #0
        clc
        adc (rec),y
        sta tmp
        iny
        lda (rec),y
        adc #0
        sta tmp + 1
        bcs no          ; the end-of-list record
        lda left + 1
        cmp tmp + 1
        bne @done
        lda left
        cmp tmp
@done:  rts
no:     clc
        rts
.endproc

.proc draw_piece
        ldy #2
        lda (rec),y
        sta pic
        iny
        lda (rec),y
        sta flip
        lda local
        cmp #$ff
        beq right_only
        lsr
        bcs odd
        sta strip       ; on a strip boundary: the whole strip
        lda #0
        sta mode
        jmp draw_strip
odd:    sta strip       ; (local - 1) / 2: its right half is our left
        lda #1
        sta mode
        jsr draw_strip
        inc strip
        ldx pic
        lda strip
        cmp pic_ncc,x
        bcs done
        bcc second
right_only:
        lda #0
        sta strip
second: lda #2
        sta mode
        jmp draw_strip
done:   rts
.endproc

.proc draw_strip
        ldx pic
        lda pic_strips_lo,x
        sta sptr
        lda pic_strips_hi,x
        sta sptr + 1
        lda strip
        ldy flip
        beq @index
        lda pic_ncc,x   ; mirrored: strips from the other end
        clc
        sbc strip
@index: asl
        asl
        tay
        lda (sptr),y
        sta fetch + 1
        iny
        lda (sptr),y
        sta fetch + 2
        iny
        lda (sptr),y
        sta cptr
        iny
        lda (sptr),y
        sta cptr + 1
        lda flip        ; the transform: mode, plus 3 if mirrored
        beq @plain
        lda #3
@plain: clc
        adc mode
        adc #>xform
        sta transform + 2
        lda pic_height,x
        sta count
        ldy pic_top,x
        lda #0
        sta depth
next:   lda depth
        beq fetch
        dec depth
        pla
        jmp expand
fetch:  lda $ffff
        inc fetch + 1
        bne expand
        inc fetch + 2
expand: tax
        lda istok,x
        beq literal
        lda tokr,x
        pha
        inc depth
        lda tokl,x
        jmp expand
literal:
transform:
        lda xform,x
        beq skip        ; nothing there
        tax
        sta val
        lda pixbuf,y
        and keep,x
        ora val
        sta pixbuf,y
skip:   iny
        dec count
        bne next
        ; the colour cells: bytes of count * 16 + colour
        ldx pic
        lda pic_ctop,x
        sta cell
        lda pic_chgt,x
        sta ncell
        ldy #0
run:    lda (cptr),y
        iny
        sta val
        lsr
        lsr
        lsr
        lsr
        sta count
        lda val
        and #15
        ldx cell
one:    cmp #8
        beq @none
        sta colbuf,x
@none:  inx
        dec ncell
        dec count
        bne one
        stx cell
        lda ncell
        bne run
        rts
.endproc

; ---- the ground, a half at a time (BBC rows: y = 199 - screen row)
.proc draw_ground
        lda #0
        sta half
        lda #$f0
        sta hmask
next:   lda left
        clc
        adc half
        sta gtype               ; the type is two bits of ground_type, four to a byte
        lsr
        lsr
        tax
        lda gtype
        and #3
        tay
        lda ground_type,x
        beq @got                ; (also the common case: type 0)
:       dey
        bmi @got
        lsr
        lsr
        jmp :-
@got:   and #3
        sta gtype
        lda pixbuf + 190    ; a bridge: no ground
        and hmask
        beq :+
        jmp done
:       lda #20
        sta last
        lda pixbuf + 178    ; a runway: rows 0-19, no edge
        and hmask
        bne texture
        ldx gtype
        lda ground_keep,x
        jsr to_half
        sta val             ; the pixels of our half that stay
        lda hmask
        eor #$ff
        ora val
        and pixbuf + 176
        sta pixbuf + 176
        ldx gtype
        lda ground_top,x
        jsr to_half
        eor pixbuf + 176
        sta pixbuf + 176
        ldx gtype
        lda ground_bottom,x
        jsr to_half
        sta val
        lda hmask
        eor #$ff
        and pixbuf + 177
        ora val
        sta pixbuf + 177
        lda #GROUND_RED
        sta colbuf + 22
        lda #22
        sta last
texture:
        ldx gtype
        lda #0
        cpx #0
        beq @base
@mul:   clc
        adc #22
        dex
        bne @mul
@base:  tax
        ldy #199
@row:   lda ground_texture,x
        stx tmp
        jsr to_half
        sta val
        lda hmask
        eor #$ff
        and pixbuf,y
        ora val
        sta pixbuf,y
        ldx tmp
        inx
        dey
        dec last
        bne @row
        lda #GROUND_RED
        sta colbuf + 23
        sta colbuf + 24
done:   lda #$0f
        sta hmask
        inc half
        lda half
        cmp #2
        beq out
        jmp next
out:    rts

; A: a half byte in the high nibble -> in our half
to_half:
        ldx half
        beq @left
        tax
        lda XF_SHR,x
@left:  rts
.endproc
