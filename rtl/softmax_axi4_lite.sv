module softmax_axi4_lite #(
    parameter int ADDR_WIDTH = 32,
    parameter int MAX_LENGTH = 32,
    parameter int COUNT_WIDTH = $clog2(MAX_LENGTH + 1)
)(
    axi4_lite_if.axi4_lite_slave bus
);
    logic start, ready, done;
    logic [COUNT_WIDTH-1:0] row_length, input_index, output_index;
    logic in_valid, in_ready;
    logic signed [31:0] in_data;
    logic out_valid, out_last;
    logic signed [7:0] out_data;
    logic signed [31:0] buffer_read_data;
    axi4_lite_slave #(
        .ADDR_WIDTH(ADDR_WIDTH),
        .BUFFER_WORDS(MAX_LENGTH),
        .COUNT_WIDTH(COUNT_WIDTH)
    )
    u_slave (
        .bus(bus),
        .softmax_done(done),
        .softmax_ready(ready),
        .softmax_row_length(row_length),
        .softmax_start(start),
        .buffer_read_index(input_index),
        .buffer_read_data(buffer_read_data),
        .result_valid(out_valid),
        .result_index(output_index),
        .result_data(out_data)
    );
    softmax #(
        .MAX_LENGTH(MAX_LENGTH),
        .COUNT_WIDTH(COUNT_WIDTH)
    ) 
    u_softmax(
        .clk       (bus.aclk),
        .rst_n     (bus.arst_n),
        .start     (start),
        .row_length(row_length),
        .ready     (ready),
        .in_valid  (in_valid),
        .in_data   (in_data),
        .in_ready  (in_ready),
        .out_data  (out_data),
        .out_valid (out_valid),
        .out_last  (out_last),
        .done      (done)
    );
    typedef enum logic [1:0] { 
        IDLE,
        FEED,
        WAIT_DONE
    } state_t;
    state_t state, next_state;
    assign in_valid = (state == FEED);
    assign in_data  = buffer_read_data;
    always_ff @(posedge bus.aclk or negedge bus.arst_n) begin
        if (!bus.arst_n) begin
            state <= IDLE;
            input_index <= '0;
            output_index <= '0;
        end
        else begin
            state <= next_state;
            if (start)
                output_index <= '0;
            else if (out_valid && output_index < row_length - 1'b1)
                output_index <= output_index + 1'b1;
            case(state)
                IDLE: begin
                    if (start) begin
                        input_index <= '0;
                    end
                end
                FEED: begin
                    if (in_valid && in_ready) begin
                        if (input_index < row_length - 1'b1)
                            input_index <= input_index + 1'b1;
                    end
                end
                WAIT_DONE: begin
                end
                default: begin
                end
            endcase
        end
    end
    always_comb begin
        next_state = state;
        case (state)
            IDLE: begin
                if (start) begin
                    next_state = FEED;
                end
            end
            FEED: begin
                if (in_valid && in_ready && input_index == row_length - 1'b1) begin
                    next_state = WAIT_DONE;
                end
            end
            WAIT_DONE: begin
                if (done)
                    next_state = IDLE;
            end
            default: begin
                next_state = IDLE;
            end
        endcase
    end
endmodule