;**********************************************************************
;
; Amstrad PCW8256/PCW8512 boot sequence (part 2)
; Disassembled and edited by Dirk Prins
; info@fornext.nl
; https://github.com/ForNextSoftwareDevelopment 
;
;**********************************************************************
;  
; 
;**********************************************************************
;
; Joyce PCW8256/PCW8512 Ports 
; 
;**********************************************************************
;
;
FDCSTATUS       EQU 00h     ; See next lines:
;b0     FDD 0 Busy
;b1     FDD 1 Busy
;b2     FDD 2 Busy
;b3     FDD 3 Busy
;b4     FDC Busy (still in command-, execution- or result-phase)
;b5     Execution Mode (still in execution-phase, non_DMA_only)
;b6     Data Input/Output (0=CPU->FDC, 1=FDC->CPU) (see b7)
;b7     Request For Master (1=ready for next byte) (see b6 for direction)
;
FDCDATA         EQU 01h     ; Floppy Disk Controller (FDC) data
;
; At this point, we have:
;   F0 = 80   standard block 0 0x0000..0x3FFF
;   F1 = 81   standard block 1 0x4000..0x7FFF
;   F2 = 82   standard block 2 0x8000..0xBFFF
;   F3 = 83   standard block 3 0xC000..0xFFFF
BANK0000        EQU F0H     ; Select bank for 0x0000
BANK4000        EQU F1H     ; Select bank for 0x4000
BANK8000        EQU F2H     ; Select bank for 0x8000
BANKC000        EQU F3H     ; Select bank for 0xC000
MEMCONTROL      EQU F4H     ; b7-b4: when set, force memory reads to access the same bank as writes for 0xC000, 0x0000, 0x8000, and 0x4000 respectively
MEMSTATUS       EQU F4H     ; As F8, with the proviso that b3-0 are reset when the port is read. Hence read to re-enable interrupts.
ROLRAMADDR      EQU F5H     ; Address of roller RAM. b7-5: bank (0-7). b4-1: address / 512.
SCRNVERTPOS     EQU F6H     ; Vertical screen position (pixel offset)
SCRNENABLE      EQU F7H     ; b7: reverse video. b6: screen enable.
SYSCONTROL      EQU F8H     ; See next lines:
;0      Terminate Bootstrap Mode
;1      Generate System Reset
;2      Connect Disc Interrupt to /NMI (disconnect from /INT)
;3      Connect Disc Interrupt to /INT (disconnect from /NMI)
;4      Disconnect Disc Interrupt from both /NMI and /INT
;5      Set Disc Controller Terminal Count
;6      Clear Disc Controller Terminal Count
;7      Drive Video Output
;8      Float Video Output
;9      Disc Motor(s) On
;10     Disc Motor(s) Off
;11     Bleeper On
;12     Bleeper Off
;13-15  No Effect
;
SYSSTATUS       EQU F8H     ; See next lines:
;b7     Undefined
;b6     Frame Flyback Time
;b5     Disc Controller Interrupt
;b4     50Hz / 60Hz Frame Rate Option
;b3     Undefined
;b2     Undefined
;b1     Undefined
;b0     Undefined
;
PARALLEL_IO     EQU FCH     ; I/O Matrix printer data
PARALLEL_CMD    EQU FDH     ; Matrix printer commands
PARALLEL_STAT   EQU FDH     ; Matrix printer status. b7 bailbar (1 in, 0 out), b2 paper found.
;
LINE_SCREEN     EQU F600H   ; Line Screen Area
;
FDC_TRACK       EQU F8D0H   ; FDC track number 
FDC_RESPONSE    EQU F8D1H   ; FDC response data   
;
KEYBOARD        EQU FFF5H   ; Memory mapped keyboard 
; 
STACKPOINTER    EQU FFF0H   ; Initial stack pointer
;
;**********************************************************************
;
; PCW information block 
; 
;**********************************************************************
;
; The PCW and Spectrum +3 can determine the format of a disc from a 16-byte record on track 0, head 0, physical sector 1:
;
;org F000h
;             db  00h, 00h, 28h, 09h, 02h, 01h, 03h, 02h, 0Ch, 16h, 00h, 00h, 00h, 00h, 00h, 5Eh
;  
; 
;DEFB   0                               ; format number 0 => SS SD, 3 => DS DD. Other values: 
                                        ; bad format.
                                        ; 1 and 2 are for the CPC formats, but those 
                                        ; formats don't have boot records anyway.
;DEFB   0                               ; sidedness, as in XDPB
;DEFB   40                              ; tracks/side
;DEFB   9                               ; sectors/track
;DEFB   2                               ; physical sector shift, psh in XDPB
;DEFB   1                               ; no. reserved tracks, off in XDPB
;DEFB   3                               ; block shift, bsh in XDPB
;DEFB   2                               ; no. directory blocks
;DEFB   12                              ; read/write gap length
;DEFB   22                              ; format gap length
;DEFB   0,0,0,0,0                       ; Unused
;DEFB   5EH                             ; checksum fiddle byte, used to indicate bootable discs
                                        ; Change this byte so that the 8-bit checksum of the sector is:
                                        ;   1 - sector contains a PCW9512 bootstrap  
                                        ;   3 - sector contains a Spectrum +3 bootstrap
                                        ; 255 - sector contains a PCW8256 bootstrap
                                        ; (the bootstrap code is in the remainder of the sector)
;                                        
;**********************************************************************
;
; Start of code 
; 
;**********************************************************************
;
org F010h
START:          ld sp,STACKPOINTER      ; Set stackpointer to initial value (below memory-mapped keyboard)
                ld a,ffh
                ld (FDC_TRACK),a        ; Set current track
                call INITSCREEN         ; Initialize screen
                ld hl,0000h             ; Init HL for pointer to EMS file (added with DE)
                push hl
                ld de,d000h             ; Ems (BIOS & CP/M) file to 0xD000 
                ld b,04h                ; Set counter to 4 (sectors)
START1:         call BLOCK_POINTER      ; Load 1 sector of the directory block (track 1, sector 1 to 4)
                djnz START1             ; Counter > 0 => do it again 
                call CHECK_EMS_FILE     ; Check if this directory block contains an EMS file
                jp nz, NO_BOOT_DISK     ; Goto error if no EMS file present
                pop de
START2:         ld b,10h                ; 
START3:         ld a,(hl)               ; Load first block pointer to EMS file
                or a
                jr z, START4            ; Error if invalid block pointer
                push hl
                ld l,a                  ; Block pointer to register L
                ld h,00h
                add hl,hl               ; Block pointer * 2
                call BLOCK_POINTER      ; Load 2 sectors (1 block)
                call BLOCK_POINTER
                call UPDATE_SCREEN      ; Horizontal line on screen
                pop hl
                inc hl
                djnz START3             ; All block pointers handled for this file entry ?
                ld hl,EMS_FILE_NAME + 11; Point to end of EMS file name
                inc (hl)
                push de
                call CHECK_EMS_FILE     ; Check if file entry is still the EMS file
                pop de
                jr z, START2            ; All file entries of this file done ?
START4:         call BRIGHT_SCREEN
                rst 00h                 ; Jump to 0000H (Loaded EMS file starts here)
; 
;**********************************************************************
;
; Check for EMS file in directory entries
; 
;**********************************************************************
;
CHECK_EMS_FILE: ld hl,d000h             ; Start address of the loaded file
                ld b,40h                ; Counter  
CHECK_EMS_FILE1:ld a,(hl)               ; Load 'User Number' of the file entry   
                and f0h                 ; 
                jr nz, CHECK_EMS_FILE5  ; No file, goto next block of 32 bytes (next file entry)
                push bc                 
                push hl
                ld de,000dh 
                add hl,de               ; HL points into loaded file            
                ld de,EMS_FILE_NAME + 12; DE points to the end of the EMS file type 'string' (EMS), the name is filled with 3FH 
                ld bc,0cffh
CHECK_EMS_FILE2:dec de                  
                ld a,(de)               ; Load file character of the file type 
                dec hl
                xor (hl)
                and c
                jr z, CHECK_EMS_FILE3   ; Equal ? then check next byte
                ld a,(de)               ; Load next byte from 'string', will now be 3FH if type matches
                cp 3fh
                jr nz, CHECK_EMS_FILE4  ; No match, try next file entry
                ld a,(hl)               ; Copy file name to EMS_FILE_NAME
                and c
                ld (de),a
                xor a
CHECK_EMS_FILE3:ld c,7fh                ; Check next byte for ASCII
                djnz CHECK_EMS_FILE2    ; Next byte
CHECK_EMS_FILE4:pop hl                  ; Check of entry done, Zero Flag = 1 if found
                pop bc
CHECK_EMS_FILE5:ld de,0010h             
                add hl,de               ; Skip 16 bytes 
                ret z                   ; Done
                add hl,de               ; Skip 16 bytes 
                djnz CHECK_EMS_FILE1    ; Done 64 times ?     
                or ffh
                ret
; 
;**********************************************************************
;
; Convert the given block pointer to track/sector in Register B and Register C    
; Then load this sector 
; Register L contains the block pointer * 2 
;
;**********************************************************************
;
BLOCK_POINTER:  push bc
                push hl
                ld bc,fff7h
                xor a                   ; Register A to 0x00
BLOCK_POINTER1: inc a
                add hl,bc
                jr c, BLOCK_POINTER1
                ld b,a
                ld a,l
                add a,0ah
                ld c,a
                ex de,hl
                call LOAD               ; Load 1 sector to address in registerpair HL, Register B contains the track number, Register C contains the sector number
                ex de,hl                ; Update load address to registerpair DE
                pop hl                  
                pop bc
                inc d
                inc d
                inc hl
                ret
; 
;**********************************************************************
;
; EMS file name
; 
;**********************************************************************
;
EMS_FILE_NAME:  db 3Fh, 3Fh, 3Fh, 3Fh, 3Fh, 3Fh, 3Fh, 3Fh, 45h, 4Dh, 53h, 00h    ; ASCII: ????????EMS.
; 
;**********************************************************************
;
;                       Init Screen 
; 
;**********************************************************************
;
INITSCREEN:     ld bc,5affh             ; Init screen area contents 
                ld hl,LINE_SCREEN
                ld de,0007h
INITSCREEN1:    ld (hl),c               ; Fill 0xFF to each 8th byte starting with 0xF600 to 0xF8D8 (Line Screen Area)
                inc hl
                ld (hl),d               ; Fill 0x00 to each 8th byte starting with 0xF601 to 0xF8D9 (Line Screen Area)
                add hl,de
                djnz INITSCREEN1
                ld hl,LINE_SCREEN
INITSCREEN2:    dec hl
                ld (hl),7bh             ; Fill 0x7B to each 2th byte starting with 0xF5FF down to 0xF401 (Roller-RAM)
                dec hl
                ld (hl),d               ; Fill 0x00 to each 2th byte starting with 0xF5FE down to 0xF400 (Roller-RAM)
                djnz INITSCREEN2
                ld a,h
                rrca
                out (ROLRAMADDR),a      ; Set block (3 = 0xC000) and offset (0x3400) to set the location of the Roller-RAM area => 0xF400
                xor a
                out (SCRNVERTPOS),a     ; Set vertical screen position to 0
                push hl
                pop ix
                ret
; 
;**********************************************************************
;
; Update screen
; 
;**********************************************************************
;
UPDATE_SCREEN:  push bc
                inc (ix+04h)            ; Update Roller Ram (draw horizontal line char)
                inc (ix+06h)
                ld bc,0008h             ; Goto next character
                add ix,bc
                pop bc
                ret
; 
;**********************************************************************
;
; Wait for (line) flyback 
; 
;**********************************************************************
;
WAITFLYBACK:    in a,(SYSSTATUS)        ; Wait for the start of the next Line Sync (Flyback)
                and 40h
                jr nz, WAITFLYBACK          
WAITFLYBACK1:   in a,(SYSSTATUS)
                and 40h
                jr z, WAITFLYBACK1
                ret
; 
;**********************************************************************
;
; Load from floppy 
; Register B contains the track number
; Register C contains the sector number
; 
;**********************************************************************
;
LOAD:           ld e,0ah                ; Try 10 times
LOAD1:          push bc
                ld c,40h                ; Enable screen
                call SET_FDC_TRACK
                jr c, LOAD3             ; Error, recalibrate drive
                pop bc
                call LOAD_SECTOR        ; Load 1 sector of 512 bytes
                call nz, LOAD_SECTOR    ; Retry if error
                ret z                   ; Return if OK
                push bc
                ld a,39                 ; Last track number 
                cp b
                jr nz, LOAD2            ; Set last track if not at last track
                rrca                    ; Otherwise goto track 19 ???
LOAD2:          ld b,a
                ld c,00h
                call SET_FDC_TRACK      ; Set new track (in register B) 
LOAD3:          call SEND_FDC           ; Send commands/arguments to FDC
                db 02h, 07h, 00h        ; Recalibrate drive 0 
                call WAIT_FDC_INT       ; Wait for FDC interrupt
                xor a                   ; Register A = 0x00
                ld (FDC_TRACK),a        ; Current track = 0x00
                pop bc
                dec e                    
                jr nz, LOAD1            ; Try again if register E > 0
; 
;**********************************************************************
;
; Boot disk not detected, wait for space to try again 
; 
;**********************************************************************
;
NO_BOOT_DISK:   call BRIGHT_SCREEN
                ld d,04h
NO_BOOT_DISK1:  ld bc,140bh
                call BEEPER_ON_OFF      ; Beeper on for a short time
                ld bc,500ch
                call BEEPER_ON_OFF      ; Beeper off for a longer time
                dec d                   ; 4 Times
                jr nz, NO_BOOT_DISK1
                ld hl,KEYBOARD          ; Get keyboard input
                ld (hl),a
NO_BOOT_DISK2:  bit 7,(hl)              ; Wait for SpaceBar
                jr z, NO_BOOT_DISK2
                inc a
                out (SYSCONTROL),a      ; Generate System Reset ???
BRIGHT_SCREEN:  call WAITFLYBACK
                ld a,80h                ; Bright video
                out (SCRNENABLE),a
                ld bc,010ah
; 
;**********************************************************************
;
; Switch beeper on/of for some time
; 
;**********************************************************************
;
BEEPER_ON_OFF:  ld a,c
                out (SYSCONTROL),a      ; Register A = 11 (beeper on) or 12 (beeper off)
                jr DELAY                ; Delay and return (register B determines delay time)
; 
;**********************************************************************
;
; Load Sector from floppy 
; Register B contains the track number
; Register C contains the sector number
;
;**********************************************************************
;
LOAD_SECTOR:    push bc
                push hl
                ld a,b
                ld (CYLHDSEC),a         ; Set cylinder (track)
                ld a,c
                ld (CYLHDSEC+2),a       ; Set sector
                ld a,06h                
                out (SYSCONTROL),a      ; Clear disc controller terminal count
                call SEND_FDC           ; Set drive, cylinder, head and sector for read
                db 09h                  ; Number of commands/arguments 
                db 66h, 00h,            ; Read Drive 0, multi-track=0, MFM, skip deleted-data address mark (set if sectors with deleted DAM shall be skipped)
CYLHDSEC:       db 00h, 00h, 00h        ; Cylinder 0, Head 0, Sector 0   
                db 02h                  ; Bytes per sector (512 bytes) 
                db 09h                  ; Last sector (sectors per track)
                db 2Ah                  ; Gap 3 length
                db FFh                  ; Data length
                ld d,02h                ; 2 * 256 bytes
LOAD_SECTOR1:   in a,(FDCSTATUS)        ; Read FDC status register
                add a,a
                jr nc, LOAD_SECTOR1     ; Wait for data register ready (b7)
                add a,a
                jp p, LOAD_SECTOR2      ; b5: 1=busy, 0=done (in which case jump)
                ini                     ; C => (HL)++, B--
                jr nz, LOAD_SECTOR1     ; while any bit in status[6:0]
                dec d
                jr nz, LOAD_SECTOR1     ; next 256 bytes
LOAD_SECTOR2:   ld a,05h                ; Set FDC terminal count
                out (SYSCONTROL),a      ; Terminate FDC operation ???
                call CHK_FDC_STATUS1    ; Get status of read
                and cbh                 ; Interrupt| Not Ready | Busy = bad news
                pop hl
                pop bc
                ret
; 
;**********************************************************************
;
; Set track of floppy drive 
; Register B contains the track number
; 
;**********************************************************************
;
SET_FDC_TRACK:  ld a,(FDC_TRACK)        ; Load current track
                cp b                    ; Compare to destiny track 
                ret z                   ; Return if the same
                ld a,b                  
                ld (FDC_TRACK),a        ; Update current track
                call WAITFLYBACK        ; Wait for Line Flyback
                ld a,c
                out (SCRNENABLE),a      ; Enable Video
                ld a,b
                ld (CYLINDER),a         ; Insert cylinder (track)
                call SEND_FDC           ; Init Floppy, set head to track originally in register B,  (0x03, 0xAF, 0x03, 0x0F, 0x00, 0x00), these are Specify and Seek, see NEC uPD765 datasheet 
                db 06h                  ; Number of commands/arguments for floppy controller 
                db 03h, AFh, 03h        ; Specify 
                db 0Fh, 00h             ; Seek drive 0, head 0 
CYLINDER:       db 00h                  ; Seek track 
; 
;**********************************************************************
;
; Wait for FDC interrupt
; 
;**********************************************************************
;
WAIT_FDC_INT:   push hl
WAIT_FDC_INT1:  call CHK_FDC_STATUS     ; Check for FDC interrupt
                jr nc, WAIT_FDC_INT1    ; Wait for ready after interrupt
                rla
                jr c, WAIT_FDC_INT1     ; Check data direction
                pop hl
                rla
                ret c
                ld b,03h
; 
;**********************************************************************
;
; Delay 
; 
;**********************************************************************
;
DELAY:          ld a,b3h                ; 179 times
DELAY1:         ex (sp),hl              ; Wait for at least 12us
                ex (sp),hl
                ex (sp),hl
                ex (sp),hl
                dec a
                jr nz, DELAY1
                djnz DELAY
                ret
; 
;**********************************************************************
;
; Check for FDC status 
; 
;**********************************************************************
;
CHK_FDC_STATUS: in a,(SYSSTATUS)        ; Check Floppy Disk Controller (FDC) interrupt
                and 20h
                ret z                   ; Return if no FDC interrupt happened
                call SEND_FDC2          ; Send FDC command (0x08 = Sense Interrupt Status)
                db 01h, 08h             ; Lenght (0x01) and command (0x08) 
CHK_FDC_STATUS1:ld hl,FDC_RESPONSE      ; Where FDC response data goes
CHK_FDC_STATUS2:in a,(FDCSTATUS)        ; Get status from FDC 
                add a,a
                jr nc, CHK_FDC_STATUS2  ; Check for FDC ready
                ld a,(FDC_RESPONSE)     ; first byte of FDC response
                ret p                   ; status: b6=0 => FDC wants data (so is done for now)
                                        ;         b6=1 => incoming data from FDC
                ini                     ; from C => (HL)++, B--
                ex (sp),hl              ; Wait for at least 12us
                ex (sp),hl
                ex (sp),hl
                ex (sp),hl
                jr CHK_FDC_STATUS2      ; More response data
; 
;**********************************************************************
;
; Send Commands To Floppy Device Controller 
; 
;**********************************************************************
;
SEND_FDC:       push hl
SEND_FDC1:      call CHK_FDC_STATUS     ; Check if FDC interrupt
                jr c, SEND_FDC1         ; Wait for end of interrupt
                pop hl
SEND_FDC2:      ex (sp),hl              ; HL to number of FDC commands (return address from call)
                ld b,(hl)               ; Number of commands in B register
                inc hl                  ; HL point to first command
                ex (sp),hl              ; Exchange HL with 'return address' entry
                ld c,01h                ; Register C points to data port of FDC
SEND_FDC3:      ex (sp),hl              ; Exchange HL with content of SP again
SEND_FDC4:      in a,(FDCSTATUS)        ; Get status from FDC
                add a,a
                jr nc, SEND_FDC4        ; Check ready for command (b7 = 1) => if not, check again 
                jp m, SEND_FDC5         ; Check for incoming data (b6 = 1) => if not, load and write command 
                ld a,(hl)               ; Load command(argument)
                out (c),a               ; Command to FDCDATA (register C = 0x01)
SEND_FDC5:      inc hl                  ; HL point to next command(argument)
                ex (sp),hl              ; Wait for at least 12us
                ex (sp),hl
                ex (sp),hl              ; Return address now back on stack
                djnz SEND_FDC3          ; Next command
                ret                     
; 
;**********************************************************************
;
; Checksum ? 
; 
;**********************************************************************
;
                db  CFh                 ; Checksum ?

