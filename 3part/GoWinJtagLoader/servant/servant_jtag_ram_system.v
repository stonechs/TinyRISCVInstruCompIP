`default_nettype none

// Single-core SERV system with a 16 KiB shared RAM and a loader-owned mode.
// The loader interface is in the system clock domain; the USER1 word-loader
// wrapper handles scan CDC and protocol decoding before driving these ports.
module servant_jtag_ram_system
  #(parameter MEM_BYTES = 16384,
    parameter RAM_INIT_FILE = "",
    parameter RESET_STRATEGY = "MINI",
    parameter WITH_CSR = 1,
    parameter SERV_WIDTH = 1,
    parameter SERV_COMPRESS = 0)
  (input wire i_clk,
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
   output wire [31:0] o_debug_status);

   wire [31:0] cpu_adr;
   wire [31:0] cpu_dat;
   wire [31:0] cpu_rdt;
   wire [31:0] cpu_debug_status;
   assign o_debug_status = cpu_debug_status;
   wire [3:0] cpu_sel;
   wire cpu_we;
   wire cpu_cyc;
   wire cpu_ack;

   wire [31:0] ram_adr = i_loader_mode ? i_loader_adr : cpu_adr;
   wire [31:0] ram_dat = i_loader_mode ? i_loader_dat : cpu_dat;
   wire [3:0] ram_sel = i_loader_mode ? i_loader_sel : cpu_sel;
   wire ram_we = i_loader_mode ? i_loader_we : cpu_we;
   wire loader_address_valid = (i_loader_adr < MEM_BYTES) && (i_loader_adr[1:0] == 2'b00);
   wire ram_cyc = i_loader_mode ? (i_loader_cyc && loader_address_valid) : cpu_cyc;
   wire [31:0] ram_rdt;
   wire ram_ack;

   assign o_cpu_reset = i_rst | i_loader_mode;
   assign o_loader_rdt = ram_rdt;
   assign o_loader_ack = i_loader_mode && i_loader_cyc ?
      (!loader_address_valid ? 1'b1 : ram_ack) : 1'b0;
   assign o_loader_error = i_loader_mode && i_loader_cyc && !loader_address_valid;
   // Do not leak a previous RAM response into the SERV when it has no active
   // Wishbone request (notably across loader HOLD/RESUME transitions).
   assign cpu_ack = !i_loader_mode && cpu_cyc && ram_ack;

   servant #(
      .memsize (MEM_BYTES),
      .reset_strategy (RESET_STRATEGY),
      .external_mem (1),
      .compress (SERV_COMPRESS),
      .align (SERV_COMPRESS),
      .width (SERV_WIDTH),
      .with_csr (WITH_CSR)
   ) cpu_system (
      .wb_clk (i_clk),
      .wb_rst (o_cpu_reset),
      .q (o_gpio),
      .o_debug_status (cpu_debug_status),
      .o_wb_mem_adr (cpu_adr),
      .o_wb_mem_dat (cpu_dat),
      .o_wb_mem_sel (cpu_sel),
      .o_wb_mem_we (cpu_we),
      .o_wb_mem_stb (cpu_cyc),
      .i_wb_mem_rdt (cpu_rdt),
      .i_wb_mem_ack (cpu_ack),
      .o_wb_compdec_adr (),
      .o_wb_compdec_dat (),
      .o_wb_compdec_sel (),
      .o_wb_compdec_we (),
      .o_wb_compdec_stb (),
      .i_wb_compdec_rdt (32'd0),
      .i_wb_compdec_ack (1'b0)
   );

   servant_ram #(
      .depth (MEM_BYTES),
      .memfile (RAM_INIT_FILE),
      .RESET_STRATEGY (RESET_STRATEGY)
   ) program_ram (
      .i_wb_clk (i_clk),
      .i_wb_rst (i_rst),
      .i_wb_adr (ram_adr[$clog2(MEM_BYTES)-1:2]),
      .i_wb_dat (ram_dat),
      .i_wb_sel (ram_sel),
      .i_wb_we (ram_we),
      .i_wb_cyc (ram_cyc),
      .o_wb_rdt (ram_rdt),
      .o_wb_ack (ram_ack)
   );

   assign cpu_rdt = i_loader_mode ? 32'd0 : ram_rdt;
endmodule

`default_nettype wire
