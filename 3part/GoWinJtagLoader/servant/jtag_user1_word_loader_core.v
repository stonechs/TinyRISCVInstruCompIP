`default_nettype none

// USER1 token receiver for the Tang Nano 4K word loader.
module jtag_user1_word_loader_core
  (input wire i_tck,
   input wire i_sys_clk,
   input wire i_rst,
   input wire i_tdi,
   input wire i_capture_shift,
   input wire i_update,
   input wire i_user1,
   input wire i_user2,
   input wire [31:0] i_tdo_data,
   input wire i_data_busy,
   input wire i_address_error_set,
   input wire i_wb_error_set,
   input wire i_overflow_set,
   output wire o_tdo,
   output wire o_cpu_hold,
   output wire o_write_mode,
   output wire o_read_mode,
   output wire o_token_busy,
   output wire [32:0] o_token,
   output wire o_token_valid,
   output wire [7:0] o_status);

   localparam [7:0] OP_SET_ADDR      = 8'h01;
   localparam [7:0] OP_WRITE         = 8'h02;
   localparam [7:0] OP_READ          = 8'h03;
   localparam [7:0] OP_HOLD_SERV     = 8'h04;
   localparam [7:0] OP_RESUME_SERV   = 8'h05;
   localparam [7:0] OP_READ_DATA_END = 8'h06;

   reg [32:0] scan_shift_user1 = 33'd0;
   reg [32:0] scan_shift_user2 = 33'd0;
   reg shift_capture_d = 1'b0;
   reg update_d = 1'b0;
   reg [32:0] token_mailbox_tck = 33'd0;
   reg req_tck = 1'b0;
   reg ack_meta_tck = 1'b0;
   reg ack_sync_tck = 1'b0;
   reg overflow_tck = 1'b0;

   reg req_meta_sys = 1'b0;
   reg req_sync_sys = 1'b0;
   reg ack_sys = 1'b0;
   reg token_dispatched_sys = 1'b0;
   reg serv_hold_sys = 1'b0;
   reg write_mode_sys = 1'b0;
   reg read_mode_sys = 1'b0;
   reg address_error_sys = 1'b0;
   reg wb_error_sys = 1'b0;
   reg overflow_clear_toggle_sys = 1'b0;
   reg overflow_path_sys = 1'b0;

   reg clear_meta_tck = 1'b0;
   reg clear_sync_tck = 1'b0;
   reg clear_seen_tck = 1'b0;
   reg overflow_path_meta_tck = 1'b0;
   reg overflow_path_sync_tck = 1'b0;

   reg hold_meta_tck = 1'b0;
   reg hold_sync_tck = 1'b0;
   reg write_meta_tck = 1'b0;
   reg write_sync_tck = 1'b0;
   reg read_meta_tck = 1'b0;
   reg read_sync_tck = 1'b0;
   reg address_error_meta_tck = 1'b0;
   reg address_error_sync_tck = 1'b0;
   reg wb_error_meta_tck = 1'b0;
   reg wb_error_sync_tck = 1'b0;
   reg data_busy_meta_tck = 1'b0;
   reg data_busy_sync_tck = 1'b0;

   wire capture_start = i_capture_shift && !shift_capture_d;
   wire update_start = i_update && !update_d;
   wire token_busy_tck = (req_tck != ack_sync_tck);
   wire token_pending_sys = (req_sync_sys != ack_sys);
   wire [7:0] status_tck = {
      1'b0,
      read_sync_tck,
      write_sync_tck,
      hold_sync_tck,
      (token_busy_tck | data_busy_sync_tck),
      wb_error_sync_tck,
      address_error_sync_tck,
      (overflow_tck | overflow_path_sync_tck)
   };

   assign o_tdo = i_user1 ? scan_shift_user1[0] : scan_shift_user2[0];
   // Dispatch a mailbox token once, then keep it owned until any Wishbone
   // access and serial address increment have completed. This lets the RAM
   // controller use the stable mailbox payload directly instead of copying
   // a 32-bit write-data register.
   assign o_token_valid = token_pending_sys && !token_dispatched_sys;
   assign o_cpu_hold = serv_hold_sys;
   assign o_write_mode = write_mode_sys;
   assign o_read_mode = read_mode_sys;
   assign o_token_busy = token_busy_tck;
   assign o_token = token_mailbox_tck;
   assign o_status = status_tck;

   // USER1 and USER2 have separate serial data registers, as they are distinct
   // JTAG instructions. USER1 shifts a token while returning the prior read
   // word; USER2 independently shifts the captured status byte.
   always @(posedge i_tck) begin
      shift_capture_d <= i_capture_shift;
      update_d <= i_update;
      ack_meta_tck <= ack_sys;
      ack_sync_tck <= ack_meta_tck;
      clear_meta_tck <= overflow_clear_toggle_sys;
      clear_sync_tck <= clear_meta_tck;
      overflow_path_meta_tck <= overflow_path_sys;
      overflow_path_sync_tck <= overflow_path_meta_tck;
      data_busy_meta_tck <= i_data_busy;
      data_busy_sync_tck <= data_busy_meta_tck;

      hold_meta_tck <= serv_hold_sys;
      hold_sync_tck <= hold_meta_tck;
      write_meta_tck <= write_mode_sys;
      write_sync_tck <= write_meta_tck;
      read_meta_tck <= read_mode_sys;
      read_sync_tck <= read_meta_tck;
      address_error_meta_tck <= address_error_sys;
      address_error_sync_tck <= address_error_meta_tck;
      wb_error_meta_tck <= wb_error_sys;
      wb_error_sync_tck <= wb_error_meta_tck;

      if (i_rst) begin
         scan_shift_user1 <= 33'd0;
         scan_shift_user2 <= 33'd0;
         data_busy_meta_tck <= 1'b0;
         data_busy_sync_tck <= 1'b0;
         shift_capture_d <= 1'b0;
         update_d <= 1'b0;
         token_mailbox_tck <= 33'd0;
         req_tck <= 1'b0;
         ack_meta_tck <= 1'b0;
         ack_sync_tck <= 1'b0;
         overflow_tck <= 1'b0;
         clear_meta_tck <= 1'b0;
         clear_sync_tck <= 1'b0;
         clear_seen_tck <= 1'b0;
         overflow_path_meta_tck <= 1'b0;
         overflow_path_sync_tck <= 1'b0;
         hold_meta_tck <= 1'b0;
         hold_sync_tck <= 1'b0;
         write_meta_tck <= 1'b0;
         write_sync_tck <= 1'b0;
         read_meta_tck <= 1'b0;
         read_sync_tck <= 1'b0;
         address_error_meta_tck <= 1'b0;
         address_error_sync_tck <= 1'b0;
         wb_error_meta_tck <= 1'b0;
         wb_error_sync_tck <= 1'b0;
      end else begin
         // Update-DR terminates the current scan and explicitly rearms the
         // next Capture-DR edge, even if the vendor TAP qualifier has no
         // intervening low system-clock sample.
         if (update_start) shift_capture_d <= 1'b0;
         if (clear_sync_tck != clear_seen_tck) begin
            clear_seen_tck <= clear_sync_tck;
            overflow_tck <= 1'b0;
         end
         if (i_user1 && i_capture_shift) begin
            if (capture_start)
               // The synchronous RAM output is held stable between bus reads.
               // The READ request starts as soon as the synchronized token is
               // visible; Capture-DR samples that bundled data value.
               scan_shift_user1 <= {1'b0, i_tdo_data};
            else
               scan_shift_user1 <= {i_tdi, scan_shift_user1[32:1]};
         end else if (i_user2 && i_capture_shift) begin
            if (capture_start)
               scan_shift_user2 <= {25'd0, status_tck};
            else
               scan_shift_user2 <= {i_tdi, scan_shift_user2[32:1]};
         end

         if (i_user1 && update_start) begin
            if (!token_busy_tck) begin
               token_mailbox_tck <= scan_shift_user1;
               req_tck <= !req_tck;
            end else begin
               // Preserve the in-flight token; reject only this new scan.
               overflow_tck <= 1'b1;
            end
         end
      end
   end

   // Toggle req/ack handshake. token_mailbox_tck stays unchanged until the
   // system domain has consumed it and the acknowledgement has returned.
   always @(posedge i_sys_clk) begin
      req_meta_sys <= req_tck;
      req_sync_sys <= req_meta_sys;
      if (i_rst) begin
         req_meta_sys <= 1'b0;
         req_sync_sys <= 1'b0;
         ack_sys <= 1'b0;
         token_dispatched_sys <= 1'b0;
         serv_hold_sys <= 1'b0;
         write_mode_sys <= 1'b0;
         read_mode_sys <= 1'b0;
         address_error_sys <= 1'b0;
         wb_error_sys <= 1'b0;
         overflow_clear_toggle_sys <= 1'b0;
         overflow_path_sys <= 1'b0;
      end else begin
         if (i_address_error_set) address_error_sys <= 1'b1;
         if (i_wb_error_set) wb_error_sys <= 1'b1;
         if (i_overflow_set) overflow_path_sys <= 1'b1;

         if (!token_pending_sys) begin
            token_dispatched_sys <= 1'b0;
         end else if (!token_dispatched_sys) begin
            token_dispatched_sys <= 1'b1;
            if (token_mailbox_tck[32]) begin
               // Every accepted control token exits the current data mode.
               write_mode_sys <= 1'b0;
               read_mode_sys <= 1'b0;
               case (token_mailbox_tck[31:24])
                  OP_SET_ADDR: begin end
                  OP_WRITE: write_mode_sys <= 1'b1;
                  OP_READ: read_mode_sys <= 1'b1;
                  OP_HOLD_SERV: begin
                     serv_hold_sys <= 1'b1;
                     address_error_sys <= 1'b0;
                     wb_error_sys <= 1'b0;
                     overflow_path_sys <= 1'b0;
                     overflow_clear_toggle_sys <= !overflow_clear_toggle_sys;
                  end
                  OP_RESUME_SERV: serv_hold_sys <= 1'b0;
                  OP_READ_DATA_END: begin end
                  default: begin end
               endcase
            end
         end else if (!i_data_busy) begin
            ack_sys <= req_sync_sys;
            token_dispatched_sys <= 1'b0;
         end
      end
   end
endmodule

`default_nettype wire
