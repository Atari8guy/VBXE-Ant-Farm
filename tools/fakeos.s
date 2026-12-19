; minimal OS stub for the test harness (not shipped)
        .setcpu "6502"
        .segment "OS"
base:
        .res $E456-$E400
        jmp ciov        ; E456
        .res $E45C-$E459
        jmp setvbv      ; E45C
        jmp sysvbv      ; E45F
        jmp xitvbv      ; E462
ciov:   rts
setvbv: cmp #7
        bne :+
        sty $0224
        stx $0225
        rts
:       sty $0222
        stx $0223
        rts
sysvbv: inc $14
        bne :+
        inc $13
        bne :+
        inc $12
:       jmp ($0224)
xitvbv: pla
        tay
        pla
        tax
        pla
        rti
nmi:    pha
        txa
        pha
        tya
        pha
        jmp ($0222)
        .export nmi
