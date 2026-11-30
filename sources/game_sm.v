`timescale 1ns / 1ps

module game_sm #(
    parameter integer ANIM_FRAMES = 6, // 6 display frames = 0.1 second for each running/ducking pose
    parameter integer JUMP_VELOCITY = 12, // Upward speed (pixels per frame) at the start of a jump
    parameter integer GRAVITY = 1 // How much the upward speed drops each frame

    // With JUMP_VELOCITY = 12 and GRAVITY = 1, the dino rises 78 pixels (about 1.5x its 51 pixel height)
    // and stays in the air for about 25 frames (~0.4 seconds)
)(
    input wire clk,
    input wire rst,
    input wire game_tick,
    input wire start_held, // Debounced BTNC
    input wire jump_held, // Debounced BTNU
    input wire duck_held, // Debounced BTND
    input wire collision, // 1 for any pixel where the dino and an obstacle overlap (from graphics.v)

    output reg [1:0] game_state,
    output reg [2:0] dino_pose,
    output reg [9:0] jump_height, // How many pixels the dino's feet are above the ground
    output reg new_game // 1 for one clock when a game starts or restarts (clears obstacles + score)
);
    // Shared encodings with graphics.v
    localparam [1:0] START = 2'd0, GAME = 2'd1, END = 2'd2;
    localparam [2:0] STANDING = 3'd0, RUN2 = 3'd1, RUN3 = 3'd2, DUCK1 = 3'd3, DUCK2 = 3'd4;
    
    reg [1:0] state_next;
    reg [15:0] anim_count;
    reg anim_phase; // Picks which two images to show (0 = RUN2/DUCK1, 1 = RUN3/DUCK2)

    // ---------------------------------------------------
    // Detect the moment a button is pressed (rising edge)
    // ---------------------------------------------------
    reg start_held_prev, jump_held_prev;
    wire start_press, jump_press;

    always @(posedge clk) begin
        if (rst) begin
            start_held_prev <= 1'b0;
            jump_held_prev <= 1'b0;
        end else begin
            start_held_prev <= start_held;
            jump_held_prev <= jump_held;
        end
    end

    assign start_press = start_held & ~start_held_prev; // 1 for one clock when BTNC goes down
    assign jump_press = jump_held & ~jump_held_prev;    // 1 for one clock when BTNU goes down

    // Remember a jump press until the next game_tick (game logic only runs on game_tick)
    // Press while object in air ignored
    reg jump_request;
    always @(posedge clk) begin
        if (rst)
            jump_request <= 1'b0;
        else if (jump_press)
            jump_request <= 1'b1;
        else if (game_tick)
            jump_request <= 1'b0;
    end

    // ---------------------------------------------------
    // Start/restart press remembered until the next game_tick (same idea as jump_request)
    // Game only starts between frames, so a new game never begins halfway down the screen
    reg start_request;
    always @(posedge clk) begin
        if (rst)
            start_request <= 1'b0;
        else if (start_press)
            start_request <= 1'b1;
        else if (game_tick)
            start_request <= 1'b0;
    end

    // ---------------------------------------------------
    // Collision latch (graphics.v checks every pixel, so remember any hit until the frame is done)
    // ---------------------------------------------------
    reg hit_latch;
    always @(posedge clk) begin
        if (rst)
            hit_latch <= 1'b0;
        else if (game_tick)
            hit_latch <= 1'b0; // Checked on this tick, so start fresh for the next frame
        else if (collision && (game_state == GAME))
            hit_latch <= 1'b1;
    end

    // ---------------------------------------------------
    // Game state register (start on start screen after reset)
    // ---------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            game_state <= START;
            new_game <= 1'b0;
        end else begin
            game_state <= state_next;
            new_game <= (game_state != GAME) && (state_next == GAME); // Pulse when entering GAME
        end
    end

    // State machine structure
    always @* begin
        state_next = game_state;
        case (game_state)
            START: begin
                // Stay on start screen until BTNC is pressed
                if (game_tick && start_request) state_next = GAME;
            end
            GAME: begin
                // Dino touched an obstacle during the last frame, so the game is over
                if (game_tick && hit_latch) state_next = END;
            end
            END: begin
                // Stay on end screen until BTNC is pressed, then play again
                if (game_tick && start_request) state_next = GAME;
            end
            default: state_next = START;
        endcase
    end

    // ---------------------------------------------------
    // Jump physics (for every display frame)
    // ---------------------------------------------------
    reg in_air;  // 1 while the dino is off the ground
    reg signed [7:0] jump_vel; // Current upward speed (negative = falling)
    wire signed [10:0] next_height;

    // Height for the next frame = current height + current speed
    assign next_height = $signed({1'b0, jump_height}) + jump_vel;

    always @(posedge clk) begin
        if (rst) begin
            in_air <= 1'b0;
            jump_vel <= 8'sd0;
            jump_height <= 10'd0;
        end
        else if (game_tick) begin
            if (game_state != GAME) begin
                // Not playing, so keep the dino on the ground
                in_air <= 1'b0;
                jump_vel <= 8'sd0;
                jump_height <= 10'd0;
            end
            else if (!in_air) begin
                // On the ground: only start a jump here (so no double jumps in the air)
                if (jump_request) begin
                    in_air <= 1'b1;
                    jump_height <= JUMP_VELOCITY; // First step up
                    jump_vel <= JUMP_VELOCITY - GRAVITY; // Slow down a little for the next step
                end
            end
            else begin
                // In the air: move, then let gravity reduce the speed
                if (next_height <= 11'sd0) begin
                    // Reached (or passed) the ground, so land
                    in_air <= 1'b0;
                    jump_vel <= 8'sd0;
                    jump_height <= 10'd0;
                end else begin
                    jump_height <= next_height[9:0];
                    jump_vel <= jump_vel - GRAVITY;
                end
            end
        end
    end

    // ---------------------------------------------------
    // Game logic for pose/animation
    // ---------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            dino_pose <= STANDING;
            anim_count <= 16'd0;
            anim_phase <= 1'b0;
        end 
        else if (game_tick) begin
            // Step the animation timer (flip between the two images every ANIM_FRAMES frames)
            if (anim_count == ANIM_FRAMES - 1) begin
                anim_count <= 16'd0;
                anim_phase <= ~anim_phase;
            end else begin
                anim_count <= anim_count + 16'd1;
            end

            if (game_state != GAME) begin
                // Start/end screens use the standing image
                dino_pose <= STANDING;
            end
            else if (in_air || jump_request) begin
                // Jumping (or about to jump this frame): use dino1
                dino_pose <= STANDING;
            end
            else if (duck_held) begin
                // BTND held on the ground: alternate the two ducking images
                dino_pose <= anim_phase ? DUCK2 : DUCK1;
            end
            else begin
                // Default: alternate the two running images
                dino_pose <= anim_phase ? RUN3 : RUN2;
            end
        end
    end
endmodule
