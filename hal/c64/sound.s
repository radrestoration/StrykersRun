; The sound effects. The game calls `sound` with A = the BBC's number for it (its OSWORD 7 blocks, 8 bytes each), at
; the same moments as the original; `sound_frame`, from an interrupt every frame, plays them on the SID.
;
; The BBC's noise channel is voice 1, its two tone channels voices 2 and 3, and a new sound takes over its channel, as
; there. The explosions' pitch moves because the BBC lets a silent third channel drive the noise: here the noise
; voice's own frequency sweeps. The envelopes are nearest SID equivalents, tuned for PAL.
;
;   $00 a bang          $08 ...falling (a thing blows up)   $10 ...rising (a soldier dies)    $38 a bullet bursts
;   $18 grenade thrown  $20 shot                            $28 landing                        $30 jump
;
;   sound_reset    silence, and ready

SID       = $d400
NOISE     = $80
PULSE     = $40
UP        = $80         ; sweep: direction, and how far a frame: frequency >> 4 or >> 5
REFILL    = $40         ; sweep: linear, REFILL_STEP a frame
REFILL_STEP = 71        ; (625 Hz - 208 Hz) over the 50 units' 100 frames

.segment "BSS"
sounds_due:  .res 1     ; a bit each, number / 8
voice_left:  .res 3     ; frames until the gate goes off
voice_wave:  .res 3
voice_lo:    .res 3
voice_hi:    .res 3
voice_sweep: .res 3
sound_x:     .res 1
delta:       .res 2
due:         .res 1

.segment "RODATA"
sound_bit: .byte 1, 2, 4, 8, 16, 32, 64, 128
; by number / 8: voice * 7 (the SID's registers), waveform, frequency, attack/decay, sustain/release, frames, sweep
; (Redux's, the BBC's 8-11, follow each: the shield's hit, a metallic tink falling fast from 3,125 Hz; the shield
; refilling, a tone rising linearly, set where it starts and for how long; the run spent, a low falling blip, 347 to
; 211 Hz; the run ready again, a quick rising one, 391 Hz up to about a kilohertz)
.macro REDUX_FX p1, p2, p3, p4
        .if GP_SHIELD
        .byte p1, p2, p3, p4
        .endif
.endmacro
fx_voice:  .byte 0, 0, 0, 14,    7,     7,       14,    0
        REDUX_FX 7, 7, 14, 14
fx_wave:   .byte NOISE, 0, 0, PULSE, PULSE, PULSE, PULSE, NOISE
        REDUX_FX PULSE, PULSE, PULSE, PULSE
fx_lo:     .byte $16, 0, 0, $90, $c6, $b4, $07, $1e
        REDUX_FX $d0, 0, $15, $03
fx_hi:     .byte $09, 0, 0, $51, $2d, $08, $12, $08
        REDUX_FX $cf, 0, $17, $1a
fx_ad:     .byte $00, 0, 0, $0a, $0a, $06, $09, $00
        REDUX_FX $04, $00, $08, $08
fx_sr:     .byte $f1, 0, 0, $08, $98, $c4, $c8, $f1
        REDUX_FX $98, $88, $98, $98
fx_frames: .byte 18, 0, 0, 75, 25, 13, 13, 8
        REDUX_FX 8, 0, 8, 9
fx_sweep:  .byte 0, 4, UP | 5, 5, 5, UP | 4, 5, 0
        REDUX_FX 3, REFILL, 4, UP | 3

.segment "CODE"

; A = the sound; X and Y are kept
.proc sound
        stx sound_x
        lsr
        lsr
        lsr
        tax
        lda sound_bit,x
        php
        sei
        ora sounds_due
        sta sounds_due
        plp
        ldx sound_x
        rts
.endproc

.proc sound_reset
        ldx #24
        lda #0
@sid:   sta SID,x
        dex
        bpl @sid
        ldx #2
@voice: sta voice_left,x
        sta voice_sweep,x
        dex
        bpl @voice
        sta sounds_due
        lda #15
        sta SID + 24            ; volume
        lda #8                  ; square waves
        sta SID + 7 + 3
        sta SID + 14 + 3
        rts
.endproc

; start effect X
.proc start_fx
        ldy fx_voice,x          ; the SID registers
        lda fx_wave,x
        sta SID + 4,y           ; gate off first: the envelope starts again
        lda fx_lo,x
        sta SID + 0,y
        lda fx_hi,x
        sta SID + 1,y
        lda fx_ad,x
        sta SID + 5,y
        lda fx_sr,x
        sta SID + 6,y
        lda fx_wave,x
        ora #1
        sta SID + 4,y
        tya                     ; our own count: voice number = registers / 7
        beq @got
        lsr
        lsr
        lsr                     ; 7 -> 0, 14 -> 1
        clc
        adc #1
@got:   tay
        lda fx_wave,x
        sta voice_wave,y
        lda fx_lo,x
        sta voice_lo,y
        lda fx_hi,x
        sta voice_hi,y
        lda fx_frames,x
        sta voice_left,y
        lda fx_sweep,x
        sta voice_sweep,y
        rts
.endproc

.proc sound_frame
        lda sound_off
        beq :+
        lda #0
        sta sounds_due
:       lda sounds_due
        beq voices
        sta due
        lda #0
        sta sounds_due
        lda due                 ; the little burst first: a bang at the same moment takes its place
        bpl :+
        ldx #7
        jsr start_fx
:       lsr due
        bcc :+
        ldx #0
        jsr start_fx
:       lsr due                 ; $08, $10: which way the bang goes
        bcc :+
        lda fx_sweep + 1
        sta voice_sweep
:       lsr due
        bcc :+
        lda fx_sweep + 2
        sta voice_sweep
:       ldx #3
@tones: lsr due
        bcc :+
        jsr start_fx
:       inx
        cpx #7
        bne @tones

voices: ldx #2
each:   lda voice_left,x
        bne :+
        jmp next
:
        txa                     ; registers = voice * 7
        asl
        asl
        asl
        stx delta
        sec
        sbc delta
        tay
        dec voice_left,x
        bne @sweep
        lda voice_wave,x        ; its time is up: release
        sta SID + 4,y
        jmp next
@sweep: lda voice_sweep,x
        beq next
        .if ::GP_SHIELD
        cmp #REFILL
        bne @expo
        clc                     ; the refill's tone: a steady climb
        lda voice_lo,x
        adc #REFILL_STEP
        sta voice_lo,x
        lda voice_hi,x
        adc #0
        jmp @set
@expo:
        .endif
        lda voice_hi,x          ; delta = frequency >> 4, or >> 5
        sta delta + 1
        lda voice_lo,x
        sta delta
        lda voice_sweep,x
        and #7
        sty sound_y
        tay
@shift: lsr delta + 1
        ror delta
        dey
        bne @shift
        ldy sound_y
        lda voice_sweep,x
        bmi @up
        lda voice_lo,x
        sec
        sbc delta
        sta voice_lo,x
        lda voice_hi,x
        sbc delta + 1
        jmp @set
@up:    lda voice_lo,x
        clc
        adc delta
        sta voice_lo,x
        lda voice_hi,x
        adc delta + 1
@set:   sta voice_hi,x
        sta SID + 1,y
        lda voice_lo,x
        sta SID + 0,y
next:   dex
        bmi :+
        jmp each
:       rts
.endproc

.segment "BSS"
sound_y: .res 1
.segment "CODE"

.if GP_SHIELD
; Redux's own sounds: A = 9 the shield's hit, 10 the refill starting (the SID's versions follow)
sound_redux:
        ldx sound_off
        beq :+
        rts
:       php
        sei
        pha
        tax
        dex                     ; the effect: 8-11
        jsr start_fx
        pla
        cmp #10                 ; the refill: from where the shield is, for the passes it has left
        bne @out
        lda #<3541              ; it starts at 3541 + 142 * shield, and climbs to the top note as the shield fills
        sta delta
        lda #>3541
        sta delta + 1
        ldy shield
        beq @set
:       clc
        lda delta
        adc #<142
        sta delta
        lda delta + 1
        adc #>142
        sta delta + 1
        dey
        bne :-
@set:   lda delta
        sta voice_lo + 1
        sta SID + 7
        lda delta + 1
        sta voice_hi + 1
        sta SID + 8
        lda #SHIELD_FULL        ; frames: 2 * (full - shield)
        sec
        sbc shield
        asl
        sta voice_left + 1
@out:   plp
        rts
.endif
