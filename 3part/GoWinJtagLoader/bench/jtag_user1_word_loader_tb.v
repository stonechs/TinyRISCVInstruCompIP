`timescale 1ns/1ps
`default_nettype none

module jtag_user1_word_loader_tb;
   reg tck = 1'b0;
   reg sys_clk = 1'b0;
   reg sys_enable = 1'b1;
   reg rst = 1'b1;
   reg tdi = 1'b0;
   reg capture_shift = 1'b0;
   reg update = 1'b0;
   reg user1 = 1'b0;
   reg user2 = 1'b0;
   reg address_error_set = 1'b0;
   reg wb_error_set = 1'b0;
   reg overflow_set = 1'b0;
   wire tdo;
   wire cpu_hold;
   wire write_mode;
   wire read_mode;
   wire token_busy;
   wire [32:0] token;
   wire token_valid;
   wire [7:0] status;

   always #1 tck = ~tck;
   always begin
      #5;
      if (sys_enable) sys_clk = ~sys_clk;
      else sys_clk = 1'b0;
   end

   jtag_user1_word_loader_core dut (
      .i_tck (tck), .i_sys_clk (sys_clk), .i_rst (rst),
      .i_tdi (tdi), .i_capture_shift (capture_shift), .i_update (update),
      .i_user1 (user1), .i_user2 (user2), .i_tdo_data (32'd0),
      .i_data_busy (1'b0),
      .i_address_error_set (address_error_set), .i_wb_error_set (wb_error_set),
      .i_overflow_set (overflow_set),
      .o_tdo (tdo), .o_cpu_hold (cpu_hold), .o_write_mode (write_mode),
      .o_read_mode (read_mode), .o_token_busy (token_busy),
      .o_token (token), .o_token_valid (token_valid), .o_status (status)
   );

   task automatic tck_pulse;
      begin
         #0.5 tck = 1'b1;
         #0.5 tck = 1'b0;
         #0.1;
      end
   endtask

   task automatic wait_system_idle;
      integer n;
      begin
         n = 0;
         while ((status[3] !== 1'b0) && (n < 40)) begin
            tck_pulse();
            n = n + 1;
         end
         repeat (4) tck_pulse();
         if (status[3] !== 1'b0) $fatal(1, "token handshake did not become idle");
      end
   endtask

   task automatic send_user1(input [32:0] value);
      integer bit_index;
      begin
         user1 = 1'b1;
         user2 = 1'b0;
         capture_shift = 1'b1;
         tdi = 1'b0;
         tck_pulse();
         for (bit_index = 0; bit_index < 33; bit_index = bit_index + 1) begin
            tdi = value[bit_index];
            tck_pulse();
         end
         capture_shift = 1'b0;
         update = 1'b1;
         tck_pulse();
         update = 1'b0;
         tck_pulse();
      end
   endtask

   task automatic read_user2(output [7:0] value);
      integer bit_index;
      begin
         user1 = 1'b0;
         user2 = 1'b1;
         capture_shift = 1'b1;
         tdi = 1'b0;
         tck_pulse();
         for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
            value[bit_index] = tdo;
            tck_pulse();
         end
         capture_shift = 1'b0;
         update = 1'b1;
         tck_pulse();
         update = 1'b0;
         user2 = 1'b0;
         tck_pulse();
      end
   endtask

   reg [7:0] observed_status;
   initial begin
      repeat (4) @(posedge sys_clk);
      rst = 1'b0;
      repeat (4) @(posedge sys_clk);
      wait_system_idle();

      // Reset behavior: SERV starts running and all sticky status bits clear.
      read_user2(observed_status);
      if (observed_status !== 8'h00)
         $fatal(1, "reset USER2 status expected 00, got %02x", observed_status);
      if (cpu_hold !== 1'b0) $fatal(1, "SERV must run after reset");

      // Control-token decode and USER2 status byte bit order.
      send_user1({1'b1, 8'h02, 24'd0}); // WRITE
      wait_system_idle();
      if (write_mode !== 1'b1 || read_mode !== 1'b0)
         $fatal(1, "WRITE mode decode failed");
      if (token !== {1'b1, 8'h02, 24'd0})
         $fatal(1, "33-bit token CDC corrupted WRITE token: %09x", token);
      read_user2(observed_status);
      if (observed_status !== 8'h20)
         $fatal(1, "WRITE USER2 expected 20, got %02x", observed_status);

      send_user1({1'b1, 8'h03, 24'd0}); // READ exits WRITE
      wait_system_idle();
      if (write_mode !== 1'b0 || read_mode !== 1'b1)
         $fatal(1, "READ mode decode failed");
      read_user2(observed_status);
      if (observed_status !== 8'h40)
         $fatal(1, "READ USER2 expected 40, got %02x", observed_status);

      send_user1({1'b1, 8'h06, 24'd0}); // READ_DATA_END
      wait_system_idle();
      if (read_mode !== 1'b0) $fatal(1, "READ_DATA_END did not exit READ mode");

      // Freeze the system domain to force a deterministic mailbox overrun.
      @(negedge sys_clk);
      sys_enable = 1'b0;
      #1;
      send_user1({1'b1, 8'h02, 24'd0}); // accepted WRITE remains in mailbox
      send_user1({1'b1, 8'h04, 24'd0}); // rejected HOLD must not overwrite it
      if (status[0] !== 1'b1) $fatal(1, "busy token rejection did not set OVERFLOW");
      sys_enable = 1'b1;
      repeat (8) @(posedge sys_clk);
      wait_system_idle();
      if (write_mode !== 1'b1 || cpu_hold !== 1'b0)
         $fatal(1, "busy rejection overwrote the in-flight WRITE token");
      if (token !== {1'b1, 8'h02, 24'd0})
         $fatal(1, "busy rejection changed the retained token: %09x", token);
      read_user2(observed_status);
      if (observed_status !== 8'h21)
         $fatal(1, "overflow USER2 expected 21, got %02x", observed_status);

      // An accepted HOLD starts a new session and clears sticky errors.
      @(negedge sys_clk);
      address_error_set = 1'b1;
      wb_error_set = 1'b1;
      @(negedge sys_clk);
      address_error_set = 1'b0;
      wb_error_set = 1'b0;
      repeat (3) @(posedge sys_clk);
      read_user2(observed_status);
      if (observed_status !== 8'h27)
         $fatal(1, "sticky error USER2 expected 27, got %02x", observed_status);
      send_user1({1'b1, 8'h04, 24'd0});
      wait_system_idle();
      repeat (4) tck_pulse(); // allow overflow-clear toggle to cross to TCK
      if (cpu_hold !== 1'b1 || write_mode !== 1'b0)
         $fatal(1, "HOLD_SERV decode failed");
      read_user2(observed_status);
      if (observed_status !== 8'h10)
         $fatal(1, "HOLD did not clear sticky errors/status: %02x", observed_status);

      send_user1({1'b1, 8'h05, 24'd0}); // RESUME_SERV
      wait_system_idle();
      if (cpu_hold !== 1'b0) $fatal(1, "RESUME_SERV did not release SERV");
      read_user2(observed_status);
      if (observed_status !== 8'h00)
         $fatal(1, "final USER2 expected 00, got %02x", observed_status);

      // A Wishbone/address-path drop is synchronized from the system domain
      // into the same sticky USER2 OVERFLOW bit used by mailbox rejection.
      @(negedge sys_clk);
      overflow_set = 1'b1;
      @(negedge sys_clk);
      overflow_set = 1'b0;
      repeat (4) tck_pulse();
      read_user2(observed_status);
      if (observed_status !== 8'h01)
         $fatal(1, "system-domain overflow USER2 expected 01, got %02x", observed_status);
      send_user1({1'b1, 8'h04, 24'd0});
      wait_system_idle();
      repeat (4) tck_pulse();
      read_user2(observed_status);
      if (observed_status !== 8'h10)
         $fatal(1, "HOLD did not clear system-domain overflow: %02x", observed_status);

      $display("PASS jtag_user1_word_loader_tb: token CDC, busy drop, USER2, HOLD/RESUME");
      $finish;
   end
endmodule

`default_nettype wire
