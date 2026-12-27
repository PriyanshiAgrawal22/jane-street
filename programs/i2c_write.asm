; I2C complete write transaction
; ISA V2
; System clock = 50 MHz
; Slave address = 0x50
; Data byte = 0xB2
; GPIO0 = SDA
; GPIO1 = SCL
; Requires both GPIO directions released at entry

SET GPIO0, 0
SET GPIO1, 0

MOV R0, 0xFA
MOV R1, 8
MOV R2, 2

TIMER 247

WAIT

; START condition
DIR GPIO0, 1
WAIT

; Shared byte transmission loop
LOOP:
    DIR GPIO1, 1
    DIR_SHIFT GPIO0, R0
    WAIT

    DIR GPIO1, 0
    WAIT

    DEC_JNZ R1, LOOP

; ACK/NACK phase
DIR GPIO1, 1
DIR GPIO0, 0
WAIT

DIR GPIO1, 0
WAIT

; Abort if NACK is received
JMP_PIN GPIO0, STOP

; Check remaining bytes
DEC_JNZ R2, NEXT_BYTE

; STOP condition
STOP:
    DIR GPIO1, 1
    DIR GPIO0, 1
    WAIT

    DIR GPIO1, 0
    WAIT

    DIR GPIO0, 0
    HALT

; Load data byte
NEXT_BYTE:
    MOV R0, 0xB2
    MOV R1, 8
    JMP LOOP