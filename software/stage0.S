    .section .text.start, "ax", @progbits
    .globl _start
    .option norvc

_start:
    /* stage-0 临时栈位于 16 KiB RAM 顶部，解压期间与压缩流分离。 */
    lui     sp, 0x4                  /* SP = 0x00004000 */

    /* SRC_ADDR = 0x2000, DST_ADDR = 0x0400 */
    lui     t0, 0x60000
    addi    t0, t0, 0x100
    lui     t1, 0x2                  /* 0x00002000 */
    sw      t1, 0(t0)
    addi    t1, zero, 0x400
    sw      t1, 4(t0)

    /* 写 CTRL byte lane 0 的 START。下一条取指会在 RAM 交接期间暂停。 */
    lui     t0, 0x60000
    addi    t0, t0, 0x108
    addi    t1, zero, 1
    sb      t1, 0(t0)

    /* 解压结束并恢复取指后读取 STATUS byte lane 1。 */
    lbu     t1, 1(t0)
    andi    t2, t1, 4               /* ERROR */
    bnez    t2, .Lerror
    andi    t2, t1, 2               /* DONE */
    beqz    t2, .Lerror

    /* 解压映像按 0x0400 链接，跳入应用 _start。 */
    addi    t0, zero, 0x400
    jalr    zero, 0(t0)

.Lerror:
    /* 错误时留在 stage-0，不跳入不完整映像。 */
    jal     zero, .Lerror
