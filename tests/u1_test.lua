-- u1: reach gate, realign deadzone, bounded wait, drain-on-completion-only.
local H = dofile("tests/harness.lua")
local C = H.ZLCompat

H.check(C.PATCH == H.PATCH, "patch marker matches PATCH_VERSION.txt")
H.check(select(1, C.reach(10, 10, 0, 10.5, 10, 0)) == true, "adjacent target allowed")
H.check(select(2, C.reach(10, 10, 0, 60, 60, 0)) == "far", "kilometre target refused")
H.check(select(2, C.reach(10, 10, 0, 10, 10, 1)) == "zlevel", "other floor refused")
H.check(select(2, C.reach(10, 10, 0, nil, 10, 0)) == "nil", "nil target refused")
H.check(select(1, C.reach(10, 10, 0, 11.5, 10, 0)) == true, "boundary 1.5 allowed")
H.check(select(1, C.reach(10, 10, 0, 11.6, 10, 0)) == false, "just over boundary refused")

H.check(C.realignMode(10, 10, 10.1, 10.1) == "none", "sub-deadzone drift untouched")
H.check(C.realignMode(10, 10, 10.5, 10) == "glide", "medium drift glides")
H.check(C.realignMode(10, 10, 12, 10) == "snap", "large drift snaps")
H.check(C.glideStep(10, 11) > 10 and C.glideStep(10, 11) < 11, "glide is interpolation")

H.check(C.waitExpired(0) == false, "fresh wait continues")
H.check(C.waitExpired(250) == false, "at limit still continues")
H.check(C.waitExpired(251) == true, "past limit releases the actor")

H.check(C.mayDrain(true, true, true, false) == true, "completed scene with trait drains")
H.check(C.mayDrain(true, true, false, true) == false, "abort never drains")
H.check(C.mayDrain(true, false, true, false) == false, "no trait never drains")
H.check(C.mayDrain(false, true, true, false) == false, "remote player never drained")
H.finish()
