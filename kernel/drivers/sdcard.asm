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
.include "fat32.inc"
.include "error.inc"

.export sdcard_dispatch

.import fat32_ptr, jsrfar

.code
; *****************************************************************************
; Purpose...............: SD card driver dispatch function
; Input.................: Y         Driver function ID
;                         Further input as required by the driver function
; Output................: According to driver function documentation
; Preparatory routines..: None
; Errors................: C         Set on error
;                         A         Error code, according to driver function
;                                   documentation
; Preserved registers...: None
; Credits...............: New implementation, not based on previous work
.proc sdcard_dispatch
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
    .word not_implemented           ; ID 26, driver_string
.endproc

.proc on_register
    lda #$80
    sta no_sdcard_active
    lda #DEVICE_READING | DEVICE_WRITING | DEVICE_APPENDING | DEVICE_SEEKING | DEVICE_BLOCKDEV
    rts
.endproc

; *****************************************************************************
; Purpose...............: Opens a file
; Input.................: A         Flags
;                         r0-r1     Pointer to file name
;                         r2        Path bank
; Output................: Y         Context ID
; Preparatory routines..: None
; Errors................: C         Set on error
;                         A         Error code, according to driver function
;                                   documentation
; Preserved registers...: None
; Credits...............: New implementation, not based on previous work
.proc open
    ; Save flags on stack
    pha 
    
    FAT32_BANKING_START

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
    
    ; Set file name
    lda r0
    sta fat32_ptr
    lda r1
    sta fat32_ptr+1

    ; Open file
    jsr jsrfar
    .word fat32_open
    .byt BANK_FAT32
    bcc err

    ply ; Get context ID from stack
    FAT32_BANKING_END
    pla ; Get flags from stack
    clc
    rts

err:
    ply ; Restore stack
    FAT32_BANKING_END
    pla ; Get flags from stack
    sec
    rts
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
    FAT32_BANKING_START

    ; Save context on stack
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

    FAT32_BANKING_END
    clc
    rts

err:
    pla
    FAT32_BANKING_END
    sec
    rts
.endproc

; *****************************************************************************
; Purpose...............: Reads a byte
; Input.................: A         Context ID
; Output................: A         Byte value
; Preparatory routines..: None
; Errors................: C         Set on error
;                         A         Error code
; Preserved registers...: None
; Credits...............: New implementation, not based on previous work
.proc read_byte
    FAT32_BANKING_START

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
    FAT32_BANKING_END
    clc
    rts

eof:
    lda #EEOF

exit2:
    FAT32_BANKING_END
    sec
    rts

err:
    cpx #$ff
    beq eof

    lda #EIO
    bra exit2
.endproc

.proc write_byte
    clc
    rts
.endproc

.proc not_implemented
    clc
    rts
.endproc

; *****************************************************************************
; Purpose...............: This function should be called before every
;                         access to the SD card
; Input.................: None
; Output................: None
; Preparatory routines..: None
; Errors................: C         Set on error
; Preserved registers...: None
; Credits...............: New implementation, not based on previous work
.proc sdcard_check
    bit no_sdcard_active
	bmi not_active

	; SD card was there - make sure it is still there
    jsr jsrfar
    .word sdcard_check_alive    ; cheap, not destructive
    .byt BANK_FAT32
	bcs yes

not_active:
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

.segment "K_LRAM"
    no_sdcard_active: .res 1



