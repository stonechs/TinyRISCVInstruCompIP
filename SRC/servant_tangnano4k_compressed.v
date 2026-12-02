`default_nettype none

// Tang Nano 4K：单 bit SERV、同步 USER1 JTAG、JTAG 装载 stage-0/压缩流后由软件启动解压。
module servant_tangnano4k_compressed #(
    parameter [31:0] MEM_BYTES = 32'd16384,
    parameter RAM_INIT_FILE = "",
    parameter WITH_CSR = 0,
    parameter SERV_WIDTH = 1,
    parameter SERV_COMPRESS = 0,
    parameter JTAG_TCK_DELAY_STAGES = 0,
    parameter JTAG_TCK_SYNC = 1,
    parameter JTAG_USER2_SCAN_WIDTH = 8,
    parameter JTAG_WORD_ADDR_WIDTH = 16,
    parameter JTAG_DEBUG_TRACE = 0,
    parameter [31:0] SOURCE_BASE_ADDR = 32'h0000_2000,
    parameter [31:0] SOURCE_LIMIT_ADDR = 32'h0000_3F00,
    parameter [31:0] TARGET_BASE_ADDR = 32'h0000_0400,
    parameter [31:0] TARGET_LIMIT_ADDR = 32'h0000_2000
) (
    input wire i_clk,
    input wire i_rst_n,
    output wire o_led,
    input wire tck_pad_i,
    input wire tms_pad_i,
    input wire tdi_pad_i,
    output wire tdo_pad_o
);
    wire sys_clk;
    wire pll_lock;
    wire gpio;
    wire loader_hold;
    wire [7:0] loader_status;
    wire [31:0] loader_adr;
    wire [31:0] loader_dat;
    wire [31:0] loader_rdt;
    wire [3:0] loader_sel;
    wire loader_we;
    wire loader_cyc;
    wire loader_ack;
    wire loader_error;
    wire [31:0] debug_status;
    wire cpu_reset;
    wire decompress_done;
    wire decompress_error;

    PLLVR #(
        .FCLKIN("27.0"), .IDIV_SEL(1), .FBDIV_SEL(1), .ODIV_SEL(32),
        .DYN_IDIV_SEL("false"), .DYN_FBDIV_SEL("false"),
        .DYN_ODIV_SEL("false"), .DEVICE("GW1NSR-4C")
    ) pll_inst (
        .CLKIN(i_clk), .CLKOUT(sys_clk), .LOCK(pll_lock), .CLKFB(1'b0),
        .FBDSEL(6'b0), .IDSEL(6'b0), .ODSEL(6'b0), .DUTYDA(4'b0),
        .PSDA(4'b0), .FDLY(4'b0), .RESET(1'b0), .RESET_P(1'b0),
        .VREN(1'b1), .CLKOUTP(), .CLKOUTD(), .CLKOUTD3()
    );

    reg [1:0] rst_n_sync = 2'b00;
    reg [5:0] rst_count = 6'd0;
    always @(posedge sys_clk) begin
        rst_n_sync <= {rst_n_sync[0], i_rst_n & pll_lock};
        if (!rst_n_sync[1]) rst_count <= 6'd0;
        else if (!rst_count[5]) rst_count <= rst_count + 6'd1;
    end
    wire sys_rst = !rst_count[5];

    gw_jtag_user1_word_loader #(
        .MEM_BYTES(MEM_BYTES),
        .WORD_ADDR_WIDTH(JTAG_WORD_ADDR_WIDTH),
        .TCK_DELAY_STAGES(JTAG_TCK_DELAY_STAGES),
        .USE_SYSCLK_TCK(JTAG_TCK_SYNC),
        .USER2_SCAN_WIDTH(JTAG_USER2_SCAN_WIDTH),
        .DEBUG_TRACE(JTAG_DEBUG_TRACE)
    ) jtag_loader (
        .i_sys_clk(sys_clk), .i_rst(sys_rst),
        .tck_pad_i(tck_pad_i), .tms_pad_i(tms_pad_i),
        .tdi_pad_i(tdi_pad_i), .tdo_pad_o(tdo_pad_o),
        .o_wb_adr(loader_adr), .o_wb_dat(loader_dat),
        .o_wb_sel(loader_sel), .o_wb_we(loader_we),
        .o_wb_cyc(loader_cyc), .i_wb_rdt(loader_rdt),
        .i_wb_ack(loader_ack), .i_wb_error(loader_error),
        .o_serv_hold(loader_hold), .o_status(loader_status)
    );

    servant_compressed_system #(
        .MEM_BYTES(MEM_BYTES), .RAM_INIT_FILE(RAM_INIT_FILE),
        .WITH_CSR(WITH_CSR), .SERV_WIDTH(SERV_WIDTH),
        .SERV_COMPRESS(SERV_COMPRESS),
        .SOURCE_BASE_ADDR(SOURCE_BASE_ADDR),
        .SOURCE_LIMIT_ADDR(SOURCE_LIMIT_ADDR),
        .TARGET_BASE_ADDR(TARGET_BASE_ADDR),
        .TARGET_LIMIT_ADDR(TARGET_LIMIT_ADDR)
    ) system (
        .i_clk(sys_clk), .i_rst(sys_rst), .i_loader_mode(loader_hold),
        .i_loader_adr(loader_adr), .i_loader_dat(loader_dat),
        .i_loader_sel(loader_sel), .i_loader_we(loader_we),
        .i_loader_cyc(loader_cyc), .o_loader_rdt(loader_rdt),
        .o_loader_ack(loader_ack), .o_loader_error(loader_error),
        .o_cpu_reset(cpu_reset), .o_gpio(gpio),
        .o_debug_status(debug_status),
        .o_decompress_done(decompress_done),
        .o_decompress_error(decompress_error)
    );

    assign o_led = ~gpio;
endmodule

`default_nettype wire
