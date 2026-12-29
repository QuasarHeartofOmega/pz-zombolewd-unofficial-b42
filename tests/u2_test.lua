-- u2: one-shot scene latch, explicit-false tag filter, patch marker.
local H = dofile("tests/harness.lua")
local C = H.ZLCompat

H.check(C.PATCH == H.PATCH, "u2 marker matches PATCH_VERSION.txt")
local s = { ended = false }
H.check(C.claim(s) == true, "first claim wins")
H.check(C.claim(s) == false, "second claim refused")
H.check(C.claim(nil) == false, "nil scene refused")
H.check(C.claim({}) == true, "fresh scene claimable")
H.check(C.tagsAll(nil) == true, "nil means all tags required")
H.check(C.tagsAll(false) == false, "explicit false survives")
H.check(C.tagsAll(true) == true, "explicit true survives")
H.finish()
