`default_nettype none

// 从共享 32 位 RAM 中读取压缩字节流，并将还原指令写回目标区。
// 目标区本身提供历史参考，不另建 16x32 位历史 RAM。
module delta16_ram_decompressor #(
    parameter [31:0] MEM_BYTES = 32'd16384,
    parameter [31:0] SOURCE_BASE_ADDR = 32'h0000_2000,
    parameter [31:0] SOURCE_LIMIT_ADDR = 32'h0000_4000,
    parameter [31:0] TARGET_BASE_ADDR = 32'h0000_0000,
    parameter [31:0] TARGET_LIMIT_ADDR = 32'h0000_2000
) (
    input wire clk,
    input wire rst,
    input wire start,
    input wire cfg_src_we,
    input wire [31:0] cfg_src_addr,
    input wire cfg_dst_we,
    input wire [31:0] cfg_dst_addr,
    output wire busy,
    output reg done,
    output reg error,
    output reg instruction_valid,
    output wire [31:0] src_addr_value,
    output wire [31:0] dst_addr_value,

    output reg [31:0] wb_adr,
    output reg [31:0] wb_dat,
    output reg [3:0] wb_sel,
    output reg wb_we,
    output reg wb_cyc,
    input wire [31:0] wb_rdt,
    input wire wb_ack
);
    localparam [3:0] S_IDLE     = 4'd0;
    localparam [3:0] S_SEED     = 4'd1;
    localparam [3:0] S_HEADER   = 4'd2;
    localparam [3:0] S_PATCH    = 4'd3;
    localparam [3:0] S_WRITE    = 4'd4;
    localparam [3:0] S_BUS_WAIT = 4'd5;
    localparam [3:0] S_DONE     = 4'd6;
    localparam [3:0] S_ERROR    = 4'd7;

    localparam [1:0] BUS_SOURCE = 2'd0;
    localparam [1:0] BUS_REF    = 2'd1;
    localparam [1:0] BUS_WRITE  = 2'd2;

    reg [3:0] state;
    reg [1:0] bus_kind;
    reg [3:0] bus_return_state;

    reg [31:0] src_addr;
    reg [31:0] dst_addr;
    reg [31:0] source_word_addr;
    reg [31:0] source_word_data;
    reg source_word_valid;

    reg [1:0] seed_lane;
    reg [7:0] header;
    reg [3:0] remaining_mask;
    reg [1:0] byte_lane;
    reg [4:0] history_count;
    reg [31:0] instruction;

    wire [31:0] source_aligned_addr = {src_addr[31:2], 2'b00};
    wire source_word_match = source_word_valid &&
                             (source_word_addr == source_aligned_addr);
    wire [7:0] source_byte = source_word_data[src_addr[1:0] * 8 +: 8];
    wire [3:0] mask_after_byte = remaining_mask & ~(4'b0001 << byte_lane);
    wire patch_last = remaining_mask == (4'b0001 << byte_lane);
    wire [31:0] patched_word = {
        byte_lane == 2'd3 ? source_byte : instruction[31:24],
        byte_lane == 2'd2 ? source_byte : instruction[23:16],
        byte_lane == 2'd1 ? source_byte : instruction[15:8],
        byte_lane == 2'd0 ? source_byte : instruction[7:0]
    };
    wire [31:0] incoming_reference_addr = dst_addr -
        (({28'd0, source_byte[7:4]} + 32'd1) << 2);

    assign busy = (state != S_IDLE) && (state != S_DONE) && (state != S_ERROR);
    assign src_addr_value = src_addr;
    assign dst_addr_value = dst_addr;

    function [1:0] first_lane;
        input [3:0] mask;
        begin
            if      (mask[0]) first_lane = 2'd0;
            else if (mask[1]) first_lane = 2'd1;
            else if (mask[2]) first_lane = 2'd2;
            else              first_lane = 2'd3;
        end
    endfunction

    always @(posedge clk) begin
        if (rst) begin
            state <= S_IDLE;
            bus_kind <= BUS_SOURCE;
            bus_return_state <= S_IDLE;
            src_addr <= SOURCE_BASE_ADDR;
            dst_addr <= TARGET_BASE_ADDR;
            source_word_addr <= 32'd0;
            source_word_data <= 32'd0;
            source_word_valid <= 1'b0;
            seed_lane <= 2'd0;
            header <= 8'd0;
            remaining_mask <= 4'd0;
            byte_lane <= 2'd0;
            history_count <= 5'd0;
            instruction <= 32'd0;
            done <= 1'b0;
            error <= 1'b0;
            instruction_valid <= 1'b0;
            wb_adr <= 32'd0;
            wb_dat <= 32'd0;
            wb_sel <= 4'b1111;
            wb_we <= 1'b0;
            wb_cyc <= 1'b0;
        end else begin
            instruction_valid <= 1'b0;

            // MMIO 配置直接写入当前工作指针，不再另存一份基址寄存器。
            if ((state == S_IDLE) || (state == S_DONE) || (state == S_ERROR)) begin
                if (cfg_src_we) src_addr <= cfg_src_addr;
                if (cfg_dst_we) dst_addr <= cfg_dst_addr;
            end

            if (start && ((state == S_IDLE) || (state == S_DONE) ||
                          (state == S_ERROR))) begin
                done <= 1'b0;
                error <= 1'b0;
                if ((SOURCE_BASE_ADDR >= SOURCE_LIMIT_ADDR) ||
                    (TARGET_BASE_ADDR >= TARGET_LIMIT_ADDR) ||
                    (SOURCE_LIMIT_ADDR > MEM_BYTES) ||
                    (TARGET_LIMIT_ADDR > MEM_BYTES) ||
                    (src_addr < SOURCE_BASE_ADDR) ||
                    (src_addr >= SOURCE_LIMIT_ADDR) ||
                    (dst_addr < TARGET_BASE_ADDR) ||
                    (dst_addr >= TARGET_LIMIT_ADDR) ||
                    (dst_addr[1:0] != 2'b00) ||
                    ((SOURCE_BASE_ADDR < TARGET_LIMIT_ADDR) &&
                     (TARGET_BASE_ADDR < SOURCE_LIMIT_ADDR))) begin
                    state <= S_ERROR;
                    error <= 1'b1;
                end else begin
                    state <= S_SEED;
                    bus_kind <= BUS_SOURCE;
                    bus_return_state <= S_IDLE;
                    source_word_valid <= 1'b0;
                    seed_lane <= 2'd0;
                    header <= 8'd0;
                    remaining_mask <= 4'd0;
                    byte_lane <= 2'd0;
                    history_count <= 5'd0;
                    instruction <= 32'd0;
                    wb_cyc <= 1'b0;
                    wb_we <= 1'b0;
                end
            end else if (state == S_BUS_WAIT) begin
                if (wb_ack) begin
                    wb_cyc <= 1'b0;
                    case (bus_kind)
                        BUS_SOURCE: begin
                            source_word_data <= wb_rdt;
                            source_word_addr <= wb_adr;
                            source_word_valid <= 1'b1;
                            state <= bus_return_state;
                        end
                        BUS_REF: begin
                            instruction <= wb_rdt;
                            if (header[3:0] == 4'b0000) begin
                                state <= S_WRITE;
                            end else begin
                                remaining_mask <= header[3:0];
                                byte_lane <= first_lane(header[3:0]);
                                state <= S_PATCH;
                            end
                        end
                        BUS_WRITE: begin
                            dst_addr <= dst_addr + 32'd4;
                            if (history_count < 5'd16)
                                history_count <= history_count + 1'b1;
                            instruction_valid <= 1'b1;
                            state <= S_HEADER;
                        end
                        default: begin
                            state <= S_ERROR;
                            error <= 1'b1;
                        end
                    endcase
                end
            end else if ((state == S_SEED) || (state == S_HEADER) ||
                         (state == S_PATCH)) begin
                if ((src_addr < SOURCE_BASE_ADDR) ||
                    (src_addr >= SOURCE_LIMIT_ADDR) ||
                    (src_addr >= MEM_BYTES)) begin
                    state <= S_ERROR;
                    error <= 1'b1;
                end else if (!source_word_match) begin
                    // 压缩源按字节消费，但 RAM 每次读出一个对齐的 32 位字。
                    wb_adr <= source_aligned_addr;
                    wb_dat <= 32'd0;
                    wb_sel <= 4'b1111;
                    wb_we <= 1'b0;
                    wb_cyc <= 1'b1;
                    bus_kind <= BUS_SOURCE;
                    bus_return_state <= state;
                    state <= S_BUS_WAIT;
                end else begin
                    src_addr <= src_addr + 32'd1;
                    if (src_addr[1:0] == 2'd3)
                        source_word_valid <= 1'b0;

                    case (state)
                        S_SEED: begin
                            case (seed_lane)
                                2'd0: instruction[7:0] <= source_byte;
                                2'd1: instruction[15:8] <= source_byte;
                                2'd2: instruction[23:16] <= source_byte;
                                2'd3: instruction[31:24] <= source_byte;
                            endcase
                            if (seed_lane == 2'd3) begin
                                seed_lane <= 2'd0;
                                state <= S_WRITE;
                            end else begin
                                seed_lane <= seed_lane + 1'b1;
                            end
                        end
                        S_HEADER: begin
                            if (source_byte == 8'hFF) begin
                                done <= 1'b1;
                                state <= S_DONE;
                            end else begin
                                header <= source_byte;
                                if (source_byte[3:0] == 4'b1111) begin
                                    // 全 4 lane 都会由流中数据覆盖，跳过目标区历史读。
                                    instruction <= 32'd0;
                                    remaining_mask <= 4'b1111;
                                    byte_lane <= 2'd0;
                                    state <= S_PATCH;
                                end else if ({1'b0, source_byte[7:4]} >= history_count) begin
                                    state <= S_ERROR;
                                    error <= 1'b1;
                                end else begin
                                    wb_adr <= incoming_reference_addr;
                                    wb_dat <= 32'd0;
                                    wb_sel <= 4'b1111;
                                    wb_we <= 1'b0;
                                    wb_cyc <= 1'b1;
                                    bus_kind <= BUS_REF;
                                    state <= S_BUS_WAIT;
                                end
                            end
                        end
                        S_PATCH: begin
                            instruction <= patched_word;
                            remaining_mask <= mask_after_byte;
                            if (patch_last) begin
                                state <= S_WRITE;
                            end else begin
                                byte_lane <= first_lane(mask_after_byte);
                            end
                        end
                        default: begin
                            state <= S_ERROR;
                            error <= 1'b1;
                        end
                    endcase
                end
            end else if (state == S_WRITE) begin
                if ((dst_addr[1:0] != 2'b00) ||
                    (dst_addr + 32'd4 > TARGET_LIMIT_ADDR) ||
                    (dst_addr + 32'd4 > MEM_BYTES)) begin
                    state <= S_ERROR;
                    error <= 1'b1;
                end else begin
                    wb_adr <= dst_addr;
                    wb_dat <= instruction;
                    wb_sel <= 4'b1111;
                    wb_we <= 1'b1;
                    wb_cyc <= 1'b1;
                    bus_kind <= BUS_WRITE;
                    state <= S_BUS_WAIT;
                end
            end
        end
    end
endmodule

`default_nettype wire
