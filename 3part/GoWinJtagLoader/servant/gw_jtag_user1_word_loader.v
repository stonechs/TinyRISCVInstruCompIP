`default_nettype none

// Gowin GW_JTAG front end for the reusable 33-bit USER1 RAM loader IP.
module gw_jtag_user1_word_loader
  #(parameter MEM_BYTES = 16384,
    parameter WORD_ADDR_WIDTH = 16,
    parameter USER2_SCAN_WIDTH = 8,
    parameter TCK_DELAY_STAGES = 8,
    // Selects USER1 system-clock oversampling; the raw GW_JTAG TCK is not delayed.
    parameter USE_SYSCLK_TCK = 1,
    parameter DEBUG_TRACE = 0)
  (input wire i_sys_clk,
   input wire i_rst,
   input wire tck_pad_i,
   input wire tms_pad_i,
   input wire tdi_pad_i,
   output wire tdo_pad_o,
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

   wire tap_tck;
   wire tap_tdi;
   wire tap_shift_capture;
   wire tap_update;
   wire tap_user1;
   wire tap_user2;
   wire tap_tdo;

   GW_JTAG tap (
      .tck_pad_i (tck_pad_i), .tms_pad_i (tms_pad_i),
      .tdi_pad_i (tdi_pad_i), .tdo_pad_o (tdo_pad_o),
      .tck_o (tap_tck), .tdi_o (tap_tdi),
      .test_logic_reset_o (), .run_test_idle_er1_o (),
      .run_test_idle_er2_o (), .shift_dr_capture_dr_o (tap_shift_capture),
      .pause_dr_o (), .update_dr_o (tap_update),
      .enable_er1_o (tap_user1), .enable_er2_o (tap_user2),
      .tdo_er1_i (tap_tdo), .tdo_er2_i (tap_tdo)
   );

   genvar delay_index;
   generate
      if (USE_SYSCLK_TCK) begin: system_clock_sampler
         jtag_user1_word_loader_sync_ip #(.MEM_BYTES(MEM_BYTES),
            .WORD_ADDR_WIDTH(WORD_ADDR_WIDTH),
            .USER2_SCAN_WIDTH(USER2_SCAN_WIDTH),
            .DEBUG_TRACE(DEBUG_TRACE)) loader_ip (
            .i_sys_clk(i_sys_clk), .i_rst(i_rst),
            .i_jtag_tck(tap_tck), .i_jtag_tdi(tap_tdi),
            .i_jtag_capture_shift(tap_shift_capture), .i_jtag_update(tap_update),
            .i_jtag_user1(tap_user1), .i_jtag_user2(tap_user2),
            .o_jtag_tdo(tap_tdo),
            .o_wb_adr(o_wb_adr), .o_wb_dat(o_wb_dat),
            .o_wb_sel(o_wb_sel), .o_wb_we(o_wb_we), .o_wb_cyc(o_wb_cyc),
            .i_wb_rdt(i_wb_rdt), .i_wb_ack(i_wb_ack),
            .i_wb_error(i_wb_error), .o_serv_hold(o_serv_hold),
            .o_status(o_status)
         );
      end else begin: delayed_tck_sampler
         wire [TCK_DELAY_STAGES:0] delayed_tck;
         assign delayed_tck[0] = tap_tck;
         for (delay_index = 0; delay_index < TCK_DELAY_STAGES; delay_index = delay_index + 1) begin: tck_delay_chain
            LUT4 #(.INIT(16'h0002)) delay_lut (
               .I0(delayed_tck[delay_index]), .I1(1'b0), .I2(1'b0), .I3(1'b0),
               .F(delayed_tck[delay_index + 1])
            );
         end

         jtag_user1_word_loader_ip #(.MEM_BYTES(MEM_BYTES),
            .WORD_ADDR_WIDTH(WORD_ADDR_WIDTH)) loader_ip (
            .i_sys_clk(i_sys_clk), .i_rst(i_rst),
            .i_jtag_tck(delayed_tck[TCK_DELAY_STAGES]), .i_jtag_tdi(tap_tdi),
            .i_jtag_capture_shift(tap_shift_capture), .i_jtag_update(tap_update),
            .i_jtag_user1(tap_user1), .i_jtag_user2(tap_user2),
            .o_jtag_tdo(tap_tdo),
            .o_wb_adr(o_wb_adr), .o_wb_dat(o_wb_dat),
            .o_wb_sel(o_wb_sel), .o_wb_we(o_wb_we), .o_wb_cyc(o_wb_cyc),
            .i_wb_rdt(i_wb_rdt), .i_wb_ack(i_wb_ack),
            .i_wb_error(i_wb_error), .o_serv_hold(o_serv_hold),
            .o_status(o_status)
         );
      end
   endgenerate
endmodule

`default_nettype wire
