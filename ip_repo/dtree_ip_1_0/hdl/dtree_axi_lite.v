`timescale 1ns / 1ps

module dtree_axi_lite #(
    parameter integer C_S_AXI_DATA_WIDTH = 32,
    parameter integer C_S_AXI_ADDR_WIDTH = 7
)(
    input  wire                              s_axi_aclk,
    input  wire                              s_axi_aresetn,

    input  wire [C_S_AXI_ADDR_WIDTH-1:0]     s_axi_awaddr,
    input  wire [2:0]                        s_axi_awprot,
    input  wire                              s_axi_awvalid,
    output wire                              s_axi_awready,

    input  wire [C_S_AXI_DATA_WIDTH-1:0]     s_axi_wdata,
    input  wire [(C_S_AXI_DATA_WIDTH/8)-1:0] s_axi_wstrb,
    input  wire                              s_axi_wvalid,
    output wire                              s_axi_wready,

    output reg  [1:0]                        s_axi_bresp,
    output reg                               s_axi_bvalid,
    input  wire                              s_axi_bready,

    input  wire [C_S_AXI_ADDR_WIDTH-1:0]     s_axi_araddr,
    input  wire [2:0]                        s_axi_arprot,
    input  wire                              s_axi_arvalid,
    output wire                              s_axi_arready,

    output reg  [C_S_AXI_DATA_WIDTH-1:0]     s_axi_rdata,
    output reg  [1:0]                        s_axi_rresp,
    output reg                               s_axi_rvalid,
    input  wire                              s_axi_rready,

    output wire [3:0]                        led_out,
    output wire                              irq
);

    localparam [31:0] IP_VERSION = 32'h4454_0084;

    localparam [4:0] REG_CTRL    = 5'd0;
    localparam [4:0] REG_STATUS  = 5'd1;
    localparam [4:0] REG_FEAT0   = 5'd2;
    localparam [4:0] REG_FEAT1   = 5'd3;
    localparam [4:0] REG_RESULT  = 5'd4;
    localparam [4:0] REG_VERSION = 5'd5;
    localparam [4:0] REG_NODE_LO = 5'd16;
    localparam [4:0] REG_NODE_HI = 5'd30;

    reg                           aw_captured;
    reg [C_S_AXI_ADDR_WIDTH-1:0]  awaddr_lat;
    reg                           w_captured;
    reg [31:0]                    wdata_lat;
    reg [3:0]                     wstrb_lat;

    assign s_axi_awready = (!aw_captured) && (!s_axi_bvalid);
    assign s_axi_wready  = (!w_captured)  && (!s_axi_bvalid);

    wire aw_hs = s_axi_awvalid && s_axi_awready;
    wire w_hs  = s_axi_wvalid  && s_axi_wready;

    wire write_fire = (aw_captured || aw_hs) && (w_captured || w_hs);
    wire [C_S_AXI_ADDR_WIDTH-1:0] wr_addr = aw_captured ? awaddr_lat : s_axi_awaddr;
    wire [31:0]                   wr_data = w_captured  ? wdata_lat  : s_axi_wdata;
    wire [3:0]                    wr_strb = w_captured  ? wstrb_lat  : s_axi_wstrb;
    wire [4:0]                    wr_widx = wr_addr[6:2];

    reg        irq_en_reg;
    reg        start_pulse_reg;
    reg        soft_rst_reg;
    reg        done_clr_reg;
    reg        err_clr_reg;
    reg [31:0] feat0_reg;
    reg [31:0] feat1_reg;

    wire        core_busy;
    wire        core_done;
    wire        core_err;
    wire [1:0]  core_err_code;
    wire [3:0]  core_class_out;
    wire [2:0]  core_steps_out;
    wire [3:0]  core_leaf_idx;
    wire [3:0]  core_cycles_out;
    wire [31:0] core_node_rdata;

    wire        node_wr_sel  = write_fire && (wr_widx >= REG_NODE_LO) && (wr_widx <= REG_NODE_HI);
    wire [3:0]  node_wr_addr = wr_widx - REG_NODE_LO;

    assign s_axi_arready = !s_axi_rvalid;
    wire        ar_hs   = s_axi_arvalid && s_axi_arready;
    wire [4:0]  rd_widx = s_axi_araddr[6:2];
    wire [3:0]  node_rd_addr = (rd_widx >= REG_NODE_LO && rd_widx <= REG_NODE_HI)
                               ? (rd_widx - REG_NODE_LO) : 4'd0;

    always @(posedge s_axi_aclk) begin
        if (!s_axi_aresetn) begin
            aw_captured     <= 1'b0;
            awaddr_lat      <= {C_S_AXI_ADDR_WIDTH{1'b0}};
            w_captured      <= 1'b0;
            wdata_lat       <= 32'd0;
            wstrb_lat       <= 4'd0;
            s_axi_bvalid    <= 1'b0;
            s_axi_bresp     <= 2'b00;
            irq_en_reg      <= 1'b0;
            start_pulse_reg <= 1'b0;
            soft_rst_reg    <= 1'b0;
            done_clr_reg    <= 1'b0;
            err_clr_reg     <= 1'b0;
            feat0_reg       <= 32'd0;
            feat1_reg       <= 32'd0;
        end else begin

            start_pulse_reg <= 1'b0;
            soft_rst_reg    <= 1'b0;
            done_clr_reg    <= 1'b0;
            err_clr_reg     <= 1'b0;

            if (s_axi_bvalid && s_axi_bready) begin
                s_axi_bvalid <= 1'b0;
            end

            if (write_fire) begin
                aw_captured  <= 1'b0;
                w_captured   <= 1'b0;
                s_axi_bvalid <= 1'b1;
                s_axi_bresp  <= 2'b00;

                case (wr_widx)
                    REG_CTRL: begin
                        if (wr_strb[0]) begin
                            start_pulse_reg <= wr_data[0];
                            soft_rst_reg    <= wr_data[1];
                            irq_en_reg      <= wr_data[2];
                        end
                    end
                    REG_STATUS: begin
                        if (wr_strb[0]) begin
                            done_clr_reg <= wr_data[1];
                            err_clr_reg  <= wr_data[2];
                        end
                    end
                    REG_FEAT0: begin
                        if (!core_busy) begin
                            if (wr_strb[0]) feat0_reg[7:0]   <= wr_data[7:0];
                            if (wr_strb[1]) feat0_reg[15:8]  <= wr_data[15:8];
                            if (wr_strb[2]) feat0_reg[23:16] <= wr_data[23:16];
                            if (wr_strb[3]) feat0_reg[31:24] <= wr_data[31:24];
                        end
                    end
                    REG_FEAT1: begin
                        if (!core_busy) begin
                            if (wr_strb[0]) feat1_reg[7:0]   <= wr_data[7:0];
                            if (wr_strb[1]) feat1_reg[15:8]  <= wr_data[15:8];
                            if (wr_strb[2]) feat1_reg[23:16] <= wr_data[23:16];
                            if (wr_strb[3]) feat1_reg[31:24] <= wr_data[31:24];
                        end
                    end
                    default: begin

                    end
                endcase
            end else begin
                if (aw_hs) begin
                    aw_captured <= 1'b1;
                    awaddr_lat  <= s_axi_awaddr;
                end
                if (w_hs) begin
                    w_captured <= 1'b1;
                    wdata_lat  <= s_axi_wdata;
                    wstrb_lat  <= s_axi_wstrb;
                end
            end
        end
    end

    always @(posedge s_axi_aclk) begin
        if (!s_axi_aresetn) begin
            s_axi_rvalid <= 1'b0;
            s_axi_rresp  <= 2'b00;
            s_axi_rdata  <= 32'd0;
        end else begin
            if (ar_hs) begin
                s_axi_rvalid <= 1'b1;
                s_axi_rresp  <= 2'b00;
                if (rd_widx >= REG_NODE_LO && rd_widx <= REG_NODE_HI) begin
                    s_axi_rdata <= core_node_rdata;
                end else begin
                    case (rd_widx)
                        REG_CTRL:    s_axi_rdata <= {29'd0, irq_en_reg, 2'b00};
                        REG_STATUS:  s_axi_rdata <= {27'd0,
                                                     (start_pulse_reg ? 2'b00 : core_err_code),
                                                     (core_err  & ~start_pulse_reg),
                                                     (core_done & ~start_pulse_reg),
                                                     (core_busy | start_pulse_reg)};
                        REG_FEAT0:   s_axi_rdata <= feat0_reg;
                        REG_FEAT1:   s_axi_rdata <= feat1_reg;
                        REG_RESULT:  s_axi_rdata <= {12'd0, core_cycles_out, 4'd0, core_leaf_idx, 1'b0, core_steps_out, core_class_out};
                        REG_VERSION: s_axi_rdata <= IP_VERSION;
                        default:     s_axi_rdata <= 32'd0;
                    endcase
                end
            end else if (s_axi_rvalid && s_axi_rready) begin
                s_axi_rvalid <= 1'b0;
            end
        end
    end

    dtree_core u_core (
        .clk         (s_axi_aclk),
        .rst_n       (s_axi_aresetn),
        .start_pulse (start_pulse_reg),
        .soft_rst    (soft_rst_reg),
        .irq_en      (irq_en_reg),
        .done_clr    (done_clr_reg),
        .err_clr     (err_clr_reg),
        .feat_0      (feat0_reg),
        .feat_1      (feat1_reg),
        .node_we     (node_wr_sel),
        .node_waddr  (node_wr_addr),
        .node_wdata  (wr_data),
        .node_wstrb  (wr_strb),
        .node_raddr  (node_rd_addr),
        .node_rdata  (core_node_rdata),
        .busy        (core_busy),
        .done        (core_done),
        .err         (core_err),
        .err_code    (core_err_code),
        .class_out   (core_class_out),
        .steps_out   (core_steps_out),
        .leaf_idx    (core_leaf_idx),
        .cycles_out  (core_cycles_out),
        .led_out     (led_out),
        .irq         (irq)
    );

endmodule
