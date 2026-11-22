module axi4_lite_slave #(
    parameter int ADDR_WIDTH = 32,
    parameter int BUFFER_WORDS = 32
)(
    axi4_lite_if.axi4_lite_slave bus
);
    logic have_aw, have_w, have_ar;
    logic [ADDR_WIDTH - 1 : 0] awaddr_reg;
    logic [ADDR_WIDTH - 1 : 0] araddr_reg;
    logic [31:0] wdata_reg;
    logic [3:0] wstrb_reg;
    logic [31:0] buffer [0:BUFFER_WORDS-1];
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
        end
        else begin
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
