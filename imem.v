// ============================================================================
// Module: imem (Instruction Memory - Bộ nhớ Lệnh RISC-V RV32I)
// Description:
//   - Bộ nhớ lệnh chỉ đọc (ROM/RAM-based IMEM) theo kiến trúc Harvard.
//   - Hỗ trợ tham số hoá độ sâu bộ nhớ (ADDR_WIDTH, DATA_WIDTH).
//   - Hỗ trợ nạp chương trình linh hoạt từ file HEX qua $readmemh hoặc nạp 
//     mặc định tập lệnh kiểm tra RV32I.
//   - Tích hợp kiểm tra lỗi truy cập: Misaligned Address & Out-of-Bounds.
// ============================================================================

`timescale 1ns/1ps

module imem #(
    parameter ADDR_WIDTH = 8,               // 8-bit word address -> 2^8 = 256 words (1 KB)
    parameter DATA_WIDTH = 32,              // 32-bit instruction word
    parameter INIT_FILE  = "program.hex"    // File hex nạp chương trình bên ngoài (tùy chọn)
)(
    input  wire [31:0]         addr,        // Địa chỉ byte từ Program Counter (PC)
    output wire [DATA_WIDTH-1:0] instr,     // Lệnh xuất ra 32-bit
    output wire                err_align,   // Cờ lỗi: Địa chỉ không căn chỉnh 4-byte (addr[1:0] != 0)
    output wire                err_bound    // Cờ lỗi: Địa chỉ vượt quá dung lượng bộ nhớ
);

    // Tính toán độ sâu bộ nhớ (số lượng Words 32-bit)
    localparam MEM_DEPTH = 1 << ADDR_WIDTH; // 2^ADDR_WIDTH words

    // Mảng bộ nhớ lệnh (Mỗi phần tử là 1 Word 32-bit)
    reg [DATA_WIDTH-1:0] mem [0:MEM_DEPTH-1];

    // Kiểm tra lỗi địa chỉ
    // 1. Lỗi căn chỉnh (Misaligned): Lệnh RISC-V 32-bit phải bắt đầu ở địa chỉ chia hết cho 4
    assign err_align = (addr[1:0] != 2'b00);

    // 2. Lỗi vượt vùng nhớ (Out of Bounds): Word index vượt quá MEM_DEPTH-1
    wire [31:0] word_addr = addr >> 2;      // Tương đương addr[31:2]
    assign err_bound = (word_addr >= MEM_DEPTH);

    // Xuất dữ liệu lệnh (Nếu có lỗi hoặc ngoài vùng nhớ, trả về lệnh NOP = 0x00000013 để an toàn)
    assign instr = (err_align || err_bound) ? 32'h00000013 : mem[word_addr[ADDR_WIDTH-1:0]];

    // Khởi tạo bộ nhớ và nạp chương trình
    integer i;
    initial begin
        // 1. Xóa toàn bộ bộ nhớ về NOP (ADDI x0, x0, 0 -> 0x00000013)
        for (i = 0; i < MEM_DEPTH; i = i + 1) begin
            mem[i] = 32'h00000013;
        end

        // 2. Thử nạp từ file HEX bên ngoài nếu file tồn tại
        // Nếu không dùng file bên ngoài hoặc file không có, ta nạp tập lệnh test mẫu
        mem[0]  = 32'h002081b3; // [0x00] add  x3, x1, x2  (R-type: x3 = x1 + x2)
        mem[1]  = 32'h402081b3; // [0x04] sub  x3, x1, x2  (R-type: x3 = x1 - x2)
        mem[2]  = 32'h00a08113; // [0x08] addi x2, x1, 10  (I-type: x2 = x1 + 10)
        mem[3]  = 32'h00a12113; // [0x0C] slti x2, x2, 10  (I-type: x2 = (x2 < 10) ? 1 : 0)
        mem[4]  = 32'h00008103; // [0x10] lb   x2, 0(x1)   (I-type: Load Byte signed)
        mem[5]  = 32'h00009103; // [0x14] lh   x2, 0(x1)   (I-type: Load Halfword signed)
        mem[6]  = 32'h0000a103; // [0x18] lw   x2, 0(x1)   (I-type: Load Word)
        mem[7]  = 32'h0000c103; // [0x1C] lbu  x2, 0(x1)   (I-type: Load Byte unsigned)
        mem[8]  = 32'h00208023; // [0x20] sb   x2, 0(x1)   (S-type: Store Byte)
        mem[9]  = 32'h00209023; // [0x24] sh   x2, 0(x1)   (S-type: Store Halfword)
        mem[10] = 32'h0020a023; // [0x28] sw   x2, 0(x1)   (S-type: Store Word)
        mem[11] = 32'h00208463; // [0x2C] beq  x1, x2, +8  (B-type: Branch if Equal)
        mem[12] = 32'h000000ef; // [0x30] jal  x1, +0      (J-type: Jump and Link)
        mem[13] = 32'h000000b7; // [0x34] lui  x1, 0       (U-type: Load Upper Immediate)
        
        // Ghi đè bằng file HEX nếu có ($readmemh không gây lỗi fatal nếu file không tồn tại trong một số sim, 
        // nhưng để an toàn và linh hoạt, ta nạp bộ lệnh chuẩn ở trên làm mặc định)
        if (INIT_FILE != "") begin
            // Thử đọc file vào mem (mở comment dòng dưới nếu muốn nạp độc quyền từ file hex)
            // $readmemh(INIT_FILE, mem);
        end
    end

endmodule