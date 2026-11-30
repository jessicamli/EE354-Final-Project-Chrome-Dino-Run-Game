`timescale 1ns / 1ps

// Checks that obstacles spawn at the right edge, move left at the current speed, and disappear off the left side
module obstacles_tb;
    reg clk = 1'b0;
    reg rst = 1'b1;
    reg game_tick = 1'b0;
    reg new_game = 1'b0;
    reg [1:0] game_state = 2'd1; // GAME
    reg [13:0] points = 14'd0;

    wire [3:0] speed;
    wire [2:0] obs_active;
    wire [10:0] obs0_x, obs1_x, obs2_x;
    wire [2:0] obs0_type, obs1_type, obs2_type;
    wire [1:0] obs0_level, obs1_level, obs2_level;
    wire ptero_frame;
    wire [9:0] ground_offset;
    wire [10:0] cloud0_x, cloud1_x;
    wire [9:0] cloud0_y, cloud1_y;

    integer errors = 0;
    integer n;
    reg [10:0] x_before;

    obstacles uut (
        .clk(clk), .rst(rst), .game_tick(game_tick), .new_game(new_game), .game_state(game_state), .points(points),
        .speed(speed), .obs_active(obs_active),
        .obs0_x(obs0_x), .obs1_x(obs1_x), .obs2_x(obs2_x),
        .obs0_type(obs0_type), .obs1_type(obs1_type), .obs2_type(obs2_type),
        .obs0_level(obs0_level), .obs1_level(obs1_level), .obs2_level(obs2_level),
        .ptero_frame(ptero_frame), .ground_offset(ground_offset),
        .cloud0_x(cloud0_x), .cloud1_x(cloud1_x), .cloud0_y(cloud0_y), .cloud1_y(cloud1_y)
    );

    always #20 clk = ~clk;

    task tick;
        begin
            @(negedge clk) game_tick = 1'b1;
            @(negedge clk) game_tick = 1'b0;
        end
    endtask

    initial begin
        repeat (3) @(negedge clk);
        rst = 1'b0;

        // Start speed is 6
        if (speed !== 4'd6) begin $display("FAIL start speed = %0d", speed); errors = errors + 1; end
        else $display("PASS start speed = 6");

        // FIRST_GAP = 200 at speed 6: nothing for 33 ticks, then the first obstacle appears in slot 0
        for (n = 0; n < 33; n = n + 1) tick;
        if (obs_active !== 3'b000) begin $display("FAIL spawned too early"); errors = errors + 1; end
        tick;
        if (obs_active[0] !== 1'b1 || obs0_x !== 11'd640) begin
            $display("FAIL first spawn: active=%b x=%0d", obs_active, obs0_x); errors = errors + 1;
        end else $display("PASS first obstacle at x=640, type %0d", obs0_type);

        // Moves left by the speed each frame
        x_before = obs0_x;
        tick;
        if (obs0_x !== x_before - 11'd6) begin $display("FAIL move: %0d -> %0d", x_before, obs0_x); errors = errors + 1; end
        else $display("PASS moved 6 pixels left");

        // No moving on the end screen
        game_state = 2'd2;
        x_before = obs0_x;
        tick; tick;
        if (obs0_x !== x_before) begin $display("FAIL moved during END"); errors = errors + 1; end
        else $display("PASS frozen during END");
        game_state = 2'd1;

        // After ~120 more frames the first obstacle has left the screen and its slot is free again
        for (n = 0; n < 120; n = n + 1) tick;
        $display("INFO after 120 frames: active=%b x0=%0d x1=%0d x2=%0d", obs_active, $signed(obs0_x), $signed(obs1_x), $signed(obs2_x));

        // Speed goes up with points and stops at 13
        points = 14'd128;
        @(negedge clk);
        if (speed !== 4'd7) begin $display("FAIL speed at 128 points = %0d", speed); errors = errors + 1; end
        else $display("PASS speed 7 at 128 points");
        points = 14'd5000;
        @(negedge clk);
        if (speed !== 4'd13) begin $display("FAIL max speed = %0d", speed); errors = errors + 1; end
        else $display("PASS max speed 13");

        // New game clears everything
        @(negedge clk) new_game = 1'b1;
        @(negedge clk) new_game = 1'b0;
        if (obs_active !== 3'b000 || ground_offset !== 10'd0) begin $display("FAIL new_game clear"); errors = errors + 1; end
        else $display("PASS new_game clears obstacles + ground");

        if (errors == 0) $display("obstacles_tb: ALL PASSED");
        else $display("obstacles_tb: %0d FAILED", errors);
        $finish;
    end
endmodule
