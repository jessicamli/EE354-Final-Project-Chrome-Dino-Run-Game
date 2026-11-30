`timescale 1ns / 1ps

// Connects the modules together and to the FPGA's pin positions
module top (
    // Inputs
    input wire CLK100MHZ,
    input wire CPU_RESETN, // Reset back to start screen (red CPU RESET button)
    input wire BTNC, // Start game (and restart after game over)
    input wire BTNU, // Jump
    input wire BTND, // Duck

    // Outputs
    output wire [3:0] VGA_R, // Red components of each pixel
    output wire [3:0] VGA_G, // Green components of each pixel
    output wire [3:0] VGA_B, // Blue components of each pixel
    output reg VGA_HS,
    output reg VGA_VS
);
    wire vga_clk; // Generate 25 MHz pixel clock 
    wire clock_locked; // Indicates when clock generator has stabilized
    wire reset_request; // Req. to reset
    wire rst; // Reset signal
    wire game_tick; // Update enable generated per display frame
    
    wire [1:0] game_state;
    wire [2:0] dino_pose;
    wire [9:0] jump_height;
    wire [9:0] pixel_x;
    wire [9:0] pixel_y;

    wire display_area;
    wire hsync_raw;
    wire vsync_raw;

    wire start_held, jump_held, duck_held; // Debounced buttons

    wire new_game; // Pulse when a game starts/restarts
    wire collision; // Dino and an obstacle overlap at the current pixel

    // Obstacles, clouds, ground
    wire [3:0] speed;
    wire [2:0] obs_active;
    wire [10:0] obs0_x, obs1_x, obs2_x;
    wire [2:0] obs0_type, obs1_type, obs2_type;
    wire [1:0] obs0_level, obs1_level, obs2_level;
    wire ptero_frame;
    wire [9:0] ground_offset;
    wire [10:0] cloud0_x, cloud1_x;
    wire [9:0] cloud0_y, cloud1_y;

    // Score
    wire [19:0] score_bcd, hi_bcd;
    wire [13:0] points;

    clock_divider u_clk_div (
        .clk(CLK100MHZ), .rst(~CPU_RESETN), .vga_clk(vga_clk), .locked(clock_locked)
    );

    // Reset when requested, release in sync with vga_clk
    assign reset_request = ~CPU_RESETN | ~clock_locked;
    (* ASYNC_REG = "TRUE" *) reg [1:0] reset_pipe = 2'b11;
    always @(posedge vga_clk or posedge reset_request) begin
        if (reset_request)
            reset_pipe <= 2'b11;
        else
            reset_pipe <= {reset_pipe[0], 1'b0};
    end
    assign rst = reset_pipe[1];

    // Debounce each button
    input_handler u_btnc (.clk(vga_clk), .rst(rst), .btn_in(BTNC), .btn_held(start_held));
    input_handler u_btnu (.clk(vga_clk), .rst(rst), .btn_in(BTNU), .btn_held(jump_held));
    input_handler u_btnd (.clk(vga_clk), .rst(rst), .btn_in(BTND), .btn_held(duck_held));

    game_sm u_sm (
        .clk(vga_clk), .rst(rst), .game_tick(game_tick),
        .start_held(start_held), .jump_held(jump_held), .duck_held(duck_held), .collision(collision),
        .game_state(game_state), .dino_pose(dino_pose), .jump_height(jump_height), .new_game(new_game)
    );

    obstacles u_obs (
        .clk(vga_clk), .rst(rst), .game_tick(game_tick), .new_game(new_game), .game_state(game_state), .points(points),
        .speed(speed), .obs_active(obs_active),
        .obs0_x(obs0_x), .obs1_x(obs1_x), .obs2_x(obs2_x),
        .obs0_type(obs0_type), .obs1_type(obs1_type), .obs2_type(obs2_type),
        .obs0_level(obs0_level), .obs1_level(obs1_level), .obs2_level(obs2_level),
        .ptero_frame(ptero_frame), .ground_offset(ground_offset),
        .cloud0_x(cloud0_x), .cloud1_x(cloud1_x), .cloud0_y(cloud0_y), .cloud1_y(cloud1_y)
    );

    score u_score (
        .clk(vga_clk), .rst(rst), .game_tick(game_tick), .new_game(new_game), .game_state(game_state),
        .score_bcd(score_bcd), .hi_bcd(hi_bcd), .points(points)
    );

    vga_controller u_vga (
        .vga_clk(vga_clk), .rst(rst), .pixel_x(pixel_x), .pixel_y(pixel_y), .hsync(hsync_raw), .vsync(vsync_raw), .display_area(display_area), .game_tick(game_tick)
    );

    graphics u_gfx (
        .vga_clk(vga_clk), .rst(rst), .pixel_x(pixel_x), .pixel_y(pixel_y), .display_area(display_area), .game_state(game_state), .dino_pose(dino_pose), .jump_height(jump_height),
        .obs_active(obs_active), .obs0_x(obs0_x), .obs1_x(obs1_x), .obs2_x(obs2_x),
        .obs0_type(obs0_type), .obs1_type(obs1_type), .obs2_type(obs2_type),
        .obs0_level(obs0_level), .obs1_level(obs1_level), .obs2_level(obs2_level),
        .ptero_frame(ptero_frame), .ground_offset(ground_offset),
        .cloud0_x(cloud0_x), .cloud1_x(cloud1_x), .cloud0_y(cloud0_y), .cloud1_y(cloud1_y),
        .score_bcd(score_bcd), .hi_bcd(hi_bcd),
        .red(VGA_R), .green(VGA_G), .blue(VGA_B), .collision(collision)
    );

    // Delay sync to match sprite data
    always @(posedge vga_clk) begin
        if (rst) begin
            VGA_HS <= 1'b1;
            VGA_VS <= 1'b1;
        end else begin
            VGA_HS <= hsync_raw;
            VGA_VS <= vsync_raw;
        end
    end
endmodule
