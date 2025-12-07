module md5_core (
  input  logic         clk     ,
  input  logic         rst_n   ,
  // Input block (512-bit). Little-endian 32-bit words:
  // block_in[31:0]   = M0, block_in[63:32] = M1, ... block_in[511:480] = M15
  input  logic [511:0] block_in,
  input  logic         start   , // pulse high one cycle to start processing the block
  output logic         ready   , // core ready to accept new block
  output logic [127:0] digest  , // final digest as {A,B,C,D} little-endian words
  output logic         valid     // digest valid (one-cycle)
);
  // MD5 initial state (little-endian words)
  localparam logic [31:0] IV_A = 32'h67452301;
  localparam logic [31:0] IV_B = 32'hefcdab89;
  localparam logic [31:0] IV_C = 32'h98badcfe;
  localparam logic [31:0] IV_D = 32'h10325476;

  // Rotation amounts s[i]
  localparam logic [4:0] S[0:63] = '{
    7,
    12,
    17,
    22,
    7,
    12,
    17,
    22,
    7,
    12,
    17,
    22,
    7,
    12,
    17,
    22,  // 0..15
    5,
    9,
    14,
    20,
    5,
    9,
    14,
    20,
    5,
    9,
    14,
    20,
    5,
    9,
    14,
    20,  // 16..31
    4,
    11,
    16,
    23,
    4,
    11,
    16,
    23,
    4,
    11,
    16,
    23,
    4,
    11,
    16,
    23,  // 32..47
    6,
    10,
    15,
    21,
    6,
    10,
    15,
    21,
    6,
    10,
    15,
    21,
    6,
    10,
    15,
    21  // 48..63
  };
// T constants (integer part of 4294967296 * abs(sin(i+1))) precomputed
  localparam logic [31:0] T[0:63] = '{
    32'hd76aa478,
    32'he8c7b756,
    32'h242070db,
    32'hc1bdceee,
    32'hf57c0faf,
    32'h4787c62a,
    32'ha8304613,
    32'hfd469501,
    32'h698098d8,
    32'h8b44f7af,
    32'hffff5bb1,
    32'h895cd7be,
    32'h6b901122,
    32'hfd987193,
    32'ha679438e,
    32'h49b40821,
    32'hf61e2562,
    32'hc040b340,
    32'h265e5a51,
    32'he9b6c7aa,
    32'hd62f105d,
    32'h02441453,
    32'hd8a1e681,
    32'he7d3fbc8,
    32'h21e1cde6,
    32'hc33707d6,
    32'hf4d50d87,
    32'h455a14ed,
    32'ha9e3e905,
    32'hfcefa3f8,
    32'h676f02d9,
    32'h8d2a4c8a,
    32'hfffa3942,
    32'h8771f681,
    32'h6d9d6122,
    32'hfde5380c,
    32'ha4beea44,
    32'h4bdecfa9,
    32'hf6bb4b60,
    32'hbebfbc70,
    32'h289b7ec6,
    32'heaa127fa,
    32'hd4ef3085,
    32'h04881d05,
    32'hd9d4d039,
    32'he6db99e5,
    32'h1fa27cf8,
    32'hc4ac5665,
    32'hf4292244,
    32'h432aff97,
    32'hab9423a7,
    32'hfc93a039,
    32'h655b59c3,
    32'h8f0ccc92,
    32'hffeff47d,
    32'h85845dd1,
    32'h6fa87e4f,
    32'hfe2ce6e0,
    32'ha3014314,
    32'h4e0811a1,
    32'hf7537e82,
    32'hbd3af235,
    32'h2ad7d2bb,
    32'heb86d391
  };
  // State for Stage 1 (Round 1: steps 0..15)
  logic [31:0] A_s1, B_s1, C_s1, D_s1;

// State for Stage 2 (Round 2: steps 16..31)
  logic [31:0] A_s2, B_s2, C_s2, D_s2;

// State for Stage 3 (Round 3: steps 32..47)
  logic [31:0] A_s3, B_s3, C_s3, D_s3;

// State for Stage 4 (Round 4: steps 48..63)
  logic [31:0] A_s4, B_s4, C_s4, D_s4;
  logic [31:0] A_final, B_final, C_final, D_final;
  logic [31:0] M_reg_s1[15:0];
  logic [31:0] M_reg_s2[15:0];
  logic [31:0] M_reg_s3[15:0];
  logic [31:0] M_reg_s4[15:0];



  logic [3:0] processing    ;
  logic [3:0] counter_stage1,counter_stage2,counter_stage3,counter_stage4;

  logic [31:0] F_stage1,F_stage2,F_stage3,F_stage4;


  assign F_stage1 = (B_s1&C_s1)|(~B_s1&D_s1);
  assign F_stage2 = (D_s2 & B_s2) | (~D_s2 & C_s2); // G
  assign F_stage3 = B_s3 ^ C_s3 ^ D_s3;            // H
  assign F_stage4 = C_s4 ^ (B_s4 | ~D_s4);         // I
  assign ready    = !processing[0];

  function automatic logic [31:0] rol32(input logic [31:0] x, input logic[4:0] sh);
    rol32 = (x << sh) | (x >> (32 - sh));
  endfunction

  function automatic logic [31:0] compute_temp(
      input logic [5:0] counter,
      input logic [31:0] F,
      input logic [31:0] A,
      input logic [31:0] M [15:0]
    );
    compute_temp = F + A + M[counter[3:0]] + T[counter]; // mod 2^32 automatically
  endfunction


  always_ff @(posedge clk) begin
    valid <= 0;
    if (!rst_n) begin
      processing     <= 0;
      counter_stage1 <= 0;
      counter_stage2 <= 0;
      counter_stage3 <= 0;
      counter_stage4 <= 0;
    end else begin
      if (start) begin
        processing[0] <= 1'b1;
        // Split 512-bit block into 16 words
        M_reg_s1[0]   <= block_in[31:0];
        M_reg_s1[1]   <= block_in[63:32];
        M_reg_s1[2]   <= block_in[95:64];
        M_reg_s1[3]   <= block_in[127:96];
        M_reg_s1[4]   <= block_in[159:128];
        M_reg_s1[5]   <= block_in[191:160];
        M_reg_s1[6]   <= block_in[223:192];
        M_reg_s1[7]   <= block_in[255:224];
        M_reg_s1[8]   <= block_in[287:256];
        M_reg_s1[9]   <= block_in[319:288];
        M_reg_s1[10]  <= block_in[351:320];
        M_reg_s1[11]  <= block_in[383:352];
        M_reg_s1[12]  <= block_in[415:384];
        M_reg_s1[13]  <= block_in[447:416];
        M_reg_s1[14]  <= block_in[479:448];
        M_reg_s1[15]  <= block_in[511:480];
        A_s1          <= IV_A;
        B_s1          <= IV_B;
        C_s1          <= IV_C;
        D_s1          <= IV_D;
      end
      if (processing[0]) begin
        begin
          A_s1 <= D_s1;
          D_s1 <= C_s1;
          C_s1 <= B_s1;
          B_s1 <= B_s1 + rol32(compute_temp({2'b0,counter_stage1},F_stage1,A_s1,M_reg_s1),S[{2'b0,counter_stage1}]);
        end
        if((&counter_stage1)) //stage end
          begin
            processing[1] <= processing[0];
            processing[0] <= 0;
            A_s2          <= D_s1;
            D_s2          <= C_s1;
            C_s2          <= B_s1;
            B_s2          <= B_s1 + rol32(compute_temp({2'b0,counter_stage1},F_stage1,A_s1,M_reg_s1),S[{2'b0,counter_stage1}]);
            //pre shuffled values
            M_reg_s2[0]   <= M_reg_s1[1];  M_reg_s2[1]  <= M_reg_s1[6];  M_reg_s2[2]  <= M_reg_s1[11]; M_reg_s2[3]  <= M_reg_s1[0];
            M_reg_s2[4]   <= M_reg_s1[5];  M_reg_s2[5]  <= M_reg_s1[10]; M_reg_s2[6]  <= M_reg_s1[15]; M_reg_s2[7]  <= M_reg_s1[4];
            M_reg_s2[8]   <= M_reg_s1[9];  M_reg_s2[9]  <= M_reg_s1[14]; M_reg_s2[10] <= M_reg_s1[3];  M_reg_s2[11] <= M_reg_s1[8];
            M_reg_s2[12]  <= M_reg_s1[13]; M_reg_s2[13] <= M_reg_s1[2];  M_reg_s2[14] <= M_reg_s1[7];  M_reg_s2[15] <= M_reg_s1[12];
          end
        counter_stage1 <= counter_stage1 + 1;
      end
      if (processing[1]) begin
        begin
          A_s2 <= D_s2;
          D_s2 <= C_s2;
          C_s2 <= B_s2;
          B_s2 <= B_s2 + rol32(compute_temp({2'b01,counter_stage2},F_stage2,A_s2,M_reg_s2),S[{2'b01,counter_stage2}]);
        end
        if((&counter_stage2)) //stage end
          begin
            processing[2] <= processing[1];
            processing[1] <= 0;
            A_s3          <= D_s2;
            D_s3          <= C_s2;
            C_s3          <= B_s2;
            B_s3          <= B_s2 + rol32(compute_temp({2'b01,counter_stage2},F_stage2,A_s2,M_reg_s2),S[{2'b01,counter_stage2}]);
            M_reg_s3[0]   <= M_reg_s2[ 4];
            M_reg_s3[1]   <= M_reg_s2[11];
            M_reg_s3[2]   <= M_reg_s2[ 2];
            M_reg_s3[3]   <= M_reg_s2[ 9];
            M_reg_s3[4]   <= M_reg_s2[ 0];
            M_reg_s3[5]   <= M_reg_s2[ 7];
            M_reg_s3[6]   <= M_reg_s2[14];
            M_reg_s3[7]   <= M_reg_s2[ 5];
            M_reg_s3[8]   <= M_reg_s2[12];
            M_reg_s3[9]   <= M_reg_s2[ 3];
            M_reg_s3[10]  <= M_reg_s2[10];
            M_reg_s3[11]  <= M_reg_s2[ 1];
            M_reg_s3[12]  <= M_reg_s2[ 8];
            M_reg_s3[13]  <= M_reg_s2[15];
            M_reg_s3[14]  <= M_reg_s2[ 6];
            M_reg_s3[15]  <= M_reg_s2[13];
          end
        counter_stage2 <= counter_stage2 + 1;
      end
      if (processing[2]) begin
        begin
          A_s3 <= D_s3;
          D_s3 <= C_s3;
          C_s3 <= B_s3;
          B_s3 <= B_s3 + rol32(compute_temp({2'b10,counter_stage3},F_stage3,A_s3,M_reg_s3),S[{2'b10,counter_stage3}]);
        end
        if((&counter_stage3)) //stage end
          begin
            processing[3] <= processing[2];
            processing[2] <= 0;
            A_s4          <= D_s3;
            D_s4          <= C_s3;
            C_s4          <= B_s3;
            B_s4          <= B_s3 + rol32(compute_temp({2'b10,counter_stage3},F_stage3,A_s3,M_reg_s3),S[{2'b10,counter_stage3}]);
            M_reg_s4[0]   <= M_reg_s3[ 9];
            M_reg_s4[1]   <= M_reg_s3[ 6];
            M_reg_s4[2]   <= M_reg_s3[ 3];
            M_reg_s4[3]   <= M_reg_s3[ 0];
            M_reg_s4[4]   <= M_reg_s3[13];
            M_reg_s4[5]   <= M_reg_s3[10];
            M_reg_s4[6]   <= M_reg_s3[ 7];
            M_reg_s4[7]   <= M_reg_s3[ 4];
            M_reg_s4[8]   <= M_reg_s3[ 1];
            M_reg_s4[9]   <= M_reg_s3[14];
            M_reg_s4[10]  <= M_reg_s3[11];
            M_reg_s4[11]  <= M_reg_s3[ 8];
            M_reg_s4[12]  <= M_reg_s3[ 5];
            M_reg_s4[13]  <= M_reg_s3[ 2];
            M_reg_s4[14]  <= M_reg_s3[15];
            M_reg_s4[15]  <= M_reg_s3[12];
          end
        counter_stage3 <= counter_stage3 + 1;

      end
      if (processing[3]) begin
        begin
          A_s4 <= D_s4;
          D_s4 <= C_s4;
          C_s4 <= B_s4;
          B_s4 <= B_s4 + rol32(compute_temp({2'b11,counter_stage4},F_stage4,A_s4,M_reg_s4),S[{2'b11,counter_stage4}]);
        end
        if((&counter_stage4)) //stage end
          begin
            valid         <= 1;
            A_final       <= D_s4 + IV_A;
            B_final       <= B_s4 + rol32(compute_temp({2'b11,counter_stage4},F_stage4,A_s4,M_reg_s4),S[{2'b11,counter_stage4}]) + IV_B;
            C_final       <= B_s4 + IV_C;
            D_final       <= C_s4 + IV_D;
            processing[3] <= 0;
          end
        counter_stage4 <= counter_stage4 + 1;
      end
    end

  end
  // Byte-swap each word to big-endian order
  logic [31:0] A_be;
  logic [31:0] B_be;
  logic [31:0] C_be;
  logic [31:0] D_be;

  assign A_be = {A_final[7:0],   A_final[15:8],   A_final[23:16], A_final[31:24]};
  assign B_be = {B_final[7:0],   B_final[15:8],   B_final[23:16], B_final[31:24]};
  assign C_be = {C_final[7:0],   C_final[15:8],   C_final[23:16], C_final[31:24]};
  assign D_be = {D_final[7:0],   D_final[15:8],   D_final[23:16], D_final[31:24]};

// Updated assign: Concatenate BE words (A first, as low bits)
  assign digest = {A_be, B_be, C_be, D_be};
endmodule
