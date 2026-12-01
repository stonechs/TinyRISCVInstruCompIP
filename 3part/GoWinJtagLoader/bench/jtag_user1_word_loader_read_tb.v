`timescale 1ns/1ps
`default_nettype none
module jtag_user1_word_loader_read_tb;
   reg tck = 1'b0;
   reg sys_clk = 1'b0;
   reg rst = 1'b1;
   reg tdi = 1'b0;
   reg capture_shift = 1'b0;
   reg update = 1'b0;
   reg user1 = 1'b1;
   reg user2 = 1'b0;
   wire tdo;
   wire cpu_hold;
   wire write_mode;
   wire read_mode;
   wire token_busy;
   wire [32:0] token;
   wire token_valid;
   wire [7:0] status;
   wire [31:0] wb_adr, wb_dat, wb_rdt;
   wire [3:0] wb_sel;
   wire wb_we, wb_cyc, wb_ack;
   wire address_error_set, wb_error_set, overflow_set, write_done;
   wire [31:0] read_data;
   wire read_data_toggle, data_busy;
   reg wb_error = 1'b0;
   integer read_count = 0;
   reg [32:0] captured;
   reg toggle_before_end;

   always #18 tck = !tck;       // 27.78 MHz TCK equivalent
   always #9 sys_clk = !sys_clk; // 55.56 MHz system-clock equivalent

   jtag_user1_word_loader_core core (
      .i_tck(tck), .i_sys_clk(sys_clk), .i_rst(rst),
      .i_tdi(tdi), .i_capture_shift(capture_shift), .i_update(update),
      .i_user1(user1), .i_user2(user2), .i_tdo_data(read_data),
      .i_data_busy(data_busy),
      .i_address_error_set(address_error_set), .i_wb_error_set(wb_error_set),
      .i_overflow_set(overflow_set), .o_tdo(tdo), .o_cpu_hold(cpu_hold),
      .o_write_mode(write_mode), .o_read_mode(read_mode),
      .o_token_busy(token_busy), .o_token(token), .o_token_valid(token_valid),
      .o_status(status)
   );

   jtag_user1_word_loader_ram #(.MEM_BYTES(16384)) loader (
      .i_clk(sys_clk), .i_rst(rst), .i_read_capture(1'b0), .i_token(token),
      .i_token_valid(token_valid), .i_write_mode(write_mode), .i_read_mode(read_mode),
      .o_wb_adr(wb_adr), .o_wb_dat(wb_dat), .o_wb_sel(wb_sel),
      .o_wb_we(wb_we), .o_wb_cyc(wb_cyc), .i_wb_rdt(wb_rdt),
      .i_wb_ack(wb_ack), .i_wb_error(wb_error),
      .o_read_data(read_data), .o_read_data_toggle(read_data_toggle),
      .o_read_complete(),
      .o_data_busy(data_busy), .o_address_error_set(address_error_set),
      .o_wb_error_set(wb_error_set), .o_overflow_set(overflow_set),
      .o_write_done(write_done)
   );

   servant_ram #(.depth(16384), .RESET_STRATEGY("MINI")) ram (
      .i_wb_clk(sys_clk), .i_wb_rst(rst), .i_wb_adr(wb_adr[13:2]),
      .i_wb_dat(wb_dat), .i_wb_sel(wb_sel), .i_wb_we(wb_we),
      .i_wb_cyc(wb_cyc), .o_wb_rdt(wb_rdt), .o_wb_ack(wb_ack)
   );

   always @(posedge sys_clk)
      if (wb_cyc && wb_ack && !wb_we) read_count <= read_count + 1;

   // Synchronize each scan start to a falling edge. Some callers return from
   // system-domain waits on a rising edge; starting the qualifier there can
   // make the first sampled TDO bit precede Capture-DR in the testbench.
   task scan_user1;
      input [32:0] input_token;
      output [32:0] sampled_tdo;
      integer bit_index;
      begin
         @(negedge tck);
         capture_shift = 1'b1;
         update = 1'b0;
         user1 = 1'b1;
         user2 = 1'b0;
         tdi = 1'b0;
         @(posedge tck);
         for (bit_index = 0; bit_index < 33; bit_index = bit_index + 1) begin
            @(negedge tck);
            tdi = input_token[bit_index];
            sampled_tdo[bit_index] = tdo;
            @(posedge tck);
         end
         @(negedge tck);
         capture_shift = 1'b0;
         update = 1'b1;
         @(posedge tck);
         @(negedge tck);
         update = 1'b0;
         @(posedge tck); // Select-DR
         @(negedge tck);
         @(posedge tck); // Idle keeps the capture/shift qualifier low
         @(negedge tck);
      end
   endtask

   task wait_data_idle;
      integer cycles;
      begin
         cycles = 0;
         while (status[3] && cycles < 80) begin
            @(posedge tck);
            cycles = cycles + 1;
         end
         repeat (4) @(posedge tck);
         if (status[3]) $fatal(1, "USER2 BUSY did not clear");
      end
   endtask

   initial begin
      repeat (6) @(posedge sys_clk);
      rst = 1'b0;
      repeat (6) @(posedge sys_clk);
      @(negedge tck);

      // Seed two words through the same JTAG token/CDC path.
      scan_user1({1'b1, 8'h04, 24'd0}, captured); // HOLD_SERV
      scan_user1({1'b1, 8'h01, 24'd0}, captured); // SET_ADDR 0
      scan_user1({1'b1, 8'h02, 24'd0}, captured); // WRITE
      scan_user1({1'b0, 32'h12345678}, captured);
      wait_data_idle();
      scan_user1({1'b0, 32'h89ABCDEF}, captured);
      wait_data_idle();
      if (ram.mem[0] !== 32'h12345678 || ram.mem[1] !== 32'h89ABCDEF)
         $fatal(1, "seed write mismatch");

      scan_user1({1'b1, 8'h01, 24'd0}, captured); // SET_ADDR 0
      scan_user1({1'b1, 8'h03, 24'd0}, captured); // READ; ignore this scan TDO
      scan_user1({1'b0, 32'd0}, captured);       // continuation shifts word 0
      if (captured[31:0] !== 32'h12345678)
         $fatal(1, "first continuation word mismatch: %08x", captured[31:0]);
      wait_data_idle();
      scan_user1({1'b1, 8'h06, 24'd0}, captured); // END scan shifts word 1
      if (captured[31:0] !== 32'h89ABCDEF)
         $fatal(1, "READ_DATA_END word mismatch: %08x", captured[31:0]);
      if (read_count != 2) $fatal(1, "expected two reads, got %0d", read_count);
      wait_data_idle();
      if (read_count != 2) $fatal(1, "READ_DATA_END triggered an extra read");

      // N=1: READ followed directly by READ_DATA_END, no continuation.
      scan_user1({1'b1, 8'h01, 24'd4}, captured);
      scan_user1({1'b1, 8'h03, 24'd0}, captured);
      scan_user1({1'b1, 8'h06, 24'd0}, captured);
      if (captured[31:0] !== 32'h89ABCDEF)
         $fatal(1, "single-word READ_DATA_END mismatch: %08x", captured[31:0]);
      toggle_before_end = read_data_toggle;
      wait_data_idle();
      if (read_count != 3 || read_data_toggle !== toggle_before_end)
         $fatal(1, "single-word end caused unexpected read/count=%0d", read_count);

      $display("PASS jtag_user1_word_loader_read_tb: USER1 TDO CDC, continuation, end, N=1");
      $finish;
   end
endmodule
`default_nettype wire
