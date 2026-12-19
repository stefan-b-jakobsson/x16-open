.include "regs.inc"

.export stdout_write_hex, format_bin_to_bcd, stdout_write_dec32
.import stdout_write, zp_temp

.proc stdout_write_hex
    pha
    lsr
    lsr
    lsr
    lsr
    jsr print
    pla
    and #15
    jmp print
print:
    clc
    adc #48
    cmp #58
    bcc :+
    adc #6
:   jmp stdout_write
.endproc

; In:   r0-r1       32 bit input
;       r2-r3       40 bit output
;       A           Bit 0-15, min output size (chars)
;                   Bit 6, set if pad with 0, else pad with space
;                   Bit 7, set if right align, else left align
.proc format_bin_to_bcd
    ; Preserve registers
    phx
    phy

    ; Clear output buffer
    ldy #4
    lda #0
:   sta (r2),y
    dey
    bpl :-

    ;Set decimal mode
    sed

    ; Number of input bits
    ldx #32

loop:
    phx

    ; Rotate input
    ldy #0
    ldx #4
    clc
:   lda (r0),y
    rol
    sta (r0),y
    iny
    dex
    bne :-
    
    plx
    
    ; Add to output buffer
    ldy #4
:   lda (r2),y
    adc (r2),y
    sta (r2),y
    dey
    bpl :-

    ; Decrease bit counter, continue if >0
    dex
    bne loop

    ; Go back to binary mode
    cld

    ; Exit
    ply
    plx
    rts
.endproc

.proc stdout_write_dec32
    phx
    phy

    ldy #0
trim:
    lda (r2),y
    bne first
    lda #32
    jsr stdout_write
    lda #32
    jsr stdout_write
    iny
    cpy #4
    bne trim

    lda (r2),y
first:
    and #$f0
    bne loop

    lda #32
    jsr stdout_write

    lda (r2),y
    clc
    adc #48
    cmp #58
    bcc :+
    adc #6
:   jsr stdout_write
    iny
    cpy #5
    bcs exit

loop:
    lda (r2),y
    jsr stdout_write_hex
    iny
    cpy #5
    bne loop

exit:
    ply
    plx
    rts
.endproc
