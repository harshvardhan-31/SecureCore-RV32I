// ============================================================================
// File: ascon_kat_vectors.svh
// Project: SecureCore-RV32I (Day 14 — NIST SP 800-232 KAT Vectors)
//
// Authoritative Primary Source:
//   Organization : Ascon Reference C Implementation (NIST SP 800-232)
//   Repository   : https://github.com/ascon/ascon-c
//   File         : crypto_aead/asconaead128/LWC_AEAD_KAT_128_128.txt
//   Algorithm    : Ascon-AEAD128 (NIST SP 800-232, August 2025)
//   Note         : Independent expected values; NOT generated from the DUT.
//
// Byte/Word Ordering Convention (NIST SP 800-232 Little-Endian):
//   In a byte stream B[0], B[1], ..., B[n-1], byte B[i] maps to [i*8 +: 8]
//   of a packed byte vector (byte 0 at [7:0], byte 7 at [63:56], etc.).
// ============================================================================

`ifndef ASCON_KAT_VECTORS_SVH
`define ASCON_KAT_VECTORS_SVH

function automatic logic [127:0] pack_16b_le(input logic [7:0] b0,  input logic [7:0] b1,
                                             input logic [7:0] b2,  input logic [7:0] b3,
                                             input logic [7:0] b4,  input logic [7:0] b5,
                                             input logic [7:0] b6,  input logic [7:0] b7,
                                             input logic [7:0] b8,  input logic [7:0] b9,
                                             input logic [7:0] b10, input logic [7:0] b11,
                                             input logic [7:0] b12, input logic [7:0] b13,
                                             input logic [7:0] b14, input logic [7:0] b15);
    return {b15, b14, b13, b12, b11, b10, b9, b8,
            b7,  b6,  b5,  b4,  b3,  b2,  b1, b0};
endfunction

// Standard NIST KAT Key = 000102030405060708090A0B0C0D0E0F
localparam logic [127:0] NIST_KAT_KEY   = 128'h0F0E0D0C0B0A0908_0706050403020100;
// Standard NIST KAT Nonce = 101112131415161718191A1B1C1D1E1F
localparam logic [127:0] NIST_KAT_NONCE = 128'h1F1E1D1C1B1A1918_1716151413121110;

task automatic load_official_kat(
    input  int            idx,
    output int            count_id,
    output string         label,
    output logic [127:0]  key,
    output logic [127:0]  nonce,
    output int            ad_len,
    output logic [1023:0] ad_bytes,
    output int            pt_len,
    output logic [1023:0] pt_bytes,
    output logic [1023:0] ct_bytes,
    output logic [127:0]  tag
);
    int i;
    key      = NIST_KAT_KEY;
    nonce    = NIST_KAT_NONCE;
    ad_bytes = 1024'h0;
    pt_bytes = 1024'h0;
    ct_bytes = 1024'h0;
    for (i = 0; i < 32; i = i + 1) begin
        ad_bytes[i*8 +: 8] = 8'h30 + i[7:0];
        pt_bytes[i*8 +: 8] = 8'h20 + i[7:0];
    end

    case (idx)
        // Count=1: AD=0B, PT=0B
        0: begin
            count_id = 1; label = "NIST-KAT #1 (AD=0B, PT=0B)";
            ad_len = 0; pt_len = 0;
            tag = pack_16b_le(8'h4F,8'h9C,8'h27,8'h82,8'h11,8'hBE,8'hC9,8'h31,
                              8'h6B,8'hF6,8'h8F,8'h46,8'hEE,8'h8B,8'h2E,8'hC6);
        end
        // Count=2: AD=1B, PT=0B
        1: begin
            count_id = 2; label = "NIST-KAT #2 (AD=1B, PT=0B)";
            ad_len = 1; pt_len = 0;
            tag = pack_16b_le(8'hCC,8'hCB,8'h67,8'h4F,8'hE1,8'h8A,8'h09,8'hA2,
                              8'h85,8'hD6,8'hAB,8'h11,8'hB3,8'h56,8'h75,8'hC0);
        end
        // Count=16: AD=15B, PT=0B
        2: begin
            count_id = 16; label = "NIST-KAT #16 (AD=15B, PT=0B)";
            ad_len = 15; pt_len = 0;
            tag = pack_16b_le(8'h75,8'h91,8'h02,8'hA6,8'h95,8'h38,8'h61,8'h62,
                              8'h7A,8'hAE,8'h18,8'h36,8'hD0,8'h03,8'hA2,8'h94);
        end
        // Count=17: AD=16B, PT=0B
        3: begin
            count_id = 17; label = "NIST-KAT #17 (AD=16B, PT=0B)";
            ad_len = 16; pt_len = 0;
            tag = pack_16b_le(8'hE4,8'h23,8'h0C,8'hDB,8'h83,8'h30,8'hEE,8'h9D,
                              8'hC0,8'hCF,8'hD7,8'hC7,8'hB3,8'h46,8'hE6,8'hDC);
        end
        // Count=18: AD=17B, PT=0B
        4: begin
            count_id = 18; label = "NIST-KAT #18 (AD=17B, PT=0B)";
            ad_len = 17; pt_len = 0;
            tag = pack_16b_le(8'hBD,8'h88,8'h51,8'hCD,8'h3A,8'hF9,8'h84,8'h78,
                              8'h44,8'h83,8'h9A,8'h79,8'h1D,8'hD7,8'h0E,8'h8C);
        end
        // Count=33: AD=32B, PT=0B
        5: begin
            count_id = 33; label = "NIST-KAT #33 (AD=32B, PT=0B)";
            ad_len = 32; pt_len = 0;
            tag = pack_16b_le(8'hEF,8'hC3,8'hE7,8'h8B,8'h02,8'hAD,8'h9A,8'h80,
                              8'hA6,8'hF0,8'h54,8'h8C,8'h5B,8'h0B,8'hB5,8'hBA);
        end
        // Count=34: AD=0B, PT=1B
        6: begin
            count_id = 34; label = "NIST-KAT #34 (AD=0B, PT=1B)";
            ad_len = 0; pt_len = 1;
            ct_bytes[0*8 +: 8] = 8'hE8;
            tag = pack_16b_le(8'hDD,8'h57,8'h6A,8'hBA,8'h1C,8'hD3,8'hE6,8'hFC,
                              8'h70,8'h4D,8'hE0,8'h2A,8'hED,8'hB7,8'h95,8'h88);
        end
        // Count=232: AD=0B, PT=7B
        7: begin
            count_id = 232; label = "NIST-KAT #232 (AD=0B, PT=7B)";
            ad_len = 0; pt_len = 7;
            ct_bytes[0*8 +: 8]=8'hE8; ct_bytes[1*8 +: 8]=8'hC3; ct_bytes[2*8 +: 8]=8'hDE; ct_bytes[3*8 +: 8]=8'hEE;
            ct_bytes[4*8 +: 8]=8'h24; ct_bytes[5*8 +: 8]=8'h6C; ct_bytes[6*8 +: 8]=8'hC5;
            tag = pack_16b_le(8'h65,8'h3B,8'h4F,8'h72,8'hD2,8'h45,8'h6E,8'hE9,
                              8'hDB,8'hDA,8'h05,8'h76,8'h77,8'hA3,8'hF8,8'h7A);
        end
        // Count=496: AD=0B, PT=15B
        8: begin
            count_id = 496; label = "NIST-KAT #496 (AD=0B, PT=15B)";
            ad_len = 0; pt_len = 15;
            ct_bytes[0*8+:8]=8'hE8;  ct_bytes[1*8+:8]=8'hC3;  ct_bytes[2*8+:8]=8'hDE;  ct_bytes[3*8+:8]=8'hEE;
            ct_bytes[4*8+:8]=8'h24;  ct_bytes[5*8+:8]=8'h6C;  ct_bytes[6*8+:8]=8'hC5;  ct_bytes[7*8+:8]=8'hEA;
            ct_bytes[8*8+:8]=8'hE3;  ct_bytes[9*8+:8]=8'hE8;  ct_bytes[10*8+:8]=8'h72; ct_bytes[11*8+:8]=8'h31;
            ct_bytes[12*8+:8]=8'h38; ct_bytes[13*8+:8]=8'h97; ct_bytes[14*8+:8]=8'hA2;
            tag = pack_16b_le(8'h83,8'hAE,8'hCC,8'h1D,8'hA0,8'h83,8'h4A,8'h52,
                              8'h94,8'h0E,8'hC4,8'hBF,8'hCD,8'hDB,8'h64,8'h04);
        end
        // Count=529: AD=0B, PT=16B
        9: begin
            count_id = 529; label = "NIST-KAT #529 (AD=0B, PT=16B)";
            ad_len = 0; pt_len = 16;
            ct_bytes[0*8+:8]=8'hE8;  ct_bytes[1*8+:8]=8'hC3;  ct_bytes[2*8+:8]=8'hDE;  ct_bytes[3*8+:8]=8'hEE;
            ct_bytes[4*8+:8]=8'h24;  ct_bytes[5*8+:8]=8'h6C;  ct_bytes[6*8+:8]=8'hC5;  ct_bytes[7*8+:8]=8'hEA;
            ct_bytes[8*8+:8]=8'hE3;  ct_bytes[9*8+:8]=8'hE8;  ct_bytes[10*8+:8]=8'h72; ct_bytes[11*8+:8]=8'h31;
            ct_bytes[12*8+:8]=8'h38; ct_bytes[13*8+:8]=8'h97; ct_bytes[14*8+:8]=8'hA2; ct_bytes[15*8+:8]=8'hBB;
            tag = pack_16b_le(8'h9E,8'hAA,8'h91,8'h5C,8'h9D,8'hD3,8'h24,8'h5D,
                              8'h77,8'h04,8'h8F,8'h24,8'hD4,8'h6D,8'h27,8'hA7);
        end
        // Count=545: AD=16B, PT=16B
        10: begin
            count_id = 545; label = "NIST-KAT #545 (AD=16B, PT=16B)";
            ad_len = 16; pt_len = 16;
            ct_bytes[0*8+:8]=8'h63;  ct_bytes[1*8+:8]=8'h73;  ct_bytes[2*8+:8]=8'hEB;  ct_bytes[3*8+:8]=8'hB2;
            ct_bytes[4*8+:8]=8'h8B;  ct_bytes[5*8+:8]=8'hE9;  ct_bytes[6*8+:8]=8'h7C;  ct_bytes[7*8+:8]=8'h9B;
            ct_bytes[8*8+:8]=8'hAC;  ct_bytes[9*8+:8]=8'h09;  ct_bytes[10*8+:8]=8'h0C; ct_bytes[11*8+:8]=8'hF3;
            ct_bytes[12*8+:8]=8'h99; ct_bytes[13*8+:8]=8'hC1; ct_bytes[14*8+:8]=8'h3E; ct_bytes[15*8+:8]=8'hF1;
            tag = pack_16b_le(8'h3A,8'hBF,8'hC0,8'hD2,8'h09,8'hE8,8'hF4,8'h84,
                              8'h4C,8'h90,8'h81,8'h4D,8'h13,8'hF3,8'h2C,8'h59);
        end
        // Count=562: AD=0B, PT=17B
        11: begin
            count_id = 562; label = "NIST-KAT #562 (AD=0B, PT=17B)";
            ad_len = 0; pt_len = 17;
            ct_bytes[0*8+:8]=8'hE8;  ct_bytes[1*8+:8]=8'hC3;  ct_bytes[2*8+:8]=8'hDE;  ct_bytes[3*8+:8]=8'hEE;
            ct_bytes[4*8+:8]=8'h24;  ct_bytes[5*8+:8]=8'h6C;  ct_bytes[6*8+:8]=8'hC5;  ct_bytes[7*8+:8]=8'hEA;
            ct_bytes[8*8+:8]=8'hE3;  ct_bytes[9*8+:8]=8'hE8;  ct_bytes[10*8+:8]=8'h72; ct_bytes[11*8+:8]=8'h31;
            ct_bytes[12*8+:8]=8'h38; ct_bytes[13*8+:8]=8'h97; ct_bytes[14*8+:8]=8'hA2; ct_bytes[15*8+:8]=8'hBB;
            ct_bytes[16*8+:8]=8'h60;
            tag = pack_16b_le(8'h30,8'h10,8'h02,8'h53,8'h9D,8'h45,8'h62,8'h75,
                              8'hDD,8'h0B,8'h0C,8'hEA,8'hB3,8'hB2,8'h38,8'h44);
        end
        // Count=1024: AD=0B, PT=31B
        12: begin
            count_id = 1024; label = "NIST-KAT #1024 (AD=0B, PT=31B)";
            ad_len = 0; pt_len = 31;
            ct_bytes[0*8+:8]=8'hE8;  ct_bytes[1*8+:8]=8'hC3;  ct_bytes[2*8+:8]=8'hDE;  ct_bytes[3*8+:8]=8'hEE;
            ct_bytes[4*8+:8]=8'h24;  ct_bytes[5*8+:8]=8'h6C;  ct_bytes[6*8+:8]=8'hC5;  ct_bytes[7*8+:8]=8'hEA;
            ct_bytes[8*8+:8]=8'hE3;  ct_bytes[9*8+:8]=8'hE8;  ct_bytes[10*8+:8]=8'h72; ct_bytes[11*8+:8]=8'h31;
            ct_bytes[12*8+:8]=8'h38; ct_bytes[13*8+:8]=8'h97; ct_bytes[14*8+:8]=8'hA2; ct_bytes[15*8+:8]=8'hBB;
            ct_bytes[16*8+:8]=8'h60; ct_bytes[17*8+:8]=8'h89; ct_bytes[18*8+:8]=8'hAA; ct_bytes[19*8+:8]=8'h3E;
            ct_bytes[20*8+:8]=8'h15; ct_bytes[21*8+:8]=8'hE8; ct_bytes[22*8+:8]=8'h03; ct_bytes[23*8+:8]=8'h07;
            ct_bytes[24*8+:8]=8'h97; ct_bytes[25*8+:8]=8'h0F; ct_bytes[26*8+:8]=8'h2D; ct_bytes[27*8+:8]=8'h1F;
            ct_bytes[28*8+:8]=8'h00; ct_bytes[29*8+:8]=8'h66; ct_bytes[30*8+:8]=8'h54;
            tag = pack_16b_le(8'h60,8'h9F,8'h5B,8'h9C,8'h99,8'h6A,8'h22,8'h39,
                              8'h62,8'hF5,8'hB7,8'h02,8'hDD,8'h53,8'hC2,8'hEB);
        end
        // Count=1057: AD=0B, PT=32B
        13: begin
            count_id = 1057; label = "NIST-KAT #1057 (AD=0B, PT=32B)";
            ad_len = 0; pt_len = 32;
            ct_bytes[0*8+:8]=8'hE8;  ct_bytes[1*8+:8]=8'hC3;  ct_bytes[2*8+:8]=8'hDE;  ct_bytes[3*8+:8]=8'hEE;
            ct_bytes[4*8+:8]=8'h24;  ct_bytes[5*8+:8]=8'h6C;  ct_bytes[6*8+:8]=8'hC5;  ct_bytes[7*8+:8]=8'hEA;
            ct_bytes[8*8+:8]=8'hE3;  ct_bytes[9*8+:8]=8'hE8;  ct_bytes[10*8+:8]=8'h72; ct_bytes[11*8+:8]=8'h31;
            ct_bytes[12*8+:8]=8'h38; ct_bytes[13*8+:8]=8'h97; ct_bytes[14*8+:8]=8'hA2; ct_bytes[15*8+:8]=8'hBB;
            ct_bytes[16*8+:8]=8'h60; ct_bytes[17*8+:8]=8'h89; ct_bytes[18*8+:8]=8'hAA; ct_bytes[19*8+:8]=8'h3E;
            ct_bytes[20*8+:8]=8'h15; ct_bytes[21*8+:8]=8'hE8; ct_bytes[22*8+:8]=8'h03; ct_bytes[23*8+:8]=8'h07;
            ct_bytes[24*8+:8]=8'h97; ct_bytes[25*8+:8]=8'h0F; ct_bytes[26*8+:8]=8'h2D; ct_bytes[27*8+:8]=8'h1F;
            ct_bytes[28*8+:8]=8'h00; ct_bytes[29*8+:8]=8'h66; ct_bytes[30*8+:8]=8'h54; ct_bytes[31*8+:8]=8'hC2;
            tag = pack_16b_le(8'hAA,8'hA5,8'hFA,8'h17,8'h2C,8'hB9,8'hF0,8'h7D,
                              8'h07,8'h46,8'h3C,8'hEF,8'hC7,8'h44,8'h0B,8'hC1);
        end
        // Count=1089: AD=32B, PT=32B
        default: begin
            count_id = 1089; label = "NIST-KAT #1089 (AD=32B, PT=32B)";
            ad_len = 32; pt_len = 32;
            ct_bytes[0*8+:8]=8'hCB;  ct_bytes[1*8+:8]=8'h34;  ct_bytes[2*8+:8]=8'hD0;  ct_bytes[3*8+:8]=8'h46;
            ct_bytes[4*8+:8]=8'h60;  ct_bytes[5*8+:8]=8'hA6;  ct_bytes[6*8+:8]=8'h6D;  ct_bytes[7*8+:8]=8'hBF;
            ct_bytes[8*8+:8]=8'hBE;  ct_bytes[9*8+:8]=8'h9C;  ct_bytes[10*8+:8]=8'h85; ct_bytes[11*8+:8]=8'h66;
            ct_bytes[12*8+:8]=8'h01; ct_bytes[13*8+:8]=8'hF5; ct_bytes[14*8+:8]=8'hB8; ct_bytes[15*8+:8]=8'hAA;
            ct_bytes[16*8+:8]=8'h51; ct_bytes[17*8+:8]=8'hA4; ct_bytes[18*8+:8]=8'h99; ct_bytes[19*8+:8]=8'hB5;
            ct_bytes[20*8+:8]=8'h5A; ct_bytes[21*8+:8]=8'hC8; ct_bytes[22*8+:8]=8'hF7; ct_bytes[23*8+:8]=8'hFB;
            ct_bytes[24*8+:8]=8'hEF; ct_bytes[25*8+:8]=8'hBC; ct_bytes[26*8+:8]=8'h33; ct_bytes[27*8+:8]=8'h1A;
            ct_bytes[28*8+:8]=8'h61; ct_bytes[29*8+:8]=8'h3E; ct_bytes[30*8+:8]=8'hE9; ct_bytes[31*8+:8]=8'hCD;
            tag = pack_16b_le(8'hFD,8'h19,8'h17,8'h50,8'hA4,8'h7F,8'h21,8'h1C,
                              8'h0A,8'h15,8'hED,8'h28,8'h17,8'h3D,8'h7C,8'hAA);
        end
    endcase
endtask

`endif
