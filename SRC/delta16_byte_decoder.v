// 16 条历史指令差分解码器（字节流接口）
//
// 数据格式：
//   1. 流开始时先输入一条 32 位原始指令，按低字节到高字节顺序输入 4 字节。
//   2. 后续每条差分记录先输入 1 字节头：高 4 位是参考指令距离，低 4 位是字节变化位图。
//      距离编码为 0 表示最近一条已解码指令，1 表示再往前一条，以此类推。
//   3. 位图 bit[0] 至 bit[3] 分别对应指令 byte[7:0] 至 byte[31:24]。
//      位图中每置位一位，后面就跟随一个替换字节；替换字节按 byte0 到 byte3 顺序排列。
//      因此一条差分记录可替换 0、1、2、3 或 4 个字节；位图为 0 时没有替换数据。
module delta16_byte_decoder (
    input wire clk, rst,
    input wire byte_valid,
    input wire [7:0] byte_data,
    output wire byte_ready,
    output reg [31:0] instruction,
    output reg instruction_valid
);
    // SEED：收集首条原始指令；HEADER：接收差分头；WAIT_REF：等待同步 RAM 返回参考指令；
    // PATCH：按位图依次接收并覆盖变化字节。
    localparam SEED=2'd0, HEADER=2'd1, WAIT_REF=2'd2, PATCH=2'd3;
    reg [1:0] state;
    // 首条原始指令已收集的字节数（0..3）。
    reg [1:0] seed_count;
    // 当前差分记录头：高半字节为历史距离，低半字节为变化字节位图。
    reg [7:0] header;
    // 尚未接收的变化字节对应位图；每收一个替换字节就清除对应位。
    reg [3:0] remaining_mask;
    // 当前正在接收/写入的字节 lane，0 对应指令最低字节。
    reg [1:0] byte_lane;
    // 历史环形缓冲区写指针，4 位地址对应最多 16 条指令。
    reg [3:0] write_ptr;
    // byte_valid 与 byte_ready 同时为 1 时，输入字节被本模块接收。
    wire consume=byte_valid & byte_ready;
    // 首条原始指令最后一个字节到达时，将完整指令写入历史 RAM。
    wire seed_write=consume && state==SEED && seed_count==3;
    // 变化位图为 0 时，参考指令可直接作为当前指令提交。
    wire zero_mask_commit=state==WAIT_REF && header[3:0]==0;
    // 最后一个变化字节被接收时，提交完整的差分还原指令。
    wire patch_commit=consume && state==PATCH && remaining_mask==(4'b0001 << byte_lane);
    wire mem_write=seed_write || zero_mask_commit || patch_commit;
    // 将输入替换字节放入对应 lane，其余 lane 保留当前参考指令的字节。
    wire [31:0] patched_word = {
        byte_lane==3 ? byte_data : instruction[31:24],
        byte_lane==2 ? byte_data : instruction[23:16],
        byte_lane==1 ? byte_data : instruction[15:8],
        byte_lane==0 ? byte_data : instruction[7:0]
    };
    // 历史 RAM 写入内容：首条指令、未修改的参考指令或完成覆盖后的差分指令。
    wire [31:0] memory_din=seed_write ? {byte_data,instruction[23:0]} :
                            zero_mask_commit ? reference_q : patched_word;
    // 参考地址 = 当前写指针 - 头部距离 - 1，按 4 位地址自然回绕。
    wire [3:0] read_addr=write_ptr-byte_data[7:4]-4'd1;
    // 差分头被接收时启动历史 RAM 读；读结果随后在 WAIT_REF 状态使用。
    wire ram_read=consume && state==HEADER;
    wire [31:0] reference_q;
    // WAIT_REF 只等待同步 RAM，不接收新字节；其余三个状态可接收输入。
    assign byte_ready=(state==SEED)||(state==HEADER)||(state==PATCH);
    // 返回变化位图中编号最小的置位 lane，用于按 byte0 到 byte3 顺序读取替换数据。
    function [1:0] first_lane;
        input [3:0] m;
        begin if(m[0]) first_lane=0; else if(m[1]) first_lane=1; else if(m[2]) first_lane=2; else first_lane=3; end
    endfunction
    // Gowin 双口同步 RAM：A 口写当前解码指令，B 口按差分头读取历史参考指令。
    SDPB history_ram (
      .DO(reference_q), .CLKA(clk), .CEA(mem_write), .RESETA(rst),
      .CLKB(clk), .CEB(ram_read), .RESETB(rst), .OCE(1'b1),
      .BLKSELA(3'b000), .BLKSELB(3'b000),
      .ADA({10'b0,write_ptr}), .DI(memory_din), .ADB({10'b0,read_addr})
    );
    defparam history_ram.READ_MODE=1'b0;
    defparam history_ram.BIT_WIDTH_0=32;
    defparam history_ram.BIT_WIDTH_1=32;
    defparam history_ram.BLK_SEL_0=3'b000;
    defparam history_ram.BLK_SEL_1=3'b000;
    defparam history_ram.RESET_MODE="SYNC";
    // 控制状态机、收集输入字节，并在一条指令完整还原后拉高 instruction_valid 一个周期。
    always @(posedge clk) begin
      if(rst) begin
        state<=SEED; seed_count<=0; header<=0; remaining_mask<=0; byte_lane<=0;
        write_ptr<=0; instruction<=0; instruction_valid<=0;
      end else begin
        instruction_valid<=0;
        if(seed_write) begin
          instruction[31:24]<=byte_data; instruction_valid<=1; write_ptr<=write_ptr+1'b1; state<=HEADER; seed_count<=0;
        end else if(zero_mask_commit) begin
          instruction<=reference_q; instruction_valid<=1; write_ptr<=write_ptr+1'b1; state<=HEADER;
        end else if(patch_commit) begin
          instruction<=patched_word; instruction_valid<=1; write_ptr<=write_ptr+1'b1; remaining_mask<=0; state<=HEADER;
        end else if(state==WAIT_REF) begin
          instruction<=reference_q; remaining_mask<=header[3:0];
          if(header[3:0]==0) begin end
          else begin byte_lane<=first_lane(header[3:0]); state<=PATCH; end
        end else if(consume) begin
          case(state)
            SEED: begin
              case(seed_count)
                0: instruction[7:0]<=byte_data;
                1: instruction[15:8]<=byte_data;
                2: instruction[23:16]<=byte_data;
                3: instruction[31:24]<=byte_data;
              endcase
              seed_count<=seed_count+1'b1;
            end
            HEADER: begin header<=byte_data; state<=WAIT_REF; end
            PATCH: begin
              case(byte_lane)
                0: instruction[7:0]<=byte_data;
                1: instruction[15:8]<=byte_data;
                2: instruction[23:16]<=byte_data;
                3: instruction[31:24]<=byte_data;
              endcase
              remaining_mask<=remaining_mask & ~(4'b0001 << byte_lane);
              byte_lane<=first_lane(remaining_mask & ~(4'b0001 << byte_lane));
            end
          endcase
        end
      end
    end
endmodule

