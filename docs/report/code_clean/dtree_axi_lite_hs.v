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
