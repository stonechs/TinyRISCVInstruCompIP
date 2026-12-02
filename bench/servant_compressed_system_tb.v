`timescale 1ns/1ps
`default_nettype none

module servant_compressed_system_tb;
    reg clk = 1'b0;
    always #5 clk = ~clk;

    reg rst = 1'b1;
    reg loader_mode = 1'b0;
    reg [31:0] loader_adr = 32'd0;
    reg [31:0] loader_dat = 32'd0;
    reg [3:0] loader_sel = 4'b1111;
    reg loader_we = 1'b0;
    reg loader_cyc = 1'b0;
    wire [31:0] loader_rdt;
    wire loader_ack;
    wire loader_error;
    wire cpu_reset;
    wire gpio;
    wire [31:0] debug_status;
    wire decompress_done;
    wire decompress_error;
    integer cycles;
    integer i;
    integer stage0_word_count;
    integer compressed_word_count;
    integer expected_word_count;
    integer external_image;
    reg [8*512-1:0] stage0_hex_path;
    reg [8*512-1:0] compressed_hex_path;
    reg [8*512-1:0] expected_hex_path;
    reg [31:0] stage0_words [0:255];
    reg [31:0] compressed_words [0:2047];
    reg [31:0] expected_words [0:2047];

    servant_compressed_system #(
        .MEM_BYTES(32'd16384),
        .RAM_INIT_FILE(""),
        .WITH_CSR(0),
        .SERV_WIDTH(1),
        .SERV_COMPRESS(0),
        .SOURCE_BASE_ADDR(32'h0000_2000),
        .SOURCE_LIMIT_ADDR(32'h0000_3F00),
        .TARGET_BASE_ADDR(32'h0000_0400),
        .TARGET_LIMIT_ADDR(32'h0000_2000)
    ) dut (
        .i_clk(clk), .i_rst(rst), .i_loader_mode(loader_mode),
        .i_loader_adr(loader_adr), .i_loader_dat(loader_dat),
        .i_loader_sel(loader_sel), .i_loader_we(loader_we),
        .i_loader_cyc(loader_cyc), .o_loader_rdt(loader_rdt),
        .o_loader_ack(loader_ack), .o_loader_error(loader_error),
        .o_cpu_reset(cpu_reset), .o_gpio(gpio),
        .o_debug_status(debug_status), .o_decompress_done(decompress_done),
        .o_decompress_error(decompress_error)
    );

    task load_word;
        input [31:0] address;
        input [31:0] data;
        begin
            @(negedge clk);
            loader_adr = address;
            loader_dat = data;
            loader_sel = 4'b1111;
            loader_we = 1'b1;
            loader_cyc = 1'b1;
            while (!loader_ack) @(posedge clk);
            @(negedge clk);
            loader_cyc = 1'b0;
            loader_we = 1'b0;
            repeat (2) @(negedge clk);
        end
    endtask

    initial begin
        external_image = $value$plusargs("compressed_hex=%s", compressed_hex_path);
        if (external_image == 0)
            $fatal(1, "provide stage-0 and compressed software boot images through plusargs");
        begin
            if (!$value$plusargs("stage0_hex=%s", stage0_hex_path))
                $fatal(1, "stage0_hex plusarg is required with compressed_hex");
            if (!$value$plusargs("stage0_words=%d", stage0_word_count))
                $fatal(1, "stage0_words plusarg is required with compressed_hex");
            if (!$value$plusargs("expected_hex=%s", expected_hex_path))
                $fatal(1, "expected_hex plusarg is required with compressed_hex");
            if (!$value$plusargs("compressed_words=%d", compressed_word_count))
                $fatal(1, "compressed_words plusarg is required with compressed_hex");
            if (!$value$plusargs("expected_words=%d", expected_word_count))
                $fatal(1, "expected_words plusarg is required with compressed_hex");
            if (stage0_word_count < 1 || stage0_word_count > 256 ||
                compressed_word_count < 1 || compressed_word_count > 1984 ||
                expected_word_count < 1 || expected_word_count > 2048)
                $fatal(1, "test image exceeds a configured RAM partition");
            $readmemh(stage0_hex_path, stage0_words, 0, stage0_word_count - 1);
            $readmemh(compressed_hex_path, compressed_words, 0, compressed_word_count - 1);
            $readmemh(expected_hex_path, expected_words, 0, expected_word_count - 1);
        end

        repeat (4) @(negedge clk);
        rst = 1'b0;
        loader_mode = 1'b1;

        if (external_image != 0) begin
            // 按 RESUME 流程先后装入 stage-0 和压缩流，再释放 SERV。
            for (i = 0; i < stage0_word_count; i = i + 1)
                load_word(i * 4, stage0_words[i]);
            for (i = 0; i < compressed_word_count; i = i + 1)
                load_word(32'h0000_2000 + (i * 4), compressed_words[i]);
        end

        @(negedge clk);
        loader_mode = 1'b0; // Matches the JTAG RESUME transition.

        cycles = 0;
        while (!decompress_done && !decompress_error && cycles < 100000) begin
            @(posedge clk);
            cycles = cycles + 1;
        end
        if (!decompress_done) $fatal(1, "timeout waiting for the decompressor");
        if (decompress_error) $fatal(1, "decompressor reported an error");
        if (cpu_reset) $fatal(1, "SERV remained reset during software-start decompression");
        for (i = 0; i < expected_word_count; i = i + 1)
            if (dut.program_ram.mem[256+i] !== expected_words[i])
                $fatal(1, "decompressed word at 0x%08x mismatch: got %08x expected %08x",
                    32'h00000400 + (i * 4), dut.program_ram.mem[256+i], expected_words[i]);
        $display("PASS: stage-0 software-started decompression; %0d Dhrystone words match at 0x400",
            expected_word_count);

        repeat (12) @(posedge clk);
        if (cpu_reset) $fatal(1, "SERV reset unexpectedly reasserted");
        $finish;
    end
endmodule

`default_nettype wire
