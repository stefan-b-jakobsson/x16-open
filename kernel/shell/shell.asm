.include "regs.inc"
.include "device.inc"
.include "io.inc"
.include "banks.inc"
.include "file.inc"

; Exports
.export shell_main

; Imports
.import jsrfar
.import device_call, stdin_read, stdout_write, file_read_byte
.import file_open, file_close
.import sys_info
.import fat32_ptr, fat32_errno

; *****************************************************************************
; Purpose...............: Shell main function
; Input.................: None
; Output................: None
; Preparatory routines..: None
; Errors................: None
; Preserved registers...: None
; Credits...............: New implementation
.proc shell_main
    ; Print welcome message
    jsr sys_info
    ldy #0
:   lda (r3),y
    beq init
    jsr stdout_write
    iny
    bne :-

init:
    stz ram_bank
    stz buf_index
loop:
    jsr stdin_read
    cmp #0
    beq eol
    ldx buf_index
    sta linebuf,x
    inc buf_index
    bra loop
    
eol:
    jsr line_parser
    stz buf_index
    bra loop
.endproc

; *****************************************************************************
; Purpose...............: Line parser
; Input.................: None
; Output................: A     Command index, or $ff if unknown command
; Preparatory routines..: None
; Errors................: None
; Preserved registers...: None
; Credits...............: New implementation
.proc line_parser
    stz temp    ; Command index
    ldx #0
    ldy #0
loop:
    lda cmdlist,x
    beq possible_match
    cmp linebuf,y
    bne nextcmd
    inx
    iny
    bra loop

possible_match:
    lda linebuf,y
    beq match_verified
    cmp #32
    bne nextcmd2

match_verified:
    iny
    lda temp
    asl
    tax
    jmp (jmptable,x)

command_return:
    lda temp
    rts

nextcmd:
    inc temp
:   inx
    lda cmdlist,x
    bne :-
nextcmd2:
    ldy #0
    inx
    lda cmdlist,x
    bne loop
    
nomatch:
    jmp cmd_load_bin
    lda #$ff
    rts

cmdlist:
    .byt "basic", 0
    .byt "cat", 0
    .byt "cd", 0
    .byt "echo", 0
    .byt "ls", 0
    .byt "mkdir", 0
    .byt "mount", 0
    .byt "mv", 0
    .byt "rm", 0
    .byt "rmdir", 0
    .byt "umount", 0
    .byt 0

jmptable:
    .word cmd_basic
    .word cmd_cat
    .word cmd_cd
    .word cmd_echo
    .word cmd_ls
    .word cmd_mkdir
    .word cmd_mount
    .word cmd_mv
    .word cmd_rm
    .word cmd_rmdir
    .word cmd_umount

.endproc

.proc cmd_basic
    ldx #0
:   lda msg,x
    beq getresponse
    jsr stdout_write
    inx
    bra :-

getresponse:
    ldx #21
:   jsr stdin_read
    dex
    bne :-
    cmp #'Y'
    bne exit

    ldx #0
:   lda msg2,x
    beq exit
    jsr stdout_write
    inx
    bra :-

exit:
    jmp line_parser::command_return

msg:
    .byt "Are you sure (Y/N)? ",0

msg2:
    .byt 13, "Starting BASIC", 13, 0
.endproc

.proc cmd_cat
    FAT32_BANKING_START
    stz fat32_errno

    ; Init FAT32
    jsr jsrfar
    .word $c000
    .byt $03

    ; Allocate context
    lda #0
    jsr jsrfar
    .word $c003
    .byt $03
    bcc err

    ; Set context
    jsr jsrfar
    .word $c00c
    .byt $03
    bcc err

    ; Set file name
    lda #<(linebuf+4)
    sta fat32_ptr
    lda #>(linebuf+4)
    sta fat32_ptr+1

    ldx #4
:   lda linebuf,x
    cmp #$20
    beq :+
    inx
    bra :-
:   lda #0
    sta linebuf,x

    ; Open file
    jsr jsrfar
    .word $c045
    .byt $03
    bcc err

    ; Read until EOF
:   jsr jsrfar
    .word $c04e
    .byt $03

    cpx #$ff
    beq eof
    bcs err

    jsr stdout_write
    bra :-

eof:
    ; Close file
    jsr jsrfar
    .word $c04b
    .byt $03

    ; Free context
    jsr jsrfar
    .word $C006
    .byt $03

    ; Print extra line break
    lda #13
    jsr stdout_write

exit:
    ;FAT32_BANKING_END
    jmp line_parser::command_return

err:
    ldx #0
:   lda msg_err,x
    beq :+
    jsr stdout_write
    inx
    bra :-

:   lda fat32_errno
    lsr
    lsr
    lsr
    lsr
    clc
    adc #48
    cmp #58
    bcc :+
    adc #6
:   jsr stdout_write

    lda fat32_errno
    and #15
    adc #48
    cmp #58
    bcc :+
    adc #6
:   jsr stdout_write
    lda #13
    jsr stdout_write
    bra exit


msg_ok:
    .byt "Context number: ", 0

msg_err:
    .byt "Err number: ", 0

fn:
    .byt "test.txt",0
.endproc

.proc cmd_cd
    jsr nyi
    jmp line_parser::command_return
.endproc

.proc cmd_echo
    lda linebuf,y
    beq exit
    jsr stdout_write
    iny
    cpy #80
    bne cmd_echo

exit:
    lda #13
    jsr stdout_write
    jmp line_parser::command_return
.endproc

.proc cmd_ls
    KVARS_START_TRASH_A_NZ

    ldx #0
:   lda fn,x
    sta $9000,x
    beq :+
    inx
    bra :-

:   stz r0
    lda #$90
    sta r1
    stz r2
    ldy #DEVICE_SDCARD
    ldx #$ff
    lda #FILE_FOR_READING
    jsr file_open
    bcs err

:   jsr file_read_byte
    bcs :+
    jsr stdout_write
    bra :-
    
:   jsr file_close
    bcs err

    KVARS_END
    jmp line_parser::command_return

err:
    clc
    lda fat32_errno
    adc #48
    jsr stdout_write
    lda #13
    jsr stdout_write
    KVARS_END
    jmp line_parser::command_return

fn:
    .byt "test.txt",0
.endproc

.proc cmd_mkdir
    jsr nyi
    jmp line_parser::command_return
.endproc

.proc cmd_mount
    jsr nyi
    jmp line_parser::command_return
.endproc

.proc cmd_mv
    jsr nyi
    jmp line_parser::command_return
.endproc

.proc cmd_rm
    jsr nyi
    jmp line_parser::command_return
.endproc

.proc cmd_rmdir
    jsr nyi
    jmp line_parser::command_return
.endproc

.proc cmd_umount
    jsr nyi
    jmp line_parser::command_return
.endproc

.proc nyi
    ldx #0
:   lda msg,x
    beq exit
    jsr stdout_write
    inx
    bra :-
exit:
    rts

msg:
    .byt "Command not yet implemented", 13, 0
.endproc

.proc cmd_load_bin
    ; Check file name len
    ldx #0
:   lda linebuf,x
    beq :+
    cmp #$20
    beq :+
    inx
    bra :-

:   cpx #0
    bne :+
    jmp line_parser::command_return

:   lda #0
    sta linebuf,x

    ; Init FAT32
    jsr jsrfar
    .word $c000
    .byt $03

    ; Allocate context
    lda #0
    jsr jsrfar
    .word $c003
    .byt $03
    bcc err

    ; Set context
    jsr jsrfar
    .word $c00c
    .byt $03
    bcc err

    ; Set file name
    lda #<linebuf
    sta fat32_ptr
    lda #>linebuf
    sta fat32_ptr+1

    ldx #4
:   lda linebuf,x
    cmp #$20
    beq :+
    inx
    bra :-
:   lda #0
    sta linebuf,x

    ; Open file
    jsr jsrfar
    .word $c045
    .byt $03
    bcc err

    ; Get start address
    jsr jsrfar
    .word $c04e
    .byt $03
    sta $22

    jsr jsrfar
    .word $c04e
    .byt $03
    sta $23

    ; Read until EOF
:   jsr jsrfar
    .word $c04e
    .byt $03

    cpx #$ff
    beq eof
    bcs err

    sta ($22)
    inc $22
    bne :-
    inc $23
    bra :-

eof:
    ; Store last byte
    sta ($22)

    ; Close file
    jsr jsrfar
    .word $c04b
    .byt $03

    ; Free context
    jsr jsrfar
    .word $C006
    .byt $03

    ; Push return address on stack
    lda #>(line_parser::command_return-1)
    pha
    lda #<(line_parser::command_return-1)
    pha

    ; Call start address
    jmp $0801

err:
    ldx #0
:   lda msg_err,x
    beq :+
    jsr stdout_write
    inx
    bra :-

:   jmp line_parser::command_return

msg_err:
    .byt "File read error", 13, 0

.endproc

.segment "K_BRAM"
    linebuf: .res 81
    buf_index: .res 1
    temp: .res 2
