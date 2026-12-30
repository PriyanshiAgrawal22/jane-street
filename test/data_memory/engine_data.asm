; Word address 255, verify independent high and low bytes.
MOV R1, 0xFF
MOV R0, 0xAB
STORE R0, R1
MOV R0, 0xCD
STORE_HI R0, R1
MOV R0, 0xEF
STORE R0, R1
MOV R0, 0
LOAD R0, R1
LOAD_HI R2, R1
; Word address zero, distinct from 255.
MOV R1, 0
MOV R3, 0x5A
STORE R3, R1
MOV R3, 0
LOAD R3, R1
HALT
