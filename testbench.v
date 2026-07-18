// ============================================================================
// Module: tb_riscv_full_test (Self-Checking Testbench cho IMEM & DMEM)
// Description:
//   - Môi trường kiểm tra tự động (Self-checking Verification Environment).
//   - Trang bị Scoreboard tự động đếm số testcase PASS/FAIL và báo cáo tổng kết.
//   - Kiểm tra toàn diện 7 giai đoạn (Phases):
//       1. IMEM Instruction Fetch & Decode
//       2. DMEM Word Access (SW/LW)
//       3. DMEM Byte Access & Extension (SB/LB/LBU) tại mọi byte offset (0..3)
//       4. DMEM Halfword Access & Extension (SH/LH/LHU) tại offset (0, 2)
//       5. Interleaved & Partial Overwrite (Ghi đè từng byte/half trên word)
//       6. Exception & Error Handling (Misaligned & Out-of-bounds Check)
//       7. Randomized Stress Testing (Kiểm tra ngẫu nhiên tải trọng lớn)
// ============================================================================

`timescale 1ns/1ps

module tb_riscv_full_test();

    // Tín hiệu giao tiếp với DUT (Design Under Test)
    reg         clk;
    reg  [31:0] pc;
    reg  [31:0] mem_addr;
    reg  [31:0] write_data;
    reg         mem_en;
    reg  [2:0]  f3;
    
    wire [31:0] instruction;
    wire        imem_err_align;
    wire        imem_err_bound;
    
    wire [31:0] read_data;
    wire        dmem_err_align;
    wire        dmem_err_bound;

    // Biến Scoreboard (Đếm kết quả tự động)
    integer pass_count = 0;
    integer fail_count = 0;
    integer total_test = 0;

    // Khởi tạo DUT: IMEM (IF Stage)
    imem #(
        .ADDR_WIDTH(8),
        .DATA_WIDTH(32),
        .INIT_FILE("program.hex")
    ) IF_stage (
        .addr(pc), 
        .instr(instruction),
        .err_align(imem_err_align),
        .err_bound(imem_err_bound)
    );
    
    // Khởi tạo DUT: DMEM (MEM Stage)
    dmem #(
        .ADDR_WIDTH(8),
        .DATA_WIDTH(32)
    ) MEM_stage (
        .clk(clk), 
        .mem_rw(mem_en), 
        .addr(mem_addr), 
        .data_w(write_data), 
        .funct3(f3), 
        .data_r(read_data),
        .err_align(dmem_err_align),
        .err_bound(dmem_err_bound)
    );

    // Tạo xung Clock chu kỳ 10ns (50 MHz)
    always #5 clk = ~clk;

    // ========================================================================
    // TASKS: Các chương trình con hỗ trợ tự động kiểm tra (Verification Tasks)
    // ========================================================================

    // Task 1: Ghi dữ liệu vào DMEM
    task store_data(input [31:0] addr, input [31:0] data, input [2:0] funct3_mode);
    begin
        @ (negedge clk);
        mem_addr   = addr;
        write_data = data;
        f3         = funct3_mode;
        mem_en     = 1'b1;
        @ (negedge clk);
        mem_en     = 1'b0;
    end
    endtask

    // Task 2: Kiểm tra đọc dữ liệu từ DMEM so sánh với Expect (Scoreboard Check)
    task check_dmem(
        input [31:0]  addr, 
        input [2:0]   funct3_mode, 
        input [31:0]  expect_data, 
        input [319:0] test_name
    );
    begin
        @ (negedge clk);
        mem_addr = addr;
        f3       = funct3_mode;
        mem_en   = 1'b0;
        #1; // Đợi combinational read ổn định
        total_test = total_test + 1;
        if (read_data === expect_data) begin
            pass_count = pass_count + 1;
            $display("[PASS] %-38s | Addr: 0x%02h | Funct3: %b | Read: 0x%08h", 
                     test_name, addr, funct3_mode, read_data);
        end else begin
            fail_count = fail_count + 1;
            $display("[FAIL] %-38s | Addr: 0x%02h | Funct3: %b | Read: 0x%08h | Expect: 0x%08h", 
                     test_name, addr, funct3_mode, read_data, expect_data);
        end
    end
    endtask

    // Task 3: Kiểm tra lệnh đọc từ IMEM
    task check_imem(
        input [31:0]  addr, 
        input [31:0]  expect_instr, 
        input [319:0] test_name
    );
    begin
        pc = addr;
        #1;
        total_test = total_test + 1;
        if (instruction === expect_instr) begin
            pass_count = pass_count + 1;
            $display("[PASS] %-38s | PC: 0x%02h | Instr: 0x%08h", test_name, addr, instruction);
        end else begin
            fail_count = fail_count + 1;
            $display("[FAIL] %-38s | PC: 0x%02h | Instr: 0x%08h | Expect: 0x%08h", 
                     test_name, addr, instruction, expect_instr);
        end
    end
    endtask

    // Task 4: Kiểm tra cờ lỗi Exception
    task check_flag(
        input flag_actual, 
        input flag_expect, 
        input [319:0] test_name
    );
    begin
        total_test = total_test + 1;
        if (flag_actual === flag_expect) begin
            pass_count = pass_count + 1;
            $display("[PASS] %-38s | Flag Actual: %b | Flag Expect: %b", test_name, flag_actual, flag_expect);
        end else begin
            fail_count = fail_count + 1;
            $display("[FAIL] %-38s | Flag Actual: %b | Flag Expect: %b", test_name, flag_actual, flag_expect);
        end
    end
    endtask

    // ========================================================================
    // CHƯƠNG TRÌNH KIỂM TRA CHÍNH (MAIN TEST SEQUENCE)
    // ========================================================================
    integer i;
    reg [31:0] rand_addr;
    reg [31:0] rand_data;

    initial begin
        // Cấu hình xuất dạng sóng VCD
        $dumpfile("riscv_sim.vcd"); 
        $dumpvars(0, tb_riscv_full_test); 

        // Khởi tạo tín hiệu ban đầu
        clk = 0; 
        pc = 0; 
        mem_en = 0;
        mem_addr = 0;
        write_data = 0;
        f3 = 0;

        $display("\n====================================================================");
        $display("   RISC-V IMEM & DMEM SELF-CHECKING VERIFICATION ENVIRONMENT        ");
        $display("====================================================================");

        // --------------------------------------------------------------------
        // PHASE 1: INSTRUCTION FETCH & DECODE VERIFICATION
        // --------------------------------------------------------------------
        $display("\n---> [PHASE 1] Checking Instruction Memory (IMEM) Fetch...");
        check_imem(32'h00, 32'h002081b3, "ADD  x3, x1, x2");
        check_imem(32'h04, 32'h402081b3, "SUB  x3, x1, x2");
        check_imem(32'h08, 32'h00a08113, "ADDI x2, x1, 10");
        check_imem(32'h0C, 32'h00a12113, "SLTI x2, x2, 10");
        check_imem(32'h10, 32'h00008103, "LB   x2, 0(x1)");
        check_imem(32'h20, 32'h00208023, "SB   x2, 0(x1)");
        check_imem(32'h30, 32'h000000ef, "JAL  x1, label");
        check_imem(32'h34, 32'h000000b7, "LUI  x1, 0");

        // --------------------------------------------------------------------
        // PHASE 2: DMEM WORD ACCESS (SW / LW)
        // --------------------------------------------------------------------
        $display("\n---> [PHASE 2] Checking Word Access (SW / LW)...");
        store_data(32'h10, 32'hABCDE080, 3'b010); // SW at 0x10
        check_dmem(32'h10, 3'b010, 32'hABCDE080, "LW Full Word 0x10");

        store_data(32'h14, 32'h12345678, 3'b010); // SW at 0x14
        check_dmem(32'h14, 3'b010, 32'h12345678, "LW Full Word 0x14");

        // --------------------------------------------------------------------
        // PHASE 3: DMEM BYTE ACCESS & SIGN/ZERO EXTENSION (SB / LB / LBU)
        // --------------------------------------------------------------------
        $display("\n---> [PHASE 3] Checking Byte Access & Sign/Zero Extension (SB/LB/LBU)...");
        // Ghi byte âm (0x80 -> MSB = 1) vào địa chỉ 0x20
        store_data(32'h20, 32'h00000080, 3'b000); // SB
        check_dmem(32'h20, 3'b000, 32'hFFFFFF80, "LB Signed (0x80 -> negative)");
        check_dmem(32'h20, 3'b100, 32'h00000080, "LBU Unsigned (0x80 -> positive)");

        // Kiểm tra ghi byte tại mọi vị trí Offset trong cùng 1 Word (Offsets 0, 1, 2, 3)
        store_data(32'h28, 32'h00000011, 3'b000); // SB tại byte offset 0 (0x28)
        store_data(32'h29, 32'h00000022, 3'b000); // SB tại byte offset 1 (0x29)
        store_data(32'h2A, 32'h00000088, 3'b000); // SB tại byte offset 2 (0x2A) (âm)
        store_data(32'h2B, 32'h00000044, 3'b000); // SB tại byte offset 3 (0x2B)

        check_dmem(32'h28, 3'b000, 32'h00000011, "LB Offset 0");
        check_dmem(32'h29, 3'b000, 32'h00000022, "LB Offset 1");
        check_dmem(32'h2A, 3'b000, 32'hFFFFFF88, "LB Offset 2 (Sign Ext)");
        check_dmem(32'h2A, 3'b100, 32'h00000088, "LBU Offset 2 (Zero Ext)");
        check_dmem(32'h2B, 3'b000, 32'h00000044, "LB Offset 3");
        // Kiểm tra đọc gộp toàn bộ Word 0x28 xem 4 byte có ghép chuẩn xác không
        check_dmem(32'h28, 3'b010, 32'h44882211, "LW Combined Word from 4 Bytes");

        // --------------------------------------------------------------------
        // PHASE 4: DMEM HALFWORD ACCESS & EXTENSION (SH / LH / LHU)
        // --------------------------------------------------------------------
        $display("\n---> [PHASE 4] Checking Halfword Access & Extension (SH/LH/LHU)...");
        store_data(32'h30, 32'h00007FFF, 3'b001); // SH dương tại offset 0
        store_data(32'h32, 32'h00008000, 3'b001); // SH âm tại offset 2

        check_dmem(32'h30, 3'b001, 32'h00007FFF, "LH Positive Half (Offset 0)");
        check_dmem(32'h32, 3'b001, 32'hFFFF8000, "LH Negative Half (Offset 2)");
        check_dmem(32'h32, 3'b101, 32'h00008000, "LHU Unsigned Half (Offset 2)");
        check_dmem(32'h30, 3'b010, 32'h80007FFF, "LW Combined Word from 2 Halves");

        // --------------------------------------------------------------------
        // PHASE 5: INTERLEAVED & PARTIAL OVERWRITE (Kiểm định Byte-Enable)
        // --------------------------------------------------------------------
        $display("\n---> [PHASE 5] Checking Partial Overwrite (Byte-Enable Integrity)...");
        // Ghi trọn vẹn 1 word
        store_data(32'h40, 32'hAABBCCDD, 3'b010);
        check_dmem(32'h40, 3'b010, 32'hAABBCCDD, "LW Initial Full Word");
        // Ghi đè chỉ riêng Byte số 1 (địa chỉ 0x41) bằng 0xFF
        store_data(32'h41, 32'h000000FF, 3'b000);
        check_dmem(32'h40, 3'b010, 32'hAABBFFDD, "LW After Byte 1 Overwritten");
        // Ghi đè Halfword trên (địa chỉ 0x42) bằng 0x1234
        store_data(32'h42, 32'h00001234, 3'b001);
        check_dmem(32'h40, 3'b010, 32'h1234FFDD, "LW After Upper Half Overwritten");

        // --------------------------------------------------------------------
        // PHASE 6: EXCEPTION & ERROR HANDLING (Misaligned & Out-of-bounds Check)
        // --------------------------------------------------------------------
        $display("\n---> [PHASE 6] Checking Alignment Exceptions & Out-of-bounds...");
        // Test IMEM Misaligned (PC = 0x03 thay vì chia hết cho 4)
        pc = 32'h03; #1;
        check_flag(imem_err_align, 1'b1, "IMEM Misaligned PC Check");
        // Test IMEM Out-of-bounds (PC = 0x2000 vượt quá 256 words)
        pc = 32'h2000; #1;
        check_flag(imem_err_bound, 1'b1, "IMEM Out-of-bounds Check");

        // Test DMEM Misaligned (LW tại địa chỉ 0x11 -> lệch chuẩn word)
        mem_addr = 32'h11; f3 = 3'b010; #1;
        check_flag(dmem_err_align, 1'b1, "DMEM Misaligned Word Addr Check");
        // Test DMEM Misaligned (LH tại địa chỉ 0x13 -> lệch chuẩn halfword)
        mem_addr = 32'h13; f3 = 3'b001; #1;
        check_flag(dmem_err_align, 1'b1, "DMEM Misaligned Half Addr Check");
        // Test DMEM Out-of-bounds (Addr = 0x1000 vượt quá 1024 bytes)
        mem_addr = 32'h1000; f3 = 3'b010; #1;
        check_flag(dmem_err_bound, 1'b1, "DMEM Out-of-bounds Addr Check");

        // --------------------------------------------------------------------
        // PHASE 7: RANDOMIZED STRESS TESTING
        // --------------------------------------------------------------------
        $display("\n---> [PHASE 7] Running Randomized Stress Tests (20 iterations)...");
        for (i = 0; i < 20; i = i + 1) begin
            rand_addr = (($random % 60) << 2) + 32'h50; // Địa chỉ căn chỉnh word từ 0x50
            rand_data = $random;
            store_data(rand_addr, rand_data, 3'b010);
            check_dmem(rand_addr, 3'b010, rand_data, "Random Word Access Test");
        end

        // ====================================================================
        // FINAL VERIFICATION SUMMARY REPORT
        // ====================================================================
        @ (negedge clk);
        $display("\n====================================================================");
        $display("                     FINAL TEST SUMMARY REPORT                      ");
        $display("====================================================================");
        $display("  Total Tests Executed : %0d", total_test);
        $display("  Passed Tests         : %0d", pass_count);
        $display("  Failed Tests         : %0d", fail_count);
        if (total_test > 0) begin
            $display("  Pass Rate            : %0d%%", (pass_count * 100) / total_test);
        end
        $display("====================================================================");

        if (fail_count == 0 && total_test > 0) begin
            $display(">>> ALL TESTS PASSED SUCCESSFULLY! CONGRATULATIONS! <<<");
        end else begin
            $display(">>> SOME TESTS FAILED! PLEASE CHECK THE LOGS ABOVE! <<<");
        end
        $display("====================================================================\n");

        $finish;
    end

endmodule