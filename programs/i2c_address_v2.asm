; I2C address transmission - ISA V2
; System clock = 50 MHz
; Target I2C frequency = 100 kHz

; GPIO0 = SDA
; GPIO1 = SCL

; Release both lines
DIR GPIO0, 0
DIR GPIO1, 0

; Open-drain output values
SET GPIO0, 0
SET GPIO1, 0

; Slave address = 0x50
; Write bit = 0
; Address byte = 0xA0
; Inverted and bit-reversed = 0xFA

MOV R0, 0xFA
MOV R1, 8

TIMER 246

WAIT

; START condition
DIR GPIO0, 1
WAIT

; Transmit eight address bits
LOOP:
    DIR GPIO1, 1
    DIR_SHIFT GPIO0, R0
    WAIT

    DIR GPIO1, 0
    WAIT
    DEC_JNZ R1, LOOP

; Receive ACK/NACK
DIR GPIO1, 1
DIR GPIO0, 0
WAIT

DIR GPIO1, 0
WAIT
IN R3, GPIO0

; STOP condition
DIR GPIO1, 1
DIR GPIO0, 1
WAIT

DIR GPIO1, 0
WAIT

DIR GPIO0, 0
WAIT

HALT