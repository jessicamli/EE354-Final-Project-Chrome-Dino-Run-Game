`timescale 1ns / 1ps

// Checks START -> GAME on BTNC, GAME -> END on a collision, END -> GAME on BTNC, and the new_game pulse
module game_sm_tb;
    reg clk = 1'b0;
    reg rst = 1'b1;
    reg game_tick = 1'b0;
    reg start_held = 1'b0, jump_held = 1'b0, duck_held = 1'b0;
    reg collision = 1'b0;

    wire [1:0] game_state;
    wire [2:0] dino_pose;
    wire [9:0] jump_height;
    wire new_game;

    integer errors = 0;
    integer new_game_count = 0;

    localparam [1:0] START = 2'd0, GAME = 2'd1, END = 2'd2;

    game_sm uut (
        .clk(clk), .rst(rst), .game_tick(game_tick),
        .start_held(start_held), .jump_held(jump_held), .duck_held(duck_held), .collision(collision),
        .game_state(game_state), .dino_pose(dino_pose), .jump_height(jump_height), .new_game(new_game)
    );

    always #20 clk = ~clk;
    always @(posedge clk) if (new_game) new_game_count = new_game_count + 1;

    task tick;
        begin
            @(negedge clk) game_tick = 1'b1;
            @(negedge clk) game_tick = 1'b0;
        end
    endtask

    task press_start;
        begin
            @(negedge clk) start_held = 1'b1;
            repeat (3) @(negedge clk);
            start_held = 1'b0;
        end
    endtask

    task expect_state;
        input [1:0] expected;
        input [8*20-1:0] name;
        begin
            if (game_state !== expected) begin
                $display("FAIL %0s: state=%0d expected %0d", name, game_state, expected); errors = errors + 1;
            end else $display("PASS %0s", name);
        end
    endtask

    initial begin
        repeat (3) @(negedge clk);
        rst = 1'b0;
        expect_state(START, "starts on START");

        // BTNC press only takes effect on the next game_tick
        press_start;
        expect_state(START, "waits for tick");
        tick;
        expect_state(GAME, "START -> GAME");
        repeat (2) @(negedge clk);
        if (new_game_count !== 1) begin $display("FAIL new_game pulses = %0d", new_game_count); errors = errors + 1; end
        else $display("PASS one new_game pulse");

        // A frame with no collision stays in GAME
        tick;
        expect_state(GAME, "no hit stays GAME");

        // A collision pixel during the frame -> END at the next tick
        @(negedge clk) collision = 1'b1;
        @(negedge clk) collision = 1'b0;
        expect_state(GAME, "hit waits for tick");
        tick;
        expect_state(END, "GAME -> END on hit");

        // Collisions on the end screen are ignored, BTNC restarts
        @(negedge clk) collision = 1'b1;
        @(negedge clk) collision = 1'b0;
        press_start;
        tick;
        expect_state(GAME, "END -> GAME restart");
        tick;
        expect_state(GAME, "no leftover hit");
        repeat (2) @(negedge clk);
        if (new_game_count !== 2) begin $display("FAIL new_game pulses = %0d", new_game_count); errors = errors + 1; end
        else $display("PASS second new_game pulse");

        // Jump still works in GAME
        @(negedge clk) jump_held = 1'b1;
        tick;
        @(negedge clk) jump_held = 1'b0;
        tick;
        if (jump_height == 10'd0) begin $display("FAIL jump did not start"); errors = errors + 1; end
        else $display("PASS jump height = %0d", jump_height);

        if (errors == 0) $display("game_sm_tb: ALL PASSED");
        else $display("game_sm_tb: %0d FAILED", errors);
        $finish;
    end
endmodule
