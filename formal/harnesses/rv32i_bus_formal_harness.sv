`timescale 1ns / 1ps

module rv32i_bus_formal_harness (
    input  logic        clk_i,
    input  logic        rst_ni,
    input  logic        m_req_i,
    input  logic [31:0] m_addr_i,
    input  logic        m_we_i,
    input  logic [31:0] m_wdata_i,
    input  logic [3:0]  m_be_i,
    input  logic        s0_ready_i, input logic [31:0] s0_rdata_i, input logic s0_error_i,
    input  logic        s1_ready_i, input logic [31:0] s1_rdata_i, input logic s1_error_i,
    input  logic        s2_ready_i, input logic [31:0] s2_rdata_i, input logic s2_error_i,
    input  logic        s3_ready_i, input logic [31:0] s3_rdata_i, input logic s3_error_i,
    input  logic        s4_ready_i, input logic [31:0] s4_rdata_i, input logic s4_error_i,
    input  logic        s5_ready_i, input logic [31:0] s5_rdata_i, input logic s5_error_i,
    output logic        m_ready_o,
    output logic [31:0] m_rdata_o,
    output logic        m_error_o,
    output int          prop_err_cnt_o
);

    logic s0_req, s1_req, s2_req, s3_req, s4_req, s5_req;

    bus_interconnect u_dut (
        .clk_i      (clk_i),
        .rst_ni     (rst_ni),
        .m_req_i    (m_req_i),
        .m_addr_i   (m_addr_i),
        .m_we_i     (m_we_i),
        .m_wdata_i  (m_wdata_i),
        .m_be_i     (m_be_i),
        .m_ready_o  (m_ready_o),
        .m_rdata_o  (m_rdata_o),
        .m_error_o  (m_error_o),
        .s0_req_o   (s0_req), .s0_addr_o(), .s0_we_o(), .s0_wdata_o(), .s0_be_o(),
        .s0_ready_i (s0_ready_i), .s0_rdata_i (s0_rdata_i), .s0_error_i (s0_error_i),
        .s1_req_o   (s1_req), .s1_addr_o(), .s1_we_o(), .s1_wdata_o(), .s1_be_o(),
        .s1_ready_i (s1_ready_i), .s1_rdata_i (s1_rdata_i), .s1_error_i (s1_error_i),
        .s2_req_o   (s2_req), .s2_addr_o(), .s2_we_o(), .s2_wdata_o(), .s2_be_o(),
        .s2_ready_i (s2_ready_i), .s2_rdata_i (s2_rdata_i), .s2_error_i (s2_error_i),
        .s3_req_o   (s3_req), .s3_addr_o(), .s3_we_o(), .s3_wdata_o(), .s3_be_o(),
        .s3_ready_i (s3_ready_i), .s3_rdata_i (s3_rdata_i), .s3_error_i (s3_error_i),
        .s4_req_o   (s4_req), .s4_addr_o(), .s4_we_o(), .s4_wdata_o(), .s4_be_o(),
        .s4_ready_i (s4_ready_i), .s4_rdata_i (s4_rdata_i), .s4_error_i (s4_error_i),
        .s5_req_o   (s5_req), .s5_addr_o(), .s5_we_o(), .s5_wdata_o(), .s5_be_o(),
        .s5_ready_i (s5_ready_i), .s5_rdata_i (s5_rdata_i), .s5_error_i (s5_error_i)
    );

    processor_properties u_props (
        .clk_i      (clk_i),
        .rst_ni     (rst_ni),
        .m_req_i    (m_req_i),
        .m_addr_i   (m_addr_i),
        .m_ready_o  (m_ready_o),
        .m_rdata_o  (m_rdata_o),
        .m_error_o  (m_error_o),
        .s0_req_o   (s0_req),
        .s1_req_o   (s1_req),
        .s2_req_o   (s2_req),
        .s3_req_o   (s3_req),
        .s4_req_o   (s4_req),
        .s5_req_o   (s5_req),
        .s5_rdata_i (s5_rdata_i),
        .err_cnt_o  (prop_err_cnt_o)
    );

endmodule
