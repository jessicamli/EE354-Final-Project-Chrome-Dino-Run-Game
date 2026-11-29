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
    parameter [11:0] GROUND_KEY = 12'h474  // For green background
)(
    input  wire vga_clk,
    input  wire rst,
    input  wire  display_area,
    input  wire [9:0] pixel_x,
    input  wire [9:0] pixel_y,
    input  wire [2:0] dino_pose,
    input  wire [9:0] jump_height,
    input  wire [1:0] game_state,
    output wire [3:0] red,
    output wire [3:0] green,
    output wire [3:0] blue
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

    // Get colors from the sprite ROMs
    wire [11:0] stand_color, run2_color, run3_color, duck1_color, duck2_color;
    wire [11:0] ground_color, start_color;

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
        .col(inside_ground ? pixel_x : 10'd0),
        .color_data(ground_color)
    );
    startscreen_rom start_sprite (.clk(vga_clk),
        .row((pixel_y < 10'd480) ? pixel_y[8:0] : 9'd0),
        .col((pixel_x < 10'd640) ? pixel_x : 10'd0),
        .color_data(start_color)
    );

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
        end else begin
            // Game screen: white background, then ground line, then dino on top
            rgb = 12'hFFF;
            if (inside_ground_d && (ground_color != GROUND_KEY))
                rgb = ground_color;
            if (inside_dino_d && (selected_color != selected_key))
                rgb = selected_color;
        end
        
        if (!display_area_d)
            rgb = 12'h000;
    end
    assign red = rgb[11:8];
    assign green = rgb[7:4];
    assign blue = rgb[3:0];
endmodule
