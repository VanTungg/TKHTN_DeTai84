`timescale 1ns / 1ps

module tb_dtree_core;

    reg         clk;
    reg         rst_n;
    reg         start_pulse;
    reg         soft_rst;
    reg         irq_en;
    reg         done_clr;
    reg         err_clr;
    reg  [31:0] feat_0;
    reg  [31:0] feat_1;
    reg         node_we;
    reg  [3:0]  node_waddr;
    reg  [31:0] node_wdata;
    reg  [3:0]  node_wstrb;
    reg  [3:0]  node_raddr;
    wire [31:0] node_rdata;

    wire        busy;
    wire        done;
    wire        err;
    wire [1:0]  err_code;
    wire [3:0]  class_out;
    wire [2:0]  steps_out;
    wire [3:0]  leaf_idx;
    wire [3:0]  cycles_out;
    wire [3:0]  led_out;
    wire        irq;

    integer err_count;
    integer test_count;

    dtree_core dut (
        .clk         (clk),
        .rst_n       (rst_n),
        .start_pulse (start_pulse),
        .soft_rst    (soft_rst),
        .irq_en      (irq_en),
        .done_clr    (done_clr),
        .err_clr     (err_clr),
        .feat_0      (feat_0),
        .feat_1      (feat_1),
        .node_we     (node_we),
        .node_waddr  (node_waddr),
        .node_wdata  (node_wdata),
        .node_wstrb  (node_wstrb),
        .node_raddr  (node_raddr),
        .node_rdata  (node_rdata),
        .busy        (busy),
        .done        (done),
        .err         (err),
        .err_code    (err_code),
        .class_out   (class_out),
        .steps_out   (steps_out),
        .leaf_idx    (leaf_idx),
        .cycles_out  (cycles_out),
        .led_out     (led_out),
        .irq         (irq)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    function [31:0] mk_node;
        input        is_leaf;
        input [3:0]  cls_id;
        input [2:0]  feat_id;
        input [3:0]  l_idx;
        input [3:0]  r_idx;
        input signed [7:0] thresh;
        begin
            mk_node = {is_leaf, 3'b000, cls_id, 1'b0, feat_id, l_idx, r_idx, 4'b0000, thresh[7:0]};
        end
    endfunction

    task write_node;
        input [3:0]  idx;
        input [31:0] word;
        begin
            @(negedge clk);
            node_we    = 1'b1;
            node_waddr = idx;
            node_wdata = word;
            node_wstrb = 4'hF;
            @(posedge clk);
            @(negedge clk);
            node_we    = 1'b0;
        end
    endtask

    task run_and_check;
        input [255:0] name;
        input [31:0]  f0;
        input [31:0]  f1;
        input [3:0]   exp_cls;
        input [2:0]   exp_steps;
        input [3:0]   exp_leaf;
        input [3:0]   exp_cyc;
        input         exp_err;
        input [1:0]   exp_ecode;
        integer timeout;
        begin
            test_count = test_count + 1;
            @(negedge clk);
            feat_0      = f0;
            feat_1      = f1;
            start_pulse = 1'b1;
            @(posedge clk);
            @(negedge clk);
            start_pulse = 1'b0;

            timeout = 0;
            while (!done && timeout < 25) begin
                @(posedge clk);
                #1;
                timeout = timeout + 1;
            end

            if (!done) begin
                $display("[FAIL] %0s: TIMEOUT waiting for done!", name);
                err_count = err_count + 1;
            end else if (class_out !== exp_cls || steps_out !== exp_steps ||
                         leaf_idx !== exp_leaf || cycles_out !== exp_cyc ||
                         err !== exp_err || err_code !== exp_ecode) begin
                $display("[FAIL] %0s: got cls=%0d steps=%0d leaf=%0d cyc=%0d err=%0d ecode=%0d | exp cls=%0d steps=%0d leaf=%0d cyc=%0d err=%0d ecode=%0d",
                         name, class_out, steps_out, leaf_idx, cycles_out, err, err_code,
                         exp_cls, exp_steps, exp_leaf, exp_cyc, exp_err, exp_ecode);
                err_count = err_count + 1;
            end else begin
                $display("[PASS] %0s (cls=%0d steps=%0d leaf=%0d cyc=%0d err=%0d)",
                         name, class_out, steps_out, leaf_idx, cycles_out, err);
            end
        end
    endtask

    initial begin
        err_count   = 0;
        test_count  = 0;
        rst_n       = 1'b0;
        start_pulse = 1'b0;
        soft_rst    = 1'b0;
        irq_en      = 1'b1;
        done_clr    = 1'b0;
        err_clr     = 1'b0;
        feat_0      = 32'd0;
        feat_1      = 32'd0;
        node_we     = 1'b0;
        node_waddr  = 4'd0;
        node_wdata  = 32'd0;
        node_wstrb  = 4'hF;
        node_raddr  = 4'd0;

        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        @(posedge clk);

        $display("============================================================");
        $display("  Starting tb_dtree_core (Unit & Edge-Case Verification)");
        $display("============================================================");

        write_node(4'd0, mk_node(1'b1, 4'd5, 3'd0, 4'd0, 4'd0, 8'sd0));
        run_and_check("RootLeaf_Depth0", 32'h0, 32'h0, 4'd5, 3'd0, 4'd0, 4'd1, 1'b0, 2'b00);
        if (led_out !== 4'b1101 || irq !== 1'b1) begin
            $display("[FAIL] LED/IRQ check: led=%b irq=%b", led_out, irq);
            err_count = err_count + 1;
        end

        write_node(4'd0, mk_node(1'b0, 4'd0, 3'd0, 4'd1, 4'd2, -8'sd128));
        write_node(4'd1, mk_node(1'b1, 4'd1, 3'd0, 4'd0, 4'd0, 8'sd0));
        write_node(4'd2, mk_node(1'b1, 4'd2, 3'd0, 4'd0, 4'd0, 8'sd0));
        run_and_check("Signed_-128_eq_-128", 32'h0000_0080, 32'h0, 4'd1, 3'd1, 4'd1, 4'd2, 1'b0, 2'b00);
        run_and_check("Signed_-127_gt_-128", 32'h0000_0081, 32'h0, 4'd2, 3'd1, 4'd2, 4'd2, 1'b0, 2'b00);
        run_and_check("Signed_+127_gt_-128", 32'h0000_007F, 32'h0, 4'd2, 3'd1, 4'd2, 4'd2, 1'b0, 2'b00);

        write_node(4'd0, mk_node(1'b0, 4'd0, 3'd0, 4'd1, 4'd2, -8'sd1));
        run_and_check("Signed_-1_le_-1",  32'h0000_00FF, 32'h0, 4'd1, 3'd1, 4'd1, 4'd2, 1'b0, 2'b00);
        run_and_check("Signed_0_gt_-1",   32'h0000_0000, 32'h0, 4'd2, 3'd1, 4'd2, 4'd2, 1'b0, 2'b00);

        write_node(4'd0, mk_node(1'b0, 4'd0, 3'd7, 4'd1, 4'd2, 8'sd126));
        run_and_check("Feat7_+126_le_+126", 32'h0, 32'h7E00_0000, 4'd1, 3'd1, 4'd1, 4'd2, 1'b0, 2'b00);
        run_and_check("Feat7_+127_gt_+126", 32'h0, 32'h7F00_0000, 4'd2, 3'd1, 4'd2, 4'd2, 1'b0, 2'b00);
        run_and_check("Feat7_-128_le_+126", 32'h0, 32'h8000_0000, 4'd1, 3'd1, 4'd1, 4'd2, 1'b0, 2'b00);

        write_node(4'd0,  mk_node(1'b0, 4'd0, 3'd4, 4'd1,  4'd2,  8'sd0));
        write_node(4'd1,  mk_node(1'b1, 4'd1, 3'd0, 4'd0,  4'd0,  8'sd0));
        write_node(4'd2,  mk_node(1'b0, 4'd0, 3'd5, 4'd3,  4'd4,  8'sd10));
        write_node(4'd3,  mk_node(1'b1, 4'd2, 3'd0, 4'd0,  4'd0,  8'sd0));
        write_node(4'd4,  mk_node(1'b0, 4'd0, 3'd6, 4'd5,  4'd6, -8'sd5));
        write_node(4'd5,  mk_node(1'b1, 4'd3, 3'd0, 4'd0,  4'd0,  8'sd0));
        write_node(4'd6,  mk_node(1'b0, 4'd0, 3'd7, 4'd7,  4'd14, 8'sd50));
        write_node(4'd7,  mk_node(1'b1, 4'd4, 3'd0, 4'd0,  4'd0,  8'sd0));
        write_node(4'd14, mk_node(1'b1, 4'd7, 3'd0, 4'd0,  4'd0,  8'sd0));

        run_and_check("SkewedDepth4_Leaf14", 32'h0, 32'h3C_FC_0B_01, 4'd7, 3'd4, 4'd14, 4'd5, 1'b0, 2'b00);

        run_and_check("SkewedDepth4_Leaf7",  32'h0, 32'h32_FC_0B_01, 4'd4, 3'd4, 4'd7,  4'd5, 1'b0, 2'b00);

        write_node(4'd0, mk_node(1'b0, 4'd0, 3'd0, 4'd1, 4'd1, 8'sd0));
        write_node(4'd1, mk_node(1'b0, 4'd0, 3'd0, 4'd0, 4'd0, 8'sd0));
        run_and_check("Fault_InfiniteLoop", 32'h0, 32'h0, 4'd0, 3'd4, 4'd0, 4'd5, 1'b1, 2'b10);
        if (led_out[3] !== 1'b0) begin
            $display("[FAIL] LED[3] should be 0 on error, got %b", led_out);
            err_count = err_count + 1;
        end

        write_node(4'd0, mk_node(1'b0, 4'd0, 3'd0, 4'd15, 4'd15, 8'sd0));
        run_and_check("Fault_IndexOOB_15", 32'h0, 32'h0, 4'd0, 3'd1, 4'd15, 4'd2, 1'b1, 2'b01);

        @(negedge clk);
        soft_rst = 1'b1;
        @(posedge clk);
        @(negedge clk);
        soft_rst = 1'b0;
        @(posedge clk);
        #1;
        if (done !== 1'b0 || err !== 1'b0 || err_code !== 2'b00) begin
            $display("[FAIL] soft_rst did not clear status flags");
            err_count = err_count + 1;
        end else begin
            $display("[PASS] SoftReset_ClearFlags");
        end

        $display("============================================================");
        if (err_count == 0) begin
            $display("tb_dtree_core: ALL TESTS PASSED (0 ERRORS, %0d cases)", test_count);
        end else begin
            $display("tb_dtree_core: FAILED WITH %0d ERRORS", err_count);
        end
        $display("============================================================");
        $finish;
    end

endmodule
