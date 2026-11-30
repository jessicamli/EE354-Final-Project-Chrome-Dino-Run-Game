`timescale 1ns / 1ps

// Keeps the current score and the high score
module score #(
    parameter integer SCORE_FRAMES = 6 // Add 1 point every 6 display frames (10 points per second)
)(
    input wire clk,
    input wire rst,
    input wire game_tick,
    input wire new_game, // 1 for one clock when a new game starts (score goes back to 0)
    input wire [1:0] game_state,

    output reg [19:0] score_bcd, // Current score, 4 bits per decimal digit ([19:16] = ten-thousands ... [3:0] = ones)
    output reg [19:0] hi_bcd, // Best score since the board was reset
    output reg [13:0] points // Current score in binary (used by obstacles.v to speed up the game)
);
    // Shared encodings with game_sm.v
    localparam [1:0] START = 2'd0, GAME = 2'd1, END = 2'd2;

    // ---------------------------------------------------
    // Add 1 to the decimal score (carry into the next digit when a digit passes 9)
    // ---------------------------------------------------
    reg [19:0] score_plus_one;
    reg carry;
    integer d;

    always @* begin
        score_plus_one = score_bcd;
        carry = 1'b1;
        for (d = 0; d < 5; d = d + 1) begin
            if (carry) begin
                if (score_bcd[d*4 +: 4] == 4'd9) begin
                    score_plus_one[d*4 +: 4] = 4'd0; // 9 rolls over to 0, keep carrying
                end else begin
                    score_plus_one[d*4 +: 4] = score_bcd[d*4 +: 4] + 4'd1;
                    carry = 1'b0;
                end
            end
        end
    end

    // ---------------------------------------------------
    // Current score (counts up while playing)
    // ---------------------------------------------------
    reg [7:0] frame_count;

    always @(posedge clk) begin
        if (rst || new_game) begin
            score_bcd <= 20'h00000;
            points <= 14'd0;
            frame_count <= 8'd0;
        end
        else if (game_tick && (game_state == GAME)) begin
            if (frame_count == SCORE_FRAMES - 1) begin
                frame_count <= 8'd0;
                if (score_bcd != 20'h99999)
                    score_bcd <= score_plus_one; // Stop at 99999 instead of rolling over
                if (points != 14'h3FFF)
                    points <= points + 14'd1;
            end else begin
                frame_count <= frame_count + 8'd1;
            end
        end
    end

    // ---------------------------------------------------
    // High score (updated when game is over)
    // ---------------------------------------------------
    always @(posedge clk) begin
        if (rst)
            hi_bcd <= 20'h00000;
        else if ((game_state == END) && (score_bcd > hi_bcd))
            hi_bcd <= score_bcd;
    end
endmodule
