;**********************************************************************
;
; Amstrad PCW8256/PCW8512 boot sequence (part 1)
; Disassembled and edited by Jacobn
; See https://www.chiark.greenend.org.uk/~jacobn/cpm/pcwboot.html
; 
;**********************************************************************
ORG 0002h
    LD      BC,83F3h
    ;
    ; Set up memory map.
memmaplp:
    OUT     (C),B
    
    DEC     C
    LD      A,B
    DEC     B
    ADD     A,A
    JR      NZ,memmaplp
    
    ; At this point, we have:
    ;   F3 = 83   standard block 3 0xC000..0xFFFF
    ;   F2 = 82   standard block 2 0x8000..0xBFFF
    ;   F1 = 81   standard block 1 0x4000..0x7FFF
    ;   F0 = 80   standard block 0 0x0000..0x3FFF
    LD      SP,FFF0h        ; stack below memory-mapped keyboard
    
    
    LD      A,9
    
    OUT     (0F8h),A        ; start drive motor(s)
    
    LD      DE,0732h        ; E = wait_for_disc loop variable
                            ; D affects no. beeps on error
    
    
    ; Sit around for about 100 seconds, prodding the
    ; FDC every so often to see if there's a disc.
wait_for_disc:
    LD      B,0C8h
    
    CALL    C,delay
    

    CALL    try_read
    
    
    DEC     E
    JP      P,wait_for_disc
    
    

    ; Timeout or error -- the bleeps of DOOM
error:
    LD      A,80h
    
    OUT     (0F7h),A        ; bright video
    
motor_off:
    LD      C,9             ; inc to func 10 => motors off
    
    ; This loop will cycle through
    ; { 10=motors off, 11=beeper on, 12=beeper off }
    ; with equal delay between each.
    ; Motors-off does nothing after the first time;
    ; the effect is to give a 1/3 beeper duty cycle.
    ; If D=7 on entry we get three beeps.
alarums:
    INC     C
    LD      A,C
    OUT     (0F8h),A
    
    LD      B,21h
    
    CALL    delay
    
    
    BIT     2,C             ; has C reached func 12 (beeper off)?
    
    JR      NZ,motor_off    ; yes, reset C
    
    DEC     D
    JR      NZ,alarums
    
    ; Wait for user to press space bar.
    LD      HL,0FFF5h       ; memory-mapped keyboard
    
    
    LD      (HL),A          ; A=10; ?
keyblp:
    BIT     7,(HL)          ; space bar
    
    JR      Z,keyblp
    
    INC     A               ; A=11; bleeper?
    OUT     (0F8h),A
    
    ; fall through:

    ; Do something with interrupts,
    ; then read a sector from the disc to 0F000h.
    ; If successful, does not return but executes
    ; boot sector from disc.
    ; Clobbers: A
    ; Reduces E by 2 (we're less patient with unsuccessful
    ; reads than total absence of disc).
fdc_read:
    DEC     E
    DEC     E
    LD      A,6             ; clear FDC terminal count
    
    OUT     (0F8h),A
    
    CALL    wait_clear
    

    DB      9               ; length of following:
    DB      66h             ; READ DATA,
                            ;     MT=0 (multi-track=0),
                            ;     MF=1 (MFM),
                            ;     SK=1 (skip del. addr mark)
    DB      0               ;   Head 0, unit 0
    DB      0               ;   Cylinder
    DB      0               ;   Head
    DB      1               ;   Record
    DB      2               ;   No. bytes in sector = 512
                            ;     (+MT,MF = 15 sectors)
    DB      1               ;   EOT (last sector in track)
    DB      2Ah             ;   GPL = gap length
    DB      0FFh            ;   DTL = data len (unused)

    ; control returns here:
    LD      HL,0F000h       ; stuff from FDC goes here
    
    
fdcrdy3:
    IN      A,(0)           ; FDC status register
    
    ADD     A,A
    JR      NC,fdcrdy3      ; wait for data register ready (b7)
    
    ADD     A,A
    JP      P,fdcdone       ; b5: 1=busy, 0=done (in which case jump)
    
    
    INI                     ; C => (HL)++, B--
    
    JR      NZ,fdcrdy3      ; while any bit in status[6:0]
    
    LD      A,H
    RRA                     ; b0 of H set? (HL=F1xx, F3xx, ...)
    JR      C,fdcrdy3       ; yes, loop back
    
fdcdone:
    LD      A,5             ; set FDC terminal count
    
    OUT     (0F8h),A        ; terminate FDC operation?
    
    CALL    fdcin           ; get status of read
    
    
    AND     0CBh            ; IC|NR|US = bad news
    
    RET     NZ              ; return if bad news
    LD      B,A             ; B=0
    LD      HL,0F010h       ; start of boot sector code
    
    
    ; Boot sector checksum
    ; Sum 512 bytes F000..F1FF, starting and ending
    ; at F010.
cklp:                       ; boot sector checksum
    INC     H
    ADD     A,(HL)
    DEC     H
    ADD     A,(HL)
    INC     L
    DJNZ    cklp            ; 256 times
    
    INC     A               ; sum should be 0FFh
    JR      NZ,error        ; oh dear. Complain
    
    ; Transfer control to boot sector!
    JP      (HL)

    ; Try to read and execute bootsector.
    ; If successful, does not return.
    ; Clobbers: A, BC, HL
    ; May decrement E
try_read:
    LD      C,80h           ; bright screen
    
    CALL    vid_fdc
    
    
    DB      5               ; length of:
    DB      3               ; SPECIFY
    DB      0Fh             ;   SRT (stepping rate time) = 1ms,
                            ;   HUT (head unload time) = 240ms
    DB      0FFh            ;   HLT (head load time) = 254ms,
                            ;   ND (non-DMA) = yes
    DB      7               ; RECALIBRATE (=> track 0)
    DB      0               ;   unit 0
;control returns here
    CALL    wait_int
    
    
    LD      B,0C8h
    
    JR      C,delay         ; delay and return to caller
                            ; if the results were bad

    CALL    fdc_read        ; Try to read and execute bootsector
    
    
    CALL    fdc_read        ; Once more for luck
    
    
    ; If we ended up here, we weren't successful
    ; reading the boot sector.
    LD      C,0             ; dark screen
    
    CALL    vid_fdc
    
    
    DB      3               ; length for:
    DB      0Fh             ;   SEEK
    DB      0               ;   head 0, unit 0
    DB      20              ;   NCN (cyl = track)
    ; control returns here

    ; Wait for interrupt, check return status.
    ; Carry set = bad, clear = ok.
    ; Clobbers: A, BC, HL
wait_int:                   ; wait for interrupt?
    CALL    fdc_int
    
    
    JR      NC,wait_int     ; NC => no interrupt
    ; A has ST0 from FDC response
    
    RLA                     ; bit 7 of ST0
    JR      C,wait_int      ; IC=1x: invalid command or
                            ; ready changed state during
    
    RLA                     ; bit 6 of ST0
    RET     C               ; IC=01: abnormal termination
                            ; else IC=00, normal termination
    LD      B,14h           ; delay then return to caller
    
    ; fall through to:

    ; Delay loop. B is length of delay.
    ; Clobbers: A. (Preserves carry.)
delay:
    LD      A,0B3h
    
delaylp:                    ; inner loop controlled by A
    EX      (SP),HL         ; beefy NOPs?
    EX      (SP),HL
    EX      (SP),HL
    EX      (SP),HL
    DEC     A
    JR      NZ,delaylp
    
    DJNZ    delay
    
    RET

    ; Sense/handle FDC interrupt
    ; None: flags = NC, Z (clobbers: A)
    ; Int: carry is set (clobbers: A, BC, HL)
fdc_int:
    IN      A,(0F8h)
    
    AND     20h             ; Disc controller interrupt status
    
    RET     Z               ; No interrupt, presumably
    ; Work out what the interrupt was.
    CALL    fdcout
    
    
    DB      1, 8            ; SENSE INTERRUPT STATUS
    
    ; fall through (with C=1) to:

    ; Pull response from FDC
    ; First byte returned in A
    ; C must be 1 (fdcout leaves it that way)
    ; Clobbers: A, B, HL
fdcin:
    LD      HL,fdc_response ; where FDC response data goes
    
    
fdcrdy2:
    IN      A,(0)           ; FDC status register
    
    ADD     A,A
    JR      NC,fdcrdy2      ; wait for data register ready
    
    LD      A,(fdc_response) ; first byte of FDC response
    

    RET     P               ; status:d6=0 => FDC wants data (ie done)
                            ; else d6=1, incoming data from FDC
    INI                     ; from C => (HL)++, B--
    
    EX      (SP),HL         ; wait for at least 12us
    EX      (SP),HL
    EX      (SP),HL
    EX      (SP),HL
    JR      fdcrdy2         ; more response data
    

    ; Change screen colour to C, wait for interrupt clear,
    ; then send FDC command.
    ; Clobbers: A, BC, HL?
vid_fdc:
    IN      A,(0F8h)
    
    AND     40h             ; Frame Flyback Time
    
    JR      Z,vid_fdc       ; wait for frame flyback
    
    LD      A,C
    OUT     (0F7h),A        ; video control
    
    ; fall through:
    
    ; Wait for an interrupt status to clear,
    ; then send FDC command.
    ; Clobbers: A, BC, HL?
wait_clear:
    CALL    fdc_int
    
    
    JR      C,wait_clear    ; NC => no interrupt
    
    ; fall through:

    ; Output a variable number of bytes to the FDC.
    ; Bytes are stored after CALL -- this function will
    ; modify return address.
    ; Side effect: sets C register to 1 (used elsewhere)
    ; Clobbers: A, BC
fdcout:
    EX      (SP),HL         ; return address in HL
    LD      B,(HL)          ; count of output data
    INC     HL              ; move ret addr over count
    EX      (SP),HL
    LD      C,1             ; FDC data register port
    
fdclp:
    EX      (SP),HL         ; return address in HL
fdcrdy:
    IN      A,(0)           ; FDC status register
    
    ADD     A,A
    JR      NC,fdcrdy       ; wait for data register ready (b7)
    
    JP      M,fdcrd         ; b6 set => incoming data
                            ; else OK to write data out:
    
    LD      A,(HL)          ; outgoing command byte
    OUT     (C),A           ; to data register
    
fdcrd:
    INC     HL              ; next command byte
    EX      (SP),HL         ; wait for at least 12us
    EX      (SP),HL
    EX      (SP),HL         ; return address now back on stack
    DJNZ    fdclp
    
    RET                     ; having skipped bytes
fdc_response:
    ; response bytes go here

