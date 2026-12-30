-- u4: frame-rate independent deltas, nearest-zombie pick, cache TTL, identity, patch marker.
local H = dofile("tests/harness.lua")
local C = H.ZLCompat

H.check(C.PATCH == H.PATCH, "u4 marker matches PATCH_VERSION.txt")
H.check(C.frameDelta(1, 1000/60) == 1, "60fps tick keeps u3 magnitude")
H.check(C.frameDelta(1, 1000/30) == 2, "30fps tick doubles per-tick delta")
H.check(C.frameDelta(1, 0) == 0, "first tick no delta")
H.check(C.frameDelta(1, 5000) == C.frameDelta(1, 250), "dt clamped at 250ms")
H.check(C.frameDelta(0/0, 16) == 0, "nan rate refused")
local c = { {x=0.9,y=0,id=2}, {x=0.1,y=0,id=1}, {x=5,y=5,id=0} }
H.check(C.pickNear(c, 0, 0, 0.5).id == 1, "nearest wins")
H.check(C.pickNear({{x=0,y=0,id=9},{x=0,y=0,id=3}}, 0, 0, 0.5).id == 3, "tie by id")
H.check(C.pickNear(c, 9, 9, 0.5) == nil, "none in range")
H.check(C.cacheFresh({at=100}, 500, 1000) == true, "fresh entry")
H.check(C.cacheFresh({at=100}, 1200, 1000) == false, "stale entry")
H.check(C.cacheFresh(nil, 0, 1000) == false, "nil entry")
H.check(C.sameIdentity("u",1,"u",1) == true, "identity match")
H.check(C.sameIdentity("u",1,"u",2) == false, "generation change refused")
H.check(C.sameIdentity(nil,nil,nil,nil) == true, "non-alife nil identity")
H.finish()
