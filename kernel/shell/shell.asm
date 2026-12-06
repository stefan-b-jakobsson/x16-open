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
.import stdout_write_hex
.import dt_bank, dt_addr, dt_flags
.import ft_driver, ft_flags

; *****************************************************************************
; Purpose...............: Shell main function
; Input.................: None
; Output................: None
; Preparatory routines..: None
; Errors................: None
; Preserved registers...: None
; Credits...............: New implementation
.proc shell_main
    stz ram_bank

    ; Print welcome message
    jsr sys_info
    ldy #0
:   lda (r3),y
    beq init
    jsr stdout_write
    iny
    bne :-

init:
    stz buf_index
loop:
    jsr stdin_read
    cmp #0
    beq eol
    stz ram_bank
    ldx buf_index
    sta linebuf,x
    inc buf_index
    bra loop
    
eol:
    jsr line_parse
    jsr line_execute
    bra init
.endproc

; *****************************************************************************
; Purpose...............: Line parser, divides the input string into a list
;                         of arguments. The end of an argument is marked
;                         by NULL. The end of the list is marked by double
;                         NULL.
; Input.................: None
; Output................: None
; Preparatory routines..: None
; Errors................: None
; Preserved registers...: None
; Credits...............: New implementation
.proc line_parse
    quotes = temp
    stz quotes

    ldx #0 ; Target
    ldy #0 ; Source

skip_leading_spaces:
    lda linebuf,y
    cmp #' '
    bne loop
    iny
    cpy buf_index
    bne skip_leading_spaces
    stz linebuf
    rts

loop:
    lda linebuf,y
loop2:
    cmp #'"'    ; Check if double qoute
    beq isquote
    cmp #' '    ; Check if blank space
    beq isspace
next:
    sta linebuf,x
    inx
    iny
    cpy buf_index
    beq eol
    bra loop
isquote:
    ; Increment quotes counter
    inc quotes
    iny
    bra loop
isspace:
    ; Space marks end of argument, unless within quotes
    lda quotes
    lsr
    bcc eoa
    lda #' '
    bra next
eoa:
    ; Marg end of argument with NULL unless previous byte is also NULL
    lda linebuf-1,x
    beq :+
    stz linebuf,x
    inx 
:   iny
    cpy buf_index
    bne loop
eol:
    ; End of line
    rts
.endproc

; *****************************************************************************
; Purpose...............: Executes the current line
; Input.................: None
; Output................: None
; Preparatory routines..: None
; Errors................: None
; Preserved registers...: None
; Credits...............: New implementation
.proc line_execute
    stz temp
    ldx #0  ; cmd list index
    ldy #0  ; linebuf index
loop:
    lda cmdlist,x
    cmp linebuf,y
    bne nextcmd
    cmp #0
    beq ismatch
    inx
    iny
    bra loop

ismatch:
    lda temp
    asl
    tax
    jmp (jmptable,x)

command_return:
    rts

nextcmd:
    inc temp
:   lda cmdlist,x
    inx
    cmp #0
    bne :-
nextcmd2:
    ldy #0
    lda cmdlist,x
    bne loop
    
nomatch:
    jmp cmd_load_bin
    rts

cmdlist:
    .byt "basic", 0
    .byt "cat", 0
    .byt "cd", 0
    .byt "echo", 0
    .byt "lsdev",0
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
    .word cmd_lsdev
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
    jmp line_execute::command_return

msg:
    .byt "Are you sure (Y/N)? ",0

msg2:
    .byt 13, "Starting BASIC", 13, 0
.endproc

.proc cmd_cat
    stz ram_bank

    ; Set file name
    lda #<(linebuf+4)
    sta r0
    lda #>(linebuf+4)
    sta r1
    stz r2

    ; Open file
    ldy #DEVICE_SDCARD
    ldx #$ff
    lda #FILE_FOR_READING
    jsr file_open
    bcs err

loop:
    jsr file_read_byte
    bcs close
    jsr stdout_write
    bra loop
    
close: 
    jsr file_close
    bcs err

    jmp line_execute::command_return

err:
    lda fat32_errno
    jmp line_execute::command_return
.endproc

.proc cmd_cd
    jsr nyi
    jmp line_execute::command_return
.endproc

.proc cmd_echo
    ldy #5
loop:
    lda linebuf,y
    beq exit
    jsr stdout_write
    iny
    cpy #80
    bne loop

exit:
    lda #13
    jsr stdout_write
    jmp line_execute::command_return
.endproc

.proc cmd_ls
    stz ram_bank

    lda #<fn
    sta r0
    lda #>fn
    sta r1
    stz r2
    ldy #DEVICE_SDCARD
    ldx #$ff
    lda #FILE_FOR_READING | FILE_IS_DIR
    jsr file_open
    bcs err

loop1:
    jsr file_read_byte
    bcs close
    cmp #0
    beq :+
    jsr stdout_write
    bra loop1

:   lda #32
    jsr stdout_write
    ldy #15
loop2:
    jsr file_read_byte
    jsr stdout_write_hex
    dey
    bne loop2
    lda #13
    jsr stdout_write
    bra loop1

close:
    jsr file_close
    bcs err

    jmp line_execute::command_return

err:
    clc
    lda fat32_errno
    adc #48
    jsr stdout_write
    lda #13
    jsr stdout_write
    jmp line_execute::command_return

fn:
    .byt "/",0
.endproc

.proc cmd_mkdir
    jsr nyi
    jmp line_execute::command_return
.endproc

.proc cmd_mount
    jsr nyi
    jmp line_execute::command_return
.endproc

.proc cmd_mv
    jsr nyi
    jmp line_execute::command_return
.endproc

.proc cmd_rm
    jsr nyi
    jmp line_execute::command_return
.endproc

.proc cmd_rmdir
    jsr nyi
    jmp line_execute::command_return
.endproc

.proc cmd_umount
    jsr nyi
    jmp line_execute::command_return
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
    stz ram_bank
    
    ; Get command length
    ldx #0
:   lda linebuf,x
    beq :+
    inx
    bra :-

:   ; Assert that command length is not less than 5 chars
    cpx #0
    beq exit
    cpx #5
    bcc unknown

    ; Assert that command ends with ".exe"
    dex
    ldy #4
:   lda linebuf,x
    cmp fn_ending-1,y
    bne unknown
    dex
    dey
    bne :-

    ; Open file
    lda #<linebuf
    sta r0
    lda #>linebuf
    sta r1
    stz r2
    ldy #DEVICE_SDCARD
    lda #FILE_FOR_READING
    jsr file_open
    bcs err

    ; Read start address
    jsr file_read_byte
    sta r0
    pha
    jsr file_read_byte
    sta r1
    pha

    ; Read rest of file
    ldy #0
loop:
    jsr file_read_byte
    sta (r0),y
    bcs eof
    iny
    bne loop
    inc r1
    bra loop
    

eof:
    jsr file_close
    pla
    sta r1
    pla
    sta r0
    jmp (r0)

exit:
    rts

err:
    ; For now, fallthrough to unknown

unknown:
    ldx #0
:   lda unknown_command,x
    beq exit
    jsr stdout_write
    inx
    bra :-

fn_ending:
    .byt ".exe"

unknown_command:
    .byt "Command not found", 13, 0
.endproc

.proc cmd_lsdev
    stz ram_bank

    ; Print header
    ldx #0
@h1:
    lda header,x
    beq @di
    jsr stdout_write
    inx
    bra @h1

    ; Print device info
@di: 
    ldx #0
loop:
    ; Assert device present
    lda dt_flags,x
    and #%01100000
    bne @id
    jmp next2

    ; Print ID
@id: 
    txa
    jsr stdout_write_hex

    ; Print address
    lda #32
    jsr stdout_write

    lda dt_bank,x
    jsr stdout_write_hex
    lda #':'
    jsr stdout_write
    txa
    asl
    tay
    lda dt_addr+1,y
    jsr stdout_write_hex
    lda dt_addr,y
    jsr stdout_write_hex

    ; Print flags
    lda #32
    jsr stdout_write
    
    lda dt_flags,x  
    ldy #8
@fl1:
    asl
    pha
    lda #48
    bcc @fl2
    inc
@fl2:
    cpy #7
    beq @fl3
    cpy #6
    beq @fl3
    jsr stdout_write
@fl3:
    pla
    dey
    bne @fl1

    ; Drive letter
    lda #32
    jsr stdout_write
    lda #'-'
    jsr stdout_write

    ; File count
    stx temp
    lda #32
    jsr stdout_write

    ldy #0
    ldx #0
@fc:
    lda ft_flags,y
    bpl @fc2
    lda ft_driver,y
    cmp temp
    bne @fc2
    inx
@fc2:   
    iny
    cpy #FILE_COUNT
    bcc @fc
    txa
    jsr stdout_write_hex
    ldx temp

    ; Name
    lda #32
    jsr stdout_write
    phx
    ldy #DRIVER_STRING
    jsr device_call
    ldy #0
@nm1:   
    lda (r0),y
    beq @nm2
    jsr stdout_write
    iny
    bra @nm1

@nm2:
    plx

next:
    lda #13
    jsr stdout_write

next2:
    inx
    cpx #DRIVER_COUNT
    bcs exit
    jmp loop

exit:
    rts

header:
    .byt "ID Address IBSAWR D FC Name", 13, 0
.endproc

.segment "KRAM_SHELL"
    linebuf: .res 82
    buf_index: .res 1
    temp: .res 2
