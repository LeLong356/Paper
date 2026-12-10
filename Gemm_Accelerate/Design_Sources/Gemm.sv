import mul_accel_pkg::* ;

module grid_mac_512dsp
#(parameter int TILE = DEFAULT_TILE)(
    input  logic clk, rst_n,
    input  logic valid_in,
    input  logic clear, // Synchronous transaction flush.
    input  logic signed [DTYPEIN -1:0] A [TILE],
    input  logic signed [DTYPEIN -1:0] B [TILE],
    output logic valid_out,
    output logic signed [DTYPEOUT-1:0] C_out [TILE][TILE]
);
    logic                   r1_sign [TILE] ;
    logic [DTYPEIN-1:0]     r1_abs  [TILE] ;
    logic                   r2_sign [TILE] ;
    logic [DTYPEIN-1:0]     r2_abs  [TILE] ;

    genvar j, k ;
    generate
        for (j = 0; j < TILE; j++) begin : g_row
            logic                     c_sign ;
            logic signed [DTYPEIN:0] c_ext, c_neg ;   // 9 bit: -(-128) = +128 must fit
            logic [DTYPEIN-1:0]      c_abs ;
            always_comb begin
                c_sign = A[j][DTYPEIN-1] ;
                c_ext  = {A[j][DTYPEIN-1], A[j]} ;
                c_neg  = -c_ext ;
                c_abs  = c_sign ? c_neg[DTYPEIN-1:0] : A[j] ;
            end
            always_ff @(posedge clk) begin
                r1_sign[j] <= c_sign ;
                r1_abs[j]  <= c_abs ;
                r2_sign[j] <= r1_sign[j] ;
                r2_abs[j]  <= r1_abs[j] ;
            end
        end
    endgenerate

    // bias +128 on an 8-bit two's-complement value is just an MSB flip.
    logic [2*DTYPEIN-1:0] c1_pack [TILE/2] ;   // {Bk1_b, Bk_b}; the 8'b0 guard
    logic [3*DTYPEIN-1:0] pack24 [TILE/2] ;   // {Bk1_b, 8'b0, Bk_b}
    generate
        for (k = 0; k < TILE; k = k + 2) begin : g_col
            assign c1_pack[k/2] = { ~B[k+1][DTYPEIN-1], B[k+1][DTYPEIN-2:0],
                                  ~B[k  ][DTYPEIN-1], B[k  ][DTYPEIN-2:0] } ;
            always_ff @(posedge clk) begin
                pack24[k/2] <= { c1_pack[k/2][2*DTYPEIN-1:DTYPEIN], {DTYPEIN{1'b0}},
                         c1_pack[k/2][DTYPEIN-1:0] } ;
            end
        end
    endgenerate

    // Two registered stages; lane correction is combinational after stage 2.
    generate
        for (j = 0; j < TILE; j++) begin : g_slice_row
            for (k = 0; k < TILE; k = k + 2) begin : g_slice
                // stage 2: unsigned x unsigned packed multiply (the DSP op)
                (* use_dsp = "yes" *)
                logic [DTYPEOUT-1:0] dsp_out ;
                always_ff @(posedge clk) begin
                    dsp_out <= r1_abs[j] * pack24[k/2] ;
                end

                // stage 3: lanes -> single subtract with operand swap
                logic [2*DTYPEIN:0] lane0, lane1, corr ;
                logic signed [2*DTYPEIN:0] x0, y0, x1, y1 ; // extend 1 bit for overflow
                always_comb begin
                    lane0 = {1'b0, dsp_out[2*DTYPEIN-1:0]} ;
                    lane1 = {1'b0, dsp_out[4*DTYPEIN-1:2*DTYPEIN]} ;
                    corr  = {2'b0, r2_abs[j], {(DTYPEIN-1){1'b0}}} ;
                    x0 = r2_sign[j] ? corr  : lane0 ;
                    y0 = r2_sign[j] ? lane0 : corr ;
                    x1 = r2_sign[j] ? corr  : lane1 ;
                    y1 = r2_sign[j] ? lane1 : corr ;
                end
                assign C_out[j][k]   = x0 - y0 ;
                assign C_out[j][k+1] = x1 - y1 ;
            end
        end
    endgenerate

    // valid_out follows the two registered data stages.
    logic vo_d1 ;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            vo_d1 <= 1'b0 ; valid_out <= 1'b0 ;
        end else if (clear) begin
            vo_d1 <= 1'b0 ; valid_out <= 1'b0 ;
        end else begin
            vo_d1 <= valid_in ; valid_out <= vo_d1 ;
        end
    end
endmodule

// One registered multiply and accumulator per output element.
// Synchronous data resets permit DSP M/P register absorption.
// Pipelined 2 stage, one for computation and one for data routed
module grid_mac_1024dsp
#(parameter int TILE = DEFAULT_TILE)(
    input logic clk, rst_n,
    input logic clear,
    input logic valid_in,
    input logic signed [DTYPEIN-1:0] A [TILE],
    input logic signed [DTYPEIN-1:0] B [TILE],
    output logic valid_out,
    output logic signed [DTYPEOUT-1:0] C_out [TILE][TILE]
);
    generate
        for (genvar i = 0; i < TILE; i++) begin : g_row
            for (genvar j = 0; j < TILE; j++) begin : g_col
                (* use_dsp = "yes" *) logic signed [DTYPEOUT-1:0] acc;
                always_ff @(posedge clk) begin
                    if (!rst_n || clear) begin
                        acc <= '0;
                        valid_out <= 1'b0 ;
                    end else begin
                        valid_out <= valid_in ;
                        if(valid_in) acc <= acc + A[i] * B[j] ;
                        if(valid_out) C_out[i][j] <= acc ;
                    end
                end
            end
        end
    endgenerate
endmodule

// module grid_mac_1024dsp
// #(parameter int TILE = DEFAULT_TILE)(
//     input logic clk, rst_n,
//     input logic clear,
//     input logic valid_in,
//     input logic signed [DTYPEIN-1:0] A [TILE],
//     input logic signed [DTYPEIN-1:0] B [TILE],
//     output logic valid_out,
//     output wire signed [DTYPEOUT-1:0] C_out [TILE][TILE]
// );
//     always_ff @(posedge clk, negedge rst_n) begin
//         if(!rst_n) valid_out <= 1'b0 ;
//         else valid_out <= valid_in ;
//     end

//     generate
//         for (genvar i = 0; i < TILE; i++) begin : g_row
//             for (genvar j = 0; j < TILE; j++) begin : g_col
//                 (* use_dsp = "yes" *) logic signed [2*DTYPEIN-1:0] product;
//                 (* use_dsp = "yes" *) logic signed [DTYPEOUT-1:0] acc;
//                 always_ff @(posedge clk) begin
//                     if (!rst_n || clear)
//                         acc <= '0;
//                     else if (valid_out) acc <= acc + product;
//                     product <= A[i] * B[j] ;
//                 end
//                 assign C_out[i][j] = acc;
//             end
//         end
//     endgenerate
// endmodule

module Gemm #(
    parameter int TILE = DEFAULT_TILE,
    parameter int VERSION = 0 // 0: 1024 dsp used ; 1: 512 dsp used
)(
    input logic clk, rst_n,
    input logic start,
    input logic signed [DTYPEIN-1:0] locala [TILE][TILE],
    input logic signed [DTYPEIN-1:0] localb [TILE][TILE],
    output wire signed [DTYPEOUT-1:0] localc [TILE][TILE],
    output wire busy,
    output logic done
);
    localparam int KW = (TILE > 1) ? $clog2(TILE) : 1;
    logic signed [DTYPEIN-1:0] A [TILE], B [TILE];
    wire signed [DTYPEOUT-1:0] C_out [TILE][TILE];
    logic running, issuing;
    logic mac_valid_in;
    wire mac_valid_out;
    logic [KW-1:0] k, k_acc;

    generate
        if (VERSION == 0) begin : g_1024dsp
            grid_mac_1024dsp #(.TILE(TILE)) PE (
                .clk(clk), .rst_n(rst_n), .clear(start),
                .valid_in(mac_valid_in), .A(A), .B(B),
                .valid_out(mac_valid_out), .C_out(C_out)
            );
            // The core already accumulates: do not add its partial sums again.
            assign localc = C_out;
        end else begin : g_512dsp
            grid_mac_512dsp #(.TILE(TILE)) PE (
                .clk(clk), .rst_n(rst_n), .clear(start),
                .valid_in(mac_valid_in), .A(A), .B(B),
                .valid_out(mac_valid_out), .C_out(C_out)
            );
            logic signed [DTYPEOUT-1:0] c_acc [TILE][TILE];
            always_ff @(posedge clk) begin
                if (!rst_n || start) begin
                    for (int i = 0; i < TILE; i++)
                        for (int j = 0; j < TILE; j++)
                            c_acc[i][j] <= '0;
                end else if (running && mac_valid_out) begin
                    for (int i = 0; i < TILE; i++)
                        for (int j = 0; j < TILE; j++)
                            c_acc[i][j] <= c_acc[i][j] + C_out[i][j];
                end
            end
            assign localc = c_acc;
        end
    endgenerate

    // Datapath inputs need no reset: validity masks stale/uninitialized data.
    // Keep them out of the asynchronous control-reset process for DSP packing.
    always_ff @(posedge clk) begin
        if (rst_n) begin
            if (start) begin
                for (int i = 0; i < TILE; i++) begin
                    A[i] <= locala[i][0];
                    B[i] <= localb[0][i];
                end
            end else if (running && issuing && k < TILE-1) begin
                for (int i = 0; i < TILE; i++) begin
                    A[i] <= locala[i][k+1];
                    B[i] <= localb[k+1][i];
                end
            end
        end
    end

    // start has priority, including while busy: restart and flush the old job.
    // Inputs must remain stable throughout issue. localc is final when done=1.
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            k <= '0;
            k_acc <= '0;
            issuing <= 1'b0;
            running <= 1'b0;
            done <= 1'b0;
            mac_valid_in <= 1'b0;
        end else begin
            done <= 1'b0;
            mac_valid_in <= 1'b0;
            if (start) begin
                k <= '0;
                k_acc <= '0;
                running <= 1'b1;
                issuing <= 1'b1;
                mac_valid_in <= 1'b1;
            end else if (running) begin
                if (issuing) begin
                    if (k < TILE-1) begin
                        k <= k + 1'b1;
                        mac_valid_in <= 1'b1;
                    end else begin
                        issuing <= 1'b0;
                    end
                end
                if (mac_valid_out) begin
                    k_acc <= k_acc + 1'b1;
                    if (k_acc == TILE-1) begin
                        running <= 1'b0;
                        done <= 1'b1;
                    end
                end
            end
        end
    end
    assign busy = running;

    int cycle_counter ;
    always_ff @(posedge clk) begin
        if(!rst_n || start) cycle_counter <= 'b0 ;
        else if(running) cycle_counter <= cycle_counter +1 ;
    end
endmodule


