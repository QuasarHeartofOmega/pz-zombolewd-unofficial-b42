-- Minimal off-game harness. ZLCompat is pure, so no PZ stubs are required.
local H = { checks = 0, failed = 0 }
function H.check(cond, name)
    H.checks = H.checks + 1
    if cond then
        print("ok   - " .. name)
    else
        H.failed = H.failed + 1
        print("FAIL - " .. name)
    end
end
function H.finish()
    print(string.format("%d checks, %d failed", H.checks, H.failed))
    if H.failed > 0 then os.exit(1) end
end
H.ZLCompat = dofile("42/media/lua/shared/ZomboLewd/ZLCompat.lua")
local pf = assert(io.open("42/PATCH_VERSION.txt", "r"))
H.PATCH = pf:read("*a"):gsub("%s", "")
pf:close()
return H
