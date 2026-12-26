`timescale 1ns / 1ps

module dtree_core (
    input  wire        clk,
    input  wire        rst_n,

    input  wire        start_pulse,
    input  wire        soft_rst,
    input  wire        irq_en,
    input  wire        done_clr,
    input  wire        err_clr,

    input  wire [31:0] feat_0,
    input  wire [31:0] feat_1,

    input  wire        node_we,
    input  wire [3:0]  node_waddr,
    input  wire [31:0] node_wdata,
    input  wire [3:0]  node_wstrb,
    input  wire [3:0]  node_raddr,
    output wire [31:0] node_rdata,

    output wire        busy,
    output reg         done,
    output reg         err,
    output reg  [1:0]  err_code,
    output reg  [3:0]  class_out,
    output reg  [2:0]  steps_out,
    output reg  [3:0]  leaf_idx,
    output reg  [3:0]  cycles_out,

    output wire [3:0]  led_out,
    output wire        irq
);

    localparam [1:0] S_IDLE     = 2'd0;
    localparam [1:0] S_TRAVERSE = 2'd1;
    localparam [1:0] S_FINISH   = 2'd2;

    localparam [1:0] ERR_OK        = 2'b00;
    localparam [1:0] ERR_IDX_OOB   = 2'b01;
    localparam [1:0] ERR_MAX_DEPTH = 2'b10;

    reg [31:0] node_mem [0:14];

    reg [1:0] state;
    reg [3:0] curr_idx;
    reg [2:0] step_cnt;
    reg [3:0] cyc_cnt;

    assign busy    = (state != S_IDLE);
    assign led_out = { (done & ~err), class_out[2:0] };
    assign irq     = irq_en & done;

    assign node_rdata = (node_raddr < 4'd15) ? node_mem[node_raddr] : 32'd0;

    wire [31:0] cur_word    = (curr_idx < 4'd15) ? node_mem[curr_idx] : 32'd0;
    wire        cur_is_leaf = cur_word[31];
    wire [3:0]  cur_class   = cur_word[27:24];
    wire [2:0]  cur_feat_id = cur_word[22:20];
    wire [3:0]  cur_left    = cur_word[19:16];
    wire [3:0]  cur_right   = cur_word[15:12];
    wire [7:0]  cur_thresh  = cur_word[7:0];

    reg [7:0] sel_feat;
    always @(*) begin
        case (cur_feat_id)
            3'd0:    sel_feat = feat_0[7:0];
            3'd1:    sel_feat = feat_0[15:8];
            3'd2:    sel_feat = feat_0[23:16];
            3'd3:    sel_feat = feat_0[31:24];
            3'd4:    sel_feat = feat_1[7:0];
            3'd5:    sel_feat = feat_1[15:8];
            3'd6:    sel_feat = feat_1[23:16];
            3'd7:    sel_feat = feat_1[31:24];
            default: sel_feat = 8'd0;
        endcase
    end

    wire signed [7:0] s_feat   = sel_feat;
    wire signed [7:0] s_thresh = cur_thresh;
    wire              go_left  = (s_feat <= s_thresh);
    wire [3:0]        next_idx = go_left ? cur_left : cur_right;

    integer i;
    always @(posedge clk) begin
        if (!rst_n) begin
            for (i = 0; i < 15; i = i + 1) begin
                node_mem[i] <= 32'd0;
            end
        end else if (node_we && !busy && (node_waddr < 4'd15)) begin
            if (node_wstrb[0]) node_mem[node_waddr][7:0]   <= node_wdata[7:0];
            if (node_wstrb[1]) node_mem[node_waddr][15:8]  <= node_wdata[15:8];
            if (node_wstrb[2]) node_mem[node_waddr][23:16] <= node_wdata[23:16];
            if (node_wstrb[3]) node_mem[node_waddr][31:24] <= node_wdata[31:24];
        end
    end

    always @(posedge clk) begin
        if (!rst_n || soft_rst) begin
            state      <= S_IDLE;
            curr_idx   <= 4'd0;
            step_cnt   <= 3'd0;
            cyc_cnt    <= 4'd0;
            done       <= 1'b0;
            err        <= 1'b0;
            err_code   <= ERR_OK;
            class_out  <= 4'd0;
            steps_out  <= 3'd0;
            leaf_idx   <= 4'd0;
            cycles_out <= 4'd0;
        end else begin
            case (state)
                S_IDLE: begin
                    if (done_clr) begin
                        done <= 1'b0;
                    end
                    if (err_clr) begin
                        err      <= 1'b0;
                        err_code <= ERR_OK;
                    end
                    if (start_pulse) begin
                        curr_idx <= 4'd0;
                        step_cnt <= 3'd0;
                        cyc_cnt  <= 4'd1;
                        done     <= 1'b0;
                        err      <= 1'b0;
                        err_code <= ERR_OK;
                        state    <= S_TRAVERSE;
                    end
                end

                S_TRAVERSE: begin
                    if (curr_idx >= 4'd15) begin
                        err        <= 1'b1;
                        err_code   <= ERR_IDX_OOB;
                        class_out  <= 4'd0;
                        leaf_idx   <= curr_idx;
                        steps_out  <= step_cnt;
                        cycles_out <= cyc_cnt;
                        state      <= S_FINISH;
                    end else if (cur_is_leaf) begin
                        class_out  <= cur_class;
                        leaf_idx   <= curr_idx;
                        steps_out  <= step_cnt;
                        cycles_out <= cyc_cnt;
                        state      <= S_FINISH;
                    end else if (step_cnt == 3'd4) begin
                        err        <= 1'b1;
                        err_code   <= ERR_MAX_DEPTH;
                        class_out  <= 4'd0;
                        leaf_idx   <= curr_idx;
                        steps_out  <= step_cnt;
                        cycles_out <= cyc_cnt;
                        state      <= S_FINISH;
                    end else begin
                        curr_idx <= next_idx;
                        step_cnt <= step_cnt + 3'd1;
                        cyc_cnt  <= cyc_cnt + 4'd1;
                    end
                end

                S_FINISH: begin
                    done  <= 1'b1;
                    state <= S_IDLE;
                end

                default: begin
                    state <= S_IDLE;
                end
            endcase
        end
    end

endmodule
