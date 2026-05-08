// imem.v
module imem (
    input  [31:0] addr,
    output [31:0] instr
);
    reg [31:0] mem [0:63]; // 64 words

    initial begin
        // --- R-Type ---
        mem[0] = 32'h002081b3; // add x3, x1, x2 (Funct7:000, Funct3:000) 
        mem[1] = 32'h402081b3; // sub x3, x1, x2 (Funct7:010, Funct3:000) 
        
        // --- I-Type (Arithmetic) ---
        mem[2] = 32'h00a08113; // addi x2, x1, 10 (Funct3:000) 
        mem[3] = 32'h00a12113; // slti x2, x2, 10 

        // --- I-Type (Load)  ---
        mem[4] = 32'h00008103; // lb  x2, 0(x1)  (Funct3:000)
        mem[5] = 32'h00009103; // lh  x2, 0(x1)  (Funct3:001)
        mem[6] = 32'h0000a103; // lw  x2, 0(x1)  (Funct3:010)
        mem[7] = 32'h0000c103; // lbu x2, 0(x1)  (Funct3:100)

        // --- S-Type (Store)  ---
        mem[8] = 32'h00208023; // sb  x2, 0(x1)  (Funct3:000)
        mem[9] = 32'h00209023; // sh  x2, 0(x1)  (Funct3:001)
        mem[10]= 32'h0020a023; // sw  x2, 0(x1)  (Funct3:010)

        // --- B-Type (Branch) [cite: 4] ---
        mem[11]= 32'h00208463; // beq x1, x2, label (Funct3:000)

        // --- J-Type & U-Type [cite: 4] ---
        mem[12]= 32'h000000ef; // jal x1, label
        mem[13]= 32'h000000b7; // lui x1, 0
    end

    assign instr = mem[addr[31:2]];
endmodule