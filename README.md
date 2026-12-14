# SkiFreeMips

A small SkiFree-inspired game written in MIPS assembly for the MARS simulator. The game draws directly to the MARS Bitmap Display and reads controls through the Keyboard and Display MMIO Simulator. No external bitmap image is needed; sprites are drawn by the program.

## Requirements

- MARS MIPS simulator
- `SkiFree.asm`

## Setup and run

1. Open `SkiFree.asm` in MARS.
2. From **Tools**, open **Bitmap Display** and set:
   - **Unit width**: `8`
   - **Unit height**: `8`
   - **Display width**: `512`
   - **Display height**: `512`
   - **Base address**: `$gp` (`0x10008000`)
3. Click **Connect to MIPS** in the Bitmap Display window.
4. From **Tools**, open **Keyboard and Display MMIO Simulator** and click **Connect to MIPS** there too.
5. Assemble and run `SkiFree.asm`. Enter a mountain seed (`1`–`999999`) in the **Run I/O** console when prompted. Use `0` for a time-based seed; entering the same nonzero seed generates the same mountain.
6. Click in the **lower keyboard box** of the Keyboard and Display MMIO Simulator and type the game controls there while it runs. The Run I/O console is only for the initial seed and game messages.

The bitmap is 512 by 512 pixels, with 8 by 8 pixel units, so the display contains a 64 by 64 grid. The program writes its pixels at `$gp` / `0x10008000`.

## How to play

- `a` — turn left
- `d` — turn right
- `s` — straighten out and ski downhill fastest
- `q` — quit
- `r` — ski again after the Yeti catches you

Steering further left or right makes you ski more slowly. Avoid trees and rocks: a collision makes you crash for 10 ticks, during which steering is locked. Moguls launch you into a jump and award 20 style points. After 600 metres, the Yeti begins chasing you—keep moving quickly to stay ahead.

Your distance and style score are printed when you quit or are caught. Enjoy the run!
