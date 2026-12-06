.export stdout_write_hex
.import stdout_write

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
