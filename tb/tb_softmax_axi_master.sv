module tb_softmax_axi_master;
    bit clk;
    always #5 clk = ~clk;
    bit rst_n, write_req, read_req;
    logic [31:0] write_addr, write_data, read_addr, read_data;
    logic [3:0] write_strb;
    logic write_done, read_done;
    logic [1:0] write_resp, read_resp;
    axi4_lite_if bus(clk, rst_n);
    axi4_lite_master master(.bus(bus), .*);
    softmax_axi4_lite dut(.bus(bus));

    int inputs_seen, outputs_seen;
    int row [0:31];
    int expected [0:31];
    int length;
    bit active;
    always @(posedge clk) if (rst_n && active) begin
        if (dut.in_valid && dut.in_ready) begin
            if (inputs_seen >= length || dut.in_data !== row[inputs_seen])
                $fatal(1, "Input mismatch at %0d", inputs_seen);
            inputs_seen++;
        end
        if (dut.out_valid) begin
            if (outputs_seen >= length ||
                int'(dut.out_data) != expected[outputs_seen])
                $fatal(1, "Core mismatch at %0d: got %0d expected %0d",
                       outputs_seen, dut.out_data, expected[outputs_seen]);
            outputs_seen++;
        end
    end

    task automatic write_word(input int addr, data,
                              input logic [1:0] response = 0);
        write_addr = addr; write_data = data; write_strb = 15; write_req = 1;
        @(negedge clk);
        write_req = 0; write_addr = 0; write_data = 0; write_strb = 0;
        wait(write_done);
        @(negedge clk);
        if (write_resp !== response || read_done) $fatal(1, "Write response at %h", addr);
        @(negedge clk);
        if (write_done) $fatal(1, "write_done pulse");
    endtask

    task automatic read_word(input int addr, input logic [1:0] response,
                             output logic [31:0] value);
        read_addr = addr; read_req = 1;
        @(negedge clk); read_req = 0; read_addr = 0;
        wait(read_done);
        @(negedge clk);
        if (read_resp !== response || write_done) $fatal(1, "Read response at %h", addr);
        value = read_data;
        @(negedge clk);
        if (read_done) $fatal(1, "read_done pulse");
    endtask

    initial begin
        string vectors;
        int file_handle, rows, count;
        logic [31:0] value;
        if (!$value$plusargs("VECTORS=%s", vectors)) $fatal(1, "Missing vectors");
        file_handle = $fopen(vectors, "r");
        if (!file_handle || $fscanf(file_handle, "%d", rows) != 1) $fatal(1, "Vector file");
        repeat (2) @(negedge clk);
        rst_n = 1;
        read_word('h84, 0, value);
        if (value !== 4) $fatal(1, "Initial STATUS");
        for (int run = 0; run < rows; run++) begin
            if ($fscanf(file_handle, "%d", length) != 1) $fatal(1, "Row length");
            for (int i = 0; i < length; i++) begin
                if ($fscanf(file_handle, "%h %d", row[i], expected[i]) != 2)
                    $fatal(1, "Row data");
                write_word(4*i, row[i]);
            end
            write_word('h88, length);
            read_word('h88, 0, value);
            if (value !== 32'(length)) $fatal(1, "ROW_LENGTH readback");
            inputs_seen = 0; outputs_seen = 0; active = 1;
            write_word('h80, 1);
            count = 0;
            do begin
                read_word('h84, 0, value);
                count++;
                if (count > 10000) $fatal(1, "STATUS polling timeout");
            end while (!value[1]);
            if (value[0] || inputs_seen != length || outputs_seen != length)
                $fatal(1, "Completion counts or BUSY");
            active = 0;
            for (int i = 0; i < length; i++) begin
                read_word('h100 + 4*i, 0, value);
                if (value !== 32'(expected[i]))
                    $fatal(1, "AXI result row=%0d index=%0d got=%h expected=%0d",
                           run, i, value, expected[i]);
            end
            // A failed write to the read-only result buffer must preserve data.
            write_word('h100, 0, 2);
            read_word('h100, 0, value);
            if (value !== 32'(expected[0])) $fatal(1, "Result modified by CPU");
            read_word('h101, 2, value);
            read_word('h180, 2, value);
        end
        $fclose(file_handle);
        $display("PASS: master -> wrapper -> softmax, %0d Python-reference rows", rows);
        $finish;
    end
    initial #10000000 $fatal(1, "Simulation timeout");
endmodule
