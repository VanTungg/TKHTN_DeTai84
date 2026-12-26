`timescale 1ns / 1ps

module tb_dtree_axi_ip;

    localparam integer AXI_AW = 7;
    localparam integer AXI_DW = 32;

    localparam [AXI_AW-1:0] ADDR_CTRL    = 7'h00;
    localparam [AXI_AW-1:0] ADDR_STATUS  = 7'h04;
    localparam [AXI_AW-1:0] ADDR_FEAT0   = 7'h08;
    localparam [AXI_AW-1:0] ADDR_FEAT1   = 7'h0C;
    localparam [AXI_AW-1:0] ADDR_RESULT  = 7'h10;
    localparam [AXI_AW-1:0] ADDR_VERSION = 7'h14;
    localparam [AXI_AW-1:0] ADDR_NODE0   = 7'h40;

    localparam integer IRIS_N = 150;
    localparam integer WINE_N = 178;

    reg               aclk;
    reg               aresetn;

    reg  [AXI_AW-1:0] s_axi_awaddr;
    reg  [2:0]        s_axi_awprot;
    reg               s_axi_awvalid;
    wire              s_axi_awready;

    reg  [AXI_DW-1:0] s_axi_wdata;
    reg  [3:0]        s_axi_wstrb;
    reg               s_axi_wvalid;
    wire              s_axi_wready;

    wire [1:0]        s_axi_bresp;
    wire              s_axi_bvalid;
    reg               s_axi_bready;

    reg  [AXI_AW-1:0] s_axi_araddr;
    reg  [2:0]        s_axi_arprot;
    reg               s_axi_arvalid;
    wire              s_axi_arready;

    wire [AXI_DW-1:0] s_axi_rdata;
    wire [1:0]        s_axi_rresp;
    wire              s_axi_rvalid;
    reg               s_axi_rready;

    wire [3:0]        led_out;
    wire              irq;

    reg [31:0] iris_nodes [0:14];
    reg [31:0] iris_f0    [0:IRIS_N-1];
    reg [31:0] iris_f1    [0:IRIS_N-1];
    reg [31:0] iris_exp   [0:IRIS_N-1];

    reg [31:0] wine_nodes [0:14];
    reg [31:0] wine_f0    [0:WINE_N-1];
    reg [31:0] wine_f1    [0:WINE_N-1];
    reg [31:0] wine_exp   [0:WINE_N-1];

    integer err_count;
    integer iris_pass;
    integer wine_pass;
    integer idx;
    reg [31:0] rd_val;
    reg [31:0] st_val;

    dtree_ip #(
        .C_S_AXI_DATA_WIDTH (AXI_DW),
        .C_S_AXI_ADDR_WIDTH (AXI_AW)
    ) dut (
        .s_axi_aclk    (aclk),
        .s_axi_aresetn (aresetn),
        .s_axi_awaddr  (s_axi_awaddr),
        .s_axi_awprot  (s_axi_awprot),
        .s_axi_awvalid (s_axi_awvalid),
        .s_axi_awready (s_axi_awready),
        .s_axi_wdata   (s_axi_wdata),
        .s_axi_wstrb   (s_axi_wstrb),
        .s_axi_wvalid  (s_axi_wvalid),
        .s_axi_wready  (s_axi_wready),
        .s_axi_bresp   (s_axi_bresp),
        .s_axi_bvalid  (s_axi_bvalid),
        .s_axi_bready  (s_axi_bready),
        .s_axi_araddr  (s_axi_araddr),
        .s_axi_arprot  (s_axi_arprot),
        .s_axi_arvalid (s_axi_arvalid),
        .s_axi_arready (s_axi_arready),
        .s_axi_rdata   (s_axi_rdata),
        .s_axi_rresp   (s_axi_rresp),
        .s_axi_rvalid  (s_axi_rvalid),
        .s_axi_rready  (s_axi_rready),
        .led_out       (led_out),
        .irq           (irq)
    );

    initial aclk = 1'b0;
    always #5 aclk = ~aclk;

    task axi_write;
        input [AXI_AW-1:0] addr;
        input [31:0]       data;
        input [3:0]        strb;
        input [1:0]        mode;
        begin
            @(negedge aclk);
            s_axi_awprot = 3'b000;
            s_axi_bready = 1'b1;

            if (mode == 2'd0) begin
                s_axi_awaddr  = addr;
                s_axi_awvalid = 1'b1;
                s_axi_wdata   = data;
                s_axi_wstrb   = strb;
                s_axi_wvalid  = 1'b1;
                @(posedge aclk);
                while (!(s_axi_awready && s_axi_wready)) @(posedge aclk);
                @(negedge aclk);
                s_axi_awvalid = 1'b0;
                s_axi_wvalid  = 1'b0;
            end else if (mode == 2'd1) begin

                s_axi_awaddr  = addr;
                s_axi_awvalid = 1'b1;
                @(posedge aclk);
                while (!s_axi_awready) @(posedge aclk);
                @(negedge aclk);
                s_axi_awvalid = 1'b0;
                @(posedge aclk);
                @(negedge aclk);
                s_axi_wdata   = data;
                s_axi_wstrb   = strb;
                s_axi_wvalid  = 1'b1;
                @(posedge aclk);
                while (!s_axi_wready) @(posedge aclk);
                @(negedge aclk);
                s_axi_wvalid  = 1'b0;
            end else begin

                s_axi_wdata   = data;
                s_axi_wstrb   = strb;
                s_axi_wvalid  = 1'b1;
                @(posedge aclk);
                while (!s_axi_wready) @(posedge aclk);
                @(negedge aclk);
                s_axi_wvalid  = 1'b0;
                @(posedge aclk);
                @(negedge aclk);
                s_axi_awaddr  = addr;
                s_axi_awvalid = 1'b1;
                @(posedge aclk);
                while (!s_axi_awready) @(posedge aclk);
                @(negedge aclk);
                s_axi_awvalid = 1'b0;
            end

            while (!s_axi_bvalid) @(posedge aclk);
            if (s_axi_bresp !== 2'b00) begin
                $display("[FAIL] AXI write BRESP=%b at addr 0x%02X", s_axi_bresp, addr);
                err_count = err_count + 1;
            end
            @(negedge aclk);
            s_axi_bready = 1'b0;
        end
    endtask

    task axi_read;
        input  [AXI_AW-1:0] addr;
        output [31:0]       data;
        begin
            @(negedge aclk);
            s_axi_araddr  = addr;
            s_axi_arprot  = 3'b000;
            s_axi_arvalid = 1'b1;
            s_axi_rready  = 1'b1;
            @(posedge aclk);
            while (!s_axi_arready) @(posedge aclk);
            @(negedge aclk);
            s_axi_arvalid = 1'b0;
            while (!s_axi_rvalid) @(posedge aclk);
            data = s_axi_rdata;
            if (s_axi_rresp !== 2'b00) begin
                $display("[FAIL] AXI read RRESP=%b at addr 0x%02X", s_axi_rresp, addr);
                err_count = err_count + 1;
            end
            @(negedge aclk);
            s_axi_rready = 1'b0;
        end
    endtask

    task axi_run_sample;
        input  [31:0] f0;
        input  [31:0] f1;
        output [31:0] res_word;
        output [31:0] status_word;
        integer poll_cnt;
        begin
            axi_write(ADDR_FEAT0, f0, 4'hF, 2'd0);
            axi_write(ADDR_FEAT1, f1, 4'hF, 2'd0);
            axi_write(ADDR_CTRL,  32'h0000_0005, 4'hF, 2'd0);
            poll_cnt = 0;
            status_word = 32'd0;
            while (((status_word & 32'h2) == 32'd0) && poll_cnt < 20) begin
                axi_read(ADDR_STATUS, status_word);
                poll_cnt = poll_cnt + 1;
            end
            axi_read(ADDR_RESULT, res_word);
        end
    endtask

    initial begin
        err_count     = 0;
        iris_pass     = 0;
        wine_pass     = 0;
        aresetn       = 1'b0;
        s_axi_awaddr  = 7'd0;
        s_axi_awprot  = 3'd0;
        s_axi_awvalid = 1'b0;
        s_axi_wdata   = 32'd0;
        s_axi_wstrb   = 4'hF;
        s_axi_wvalid  = 1'b0;
        s_axi_bready  = 1'b0;
        s_axi_araddr  = 7'd0;
        s_axi_arprot  = 3'd0;
        s_axi_arvalid = 1'b0;
        s_axi_rready  = 1'b0;

        $readmemh("vectors/iris_nodes.mem",    iris_nodes);
        $readmemh("vectors/iris_feat0.mem",    iris_f0);
        $readmemh("vectors/iris_feat1.mem",    iris_f1);
        $readmemh("vectors/iris_expected.mem", iris_exp);

        $readmemh("vectors/wine_nodes.mem",    wine_nodes);
        $readmemh("vectors/wine_feat0.mem",    wine_f0);
        $readmemh("vectors/wine_feat1.mem",    wine_f1);
        $readmemh("vectors/wine_expected.mem", wine_exp);

        repeat (5) @(posedge aclk);
        aresetn = 1'b1;
        repeat (2) @(posedge aclk);

        $display("============================================================");
        $display("  Starting tb_dtree_axi_ip (Full AXI4-Lite + Golden Dataset)");
        $display("============================================================");

        axi_read(ADDR_VERSION, rd_val);
        if (rd_val !== 32'h4454_0084) begin
            $display("[FAIL] VERSION mismatch: got 0x%08X exp 0x44540084", rd_val);
            err_count = err_count + 1;
        end else begin
            $display("[PASS] VERSION = 0x%08X", rd_val);
        end

        axi_write(ADDR_FEAT0, 32'h1122_3344, 4'hF, 2'd1);
        axi_read(ADDR_FEAT0, rd_val);
        if (rd_val !== 32'h1122_3344) begin
            $display("[FAIL] AW-before-W FEAT0 got 0x%08X", rd_val);
            err_count = err_count + 1;
        end

        axi_write(ADDR_FEAT0, 32'hAA00_BB00, 4'b1010, 2'd2);
        axi_read(ADDR_FEAT0, rd_val);
        if (rd_val !== 32'hAA22_BB44) begin
            $display("[FAIL] W-before-AW + WSTRB FEAT0 got 0x%08X exp 0xAA22BB44", rd_val);
            err_count = err_count + 1;
        end else begin
            $display("[PASS] AXI4-Lite handshake modes & WSTRB verified");
        end

        for (idx = 0; idx < 15; idx = idx + 1) begin
            axi_write(ADDR_NODE0 + (idx * 4), iris_nodes[idx], 4'hF, 2'd0);
        end
        for (idx = 0; idx < 15; idx = idx + 1) begin
            axi_read(ADDR_NODE0 + (idx * 4), rd_val);
            if (rd_val !== iris_nodes[idx]) begin
                $display("[FAIL] Iris Node[%0d] readback got 0x%08X exp 0x%08X", idx, rd_val, iris_nodes[idx]);
                err_count = err_count + 1;
            end
        end
        $display("[PASS] Iris 15-node table write & readback verified");

        for (idx = 0; idx < IRIS_N; idx = idx + 1) begin
            axi_run_sample(iris_f0[idx], iris_f1[idx], rd_val, st_val);
            if ((st_val & 32'h6) !== 32'h2 || rd_val !== iris_exp[idx]) begin
                $display("[FAIL] Iris[%0d]: status=0x%08X res=0x%08X exp=0x%08X", idx, st_val, rd_val, iris_exp[idx]);
                err_count = err_count + 1;
            end else begin
                iris_pass = iris_pass + 1;
            end
        end
        $display("Iris AXI Verification: %0d/%0d PASSED", iris_pass, IRIS_N);

        if (irq !== 1'b1) begin
            $display("[FAIL] Expected irq=1 after DONE with IRQ_EN=1");
            err_count = err_count + 1;
        end
        axi_write(ADDR_STATUS, 32'h0000_0002, 4'hF, 2'd0);
        axi_read(ADDR_STATUS, st_val);
        if ((st_val & 32'h2) !== 32'd0 || irq !== 1'b0) begin
            $display("[FAIL] W1C DONE clear failed: status=0x%08X irq=%b", st_val, irq);
            err_count = err_count + 1;
        end else begin
            $display("[PASS] IRQ assertion and W1C DONE clear verified");
        end

        for (idx = 0; idx < 15; idx = idx + 1) begin
            axi_write(ADDR_NODE0 + (idx * 4), wine_nodes[idx], 4'hF, 2'd0);
        end
        for (idx = 0; idx < 15; idx = idx + 1) begin
            axi_read(ADDR_NODE0 + (idx * 4), rd_val);
            if (rd_val !== wine_nodes[idx]) begin
                $display("[FAIL] Wine Node[%0d] readback got 0x%08X exp 0x%08X", idx, rd_val, wine_nodes[idx]);
                err_count = err_count + 1;
            end
        end
        $display("[PASS] Wine 15-node hot-reload write & readback verified");

        for (idx = 0; idx < WINE_N; idx = idx + 1) begin
            axi_run_sample(wine_f0[idx], wine_f1[idx], rd_val, st_val);
            if ((st_val & 32'h6) !== 32'h2 || rd_val !== wine_exp[idx]) begin
                $display("[FAIL] Wine[%0d]: status=0x%08X res=0x%08X exp=0x%08X", idx, st_val, rd_val, wine_exp[idx]);
                err_count = err_count + 1;
            end else begin
                wine_pass = wine_pass + 1;
            end
        end
        $display("Wine AXI Verification: %0d/%0d PASSED", wine_pass, WINE_N);

        $display("============================================================");
        if (err_count == 0 && iris_pass == IRIS_N && wine_pass == WINE_N) begin
            $display("tb_dtree_axi_ip: ALL TESTS PASSED (0 ERRORS)");
        end else begin
            $display("tb_dtree_axi_ip: FAILED WITH %0d ERRORS", err_count);
        end
        $display("============================================================");
        $finish;
    end

endmodule
