`timescale 1ns / 1ps

// Selects what to draw for the current game state
module graphics #(
    // Defines dimensions 
    parameter [9:0] STAND_W = 10'd47,
    parameter [9:0] STAND_H = 10'd51,

    parameter [9:0] RUN2_W  = 10'd44,
    parameter [9:0] RUN2_H  = 10'd48,

    parameter [9:0] RUN3_W  = 10'd43,
    parameter [9:0] RUN3_H  = 10'd47,

    parameter [9:0] DUCK1_W = 10'd60,
    parameter [9:0] DUCK1_H = 10'd37,
 
    parameter [9:0] DUCK2_W = 10'd60,
    parameter [9:0] DUCK2_H = 10'd39,

    // Defines transparency key for each image
    parameter [11:0] STAND_KEY  = 12'h474, // For green background
    parameter [11:0] RUN2_KEY   = 12'h000, // For black background
    parameter [11:0] RUN3_KEY   = 12'h000, // For black background
    parameter [11:0] DUCK1_KEY  = 12'h000, // For black background
    parameter [11:0] DUCK2_KEY  = 12'h474, // For green background
    parameter [11:0] GROUND_KEY = 12'h474, // For green background
    parameter [11:0] OBS_KEY    = 12'h000, // Cacti + pterodactyls all have black backgrounds
    parameter [11:0] CLOUD_KEY  = 12'h000, // For black background
    parameter [11:0] HI_KEY     = 12'h474, // For green background

    // Score colors (the real game uses dark gray for the score and lighter gray for the high score)
    parameter [11:0] SCORE_COLOR = 12'h555,
    parameter [11:0] HI_COLOR    = 12'h777
)(
    input  wire vga_clk,
    input  wire rst,
    input  wire  display_area,
    input  wire [9:0] pixel_x,
    input  wire [9:0] pixel_y,
    input  wire [2:0] dino_pose,
    input  wire [9:0] jump_height,
    input  wire [1:0] game_state,

    // From obstacles.v
    input  wire [2:0] obs_active,
    input  wire [10:0] obs0_x, obs1_x, obs2_x,
    input  wire [2:0] obs0_type, obs1_type, obs2_type,
    input  wire [1:0] obs0_level, obs1_level, obs2_level,
    input  wire ptero_frame,
    input  wire [9:0] ground_offset,
    input  wire [10:0] cloud0_x, cloud1_x,
    input  wire [9:0] cloud0_y, cloud1_y,

    // From score.v
    input  wire [19:0] score_bcd,
    input  wire [19:0] hi_bcd,

    output wire [3:0] red,
    output wire [3:0] green,
    output wire [3:0] blue,
    output reg collision // 1 when a dino pixel and an obstacle pixel are drawn at the same spot
);
    // Names for state values & screen positions (match those in game_sm.v)
    localparam [1:0] START = 2'd0, GAME = 2'd1, END = 2'd2;
    localparam [2:0] POSE_STAND = 3'd0, POSE_RUN2 = 3'd1, POSE_RUN3 = 3'd2, POSE_DUCK1 = 3'd3, POSE_DUCK2 = 3'd4;
    localparam [9:0] DINO_X = 10'd80;
    localparam [9:0] DINO_BOTTOM = 10'd265; // Screen row just below the dino's feet (when on the ground)
 
    // The ducking images have 3 empty rows under the feet, so move them down 3 rows to line the feet up
    localparam [9:0] DUCK_PAD = 10'd3;
 
    // Ground line placement
    // In groundline.png the dark line starts at row 177, so row 177 is placed at DINO_BOTTOM (right below the feet)
    localparam [9:0] GROUND_LINE_ROW = 10'd177;
    localparam [9:0] GROUND_TOP = DINO_BOTTOM - GROUND_LINE_ROW; // Screen row where groundline.png row 0 would be
    
    // Only draw rows 165-189 of groundline.png (the line + its bumps); rows above are empty except a few stray pixels
    localparam [9:0] GROUND_FIRST_ROW = 10'd165;
    localparam [9:0] GROUND_LAST_ROW = 10'd189;

    reg [11:0] rgb;
    reg [2:0] pose;

    // State machine structure (select what dino image to draw in each)
    always @* begin
        pose = POSE_STAND;
        case (game_state)
            START: begin
                pose = POSE_STAND; // Start screen image is drawn instead
            end
            GAME: begin
                case (dino_pose)
                    POSE_RUN2:  pose = POSE_RUN2;
                    POSE_RUN3:  pose = POSE_RUN3;
                    POSE_DUCK1: pose = POSE_DUCK1;
                    POSE_DUCK2: pose = POSE_DUCK2;
                    default:    pose = POSE_STAND; // Also used while jumping
                endcase
            end
            END: begin
                pose = POSE_STAND;
                // Future: dead pose / game-over / restart overlay.
            end
            default: pose = POSE_STAND;
        endcase
    end

    reg [9:0] sprite_w, sprite_h; // Sprite's dimensions
    reg [9:0] sprite_pad; // Empty rows below feet in the image
    
    always @* begin
        // Default is standing dimension
        sprite_w = STAND_W;
        sprite_h = STAND_H;
        sprite_pad = 10'd0;
        case (pose)
            POSE_RUN2:  begin sprite_w = RUN2_W;  sprite_h = RUN2_H;  end
            POSE_RUN3:  begin sprite_w = RUN3_W;  sprite_h = RUN3_H;  end
            POSE_DUCK1: begin sprite_w = DUCK1_W; sprite_h = DUCK1_H; sprite_pad = DUCK_PAD; end
            POSE_DUCK2: begin sprite_w = DUCK2_W; sprite_h = DUCK2_H; sprite_pad = DUCK_PAD; end
            default:    begin sprite_w = STAND_W; sprite_h = STAND_H; end
        endcase
    end

    // Locate sprite on the screen
    wire [9:0] sprite_bottom, sprite_top;
    wire inside_dino;
    wire [9:0] sprite_x, sprite_y;
    
    assign sprite_bottom = DINO_BOTTOM + sprite_pad - jump_height; // Move up by the jump height
    assign sprite_top = sprite_bottom - sprite_h;
    assign inside_dino = (pixel_x >= DINO_X) && (pixel_x < DINO_X + sprite_w) && (pixel_y >= sprite_top) && (pixel_y < sprite_bottom); // Check that curr. screen pixel is between bounds
    assign sprite_x = inside_dino ? pixel_x - DINO_X : 10'd0;
    assign sprite_y = inside_dino ? pixel_y - sprite_top : 10'd0;

    // Locate ground line on the screen (spans the whole width of the screen)
    wire inside_ground;
    wire [9:0] ground_row;
 
    assign inside_ground = (pixel_y >= GROUND_TOP + GROUND_FIRST_ROW) && (pixel_y <= GROUND_TOP + GROUND_LAST_ROW) && (pixel_x < 10'd640);
    assign ground_row = inside_ground ? pixel_y - GROUND_TOP : 10'd0;

    // Scroll the ground line by reading the image starting ground_offset pixels in (wraps after 649 pixels)
    localparam [10:0] GROUND_W = 11'd649;
    wire [10:0] ground_col_sum;
    wire [9:0] ground_col;

    assign ground_col_sum = pixel_x + ground_offset;
    assign ground_col = (ground_col_sum >= GROUND_W) ? ground_col_sum - GROUND_W : ground_col_sum[9:0];

    // Get colors from the sprite ROMs
    wire [11:0] stand_color, run2_color, run3_color, duck1_color, duck2_color;
    wire [11:0] ground_color, start_color, end_color;

    dino1_rom stand_sprite (.clk(vga_clk),
        .row((sprite_y < STAND_H) ? sprite_y[5:0] : 6'd0),
        .col((sprite_x < STAND_W) ? sprite_x[5:0] : 6'd0),
        .color_data(stand_color)
    );
    dino2_rom run2_sprite (.clk(vga_clk),
        .row((sprite_y < RUN2_H) ? sprite_y[5:0] : 6'd0),
        .col((sprite_x < RUN2_W) ? sprite_x[5:0] : 6'd0),
        .color_data(run2_color)
    );
    dino3_rom run3_sprite (.clk(vga_clk),
        .row((sprite_y < RUN3_H) ? sprite_y[5:0] : 6'd0),
        .col((sprite_x < RUN3_W) ? sprite_x[5:0] : 6'd0),
        .color_data(run3_color)
    );
    dino_duck1_rom duck1_sprite (.clk(vga_clk),
        .row((sprite_y < DUCK1_H) ? sprite_y[5:0] : 6'd0),
        .col((sprite_x < DUCK1_W) ? sprite_x[5:0] : 6'd0),
        .color_data(duck1_color)
    );
    dino_duck2_rom duck2_sprite (.clk(vga_clk),
        .row((sprite_y < DUCK2_H) ? sprite_y[5:0] : 6'd0),
        .col((sprite_x < DUCK2_W) ? sprite_x[5:0] : 6'd0),
        .color_data(duck2_color)
    );
    groundline_rom ground_sprite (.clk(vga_clk),
        .row(ground_row[8:0]),
        .col(inside_ground ? ground_col : 10'd0),
        .color_data(ground_color)
    );
    startscreen_rom start_sprite (.clk(vga_clk),
        .row((pixel_y < 10'd480) ? pixel_y[8:0] : 9'd0),
        .col((pixel_x < 10'd640) ? pixel_x : 10'd0),
        .color_data(start_color)
    );

    endscreen_rom end_sprite (.clk(vga_clk),
        .row((pixel_y < 10'd480) ? pixel_y[8:0] : 9'd0),
        .col((pixel_x < 10'd640) ? pixel_x : 10'd0),
        .color_data(end_color)
    );

    // ---------------------------------------------------
    // Obstacles (cacti + pterodactyls)
    // ---------------------------------------------------
    // Obstacle types (match obstacles.v); PTERO2 is only used here for the second wing image
    localparam [2:0] CACTUS1 = 3'd0, CACTUS2 = 3'd1, CACTUS3 = 3'd2, BIG1 = 3'd3, BIG2 = 3'd4, PTERO = 3'd5, PTERO2 = 3'd6;
    localparam [1:0] LOW = 2'd0, MID = 2'd1, HIGH = 2'd2;

    // Cacti: top row is picked so the lowest drawn row of each image sits on row 264 (same row as the dino's feet)
    // Pterodactyls: row where the lowest drawn row of the bird goes for each height
    localparam [9:0] PTERO_LOW_BOTTOM  = 10'd255; // Too low to run or duck under, so jump
    localparam [9:0] PTERO_MID_BOTTOM  = 10'd228; // Hits a running dino (top at 218) but not a ducking one (top at 235)
    localparam [9:0] PTERO_HIGH_BOTTOM = 10'd205; // Above a running dino, but a jump hits it

    // Image width for each obstacle type
    function [5:0] obs_w;
        input [2:0] kind;
        input frame;
        begin
            case (kind)
                CACTUS1: obs_w = 6'd19;
                CACTUS2: obs_w = 6'd17;
                CACTUS3: obs_w = 6'd18;
                BIG1:    obs_w = 6'd25;
                BIG2:    obs_w = 6'd26;
                default: obs_w = frame ? 6'd48 : 6'd47; // pterodactyl2 / pterodactyl1
            endcase
        end
    endfunction

    // Image height for each obstacle type
    function [5:0] obs_h;
        input [2:0] kind;
        input frame;
        begin
            case (kind)
                CACTUS1: obs_h = 6'd36;
                CACTUS2: obs_h = 6'd37;
                CACTUS3: obs_h = 6'd38;
                BIG1:    obs_h = 6'd51;
                BIG2:    obs_h = 6'd51;
                default: obs_h = frame ? 6'd34 : 6'd41;
            endcase
        end
    endfunction

    // Screen row of the top of each obstacle image
    function [9:0] obs_top;
        input [2:0] kind;
        input [1:0] level;
        input frame;
        reg [9:0] bottom;
        begin
            case (level)
                LOW:     bottom = PTERO_LOW_BOTTOM;
                HIGH:    bottom = PTERO_HIGH_BOTTOM;
                default: bottom = PTERO_MID_BOTTOM;
            endcase
            case (kind)
                CACTUS1: obs_top = 10'd230; // Last drawn row is 34
                CACTUS2: obs_top = 10'd229; // Last drawn row is 35
                CACTUS3: obs_top = 10'd230; // Last drawn row is 34
                BIG1:    obs_top = 10'd214; // Last drawn row is 50
                BIG2:    obs_top = 10'd215; // Last drawn row is 49
                default: obs_top = frame ? bottom - 10'd30 : bottom - 10'd38; // Last drawn row is 30 (ptero2) / 38 (ptero1)
            endcase
        end
    endfunction

    // Locate each obstacle on the screen (x is signed so obstacles can slide partly off the left side)
    wire signed [11:0] px_s;
    wire signed [11:0] obs0_left, obs1_left, obs2_left;
    wire [9:0] obs0_top, obs1_top, obs2_top;
    wire inside_obs0, inside_obs1, inside_obs2;

    assign px_s = {2'b00, pixel_x};
    assign obs0_left = {obs0_x[10], obs0_x};
    assign obs1_left = {obs1_x[10], obs1_x};
    assign obs2_left = {obs2_x[10], obs2_x};
    assign obs0_top = obs_top(obs0_type, obs0_level, ptero_frame);
    assign obs1_top = obs_top(obs1_type, obs1_level, ptero_frame);
    assign obs2_top = obs_top(obs2_type, obs2_level, ptero_frame);

    assign inside_obs0 = obs_active[0] && (px_s >= obs0_left) && (px_s < obs0_left + $signed({6'd0, obs_w(obs0_type, ptero_frame)}))
                      && (pixel_y >= obs0_top) && (pixel_y < obs0_top + obs_h(obs0_type, ptero_frame));
    assign inside_obs1 = obs_active[1] && (px_s >= obs1_left) && (px_s < obs1_left + $signed({6'd0, obs_w(obs1_type, ptero_frame)}))
                      && (pixel_y >= obs1_top) && (pixel_y < obs1_top + obs_h(obs1_type, ptero_frame));
    assign inside_obs2 = obs_active[2] && (px_s >= obs2_left) && (px_s < obs2_left + $signed({6'd0, obs_w(obs2_type, ptero_frame)}))
                      && (pixel_y >= obs2_top) && (pixel_y < obs2_top + obs_h(obs2_type, ptero_frame));

    // Obstacles are always far apart, so at most one covers this pixel; pick it and find the spot inside its image
    reg inside_obs;
    reg [2:0] obs_kind;
    reg [9:0] obs_x_in, obs_y_in; // Column and row inside the obstacle image

    always @* begin
        inside_obs = 1'b0;
        obs_kind = CACTUS1;
        obs_x_in = 10'd0;
        obs_y_in = 10'd0;
        if (inside_obs0) begin
            inside_obs = 1'b1;
            obs_kind = ((obs0_type == PTERO) && ptero_frame) ? PTERO2 : obs0_type;
            obs_x_in = pixel_x - obs0_x[9:0];
            obs_y_in = pixel_y - obs0_top;
        end
        else if (inside_obs1) begin
            inside_obs = 1'b1;
            obs_kind = ((obs1_type == PTERO) && ptero_frame) ? PTERO2 : obs1_type;
            obs_x_in = pixel_x - obs1_x[9:0];
            obs_y_in = pixel_y - obs1_top;
        end
        else if (inside_obs2) begin
            inside_obs = 1'b1;
            obs_kind = ((obs2_type == PTERO) && ptero_frame) ? PTERO2 : obs2_type;
            obs_x_in = pixel_x - obs2_x[9:0];
            obs_y_in = pixel_y - obs2_top;
        end
    end

    wire [11:0] cactus1_color, cactus2_color, cactus3_color, big1_color, big2_color, ptero1_color, ptero2_color;

    cactus1_rom cactus1_sprite (.clk(vga_clk),
        .row((obs_y_in < 10'd36) ? obs_y_in[5:0] : 6'd0),
        .col((obs_x_in < 10'd19) ? obs_x_in[4:0] : 5'd0),
        .color_data(cactus1_color)
    );
    cactus2_rom cactus2_sprite (.clk(vga_clk),
        .row((obs_y_in < 10'd37) ? obs_y_in[5:0] : 6'd0),
        .col((obs_x_in < 10'd17) ? obs_x_in[4:0] : 5'd0),
        .color_data(cactus2_color)
    );
    cactus3_rom cactus3_sprite (.clk(vga_clk),
        .row((obs_y_in < 10'd38) ? obs_y_in[5:0] : 6'd0),
        .col((obs_x_in < 10'd18) ? obs_x_in[4:0] : 5'd0),
        .color_data(cactus3_color)
    );
    big_cactus1_rom big1_sprite (.clk(vga_clk),
        .row((obs_y_in < 10'd51) ? obs_y_in[5:0] : 6'd0),
        .col((obs_x_in < 10'd25) ? obs_x_in[4:0] : 5'd0),
        .color_data(big1_color)
    );
    big_cactus2_rom big2_sprite (.clk(vga_clk),
        .row((obs_y_in < 10'd51) ? obs_y_in[5:0] : 6'd0),
        .col((obs_x_in < 10'd26) ? obs_x_in[4:0] : 5'd0),
        .color_data(big2_color)
    );
    pterodactyl1_rom ptero1_sprite (.clk(vga_clk),
        .row((obs_y_in < 10'd41) ? obs_y_in[5:0] : 6'd0),
        .col((obs_x_in < 10'd47) ? obs_x_in[5:0] : 6'd0),
        .color_data(ptero1_color)
    );
    pterodactyl2_rom ptero2_sprite (.clk(vga_clk),
        .row((obs_y_in < 10'd34) ? obs_y_in[5:0] : 6'd0),
        .col((obs_x_in < 10'd48) ? obs_x_in[5:0] : 6'd0),
        .color_data(ptero2_color)
    );

    // ---------------------------------------------------
    // Clouds (the two clouds never overlap)
    // ---------------------------------------------------
    wire signed [11:0] cloud0_left, cloud1_left;
    wire inside_cloud0, inside_cloud1, inside_cloud;
    wire [9:0] cloud_x_in, cloud_y_in;
    wire [11:0] cloud_color;

    assign cloud0_left = {cloud0_x[10], cloud0_x};
    assign cloud1_left = {cloud1_x[10], cloud1_x};
    assign inside_cloud0 = (px_s >= cloud0_left) && (px_s < cloud0_left + 12'sd47) && (pixel_y >= cloud0_y) && (pixel_y < cloud0_y + 10'd19);
    assign inside_cloud1 = (px_s >= cloud1_left) && (px_s < cloud1_left + 12'sd47) && (pixel_y >= cloud1_y) && (pixel_y < cloud1_y + 10'd19);
    assign inside_cloud = inside_cloud0 || inside_cloud1;
    assign cloud_x_in = inside_cloud0 ? pixel_x - cloud0_x[9:0] : (inside_cloud1 ? pixel_x - cloud1_x[9:0] : 10'd0);
    assign cloud_y_in = inside_cloud0 ? pixel_y - cloud0_y : (inside_cloud1 ? pixel_y - cloud1_y : 10'd0);

    cloud_rom cloud_sprite (.clk(vga_clk),
        .row((cloud_y_in < 10'd19) ? cloud_y_in[4:0] : 5'd0),
        .col((cloud_x_in < 10'd47) ? cloud_x_in[5:0] : 6'd0),
        .color_data(cloud_color)
    );

    // ---------------------------------------------------
    // Score display (top right): HI 00000  00000
    // ---------------------------------------------------
    // Digits use digit_font.v drawn at 2x size (10x14 pixels), one digit every 12 pixels
    localparam [9:0] SCORE_Y = 10'd20; // Top row of the digits
    localparam [9:0] HI_X = 10'd404; // "HI" image (drawn at half size so it matches the digits)
    localparam [9:0] HI_Y = 10'd18;
    localparam [9:0] HI_DIGITS_X = 10'd440;
    localparam [9:0] SCORE_X = 10'd512;
    localparam [9:0] DIGITS_W = 10'd60; // 5 digits * 12 pixels

    wire inside_hi_digits, inside_score_digits, inside_digits;
    wire [9:0] digits_x; // Column inside the group of 5 digits
    wire [9:0] digits_y;
    reg [2:0] digit_index; // 0 = leftmost digit
    reg [9:0] digit_x; // Column inside one digit's 12 pixel cell
    reg [3:0] digit_value;
    wire digit_pixel;

    assign inside_hi_digits = (pixel_x >= HI_DIGITS_X) && (pixel_x < HI_DIGITS_X + DIGITS_W) && (pixel_y >= SCORE_Y) && (pixel_y < SCORE_Y + 10'd14);
    assign inside_score_digits = (pixel_x >= SCORE_X) && (pixel_x < SCORE_X + DIGITS_W) && (pixel_y >= SCORE_Y) && (pixel_y < SCORE_Y + 10'd14);
    assign inside_digits = inside_hi_digits || inside_score_digits;
    assign digits_x = inside_hi_digits ? pixel_x - HI_DIGITS_X : pixel_x - SCORE_X;
    assign digits_y = pixel_y - SCORE_Y;

    always @* begin
        // Which digit (each one is 12 pixels wide)
        if (digits_x >= 10'd48)      begin digit_index = 3'd4; digit_x = digits_x - 10'd48; end
        else if (digits_x >= 10'd36) begin digit_index = 3'd3; digit_x = digits_x - 10'd36; end
        else if (digits_x >= 10'd24) begin digit_index = 3'd2; digit_x = digits_x - 10'd24; end
        else if (digits_x >= 10'd12) begin digit_index = 3'd1; digit_x = digits_x - 10'd12; end
        else                         begin digit_index = 3'd0; digit_x = digits_x; end

        // Leftmost digit on screen is the ten-thousands digit
        case (digit_index)
            3'd0:    digit_value = inside_hi_digits ? hi_bcd[19:16] : score_bcd[19:16];
            3'd1:    digit_value = inside_hi_digits ? hi_bcd[15:12] : score_bcd[15:12];
            3'd2:    digit_value = inside_hi_digits ? hi_bcd[11:8]  : score_bcd[11:8];
            3'd3:    digit_value = inside_hi_digits ? hi_bcd[7:4]   : score_bcd[7:4];
            default: digit_value = inside_hi_digits ? hi_bcd[3:0]   : score_bcd[3:0];
        endcase
    end

    // Divide by 2 to draw the 5x7 font at 2x size
    digit_font font (.digit(digit_value), .row(digits_y[3:1]), .col(digit_x[3:1]), .pixel(digit_pixel));

    // "HI" image is 65x40, so read every other pixel to draw it at half size (32x20)
    wire inside_hi_text;
    wire [9:0] hi_x_in, hi_y_in;
    wire [11:0] hi_color;

    assign inside_hi_text = (pixel_x >= HI_X) && (pixel_x < HI_X + 10'd32) && (pixel_y >= HI_Y) && (pixel_y < HI_Y + 10'd20);
    assign hi_x_in = inside_hi_text ? pixel_x - HI_X : 10'd0;
    assign hi_y_in = inside_hi_text ? pixel_y - HI_Y : 10'd0;

    hi_text_rom hi_sprite (.clk(vga_clk),
        .row({hi_y_in[4:0], 1'b0}), // row * 2
        .col({hi_x_in[4:0], 1'b0}), // col * 2
        .color_data(hi_color)
    );

    // Delay the new signals by one clock to match the ROMs
    reg inside_obs_d, inside_cloud_d, inside_hi_text_d, digit_on_d, hi_digit_d;
    reg [2:0] obs_kind_d;

    always @(posedge vga_clk) begin
        if (rst) begin
            inside_obs_d <= 1'b0;
            inside_cloud_d <= 1'b0;
            inside_hi_text_d <= 1'b0;
            digit_on_d <= 1'b0;
            hi_digit_d <= 1'b0;
            obs_kind_d <= CACTUS1;
        end else begin
            inside_obs_d <= inside_obs;
            inside_cloud_d <= inside_cloud;
            inside_hi_text_d <= inside_hi_text;
            digit_on_d <= inside_digits && digit_pixel;
            hi_digit_d <= inside_hi_digits;
            obs_kind_d <= obs_kind;
        end
    end

    // Select the color of the obstacle at this pixel
    reg [11:0] obs_color;
    always @* begin
        case (obs_kind_d)
            CACTUS1: obs_color = cactus1_color;
            CACTUS2: obs_color = cactus2_color;
            CACTUS3: obs_color = cactus3_color;
            BIG1:    obs_color = big1_color;
            BIG2:    obs_color = big2_color;
            PTERO:   obs_color = ptero1_color;
            default: obs_color = ptero2_color;
        endcase
    end

    // Delay signals by one clock to match the ROMs (they output color one clock after the address)
    reg inside_dino_d;
    reg inside_ground_d;
    reg display_area_d;
    reg [2:0] pose_d;
    reg [1:0] game_state_d;

    always @(posedge vga_clk) begin
        if (rst) begin
            inside_dino_d <= 1'b0;
            inside_ground_d <= 1'b0;
            display_area_d <= 1'b0;
            pose_d <= POSE_STAND;
            game_state_d <= START;
        end else begin
            inside_dino_d <= inside_dino;
            inside_ground_d <= inside_ground;
            display_area_d <= display_area;
            pose_d <= pose;
            game_state_d <= game_state;
        end
    end

    // Select matching color & transparency key
    reg [11:0] selected_color, selected_key; 

    always @* begin
        selected_color = stand_color;
        selected_key = STAND_KEY;
        case (pose_d)
            POSE_RUN2:  begin selected_color = run2_color;  selected_key = RUN2_KEY;  end
            POSE_RUN3:  begin selected_color = run3_color;  selected_key = RUN3_KEY;  end
            POSE_DUCK1: begin selected_color = duck1_color; selected_key = DUCK1_KEY; end
            POSE_DUCK2: begin selected_color = duck2_color; selected_key = DUCK2_KEY; end
            default:    begin selected_color = stand_color; selected_key = STAND_KEY; end
        endcase

        if (game_state_d == START) begin
            // Start screen: show the full start screen image
            rgb = start_color;
        end else if (game_state_d == END) begin
            // End screen: show the full end screen image, with the score on top
            rgb = end_color;
            if (inside_hi_text_d && (hi_color != HI_KEY))
                rgb = HI_COLOR;
            if (digit_on_d)
                rgb = hi_digit_d ? HI_COLOR : SCORE_COLOR;
        end else begin
            // Game screen: white background, then clouds, ground line, obstacles, dino, and score on top
            rgb = 12'hFFF;
            if (inside_cloud_d && (cloud_color != CLOUD_KEY))
                rgb = cloud_color;
            if (inside_ground_d && (ground_color != GROUND_KEY))
                rgb = ground_color;
            if (inside_obs_d && (obs_color != OBS_KEY))
                rgb = obs_color;
            if (inside_dino_d && (selected_color != selected_key))
                rgb = selected_color;
            if (inside_hi_text_d && (hi_color != HI_KEY))
                rgb = HI_COLOR;
            if (digit_on_d)
                rgb = hi_digit_d ? HI_COLOR : SCORE_COLOR;
        end
        
        if (!display_area_d)
            rgb = 12'h000;
    end
    // ---------------------------------------------------
    // Collision check 
    // ---------------------------------------------------
    // A hit is when the dino and an obstacle both draw a solid pixel at the same spot
    // White pixels are skipped because they are just the light outline around each image (can't be seen on the white background)
    wire dino_solid, obs_solid;
    assign dino_solid = inside_dino_d && (selected_color != selected_key) && (selected_color != 12'hFFF);
    assign obs_solid = inside_obs_d && (obs_color != OBS_KEY) && (obs_color != 12'hFFF);

    always @(posedge vga_clk) begin
        if (rst)
            collision <= 1'b0;
        else
            collision <= (game_state_d == GAME) && display_area_d && dino_solid && obs_solid;
    end

    assign red = rgb[11:8];
    assign green = rgb[7:4];
    assign blue = rgb[3:0];
endmodule
