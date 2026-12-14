; Loading a section of the scenery from disc, with the system's own disc routines. The game stops for it: the screen
; is blank, our interrupts are off and the KERNAL has the machine, then everything is put back.
;
;   section_check   carry set if the view is outside what the section in memory serves
;   ensure_section  load the view's section if it is
;   load_section    A = section: file "S0" .. "S3" from the drive the game came from

SETMSG = $ff90
SETLFS = $ffba
SETNAM = $ffbd
LOAD   = $ffd5
IOINIT = $ff84

.segment "BSS"
section:  .res 1            ; the one in memory, $ff none
device:   .res 1
saved_d01a: .res 1
diff:     .res 2
name_lo:  .res 1
name_hi:  .res 1
lerr:     .res 1
vector_save: .res 32       ; $0314-$0333 as the program found them
lmark:    .res 1

.segment "CODE"

; a section serves views from HYSTERESIS columns before it to HYSTERESIS past its end
.proc section_check
        ldx section
        cpx #SECTIONS
        bcs outside
        lda view
        clc
        adc #HYSTERESIS
        sta diff
        lda view + 1
        adc #0
        sec
        sbc section_high,x      ; section * SECTION_COLUMNS
        bcc outside             ; before it
        cmp #>(SECTION_COLUMNS + 2 * HYSTERESIS)
        bcc inside
        bne outside
        lda diff
        cmp #<(SECTION_COLUMNS + 2 * HYSTERESIS)
        bcs outside
inside: clc
        rts
outside:
        sec
        rts
.endproc

.proc ensure_section
        jsr section_check
        bcc done
        lda view + 1            ; view / SECTION_COLUMNS
        lsr
        lsr
        lsr
        cmp #SECTIONS
        bcc :+
        lda #SECTIONS - 1
:       jmp load_section
done:   rts
.endproc
        .assert SECTION_COLUMNS = 2048, error, "ensure_section and section_high assume 2048"

section_high:
        .repeat SECTIONS, K
        .byte K * 8
        .endrepeat

; the title screen's file (whatever section was there is gone)
.proc load_title
        .if ::REDUX
        lda #'R'                ; (Redux's own: it has the game rules screen)
        .else
        lda #'T'
        .endif
        sta name
        lda #'0'
        sta name + 1
        lda #$ff
        sta section
        jmp load_file
.endproc

.proc load_section
        sta section
        clc
        adc #'0'
        sta name + 1
        lda #'S'
        sta name
        jmp load_file
.endproc

; ---- the loading picture (tools/pack_loading.py): file P0 is loaded first, over the section buffer, unpacked into the
; video bank (over the character sets and the column builder's high tables, which `column_init` and the next
; `redraw` make again) and shown while the file that was asked for loads behind it
PIC_ROW0   = 5                          ; the cell row it starts at
PIC_AT     = $e000 + PIC_ROW0 * 320     ; its 6000 bytes unpacked here: bitmap, screen RAM, colour RAM
PIC_SCREEN = $c000 + PIC_ROW0 * 40
PIC_COLOUR = $d800 + PIC_ROW0 * 40

.segment "ZEROPAGE"
lz_src:   .res 2
lz_dst:   .res 2
lz_cp:    .res 2
lz_off:   .res 2
lz_n:     .res 1
lz_flags: .res 1

.segment "CODE"

; unpack the picture's LZ (see tools/pack_loading.py) from lz_src to lz_dst, 6000 bytes
.proc unlz
        ldy #0
        lda #1
        sta lz_flags
@token: lsr lz_flags
        bne @bit
        jsr @get
        sec
        ror
        sta lz_flags
@bit:   bcc @match
        jsr @get                ; a literal
        jsr @put
        jmp @next
@match: jsr @get                ; the distance's low byte
        sta lz_off
        jsr @get                ; its top 4 bits, and the length - 3
        pha
        lsr
        lsr
        lsr
        lsr
        sta lz_off + 1
        pla
        and #$0f
        clc
        adc #3
        sta lz_n
        lda lz_dst
        sec
        sbc lz_off
        sta lz_cp
        lda lz_dst + 1
        sbc lz_off + 1
        sta lz_cp + 1
@copy:  lda (lz_cp),y
        jsr @put
        inc lz_cp
        bne :+
        inc lz_cp + 1
:       dec lz_n
        bne @copy
@next:  lda lz_dst + 1
        cmp #>(PIC_AT + 6000)
        bne @token
        lda lz_dst
        cmp #<(PIC_AT + 6000)
        bne @token
        rts
@get:   lda (lz_src),y
        inc lz_src
        bne :+
        inc lz_src + 1
:       rts
@put:   sta (lz_dst),y
        inc lz_dst
        bne :+
        inc lz_dst + 1
:       rts
.endproc

; A = the byte, lz_dst = where, lz_off = how many (not 0)
.proc fill
        sta lz_n
        ldy #0
@l:     lda lz_n
        sta (lz_dst),y
        inc lz_dst
        bne :+
        inc lz_dst + 1
:       lda lz_off
        bne :+
        dec lz_off + 1
:       dec lz_off
        lda lz_off
        ora lz_off + 1
        bne @l
        rts
.endproc

; 600 bytes from lz_cp to lz_dst
.proc move600
        ldx #2
        ldy #0
:       lda (lz_cp),y
        sta (lz_dst),y
        iny
        bne :-
        inc lz_cp + 1
        inc lz_dst + 1
        dex
        bne :-
        ldy #0
:       lda (lz_cp),y
        sta (lz_dst),y
        iny
        cpy #88
        bne :-
        rts
.endproc

; the black round the picture: cells of the pixel pair 01 (the screen's high nibble) with colour 0
fill_table:
        .word $e000, PIC_ROW0 * 320
        .byte $55
        .word PIC_AT + 4800, (25 - PIC_ROW0 - 15) * 320
        .byte $55
        .word $c000, PIC_ROW0 * 40
        .byte 0
        .word PIC_SCREEN + 600, (25 - PIC_ROW0 - 15) * 40
        .byte 0
FILLS = 4

; the picture is in the section buffer: draw it and show it
.proc draw_picture
        lda #$35                ; all RAM (and the I/O): the picture goes under the KERNAL
        sta $01
        lda #<SECTION_BUF
        sta lz_src
        lda #>SECTION_BUF
        sta lz_src + 1
        lda #<PIC_AT
        sta lz_dst
        lda #>PIC_AT
        sta lz_dst + 1
        jsr unlz
        lda #<(PIC_AT + 4800)
        sta lz_cp
        lda #>(PIC_AT + 4800)
        sta lz_cp + 1
        lda #<PIC_SCREEN
        sta lz_dst
        lda #>PIC_SCREEN
        sta lz_dst + 1
        jsr move600
        lda #<(PIC_AT + 5400)
        sta lz_cp
        lda #>(PIC_AT + 5400)
        sta lz_cp + 1
        lda #<PIC_COLOUR
        sta lz_dst
        lda #>PIC_COLOUR
        sta lz_dst + 1
        jsr move600
        ldx #0
@fill:  lda fill_table,x
        sta lz_dst
        lda fill_table + 1,x
        sta lz_dst + 1
        lda fill_table + 2,x
        sta lz_off
        lda fill_table + 3,x
        sta lz_off + 1
        lda fill_table + 4,x
        jsr fill                ; (keeps X)
        txa
        clc
        adc #5
        tax
        cpx #5 * FILLS
        bne @fill
        lda $dd00
        and #$fc                ; the video bank
        sta $dd00
        lda #$08                ; screen at $c000, bitmap at $e000
        sta $d018
        lda #$18                ; multicolour, 40 columns
        sta $d016
        lda #3                  ; cyan: the sky
        sta $d021
        lda #0
        sta $d020
        lda #$3b
        sta $d011
        lda #$37
        sta $01
        lda $dc0f
        and #$7f                ; writing the clock, not its alarm
        sta $dc0f
        lda #0                  ; the time-of-day clock from zero (writing the tenths starts it); the picture stays up
        sta $dc0b               ; for HOLD_SECONDS at least, however quickly the file came
        sta $dc0a
        sta $dc09
        sta $dc08
        rts
.endproc

; the picture stays on the screen a few seconds, even if the file came at once (a cartridge's disc, a fast drive)
HOLD_SECONDS = 3

.proc hold_picture
        lda #8                  ; (should the clock not run: about eight seconds is the longest wait)
        sta lz_n
        ldy #0
        ldx #0
@wait:  lda $dc0a
        bne @done               ; a minute has gone
        lda $dc09
        cmp #HOLD_SECONDS
        bcs @done
        dex
        bne @wait
        dey
        bne @wait
        dec lz_n
        bne @wait
@done:  rts
.endproc

; X/Y = a two letter file name: carry set if it could not be read
.proc load_one
        stx name_lo
        sty name_hi
        lda #1
        ldx device
        ldy #1                  ; to the address in the file
        jsr SETLFS
        lda #2
        ldx name_lo
        ldy name_hi
        jsr SETNAM
        lda #0
        jmp LOAD
.endproc

; A = the KERNAL's error (4 file not found, 5 device not present, ...), X = the colour that says which load it was (red:
; the picture's file, yellow: the file asked for). The border shows the colour for a long moment, then flashes white as
; many times as the error's number, then goes on to try again: something to read off a real machine's screen.
.proc retry_wait
        sta lerr
        stx lmark
        stx $d020
        jsr pause
        lda lerr
        beq @done
@flash: lda #1
        sta $d020
        jsr pause
        lda lmark
        sta $d020
        jsr pause
        dec lerr
        bne @flash
@done:  jsr pause
        jsr pause
        rts
.endproc

.proc pause                     ; about a third of a second
        ldx #0
        ldy #0
:       dex
        bne :-
        dey
        bne :-
        rts
.endproc

.proc load_file
        php
        sei
        lda $d01a
        sta saved_d01a
        lda #0
        sta $d01a               ; no raster interrupts
        sta $d015
        sta $d418
        asl $d019
retry:  lda #$37                ; KERNAL, BASIC and I/O
        sta $01
        jsr IOINIT
        ldx #31                 ; (not RESTOR: that puts the standard vectors back, and with them the standard
:       lda vector_save,x       ; LOAD, which a cartridge with its own disc emulation has replaced)
        sta $0314,x
        dex
        bpl :-
        lda #0
        sta $d020
        jsr SETMSG              ; say nothing: there is no screen to say it on
        lda #$7f
        sta $dc0d               ; no timer interrupts: loading needs none
        sta $dd0d
        lda $dc0d
        lda $dd0d
        ldx #<picture_name      ; the picture first (and a screen to look at while the file loads)
        ldy #>picture_name
        jsr load_one
        bcc :+
        ldx #2                  ; red: it was the picture's file
        jsr retry_wait
        jmp retry
:       jsr draw_picture
again:  ldx #<name
        ldy #>name
        jsr load_one
        bcc loaded
        ldx #7                  ; yellow: the file asked for
        jsr retry_wait
        jmp again
loaded: jsr hold_picture
        sei
        lda #$35
        sta $01
        jsr sound_reset         ; (loading leaves the SID as it likes)
        jsr column_init         ; (the picture was drawn over its tables)
        lda #$7f
        sta $dc0d
        sta $dd0d
        lda $dc0d
        lda $dd0d
        lda $dd00
        and #$fc                ; the video bank again
        sta $dd00
        lda saved_d01a
        beq out                 ; (at the start the interrupts are not set up yet)
        lda #<irq_bottom
        sta $fffe
        lda #>irq_bottom
        sta $ffff
        lda #250
        sta $d012
        lda #$0b
        sta $d011
        asl $d019
        lda saved_d01a
        sta $d01a
out:    plp
        rts
.endproc
picture_name: .byte "P0"
name:   .byte "S0"
