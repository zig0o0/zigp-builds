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
REPO_ROOT = os.path.dirname(BUILD_DIR)
APP_ROOT = os.path.join(REPO_ROOT, "Zigp")
LUA_PATCHES_DIR = os.path.join(BUILD_DIR, "lua_patches")
if LUA_PATCHES_DIR not in sys.path:
    sys.path.insert(0, BUILD_DIR)

from lua_patches import (
    core_codec,
    p03_city_and_troops,
)

_DLL = core_codec._engine_dll
_DLL.luaL_newstate.restype = ctypes.c_void_p
_DLL.luaL_openlibs.argtypes = [ctypes.c_void_p]
_DLL.luaL_loadbuffer.argtypes = [
    ctypes.c_void_p,
    ctypes.c_char_p,
    ctypes.c_size_t,
    ctypes.c_char_p,
]
_DLL.luaL_loadbuffer.restype = ctypes.c_int
_DLL.lua_pcall.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.c_int]
_DLL.lua_pcall.restype = ctypes.c_int
_DLL.lua_setfield.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_char_p]
_DLL.lua_getfield.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_char_p]
_DLL.lua_createtable.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int]
_DLL.lua_tolstring.argtypes = [
    ctypes.c_void_p,
    ctypes.c_int,
    ctypes.POINTER(ctypes.c_size_t),
]
_DLL.lua_tolstring.restype = ctypes.c_char_p
_DLL.lua_close.argtypes = [ctypes.c_void_p]

LUA_GLOBALSINDEX = -10002

_COMPILED_HEADER = None
_CBH_PROTOS = None


def _find_clean_ls_inputs():
    candidates = [
        os.path.join(
            core_codec.GAME_DIR, "MASS_Data", "StreamingAssets", "ls.dat.bak"
        ),
        os.path.join(
            APP_ROOT, "tools", "patch_bundle", "ls.dat.clean_official"
        ),
        os.path.join(APP_ROOT, "tools", "patch_bundle", "ls.dat.bak"),
        os.path.join(
            APP_ROOT, "tools", "patch_bundle", "ls_patch_bundle.zip"
        ),
    ]
    for path in candidates:
        if os.path.isfile(path):
            with zipfile.ZipFile(path, "r") as zf:
                names = set(zf.namelist())
                if {
                    "CityBuildRssHandler.ls",
                    "TrainingHandler.ls",
                    "CityBuildHandler.ls",
                }.issubset(names):
                    return (
                        zf.read("CityBuildRssHandler.ls"),
                        zf.read("TrainingHandler.ls"),
                        zf.read("CityBuildHandler.ls"),
                    )
    raise RuntimeError(
        "Could not locate ls.dat.bak or ls_patch_bundle.zip for CityBuildHandler.ls"
    )


def setUpModule():
    global _COMPILED_HEADER, _CBH_PROTOS
    raw_cbr, raw_th, raw_cbh = _find_clean_ls_inputs()
    dec_cbh = core_codec.crypt_ls(raw_cbh, "CityBuildHandler.ls", encrypt=False)
    _COMPILED_HEADER = core_codec.Reader(dec_cbh).header
    _, _, patched_cbh = p03_city_and_troops.build_city_and_troops_patches(
        raw_cbr, raw_th, raw_cbh
    )
    protos = p03_city_and_troops.get_cbh_auto_protos()
    assert protos is not None and len(protos) == 8
    _CBH_PROTOS = {
        "InspectRealBuilding": protos[0],
        "CanAutoBuildNew": protos[1],
        "PickAutoBuildPos": protos[2],
        "AutoArrangeCityLayout": protos[3],
        "SolveAutoBuildTarget": protos[4],
        "AutoSpeedupTick": protos[5],
        "AutoHealTick": protos[6],
        "AutoBuildTick": protos[7],
    }
    # Sanity check compiled CityBuildHandler.ls loads cleanly in EngineDll.dll
    dec_patched = core_codec.crypt_ls(
        patched_cbh, "CityBuildHandler.ls", encrypt=False
    )
    L = _DLL.luaL_newstate()
    try:
        rc = _DLL.luaL_loadbuffer(
            L, dec_patched, len(dec_patched), b"CityBuildHandler.ls"
        )
        assert rc == 0, f"CityBuildHandler.ls loadbuffer failed: {rc}"
    finally:
        _DLL.lua_close(L)


LUA_PRELUDE = r"""
local function escStr(s)
    s = tostring(s)
    s = s:gsub('\\', '\\\\'):gsub('"', '\\"'):gsub('\n', '\\n'):gsub('\r', '\\r'):gsub('\t', '\\t')
    return '"' .. s .. '"'
end

function __to_json(v)
    local t = type(v)
    if v == nil then return "null"
    elseif t == "boolean" then return v and "true" or "false"
    elseif t == "number" then
        if v ~= v or v == math.huge or v == -math.huge then return "null" end
        if math.floor(v) == v then return string.format("%.0f", v) end
        return tostring(v)
    elseif t == "string" then return escStr(v)
    elseif t == "table" then
        local maxI = 0
        local cnt = 0
        for k, _ in pairs(v) do
            cnt = cnt + 1
            if type(k) == "number" and k >= 1 and math.floor(k) == k and k > maxI then
                maxI = k
            end
        end
        if maxI > 0 and maxI == cnt then
            local parts = {}
            for i = 1, maxI do parts[i] = __to_json(v[i]) end
            return "[" .. table.concat(parts, ",") .. "]"
        else
            local parts = {}
            for k, val in pairs(v) do
                parts[#parts + 1] = escStr(k) .. ":" .. __to_json(val)
            end
            return "{" .. table.concat(parts, ",") .. "}"
        end
    end
    return "null"
end

const_pb = {
    TownCenter = 1,
    Farm = 2,
    Sawmill = 3,
    Quarry = 4,
    SilverMine = 5,
    Hospital = 6,
    Barracks = 7,
    ArcheryRange = 8,
    Stable = 9,
    SiegeWorkshop = 10,
    CityWall = 11,
    GuardTower = 12,
    Campus = 13,
    AllianceCenter = 14,
    Tavern = 15,
    ScoutCamp = 16,
    Storage = 17,
    Market = 18,
    BuildingCastle = 19,
    BuilderHut = 20,
    Shop = 21,
    CourierStation = 22,
    BulletinBoard = 23,
    Monument = 24,
    Smithy = 25,
    Library = 26,
    ExhibitionHall = 27,
    Formation = 28,
    CrystalFactory = 29,

    NoExist = 0,
    Normal = 1,
    Building = 2,
    Upgrading = 3,

    Food = 1,
    Wood = 2,
    Stone = 3,
    Coin = 4,
    Gem = 5,
    Denar = 5,

    EnumItemOpType = {
        Builder = 1,
        AddRes = 2,
        AutoAddRes = 3,
    },
}

api_module = {
    ApiNewBuildingReq = 101,
    ApiUpgradeBuildingReq = 102,
    ApiCompleteBuildingProgReq = 103,
    ApiBuilderBuyReq = 104,
    ApiItemListReq = 105,
    ApiUseItemReq = 106,
    ApiTechniqueEndReq = 107,
    ApiAsHelpRequestReq = 108,
}

_SIM = {
    cacheDir = "__CACHE_DIR__",
    nowMs = 100000,
    nextId = 500,
    buildings = {},
    caps = {
        [1] = 1, [2] = 4, [3] = 4, [4] = 4, [5] = 4, [6] = 4,
        [7] = 1, [8] = 1, [9] = 1, [10] = 1, [11] = 1, [12] = 1,
        [13] = 1, [14] = 1, [15] = 1, [16] = 1, [17] = 1, [18] = 1,
        [19] = 1, [20] = 1, [21] = 1, [22] = 1, [23] = 1, [24] = 1,
        [25] = 1, [26] = 1, [27] = 0, [28] = 0, [29] = 0,
    },
    costs = {},
    preConds = {},
    userRss = { [1] = 10000000, [2] = 10000000, [3] = 10000000, [4] = 10000000, [5] = 0 },
    queues = {
        { id = 1, endTime = -1, buildingId = "" },
        { id = 2, endTime = -1, buildingId = "" },
    },
    permQueues = true,
    inFlight = {},
    actions = {},
    buyQueueCalls = {},
    logs = {},
    mapSize = 41,
}

GameLoadingMgr = { isLogicLoadingPhaseEnd = true }
TutorialMgr = {
    IsInFTE = function() return false end,
    AutoClearStuckTutorial = function() end,
}
GameTimer = {
    ServerTime = function() return _SIM.nowMs end,
    ServerTimeForSession = function() return _SIM.nowMs end,
}
eng = {
    GetCachePath = function() return _SIM.cacheDir end,
}
Utils = {
    FileExists = function(self, p)
        local f = io.open(p, "r")
        if f then f:close(); return true end
        return false
    end,
    GetGDConstValueByKey = function(self, k)
        if k == "Queue2_Building_Gem_Cost" then return 150 end
        if k == "Queue2_Building_Last_Time" then return 172800 end
        return 0
    end,
}
UserHandler = {
    GetPlayerId = function() return 9001 end,
    GetCenterLevel = function()
        local maxLv = 1
        for _, b in ipairs(_SIM.buildings) do
            if b.type == const_pb.TownCenter and b.state == const_pb.Normal and b.lv > maxLv then
                maxLv = b.lv
            end
        end
        return maxLv
    end,
}
CityBuildRssHandler = {
    GetUserRss = function(self, rt) return _SIM.userRss[rt] or 0 end,
}
ItemData = {
    MyItemListInited = true,
    MyItemList = {},
}
ItemHandler = {
    GetMyItemNum = function(self, id) return 99 end,
    GetMyItemsByOpType = function(self, op) return {} end,
}
HealingData = {}
HealingHandler = {}
BuffHandler = {
    GetBuffValueByKey = function(self, k) return 0 end,
}
NetMessageMgr = {
    HasRequest = function(self, api) return _SIM.inFlight[api] == true end,
    GetStruct = function(self, api) return { Item = {} } end,
    SendRequest = function(self, api, req, cb)
        _SIM.inFlight[api] = true
        return true
    end,
}

function GameServerLog(ev, a1, a2, a3)
    _SIM.logs[#_SIM.logs + 1] = {
        e = tostring(ev or ""),
        p1 = tostring(a1 or ""),
        p2 = tostring(a2 or ""),
        p3 = tostring(a3 or ""),
    }
end

local function makeCity()
    local cmap = {}
    for i = 1, (_SIM.mapSize * _SIM.mapSize) do
        cmap[i] = 0
    end
    local city = {
        buildingList = _SIM.buildings,
        GetCityMap = function(self) return cmap end,
        GetPackageBuildingNum = function(self, bType) return 0 end,
        CalcPosValidForNewBuilding = function(self, bType, pos) return true end,
        GetRealBuildingObjByType = function(self, bType)
            local out = {}
            for _, b in ipairs(_SIM.buildings) do
                if b and b.state ~= const_pb.NoExist and b.type == bType then
                    out[#out + 1] = b
                end
            end
            return out
        end,
        GetBuildingObjMaxLv = function(self, bType)
            local best = nil
            for _, b in ipairs(_SIM.buildings) do
                if b and b.state ~= const_pb.NoExist and b.type == bType then
                    if not best or (b.lv or 0) > (best.lv or 0) then
                        best = b
                    end
                end
            end
            return best
        end,
        GetProgressBuildings = function(self)
            local prog = {}
            for _, b in ipairs(_SIM.buildings) do
                if b and (b.state == const_pb.Building or b.state == const_pb.Upgrading) then
                    prog[#prog + 1] = b
                end
            end
            return #prog, prog
        end,
    }
    return city
end

_SIM.myCity = makeCity()

function __add_building(id, bType, lv, state, endTime, x, y)
    local bObj = {
        id = id,
        type = bType,
        lv = lv,
        state = state or const_pb.Normal,
        endTime = endTime or 0,
        x = x or -10,
        y = y or -10,
        GetLogicPosition = function(self) return { x = self.x, y = self.y } end,
    }
    _SIM.buildings[#_SIM.buildings + 1] = bObj
    return bObj
end

function __attach_cbh_helpers(cbh)
    cbh.CITY_GRID_STATE_NORMAL = 0
    cbh.CITY_EDIT_PACK_POS = -9999
    cbh.GetMyCity = function(self) return _SIM.myCity end
    cbh.GetBuildingMaxLimit = function(self, bType)
        local c = _SIM.caps[bType]
        if c == nil then c = 1 end
        return c, c, 0
    end
    cbh.GetBuildingConfigMaxLv = function(self, bType) return 25 end
    cbh.GetBuildingConfigByType = function(self, bType, lv)
        local byType = _SIM.costs[bType]
        if byType and byType[lv] then
            return byType[lv]
        end
        return { Food = 100, Wood = 100, Stone = 0, Coin = 0, BuildingTime = 60 }
    end
    cbh.MakePreCondArry = function(self, bcfg)
        if bcfg and bcfg.PreCond then
            return bcfg.PreCond
        end
        return {}
    end
    cbh.GetBuildSize = function(self, bType) return 3, 3 end
    cbh.GetBuildingName = function(self, bType, lv)
        for k, v in pairs(const_pb) do
            if type(v) == "number" and v == bType then
                return k
            end
        end
        return "B_" .. tostring(bType)
    end
    cbh.IsDHV107BuildingLocked = function(self, bType) return false end
    cbh.IsDeerHunterEarlyMode = function(self) return false end
    cbh.IsDeerHunterNeedIgnore = function(self, bType) return false end
    cbh.MakeCityGridKey = function(self, x, y, mapSize)
        local half = math.ceil((mapSize - 1) * 0.5)
        return (x + half) * mapSize + (y + half) + 1
    end
    cbh.IsPositionInBounds = function(self, pos, mapSize)
        local half = math.ceil((mapSize - 1) * 0.5)
        local minC = -half
        local maxC = mapSize - 1 - half
        return pos.x >= minC and pos.x <= maxC and pos.y >= minC and pos.y <= maxC
    end
    cbh.GetBuildQueue = function(self) return _SIM.queues end
    cbh.GetBuildQueueByIndex = function(self, idx) return _SIM.queues[idx] end
    cbh.CheckBuildQueue = function(self, est) return true end
    cbh.UnlockTwoQueuePermanently = function(self) return _SIM.permQueues == true end
    cbh.ReqBuyQueue = function(self, q2Id, itemIdOrNil, cnt, cb)
        _SIM.buyQueueCalls[#_SIM.buyQueueCalls + 1] = {
            q2Id = q2Id, itemId = itemIdOrNil, cnt = cnt
        }
        _SIM.inFlight[api_module.ApiBuilderBuyReq] = true
        return true
    end
    cbh.BuildingUpgrade = function(self, bId, useGem)
        local targetObj = nil
        for _, b in ipairs(_SIM.buildings) do
            if b.id == bId then targetObj = b; break end
        end
        if targetObj then
            local fromLv = targetObj.lv
            targetObj.state = const_pb.Upgrading
            targetObj.endTime = _SIM.nowMs + 60000
            _SIM.actions[#_SIM.actions + 1] = {
                kind = "UPG",
                id = targetObj.id,
                type = targetObj.type,
                fromLv = fromLv,
                toLv = fromLv + 1,
                useGem = useGem,
            }
            for _, q in ipairs(_SIM.queues) do
                if q.buildingId == nil or q.buildingId == "" then
                    q.buildingId = tostring(targetObj.id)
                    break
                end
            end
        end
        _SIM.inFlight[api_module.ApiUpgradeBuildingReq] = true
    end
    cbh.BuildNewBuilding = function(self, bType, x, y, useGem)
        _SIM.nextId = _SIM.nextId + 1
        local newObj = __add_building(_SIM.nextId, bType, 0, const_pb.Building, _SIM.nowMs + 60000, x, y)
        _SIM.actions[#_SIM.actions + 1] = {
            kind = "NEW",
            id = newObj.id,
            type = bType,
            fromLv = 0,
            toLv = 1,
            x = x,
            y = y,
            useGem = useGem,
        }
        for _, q in ipairs(_SIM.queues) do
            if q.buildingId == nil or q.buildingId == "" then
                q.buildingId = tostring(newObj.id)
                break
            end
        end
        _SIM.inFlight[api_module.ApiNewBuildingReq] = true
    end
    cbh.BuildingUnveil = function(self, bId)
        for _, b in ipairs(_SIM.buildings) do
            if b.id == bId then
                b.state = const_pb.Normal
                if (b.lv or 0) < 1 then b.lv = 1 end
                b.endTime = 0
                for _, q in ipairs(_SIM.queues) do
                    if tostring(q.buildingId) == tostring(bId) then
                        q.buildingId = ""
                    end
                end
                break
            end
        end
    end
    cbh.AutoArrangeCityLayout = nil
end

function __finish_building_id(bId)
    for _, b in ipairs(_SIM.buildings) do
        if b.id == bId then
            if b.state == const_pb.Upgrading then
                b.lv = b.lv + 1
                b.state = const_pb.Normal
            elseif b.state == const_pb.Building then
                b.endTime = _SIM.nowMs
            end
            b.endTime = 0
            for _, q in ipairs(_SIM.queues) do
                if tostring(q.buildingId) == tostring(bId) then
                    q.buildingId = ""
                end
            end
            break
        end
    end
end

function __finish_all_active()
    for _, b in ipairs(_SIM.buildings) do
        if b.state == const_pb.Upgrading then
            b.lv = b.lv + 1
            b.state = const_pb.Normal
            b.endTime = 0
        elseif b.state == const_pb.Building then
            b.endTime = _SIM.nowMs - 1
        end
    end
    for _, q in ipairs(_SIM.queues) do
        q.buildingId = ""
    end
end

function __tick_once()
    _SIM.inFlight = {}
    _SIM.nowMs = _SIM.nowMs + 10000
    CityBuildHandler:AutoBuildTick(_SIM.nowMs, _SIM.myCity)
end
"""


class AutoBuildLuaTests(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.mkdtemp(prefix="rok_ab_lua_")
        self.cache_dir = os.path.join(self.temp_dir, "save")
        os.makedirs(self.cache_dir, exist_ok=True)
        with open(os.path.join(self.cache_dir, "autobuild.on"), "w", encoding="ascii") as f:
            f.write("1")

    def tearDown(self):
        shutil.rmtree(self.temp_dir, ignore_errors=True)

    def _write_cfg(
        self,
        full=0,
        pre=1,
        new=1,
        help_flag=0,
        layout=0,
        hire_b2_gem=1,
        targets=None,
    ):
        lines = [
            f"FULL={int(bool(full))}",
            f"PRE={int(bool(pre))}",
            f"NEW={int(bool(new))}",
            f"HELP={int(bool(help_flag))}",
            f"LAYOUT={int(bool(layout))}",
            f"HIRE_B2_GEM={int(bool(hire_b2_gem))}",
            "SPD=0",
            "SPD_UNIV=0",
        ]
        if targets:
            for k, v in targets.items():
                lines.append(f"{k}={int(v)}")
        with open(
            os.path.join(self.cache_dir, "autobuild_cfg.txt"),
            "w",
            encoding="ascii",
        ) as f:
            f.write("\n".join(lines) + "\n")

    def _run_lua_scenario(self, scenario_lua):
        cache_lua = self.cache_dir.replace("\\", "/") + "/"
        prelude = LUA_PRELUDE.replace("__CACHE_DIR__", cache_lua)

        L = _DLL.luaL_newstate()
        self.assertTrue(L, "luaL_newstate returned null")
        try:
            _DLL.luaL_openlibs(L)

            def exec_chunk(chunk_bytes, name):
                rc = _DLL.luaL_loadbuffer(
                    L, chunk_bytes, len(chunk_bytes), name.encode("utf-8")
                )
                if rc != 0:
                    sz = ctypes.c_size_t(0)
                    err = _DLL.lua_tolstring(L, -1, ctypes.byref(sz))
                    raise AssertionError(
                        f"luaL_loadbuffer failed ({name}): {err.decode('utf-8', 'replace') if err else rc}"
                    )
                rc = _DLL.lua_pcall(L, 0, 0, 0)
                if rc != 0:
                    sz = ctypes.c_size_t(0)
                    err = _DLL.lua_tolstring(L, -1, ctypes.byref(sz))
                    raise AssertionError(
                        f"lua_pcall failed ({name}): {err.decode('utf-8', 'replace') if err else rc}"
                    )

            exec_chunk(prelude.encode("utf-8"), "@prelude.lua")

            _DLL.lua_createtable(L, 0, len(_CBH_PROTOS) + 4)
            for mname, proto in _CBH_PROTOS.items():
                wrap = {
                    "src": proto["src"],
                    "line": 1,
                    "last": 1,
                    "nups": 0,
                    "params": 0,
                    "vararg": 0,
                    "stack": 2,
                    "code": [
                        core_codec.ABx("CLOSURE", 0, 0),
                        core_codec.ABC("RETURN", 0, 2, 0),
                    ],
                    "consts": [],
                    "protos": [proto],
                    "lines": [1, 1],
                    "locs": [],
                    "upvs": [],
                }
                w = core_codec.Writer(_COMPILED_HEADER)
                w.proto(wrap)
                chunk = bytes(w.out)
                rc = _DLL.luaL_loadbuffer(
                    L, chunk, len(chunk), mname.encode("utf-8")
                )
                self.assertEqual(rc, 0, f"load proto {mname} failed: {rc}")
                rc = _DLL.lua_pcall(L, 0, 1, 0)
                self.assertEqual(rc, 0, f"eval proto {mname} failed: {rc}")
                _DLL.lua_setfield(L, -2, mname.encode("utf-8"))
            _DLL.lua_setfield(L, LUA_GLOBALSINDEX, b"CityBuildHandler")

            exec_chunk(
                b"__attach_cbh_helpers(CityBuildHandler)", "@attach_helpers.lua"
            )
            exec_chunk(scenario_lua.encode("utf-8"), "@scenario.lua")

            _DLL.lua_getfield(L, LUA_GLOBALSINDEX, b"__TEST_RESULT")
            sz = ctypes.c_size_t(0)
            res_ptr = _DLL.lua_tolstring(L, -1, ctypes.byref(sz))
            self.assertTrue(res_ptr, "__TEST_RESULT was not set")
            return json.loads(ctypes.string_at(res_ptr, sz.value).decode("utf-8"))
        finally:
            _DLL.lua_close(L)

    def test_01_four_farms_mixed_levels_upgrades_only_highest_never_builds_extra(self):
        for full_flag in (0, 1):
            with self.subTest(full=full_flag):
                self._write_cfg(
                    full=full_flag,
                    pre=1,
                    new=1,
                    targets={"TownCenter": 10, "Farm": 10},
                )
                scen = r"""
                for k = 1, 29 do _SIM.caps[k] = 0 end
                _SIM.caps[const_pb.TownCenter] = 1
                _SIM.caps[const_pb.Farm] = 4

                __add_building(1, const_pb.TownCenter, 10, const_pb.Normal, 0, 0, 0)
                __add_building(11, const_pb.Farm, 5, const_pb.Normal, 0, -10, -10)
                __add_building(12, const_pb.Farm, 1, const_pb.Normal, 0, -13, -10)
                __add_building(13, const_pb.Farm, 1, const_pb.Normal, 0, -10, -13)
                __add_building(14, const_pb.Farm, 1, const_pb.Normal, 0, -13, -13)

                for step = 1, 5 do
                    __tick_once()
                    __finish_all_active()
                end

                local lvs = {}
                for _, b in ipairs(_SIM.buildings) do
                    if b.type == const_pb.Farm then lvs[tostring(b.id)] = b.lv end
                end
                __TEST_RESULT = __to_json({ actions = _SIM.actions, lvs = lvs })
                """
                res = self._run_lua_scenario(scen)
                self.assertEqual(len(res["actions"]), 5)
                for i, act in enumerate(res["actions"]):
                    self.assertEqual(act["kind"], "UPG")
                    self.assertEqual(act["id"], 11)
                    self.assertEqual(act["fromLv"], 5 + i)
                    self.assertEqual(act["toLv"], 6 + i)
                self.assertEqual(res["lvs"], {"11": 10, "12": 1, "13": 1, "14": 1})

    def test_02_equal_lv1_out_of_order_ids_picks_lowest_id_deterministically(self):
        self._write_cfg(
            full=0,
            pre=1,
            new=1,
            targets={"TownCenter": 10, "Farm": 5},
        )
        scen = r"""
        __add_building(1, const_pb.TownCenter, 10, const_pb.Normal, 0, 0, 0)
        __add_building(104, const_pb.Farm, 1, const_pb.Normal, 0, -10, -10)
        __add_building(101, const_pb.Farm, 1, const_pb.Normal, 0, -13, -10)
        __add_building(103, const_pb.Farm, 1, const_pb.Normal, 0, -10, -13)
        __add_building(102, const_pb.Farm, 1, const_pb.Normal, 0, -13, -13)

        for step = 1, 3 do
            __tick_once()
            __finish_all_active()
        end

        __TEST_RESULT = __to_json({ actions = _SIM.actions })
        """
        res = self._run_lua_scenario(scen)
        self.assertEqual(len(res["actions"]), 3)
        self.assertEqual(
            [(a["id"], a["fromLv"], a["toLv"]) for a in res["actions"]],
            [(101, 1, 2), (101, 2, 3), (101, 3, 4)],
        )

    def test_03_active_upgrade_on_highest_copy_waits_instead_of_starting_copy2(self):
        self._write_cfg(
            full=0,
            pre=1,
            new=1,
            targets={"TownCenter": 10, "Farm": 10},
        )
        scen = r"""
        __add_building(1, const_pb.TownCenter, 10, const_pb.Normal, 0, 0, 0)
        __add_building(11, const_pb.Farm, 5, const_pb.Upgrading, _SIM.nowMs + 120000, -10, -10)
        __add_building(12, const_pb.Farm, 5, const_pb.Normal, 0, -13, -10)
        __add_building(13, const_pb.Farm, 1, const_pb.Normal, 0, -10, -13)
        __add_building(14, const_pb.Farm, 1, const_pb.Normal, 0, -13, -13)
        _SIM.queues[1].buildingId = "11"

        local sk, st, sf, sto = CityBuildHandler:SolveAutoBuildTarget(_SIM.myCity, const_pb.Farm, 10, true, true)
        __tick_once()

        __TEST_RESULT = __to_json({
            solveKind = sk,
            solveFrom = sf,
            solveTo = sto,
            actions = _SIM.actions,
            logs = _SIM.logs,
        })
        """
        res = self._run_lua_scenario(scen)
        self.assertEqual(res["solveKind"], "WAIT_UPG")
        self.assertEqual(res["solveFrom"], 5)
        self.assertEqual(res["solveTo"], 6)
        self.assertEqual(len(res["actions"]), 0)
        stats = [lg for lg in res["logs"] if lg["e"] == "AutoFogBuildStat"]
        self.assertTrue(any(lg["p3"].startswith("WAIT_UPG|") for lg in stats))

    def test_04_tc_prerequisite_upgrades_existing_farm_instead_of_building_second(self):
        self._write_cfg(
            full=0,
            pre=1,
            new=1,
            targets={"TownCenter": 10},
        )
        scen = r"""
        _SIM.costs[const_pb.TownCenter] = {
            [6] = {
                Food = 1000, Wood = 1000, Stone = 0, Coin = 0, BuildingTime = 60,
                PreCond = { { preType = const_pb.Farm, preLevel = 5 } },
            },
        }
        __add_building(1, const_pb.TownCenter, 5, const_pb.Normal, 0, 0, 0)
        __add_building(11, const_pb.Farm, 4, const_pb.Normal, 0, -10, -10)

        local sk, st, sf, sto, sobj = CityBuildHandler:SolveAutoBuildTarget(_SIM.myCity, const_pb.TownCenter, 6, true, true)
        __tick_once()

        __TEST_RESULT = __to_json({
            solveKind = sk,
            solveType = st,
            solveFrom = sf,
            solveTo = sto,
            solveId = sobj and sobj.id or 0,
            actions = _SIM.actions,
        })
        """
        res = self._run_lua_scenario(scen)
        self.assertEqual(res["solveKind"], "UPG")
        self.assertEqual(res["solveType"], 2)  # const_pb.Farm
        self.assertEqual(res["solveFrom"], 4)
        self.assertEqual(res["solveTo"], 5)
        self.assertEqual(res["solveId"], 11)
        self.assertEqual(len(res["actions"]), 1)
        self.assertEqual(res["actions"][0]["kind"], "UPG")
        self.assertEqual(res["actions"][0]["id"], 11)
        self.assertEqual(res["actions"][0]["toLv"], 5)

    def test_05_missing_building_builds_one_then_upgrades_only_that_single_copy(self):
        self._write_cfg(
            full=0,
            pre=1,
            new=1,
            targets={"TownCenter": 10, "Farm": 3},
        )
        scen = r"""
        __add_building(1, const_pb.TownCenter, 10, const_pb.Normal, 0, 0, 0)

        -- Tick 1: realCount == 0 -> builds 1 NEW Farm
        __tick_once()
        -- Complete construction & let Phase 1B unveil it
        __finish_all_active()
        __tick_once()
        -- Tick 3: upgrade Farm #1 (1 -> 2)
        __tick_once()
        __finish_all_active()
        -- Tick 4: upgrade Farm #1 (2 -> 3)
        __tick_once()
        __finish_all_active()
        -- Tick 5: Farm #1 is Lv3 -> no more actions
        __tick_once()

        local farmCount = 0
        local farmLv = 0
        for _, b in ipairs(_SIM.buildings) do
            if b.type == const_pb.Farm then
                farmCount = farmCount + 1
                farmLv = b.lv
            end
        end
        __TEST_RESULT = __to_json({
            actions = _SIM.actions,
            farmCount = farmCount,
            farmLv = farmLv,
        })
        """
        res = self._run_lua_scenario(scen)
        self.assertEqual(res["farmCount"], 1)
        self.assertEqual(res["farmLv"], 3)
        self.assertEqual(
            [(a["kind"], a["fromLv"], a["toLv"]) for a in res["actions"]],
            [("NEW", 0, 1), ("UPG", 1, 2), ("UPG", 2, 3)],
        )

    def test_06_city_has_remaining_work_false_when_one_farm_at_target_no_150_ruby_hire(self):
        # Negative case: Farm #1 already Lv10 (target), Farm #2..#4 Lv1 -> NO 150-Ruby Builder #2 hire!
        self._write_cfg(
            full=0,
            pre=1,
            new=1,
            hire_b2_gem=1,
            targets={"TownCenter": 10, "Farm": 10},
        )
        scen_done = r"""
        _SIM.permQueues = false
        _SIM.queues = { { id = 1, endTime = -1, buildingId = "" } }
        _SIM.userRss[const_pb.Gem] = 500
        __add_building(1, const_pb.TownCenter, 10, const_pb.Normal, 0, 0, 0)
        __add_building(11, const_pb.Farm, 10, const_pb.Normal, 0, -10, -10)
        __add_building(12, const_pb.Farm, 1, const_pb.Normal, 0, -13, -10)
        __add_building(13, const_pb.Farm, 1, const_pb.Normal, 0, -10, -13)
        __add_building(14, const_pb.Farm, 1, const_pb.Normal, 0, -13, -13)

        __tick_once()
        __TEST_RESULT = __to_json({
            buyQueueCalls = _SIM.buyQueueCalls,
            logs = _SIM.logs,
        })
        """
        res_done = self._run_lua_scenario(scen_done)
        self.assertEqual(len(res_done["buyQueueCalls"]), 0)
        self.assertFalse(
            any(
                lg["e"] == "AutoFogBuild" and lg["p1"] == "HIRE_B2_GEM"
                for lg in res_done["logs"]
            )
        )

        # Positive control: Farm #1 at Lv9 (< target 10) -> hires Builder #2 for 150 Ruby
        scen_work = r"""
        _SIM.permQueues = false
        _SIM.queues = { { id = 1, endTime = -1, buildingId = "" } }
        _SIM.userRss[const_pb.Gem] = 500
        __add_building(1, const_pb.TownCenter, 10, const_pb.Normal, 0, 0, 0)
        __add_building(11, const_pb.Farm, 9, const_pb.Normal, 0, -10, -10)
        __add_building(12, const_pb.Farm, 1, const_pb.Normal, 0, -13, -10)

        __tick_once()
        __TEST_RESULT = __to_json({
            buyQueueCalls = _SIM.buyQueueCalls,
            logs = _SIM.logs,
        })
        """
        res_work = self._run_lua_scenario(scen_work)
        self.assertEqual(len(res_work["buyQueueCalls"]), 1)
        self.assertTrue(
            any(
                lg["e"] == "AutoFogBuild" and lg["p1"] == "HIRE_B2_GEM"
                for lg in res_work["logs"]
            )
        )

    def test_06b_city_has_remaining_work_respects_active_max_upg_target_lv(self):
        self._write_cfg(
            full=0,
            pre=1,
            new=1,
            hire_b2_gem=1,
            targets={"TownCenter": 10, "Farm": 10},
        )
        # 1) Farm #1 is Upgrading 9->10 on Builder #1 (maxUpgTargetLv == 10 == capLv),
        #    Farm #2 is Normal Lv1 -> NO 150-Ruby Builder #2 hire.
        scen_no_hire = r"""
        _SIM.permQueues = false
        _SIM.queues = { { id = 1, endTime = -1, buildingId = "11" } }
        _SIM.userRss[const_pb.Gem] = 500
        __add_building(1, const_pb.TownCenter, 10, const_pb.Normal, 0, 0, 0)
        __add_building(11, const_pb.Farm, 9, const_pb.Upgrading, _SIM.nowMs + 120000, -10, -10)
        __add_building(12, const_pb.Farm, 1, const_pb.Normal, 0, -13, -10)

        __tick_once()
        __TEST_RESULT = __to_json({
            buyQueueCalls = _SIM.buyQueueCalls,
            logs = _SIM.logs,
        })
        """
        res_no_hire = self._run_lua_scenario(scen_no_hire)
        self.assertEqual(len(res_no_hire["buyQueueCalls"]), 0)
        self.assertFalse(
            any(
                lg["e"] == "AutoFogBuild" and lg["p1"] == "HIRE_B2_GEM"
                for lg in res_no_hire["logs"]
            )
        )

        # 2) Positive control: Farm #1 is Upgrading 5->6 (maxUpgTargetLv == 6 < capLv 10)
        #    -> cityHasRemainingWork() returns true and hires Builder #2 for 150 Ruby.
        scen_hire = r"""
        _SIM.permQueues = false
        _SIM.queues = { { id = 1, endTime = -1, buildingId = "11" } }
        _SIM.userRss[const_pb.Gem] = 500
        __add_building(1, const_pb.TownCenter, 10, const_pb.Normal, 0, 0, 0)
        __add_building(11, const_pb.Farm, 5, const_pb.Upgrading, _SIM.nowMs + 120000, -10, -10)
        __add_building(12, const_pb.Farm, 1, const_pb.Normal, 0, -13, -10)

        __tick_once()
        __TEST_RESULT = __to_json({
            buyQueueCalls = _SIM.buyQueueCalls,
            logs = _SIM.logs,
        })
        """
        res_hire = self._run_lua_scenario(scen_hire)
        self.assertEqual(len(res_hire["buyQueueCalls"]), 1)
        self.assertTrue(
            any(
                lg["e"] == "AutoFogBuild" and lg["p1"] == "HIRE_B2_GEM"
                for lg in res_hire["logs"]
            )
        )

    def test_07_autofullnew_builds_missing_lv0_copies_while_stage2b_upgrades_only_one(self):
        self._write_cfg(
            full=1,
            pre=1,
            new=1,
            targets={"TownCenter": 10, "Farm": 6},
        )
        scen = r"""
        -- Keep only Farm cap=2 and Sawmill cap=1, others 0 so Stage 0/2A only builds 1 Sawmill + 1 Farm #2
        for k = 1, 29 do _SIM.caps[k] = 0 end
        _SIM.caps[const_pb.TownCenter] = 1
        _SIM.caps[const_pb.Farm] = 2
        _SIM.caps[const_pb.Sawmill] = 1

        __add_building(1, const_pb.TownCenter, 10, const_pb.Normal, 0, 0, 0)
        __add_building(11, const_pb.Farm, 3, const_pb.Normal, 0, -10, -10)

        for step = 1, 10 do
            __tick_once()
            __finish_all_active()
        end

        local farmLvs = {}
        local sawmillCnt = 0
        for _, b in ipairs(_SIM.buildings) do
            if b.type == const_pb.Farm then
                farmLvs[#farmLvs + 1] = { id = b.id, lv = b.lv }
            elseif b.type == const_pb.Sawmill then
                sawmillCnt = sawmillCnt + 1
            end
        end
        __TEST_RESULT = __to_json({
            actions = _SIM.actions,
            farmLvs = farmLvs,
            sawmillCnt = sawmillCnt,
        })
        """
        res = self._run_lua_scenario(scen)
        self.assertEqual(res["sawmillCnt"], 1)
        self.assertEqual(len(res["farmLvs"]), 2)
        by_id = {f["id"]: f["lv"] for f in res["farmLvs"]}
        self.assertEqual(by_id[11], 6)
        other_lvs = [lv for fid, lv in by_id.items() if fid != 11]
        self.assertEqual(other_lvs, [1])

    def test_08_solve_autobuild_target_buildingcount_precedence_with_normal_copy(self):
        self._write_cfg(
            full=1,
            pre=1,
            new=1,
            targets={"TownCenter": 10, "Farm": 10},
        )
        scen = r"""
        __add_building(1, const_pb.TownCenter, 10, const_pb.Normal, 0, 0, 0)
        local f1 = __add_building(11, const_pb.Farm, 5, const_pb.Normal, 0, -10, -10)
        __add_building(12, const_pb.Farm, 0, const_pb.Building, _SIM.nowMs + 60000, -13, -10)

        local sk1, st1, sf1, sto1, sobj1 = CityBuildHandler:SolveAutoBuildTarget(_SIM.myCity, const_pb.Farm, 10, true, true)

        f1.lv = 10
        local sk2, st2, sf2, sto2 = CityBuildHandler:SolveAutoBuildTarget(_SIM.myCity, const_pb.Farm, 10, true, true)

        __TEST_RESULT = __to_json({
            sk1 = sk1, st1 = st1, sf1 = sf1, sto1 = sto1, sid1 = sobj1 and sobj1.id or 0,
            sk2 = sk2, st2 = st2, sf2 = sf2, sto2 = sto2,
        })
        """
        res = self._run_lua_scenario(scen)
        self.assertEqual(res["sk1"], "UPG")
        self.assertEqual(res["st1"], 2)
        self.assertEqual(res["sf1"], 5)
        self.assertEqual(res["sto1"], 6)
        self.assertEqual(res["sid1"], 11)
        self.assertEqual(res["sk2"], "DONE_ONE")
        self.assertEqual(res["sf2"], 10)

    def test_09_stage2b_single_building_copy_emits_wait_upg_not_done(self):
        self._write_cfg(
            full=0,
            pre=1,
            new=1,
            targets={"TownCenter": 1, "Farm": 10},
        )
        scen = r"""
        __add_building(1, const_pb.TownCenter, 1, const_pb.Normal, 0, 0, 0)
        __add_building(11, const_pb.Farm, 0, const_pb.Building, _SIM.nowMs + 60000, -10, -10)
        _SIM.queues[1].buildingId = "11"

        __tick_once()
        local lastStat3 = ""
        for _, lg in ipairs(_SIM.logs) do
            if lg.e == "AutoFogBuildStat" then lastStat3 = lg.p3 end
        end
        __TEST_RESULT = __to_json({
            actions = _SIM.actions,
            lastStat3 = lastStat3,
        })
        """
        res = self._run_lua_scenario(scen)
        self.assertEqual(len(res["actions"]), 0)
        self.assertTrue(res["lastStat3"].startswith("WAIT_UPG|"), res["lastStat3"])
        self.assertFalse(res["lastStat3"].startswith("DONE|"), res["lastStat3"])

    def test_10_stage2b_tcblockedrsscost_3pass_reserve_fallback(self):
        # Pass 1: preserves TC reserve (picks Barracks 5000 over Farm 15000 when haveFood=110000, rsvFood=100000)
        self._write_cfg(
            full=0,
            pre=1,
            new=1,
            targets={"TownCenter": 10, "Farm": 10, "Barracks": 10},
        )
        scen_p1 = r"""
        _SIM.userRss[const_pb.Food] = 110000
        _SIM.userRss[const_pb.Wood] = 50000
        _SIM.costs[const_pb.TownCenter] = {
            [6] = { Food = 100000, Wood = 100000, Stone = 0, Coin = 0, BuildingTime = 600 },
        }
        _SIM.costs[const_pb.Farm] = {
            [2] = { Food = 15000, Wood = 1000, Stone = 0, Coin = 0, BuildingTime = 60 },
        }
        _SIM.costs[const_pb.Barracks] = {
            [2] = { Food = 5000, Wood = 1000, Stone = 0, Coin = 0, BuildingTime = 60 },
        }
        __add_building(1, const_pb.TownCenter, 5, const_pb.Normal, 0, 0, 0)
        __add_building(11, const_pb.Farm, 1, const_pb.Normal, 0, -10, -10)
        __add_building(12, const_pb.Barracks, 1, const_pb.Normal, 0, 10, 10)

        __tick_once()
        __TEST_RESULT = __to_json({ actions = _SIM.actions })
        """
        res_p1 = self._run_lua_scenario(scen_p1)
        self.assertEqual(len(res_p1["actions"]), 1)
        self.assertEqual(res_p1["actions"][0]["type"], 7)  # Barracks

        # Pass 2 (looseFallback): Food have=50000 < rsv=100000.
        # Pass 1 allows min(max(12000, 10000), 15000)=12000 -> blocks Farm (15000).
        # Pass 2 allows min(max(30000, 18000), 20000)=20000 -> allows Farm (15000) while Wood keeps TC reserve!
        self._write_cfg(
            full=0,
            pre=1,
            new=1,
            targets={"TownCenter": 10, "Farm": 10},
        )
        scen_p2 = r"""
        _SIM.userRss[const_pb.Food] = 50000
        _SIM.userRss[const_pb.Wood] = 120000
        _SIM.costs[const_pb.TownCenter] = {
            [6] = { Food = 100000, Wood = 100000, Stone = 0, Coin = 0, BuildingTime = 600 },
        }
        _SIM.costs[const_pb.Farm] = {
            [2] = { Food = 15000, Wood = 1000, Stone = 0, Coin = 0, BuildingTime = 60 },
        }
        __add_building(1, const_pb.TownCenter, 5, const_pb.Normal, 0, 0, 0)
        __add_building(11, const_pb.Farm, 1, const_pb.Normal, 0, -10, -10)

        __tick_once()
        __TEST_RESULT = __to_json({ actions = _SIM.actions })
        """
        res_p2 = self._run_lua_scenario(scen_p2)
        self.assertEqual(len(res_p2["actions"]), 1)
        self.assertEqual(res_p2["actions"][0]["type"], 2)  # Farm

        # Pass 3 (unblock Builder #2): haveFood=110000 >= rsv=100000, Farm needs 40000 -> Pass 1 & 2 block (110k-40k < 100k), Pass 3 unblocks!
        scen_p3 = r"""
        _SIM.userRss[const_pb.Food] = 110000
        _SIM.userRss[const_pb.Wood] = 50000
        _SIM.costs[const_pb.TownCenter] = {
            [6] = { Food = 100000, Wood = 100000, Stone = 0, Coin = 0, BuildingTime = 600 },
        }
        _SIM.costs[const_pb.Farm] = {
            [2] = { Food = 40000, Wood = 1000, Stone = 0, Coin = 0, BuildingTime = 60 },
        }
        __add_building(1, const_pb.TownCenter, 5, const_pb.Normal, 0, 0, 0)
        __add_building(11, const_pb.Farm, 1, const_pb.Normal, 0, -10, -10)

        __tick_once()
        __TEST_RESULT = __to_json({ actions = _SIM.actions })
        """
        res_p3 = self._run_lua_scenario(scen_p3)
        self.assertEqual(len(res_p3["actions"]), 1)
        self.assertEqual(res_p3["actions"][0]["type"], 2)  # Farm


if __name__ == "__main__":
    unittest.main()
