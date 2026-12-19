; ANT FARM - load-time helper (runs from INIT segments while the XEX loads)
; Copies the 3840-byte buffer at $9000 into VBXE RAM.
; Parameters (written by a preceding XEX segment):
;   $9FF0..$9FF2  destination VBXE address (lo, mid, hi)
;   $9FF3..$9FF4  length in bytes
; Uses $E0-$E9 and restores them afterwards.

        .setcpu "6502"
        .segment "LOADER"

ZB      = $E0
vb      = ZB+0          ; 2
sp      = ZB+2          ; 2
wp      = ZB+4          ; 2
tt      = ZB+6
NZ      = 7

PDST    = $9FF0
PLEN    = $9FF3

copy:
        ldx #NZ-1
@sv:    lda ZB,x
        sta save,x
        dex
        bpl @sv

        lda #$40
        sta vb
        lda #$D6
        sta vb+1
        jsr chk
        bcc @ok
        inc vb+1
        jsr chk
        bcs @out
@ok:    ldy #$1E                ; MEMAC_CONTROL: window $8000, 4K, CPU access
        lda #$88
        sta (vb),y
        lda #$00
        sta sp
        lda #$90
        sta sp+1
@loop:  lda PLEN
        ora PLEN+1
        beq @done
        lda PDST+1              ; bank = addr >> 12
        lsr
        lsr
        lsr
        lsr
        sta tt
        lda PDST+2
        asl
        asl
        asl
        asl
        ora tt
        ora #$80
        ldy #$1F
        sta (vb),y
        lda PDST
        sta wp
        lda PDST+1
        and #$0F
        ora #$80
        sta wp+1
        ldy #0
        lda (sp),y
        sta (wp),y
        inc sp
        bne :+
        inc sp+1
:       inc PDST
        bne :+
        inc PDST+1
        bne :+
        inc PDST+2
:       lda PLEN
        bne :+
        dec PLEN+1
:       dec PLEN
        jmp @loop
@done:  ldy #$1F
        lda #0
        sta (vb),y
@out:   ldx #NZ-1
@rs:    lda save,x
        sta ZB,x
        dex
        bpl @rs
        rts

chk:    ldy #0
        lda (vb),y
        cmp #$10
        bne @bad
        iny
        lda (vb),y
        and #$70
        cmp #$20
        bne @bad
        clc
        rts
@bad:   sec
        rts

save:   .res NZ
