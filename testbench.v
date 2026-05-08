`timescale 1ns/1ps

module tb_riscv_full_test();
    reg clk;
    reg [31:0] pc;
    reg [31:0] mem_addr;
    reg [31:0] write_data;
    reg mem_en;
    reg [2:0] f3;
    
    wire [31:0] instruction;
    wire [31:0] read_data;

    // 1. Khởi tạo Modules (Lưu ý: imem.v và dmem.v phải đúng tên module và port)
    imem IF_stage (
        .addr(pc), 
        .instr(instruction)
    );
    
    dmem MEM_stage (
        .clk(clk), 
        .mem_rw(mem_en), 
        .addr(mem_addr), 
        .data_w(write_data), 
        .funct3(f3), 
        .data_r(read_data)
    );

    // 2. Tạo xung Clock
    always #5 clk = ~clk;

    // 3. Khối điều khiển Testbench (Chỉ dùng một khối initial duy nhất)
    initial begin
        // Cấu hình file xuất dữ liệu dạng sóng (VCD)
        $dumpfile("riscv_sim.vcd"); 
        $dumpvars(0, tb_riscv_full_test); 

        // Khởi tạo giá trị ban đầu
        clk = 0; 
        pc = 0; 
        mem_en = 0;
        mem_addr = 0;
        write_data = 0;
        f3 = 0;

        $display("\n[TEST PHASE 1: INSTRUCTION FETCH (IMEM)]");
        $display("-------------------------------------------");
        // Kiểm tra quét qua 14 lệnh mẫu đã nạp trong IMEM
        repeat(14) begin
            #10;
            $display("PC: %0d | Machine Code: %h", pc, instruction);
            pc = pc + 4;
        end

        $display("\n[TEST PHASE 2: DATA MEMORY (DMEM) - STORE/LOAD]");
        $display("-------------------------------------------");
        
        // --- Test 1: Store Word & Load Word ---
        #10 mem_addr = 32'h10; write_data = 32'hABCDE080; f3 = 3'b010; mem_en = 1; // SW 
        #10 mem_en = 0; 
        #5  $display("SW 0xABCDE080 then LW: %h (Expect: ABCDE080)", read_data);

        // --- Test 2: Store Byte & Load Byte (Signed vs Unsigned) ---
        // Ghi giá trị 0x80 (Binary 1000 0000 -> bit 7 là 1)
        #10 mem_addr = 32'h20; write_data = 32'h00000080; f3 = 3'b000; mem_en = 1; // SB 
        #10 mem_en = 0;
        
        #5 f3 = 3'b000; // LB (Signed) 
        #5 $display("LB (Signed) 0x80: %h (Expect: FFFFFF80)", read_data);
        
        #5 f3 = 3'b100; // LBU (Unsigned) 
        #5 $display("LBU (Unsigned) 0x80: %h (Expect: 00000080)", read_data);

        // --- Test 3: Store Half & Load Half ---
        // Ghi giá trị 0x7FFF (bit 15 là 0)
        #10 mem_addr = 32'h30; write_data = 32'h00007FFF; f3 = 3'b001; mem_en = 1; // SH 
        #10 mem_en = 0;
        
        #5 f3 = 3'b001; // LH
        #5 $display("LH 0x7FFF: %h (Expect: 00007FFF)", read_data);

        // Ghi giá trị 0x8000 (bit 15 là 1)
        #10 mem_addr = 32'h34; write_data = 32'h00008000; f3 = 3'b001; mem_en = 1; // SH
        #10 mem_en = 0;
        #5 f3 = 3'b001; // LH
        #5 $display("LH 0x8000: %h (Expect: FFFF8000)", read_data);

        $display("-------------------------------------------");
        $display("[TEST COMPLETED]");
        $finish;
    end

endmodule