; The original's two tunes (Martin Galway), played as its interrupt handlers play them: a step of the tune data every
; tenth of a second (title: four channels) or every 0.16 s (high score entry: two). Included by title.s.
;
; Pitches are the BBC's, by table. Its four channels are the SID's three voices:
;   voice 1   the BBC's channel 1 (envelope 1, or 5 - a falling note - in the middle part of the tune)
;   voice 2   channel 2 (envelope 3: with its vibrato)
;   voice 3   channel 3 (envelope 4: short notes), and channel 0, the drums: on a step with a drum the voice is noise
;             for two frames, then the note
; The envelopes are the nearest SID ones. In the high score tune voices 1 and 2 play the channel with its octave.
;
;   music_title / music_scores   start a tune (silence if music_off)
;   music_frame                  each frame

V1 = $d400
V2 = $d407
V3 = $d40e
M_PULSE = $40
M_NOISE = $80

.segment "TITLEBSS"
music_playing: .res 1           ; 0 nothing, 1 the title tune, 2 the high score tune
step_left:  .res 1              ; frames until the next step
step_len:   .res 1
env_one:    .res 1              ; channel 1's envelope now: 1 or 5
slide:      .res 1              ; its pitch, falling under envelope 5
vib_pitch:  .res 1
drum_left:  .res 1
after_drum: .res 1              ; the note voice 3 goes on to, 0 none
steps_left: .res 1              ; of the high score tune
m_voice:    .res 1              ; registers: 0, 7, 14
m_freq:     .res 2

.segment "TITLE"

.proc music_start               ; A = which
        sta @which + 1
        lda #0
        sta music_playing
        jsr sound_reset
        lda music_off
        bne @done
        lda #<title_tune
        ldx #>title_tune
        ldy @which + 1
        cpy #2
        bne :+
        lda #<score_tune
        ldx #>score_tune
:       sta t_tune
        stx t_tune + 1
        lda #1
        sta env_one
        sta step_left
        lda #192
        sta steps_left
        lda #0
        sta drum_left
        sta slide
        sta vib_pitch
        lda #$04                ; voice 1 a quarter pulse, the others square
        sta V1 + 3
        lda #$08
        sta V2 + 3
        sta V3 + 3
        ; a step: a tenth of a second, or 0.16 s
        ldx rate
        lda #5
        cpy #2
        bne :+
        lda #8
:       cpx #60
        bne :+
        clc
        adc #1
        cpy #2
        bne :+
        adc #1
:       sta step_len
@which: lda #0
        sta music_playing
@done:  rts
.endproc

.proc music_title
        lda #1
        jmp music_start
.endproc

.proc music_scores
        lda #2
        jmp music_start
.endproc

; m_freq = the SID's frequency for the BBC pitch A (0-239)
.proc freq_of
        ldx #4                  ; the table is the fifth octave: down by 4 - octave
@octave:
        cmp #48
        bcc @got
        sbc #48
        dex
        jmp @octave
@got:   tay
        lda pitch_lo,y
        sta m_freq
        lda pitch_hi,y
        sta m_freq + 1
        cpx #0
        beq @done
@down:  lsr m_freq + 1
        ror m_freq
        dex
        bne @down
@done:  rts
.endproc

; the voice at X: frequency for pitch A
.proc set_pitch
        stx m_voice
        jsr freq_of
        ldx m_voice
        lda m_freq
        sta V1,x
        lda m_freq + 1
        sta V1 + 1,x
        rts
.endproc

; X = voice, A = pitch, Y = envelope (0-4: below)
.proc note
        pha
        lda #M_PULSE
        sta V1 + 4,x            ; gate off
        lda env_ad,y
        sta V1 + 5,x
        lda env_sr,y
        sta V1 + 6,x
        pla
        jsr set_pitch
        lda #M_PULSE | 1
        sta V1 + 4,x
        rts
.endproc

E_ONE   = 0
E_THREE = 1
E_FOUR  = 2
E_FIVE  = 3
E_TEN   = 4
env_ad: .byte $08, $0a, $07, $0a, $09
env_sr: .byte $d6, $b6, $06, $06, $06

.proc silence                   ; X = voice
        lda #M_PULSE
        sta V1 + 4,x
        rts
.endproc

.proc music_frame
        lda music_playing
        bne :+
        rts
:       jsr between
        dec step_left
        beq step
        lda step_left
        cmp #1
        bne @done
        jmp make_ready
@done:  rts
step:   lda step_len
        sta step_left
        lda music_playing
        cmp #2
        bne :+
        jmp score_step
:       jmp title_step
.endproc

; the frame before a step: let go the voices that will start a new note, so that it starts cleanly
.proc make_ready
        lda music_playing
        cmp #2
        beq @all
        ldy #3
        lda (t_tune),y
        beq :+
        ldx #0
        jsr let_go
:       ldy #1
        lda (t_tune),y
        beq :+
        ldx #7
        jsr let_go
:       ldy #2
        lda (t_tune),y
        bne @three
        ldy #0
        lda (t_tune),y
        beq @done
@three: ldx #14
        jmp let_go
@all:   ldx #0
        jsr let_go
        ldx #7
        jsr let_go
        ldx #14
        jmp let_go
@done:  rts
let_go: lda #0
        sta V1 + 5,x
        sta V1 + 6,x
        jmp silence
.endproc

; each frame: the vibrato's half step, the falling note, the end of a drum
.proc between
        lda music_playing
        cmp #1
        bne drum
        lda step_len            ; half way through a step, voice 2's pitch comes back
        lsr
        cmp step_left
        bne @slide
        lda vib_pitch
        beq @slide
        ldx #7
        jsr set_pitch
@slide: lda env_one
        cmp #5
        bne drum
        lda slide
        cmp #7
        bcc drum
        sbc #6                  ; 3 a hundredth of a second
        sta slide
        ldx #0
        jsr set_pitch
drum:   lda drum_left
        beq @done
        dec drum_left
        bne @done
        lda after_drum
        beq @quiet
        ldx #14
        jsr set_pitch
        lda #M_PULSE | 1
        sta V3 + 4
        rts
@quiet: lda #M_NOISE
        sta V3 + 4
@done:  rts
.endproc

.proc title_step
        lda t_tune + 1          ; channel 1's envelope changes at whole pages into the tune
        sec
        sbc #>title_tune
        cmp #7
        bne :+
        lda #5
        sta env_one
        bne @env
:       cmp #9
        bne @env
        lda #1
        sta env_one
@env:   ; channel 1: voice 1
        ldy #3
        lda (t_tune),y
        beq two
        cmp #$ff
        bne :+
        lda #0
        sta slide
        ldx #0
        jsr silence
        jmp two
:       sta slide
        ldy #E_ONE
        ldx env_one
        cpx #5
        bne :+
        ldy #E_FIVE
:       ldx #0
        jsr note
two:    ldy #1
        lda (t_tune),y
        beq three
        cmp #$ff
        bne :+
        lda #0
        sta vib_pitch
        ldx #7
        jsr silence
        jmp three
:       sta vib_pitch
        ldx #7
        ldy #E_THREE
        jsr note
three:  lda vib_pitch           ; envelope 3: a quarter of a semitone down for the first half of each step
        beq @drum
        sec
        sbc #1
        ldx #7
        jsr set_pitch
@drum:  ldy #2
        lda (t_tune),y
        cmp #$ff
        bne :+
        lda #0
:       sta after_drum
        ldy #0
        lda (t_tune),y
        beq no_drum
        ; a drum: noise at its rate (4, 5, 6: higher to lower)
        sec
        sbc #4
        and #3
        tax
        lda #M_NOISE
        sta V3 + 4
        lda #$07
        sta V3 + 5
        lda #$06
        sta V3 + 6
        lda noise_lo,x
        sta V3
        lda noise_hi,x
        sta V3 + 1
        lda #M_NOISE | 1
        sta V3 + 4
        lda #2
        sta drum_left
        bne next
no_drum:
        ldy #2
        lda (t_tune),y
        beq next
        ldx #14
        cmp #$ff
        bne :+
        jsr silence
        jmp next
:       ldy #E_FOUR
        jsr note
next:   lda t_tune
        clc
        adc #4
        sta t_tune
        bcc @done
        inc t_tune + 1
        lda t_tune + 1
        cmp #>(title_tune + $e00)
        bne @done
        lda #>(title_tune + $200)       ; round again, from its third page
        sta t_tune + 1
@done:  rts
noise_lo: .byte $78, $3c, $1e, $1e
noise_hi: .byte $20, $10, $08, $08
.endproc

.proc score_step
        ldy #0
        lda (t_tune),y
        bne :+
        ldx #0
        jsr silence
        ldx #7
        jsr silence
        jmp @third
:       pha
        ldx #0
        ldy #E_TEN
        jsr note
        pla
        clc
        adc #$30                ; an octave up
        ldx #7
        ldy #E_TEN
        jsr note
@third: ldy #1
        lda (t_tune),y
        ldx #14
        ldy #E_TEN
        jsr note
        lda t_tune
        clc
        adc #2
        sta t_tune
        bcc :+
        inc t_tune + 1
:       dec steps_left
        bne @done
        lda #<score_tune
        sta t_tune
        lda #>score_tune
        sta t_tune + 1
        lda #192
        sta steps_left
@done:  rts
.endproc
