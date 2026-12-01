`timescale 1ns/1ps
`default_nettype none
module jtag_user1_word_loader_ram_tb #(parameter WORD_ADDR_WIDTH = 16);
   reg clk = 1'b0;
   reg rst = 1'b1;
   reg [32:0] token = 33'd0;
   reg token_valid = 1'b0;
   reg write_mode = 1'b1;
   reg read_mode = 1'b0;
   wire [31:0] wb_adr;
   wire [31:0] wb_dat;
   wire [3:0] wb_sel;
   wire wb_we;
   wire wb_cyc;
   wire [31:0] wb_rdt;
   wire wb_ack;
   reg wb_error = 1'b0;
   wire address_error_set;
   wire wb_error_set;
   wire overflow_set;
   wire write_done;
   wire [31:0] read_data;
   wire read_data_toggle;
   wire read_complete;
   wire data_busy;
   reg saw_overflow = 1'b0;
   reg read_toggle_before;
   integer writes = 0;
   integer reads = 0;
   integer i;

   always #5 clk = !clk;

   jtag_user1_word_loader_ram #(.MEM_BYTES(16384), .WORD_ADDR_WIDTH(WORD_ADDR_WIDTH)) dut (
      .i_clk(clk), .i_rst(rst), .i_read_capture(1'b0), .i_token(token),
      .i_token_valid(token_valid), .i_write_mode(write_mode), .i_read_mode(read_mode),
      .o_wb_adr(wb_adr), .o_wb_dat(wb_dat), .o_wb_sel(wb_sel),
      .o_wb_we(wb_we), .o_wb_cyc(wb_cyc), .i_wb_rdt(wb_rdt),
      .i_wb_ack(wb_ack), .i_wb_error(wb_error),
      .o_read_data(read_data), .o_read_data_toggle(read_data_toggle),
      .o_read_complete(read_complete), .o_data_busy(data_busy),
      .o_address_error_set(address_error_set),
      .o_wb_error_set(wb_error_set), .o_overflow_set(overflow_set),
      .o_write_done(write_done)
   );

   servant_ram #(.depth(16384), .RESET_STRATEGY("MINI")) ram (
      .i_wb_clk(clk), .i_wb_rst(rst), .i_wb_adr(wb_adr[13:2]),
      .i_wb_dat(wb_dat), .i_wb_sel(wb_sel), .i_wb_we(wb_we),
      .i_wb_cyc(wb_cyc), .o_wb_rdt(wb_rdt), .o_wb_ack(wb_ack)
   );

   always @(posedge clk) begin
      if (wb_cyc && wb_ack) writes <= writes + 1;
      if (read_complete) reads <= reads + 1;
      if (overflow_set) saw_overflow <= 1'b1;
   end

   task send_token;
      input [32:0] value;
      begin
         @(negedge clk);
         token = value;
         token_valid = 1'b1;
         @(negedge clk);
         token_valid = 1'b0;
      end
   endtask

   task wait_settle;
      integer n;
      begin
         for (n = 0; n < 28; n = n + 1) @(negedge clk);
      end
   endtask

   initial begin
      repeat (3) @(negedge clk);
      rst = 1'b0;

      // First and consecutive word writes at a valid start address.
      send_token({1'b1, 8'h01, 24'h000000});
      send_token({1'b0, 32'h12345678});
      wait_settle();
      send_token({1'b0, 32'h89ABCDEF});
      wait_settle();
      if (writes != 2) $fatal(1, "expected two writes, saw %0d", writes);
      if (ram.mem[0] !== 32'h12345678)
         $fatal(1, "first RAM word mismatch: %08x", ram.mem[0]);
      if (ram.mem[1] !== 32'h89ABCDEF)
         $fatal(1, "second RAM word mismatch: %08x", ram.mem[1]);

      // Consecutive tokens use word-address +1 after ACK.
      send_token({1'b1, 8'h01, 24'h000020});
      send_token({1'b0, 32'h11223344});
      send_token({1'b0, 32'h55667788});
      wait_settle();
      if (saw_overflow) $fatal(1, "timely ACK incorrectly set OVERFLOW");
      if (writes != 4 || ram.mem[8] !== 32'h11223344 || ram.mem[9] !== 32'h55667788)
         $fatal(1, "consecutive word-address writes failed");

      // The final aligned RAM word is accepted; the next word is rejected.
      send_token({1'b1, 8'h01, 24'h003FFC});
      send_token({1'b0, 32'hA5A55A5A});
      wait_settle();
      if (writes != 5 || ram.mem[4095] !== 32'hA5A55A5A)
         $fatal(1, "last valid RAM word was not written");
      send_token({1'b0, 32'hDEADBEEF});
      wait_settle();
      if (writes != 5) $fatal(1, "out-of-range write was issued");

      // Invalid SET_ADDR values must block following data tokens.
      send_token({1'b1, 8'h01, 24'h004000});
      send_token({1'b0, 32'h01020304});
      wait_settle();
      if (writes != 5) $fatal(1, "out-of-range SET_ADDR was not rejected");
      send_token({1'b1, 8'h01, 24'h000002});
      send_token({1'b0, 32'h01020304});
      wait_settle();
      if (writes != 5) $fatal(1, "unaligned SET_ADDR was not rejected");

      // READ starts at the current address; each continuation fetches the
      // next word. READ_DATA_END must not issue an extra RAM transaction.
      write_mode = 1'b0;
      send_token({1'b1, 8'h01, 24'h000000});
      send_token({1'b1, 8'h03, 24'd0});
      wait_settle();
      if (read_data !== 32'h12345678)
         $fatal(1, "READ did not return word 0: %08x", read_data);
      read_mode = 1'b1;
      send_token({1'b0, 32'd0});
      wait_settle();
      if (read_data !== 32'h89ABCDEF)
         $fatal(1, "READ continuation did not return word 1: %08x", read_data);
      if (reads != 2) $fatal(1, "expected two read-complete events, got %0d", reads);
      read_toggle_before = read_data_toggle;
      send_token({1'b1, 8'h06, 24'd0});
      read_mode = 1'b0;
      wait_settle();
      if (read_data_toggle !== read_toggle_before)
         $fatal(1, "READ_DATA_END incorrectly issued an extra RAM read");

      $display("PASS jtag_user1_word_loader_ram_tb: writes, reads, word +1, range/alignment");
      $finish;
   end
endmodule
`default_nettype wire
