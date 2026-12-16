import ctypes
import hashlib
import json
import os
import sys
import tempfile
import unittest
import zipfile

BUILD_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
if BUILD_DIR not in sys.path:
    sys.path.insert(0, BUILD_DIR)

from lua_patches.core_codec import (
    APP_ROOT,
    Reader,
    crypt_ls,
    get_edition_paths,
    proto_const_strs,
)

BUNDLE_ZIP = os.path.join(APP_ROOT, "tools", "patch_bundle", "ls_patch_bundle.zip")


class TestTroopListDisplayLua(unittest.TestCase):
    def _run_vm_suite(self, edition):
        dll_path = get_edition_paths(edition)["engine_dll"]
        dll = ctypes.CDLL(dll_path)
        dll.luaL_newstate.restype = ctypes.c_void_p
        dll.luaL_openlibs.argtypes = [ctypes.c_void_p]
        dll.luaL_loadbuffer.argtypes = [
            ctypes.c_void_p,
            ctypes.c_char_p,
            ctypes.c_size_t,
            ctypes.c_char_p,
        ]
        dll.luaL_loadbuffer.restype = ctypes.c_int
        dll.lua_pcall.argtypes = [
            ctypes.c_void_p,
            ctypes.c_int,
            ctypes.c_int,
            ctypes.c_int,
        ]
        dll.lua_pcall.restype = ctypes.c_int
        dll.lua_tolstring.argtypes = [
            ctypes.c_void_p,
            ctypes.c_int,
            ctypes.POINTER(ctypes.c_size_t),
        ]
        dll.lua_tolstring.restype = ctypes.c_char_p
        dll.lua_close.argtypes = [ctypes.c_void_p]

        L = dll.luaL_newstate()
        try:
            dll.luaL_openlibs(L)

            def run_lua(src, name):
                b = src.encode("utf-8")
                rc = dll.luaL_loadbuffer(L, b, len(b), name.encode("utf-8"))
                self.assertEqual(rc, 0, f"[{edition}] load {name}: {dll.lua_tolstring(L, -1, None)}")
                rc = dll.lua_pcall(L, 0, 0, 0)
                self.assertEqual(rc, 0, f"[{edition}] pcall {name}: {dll.lua_tolstring(L, -1, None)}")

            run_lua(
                """
                WorldMapHandler = {
                    _troops = {},
                    GetMyTroops = function(self) return self._troops end,
                }
                ArmyGroupHandler = {
                    GetTempArmyPlayerTroop = function(self) return nil end,
                }
                DungeonHandler = {
                    _sessions = {},
                    GetSessionData = function(self, s) return self._sessions[s] end,
                }
                """,
                "@stubs",
            )

            with zipfile.ZipFile(BUNDLE_ZIP, "r") as zb:
                raw_uidwm = zb.read(f"{edition}/UIDataWorldMapMgr.ls")
            dec_uidwm = crypt_ls(raw_uidwm, "UIDataWorldMapMgr.ls", encrypt=False)

            rc = dll.luaL_loadbuffer(L, dec_uidwm, len(dec_uidwm), b"@UIDataWorldMapMgr.ls")
            self.assertEqual(rc, 0, f"[{edition}] load UIDataWorldMapMgr: {dll.lua_tolstring(L, -1, None)}")
            rc = dll.lua_pcall(L, 0, 0, 0)
            self.assertEqual(rc, 0, f"[{edition}] exec UIDataWorldMapMgr: {dll.lua_tolstring(L, -1, None)}")

            run_lua(
                """
                local function mkTroop(id, tag)
                    return { troop = { troopId = id, tag = tag } }
                end

                -- 1. 4 unique tags
                WorldMapHandler._troops = {
                    [1] = mkTroop(101, "dispatch_troop_1"),
                    [2] = mkTroop(102, "dispatch_troop_2"),
                    [3] = mkTroop(103, "dispatch_troop_3"),
                    [4] = mkTroop(104, "dispatch_troop_4"),
                }
                UIDataWorldMapMgr:RefreshShowTroopList()
                assert(UIDataWorldMapMgr:GetMyTroopsNum() == 4)
                assert(#UIDataWorldMapMgr.ShowTroopList == 4)
                assert(UIDataWorldMapMgr:GetCurCreateTroopTag() == "dispatch_troop_5")

                -- 2. Exact bug repro: 3 tagged + 1 empty tag -> must show 4 commanders (not 3)
                WorldMapHandler._troops = {
                    [1] = mkTroop(201, "dispatch_troop_1"),
                    [2] = mkTroop(202, "dispatch_troop_2"),
                    [3] = mkTroop(203, "dispatch_troop_3"),
                    [4] = mkTroop(204, ""),
                }
                UIDataWorldMapMgr:RefreshShowTroopList()
                assert(UIDataWorldMapMgr:GetMyTroopsNum() == 4)
                assert(#UIDataWorldMapMgr.ShowTroopList == 4)

                -- 3. Duplicate tag race: 2 troops share dispatch_troop_1
                WorldMapHandler._troops = {
                    [1] = mkTroop(301, "dispatch_troop_1"),
                    [2] = mkTroop(302, "dispatch_troop_1"),
                    [3] = mkTroop(303, "dispatch_troop_2"),
                    [4] = mkTroop(304, "dispatch_troop_3"),
                }
                UIDataWorldMapMgr:RefreshShowTroopList()
                assert(#UIDataWorldMapMgr.ShowTroopList == 4)
                local ids = {}
                for _, t in ipairs(UIDataWorldMapMgr.ShowTroopList) do
                    ids[t.troop.troopId] = true
                end
                assert(ids[301] and ids[302] and ids[303] and ids[304])

                -- 4. All 4 troops nil tag
                WorldMapHandler._troops = {
                    [1] = mkTroop(401, nil),
                    [2] = mkTroop(402, nil),
                    [3] = mkTroop(403, nil),
                    [4] = mkTroop(404, nil),
                }
                UIDataWorldMapMgr:RefreshShowTroopList()
                assert(#UIDataWorldMapMgr.ShowTroopList == 4)

                -- 5. 5 troops with mixed tags
                WorldMapHandler._troops = {
                    [1] = mkTroop(501, "dispatch_troop_1"),
                    [2] = mkTroop(502, "dispatch_troop_2"),
                    [3] = mkTroop(503, ""),
                    [4] = mkTroop(504, "dispatch_troop_4"),
                    [5] = mkTroop(505, nil),
                }
                UIDataWorldMapMgr:RefreshShowTroopList()
                assert(#UIDataWorldMapMgr.ShowTroopList == 5)

                -- 6. Empty troops
                WorldMapHandler._troops = {}
                UIDataWorldMapMgr:RefreshShowTroopList()
                assert(#UIDataWorldMapMgr.ShowTroopList == 0)
                assert(UIDataWorldMapMgr:GetCurCreateTroopTag() == "dispatch_troop_1")

                -- 7. Dungeon session != nil & missing sessionData
                DungeonHandler._sessions[99] = {
                    AllTroops = {
                        [1] = mkTroop(701, "dispatch_troop_1"),
                        [2] = mkTroop(702, "dispatch_troop_2"),
                        [3] = mkTroop(703, "dispatch_troop_3"),
                        [4] = mkTroop(704, ""),
                    }
                }
                UIDataWorldMapMgr:RefreshShowTroopList(99)
                assert(#DungeonHandler._sessions[99].ShowTroopList == 4)
                UIDataWorldMapMgr:RefreshShowTroopList(999)

                -- 8. Exact HandlePlayerTroopIndexNtf 4-troop untagged collision sequence
                --    (Troop 1 keeps "", Troops 2..4 collide with "" and get dispatch_troop_1..3)
                WorldMapHandler._troops = {}
                local function simHandlePlayerTroopIndexNtf(tid, serverTag)
                    local entry = mkTroop(tid, serverTag)
                    WorldMapHandler._troops[tid] = entry
                    for otherId, other in pairs(WorldMapHandler._troops) do
                        if other.troop.tag == serverTag and otherId ~= tid then
                            entry.troop.tag = UIDataWorldMapMgr:GetCurCreateTroopTag()
                            break
                        end
                    end
                    UIDataWorldMapMgr:RefreshShowTroopList()
                end
                simHandlePlayerTroopIndexNtf(801, "")
                simHandlePlayerTroopIndexNtf(802, "")
                simHandlePlayerTroopIndexNtf(803, "")
                simHandlePlayerTroopIndexNtf(804, "")
                assert(WorldMapHandler._troops[801].troop.tag == "")
                assert(WorldMapHandler._troops[802].troop.tag == "dispatch_troop_1")
                assert(WorldMapHandler._troops[803].troop.tag == "dispatch_troop_2")
                assert(WorldMapHandler._troops[804].troop.tag == "dispatch_troop_3")
                assert(UIDataWorldMapMgr:GetMyTroopsNum() == 4)
                assert(#UIDataWorldMapMgr.ShowTroopList == 4)
                assert(UIDataWorldMapMgr:GetCurCreateTroopTag() == "dispatch_troop_4")

                -- 9. Partial troop table (troop = {} with missing tag) is still included safely
                WorldMapHandler._troops = {
                    [1] = mkTroop(901, "dispatch_troop_1"),
                    [2] = { troop = {} },
                }
                UIDataWorldMapMgr:RefreshShowTroopList()
                assert(#UIDataWorldMapMgr.ShowTroopList == 2)
                """,
                "@verify_cases",
            )
        finally:
            dll.lua_close(L)

    def test_uidataworldmapmgr_vm_global_and_vn(self):
        for ed in ("global", "vn"):
            self._run_vm_suite(ed)

    def test_dispatch_tag_constants_and_manifest_parity(self):
        with zipfile.ZipFile(BUNDLE_ZIP, "r") as zb:
            manifest = json.loads(zb.read("_manifest.json").decode("utf-8"))
            for ed in ("global", "vn"):
                mods = manifest["editions"][ed]["modules"]
                for req_mod in ("UIDataWorldMapMgr.ls", "RssSearchHandler.ls", "AllianceBuildHandler.ls"):
                    self.assertIn(req_mod, mods)
                    raw = zb.read(f"{ed}/{req_mod}")
                    self.assertEqual(len(raw), mods[req_mod]["size"])
                    self.assertEqual(hashlib.md5(raw).hexdigest().lower(), mods[req_mod]["md5"].lower())

                for mod, expected_min in (("RssSearchHandler.ls", 2), ("AllianceBuildHandler.ls", 1)):
                    raw = zb.read(f"{ed}/{mod}")
                    dec = crypt_ls(raw, mod, encrypt=False)
                    top = Reader(dec).proto()
                    hits = []

                    def walk(p, path="0"):
                        s = proto_const_strs(p)
                        if "DispatchTroopReq" in s and "GetCurCreateTroopTag" in s and "UIDataWorldMapMgr" in s:
                            hits.append(path)
                        for i, c in enumerate(p["protos"]):
                            walk(c, f"{path}.{i}")

                    walk(top)
                    self.assertGreaterEqual(len(hits), expected_min, f"{ed}/{mod} hits={hits}")

    def _run_rss_r1_r4_vm(self, edition):
        dll_path = get_edition_paths(edition)["engine_dll"]
        dll = ctypes.CDLL(dll_path)
        dll.luaL_newstate.restype = ctypes.c_void_p
        dll.luaL_openlibs.argtypes = [ctypes.c_void_p]
        dll.luaL_loadbuffer.argtypes = [
            ctypes.c_void_p,
            ctypes.c_char_p,
            ctypes.c_size_t,
            ctypes.c_char_p,
        ]
        dll.luaL_loadbuffer.restype = ctypes.c_int
        dll.lua_pcall.argtypes = [
            ctypes.c_void_p,
            ctypes.c_int,
            ctypes.c_int,
            ctypes.c_int,
        ]
        dll.lua_pcall.restype = ctypes.c_int
        dll.lua_tolstring.argtypes = [
            ctypes.c_void_p,
            ctypes.c_int,
            ctypes.POINTER(ctypes.c_size_t),
        ]
        dll.lua_tolstring.restype = ctypes.c_char_p
        dll.lua_close.argtypes = [ctypes.c_void_p]

        L = dll.luaL_newstate()
        try:
            dll.luaL_openlibs(L)

            def run_lua(src, name):
                b = src.encode("utf-8")
                rc = dll.luaL_loadbuffer(L, b, len(b), name.encode("utf-8"))
                self.assertEqual(rc, 0, f"[{edition}] load {name}: {dll.lua_tolstring(L, -1, None)}")
                rc = dll.lua_pcall(L, 0, 0, 0)
                self.assertEqual(rc, 0, f"[{edition}] pcall {name}: {dll.lua_tolstring(L, -1, None)}")

            with tempfile.TemporaryDirectory() as td:
                cdir = td.replace("\\", "/") + "/"
                for fn in ("autofarm.on", "autofarm_r1.on", "autofarm_r2.on", "autofarm_r3.on", "autofarm_alliance.on"):
                    with open(os.path.join(td, fn), "w", encoding="ascii") as f:
                        f.write("1")
                with open(os.path.join(td, "autofarm_cfg.txt"), "w", encoding="ascii") as f:
                    f.write("MAX_KM=50\nMIN_RSS=100\nFARM_ALLIANCE=1\n")

                run_lua(
                    f"""
                    CACHE_DIR = {cdir!r}
                    eng = {{ GetCachePath = function() return CACHE_DIR end }}
                    Utils = {{
                        FileExists = function(self, p)
                            local f = io.open(p, "r")
                            if f then f:close(); return true end
                            return false
                        end,
                    }}
                    const_pb = {{ Food=1, Wood=2, Stone=3, Coin=4, Gem=5, SiegeWorkshop=10 }}
                    error_pb = {{ OK=1 }}
                    message_pb = {{ Destroyed=99, AllianceStoneMine=303 }}
                    api_module = {{ ApiSearchRssReq=1, ApiSearchNPCReq=2, ApiDispatchTroopReq=3, ApiAsMineListReq=4 }}
                    GameLoadingMgr = {{ isLogicLoadingPhaseEnd = true }}
                    _nowMs = 100000
                    GameTimer = {{ ServerTime = function() return _nowMs end }}
                    NetMessageMgr = {{ HasRequest = function() return false end }}
                    TutorialMgr = {{ IsInFTE = function() return false end }}
                    UserHandler = {{ GetAllianceId = function() return 777 end, GetPower=function() return 1000 end, GetCenterLevel=function() return 10 end }}
                    _logs = {{}}
                    function GameServerLog(e, a, b, c) _logs[#_logs+1] = {{e=e,a=a,b=b,c=c}} end
                    _dispatches = {{}}
                    WorldMgr = {{
                        DispatchTroopReq = function(self, heroes, units, tag, pos, cid, stay)
                            _dispatches[#_dispatches+1] = {{heroes=heroes, units=units, tag=tag, pos=pos, cid=cid, stay=stay}}
                        end,
                        UpdateViewReq = function() end,
                    }}
                    UIDataWorldMapMgr = {{ GetCurCreateTroopTag = function() return "dispatch_troop_5" end }}
                    _myTroops = {{
                        [1] = {{ troop = {{ heros = {{ {{ heroId = 15 }} }} }} }},
                        [2] = {{ troop = {{ heros = {{ {{ heroId = 24 }} }} }} }},
                        [3] = {{ troop = {{ heros = {{ {{ heroId = 32 }} }} }} }},
                        [4] = {{ troop = {{ heros = {{ {{ heroId = 33 }} }} }} }},
                    }}
                    _chars = {{ [1] = {{ pos = {{ x = 500, y = 500 }} }} }}
                    _terr = {{}}
                    WorldMapHandler = {{
                        GetMyCityId = function() return 1 end,
                        GetChar = function(self, id) return _chars[id] end,
                        GetMyTroops = function() return _myTroops end,
                        GetTroopLimit = function() return 5 end,
                        CanCollectRss = function() return true end,
                        GetRssLoadRatio = function(self, rt, lv) local m={{[1]=1.0,[2]=1.0,[3]=1.4,[4]=2.0}}; return m[rt] or 1.0 end,
                        GetTerritoryAtPos = function(self, x, y) return _terr[x..","..y] end,
                        SetStayAfterBattle = function() end,
                    }}
                    HeroHandler = {{
                        Heros = {{ {{Id=34}}, {{Id=38}} }},
                        IsHeroInHome = function(self, hid) return (hid == 34 or hid == 38) end,
                        IsHeroLocked = function() return false end,
                        GetHeroLeadershipWithVice = function() return 20000 end,
                        GetAllSendHeros = function() return {{}} end,
                    }}
                    _units = {{
                        {{ unitId=401, unitCount=50 }},  -- T1 Siege (load 20)
                        {{ unitId=404, unitCount=60 }},  -- T4 Siege (load 30)
                        {{ unitId=101, unitCount=500 }}, -- T1 Inf (load 11)
                    }}
                    TrainingHandler = {{
                        GetAllUnit = function() return _units end,
                        GetUnitData = function(self, id)
                            if id == 401 then return {{ BuildingType=10, Tier=1 }} end
                            if id == 404 then return {{ BuildingType=10, Tier=4 }} end
                            return {{ BuildingType=1, Tier=1 }}
                        end,
                        GetUnitLoad = function(self, id)
                            if id == 401 then return 20 end
                            if id == 404 then return 30 end
                            return 11
                        end,
                    }}
                    _mines = {{
                        {{ charId=9001, allianceId=777, buildType=303, buildProgress={{ remain=50 }}, mineCollectInfo={{ remain=50000 }}, pos={{ x=505, y=500 }} }}, -- under construction -> skip!
                        {{ charId=9002, allianceId=777, buildType=303, buildProgress={{ remain=0 }}, state="Destroyed", mineCollectInfo={{ remain=50000 }}, pos={{ x=506, y=500 }} }}, -- destroyed -> skip!
                        {{ charId=9003, allianceId=777, buildType=303, buildProgress={{ remain=0 }}, mineCollectInfo={{ remain=1000 }}, pos={{ x=520, y=500 }} }}, -- valid Stone 1000 -> reqLoad=1400 -> ceil(1400/30)=47 T4 Siege!
                    }}
                    AllianceBuildHandler = {{
                        GetAllianceMineList = function() return _mines end,
                        GetResTypeByAllianceMineType = function(self, bt) if bt == 303 then return 3 end return nil end,
                        IsAllianceMine = function() return true end,
                        AllianceMineListReq = function() end,
                    }}
                    RssSearchData = {{ MaxLv = {{ [1]=2, [2]=2, [3]=2 }}, LocalData = {{}} }}
                    RssSearchHandler = {{
                        GetKey = function(self, rt, lv) return "key_"..tostring(rt).."_"..tostring(lv).."_1" end,
                    }}
                    """,
                    "@rss_stubs",
                )

                with zipfile.ZipFile(BUNDLE_ZIP, "r") as zb:
                    raw_rss = zb.read(f"{edition}/RssSearchHandler.ls")
                dec_rss = crypt_ls(raw_rss, "RssSearchHandler.ls", encrypt=False)
                rc = dll.luaL_loadbuffer(L, dec_rss, len(dec_rss), b"@RssSearchHandler.ls")
                self.assertEqual(rc, 0, f"[{edition}] load RssSearchHandler: {dll.lua_tolstring(L, -1, None)}")
                rc = dll.lua_pcall(L, 0, 0, 0)
                self.assertEqual(rc, 0, f"[{edition}] exec RssSearchHandler: {dll.lua_tolstring(L, -1, None)}")

                run_lua(
                    """
                    -- 1. R1 + R2 + R3 (Alliance Mine + 4 active heroes telemetry + T4 Siege before T1 Siege + troopTag)
                    RssSearchHandler:AutoFarmTick()

                    -- Verify R2: AutoFogFarmStat field "3" has ALL 4 active hero IDs (not truncated to 3)
                    local statLog = nil
                    for i = #_logs, 1, -1 do
                        if _logs[i].e == "AutoFogFarmStat" then statLog = _logs[i]; break end
                    end
                    assert(statLog ~= nil, "Missing AutoFogFarmStat")
                    local heroCnt = 0
                    for _ in string.gmatch(statLog.c, "[^,]+") do heroCnt = heroCnt + 1 end
                    assert(heroCnt == 4, "R2 failed: expected 4 active heroes in CSV, got " .. tostring(statLog.c))

                    -- Verify R1 + R3 + Image 1 tag
                    assert(#_dispatches == 1, "R1 failed: expected 1 alliance mine dispatch")
                    local d1 = _dispatches[1]
                    assert(d1.cid == 9003, "R1 failed: expected mine 9003, got " .. tostring(d1.cid))
                    assert(d1.tag == "dispatch_troop_5", "Expected troopTag dispatch_troop_5, got " .. tostring(d1.tag))
                    assert(#d1.units == 1 and d1.units[1].unitId == 404 and d1.units[1].unitCount == 47,
                        "R3 alliance mine T4 Siege priority failed: got unitId=" .. tostring(d1.units[1] and d1.units[1].unitId) .. " cnt=" .. tostring(d1.units[1] and d1.units[1].unitCount))

                    -- 2. R3 multi-stack Siege + non-Siege spillover & SlotCap cap on large alliance mine
                    -- Ack step 1 dispatch so both idle heroes (34, 38) are free -> openSlots = min(5-3, 2) = 2, totalIdle = 610 -> SlotCap = 305
                    RssSearchHandler:OnAutoFarmDispatchAck(1)
                    _myTroops[4] = nil
                    _mines = {
                        { charId=9004, allianceId=777, buildType=303, buildProgress={ remain=0 }, mineCollectInfo={ remain=5000000 }, pos={ x=520, y=500 } },
                    }
                    _nowMs = _nowMs + 5000
                    RssSearchHandler:AutoFarmTick()
                    assert(#_dispatches == 2, "Expected 2nd alliance mine dispatch")
                    local d2 = _dispatches[2]
                    assert(d2.cid == 9004, "Expected mine 9004")
                    assert(#d2.units == 3 and d2.units[1].unitId == 404 and d2.units[1].unitCount == 60
                        and d2.units[2].unitId == 401 and d2.units[2].unitCount == 50
                        and d2.units[3].unitId == 101 and d2.units[3].unitCount == 195,
                        "R3 spillover+SlotCap failed")
                    RssSearchHandler:OnAutoFarmDispatchAck(1)

                    -- 3. R4 multi-tick nearest normal node + TerritoryMode=2 (disable alliance mine)
                    local fc = io.open(CACHE_DIR .. "autofarm_cfg.txt", "w"); fc:write("MAX_KM=50\\nMIN_RSS=100\\nFARM_ALLIANCE=0\\n"); fc:close()
                    local ft = io.open(CACHE_DIR .. "autofarm_territory.on", "w"); ft:write("1"); ft:close()
                    local origSearch = RssSearchHandler.Search
                    local _searchResults = {
                        ["1_1"] = { { CharId=1001, X=620, Y=500, RssInfo={Remain=10000, Level=1} } }, -- Food 12km
                        ["1_2"] = { { CharId=1002, X=650, Y=500, RssInfo={Remain=20000, Level=2} } }, -- Food 15km
                        ["2_1"] = { { CharId=2001, X=550, Y=500, RssInfo={Remain=2000,  Level=1} } }, -- Wood 5km (nearest valid)
                        ["2_2"] = { { CharId=2002, X=600, Y=500, RssInfo={Remain=20000, Level=2} } }, -- Wood 10km
                        ["3_1"] = { { CharId=3001, X=510, Y=500, RssInfo={Remain=5000,  Level=1} } }, -- Stone 1km (enemy terr -> reject)
                        ["3_2"] = {},
                    }
                    _terr["510,500"] = { active=true, disable=false, isSys=false, allianceId=999 }
                    _chars[3001] = { rss={ remain=5000, ownerAs={ id=999 } } }
                    RssSearchHandler.Search = function(self, rt, lv)
                        if rt == 0 then return origSearch(self, rt, lv) end
                        local k = self:GetKey(rt, lv)
                        RssSearchData.LocalData[k] = { Points = _searchResults[rt.."_"..lv] or {}, Tick = 100 }
                        self:HandleAutoFarmSearchResult(rt, lv, k)
                    end
                    for _ = 1, 15 do
                        _nowMs = _nowMs + 3000
                        RssSearchHandler:AutoFarmTick()
                        if #_dispatches >= 3 then break end
                    end
                    assert(#_dispatches == 3, "R4 normal sweep failed to dispatch")
                    local d3 = _dispatches[3]
                    assert(d3.cid == 2001, "R4+Terr2 failed: expected Wood 2001, got " .. tostring(d3.cid))
                    assert(d3.tag == "dispatch_troop_5", "Expected troopTag on normal node dispatch")
                    -- Wood remain=2000 -> reqLoad=2000 -> 60 T4 Siege (1800) + 10 T1 Siege (200) = 70 units
                    assert(#d3.units == 2 and d3.units[1].unitId == 404 and d3.units[1].unitCount == 60
                        and d3.units[2].unitId == 401 and d3.units[2].unitCount == 10,
                        "R3 normal node multi-stack failed")
                    """,
                    "@verify_rss_r1_r4",
                )
        finally:
            dll.lua_close(L)

    def test_rss_search_handler_r1_r2_r3_r4_vm_global_and_vn(self):
        for ed in ("global", "vn"):
            self._run_rss_r1_r4_vm(ed)


if __name__ == "__main__":
    unittest.main()
