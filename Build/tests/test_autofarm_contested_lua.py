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
_COMPILED_WMH = {}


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
        _, _, patched_wmh, _, patched_rss = p01_net_and_world.build_net_and_world_patches(
            raw_net, raw_fog, raw_wmh, raw_wm, raw_rss
        )
        dec_rss = core_codec.crypt_ls(patched_rss, "RssSearchHandler.ls", encrypt=False)
        dec_wmh = core_codec.crypt_ls(patched_wmh, "WorldMapHandler.ls", encrypt=False)
        _COMPILED_RSS[ed] = (engine_dll, dec_rss)
        _COMPILED_WMH[ed] = dec_wmh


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
        local hid = heros and heros[1] or 0
        _SIM.dispatches[#_SIM.dispatches + 1] = {
            heroId = hid,
            charId = targetCharId,
            dstX = dstPos and dstPos.x or 0,
            dstY = dstPos and dstPos.y or 0,
        }
        table.insert(_SIM.myTroops, {
            charId = targetCharId,
            target = { charId = targetCharId },
            troop = { troopId = #_SIM.myTroops + 1, heros = { { heroId = hid } } },
        })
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

    def test_wmh_rss_and_square_move_forced_sync_in_city(self):
        """WorldMapHandler.ls must force synchronous _BuildCharObj for Rss in HandleWorldMapNtf, HandleRssUpdateNtf, and HandleSquareMoveNtf on both global and vn."""
        OPNAMES = core_codec.OPNAMES
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                wmh = core_codec.Reader(_COMPILED_WMH[ed]).proto()
                # 1. HandleWorldMapNtf Rss section must have JMP (not TEST) after isEnableBuildCharAsync
                p47 = core_codec.find_proto(
                    wmh,
                    required_strs=("OnWorldMapViewChange", "Castles", "Caves", "Villages"),
                    label=f"{ed}:HandleWorldMapNtf",
                )
                rss_pcs = [
                    pc for pc, ins in enumerate(p47["code"])
                    if OPNAMES[ins & 0x3F] == "GETTABLE"
                    and ((ins >> 14) & 0x1FF) >= 256
                    and p47["consts"][((ins >> 14) & 0x1FF) - 256][0] == 4
                    and p47["consts"][((ins >> 14) & 0x1FF) - 256][1] == "Rss"
                ]
                self.assertTrue(rss_pcs)
                # Find isEnableBuildCharAsync in [rss_pcs[0]..rss_pcs[0]+40] and verify next ins is JMP
                found_sync = False
                for pc in range(rss_pcs[0], rss_pcs[0] + 40):
                    ins = p47["code"][pc]
                    if OPNAMES[ins & 0x3F] == "GETTABLE":
                        c = (ins >> 14) & 0x1FF
                        if c >= 256 and p47["consts"][c - 256][0] == 4 and p47["consts"][c - 256][1] == "isEnableBuildCharAsync":
                            self.assertEqual(OPNAMES[p47["code"][pc + 1] & 0x3F], "JMP")
                            found_sync = True
                self.assertTrue(found_sync, "HandleWorldMapNtf Rss async branch was not forced sync")

                # 2. HandleRssUpdateNtf and HandleSquareMoveNtf must have JMP after isEnableBuildCharAsync
                for req_strs, lbl in (
                    (("Rss", "HandleSimpleRssUpdateNtf", "isEnableBuildCharAsync"), "HandleRssUpdateNtf"),
                    (("Square", "HandleSquareMoveNtf_BuildCharCB", "isEnableBuildCharAsync"), "HandleSquareMoveNtf"),
                ):
                    pr = core_codec.find_proto(wmh, required_strs=req_strs, label=f"{ed}:{lbl}")
                    self.assertEqual(OPNAMES[pr["code"][1] & 0x3F], "JMP", f"{lbl} async branch not forced sync")

    def test_session_charid_kvk_path_and_fighting_with_speed(self):
        """Session-formatted BuildCharId ('0|99' idle vs '701|99' targeted), KvK ServerToLocalPos array path, and fighting troop with stale speed>0 + empty path."""
        scen = r"""
        WorldMapHandler.BuildCharId = function(self, id)
            return tostring(id) .. "|99"
        end
        KingdomGroupMgr = {
            ServerToLocalPos = function(self, x, y)
                return x - 1000, y - 1000
            end,
        }

        local ptSessionTgt  = __add_node("701|99", 1, 2, 520, 500, 120000)
        local ptKvkPath     = __add_node("702|99", 1, 2, 530, 500, 120000)
        local ptFightSpeed  = __add_node("703|99", 1, 2, 540, 500, 120000)
        local ptClean       = __add_node("704|99", 1, 2, 560, 500, 120000)

        -- Enemy targeting 701|99
        _SIM.allChars["8701|99"] = {
            id = "8701|99",
            charType = message_pb.Square,
            moveState = WorldMapHandler.MoveState.Move,
            moveTarget = { charId = "701|99" },
            troop = { troopId = 8701 },
        }
        -- Idle troop with BuildCharId(0) = "0|99" (must NOT pollute or false-positive)
        _SIM.allChars["8702|99"] = {
            id = "8702|99",
            charType = message_pb.Square,
            moveState = WorldMapHandler.MoveState.Idle,
            moveTarget = { charId = "0|99" },
            pos = { x = 800, y = 800 },
            troop = { troopId = 8702 },
        }
        -- KvK enemy moving via ENABLE_CWORLDOBJ array path in SERVER coords (1530, 1500) -> local (530, 500)
        _SIM.allChars["8703|99"] = {
            id = "8703|99",
            charType = message_pb.Square,
            moveState = WorldMapHandler.MoveState.Move,
            moveId = 77,
            path = { { 1700, 1700 }, { 1530, 1500 } },
            troop = { troopId = 8703 },
        }
        -- Fighting enemy on (540, 500) with stale speed > 0 and empty path
        _SIM.allChars["8704|99"] = {
            id = "8704|99",
            charType = message_pb.Square,
            speed = 12,
            isFighting = true,
            path = {},
            pos = { x = 540, y = 500 },
            troop = { troopId = 8704 },
        }

        local contestedCids, _ = RssSearchHandler:CollectContestedFarmTargets()
        local picked = RssSearchHandler:SelectBestAutoFarmPoint(
            { ptSessionTgt, ptKvkPath, ptFightSpeed, ptClean },
            2, 1
        )
        __RESULT = {
            zeroPolluted = (contestedCids["0|99"] == true),
            pickedCharId = picked and picked.CharId or "",
        }
        """
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                res = _run_scenario(ed, scen)
                self.assertFalse(res["zeroPolluted"])
                self.assertEqual(res["pickedCharId"], "704|99")

    def test_slow_remote_view_sync_waits_second_tick_and_catches_enemy(self):
        """If UpdateViewReq response is delayed past the 1st 900ms tick and arrives before the 2nd tick, AutoFarm must still catch the enemy and NOT blindly dispatch."""
        scen = r"""
        __add_node(801, 1, 2, 530, 500, 120000, nil, true)
        __add_node(802, 1, 2, 580, 500, 120000)

        local syncStartMs = nil
        _SIM.onUpdateView = function(x, y, lv, force)
            if x == 530 and y == 500 then
                syncStartMs = _SIM.nowMs
            end
        end

        -- Simulate 1500ms server latency: populate 801 as enemy-occupied only after 1200ms
        for _ = 1, 18 do
            _SIM.nowMs = _SIM.nowMs + 1000
            if syncStartMs and (_SIM.nowMs - syncStartMs) >= 1200 and not _SIM.nodesByCharId[801] then
                local loaded = {
                    id = 801,
                    charType = message_pb.Rss,
                    pos = { x = 530, y = 500 },
                    rss = { resType = 1, level = 2, remain = 120000, playerId = 55555, player_name = "LateEnemy" },
                }
                _SIM.nodesByCharId[801] = loaded
                _SIM.allChars[801] = loaded
            end
            RssSearchHandler:AutoFarmTick()
            if _SIM.pendingSearch then
                local s = _SIM.pendingSearch
                _SIM.pendingSearch = nil
                local key = RssSearchHandler:GetKey(s.rssType, s.lv)
                RssSearchData.LocalData[key] = { Tick = MapData.tick, Points = _SIM.searchPoints[key] or {} }
                RssSearchHandler:HandleAutoFarmSearchResult(s.rssType, s.lv, key)
            end
        end

        __RESULT = { dispatches = _SIM.dispatches }
        """
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                res = _run_scenario(ed, scen)
                self.assertEqual(len(res["dispatches"]), 1)
                self.assertEqual(res["dispatches"][0]["charId"], 802)

    def test_alliance_mine_under_attack_skipped_peaceful_allowed(self):
        """Alliance Mine with isFighting=true must be skipped, while a peaceful Alliance Mine (even with allies) is dispatched."""
        scen = r"""
        local f = io.open(_SIM.cacheDir .. "autofarm_alliance.on", "w")
        f:write("1"); f:close()
        AllianceBuildHandler = {
            GetAllianceMineList = function()
                return {
                    { charId = 901, allianceId = 55, buildType = 1, isFighting = true, pos = { x = 510, y = 500 }, remain = 500000 },
                    { charId = 902, allianceId = 55, buildType = 1, isFighting = false, pos = { x = 530, y = 500 }, remain = 500000 },
                }
            end,
            IsAllianceMine = function() return true end,
            GetResTypeByAllianceMineType = function() return const_pb.Food end,
        }
        __run_ticks(3, 3000)
        __RESULT = { dispatches = _SIM.dispatches }
        """
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                res = _run_scenario(ed, scen)
                self.assertEqual(len(res["dispatches"]), 1)
                self.assertEqual(res["dispatches"][0]["charId"], 902)

    def test_real_rok_udata_load_buff_and_siege_priority(self):
        """Real RoK TrainingHandler:GetUnitLoad() returns nil; CalcAutoFarmUnits must read uData.Load, apply BuffHandler+HeroHandler load buffs, and prioritize Siege (highest load) before combat troops."""
        scen = r"""
        TrainingHandler.UnitType = { Infantry = 1, Cavalry = 2, Archery = 3, Siege = 4 }
        TrainingHandler.GetUnitLoad = function() return nil end
        TrainingHandler.GetAllUnit = function()
            return {
                { unitId = 104, unitCount = 50000 }, -- T4 Infantry (Load=16)
                { unitId = 401, unitCount = 1000 },  -- T1 Siege (Load=20)
                { unitId = 404, unitCount = 3000 },  -- T4 Siege (Load=32)
            }
        end
        TrainingHandler.GetUnitData = function(self, id)
            if id == 404 then return { Type = 4, Tier = 4, Load = 32 } end
            if id == 401 then return { Type = 4, Tier = 1, Load = 20 } end
            return { Type = 1, Tier = 4, Load = 16 }
        end
        BuffHandler = {
            GetBuffValueByKey = function(self, k)
                if k == "Troops_Load" then return 0.25 end
                return 0
            end,
        }
        HeroHandler.GetHeroBuffValue = function(self, hid, vice, buffId)
            if buffId == 8000 then return 0.25 end
            return 0
        end

        -- Case A: 96,000 Food, loadMult = 1.5 -> T4 Siege effLoad = 48 -> exact 2000 T4 Siege
        local u1, cnt1, load1 = RssSearchHandler:CalcAutoFarmUnits(15, 50000, 1, 1, 1, 3, 96000, nil)
        -- Case B: 200,000 Food, loadMult = 1.5 -> 3000 T4 Siege (144,000) + 1000 T1 Siege (30,000) + ceil(26000/24)=1084 T4 Inf
        local u2, cnt2, load2 = RssSearchHandler:CalcAutoFarmUnits(15, 50000, 1, 1, 1, 4, 200000, nil)

        __RESULT = {
            u1 = u1, cnt1 = cnt1, load1 = load1,
            u2 = u2, cnt2 = cnt2, load2 = load2,
        }
        """
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                res = _run_scenario(ed, scen)
                self.assertEqual(len(res["u1"]), 1)
                self.assertEqual(res["u1"][0]["unitId"], 404)
                self.assertEqual(res["u1"][0]["unitCount"], 2000)
                self.assertEqual(len(res["u2"]), 3)
                self.assertEqual(res["u2"][0], {"unitId": 404, "unitCount": 3000})
                self.assertEqual(res["u2"][1], {"unitId": 401, "unitCount": 1000})
                self.assertEqual(res["u2"][2], {"unitId": 104, "unitCount": 1084})

    def test_fast_burst_four_marches_single_sweep_zero_collisions(self):
        """With 4 open slots & 4 gathering heroes, AutoFarm must sweep ONCE, burst-dispatch all 4 marches via cache-first + ACK chaining, never reuse a hero or collide on the same node, and skip perimeter-targeted nodes."""
        scen = r"""
        _SIM.maxMarches = 4
        HeroHandler.Heros = { { Id = 15 }, { Id = 24 }, { Id = 34 }, { Id = 38 } }
        local searchCount = 0
        local origSearch = RssSearchHandler.Search
        RssSearchHandler.Search = function(self, rssType, lv)
            if rssType == 0 then return origSearch(self, rssType, lv) end
            searchCount = searchCount + 1
            local key = self:GetKey(rssType, lv)
            RssSearchData.LocalData[key] = {
                Tick = MapData.tick,
                Points = _SIM.searchPoints[key] or {},
            }
            self:HandleAutoFarmSearchResult(rssType, lv, key)
        end

        -- Simulate REAL async DispatchTroopReq (ACK arrives 100ms later, BEFORE GetMyTroops updates!)
        local pendingAcks = {}
        WorldMgr.DispatchTroopReq = function(self, heros, units, tag, dstPos, targetCharId, stay)
            local hid = heros and heros[1] or 0
            _SIM.dispatches[#_SIM.dispatches + 1] = {
                heroId = hid,
                charId = targetCharId,
                dstX = dstPos and dstPos.x or 0,
                dstY = dstPos and dstPos.y or 0,
            }
            pendingAcks[#pendingAcks + 1] = { heroId = hid, charId = targetCharId }
        end

        -- 4 clean nodes + 1 enemy-occupied + 1 node with enemy march stopping 7 units (0.7km) at perimeter
        __add_node(1101, 1, 1, 510, 500, 100000, { rss = { playerId = 99999 } }) -- occupied -> SKIP
        __add_node(1102, 1, 1, 520, 500, 100000) -- enemy stopping at (513, 500) -> SKIP (dist=7, rSq=49<=64)
        __add_node(1103, 1, 1, 540, 500, 100000) -- clean #1
        __add_node(1104, 1, 1, 555, 500, 100000) -- clean #2
        __add_node(1105, 1, 2, 570, 500, 120000) -- clean #3
        __add_node(1106, 1, 2, 585, 500, 120000) -- clean #4

        -- Enemy march stopping 7 units away from 1102 (rSq=49 <= 64)
        _SIM.allChars[9102] = {
            id = 9102,
            charType = message_pb.Square,
            moveState = WorldMapHandler.MoveState.Move,
            moveId = 88,
            path = { { x = 700, y = 700 }, { x = 513, y = 500 } },
            troop = { troopId = 9102 },
        }

        -- Single AutoFarmTick starts chained sweep (Lv1 -> Lv2) and dispatches March #1
        _SIM.nowMs = _SIM.nowMs + 3000
        RssSearchHandler:AutoFarmTick()

        -- Deliver async ACKs 100ms apart (WITHOUT updating _SIM.myTroops yet!) -> burst must launch all 4 marches!
        local guard = 0
        while #pendingAcks > 0 and guard < 10 do
            guard = guard + 1
            local ack = table.remove(pendingAcks, 1)
            _SIM.nowMs = _SIM.nowMs + 100
            RssSearchHandler:OnAutoFarmDispatchAck(1)
        end

        __RESULT = {
            searchCount = searchCount,
            dispatches = _SIM.dispatches,
        }
        """
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                res = _run_scenario(ed, scen)
                # Only 1 sweep (2 searches: Lv1 + Lv2), NOT 4 sweeps (8 searches)!
                self.assertEqual(res["searchCount"], 2)
                self.assertEqual(len(res["dispatches"]), 4)
                cids = [d["charId"] for d in res["dispatches"]]
                hids = [d["heroId"] for d in res["dispatches"]]
                self.assertEqual(cids, [1103, 1104, 1105, 1106])
                self.assertEqual(len(set(hids)), 4)

    def test_real_netmessagemgr_callbacks_burst_and_kvk_serverid_collision(self):
        """Faithfully models real RoK NetMessageMgr.ls proto[35] (callbacks removed AFTER cbFunc returns, so HasRequest is true inside both ApiSearchRssAck and ApiDispatchTroopAck), MapData.tick = { Tick = N }, ServerToLocalPosByServerId, and raw numeric targetId vs session CharId."""
        scen = r"""
        _SIM.maxMarches = 4
        HeroHandler.Heros = { { Id = 15 }, { Id = 24 }, { Id = 34 }, { Id = 38 } }
        MapData = { tick = { Tick = 42 } }
        api_module.ApiSearchRssAck = 201
        api_module.ApiDispatchTroopAck = 203

        WorldMapHandler.BuildCharId = function(self, id)
            return tostring(id) .. "|99"
        end
        KingdomGroupMgr = {
            ServerToLocalPosByServerId = function(self, x, y, sid)
                if sid == 4000 then return x - 2000, y - 2000 end
                return x, y
            end,
        }

        -- Realistic NetMessageMgr: table.insert on SendRequest, table.remove AFTER cbFunc returns!
        local callbacks = {}
        local searchReqs = 0
        NetMessageMgr = {
            HasRequest = function(self, api)
                for _, cb in ipairs(callbacks) do
                    if cb.api == api then return true end
                end
                return false
            end,
            GetStruct = function(self, api)
                return {}
            end,
            SendRequest = function(self, api, rq, cbFunc, expectedApi)
                if api == api_module.ApiSearchRssReq then
                    searchReqs = searchReqs + 1
                end
                table.insert(callbacks, { api = api, rq = rq, cbFunc = cbFunc, expectedApi = expectedApi })
            end,
        }

        -- Restore real-like Search + HandlePointsAfterSearch wired through NetMessageMgr
        RssSearchHandler.Search = function(self, rssType, lv)
            if rssType == 0 then return self:AutoFarmTick() end
            if NetMessageMgr:HasRequest(api_module.ApiSearchRssReq) then return end
            local rq = NetMessageMgr:GetStruct(api_module.ApiSearchRssReq)
            rq.ResType = rssType
            rq.Level = lv
            NetMessageMgr:SendRequest(api_module.ApiSearchRssReq, rq, function(isErr, content)
                if not isErr then
                    self:HandlePointsAfterSearch(rssType, lv, content)
                end
            end, api_module.ApiSearchRssAck)
        end
        RssSearchHandler.HandlePointsAfterSearch = function(self, rssType, lv, content)
            local key = self:GetKey(rssType, lv)
            RssSearchData.LocalData[key] = {
                Tick = MapData.tick.Tick,
                Points = _SIM.searchPoints[key] or {},
            }
            self:HandleAutoFarmSearchResult(rssType, lv, key)
        end

        WorldMgr.DispatchTroopReq = function(self, heros, units, tag, dstPos, targetCharId, stay)
            local hid = heros and heros[1] or 0
            _SIM.dispatches[#_SIM.dispatches + 1] = { heroId = hid, charId = targetCharId }
            NetMessageMgr:SendRequest(api_module.ApiDispatchTroopReq, {}, function(isErr, content)
                RssSearchHandler:OnAutoFarmDispatchAck(1)
            end, api_module.ApiDispatchTroopAck)
        end

        -- 2 contested nodes (1 by raw numeric targetId=1201 matching "1201|99", 1 by KvK ServerToLocalPosByServerId path) + 4 clean nodes
        __add_node("1201|99", 1, 1, 515, 500, 100000)
        __add_node("1202|99", 1, 1, 525, 500, 100000)
        __add_node("1203|99", 1, 1, 540, 500, 100000)
        __add_node("1204|99", 1, 1, 555, 500, 100000)
        __add_node("1205|99", 1, 2, 570, 500, 120000)
        __add_node("1206|99", 1, 2, 585, 500, 120000)

        -- Enemy with raw numeric targetId = 1201 (must match "1201|99"!)
        _SIM.allChars["9201|99"] = {
            id = "9201|99",
            charType = message_pb.Square,
            targetId = 1201,
            troop = { troopId = 9201 },
        }
        -- KvK enemy path in server coords (2525, 2500) -> local (525, 500) via ServerToLocalPosByServerId
        _SIM.allChars["9202|99"] = {
            id = "9202|99",
            charType = message_pb.Square,
            moveState = WorldMapHandler.MoveState.Move,
            moveId = 99,
            path = { { 2700, 2700 }, { 2525, 2500 } },
            troop = { troopId = 9202 },
        }

        -- Single AutoFarmTick starts sweep; drain callbacks exactly like real NetMessageMgr proto[35] (cbFunc BEFORE table.remove!)
        _SIM.nowMs = _SIM.nowMs + 3000
        RssSearchHandler:AutoFarmTick()

        local guard = 0
        while #callbacks > 0 and guard < 20 do
            guard = guard + 1
            _SIM.nowMs = _SIM.nowMs + 80
            local entry = callbacks[1]
            -- Call cbFunc WHILE entry is STILL in callbacks[1] (so HasRequest == true during cbFunc!)
            entry.cbFunc(false, { Code = 1 }, entry.expectedApi)
            -- Remove AFTER cbFunc returns (exact NetMessageMgr proto[35] order!)
            table.remove(callbacks, 1)
        end

        __RESULT = {
            searchReqs = searchReqs,
            dispatches = _SIM.dispatches,
            remainingCallbacks = #callbacks,
        }
        """
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                res = _run_scenario(ed, scen)
                # Single sweep (2 searches: Lv1 -> chained Lv2 directly via NetMessageMgr), all 4 marches burst-dispatched!
                self.assertEqual(res["searchReqs"], 2)
                self.assertEqual(res["remainingCallbacks"], 0)
                self.assertEqual(len(res["dispatches"]), 4)
                cids = [d["charId"] for d in res["dispatches"]]
                hids = [d["heroId"] for d in res["dispatches"]]
                self.assertEqual(cids, ["1203|99", "1204|99", "1205|99", "1206|99"])
                self.assertEqual(len(set(hids)), 4)

    def test_cross_box_peer_claims_and_startup_stagger(self):
        """Simulates 2 Sandboxie boxes (Acc_1 and Acc_2) sharing Accounts/:
        1. Acc_1 dispatches to node 7001 -> writes Acc_1/save/autofarm_claims.txt on disk.
        2. Acc_2 has FARM_STAGGER_MS=1500 and PEER_BOXES=Acc_1:
           - At t=0 it waits (no stampede!).
           - After 1500ms it reads Acc_1/save/autofarm_claims.txt via CollectContestedFarmTargets,
             skips 7001, and dispatches cleanly to 7002 instead."""
        import tempfile

        with tempfile.TemporaryDirectory() as tmp:
            acc1_save = os.path.join(tmp, "Acc_1", "save")
            acc2_save = os.path.join(tmp, "Acc_2", "save")
            os.makedirs(acc1_save, exist_ok=True)
            os.makedirs(acc2_save, exist_ok=True)
            with open(os.path.join(acc1_save, "autofarm.on"), "w", encoding="utf-8") as f:
                f.write("1")
            with open(os.path.join(acc1_save, "autofarm_r1.on"), "w", encoding="utf-8") as f:
                f.write("1")
            with open(os.path.join(acc2_save, "autofarm.on"), "w", encoding="utf-8") as f:
                f.write("1")
            with open(os.path.join(acc2_save, "autofarm_r1.on"), "w", encoding="utf-8") as f:
                f.write("1")
            with open(os.path.join(acc1_save, "autofarm_cfg.txt"), "w", encoding="utf-8") as f:
                f.write("MAX_KM=50\nMIN_RSS=100\nFARM_ALLIANCE=0\nMY_BOX=Acc_1\nFARM_STAGGER_MS=0\nPEER_BOXES=Acc_2\n")
            with open(os.path.join(acc2_save, "autofarm_cfg.txt"), "w", encoding="utf-8") as f:
                f.write("MAX_KM=50\nMIN_RSS=100\nFARM_ALLIANCE=0\nMY_BOX=Acc_2\nFARM_STAGGER_MS=1500\nPEER_BOXES=Acc_1\n")

            acc1_lua = acc1_save.replace("\\", "/") + "/"
            acc2_lua = acc2_save.replace("\\", "/") + "/"

            scen = f"""
            _SIM.maxMarches = 1
            HeroHandler.Heros = {{ {{ Id = 15 }} }}
            __add_node(7001, 1, 1, 515, 500, 100000)
            __add_node(7002, 1, 1, 540, 500, 100000)

            -- Box 1 (Acc_1) runs at t=0 (stagger=0) and dispatches to nearest node 7001, writing autofarm_claims.txt
            eng.GetCachePath = function() return "{acc1_lua}" end
            __run_ticks(4, 3000)
            local box1Cid = (_SIM.dispatches[1] and _SIM.dispatches[1].charId) or 0

            -- Simulate Box 2 (Acc_2) fresh instance with stagger=1500ms and PEER_BOXES=Acc_1
            RssSearchHandler._farmWasEnabled = false
            RssSearchHandler._farmStartReadyAtMs = 0
            RssSearchHandler._farmClaimedNodes = {{}}
            RssSearchHandler._farmMarchByHero = {{}}
            RssSearchHandler._farmBusyChars = {{}}
            RssSearchHandler._farmSweepActive = false
            RssSearchHandler._farmSweepBest = nil
            RssSearchHandler._farmOrderIdx = 1
            RssSearchHandler._lastPendingHeroId = nil
            RssSearchHandler._lastPendingCharId = nil
            RssSearchHandler._lastPendingTs = nil
            RssSearchHandler.isAutoFarmSearch = false
            RssSearchHandler.autoFarmTick = 0
            RssSearchHandler.autoFarmWaitMs = 0
            _SIM.pendingSearch = nil
            _SIM.dispatches = {{}}
            _SIM.myTroops = {{}}
            eng.GetCachePath = function() return "{acc2_lua}" end

            -- First tick for Acc_2: must wait due to FARM_STAGGER_MS=1500 (0 dispatches!)
            __run_ticks(1, 100)
            local dispDuringStagger = #_SIM.dispatches

            -- Advance clock past 1500ms stagger: Acc_2 must read Acc_1/save/autofarm_claims.txt, skip 7001, pick 7002!
            __run_ticks(4, 1600)
            local box2Cid = (_SIM.dispatches[1] and _SIM.dispatches[1].charId) or 0

            __RESULT = {{
                box1Cid = box1Cid,
                dispDuringStagger = dispDuringStagger,
                box2Cid = box2Cid,
            }}
            """
            for ed in EDITIONS:
                with self.subTest(edition=ed):
                    # Clean claims file between editions
                    cfile = os.path.join(acc1_save, "autofarm_claims.txt")
                    if os.path.exists(cfile):
                        os.remove(cfile)
                    res = _run_scenario(ed, scen)
                    self.assertEqual(res["box1Cid"], 7001)
                    self.assertEqual(res["dispDuringStagger"], 0)
                    self.assertEqual(res["box2Cid"], 7002)

    def test_userdata_unitdata_vector2_path_and_full_node_clear_multi_slot(self):
        """Real RoK returns Lua 5.1 userdata for GetUnitData/GetGatherTileConfig and UnityEngine.Vector2 in ch.path; Siege must still be prioritized first, incoming Vector2 marches skipped, and multi-slot openSlots must NOT slash slotCap below full node clear load."""
        scen = r"""
        local function make_ud(tbl, strict)
            local p = newproxy(true)
            getmetatable(p).__index = function(_, k)
                if strict and tbl[k] == nil then
                    error("C# field '" .. tostring(k) .. "' does not exist")
                end
                return tbl[k]
            end
            return p
        end

        UnitType = { Infantry = 1, Cavalry = 2, Archery = 3, Siege = 4 }
        TrainingHandler.UnitType = nil
        TrainingHandler.GetUnitLoad = function() return nil end
        TrainingHandler.GetAllUnit = function()
            return {
                { unitId = 104, unitCount = 30000 }, -- T4 Infantry (Load=16)
                { unitId = 404, unitCount = 30000 }, -- T4 Siege (Load=32)
            }
        end
        TrainingHandler.GetUnitData = function(self, id)
            if id == 404 then return make_ud({ Type = 4, BuildingType = 14, Tier = 4, Load = 32 }, false) end
            return make_ud({ Type = 1, BuildingType = 11, Tier = 4, Load = 16 }, false)
        end
        WorldMapHandler.GetRssLoadRatio = function() return nil end
        WorldMapHandler.GetGatherTileConfig = function(self, rt, lv, sch)
            if rt == 3 then return make_ud({ LoadRaito = 1.4, Max = 600000 }, false) end
            return make_ud({ LoadRaito = 1.0, Max = 600000 }, false)
        end

        -- 1. With openSlots=4 and totalIdle=60,000 < heroCap(50,000)*4(200,000),
        --    old code slashed slotCap to 15,000 (480k load < 840k reqLoad -> partial node!).
        --    Fixed code MUST allocate 26,250 T4 Siege (26250 * 32 = 840,000 == 600,000 * 1.4) to clear 100%!
        local u1, cnt1, load1 = RssSearchHandler:CalcAutoFarmUnits(15, 50000, 4, 3, 3, 5, 600000, nil)

        -- 2. Incoming enemy march whose ch.path uses strict UnityEngine.Vector2 userdata (only .x and .y)
        __add_node(8101, 1, 1, 515, 500, 100000) -- enemy Vector2 path ends at (515, 500) -> SKIP!
        __add_node(8102, 1, 1, 540, 500, 100000) -- clean -> DISPATCH!
        _SIM.allChars[98101] = {
            id = 98101,
            charType = message_pb.Square,
            moveState = WorldMapHandler.MoveState.Move,
            moveId = 77,
            pos = make_ud({ x = 600, y = 600 }, true),
            path = {
                make_ud({ x = 600, y = 600 }, true),
                make_ud({ x = 515, y = 500 }, true),
            },
            troop = { troopId = 98101 },
        }
        __run_ticks(4, 3000)

        __RESULT = {
            u1 = u1,
            cnt1 = cnt1,
            load1 = load1,
            dispatches = _SIM.dispatches,
        }
        """
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                res = _run_scenario(ed, scen)
                self.assertEqual(len(res["u1"]), 1)
                self.assertEqual(res["u1"][0]["unitId"], 404)
                self.assertEqual(res["u1"][0]["unitCount"], 26250)
                self.assertGreaterEqual(res["load1"], 840000)
                self.assertEqual(len(res["dispatches"]), 1)
                self.assertEqual(res["dispatches"][0]["charId"], 8102)

    def test_prefer_clearable_node_over_closer_unclearable_and_wait_when_active(self):
        """AutoFarm must prefer a slightly farther node it can 100% clear over a closer huge node it would leave half-eaten, and if activeMarches > 0 with only un-clearable nodes left, wait for troops to return instead of ruining nodes."""
        scen = r"""
        _SIM.maxMarches = 4
        HeroHandler.Heros = { { Id = 15 }, { Id = 38 } }
        TrainingHandler.GetUnitLoad = function() return nil end
        TrainingHandler.GetAllUnit = function()
            return { { unitId = 404, unitCount = 10000 } } -- max carry load = 320,000
        end
        TrainingHandler.GetUnitData = function(self, id)
            return { Type = 4, BuildingType = 14, Tier = 4, Load = 32 }
        end

        -- Node 8201 is CLOSER (1.5km) but Lv6 Food (1,260,000 > 320,000 -> CANNOT clear)
        -- Node 8202 is FARTHER (4.0km) but Lv4 Food (315,000 <= 320,000 -> CAN clear 100%!)
        __add_node(8201, 1, 2, 515, 500, 1260000)
        __add_node(8202, 1, 1, 540, 500, 315000)

        __run_ticks(4, 3000)
        local firstCid = (_SIM.dispatches[1] and _SIM.dispatches[1].charId) or 0

        -- Now simulate 1 active march out gathering, and ONLY un-clearable 1,260,000 node 8201 remaining:
        _SIM.dispatches = {}
        _SIM.myTroops = {
            [1] = { troopId = 1, charId = 8202, troop = { heros = { { heroId = 15 } } } },
        }
        RssSearchData.LocalData = {}
        _SIM.searchPoints[RssSearchHandler:GetKey(1, 1)] = {}
        __run_ticks(4, 3000)
        local secondDispCnt = #_SIM.dispatches

        __RESULT = {
            firstCid = firstCid,
            secondDispCnt = secondDispCnt,
        }
        """
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                res = _run_scenario(ed, scen)
                self.assertEqual(res["firstCid"], 8202)
                self.assertEqual(res["secondDispCnt"], 0)

    def test_unloaded_remote_lv6_estimated_unclearable_vector2_city_and_kvk_ch_pos(self):
        """Unloaded remote Lv6 node (rem==nil, nodeObj==nil) must be estimated as un-clearable rather than beating a clearable Lv3 node; Vector2 userdata cityChar.pos must work; KvK stationary troop ch.pos must be converted via ServerToLocalPos; and activeMarches>0 must block partial dispatch even when nodeRem==0."""
        scen = r"""
        local function make_ud(tbl, strict)
            local p = newproxy(true)
            getmetatable(p).__index = function(_, k)
                if strict and tbl[k] == nil then
                    error("C# field '" .. tostring(k) .. "' does not exist")
                end
                return tbl[k]
            end
            return p
        end

        -- 1. Strict UnityEngine.Vector2 userdata on cityChar.pos
        local cityObj = WorldMapHandler:GetChar(_SIM.cityId)
        cityObj.pos = make_ud({ x = 500, y = 500 }, true)
        CityBuildHandler = CityBuildHandler or {}
        CityBuildHandler.GetMyCityPos = function() return make_ud({ x = 500, y = 500 }, true) end

        -- KvK coordinate shift: server -> local (-1000, -1000)
        KingdomGroupMgr = {
            ServerToLocalPos = function(self, x, y)
                return x - 1000, y - 1000
            end,
        }

        RssSearchData.MaxLv = { [1] = 3, [2] = 1, [3] = 6, [4] = 1 }
        _SIM.maxMarches = 4
        HeroHandler.Heros = { { Id = 15 }, { Id = 38 } }
        TrainingHandler.GetUnitLoad = function() return nil end
        TrainingHandler.GetAllUnit = function()
            return { { unitId = 404, unitCount = 6250 } } -- max carry load = 6250 * 32 = 200,000
        end
        TrainingHandler.GetUnitData = function(self, id)
            return make_ud({ Type = 4, BuildingType = 14, Tier = 4, Load = 32 }, false)
        end

        -- Node 8301: Lv6 Stone at 1.5km, UNLOADED (nodeObj=nil, RssInfo=nil -> rem=nil!).
        --            Estimated load = 945,000 * 1.4 = 1,323,000 > 200,000 -> CANNOT clear!
        local kStone6 = RssSearchHandler:GetKey(3, 6)
        _SIM.searchPoints[kStone6] = { { CharId = 8301, X = 515, Y = 500 } }

        -- Node 8302: Lv3 Food at 2.5km, occupied by KvK stationary enemy whose ch.pos is in SERVER coords (1525, 1500)
        __add_node(8302, 1, 3, 525, 500, 168000)
        _SIM.allChars[98302] = {
            id = 98302,
            charType = message_pb.Square,
            moveState = WorldMapHandler.MoveState.Idle,
            pos = make_ud({ x = 1525, y = 1500 }, true),
            troop = { troopId = 98302 },
        }

        -- Node 8303: Lv3 Food at 3.5km, clean & clearable (168,000 <= 200,000)
        __add_node(8303, 1, 3, 535, 500, 168000)

        local f3 = io.open(_SIM.cacheDir .. "autofarm_r3.on", "w")
        f3:write("1"); f3:close()

        __run_ticks(14, 3000)
        local firstCid = (_SIM.dispatches[1] and _SIM.dispatches[1].charId) or 0

        -- 2. Now simulate activeMarches=1 and ONLY the unloaded Lv6 Stone node 8301 remaining (UpdateViewReq no-op -> nodeRem==0).
        --    Pre-dispatch guard must still estimate Lv6 Stone > 200,000 and refuse to dispatch!
        _SIM.dispatches = {}
        _SIM.myTroops = {
            [1] = { troopId = 1, charId = 8303, troop = { heros = { { heroId = 15 } } } },
        }
        RssSearchData.LocalData = {}
        _SIM.searchPoints[RssSearchHandler:GetKey(1, 3)] = {}
        __run_ticks(14, 3000)
        local secondDispCnt = #_SIM.dispatches

        __RESULT = {
            firstCid = firstCid,
            secondDispCnt = secondDispCnt,
        }
        """
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                res = _run_scenario(ed, scen)
                self.assertEqual(res["firstCid"], 8303)
                self.assertEqual(res["secondDispCnt"], 0)

    def test_real_rok_18unit_tile_perimeter_and_midmarch_auto_recall(self):
        """Real RoK world coords (1 tile = 18 world units, 2x2 node = 36x36):
        1. Incoming march whose path ends 25 world units from node center (edge of node) MUST be caught (rSq=1024).
        2. Mid-march collision guard MUST immediately recall our march via WorldMgr:ReceiveTroopReq when an enemy or closer ally converges on our target node."""
        scen = r"""
        _SIM.cityPos = { x = 18600, y = 13600 }
        local cityObj = WorldMapHandler:GetChar(_SIM.cityId)
        cityObj.pos = _SIM.cityPos
        _SIM.maxMarches = 1
        HeroHandler.Heros = { { Id = 15 } }
        UserHandler.GetPlayerId = function() return 1001 end
        UserHandler.GetAllianceId = function() return 500 end

        local recalled = {}
        WorldMgr.ReceiveTroopReq = function(self, tid)
            recalled[#recalled + 1] = tid
        end

        -- Node 9101 at (18683, 13685) has an incoming march whose path ends on its edge (18663, 13670) -> 25 world units away!
        -- Node 9102 at (18800, 13685) is clean.
        __add_node(9101, 1, 1, 18683, 13685, 100000)
        __add_node(9102, 1, 1, 18800, 13685, 100000)
        _SIM.allChars[99101] = {
            id = 99101,
            charType = message_pb.Square,
            playerId = 2002,
            allianceId = 500,
            moveState = WorldMapHandler.MoveState.Move,
            moveId = 12,
            pos = { x = 18620, y = 13620 },
            path = { { 18620, 13620 }, { 18663, 13670 } },
            troop = { troopId = 99101, playerId = 2002, allianceId = 500 },
        }

        -- Part 1: Pre-dispatch MUST skip 9101 (edge path 25 units away) and pick clean 9102
        __run_ticks(4, 3000)
        local pickedCid = (_SIM.dispatches[1] and _SIM.dispatches[1].charId) or 0

        -- Part 2: Simulate our march (troopId=5001) ALREADY marching toward 9102 at (18620, 13685),
        -- while a closer ally [k194]xirco31 at (18740, 13685) ALSO converges on 9102!
        _SIM.myTroops = {
            [1] = {
                id = 55001,
                charType = message_pb.Square,
                playerId = 1001,
                allianceId = 500,
                moveState = WorldMapHandler.MoveState.Move,
                moveId = 55,
                pos = { x = 18620, y = 13685 },
                moveTarget = { charId = 9102 },
                troop = { troopId = 5001, heros = { { heroId = 15 } } },
            },
        }
        _SIM.allChars[99102] = {
            id = 99102,
            charType = message_pb.Square,
            playerId = 3003,
            allianceId = 500,
            moveState = WorldMapHandler.MoveState.Move,
            moveId = 88,
            pos = { x = 18740, y = 13685 },
            path = { { 18740, 13685 }, { 18782, 13675 } },
            troop = { troopId = 99102, playerId = 3003, allianceId = 500 },
        }
        __run_ticks(1, 3000)

        __RESULT = {
            pickedCid = pickedCid,
            recalled = recalled,
            blacklisted9102 = (tonumber(RssSearchHandler._farmBadNodes["9102"]) or 0) > _SIM.nowMs,
        }
        """
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                res = _run_scenario(ed, scen)
                self.assertEqual(res["pickedCid"], 9102)
                self.assertEqual(res["recalled"], [5001])
                self.assertTrue(res["blacklisted9102"])

    def test_multibox_nearby_partition_and_host_peer_claims_file(self):
        """1. Three boxes (BOX_INDEX=0,1,2; BOX_COUNT=3) scanning the exact same 3 nearby nodes at t=0
        with zero claim files must deterministically partition them (9501, 9502, 9503) with zero collisions.
        2. Even when PEER_BOXES is empty (strict Sandboxie isolation), autofarm_peer_claims.txt inside
        the box's own save/ folder blocks peer-claimed nodes."""
        import tempfile

        with tempfile.TemporaryDirectory() as tmp:
            saves = []
            for idx in range(3):
                sv = os.path.join(tmp, f"Acc_{idx + 1}", "save")
                os.makedirs(sv, exist_ok=True)
                with open(os.path.join(sv, "autofarm.on"), "w", encoding="utf-8") as f:
                    f.write("1")
                with open(os.path.join(sv, "autofarm_r1.on"), "w", encoding="utf-8") as f:
                    f.write("1")
                with open(os.path.join(sv, "autofarm_cfg.txt"), "w", encoding="utf-8") as f:
                    f.write(f"MAX_KM=50\nMIN_RSS=100\nFARM_ALLIANCE=0\nMY_BOX=Acc_{idx + 1}\nBOX_INDEX={idx}\nBOX_COUNT=3\nFARM_STAGGER_MS=0\n")
                saves.append(sv.replace("\\", "/") + "/")

            # Also create a 4th isolated box with autofarm_peer_claims.txt claiming 9501 & 9502
            sv_iso = os.path.join(tmp, "IsoBox", "save")
            os.makedirs(sv_iso, exist_ok=True)
            with open(os.path.join(sv_iso, "autofarm.on"), "w", encoding="utf-8") as f:
                f.write("1")
            with open(os.path.join(sv_iso, "autofarm_r1.on"), "w", encoding="utf-8") as f:
                f.write("1")
            with open(os.path.join(sv_iso, "autofarm_cfg.txt"), "w", encoding="utf-8") as f:
                f.write("MAX_KM=50\nMIN_RSS=100\nFARM_ALLIANCE=0\nBOX_INDEX=0\nBOX_COUNT=1\n")
            with open(os.path.join(sv_iso, "autofarm_peer_claims.txt"), "w", encoding="utf-8") as f:
                f.write("4000|9501|510|500|9999999999\n4000|9502|518|500|9999999999\n")
            iso_lua = sv_iso.replace("\\", "/") + "/"

            scen = f"""
            local pts = {{
                __add_node(9501, 1, 1, 510, 500, 100000),
                __add_node(9502, 1, 1, 518, 500, 100000),
                __add_node(9503, 1, 1, 526, 500, 100000),
            }}
            local picks = {{}}
            local dirs = {{ "{saves[0]}", "{saves[1]}", "{saves[2]}" }}
            for i = 1, 3 do
                eng.GetCachePath = function() return dirs[i] end
                local p = RssSearchHandler:SelectBestAutoFarmPoint(pts, 1, 1)
                picks[i] = p and p.CharId or 0
            end
            eng.GetCachePath = function() return "{iso_lua}" end
            local pIso = RssSearchHandler:SelectBestAutoFarmPoint(pts, 1, 1)
            __RESULT = {{
                picks = picks,
                isoPick = pIso and pIso.CharId or 0,
            }}
            """
            for ed in EDITIONS:
                with self.subTest(edition=ed):
                    res = _run_scenario(ed, scen)
                    self.assertEqual(res["picks"], [9501, 9502, 9503])
                    self.assertEqual(res["isoPick"], 9503)

    def test_instant_enable_wakeup_multibox_zero_stagger_and_vector2_city_fallback(self):
        """1. Turning autofarm.on ON 100ms after an OFF tick must bypass the 2500ms idle wait and dispatch immediately.
        2. Multi-box configs with BOX_COUNT=4 and FARM_STAGGER_MS=1500/3000/4500 must NOT stall on startup
           because BOX_INDEX deterministic partitioning is active, dispatching all 4 boxes to 4 distinct nodes immediately.
        3. When cityChar is nil and CityBuildHandler:GetMyCityPos() returns a strict Vector2 userdata,
           AutoFarmTick must still call WorldMgr:UpdateViewReq."""
        with tempfile.TemporaryDirectory() as tmp:
            saves = []
            for idx in range(4):
                sv = os.path.join(tmp, f"Acc_{idx + 1}", "save")
                os.makedirs(sv, exist_ok=True)
                with open(os.path.join(sv, "autofarm_r1.on"), "w", encoding="utf-8") as f:
                    f.write("1")
                with open(os.path.join(sv, "autofarm_cfg.txt"), "w", encoding="utf-8") as f:
                    f.write(
                        f"MAX_KM=50\nMIN_RSS=100\nFARM_ALLIANCE=0\nMY_BOX=Acc_{idx + 1}\n"
                        f"BOX_INDEX={idx}\nBOX_COUNT=4\nFARM_STAGGER_MS={idx * 1500}\n"
                    )
                saves.append(sv.replace("\\", "/") + "/")

            scen = f"""
            local function make_ud(tbl)
                local p = newproxy(true)
                getmetatable(p).__index = function(_, k)
                    if tbl[k] == nil then error("missing field " .. tostring(k)) end
                    return tbl[k]
                end
                return p
            end

            _SIM.maxMarches = 1
            HeroHandler.Heros = {{ {{ Id = 15 }} }}
            __add_node(9601, 1, 1, 510, 500, 100000)
            __add_node(9602, 1, 1, 515, 500, 100000)
            __add_node(9603, 1, 1, 520, 500, 100000)
            __add_node(9604, 1, 1, 525, 500, 100000)

            -- Part 1 + 2: For each of the 4 boxes, run an OFF tick (sets autoFarmWaitMs=2500),
            -- then write autofarm.on and advance only +100ms: MUST wake up and dispatch immediately!
            local dirs = {{ "{saves[0]}", "{saves[1]}", "{saves[2]}", "{saves[3]}" }}
            local picked = {{}}
            for bi = 1, 4 do
                RssSearchHandler._farmLastOnSeen = false
                RssSearchHandler._farmWasEnabled = false
                RssSearchHandler._farmStartReadyAtMs = 0
                RssSearchHandler._farmClaimedNodes = {{}}
                RssSearchHandler._farmMarchByHero = {{}}
                RssSearchHandler._farmBusyChars = {{}}
                RssSearchHandler._farmSweepActive = false
                RssSearchHandler._farmSweepBest = nil
                RssSearchHandler._farmOrderIdx = 1
                RssSearchHandler._lastPendingHeroId = nil
                RssSearchHandler._lastPendingCharId = nil
                RssSearchHandler._lastPendingTs = nil
                RssSearchHandler.isAutoFarmSearch = false
                RssSearchHandler.autoFarmTick = 0
                RssSearchHandler.autoFarmWaitMs = 2500
                RssSearchData.LocalData = {{}}
                _SIM.pendingSearch = nil
                _SIM.dispatches = {{}}
                _SIM.myTroops = {{}}
                eng.GetCachePath = function() return dirs[bi] end

                -- OFF tick at t0: sets autoFarmTick = nowMs, autoFarmWaitMs = 2500
                _SIM.nowMs = 200000 + bi * 10000
                RssSearchHandler:AutoFarmTick()

                -- User enables autofarm.on; only +100ms elapses (way less than 2500ms and way less than 4500ms stagger!)
                local fon = io.open(dirs[bi] .. "autofarm.on", "w")
                fon:write("1"); fon:close()
                _SIM.nowMs = _SIM.nowMs + 100
                RssSearchHandler:AutoFarmTick()
                -- Deliver search callbacks within same tick window (no extra 2500ms wait!)
                for _ = 1, 6 do
                    if _SIM.pendingSearch then
                        local ps = _SIM.pendingSearch
                        _SIM.pendingSearch = nil
                        local key = RssSearchHandler:GetKey(ps.rssType, ps.lv)
                        RssSearchData.LocalData[key] = {{
                            Tick = MapData.tick,
                            Points = _SIM.searchPoints[key] or {{}},
                        }}
                        RssSearchHandler:HandleAutoFarmSearchResult(ps.rssType, ps.lv, key)
                    end
                end
                picked[bi] = (_SIM.dispatches[1] and _SIM.dispatches[1].charId) or 0
            end

            -- Part 3: When cityChar is nil and GetMyCityPos returns Vector2 userdata, UpdateViewReq must fire
            _SIM.viewSyncs = {{}}
            local origGetChar = WorldMapHandler.GetChar
            WorldMapHandler.GetChar = function(self, cid)
                if cid == _SIM.cityId then return nil end
                return origGetChar(self, cid)
            end
            CityBuildHandler = {{
                GetMyCityPos = function() return make_ud({{ x = 710, y = 1087 }}) end,
            }}
            RssSearchHandler._lastCityViewSyncMs = 0
            RssSearchHandler.autoFarmTick = 0
            _SIM.nowMs = 500000
            RssSearchHandler:AutoFarmTick()

            __RESULT = {{
                picked = picked,
                viewSyncX = (_SIM.viewSyncs[1] and _SIM.viewSyncs[1].x) or 0,
                viewSyncY = (_SIM.viewSyncs[1] and _SIM.viewSyncs[1].y) or 0,
            }}
            """
            for ed in EDITIONS:
                with self.subTest(edition=ed):
                    for idx in range(4):
                        fp = os.path.join(tmp, f"Acc_{idx + 1}", "save", "autofarm.on")
                        if os.path.exists(fp):
                            os.remove(fp)
                    res = _run_scenario(ed, scen)
                    self.assertEqual(res["picked"], [9601, 9602, 9603, 9604])
                    self.assertEqual(res["viewSyncX"], 710)
                    self.assertEqual(res["viewSyncY"], 1087)

    def test_fastwake_toggle_within_wait_orderbusy_guard_and_city_view_retry(self):
        """1. Toggling autofarm.on OFF -> ON within a 4500ms wait window must wake up immediately on the rising edge.
        2. While autoorder.on is active (orderBusy=true) and autofarm.on is ON, fastWake must NOT bypass the 2500ms throttle on subsequent ticks.
        3. When cityChar is nil during fastWake, UpdateViewReq must shorten autoFarmWaitMs to 400ms so arrival of cityChar dispatches immediately."""
        with tempfile.TemporaryDirectory() as tmp:
            sv = os.path.join(tmp, "Acc_1", "save")
            os.makedirs(sv, exist_ok=True)
            with open(os.path.join(sv, "autofarm_r1.on"), "w", encoding="utf-8") as f:
                f.write("1")
            with open(os.path.join(sv, "autofarm_cfg.txt"), "w", encoding="utf-8") as f:
                f.write("MAX_KM=50\nMIN_RSS=100\nFARM_ALLIANCE=0\nMY_BOX=Acc_1\nBOX_INDEX=0\nBOX_COUNT=4\nFARM_STAGGER_MS=0\n")
            sv_dir = sv.replace("\\", "/") + "/"

            scen = f"""
            local dir = "{sv_dir}"
            eng.GetCachePath = function() return dir end
            _SIM.maxMarches = 1
            HeroHandler.Heros = {{ {{ Id = 15 }} }}
            __add_node(9701, 1, 1, 510, 500, 100000)

            -- 1. Rapid OFF -> ON toggle while inside 4500ms wait window
            RssSearchHandler._farmLastOnSeen = true
            RssSearchHandler.autoFarmTick = 100000
            RssSearchHandler.autoFarmWaitMs = 4500
            -- OFF tick at +500ms (still inside 4500ms window): must clear _farmLastOnSeen without running body
            _SIM.nowMs = 100500
            RssSearchHandler:AutoFarmTick()
            local seenAfterOff = RssSearchHandler._farmLastOnSeen
            -- Turn ON at +1000ms (still inside 4500ms window): MUST fastWake and start search immediately!
            local fon = io.open(dir .. "autofarm.on", "w"); fon:write("1"); fon:close()
            _SIM.nowMs = 101000
            RssSearchHandler:AutoFarmTick()
            local wokeOnToggle = (_SIM.pendingSearch ~= nil)

            -- 2. orderBusy (autoorder.on) + autofarm.on: second tick +100ms later must NOT bypass 2500ms throttle
            _SIM.pendingSearch = nil
            RssSearchHandler._farmSweepActive = false
            RssSearchHandler._farmLastOnSeen = false
            RssSearchHandler.autoFarmTick = 200000
            RssSearchHandler.autoFarmWaitMs = 2500
            local forder = io.open(dir .. "autoorder.on", "w"); forder:write("1"); forder:close()
            _SIM.nowMs = 200100
            RssSearchHandler:AutoFarmTick() -- rising edge runs body, sees orderBusy, sets tick=200100, waitMs=2500
            local tickAfterFirstOrder = RssSearchHandler.autoFarmTick
            _SIM.nowMs = 200200
            RssSearchHandler:AutoFarmTick() -- +100ms: MUST be throttled (autoFarmTick unchanged!)
            local tickAfterSecondOrder = RssSearchHandler.autoFarmTick
            os.remove(dir .. "autoorder.on")

            -- 3. cityChar == nil during fastWake: must send UpdateViewReq and set autoFarmWaitMs = 400
            local origGetChar = WorldMapHandler.GetChar
            local cityHidden = true
            WorldMapHandler.GetChar = function(self, cid)
                if cityHidden and cid == _SIM.cityId then return nil end
                return origGetChar(self, cid)
            end
            CityBuildHandler = {{ GetMyCityPos = function() return {{ x = 500, y = 500 }} end }}
            _SIM.viewSyncs = {{}}
            _SIM.pendingSearch = nil
            RssSearchHandler._lastCityViewSyncMs = 0
            RssSearchHandler._farmLastOnSeen = false
            RssSearchHandler.autoFarmTick = 300000
            RssSearchHandler.autoFarmWaitMs = 2500
            _SIM.nowMs = 300100
            RssSearchHandler:AutoFarmTick()
            local waitAfterCityNil = RssSearchHandler.autoFarmWaitMs
            -- City arrives 450ms later (< 2500ms, >= 400ms): must start search immediately!
            cityHidden = false
            _SIM.nowMs = 300550
            RssSearchHandler:AutoFarmTick()
            local wokeAfterCityArrived = (_SIM.pendingSearch ~= nil)

            __RESULT = {{
                seenAfterOff = seenAfterOff,
                wokeOnToggle = wokeOnToggle,
                tickAfterFirstOrder = tickAfterFirstOrder,
                tickAfterSecondOrder = tickAfterSecondOrder,
                waitAfterCityNil = waitAfterCityNil,
                wokeAfterCityArrived = wokeAfterCityArrived,
            }}
            """
            for ed in EDITIONS:
                with self.subTest(edition=ed):
                    for fn in ("autofarm.on", "autoorder.on"):
                        fp = os.path.join(sv, fn)
                        if os.path.exists(fp):
                            os.remove(fp)
                    res = _run_scenario(ed, scen)
                    self.assertFalse(res["seenAfterOff"])
                    self.assertTrue(res["wokeOnToggle"])
                    self.assertEqual(res["tickAfterFirstOrder"], 200100)
                    self.assertEqual(res["tickAfterSecondOrder"], 200100)
                    self.assertEqual(res["waitAfterCityNil"], 400)
                    self.assertTrue(res["wokeAfterCityArrived"])


if __name__ == "__main__":
    unittest.main()
