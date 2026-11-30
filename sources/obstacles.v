`timescale 1ns / 1ps

// Moves the world past the dino: obstacles (cacti + pterodactyls), clouds, and the ground line
module obstacles #(
    parameter integer START_SPEED = 6, // Pixels per frame the world moves at the start of a game
    parameter integer MAX_SPEED = 13, // Fastest the world can move
    parameter integer SPEED_UP_SHIFT = 7, // Speed goes up by 1 every 2^7 = 128 points
    parameter integer PTERO_MIN_SPEED = 8, // Pterodactyls only show up once the world is this fast
    parameter integer GAP_EXTRA = 60, // Extra pixels added to every gap between obstacles
    parameter integer FIRST_GAP = 200, // Pixels the world moves before the first obstacle appears
    parameter integer FLAP_FRAMES = 10, // Display frames per pterodactyl wing position
    parameter integer CLOUD_FRAMES = 2 // Clouds move 1 pixel every 2 frames (slower than the ground)

    // Gap between obstacles = 32 * speed + GAP_EXTRA + (random 0-255) pixels
    // A jump lasts about 25 frames, so 32 * speed always leaves time to land and jump again
)(
    input wire clk,
    input wire rst,
    input wire game_tick,
    input wire new_game, // 1 for one clock when a new game starts (clears all obstacles)
    input wire [1:0] game_state,
    input wire [13:0] points, // Score in binary (used to speed the game up)

    output wire [3:0] speed, // Current world speed (pixels per frame)
    output wire [2:0] obs_active, // 1 bit per obstacle slot (1 = on screen)
    output wire [10:0] obs0_x, obs1_x, obs2_x, // Left edge of each obstacle (signed so it can slide off the left side)
    output wire [2:0] obs0_type, obs1_type, obs2_type, // Which image each obstacle uses
    output wire [1:0] obs0_level, obs1_level, obs2_level, // Pterodactyl height (unused for cacti)
    output reg ptero_frame, // Which pterodactyl wing image to show
    output reg [9:0] ground_offset, // How far the ground line has scrolled
    output reg [10:0] cloud0_x, cloud1_x, // Left edge of each cloud (signed)
    output reg [9:0] cloud0_y, cloud1_y // Top row of each cloud
);
    // Shared encodings with game_sm.v and graphics.v
    localparam [1:0] START = 2'd0, GAME = 2'd1, END = 2'd2;
    localparam [2:0] CACTUS1 = 3'd0, CACTUS2 = 3'd1, CACTUS3 = 3'd2, BIG1 = 3'd3, BIG2 = 3'd4, PTERO = 3'd5;
    localparam [1:0] LOW = 2'd0, MID = 2'd1, HIGH = 2'd2;

    localparam [10:0] SPAWN_X = 11'd640; // New obstacles start just past the right edge of the screen
    localparam [9:0] GROUND_W = 10'd649; // Width of groundline.png (the ground repeats every 649 pixels)
    localparam [10:0] CLOUD_W = 11'd47;
    localparam [10:0] CLOUD_PERIOD = 11'd734; // A cloud that leaves on the left comes back 734 pixels later on the right
    localparam [9:0] CLOUD_TOP = 10'd45; // Highest row a cloud can be placed at (stays below the score)

    // ---------------------------------------------------
    // Random numbers (16 bit)
    // ---------------------------------------------------
    // Read when something spawns (it acts random)
    reg [15:0] lfsr;
    always @(posedge clk) begin
        if (rst)
            lfsr <= 16'hACE1; // Any value except 0
        else
            lfsr <= {lfsr[14:0], lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10]};
    end

    // ---------------------------------------------------
    // World speed (fasterwhen score increases)
    // ---------------------------------------------------
    wire [13:0] speed_steps;
    assign speed_steps = points >> SPEED_UP_SHIFT;
    assign speed = (speed_steps >= MAX_SPEED - START_SPEED) ? MAX_SPEED : START_SPEED + speed_steps;

    // Width of each obstacle image (used to tell when it has fully left the screen)
    function [5:0] obs_width;
        input [2:0] kind;
        begin
            case (kind)
                CACTUS1: obs_width = 6'd19;
                CACTUS2: obs_width = 6'd17;
                CACTUS3: obs_width = 6'd18;
                BIG1:    obs_width = 6'd25;
                BIG2:    obs_width = 6'd26;
                default: obs_width = 6'd48; // Pterodactyl (widest of its two images)
            endcase
        end
    endfunction

    // ---------------------------------------------------
    // Choose next obstacle
    // ---------------------------------------------------
    wire ptero_allowed, make_ptero;
    reg [2:0] cactus_pick, new_type;
    reg [1:0] new_level;
    wire [10:0] new_gap;

    assign ptero_allowed = (speed >= PTERO_MIN_SPEED);
    assign make_ptero = ptero_allowed && (lfsr[3:0] >= 4'd13); // 3 out of 16 obstacles are pterodactyls (once allowed)

    always @* begin
        // Small cacti come up more often than big ones
        case (lfsr[6:4])
            3'd0, 3'd5: cactus_pick = CACTUS1;
            3'd1, 3'd6: cactus_pick = CACTUS2;
            3'd2, 3'd7: cactus_pick = CACTUS3;
            3'd3:       cactus_pick = BIG1;
            default:    cactus_pick = BIG2;
        endcase

        // LOW = must jump, MID = must duck, HIGH = keep running (jumping hits it)
        case (lfsr[5:4])
            2'd0:    new_level = LOW;
            2'd2:    new_level = HIGH;
            default: new_level = MID;
        endcase

        new_type = make_ptero ? PTERO : cactus_pick;
    end

    assign new_gap = ({7'd0, speed} << 5) + GAP_EXTRA + lfsr[15:8];

    // ---------------------------------------------------
    // Obstacle slots (up to 3 obstacles on screen at once)
    // ---------------------------------------------------
    reg [10:0] obs_x [0:2];
    reg [2:0] obs_type [0:2];
    reg [1:0] obs_level [0:2];
    reg [2:0] active;
    reg [10:0] spawn_dist; // Pixels left to move before the next obstacle spawns

    assign obs_active = active;
    assign obs0_x = obs_x[0];         assign obs1_x = obs_x[1];         assign obs2_x = obs_x[2];
    assign obs0_type = obs_type[0];   assign obs1_type = obs_type[1];   assign obs2_type = obs_type[2];
    assign obs0_level = obs_level[0]; assign obs1_level = obs_level[1]; assign obs2_level = obs_level[2];

    // Find the first empty slot
    reg [1:0] free_slot;
    reg slot_found;
    always @* begin
        slot_found = 1'b1;
        free_slot = 2'd0;
        if (!active[0])      free_slot = 2'd0;
        else if (!active[1]) free_slot = 2'd1;
        else if (!active[2]) free_slot = 2'd2;
        else                 slot_found = 1'b0;
    end

    integer i;
    reg signed [11:0] moved_x; // Temporary: where an obstacle will be after this frame

    always @(posedge clk) begin
        if (rst || new_game) begin
            // Clear the screen for a new game
            active <= 3'b000;
            spawn_dist <= FIRST_GAP;
            for (i = 0; i < 3; i = i + 1) begin
                obs_x[i] <= 11'd0;
                obs_type[i] <= CACTUS1;
                obs_level[i] <= LOW;
            end
        end
        else if (game_tick && (game_state == GAME)) begin
            // Slide every obstacle left by the current speed
            for (i = 0; i < 3; i = i + 1) begin
                moved_x = $signed({obs_x[i][10], obs_x[i]}) - $signed({8'd0, speed});
                if (active[i]) begin
                    if (moved_x + $signed({6'd0, obs_width(obs_type[i])}) <= 12'sd0)
                        active[i] <= 1'b0; // Fully off the left side, so free the slot
                    else
                        obs_x[i] <= moved_x[10:0];
                end
            end

            // Count down to the next spawn
            if (spawn_dist > speed) begin
                spawn_dist <= spawn_dist - speed;
            end
            else if (slot_found) begin
                active[free_slot] <= 1'b1;
                obs_x[free_slot] <= SPAWN_X;
                obs_type[free_slot] <= new_type;
                obs_level[free_slot] <= new_level;
                spawn_dist <= new_gap;
            end
            else begin
                spawn_dist <= 11'd0; // All slots full, so spawn as soon as one frees up
            end
        end
    end

    // ---------------------------------------------------
    // Pterodactyl wing flapping
    // ---------------------------------------------------
    reg [7:0] flap_count;
    always @(posedge clk) begin
        if (rst) begin
            flap_count <= 8'd0;
            ptero_frame <= 1'b0;
        end
        else if (game_tick && (game_state == GAME)) begin
            if (flap_count == FLAP_FRAMES - 1) begin
                flap_count <= 8'd0;
                ptero_frame <= ~ptero_frame;
            end else begin
                flap_count <= flap_count + 8'd1;
            end
        end
    end

    // ---------------------------------------------------
    // Ground line scrolling (moves at the same speed as the obstacles)
    // ---------------------------------------------------
    always @(posedge clk) begin
        if (rst || new_game)
            ground_offset <= 10'd0;
        else if (game_tick && (game_state == GAME)) begin
            if (ground_offset + speed >= GROUND_W)
                ground_offset <= ground_offset + speed - GROUND_W; // Wrap back to the start of the image
            else
                ground_offset <= ground_offset + speed;
        end
    end

    // ---------------------------------------------------
    // Clouds (2 clouds, always 320 pixels apart so they never overlap)
    // ---------------------------------------------------
    reg [7:0] cloud_count;
    always @(posedge clk) begin
        if (rst) begin
            cloud_count <= 8'd0;
            cloud0_x <= 11'd200;
            cloud0_y <= 10'd60;
            cloud1_x <= 11'd520;
            cloud1_y <= 10'd110;
        end
        else if (game_tick && (game_state == GAME)) begin
            if (cloud_count == CLOUD_FRAMES - 1) begin
                cloud_count <= 8'd0;

                // Move 1 pixel left, or wrap around to the right with a new random height
                if ($signed(cloud0_x) <= -$signed(CLOUD_W)) begin
                    cloud0_x <= cloud0_x + CLOUD_PERIOD;
                    cloud0_y <= CLOUD_TOP + lfsr[6:0];
                end else begin
                    cloud0_x <= cloud0_x - 11'd1;
                end

                if ($signed(cloud1_x) <= -$signed(CLOUD_W)) begin
                    cloud1_x <= cloud1_x + CLOUD_PERIOD;
                    cloud1_y <= CLOUD_TOP + lfsr[14:8];
                end else begin
                    cloud1_x <= cloud1_x - 11'd1;
                end
            end else begin
                cloud_count <= cloud_count + 8'd1;
            end
        end
    end
endmodule
