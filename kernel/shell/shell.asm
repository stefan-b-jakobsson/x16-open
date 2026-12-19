; *****************************************************************************
; Copyright 2026 Stefan Jakobsson
;
; Redistribution and use in source and binary forms, with or without 
; modification, are permitted provided that the following conditions are met:
;
; 1. Redistributions of source code must retain the above copyright notice, 
;    this list of conditions and the following disclaimer.
;
; 2. Redistributions in binary form must reproduce the above copyright notice, 
;    this list of conditions and the following disclaimer in the documentation 
;    and/or other materials provided with the distribution.
;
; THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" 
; AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE 
; IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE 
; ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT OWNER OR CONTRIBUTORS BE 
; LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR 
; CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF 
; SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS 
; INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN 
; CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) 
; ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE 
; POSSIBILITY OF SUCH DAMAGE.
; *****************************************************************************

.include "regs.inc"
.include "device.inc"
.include "io.inc"
.include "banks.inc"
.include "file.inc"

; Exports
.export shell_main

; Imports
.import jsrfar
.import device_call, stdin_read, stdout_write, file_read_byte, file_write_byte
.import file_open, file_close, file_ioctl
.import sys_info
.import fat32_ptr, fat32_errno
.import stdout_write_hex, format_bin_to_bcd, stdout_write_dec32
.import dt_bank, dt_addr, dt_flags
.import ft_driver, ft_flags
.importzp zp_temp

; *****************************************************************************
; Purpose...............: Shell main function
; Input.................: None
; Output................: None
; Preparatory routines..: None
; Errors................: None
; Preserved registers...: None
; Credits...............: New implementation
.proc shell_main
    ; Ensure RAM bank 0 is selected
    stz ram_bank

    ; Print welcome message
    jsr sys_info
    ldy #0
:   lda (r3),y
    beq line_editor
    jsr stdout_write
    iny
    bne :-

line_editor:
    ldx #STDOUT
    lda #DEVICETYPE_TERMINAL
    sta r0
    lda #IOCTL_TERMINAL_EDIT_MODE
    sta r1
    lda #1
    sta r3
    jsr file_ioctl

init:
    lda #'#'
    jsr stdout_write
    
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
    stz argc
    quotes = temp
    stz quotes

    ldx #0 ; Target
    ldy #0 ; Source

skip_leading_spaces:
    lda linebuf,y
    cmp #' '
    beq :+
    cmp #'#' 
    bne loop
:   iny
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
    inc argc
:   iny
    cpy buf_index
    bne loop
eol:
    ; End of line
    stz linebuf,x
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
    jmp cmd_run_bin
    rts

cmdlist:
    .byt "basic", 0
    .byt "cat", 0
    .byt "cd", 0
    .byt "cp", 0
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
    .word cmd_cp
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

; *****************************************************************************
; Purpose...............: Handler for the "basic" command
; Input.................: None
; Output................: None
; Preparatory routines..: None
; Errors................: None
; Preserved registers...: None
; Credits...............: New implementation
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

; *****************************************************************************
; Purpose...............: Handler for the "cat" command
; Input.................: None
; Output................: None
; Preparatory routines..: None
; Errors................: None
; Preserved registers...: None
; Credits...............: New implementation
.proc cmd_cat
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

; *****************************************************************************
; Purpose...............: Handler for the "cd" command
; Input.................: None
; Output................: None
; Preparatory routines..: None
; Errors................: None
; Preserved registers...: None
; Credits...............: New implementation
.proc cmd_cd
    ; Validate input
    lda argc
    cmp #2
    bne err

    ; Set file name
    lda #<(linebuf+3)
    sta r3
    lda #>(linebuf+3)
    sta r4
    stz r5

    ; Change directory
    lda #DEVICETYPE_DISK
    sta r0
    lda #IOCTL_DISK_CD
    sta r1
    ldx #DEVICE_SDCARD
    ldy #20 ; ioctl
    jsr device_call
    bcs exit
    
    ; Show CWD
    lda #DEVICETYPE_DISK
    sta r0
    lda #IOCTL_DISK_CWD
    sta r1
    ldx #DEVICE_SDCARD
    ldy #20
    jsr device_call
    lda #13
    jsr stdout_write

exit:
    jmp line_execute::command_return

err:
    ldx #<errmsg
    ldy #>errmsg
    jsr stdout_write_string
    bra exit

errmsg:
    .byt "Usage: cd path", 13, 0
.endproc

; *****************************************************************************
; Purpose...............: Handler for the "cp" command
; Input.................: None
; Output................: None
; Preparatory routines..: None
; Errors................: None
; Preserved registers...: None
; Credits...............: New implementation
.proc cmd_cp
    jmp nyi
.endproc

; *****************************************************************************
; Purpose...............: Handler for the "echo" command
; Input.................: None
; Output................: None
; Preparatory routines..: None
; Errors................: None
; Preserved registers...: None
; Credits...............: New implementation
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

; *****************************************************************************
; Purpose...............: Handler for the "lsdev" command
; Input.................: None
; Output................: None
; Preparatory routines..: None
; Errors................: None
; Preserved registers...: None
; Credits...............: New implementation
.proc cmd_lsdev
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

; *****************************************************************************
; Purpose...............: Handler for the "ls" command
; Input.................: None
; Output................: None
; Preparatory routines..: None
; Errors................: None
; Preserved registers...: None
; Credits...............: New implementation
.proc cmd_ls
    ; Validate input
    lda argc
    cmp #3
    bcc continue
    ldx #<errmsg
    ldy #>errmsg
    jsr stdout_write_string
    jmp line_execute::command_return
errmsg:
    .byt "Usage: ls [path]", 13, 0

continue:
    ; Prepare call
    lda #<(linebuf+3)
    sta r0
    lda #>(linebuf+3)
    sta r1
    stz r2
    ldy #DEVICE_SDCARD
    ldx #$ff
    lda #FILE_FOR_READING | FILE_IS_DIR
    jsr file_open 
    bcc get_meta
    jmp err

get_meta:
    ; Get metadata
    ldy #0
:   jsr file_read_byte
    bcc :+ 
    jmp close
:   sta linebuf,y
    iny
    cpy #15
    bne :--

    ; Print date
    clc
    lda linebuf+9
    adc #<1980
    sta linebuf+15
    lda #0
    adc #>1980
    sta linebuf+16
    stz linebuf+17
    stz linebuf+18
    lda #<(linebuf+15)
    sta r0
    lda #>(linebuf+15)
    sta r1
    lda #<(linebuf+20)
    sta r2
    lda #>(linebuf+20)
    sta r3
    lda #0
    jsr format_bin_to_bcd
    ldy #3
    lda (r2),y
    jsr stdout_write_hex
    iny
    lda (r2),y
    jsr stdout_write_hex
    lda #'-'
    jsr stdout_write
    lda linebuf+10
    sta linebuf+15
    jsr format_bin_to_bcd
    ldy #4
    lda (r2),y
    jsr stdout_write_hex
    lda #'-'
    jsr stdout_write
    lda linebuf+11
    sta linebuf+15
    jsr format_bin_to_bcd
    ldy #4
    lda (r2),y
    jsr stdout_write_hex
    lda #32
    jsr stdout_write
    lda linebuf+12
    sta linebuf+15
    jsr format_bin_to_bcd
    ldy #4
    lda (r2),y
    jsr stdout_write_hex
    lda #':'
    jsr stdout_write
    lda linebuf+13
    sta linebuf+15
    jsr format_bin_to_bcd
    ldy #4
    lda (r2),y
    jsr stdout_write_hex
    lda #32
    jsr stdout_write

    ; Print <dir>
    lda linebuf
    bit #$10
    beq print_size

    ldy #0
:   lda dir,y
    beq loop
    jsr stdout_write
    iny
    bra :-

print_size:
    lda #<(linebuf+5)
    sta r0
    lda #>(linebuf+6)
    sta r1
    jsr format_bin_to_bcd
    ldy #0
    jsr stdout_write_dec32
    lda #32
    jsr stdout_write

loop:
    jsr file_read_byte
    bcs close
    cmp #0
    beq eol
    jsr stdout_write
    bra loop

eol:
    ; Print new line
    lda #13
    jsr stdout_write
    jmp get_meta

close:
    jsr file_close
    bcs err

    jmp line_execute::command_return

err:
    jmp line_execute::command_return

dir:
    .byt "<DIR>      ",0
.endproc

; *****************************************************************************
; Purpose...............: Handler for the "mkdir" command
; Input.................: None
; Output................: None
; Preparatory routines..: None
; Errors................: None
; Preserved registers...: None
; Credits...............: New implementation
.proc cmd_mkdir
    ; Validate input
    lda argc
    cmp #2
    bne usage

    ;  Set device type
    lda #DEVICETYPE_DISK
    sta r0

    ; Set ioctl command
    lda #IOCTL_DISK_MKDIR
    sta r1

    ; Set file name
    lda #<(linebuf+6)
    sta r3
    lda #>(linebuf+6)
    sta r4
    stz r5

    ; Call
    ldx #DEVICE_SDCARD
    ldy #20 ; ioctl
    jsr device_call
    bcs exit

exit:
    jmp line_execute::command_return

usage:
    ldx #<usage_msg
    ldy #>usage_msg
    jsr stdout_write_string
    bra exit

usage_msg:
    .byt "Usage: mkdir path", 13, 0
.endproc

; *****************************************************************************
; Purpose...............: Handler for the "mount" command
; Input.................: None
; Output................: None
; Preparatory routines..: None
; Errors................: None
; Preserved registers...: None
; Credits...............: New implementation
.proc cmd_mount
    jsr nyi
    jmp line_execute::command_return
.endproc

; *****************************************************************************
; Purpose...............: Handler for the "mv" command
; Input.................: None
; Output................: None
; Preparatory routines..: None
; Errors................: None
; Preserved registers...: None
; Credits...............: New implementation
.proc cmd_mv
    ; Validate input
    lda argc
    cmp #3
    bne err

    ; Set device type
    lda #DEVICETYPE_DISK
    sta r0

    ; Set ioctl command
    lda #IOCTL_DISK_MV
    sta r1

    ; Set file name
    lda #<(linebuf+3)
    sta r3
    lda #>(linebuf+3)
    sta r4
    stz r5

    ; Call
    ldx #DEVICE_SDCARD
    ldy #20 ; ioctl
    jsr device_call
    bcs exit

exit:
    jmp line_execute::command_return

err:
    ldx #<errmsg
    ldy #>errmsg
    jsr stdout_write_string
    jmp line_execute::command_return

errmsg:
    .byt "Usage: mv source target",13,0
.endproc

; *****************************************************************************
; Purpose...............: Handler for the "rm" command
; Input.................: None
; Output................: None
; Preparatory routines..: None
; Errors................: None
; Preserved registers...: None
; Credits...............: New implementation
.proc cmd_rm
    ; Validate input
    lda argc
    cmp #2
    bne err

    ; Set device type
    lda #DEVICETYPE_DISK
    sta r0

    ; Set ioctl command
    lda #IOCTL_DISK_RM
    sta r1

    ; Set file name
    lda #<(linebuf+3)
    sta r3
    lda #>(linebuf+3)
    sta r4
    stz r5

    ; Call
    ldx #DEVICE_SDCARD
    ldy #20 ; ioctl
    jsr device_call
    bcs exit

exit:
    jmp line_execute::command_return

err:
    ldx #<errmsg
    ldy #>errmsg
    jsr stdout_write_string
    bra exit

errmsg:
    .byt "Usage: rm file", 13, 0
.endproc

; *****************************************************************************
; Purpose...............: Handler for the "rmdir" command
; Input.................: None
; Output................: None
; Preparatory routines..: None
; Errors................: None
; Preserved registers...: None
; Credits...............: New implementation
.proc cmd_rmdir
    ; Validate input
    lda argc
    cmp #2
    bne err

    ; Set device type
    lda #DEVICETYPE_DISK
    sta r0

    ; Set ioctl command
    lda #IOCTL_DISK_RMDIR
    sta r1

    ; Set file name
    lda #<(linebuf+6)
    sta r3
    lda #>(linebuf+6)
    sta r4
    stz r5

    ; Call
    ldx #DEVICE_SDCARD
    ldy #20 ; ioctl
    jsr device_call
    bcs exit

exit:
    jmp line_execute::command_return

err:
    ldx #<errmsg
    ldy #>errmsg
    jsr stdout_write_string
    bra exit

errmsg:
    .byt "Usage: rmdir path", 13, 0
.endproc

; *****************************************************************************
; Purpose...............: Handler for the "umount" command
; Input.................: None
; Output................: None
; Preparatory routines..: None
; Errors................: None
; Preserved registers...: None
; Credits...............: New implementation
.proc cmd_umount
    jsr nyi
    jmp line_execute::command_return
.endproc

; *****************************************************************************
; Purpose...............: Handler for the run binary file command
; Input.................: None
; Output................: None
; Preparatory routines..: None
; Errors................: None
; Preserved registers...: None
; Credits...............: New implementation
.proc cmd_run_bin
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

; *****************************************************************************
; Purpose...............: Handler for the commands not yet implemented
; Input.................: None
; Output................: None
; Preparatory routines..: None
; Errors................: None
; Preserved registers...: None
; Credits...............: New implementation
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

.proc stdout_write_string
    stx zp_temp
    sty zp_temp+1
    ldy #0
:   lda (zp_temp),y
    beq exit
    jsr stdout_write
    iny
    bra :-
exit:
    rts
.endproc

.segment "KRAM_SHELL"
    linebuf: .res 82
    argc: .res 1
    buf_index: .res 1
    temp: .res 10

