; The title screen: an overlay (file "T0"), loaded between games over the scenery's section buffer. The original's pages,
; words, lettering and places: the menu (with the credits scrolling under it), the high score table in turn with it,
; the instructions, name entry for a high score, and Martin Galway's two tunes.
;
;   title_main     run it all until a game is asked for. In: `score`, the last game's
;
; A multicolour bitmap at $e000 (over the character sets and the column builder's high tables, all remade
; afterwards): a BBC byte column is half a character, two pixels of its four-pixel byte.
; (The music is at the end of the file.)

BITMAP     = $e000
SCROLL_ROW = 21                 ; the original's
SCROLL_AT  = BITMAP + SCROLL_ROW * 320
NAME_ROW   = 13
NAME_COL   = 12
NAME_LEN   = 18
RANKS      = 8
K_NONE     = $ff
K_RET      = $fe
K_DEL      = $fd
K_ESC      = $fc                ; RUN/STOP, to leave the game rules (Redux)
.if GP_OPTIONS
K_STOP     = K_ESC
.else
K_STOP     = $ff
.endif
T_ONE      = 1                  ; the font's numbers: digits are their own
T_SPACE    = $25
T_DOT      = $27

.segment "TITLEADDR"
        .word BITMAP_LOAD
BITMAP_LOAD = SECTION_BUF

.segment "ZEROPAGE"
t_src:   .res 2
t_dst:   .res 2
t_tune:  .res 2
name_at: .res 2

.segment "TITLEBSS"
t_row:     .res 1
t_col:     .res 1               ; BBC byte column, 0-79
t_codes:   .res 1               ; pixel code of the left pixels * 4, + the right's
t_cell:    .res 1               ; the cell's own colour (code 3), or 0
t_glyph:   .res 6
t_part:    .res 1
t_count:   .res 1
t_index:   .res 1
t_loop:    .res 1
dc_n:      .res 1               ; define controls: the prompt
dc_key:    .res 1               ; the key chosen
dc_off:    .res 1               ; where in the key names
.if GP_OPTIONS
rbuf:      .res 9               ; one setting's value as a page: row, column, style, cell, four letters, end
credit_state: .res 1            ; 0 the copyright shows, 1 who made Redux, 2 the port
credit_t:  .res 1               ; frames it has shown
credit_seen: .res 1
credit_phase: .res 1           ; steps (two frames each) since the line came in
credit_line: .res 1
wipe:      .res 1               ; letters drawn with this many of their columns wiped from the left (0 whole)
.endif
t_x:       .res 1
frames:    .res 1               ; counted by the interrupt
seen:      .res 1
quarter:   .res 1               ; every fourth frame the credits move, and a page's time runs
page:      .res 1               ; 0 the menu, 1 the table
page_time: .res 1
held:      .res 1               ; the key down last time
rank:      .res 1
name_len:  .res 1
scroll_at: .res 2
scroll_n:  .res 1               ; which of the letter's three byte columns comes next
scroll_in: .res 8
scroll_glyph: .res 6

.segment "TITLE"

; ---------------------------------------------------------------- drawing

; the letter A at (t_row, t_col) in (t_codes, t_cell); then three columns on
.proc plot
        jsr glyph_of
        ldx #5
@copy:  lda (t_src),y
        sta t_glyph,x
        dey
        dex
        bpl @copy
        .if ::GP_OPTIONS
        lda wipe                ; (Redux's credit line: the letter wiped left inside its cell)
        beq @whole
        ldy #0
:       tya
        clc
        adc wipe
        cmp #6
        bcs @blank
        tax
        lda t_glyph,x
        jmp @put_col
@blank: lda #0
@put_col:
        sta t_glyph,y
        iny
        cpy #6
        bne :-
@whole:
        .endif
        lda #0
        sta t_part
column: ; t_dst = BITMAP + row * 320 + (col / 2) * 8
        lda t_col
        and #$fe
        asl                     ; (col / 2) * 8 = (col & ~1) * 4, up to 312
        sta t_dst
        lda #0
        rol
        asl t_dst
        rol
        sta t_dst + 1
        lda t_row               ; + row * 64
        lsr
        ror t_count
        lsr
        ror t_count
        sta t_index             ; row * 64: high byte
        lda t_count
        and #$c0
        clc
        adc t_dst
        sta t_dst
        lda t_index
        adc t_dst + 1
        adc t_row               ; + row * 256
        adc #>BITMAP
        sta t_dst + 1
        ldy #0
row:    ldx t_part
        lda #0
        lsr t_glyph,x           ; bit 0 the top row
        bcc :+
        lda t_codes
        and #$0c
:       lsr t_glyph + 1,x
        bcc :+
        sta t_index
        lda t_codes
        and #$03
        ora t_index
:       sta t_index
        lda t_col
        lsr
        bcs @right
        lda t_index             ; the left half of the byte
        asl
        asl
        asl
        asl
        sta t_index
        lda (t_dst),y
        and #$0f
        jmp @put
@right: lda (t_dst),y
        and #$f0
@put:   ora t_index
        sta (t_dst),y
        iny
        cpy #8
        bne row
        lda t_cell
        beq @no_colour
        jsr colour_cell
@no_colour:
        inc t_col
        inc t_part
        inc t_part
        lda t_part
        cmp #6
        beq :+
        jmp column
:       rts
.endproc

; t_src + Y = the last byte of letter A in the font
.proc glyph_of
        sta t_src
        lda #0
        sta t_src + 1
        lda t_src
        asl
        rol t_src + 1
        adc t_src               ; * 3
        bcc :+
        inc t_src + 1
:       asl                     ; * 6
        rol t_src + 1
        clc
        adc #<title_font
        sta t_src
        lda t_src + 1
        adc #>title_font
        sta t_src + 1
        ldy #5
        rts
.endproc

.proc colour_cell
        ldx t_row
        lda t_col
        lsr
        clc
        adc row40_lo,x
        sta @at + 1
        lda row40_hi,x
        adc #>$d800
        sta @at + 2
        lda t_cell
@at:    sta $d800
        rts
.endproc

row40_lo:
        .repeat 25, R
        .byte <(R * 40)
        .endrepeat
row40_hi:
        .repeat 25, R
        .byte >(R * 40)
        .endrepeat

; A/X = a page: lines of row, column, codes, colour, letters, $fe (another line) or $ff
.proc draw_page
        sta fetch + 1
        stx fetch + 2
line:   jsr next_byte
        sta t_row
        jsr next_byte
        sta t_col
        jsr next_byte
        sta t_codes
        jsr next_byte
        sta t_cell
@letter:
        jsr next_byte
        cmp #$fe
        beq line
        bcs @done
        jsr plot
        jmp @letter
@done:  rts
next_byte:
fetch:   lda $ffff
        inc fetch + 1
        bne :+
        inc fetch + 2
:       rts
.endproc

; rows 0-19, which the pages change (the credits and the line under them stay)
.proc clear_top
        lda #>BITMAP
        sta @page + 2
        ldx #0
        ldy #20 * 320 / 256
        lda #0
@page:  sta BITMAP,x
        inx
        bne @page
        inc @page + 2
        dey
        bne @page
        ldx #0
@colour:
        sta $d800,x
        sta $d800 + 200,x
        sta $d800 + 400,x
        sta $d800 + 600,x
        inx
        cpx #200
        bne @colour
        rts
.endproc

.proc title_screen_on
        lda #$0b
        sta $d011
        lda #0
        sta $d015
        sta $d020
        sta $d021
        tax
@all:   .repeat 31, I           ; 8000 bytes, and no further: the processor's vectors are at the top
        sta BITMAP + 256 * I,x
        .endrepeat
        inx
        bne @all
        ldx #$3f
@rest:  sta BITMAP + $1f00,x
        dex
        bpl @rest
        inx
@cells: lda #$13                ; code 1 white, code 2 cyan
        sta SCREEN_A,x
        sta SCREEN_A + 250,x
        sta SCREEN_A + 500,x
        sta SCREEN_A + 750,x
        lda #0
        sta $d800,x
        sta $d800 + 250,x
        sta $d800 + 500,x
        sta $d800 + 750,x
        inx
        cpx #250
        bne @cells
        lda #$08                ; the screen at $c000, the bitmap at $e000
        sta $d018
        lda #$d8                ; multicolour, 40 columns
        sta $d016
        lda #$3b                ; bitmap
        sta $d011
        rts
.endproc

; the menu
.proc draw_menu
        .if ::GP_OPTIONS
        jsr credit_reset
        .endif
        jsr clear_top
        .if ::GP_OPTIONS
        lda #<title_page_redux
        ldx #>title_page_redux
        .else
        lda #<title_page
        ldx #>title_page
        .endif
        jsr draw_page
        .if ::GP_OPTIONS
        lda #<menu_rules
        ldx #>menu_rules
        jsr draw_page
        .endif
        lda music_off
        beq :+
        lda #music_row
        sta t_row
        lda #music_column
        sta t_col
        lda #music_style
        sta t_codes
        lda #music_cell
        sta t_cell
        jsr say_on
:       lda sound_off
        beq :+
        lda #sound_row
        sta t_row
        lda #sound_column
        sta t_col
        lda #sound_style
        sta t_codes
        lda #sound_cell
        sta t_cell
        jsr say_on
:       rts
say_on: lda #$18                ; "ON " over "OFF"
        jsr plot
        lda #$17
        jsr plot
        ; the third letter's place cleared
        lda #T_SPACE
        jmp plot
.endproc

; the table: six figures, two dots, the name; every other row from row 1
.proc draw_table
        jsr clear_top
        lda #0
        sta rank
@rank:  lda rank
        asl
        clc
        adc #1
        sta t_row
        lda #2
        sta t_col
        lda #$0a                ; cyan
        sta t_codes
        lda #0
        sta t_cell
        jsr six_of_rank         ; X = rank * 6
        lda #6
        sta t_loop
@digit: lda hs_scores,x
        stx t_x
        jsr plot
        ldx t_x
        inx
        dec t_loop
        bne @digit
        lda #T_DOT
        jsr plot
        lda #T_DOT
        jsr plot
        lda #$0f                ; red
        sta t_codes
        lda #2
        sta t_cell
        jsr name_of_rank
        lda #0
        sta name_len
@name:  ldy name_len
        lda (name_at),y
        jsr plot
        inc name_len
        lda name_len
        cmp #NAME_LEN
        bne @name
        inc rank
        lda rank
        cmp #RANKS
        bne @rank
        rts
.endproc

.proc six_of_rank
        lda rank
        asl
        adc rank
        asl
        tax
        rts
.endproc

.proc name_of_rank              ; name_at = hs_names + rank * 18
        lda rank
        asl
        asl
        asl
        adc rank
        asl
        clc
        adc #<hs_names
        sta name_at
        lda #>hs_names
        adc #0
        sta name_at + 1
        rts
.endproc

; ---------------------------------------------------------------- the credits

.proc scroll_start
        lda #<scroll_text
        sta scroll_at
        lda #>scroll_text
        sta scroll_at + 1
        lda #0
        sta scroll_n
        rts
.endproc

; on by one BBC byte column (half a character)
.proc scroll
        lda scroll_n
        bne have_column
        lda scroll_at           ; the next letter
        sta fetch + 1
        lda scroll_at + 1
        sta fetch + 2
fetch:   lda $ffff
        jsr glyph_of
@copy:  lda (t_src),y
        sta scroll_glyph,y
        dey
        bpl @copy
        inc scroll_at
        bne :+
        inc scroll_at + 1
:       lda scroll_at
        cmp #<scroll_end
        lda scroll_at + 1
        sbc #>scroll_end
        bcc have_column
        lda #<scroll_text
        sta scroll_at
        lda #>scroll_text
        sta scroll_at + 1
have_column:  lda scroll_n            ; its two font columns, cyan
        asl
        tax
        ldy #0
@row:   lda #0
        lsr scroll_glyph,x
        bcc :+
        lda #$08
:       lsr scroll_glyph + 1,x
        bcc :+
        ora #$02
:       sta scroll_in,y
        iny
        cpy #8
        bne @row
        inc scroll_n
        lda scroll_n
        cmp #3
        bne :+
        lda #0
        sta scroll_n
:       ; each cell takes its own right half and its neighbour's left
        lda #<SCROLL_AT
        sta t_dst
        lda #>SCROLL_AT
        sta t_dst + 1
        ldx #39
@cell:  .repeat 8, I
        ldy #I + 8
        lda (t_dst),y
        lsr
        lsr
        lsr
        lsr
        sta t_index
        ldy #I
        lda (t_dst),y
        asl
        asl
        asl
        asl
        ora t_index
        sta (t_dst),y
        .endrepeat
        lda t_dst
        clc
        adc #8
        sta t_dst
        bcc :+
        inc t_dst + 1
:       dex
        beq @last
        jmp @cell
@last:  ldy #7
@end:   lda (t_dst),y
        asl
        asl
        asl
        asl
        ora scroll_in,y
        sta (t_dst),y
        dey
        bpl @end
        rts
.endproc

; ---------------------------------------------------------------- keys

; -> A: a letter's number, K_RET (RETURN, or fire in port 2), K_DEL or K_NONE
.proc key_down
        lda #$ff
        sta $dc00
        lda #0
        sta $dc02               ; port A in: joystick 2
        lda $dc00
        ldx #$ff
        stx $dc02
        ldx #0
        stx $dc03
        and #$10
        bne @keys
        lda #K_RET
        rts
@keys:  lda #$fe
        sta t_count
@column:
        lda t_count
        sta $dc00
        lda $dc01
        ldy #8
@bit:   lsr
        bcs @next
        pha
        lda key_letters,x
        cmp #K_NONE
        beq :+
        sta t_index
        pla
        lda t_index
        rts
:       pla
@next:  inx
        dey
        bne @bit
        sec
        rol t_count
        cpx #64
        bne @column
        lda #K_NONE
        rts
.endproc

; the keyboard's 64, column by column ($dc00 bit 0 first), as the font's letters
key_letters:
        .byte K_DEL, K_RET, $ff, $ff, $ff, $ff, $ff, $ff        ; DEL RETURN
        .byte 3, 32, 10, 4, 35, 28, 14, $ff                     ; 3 W A 4 Z S E
        .byte 5, 27, 13, 6, 12, 15, 29, 33                      ; 5 R D 6 C F T X
        .byte 7, 34, 16, 8, 11, 17, 30, 31                      ; 7 Y G 8 B H U V
        .byte 9, 18, 19, 0, 22, 20, 24, 23                      ; 9 I J 0 M K O N
        .byte $ff, 25, 21, $28, T_DOT, $2f, $2b, $31            ; P L - . : @ ,
        .byte $ff, $ff, $2e, $ff, $ff, $24, $29, $32            ; ; = up /
        .byte 1, $ff, $ff, 2, T_SPACE, $ff, 26, K_STOP          ; 1 2 SPACE Q RUN/STOP

; a key newly pressed, or K_NONE
.proc key_new
        jsr key_down
        cmp held
        beq @same
        sta held
        rts
@same:  lda #K_NONE
        rts
.endproc

; ---------------------------------------------------------------- the pages

.proc title_irq
        pha
        txa
        pha
        tya
        pha
        asl $d019
        inc frames
        jsr music_frame
        pla
        tay
        pla
        tax
        pla
        rti
.endproc

; the next frame; the credits move every fourth. Carry set on those
.proc next_frame
        lda frames
:       cmp frames
        beq :-
        inc quarter
        lda quarter
        and #3
        bne @not
        jsr scroll
        sec
        rts
@not:   clc
        rts
.endproc

.proc wait_key
:       jsr next_frame
        jsr key_new
        cmp #K_NONE
        beq :-
        rts
.endproc

.proc title_main
        lda hs_ready
        cmp #$a5
        beq @known
        ldx #47
:       lda default_scores,x
        sta hs_scores,x
        dex
        bpl :-
        ldx #0
:       lda default_names,x
        sta hs_names,x
        inx
        cpx #RANKS * NAME_LEN
        bne :-
        lda #$a5
        sta hs_ready
@known: sei
        lda #0
        sta $d01a
        sta music_playing
        jsr title_screen_on
        jsr scroll_start
        jsr key_down            ; what is already held does not count
        sta held
        lda #<title_irq
        sta $fffe
        lda #>title_irq
        sta $ffff
        lda #250
        sta $d012
        asl $d019
        lda #1
        sta $d01a
        cli
        jsr find_rank
        bcs :+
        jsr enter_name
        jsr music_title
        jmp table
:       jsr music_title
menu:   jsr draw_menu
        lda #0
        sta page
        lda #$7f
        sta page_time
        bne run
table:  jsr draw_table
        lda #1
        sta page
        lda #$50
        sta page_time
run:    jsr next_frame
        .if ::GP_OPTIONS
        php
        jsr credit_tick
        plp
        .endif
        bcc @keys
        dec page_time
        bpl @keys
        lda page
        beq table
        jmp menu
@keys:  jsr key_new
        .if ::GP_OPTIONS
        cmp #K_NONE             ; Redux: any key leaves the high score table for the menu
        beq @nokey
        ldx page
        beq @menu_key
        jmp menu
@menu_key:
        cmp #6
        bne @nokey
        jsr rules
        jmp menu
@nokey:
        .endif
        cmp #K_RET
        beq go
        cmp #T_ONE
        beq go
        cmp #2
        beq define
        cmp #3
        beq help
        cmp #4
        beq music
        cmp #5
        beq sounds
        jmp run
help:   jsr clear_top
        lda #<help_page1
        ldx #>help_page1
        jsr draw_page
        jsr wait_key
        jsr clear_top
        lda #<help_page2
        ldx #>help_page2
        jsr draw_page
        jsr wait_key
        jsr clear_top
        lda #<help_page3
        ldx #>help_page3
        jsr draw_page
        jsr wait_key
        jmp menu
define: jsr define_controls
        jmp menu
music:  lda music_off
        eor #1
        sta music_off
        jsr music_title         ; (or silence)
        jmp menu
sounds: lda sound_off
        eor #1
        sta sound_off
        jmp menu
go:     .if ::GP_OPTIONS
        jsr rules_apply
        .endif
        sei
        lda #0
        sta $d01a
        sta music_playing
        asl $d019
        cli
        jsr sound_reset
        lda #$0b
        sta $d011
        rts
.endproc

; carry clear if `score` has a place in the table: rank is it
.proc find_rank
        lda #0
        sta rank
@rank:  jsr six_of_rank
        ldy #0
@digit: lda hs_scores,x
        cmp score,y
        bcc @here               ; the table's is less
        bne @next
        inx
        iny
        cpy #6
        bcc @digit
@next:  inc rank
        lda rank
        cmp #RANKS
        bcc @rank
        rts                     ; (carry set)
@here:  clc
        rts
.endproc

.proc enter_name
        ; those below move down one
        lda rank
        cmp #RANKS - 1
        beq @put
        jsr six_of_rank
        stx t_loop
        ldx #(RANKS - 1) * 6 - 1
@down:  lda hs_scores,x
        sta hs_scores + 6,x
        cpx t_loop
        beq @names
        dex
        bpl @down
@names: ldx #(RANKS - 1) * NAME_LEN
        lda rank
        asl
        asl
        asl
        adc rank
        asl
        sta t_loop
@name:  dex
        lda hs_names,x
        sta hs_names + NAME_LEN,x
        cpx t_loop
        bne @name
@put:   jsr six_of_rank
        ldy #0
@score: lda score,y
        sta hs_scores,x
        inx
        iny
        cpy #6
        bne @score
        lda #0
        sta score               ; (entered: not to be asked for again)
        sta score + 1
        sta score + 2
        sta score + 3
        sta score + 4
        sta score + 5
        jsr name_of_rank
        ldy #NAME_LEN - 1
        lda #T_SPACE
@wipe:  sta (name_at),y
        dey
        bpl @wipe
        jsr music_scores
        jsr clear_top
        lda #<well_done_page
        ldx #>well_done_page
        jsr draw_page
        lda #0
        sta name_len
type:   jsr wait_key
        cmp #K_RET
        beq done
        cmp #K_DEL
        beq @delete
        ldy name_len
        cpy #NAME_LEN
        bcs type
        sta (name_at),y
        pha
        jsr place_letter
        pla
        jsr plot
        inc name_len
        jmp type
@delete:
        lda name_len
        beq type
        dec name_len
        ldy name_len
        lda #T_SPACE
        sta (name_at),y
        jsr place_letter
        lda #T_SPACE
        jsr plot
        jmp type
done:   rts
place_letter: lda #NAME_ROW
        sta t_row
        lda name_len
        asl
        adc name_len
        adc #NAME_COL
        sta t_col
        lda #$0f                ; magenta
        sta t_codes
        lda #4
        sta t_cell
        rts
.endproc

.include "music.s"

.if GP_OPTIONS
; ---------------------------------------------------------------- Redux's game rules (decisions 46, 50, 52, 55)
; keys 1-8 step each setting (opt_* in redux.s, kept for the session); RUN/STOP or RETURN to go back

; setting t_loop's value as a page in rbuf: four letters at column 51 of its row, in its colours
.proc rules_value
        ldx t_loop
        txa
        asl
        clc
        adc #3
        sta rbuf
        lda #51
        sta rbuf + 1
        lda rules_codes,x
        sta rbuf + 2
        lda rules_cells,x
        sta rbuf + 3
        lda #T_SPACE
        sta rbuf + 4
        sta rbuf + 5
        sta rbuf + 6
        lda opt_lives,x         ; the choice
        cpx #0
        beq @lives
        cpx #3
        beq @hits
        clc
        adc rules_first,x       ; four letters from the text table, 4 * (where the setting's start + the choice)
        asl
        asl
        tay
@copy:  ldx #0
:       lda rules_text,y
        sta rbuf + 4,x
        iny
        inx
        cpx #4
        bne :-
        beq @end
@lives: cmp #10
        bne @digit
        ldy #21 * 4             ; INF
        bne @copy
@hits:  tax
        lda hits_digit,x
@digit: sta rbuf + 7
@end:   lda #$ff
        sta rbuf + 8
        rts
.endproc

.proc rules
        jsr clear_top
        lda #<rules_page
        ldx #>rules_page
        jsr draw_page
@show:  ldx #0
@each:  stx t_loop
        jsr rules_value
        lda #<rbuf
        ldx #>rbuf
        jsr draw_page
        ldx t_loop
        inx
        cpx #8
        bne @each
@key:   jsr next_frame
        jsr key_new
        cmp #K_NONE
        beq @key
        cmp #K_RET
        beq @out
        cmp #K_ESC
        beq @out
        cmp #1
        bcc @key
        cmp #9
        bcs @key
        tax
        dex                     ; the setting
        inc opt_lives,x
        lda opt_lives,x
        cmp rules_limit,x
        bcc @show
        lda rules_min,x
        sta opt_lives,x
        bcs @show
@out:   rts
.endproc

; a game is to start: what the choices come to
.proc rules_apply
        lda opt_lives
        sta start_lives
        ldx opt_respawn
        lda respawn_cols,x
        sta respawn_columns
        lda opt_timer
        sta timer_mode
        ldx opt_limit
        lda limit_hi,x
        sta timer_limit
        lda limit_lo,x
        sta timer_limit + 1
        ldx opt_hits
        lda hits_unit,x
        sta shield_unit
        asl
        sta shield_unit2
        ldx opt_recharge
        lda recharge_passes,x
        sta shield_recharge
        ldx opt_run_time
        lda drain_lo,x
        sta run_drain
        lda drain_hi,x
        sta run_drain + 1
        ldx opt_run_charge
        lda drain_lo,x
        sta run_charge
        lda drain_hi,x
        sta run_charge + 1
        rts
.endproc

; the credit line, row 24 (the copyright; every five seconds who made Redux)
.proc credit_clear
        ldx #0
        lda #0
:       sta BITMAP + 24 * 320,x
        inx
        bne :-
:       sta BITMAP + 24 * 320 + 256,x
        inx
        cpx #64
        bne :-
        rts
.endproc

.proc credit_reset
        lda #0
        sta credit_state
        sta credit_t
        sta credit_phase
        sta wipe
        jmp credit_clear
.endproc

; each frame the menu or the table shows: a line stays five seconds (124 steps of two frames), then is wiped out a column
; at a time to the left inside each letter's cell (six steps), and the other is wiped in the same way (six)
.proc credit_tick
        lda frames
        cmp credit_seen
        beq @done
        sta credit_seen
        inc credit_t
        lda credit_t
        cmp #2
        bcc @done
        lda #0
        sta credit_t
        inc credit_phase
        lda credit_phase
        cmp #125
        bcc @done
        ldx credit_state        ; the line that is going out
        cmp #131
        bcs @in
        sec
        sbc #124                ; wiped 1-6 columns
        jmp @draw
@in:    ldx credit_state        ; the next, coming in
        inx
        cpx #3
        bcc :+
        ldx #0
:
        lda #136
        sec
        sbc credit_phase        ; 5 down to 0
@draw:  sta wipe
        stx credit_line
        jsr credit_clear
        ldy credit_line
        lda credit_hi,y
        tax
        lda credit_lo,y
        jsr draw_page
        lda #0
        sta wipe
        lda credit_phase
        cmp #136
        bcc @done
        ldx credit_state
        inx
        cpx #3
        bcc :+
        ldx #0
:       stx credit_state
        lda #0
        sta credit_phase
@done:  rts
.endproc

credit_lo: .byte <credit_one, <credit_two, <credit_three
credit_hi: .byte >credit_one, >credit_two, >credit_three
.endif

; ---------------------------------------------------------------- define controls (the original's "2 DEFINE CONTROLS")
; a prompt for each key in turn; the key pressed is the game's from then on (keymap), its name shown after the label.
; RUN/STOP leaves, with what has been set kept

KEY_STOP = 63

; -> A: a key down, column * 8 + row of the matrix (the joystick is not looked at), or K_NONE
.proc key_raw
        lda #$ff
        sta $dc02
        lda #0
        sta $dc03
        lda #$fe
        sta t_count
        ldx #0
@column:
        lda t_count
        sta $dc00
        lda $dc01
        ldy #8
@bit:   lsr
        bcc @found
        inx
        dey
        bne @bit
        sec
        rol t_count
        cpx #64
        bne @column
        lda #K_NONE
        rts
@found: txa
        rts
.endproc

; A = a key: its name after the prompt dc_n's label: the letter it is, or the name of one that has none
.proc show_key
        sta dc_key
        ldy dc_n
        lda dc_codes,y
        sta t_codes
        lda dc_cells,y
        sta t_cell
        tya
        asl
        clc
        adc #3
        sta t_row
        lda #42
        sta t_col
        ldx #KEY_NAMED - 1
@find:  lda key_name_keys,x
        cmp dc_key
        beq @name
        dex
        bpl @find
        ldx dc_key
        lda key_letters,x
        cmp #K_NONE
        bne @one
        lda #T_DOT              ; (no name for it)
@one:   jmp plot
@name:  lda key_name_at,x
        sta dc_off
@letter:
        ldy dc_off
        lda key_names,y
        cmp #$ff
        beq @done
        inc dc_off
        jsr plot
        jmp @letter
@done:  rts
.endproc

.proc define_controls
        jsr clear_top
        lda #<dc_head
        ldx #>dc_head
        jsr draw_page
        lda #0
        sta dc_n
@prompt:
        ldy dc_n
        lda dc_hi,y
        tax
        lda dc_lo,y
        jsr draw_page
@release:
        jsr next_frame
        jsr key_raw
        cmp #K_NONE
        bne @release
@press: jsr next_frame
        jsr key_raw
        cmp #K_NONE
        beq @press
        cmp #KEY_STOP
        beq @out
        pha
        ldy dc_n
        ldx dc_slot,y
        pla
        sta keymap,x
        jsr show_key
        inc dc_n
        lda dc_n
        cmp #DC_COUNT
        bne @prompt
@out:   jsr next_frame          ; (the last key let go before the menu looks for one)
        jsr key_raw
        cmp #K_NONE
        bne @out
        rts
.endproc

