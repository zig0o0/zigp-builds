import ctypes
import json
import os
import shutil
import sys
import tempfile
import unittest
import zipfile

TESTS_DIR = os.path.dirname(os.path.abspath(__file__))
BUILD_DIR = os.path.dirname(TESTS_DIR)
if BUILD_DIR not in sys.path:
    sys.path.insert(0, BUILD_DIR)

from lua_patches import core_codec, p01_net_and_world  # noqa: E402

EDITIONS = ("global", "vn")
_COMPILED_RSS = {}


def _bind_engine_dll(dll_path):
    dll = ctypes.WinDLL(dll_path)
    dll.luaL_newstate.restype = ctypes.c_void_p
    dll.luaL_openlibs.argtypes = [ctypes.c_void_p]
    dll.luaL_loadbuffer.argtypes = [
        ctypes.c_void_p,
        ctypes.c_char_p,
        ctypes.c_size_t,
        ctypes.c_char_p,
    ]
    dll.luaL_loadbuffer.restype = ctypes.c_int
    dll.lua_pcall.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.c_int]
    dll.lua_pcall.restype = ctypes.c_int
    dll.lua_tolstring.argtypes = [
        ctypes.c_void_p,
        ctypes.c_int,
        ctypes.POINTER(ctypes.c_size_t),
    ]
    dll.lua_tolstring.restype = ctypes.c_char_p
    dll.lua_close.argtypes = [ctypes.c_void_p]
    return dll


def _lua_err(dll, L):
    sz = ctypes.c_size_t(0)
    raw = dll.lua_tolstring(L, -1, ctypes.byref(sz))
    return raw.decode("utf-8", errors="replace") if raw else "<unknown lua error>"


def _exec_lua(dll, L, code_str, name="@test_autofarm.lua"):
    b = code_str.encode("utf-8")
    rc = dll.luaL_loadbuffer(L, b, len(b), name.encode("utf-8"))
    if rc != 0:
        raise AssertionError(f"luaL_loadbuffer failed ({rc}) for {name}: {_lua_err(dll, L)}")
    rc = dll.lua_pcall(L, 0, 1, 0)
    if rc != 0:
        raise AssertionError(f"lua_pcall failed ({rc}) for {name}: {_lua_err(dll, L)}")
    sz = ctypes.c_size_t(0)
    raw = dll.lua_tolstring(L, -1, ctypes.byref(sz))
    if not raw:
        return None
    return ctypes.string_at(raw, sz.value).decode("utf-8", errors="replace")


def _load_compiled_ls(dll, L, dec_bytes, mod_name):
    rc = dll.luaL_loadbuffer(L, dec_bytes, len(dec_bytes), mod_name.encode("ascii"))
    if rc != 0:
        raise AssertionError(f"{mod_name} luaL_loadbuffer failed ({rc}): {_lua_err(dll, L)}")
    rc = dll.lua_pcall(L, 0, 0, 0)
    if rc != 0:
        raise AssertionError(f"{mod_name} lua_pcall failed ({rc}): {_lua_err(dll, L)}")


def setUpModule():
    for ed in EDITIONS:
        paths = core_codec.get_edition_paths(ed)
        bak_path = paths["ls_dat_bak"]
        engine_dll = paths["engine_dll"]
        if not os.path.exists(bak_path) or not os.path.exists(engine_dll):
            raise unittest.SkipTest(f"Missing edition assets for {ed}: {bak_path}")
        core_codec.set_active_engine_dll(engine_dll)
        with zipfile.ZipFile(bak_path, "r") as z:
            raw_net = z.read("NetMessageMgr.ls")
            raw_fog = z.read("FogMgr.ls")
            raw_wmh = z.read("WorldMapHandler.ls")
            raw_wm = z.read("WorldMgr.ls")
            raw_rss = z.read("RssSearchHandler.ls")
        _, _, _, _, patched_rss = p01_net_and_world.build_net_and_world_patches(
            raw_net, raw_fog, raw_wmh, raw_wm, raw_rss
        )
        dec_rss = core_codec.crypt_ls(patched_rss, "RssSearchHandler.ls", encrypt=False)
        _COMPILED_RSS[ed] = (engine_dll, dec_rss)


HARNESS_LUA = r"""
local function __esc(s)
    return (tostring(s):gsub('\\', '\\\\'):gsub('"', '\\"'):gsub('\n', '\\n'):gsub('\r', '\\r'))
end
function __to_json(v)
    local tv = type(v)
    if tv == "nil" then return "null" end
    if tv == "boolean" then return v and "true" or "false" end
    if tv == "number" then return tostring(v) end
    if tv == "string" then return '"' .. __esc(v) .. '"' end
    if tv == "table" then
        local isArr = true
        local maxI = 0
        local cnt = 0
        for k, _ in pairs(v) do
            cnt = cnt + 1
            if type(k) ~= "number" or k < 1 or math.floor(k) ~= k then
                isArr = false
                break
            end
            if k > maxI then maxI = k end
        end
        if isArr and cnt == maxI then
            local parts = {}
            for i = 1, maxI do
                parts[i] = __to_json(v[i])
            end
            return "[" .. table.concat(parts, ",") .. "]"
        else
            local parts = {}
            for k, val in pairs(v) do
                parts[#parts + 1] = '"' .. __esc(k) .. '":' .. __to_json(val)
            end
            return "{" .. table.concat(parts, ",") .. "}"
        end
    end
    return "null"
end

_SIM = {
    nowMs = 100000,
    cacheDir = __CACHE_DIR__,
    cityId = 900001,
    cityPos = { x = 500, y = 500 },
    maxMarches = 2,
    nodesByCharId = {},
    allChars = {},
    myTroops = {},
    searchPoints = {},
    dispatches = {},
    viewSyncs = {},
    onUpdateView = nil,
}

const_pb = { Food = 1, Wood = 2, Stone = 3, Coin = 4, Gem = 5, SiegeWorkshop = 14 }
message_pb = { City = 1, Rss = 2, Square = 3 }
error_pb = { OK = 1 }
api_module = { ApiSearchRssReq = 101, ApiSearchNPCReq = 102, ApiDispatchTroopReq = 103 }
AsBattleFieldData = { SightType = { OccupiedRss = 77 } }

GameTimer = {
    ServerTime = function(self) return _SIM.nowMs end,
}
GameLoadingMgr = { isLogicLoadingPhaseEnd = true }
TutorialMgr = { IsInFTE = function() return false end }
NetMessageMgr = { HasRequest = function() return false end }
MapData = { tick = 10 }
eng = {
    GetCachePath = function() return _SIM.cacheDir end,
}
Utils = {
    FileExists = function(self, path)
        local f = io.open(path, "r")
        if f then f:close(); return true end
        return false
    end,
}

UserHandler = {
    GetPlayerId = function() return 9001 end,
    GetAllianceId = function() return 55 end,
    GetPower = function() return 100000 end,
    GetCenterLevel = function() return 15 end,
    GetCivilization = function() return 1 end,
    GetServerId = function() return 4000 end,
    GetPlayerName = function() return "Tester" end,
    GetAllianceName = function() return "TestAlly" end,
}
CityBuildRssHandler = {
    GetUserRss = function() return 500000 end,
}
HeroHandler = {
    Heros = {
        { Id = 15 },
        { Id = 38 },
    },
    IsHeroLocked = function() return false end,
    IsHeroInHome = function(self, hid)
        for _, t in pairs(_SIM.myTroops) do
            if type(t.troop) == "table" and type(t.troop.heros) == "table" and t.troop.heros[1] and t.troop.heros[1].heroId == hid then
                return false
            end
        end
        return true
    end,
    GetAllSendHeros = function() return {} end,
    GetHeroLeadershipWithVice = function() return 50000 end,
}
TrainingHandler = {
    GetAllUnit = function()
        return { { unitId = 401, unitCount = 40000 } }
    end,
    GetUnitData = function() return { BuildingType = 14, Type = 4, Tier = 1 } end,
    GetUnitLoad = function() return 20 end,
}

WorldMapData = {
    MyChars = { TroopCount = 0 },
    chars = _SIM.allChars,
}

WorldMapHandler = {
    MoveState = { Idle = 0, Move = 1 },
    GetMyCityId = function() return _SIM.cityId end,
    GetChar = function(self, cid)
        if cid == _SIM.cityId then
            return { id = _SIM.cityId, charType = message_pb.City, pos = _SIM.cityPos, city = {} }
        end
        return _SIM.nodesByCharId[cid] or _SIM.allChars[cid]
    end,
    GetAllChar = function(self)
        return _SIM.allChars
    end,
    GetAllTroopIdList = function(self)
        return {}
    end,
    GetMyTroops = function(self)
        return _SIM.myTroops
    end,
    GetTroopLimit = function(self)
        return _SIM.maxMarches
    end,
    CanCollectRss = function(self, rt)
        return true
    end,
    GetRssLoadRatio = function() return 1.0 end,
    SetStayAfterBattle = function() end,
}

WorldMgr = {
    UpdateViewReq = function(self, x, y, lv, force)
        _SIM.viewSyncs[#_SIM.viewSyncs + 1] = { x = x, y = y, lv = lv, force = force }
        if type(_SIM.onUpdateView) == "function" then
            _SIM.onUpdateView(x, y, lv, force)
        end
    end,
    DispatchTroopReq = function(self, heros, units, tag, dstPos, targetCharId, stay)
        local uList = {}
        local tot = 0
        if type(units) == "table" then
            for _, u in ipairs(units) do
                if type(u) == "table" then
                    uList[#uList + 1] = { unitId = u.unitId, unitCount = u.unitCount }
                    tot = tot + (tonumber(u.unitCount) or 0)
                end
            end
        end
        _SIM.dispatches[#_SIM.dispatches + 1] = {
            heroId = heros and heros[1] or 0,
            charId = targetCharId,
            dstX = dstPos and dstPos.x or 0,
            dstY = dstPos and dstPos.y or 0,
            units = uList,
            totalUnits = tot,
        }
        if RssSearchHandler and RssSearchHandler.OnAutoFarmDispatchAck then
            RssSearchHandler:OnAutoFarmDispatchAck(1)
        end
    end,
}

RssSearchData = {
    MaxLv = { [1] = 2, [2] = 1, [3] = 1, [4] = 1 },
    LocalData = {},
}
RssSearchHandler = {
    GetKey = function(self, rssType, lv)
        return "key_" .. tostring(rssType) .. "_" .. tostring(lv) .. "_0"
    end,
}

function __add_node(charId, rssType, lv, x, y, remain, extraObj, skipMapChar)
    local pt = { CharId = charId, X = x, Y = y, RssInfo = { Remain = remain, Level = lv } }
    local key = RssSearchHandler:GetKey(rssType, lv)
    if not _SIM.searchPoints[key] then _SIM.searchPoints[key] = {} end
    table.insert(_SIM.searchPoints[key], pt)
    if not skipMapChar then
        local obj = {
            id = charId,
            charType = message_pb.Rss,
            pos = { x = x, y = y },
            playerId = 0,
            rss = {
                resType = rssType,
                level = lv,
                remain = remain,
                playerId = 0,
                player_name = "",
                rss_troops = {},
                isFighting = false,
                speed = 0,
                end_time = 0,
            },
        }
        if type(extraObj) == "table" then
            for k, v in pairs(extraObj) do
                if k == "rss" and type(v) == "table" then
                    for rk, rv in pairs(v) do obj.rss[rk] = rv end
                else
                    obj[k] = v
                end
            end
        end
        _SIM.nodesByCharId[charId] = obj
        _SIM.allChars[charId] = obj
    end
    return pt
end

function __run_ticks(n, stepMs)
    stepMs = stepMs or 3000
    for _ = 1, n do
        _SIM.nowMs = _SIM.nowMs + stepMs
        RssSearchHandler:AutoFarmTick()
        if _SIM.pendingSearch then
            local s = _SIM.pendingSearch
            _SIM.pendingSearch = nil
            local key = RssSearchHandler:GetKey(s.rssType, s.lv)
            RssSearchData.LocalData[key] = {
                Tick = MapData.tick,
                Points = _SIM.searchPoints[key] or {},
            }
            RssSearchHandler:HandleAutoFarmSearchResult(s.rssType, s.lv, key)
        end
    end
end
"""


def _run_scenario(edition, scenario_lua):
    engine_dll, dec_rss = _COMPILED_RSS[edition]
    dll = _bind_engine_dll(engine_dll)
    tmp_dir = tempfile.mkdtemp(prefix="autofarm_contested_")
    try:
        cache_dir = tmp_dir.replace("\\", "/") + "/"
        with open(os.path.join(tmp_dir, "autofarm.on"), "w", encoding="utf-8") as f:
            f.write("1")
        with open(os.path.join(tmp_dir, "autofarm_r1.on"), "w", encoding="utf-8") as f:
            f.write("1")
        with open(os.path.join(tmp_dir, "autofarm_cfg.txt"), "w", encoding="utf-8") as f:
            f.write("MAX_KM=50\nMIN_RSS=100\n")

        L = dll.luaL_newstate()
        try:
            dll.luaL_openlibs(L)
            harness = HARNESS_LUA.replace("__CACHE_DIR__", json.dumps(cache_dir))
            _exec_lua(dll, L, harness, "@harness.lua")
            _load_compiled_ls(dll, L, dec_rss, "RssSearchHandler.ls")
            # Hook Search so it records pendingSearch cleanly in VM
            _exec_lua(
                dll,
                L,
                r"""
                RssSearchHandler.Search = function(self, rssType, lv)
                    if rssType == 0 then return self:AutoFarmTick() end
                    _SIM.pendingSearch = { rssType = rssType, lv = lv }
                end
                """,
                "@hook_search.lua",
            )
            raw_json = _exec_lua(dll, L, scenario_lua + "\nreturn __to_json(__RESULT)", "@scenario.lua")
            return json.loads(raw_json)
        finally:
            dll.lua_close(L)
    finally:
        shutil.rmtree(tmp_dir, ignore_errors=True)


class TestAutoFarmContestedNodes(unittest.TestCase):
    def test_real_rok_rss_occupied_fields_rejected(self):
        """Real RoK _BuildRss fields (rss.playerId, rss.rss_troops, player_name, isFighting, speed, end_time, captain, troopCount, OccupiedRss) must all be rejected."""
        scen = r"""
        local ptPlayer   = __add_node(101, 1, 2, 520, 500, 100000, { rss = { playerId = 77777 } })
        local ptTroops   = __add_node(102, 1, 2, 520, 500, 100000, { rss = { rss_troops = { { troop = { troopId = 55 } } } } })
        local ptName     = __add_node(103, 1, 2, 520, 500, 100000, { rss = { player_name = "EnemyKing" } })
        local ptFight    = __add_node(104, 1, 2, 520, 500, 100000, { rss = { isFighting = true } })
        local ptSpeed    = __add_node(105, 1, 2, 520, 500, 100000, { rss = { speed = 42.5 } })
        local ptEndTime  = __add_node(106, 1, 2, 520, 500, 100000, { rss = { end_time = 9999999 } })
        local ptCaptain  = __add_node(107, 1, 2, 520, 500, 100000, { rss = { captain = { id = 1 } } })
        local ptTrCount  = __add_node(108, 1, 2, 520, 500, 100000, { troopCount = 1 })
        local ptSimple   = __add_node(109, 1, 2, 520, 500, 100000, { sightType = AsBattleFieldData.SightType.OccupiedRss })
        local ptClean    = __add_node(110, 1, 2, 540, 500, 100000)

        local picked = RssSearchHandler:SelectBestAutoFarmPoint(
            { ptPlayer, ptTroops, ptName, ptFight, ptSpeed, ptEndTime, ptCaptain, ptTrCount, ptSimple, ptClean },
            2, 1
        )
        local onlyOccupied = RssSearchHandler:SelectBestAutoFarmPoint(
            { ptPlayer, ptTroops, ptName, ptFight, ptSpeed, ptEndTime, ptCaptain, ptTrCount, ptSimple },
            2, 1
        )
        __RESULT = {
            pickedCharId = picked and picked.CharId or 0,
            onlyOccupiedNil = (onlyOccupied == nil),
        }
        """
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                res = _run_scenario(ed, scen)
                self.assertEqual(res["pickedCharId"], 110)
                self.assertTrue(res["onlyOccupiedNil"])

    def test_incoming_enemy_march_by_moveTarget_and_targetId_skipped(self):
        """Nodes targeted by ANY player's incoming march (moveTarget.charId or targetId) must be skipped, while idle moveTarget=0 does not false-positive."""
        scen = r"""
        local ptEnemyTarget = __add_node(201, 1, 2, 520, 500, 120000)
        local ptEnemyTgtId  = __add_node(202, 1, 2, 525, 500, 120000)
        local ptClean       = __add_node(203, 1, 2, 550, 500, 120000)

        -- Enemy troop marching to node 201 via moveTarget.charId
        _SIM.allChars[8001] = {
            id = 8001,
            charType = message_pb.Square,
            playerId = 88888,
            moveState = WorldMapHandler.MoveState.Move,
            moveId = 11,
            moveTarget = { charId = 201, playerId = 0, allianceId = 0 },
            troop = { troopId = 8001 },
        }
        -- Another enemy troop targeting node 202 via targetId
        _SIM.allChars[8002] = {
            id = 8002,
            charType = message_pb.Square,
            playerId = 99999,
            targetId = 202,
            troop = { troopId = 8002 },
        }
        -- Idle neutral troop with moveTarget.charId = 0 (must NOT block 203!)
        _SIM.allChars[8003] = {
            id = 8003,
            charType = message_pb.Square,
            playerId = 77777,
            moveState = WorldMapHandler.MoveState.Idle,
            moveId = 0,
            moveTarget = { charId = 0, playerId = 0, allianceId = 0 },
            pos = { x = 700, y = 700 },
            troop = { troopId = 8003 },
        }

        __run_ticks(10)
        __RESULT = { dispatches = _SIM.dispatches }
        """
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                res = _run_scenario(ed, scen)
                self.assertEqual(len(res["dispatches"]), 1)
                self.assertEqual(res["dispatches"][0]["charId"], 203)

    def test_incoming_enemy_march_by_path_and_stationary_camper(self):
        """Enemy marches identified ONLY by path destination ({X,Y} array or {x,y} table) or stationary camper on node must be skipped; troops walking AWAY must not false-positive."""
        scen = r"""
        local ptPathArr  = __add_node(301, 1, 2, 520, 500, 120000)
        local ptPathTbl  = __add_node(302, 1, 2, 530, 500, 120000)
        local ptCamper   = __add_node(303, 1, 2, 540, 500, 120000)
        local ptWalkAway = __add_node(304, 1, 2, 560, 500, 120000)

        -- Moving enemy with array path { {X, Y}, ... } ending at (520, 500)
        _SIM.allChars[8101] = {
            id = 8101,
            charType = message_pb.Square,
            playerId = 88881,
            moveState = WorldMapHandler.MoveState.Move,
            moveId = 51,
            path = { { 650, 650 }, { 520, 500 } },
            troop = { troopId = 8101 },
        }
        -- Moving enemy with table path { {x=..., y=...} } ending within 0.5 km of (530, 500)
        _SIM.allChars[8102] = {
            id = 8102,
            charType = message_pb.Square,
            playerId = 88882,
            moveState = WorldMapHandler.MoveState.Move,
            moveId = 52,
            path = { { x = 650, y = 650 }, { x = 532, y = 502 } },
            troop = { troopId = 8102 },
        }
        -- Stationary enemy camping right on (540, 500)
        _SIM.allChars[8103] = {
            id = 8103,
            charType = message_pb.Square,
            playerId = 88883,
            moveState = WorldMapHandler.MoveState.Idle,
            pos = { x = 540, y = 500 },
            troop = { troopId = 8103 },
        }
        -- Troop walking AWAY from (560, 500) towards (900, 900) -> MUST NOT block 304!
        _SIM.allChars[8104] = {
            id = 8104,
            charType = message_pb.Square,
            playerId = 88884,
            moveState = WorldMapHandler.MoveState.Move,
            moveId = 54,
            path = { { 560, 500 }, { 900, 900 } },
            troop = { troopId = 8104 },
        }
        -- City right near (560, 500) -> MUST NOT block 304!
        _SIM.allChars[8105] = {
            id = 8105,
            charType = message_pb.City,
            playerId = 88885,
            pos = { x = 560, y = 500 },
            city = {},
        }

        local picked = RssSearchHandler:SelectBestAutoFarmPoint(
            { ptPathArr, ptPathTbl, ptCamper, ptWalkAway },
            2, 1
        )
        __RESULT = { pickedCharId = picked and picked.CharId or 0 }
        """
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                res = _run_scenario(ed, scen)
                self.assertEqual(res["pickedCharId"], 304)

    def test_mid_sweep_race_aborted_at_predispatch(self):
        """If an enemy starts marching to our winner node AFTER selection but BEFORE dispatch, pre-dispatch re-validation must abort and blacklist it."""
        scen = r"""
        __add_node(401, 1, 1, 520, 500, 120000)
        __add_node(402, 1, 2, 560, 500, 120000)

        -- Tick 1: starts sweep at Lv 1 (picks 401 as _farmSweepBest)
        _SIM.nowMs = _SIM.nowMs + 3000
        RssSearchHandler:AutoFarmTick()
        local s1 = _SIM.pendingSearch
        _SIM.pendingSearch = nil
        local k1 = RssSearchHandler:GetKey(s1.rssType, s1.lv)
        RssSearchData.LocalData[k1] = { Tick = MapData.tick, Points = _SIM.searchPoints[k1] or {} }
        RssSearchHandler:HandleAutoFarmSearchResult(s1.rssType, s1.lv, k1)

        -- Enemy starts marching to 401 BEFORE Lv 2 finishes!
        _SIM.allChars[8201] = {
            id = 8201,
            charType = message_pb.Square,
            playerId = 88888,
            moveState = WorldMapHandler.MoveState.Move,
            moveId = 61,
            moveTarget = { charId = 401 },
            troop = { troopId = 8201 },
        }

        -- Tick 2..6: finishes sweep -> pre-dispatch must reject 401, blacklist it, then next sweep dispatches to 402!
        __run_ticks(12)
        __RESULT = {
            dispatches = _SIM.dispatches,
            bad401 = (tonumber(RssSearchHandler._farmBadNodes and RssSearchHandler._farmBadNodes["401"]) or 0) > _SIM.nowMs,
        }
        """
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                res = _run_scenario(ed, scen)
                self.assertTrue(res["bad401"])
                self.assertGreaterEqual(len(res["dispatches"]), 1)
                for d in res["dispatches"]:
                    self.assertNotEqual(d["charId"], 401)
                self.assertEqual(res["dispatches"][0]["charId"], 402)

    def test_remote_node_outside_view_syncs_and_rejects_enemy(self):
        """When winner node is outside current client view (GetChar == nil), AutoFarm must call UpdateViewReq, wait 1 tick, then reject if enemy is found on/marching to it."""
        scen = r"""
        -- 501 is closer (530, 500) but NOT yet in client view (skipMapChar = true)
        -- 502 is farther (580, 500) and already in view & clean
        __add_node(501, 1, 2, 530, 500, 120000, nil, true)
        __add_node(502, 1, 2, 580, 500, 120000)

        -- When UpdateViewReq(530, 500) is called, server streams 501 with an enemy gathering inside rss_troops!
        _SIM.onUpdateView = function(x, y, lv, force)
            if x == 530 and y == 500 then
                local loaded = {
                    id = 501,
                    charType = message_pb.Rss,
                    pos = { x = 530, y = 500 },
                    playerId = 0,
                    rss = {
                        resType = 1,
                        level = 2,
                        remain = 120000,
                        playerId = 66666,
                        player_name = "EnemyScout",
                        rss_troops = { { troop = { troopId = 909 } } },
                    },
                }
                _SIM.nodesByCharId[501] = loaded
                _SIM.allChars[501] = loaded
            end
        end

        __run_ticks(15, 1000)
        __RESULT = {
            viewSyncs = _SIM.viewSyncs,
            dispatches = _SIM.dispatches,
        }
        """
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                res = _run_scenario(ed, scen)
                self.assertTrue(any(v["x"] == 530 and v["y"] == 500 for v in res["viewSyncs"]))
                self.assertEqual(len(res["dispatches"]), 1)
                self.assertEqual(res["dispatches"][0]["charId"], 502)

    def test_remote_node_outside_view_syncs_and_dispatches_when_clean(self):
        """When winner node is outside current client view and UpdateViewReq reveals it is clean, AutoFarm dispatches to it on the resumed tick."""
        scen = r"""
        __add_node(601, 1, 2, 530, 500, 120000, nil, true)
        _SIM.onUpdateView = function(x, y, lv, force)
            if x == 530 and y == 500 then
                local loaded = {
                    id = 601,
                    charType = message_pb.Rss,
                    pos = { x = 530, y = 500 },
                    playerId = 0,
                    rss = {
                        resType = 1,
                        level = 2,
                        remain = 120000,
                        playerId = 0,
                        player_name = "",
                        rss_troops = {},
                    },
                }
                _SIM.nodesByCharId[601] = loaded
                _SIM.allChars[601] = loaded
            end
        end

        __run_ticks(10, 1000)
        __RESULT = {
            viewSyncs = _SIM.viewSyncs,
            dispatches = _SIM.dispatches,
        }
        """
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                res = _run_scenario(ed, scen)
                self.assertTrue(any(v["x"] == 530 and v["y"] == 500 for v in res["viewSyncs"]))
                self.assertEqual(len(res["dispatches"]), 1)
                self.assertEqual(res["dispatches"][0]["charId"], 601)


class TestAutoFarmBuiltInTroopAdjustment(unittest.TestCase):
    def test_small_node_dispatches_only_needed_troops_not_all_idle_or_hero_cap(self):
        """Small node (remain=5000, loadRatio=1.0) must dispatch ceil(1.01*5000/20)=253 T1 Siege, NOT 80000 heroCap or 100000 idle troops."""
        scen = r"""
        HeroHandler.GetHeroLeadershipWithVice = function() return 80000 end
        TrainingHandler.GetAllUnit = function()
            return { { unitId = 401, unitCount = 100000 } }
        end
        TrainingHandler.GetUnitData = function()
            return { BuildingType = 14, Type = 4, Tier = 1, Load = 20 }
        end
        TrainingHandler.GetUnitLoad = nil
        __add_node(701, 1, 2, 520, 500, 5000)

        __run_ticks(10)
        __RESULT = { dispatches = _SIM.dispatches }
        """
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                res = _run_scenario(ed, scen)
                self.assertEqual(len(res["dispatches"]), 1)
                d = res["dispatches"][0]
                self.assertEqual(d["charId"], 701)
                self.assertEqual(d["totalUnits"], 253)
                self.assertEqual(d["units"], [{"unitId": 401, "unitCount": 253}])

    def test_siege_first_and_tier_ascending_sort(self):
        """Troop selection must exhaust T1 Siege -> T2 Siege -> T1 Infantry -> T2 Infantry."""
        scen = r"""
        HeroHandler.GetHeroLeadershipWithVice = function() return 80000 end
        local unitMeta = {
            [401] = { BuildingType = 14, Type = 4, Tier = 1, Load = 20 },
            [402] = { BuildingType = 14, Type = 4, Tier = 2, Load = 22 },
            [101] = { BuildingType = 11, Type = 1, Tier = 1, Load = 11 },
            [102] = { BuildingType = 11, Type = 1, Tier = 2, Load = 12 },
        }
        TrainingHandler.GetAllUnit = function()
            return {
                { unitId = 102, unitCount = 5000 },
                { unitId = 402, unitCount = 100 },
                { unitId = 101, unitCount = 5000 },
                { unitId = 401, unitCount = 100 },
            }
        end
        TrainingHandler.GetUnitData = function(self, uid) return unitMeta[uid] end
        TrainingHandler.GetUnitLoad = nil
        -- ceil(1.01 * 6000 * 1.0) = 6060
        -- 100*20 = 2000 (rem 4060) -> 100*22 = 2200 (rem 1860) -> ceil(1860/11) = 170 T1 Inf
        __add_node(711, 1, 2, 520, 500, 6000)

        __run_ticks(10)
        __RESULT = { dispatches = _SIM.dispatches }
        """
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                res = _run_scenario(ed, scen)
                self.assertEqual(len(res["dispatches"]), 1)
                d = res["dispatches"][0]
                self.assertEqual(
                    d["units"],
                    [
                        {"unitId": 401, "unitCount": 100},
                        {"unitId": 402, "unitCount": 100},
                        {"unitId": 101, "unitCount": 170},
                    ],
                )
                self.assertEqual(d["totalUnits"], 370)

    def test_load_ratio_tile_config_and_load_buffs_reduce_units(self):
        """GetGatherTileConfig.LoadRaito + BuffHandler Troops_Load + HeroHandler 8000 + uData.Load scale unit count accurately."""
        scen_buff = r"""
        os.remove(_SIM.cacheDir .. "autofarm_r1.on")
        local f4 = io.open(_SIM.cacheDir .. "autofarm_r4.on", "w"); f4:write("1"); f4:close()
        HeroHandler.GetHeroLeadershipWithVice = function() return 80000 end
        HeroHandler.GetHeroBuffValue = function(self, hid, arg2, buffId)
            if buffId == 8000 then return 0.25 end
            return 0
        end
        BuffHandler = {
            GetBuffValueByKey = function(self, key)
                if key == "Troops_Load" then return 0.25 end
                return 0
            end
        }
        WorldMapHandler.GetCurSchema = function() return 2 end
        WorldMapHandler.GetRssLoadRatio = function() return nil end
        WorldMapHandler.GetGatherTileConfig = function(self, rt, lv, schema)
            if schema == 2 then return nil end
            return { LoadRaito = 2.0 }
        end
        TrainingHandler.GetAllUnit = function()
            return { { unitId = 401, unitCount = 50000 } }
        end
        TrainingHandler.GetUnitData = function()
            return { BuildingType = 14, Type = 4, Tier = 1, Load = 20 }
        end
        TrainingHandler.GetUnitLoad = nil
        -- totalLoad = ceil(1.01 * 10000 * 2.0) = 20200; effUnitLoad = 20 * 1.5 = 30; ceil(20200/30) = 674
        __add_node(721, 4, 1, 520, 500, 10000)

        __run_ticks(10)
        __RESULT = { dispatches = _SIM.dispatches }
        """
        scen_stone = r"""
        os.remove(_SIM.cacheDir .. "autofarm_r1.on")
        local f3 = io.open(_SIM.cacheDir .. "autofarm_r3.on", "w"); f3:write("1"); f3:close()
        HeroHandler.GetHeroLeadershipWithVice = function() return 80000 end
        WorldMapHandler.GetRssLoadRatio = function() return 1.4 end
        TrainingHandler.GetAllUnit = function()
            return { { unitId = 401, unitCount = 50000 } }
        end
        TrainingHandler.GetUnitData = function()
            return { BuildingType = 14, Type = 4, Tier = 1, Load = 20 }
        end
        TrainingHandler.GetUnitLoad = nil
        -- totalLoad = ceil(1.01 * 10000 * 1.4) = 14140; ceil(14140/20) = 707
        __add_node(722, 3, 1, 520, 500, 10000)

        __run_ticks(10)
        __RESULT = { dispatches = _SIM.dispatches }
        """
        for ed in EDITIONS:
            with self.subTest(edition=ed, case="buff_and_loadraito"):
                res = _run_scenario(ed, scen_buff)
                self.assertEqual(len(res["dispatches"]), 1)
                self.assertEqual(res["dispatches"][0]["totalUnits"], 674)
            with self.subTest(edition=ed, case="stone_load_ratio"):
                res = _run_scenario(ed, scen_stone)
                self.assertEqual(len(res["dispatches"]), 1)
                self.assertEqual(res["dispatches"][0]["totalUnits"], 707)

    def test_upper_cap_at_hero_cap_even_with_multiple_open_slots(self):
        """Even with openSlots >= 2, built-in adjustment caps at heroCap (80000), never legacy ceil(totalIdle / openSlots)."""
        scen = r"""
        _SIM.maxMarches = 4
        HeroHandler.Heros = { { Id = 15 }, { Id = 33 }, { Id = 38 } }
        HeroHandler.GetHeroLeadershipWithVice = function() return 80000 end
        local unitMeta = {
            [401] = { BuildingType = 14, Type = 4, Tier = 1, Load = 20 },
            [101] = { BuildingType = 11, Type = 1, Tier = 1, Load = 11 },
        }
        TrainingHandler.GetAllUnit = function()
            return {
                { unitId = 401, unitCount = 40000 },
                { unitId = 101, unitCount = 50000 },
            }
        end
        TrainingHandler.GetUnitData = function(self, uid) return unitMeta[uid] end
        TrainingHandler.GetUnitLoad = nil
        __add_node(731, 1, 2, 520, 500, 10000000)

        __run_ticks(10)
        __RESULT = { dispatches = _SIM.dispatches }
        """
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                res = _run_scenario(ed, scen)
                self.assertEqual(len(res["dispatches"]), 1)
                d = res["dispatches"][0]
                self.assertEqual(d["totalUnits"], 80000)
                self.assertEqual(
                    d["units"],
                    [
                        {"unitId": 401, "unitCount": 40000},
                        {"unitId": 101, "unitCount": 40000},
                    ],
                )

    def test_gathering_commander_selection_rules_preserved(self):
        """Picks highest-cap idle Gathering hero (never non-gathering combat hero) and does not fall back to combat hero."""
        scen_pick_gath = r"""
        _SIM.maxMarches = 1
        HeroHandler.Heros = { { Id = 1 }, { Id = 15 }, { Id = 38 } }
        HeroHandler.GetHeroTags = function(self, hid)
            if hid == 1 then return { 1, 2 } end
            if hid == 15 then return { 4, 9, 14 } end
            if hid == 38 then return { 4, 9, 11 } end
            return {}
        end
        HeroHandler.GetHeroLeadershipWithVice = function(self, hid)
            if hid == 1 then return 200000 end
            if hid == 15 then return 50000 end
            if hid == 38 then return 90000 end
            return 10000
        end
        TrainingHandler.GetAllUnit = function()
            return { { unitId = 401, unitCount = 50000 } }
        end
        TrainingHandler.GetUnitData = function()
            return { BuildingType = 14, Type = 4, Tier = 1, Load = 20 }
        end
        __add_node(741, 1, 2, 520, 500, 5000)

        __run_ticks(10)
        __RESULT = { dispatches = _SIM.dispatches }
        """
        scen_no_combat_fallback = r"""
        _SIM.maxMarches = 2
        HeroHandler.Heros = { { Id = 1 } }
        HeroHandler.GetHeroTags = function(self, hid) return { 1, 2 } end
        HeroHandler.GetHeroLeadershipWithVice = function() return 200000 end
        TrainingHandler.GetAllUnit = function()
            return { { unitId = 401, unitCount = 50000 } }
        end
        __add_node(742, 1, 2, 520, 500, 5000)

        __run_ticks(10)
        __RESULT = { dispatches = _SIM.dispatches }
        """
        for ed in EDITIONS:
            with self.subTest(edition=ed, case="highest_cap_gathering"):
                res = _run_scenario(ed, scen_pick_gath)
                self.assertEqual(len(res["dispatches"]), 1)
                self.assertEqual(res["dispatches"][0]["heroId"], 38)
                self.assertEqual(res["dispatches"][0]["totalUnits"], 253)
            with self.subTest(edition=ed, case="no_combat_fallback"):
                res = _run_scenario(ed, scen_no_combat_fallback)
                self.assertEqual(len(res["dispatches"]), 0)

    def test_edge_cases_unknown_remain_and_zero_load_or_ratio(self):
        """nodeRem <= 0 fills up to heroCap in Siege-first + Tier-ascending order; zero/nil Load and LoadRaito fall back cleanly without division by zero."""
        scen_unknown_rem = r"""
        HeroHandler.GetHeroLeadershipWithVice = function() return 500 end
        local unitMeta = {
            [401] = { BuildingType = 14, Type = 4, Tier = 1, Load = 20 },
            [402] = { BuildingType = 14, Type = 4, Tier = 2, Load = 22 },
            [101] = { BuildingType = 11, Type = 1, Tier = 1, Load = 11 },
        }
        TrainingHandler.GetAllUnit = function()
            return {
                { unitId = 101, unitCount = 1000 },
                { unitId = 402, unitCount = 200 },
                { unitId = 401, unitCount = 200 },
            }
        end
        TrainingHandler.GetUnitData = function(self, uid) return unitMeta[uid] end
        TrainingHandler.GetUnitLoad = nil

        -- Node with nil Remain on both RssInfo and node.rss (nodeRem resolves to 0)
        local pt = { CharId = 751, X = 520, Y = 500, RssInfo = { Level = 2 } }
        local key = RssSearchHandler:GetKey(1, 2)
        _SIM.searchPoints[key] = { pt }
        local obj = {
            id = 751,
            charType = message_pb.Rss,
            pos = { x = 520, y = 500 },
            playerId = 0,
            rss = { resType = 1, level = 2, playerId = 0, rss_troops = {} },
        }
        _SIM.nodesByCharId[751] = obj
        _SIM.allChars[751] = obj

        __run_ticks(10)
        __RESULT = { dispatches = _SIM.dispatches }
        """
        scen_zero_fallbacks = r"""
        HeroHandler.GetHeroLeadershipWithVice = function() return 80000 end
        WorldMapHandler.GetRssLoadRatio = function() error("boom") end
        WorldMapHandler.GetGatherTileConfig = function() return { LoadRaito = 0 } end
        TrainingHandler.GetAllUnit = function()
            return { { unitId = 401, unitCount = 50000 } }
        end
        TrainingHandler.GetUnitData = function()
            return { BuildingType = 14, Type = 4, Tier = 1, Load = 0 }
        end
        TrainingHandler.GetUnitLoad = function() return 0 end
        __add_node(752, 1, 2, 520, 500, 5000, { rss = { loadRatio = 0 } })

        __run_ticks(10)
        __RESULT = { dispatches = _SIM.dispatches }
        """
        for ed in EDITIONS:
            with self.subTest(edition=ed, case="unknown_remain_fills_hero_cap"):
                res = _run_scenario(ed, scen_unknown_rem)
                self.assertEqual(len(res["dispatches"]), 1)
                d = res["dispatches"][0]
                self.assertEqual(d["totalUnits"], 500)
                self.assertEqual(
                    d["units"],
                    [
                        {"unitId": 401, "unitCount": 200},
                        {"unitId": 402, "unitCount": 200},
                        {"unitId": 101, "unitCount": 100},
                    ],
                )
            with self.subTest(edition=ed, case="zero_load_and_loadraito_fallback"):
                res = _run_scenario(ed, scen_zero_fallbacks)
                self.assertEqual(len(res["dispatches"]), 1)
                self.assertEqual(res["dispatches"][0]["totalUnits"], 253)


if __name__ == "__main__":
    unittest.main()
