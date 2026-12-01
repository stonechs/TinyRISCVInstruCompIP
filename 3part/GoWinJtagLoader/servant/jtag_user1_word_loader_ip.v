`default_nettype none

// PHY-independent 33-bit USER1 RAM loader.
// Connect a vendor JTAG primitive to the TAP-side scan ports and a 32-bit
// Wishbone-like memory target to the bus-master ports.
module jtag_user1_word_loader_ip
  #(parameter MEM_BYTES = 16384,
    parameter WORD_ADDR_WIDTH = 16)
  (input wire i_sys_clk,
   input wire i_rst,
   input wire i_jtag_tck,
   input wire i_jtag_tdi,
   input wire i_jtag_capture_shift,
   input wire i_jtag_update,
   input wire i_jtag_user1,
   input wire i_jtag_user2,
   output wire o_jtag_tdo,
   output wire [31:0] o_wb_adr,
   output wire [31:0] o_wb_dat,
   output wire [3:0] o_wb_sel,
   output wire o_wb_we,
   output wire o_wb_cyc,
   input wire [31:0] i_wb_rdt,
   input wire i_wb_ack,
   input wire i_wb_error,
   output wire o_serv_hold,
   output wire [7:0] o_status);

   wire write_mode;
   wire read_mode;
   wire [32:0] token;
   wire token_valid;
   wire [31:0] read_data;
   wire data_busy;
   wire address_error_set;
   wire wb_error_set;
   wire overflow_set;

   jtag_user1_word_loader_core scan_core (
      .i_tck(i_jtag_tck), .i_sys_clk(i_sys_clk), .i_rst(i_rst),
      .i_tdi(i_jtag_tdi), .i_capture_shift(i_jtag_capture_shift),
      .i_update(i_jtag_update), .i_user1(i_jtag_user1),
      .i_user2(i_jtag_user2), .i_tdo_data(read_data),
      .i_data_busy(data_busy), .i_address_error_set(address_error_set),
      .i_wb_error_set(wb_error_set), .i_overflow_set(overflow_set),
      .o_tdo(o_jtag_tdo), .o_cpu_hold(o_serv_hold),
      .o_write_mode(write_mode), .o_read_mode(read_mode),
      .o_token_busy(), .o_token(token),
      .o_token_valid(token_valid), .o_status(o_status)
   );

   jtag_user1_word_loader_ram #(.MEM_BYTES(MEM_BYTES),
      .WORD_ADDR_WIDTH(WORD_ADDR_WIDTH)) ram_controller (
      .i_clk(i_sys_clk), .i_rst(i_rst), .i_read_capture(1'b0), .i_token(token),
      .i_token_valid(token_valid), .i_write_mode(write_mode),
      .i_read_mode(read_mode), .o_wb_adr(o_wb_adr),
      .o_wb_dat(o_wb_dat), .o_wb_sel(o_wb_sel), .o_wb_we(o_wb_we),
      .o_wb_cyc(o_wb_cyc), .i_wb_rdt(i_wb_rdt),
      .i_wb_ack(i_wb_ack), .i_wb_error(i_wb_error),
      .o_read_data(read_data), .o_read_data_toggle(), .o_read_complete(),
      .o_data_busy(data_busy), .o_address_error_set(address_error_set),
      .o_wb_error_set(wb_error_set), .o_overflow_set(overflow_set),
      .o_write_done()
   );

endmodule

`default_nettype wire
