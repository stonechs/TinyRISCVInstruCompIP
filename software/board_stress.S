    .section .text
    .globl _start
    .option norvc
_start:
    li s0, 0x0800
    li s1, 0x1000
    li s2, 64
1:  lw t0, 0(s0)
    sw t0, 0(s1)
    addi s0, s0, 4
    addi s1, s1, 4
    addi s2, s2, -1
    bnez s2, 1b

    li s0, 0x0800
    li s1, 0x1100
    li s2, 256
2:  lbu t0, 0(s0)
    sb t0, 0(s1)
    addi s0, s0, 1
    addi s1, s1, 1
    addi s2, s2, -1
    bnez s2, 2b

    li s0, 0x0800
    li s1, 0x1200
    li s2, 128
3:  lhu t0, 0(s0)
    sh t0, 0(s1)
    addi s0, s0, 2
    addi s1, s1, 2
    addi s2, s2, -1
    bnez s2, 3b

    li s0, 0x0800
    li s1, 0x1300
    li s2, 32
5:  lb t0, 0(s0)
    sw t0, 0(s1)
    addi s0, s0, 1
    addi s1, s1, 4
    addi s2, s2, -1
    bnez s2, 5b

    li s0, 0x0800
    li s1, 0x1400
    li s2, 32
6:  lh t0, 0(s0)
    sw t0, 0(s1)
    addi s0, s0, 2
    addi s1, s1, 4
    addi s2, s2, -1
    bnez s2, 6b

    li t0, 0x60000100
    li t1, 0x2000
    sw t1, 0(t0)
    li t1, 0x1800
    sw t1, 4(t0)
    li t1, 1
    sb t1, 8(t0)
    lbu t1, 9(t0)
    li t0, 0x3f00
    sw t1, 0(t0)
    li t1, 0x345
    sw t1, 4(t0)
4:  j 4b
