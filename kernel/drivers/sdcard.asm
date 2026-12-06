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
.import fat32_ptr, jsrfar, fat32_dirent, fat32_errno
.import fetch_string, kbuf
.import fat32_shared_vars, fat32_shared_vars_len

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
    .word not_implemented           ; ID 22, ioctl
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
    ; Backup flags on stack
    pha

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
    bra alive

setname:
    lda r0
    sta fat32_ptr
    lda r1
    sta fat32_ptr+1

alive:
    ; Check alive
    jsr sdcard_check

    ; Allocate context
    lda #0
    jsr jsrfar
    .word fat32_alloc_context
    .byt BANK_FAT32
    pha ; Save context ID on stack
    bcc err

    ; Set context
    jsr jsrfar
    .word fat32_set_context
    .byt BANK_FAT32
    bcc err

checkifdir:
    plx
    pla
    pha
    phx
    tax
    bit #FILE_IS_DIR
    bne isdir
    txa
    bit #FILE_FOR_WRITING
    bne createfile

isfile:
    ; Open file
    jsr jsrfar
    .word fat32_open
    .byt BANK_FAT32
    bcc err

getcontext:
    ply ; Get context ID from stack

exit:
    pla ; Get flags from stack
    clc
    jmp driver_exit

isdir:
    ; Open dir
    jsr jsrfar
    .word fat32_open_dir
    .byt BANK_FAT32
    bcc err

    pla ; Get context ID from stack
    ora #$80 ; Set bit 7 to mark as dir
    tay
    stz dirent_ptr
    stz dirent_ptr+1
    bra exit

createfile:
    sec ; Overwrite if exists
    jsr jsrfar
    .word fat32_create
    .byt BANK_FAT32
    bcs getcontext

err:
    pla ; Restore stack
    pla ; Get flags from stack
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

    ; Check if directory
    pla
    cmp #0
    bmi isdir

isfile:
    ; Set context
    jsr jsrfar
    .word fat32_set_context
    .byt BANK_FAT32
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
    bne dir_meta
    ldx dirent_ptr
    beq dir_fetch

dir_name:
    lda fat32_dirent,x
    beq :+
    inc dirent_ptr
    bra exit
:   stz dirent_ptr
    inc dirent_ptr+1
    bra exit

dir_meta:
    ldx dirent_ptr
    lda fat32_dirent+$100,x
    inc dirent_ptr
    ldx dirent_ptr
    cpx #15 ; metadata size
    bcc exit
    stz dirent_ptr
    stz dirent_ptr+1
    lda #0
    bra exit

dir_fetch:
    and #<(~$80) ; Clear context bit 7 (dir flag)

    ; Set context
    jsr jsrfar
    .word fat32_set_context
    .byt BANK_FAT32
    bcc err

    ; Read 
    jsr jsrfar
    .word fat32_read_dirent
    .byt BANK_FAT32
    bcc dir_end
    
    stz dirent_ptr
    stz dirent_ptr+1
    ldx #0
    bra dir_name

dir_end:
    lda fat32_errno
    lda #EEOF
    bra exit2

err:
    lda fat32_errno
    cpx #$ff
    beq eof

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
    jsr jsrfar
    .word fat32_set_context
    .byt BANK_FAT32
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
    sec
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
    pha

    ; Set context
    jsr jsrfar
    .word fat32_set_context
    .byt BANK_FAT32
    bcc err

    ; Close file
    jsr jsrfar
    .word fat32_close
    .byt BANK_FAT32

    ; Free context
    pla ; Get context from stack
    jsr jsrfar
    .word fat32_free_context
    .byt BANK_FAT32

    clc
    jmp driver_exit

err:
    pla
    sec
    jmp driver_exit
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

fat32_errors:
    .byt EOK            ; ERRNO_OK = 0
    .byt EIO            ; ERRNO_READ = 1
    .byt EIO            ; ERRNO_WRITE = 2
    .byt EIO            ; ERRNO_ILLEGAL_FILENAME = 3
    .byt EIO            ; ERRNO_FILE_EXISTS = 4
    .byt ENOTFOUND      ; ERRNO_FILE_NOT_FOUND = 5
    .byt EIO            ; ERRNO_FILE_READ_ONLY = 6
    .byt EIO            ; ERRNO_DIR_NOT_EMPTY = 7
    .byt EIO            ; ERRNO_NO_MEDIA = 8
    .byt EIO            ; ERRNO_NO_FS = 9
    .byt EIO            ; ERRNO_FS_INCONSISTENT = 10
    .byt EIO            ; ERRNO_WRITE_PROTECT_ON = 11
    .byt EIO            ; ERRNO_OUT_OF_RESOURCES = 12

.segment "KRAM_SDCARD"
    no_sdcard_active: .res 1
    dirent_ptr: .res 2
