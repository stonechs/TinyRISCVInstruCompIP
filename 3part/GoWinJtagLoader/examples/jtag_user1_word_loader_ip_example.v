`default_nettype none

// Vendor-neutral integration shell for jtag_user1_word_loader_ip.
// Connect tap_* to a decoded JTAG TAP/PHY and wb_* to a single-word target.
module jtag_user1_word_loader_ip_example
  #(parameter MEM_BYTES = 16384)
  (input wire i_sys_clk,
   input wire i_rst,
   input wire tap_tck,
   input wire tap_tdi,
   input wire tap_capture_shift,
   input wire tap_update,
   input wire tap_user1,
   input wire tap_user2,
   output wire tap_tdo,
   output wire [31:0] wb_adr,
   output wire [31:0] wb_dat,
   output wire [3:0] wb_sel,
   output wire wb_we,
   output wire wb_cyc,
   input wire [31:0] wb_rdt,
   input wire wb_ack,
   input wire wb_error,
   output wire o_serv_hold,
   output wire o_serv_reset,
   output wire [7:0] o_status);

   jtag_user1_word_loader_ip #(.MEM_BYTES(MEM_BYTES)) loader (
      .i_sys_clk(i_sys_clk),
      .i_rst(i_rst),
      .i_jtag_tck(tap_tck),
      .i_jtag_tdi(tap_tdi),
      .i_jtag_capture_shift(tap_capture_shift),
      .i_jtag_update(tap_update),
      .i_jtag_user1(tap_user1),
      .i_jtag_user2(tap_user2),
      .o_jtag_tdo(tap_tdo),
      .o_wb_adr(wb_adr),
      .o_wb_dat(wb_dat),
      .o_wb_sel(wb_sel),
      .o_wb_we(wb_we),
      .o_wb_cyc(wb_cyc),
      .i_wb_rdt(wb_rdt),
      .i_wb_ack(wb_ack),
      .i_wb_error(wb_error),
      .o_serv_hold(o_serv_hold),
      .o_status(o_status)
   );

   // SERV runs after reset unless an accepted HOLD_SERV token stops it.
   assign o_serv_reset = i_rst | o_serv_hold;
endmodule

`default_nettype wire
