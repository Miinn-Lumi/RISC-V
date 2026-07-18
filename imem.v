// ============================================================================
// Module: imem (Instruction Memory - Advanced v2.0)
//
// Nâng cấp so với v1.0:
//   [NEW] Direct-Mapped Instruction Cache (8 dòng / 8 cache lines)
//         - Giảm độ trễ truy cập lệnh lặp lại từ cùng địa chỉ
//         - Mô phỏng hành vi I-Cache thực tế trong CPU pipeline
//   [NEW] Cache Hit/Miss Performance Counters (hit_count, miss_count)
//         - Đo tỉ lệ hiệu quả cache sau khi chạy chương trình
//   [NEW] Registered Pipeline Output (instr_q)
//         - Lệnh được chốt theo cạnh clock để tích hợp dễ vào CPU pipeline stage
//   [NEW] Active-low Reset (rst_n) đồng bộ cache và counters
//
// Kiến trúc Cache:
//   - Loại: Direct-Mapped (mỗi địa chỉ ánh xạ vào đúng 1 vị trí cache)
//   - Số dòng: CACHE_LINES = 8
//   - Index: addr[4:2] (3-bit)
//   - Tag:   addr[31:5] (27-bit)
//   - Policy: Write-through, No-allocate on write (read-only cache)
// ============================================================================

`timescale 1ns/1ps

module imem #(
    parameter ADDR_WIDTH  = 8,               // Số bit địa chỉ Word -> 2^8 = 256 words
    parameter DATA_WIDTH  = 32,
    parameter CACHE_LINES = 8,               // 8-line Direct-Mapped Cache
    parameter INIT_FILE   = ""
)(
    // Clock & Reset
    input  wire                    clk,       // [NEW] Clock cho cache update & pipeline reg
    input  wire                    rst_n,     // [NEW] Reset tích cực mức thấp

    // Instruction Fetch Interface
    input  wire [31:0]             addr,      // Địa chỉ byte từ Program Counter
    output wire [DATA_WIDTH-1:0]   instr,     // Lệnh xuất ngay (Combinational)
    output reg  [DATA_WIDTH-1:0]   instr_q,   // [NEW] Lệnh đã chốt (Registered, cho pipeline)

    // Cache Status
    output wire                    cache_hit, // [NEW] 1: Cache hit, 0: Cache miss
    output reg  [31:0]             hit_count, // [NEW] Tổng số lần cache hit
    output reg  [31:0]             miss_count,// [NEW] Tổng số lần cache miss

    // Error Flags
    output wire                    err_align, // Cờ lỗi địa chỉ lệch
    output wire                    err_bound  // Cờ lỗi vượt vùng nhớ
);

    // -------------------------------------------------------------------------
    // Tham số nội bộ
    // -------------------------------------------------------------------------
    localparam MEM_DEPTH = 1 << ADDR_WIDTH;  // 256 words
    localparam IDX_BITS  = 3;                // log2(CACHE_LINES=8) = 3
    localparam TAG_BITS  = 32 - IDX_BITS - 2;// 27-bit tag

    // -------------------------------------------------------------------------
    // Bộ nhớ lệnh chính (ROM / Initialized RAM)
    // -------------------------------------------------------------------------
    reg [DATA_WIDTH-1:0] mem [0:MEM_DEPTH-1];

    // -------------------------------------------------------------------------
    // Cache Arrays (Direct-Mapped: 8 dòng)
    // -------------------------------------------------------------------------
    reg                  c_valid [0:CACHE_LINES-1]; // Bit hợp lệ
    reg [TAG_BITS-1:0]   c_tag   [0:CACHE_LINES-1]; // Tag
    reg [DATA_WIDTH-1:0] c_data  [0:CACHE_LINES-1]; // Dữ liệu lệnh đã cache

    // -------------------------------------------------------------------------
    // Giải mã địa chỉ
    // -------------------------------------------------------------------------
    wire [31:0]          word_idx  = addr >> 2;               // Word address
    wire [IDX_BITS-1:0]  c_idx     = word_idx[IDX_BITS-1:0];  // Cache index
    wire [TAG_BITS-1:0]  c_tag_in  = word_idx[31:IDX_BITS];   // Tag từ PC

    // -------------------------------------------------------------------------
    // Kiểm tra lỗi địa chỉ
    // -------------------------------------------------------------------------
    assign err_align  = (addr[1:0] != 2'b00);
    assign err_bound  = (word_idx >= MEM_DEPTH);

    // -------------------------------------------------------------------------
    // Cache Hit Logic (Combinational)
    // -------------------------------------------------------------------------
    assign cache_hit = c_valid[c_idx] &&
                       (c_tag[c_idx] == c_tag_in) &&
                       !err_align && !err_bound;

    // -------------------------------------------------------------------------
    // Instruction Output (Combinational)
    //   - Lỗi địa chỉ    -> NOP (0x00000013 = ADDI x0, x0, 0)
    //   - Cache Hit       -> Lấy từ cache (nhanh hơn)
    //   - Cache Miss      -> Lấy thẳng từ main mem (chậm hơn, 1 chu kỳ cache fill)
    // -------------------------------------------------------------------------
    wire [DATA_WIDTH-1:0] raw_instr;
    assign raw_instr = (err_align || err_bound) ? 32'h00000013 :
                        cache_hit               ? c_data[c_idx] :
                                                  mem[word_idx[ADDR_WIDTH-1:0]];
    assign instr = raw_instr;

    // -------------------------------------------------------------------------
    // Cache Update & Counter Logic (Synchronous)
    // -------------------------------------------------------------------------
    integer i;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            // Reset toàn bộ cache và counters
            for (i = 0; i < CACHE_LINES; i = i + 1) begin
                c_valid[i] <= 1'b0;
                c_tag[i]   <= {TAG_BITS{1'b0}};
                c_data[i]  <= 32'h00000013;
            end
            hit_count  <= 32'd0;
            miss_count <= 32'd0;
            instr_q    <= 32'h00000013;
        end else begin
            // Chốt lệnh vào thanh ghi pipeline
            instr_q <= raw_instr;

            // Cập nhật counter và cache
            if (!err_align && !err_bound) begin
                if (cache_hit) begin
                    // Cache Hit: chỉ tăng counter
                    hit_count <= hit_count + 1;
                end else begin
                    // Cache Miss: Fill dòng cache từ main mem
                    miss_count          <= miss_count + 1;
                    c_valid[c_idx]      <= 1'b1;
                    c_tag[c_idx]        <= c_tag_in;
                    c_data[c_idx]       <= mem[word_idx[ADDR_WIDTH-1:0]];
                end
            end
        end
    end

    // -------------------------------------------------------------------------
    // Khởi tạo bộ nhớ lệnh (RISC-V RV32I Test Program)
    // -------------------------------------------------------------------------
    initial begin
        // Xóa toàn bộ về NOP
        for (i = 0; i < MEM_DEPTH; i = i + 1)
            mem[i] = 32'h00000013;

        // Nạp tập lệnh kiểm tra chuẩn RV32I
        mem[0]  = 32'h002081b3; // [0x00] add  x3, x1, x2  (R-type)
        mem[1]  = 32'h402081b3; // [0x04] sub  x3, x1, x2  (R-type)
        mem[2]  = 32'h00a08113; // [0x08] addi x2, x1, 10  (I-type)
        mem[3]  = 32'h00a12113; // [0x0C] slti x2, x2, 10  (I-type)
        mem[4]  = 32'h00008103; // [0x10] lb   x2, 0(x1)   (Load)
        mem[5]  = 32'h00009103; // [0x14] lh   x2, 0(x1)   (Load)
        mem[6]  = 32'h0000a103; // [0x18] lw   x2, 0(x1)   (Load)
        mem[7]  = 32'h0000c103; // [0x1C] lbu  x2, 0(x1)   (Load)
        mem[8]  = 32'h00208023; // [0x20] sb   x2, 0(x1)   (Store)
        mem[9]  = 32'h00209023; // [0x24] sh   x2, 0(x1)   (Store)
        mem[10] = 32'h0020a023; // [0x28] sw   x2, 0(x1)   (Store)
        mem[11] = 32'h00208463; // [0x2C] beq  x1, x2, +8  (Branch)
        mem[12] = 32'h000000ef; // [0x30] jal  x1, +0      (Jump)
        mem[13] = 32'h000000b7; // [0x34] lui  x1, 0       (U-type)
    end

endmodule