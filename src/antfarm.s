; =====================================================================
;  ANT FARM  -  an ant colony simulator for the Atari 8-bit with VBXE
;  ca65 source.  Target: 64K Atari XL/XE + VBXE (FX core 1.2x)
;
;  Display: VBXE overlay, 336x200 "wide" 256-colour mode, double
;  buffered.  All drawing is done by the VBXE blitter from a pristine
;  background buffer (sand, tunnels, sky) plus 13x13 object sprites.
; =====================================================================
        .setcpu "6502"

; ---------------------------------------------------------------- OS
RTCLOK  = $12           ; $12 $13 $14
ATRACT  = $4D
SDMCTL  = $022F
COLOR4  = $02C8
CHBAS   = $02F4
CH      = $02FC
STICK0  = $0278
STRIG0  = $0284
CONSOL  = $D01F
PALREG  = $D014
RANDOM  = $D20A
VCOUNT  = $D40B
SETVBV  = $E45C
XITVBV  = $E462
CIOV    = $E456
ICCOM   = $0342
ICBAL   = $0344
ICBLL   = $0348

; ---------------------------------------------------------------- VBXE (offsets from base $D640/$D740)
VX_VC   = $00           ; W video control / R core version
VX_XDL0 = $01
VX_CSEL = $04
VX_PSEL = $05
VX_CR   = $06
VX_CG   = $07
VX_CB   = $08
VX_BLA  = $10           ; blit list address (3)
VX_BLST = $13           ; W start / R busy
VX_MEMB = $1D
VX_MEMC = $1E
VX_MEMS = $1F

WIN     = $8000         ; MEMAC A window (4K)

; VBXE memory map (high bytes of 24-bit addresses)
BGHI    = $00           ; background  $000000
BF0HI   = $02           ; buffer 0    $020000
BF1HI   = $04           ; buffer 1    $040000
XDLA    = $060000
XDLB    = $060020
CHAIN0  = $061000       ; bank $61
CHAIN1  = $062000       ; bank $62
IMMB    = $063000       ; bank $63
FONTV   = $064000       ; 128 glyphs x 64 bytes
SPRV    = $066000       ; sprites 13x13
SKYV    = $06E000       ; 320x37 sky strip
SCRATCH = $072000       ; dump target for idle blits

; BCB field offsets
B_SRC   = 0
B_SRCSY = 3
B_SRCSX = 5
B_DST   = 6
B_DSTSY = 9
B_DSTSX = 11
B_W     = 12
B_H     = 14
B_AND   = 15
B_XOR   = 16
B_CTL   = 20

; chain layout
NST     = 8             ; stamp slots
NDP     = 16            ; dirty-rect slots
NOBJ    = 56            ; object slots (24 items + 32 ants)
B_STI   = 0
B_DPI   = NST
B_RSI   = NST+NDP
B_DRI   = NST+NDP+NOBJ
NBCB    = NST+NDP+NOBJ*2

; ---------------------------------------------------------------- geometry
SCRW    = 336
IX0     = 8
IX1     = 327
SURF_Y  = 43            ; first sand row (top 20% is surface/sky)
IY1     = 189
GY0     = 44            ; dig grid origin
GCOLS   = 80
GROWS   = 36
DUG_TARGET = 1152       ; 40% of 2880 cells

; ---------------------------------------------------------------- sim constants
MAXANT  = 32
MAXNODE = 200
MAXITEM = 24
OBJ_ANT = 24            ; first object slot for ants

NONE    = $FF
; node state / type
NS_FREE = 0
NS_PLAN = 1
NS_DUG  = 2
NT_TUN  = 0
NT_NURS = 1
NT_STORE= 2
NT_ROOT = 3
; item types
IT_BROOD= 1
IT_FOOD = 2             ; stored in a chamber
IT_SURF = 3             ; lying on the surface
; ant movement modes
MV_NONE = 0
MV_TUN  = 1
MV_SEG  = 2
MV_SURF = 3
MV_DUEL = 4
; jobs
J_IDLE  = 0
J_DIG   = 1
J_FORAGE= 2
J_WANDER= 3
J_QUEEN = 4
J_FIGHT = 5
J_DUEL  = 6
J_DEAD  = 7
J_CELEB = 8
; carry
C_NONE  = 0
C_DIRT  = 1
C_FOOD  = 2
; phases
PH_RUN  = 0
PH_BATTLE = 1
PH_CELEB= 2
PH_END  = 3
; where
W_SURF  = 0
W_TUN   = 1

SPD_WORK  = 98
SPD_QUEEN = 64
SPD_FIGHT = 115
DIGRATE   = 7
LOAD      = 8
EGG_T     = 300
LARVA_T   = 420
PUPA_T    = 420
LAYGAP    = 160
FOODGAP   = 200
MOUND_MAX = 16

        .include "../build/assets.inc"

; =====================================================================
        .segment "ZEROPAGE"
vb:     .res 2          ; VBXE register base
win:    .res 2          ; MEMAC write pointer
bp:     .res 2          ; BCB pointer in window
ptr:    .res 2
ptr2:   .res 2
t0:     .res 1
t1:     .res 1
t2:     .res 1
t3:     .res 1
t4:     .res 1
t5:     .res 1
t6:     .res 1
t7:     .res 1
va0:    .res 1
va1:    .res 1
va2:    .res 1
vbank:  .res 1
off0:   .res 1
off1:   .res 1
off2:   .res 1
ox:     .res 2          ; generic x (16)
oy:     .res 1
m1:     .res 1
m2:     .res 1
savx:   .res 1
chain:  .res 1
fx:     .res 2          ; fill / text params
fy:     .res 1
fw:     .res 2
fh:     .res 1
fcol:   .res 1
fbase:  .res 1
tx:     .res 2          ; target point
ty:     .res 1
str:    .res 2
cur:    .res 1          ; current colony
nd:     .res 1          ; node scratch
it:     .res 1          ; item scratch
q0:     .res 1
q1:     .res 1
q2:     .res 1
q3:     .res 1
sv1:    .res 1
sv2:    .res 1

; =====================================================================
        .segment "CODE"

        .export start
start:
        cld
        jsr detect_vbxe
        bcc @ok
        jmp no_vbxe
@ok:    jsr clear_bss
        lda #0
        sta SDMCTL              ; ANTIC playfield off - VBXE does the display
        sta COLOR4
        lda #180                ; celebrate 3 s (NTSC)
        sta celeb_j
        lda #120
        sta end_j
        lda PALREG
        and #$0E
        bne :+
        lda #150                ; PAL
        sta celeb_j
        lda #100
        sta end_j
:       jsr vbxe_init
        lda #0
        sta gmode
        sta status_on
menu_entry:
        jsr menu
        jsr round_init
; ---------------------------------------------------------------- main loop
main_loop:
        jsr wait_tick
        lda #0
        sta ATRACT
        lda front
        eor #1
        sta chain
        jsr build_chain         ; draw the state from the previous tick
        jsr start_chain
        jsr read_keys
        bcc :+
        jsr blit_wait
        jmp menu_entry
:       jsr sim_tick            ; runs while the blitter draws
        jsr blit_wait
        jsr status_update
        jsr flip_now
        ; end-of-round checks
        lda phase
        cmp #PH_CELEB
        bne @n1
        jsr elapsed
        cmp celeb_j
        bcc main_loop
        jsr round_init
        jmp main_loop
@n1:    cmp #PH_END
        bne main_loop
        jsr elapsed
        cmp end_j
        bcc main_loop
        jsr round_init
        jmp main_loop

; A = jiffies since phase_t0 (saturating at 255)
elapsed:
        sec
        lda RTCLOK+2
        sbc phase_t0
        sta t0
        lda RTCLOK+1
        sbc phase_t0+1
        beq :+
        lda #255
        rts
:       lda t0
        rts

; wait until a vertical blank has passed since the last flip, so the
; VBXE has latched the new XDL before we draw into the old buffer
wait_tick:
        lda flip_tick
:       cmp RTCLOK+2
        beq :-
        rts

; show the buffer just drawn (chain).  The XDL address is written in the
; visible part of the frame (never close to vblank), so it is always
; picked up at the next frame start.
flip_now:
:       lda VCOUNT
        cmp #112                ; lines 224+ : wait for the next frame
        bcs :-
        lda chain
        sta front
        jsr show_front
        lda RTCLOK+2
        sta flip_tick
        rts

; C=1 -> return to menu
read_keys:
        lda CONSOL
        and #7
        cmp last_consol
        beq @none
        sta last_consol
        tax
        and #2                  ; SELECT
        bne :+
        sec
        rts
:       txa
        and #4                  ; OPTION toggles status line
        bne @none
        lda status_on
        eor #1
        sta status_on
        lda #1
        sta status_dirty
@none:  clc
        rts

xdl_l:  .byte <XDLA, <XDLB
xdl_m:  .byte >XDLA, >XDLB
xdl_h:  .byte ^XDLA, ^XDLB

; ---------------------------------------------------------------- no VBXE
no_vbxe:
        ldx #0
        lda #9
        sta ICCOM,x
        lda #<msg_novbxe
        sta ICBAL,x
        lda #>msg_novbxe
        sta ICBAL+1,x
        lda #40
        sta ICBLL,x
        lda #0
        sta ICBLL+1,x
        jsr CIOV
:       jmp :-
msg_novbxe: .byte "ANT FARM needs a VBXE (FX 1.2x core).", $9B

detect_vbxe:
        lda #$40
        sta vb
        lda #$D6
        sta vb+1
        jsr @chk
        bcc @y
        inc vb+1
        jsr @chk
@y:     rts
@chk:   ldy #0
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

clear_bss:
        lda #<__BSS_RUN__
        sta ptr
        lda #>__BSS_RUN__
        sta ptr+1
        ldx #>(__BSS_SIZE__+255)
        ldy #0
        tya
:       sta (ptr),y
        iny
        bne :-
        inc ptr+1
        dex
        bne :-
        rts
        .import __BSS_RUN__, __BSS_SIZE__

; =====================================================================
;  VBXE low level
; =====================================================================
vbxe_init:
        ldy #VX_MEMC
        lda #$88                ; window at $8000, 4K, CPU enabled
        sta (vb),y
        ldy #VX_MEMB
        lda #0
        sta (vb),y
        ; palette 1
        ldy #VX_PSEL
        lda #1
        sta (vb),y
        ldy #VX_CSEL
        lda #0
        sta (vb),y
        ldx #0
@pl:    ldy #VX_CR
        lda pal_r,x
        sta (vb),y
        iny
        lda pal_g,x
        sta (vb),y
        iny
        lda pal_b,x
        sta (vb),y
        inx
        cpx #80
        bne @pl
        ; XDLs
        lda #<XDLA
        sta va0
        lda #>XDLA
        sta va1
        lda #^XDLA
        sta va2
        jsr vram_seek
        ldx #0
:       lda xdl_tpl,x
        jsr vput
        inx
        cpx #XDL_LEN
        bne :-
        lda #<XDLB
        sta va0
        jsr vram_seek
        ldx #0
:       lda xdl_tpl,x
        cpx #XDL_ADRH
        bne :+
        lda #BF1HI
:       jsr vput
        inx
        cpx #XDL_LEN
        bne :--
        jsr font_init
        ; show buffer 0
        lda #0
        sta front
        jsr show_front
        ldy #VX_VC
        lda #0                  ; overlay off until the menu is drawn
        sta (vb),y
        rts

show_front:
        ldx front
        ldy #VX_XDL0
        lda xdl_l,x
        sta (vb),y
        iny
        lda xdl_m,x
        sta (vb),y
        iny
        lda xdl_h,x
        sta (vb),y
        rts

; XDL: 20 blank lines, then 200 lines of 336-wide overlay (palette 1)
xdl_tpl:
        .word $0034             ; OVOFF|MAPOFF|RPTL
        .byte 19
        .word $8862             ; GMON|RPTL|OVADR|ATT|END
        .byte 199
        .byte 0, 0
XDL_ADRH = * - xdl_tpl
        .byte BF0HI
        .word SCRW
        .byte $12, $FF          ; wide, overlay palette 1 / overlay priority
XDL_LEN = * - xdl_tpl

; expand the OS font (CHBAS) into a 0/$FF glyph atlas in VBXE RAM
font_init:
        lda #<FONTV
        sta va0
        lda #>FONTV
        sta va1
        lda #^FONTV
        sta va2
        jsr vram_seek
        lda #0
        sta ptr
        lda CHBAS
        sta ptr+1
        lda #4
        sta t3                  ; 4 pages = 128 glyphs
@pg:    ldy #0
@by:    lda (ptr),y
        sta t2
        sty t4
        ldx #8
@bit:   asl t2
        lda #0
        bcc :+
        lda #$FF
:       jsr vput
        dex
        bne @bit
        ldy t4
        iny
        bne @by
        inc ptr+1
        dec t3
        bne @pg
        rts

; select MEMAC bank A (preserves X)
set_bank:
        ora #$80
        ldy #VX_MEMS
        sta (vb),y
        rts

; seek window to VBXE address va0..va2 (preserves X)
vram_seek:
        lda va1
        lsr
        lsr
        lsr
        lsr
        sta vbank
        lda va2
        asl
        asl
        asl
        asl
        ora vbank
        sta vbank
        jsr set_bank
        lda va0
        sta win
        lda va1
        and #$0F
        ora #>WIN
        sta win+1
        rts

; write A to VBXE RAM and advance (preserves X)
vput:
        ldy #0
        sta (win),y
        inc win
        bne @x
        inc win+1
        lda win+1
        cmp #>WIN+$10
        bne @x
        lda #>WIN
        sta win+1
        inc vbank
        lda vbank
        jsr set_bank
@x:     rts

blit_wait:
        ldy #VX_BLST
:       lda (vb),y
        bne :-
        rts

; run the 21-byte BCB in ibcb immediately (preserves X)
blit_imm:
        jsr blit_wait
        lda #$63
        jsr set_bank
        ldy #20
:       lda ibcb,y
        sta WIN,y
        dey
        bpl :-
        ldy #VX_BLA
        lda #<IMMB
        sta (vb),y
        iny
        lda #>IMMB
        sta (vb),y
        iny
        lda #^IMMB
        sta (vb),y
        iny
        lda #1
        sta (vb),y
        jmp blit_wait

start_chain:
        ldx chain
        ldy #VX_BLA
        lda #0
        sta (vb),y
        iny
        lda chain_m,x
        sta (vb),y
        iny
        lda #$06
        sta (vb),y
        iny
        lda #1
        sta (vb),y
        rts
chain_m:   .byte >CHAIN0, >CHAIN1
chain_bank:.byte $61, $62
buf_hi:    .byte BF0HI, BF1HI

; screen offset of (ox, oy) -> off0..2 (preserves X)
calc_off:
        ldy oy
        clc
        lda rowl,y
        adc ox
        sta off0
        lda rowm,y
        adc ox+1
        sta off1
        lda rowh,y
        adc #0
        sta off2
        rts

; reset ibcb to defaults: step 336/1 both, masks $FF/0, mode 0
ibcb_default:
        ldy #20
        lda #0
:       sta ibcb,y
        dey
        bpl :-
        lda #<SCRW
        sta ibcb+B_SRCSY
        sta ibcb+B_DSTSY
        lda #>SCRW
        sta ibcb+B_SRCSY+1
        sta ibcb+B_DSTSY+1
        lda #1
        sta ibcb+B_SRCSX
        sta ibcb+B_DSTSX
        lda #$FF
        sta ibcb+B_AND
        rts

; fill rect fx,fy,fw,fh with fcol into buffer fbase (hi byte)
fill_rect:
        jsr ibcb_default
        lda fx
        sta ox
        lda fx+1
        sta ox+1
        lda fy
        sta oy
        jsr calc_off
        lda off0
        sta ibcb+B_DST
        lda off1
        sta ibcb+B_DST+1
        lda off2
        clc
        adc fbase
        sta ibcb+B_DST+2
        jsr set_wh
        lda #0
        sta ibcb+B_AND
        lda fcol
        sta ibcb+B_XOR
        jmp blit_imm

set_wh:
        sec
        lda fw
        sbc #1
        sta ibcb+B_W
        lda fw+1
        sbc #0
        sta ibcb+B_W+1
        ldx fh
        dex
        stx ibcb+B_H
        rts

; copy rect fx,fy,fw,fh from BG to buffer fbase
copy_rect:
        jsr ibcb_default
        lda fx
        sta ox
        lda fx+1
        sta ox+1
        lda fy
        sta oy
        jsr calc_off
        lda off0
        sta ibcb+B_SRC
        sta ibcb+B_DST
        lda off1
        sta ibcb+B_SRC+1
        sta ibcb+B_DST+1
        lda off2
        sta ibcb+B_SRC+2
        clc
        adc fbase
        sta ibcb+B_DST+2
        jsr set_wh
        jmp blit_imm

; draw sprite A at top-left (fx,fy) into fbase (transparent)
draw_sprite_imm:
        tax
        jsr ibcb_default
        lda spr_l,x
        sta ibcb+B_SRC
        lda spr_m,x
        sta ibcb+B_SRC+1
        lda spr_h,x
        sta ibcb+B_SRC+2
        lda #13
        sta ibcb+B_SRCSY
        lda #0
        sta ibcb+B_SRCSY+1
        lda #13
        sta fw
        lda #0
        sta fw+1
        lda #13
        sta fh
        jsr set_wh
        lda fx
        sta ox
        lda fx+1
        sta ox+1
        lda fy
        sta oy
        jsr calc_off
        lda off0
        sta ibcb+B_DST
        lda off1
        sta ibcb+B_DST+1
        lda off2
        clc
        adc fbase
        sta ibcb+B_DST+2
        lda #1
        sta ibcb+B_CTL
        jmp blit_imm

; draw zero-terminated ASCII string (str) at fx,fy, colour fcol, into fbase
draw_text:
        ldy #0
        sty t5
@lp:    ldy t5
        lda (str),y
        bne :+
        rts
:       jsr ascii_to_int
        jsr draw_glyph
        inc t5
        clc
        lda fx
        adc #8
        sta fx
        bcc @lp
        inc fx+1
        jmp @lp

ascii_to_int:
        cmp #32
        bcs :+
        adc #64
        rts
:       cmp #96
        bcs :+
        sec
        sbc #32
:       rts

; glyph A (internal code) at fx,fy
draw_glyph:
        sta t6
        jsr ibcb_default
        lda #0
        sta t7
        lda t6                  ; src = FONTV + code*64
        asl
        rol t7
        asl
        rol t7
        asl
        rol t7
        asl
        rol t7
        asl
        rol t7
        asl
        rol t7
        sta ibcb+B_SRC
        lda t7
        clc
        adc #>FONTV
        sta ibcb+B_SRC+1
        lda #^FONTV
        sta ibcb+B_SRC+2
        lda #8
        sta ibcb+B_SRCSY
        lda #0
        sta ibcb+B_SRCSY+1
        lda #7
        sta ibcb+B_W
        sta ibcb+B_H
        lda fcol
        sta ibcb+B_AND
        lda fx
        sta ox
        lda fx+1
        sta ox+1
        lda fy
        sta oy
        jsr calc_off
        lda off0
        sta ibcb+B_DST
        lda off1
        sta ibcb+B_DST+1
        lda off2
        clc
        adc fbase
        sta ibcb+B_DST+2
        lda #1
        sta ibcb+B_CTL
        jmp blit_imm

; big text (3x) using the OS font directly, fill blits per pixel
draw_text_big:
        ldy #0
        sty t5
@lp:    ldy t5
        lda (str),y
        bne :+
        rts
:       jsr ascii_to_int
        sta t6
        lda #0
        sta ptr
        lda t6
        asl
        asl
        asl
        sta ptr
        lda t6
        lsr
        lsr
        lsr
        lsr
        lsr
        clc
        adc CHBAS
        sta ptr+1
        lda fy
        sta q3
        lda #0
        sta q0                  ; row
@row:   ldy q0
        lda (ptr),y
        sta q1
        lda fx
        sta q2
        lda fx+1
        pha
        ldx #8
@px:    asl q1
        bcc @skip
        txa
        pha
        lda fy
        pha
        lda #3
        sta fw
        sta fh
        lda #0
        sta fw+1
        jsr fill_rect
        pla
        sta fy
        pla
        tax
@skip:  clc
        lda fx
        adc #3
        sta fx
        bcc :+
        inc fx+1
:       dex
        bne @px
        lda q2
        sta fx
        pla
        sta fx+1
        clc
        lda fy
        adc #3
        sta fy
        inc q0
        lda q0
        cmp #8
        bne @row
        lda q3
        sta fy
        clc
        lda fx
        adc #24
        sta fx
        bcc :+
        inc fx+1
:       inc t5
        jmp @lp

; =====================================================================
;  Scene generation (background buffer)
; =====================================================================
gen_scene:
        ; whole screen frame colour
        lda #BGHI
        sta fbase
        lda #0
        sta fx
        sta fx+1
        sta fy
        lda #<SCRW
        sta fw
        lda #>SCRW
        sta fw+1
        lda #200
        sta fh
        lda #17
        sta fcol
        jsr fill_rect
        ; outer highlight lines
        lda #1
        sta fh
        lda #18
        sta fcol
        jsr fill_rect           ; top row
        lda #<SCRW
        sta fw
        lda #199
        sta fy
        lda #19
        sta fcol
        jsr fill_rect           ; bottom row (shadow)
        ; inner dark rim (5,4)-(330,190)
        lda #5
        sta fx
        lda #4
        sta fy
        lda #<(326)
        sta fw
        lda #>(326)
        sta fw+1
        lda #187
        sta fh
        lda #19
        sta fcol
        jsr fill_rect
        lda #6
        sta fx
        lda #5
        sta fy
        lda #<324
        sta fw
        lda #>324
        sta fw+1
        lda #185
        sta fh
        lda #16
        sta fcol
        jsr fill_rect
        ; sky strip
        jsr ibcb_default
        lda #<SKYV
        sta ibcb+B_SRC
        lda #>SKYV
        sta ibcb+B_SRC+1
        lda #^SKYV
        sta ibcb+B_SRC+2
        lda #<320
        sta ibcb+B_SRCSY
        lda #>320
        sta ibcb+B_SRCSY+1
        lda #IX0
        sta ox
        lda #0
        sta ox+1
        lda #6
        sta oy
        jsr calc_off
        lda off0
        sta ibcb+B_DST
        lda off1
        sta ibcb+B_DST+1
        lda off2
        sta ibcb+B_DST+2
        lda #<319
        sta ibcb+B_W
        lda #>319
        sta ibcb+B_W+1
        lda #36
        sta ibcb+B_H
        jsr blit_imm
        ; sand, pixel by pixel with grain
        lda #SURF_Y
        sta oy
@row:   lda #IX0
        sta ox
        lda #0
        sta ox+1
        jsr calc_off
        lda off0
        sta va0
        lda off1
        sta va1
        lda off2
        sta va2
        jsr vram_seek
        lda RANDOM              ; per-row tint (gentle strata)
        and #$30
        sta t1
        lda #<320
        sta t2
        lda #>320
        sta t3
@px:    lda RANDOM
        and #$0F
        ora t1
        tax
        lda sandtab,x
        jsr vput
        lda t2
        bne :+
        dec t3
:       dec t2
        lda t2
        ora t3
        bne @px
        inc oy
        lda oy
        cmp #IY1+1
        bne @row
        rts

sandtab:
        .byte 32,32,32,32,32,32,33,33,34,34,32,35,37,32,33,36
        .byte 32,32,32,33,33,33,32,34,34,32,37,35,33,32,32,34
        .byte 32,32,34,32,32,34,32,33,34,32,32,35,32,37,34,32
        .byte 32,32,32,32,33,32,32,34,32,33,32,32,35,34,37,32

; copy BG to both buffers
bg_to_buffers:
        lda #0
        sta fx
        sta fx+1
        sta fy
        lda #<SCRW
        sta fw
        lda #>SCRW
        sta fw+1
        lda #200
        sta fh
        lda #BF0HI
        sta fbase
        jsr copy_rect
        lda #BF1HI
        sta fbase
        jmp copy_rect

; =====================================================================
;  Blit chains
; =====================================================================
; write the default templates into chain c (A)
chain_init:
        sta chain
        tax
        lda chain_bank,x
        jsr set_bank
        ldx #0
@lp:    lda bcbl,x
        sta bp
        lda bcbh,x
        sta bp+1
        ; choose template
        ldy #0
        cpx #B_DPI
        bcc @t
        ldy #21
        cpx #B_RSI
        bcc @t
        ldy #42
        cpx #B_DRI
        bcc @t
        ldy #63
@t:     sty t0
        ldy #0
@cp:    sty t1
        ldy t0
        lda bcb_tpl,y
        ldy t1
        sta (bp),y
        inc t0
        iny
        cpy #21
        bne @cp
        inx
        cpx #NBCB
        bne @lp
        ; last BCB: no NEXT
        lda bcbl+NBCB-1
        sta bp
        lda bcbh+NBCB-1
        sta bp+1
        ldy #B_CTL
        lda #$01
        sta (bp),y
        ; shadows
        ldx chain
        lda shbase,x
        tax
        ldy #NOBJ
        lda #0
:       sta sh_act,x
        sta sh_spr,x
        inx
        dey
        bne :-
        ldx chain
        lda #0
        sta st_prev,x
        sta dp_prev,x
        rts

shbase: .byte 0, NOBJ

bcb_tpl:
        ; stamp: src sprites (step 13), dst scratch, mode 1 | next
        .faraddr SPRV
        .word 13
        .byte 1
        .faraddr SCRATCH
        .word SCRW
        .byte 1
        .word 0
        .byte 0, $FF, 0, 0, 0, 0, $09
        ; dirty: BG -> scratch, mode 0 | next
        .faraddr 0
        .word SCRW
        .byte 1
        .faraddr SCRATCH
        .word SCRW
        .byte 1
        .word 0
        .byte 0, $FF, 0, 0, 0, 0, $08
        ; restore: BG -> scratch 13x13, mode 0 | next
        .faraddr 0
        .word SCRW
        .byte 1
        .faraddr SCRATCH
        .word SCRW
        .byte 1
        .word 12
        .byte 12, $FF, 0, 0, 0, 0, $08
        ; draw: sprite -> scratch 13x13, mode 1 | next
        .faraddr SPRV
        .word 13
        .byte 1
        .faraddr SCRATCH
        .word SCRW
        .byte 1
        .word 12
        .byte 12, $FF, 0, 0, 0, 0, $09

; point bp at BCB X
bcb_at:
        lda bcbl,x
        sta bp
        lda bcbh,x
        sta bp+1
        rts

; set dst of BCB at bp to SCRATCH
dst_scratch:
        ldy #B_DST
        lda #<SCRATCH
        sta (bp),y
        iny
        lda #>SCRATCH
        sta (bp),y
        iny
        lda #^SCRATCH
        sta (bp),y
        rts

build_chain:
        ldx chain
        lda buf_hi,x
        sta t7
        lda chain_bank,x
        jsr set_bank
        ; ---- stamps
        ldx #0
@st:    cpx nst
        bcs @st_idle
        jsr bcb_at
        stx savx
        ; src
        ldy #B_SRC
        lda st_s0,x
        sta (bp),y
        iny
        lda st_s1,x
        sta (bp),y
        iny
        lda st_s2,x
        sta (bp),y
        ; dst = BG + off
        ldy #B_DST
        lda st_o0,x
        sta (bp),y
        iny
        lda st_o1,x
        sta (bp),y
        iny
        lda st_o2,x
        sta (bp),y
        ldy #B_W
        lda st_w,x
        sta (bp),y
        ldy #B_H
        lda st_h,x
        sta (bp),y
        iny                     ; AND
        lda st_and,x
        sta (bp),y
        iny                     ; XOR
        lda st_xor,x
        sta (bp),y
        ldy #B_CTL
        lda st_ctl,x
        sta (bp),y
        inx
        cpx #NST
        bne @st
        jmp @dp
@st_idle:
        ldy chain
        txa
        cmp st_prev,y
        bcs @st_next
        jsr bcb_at
        jsr dst_scratch
@st_next:
        inx
        cpx #NST
        bne @st
@dp:    ldx chain
        lda nst
        sta st_prev,x
        ; ---- dirty rects: pending (from previous frame) + this frame's stamps
        lda #0
        sta q0                  ; dirty slot counter
        ldx #0
@pd:    cpx pend_n
        bcs @pd_done
        lda pd_o0,x
        sta off0
        lda pd_o1,x
        sta off1
        lda pd_o2,x
        sta off2
        lda pd_w,x
        sta t2
        lda pd_h,x
        sta t3
        jsr put_dirty
        inx
        bne @pd
@pd_done:
        ldx #0
@sd:    cpx nst
        bcs @sd_done
        lda st_o0,x
        sta off0
        sta pd_o0,x
        lda st_o1,x
        sta off1
        sta pd_o1,x
        lda st_o2,x
        sta off2
        sta pd_o2,x
        lda st_w,x
        sta t2
        sta pd_w,x
        lda st_h,x
        sta t3
        sta pd_h,x
        jsr put_dirty
        inx
        bne @sd
@sd_done:
        lda nst
        sta pend_n
        lda #0
        sta nst
        ; idle the rest
        ldx chain
        lda dp_prev,x
        sta t4
        lda q0
        sta dp_prev,x
        ldx q0
@di:    cpx t4
        bcs @objs
        txa
        clc
        adc #B_DPI
        tax
        jsr bcb_at
        jsr dst_scratch
        txa
        sec
        sbc #B_DPI
        tax
        inx
        bne @di
        ; ---- objects
@objs:  ldx chain
        lda shbase,x
        sta q1                  ; shadow index base
        lda #0
        sta q2                  ; object slot
@ob:    ldx q2
        cpx #OBJ_ANT
        bcs @ant
        lda it_act,x
        bne :+
        jmp @inactive
:       lda it_spr,x
        sta t6
        lda it_xl,x
        sta ox
        lda it_xh,x
        sta ox+1
        lda it_y,x
        sta oy
        jmp @have
@ant:   lda a_act-OBJ_ANT,x
        bne :+
        jmp @inactive
:       lda a_spr-OBJ_ANT,x
        sta t6
        lda a_xl-OBJ_ANT,x
        sta ox
        lda a_xh-OBJ_ANT,x
        sta ox+1
        lda a_y-OBJ_ANT,x
        sta oy
        lda a_job-OBJ_ANT,x     ; duelling ants jiggle
        cmp #J_DUEL
        bne @have
        lda RTCLOK+2
        lsr
        lsr
        and #1
        clc
        adc ox
        sta ox
        bcc @have
        inc ox+1
@have:  txa
        clc
        adc q1
        tay                     ; shadow index
        lda sh_act,y
        beq @changed
        lda ox
        cmp sh_xl,y
        bne @changed
        lda oy
        cmp sh_y,y
        bne @changed
        lda t6
        cmp sh_spr,y
        bne @changed
        lda ox+1
        cmp sh_xh,y
        bne @changed
        jmp @next
@changed:
        lda ox
        sta sh_xl,y
        lda ox+1
        sta sh_xh,y
        lda oy
        sta sh_y,y
        lda t6
        sta sh_spr,y
        ; top-left = centre - 6
        sec
        lda ox
        sbc #6
        sta ox
        bcs :+
        dec ox+1
:       lda oy
        sbc #6
        sta oy
        sty savx
        jsr calc_off
        ldx savx
        lda sh_act,x
        beq @norestore
        ; restore BCB <- old position
        lda q2
        clc
        adc #B_RSI
        tay
        lda bcbl,y
        sta bp
        lda bcbh,y
        sta bp+1
        ldy #B_SRC
        lda sh_o0,x
        sta (bp),y
        ldy #B_DST
        sta (bp),y
        ldy #B_SRC+1
        lda sh_o1,x
        sta (bp),y
        ldy #B_DST+1
        sta (bp),y
        ldy #B_SRC+2
        lda sh_o2,x
        sta (bp),y
        clc
        adc t7
        ldy #B_DST+2
        sta (bp),y
@norestore:
        lda #1
        sta sh_act,x
        lda off0
        sta sh_o0,x
        lda off1
        sta sh_o1,x
        lda off2
        sta sh_o2,x
        ; draw BCB
        lda q2
        clc
        adc #B_DRI
        tay
        lda bcbl,y
        sta bp
        lda bcbh,y
        sta bp+1
        ldx t6
        ldy #B_SRC
        lda spr_l,x
        sta (bp),y
        iny
        lda spr_m,x
        sta (bp),y
        iny
        lda spr_h,x
        sta (bp),y
        ldy #B_DST
        lda off0
        sta (bp),y
        iny
        lda off1
        sta (bp),y
        iny
        lda off2
        clc
        adc t7
        sta (bp),y
        jmp @next
@inactive:
        txa
        clc
        adc q1
        tax
        lda sh_act,x
        beq @next
        lda #0
        sta sh_act,x            ; restore BCB keeps erasing the old spot
        lda q2
        clc
        adc #B_DRI
        tax
        jsr bcb_at
        jsr dst_scratch
@next:  inc q2
        lda q2
        cmp #NOBJ
        beq :+
        jmp @ob
:       rts

; write dirty BCB number q0 : rect off0..2 (BG offset), w-1 in t2, h-1 in t3
put_dirty:
        stx savx
        lda q0
        clc
        adc #B_DPI
        tax
        jsr bcb_at
        ldy #B_SRC
        lda off0
        sta (bp),y
        ldy #B_DST
        sta (bp),y
        ldy #B_SRC+1
        lda off1
        sta (bp),y
        ldy #B_DST+1
        sta (bp),y
        ldy #B_SRC+2
        lda off2
        sta (bp),y
        clc
        adc t7
        ldy #B_DST+2
        sta (bp),y
        ldy #B_W
        lda t2
        sta (bp),y
        ldy #B_H
        lda t3
        sta (bp),y
        inc q0
        ldx savx
        rts


; =====================================================================
;  Stamps (writes into the background) and the dig grid
; =====================================================================
; brush stamp centred at (ox,oy). C=1 if queue full.
add_brush:
        ldx nst
        cpx #NST
        bcc :+
        rts
:       lda oy
        sec
        sbc #3
        sta t0                  ; top
        lda #0
        sta t1                  ; rows skipped
        lda t0
        cmp #SURF_Y
        bcs @noclip
        lda #SURF_Y
        sec
        sbc t0
        sta t1
        cmp #7
        bcc :+
        clc                     ; fully above ground: nothing to do
        rts
:       lda #SURF_Y
        sta t0
@noclip:
        ; src = brush + (3+skip)*13 + 3
        lda RANDOM
        and #1
        clc
        adc #SPR_BRUSH0
        tay
        lda t1
        clc
        adc #3
        tax                     ; rows
        lda #3
:       clc
        adc #13
        dex
        bne :-
        ldx nst
        clc
        adc spr_l,y
        sta st_s0,x
        lda spr_m,y
        adc #0
        sta st_s1,x
        lda spr_h,y
        adc #0
        sta st_s2,x
        ; dst
        lda oy
        pha
        lda ox
        pha
        lda ox+1
        pha
        sec
        lda ox
        sbc #3
        sta ox
        bcs :+
        dec ox+1
:       lda t0
        sta oy
        jsr calc_off
        pla
        sta ox+1
        pla
        sta ox
        pla
        sta oy
        ldx nst
        lda off0
        sta st_o0,x
        lda off1
        sta st_o1,x
        lda off2
        sta st_o2,x
        lda #6
        sta st_w,x
        lda #6
        sec
        sbc t1
        sta st_h,x
        lda #$FF
        sta st_and,x
        lda #0
        sta st_xor,x
        lda #$09
        sta st_ctl,x
        inc nst
        clc
        rts

; 1x1 fill at (ox,oy) colour A. C=1 if queue full
add_fill:
        ldx nst
        cpx #NST
        bcc :+
        rts
:       sta st_xor,x
        jsr calc_off
        ldx nst
        lda off0
        sta st_o0,x
        lda off1
        sta st_o1,x
        lda off2
        sta st_o2,x
        lda #0
        sta st_w,x
        sta st_h,x
        sta st_and,x
        sta st_s0,x
        sta st_s1,x
        sta st_s2,x
        lda #$08
        sta st_ctl,x
        inc nst
        clc
        rts

; mark grid cells touched by a stamp at (ox,oy)
mark_grid:
        lda oy
        sec
        sbc #GY0+1
        jsr @row
        lda oy
        sec
        sbc #GY0-1
@row:   bcc @x
        cmp #GROWS*4
        bcs @x
        lsr
        lsr
        sta t4
        sec
        lda ox
        sbc #IX0+1
        sta t0
        lda ox+1
        sbc #0
        jsr @col
        sec
        lda ox
        sbc #IX0-1
        sta t0
        lda ox+1
        sbc #0
@col:   bcc @x
        lsr
        ror t0
        lsr
        ror t0
        lda t0
        cmp #GCOLS
        bcs @x
        jsr grid_ptr
        ldy #0
        lda (ptr),y
        cmp #1
        beq @x
        lda #1
        sta (ptr),y
        inc dug
        bne @x
        inc dug+1
@x:     rts

; ptr = grid + row(t4)*80 + col(t0)
grid_ptr:
        ldy t4
        clc
        lda g80l,y
        adc t0
        sta ptr
        lda g80h,y
        adc #0
        sta ptr+1
        rts

; ground y at x (ox) -> A   (SURF_Y - mound height)
ground_y:
        sec
        lda ox
        sbc #IX0
        sta ptr
        lda ox+1
        sbc #0
        sta ptr+1
        clc
        lda ptr
        adc #<hmap
        sta ptr
        lda ptr+1
        adc #>hmap
        sta ptr+1
        ldy #0
        lda #SURF_Y
        sec
        sbc (ptr),y
        rts

; drop a grain of excavated sand at x (ox). Uses colony 'cur' entrance.
mound_add:
        ; keep the entrance hole open: |x - ent| <= 2 -> push outside
        jsr ent_dist            ; t0 = |x-ent| (clamped 255), C=1 if x>=ent
        lda t0
        cmp #3
        bcs @ok
        bcc @push
@push:  ldx cur
        lda col_entl,x
        sta ox
        lda col_enth,x
        sta ox+1
        lda RANDOM
        bmi :+
        clc
        lda ox
        adc #3
        sta ox
        bcc @ok
        inc ox+1
        bne @ok
:       sec
        lda ox
        sbc #3
        sta ox
        bcs @ok
        dec ox+1
@ok:    ; index = x-8
        sec
        lda ox
        sbc #IX0
        sta t2
        lda ox+1
        sbc #0
        sta t3
        lda #24
        sta q3                  ; settle iterations
@settle:
        jsr hptr                ; ptr -> hmap[t2/t3]
        ldy #1
        lda (ptr),y
        sta t5                  ; right
        lda ptr
        bne :+
        dec ptr+1
:       dec ptr
        ldy #0
        lda (ptr),y
        sta t4                  ; left
        iny
        lda (ptr),y
        sta t6                  ; here
        ; left lower by 2+?
        lda t4
        clc
        adc #1
        cmp t6
        bcs @tryr
        jsr dec_t23
        jsr hole_check
        bcc @cont
        jsr inc_t23
        jmp @done
@tryr:  lda t5
        clc
        adc #1
        cmp t6
        bcs @done
        jsr inc_t23
        jsr hole_check
        bcc @cont
        jsr dec_t23
        jmp @done
@cont:  dec q3
        bne @settle
@done:  jsr hptr
        ldy #0
        lda (ptr),y
        cmp #MOUND_MAX
        bcs @x
        clc
        adc #1
        sta (ptr),y
        sta t6
        ; pixel at (t2+8, SURF_Y - h)
        clc
        lda t2
        adc #IX0
        sta ox
        lda t3
        adc #0
        sta ox+1
        lda #SURF_Y
        sec
        sbc t6
        sta oy
        lda RANDOM
        and #7
        tax
        lda moundc,x
        jsr add_fill
@x:     rts
moundc: .byte 32,33,34,32,35,33,32,34

hptr:   clc
        lda t2
        adc #<hmap
        sta ptr
        lda t3
        adc #>hmap
        sta ptr+1
        rts
inc_t23:
        inc t2
        bne :+
        inc t3
:       rts
dec_t23:
        lda t2
        bne :+
        dec t3
:       dec t2
        rts
; C=1 if column t2/t3 is inside an entrance hole or outside interior
hole_check:
        lda t3
        bmi @bad
        beq :+
        lda t2
        cmp #<(320-2)
        bcs @bad
:       lda t3
        bne :+
        lda t2
        cmp #2
        bcc @bad
:       clc
        lda t2
        adc #IX0
        sta ox
        lda t3
        adc #0
        sta ox+1
        jsr ent_dist
        lda t0
        cmp #3
        bcc @bad
        clc
        rts
@bad:   sec
        rts

; t0 = min over colonies of |ox - entrance| (saturated 255)
ent_dist:
        lda #255
        sta t0
        ldx #0
@lp:    cpx ncol
        bcs @x
        sec
        lda ox
        sbc col_entl,x
        sta t6
        lda ox+1
        sbc col_enth,x
        bcs @pos
        ; negative -> negate
        eor #$FF
        sta t7
        lda t6
        eor #$FF
        clc
        adc #1
        sta t6
        lda t7
        adc #0
@pos:   bne @nx                 ; >= 256
        lda t6
        cmp t0
        bcs @nx
        sta t0
@nx:    inx
        bne @lp
@x:     rts

; =====================================================================
;  Utility maths
; =====================================================================
; A = (RANDOM * A) >> 8   (preserves X)
rnd_n:  sta m2
        lda RANDOM
        sta m1
; m1*m2 -> A (hi), m1 (lo)   (preserves X)
mul8:   lda #0
        ldy #8
        lsr m1
@l:     bcc :+
        clc
        adc m2
:       ror
        ror m1
        dey
        bne @l
        rts

; ox = random in [fx, fx+fw)  (fw 16-bit, < 512)
rnd_range16:
        lda RANDOM
        sta q0
        sta m1
        lda fw
        sta m2
        jsr mul8
        sta q1                  ; (r*wl)>>8
        lda q0
        sta m1
        lda fw+1
        sta m2
        jsr mul8                ; r*wh -> A:m1 ; wh<=1 so A=0
        clc
        lda m1
        adc q1
        sta ox
        lda #0
        adc #0
        sta ox+1
        clc
        lda ox
        adc fx
        sta ox
        lda ox+1
        adc fx+1
        sta ox+1
        rts

; =====================================================================
;  Round setup
; =====================================================================
round_init:
        jsr blit_wait
        lda #0
        sta flipreq
        jsr clear_sim
        jsr gen_scene
        jsr bg_to_buffers
        lda #0
        jsr chain_init
        lda #1
        jsr chain_init
        lda #1
        sta status_dirty
        lda #$FF
        sta status_last
        sta status_last+1
        ; colonies
        lda gmode
        cmp #2
        beq @battle
        lda #1
        sta ncol
        lda gmode
        sta col_clr
        lda #<IX0
        sta col_xminl
        lda #>IX0
        sta col_xminh
        lda #<IX1
        sta col_xmaxl
        lda #>IX1
        sta col_xmaxh
        lda #<100               ; entrance 100..235
        sta fx
        lda #0
        sta fx+1
        lda #136
        sta fw
        lda #0
        sta fw+1
        jsr rnd_range16
        ldx #0
        jsr colony_setup
        lda #24
        sta pop_cap
        lda #0
        sta t0
        ldx #0
        jsr spawn_start
        jmp @done
@battle:
        lda #2
        sta ncol
        lda #0
        sta col_clr
        lda #1
        sta col_clr+1
        lda #<IX0
        sta col_xminl
        lda #>IX0
        sta col_xminh
        lda #<167
        sta col_xmaxl
        lda #>167
        sta col_xmaxh
        lda #<168
        sta col_xminl+1
        lda #>168
        sta col_xminh+1
        lda #<IX1
        sta col_xmaxl+1
        lda #>IX1
        sta col_xmaxh+1
        lda #50
        sta fx
        lda #0
        sta fx+1
        lda #60
        sta fw
        lda #0
        sta fw+1
        jsr rnd_range16
        ldx #0
        jsr colony_setup
        lda #<226
        sta fx
        lda #>226
        sta fx+1
        jsr rnd_range16
        ldx #1
        jsr colony_setup
        lda #12
        sta pop_cap
        lda #0
        sta t0
        ldx #0
        jsr spawn_start
        lda #0
        sta t0
        ldx #1
        jsr spawn_start
@done:  lda #PH_RUN
        sta phase
        lda #60
        sta food_tim
        lda #0
        sta front
        jsr show_front
        lda RTCLOK+2
        sta flip_tick
        rts

clear_sim:
        lda #0
        ldx #0
:       sta a_act,x
        inx
        cpx #MAXANT
        bne :-
        ldx #0
:       sta it_act,x
        inx
        cpx #MAXITEM
        bne :-
        ldx #0
:       sta n_st,x
        sta n_res,x
        inx
        cpx #MAXNODE
        bne :-
        sta n_count
        sta nst
        sta pend_n
        sta dug
        sta dug+1
        ldx #0
:       sta colvars,x
        inx
        cpx #COLVARS_LEN
        bne :-
        ; grid
        lda #<grid
        sta ptr
        lda #>grid
        sta ptr+1
        ldx #>(GCOLS*GROWS+255)
        ldy #0
        tya
:       sta (ptr),y
        iny
        bne :-
        inc ptr+1
        dex
        bne :-
        ; mound height map
        ldx #0
:       sta hmap,x
        sta hmap+160,x
        inx
        cpx #160
        bne :-
        rts

; colony X: entrance at ox. Creates root + first shaft node.
colony_setup:
        stx cur
        lda #4                  ; founding queen lays 4 eggs without food
        sta col_resv,x
        lda ox
        sta col_entl,x
        lda ox+1
        sta col_enth,x
        jsr node_alloc          ; Y = node
        tya
        ldx cur
        sta col_root,x
        lda ox
        sta n_xl,y
        lda ox+1
        sta n_xh,y
        lda #SURF_Y-4
        sta n_y,y
        tya
        sta n_par,y
        lda #0
        sta n_dep,y
        lda #NT_ROOT
        sta n_typ,y
        lda #NS_DUG
        sta n_st,y
        lda cur
        sta n_col,y
        sty nd
        ; founding plan: two shaft nodes then the first nursery
        lda #SURF_Y+12
        jsr @shaft
        lda #SURF_Y+26
        jsr @shaft
        ; nursery sideways, towards the middle of the colony's area
        ldx cur
        lda #24
        sta t0
        lda gmode
        cmp #2
        bne @rnd
        cpx #0
        beq @side
        bne @neg
@rnd:   lda RANDOM
        bpl @side
@neg:   lda #<-24
        sta t0
@side:  ldy nd
        lda #0
        bit t0
        bpl :+
        lda #$FF
:       sta t1
        clc
        lda n_xl,y
        adc t0
        sta tx
        lda n_xh,y
        adc t1
        sta tx+1
        lda #SURF_Y+30
        sta ty
        lda #NT_NURS
        sta q3
        jmp make_node

@shaft: sta ty
        lda RANDOM
        and #3
        sec
        sbc #1
        sta t0
        ldy cur
        lda #0
        bit t0
        bpl :+
        lda #$FF
:       sta t1
        clc
        lda col_entl,y
        adc t0
        sta tx
        lda col_enth,y
        adc t1
        sta tx+1
        lda #0
        sta q3
        jsr make_node
        sty nd
        rts

; Y = new node (cleared); C=1 if none
node_alloc:
        ldy n_count
        cpy #MAXNODE
        bcs @x
        inc n_count
        lda #0
        sta n_res,y
        sta n_prog,y
        sta n_cp,y
        sta n_slots,y
        sta n_cnt,y
        clc
@x:     rts

; n_len[Y] = max(|dx|,|dy|) between node Y and its parent X
set_len:
        sec
        lda n_xl,y
        sbc n_xl,x
        bpl :+
        eor #$FF
        clc
        adc #1
:       sta t1
        sec
        lda n_y,y
        sbc n_y,x
        bpl :+
        eor #$FF
        clc
        adc #1
:       cmp t1
        bcs :+
        lda t1
:       sta n_len,y
        rts

; spawn queen + t0 workers for colony X on the surface
spawn_start:
        stx cur
        lda #1
        sta t6                  ; first one is the queen
@lp:    jsr ant_alloc
        bcc @brfix4
        jmp @x
@brfix4:
        lda cur
        sta a_col,x
        tay
        lda col_clr,y
        sta a_clr,x
        lda t6
        sta a_kind,x
        ; x = entrance +- random 40
        lda col_entl,y
        sec
        sbc #40
        sta fx
        lda col_enth,y
        sbc #0
        sta fx+1
        lda #80
        sta fw
        lda #0
        sta fw+1
        stx savx
        jsr rnd_range16
        ldx savx
        jsr clamp_ox
        lda ox
        sta a_xl,x
        lda ox+1
        sta a_xh,x
        jsr ground_y
        sec
        sbc #4
        sta a_y,x
        lda #W_SURF
        sta a_where,x
        lda #MV_NONE
        sta a_mv,x
        lda RANDOM
        and #31
        sta a_tim,x
        lda t6
        beq @w
        lda #J_QUEEN
        sta a_job,x
        lda #SPD_QUEEN
        sta a_spd,x
        bne @nx
@w:     lda #J_IDLE
        sta a_job,x
        lda #SPD_WORK
        sta a_spd,x
        ldy cur
        lda col_work,y
        clc
        adc #1
        sta col_work,y
@nx:    lda #0
        sta t6
        dec t0
        bmi @brfix5
        jmp @lp
@brfix5:
@x:     rts

; X = free ant slot (fields cleared), C=1 if none
ant_alloc:
        ldx #0
:       lda a_act,x
        beq @f
        inx
        cpx #MAXANT
        bne :-
        sec
        rts
@f:     stx sv1
        txa
        clc
        adc #<antf
        sta ptr
        lda #>antf
        adc #0
        sta ptr+1
        lda #ANTF_LEN
        sta sv2
@cl:    ldy #0
        tya
        sta (ptr),y
        clc
        lda ptr
        adc #MAXANT
        sta ptr
        bcc :+
        inc ptr+1
:       dec sv2
        bne @cl
        ldx sv1
        lda #1
        sta a_act,x
        lda #NONE
        sta a_partner,x
        clc
        rts

; keep ox inside colony 'cur' region (with 10px margin)
clamp_ox:
        ldy cur
        sec
        lda col_xminl,y
        adc #9
        sta t2
        lda col_xminh,y
        adc #0
        sta t3
        lda ox+1
        cmp t3
        bcc @lo
        bne @chkhi
        lda ox
        cmp t2
        bcc @lo
@chkhi: sec
        lda col_xmaxl,y
        sbc #10
        sta t2
        lda col_xmaxh,y
        sbc #0
        sta t3
        lda t3
        cmp ox+1
        bcc @hi
        bne @x
        lda t2
        cmp ox
        bcs @x
@hi:    lda t2
        sta ox
        lda t3
        sta ox+1
@x:     rts
@lo:    lda t2
        sta ox
        lda t3
        sta ox+1
        rts

; =====================================================================
;  Simulation tick
; =====================================================================
sim_tick:
        inc tick
        jsr update_items
        jsr update_ants
        lda phase
        cmp #PH_RUN
        beq :+
        rts
:       ; planner (one colony per tick)
        lda tick
        and #1
        cmp ncol
        bcc :+
        lda #0
:       sta cur
        jsr planner
        jsr food_spawn
        ; end conditions
        lda gmode
        cmp #2
        beq @battle
        lda dug+1
        cmp #>DUG_TARGET
        bcc @x
        bne @end
        lda dug
        cmp #<DUG_TARGET
        bcc @x
@end:   lda #PH_END
        sta phase
        jsr mark_time
@x:     rts
@battle:
        lda col_work
        cmp #12
        bcc @x
        lda col_work+1
        cmp #12
        bcc @x
        jmp start_battle

mark_time:
        lda RTCLOK+2
        sta phase_t0
        lda RTCLOK+1
        sta phase_t0+1
        rts

; ---------------------------------------------------------------- planner
planner:
        ldx cur
        lda col_nurs,x          ; nothing new until the queen's nursery is done
        bne :+
        rts
:        lda col_work,x
        lsr
        lsr
        clc
        adc #2
        cmp #7
        bcc :+
        lda #6
:       cmp col_front,x
        beq :+
        bcs try_plan
:       rts

try_plan:
        ; pick a random dug, non-root node of colony cur
        lda n_count
        beq @fail
        jsr rnd_n
        tay
        lda #20
        sta t7
@find:  lda n_st,y
        cmp #NS_DUG
        bne @nf
        lda n_col,y
        cmp cur
        bne @nf
        lda n_typ,y
        cmp #NT_ROOT
        beq @nf
        lda n_dep,y
        cmp #60
        bcc @got
@nf:    iny
        cpy n_count
        bcc :+
        ldy #0
:       dec t7
        bne @find
@fail:  rts
@got:   sty nd                  ; parent
        ; chamber?
        lda #0
        sta q3                  ; type
        ldx cur
        lda n_dep,y
        cmp #2
        bcc @vec
        lda RANDOM
        bmi @vec
        lda col_pnurs,x
        bne :+
        lda #NT_NURS
        sta q3
        bne @vec
:       lda col_pstore,x
        bne :+
        lda #NT_STORE
        sta q3
        bne @vec
:       lda col_nch,x
        ldy ncol
        cmp maxch-1,y
        bcs @vec
        lda RANDOM
        cmp #44
        bcs @vec
        lda #NT_NURS
        ldy RANDOM
        bpl :+
        lda #NT_STORE
:       sta q3
@vec:   lda q3
        bne @chv
        lda RANDOM
        and #15
        tay
        lda pv_x,y
        sta t0
        lda pv_y,y
        sta t1
        jmp @jit
@chv:   lda RANDOM
        and #3
        tay
        lda cv_x,y
        sta t0
        lda cv_y,y
        sta t1
@jit:   lda RANDOM
        and #7
        sec
        sbc #3
        clc
        adc t0
        sta t0
        lda RANDOM
        and #7
        sec
        sbc #3
        clc
        adc t1
        sta t1
        ; candidate position tx,ty
        ldy nd
        lda #0
        bit t0
        bpl :+
        lda #$FF
:       sta t2
        clc
        lda n_xl,y
        adc t0
        sta tx
        lda n_xh,y
        adc t2
        sta tx+1
        clc
        lda n_y,y
        adc t1
        sta ty
        ; bounds (margin 6 tunnels / 15 chambers)
        ldx cur
        lda #6
        ldy q3
        beq :+
        lda #18
:       sta t2
        clc
        lda col_xminl,x
        adc t2
        sta t3
        lda col_xminh,x
        adc #0
        sta t4
        lda tx+1
        cmp t4
        bcs @brfix6
        jmp @rej
@brfix6:
        bne :+
        lda tx
        cmp t3
        bcs @brfix7
        jmp @rej
@brfix7:
:       sec
        lda col_xmaxl,x
        sbc t2
        sta t3
        lda col_xmaxh,x
        sbc #0
        sta t4
        lda t4
        cmp tx+1
        bcs @brfix8
        jmp @rej
@brfix8:
        bne :+
        lda t3
        cmp tx
        bcs @brfix9
        jmp @rej
@brfix9:
:       lda ty
        cmp #SURF_Y+10
        bcs @brfix10
        jmp @rej
@brfix10:
        ldy q3
        beq :+
        cmp #SURF_Y+14
        bcs @brfix11
        jmp @rej
@brfix11:
        cmp #177
        bcc @brfix12
        jmp @rej
@brfix12:
        bcc @gridc
:       cmp #183
        bcc @brfix13
        jmp @rej
@brfix13:
@gridc: ; grid cell of candidate
        jsr cell_of_t
        ; window: tunnels 3x3, chambers 9x5
        lda #1
        sta q0
        sta q1
        lda q3
        beq :+
        lda #3
        sta q0
        lda #1
        sta q1
:       lda #0
        sta q2                  ; check mode
        jsr grid_window
        bcs @rej
        ; midpoint cell must be free too
        lda tx
        pha
        lda tx+1
        pha
        lda ty
        pha
        lda t0
        cmp #$80
        ror
        sta t0
        lda t1
        cmp #$80
        ror
        sta t1
        ldy nd
        lda #0
        bit t0
        bpl :+
        lda #$FF
:       sta t2
        clc
        lda n_xl,y
        adc t0
        sta tx
        lda n_xh,y
        adc t2
        sta tx+1
        clc
        lda n_y,y
        adc t1
        sta ty
        jsr cell_of_t
        lda #0
        sta q0
        sta q1
        sta q2
        jsr grid_window
        php
        lda #2
        sta q2
        lda #0
        sta q0
        sta q1
        plp
        bcs :+
        jsr grid_window         ; reserve midpoint
        clc
:       pla
        sta ty
        pla
        sta tx+1
        pla
        sta tx
        bcc @mk
@rej:   rts
@mk:    jmp make_node

; plan node at tx,ty (type q3) under parent nd for colony cur -> Y
make_node:
        jsr cell_of_t
        lda #1
        sta q0
        sta q1
        lda q3
        beq :+
        lda #3
        sta q0
        lda #1
        sta q1
:       lda #2
        sta q2
        jsr grid_window         ; reserve
        ; allocate node
        jsr node_alloc
        bcs @x
        lda tx
        sta n_xl,y
        lda tx+1
        sta n_xh,y
        lda ty
        sta n_y,y
        lda nd
        sta n_par,y
        tax
        lda n_dep,x
        clc
        adc #1
        sta n_dep,y
        lda q3
        sta n_typ,y
        lda cur
        sta n_col,y
        lda #NS_PLAN
        sta n_st,y
        jsr set_len
        ldx cur
        inc col_front,x
        lda q3
        beq @x
        inc col_nch,x
        cmp #NT_NURS
        bne :+
        inc col_pnurs,x
        rts
:       inc col_pstore,x
@x:     rts


maxch:  .byte 12, 6
pv_x:   .byte 20,<-20,18,<-18,15,<-15,11,<-11,5,<-5,0,19,<-19,13,<-13,2
pv_y:   .byte 2,2,<-5,<-5,11,11,15,15,18,18,19,6,6,13,13,18
cv_x:   .byte 26,<-26,21,<-21
cv_y:   .byte 3,3,12,12

; cell (t4=row, t5=col) of point tx,ty ; C=1 if outside grid
cell_of_t:
        lda ty
        sec
        sbc #GY0
        lsr
        lsr
        sta t4
        sec
        lda tx
        sbc #IX0
        sta t5
        lda tx+1
        sbc #0
        lsr
        ror t5
        lsr
        ror t5
        rts

; window rows t4-q1..t4+q1, cols t5-q0..t5+q0.
; q2=0: check all cells==0 (C=1 if not) ; q2=2: set cells to 2
grid_window:
        lda t4
        sec
        sbc q1
        bcc @bad
        sta t6                  ; row
        lda t4
        clc
        adc q1
        cmp #GROWS
        bcs @bad
        sta t7                  ; last row
        lda t5
        sec
        sbc q0
        bcc @bad
        sta m1                  ; first col
        lda t5
        clc
        adc q0
        cmp #GCOLS
        bcs @bad
        sta m2                  ; last col
@r:     ldy t6
        clc
        lda g80l,y
        adc m1
        sta ptr
        lda g80h,y
        adc #0
        sta ptr+1
        lda m2
        sec
        sbc m1
        tay
@c:     lda q2
        bne @set
        lda (ptr),y
        bne @bad
        beq @nc
@set:   lda (ptr),y
        bne @nc
        lda #2
        sta (ptr),y
@nc:    dey
        bpl @c
        lda t6
        cmp t7
        beq @ok
        inc t6
        bne @r
@ok:    clc
        rts
@bad:   sec
        rts

; ---------------------------------------------------------------- battle
start_battle:
        lda #PH_BATTLE
        sta phase
        lda col_work
        sta col_alive
        lda col_work+1
        sta col_alive+1
        ldx #0
@lp:    lda a_act,x
        beq @nx
        lda a_kind,x
        bne @nx
        jsr release_res
        ldy a_col,x
        lda def_cnt,y
        clc
        adc #1
        cmp #3
        bcc :+
        lda #0
:       sta def_cnt,y
        cmp #2                  ; 1 in 3 stays home to defend
        lda #0
        bcc :+
        lda #1
:       sta a_aux,x
        lda #J_FIGHT
        sta a_job,x
        lda #0
        sta a_ph,x
        sta a_carry,x
        lda #SPD_FIGHT
        sta a_spd,x
        lda a_mv,x              ; let current segment finish if moving
        cmp #MV_SEG
        bne :+
        lda #MV_NONE
        sta a_mv,x
:       lda a_mv,x
        cmp #MV_NONE
        bne :+
        txa
        and #15
        sta a_tim,x
        inc a_tim,x
:       lda a_mv,x
        cmp #MV_SURF
        bne @nx
        lda #MV_NONE            ; re-think on surface
        sta a_mv,x
        lda #1
        sta a_tim,x
@nx:    inx
        cpx #MAXANT
        bne @lp
        rts

; release any frontier reservation held by ant X
release_res:
        txa
        clc
        adc #1
        sta t0
        ldy #0
:       lda n_res,y
        cmp t0
        bne :+
        lda #0
        sta n_res,y
:       iny
        cpy n_count
        bcc :--
        rts

; called when an ant dies in battle
check_victory:
        lda col_alive
        beq @w1
        lda col_alive+1
        beq @w0
        rts
@w0:    lda #0
        beq @win
@w1:    lda #1
@win:   sta t0
        txa
        pha
        jsr @celeb
        pla
        tax
        rts
@celeb:
        lda #PH_CELEB
        sta phase
        jsr mark_time
        ldx #0
@lp:    lda a_act,x
        beq @nx
        lda a_kind,x
        bne @nx
        lda a_job,x
        cmp #J_DEAD
        beq @nx
        lda a_col,x
        cmp t0
        bne @nx
        lda #J_CELEB
        sta a_job,x
        lda #MV_NONE
        sta a_mv,x
        lda #0
        sta a_tim,x
@nx:    inx
        cpx #MAXANT
        bne @lp
        rts

; ---------------------------------------------------------------- food spawning
food_spawn:
        dec food_tim
        beq :+
        rts
:       lda #FOODGAP
        sta food_tim
        lda RANDOM
        and #63
        clc
        adc food_tim
        sta food_tim
        ; count surface food
        ldx #0
        ldy #0
:       lda it_act,x
        beq @n
        lda it_typ,x
        cmp #IT_SURF
        bne @n
        iny
@n:     inx
        cpx #MAXITEM
        bne :-
        cpy #4
        bcc :+
        rts
:       ; choose colony region (alternate in battle)
        inc food_side
        lda food_side
        and #1
        cmp ncol
        bcc :+
        lda #0
:       sta cur
        tax
        clc
        lda col_xminl,x
        adc #12
        sta fx
        lda col_xminh,x
        adc #0
        sta fx+1
        sec
        lda col_xmaxl,x
        sbc fx
        sta fw
        lda col_xmaxh,x
        sbc fx+1
        sta fw+1
        sec
        lda fw
        sbc #12
        sta fw
        bcs :+
        dec fw+1
:       jsr rnd_range16
        jsr ent_dist
        lda t0
        cmp #30
        bcs :+
        lda #20
        sta food_tim
        rts
:       jsr item_alloc
        bcc :+
        rts
:       lda #IT_SURF
        sta it_typ,x
        lda ox
        sta it_xl,x
        lda ox+1
        sta it_xh,x
        stx savx
        jsr ground_y
        ldx savx
        sec
        sbc #2
        sta it_y,x
        lda #3
        jsr rnd_n
        clc
        adc #SPR_SEED
        sta it_spr,x
        lda RANDOM
        and #1
        clc
        adc #2
        sta it_por,x
        lda cur
        sta it_col,x
        rts

; X = free item (cleared, active), C=1 if none
item_alloc:
        ldx #0
:       lda it_act,x
        beq @f
        inx
        cpx #MAXITEM
        bne :-
        sec
        rts
@f:     lda #1
        sta it_act,x
        lda #0
        sta it_por,x
        sta it_th,x
        sta it_tl,x
        lda #NONE
        sta it_node,x
        clc
        rts

; free item X (and its chamber slot)
item_free:
        lda #0
        sta it_act,x
        ldy it_node,x
        cpy #NONE
        beq @x
        lda n_cnt,y
        beq :+
        sec
        sbc #1
        sta n_cnt,y
:       stx sv1
        lda it_slot,x
        tax
        lda bitmask,x
        eor #$FF
        and n_slots,y
        sta n_slots,y
        ldx sv1
@x:     rts

bitmask: .byte 1,2,4,8,16,32,64,128

; put item X into a free slot of chamber Y. C=1 if full
item_to_slot:
        sty nd
        stx sv2
        ldx #0
:       lda bitmask,x
        and n_slots,y
        beq @f
        inx
        cpx #CH_NSLOTS
        bne :-
        ldx sv2
        sec
        rts
@f:     lda bitmask,x
        ora n_slots,y
        sta n_slots,y
        lda n_cnt,y
        clc
        adc #1
        sta n_cnt,y
        txa
        ldx sv2
        sta it_slot,x
        tay
        lda ch_slx,y
        sta t0
        lda ch_sly,y
        sta t1
        ldy nd
        tya
        sta it_node,x
        lda #0
        bit t0
        bpl :+
        lda #$FF
:       sta t2
        clc
        lda n_xl,y
        adc t0
        sta it_xl,x
        lda n_xh,y
        adc t2
        sta it_xh,x
        clc
        lda n_y,y
        adc t1
        sta it_y,x
        clc
        rts

; ---------------------------------------------------------------- brood
update_items:
        ldx #0
@lp:    lda it_act,x
        beq @nx
        lda it_typ,x
        cmp #IT_BROOD
        bne @nx
        lda it_tl,x
        bne :+
        lda it_th,x
        beq @expire
        dec it_th,x
:       dec it_tl,x
@nx:    inx
        cpx #MAXITEM
        bne @lp
        rts
@expire:
        lda it_spr,x
        cmp #SPR_EGG
        bne :+
        lda #SPR_LARVA
        sta it_spr,x
        lda #<LARVA_T
        sta it_tl,x
        lda #>LARVA_T
        sta it_th,x
        jmp @nx
:       cmp #SPR_LARVA
        bne :+
        lda #SPR_PUPA
        sta it_spr,x
        lda #<PUPA_T
        sta it_tl,x
        lda #>PUPA_T
        sta it_th,x
        jmp @nx
:       ; pupa -> new worker
        stx it
        jsr ant_alloc
        bcc :+
        ldx it
        lda #30
        sta it_tl,x
        jmp @nx
:       ldy it
        lda it_col,y
        sta a_col,x
        sta cur
        tay
        lda col_clr,y
        sta a_clr,x
        ldy it
        lda it_xl,y
        sta a_xl,x
        lda it_xh,y
        sta a_xh,x
        lda it_y,y
        sta a_y,x
        lda it_node,y
        sta a_node,x
        lda #1
        sta a_off,x
        lda #W_TUN
        sta a_where,x
        lda cur
        sta a_tree,x
        lda #SPD_WORK
        sta a_spd,x
        lda #40
        sta a_tim,x
        lda RANDOM
        and #7
        sta a_dir,x
        ldy cur
        lda col_work,y
        clc
        adc #1
        sta col_work,y
        lda phase
        cmp #PH_BATTLE
        bne :+
        lda col_alive,y
        clc
        adc #1
        sta col_alive,y
:       lda col_brood,y
        sec
        sbc #1
        sta col_brood,y
        ldx it
        jsr item_free
        jmp @nx

; =====================================================================
;  Ants
; =====================================================================
update_ants:
        ldx #0
@lp:    lda a_act,x
        beq @nx
        lda a_col,x
        sta cur
        jsr ant_tick
        jsr ant_sprite
@nx:    inx
        cpx #MAXANT
        bne @lp
        rts

ant_tick:
        lda a_job,x
        cmp #J_FIGHT
        bne @go
        jsr fight_check
        bcc @go
        rts
@go:    lda a_mv,x
        beq @none
        cmp #MV_TUN
        bne :+
        jmp mv_tun
:       cmp #MV_SEG
        bne :+
        jmp mv_seg
:       cmp #MV_SURF
        bne :+
        jmp mv_surf
:       jmp mv_duel
@none:  lda a_tim,x
        beq think
        dec a_tim,x
        beq think
        rts

think:
        lda a_job,x
        asl
        tay
        lda think_tab+1,y
        pha
        lda think_tab,y
        pha
        rts
think_tab:
        .word th_idle-1, th_dig-1, th_forage-1, th_wander-1, th_queen-1
        .word th_fight-1, th_rts-1, th_dead-1, th_rts-1
th_rts: lda #200
        sta a_tim,x
        rts

; ---- set "wait" : A ticks then think
wait_a: sta a_tim,x
        lda #MV_NONE
        sta a_mv,x
        rts

; ---- goto node A (handles surface -> entrance)
goto_node:
        ldy cur
; goto node A of tunnel tree Y
goto_node_t:
        sta a_tnode,x
        tya
        sta a_etree,x
        lda a_where,x
        bne @tun
        lda col_entl,y
        sta a_sxl,x
        lda col_enth,y
        sta a_sxh,x
        lda #1
        sta a_sflag,x
        lda #MV_SURF
        sta a_mv,x
        rts
@tun:   lda #0
        sta a_sflag,x
        lda #MV_TUN
        sta a_mv,x
        rts

; ---- goto surface x = ox
goto_surf:
        lda ox
        sta a_sxl,x
        lda ox+1
        sta a_sxh,x
        lda a_where,x
        bne @tun
        lda #0
        sta a_sflag,x
        lda #MV_SURF
        sta a_mv,x
        rts
@tun:   ldy a_tree,x
        lda col_root,y
        sta a_tnode,x
        lda #2
        sta a_sflag,x
        lda #MV_TUN
        sta a_mv,x
        rts

; ---------------------------------------------------------------- movement
step_ok:        ; C=1 if the speed accumulator allows a step this tick
        lda a_acc,x
        clc
        adc a_spd,x
        sta a_acc,x
        rts

mv_tun:
        lda #3
        sta q0                  ; decisions per tick
@again: lda a_seg,x
        beq @noseg
        jsr step_ok
        bcc @r
        jsr bres_step
        lda a_bst,x
        bne @r
        lda #0
        sta a_seg,x
        lda a_nxt,x
        sta a_node,x
@r:     rts
@noseg: dec q0
        beq @r
        lda a_off,x
        beq @on
        lda #0
        sta a_off,x
        lda a_node,x
        sta a_nxt,x
        jsr seg_to_node
        jmp @again
@on:    lda a_node,x
        cmp a_tnode,x
        bne @hop
        ; arrived
        lda a_sflag,x
        cmp #2
        bne @arr
        lda #0
        sta a_sflag,x
        lda #W_SURF
        sta a_where,x
        lda #MV_SURF
        sta a_mv,x
        rts
@arr:   lda #MV_NONE
        sta a_mv,x
        lda #0
        sta a_tim,x
        jmp think
@hop:   jsr hop
        sta a_nxt,x
        jsr seg_to_node
        lda a_seg,x
        bne @again
        lda a_nxt,x
        sta a_node,x
        jmp @again

; next hop from a_node toward a_tnode -> A
hop:
        lda a_node,x
        sta t0                  ; cur
        lda a_tnode,x
        sta t1                  ; n
        ldy t0
        lda n_dep,y
        sta t2
@lp:    ldy t1
        lda n_dep,y
        cmp t2
        beq @up
        bcc @up
        lda n_par,y
        cmp t0
        beq @fnd
        sta t1
        jmp @lp
@fnd:   lda t1
        rts
@up:    ldy t0
        lda n_par,y
        rts

; start a Bresenham segment from the ant to node a_nxt
seg_to_node:
        ldy a_nxt,x
        lda n_xl,y
        sta tx
        lda n_xh,y
        sta tx+1
        lda n_y,y
        sta ty
; start segment from ant X to (tx,ty). sets a_seg (0 if zero length)
seg_start:
        sec
        lda tx
        sbc a_xl,x
        sta t0
        lda tx+1
        sbc a_xh,x
        bmi @nx
        lda #1
        sta a_bsx,x
        lda t0
        jmp @sx
@nx:    lda #$FF
        sta a_bsx,x
        lda #0
        sec
        sbc t0
@sx:    sta a_bdx,x
        lda ty
        sec
        sbc a_y,x
        bcs @py
        eor #$FF
        adc #1
        sta a_bdy,x
        lda #$FF
        sta a_bsy,x
        bne @dy
@py:    sta a_bdy,x
        lda #1
        sta a_bsy,x
@dy:    lda a_bdx,x
        cmp a_bdy,x
        bcc @ymaj
        lda #1
        sta a_bmaj,x
        lda a_bdx,x
        jmp @set
@ymaj:  lda #0
        sta a_bmaj,x
        lda a_bdy,x
@set:   sta a_bst,x
        sta a_seg,x
        lsr
        sta a_berr,x
        lda a_seg,x
        bne set_dir
        rts

; direction from Bresenham deltas
set_dir:
        lda a_bdy,x
        asl
        cmp a_bdx,x
        bcc @h                  ; bdx > 2*bdy  -> horizontal
        beq @h
        lda a_bdx,x
        asl
        cmp a_bdy,x
        bcc @v
        beq @v
        ; diagonal
        lda a_bsx,x
        bmi @dl
        lda a_bsy,x
        bmi :+
        lda #1                  ; DR
        bne @s
:       lda #7                  ; UR
        bne @s
@dl:    lda a_bsy,x
        bmi :+
        lda #3                  ; DL
        bne @s
:       lda #5                  ; UL
        bne @s
@h:     lda a_bsx,x
        bmi :+
        lda #0
        beq @s
:       lda #4
        bne @s
@v:     lda a_bsy,x
        bmi :+
        lda #2
        bne @s
:       lda #6
@s:     sta a_dir,x
        rts

bres_step:
        lda a_bmaj,x
        beq @ymaj
        jsr step_x
        lda a_berr,x
        sec
        sbc a_bdy,x
        sta a_berr,x
        bpl @d
        clc
        adc a_bdx,x
        sta a_berr,x
        jsr step_y
        jmp @d
@ymaj:  jsr step_y
        lda a_berr,x
        sec
        sbc a_bdx,x
        sta a_berr,x
        bpl @d
        clc
        adc a_bdy,x
        sta a_berr,x
        jsr step_x
@d:     dec a_bst,x
        inc a_fr,x
        rts
step_x: lda a_bsx,x
        bmi :+
        inc a_xl,x
        bne @x
        inc a_xh,x
@x:     rts
:       lda a_xl,x
        bne :+
        dec a_xh,x
:       dec a_xl,x
        rts
step_y: lda a_y,x
        clc
        adc a_bsy,x
        sta a_y,x
        rts

; walk exactly a_bst steps along the current segment, then think
mv_seg:
        lda a_bst,x
        beq @done
        jsr step_ok
        bcc @r
        jsr bres_step
        lda a_bst,x
        bne @r
@done:  lda #MV_NONE
        sta a_mv,x
        lda #0
        sta a_tim,x
        jmp think
@r:     rts

mv_surf:
        lda a_job,x
        cmp #J_FIGHT
        bne @walk
        lda a_sflag,x           ; heading for an entrance: keep going
        bne @walk
        ; chase the current opponent
        ldy a_partner,x
        cpy #NONE
        beq @walk
        lda a_act,y
        beq @lost
        lda a_job,y
        cmp #J_FIGHT
        bne @lost
        lda a_where,y
        bne @lost
        lda a_xl,y
        sta a_sxl,x
        lda a_xh,y
        sta a_sxh,x
        jmp @walk
@lost:  lda #NONE
        sta a_partner,x
        lda #1
        jmp wait_a
@walk:  jsr step_ok
        bcs @brfix14
        jmp @r
@brfix14:
        lda a_xl,x
        cmp a_sxl,x
        bne @mv
        lda a_xh,x
        cmp a_sxh,x
        beq @arrive
@mv:    lda a_xh,x
        cmp a_sxh,x
        bcc @right
        bne @left
        lda a_xl,x
        cmp a_sxl,x
        bcc @right
@left:  lda a_xl,x
        bne :+
        dec a_xh,x
:       dec a_xl,x
        lda #4
        bne @set
@right: inc a_xl,x
        bne :+
        inc a_xh,x
:       lda #0
@set:   sta t3                  ; base dir
        inc a_fr,x
        lda a_xl,x
        sta ox
        lda a_xh,x
        sta ox+1
        jsr ground_y
        sec
        sbc #4
        cmp a_y,x
        sta a_y,x
        beq @flat
        bcc @up
        ; going down
        lda t3
        beq :+
        lda #3
        bne @sd
:       lda #1
        bne @sd
@up:    lda t3
        beq :+
        lda #5
        bne @sd
:       lda #7
        bne @sd
@flat:  lda t3
@sd:    sta a_dir,x
        lda a_xl,x
        cmp a_sxl,x
        bne @r
        lda a_xh,x
        cmp a_sxh,x
        bne @r
@arrive:
        lda a_sflag,x
        cmp #1
        bne @arr2
        ; enter the tunnels at the root
        lda #0
        sta a_sflag,x
        lda #W_TUN
        sta a_where,x
        ldy a_etree,x
        tya
        sta a_tree,x
        lda col_root,y
        sta a_node,x
        lda #0
        sta a_off,x
        sta a_seg,x
        lda #MV_TUN
        sta a_mv,x
@r:     rts
@arr2:  lda #MV_NONE
        sta a_mv,x
        lda #0
        sta a_tim,x
        jmp think

; ---------------------------------------------------------------- sprite selection
ant_sprite:
        lda a_fr,x
        lsr
        lsr
        and #1
        sta t0
        lda a_kind,x
        beq @w
        ; queen: 128 + clr*16 + dir*2 + fr
        lda a_clr,x
        asl
        asl
        asl
        asl
        sta t1
        lda a_dir,x
        asl
        ora t0
        ora t1
        ora #128
        sta a_spr,x
        rts
@w:     lda a_job,x
        cmp #J_DEAD
        bne :+
        lda a_clr,x
        clc
        adc #SPR_DEAD0
        sta a_spr,x
        rts
:       cmp #J_CELEB
        bne :+
        lda RTCLOK+2
        lsr
        lsr
        lsr
        and #1
        sta t0
        lda a_clr,x
        asl
        ora t0
        clc
        adc #SPR_STAND00
        sta a_spr,x
        rts
:       lda a_clr,x             ; clr*64 + carry*16 + dir*2 + fr
        lsr
        ror
        ror
        sta t1
        lda a_carry,x
        asl
        asl
        asl
        asl
        ora t1
        sta t1
        lda a_dir,x
        asl
        ora t0
        ora t1
        sta a_spr,x
        rts

; ---------------------------------------------------------------- think: idle
th_idle:
        lda a_kind,x
        beq :+
        lda #J_QUEEN
        sta a_job,x
        lda #0
        sta a_ph,x
        jmp th_queen
:       lda phase
        cmp #PH_BATTLE
        bne :+
        lda #J_FIGHT
        sta a_job,x
        lda #0
        sta a_ph,x
        jmp th_fight
:       cmp #PH_RUN
        beq :+
        lda #60
        jmp wait_a
:       lda a_carry,x
        cmp #C_DIRT
        bne :+
        lda #J_DIG
        sta a_job,x
        lda #4
        sta a_ph,x
        jmp th_dig
:       cmp #C_FOOD
        bne :+
        lda #J_FORAGE
        sta a_job,x
        lda #3
        sta a_ph,x
        jmp th_forage
:       ; forage?
        ldy cur
        lda col_stores,y
        beq @dig
        lda col_food,y
        cmp #10
        bcs @dig
        jsr count_foragers      ; A = foragers of colony cur
        sta t0
        ldy cur
        lda col_work,y
        lsr
        lsr
        bne :+
        lda #1
:       cmp t0
        bcc @dig
        beq @dig
        jsr find_food
        cpy #NONE
        beq @dig
        lda #J_FORAGE
        sta a_job,x
        lda #0
        sta a_ph,x
        jmp th_forage
@dig:   lda #J_DIG
        sta a_job,x
        lda #0
        sta a_ph,x
        jmp th_dig

count_foragers:
        ldy #0
        sty t0
:       lda a_act,y
        beq @n
        lda a_job,y
        cmp #J_FORAGE
        bne @n
        lda a_col,y
        cmp cur
        bne @n
        inc t0
@n:     iny
        cpy #MAXANT
        bne :-
        lda t0
        rts

; Y = surface food item in colony 'cur' region (random start), NONE if none
find_food:
        lda #MAXITEM
        jsr rnd_n
        tay
        lda #MAXITEM
        sta t7
@lp:    lda it_act,y
        beq @n
        lda it_typ,y
        cmp #IT_SURF
        bne @n
        lda it_col,y
        cmp cur
        beq @x
@n:     iny
        cpy #MAXITEM
        bcc :+
        ldy #0
:       dec t7
        bne @lp
        ldy #NONE
@x:     rts

; ---------------------------------------------------------------- think: dig
th_dig:
        lda a_ph,x
        asl
        tay
        lda dig_tab+1,y
        pha
        lda dig_tab,y
        pha
        rts
dig_tab:
        .word dg0-1, dg1-1, dg2-1, dg3-1, dg4-1, dg5-1, dg6-1

dg0:    jsr find_frontier
        cpy #NONE
        bne :+
        lda #J_WANDER
        sta a_job,x
        lda #0
        sta a_ph,x
        jmp th_wander
:       txa
        clc
        adc #1
        sta n_res,y
        tya
        sta a_aux,x
        lda n_prog,y
        cmp n_len,y
        bne :+
        ; segment done: chamber in progress -> go to chamber
        lda #6
        sta a_ph,x
        tya
        jmp goto_node
:       lda #1
        sta a_ph,x
        lda n_par,y
        jmp goto_node

dg1:    ; at parent: aim at frontier node, walk the dug part
        ldy a_aux,x
        lda n_xl,y
        sta tx
        lda n_xh,y
        sta tx+1
        lda n_y,y
        sta ty
        jsr seg_start
        lda #0
        sta a_seg,x
        lda #1
        sta a_off,x
        ldy a_aux,x
        lda n_prog,y
        sta a_bst,x
        lda #2
        sta a_ph,x
        lda #MV_SEG
        sta a_mv,x
        rts

dg2:    lda #0
        sta a_load,x
        lda #3
        sta a_ph,x
        lda #DIGRATE
        jmp wait_a

dg3:    ldy a_aux,x
        lda n_prog,y
        cmp n_len,y
        bcs @chamber
        lda nst
        cmp #NST
        bcc :+
        lda #1
        jmp wait_a
:       jsr bres_step
        jsr dig_here
        ldy a_aux,x
        lda n_prog,y
        clc
        adc #1
        sta n_prog,y
        cmp n_len,y
        bcc @load
        lda n_typ,y
        bne @tochamber
        jsr node_done
        jmp dg_tofour
@tochamber:
        tya
        sta a_node,x
        lda #1
        sta a_off,x
@load:  lda a_load,x
        cmp #LOAD
        bcs dg_tofour
        lda #DIGRATE
        jmp wait_a
@chamber:
        lda n_cp,y
        cmp #CH_NSTAMPS
        bcc :+
        jsr node_done
        jmp dg_tofour
:       lda nst
        cmp #NST
        bcc :+
        lda #1
        jmp wait_a
:       lda n_cp,y
        tay
        lda ch_sdx,y
        sta t0
        lda ch_sdy,y
        sta t1
        ldy a_aux,x
        lda #0
        bit t0
        bpl :+
        lda #$FF
:       sta t2
        clc
        lda n_xl,y
        adc t0
        sta a_xl,x
        lda n_xh,y
        adc t2
        sta a_xh,x
        clc
        lda n_y,y
        adc t1
        sta a_y,x
        jsr dig_here
        ldy a_aux,x
        lda n_cp,y
        clc
        adc #1
        sta n_cp,y
        lda RANDOM
        and #7
        sta a_dir,x
        jmp @load

dg_tofour:
        lda #4
        sta a_ph,x
        lda #DIGRATE
        jmp wait_a

; stamp the tunnel brush at the ant position
dig_here:
        lda a_xl,x
        sta ox
        lda a_xh,x
        sta ox+1
        lda a_y,x
        sta oy
        stx savx
        jsr add_brush
        jsr mark_grid
        ldx savx
        inc a_load,x
        lda a_fr,x
        clc
        adc #4
        sta a_fr,x
        rts

; node a_aux finished digging
node_done:
        ldy a_aux,x
        lda #NS_DUG
        sta n_st,y
        lda #0
        sta n_res,y
        sty nd
        ldy cur
        lda col_front,y
        beq :+
        sec
        sbc #1
        sta col_front,y
:       ldy nd
        lda n_typ,y
        cmp #NT_NURS
        bne :+
        ldy cur
        lda col_nurs,y
        clc
        adc #1
        sta col_nurs,y
        rts
:       cmp #NT_STORE
        bne :+
        ldy cur
        lda col_stores,y
        clc
        adc #1
        sta col_stores,y
:       rts

dg4:    ; carry the dirt up
        jsr release_res
        lda a_load,x
        bne :+
        lda #J_IDLE
        sta a_job,x
        lda #5
        jmp wait_a
:       lda #C_DIRT
        sta a_carry,x
        ldy cur
        lda col_entl,y
        sta ox
        lda col_enth,y
        sta ox+1
        lda RANDOM
        and #15
        clc
        adc #6
        sta t0
        lda RANDOM
        bmi :+
        clc
        lda ox
        adc t0
        sta ox
        bcc @g
        inc ox+1
        bne @g
:       sec
        lda ox
        sbc t0
        sta ox
        bcs @g
        dec ox+1
@g:     jsr clamp_ox
        lda #5
        sta a_ph,x
        jmp goto_surf

dg5:    ; at the dump: add to the mound
        lda a_xl,x
        sta ox
        lda a_xh,x
        sta ox+1
        stx savx
        jsr mound_add
        ldx savx
        lda a_load,x
        cmp #4
        bcc :+
        lda a_xl,x              ; bigger loads drop a second grain
        sta ox
        lda a_xh,x
        sta ox+1
        jsr mound_add
        ldx savx
:       lda #0
        sta a_carry,x
        lda #J_IDLE
        sta a_job,x
        lda #8
        jmp wait_a

dg6:    ; arrived at a chamber being excavated
        lda #2
        sta a_ph,x
        lda #1
        sta a_off,x
        lda #1
        jmp wait_a

; Y = frontier node for colony cur, NONE if none
find_frontier:
        lda n_count
        bne :+
        ldy #NONE
        rts
:       jsr rnd_n
        tay
        lda n_count
        sta t7
@lp:    lda n_st,y
        cmp #NS_PLAN
        bne @n
        lda n_col,y
        cmp cur
        bne @n
        lda n_res,y
        bne @n
        sty t6
        lda n_par,y
        tay
        lda n_st,y
        ldy t6
        cmp #NS_DUG
        beq @x
@n:     iny
        cpy n_count
        bcc :+
        ldy #0
:       dec t7
        bne @lp
        ldy #NONE
@x:     rts

; ---------------------------------------------------------------- think: forage
th_forage:
        lda a_ph,x
        asl
        tay
        lda fg_tab+1,y
        pha
        lda fg_tab,y
        pha
        rts
fg_tab: .word fg0-1, fg1-1, fg2-1, fg3-1, fg4-1

fg0:    jsr find_food
        cpy #NONE
        bne :+
        lda #J_WANDER
        sta a_job,x
        lda #0
        sta a_ph,x
        jmp th_wander
:       tya
        sta a_aux,x
        lda it_xl,y
        sta ox
        lda it_xh,y
        sta ox+1
        lda #1
        sta a_ph,x
        jmp goto_surf

fg1:    lda #2
        sta a_ph,x
        lda #25
        jmp wait_a

fg2:    ldy a_aux,x
        lda it_act,y
        beq @gone
        lda it_typ,y
        cmp #IT_SURF
        bne @gone
        lda it_spr,y
        sta a_aux2,x
        lda it_por,y
        sec
        sbc #1
        sta it_por,y
        bne :+
        stx savx
        tya
        tax
        jsr item_free
        ldx savx
:       lda #C_FOOD
        sta a_carry,x
        lda #3
        sta a_ph,x
        jmp fg3
@gone:  lda #0
        sta a_ph,x
        lda #10
        jmp wait_a

fg3:    jsr find_store
        cpy #NONE
        bne :+
        lda #90
        jmp wait_a
:       tya
        sta a_aux,x
        lda #4
        sta a_ph,x
        tya
        jmp goto_node

fg4:    ldy a_aux,x
        lda n_cnt,y
        cmp #CH_NSLOTS
        bcc :+
        lda #3
        sta a_ph,x
        lda #5
        jmp wait_a
:       stx savx
        jsr item_alloc
        bcs @full
        lda #IT_FOOD
        sta it_typ,x
        stx it
        ldy savx
        lda a_aux2,y
        sta it_spr,x
        lda cur
        sta it_col,x
        lda a_aux,y
        tay
        jsr item_to_slot
        ldx savx
        ldy cur
        lda col_food,y
        clc
        adc #1
        sta col_food,y
        lda #0
        sta a_carry,x
        lda #J_IDLE
        sta a_job,x
        lda #1
        sta a_off,x
        lda #15
        jmp wait_a
@full:  ldx savx
        lda #30
        jmp wait_a

; Y = dug food store of colony cur with space, NONE if none
find_store:
        ldy #NT_STORE
        jmp find_chamber
; Y = dug nursery with space
find_nursery:
        ldy #NT_NURS
find_chamber:
        sty t5
        lda n_count
        bne :+
        ldy #NONE
        rts
:       jsr rnd_n
        tay
        lda n_count
        sta t7
@lp:    lda n_st,y
        cmp #NS_DUG
        bne @n
        lda n_typ,y
        cmp t5
        bne @n
        lda n_col,y
        cmp cur
        bne @n
        lda n_cnt,y
        cmp #CH_NSLOTS
        bcc @x
@n:     iny
        cpy n_count
        bcc :+
        ldy #0
:       dec t7
        bne @lp
        ldy #NONE
@x:     rts

; ---------------------------------------------------------------- think: wander
th_wander:
        lda a_ph,x
        beq @p0
        cmp #1
        beq @p1
        lda #J_IDLE
        sta a_job,x
        lda #0
        sta a_ph,x
        lda #1
        jmp wait_a
@p1:    lda #2
        sta a_ph,x
        lda #63
        jsr rnd_n
        clc
        adc #40
        jmp wait_a
@p0:    lda #1
        sta a_ph,x
        lda RANDOM
        cmp #64
        bcs @tun
        ; stroll on the surface
        ldy cur
        lda col_xminl,y
        sta fx
        lda col_xminh,y
        sta fx+1
        sec
        lda col_xmaxl,y
        sbc col_xminl,y
        sta fw
        lda col_xmaxh,y
        sbc col_xminh,y
        sta fw+1
        jsr rnd_range16
        jsr clamp_ox
        jmp goto_surf
@tun:   jsr random_dug
        cpy #NONE
        bne :+
        ldy cur
        lda col_root,y
        tay
:       tya
        jmp goto_node

; Y = random dug node of colony cur
random_dug:
        lda n_count
        jsr rnd_n
        tay
        lda n_count
        sta t7
@lp:    lda n_st,y
        cmp #NS_DUG
        bne @n
        lda n_col,y
        cmp cur
        beq @x
@n:     iny
        cpy n_count
        bcc :+
        ldy #0
:       dec t7
        bne @lp
        ldy #NONE
@x:     rts

; ---------------------------------------------------------------- think: queen
th_queen:
        lda a_ph,x
        asl
        tay
        lda qn_tab+1,y
        pha
        lda qn_tab,y
        pha
        rts
qn_tab: .word qn0-1, qn1-1, qn2-1, qn3-1

qn0:    ldy cur
        lda col_nurs,y
        bne :+
        lda #J_DIG              ; founding queen digs herself
        sta a_job,x
        lda #0
        sta a_ph,x
        jmp th_dig
:       jsr find_nursery
        cpy #NONE
        bne @go
        lda a_where,x
        bne @wait
        ; stroll near the entrance
        ldy cur
        sec
        lda col_entl,y
        sbc #24
        sta fx
        lda col_enth,y
        sbc #0
        sta fx+1
        lda #48
        sta fw
        lda #0
        sta fw+1
        jsr rnd_range16
        jsr clamp_ox
        lda #1
        sta a_ph,x
        jmp goto_surf
@wait:  lda #60
        jmp wait_a
@go:    tya
        sta a_aux,x
        lda #2
        sta a_ph,x
        tya
        jmp goto_node

qn1:    lda #0
        sta a_ph,x
        lda #50
        jmp wait_a

qn2:    lda #3
        sta a_ph,x
        lda #40
        jmp wait_a

qn3:    ldy a_aux,x
        lda n_cnt,y
        cmp #CH_NSLOTS
        bcc :+
        lda #0
        sta a_ph,x
        lda #20
        jmp wait_a
:       lda phase
        cmp #PH_RUN
        bne @no
        ldy cur
        lda col_food,y
        ora col_resv,y
        beq @no
        lda col_work,y
        clc
        adc col_brood,y
        cmp pop_cap
        bcs @no
        ; lay an egg
        stx savx
        jsr item_alloc
        bcs @full
        stx it
        lda #IT_BROOD
        sta it_typ,x
        lda #SPR_EGG
        sta it_spr,x
        lda #<EGG_T
        sta it_tl,x
        lda #>EGG_T
        sta it_th,x
        lda cur
        sta it_col,x
        ldy savx
        lda a_aux,y
        tay
        jsr item_to_slot
        bcc :+
        ldx it
        lda #0
        sta it_act,x
        jmp @full
:       ldy cur
        lda col_brood,y
        clc
        adc #1
        sta col_brood,y
        jsr consume_food
        ldx savx
        lda #LAYGAP
        jmp wait_a
@full:  ldx savx
@no:    lda RANDOM
        and #7
        sta a_dir,x
        lda #50
        jmp wait_a

; remove one stored food item of colony cur
consume_food:
        ldy cur
        lda col_resv,y
        beq :+
        sec
        sbc #1
        sta col_resv,y
        rts
:       ldx #0
@lp:    lda it_act,x
        beq @n
        lda it_typ,x
        cmp #IT_FOOD
        bne @n
        lda it_col,x
        cmp cur
        bne @n
        jsr item_free
        ldy cur
        lda col_food,y
        beq :+
        sec
        sbc #1
        sta col_food,y
:       rts
@n:     inx
        cpx #MAXITEM
        bne @lp
        rts

; ---------------------------------------------------------------- think: fight
th_fight:
        lda #1
        sta a_ph,x
        lda #0
        sta a_carry,x
        lda a_aux,x
        beq @attack
        jsr has_attackers
        bcs @defend
        lda #0                  ; no attackers left: defenders go out too
        sta a_aux,x
@attack:
        lda #0
        sta t2
        jsr nearest_enemy
        jmp @gotit
@defend:
        lda #1
        sta t2
        jsr nearest_enemy       ; invaders in our own nest
        lda t5
        cmp #NONE
        bne @gotit
        ; guard the nest
        sta a_partner,x
        lda a_where,x
        beq @home
        lda RANDOM
        cmp #40
        bcs @stay
@home:  jsr random_dug
        cpy #NONE
        beq @stay
        tya
        jmp goto_node
@stay:  lda #20
        jsr rnd_n
        clc
        adc #20
        jmp wait_a
@gotit:
        lda t5
        sta a_partner,x
        cmp #NONE
        bne @have
        lda a_where,x
        bne @up
        jmp @noenemy
@have:  tay
        lda a_where,x
        bne @metun
        ; I am on the surface
        lda a_where,y
        bne @invade
        lda a_xl,y
        sta a_sxl,x
        lda a_xh,y
        sta a_sxh,x
        lda #0
        sta a_sflag,x
        lda #MV_SURF
        sta a_mv,x
        rts
@invade:                        ; go down the target's entrance
        lda a_tree,y
        sta t6
        lda a_node,y
        ldy t6
        jmp goto_node_t
@metun: lda a_where,y
        beq @up
        lda a_tree,y
        cmp a_tree,x
        bne @up
        lda a_node,y
        cmp a_node,x
        bne @route
        lda a_seg,x
        bne @route
        ; same node: close in on the target directly
        lda a_xl,y
        sta tx
        lda a_xh,y
        sta tx+1
        lda a_y,y
        sta ty
        jsr seg_start
        lda #0
        sta a_seg,x
        lda #1
        sta a_off,x
        lda #MV_SEG
        sta a_mv,x
        rts
@route: lda a_node,y
        sta a_tnode,x
        lda #0
        sta a_sflag,x
        lda #MV_TUN
        sta a_mv,x
        rts
@up:    ldy a_tree,x            ; climb out of whatever nest I am in
        lda col_entl,y
        sta ox
        lda col_enth,y
        sta ox+1
        jmp goto_surf
@noenemy:
        ; wait near the border of our half
        lda #<160
        sta ox
        lda #>160
        sta ox+1
        lda cur
        beq :+
        lda #<176
        sta ox
        lda #>176
        sta ox+1
:       lda a_xl,x
        cmp ox
        bne :+
        lda a_xh,x
        cmp ox+1
        bne :+
        lda #15
        jmp wait_a
:       jmp goto_surf

; t5 = nearest enemy worker (job FIGHT) by |dx|+|dy| ; t2=1: only those
; inside colony cur's own tunnels
nearest_enemy:
        lda #$FF
        sta t3
        sta t4
        lda #NONE
        sta t5
        ldy #0
@lp:    lda a_act,y
        beq @n
        lda a_kind,y
        bne @n
        lda a_col,y
        cmp cur
        beq @n
        lda a_job,y
        cmp #J_FIGHT
        bne @n
        lda t2
        beq @ok
        lda a_where,y
        beq @n
        lda a_tree,y
        cmp cur
        bne @n
@ok:    sec
        lda a_xl,x
        sbc a_xl,y
        sta t0
        lda a_xh,x
        sbc a_xh,y
        bpl :+
        sta t1
        lda #0
        sec
        sbc t0
        sta t0
        lda #0
        sbc t1
:       sta t1
        sec
        lda a_y,x
        sbc a_y,y
        bcs :+
        eor #$FF
        adc #1
:       clc
        adc t0
        sta t0
        lda t1
        adc #0
        sta t1
        cmp t4
        bcc @better
        bne @n
        lda t0
        cmp t3
        bcs @n
@better:
        lda t0
        sta t3
        lda t1
        sta t4
        sty t5
@n:     iny
        cpy #MAXANT
        bne @lp
        rts

; C=1 if colony cur still has attackers (fighting workers with a_aux=0)
has_attackers:
        ldy #0
@lp:    lda a_act,y
        beq @n
        lda a_kind,y
        bne @n
        lda a_col,y
        cmp cur
        bne @n
        lda a_aux,y
        bne @n
        lda a_job,y
        cmp #J_FIGHT
        beq @y
        cmp #J_DUEL
        beq @y
@n:     iny
        cpy #MAXANT
        bne @lp
        clc
        rts
@y:     sec
        rts

; C=1 if a duel was started with the current target (close, same place)
fight_check:
        ldy a_partner,x
        cpy #NONE
        beq @no
        lda a_act,y
        beq @no
        lda a_job,y
        cmp #J_FIGHT
        bne @no
        lda a_where,y
        cmp a_where,x
        bne @no
        cmp #W_TUN
        bne :+
        lda a_tree,y
        cmp a_tree,x
        bne @no
:       sec
        lda a_xl,x
        sbc a_xl,y
        sta t0
        lda a_xh,x
        sbc a_xh,y
        beq @pos
        cmp #$FF
        bne @no
        lda t0
        cmp #$FA
        bcc @no
        bcs @dy
@pos:   lda t0
        cmp #7
        bcs @no
@dy:    lda a_y,x
        sec
        sbc a_y,y
        clc
        adc #6
        cmp #13
        bcs @no
        jsr start_duel
        sec
        rts
@no:    clc
        rts

start_duel:
        ; X = this ant, Y = partner
        lda #J_DUEL
        sta a_job,x
        sta a_job,y
        lda #MV_DUEL
        sta a_mv,x
        sta a_mv,y
        txa
        sta a_partner,y
        tya
        sta a_partner,x
        lda #255
        sta a_tim,y
        sty t5
        lda #63
        jsr rnd_n
        clc
        adc #50
        sta a_tim,x
        ldy t5
        ; face each other
        lda a_xh,x
        cmp a_xh,y
        bcc @xl
        bne @xr
        lda a_xl,x
        cmp a_xl,y
        bcc @xl
@xr:    lda #4
        sta a_dir,x
        lda #0
        sta a_dir,y
        rts
@xl:    lda #0
        sta a_dir,x
        lda #4
        sta a_dir,y
        rts

mv_duel:
        inc a_fr,x
        lda a_tim,x
        cmp #255
        beq @r                  ; passive side waits for the resolver
        dec a_tim,x
        bne @r
        ldy a_partner,x
        lda RANDOM
        bmi @ilose
        ; partner loses
        stx savx
        tya
        tax
        jsr kill_ant
        ldx savx
        jsr back_to_fight
        jmp check_victory
@ilose: stx savx
        jsr kill_ant
        ldx savx
        ldy a_partner,x
        stx savx
        tya
        tax
        jsr back_to_fight
        ldx savx
        jmp check_victory
@r:     rts

back_to_fight:
        lda #J_FIGHT
        sta a_job,x
        lda #1
        sta a_ph,x
        lda #NONE
        sta a_partner,x
        lda #12
        jmp wait_a

kill_ant:
        lda #J_DEAD
        sta a_job,x
        lda #MV_NONE
        sta a_mv,x
        lda #120
        sta a_tim,x
        ldy a_col,x
        lda col_alive,y
        sec
        sbc #1
        sta col_alive,y
        rts

th_dead:
        lda #0
        sta a_act,x
        ldy a_col,x
        lda col_work,y
        sec
        sbc #1
        sta col_work,y
        rts

; =====================================================================
;  Status line (OPTION toggles) - drawn into the bottom frame
; =====================================================================
status_update:
        lda status_dirty
        bne @redraw
        lda status_on
        bne :+
        rts
:       lda tick
        and #31
        beq :+
        rts
:       jsr status_values
        lda q0
        cmp status_last
        bne @redraw
        lda q1
        cmp status_last+1
        bne @redraw
        rts
@redraw:
        lda #0
        sta status_dirty
        jsr status_values
        lda q0
        sta status_last
        lda q1
        sta status_last+1
        ; clear the bar in all three buffers
        lda #BGHI
        jsr @clear
        lda #BF0HI
        jsr @clear
        lda #BF1HI
        jsr @clear
        lda status_on
        bne :+
        rts
:       ; build text
        lda gmode
        cmp #2
        beq @bt
        lda #<txt_dug
        ldy #>txt_dug
        jsr @copy
        lda q0
        jsr num2
        lda #'%'
        jsr @put
        lda #' '
        jsr @put
        jsr @put
        lda #'A'
        jsr @put
        lda #'N'
        jsr @put
        lda #'T'
        jsr @put
        lda #'S'
        jsr @put
        lda #' '
        jsr @put
        lda q1
        jsr num2
        jmp @draw
@bt:    lda #<txt_red
        ldy #>txt_red
        jsr @copy
        lda q0
        jsr num2
        lda #<txt_blk
        ldy #>txt_blk
        jsr @copy2
        lda q1
        jsr num2
@draw:  lda #0
        jsr @put
        lda #BGHI
        jsr @txt
        lda #BF0HI
        jsr @txt
        lda #BF1HI
@txt:   sta fbase
        lda #<statbuf
        sta str
        lda #>statbuf
        sta str+1
        lda #16
        sta fx
        lda #0
        sta fx+1
        lda #191
        sta fy
        lda #18
        sta fcol
        jmp draw_text
@clear: sta fbase
        lda #12
        sta fx
        lda #0
        sta fx+1
        lda #191
        sta fy
        lda #<200
        sta fw
        lda #0
        sta fw+1
        lda #8
        sta fh
        lda #17
        sta fcol
        jmp fill_rect
@copy:  ldx #0
        stx sbi
@copy2: sta ptr
        sty ptr+1
        ldy #0
:       lda (ptr),y
        beq :+
        jsr @put
        iny
        bne :-
:       rts
@put:   ldx sbi
        sta statbuf,x
        inc sbi
        rts

; q0 = percent dug (normal) or red alive ; q1 = ants or black alive
status_values:
        lda gmode
        cmp #2
        bne :+
        lda col_work
        sta q0
        lda col_work+1
        sta q1
        rts
:       ; pct = dug * 5 / 144
        lda dug
        sta t0
        lda dug+1
        sta t1
        asl t0
        rol t1
        asl t0
        rol t1
        clc
        lda t0
        adc dug
        sta t0
        lda t1
        adc dug+1
        sta t1
        ldx #0
:       sec
        lda t0
        sbc #144
        tay
        lda t1
        sbc #0
        bcc :+
        sta t1
        sty t0
        inx
        bne :-
:       stx q0
        ldx #0
        ldy #0
:       lda a_act,y
        beq @n
        inx
@n:     iny
        cpy #MAXANT
        bne :-
        stx q1
        rts

; append 2-digit decimal A
num2:   ldx #'0'
:       cmp #10
        bcc :+
        sbc #10
        inx
        bne :-
:       pha
        txa
        ldx sbi
        sta statbuf,x
        inx
        pla
        clc
        adc #'0'
        sta statbuf,x
        inx
        stx sbi
        rts

txt_dug: .byte "DUG ",0
txt_red: .byte "RED ",0
txt_blk: .byte "   BLACK ",0

; =====================================================================
;  Menu (select screen)
; =====================================================================
menu:
        jsr blit_wait
        lda #0
        sta flipreq
        sta front
        jsr show_front
        jsr gen_scene
        lda #0
        sta fx
        sta fx+1
        sta fy
        lda #<SCRW
        sta fw
        lda #>SCRW
        sta fw+1
        lda #200
        sta fh
        lda #BF0HI
        sta fbase
        jsr copy_rect
        ; panel
        lda #<44
        sta fx
        lda #0
        sta fx+1
        lda #54
        sta fy
        lda #<248
        sta fw
        lda #0
        sta fw+1
        lda #128
        sta fh
        lda #75
        sta fcol
        jsr fill_rect
        lda #<46
        sta fx
        lda #56
        sta fy
        lda #<244
        sta fw
        lda #124
        sta fh
        lda #74
        sta fcol
        jsr fill_rect
        ; title
        lda #<(168-96)
        sta fx
        lda #0
        sta fx+1
        lda #62
        sta fy
        lda #71
        sta fcol
        lda #<txt_title
        sta str
        lda #>txt_title
        sta str+1
        jsr draw_text_big
        lda #<txt_sub
        ldx #>txt_sub
        ldy #94
        jsr menu_line
        lda #<txt_col
        ldx #>txt_col
        ldy #112
        jsr menu_line
        lda #<txt_h1
        ldx #>txt_h1
        ldy #152
        jsr menu_line
        lda #<txt_h2
        ldx #>txt_h2
        ldy #162
        jsr menu_line
        lda #73
        sta fcol
        lda #<txt_h3
        ldx #>txt_h3
        ldy #172
        jsr menu_line_c
        jsr menu_option
        ldy #VX_VC
        lda #$05                ; XDL on, colour 0 not transparent
        sta (vb),y
        lda CONSOL
        and #7
        sta last_consol
        lda STRIG0
        sta last_trig
        lda STICK0
        sta last_stick
@loop:  lda #0
        sta ATRACT
        lda RTCLOK+2
:       cmp RTCLOK+2
        beq :-
        lda CONSOL
        and #7
        cmp last_consol
        beq @stick
        sta last_consol
        tax
        and #1
        beq @go                 ; START
        txa
        and #2
        bne @stick
        jsr menu_next
@stick: lda STICK0
        cmp last_stick
        beq @trig
        sta last_stick
        cmp #7
        bne :+
        jsr menu_next
        jmp @trig
:       cmp #11
        bne @trig
        jsr menu_prev
@trig:  lda STRIG0
        cmp last_trig
        beq @loop
        sta last_trig
        cmp #0
        beq @go
        jmp @loop
@go:    lda #7
        sta last_consol
        rts

menu_next:
        inc gmode
        lda gmode
        cmp #3
        bcc :+
        lda #0
        sta gmode
:       jmp menu_option
menu_prev:
        dec gmode
        bpl :+
        lda #2
        sta gmode
:       jmp menu_option

; text A/X at row Y, centred, colour 70
menu_line:
        pha
        lda #70
        sta fcol
        pla
menu_line_c:
        sta str
        stx str+1
        sty fy
        ; centre: x = 168 - len*4
        ldy #0
:       lda (str),y
        beq :+
        iny
        bne :-
:       tya
        asl
        asl
        sta t0
        sec
        lda #<168
        sbc t0
        sta fx
        lda #0
        sbc #0
        sta fx+1
        lda #BF0HI
        sta fbase
        jmp draw_text

menu_option:
        lda #<52
        sta fx
        lda #0
        sta fx+1
        lda #124
        sta fy
        lda #<232
        sta fw
        lda #0
        sta fw+1
        lda #10
        sta fh
        lda #74
        sta fcol
        lda #BF0HI
        sta fbase
        jsr fill_rect
        lda #71
        sta fcol
        ldx gmode
        lda opt_l,x
        pha
        lda opt_h,x
        tax
        pla
        ldy #124
        jsr menu_line_c
        ; sand swatch behind the preview ants
        lda #<132
        sta fx
        lda #0
        sta fx+1
        lda #133
        sta fy
        lda #72
        sta fw
        lda #0
        sta fw+1
        lda #15
        sta fh
        lda #33
        sta fcol
        lda #BF0HI
        sta fbase
        jsr fill_rect
        ; ant previews
        lda gmode
        cmp #2
        beq @two
        lda #<(168-6)
        sta fx
        lda #0
        sta fx+1
        lda #134
        sta fy
        lda gmode
        lsr
        ror
        ror                     ; clr*64, dir R frame 0
        jmp draw_sprite_imm
@two:   lda #<(168-24)
        sta fx
        lda #0
        sta fx+1
        lda #134
        sta fy
        lda #0                  ; red facing right
        jsr draw_sprite_imm
        lda #<(168+12)
        sta fx
        lda #134
        sta fy
        lda #64+8               ; black facing left
        jmp draw_sprite_imm

opt_l:  .byte <txt_o0, <txt_o1, <txt_o2
opt_h:  .byte >txt_o0, >txt_o1, >txt_o2
txt_title: .byte "ANT FARM",0
txt_sub:   .byte "A VBXE ANT COLONY",0
txt_col:   .byte "COLONY",0
txt_o0:    .byte "< RED ANTS >",0
txt_o1:    .byte "< BLACK ANTS >",0
txt_o2:    .byte "< BATTLE: RED VS BLACK >",0
txt_h1:    .byte "SELECT/STICK: CHANGE",0
txt_h2:    .byte "START/FIRE: BEGIN",0
txt_h3:    .byte "SELECT=MENU  OPTION=STATS",0

; =====================================================================
;  Tables
; =====================================================================
rowl:
        .repeat 200, I
        .byte <(I*SCRW)
        .endrepeat
rowm:
        .repeat 200, I
        .byte >(I*SCRW)
        .endrepeat
rowh:
        .repeat 200, I
        .byte ^(I*SCRW)
        .endrepeat
spr_l:
        .repeat NUM_SPRITES, I
        .byte <(SPRV+I*169)
        .endrepeat
spr_m:
        .repeat NUM_SPRITES, I
        .byte >(SPRV+I*169)
        .endrepeat
spr_h:
        .repeat NUM_SPRITES, I
        .byte ^(SPRV+I*169)
        .endrepeat
bcbl:
        .repeat NBCB, I
        .byte <(WIN+I*21)
        .endrepeat
bcbh:
        .repeat NBCB, I
        .byte >(WIN+I*21)
        .endrepeat
g80l:
        .repeat GROWS, I
        .byte <(grid+I*GCOLS)
        .endrepeat
g80h:
        .repeat GROWS, I
        .byte >(grid+I*GCOLS)
        .endrepeat

; =====================================================================
        .segment "BSS"
ibcb:   .res 21
flipreq:.res 1
flip_tick: .res 1
backbuf:.res 1
front:  .res 1
gmode:  .res 1
status_on: .res 1
status_dirty: .res 1
status_last: .res 2
statbuf:.res 32
sbi:    .res 1
last_consol: .res 1
last_trig: .res 1
last_stick: .res 1
celeb_j:.res 1
end_j:  .res 1
phase:  .res 1
phase_t0: .res 2
tick:   .res 1
food_tim: .res 1
food_side: .res 1
pop_cap:.res 1
ncol:   .res 1
dug:    .res 2
n_count:.res 1
nst:    .res 1
pend_n: .res 1
st_prev:.res 2
dp_prev:.res 2
; stamp queue
st_s0:  .res NST
st_s1:  .res NST
st_s2:  .res NST
st_o0:  .res NST
st_o1:  .res NST
st_o2:  .res NST
st_w:   .res NST
st_h:   .res NST
st_and: .res NST
st_xor: .res NST
st_ctl: .res NST
pd_o0:  .res NST
pd_o1:  .res NST
pd_o2:  .res NST
pd_w:   .res NST
pd_h:   .res NST
; chain shadows (2 x NOBJ)
sh_act: .res NOBJ*2
sh_o0:  .res NOBJ*2
sh_o1:  .res NOBJ*2
sh_o2:  .res NOBJ*2
sh_spr: .res NOBJ*2
sh_xl:  .res NOBJ*2
sh_xh:  .res NOBJ*2
sh_y:   .res NOBJ*2
; colony variables (cleared together)
colvars:
col_clr:   .res 2
col_root:  .res 2
col_entl:  .res 2
col_enth:  .res 2
col_xminl: .res 2
col_xminh: .res 2
col_xmaxl: .res 2
col_xmaxh: .res 2
col_work:  .res 2
col_brood: .res 2
col_nurs:  .res 2
col_stores:.res 2
col_pnurs: .res 2
col_pstore:.res 2
col_nch:   .res 2
col_front: .res 2
col_food:  .res 2
col_alive: .res 2
col_resv:  .res 2
def_cnt:   .res 2
COLVARS_LEN = * - colvars
; ants (fields contiguous, MAXANT each - ant_alloc clears them all)
antf:
a_act:  .res MAXANT
a_kind: .res MAXANT
a_col:  .res MAXANT
a_clr:  .res MAXANT
a_xl:   .res MAXANT
a_xh:   .res MAXANT
a_y:    .res MAXANT
a_dir:  .res MAXANT
a_fr:   .res MAXANT
a_carry:.res MAXANT
a_where:.res MAXANT
a_mv:   .res MAXANT
a_node: .res MAXANT
a_tnode:.res MAXANT
a_nxt:  .res MAXANT
a_off:  .res MAXANT
a_seg:  .res MAXANT
a_bdx:  .res MAXANT
a_bdy:  .res MAXANT
a_bsx:  .res MAXANT
a_bsy:  .res MAXANT
a_berr: .res MAXANT
a_bmaj: .res MAXANT
a_bst:  .res MAXANT
a_spd:  .res MAXANT
a_acc:  .res MAXANT
a_job:  .res MAXANT
a_ph:   .res MAXANT
a_tim:  .res MAXANT
a_sxl:  .res MAXANT
a_sxh:  .res MAXANT
a_sflag:.res MAXANT
a_aux:  .res MAXANT
a_aux2: .res MAXANT
a_load: .res MAXANT
a_spr:  .res MAXANT
a_partner: .res MAXANT
a_tree: .res MAXANT
a_etree: .res MAXANT
ANTF_LEN = (* - antf) / MAXANT
; nodes
n_xl:   .res MAXNODE
n_xh:   .res MAXNODE
n_y:    .res MAXNODE
n_par:  .res MAXNODE
n_dep:  .res MAXNODE
n_typ:  .res MAXNODE
n_st:   .res MAXNODE
n_res:  .res MAXNODE
n_len:  .res MAXNODE
n_prog: .res MAXNODE
n_cp:   .res MAXNODE
n_col:  .res MAXNODE
n_slots:.res MAXNODE
n_cnt:  .res MAXNODE
; items
it_act: .res MAXITEM
it_typ: .res MAXITEM
it_xl:  .res MAXITEM
it_xh:  .res MAXITEM
it_y:   .res MAXITEM
it_spr: .res MAXITEM
it_node:.res MAXITEM
it_slot:.res MAXITEM
it_tl:  .res MAXITEM
it_th:  .res MAXITEM
it_col: .res MAXITEM
it_por: .res MAXITEM
hmap:   .res 320
grid:   .res GCOLS*GROWS
