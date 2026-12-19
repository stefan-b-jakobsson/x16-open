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
.include "file.inc"
.include "io.inc"
.include "banks.inc"
.include "fat32.inc"
.include "error.inc"

; Exports
.export sdcard_dispatch

; Imports
.import jsrfar, fat32_dirent, fat32_errno
.import fetch_string, kbuf
.import fat32_shared_vars, fat32_shared_vars_len
.import stderr_write, stdout_write
.importzp zp_temp
.importzp fat32_ptr, fat32_ptr2

.struct dirent               ; FILE             PARTITION
    attributes    .byte      ; file attributes  partition type
    start         .dword     ; start cluster    start LBA
    size          .dword     ; size in bytes    size in sectors
    mtime_year    .byte
    mtime_month   .byte
    mtime_day     .byte
    mtime_hours   .byte
    mtime_minutes .byte
    mtime_seconds .byte
    name          .res 256   ; file name        partition name (if FAT32, else empty)
.endstruct

.code
; *****************************************************************************
; Purpose...............: SD card driver dispatch function
; Input.................: Y         Driver function ID
; Output................: According to driver function documentation
; Preparatory routines..: None
; Errors................: C         Set on error
;                         A         Error code, according to driver function
;                                   documentation
; Preserved registers...: None
; Banked RAM usage......: This driver and the fat32 library use variables in 
;                         RAM bank 0. The RAM bank is selected here with the
;                         macro FAT32_BANKING_START. That macro must
;                         not be called anywhere else, as it will overwrite
;                         the restore value in variable "bank_save". When
;                         leaving the driver always call the driver_exit
;                         function, or otherwise ensure the FAT32_BANKING_END
;                         macro is called exactly once.
; Credits...............: New implementation, not based on previous work
.proc sdcard_dispatch
    FAT32_BANKING_START

    ; Move Y to X
    phy
    plx

    ; Call sub-function
    jmp (jmp_table,x)
    
jmp_table:
    .word on_register               ; ID 0, on_register
    .word not_implemented           ; ID 2, on_unregister
    .word open                      ; ID 4, open
    .word read_byte                 ; ID 8, read_byte
    .word not_implemented           ; ID 10, read_block
    .word write_byte                ; ID 12, write_byte
    .word not_implemented           ; ID 14, write_block
    .word not_implemented           ; ID 16, seek
    .word not_implemented           ; ID 18, position
    .word close                     ; ID 20, close
    .word ioctl                     ; ID 22, ioctl
    .word not_implemented           ; ID 24, on_irq
    .word driver_string             ; ID 26, driver_string
.endproc

; *****************************************************************************
; Purpose...............: Exit driver, and safely end FAT32 banking
; Input.................: None
; Output................: None
; Preparatory routines..: None
; Errors................: None
; Registers affected....: None
; Credits...............: New implementation, not based on previous work
.proc driver_exit
    php ; Preserve P on stack
    FAT32_BANKING_END
    plp ; Restore P
    rts
.endproc

; *****************************************************************************
; Purpose...............: Called by the Kernel when the device is registered
; Input.................: None
; Output................: A         Device driver flags
; Preparatory routines..: None
; Errors................: C         Set on error
;                         A         Error code, according to driver function
;                                   documentation
; Preserved registers...: None
; Credits...............: New implementation, not based on previous work
.proc on_register
    lda #$80
    sta no_sdcard_active
    lda #DEVICE_READING | DEVICE_WRITING | DEVICE_APPENDING | DEVICE_SEEKING | DEVICE_BLOCKDEV
    clc
    jmp driver_exit
.endproc

; *****************************************************************************
; Purpose...............: Opens a file
; Input.................: A         Flags
;                         r0-r1     Pointer to file name
;                         r2        Path bank
; Output................: Y         Context ID
;                         A         File flags
; Preparatory routines..: None
; Errors................: C         Set on error
;                         A         Error code, according to driver function
;                                   documentation
; Preserved registers...: None
; Credits...............: New implementation, not based on previous work
; TODO..................: Support file names in other banks
.proc open
    ; Backup flags argument on stack
    pha

    ; Set file och dir path
    jsr set_path

alive:
    ; Check alive
    jsr sdcard_check

    ; Allocate context
    jsr new_context
    bcc err

checkifdir:
    ; Get flags from stack, and put them back
    pla
    pha

    ; Check if directory
    bit #FILE_IS_DIR
    bne isdir

    ; Check if new file
    bit #FILE_FOR_WRITING
    bne createfile

isfile:
    ; Open file
    jsr jsrfar
    .word fat32_open
    .byt BANK_FAT32
    bcc err

cur_context:
    jsr get_context
    tay

exit:
    pla ; Get flags from stack
    clc
    jmp driver_exit

isdir:
    lda (r0)
    bne :+
    stz fat32_ptr
    stz fat32_ptr+1

:   ; Open dir
    jsr jsrfar
    .word fat32_open_dir
    .byt BANK_FAT32
    bcc err

    ; Get current context, and set bit 7
    jsr get_context
    ora #$80 ; Set bit 7 to mark as dir
    tay

    ; Clear dir entry pointer
    stz dirent_ptr
    stz dirent_ptr+1

    bra exit

createfile:
    sec ; Overwrite if exists
    jsr jsrfar
    .word fat32_create
    .byt BANK_FAT32
    bcs cur_context

err:
    pla ; Restore stack
    jsr err_msg
    sec
    jmp driver_exit
.endproc

; *****************************************************************************
; Purpose...............: Reads a byte
; Input.................: A         Context ID
; Output................: A         Byte value
; Preparatory routines..: open
; Errors................: C         Set on error
;                         A         Error code
; Preserved registers...: None
; Credits...............: New implementation, not based on previous work
.proc read_byte
    ; Store context ID on stack
    pha

    ; Check alive
    jsr sdcard_check

    ; Check if dir
    pla
    cmp #0
    bmi isdir
    
isfile:
    ; Set context
    jsr set_context
    bcc err

    ; Read byte
    jsr jsrfar
    .word fat32_read_byte
    .byt BANK_FAT32
    bcc err

exit:
    clc
    jmp driver_exit

eof:
    lda #EEOF

exit2:
    sec
    jmp driver_exit

isdir:
    ldx dirent_ptr+1
    bne dir_name
    ldx dirent_ptr
    beq dir_fetch

dir_meta:
    lda fat32_dirent,x
    inc dirent_ptr
    ldx dirent_ptr
    cpx #dirent::name ; end of metadata
    bcc exit
    stz dirent_ptr
    inc dirent_ptr+1
    bra exit

dir_name:
    ldx dirent_ptr
    lda fat32_dirent+dirent::name,x
    beq :+
    inc dirent_ptr
    bra exit
:   stz dirent_ptr
    stz dirent_ptr+1
    bra exit

dir_fetch:
    ; Set context
    and #<(~$80) ; Clear context bit 7 (dir flag)
    jsr set_context
    bcc err

    ; Read
    jsr jsrfar
    .word fat32_read_dirent
    .byt BANK_FAT32
    bcc dir_end
    
    ldx #0
    bra dir_meta

dir_end:
    lda fat32_errno
    lda #EEOF
    bra exit2

err:
    lda fat32_errno
    cpx #$ff
    beq eof

    jsr err_msg
    lda #EIO
    bra exit2
.endproc

; *****************************************************************************
; Purpose...............: Writes a byte
; Input.................: r0        Value
; Output................: None
; Preparatory routines..: open
; Errors................: C         Set on error
; Preserved registers...: None 
; Credits...............: New implementation, not based on previous work
.proc write_byte
    ; Store context ID on stack
    pha
    
    ; Check alive
    jsr sdcard_check

    ; Set context
    pla
    jsr set_context
    bcc err

    ; Write byte
    lda r0
    jsr jsrfar
    .word fat32_write_byte
    .byt BANK_FAT32
    bcc err

exit:
    clc
    jmp driver_exit

err:
    jsr err_msg
    sec
    lda #EIO
    jmp driver_exit
.endproc

; *****************************************************************************
; Purpose...............: Closes a file
; Input.................: A         Context ID
; Output................: None
; Preparatory routines..: None
; Errors................: C         Set on error
;                         A         Error code
; Preserved registers...: None
; Credits...............: New implementation, not based on previous work
.proc close
    ; Save context on stack
    and #<(~$80) ; Clear bit 7 (dir flag)

    ; Set context
    jsr set_context
    bcc err

    ; Close file
    jsr jsrfar
    .word fat32_close
    .byt BANK_FAT32

    ; Free context
    jsr free_context

    clc
    jmp driver_exit

err:
    jsr err_msg
    sec
    lda #EIO
    jmp driver_exit
.endproc

; *****************************************************************************
; Purpose...............: Device specific I/O control commmands
; Input.................: A         Context ID
;                         r0        Device type
;                         r1        Command
;                         r2        Input length
;                         r3-4      Input data or buffer pointer
;                         r5        Input buffer bank
;                         r6-7      Output buffer pointer
;                         r8        Output buffer bank
;                         r9        Output buffer max len        
; Output................: A         Output len
; Preparatory routines..: None
; Errors................: C         Set on error
;                         A         Error code, according to driver function
;                                   documentation
; Preserved registers...: None
; Credits...............: New implementation, not based on previous work
.proc ioctl
    ; Assert device type
    lda r0
    cmp #DEVICETYPE_DISK
    bne exit

    ; Select command
    lda r1
    asl
    tax
    cpx #jmptbl_end-jmptbl
    bcs exit
    jmp (jmptbl,x)

jmptbl:
    .word ioctl_cd      ; 0
    .word ioctl_cp      ; 1
    .word ioctl_mv      ; 2
    .word ioctl_rm      ; 3
    .word ioctl_mkdir   ; 4
    .word ioctl_rmdir   ; 5
    .word ioctl_cwd     ; 6
jmptbl_end:

exit:
    lda #0
    clc
    jmp driver_exit

path_setup:
    lda r0
    pha
    lda r1
    pha
    lda r2
    pha
    lda r3
    sta r0
    lda r4
    sta r1
    lda r5
    sta r2
    jsr set_path
    pla
    sta r2
    pla
    sta r1
    pla
    sta r0
    rts

err:
    jsr err_msg
    jsr free_context
    sec
    jmp driver_exit
.endproc

.proc ioctl_cd
    ; Prepare
    jsr sdcard_check
    jsr ioctl::path_setup
    jsr new_context
    bcs :+
    jmp ioctl::err

    ; Call chdir
:   jsr jsrfar
    .word fat32_chdir
    .byt BANK_FAT32
    bcs :+
    jmp ioctl::err

    ; Exit
:   jsr free_context
    jmp ioctl::exit
.endproc

.proc ioctl_cp
    jmp ioctl::exit
.endproc

.proc ioctl_mv
    ; Prepare
    jsr sdcard_check
    jsr ioctl::path_setup

    ldy #0
:   lda (fat32_ptr),y
    beq :+
    iny
    bra :-
:   clc
    iny
    tya
    adc fat32_ptr
    sta fat32_ptr2
    lda fat32_ptr+1
    adc #0
    sta fat32_ptr2+1

    jsr new_context
    bcs :+
    jmp ioctl::err

    ; Call rename
:   jsr jsrfar
    .word fat32_rename
    .byt BANK_FAT32
    bcs :+
    jmp ioctl::err

    ; Exit
:   jsr free_context
    jmp ioctl::exit
.endproc

.proc ioctl_rm
    ; Prepare
    jsr sdcard_check
    jsr ioctl::path_setup
    jsr new_context
    bcs :+
    jmp ioctl::err

    ; Call delete
:   jsr jsrfar
    .word fat32_delete
    .byt BANK_FAT32
    bcs :+
    jmp ioctl::err

    ; Exit
:   jsr free_context
    jmp ioctl::exit
.endproc

.proc ioctl_mkdir
    ; Prepare
    jsr sdcard_check
    jsr ioctl::path_setup
    jsr new_context
    bcs :+
    jmp ioctl::err

    ; Call mkdir
:   jsr jsrfar
    .word fat32_mkdir
    .byt BANK_FAT32
    bcs :+
    jmp ioctl::err

    ; Exit
:   jsr free_context
    jmp ioctl::exit
.endproc

.proc ioctl_rmdir
    ; Prepare
    jsr sdcard_check
    jsr ioctl::path_setup
    jsr new_context
    bcs :+
    jmp ioctl::err

    ; Call rmdir
:   jsr jsrfar
    .word fat32_rmdir
    .byt BANK_FAT32
    bcs :+
    jmp ioctl::err

    ; Exit
:   jsr free_context
    jmp ioctl::exit
.endproc

.proc ioctl_cwd
    ; Reset tree
    jsr jsrfar
    .word fat32_open_tree
    .byt BANK_FAT32
    bcs :+
    jmp ioctl::err

:   stz zp_temp ; Path depth counter
depth:
    inc zp_temp

    jsr jsrfar
    .word fat32_walk_tree
    .byt BANK_FAT32
    bcs :+
    jmp ioctl::err

:   lda fat32_dirent+dirent::name
    cmp #'/'
    bne depth

    dec zp_temp
    beq rootdir
start_walking:
    jsr jsrfar
    .word fat32_open_tree
    .byt BANK_FAT32
    bcs :+
    jmp ioctl::err

:   ldy #1
walk:
    phy
    jsr jsrfar
    .word fat32_walk_tree
    .byt BANK_FAT32
    ply
    bcs :+
    jmp ioctl::err

:   cpy zp_temp
    beq print
    iny
    bra walk

print:
    lda #'/'
    jsr stdout_write
    ldy #0
:   lda fat32_dirent+dirent::name,y
    beq :+
    jsr stdout_write
    iny
    bra :-

:   dec zp_temp
    bne start_walking

exit:
    jmp ioctl::exit

rootdir:
    lda #'/'
    jsr stdout_write
    jmp ioctl::exit
.endproc

; *****************************************************************************
; Purpose...............: Returns a human readable string that identifies
;                         the driver
; Input.................: None
; Output................: r0-r1     String pointer
;                         r2        Memory bank
; Preparatory routines..: None
; Errors................: None
; Preserved registers...: None
; Credits...............: New implementation, not based on previous work
.proc driver_string
    lda #<name
    sta r0
    lda #>name
    sta r1
    stz r2
    jmp driver_exit

name:
    .byt "sdcard", 0
.endproc

; *****************************************************************************
; Purpose...............: End point for functions not yet implemented
; Input.................: None
; Output................: None
; Preparatory routines..: open
; Errors................: None
; Preserved registers...: None 
; Credits...............: New implementation, not based on previous work
.proc not_implemented
    clc
    jmp driver_exit
.endproc

; *****************************************************************************
; Purpose...............: Verifies that the SD card is initialized and still
;                         alive. If not it attempts to initialize the
;                         SD card.
; Input.................: None
; Output................: None
; Preparatory routines..: None
; Errors................: C         Set on error
; Preserved registers...: None
; Credits...............: This implementation is mostly taken from the
;                         x16-rom project, code released under BSD.
.proc sdcard_check
    bit no_sdcard_active
	bmi not_active

	; SD card was there - make sure it is still there
    jsr jsrfar
    .word sdcard_check_alive    ; cheap, not destructive
    .byt BANK_FAT32
	bcs yes

not_active:
    ; Clear shared vars
    ldx #<fat32_shared_vars_len
:	stz fat32_shared_vars+$ff,x
	dex
	bne :-

	ldx #0
:	stz fat32_shared_vars,x
	inx
	bne :-
    
	; no SD card was there - maybe there is now, so
	; try to init it
    jsr jsrfar
    .word sdcard_init   ; expensive, state destructive
    .byte BANK_FAT32
	bcc no

    jsr jsrfar
    .word fat32_init
    .byte BANK_FAT32

yes:
    lda #0
	bra end

no: lda #$80
end:	
    sta no_sdcard_active
    asl
	rts
.endproc

.proc set_path
   ; Copy path to kbuf, if not otherwise visible to the fat32 lib
    lda r1
    cmp #$a0
    bcc setname
    cmp #$c0
    bcs copypath
    ldx r2
    beq setname

copypath:
    ldx r0
    ldy r1
    lda r2
    jsr fetch_string
    lda #<kbuf
    sta fat32_ptr
    lda #>kbuf
    sta fat32_ptr+1
    bra exit

setname:
    lda r0
    sta fat32_ptr
    lda r1
    sta fat32_ptr+1
exit:
    rts
.endproc

.proc new_context
    lda #0
    jsr jsrfar
    .word fat32_alloc_context
    .byt BANK_FAT32
    bcc exit

    ; Set context
    jsr jsrfar
    .word fat32_set_context
    .byt BANK_FAT32

exit:
    rts
.endproc

.proc set_context
    jsr jsrfar
    .word fat32_set_context
    .byt BANK_FAT32
    rts
.endproc

.proc get_context
    jsr jsrfar
    .word fat32_get_context
    .byt BANK_FAT32
    rts
.endproc

.proc free_context
    jsr jsrfar
    .word fat32_get_context
    .byt BANK_FAT32

    jsr jsrfar
    .word fat32_free_context
    .byt BANK_FAT32

    rts
.endproc

.proc err_msg
    ldx fat32_errno
    dex
    ldy tbl,x
    beq exit
loop:
    lda err01,y
    beq exit
    jsr stderr_write
    iny
    bra loop
exit:
    rts

tbl:
    .byt err01-err01
    .byt err02-err01
    .byt err03-err01
    .byt err04-err01
    .byt err05-err01
    .byt err06-err01
    .byt err07-err01
    .byt err08-err01
    .byt err09-err01
    .byt err10-err01
    .byt err11-err01
    .byt err12-err01

    err01:  .byt "Read error", 13, 0
    err02:  .byt "Write error", 13, 0
    err03:  .byt "Invalid filename", 13, 0
    err04:  .byt "File exists", 13, 0
    err05:  .byt "Path not found",13,0
    err06:  .byt "File read only", 13,0
    err07:  .byt "Directory not empty",13,0
    err08:  .byt "No media", 13, 0
    err09:  .byt "No file system", 13,0
    err10:  .byt "File system inconsistent",13,0
    err11:  .byt "Write protect on", 13, 0
    err12:  .byt "Out of resources", 13, 0
.endproc

.segment "KRAM_SDCARD"
    no_sdcard_active: .res 1
    dirent_ptr: .res 2
