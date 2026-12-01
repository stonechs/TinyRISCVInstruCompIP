`default_nettype none
// A CPU-written status word for board-level debug readback.
// The host-side JTAG bridge may sample o_wb_dat asynchronously. Software
// should therefore leave the word unchanged for the duration of a scan.
module servant_debug_mailbox
  #(parameter RESET_STRATEGY = "MINI")
  (input wire i_clk,
   input wire i_rst,
   input wire [31:0] i_wb_dat,
   input wire [3:0] i_wb_sel,
   input wire i_wb_we,
   input wire i_wb_cyc,
   output reg [31:0] o_wb_dat);

   always @(posedge i_clk) begin
      if (i_wb_cyc && i_wb_we && i_wb_sel == 4'b1111)
         o_wb_dat <= i_wb_dat;
      if (RESET_STRATEGY != "NONE" && i_rst)
         o_wb_dat <= 32'd0;
   end
endmodule
`default_nettype wire
