`default_nettype none

// Stage-2 data path for the minimal 33-bit USER1 word loader. Control tokens
// update the byte address or select write mode; data tokens issue one
// full-word Wishbone read/write. Reads use a bundled-data toggle to transfer
// completed RAM words to the TCK-domain scan shifter.
module jtag_user1_word_loader_ram
  #(parameter MEM_BYTES = 16384,
    parameter WORD_ADDR_WIDTH = 16,
    parameter BUFFER_READ_DATA = 1,
    parameter DEFER_READ_ADDRESS_INCREMENT = 0)
  (input wire i_clk,
   input wire i_rst,
   input wire i_read_capture,
   input wire [32:0] i_token,
   input wire i_token_valid,
   input wire i_write_mode,
   input wire i_read_mode,
   output wire [31:0] o_wb_adr,
   output wire [31:0] o_wb_dat,
   output wire [3:0] o_wb_sel,
   output wire o_wb_we,
   output wire o_wb_cyc,
   input wire [31:0] i_wb_rdt,
   input wire i_wb_ack,
   input wire i_wb_error,
   output wire [31:0] o_read_data,
   output reg o_read_data_toggle,
   output wire o_read_complete,
   output wire o_data_busy,
   output reg o_address_error_set,
   output reg o_wb_error_set,
   output reg o_overflow_set,
   output reg o_write_done);

   localparam [7:0] OP_SET_ADDR = 8'h01;

   reg [WORD_ADDR_WIDTH-1:0] word_address = {WORD_ADDR_WIDTH{1'b0}};
   reg address_valid = 1'b1;
   reg wb_cycle_pending = 1'b0;
   reg read_address_increment_pending = 1'b0;
   reg [31:0] read_data_buffer = 32'd0;

   wire token_is_control = i_token[32];
   wire [7:0] token_opcode = i_token[31:24];
   wire [23:0] token_address = i_token[23:0];
   wire token_is_write_data = i_token_valid && !token_is_control && i_write_mode;
   wire token_is_read_command = i_token_valid && token_is_control &&
                                (token_opcode == 8'h03);
   wire token_is_read_continuation = i_token_valid && !token_is_control && i_read_mode;
   wire token_requests_ram = token_is_write_data || token_is_read_command ||
                             token_is_read_continuation;
   wire request_is_write = !token_is_control && i_write_mode;
   wire [21:0] token_word_address = token_address[23:2];
   wire token_word_address_fits = (WORD_ADDR_WIDTH >= 22) ? 1'b1 :
                                  ((token_word_address >> WORD_ADDR_WIDTH) == 0);
   wire [31:0] current_byte_address = {{(30-WORD_ADDR_WIDTH){1'b0}}, word_address, 2'b00};
   wire request_address_valid = address_valid && (current_byte_address < MEM_BYTES);
   wire immediate_wb_request = token_requests_ram && request_address_valid &&
                               !wb_cycle_pending;
   wire read_acknowledged = wb_cycle_pending && i_wb_ack && !i_wb_error &&
                            !request_is_write;

   assign o_wb_sel = 4'b1111;
   assign o_wb_cyc = wb_cycle_pending || immediate_wb_request;
   assign o_wb_we = request_is_write;
   assign o_read_data = BUFFER_READ_DATA ? read_data_buffer : i_wb_rdt;
   assign o_read_complete = read_acknowledged;
   // Keep the word address through ACK in deferred mode; the accepted read
   // Capture samples the current RAM output before consuming the increment.
   assign o_wb_adr = current_byte_address;
   // The USER1 mailbox remains unchanged until this transaction completes.
   assign o_wb_dat = i_token[31:0];
   assign o_data_busy = o_wb_cyc;

   always @(posedge i_clk) begin
      o_address_error_set <= 1'b0;
      o_wb_error_set <= 1'b0;
      o_overflow_set <= 1'b0;
      o_write_done <= 1'b0;

      if (i_rst) begin
         word_address <= {WORD_ADDR_WIDTH{1'b0}};
         address_valid <= 1'b1;
         wb_cycle_pending <= 1'b0;
         read_address_increment_pending <= 1'b0;
         read_data_buffer <= 32'd0;
         o_read_data_toggle <= 1'b0;
      end else begin
         if (DEFER_READ_ADDRESS_INCREMENT && i_read_capture &&
             read_address_increment_pending) begin
            if (&word_address) address_valid <= 1'b0;
            else address_valid <= 1'b1;
            word_address <= word_address + {{(WORD_ADDR_WIDTH-1){1'b0}}, 1'b1};
            read_address_increment_pending <= 1'b0;
         end

         if (i_token_valid && token_is_control && token_opcode == OP_SET_ADDR) begin
            if (wb_cycle_pending) begin
               o_overflow_set <= 1'b1;
            end else begin
               word_address <= token_word_address[WORD_ADDR_WIDTH-1:0];
               read_address_increment_pending <= 1'b0;
               address_valid <= token_word_address_fits &&
                                 (token_address < MEM_BYTES) &&
                                 (token_address[1:0] == 2'b00);
               if (!token_word_address_fits || (token_address >= MEM_BYTES) ||
                   (token_address[1:0] != 2'b00))
                  o_address_error_set <= 1'b1;
            end
         end

         if (token_requests_ram) begin
            if (!request_address_valid) begin
               o_address_error_set <= 1'b1;
            end else if (wb_cycle_pending) begin
               // The token could not be consumed by the Wishbone/address
               // path. Report the drop through the sticky USER2 OVERFLOW bit.
               o_overflow_set <= 1'b1;
            end else begin
               wb_cycle_pending <= 1'b1;
            end
         end

         if (wb_cycle_pending && i_wb_error) begin
            wb_cycle_pending <= 1'b0;
            o_wb_error_set <= 1'b1;
         end else if (wb_cycle_pending && i_wb_ack) begin
            wb_cycle_pending <= 1'b0;
            if (request_is_write) begin
               o_write_done <= 1'b1;
            end else begin
               if (BUFFER_READ_DATA) read_data_buffer <= i_wb_rdt;
               o_read_data_toggle <= !o_read_data_toggle;
            end
            if (!request_is_write && DEFER_READ_ADDRESS_INCREMENT) begin
               read_address_increment_pending <= 1'b1;
            end else begin
               if (&word_address) address_valid <= 1'b0;
               else address_valid <= 1'b1;
               word_address <= word_address + {{(WORD_ADDR_WIDTH-1){1'b0}}, 1'b1};
               read_address_increment_pending <= 1'b0;
            end
         end
      end
   end
endmodule

`default_nettype wire
