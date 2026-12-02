`default_nettype none

// 从共享 32 位 RAM 中读取压缩字节流，并将还原指令写回目标区。
// 源/目标地址保存为 word address；目标 RAM 的最近 16 条指令直接作为历史窗口。
module delta16_ram_decompressor #(
    parameter integer ADDRESS_WIDTH = 16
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

    output wire [31:0] wb_adr,
    output wire [31:0] wb_dat,
    output wire [3:0] wb_sel,
    output wire wb_we,
    output reg wb_cyc,
    input wire [31:0] wb_rdt,
    input wire wb_ack
);
    localparam [2:0] S_IDLE     = 3'd0;
    localparam [2:0] S_SEED     = 3'd1;
    localparam [2:0] S_HEADER   = 3'd2;
    localparam [2:0] S_PATCH    = 3'd3;
    localparam [2:0] S_BUS_WAIT = 3'd4;
    localparam [2:0] S_DONE     = 3'd5;
    localparam [2:0] S_ERROR    = 3'd6;

    localparam [1:0] BUS_SOURCE = 2'd0;
    localparam [1:0] BUS_REF    = 2'd1;
    localparam [1:0] BUS_WRITE  = 2'd2;

    reg [2:0] state;
    reg [1:0] bus_kind;
    reg [2:0] bus_return_state;

    // ADDRESS_WIDTH 表示字节地址位宽；低 2 位从 word pointer 中省略。
    reg [ADDRESS_WIDTH-3:0] src_word_addr;
    reg [ADDRESS_WIDTH-3:0] dst_word_addr;
    reg [1:0] src_lane;
    reg [31:0] source_word_data;
    reg source_word_valid;

    reg [7:0] header;
    reg [3:0] remaining_mask;
    reg [1:0] byte_lane;
    reg [31:0] instruction;

    wire [7:0] source_byte = source_word_data[src_lane * 8 +: 8];
    wire [3:0] mask_after_byte = remaining_mask & ~(4'b0001 << byte_lane);
    wire patch_last = remaining_mask == (4'b0001 << byte_lane);

    // 目标 word pointer 低 4 位是写入槽。距离 d 引用 d+1 个 word 之前。
    // 发生 16 槽回卷时只将 64-byte block 高地址减 1。
    wire [4:0] reference_back = {1'b0, header[7:4]} + 5'd1;
    wire [4:0] dst_slot_ext = {1'b0, dst_word_addr[3:0]};
    wire reference_wrap = dst_slot_ext < reference_back;
    wire [3:0] reference_slot = dst_word_addr[3:0] - reference_back[3:0];
    wire [ADDRESS_WIDTH-7:0] dst_block = dst_word_addr[ADDRESS_WIDTH-3:4];
    wire [ADDRESS_WIDTH-7:0] reference_block = dst_block - reference_wrap;

    wire [ADDRESS_WIDTH-1:0] source_read_addr = {src_word_addr, 2'b00};
    wire [ADDRESS_WIDTH-1:0] target_write_addr = {dst_word_addr, 2'b00};
    wire [ADDRESS_WIDTH-1:0] reference_read_addr = {
        reference_block, reference_slot, 2'b00
    };

    wire [31:0] source_read_addr_32 = {{(32-ADDRESS_WIDTH){1'b0}}, source_read_addr};
    wire [31:0] target_write_addr_32 = {{(32-ADDRESS_WIDTH){1'b0}}, target_write_addr};
    wire [31:0] reference_read_addr_32 = {{(32-ADDRESS_WIDTH){1'b0}}, reference_read_addr};

    assign busy = (state != S_IDLE) && (state != S_DONE) && (state != S_ERROR);
    assign src_addr_value = {{(32-ADDRESS_WIDTH){1'b0}}, src_word_addr, src_lane};
    assign dst_addr_value = {{(32-ADDRESS_WIDTH){1'b0}}, dst_word_addr, 2'b00};

    // 总线请求期间对应工作指针、头部和指令保持稳定，无需单独寄存 wb_adr/wb_dat。
    assign wb_adr = (bus_kind == BUS_SOURCE) ? source_read_addr_32 :
                    (bus_kind == BUS_REF) ? reference_read_addr_32 :
                    target_write_addr_32;
    assign wb_we = wb_cyc && (bus_kind == BUS_WRITE);
    assign wb_dat = wb_we ? instruction : 32'd0;
    assign wb_sel = 4'b1111;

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
            src_word_addr <= {(ADDRESS_WIDTH-2){1'b0}};
            dst_word_addr <= {(ADDRESS_WIDTH-2){1'b0}};
            src_lane <= 2'd0;
            source_word_data <= 32'd0;
            source_word_valid <= 1'b0;
            header <= 8'd0;
            remaining_mask <= 4'd0;
            byte_lane <= 2'd0;
            instruction <= 32'd0;
            done <= 1'b0;
            error <= 1'b0;
            instruction_valid <= 1'b0;
            wb_cyc <= 1'b0;
        end else begin
            instruction_valid <= 1'b0;

            // 软件配置直接写工作指针，不另存起始基址。
            if ((state == S_IDLE) || (state == S_DONE) || (state == S_ERROR)) begin
                if (cfg_src_we) begin
                    src_word_addr <= cfg_src_addr[ADDRESS_WIDTH-1:2];
                    src_lane <= 2'd0;
                    source_word_valid <= 1'b0;
                end
                if (cfg_dst_we)
                    dst_word_addr <= cfg_dst_addr[ADDRESS_WIDTH-1:2];
            end

            if (start && ((state == S_IDLE) || (state == S_DONE) ||
                          (state == S_ERROR))) begin
                done <= 1'b0;
                error <= 1'b0;
                state <= S_SEED;
                bus_kind <= BUS_SOURCE;
                bus_return_state <= S_IDLE;
                source_word_valid <= 1'b0;
                src_lane <= 2'd0;
                header <= 8'd0;
                remaining_mask <= 4'd0;
                byte_lane <= 2'd0;
                instruction <= 32'd0;
                wb_cyc <= 1'b0;
            end else if (state == S_BUS_WAIT) begin
                if (wb_ack) begin
                    wb_cyc <= 1'b0;
                    case (bus_kind)
                        BUS_SOURCE: begin
                            if (bus_return_state == S_SEED) begin
                                // 首条种子恰好是完整、对齐的 32-bit RAM word，直接送入输出寄存器。
                                instruction <= wb_rdt;
                                src_word_addr <= src_word_addr + {{(ADDRESS_WIDTH-3){1'b0}}, 1'b1};
                                src_lane <= 2'd0;
                                source_word_valid <= 1'b0;
                                bus_kind <= BUS_WRITE;
                                wb_cyc <= 1'b1;
                            end else begin
                                source_word_data <= wb_rdt;
                                source_word_valid <= 1'b1;
                                state <= bus_return_state;
                            end
                        end
                        BUS_REF: begin
                            instruction <= wb_rdt;
                            if (header[3:0] == 4'b0000) begin
                                state <= S_BUS_WAIT;
                                bus_kind <= BUS_WRITE;
                                wb_cyc <= 1'b1;
                            end else begin
                                remaining_mask <= header[3:0];
                                byte_lane <= first_lane(header[3:0]);
                                state <= S_PATCH;
                            end
                        end
                        BUS_WRITE: begin
                            dst_word_addr <= dst_word_addr + {{(ADDRESS_WIDTH-3){1'b0}}, 1'b1};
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
                if (!source_word_valid) begin
                    // RAM 每次读取一个对齐 32-bit word，源流随后按 lane 逐字节消费。
                    wb_cyc <= 1'b1;
                    bus_kind <= BUS_SOURCE;
                    bus_return_state <= state;
                    state <= S_BUS_WAIT;
                end else begin
                    if (src_lane == 2'd3) begin
                        src_word_addr <= src_word_addr + {{(ADDRESS_WIDTH-3){1'b0}}, 1'b1};
                        src_lane <= 2'd0;
                        source_word_valid <= 1'b0;
                    end else begin
                        src_lane <= src_lane + 1'b1;
                    end

                    case (state)
                        S_SEED: begin
                            case (src_lane)
                                2'd0: instruction[7:0] <= source_byte;
                                2'd1: instruction[15:8] <= source_byte;
                                2'd2: instruction[23:16] <= source_byte;
                                2'd3: instruction[31:24] <= source_byte;
                            endcase
                            if (src_lane == 2'd3) begin
                                state <= S_BUS_WAIT;
                                bus_kind <= BUS_WRITE;
                                wb_cyc <= 1'b1;
                            end
                        end
                        S_HEADER: begin
                            if (source_byte == 8'hFF) begin
                                done <= 1'b1;
                                state <= S_DONE;
                            end else begin
                                header <= source_byte;
                                if (source_byte[3:0] == 4'b1111) begin
                                    // 全 4 lane 都被覆盖时跳过目标区历史读取。
                                    instruction <= 32'd0;
                                    remaining_mask <= 4'b1111;
                                    byte_lane <= 2'd0;
                                    state <= S_PATCH;
                                end else begin
                                    wb_cyc <= 1'b1;
                                    bus_kind <= BUS_REF;
                                    state <= S_BUS_WAIT;
                                end
                            end
                        end
                        S_PATCH: begin
                            // 只更新被替换的 byte lane，其他 instruction lane 保持原值。
                            case (byte_lane)
                                2'd0: instruction[7:0] <= source_byte;
                                2'd1: instruction[15:8] <= source_byte;
                                2'd2: instruction[23:16] <= source_byte;
                                2'd3: instruction[31:24] <= source_byte;
                            endcase
                            remaining_mask <= mask_after_byte;
                            if (patch_last) begin
                                state <= S_BUS_WAIT;
                                bus_kind <= BUS_WRITE;
                                wb_cyc <= 1'b1;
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
            end
        end
    end
endmodule

`default_nettype wire
