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
