# ANT FARM — VBXE ant colony simulator

Final release (milestone 3b). Download **ANTFARM.XEX** and run it on a VBXE-equipped Atari 8-bit.

Atari 8-bit, 64K XL/XE + VBXE (FX 1.2x core). Runs from SpartaDOS X or the FujiNet .xex launcher.

## Controls
Select screen: SELECT or joystick left/right cycles Red ants / Black ants / Battle. START or fire begins.
In the simulation: SELECT returns to the select screen. OPTION toggles a status line in the bottom of the frame (dug % and ant count, or red/black survivors in battle).

## Behaviour
* Display is 336x200 VBXE overlay, wide mode, palette 1, double buffered. The top 20% is sky and surface, the rest is sand.
* Every colony starts with the queen alone. She digs the entrance shaft and the first nursery, then lays 4 eggs from her own reserves (no food needed). All other ants hatch from there.
* Every load of sand is carried up and dropped on a mound beside the hole. The workers add a food store and more chambers.
* Food appears on the surface. Foragers bring it to a store. The queen uses one food item per egg. Brood goes egg → larva → pupa → new worker.
* Normal mode: the round restarts after 40% of the underground grid has been dug (about 12 minutes at 60 Hz, with up to 24 workers).
* Battle mode: red builds on the left half and black on the right, each founded by a lone queen. Once both sides reach 12 workers, two thirds of each side's workers attack and one third stay home to guard the nest. Attackers fight on the surface first. When the surface is clear they go down the enemy entrance, hunt the defenders and fight them in the tunnels. If all of a side's attackers die, its defenders come out to fight too. Each duel is 50/50. The winners rear up for 3 seconds, then a new round starts. Queens are never attacked. Queens wear little gold crowns.

## Display timing
The frame is drawn into the hidden buffer. The XDL address is then written in the visible part of the frame, and the program waits for a vertical blank to pass before drawing into the old buffer, so it never draws into a buffer the VBXE is still showing. There is no VBI routine.

## Build
    python3 build.py        # needs Python 3 + Pillow, and cc65 (set CC65BIN to its bin folder)
This produces build/ANTFARM.XEX. The asset loader is chunked: each 3840-byte INIT segment copies sprites and the sky strip into VBXE RAM while the file loads.

## Memory
Main RAM: code $2000-$4F14, variables up to about $6F70, MEMAC-A window at $8000-$8FFF, load buffer at $9000-$9FFF (used only while loading).
VBXE RAM: background $00000, buffers $20000/$40000, XDLs $60000, blit chains $61000/$62000, font $64000, sprites $66000, sky $6E000.

## Tunables (top of src/antfarm.s)
SPD_WORK, DIGRATE, LOAD (sand per trip), EGG_T/LARVA_T/PUPA_T, LAYGAP, FOODGAP, MOUND_MAX, DUG_TARGET, and pop_cap (24 normal / 12 battle, set in round_init).

## Testing notes
tools/emu.py is the headless harness I used: py65 CPU, a stub OS, MEMAC, the blitter (modes 0 and 1) and XDL rendering to PNG. Blits finish instantly in the harness, so blitter timing and real-hardware details are still untested.
