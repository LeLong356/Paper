module tb_axi4_lite;
    bit clk;
    always #5 clk = ~clk;
    bit rst_n, write_req, read_req;
    logic [31:0] write_addr, write_data, read_addr, read_data;
    logic [3:0] write_strb;
    logic write_done, read_done;
    logic [1:0] write_resp, read_resp;
    axi4_lite_if m(clk, rst_n), s(clk, rst_n);
    axi4_lite_master master(.bus(m), .*);
    logic softmax_ready = 1;
    logic softmax_done = 0;
    logic softmax_start;
    logic [5:0] softmax_row_length;
    int start_count;
    always @(posedge clk) if (rst_n && softmax_start) start_count++;
    axi4_lite_slave slave(.bus(s), .softmax_ready, .softmax_done, .softmax_start, .softmax_row_length, .buffer_read_index(6'd0), .buffer_read_data(), .result_valid(1'b0), .result_index(6'd0), .result_data(8'sd0));

    // Gates model independent delays; each channel handshakes at both ends together.
    bit allow_aw, allow_w, allow_b, allow_ar, allow_r;
    assign s.awaddr=m.awaddr, s.awprot=m.awprot, s.awvalid=m.awvalid && allow_aw;
    assign m.awready=s.awready && allow_aw;
    assign s.wdata=m.wdata, s.wstrb=m.wstrb, s.wvalid=m.wvalid && allow_w;
    assign m.wready=s.wready && allow_w;
    assign m.bvalid=s.bvalid && allow_b, m.bresp=s.bresp, s.bready=m.bready && allow_b;
    assign s.araddr=m.araddr, s.arprot=m.arprot, s.arvalid=m.arvalid && allow_ar;
    assign m.arready=s.arready && allow_ar;
    assign m.rvalid=s.rvalid && allow_r, m.rdata=s.rdata, m.rresp=s.rresp;
    assign s.rready=m.rready && allow_r;

    int aw_count, w_count, b_count, ar_count, r_count;
    always @(posedge clk) if (rst_n) begin
        if (s.awvalid && s.awready) aw_count++;
        if (s.wvalid && s.wready) w_count++;
        if (s.bvalid && s.bready) b_count++;
        if (s.arvalid && s.arready) ar_count++;
        if (s.rvalid && s.rready) r_count++;
    end

    task automatic write_word(input int addr, data, input logic [3:0] mask,
                              input logic [1:0] expected_resp, input int order);
        int before_count;
        before_count = b_count;
        allow_aw = order != 2;
        allow_w = order != 1;
        allow_b = 0;
        write_addr=addr; write_data=data; write_strb=mask; write_req=1;
        @(negedge clk);
        write_req=0; write_addr=0; write_data=0; write_strb=0;
        repeat (4) @(negedge clk);
        if (aw_count != before_count + int'(allow_aw) ||
            w_count != before_count + int'(allow_w)) $fatal(1,"AW/W order at %h",addr);
        allow_aw=1; allow_w=1;
        wait(s.bvalid);
        repeat (3) begin
            @(negedge clk);
            if (!s.bvalid || s.bresp !== expected_resp || write_done)
                $fatal(1,"B response while stalled at %h",addr);
        end
        allow_b=1;
        wait(write_done); @(negedge clk);
        if (write_resp !== expected_resp || read_done || b_count != before_count+1 ||
            aw_count != b_count || w_count != b_count) $fatal(1,"write at %h",addr);
        @(negedge clk);
        if (write_done) $fatal(1,"write_done pulse");
    endtask

    task automatic read_word(input int addr, expected_data, input logic [1:0] expected_resp);
        int before_count;
        before_count=r_count;
        allow_ar=0; allow_r=0; read_addr=addr; read_req=1;
        @(negedge clk); read_req=0; read_addr=0;
        repeat (3) @(negedge clk);
        if (!m.arvalid || m.araddr !== addr || s.rvalid) $fatal(1,"AR stall at %h",addr);
        allow_ar=1;
        wait(s.rvalid);
        repeat (3) begin
            @(negedge clk);
            if (!s.rvalid || s.rdata !== expected_data || s.rresp !== expected_resp ||
                s.arready || read_done) $fatal(1,"R response while stalled at %h",addr);
        end
        allow_r=1;
        wait(read_done); @(negedge clk);
        if (read_data !== expected_data || read_resp !== expected_resp ||
            write_done || r_count != before_count+1 || ar_count != r_count)
            $fatal(1,"read at %h",addr);
        @(negedge clk);
        if (read_done) $fatal(1,"read_done pulse");
    endtask

    initial begin
        logic [31:0] expected_word, data;
        repeat (2) @(negedge clk);
        if (m.awvalid || m.wvalid || m.arvalid || s.bvalid || s.rvalid ||
            write_done || read_done) $fatal(1,"reset");
        rst_n=1;
        for (int i=0; i<32; i++) write_word(4*i, 100+i, 4'hf, 0, i%3);
        for (int i=31; i>=0; i--) read_word(4*i, 100+i, 0);
        expected_word=101;
        for (int mask=0; mask<16; mask++) begin
            data=32'hAABBCCDD ^ (mask * 32'h01010101);
            write_word(4, data, mask[3:0], 0, mask%3);
            for (int lane=0; lane<4; lane++)
                if (mask[lane]) expected_word[8*lane+:8]=data[8*lane+:8];
            read_word(4, expected_word, 0);
        end
        write_word(5, 0, 15, 2, 1); read_word(5, 0, 2);
        write_word(132, 0, 15, 2, 2); read_word(132, 4, 0);
        read_word(4, expected_word, 0); read_word(0, 100, 0);
        read_word(136, 0, 0);
        write_word(128, 1, 1, 2, 0); // Unconfigured length.
        if (start_count != 0) $fatal(1,"invalid start");
        write_word(136, 4, 1, 0, 1);
        read_word(136, 4, 0);
        write_word(128, 1, 2, 0, 2); // Low byte is disabled.
        if (start_count != 0) $fatal(1,"masked start");
        write_word(128, 1, 1, 0, 0);
        if (start_count != 1 || softmax_row_length != 4 || softmax_start)
            $fatal(1,"start pulse or length");
        softmax_ready=0;
        read_word(132, 1, 0);
        write_word(136, 32, 15, 0, 1);
        if (softmax_row_length != 4) $fatal(1,"active length changed");
        write_word(128, 1, 1, 2, 2);
        if (start_count != 1) $fatal(1,"busy start");
        read_word(132, 1, 0); // Rejected START leaves BUSY unchanged.
        softmax_done=1;
        @(negedge clk); softmax_done=0;
        read_word(132, 2, 0);
        read_word(132, 2, 0); // Reading does not clear DONE.
        write_word(132, 0, 15, 2, 0);
        read_word(132, 2, 0); // STATUS is read-only.
        softmax_ready=1;
        read_word(132, 6, 0);
        write_word(128, 1, 1, 0, 1);
        if (start_count != 2 || softmax_row_length != 32) $fatal(1,"second start");
        read_word(132, 5, 0); // New START clears DONE and sets BUSY.
        write_word(136, 0, 15, 2, 0);
        write_word(136, 33, 15, 2, 1);
        write_word(136, 32'h00000100, 2, 2, 2);
        write_word(136, 0, 0, 0, 0); // No enabled bytes: no-op.
        read_word(136, 32, 0);
        read_word(128, 0, 0);
        // Hold an old STATUS snapshot while the core completes.
        allow_ar=1; allow_r=0; read_addr=132; read_req=1;
        @(negedge clk); read_req=0;
        wait(s.rvalid); @(negedge clk);
        if (s.rdata !== 5) $fatal(1,"STATUS snapshot");
        softmax_done=1;
        @(negedge clk); softmax_done=0;
        repeat (3) begin
            @(negedge clk);
            if (!s.rvalid || s.rdata !== 5) $fatal(1,"STATUS changed under backpressure");
        end
        allow_r=1;
        wait(read_done); @(negedge clk);
        if (read_data !== 5) $fatal(1,"snapshot delivery");
        @(negedge clk);
        read_word(132, 6, 0);
        // Simultaneous completion and accepted START: new operation wins.
        fork
            write_word(128, 1, 1, 0, 0);
            begin
                wait(slave.have_aw && slave.have_w);
                @(negedge clk); softmax_done=1;
                @(negedge clk); softmax_done=0;
            end
        join
        read_word(132, 5, 0);
        rst_n=0;
        @(negedge clk); rst_n=1;
        read_word(132, 4, 0); // Reset clears BUSY and DONE; READY is live.
        $display("PASS: %0d writes, %0d reads", b_count, r_count);
        $finish;
    end
    initial #100000 $fatal(1,"timeout");
endmodule
