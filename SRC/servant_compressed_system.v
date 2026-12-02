`default_nettype none

// 单核 SERV + JTAG 装载器 + 软件启动指令解压，共用 16 KiB 程序 RAM。
// JTAG 装载期间 CPU 复位；RESUME 后运行 stage-0；软件启动后解压器暂时独占 RAM。
module servant_compressed_system #(
    parameter [31:0] MEM_BYTES = 32'd16384,
    parameter RAM_INIT_FILE = "",
    parameter RESET_STRATEGY = "MINI",
    parameter WITH_CSR = 0,
    parameter SERV_WIDTH = 1,
    parameter SERV_COMPRESS = 0,
    parameter [31:0] SOURCE_BASE_ADDR = 32'h0000_2000,
    parameter [31:0] SOURCE_LIMIT_ADDR = 32'h0000_3F00,
    parameter [31:0] TARGET_BASE_ADDR = 32'h0000_0400,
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
    localparam [31:0] REG_SRC_ADDR = 32'h6000_0100;
    localparam [31:0] REG_DST_ADDR = 32'h6000_0104;
    localparam [31:0] REG_CTRL_STATUS = 32'h6000_0108;

    reg loader_mode_d;
    reg loader_session_seen;
    reg cpu_released;

    wire decompressor_busy;
    wire decompressor_done;
    wire decompressor_error;
    wire decompressor_start;
    wire decompressor_owner = decompressor_busy || decompressor_start;

    wire [31:0] decompressor_adr;
    wire [31:0] decompressor_dat;
    wire [3:0] decompressor_sel;
    wire decompressor_we;
    wire decompressor_cyc;
    wire [31:0] decompressor_rdt;
    wire decompressor_ack;
    wire [31:0] current_src_addr;
    wire [31:0] current_dst_addr;
    wire cfg_src_we;
    wire cfg_dst_we;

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

    wire [31:0] compdec_adr;
    wire [31:0] compdec_dat;
    wire [3:0] compdec_sel;
    wire compdec_we;
    wire compdec_cyc;
    wire [31:0] compdec_rdt;
    wire compdec_ack;
    wire [31:0] compdec_word_adr = {compdec_adr[31:2], 2'b00};
    wire [7:0] status_byte = {5'b0, decompressor_error,
                              decompressor_done, decompressor_busy};

    assign cfg_src_we = compdec_cyc && compdec_we &&
                        (compdec_word_adr == REG_SRC_ADDR) &&
                        (compdec_sel == 4'b1111);
    assign cfg_dst_we = compdec_cyc && compdec_we &&
                        (compdec_word_adr == REG_DST_ADDR) &&
                        (compdec_sel == 4'b1111);
    assign decompressor_start = compdec_cyc && compdec_we &&
                                (compdec_word_adr == REG_CTRL_STATUS) &&
                                compdec_sel[0] && compdec_dat[0];

    // MMIO 寄存器零等待应答；CTRL/STATUS 通过同一个 32 位 word 的不同 byte lane 访问。
    assign compdec_ack = compdec_cyc;
    assign compdec_rdt = (compdec_word_adr == REG_SRC_ADDR) ? current_src_addr :
                         (compdec_word_adr == REG_DST_ADDR) ? current_dst_addr :
                         (compdec_word_adr == REG_CTRL_STATUS) ?
                             {16'd0, status_byte, 8'd0} : 32'd0;

    assign o_cpu_reset = i_rst || !cpu_released || i_loader_mode;
    assign o_loader_rdt = ram_rdt;
    assign o_loader_ack = i_loader_mode && i_loader_cyc ?
                          (!loader_address_valid || ram_ack) : 1'b0;
    assign o_loader_error = i_loader_mode && i_loader_cyc && !loader_address_valid;
    assign decompressor_rdt = ram_rdt;
    assign decompressor_ack = decompressor_owner && decompressor_cyc && ram_ack;
    // 解压器取得 RAM 时不复位 SERV，只屏蔽其 RAM 应答，使当前总线事务暂停并在完成后续接。
    assign cpu_ack = !i_loader_mode && !decompressor_owner && cpu_cyc && ram_ack;
    assign cpu_rdt = (i_loader_mode || decompressor_owner) ? 32'd0 : ram_rdt;
    assign o_debug_status = cpu_debug_status;
    assign o_decompress_done = decompressor_done;
    assign o_decompress_error = decompressor_error;

    always @(posedge i_clk) begin
        if (i_rst) begin
            loader_mode_d <= 1'b0;
            loader_session_seen <= 1'b0;
            cpu_released <= 1'b0;
        end else begin
            loader_mode_d <= i_loader_mode;
            if (i_loader_mode) begin
                loader_session_seen <= 1'b1;
                cpu_released <= 1'b0;
            end else if (loader_mode_d && loader_session_seen) begin
                // JTAG RESUME 只释放 CPU；由 stage-0 软件配置并启动解压。
                cpu_released <= 1'b1;
                loader_session_seen <= 1'b0;
            end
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
        .cfg_src_we(cfg_src_we), .cfg_src_addr(compdec_dat),
        .cfg_dst_we(cfg_dst_we), .cfg_dst_addr(compdec_dat),
        .busy(decompressor_busy), .done(decompressor_done),
        .error(decompressor_error), .instruction_valid(),
        .src_addr_value(current_src_addr), .dst_addr_value(current_dst_addr),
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
        .with_csr(WITH_CSR),
        .with_compdec(1)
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
        .i_wb_mem_ack(cpu_ack),
        .o_wb_compdec_adr(compdec_adr),
        .o_wb_compdec_dat(compdec_dat),
        .o_wb_compdec_sel(compdec_sel),
        .o_wb_compdec_we(compdec_we),
        .o_wb_compdec_stb(compdec_cyc),
        .i_wb_compdec_rdt(compdec_rdt),
        .i_wb_compdec_ack(compdec_ack)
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
