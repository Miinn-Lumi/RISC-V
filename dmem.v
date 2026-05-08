// dmem.v
module dmem (
    input             clk,
    input             mem_rw,
    input      [31:0] addr,
    input      [31:0] data_w,
    input      [2:0]  funct3,
    output reg [31:0] data_r
);
    reg [7:0] ram [0:255]; 

    // Ghi dữ liệu (Store instructions) 
    always @(posedge clk) begin
        if (mem_rw) begin
            case (funct3)
                3'b000: ram[addr] <= data_w[7:0];          // SB
                3'b001: {ram[addr+1], ram[addr]} <= data_w[15:0]; // SH
                3'b010: {ram[addr+3], ram[addr+2], ram[addr+1], ram[addr]} <= data_w[31:0]; // SW
            endcase
        end
    end

    // Đọc dữ liệu (Load instructions) với Sign Extension 
    always @(*) begin
        case (funct3)
            3'b000: data_r = {{24{ram[addr][7]}}, ram[addr]};       // LB (Signed)
            3'b001: data_r = {{16{ram[addr+1][7]}}, ram[addr+1], ram[addr]}; // LH (Signed)
            3'b010: data_r = {ram[addr+3], ram[addr+2], ram[addr+1], ram[addr]}; // LW
            3'b100: data_r = {24'b0, ram[addr]};                    // LBU (Unsigned)
            3'b101: data_r = {16'b0, ram[addr+1], ram[addr]};        // LHU (Unsigned)
            default: data_r = 32'hDEADBEEF; // Debug value
        endcase
    end
endmodule