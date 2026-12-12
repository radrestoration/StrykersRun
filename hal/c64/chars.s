; The characters: three sets (zones of the screen: rows 0-12, 13-17, 18-24), each shared by both screens.
; Codes below static_count are fixed (blank, plain mountain, plain ground). The rest are made as scenery scrolls in,
; counted by how many screen cells use them, and reused when none does.
;   chars_reset     empty the sets, load the fixed characters
;   intern          glyph (8 bytes) in zone `zone` -> A = its code
;   release         code A in zone `zone` is used by one cell fewer

.segment "ZEROPAGE"
glyph:  .res 8
zone:   .res 1
chp:    .res 2
hash:   .res 1
code:   .res 1
tp:     .res 2

.segment "TABLES"
; three pages each, a page a zone
heads:  .res 768        ; by hash: first code in the chain, 0 none (code 0 is blank and never chained)
links:  .res 768        ; by code: next in the chain
refh:   .res 768        ; by code: bit 7 in a chain; bits 0-6 the count's high byte
khash:  .res 768        ; by code: its hash

.segment "LOWBSS"
refl:   .res 768        ; by code: cells using it (low byte)

glyph_lo:  .res 256
glyph_hi:  .res 256     ; of code * 8
.segment "BSS"
rover:     .res 3       ; where the next search for a free code starts
overflow:  .res 1       ; set when a set had no free code

.segment "RODATA"
charset_hi: .byte $e0, $e8, $f0

.segment "CODE"

; X = zone's page offset of a table: point tp at table + zone * 256
.macro TABLE name
        lda #<name
        sta tp
        lda zone
        clc
        adc #>name
        sta tp + 1
.endmacro

.proc chars_reset
        ldx #0
@tab:   txa
        asl
        asl
        asl
        sta glyph_lo,x
        txa
        lsr
        lsr
        lsr
        lsr
        lsr
        sta glyph_hi,x
        lda #0
        .repeat 3, Z
        sta heads + 256 * Z,x
        sta links + 256 * Z,x
        sta refl + 256 * Z,x
        sta refh + 256 * Z,x
        .endrepeat
        inx
        bne @tab
        sta overflow
        lda #2
        sta zone
@zone:  ldx zone
        lda static_count,x
        sta rover,x
        lda static_lo,x
        sta @src + 1
        lda static_hi,x
        sta @src + 2
        lda #0
        sta code
@char:  ldy #0
        ldx #0
@copy:
@src:   lda $ffff,x
        sta glyph,y
        inx
        iny
        cpy #8
        bne @copy
        txa
        clc
        adc @src + 1
        sta @src + 1
        bcc :+
        inc @src + 2
:       jsr store_glyph
        lda code
        beq @next       ; blank is not chained
        jsr make_hash
        jsr chain_in
@next:  inc code
        ldx zone
        lda code
        cmp static_count,x
        bne @char
        dec zone
        bpl @zone
        rts
.endproc

.proc make_hash
        lda glyph
        .repeat 7, I
        asl
        adc glyph + 1 + I
        .endrepeat
        sta hash
        rts
.endproc

; chp = the bytes of `code` in `zone`
.macro POINT
        ldx code
        lda glyph_lo,x
        sta chp
        lda glyph_hi,x
        ldx zone
        clc
        adc charset_hi,x
        sta chp + 1
.endmacro

.proc store_glyph
        POINT
        ldy #7
@put:   lda glyph,y
        sta (chp),y
        dey
        bpl @put
        rts
.endproc

; put `code` at the head of the chain for `hash`
.proc chain_in
        TABLE heads
        ldy hash
        lda (tp),y
        pha
        lda code
        sta (tp),y
        TABLE links
        ldy code
        pla
        sta (tp),y
        TABLE khash
        lda hash
        sta (tp),y
        TABLE refh
        lda (tp),y
        ora #$80
        sta (tp),y
        rts
.endproc

; take `code` out of the chain it is in
.proc chain_out
        TABLE khash
        ldy code
        lda (tp),y
        tay
        TABLE heads
        lda (tp),y
        cmp code
        bne @walk
        tya             ; it is the head: head = its link
        pha
        TABLE links
        ldy code
        lda (tp),y
        tax
        TABLE heads
        pla
        tay
        txa
        sta (tp),y
        rts
@walk:  tax             ; X = the one before
        TABLE links
@step:  txa
        tay
        lda (tp),y
        cmp code
        beq @found
        tax
        bne @step
        rts
@found: ldy code
        lda (tp),y
        pha
        txa
        tay
        pla
        sta (tp),y
        rts
.endproc

.proc intern
        lda glyph
        .repeat 7, I
        ora glyph + 1 + I
        .endrepeat
        bne @something
        rts             ; blank: code 0
@something:
        jsr make_hash
        TABLE heads
        ldy hash
        lda (tp),y
        beq make
        sta code
        TABLE links
chain:  POINT
        ldy #7
@cmp:   lda (chp),y
        cmp glyph,y
        bne @no
        dey
        bpl @cmp
        jmp use
@no:    ldy code
        lda (tp),y
        sta code
        bne chain
make:   ; the next code nobody uses, from where the last search ended
        ldx zone
        lda refl_page,x
        sta @lo + 2
        lda refh_page,x
        sta @hi + 2
        ldy rover,x
        lda #0
        sta code        ; counts the codes looked at
@scan:  iny
        tya
        cmp static_count,x      ; (wrapping to 0 lands here too)
        bcc @skip
@lo:    lda refl,y
        bne @skip
@hi:    lda refh,y
        and #$7f
        beq @free
@skip:  dec code
        bne @scan
        lda #1          ; every code is on screen: a blank cell, and say so
        sta overflow
        lda #0
        rts
@free:  tya
        sta rover,x
        sta code
        TABLE refh
        ldy code
        lda (tp),y
        bpl @fresh
        jsr chain_out
@fresh: jsr store_glyph
        jsr chain_in
use:    TABLE refl
        ldy code
        lda (tp),y
        clc
        adc #1
        sta (tp),y
        bne @done       ; (TABLE changes the carry)
        TABLE refh
        lda (tp),y
        clc
        adc #1
        sta (tp),y
@done:  lda code
        rts
.endproc

.proc release
        tay
        beq @done       ; blank
        ldx zone
        cmp static_count,x
        bcc @done
        TABLE refl
        lda (tp),y
        sec
        sbc #1
        sta (tp),y
        bcs @done
        TABLE refh
        lda (tp),y
        sec
        sbc #1
        sta (tp),y
@done:  rts
.endproc

.segment "RODATA"
refl_page: .byte >refl, >(refl + 256), >(refl + 512)
refh_page: .byte >refh, >(refh + 256), >(refh + 512)
