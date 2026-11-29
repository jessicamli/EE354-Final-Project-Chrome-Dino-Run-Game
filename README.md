# Chrome Dino Run Game
EE354 Final Project  
Team Members: Jessica Li and Aditi Kelkar

- Content will be displayed on a 640x480 monitor 


Jessica's Progress Notes:

11/12:
- Created 12 bit roms from the PNGs using py script so sprites can be displayed via FPGA (all but ground line, numbers for score)
- Wrote script to render dinosaur (simply standing); haven't tested yet

11/18:
- Got display working (white background w/ dino on the left middle of screen)
- Currently: dino defaults to standing when no button is pushed; when BtnR is held down, dino "runs" (switches between dino2 and dino3 images)
- Added groundline PNG & ROM
- Created PNGS for START and END screens

11/28:
- Checked that updated clock divider works
- Implemented dino jumping (BtnU) and ducking (BtnD)
- Display groundline & check that it looks proportionally correct to existing dinosaur  
- Get rid of BtnR (defualt of dino should be running, not standing; standing image should only be used for static display)
- Added START screen 

- Jessica's Remaining tasks: 
    - Upload testbenches to Github
    - Look into making groundline move along with running dino
    - Add END screens (waiting on collision behavior before END screen can be added)