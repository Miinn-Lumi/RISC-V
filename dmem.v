// ============================================================================
// Module: dmem (Data Memory - Bộ nhớ Dữ liệu RISC-V RV32I Byte-Addressable)
// Description:
//   - Cấu trúc bộ nhớ 32-bit Word-Aligned với Byte-Enable (byte_en[3:0]).
//   - Hoàn toàn Synthesizable (Dễ dàng map vào Block RAM trên FPGA/ASIC).
//   - Hỗ trợ đầy đủ 5 lệnh Load (LB, LH, LW, LBU, LHU) và 3 lệnh Store (SB, SH, SW)
//     với cơ chế Sign/Zero Extension chuẩn xác theo chuẩn RISC-V ISA.
//   - Tích hợp kiểm tra lỗi truy cập: Misaligned Address & Out-of-Bounds.
// ============================================================================

`timescale 1ns/1ps

module dmem #(
    parameter ADDR_WIDTH = 8,               // 8-bit word address -> 256 words (1 KB RAM)
    parameter DATA_WIDTH = 32
)(
    input  wire                  clk,
    input  wire                  mem_rw,    // 1: Write (Store), 0: Read (Load)
    input  wire [31:0]           addr,      // Địa chỉ byte từ CPU ALU
    input  wire [DATA_WIDTH-1:0] data_w,    // Dữ liệu ghi vào (Store Data)
    input  wire [2:0]            funct3,    // Mã lệnh phụ xác định kích thước (Byte/Half/Word)
    output reg  [DATA_WIDTH-1:0] data_r,    // Dữ liệu đọc ra (Load Data đã mở rộng dấu)
    output wire                  err_align, // Cờ lỗi truy cập lệch chuẩn (Misaligned Address)
    output wire                  err_bound  // Cờ lỗi địa chỉ vượt giới hạn (Out of Bounds)
);

    localparam MEM_DEPTH = 1 << ADDR_WIDTH;

    // Mảng bộ nhớ chính: Các Word 32-bit (Tương đương 4 banks bộ nhớ 8-bit)
    reg [DATA_WIDTH-1:0] ram [0:MEM_DEPTH-1];

    // Tách địa chỉ Word và Offset Byte
    wire [ADDR_WIDTH-1:0] word_addr   = addr[ADDR_WIDTH+1:2];
    wire [1:0]            byte_offset = addr[1:0];

    // ------------------------------------------------------------------------
    // 1. Kiểm tra lỗi địa chỉ (Exception Checking)
    // ------------------------------------------------------------------------
    // Kiểm tra lệch địa chỉ (Misaligned Alignment Check):
    // - Halfword (SH, LH, LHU): yêu cầu addr chia hết cho 2 (addr[0] == 0)
    // - Word (SW, LW): yêu cầu addr chia hết cho 4 (addr[1:0] == 2'b00)
    wire is_half = (funct3 == 3'b001 || funct3 == 3'b101); // SH, LH, LHU
    wire is_word = (funct3 == 3'b010);                     // SW, LW
    
    assign err_align = (is_half && (addr[0] != 1'b0)) || 
                       (is_word && (byte_offset != 2'b00));

    // Kiểm tra vượt vùng nhớ (Out-of-Bounds Check)
    wire [31:0] full_word_index = addr >> 2;
    assign err_bound = (full_word_index >= MEM_DEPTH);

    // ------------------------------------------------------------------------
    // 2. Bộ giải mã Ghi (Store Unit) - Tạo tín hiệu byte_en & data_w căn chỉnh
    // ------------------------------------------------------------------------
    reg [3:0]            byte_en;
    reg [DATA_WIDTH-1:0] aligned_data_w;

    always @(*) begin
        byte_en        = 4'b0000;
        aligned_data_w = 32'h0;

        if (mem_rw && !err_align && !err_bound) begin
            case (funct3)
                // Store Byte (SB): Chọn 1 trong 4 byte tùy theo addr[1:0]
                3'b000: begin
                    byte_en[byte_offset] = 1'b1;
                    aligned_data_w       = data_w << (byte_offset * 8);
                end

                // Store Halfword (SH): Chọn nửa dưới hoặc nửa trên tùy theo addr[1]
                3'b001: begin
                    if (byte_offset[1] == 1'b0) begin
                        byte_en[1:0]   = 2'b11;
                        aligned_data_w = data_w;
                    end else begin
                        byte_en[3:2]   = 2'b11;
                        aligned_data_w = data_w << 16;
                    end
                end

                // Store Word (SW): Ghi trọn vẹn 4 byte
                3'b010: begin
                    byte_en        = 4'b1111;
                    aligned_data_w = data_w;
                end

                default: byte_en = 4'b0000;
            endcase
        end
    end

    // Ghi vào bộ nhớ đồng bộ theo xung nhịp Clock (Chỉ ghi những byte được kích hoạt)
    // Cấu trúc này dịch thẳng ra Block RAM Byte-Write Enable chuẩn của FPGA
    always @(posedge clk) begin
        if (byte_en[0]) ram[word_addr][7:0]   <= aligned_data_w[7:0];
        if (byte_en[1]) ram[word_addr][15:8]  <= aligned_data_w[15:8];
        if (byte_en[2]) ram[word_addr][23:16] <= aligned_data_w[23:16];
        if (byte_en[3]) ram[word_addr][31:24] <= aligned_data_w[31:24];
    end

    // ------------------------------------------------------------------------
    // 3. Bộ đọc dữ liệu (Load Unit) - Đọc word & Sign/Zero Extension
    // ------------------------------------------------------------------------
    wire [DATA_WIDTH-1:0] raw_word = (err_bound) ? 32'h0 : ram[word_addr];

    // Trích xuất Byte (8-bit) theo byte_offset
    wire [7:0] raw_byte = (byte_offset == 2'b00) ? raw_word[7:0]   :
                          (byte_offset == 2'b01) ? raw_word[15:8]  :
                          (byte_offset == 2'b10) ? raw_word[23:16] : raw_word[31:24];

    // Trích xuất Halfword (16-bit) theo byte_offset[1]
    wire [15:0] raw_half = (byte_offset[1] == 1'b0) ? raw_word[15:0] : raw_word[31:16];

    // Mở rộng dấu (Sign/Zero Extension logic)
    always @(*) begin
        if (err_align || err_bound) begin
            data_r = 32'hDEADBEEF; // Giá trị báo lỗi khi truy cập sai
        end else begin
            case (funct3)
                3'b000: data_r = {{24{raw_byte[7]}}, raw_byte}; // LB  (Sign-extended Byte)
                3'b001: data_r = {{16{raw_half[15]}}, raw_half}; // LH  (Sign-extended Halfword)
                3'b010: data_r = raw_word;                      // LW  (Load Word full 32-bit)
                3'b100: data_r = {24'b0, raw_byte};             // LBU (Zero-extended Byte)
                3'b101: data_r = {16'b0, raw_half};             // LHU (Zero-extended Halfword)
                default: data_r = 32'hDEADBEEF;
            endcase
        end
    end

    // Khởi tạo bộ nhớ bằng 0 (Giúp mô phỏng sạch sẽ không bị giá trị X)
    integer i;
    initial begin
        for (i = 0; i < MEM_DEPTH; i = i + 1) begin
            ram[i] = 32'h0;
        end
    end

endmodule