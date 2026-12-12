; What the BBC writes in its own lettering: the number of lives at the top left during play, and at the end of a game
; "MISSION COMPLETED / CODE VICTORY" (if the headquarters was reached) and "GAME OVER / SCORE". The letters are the
; game's own (6 by 8 pixels, black), at the original's places.
;
;   lives_init     once, after copy_sprites
;   lives_picture  the main loop: keep the digit's sprite as `lives` is
;   end_game       the main loop, when `ending` is set (1: game over, 2: the headquarters first). Returns with the
;                  world to be started again

LIVES_SPRITE = SPRITES + PLAYER_BLOCKS * 64     ; a block after the player's, under the I/O area
LIVES_PTR    = SPRITE_PTR + PLAYER_BLOCKS
        .assert LIVES_SPRITE + 64 <= $e000, error, "the lives digit runs into the characters"
TEXT_CHARS   = $e000        ; the first character set, remade by the next view_draw
ZERO_AT      = $6c          ; the offset of "0" in the font
SPACE_AT     = $60

.segment "BSS"
ending:      .res 1
hs_ready:    .res 1         ; $a5 once the high score table has been set up
hs_scores:   .res 48        ; eight, six figures each
hs_names:    .res 144       ; eight, 18 letters each
music_off:   .res 1
sound_off:   .res 1
lives_shown: .res 1
g_hi:        .res 8         ; a letter's rows: its left 8 pixels (hires: the font's doubled)
g_lo:        .res 8         ; and the right 4, in bits 7-4
text_next:   .res 1         ; the first unused character
text_x:      .res 1         ; pixels into the line
letters:     .res 1
cells:       .res 1

.segment "ZEROPAGE"
text_ptr: .res 2
chr_ptr:  .res 2

.segment "RODATA"
pair_mask: .byte $c0, $30, $0c, $03, $c0, $30
; column and row of each line, its length, its letters (offsets into the font)
mission_line: .byte 7, 2, 17, $2a,$18,$48,$48,$18,$36,$30,$60,$06,$36,$2a,$3c,$24,$12,$4e,$12,$0c
code_line:    .byte 11, 9, 12, $06,$36,$0c,$12,$60,$54,$18,$06,$4e,$36,$42,$5a
over_line:    .byte 13, 4, 9, $66,$00,$2a,$12,$60,$36,$54,$12,$42
score_line:   .byte 11, 14, 6, $48,$06,$36,$42,$12,$60

.segment "CODE"

; A = a letter's offset in the font: its rows into g_hi and g_lo
.proc glyph_rows
        clc
        adc #<font
        sta @col + 1
        lda #>font
        adc #0
        sta @col + 2
        ldx #7
        lda #0
@clear: sta g_hi,x
        sta g_lo,x
        dex
        bpl @clear
        ldy #5                  ; its six columns
@each:
@col:   lda $ffff,y             ; bit 0 the top row
        sta chr_ptr
        ldx #0
@row:   lsr chr_ptr
        bcc @not
        cpy #4
        bcs @right
        lda g_hi,x
        ora pair_mask,y
        sta g_hi,x
        bcc @not                ; (carry still clear: y < 4)
@right: lda g_lo,x
        ora pair_mask,y
        sta g_lo,x
@not:   inx
        cpx #8
        bne @row
        dey
        bpl @each
        rts
.endproc

.proc lives_init
        lda #$ff
        sta lives_shown
        ldx #63
@zero:  lda #0
        jsr poke_sprite
        dex
        bpl @zero
        rts
.endproc

; LIVES_SPRITE + X = A. The I/O area is out of the way only for the moment of the store
.proc poke_sprite
        php
        sei
        ldy #$34
        sty $01
        sta LIVES_SPRITE,x
        ldy #$35
        sty $01
        plp
        rts
.endproc

.proc lives_picture
        lda lives
        bpl :+
        lda #0                  ; game over: it stays at nought
:       cmp lives_shown
        beq @done
        sta lives_shown
        asl                     ; times 6
        sta cells
        asl
        adc cells
        adc #ZERO_AT
        jsr glyph_rows
        ldx #3 * 13             ; sprite byte: the digit goes in the last 8 rows
        ldy #0                  ; row
@row:   tya
        pha
        lda g_hi,y
        and #$aa                ; multicolour: the sprite's own colour
        jsr poke_sprite
        inx
        pla
        pha
        tay
        lda g_lo,y
        and #$aa
        jsr poke_sprite
        inx
        inx
        pla
        tay
        iny
        cpy #8
        bne @row
@done:  rts
.endproc

; one letter, its offset in A, at text_x pixels into the line whose characters start at text_ptr
.proc put_letter
        jsr glyph_rows
        lda text_x              ; the character it starts in, times 8
        and #$f8
        clc
        adc text_ptr
        sta chr_ptr
        lda text_ptr + 1
        adc #0
        sta chr_ptr + 1
        ldx #0
@row:   txa
        tay
        lda text_x
        and #4
        bne @half
        lda g_hi,x
        ora (chr_ptr),y
        sta (chr_ptr),y
        tya
        ora #8
        tay
        lda g_lo,x
        ora (chr_ptr),y
        sta (chr_ptr),y
        jmp @next
@half:  lda g_hi,x
        lsr
        lsr
        lsr
        lsr
        ora (chr_ptr),y
        sta (chr_ptr),y
        lda g_lo,x
        lsr
        lsr
        lsr
        lsr
        sta cells
        lda g_hi,x
        asl
        asl
        asl
        asl
        ora cells
        pha
        tya
        ora #8
        tay
        pla
        ora (chr_ptr),y
        sta (chr_ptr),y
@next:  inx
        cpx #8
        bne @row
        lda text_x
        clc
        adc #12
        sta text_x
        rts
.endproc

; A/X = a line (above). Y = letters of the score to follow it
.proc put_line
        sta @get + 1
        stx @get + 2
        tya
        pha
        ; the line's place, and characters enough for it
        ldx #2
        jsr @byte
        sta letters
        pla
        pha
        clc
        adc letters             ; all its letters, the score's too
        sta cells
        asl
        adc cells               ; times 3, over 2: 12 pixels each, plus the 4 it starts in
        lsr
        clc
        adc #1
        sta cells
        lda text_next
        sta text_ptr
        lda #0
        .repeat 3
        asl text_ptr
        rol
        .endrepeat
        clc
        adc #>TEXT_CHARS
        sta text_ptr + 1
        ; the screen: row * 40 + column
        ldx #1
        jsr @byte
        tay
        ldx #0
        jsr @byte
        clc
@down:  dey
        bmi @there
        adc #40
        bcc @down
        inc @cell + 2
        clc
        bcc @down
@there: sta @cell + 1
        ldx #0
@name:  txa
        clc
        adc text_next
@cell:  sta SCREEN_A,x
        inx
        cpx cells
        bne @name
        lda @cell + 2           ; (as it was, for the next line)
        lda #>SCREEN_A
        sta @cell + 2
        lda text_next
        clc
        adc cells
        sta text_next
        ; the letters
        lda #4
        sta text_x
        ldx #3
@letter:
        txa
        pha
        jsr @byte
        jsr put_letter
        pla
        tax
        inx
        dec letters
        bne @letter
        pla                     ; the score's digits, if this line has them
        beq @done
        ldx #0
@digit: txa
        pha
        lda score,x
        asl
        sta cells
        asl
        adc cells
        adc #ZERO_AT
        jsr put_letter
        pla
        tax
        inx
        cpx #6
        bne @digit
@done:  rts
@byte:
@get:   lda $ffff,x
        rts
.endproc

; a clear sky, black ink, no sprites
.proc text_clear
        lda #$0b
        sta $d011
        lda #0
        sta $d015
        ldx #0
@screen:
        lda #0
        sta SCREEN_A,x
        sta SCREEN_A + 250,x
        sta SCREEN_A + 500,x
        sta SCREEN_A + 750,x
        sta $d800,x
        sta $d800 + 250,x
        sta $d800 + 500,x
        sta $d800 + 750,x
        inx
        cpx #250
        bne @screen
        ldx #0
        txa
@chars: sta TEXT_CHARS,x
        sta TEXT_CHARS + $100,x
        sta TEXT_CHARS + $200,x
        sta TEXT_CHARS + $300,x
        inx
        bne @chars
        lda #1                  ; character 0 stays blank
        sta text_next
        rts
.endproc

.proc text_show
        lda #$08                ; screen A, the first character set
        sta $d018
        lda #$c8                ; 40 columns, one colour a pixel
        sta $d016
        lda sky_col
        sta $d021
        lda #0
        sta $d020
        lda #$1b
        sta $d011
        rts
.endproc

; wait for fire or RETURN: not before a second has gone, and not one already held
.proc wait_for_go
        lda rate
        sta cells
@frame: lda #250
:       cmp $d012
        beq :-
:       cmp $d012
        bne :-
        jsr read_input
        lda cells
        beq @ready
        dec cells
        bne @frame
@held:  lda keys                ; let go first
        and #K_FIRE | K_ENTER
        bne @frame
        inc letters             ; (non-zero from here: released)
        bne @frame
@ready: lda letters
        beq @held
        lda keys
        and #K_FIRE | K_ENTER
        beq @frame
        rts
.endproc

; the title screen, from its file; back when a game is asked for, the column builder's tables made again
.proc show_title
        lda #$0b
        sta $d011
        sei
        lda #0
        sta $d01a
        sta $d015
        asl $d019
        cli
        jsr load_title
        jsr title_main
        jmp column_init
.endproc

.proc end_game
        inc busy
        sei                     ; no raster interrupts while the words are up
        lda #0
        sta $d01a
        asl $d019
        sta want
        cli
        jsr sound_reset
        lda ending
        cmp #2
        bne @over
        jsr text_clear
        lda #<mission_line
        ldx #>mission_line
        ldy #0
        jsr put_line
        lda #<code_line
        ldx #>code_line
        ldy #0
        jsr put_line
        jsr text_show
        lda #0
        sta letters
        jsr wait_for_go
@over:  jsr text_clear
        lda #<over_line
        ldx #>over_line
        ldy #0
        jsr put_line
        lda #<score_line
        ldx #>score_line
        ldy #6
        jsr put_line
        jsr text_show
        lda #0
        sta letters
        jsr wait_for_go
        ; the title screen, which takes the score; then a new game
        jsr show_title
        jsr movers_reset
        jsr player_reset
        jsr lives_picture
        lda #0
        sta ending
        sta teleport            ; (a test-aid key pressed meanwhile is forgotten)
        sta keys
        sta view
        sta view + 1
        jsr sprite_init
        jsr redraw
        lda #0
        sta busy
        sei
        lda #<irq_bottom
        sta $fffe
        lda #>irq_bottom
        sta $ffff
        lda #250
        sta $d012
        asl $d019
        lda #1
        sta $d01a
        cli
        rts
.endproc
