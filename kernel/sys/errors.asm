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

.export error_writemsg

.import stderr_write

; *****************************************************************************
; Purpose...............: Writes a standard error message to STDERR
; Input.................: A         Error message
; Output................: None
; Preparatory routines..: file_open
; Errors................: C         Set on erro
;                         A         Error code, ENOTOPEN, EINVAL, EIO
; Registers affected....: P
; Credits...............: New implementation
.proc error_writemsg
    pha
    phy

    ; Validate input
    cmp #1
    bcc exit
    cmp #14
    bcs exit

    ; Get msg index
    tay
    lda msg_index-1,y
    tay

    ; Write error message to STDERR
:   lda error_messages,y
    beq cr
    jsr stderr_write
    iny
    bra :-

cr: lda #13
    jsr stderr_write

exit:
    ply
    pla
    rts
.endproc

msg_index:
    .byt 0
    .byt EMEMINUSE_msg-ENOMEM_msg
    .byt ENODEVSPC_msg-ENOMEM_msg
    .byt ENODEV_msg-ENOMEM_msg
    .byt EDEVBUSY_msg-ENOMEM_msg
    .byt ENOFILESPC_msg-ENOMEM_msg
    .byt ENOTFOUND_msg-ENOMEM_msg
    .byt ENOTFILE_msg-ENOMEM_msg
    .byt ENOTDIR_msg-ENOMEM_msg
    .byt ENOTOPEN_msg-ENOMEM_msg
    .byt EFILEOPEN_msg-ENOMEM_msg
    .byt EINVAL_msg-ENOMEM_msg
    .byt EIO_msg-ENOMEM_msg

error_messages:
ENOMEM_msg:
    .byt "Out of memory",0
EMEMINUSE_msg:
    .byt "Memory not free", 0
ENODEVSPC_msg:
    .byt "Too many devices", 0
ENODEV_msg:
    .byt "Device does not exist", 0
EDEVBUSY_msg:
    .byt "Device in use", 0
ENOFILESPC_msg:
    .byt "Too many files", 0
ENOTFOUND_msg:
    .byt "File not found", 0
ENOTFILE_msg:
    .byt "Path not a file", 0
ENOTDIR_msg:
    .byt "Path not a directory", 0
ENOTOPEN_msg:
    .byt "File not open", 0
EFILEOPEN_msg:
    .byt "File is open", 0
EINVAL_msg:
    .byt "Invalid operation", 0
EIO_msg:
    .byt "I/O error", 0
