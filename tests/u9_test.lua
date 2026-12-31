local H = dofile("tests/harness.lua")
local function rd(p) local f=assert(io.open(p,"r")); local s=f:read("*a"); f:close(); return s end
local mp=rd("42/media/lua/client/ZomboLewd/ZLMultiplayer.lua")
local cm=rd("42/media/lua/client/ZomboLewd/ContextMenu/ZomboLewdContextMenu.lua")
local ask=rd("42/media/lua/client/ZomboLewd/ContextMenu/ZLAskForSex.lua")
local ah=rd("42/media/lua/client/ZomboLewd/Animation/ZomboLewdAnimationHandler.lua")
local sc=rd("42/media/lua/server/ZomboLewd/ZomboLewdServerCommands.lua")
local ss=rd("42/media/lua/server/ZomboLewd/Scenes/ZomboLewdServerScene.lua")
-- u10: маркер сверяется с PATCH_VERSION.txt (как в u1-u4), а не с литералом ревизии
H.check(H.ZLCompat.PATCH==H.PATCH,"0: version marker matches PATCH_VERSION.txt")
H.check(mp:find("isLocalPlayer",1,true)~=nil,"1: ownership via engine")
H.check(mp:find("local name = obj:getUsername()",1,true)==nil,"2: username heuristic gone")
H.check(mp:find("isAnimal",1,true)~=nil,"3: animal guard")
H.check(cm:find("notAnimal",1,true)~=nil,"4: picker animal guard")
H.check(ask:find("blocked local scene",1,true)~=nil,"5: SP fallback stop")
H.check(ah:find("isRemoteActor",1,true)~=nil,"6: engine-truth in Play")
-- u10: клиентский remote-гейт считается по квадратам тем же ZLCore.inReach, что и сервер
H.check(ah:find("ZLCore.inReach(a, b)",1,true)~=nil,"7: same reach predicate")
H.check(sc:find("inReachSum(sqA",1,true)==nil,"8: ask gate unified")
H.check(sc:find("Scene.isBusy",1,true)~=nil,"9: busy gate")
-- u10: авторизация SceneEnd — строго по id участника живой сцены
H.check(sc:find("id ~= sc.p1 and id ~= sc.p2",1,true)~=nil,"10: SceneEnd auth")
H.check(ss:find("activePlayers",1,true)~=nil,"11: registry")
-- u10: единственный broadcast закрытия (closeScene) несёт id участников
H.check(ss:find("p1Id%s*=%s*sc.p1")~=nil,"12: scene end ids")
H.check(ss:find("zomboLewdNecroLease",1,true)~=nil,"13: corpse relay")
H.finish()
