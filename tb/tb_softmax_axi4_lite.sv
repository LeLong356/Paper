module tb_softmax_axi4_lite;
    bit clk;
    always #5 clk=~clk;
    bit rst_n;
    axi4_lite_if bus(clk,rst_n);
    softmax_axi4_lite dut(bus);
    int received, outputs, length, expected;
    bit active;
    int captured [0:31];
    logic [31:0] read_value;
    always @(posedge clk) if (rst_n && active) begin
        if (dut.in_valid && dut.in_ready) begin
            if (dut.in_data !== (length==3 ? 32'(received) : 32'd7) || received >= length)
                $fatal(1,"input feed");
            received++;
        end
        if (dut.out_valid) begin
            if ((length!=3 && int'(dut.out_data) != expected) || outputs >= length)
                $fatal(1,"softmax output");
            captured[outputs]=int'(dut.out_data);
            outputs++;
        end
        if (dut.state == dut.WAIT_DONE && !dut.done && dut.next_state != dut.WAIT_DONE)
            $fatal(1,"WAIT_DONE exited early");
    end
    task automatic write_word(input int addr,data);
        bus.awaddr=addr; bus.awvalid=1;
        bus.wdata=data; bus.wstrb=15; bus.wvalid=1;
        do @(posedge clk); while(!bus.awready || !bus.wready);
        @(negedge clk); bus.awvalid=0; bus.wvalid=0;
        bus.bready=1;
        do @(posedge clk); while(!bus.bvalid);
        if(bus.bresp!=0) $fatal(1,"write");
        @(negedge clk); bus.bready=0;
    endtask
    task automatic read_word(input int addr, input logic [1:0] response,
                             output logic [31:0] value);
        bus.araddr=addr; bus.arvalid=1; bus.rready=0;
        do @(posedge clk); while(!bus.arready);
        @(negedge clk); bus.arvalid=0;
        wait(bus.rvalid);
        @(negedge clk); value=bus.rdata;
        repeat(3) begin
            @(negedge clk);
            if(!bus.rvalid || bus.rdata !== value || bus.rresp !== response)
                $fatal(1,"read response or stability at %h",addr);
        end
        bus.rready=1;
        @(negedge clk); bus.rready=0;
    endtask

    initial begin
        bus.awvalid=0; bus.wvalid=0; bus.bready=0; bus.arvalid=0; bus.rready=0;
        bus.awprot=0; bus.arprot=0;
        repeat(2) @(negedge clk); rst_n=1;
        for(int run=0;run<4;run++) begin
            length=(run==0)?1:((run==1)?4:((run==2)?32:3));
            expected=(run==0)?127:((run==1)?32:4);
            received=0; outputs=0;
            for(int i=0;i<length;i++) write_word(i*4,length==3 ? i : 7);
            write_word(136,length);
            active=1;
            write_word(128,1);
            do read_word(132, 0, read_value); while(!read_value[1]);
            if(received!=length || outputs!=length || dut.state!=dut.IDLE)
                $fatal(1,"counts or idle");
            active=0;
            for(int i=0;i<length;i++) begin
                read_word(256+4*i, 0, read_value);
                if(read_value !== 32'(captured[i])) $fatal(1,"result buffer index %0d",i);
            end
            read_word(257, 2, read_value);
            read_word(384, 2, read_value);
        end
        $display("PASS: AXI start, STATUS polling and result readback for lengths 1, 4, 32, 3");
        $finish;
    end
    initial #200000 $fatal(1,"timeout");
endmodule
