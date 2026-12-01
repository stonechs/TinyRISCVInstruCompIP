`default_nettype none

// USER1 字加载器。TCK 是异步输入，由 i_sys_clk 同步采样并检测上升、下降事件。
// USER1 扫描寄存器、token 处理和 Wishbone 控制均由 i_sys_clk 驱动。
module jtag_user1_word_loader_sync_ip
  #(parameter MEM_BYTES = 16384,
    parameter WORD_ADDR_WIDTH = 16,
    parameter USER2_SCAN_WIDTH = 8,
    parameter DEBUG_TRACE = 0)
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

   localparam [7:0] OP_SET_ADDR      = 8'h01;
   localparam [7:0] OP_WRITE         = 8'h02;
   localparam [7:0] OP_READ          = 8'h03;
   localparam [7:0] OP_HOLD_SERV     = 8'h04;
   localparam [7:0] OP_RESUME_SERV   = 8'h05;
   localparam [7:0] OP_READ_DATA_END = 8'h06;

   // 每根 GW_JTAG 输出分别用两级寄存器同步到系统时钟域。
   reg tck_meta_sys = 1'b0;
   reg tck_sync_sys = 1'b0;
   reg tck_prev_sys = 1'b0;
   reg tdi_meta_sys = 1'b0;
   reg tdi_sync_sys = 1'b0;
   reg capture_shift_meta_sys = 1'b0;
   reg capture_shift_sync_sys = 1'b0;
   reg update_meta_sys = 1'b0;
   reg update_sync_sys = 1'b0;
   reg user1_meta_sys = 1'b0;
   reg user1_sync_sys = 1'b0;
   localparam [1:0] SCAN_IDLE = 2'd0, SCAN_SHIFT = 2'd1,
                    SCAN_COMPLETE = 2'd2, SCAN_DROP = 2'd3;
   reg [1:0] scan_phase = SCAN_IDLE;
   // USER1 共用一个 33 位寄存器：上升事件后右移以准备下一位 TDO，
   // 下降事件只把已稳定的 TDI 写入最高位。两种事件不会同时发生。
   reg [32:0] scan_shift_user1 = 33'd0;
   // USER2 保持原有 TCK 域 Capture/Shift 路径和状态双触发器同步。
   reg [USER2_SCAN_WIDTH-1:0] scan_shift_user2_tck = {USER2_SCAN_WIDTH{1'b0}};
   reg shift_capture_d_tck = 1'b0;
   reg [7:0] status_meta_tck = 8'd0;
   reg [7:0] status_sync_tck = 8'd0;
   reg token_valid = 1'b0;
   reg token_busy = 1'b0;
   reg serv_hold = 1'b0;
   reg write_mode = 1'b0;
   reg read_mode = 1'b0;
   reg address_error = 1'b0;
   reg wb_error = 1'b0;
   reg overflow = 1'b0;
   reg update_toggle = 1'b0;

   wire tck_fall_sys = !tck_sync_sys && tck_prev_sys;
   wire tck_rise_sys = tck_sync_sys && !tck_prev_sys;
   wire read_capture_start = tck_fall_sys && scan_phase == SCAN_IDLE &&
                             user1_sync_sys && capture_shift_sync_sys &&
                             !update_sync_sys && !token_busy;
   wire capture_start_tck = i_jtag_capture_shift && !shift_capture_d_tck;
   wire [32:0] user2_capture_word = DEBUG_TRACE ?
      {scan_shift_user1[32:8], status_sync_tck} : {25'd0, status_sync_tck};
   wire [USER2_SCAN_WIDTH:0] user2_capture_shift =
      {1'b0, user2_capture_word[USER2_SCAN_WIDTH-1:0]};
   wire [31:0] read_data;
   wire data_busy;
   wire address_error_set;
   wire wb_error_set;
   wire overflow_set;

   // USER2 首位在合并 Capture/Shift 拉高后立即可见，供首次下降沿取走。
   // 下一上升沿再把移位寄存器预推进到第二位，后续保持 TCK 域移位。
   assign o_jtag_tdo = i_jtag_user1 ? scan_shift_user1[0] :
      (i_jtag_user2 && capture_start_tck ? user2_capture_word[0] :
                                                scan_shift_user2_tck[0]);
   assign o_serv_hold = serv_hold;
   assign o_status = {
      (DEBUG_TRACE ? update_toggle : 1'b0), read_mode, write_mode, serv_hold,
      (token_busy | data_busy), wb_error, address_error, overflow
   };

   always @(posedge i_sys_clk) begin
      if (i_rst) begin
         tck_meta_sys <= 1'b0;
         tck_sync_sys <= 1'b0;
         tck_prev_sys <= 1'b0;
         tdi_meta_sys <= 1'b0;
         tdi_sync_sys <= 1'b0;
         capture_shift_meta_sys <= 1'b0;
         capture_shift_sync_sys <= 1'b0;
         update_meta_sys <= 1'b0;
         update_sync_sys <= 1'b0;
         user1_meta_sys <= 1'b0;
         user1_sync_sys <= 1'b0;
         scan_phase <= SCAN_IDLE;
         scan_shift_user1 <= 33'd0;
         token_valid <= 1'b0;
         token_busy <= 1'b0;
         serv_hold <= 1'b0;
         write_mode <= 1'b0;
         read_mode <= 1'b0;
         address_error <= 1'b0;
         wb_error <= 1'b0;
         overflow <= 1'b0;
         update_toggle <= 1'b0;
      end else begin
         tck_meta_sys <= i_jtag_tck;
         tck_sync_sys <= tck_meta_sys;
         tck_prev_sys <= tck_sync_sys;
         tdi_meta_sys <= i_jtag_tdi;
         tdi_sync_sys <= tdi_meta_sys;
         capture_shift_meta_sys <= i_jtag_capture_shift;
         capture_shift_sync_sys <= capture_shift_meta_sys;
         update_meta_sys <= i_jtag_update;
         update_sync_sys <= update_meta_sys;
         user1_meta_sys <= i_jtag_user1;
         user1_sync_sys <= user1_meta_sys;
         token_valid <= 1'b0;
         if (token_busy && !token_valid && !data_busy)
            token_busy <= 1'b0;

         // 主机已在本次上升沿读取当前位；随后推进到下一位，
         // 使 GW_JTAG 在下降沿取走下一位。
         if (tck_rise_sys && scan_phase == SCAN_SHIFT && user1_sync_sys)
            scan_shift_user1 <= {1'b0, scan_shift_user1[32:1]};
         // Capture the current free-running RAM output before the deferred
         // address increment takes effect. The scan register then holds the
         // sampled word; no RAM-output hold logic is added.
         if (scan_phase == SCAN_IDLE && user1_sync_sys &&
             capture_shift_sync_sys && !update_sync_sys)
            scan_shift_user1 <= {1'b0, read_data};

         if (tck_fall_sys) begin
            if (!user1_sync_sys) begin
               scan_phase <= SCAN_IDLE;
            end else if (update_sync_sys) begin
               // Update-DR 只在本次下降事件提交一次完整的 33 位 token。
               if (scan_phase == SCAN_COMPLETE) begin
                  if (DEBUG_TRACE) update_toggle <= !update_toggle;
                  if (!token_valid) begin
                     token_valid <= 1'b1;
                     token_busy <= 1'b1;
                  end else begin
                     overflow <= 1'b1;
                  end
               end
               scan_phase <= SCAN_IDLE;
            end else begin
               case (scan_phase)
                  SCAN_IDLE: if (capture_shift_sync_sys) begin
                     if (token_busy) begin
                        // Keep the pending token stable and discard this whole scan.
                        overflow <= 1'b1;
                        scan_phase <= SCAN_DROP;
                     end else begin
                        scan_phase <= SCAN_SHIFT;
                     end
                  end
                  SCAN_SHIFT: begin
                     if (!capture_shift_sync_sys) begin
                        // The first falling event after Shift ends samples
                        // the final TDI bit and completes this frame.
                        scan_shift_user1[32] <= tdi_sync_sys;
                        scan_phase <= SCAN_COMPLETE;
                     end else begin
                        // Shift 期间的常规采样；末位在 qualifier 结束后另行采样。
                        scan_shift_user1[32] <= tdi_sync_sys;
                     end
                  end
                  SCAN_COMPLETE: begin end
                  SCAN_DROP: if (!capture_shift_sync_sys) scan_phase <= SCAN_IDLE;
               endcase
            end
         end
         if (address_error_set) address_error <= 1'b1;
         if (wb_error_set) wb_error <= 1'b1;
         if (overflow_set) overflow <= 1'b1;

         if (token_valid && scan_shift_user1[32]) begin
            write_mode <= 1'b0;
            read_mode <= 1'b0;
            case (scan_shift_user1[31:24])
               OP_SET_ADDR: begin end
               OP_WRITE: write_mode <= 1'b1;
               OP_READ: read_mode <= 1'b1;
               OP_READ_DATA_END: begin end
               OP_HOLD_SERV: begin
                  serv_hold <= 1'b1;
                  address_error <= 1'b0;
                  wb_error <= 1'b0;
                  overflow <= 1'b0;
               end
               OP_RESUME_SERV: serv_hold <= 1'b0;
               default: begin end
            endcase
         end
      end
   end

   // USER2 保留原有 TCK 域 Capture/Shift 和状态双触发器同步路径。
   // 系统域扫描计数放在 USER2[15:8]，原状态字仍放在 USER2[7:0]。
   always @(posedge i_jtag_tck) begin
      shift_capture_d_tck <= i_jtag_capture_shift;
      status_meta_tck <= o_status;
      status_sync_tck <= status_meta_tck;
      if (i_rst) begin
         shift_capture_d_tck <= 1'b0;
         status_meta_tck <= 8'd0;
         status_sync_tck <= 8'd0;
         scan_shift_user2_tck <= {USER2_SCAN_WIDTH{1'b0}};
      end else begin
         if (i_jtag_user2 && i_jtag_capture_shift) begin
            if (capture_start_tck) begin
               scan_shift_user2_tck <= user2_capture_shift[USER2_SCAN_WIDTH:1];
            end else begin
               scan_shift_user2_tck <= {i_jtag_tdi, scan_shift_user2_tck[USER2_SCAN_WIDTH-1:1]};
            end
         end
      end
   end

   jtag_user1_word_loader_ram #(.MEM_BYTES(MEM_BYTES),
      .WORD_ADDR_WIDTH(WORD_ADDR_WIDTH), .BUFFER_READ_DATA(0),
      .DEFER_READ_ADDRESS_INCREMENT(1)) ram_controller (
      .i_clk(i_sys_clk), .i_rst(i_rst), .i_read_capture(read_capture_start),
      .i_token(scan_shift_user1),
      .i_token_valid(token_valid), .i_write_mode(write_mode),
      .i_read_mode(read_mode), .o_wb_adr(o_wb_adr),
      .o_wb_dat(o_wb_dat), .o_wb_sel(o_wb_sel), .o_wb_we(o_wb_we),
      .o_wb_cyc(o_wb_cyc), .i_wb_rdt(i_wb_rdt),
      .i_wb_ack(i_wb_ack), .i_wb_error(i_wb_error),
      .o_read_data(read_data), .o_read_data_toggle(),
      .o_read_complete(),
      .o_data_busy(data_busy), .o_address_error_set(address_error_set),
      .o_wb_error_set(wb_error_set), .o_overflow_set(overflow_set),
      .o_write_done()
   );
endmodule

`default_nettype wire
