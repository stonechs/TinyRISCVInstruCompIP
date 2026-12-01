`timescale 1ns/1ps
`default_nettype none
module jtag_user1_word_loader_system_tb #(
   parameter SERV_WIDTH = 1,
   parameter SERV_COMPRESS = 0
);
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
   wire [7:0] status;
   wire [31:0] wb_adr, wb_dat, wb_rdt;
   wire [3:0] wb_sel;
   wire wb_we, wb_cyc, wb_ack, wb_error;
   wire cpu_reset;
   wire gpio;
   wire [31:0] debug_status;
   integer read_count = 0;
   integer index;
   reg [32:0] captured;
   reg [7:0] sampled_status;
   reg [31:0] program_words [0:4];
   reg [31:0] replacement_words [0:4];
   reg [31:0] random_words [0:7];
   reg [31:0] prng;
   reg [31:0] old_word;

   always #18 tck = !tck;       // 27.78 MHz TCK equivalent
   always #9 sys_clk = !sys_clk; // 55.56 MHz system-clock equivalent

   jtag_user1_word_loader_ip #(.MEM_BYTES(16384)) loader_ip (
      .i_sys_clk(sys_clk), .i_rst(rst),
      .i_jtag_tck(tck), .i_jtag_tdi(tdi),
      .i_jtag_capture_shift(capture_shift), .i_jtag_update(update),
      .i_jtag_user1(user1), .i_jtag_user2(user2), .o_jtag_tdo(tdo),
      .o_wb_adr(wb_adr), .o_wb_dat(wb_dat), .o_wb_sel(wb_sel),
      .o_wb_we(wb_we), .o_wb_cyc(wb_cyc), .i_wb_rdt(wb_rdt),
      .i_wb_ack(wb_ack), .i_wb_error(wb_error),
      .o_serv_hold(cpu_hold), .o_status(status)
   );

   servant_jtag_ram_system #(.MEM_BYTES(16384), .RAM_INIT_FILE(""),
      .SERV_WIDTH(SERV_WIDTH), .SERV_COMPRESS(SERV_COMPRESS)) system (
      .i_clk(sys_clk), .i_rst(rst), .i_loader_mode(cpu_hold),
      .i_loader_adr(wb_adr), .i_loader_dat(wb_dat), .i_loader_sel(wb_sel),
      .i_loader_we(wb_we), .i_loader_cyc(wb_cyc),
      .o_loader_rdt(wb_rdt), .o_loader_ack(wb_ack), .o_loader_error(wb_error),
      .o_cpu_reset(cpu_reset), .o_gpio(gpio), .o_debug_status(debug_status)
   );

   always @(posedge sys_clk)
      if (wb_cyc && wb_ack && !wb_we && cpu_hold) read_count <= read_count + 1;

   always @(posedge sys_clk)
      if (!system.cpu_cyc && system.cpu_ack)
         $fatal(1, "stale CPU RAM ACK asserted while cpu_cyc is low");

   // Exercise actual SERV instruction execution after reset and after RESUME.
   // The first image sets GPIO=1; the JTAG-loaded replacement sets GPIO=0.
   task wait_gpio;
      input expected;
      input integer timeout_cycles;
      integer cycles;
      begin
         cycles = 0;
         while ((gpio !== expected) && (cycles < timeout_cycles)) begin
            @(posedge sys_clk);
            cycles = cycles + 1;
         end
         if (gpio !== expected)
            $fatal(1, "GPIO did not reach %0d within %0d system clocks", expected, timeout_cycles);
      end
   endtask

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
         @(posedge tck); // Capture-DR
         for (bit_index = 0; bit_index < 33; bit_index = bit_index + 1) begin
            @(negedge tck);
            tdi = input_token[bit_index];
            sampled_tdo[bit_index] = tdo;
            @(posedge tck); // Shift-DR
         end
         @(negedge tck);
         capture_shift = 1'b0;
         update = 1'b1;
         @(posedge tck); // Update-DR
         @(negedge tck);
         update = 1'b0;
         @(posedge tck); // Select-DR
         @(negedge tck);
         @(posedge tck); // Idle
      end
   endtask

   task scan_user2;
      output [7:0] sampled;
      integer bit_index;
      reg [32:0] ignored;
      begin
         @(negedge tck);
         capture_shift = 1'b1;
         update = 1'b0;
         user1 = 1'b0;
         user2 = 1'b1;
         tdi = 1'b0;
         @(posedge tck); // Capture-DR
         for (bit_index = 0; bit_index < 33; bit_index = bit_index + 1) begin
            @(negedge tck);
            ignored[bit_index] = tdo;
            @(posedge tck); // Shift-DR
         end
         sampled = ignored[7:0];
         @(negedge tck);
         capture_shift = 1'b0;
         update = 1'b1;
         @(posedge tck); // Update-DR
         @(negedge tck);
         update = 1'b0;
         user2 = 1'b0;
         user1 = 1'b1;
         @(posedge tck); // Select-DR
         @(negedge tck);
         @(posedge tck); // Idle
      end
   endtask

   task wait_loader_idle;
      integer cycles;
      begin
         cycles = 0;
         while (status[3] && cycles < 120) begin
            @(posedge tck);
            cycles = cycles + 1;
         end
         repeat (4) @(posedge tck);
         if (status[3]) $fatal(1, "loader BUSY did not clear");
      end
   endtask

   initial begin
      program_words[0] = 32'h40000537; // lui  a0, 0x40000
      program_words[1] = 32'h00050513; // addi a0, a0, 0
      program_words[2] = 32'h00100293; // addi t0, zero, 1
      program_words[3] = 32'h00550023; // sb   t0, 0(a0)
      program_words[4] = 32'h0000006f; // jal  zero, 0
      replacement_words[0] = program_words[0];
      replacement_words[1] = program_words[1];
      replacement_words[2] = 32'h00000293; // addi t0, zero, 0
      replacement_words[3] = program_words[3];
      replacement_words[4] = program_words[4];
      prng = 32'h6d2b79f5;
      for (index = 0; index < 8; index = index + 1) begin
         prng = prng ^ (prng << 13);
         prng = prng ^ (prng >> 17);
         prng = prng ^ (prng << 5);
         random_words[index] = prng ^ (index * 32'h01010101);
      end

      // Initial boot image: demonstrate reset release starts SERV by itself.
      repeat (6) @(posedge sys_clk);
      for (index = 0; index < 5; index = index + 1)
         system.program_ram.mem[index] = program_words[index];
      rst = 1'b0;
      repeat (5) @(posedge sys_clk);
      if (cpu_reset) $fatal(1, "SERV remained reset after external reset release");
      wait_gpio(1'b1, 5000);

      scan_user1({1'b1, 8'h04, 24'd0}, captured); // HOLD_SERV
      wait_loader_idle();
      if (!cpu_hold || !cpu_reset) $fatal(1, "HOLD_SERV did not stop SERV");
      old_word = system.program_ram.mem[0];

      // Load replacement program through the USER1 token/CDC/Wishbone path.
      scan_user1({1'b1, 8'h01, 24'd0}, captured); // SET_ADDR 0
      scan_user1({1'b1, 8'h02, 24'd0}, captured); // WRITE
      for (index = 0; index < 5; index = index + 1) begin
         scan_user1({1'b0, replacement_words[index]}, captured);
      end
      wait_loader_idle();
      if (system.program_ram.mem[0] !== program_words[0] ||
          system.program_ram.mem[1] !== program_words[1] ||
          system.program_ram.mem[2] !== replacement_words[2] ||
          system.program_ram.mem[3] !== program_words[3] ||
          system.program_ram.mem[4] !== program_words[4])
         $fatal(1, "JTAG-loaded program image does not match expected words");

      // Read all five loaded words. Each continuation returns its current
      // prefetched word while requesting the next; END returns only word 4.
      scan_user1({1'b1, 8'h01, 24'd0}, captured);
      scan_user1({1'b1, 8'h03, 24'd0}, captured); // READ starts word 0
      for (index = 0; index < 4; index = index + 1) begin
         scan_user1({1'b0, 32'd0}, captured);
         if (captured[31:0] !== replacement_words[index])
            $fatal(1, "readback word %0d mismatch: %08x", index, captured[31:0]);
         wait_loader_idle();
      end
      scan_user1({1'b1, 8'h06, 24'd0}, captured);
      if (captured[31:0] !== program_words[4])
         $fatal(1, "READ_DATA_END word mismatch: %08x", captured[31:0]);
      wait_loader_idle();
      if (read_count != 5) $fatal(1, "expected five RAM reads, got %0d", read_count);

      // Deterministic pseudo-random block verifies arbitrary TDO bit patterns
      // and catches address/data coupling errors across a longer transfer.
      scan_user1({1'b1, 8'h01, 24'h000080}, captured); // SET_ADDR 0x80
      scan_user1({1'b1, 8'h02, 24'd0}, captured); // WRITE
      for (index = 0; index < 8; index = index + 1)
         scan_user1({1'b0, random_words[index]}, captured);
      wait_loader_idle();
      scan_user1({1'b1, 8'h01, 24'h000080}, captured);
      scan_user1({1'b1, 8'h03, 24'd0}, captured);
      for (index = 0; index < 7; index = index + 1) begin
         scan_user1({1'b0, 32'd0}, captured);
         if (captured[31:0] !== random_words[index])
            $fatal(1, "pseudo-random readback word %0d mismatch: %08x", index, captured[31:0]);
         wait_loader_idle();
      end
      scan_user1({1'b1, 8'h06, 24'd0}, captured);
      if (captured[31:0] !== random_words[7])
         $fatal(1, "pseudo-random READ_DATA_END mismatch: %08x", captured[31:0]);
      wait_loader_idle();
      if (read_count != 13) $fatal(1, "expected thirteen RAM reads, got %0d", read_count);
      scan_user2(sampled_status);
      if (sampled_status[0] || sampled_status[1] || sampled_status[2])
         $fatal(1, "unexpected USER2 error after consecutive writes: %02x", sampled_status);

      // The last aligned word is valid. Reading it as N=1 must not read past RAM.
      scan_user1({1'b1, 8'h01, 24'h003ffc}, captured);
      scan_user1({1'b1, 8'h02, 24'd0}, captured);
      scan_user1({1'b0, 32'hfeedc0de}, captured);
      wait_loader_idle();
      scan_user1({1'b1, 8'h01, 24'h003ffc}, captured);
      scan_user1({1'b1, 8'h03, 24'd0}, captured);
      scan_user1({1'b1, 8'h06, 24'd0}, captured);
      if (captured[31:0] !== 32'hfeedc0de)
         $fatal(1, "last valid RAM word mismatch: %08x", captured[31:0]);
      wait_loader_idle();
      if (read_count != 14) $fatal(1, "READ_DATA_END caused extra/out-of-range read, count=%0d", read_count);

      // Unaligned and out-of-range byte addresses are rejected over USER2.
      scan_user1({1'b1, 8'h01, 24'h000001}, captured); // unaligned
      scan_user1({1'b1, 8'h03, 24'd0}, captured);
      wait_loader_idle();
      scan_user2(sampled_status);
      if (!sampled_status[1] || !sampled_status[6])
         $fatal(1, "USER2 failed to report unaligned READ: %02x", sampled_status);
      scan_user1({1'b1, 8'h04, 24'd0}, captured); // clear sticky error
      scan_user1({1'b1, 8'h01, 24'h004000}, captured); // first byte past 16 KiB
      scan_user1({1'b1, 8'h03, 24'd0}, captured);
      wait_loader_idle();
      scan_user2(sampled_status);
      if (!sampled_status[1] || !sampled_status[6])
         $fatal(1, "USER2 failed to report out-of-range READ: %02x", sampled_status);

      // An accepted control token aborts READ mode; a following data token
      // cannot issue another RAM transaction.
      scan_user1({1'b1, 8'h04, 24'd0}, captured); // also clears sticky errors
      wait_loader_idle();
      scan_user1({1'b1, 8'h01, 24'd0}, captured);
      scan_user1({1'b1, 8'h03, 24'd0}, captured);
      wait_loader_idle();
      scan_user1({1'b1, 8'h01, 24'd0}, captured); // exits READ mode
      wait_loader_idle();
      if (status[6]) $fatal(1, "SET_ADDR did not terminate READ mode");
      scan_user1({1'b0, 32'hdeadc0de}, captured);
      wait_loader_idle();
      if (system.program_ram.mem[0] !== 32'h40000537)
         $fatal(1, "data token after READ abort unexpectedly wrote RAM");

      scan_user2(sampled_status);
      if (sampled_status[0] || sampled_status[1] || sampled_status[2] ||
          sampled_status[3] || sampled_status[6])
         $fatal(1, "USER2 status unexpected after HOLD clear/read abort: %02x", sampled_status);

      scan_user1({1'b1, 8'h05, 24'd0}, captured); // RESUME_SERV
      wait_loader_idle();
      if (cpu_hold || cpu_reset) $fatal(1, "RESUME_SERV did not release SERV");
      wait_gpio(1'b0, 5000);
      if (read_count != 15) $fatal(1, "unexpected total RAM read count %0d", read_count);

      $display("PASS jtag_user1_word_loader_system_tb: SERV boot/HOLD, random RAM write/read, boundary errors, USER2, abort, RESUME");
      $finish;
   end
endmodule
`default_nettype wire
