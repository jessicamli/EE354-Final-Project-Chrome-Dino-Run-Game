`timescale 1ns / 1ps

// Checks that the score counts in decimal, resets on a new game, and that the high score is kept
module score_tb;
    reg clk = 1'b0;
    reg rst = 1'b1;
    reg game_tick = 1'b0;
    reg new_game = 1'b0;
    reg [1:0] game_state = 2'd0;

    wire [19:0] score_bcd, hi_bcd;
    wire [13:0] points;
    integer errors = 0;
    integer n;

    localparam [1:0] START = 2'd0, GAME = 2'd1, END = 2'd2;

    // SCORE_FRAMES = 1 so every tick adds a point (makes the test short)
    score #(.SCORE_FRAMES(1)) uut (
        .clk(clk), .rst(rst), .game_tick(game_tick), .new_game(new_game), .game_state(game_state),
        .score_bcd(score_bcd), .hi_bcd(hi_bcd), .points(points)
    );

    always #20 clk = ~clk; // 25 MHz

    // One game_tick pulse (one clock long, like vga_controller.v)
    task tick;
        begin
            @(negedge clk) game_tick = 1'b1;
            @(negedge clk) game_tick = 1'b0;
        end
    endtask

    task check;
        input [19:0] got, expected;
        input [8*24-1:0] name;
        begin
            if (got !== expected) begin
                $display("FAIL %0s: got %h, expected %h", name, got, expected);
                errors = errors + 1;
            end else
                $display("PASS %0s = %h", name, got);
        end
    endtask

    initial begin
        repeat (3) @(negedge clk);
        rst = 1'b0;

        // Ticks on the start screen should not score
        tick; tick;
        check(score_bcd, 20'h00000, "no score on START");

        // Play for 1239 frames: score should read 01239 in decimal
        game_state = GAME;
        for (n = 0; n < 1239; n = n + 1) tick;
        check(score_bcd, 20'h01239, "score after 1239");
        check({6'd0, points}, 20'd1239, "binary points");

        // Game over: high score copies the score
        game_state = END;
        repeat (2) @(negedge clk);
        check(hi_bcd, 20'h01239, "hi after game 1");

        // New game: score back to 0, high score stays
        @(negedge clk) new_game = 1'b1;
        @(negedge clk) new_game = 1'b0;
        check(score_bcd, 20'h00000, "score after restart");

        // Lower score this time: high score must not change
        game_state = GAME;
        for (n = 0; n < 50; n = n + 1) tick;
        game_state = END;
        repeat (2) @(negedge clk);
        check(score_bcd, 20'h00050, "score game 2");
        check(hi_bcd, 20'h01239, "hi kept after game 2");

        if (errors == 0) $display("score_tb: ALL PASSED");
        else $display("score_tb: %0d FAILED", errors);
        $finish;
    end
endmodule
