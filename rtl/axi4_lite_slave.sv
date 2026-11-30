module axi4_lite_slave #(
    parameter int ADDR_WIDTH = 32,
    parameter int BUFFER_WORDS = 32,
    parameter int COUNT_WIDTH = $clog2(BUFFER_WORDS + 1)
)(
    axi4_lite_if.axi4_lite_slave bus,
    input logic softmax_ready,
    input logic softmax_done,
    output logic softmax_start,
    output logic [COUNT_WIDTH-1:0] softmax_row_length,
    input logic [COUNT_WIDTH-1:0] buffer_read_index,
    output logic signed [31:0] buffer_read_data,
    input logic result_valid,
    input logic [COUNT_WIDTH-1:0] result_index,
    input logic signed [7:0] result_data
);
    localparam logic [ADDR_WIDTH-1:0] CONTROL_ADDR = ADDR_WIDTH'(4 * BUFFER_WORDS); //0x80
    localparam logic [ADDR_WIDTH-1:0] STATUS_ADDR = CONTROL_ADDR + ADDR_WIDTH'(4);  //0x84
    localparam logic [ADDR_WIDTH-1:0] ROW_LENGTH_ADDR = CONTROL_ADDR + ADDR_WIDTH'(8); //0x88
    // Leave 128 bytes after CONTROL for registers; 0x100 with BUFFER_WORDS=32.
    localparam logic [ADDR_WIDTH-1:0] RESULT_BASE = CONTROL_ADDR + ADDR_WIDTH'(128);
    logic [ADDR_WIDTH-1:0] result_read_index;
    assign result_read_index = (araddr_reg - RESULT_BASE) >> 2;
    logic [31:0] row_length_reg, row_length_next;
    logic busy_reg, done_reg;
    always_comb begin
        row_length_next = row_length_reg;
        for (int lane = 0; lane < 4; lane++) begin
            if (wstrb_reg[lane])
                row_length_next[8*lane +: 8] = wdata_reg[8*lane +: 8];
        end
    end

    logic have_aw, have_w, have_ar;
    logic [ADDR_WIDTH - 1 : 0] awaddr_reg;
    logic [ADDR_WIDTH - 1 : 0] araddr_reg;
    logic [31:0] wdata_reg;
    logic [3:0] wstrb_reg;
    logic [31:0] buffer [0:BUFFER_WORDS-1];
    logic signed [7:0] result_buffer [0:BUFFER_WORDS-1];
    always_comb begin
        buffer_read_data = '0;
        if (int'(buffer_read_index) < BUFFER_WORDS)
            buffer_read_data = buffer[int'(buffer_read_index)];
    end
    logic [ADDR_WIDTH-1:0] wr_index, rd_index;
    assign wr_index = awaddr_reg >> 2;
    assign rd_index = araddr_reg >> 2;  
    assign bus.awready = !have_aw && !bus.bvalid;
    assign bus.wready  = !have_w && !bus.bvalid;
    assign bus.arready = !have_ar && !bus.rvalid;
    always_ff @(posedge bus.aclk or negedge bus.arst_n) begin
        if (!bus.arst_n) begin
            awaddr_reg <= '0;
            wdata_reg <= '0;
            wstrb_reg <= '0;
            have_aw <= 1'b0;
            have_w <= 1'b0;
            bus.bvalid <= 1'b0;
            bus.bresp  <= 2'b00;
            bus.rvalid <= 1'b0;
            bus.rresp  <= 2'b00;
            bus.rdata  <= '0;
            have_ar <= 1'b0;
            araddr_reg <= '0;
            row_length_reg <= '0;
            softmax_start <= 1'b0;
            softmax_row_length <= '0;
            busy_reg <= '0;
            done_reg <= '0;
        end
        else begin
            softmax_start <= 1'b0;
            if (result_valid && int'(result_index) < BUFFER_WORDS)
                result_buffer[int'(result_index)] <= result_data;
            if (softmax_done) begin
                busy_reg <= 1'b0;
                done_reg <= 1'b1;
            end
            if (bus.awvalid && bus.awready) begin
                have_aw <= 1'b1;
                awaddr_reg <= bus.awaddr;
            end
            if (bus.arvalid && bus.arready) begin
                have_ar <= 1'b1;
                araddr_reg <= bus.araddr;
            end
            if (bus.wvalid && bus.wready) begin
                have_w <= 1'b1;
                wdata_reg <= bus.wdata;
                wstrb_reg <= bus.wstrb;
            end
            if (have_aw && have_w) begin
                have_aw    <= 1'b0;
                have_w     <= 1'b0;
                bus.bvalid <= 1'b1;
                if (awaddr_reg[1:0] == 2'b00 && wr_index < BUFFER_WORDS) begin
                    for (int lane = 0; lane < 4; lane++) begin
                        if (wstrb_reg[lane])
                            buffer[wr_index][8*lane +: 8] <= wdata_reg[8*lane +: 8];
                    end
                    bus.bresp <= 2'b00;
                end 
                else if (awaddr_reg == ROW_LENGTH_ADDR) begin
                    if (wstrb_reg == 4'b0000) begin
                        bus.bresp <= 2'b00;
                    end 
                    else if (row_length_next >= 1 && row_length_next <= BUFFER_WORDS) begin
                        row_length_reg <= row_length_next;
                        bus.bresp <= 2'b00;
                    end 
                    else begin
                        bus.bresp <= 2'b10;
                    end
                end
                else if (awaddr_reg == CONTROL_ADDR) begin
                    bus.bresp <= 2'b00;
                    if (wstrb_reg[0] && wdata_reg[0]) begin
                        if (softmax_ready && !softmax_start && row_length_reg >= 1 && row_length_reg <= BUFFER_WORDS) begin
                            softmax_start <= 1'b1;
                            busy_reg <= 1'b1;
                            done_reg <= 1'b0;
                            softmax_row_length <= row_length_reg[COUNT_WIDTH-1:0];
                        end 
                        else begin
                            bus.bresp <= 2'b10;
                        end
                    end
                end
                else begin
                    bus.bresp <= 2'b10;
                end
            end 
            else if (bus.bvalid && bus.bready) begin
                bus.bvalid <= 1'b0;
            end
            if (have_ar) begin
                have_ar <= 1'b0;
                bus.rvalid <= 1'b1;
                if (araddr_reg[1:0] == 2'b00 && rd_index < BUFFER_WORDS) begin
                    bus.rdata <= buffer[rd_index];
                    bus.rresp <= 2'b00;
                end
                else if (araddr_reg >= RESULT_BASE && araddr_reg[1:0] == 2'b00 &&
                             result_read_index < BUFFER_WORDS) begin
                    bus.rdata <= {{24{result_buffer[result_read_index][7]}},
                                  result_buffer[result_read_index]};
                    bus.rresp <= 2'b00;
                end
                else if (araddr_reg == ROW_LENGTH_ADDR) begin
                    bus.rdata <= row_length_reg;
                    bus.rresp <= 2'b00;
                end
                else if (araddr_reg == STATUS_ADDR) begin
                    bus.rdata <= {29'b0, softmax_ready, done_reg, busy_reg};
                    bus.rresp <= 2'b00;
                end
                else if (araddr_reg == CONTROL_ADDR) begin
                    bus.rdata <= '0;
                    bus.rresp <= 2'b00;
                end
                else begin
                    bus.rresp <= 2'b10;
                    bus.rdata <= '0;
                end
            end
            else if (bus.rvalid && bus.rready) begin
                bus.rvalid <= 1'b0;
            end
        end
    end
endmodule
