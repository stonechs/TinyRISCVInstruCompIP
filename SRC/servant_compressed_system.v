`default_nettype none

// 单核 SERV + JTAG 装载器 + 启动时解压，共用一块程序 RAM。
// JTAG 装载期间由 JTAG 写 RAM；JTAG RESUME 后解压器接管 RAM；解压完成后 SERV 接管。
module servant_compressed_system #(
    parameter [31:0] MEM_BYTES = 32'd16384,
    parameter RAM_INIT_FILE = "",
    parameter RESET_STRATEGY = "MINI",
    parameter WITH_CSR = 0,
    parameter SERV_WIDTH = 1,
    parameter SERV_COMPRESS = 0,
    parameter [31:0] SOURCE_BASE_ADDR = 32'h0000_2000,
    parameter [31:0] SOURCE_LIMIT_ADDR = 32'h0000_4000,
    parameter [31:0] TARGET_BASE_ADDR = 32'h0000_0000,
    parameter [31:0] TARGET_LIMIT_ADDR = 32'h0000_2000
) (
    input wire i_clk,
    input wire i_rst,
    input wire i_loader_mode,
    input wire [31:0] i_loader_adr,
    input wire [31:0] i_loader_dat,
    input wire [3:0] i_loader_sel,
    input wire i_loader_we,
    input wire i_loader_cyc,
    output wire [31:0] o_loader_rdt,
    output wire o_loader_ack,
    output wire o_loader_error,
    output wire o_cpu_reset,
    output wire o_gpio,
    output wire [31:0] o_debug_status,
    output wire o_decompress_done,
    output wire o_decompress_error
);
    reg loader_mode_d;
    reg loader_session_seen;
    reg decompressor_start;
    reg cpu_booted;

    wire decompressor_busy;
    wire decompressor_done;
    wire decompressor_error;
    wire decompressor_owner = decompressor_busy || decompressor_start;

    wire [31:0] decompressor_adr;
    wire [31:0] decompressor_dat;
    wire [3:0] decompressor_sel;
    wire decompressor_we;
    wire decompressor_cyc;
    wire [31:0] decompressor_rdt;
    wire decompressor_ack;

    wire [31:0] cpu_adr;
    wire [31:0] cpu_dat;
    wire [31:0] cpu_rdt;
    wire [31:0] cpu_debug_status;
    wire [3:0] cpu_sel;
    wire cpu_we;
    wire cpu_cyc;
    wire cpu_ack;

    wire [31:0] ram_adr = i_loader_mode ? i_loader_adr :
                          decompressor_owner ? decompressor_adr : cpu_adr;
    wire [31:0] ram_dat = i_loader_mode ? i_loader_dat :
                          decompressor_owner ? decompressor_dat : cpu_dat;
    wire [3:0] ram_sel = i_loader_mode ? i_loader_sel :
                         decompressor_owner ? decompressor_sel : cpu_sel;
    wire ram_we = i_loader_mode ? i_loader_we :
                  decompressor_owner ? decompressor_we : cpu_we;
    wire loader_address_valid = (i_loader_adr < MEM_BYTES) &&
                                (i_loader_adr[1:0] == 2'b00);
    wire decompressor_address_valid = (decompressor_adr < MEM_BYTES) &&
                                      (decompressor_adr[1:0] == 2'b00);
    wire ram_cyc = i_loader_mode ?
                   (i_loader_cyc && loader_address_valid) :
                   decompressor_owner ?
                   (decompressor_cyc && decompressor_address_valid) : cpu_cyc;
    wire [31:0] ram_rdt;
    wire ram_ack;

    assign o_cpu_reset = i_rst || !cpu_booted || i_loader_mode ||
                         decompressor_owner || decompressor_error;
    assign o_loader_rdt = ram_rdt;
    assign o_loader_ack = i_loader_mode && i_loader_cyc ?
                          (!loader_address_valid || ram_ack) : 1'b0;
    assign o_loader_error = i_loader_mode && i_loader_cyc && !loader_address_valid;
    assign decompressor_rdt = ram_rdt;
    assign decompressor_ack = decompressor_owner && decompressor_cyc && ram_ack;
    assign cpu_ack = !i_loader_mode && !decompressor_owner && cpu_cyc && ram_ack;
    assign cpu_rdt = (i_loader_mode || decompressor_owner) ? 32'd0 : ram_rdt;
    assign o_debug_status = cpu_debug_status;
    assign o_decompress_done = decompressor_done;
    assign o_decompress_error = decompressor_error;

    always @(posedge i_clk) begin
        if (i_rst) begin
            loader_mode_d <= 1'b0;
            loader_session_seen <= 1'b0;
            decompressor_start <= 1'b0;
            cpu_booted <= 1'b0;
        end else begin
            loader_mode_d <= i_loader_mode;
            decompressor_start <= 1'b0;
            if (i_loader_mode) begin
                loader_session_seen <= 1'b1;
                cpu_booted <= 1'b0;
            end else if (loader_mode_d && loader_session_seen) begin
                // JTAG RESUME 结束装载阶段；此时由解压器先接管 RAM。
                decompressor_start <= 1'b1;
                loader_session_seen <= 1'b0;
            end
            if (decompressor_done) cpu_booted <= 1'b1;
        end
    end

    delta16_ram_decompressor #(
        .MEM_BYTES(MEM_BYTES),
        .SOURCE_BASE_ADDR(SOURCE_BASE_ADDR),
        .SOURCE_LIMIT_ADDR(SOURCE_LIMIT_ADDR),
        .TARGET_BASE_ADDR(TARGET_BASE_ADDR),
        .TARGET_LIMIT_ADDR(TARGET_LIMIT_ADDR)
    ) decompressor (
        .clk(i_clk), .rst(i_rst), .start(decompressor_start),
        .busy(decompressor_busy), .done(decompressor_done),
        .error(decompressor_error), .instruction_valid(),
        .wb_adr(decompressor_adr), .wb_dat(decompressor_dat),
        .wb_sel(decompressor_sel), .wb_we(decompressor_we),
        .wb_cyc(decompressor_cyc), .wb_rdt(decompressor_rdt),
        .wb_ack(decompressor_ack)
    );

    servant #(
        .memsize(MEM_BYTES),
        .reset_strategy(RESET_STRATEGY),
        .external_mem(1),
        .compress(SERV_COMPRESS),
        .align(SERV_COMPRESS),
        .width(SERV_WIDTH),
        .with_csr(WITH_CSR)
    ) cpu_system (
        .wb_clk(i_clk),
        .wb_rst(o_cpu_reset),
        .q(o_gpio),
        .o_debug_status(cpu_debug_status),
        .o_wb_mem_adr(cpu_adr),
        .o_wb_mem_dat(cpu_dat),
        .o_wb_mem_sel(cpu_sel),
        .o_wb_mem_we(cpu_we),
        .o_wb_mem_stb(cpu_cyc),
        .i_wb_mem_rdt(cpu_rdt),
        .i_wb_mem_ack(cpu_ack)
    );

    servant_ram #(
        .depth(MEM_BYTES),
        .memfile(RAM_INIT_FILE),
        .RESET_STRATEGY(RESET_STRATEGY)
    ) program_ram (
        .i_wb_clk(i_clk),
        .i_wb_rst(i_rst),
        .i_wb_adr(ram_adr[$clog2(MEM_BYTES)-1:2]),
        .i_wb_dat(ram_dat),
        .i_wb_sel(ram_sel),
        .i_wb_we(ram_we),
        .i_wb_cyc(ram_cyc),
        .o_wb_rdt(ram_rdt),
        .o_wb_ack(ram_ack)
    );
endmodule

`default_nettype wire
