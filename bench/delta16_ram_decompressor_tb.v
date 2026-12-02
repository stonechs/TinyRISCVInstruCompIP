`timescale 1ns/1ps
`default_nettype none

module delta16_ram_decompressor_tb;
    reg clk = 1'b0;
    always #5 clk = ~clk;

    reg rst = 1'b1;
    reg start = 1'b0;
    wire busy;
    wire done;
    wire error;
    wire instruction_valid;
    wire [31:0] wb_adr;
    wire [31:0] wb_dat;
    wire [3:0] wb_sel;
    wire wb_we;
    wire wb_cyc;
    reg [31:0] wb_rdt = 32'd0;
    reg wb_ack = 1'b0;

    reg [31:0] ram [0:4095];
    integer i;
    integer target_reads = 0;
    integer decoded_words = 0;
    integer cycles = 0;

    delta16_ram_decompressor #(
        .MEM_BYTES(32'd16384),
        .SOURCE_BASE_ADDR(32'h0000_2000),
        .SOURCE_LIMIT_ADDR(32'h0000_4000),
        .TARGET_BASE_ADDR(32'h0000_0000),
        .TARGET_LIMIT_ADDR(32'h0000_2000)
    ) dut (
        .clk(clk), .rst(rst), .start(start), .busy(busy),
        .cfg_src_we(1'b0), .cfg_src_addr(32'd0),
        .cfg_dst_we(1'b0), .cfg_dst_addr(32'd0),
        .done(done), .error(error), .instruction_valid(instruction_valid),
        .src_addr_value(), .dst_addr_value(),
        .wb_adr(wb_adr), .wb_dat(wb_dat), .wb_sel(wb_sel),
        .wb_we(wb_we), .wb_cyc(wb_cyc), .wb_rdt(wb_rdt), .wb_ack(wb_ack)
    );

    // 模拟 servant_ram：同步读，Wishbone ack 单周期脉冲，全字写。
    always @(posedge clk) begin
        if (rst) begin
            wb_ack <= 1'b0;
            wb_rdt <= 32'd0;
        end else begin
            wb_ack <= wb_cyc && !wb_ack;
            if (wb_cyc && !wb_ack) begin
                if ((wb_adr >= 32'd16384) || (wb_adr[1:0] != 2'b00))
                    $fatal(1, "unaligned/out-of-range RAM access: %08x", wb_adr);
                if (wb_we) begin
                    if (wb_sel != 4'b1111) $fatal(1, "expected a full-word write");
                    ram[wb_adr[13:2]] <= wb_dat;
                end else begin
                    wb_rdt <= ram[wb_adr[13:2]];
                    if (wb_adr < 32'h0000_2000) target_reads <= target_reads + 1;
                end
            end
        end
    end

    always @(posedge clk)
        if (!rst && instruction_valid) decoded_words <= decoded_words + 1;

    initial begin
        for (i = 0; i < 4096; i = i + 1) ram[i] = 32'd0;

        // Byte stream at 0x2000:
        // seed 0x11223344, replace lane 2 with AA, then full literal 0x12345678,
        // followed by the reserved 0xFF record-header terminator.
        ram[2048] = 32'h11223344;
        ram[2049] = 32'h780FAA04;
        ram[2050] = 32'hFF123456;

        repeat (3) @(posedge clk);
        rst <= 1'b0;
        @(posedge clk);
        start <= 1'b1;
        @(posedge clk);
        start <= 1'b0;

        while (!done && cycles < 500) begin
            @(posedge clk);
            cycles = cycles + 1;
        end
        if (!done) $fatal(1, "timeout waiting for decompression completion (busy=%b error=%b)", busy, error);
        if (error) $fatal(1, "decompressor raised error");
        if (ram[0] !== 32'h11223344) $fatal(1, "seed mismatch: %08x", ram[0]);
        if (ram[1] !== 32'h11AA3344) $fatal(1, "delta mismatch: %08x", ram[1]);
        if (ram[2] !== 32'h12345678) $fatal(1, "full-mask mismatch: %08x", ram[2]);
        if (target_reads != 1) $fatal(1, "expected one target history read, got %0d", target_reads);
        if (decoded_words != 3) $fatal(1, "expected 3 completed words, got %0d", decoded_words);
        $display("PASS: seed, target-history delta, full-mask bypass, and FF terminator");
        $finish;
    end
endmodule

`default_nettype wire
