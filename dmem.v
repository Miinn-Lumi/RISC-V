// ============================================================================
// Module: dmem (Data Memory - Advanced v2.0)
//
// Nâng cấp so với v1.0:
//   [NEW] ECC Byte Parity (Even Parity, 1 bit/byte = 4 bits/word)
//         - Phát hiện lỗi 1-bit trên mỗi byte khi đọc dữ liệu
//         - Báo cáo qua cờ ecc_err và bộ đếm ecc_err_count
//   [NEW] Performance Counters
//         - rd_count:      Tổng số lần Load (LB/LH/LW/LBU/LHU)
//         - wr_count:      Tổng số lần Store (SB/SH/SW)
//         - ecc_err_count: Tổng số lỗi ECC phát hiện được
//   [NEW] ECC Error Injection (test_corrupt_en / test_corrupt_addr)
//         - Cho phép testbench cố ý gây lỗi bit ECC để kiểm tra khả năng phát hiện
//   [NEW] Khởi tạo bộ nhớ bằng 0 chuẩn xác hơn (bao gồm cả ECC RAM)
//
// Kiến trúc ECC:
//   - Loại: Single-bit Even Parity per Byte (Phát hiện lỗi, không tự sửa)
//   - Parity[0] = XOR của data[7:0]   (Byte 0)
//   - Parity[1] = XOR của data[15:8]  (Byte 1)
//   - Parity[2] = XOR của data[23:16] (Byte 2)
//   - Parity[3] = XOR của data[31:24] (Byte 3)
//   - Khi đọc: Tính lại parity, so sánh với parity đã lưu
//   - ecc_err = 1 nếu bất kỳ byte nào bị sai parity
// ============================================================================

`timescale 1ns/1ps

module dmem #(
    parameter ADDR_WIDTH = 8,
    parameter DATA_WIDTH = 32
)(
    // Clock & Control
    input  wire                  clk,
    input  wire                  mem_rw,          // 1: Store, 0: Load
    input  wire [31:0]           addr,
    input  wire [DATA_WIDTH-1:0] data_w,
    input  wire [2:0]            funct3,

    // Load Result
    output reg  [DATA_WIDTH-1:0] data_r,

    // Performance Counters
    output reg  [31:0]           rd_count,        // [NEW] Số lần Load
    output reg  [31:0]           wr_count,        // [NEW] Số lần Store
    output reg  [31:0]           ecc_err_count,   // [NEW] Số lỗi ECC phát hiện

    // Error & Status Flags
    output wire                  err_align,       // Lỗi địa chỉ lệch
    output wire                  err_bound,       // Lỗi vượt vùng nhớ
    output wire                  ecc_err,         // [NEW] Cờ lỗi ECC (1 = phát hiện lỗi)

    // ECC Error Injection (Chỉ dùng trong Testbench để kiểm tra ECC)
    input  wire                  test_corrupt_en, // [NEW] 1: Gây lỗi ECC tại địa chỉ dưới
    input  wire [ADDR_WIDTH-1:0] test_corrupt_addr// [NEW] Địa chỉ Word cần gây lỗi ECC
);

    localparam MEM_DEPTH = 1 << ADDR_WIDTH;

    // -------------------------------------------------------------------------
    // Bộ nhớ chính: Word-Aligned 32-bit RAM
    // -------------------------------------------------------------------------
    reg [DATA_WIDTH-1:0] ram     [0:MEM_DEPTH-1];

    // -------------------------------------------------------------------------
    // [NEW] ECC RAM: 4-bit Even Parity per Word (1 parity bit per byte)
    // -------------------------------------------------------------------------
    reg [3:0] ecc_ram [0:MEM_DEPTH-1];

    // -------------------------------------------------------------------------
    // Giải mã địa chỉ
    // -------------------------------------------------------------------------
    wire [ADDR_WIDTH-1:0] word_addr   = addr[ADDR_WIDTH+1:2];
    wire [1:0]            byte_offset = addr[1:0];

    // -------------------------------------------------------------------------
    // Kiểm tra lỗi địa chỉ
    // -------------------------------------------------------------------------
    wire is_half = (funct3 == 3'b001 || funct3 == 3'b101);
    wire is_word = (funct3 == 3'b010);

    assign err_align = (is_half && addr[0] != 1'b0) ||
                       (is_word && byte_offset != 2'b00);

    wire [31:0] full_word_index = addr >> 2;
    assign err_bound = (full_word_index >= MEM_DEPTH);

    // -------------------------------------------------------------------------
    // [NEW] ECC Parity Computation
    //   Parity tính cho raw word hiện tại tại word_addr
    // -------------------------------------------------------------------------
    wire [DATA_WIDTH-1:0] raw_word    = (err_bound) ? 32'h0 : ram[word_addr];
    wire [3:0]            calc_parity = {^raw_word[31:24],
                                         ^raw_word[23:16],
                                         ^raw_word[15:8],
                                         ^raw_word[7:0]};
    wire [3:0]            stored_parity = (err_bound) ? 4'b0 : ecc_ram[word_addr];

    // ECC error: parity không khớp khi đọc (và không có lỗi địa chỉ)
    assign ecc_err = (!err_align && !err_bound && !mem_rw) &&
                     (calc_parity != stored_parity);

    // -------------------------------------------------------------------------
    // Store Unit: Byte-Enable & Aligned Write Data
    // -------------------------------------------------------------------------
    reg [3:0]            byte_en;
    reg [DATA_WIDTH-1:0] aligned_data_w;
    reg [3:0]            new_parity;

    always @(*) begin
        byte_en        = 4'b0000;
        aligned_data_w = 32'h0;
        new_parity     = ecc_ram[word_addr]; // Giữ parity cũ của các byte không ghi

        if (mem_rw && !err_align && !err_bound) begin
            case (funct3)
                // Store Byte (SB)
                3'b000: begin
                    byte_en[byte_offset] = 1'b1;
                    aligned_data_w       = data_w << (byte_offset * 8);
                    // Cập nhật chỉ parity của byte được ghi
                    new_parity[byte_offset] = ^data_w[7:0];
                end

                // Store Halfword (SH)
                3'b001: begin
                    if (byte_offset[1] == 1'b0) begin
                        byte_en[1:0]      = 2'b11;
                        aligned_data_w    = data_w;
                        new_parity[1:0]   = {^data_w[15:8], ^data_w[7:0]};
                    end else begin
                        byte_en[3:2]      = 2'b11;
                        aligned_data_w    = data_w << 16;
                        new_parity[3:2]   = {^data_w[15:8], ^data_w[7:0]};
                    end
                end

                // Store Word (SW)
                3'b010: begin
                    byte_en        = 4'b1111;
                    aligned_data_w = data_w;
                    new_parity     = {^data_w[31:24], ^data_w[23:16],
                                      ^data_w[15:8],  ^data_w[7:0]};
                end

                default: byte_en = 4'b0000;
            endcase
        end
    end

    // -------------------------------------------------------------------------
    // Ghi đồng bộ vào RAM và ECC RAM
    // -------------------------------------------------------------------------
    always @(posedge clk) begin
        if (byte_en[0]) begin
            ram[word_addr][7:0]   <= aligned_data_w[7:0];
            ecc_ram[word_addr][0] <= new_parity[0];
        end
        if (byte_en[1]) begin
            ram[word_addr][15:8]  <= aligned_data_w[15:8];
            ecc_ram[word_addr][1] <= new_parity[1];
        end
        if (byte_en[2]) begin
            ram[word_addr][23:16] <= aligned_data_w[23:16];
            ecc_ram[word_addr][2] <= new_parity[2];
        end
        if (byte_en[3]) begin
            ram[word_addr][31:24] <= aligned_data_w[31:24];
            ecc_ram[word_addr][3] <= new_parity[3];
        end

        // [NEW] ECC Error Injection: Testbench gây lỗi bit parity để kiểm tra ECC
        if (test_corrupt_en) begin
            ecc_ram[test_corrupt_addr] <= ~ecc_ram[test_corrupt_addr]; // Lật toàn bộ 4 parity bits
        end
    end

    // -------------------------------------------------------------------------
    // [NEW] Performance Counter Logic (Cập nhật đồng bộ theo Clock)
    // -------------------------------------------------------------------------
    always @(posedge clk) begin
        // Đếm Store
        if (mem_rw && !err_align && !err_bound) begin
            wr_count <= wr_count + 1;
        end
        // Đếm Load
        if (!mem_rw && !err_align && !err_bound) begin
            rd_count <= rd_count + 1;
        end
        // Đếm lỗi ECC
        if (ecc_err) begin
            ecc_err_count <= ecc_err_count + 1;
        end
    end

    // -------------------------------------------------------------------------
    // Load Unit: Đọc và Sign/Zero Extension
    // -------------------------------------------------------------------------
    wire [7:0]  raw_byte = (byte_offset == 2'b00) ? raw_word[7:0]   :
                           (byte_offset == 2'b01) ? raw_word[15:8]  :
                           (byte_offset == 2'b10) ? raw_word[23:16] : raw_word[31:24];

    wire [15:0] raw_half = (byte_offset[1] == 1'b0) ? raw_word[15:0] : raw_word[31:16];

    always @(*) begin
        if (err_align || err_bound) begin
            data_r = 32'hDEADBEEF;
        end else begin
            case (funct3)
                3'b000: data_r = {{24{raw_byte[7]}}, raw_byte};  // LB  (Sign-ext)
                3'b001: data_r = {{16{raw_half[15]}}, raw_half}; // LH  (Sign-ext)
                3'b010: data_r = raw_word;                       // LW
                3'b100: data_r = {24'b0, raw_byte};              // LBU (Zero-ext)
                3'b101: data_r = {16'b0, raw_half};              // LHU (Zero-ext)
                default: data_r = 32'hDEADBEEF;
            endcase
        end
    end

    // -------------------------------------------------------------------------
    // Khởi tạo RAM và ECC RAM về 0
    // -------------------------------------------------------------------------
    integer i;
    initial begin
        rd_count      = 32'h0;
        wr_count      = 32'h0;
        ecc_err_count = 32'h0;
        for (i = 0; i < MEM_DEPTH; i = i + 1) begin
            ram[i]     = 32'h0;
            ecc_ram[i] = 4'b0;
        end
    end

endmodule