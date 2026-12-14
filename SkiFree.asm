 ======================================================================
# skifree.asm - SkiFree (1991) tribute for MARS: real-time skiing game
#
# TWO MARS tools must be set up (Tools menu), both pressed "Connect to MIPS":
# 1) Bitmap Display : Unit width/height 8, Display width/height 512 x 512,
# Base address 0x10008000 ($gp) (64 x 64 units)
# 2) Keyboard and Display MMIO Simulator : click in the LOWER (keyboard) box
# and type there while the game runs. (The seed question
# at the start is answered in the Run I/O console.)
#
# Keys: a = turn left d = turn right s = straight down q = quit
# r = ski again after the Yeti catches you. Other keys are ignored.
# Straight down is fastest (3 units/tick); sharper turns are slower (2, 1).
# Trees and rocks make you crash (you stop for 10 ticks, steering locked).
# Moguls launch you into a jump (+20 style points, obstacles can't hit you).
# After 600 m the Yeti appears at the top and chases you: stay fast, or be eaten!
#
# Calling convention: args in $a0-$a3, results in $v0 ($v1), $t0-$t9 scratch,
# $s0-$s7 and $ra saved on the stack by any procedure that needs them.
# ======================================================================
.data
pen_color: .word 0
rng_state: .word 1
sx: .word 32 # skier x (centre column); skier row is fixed at y = 14
dirv: .word 0 # -2 hard left, -1 left, 0 down, 1 right, 2 hard right
crash_t: .word 0 # ticks left lying in the snow
jump_t: .word 0 # ticks left in the air
dist: .word 0 # distance skied (metres)
style: .word 0 # style points from jumps
spawn_acc: .word 0 # scrolled units since the last obstacle row
yeti_on: .word 0
yx: .word 0 # Yeti top-left corner
yy: .word 0
over_flag: .word 0 # 1 = caught by the Yeti
obs_x: .space 96 # 24 obstacles: x, y, type (0 none, 1 tree, 2 rock, 3 mogul)
obs_y: .space 96
obs_t: .space 96
obj_w: .word 0,5,4,6 # width and height by type
obj_h: .word 0,7,3,2
speed_tab: .word 3,2,1 # units per tick for |dir| = 0, 1, 2
inbuf: .space 16
font: .byte 7,5,5,5,7, 2,6,2,2,7, 7,1,7,4,7, 7,1,7,1,7, 5,5,7,1,1 # 0 1 2 3 4
.byte 7,4,7,1,7, 7,4,7,5,7, 7,1,1,1,1, 7,5,7,5,7, 7,5,7,1,7 # 5 6 7 8 9
.byte 2,5,7,5,5, 1,1,1,5,7, 7,5,5,7,1, 5,5,6,5,5 # A J Q K
# 8-pixel-wide sprites, one byte per row, leftmost pixel = bit 7
spr_tree: .byte 0x20,0x70,0x70,0xF8,0xF8
spr_rock: .byte 0x60,0xF0,0xF0
spr_mogul: .byte 0x78,0xFC
spr_yeti: .byte 0x70,0xF8,0xF8,0xF8,0xF8,0x50,0x50
spr_body: .byte 0x10,0x38
spr_skis: .byte 0x28,0x50,0xA0,0xA0 # hard left
.byte 0x28,0x28,0x50,0x50 # left
.byte 0x28,0x28,0x28,0x28 # straight down
.byte 0x28,0x28,0x14,0x14 # right
.byte 0x28,0x14,0x0A,0x0A # hard right

msg_intro: .ascii "\n=== SKIFREE ===\n"
.ascii "Ski down the mountain! Keys (type in the MMIO keyboard box):\n"
.ascii "a = left, d = right, s = straight down (fastest), q = quit.\n"
.ascii "Trees and rocks crash you; moguls give a jump.\n"
.ascii "Beware: after 600 m the Yeti chases you. Stay fast!\n"
.asciiz "Same seed = same mountain.\n\n"
msg_seed: .asciiz "Enter a mountain seed (1-999999, or 0 to use the clock): "
msg_go: .asciiz "Go! (click the lower box of the MMIO keyboard window and use a/d/s/q)\n"
msg_tree: .asciiz "Ouch! You hit a tree.\n"
msg_rock: .asciiz "Ouch! You hit a rock.\n"
msg_jump: .asciiz "Jump! +20 style points.\n"
msg_yeti: .asciiz "The Yeti appears!\n"
msg_eaten: .asciiz "The Yeti caught you!\n"
msg_stop: .asciiz "You stopped skiing.\n"
msg_dist: .asciiz "Distance: "
msg_m: .asciiz " m Style: "
msg_retry: .asciiz "Press r to ski again or q to quit (in the MMIO keyboard box).\n"
msg_bye: .asciiz "Thanks for skiing!\n"
msg_invalid:.asciiz "Invalid input. Please enter a whole number from "
msg_to: .asciiz " to "
msg_dot: .asciiz ".\n"
msg_nl: .asciiz "\n"

# ----------------------------------------------------------------------
.text
.globl main
main:
la $a0, msg_intro
jal print_str
jal ask_seed
la $a0, msg_go
jal print_str
new_run:
jal init_run
run_loop: # ---- one game tick ----
jal poll_key # 1. keyboard
move $a0, $v0
jal handle_key
bnez $v0, quit_run
jal compute_speed # 2. speed from direction / crash
move $s0, $v0
move $a0, $s0
jal move_skier # 3. sideways movement
move $a0, $s0
jal scroll_world # 4. mountain scrolls, new obstacles
jal check_obstacles # 5. collisions
move $a0, $s0
jal update_yeti # 6. Yeti chase; v0 = 1 if caught
bnez $v0, eaten
jal draw_scene # 7. draw and wait
jal pause
j run_loop
quit_run:
la $a0, msg_stop
jal print_str
jal print_score
j say_bye
eaten: li $t0, 1
sw $t0, over_flag
jal draw_scene # red bar along the bottom
la $a0, msg_eaten
jal print_str
jal print_score
la $a0, msg_retry
jal print_str
wait_key:
jal poll_key
li $t0, 114 # 'r'
beq $v0, $t0, new_run
li $t0, 113 # 'q'
beq $v0, $t0, say_bye
jal pause
j wait_key
say_bye:la $a0, msg_bye
jal print_str
li $v0, 10
syscall

# ======================= GAME LOGIC ===================================
# ask_seed: read the mountain seed; 0 means "use the system clock" (MARS syscall 30)
ask_seed:
addiu $sp, $sp, -4
sw $ra, 0($sp)
la $a0, msg_seed
li $a1, 0
li $a2, 999999
jal read_number
bnez $v0, as_store
li $v0, 30 # time: low 32 bits in $a0
syscall
move $v0, $a0
as_store:
sw $v0, rng_state
lw $ra, 0($sp)
addiu $sp, $sp, 4
jr $ra

# rand_range(a0 = n) -> v0 in [0, n): linear congruential generator
rand_range:
lw $t0, rng_state
li $t1, 1103515245
mul $t0, $t0, $t1
addiu $t0, $t0, 12345
sw $t0, rng_state
srl $t1, $t0, 16
andi $t1, $t1, 0x7fff
divu $t1, $a0
mfhi $v0
jr $ra

# poll_key -> v0 = ASCII code of the key typed since the last call (lower-cased), or 0.
# Memory-mapped keyboard: 0xffff0000 = ready bit, 0xffff0004 = received character.
poll_key:
# KEY_BODY
li $t0, 0xffff0000
lw $t1, 0($t0)
andi $t1, $t1, 1
beqz $t1, pk_none # nothing typed this tick
lw $v0, 4($t0) # reading clears the ready bit
ori $v0, $v0, 0x20 # accept CAPITAL letters too
jr $ra
pk_none:li $v0, 0
jr $ra

# pause: frame delay (MARS sleep syscall, 60 ms)
pause:
# PAUSE_BODY
li $a0, 60
li $v0, 32
syscall
jr $ra

# init_run: reset all state, empty the obstacle table, pre-fill the slope
init_run:
addiu $sp, $sp, -8
sw $ra, 4($sp)
sw $s0, 0($sp)
li $t0, 32
sw $t0, sx
sw $zero, dirv
sw $zero, crash_t
sw $zero, jump_t
sw $zero, dist
sw $zero, style
sw $zero, spawn_acc
sw $zero, yeti_on
sw $zero, over_flag
la $t0, obs_t
li $t1, 24
ir_clear:
sw $zero, 0($t0)
addiu $t0, $t0, 4
addiu $t1, $t1, -1
bgtz $t1, ir_clear
li $s0, 24 # rows of obstacles at y = 24, 29, ... 64
ir_fill:li $t0, 64
bgt $s0, $t0, ir_done
move $a0, $s0
jal spawn_row
addiu $s0, $s0, 5
j ir_fill
ir_done:lw $s0, 0($sp)
lw $ra, 4($sp)
addiu $sp, $sp, 8
jr $ra

# handle_key(a0 = key) -> v0 = 1 if the player quit. Steering is locked while crashed.
handle_key:
li $v0, 0
li $t0, 113 # 'q'
beq $a0, $t0, hk_quit
lw $t1, crash_t
bgtz $t1, hk_done # crashed: ignore steering
lw $t2, dirv
li $t0, 97 # 'a'
beq $a0, $t0, hk_left
li $t0, 100 # 'd'
beq $a0, $t0, hk_right
li $t0, 115 # 's'
beq $a0, $t0, hk_straight
jr $ra # any other key: ignored
hk_left:addiu $t2, $t2, -1
li $t3, -2
bge $t2, $t3, hk_store
move $t2, $t3 # clamp at hard left
j hk_store
hk_right:
addiu $t2, $t2, 1
li $t3, 2
ble $t2, $t3, hk_store
move $t2, $t3 # clamp at hard right
j hk_store
hk_straight:
li $t2, 0
hk_store:
sw $t2, dirv
hk_done:jr $ra
hk_quit:li $v0, 1
jr $ra

# compute_speed -> v0 = units scrolled this tick (0 while crashed)
compute_speed:
lw $t0, crash_t
blez $t0, cs_run
addiu $t0, $t0, -1
sw $t0, crash_t
li $v0, 0
jr $ra
cs_run: lw $t1, dirv
bgez $t1, cs_abs
subu $t1, $zero, $t1 # |dir|
cs_abs: sll $t1, $t1, 2
la $t2, speed_tab
addu $t2, $t2, $t1
lw $v0, 0($t2)
jr $ra

# move_skier(a0 = speed): sideways by dir while moving; clamp to 3..60
move_skier:
beqz $a0, ms_done
lw $t0, sx
lw $t1, dirv
addu $t0, $t0, $t1
li $t2, 3
bge $t0, $t2, ms_hi
move $t0, $t2
ms_hi: li $t2, 60
ble $t0, $t2, ms_st
move $t0, $t2
ms_st: sw $t0, sx
ms_done:jr $ra

# scroll_world(a0 = speed): obstacles move up, off-screen ones are freed,
# distance grows, and a new obstacle row appears every 5 units of scrolling
scroll_world:
addiu $sp, $sp, -12
sw $ra, 8($sp)
sw $s0, 4($sp)
sw $s1, 0($sp)
move $s0, $a0
li $s1, 0
sw_loop:li $t0, 24
bge $s1, $t0, sw_adv
sll $t1, $s1, 2
la $t2, obs_t
addu $t2, $t2, $t1
lw $t3, 0($t2)
beqz $t3, sw_next # empty slot
la $t4, obs_y
addu $t4, $t4, $t1
lw $t5, 0($t4)
subu $t5, $t5, $s0
sw $t5, 0($t4)
li $t6, -8
bge $t5, $t6, sw_next
sw $zero, 0($t2) # scrolled off the top: free the slot
sw_next:addiu $s1, $s1, 1
j sw_loop
sw_adv: lw $t0, dist
addu $t0, $t0, $s0
sw $t0, dist
lw $t1, spawn_acc
addu $t1, $t1, $s0
sw_spawn:
li $t2, 5
blt $t1, $t2, sw_end
addiu $t1, $t1, -5
sw $t1, spawn_acc
li $a0, 64 # new row just below the screen
jal spawn_row
lw $t1, spawn_acc
j sw_spawn
sw_end: sw $t1, spawn_acc
lw $s1, 0($sp)
lw $s0, 4($sp)
lw $ra, 8($sp)
addiu $sp, $sp, 12
jr $ra

# spawn_row(a0 = y): 0, 1 or 2 random obstacles on this row
spawn_row:
addiu $sp, $sp, -12
sw $ra, 8($sp)
sw $s0, 4($sp)
sw $s1, 0($sp)
move $s0, $a0
li $a0, 3
jal rand_range
move $s1, $v0 # how many
sr_loop:blez $s1, sr_done
move $a0, $s0
jal spawn_one
addiu $s1, $s1, -1
j sr_loop
sr_done:lw $s1, 0($sp)
lw $s0, 4($sp)
lw $ra, 8($sp)
addiu $sp, $sp, 12
jr $ra

# spawn_one(a0 = y): put a random obstacle (50% tree, 20% rock, 30% mogul) in a free slot
spawn_one:
addiu $sp, $sp, -12
sw $ra, 8($sp)
sw $s0, 4($sp)
sw $s1, 0($sp)
move $s0, $a0
li $s1, 0
so_find:li $t0, 24
bge $s1, $t0, so_done # table full: skip
sll $t1, $s1, 2
la $t2, obs_t
addu $t2, $t2, $t1
lw $t3, 0($t2)
beqz $t3, so_free
addiu $s1, $s1, 1
j so_find
so_free:li $a0, 59
jal rand_range # x
sll $t1, $s1, 2
la $t2, obs_x
addu $t2, $t2, $t1
sw $v0, 0($t2)
li $a0, 10
jal rand_range # type roll
move $t0, $v0
li $t3, 1 # tree
li $t4, 5
blt $t0, $t4, so_set
li $t3, 2 # rock
li $t4, 7
blt $t0, $t4, so_set
li $t3, 3 # mogul
so_set: sll $t1, $s1, 2
la $t2, obs_t
addu $t2, $t2, $t1
sw $t3, 0($t2)
la $t2, obs_y
addu $t2, $t2, $t1
sw $s0, 0($t2)
so_done:lw $s1, 0($sp)
lw $s0, 4($sp)
lw $ra, 8($sp)
addiu $sp, $sp, 12
jr $ra

# hits_skier(a0 = x, a1 = y, a2 = w, a3 = h) -> v0 = 1 if that box overlaps the skier's
# box (columns sx-1..sx+1, rows 14..19)
hits_skier:
lw $t0, sx
addiu $t1, $t0, 2
bge $a0, $t1, hs_no # box starts right of the skier
addu $t2, $a0, $a2
addiu $t1, $t0, -1
ble $t2, $t1, hs_no # box ends left of the skier
li $t1, 20
bge $a1, $t1, hs_no # box starts below the skier
addu $t2, $a1, $a3
li $t1, 14
ble $t2, $t1, hs_no # box ends above the skier
li $v0, 1
jr $ra
hs_no: li $v0, 0
jr $ra

# check_obstacles: tree/rock -> crash, mogul -> jump (+20). The obstacle that was hit is removed.
check_obstacles:
addiu $sp, $sp, -12
sw $ra, 8($sp)
sw $s0, 4($sp)
sw $s1, 0($sp)
lw $t0, jump_t
blez $t0, co_nodec
addiu $t0, $t0, -1
sw $t0, jump_t
co_nodec:
lw $t0, crash_t
bgtz $t0, co_done # lying down or airborne: nothing can hit us
lw $t0, jump_t
bgtz $t0, co_done
li $s0, 0
co_loop:li $t0, 24
bge $s0, $t0, co_done
sll $t1, $s0, 2
la $t2, obs_t
addu $t2, $t2, $t1
lw $s1, 0($t2) # type
beqz $s1, co_next
la $t3, obs_x
addu $t3, $t3, $t1
lw $a0, 0($t3)
la $t3, obs_y
addu $t3, $t3, $t1
lw $a1, 0($t3)
sll $t4, $s1, 2
la $t5, obj_w
addu $t5, $t5, $t4
lw $a2, 0($t5)
la $t5, obj_h
addu $t5, $t5, $t4
lw $a3, 0($t5)
jal hits_skier
beqz $v0, co_next
sll $t1, $s0, 2 # hit: free the slot
la $t2, obs_t
addu $t2, $t2, $t1
sw $zero, 0($t2)
li $t0, 3
beq $s1, $t0, co_mogul
li $t0, 10 # tree or rock: crash for 10 ticks
sw $t0, crash_t
sw $zero, dirv
li $t0, 1
beq $s1, $t0, co_tree
la $a0, msg_rock
j co_say
co_tree:la $a0, msg_tree
co_say: jal print_str
j co_done
co_mogul:
li $t0, 8 # airborne for 8 ticks
sw $t0, jump_t
lw $t0, style
addiu $t0, $t0, 20
sw $t0, style
la $a0, msg_jump
jal print_str
j co_done
co_next:addiu $s0, $s0, 1
j co_loop
co_done:lw $s1, 0($sp)
lw $s0, 4($sp)
lw $ra, 8($sp)
addiu $sp, $sp, 12
jr $ra

# update_yeti(a0 = speed) -> v0 = 1 if the Yeti caught the skier.
# Appears at the top after 600 m; then falls 3 units/tick relative to the world and
# steps one column per tick toward the skier.
update_yeti:
addiu $sp, $sp, -8
sw $ra, 4($sp)
sw $s0, 0($sp)
move $s0, $a0
lw $t0, yeti_on
bnez $t0, uy_move
lw $t1, dist
li $t2, 600
blt $t1, $t2, uy_none
li $t0, 1
sw $t0, yeti_on
li $a0, 50
jal rand_range
addiu $v0, $v0, 4
sw $v0, yx
li $t0, -8
sw $t0, yy
la $a0, msg_yeti
jal print_str
uy_none:li $v0, 0
j uy_end
uy_move:lw $t0, yy
subu $t0, $t0, $s0 # the world scrolls the Yeti up ...
addiu $t0, $t0, 3 # ... and it runs 3 units down the slope
li $t1, 14
ble $t0, $t1, uy_ys
move $t0, $t1 # never below the skier's row
uy_ys: sw $t0, yy
lw $t2, yx
lw $t3, sx
addiu $t4, $t2, 2 # Yeti centre column
blt $t4, $t3, uy_r
bgt $t4, $t3, uy_l
j uy_xs
uy_r: addiu $t2, $t2, 1
j uy_xs
uy_l: addiu $t2, $t2, -1
uy_xs: sw $t2, yx
move $a0, $t2
move $a1, $t0
li $a2, 5
li $a3, 7
jal hits_skier # v0 = caught?
uy_end: lw $s0, 0($sp)
lw $ra, 4($sp)
addiu $sp, $sp, 8
jr $ra

# print_score: "Distance: N m Style: M"
print_score:
addiu $sp, $sp, -4
sw $ra, 0($sp)
la $a0, msg_dist
jal print_str
lw $a0, dist
jal print_int
la $a0, msg_m
jal print_str
lw $a0, style
jal print_int
la $a0, msg_nl
jal print_str
lw $ra, 0($sp)
addiu $sp, $sp, 4
jr $ra

# ======================= INPUT / OUTPUT HELPERS =======================
print_str: # a0 = address of string
li $v0, 4
syscall
jr $ra
print_int: # a0 = integer
li $v0, 1
syscall
jr $ra

# parse_int(a0 = string) -> v0 = value, v1 = 1 if a clean non-negative
# integer (digits followed by newline / NUL / space), else 0.
parse_int:
li $v0, 0
li $v1, 0 # digit counter
pi_skip:lbu $t0, 0($a0)
li $t1, 32
bne $t0, $t1, pi_loop # skip leading spaces
addiu $a0, $a0, 1
j pi_skip
pi_loop:lbu $t0, 0($a0)
li $t1, 48
blt $t0, $t1, pi_end # below '0'
li $t1, 57
bgt $t0, $t1, pi_end # above '9'
addiu $t0, $t0, -48
mul $v0, $v0, 10
addu $v0, $v0, $t0
addiu $v1, $v1, 1
li $t1, 7
bge $v1, $t1, pi_bad # too many digits -> reject
addiu $a0, $a0, 1
j pi_loop
pi_end: beqz $v1, pi_bad # no digits at all
li $t1, 10
beq $t0, $t1, pi_ok
beqz $t0, pi_ok
li $t1, 32
beq $t0, $t1, pi_ok
li $t1, 13
beq $t0, $t1, pi_ok
pi_bad: li $v0, 0
li $v1, 0
jr $ra
pi_ok: li $v1, 1
jr $ra

# read_number(a0 = prompt, a1 = min, a2 = max) -> v0
# Re-prompts until the user types a whole number in [min, max].
read_number:
addiu $sp, $sp, -20
sw $ra, 16($sp)
sw $s0, 12($sp)
sw $s1, 8($sp)
sw $s2, 4($sp)
move $s0, $a0
move $s1, $a1
move $s2, $a2
rn_again:
move $a0, $s0
jal print_str
la $a0, inbuf
li $a1, 16
li $v0, 8 # read string
syscall
# ECHO_INPUT
la $a0, inbuf
jal parse_int
beqz $v1, rn_bad
blt $v0, $s1, rn_bad
bgt $v0, $s2, rn_bad
lw $s2, 4($sp) # v0 holds the answer; restore and return
lw $s1, 8($sp)
lw $s0, 12($sp)
lw $ra, 16($sp)
addiu $sp, $sp, 20
jr $ra
rn_bad: la $a0, msg_invalid
jal print_str
move $a0, $s1
jal print_int
la $a0, msg_to
jal print_str
move $a0, $s2
jal print_int
la $a0, msg_dot
jal print_str
j rn_again

# ======================= GRAPHICS LIBRARY =============================
# set_color(a0 = 0x00RRGGBB): choose the pen colour used by fill_rect etc.
set_color:
sw $a0, pen_color
jr $ra

# clear_screen(a0 = colour): fill all 64*64 units
clear_screen:
li $t0, 0x10008000
li $t1, 4096
cs_loop:sw $a0, 0($t0)
addiu $t0, $t0, 4
addiu $t1, $t1, -1
bgtz $t1, cs_loop
jr $ra

# fill_rect(a0 = x, a1 = y, a2 = width, a3 = height) in the pen colour.
# Leaf procedure (uses only $t registers); clips to the 64x64 screen.
fill_rect:
lw $t8, pen_color
move $t0, $a1 # row
addu $t1, $a1, $a3 # end row
fr_row: bge $t0, $t1, fr_done
move $t2, $a0 # column
addu $t3, $a0, $a2 # end column
fr_col: bge $t2, $t3, fr_next
bltz $t2, fr_skip # clip: x < 0
bltz $t0, fr_skip # clip: y < 0
li $t4, 64
bge $t2, $t4, fr_skip # clip: x >= 64
bge $t0, $t4, fr_skip # clip: y >= 64
sll $t5, $t0, 6 # y * 64
addu $t5, $t5, $t2 # + x
sll $t5, $t5, 2 # * 4 bytes
li $t6, 0x10008000
addu $t5, $t5, $t6
sw $t8, 0($t5)
fr_skip:addiu $t2, $t2, 1
j fr_col
fr_next:addiu $t0, $t0, 1
j fr_row
fr_done:jr $ra

# draw_bitmap(a0 = x, a1 = y, a2 = address of 5 row bytes, a3 = width in bits)
# Draws a 1-bit-per-pixel picture, 5 rows tall, MSB on the left.
draw_bitmap:
addiu $sp, $sp, -32
sw $ra, 28($sp)
sw $s0, 24($sp)
sw $s1, 20($sp)
sw $s2, 16($sp)
sw $s3, 12($sp)
sw $s4, 8($sp)
sw $s5, 4($sp)
move $s0, $a0
move $s1, $a1
move $s2, $a2
move $s3, $a3
li $s4, 0 # row
dbm_row:li $t0, 5
bge $s4, $t0, dbm_done
li $s5, 0 # column
dbm_col:bge $s5, $s3, dbm_nextrow
addu $t0, $s2, $s4
lbu $t1, 0($t0) # bits of this row
subu $t2, $s3, $s5
addiu $t2, $t2, -1 # shift = width - 1 - column
srlv $t1, $t1, $t2
andi $t1, $t1, 1
beqz $t1, dbm_skip
addu $a0, $s0, $s5
addu $a1, $s1, $s4
li $a2, 1
li $a3, 1
jal fill_rect
dbm_skip:
addiu $s5, $s5, 1
j dbm_col
dbm_nextrow:
addiu $s4, $s4, 1
j dbm_row
dbm_done:
lw $s5, 4($sp)
lw $s4, 8($sp)
lw $s3, 12($sp)
lw $s2, 16($sp)
lw $s1, 20($sp)
lw $s0, 24($sp)
lw $ra, 28($sp)
addiu $sp, $sp, 32
jr $ra

# draw_glyph(a0 = x, a1 = y, a2 = glyph 0-9 digits, 10 A, 11 J, 12 Q, 13 K)
draw_glyph:
addiu $sp, $sp, -4
sw $ra, 0($sp)
la $t0, font
mul $t1, $a2, 5
addu $a2, $t0, $t1
li $a3, 3
jal draw_bitmap
lw $ra, 0($sp)
addiu $sp, $sp, 4
jr $ra

# draw_number(a0 = x, a1 = y, a2 = value >= 0): decimal digits, 4 units apart.
# Digits are first split into a small array on the stack (least significant first).
draw_number:
addiu $sp, $sp, -40
sw $ra, 36($sp)
sw $s0, 32($sp)
sw $s1, 28($sp)
sw $s2, 24($sp)
sw $s3, 20($sp)
move $s0, $a0
move $s1, $a1
move $t0, $a2
li $s2, 0 # digit count
li $t1, 10
dn_split:
divu $t0, $t1
mfhi $t2
mflo $t0
addu $t3, $sp, $s2
sb $t2, 0($t3) # buffer lives at 0($sp)..15($sp)
addiu $s2, $s2, 1
bnez $t0, dn_split
li $s3, 0 # position, most significant digit first
dn_draw:bge $s3, $s2, dn_done
subu $t0, $s2, $s3
addiu $t0, $t0, -1
addu $t0, $sp, $t0
lbu $a2, 0($t0) # digit
sll $t1, $s3, 2
addu $a0, $s0, $t1
move $a1, $s1
jal draw_glyph
addiu $s3, $s3, 1
j dn_draw
dn_done:lw $s3, 20($sp)
lw $s2, 24($sp)
lw $s1, 28($sp)
lw $s0, 32($sp)
lw $ra, 36($sp)
addiu $sp, $sp, 40
jr $ra

# ======================= SKIFREE DRAWING ==============================
# draw_sprite(a0 = x, a1 = y, a2 = rows (bytes), a3 = height): 8-pixel-wide sprite in the pen colour
draw_sprite:
addiu $sp, $sp, -32
sw $ra, 28($sp)
sw $s0, 24($sp)
sw $s1, 20($sp)
sw $s2, 16($sp)
sw $s3, 12($sp)
sw $s4, 8($sp)
sw $s5, 4($sp)
move $s0, $a0
move $s1, $a1
move $s2, $a2
move $s3, $a3
li $s4, 0 # row
dsp_row:bge $s4, $s3, dsp_done
li $s5, 0 # column
dsp_col:li $t0, 8
bge $s5, $t0, dsp_nextrow
addu $t0, $s2, $s4
lbu $t1, 0($t0)
li $t2, 7
subu $t2, $t2, $s5
srlv $t1, $t1, $t2
andi $t1, $t1, 1
beqz $t1, dsp_skip
addu $a0, $s0, $s5
addu $a1, $s1, $s4
li $a2, 1
li $a3, 1
jal fill_rect
dsp_skip:
addiu $s5, $s5, 1
j dsp_col
dsp_nextrow:
addiu $s4, $s4, 1
j dsp_row
dsp_done:
lw $s5, 4($sp)
lw $s4, 8($sp)
lw $s3, 12($sp)
lw $s2, 16($sp)
lw $s1, 20($sp)
lw $s0, 24($sp)
lw $ra, 28($sp)
addiu $sp, $sp, 32
jr $ra

# draw_obstacle(a0 = x, a1 = y, a2 = type)
draw_obstacle:
addiu $sp, $sp, -12
sw $ra, 8($sp)
sw $s0, 4($sp)
sw $s1, 0($sp)
move $s0, $a0
move $s1, $a1
li $t0, 1
beq $a2, $t0, do_tree
li $t0, 2
beq $a2, $t0, do_rock
li $a0, 0x007890B8 # mogul: shadow, then white bump
jal set_color
move $a0, $s0
addiu $a1, $s1, 2
li $a2, 6
li $a3, 1
jal fill_rect
li $a0, 0x00F4F8FF
jal set_color
move $a0, $s0
move $a1, $s1
la $a2, spr_mogul
li $a3, 2
jal draw_sprite
j do_done
do_rock:li $a0, 0x00707880
jal set_color
move $a0, $s0
move $a1, $s1
la $a2, spr_rock
li $a3, 3
jal draw_sprite
j do_done
do_tree:li $a0, 0x001E7A3C # green canopy
jal set_color
move $a0, $s0
move $a1, $s1
la $a2, spr_tree
li $a3, 5
jal draw_sprite
li $a0, 0x006B4423 # brown trunk
jal set_color
addiu $a0, $s0, 2
addiu $a1, $s1, 5
li $a2, 1
li $a3, 2
jal fill_rect
do_done:lw $s1, 0($sp)
lw $s0, 4($sp)
lw $ra, 8($sp)
addiu $sp, $sp, 12
jr $ra

# draw_skier: red body + dark skis (angle follows dir); lying down when crashed;
# raised with a shadow when jumping
draw_skier:
addiu $sp, $sp, -12
sw $ra, 8($sp)
sw $s0, 4($sp)
sw $s1, 0($sp)
lw $s0, sx
addiu $s0, $s0, -3 # sprite left edge
li $s1, 14 # sprite top
lw $t0, crash_t
bgtz $t0, dk_crash
lw $t0, jump_t
blez $t0, dk_draw
li $a0, 0x007890B8 # shadow on the snow
jal set_color
addiu $a0, $s0, 2
li $a1, 20
li $a2, 3
li $a3, 1
jal fill_rect
addiu $s1, $s1, -3 # airborne
dk_draw:li $a0, 0x00D02020
jal set_color
move $a0, $s0
move $a1, $s1
la $a2, spr_body
li $a3, 2
jal draw_sprite
li $a0, 0x00202020
jal set_color
lw $t0, dirv
addiu $t0, $t0, 2
sll $t0, $t0, 2 # 4 bytes per ski pattern
la $a2, spr_skis
addu $a2, $a2, $t0
move $a0, $s0
addiu $a1, $s1, 2
li $a3, 4
jal draw_sprite
j dk_done
dk_crash:
li $a0, 0x00D02020 # skier lying in the snow
jal set_color
addiu $a0, $s0, 1
li $a1, 16
li $a2, 5
li $a3, 2
jal fill_rect
li $a0, 0x00202020
jal set_color
move $a0, $s0
li $a1, 18
li $a2, 7
li $a3, 1
jal fill_rect
dk_done:lw $s1, 0($sp)
lw $s0, 4($sp)
lw $ra, 8($sp)
addiu $sp, $sp, 12
jr $ra

# draw_yeti: white body with two dark eyes at (yx, yy)
draw_yeti:
addiu $sp, $sp, -4
sw $ra, 0($sp)
li $a0, 0x00FFFFFF
jal set_color
lw $a0, yx
lw $a1, yy
la $a2, spr_yeti
li $a3, 7
jal draw_sprite
li $a0, 0x00202020
jal set_color
lw $a0, yx
addiu $a0, $a0, 1
lw $a1, yy
addiu $a1, $a1, 1
li $a2, 1
li $a3, 1
jal fill_rect
lw $a0, yx
addiu $a0, $a0, 3
lw $a1, yy
addiu $a1, $a1, 1
li $a2, 1
li $a3, 1
jal fill_rect
lw $ra, 0($sp)
addiu $sp, $sp, 4
jr $ra

# draw_hud: top strip with distance (white, left) and style points (gold, right);
# red square while crashed; red bar along the bottom once the Yeti has caught you
draw_hud:
addiu $sp, $sp, -4
sw $ra, 0($sp)
li $a0, 0x00102030
jal set_color
li $a0, 0
li $a1, 0
li $a2, 64
li $a3, 8
jal fill_rect
li $a0, 0x00FFFFFF
jal set_color
li $a0, 2
li $a1, 1
lw $a2, dist
jal draw_number
li $a0, 0x00F0D020
jal set_color
li $a0, 44
li $a1, 1
lw $a2, style
jal draw_number
lw $t0, crash_t
blez $t0, dh_over
li $a0, 0x00D03030
jal set_color
li $a0, 30
li $a1, 1
li $a2, 5
li $a3, 5
jal fill_rect
dh_over:lw $t0, over_flag
beqz $t0, dh_done
li $a0, 0x00D03030
jal set_color
li $a0, 0
li $a1, 58
li $a2, 64
li $a3, 6
jal fill_rect
dh_done:lw $ra, 0($sp)
addiu $sp, $sp, 4
jr $ra

# draw_scene: snow, obstacles, skier, Yeti, HUD
draw_scene:
addiu $sp, $sp, -8
sw $ra, 4($sp)
sw $s0, 0($sp)
li $a0, 0x00BCD0EC
jal clear_screen
li $s0, 0
ds_obs: li $t0, 24
bge $s0, $t0, ds_skier
sll $t1, $s0, 2
la $t2, obs_t
addu $t2, $t2, $t1
lw $a2, 0($t2)
beqz $a2, ds_next
la $t3, obs_x
addu $t3, $t3, $t1
lw $a0, 0($t3)
la $t3, obs_y
addu $t3, $t3, $t1
lw $a1, 0($t3)
jal draw_obstacle
ds_next:addiu $s0, $s0, 1
j ds_obs
ds_skier:
jal draw_skier
lw $t0, yeti_on
beqz $t0, ds_hud
jal draw_yeti
ds_hud: jal draw_hud
# FRAME_DONE
lw $s0, 0($sp)
lw $ra, 4($sp)
addiu $sp, $sp, 8
jr $ra

