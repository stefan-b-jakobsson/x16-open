.export kvswitch_tmp1
.export kvswitch_tmp2
.export keymap
.export kbuf
.exportzp imparm

.exportzp bank_save, fat32_bufptr, fat32_lfn_bufptr, fat32_ptr, fat32_ptr2, krn_ptr1, zp_temp
.export fat32_dirent, fat32_size, fat32_errno, fat32_readonly, skip_mask, fat32_shared_vars, fat32_shared_vars_len

.struct dirent               ; FILE             PARTITION
    name          .res 256   ; file name        partition name (if FAT32, else empty)
    attributes    .byte      ; file attributes  partition type
    start         .dword     ; start cluster    start LBA
    size          .dword     ; size in bytes    size in sectors
    mtime_year    .byte
    mtime_month   .byte
    mtime_day     .byte
    mtime_hours   .byte
    mtime_minutes .byte
    mtime_seconds .byte
.endstruct

.segment "K_ZP"
    zp_temp: .res 4
    imparm: .res 2
    bank_save: .res 1
    fat32_bufptr: .res 2
    fat32_lfn_bufptr: .res 2
    fat32_ptr: .res 2
    fat32_ptr2: .res 2
    krn_ptr1: .res 1

.segment "KRAM"
    kvswitch_tmp1: .res 1
    kvswitch_tmp2: .res 1

.segment "KRAM_KEYMAP"
    keymap: .res $500

.segment "KRAM_FAT"
fat32_shared_vars:
    fat32_dirent: .tag dirent
    fat32_size: .res 4
    fat32_errno: .res 1
    fat32_readonly: .res 1
    skip_mask: .res 1
fat32_shared_vars_len = * - fat32_shared_vars

.segment "K_BRAM"
    kbuf: .res 256
