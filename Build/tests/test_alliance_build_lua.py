import ctypes
import json
import os
import re
import shutil
import sys
import tempfile
import unittest
import zipfile

TESTS_DIR = os.path.dirname(os.path.abspath(__file__))
BUILD_DIR = os.path.dirname(TESTS_DIR)
REPO_ROOT = os.path.dirname(BUILD_DIR)
LUA_PATCHES_DIR = os.path.join(BUILD_DIR, "lua_patches")
if BUILD_DIR not in sys.path:
    sys.path.insert(0, BUILD_DIR)

from lua_patches import core_codec, p05_gift_and_alliance  # noqa: E402

LUA_GLOBALSINDEX = -10002
EDITIONS = ("global", "vn")

_COMPILED_MODULES = {}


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
    dll.lua_setfield.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_char_p]
    dll.lua_getfield.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_char_p]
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


def _exec_lua(dll, L, code_str, name="@test.lua"):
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
    from lua_patches import p09_alliance_build

    patch_fn = getattr(p09_alliance_build, "build_alliance_build_patch", None) or getattr(
        p09_alliance_build, "build_alliance_build_patches", None
    )
    if patch_fn is None:
        raise RuntimeError(
            "p09_alliance_build must export build_alliance_build_patch(raw_abh)"
        )

    for ed in EDITIONS:
        paths = core_codec.get_edition_paths(ed)
        bak_path = paths["ls_dat_bak"]
        engine_dll = paths["engine_dll"]
        if not os.path.isfile(bak_path):
            raise RuntimeError(f"Missing clean backup for {ed}: {bak_path}")
        if not os.path.isfile(engine_dll):
            raise RuntimeError(f"Missing EngineDll.dll for {ed}: {engine_dll}")

        core_codec.set_active_engine_dll(engine_dll)
        with zipfile.ZipFile(bak_path, "r") as zf:
            raw_abh = zf.read("AllianceBuildHandler.ls")
            raw_vip = zf.read("VipHandler.ls")

        patched_abh = patch_fn(raw_abh)
        if isinstance(patched_abh, tuple):
            patched_abh = patched_abh[0]
        patched_vip = p05_gift_and_alliance.build_gift_and_alliance_patch(raw_vip)

        dec_abh = core_codec.crypt_ls(patched_abh, "AllianceBuildHandler.ls", encrypt=False)
        dec_vip = core_codec.crypt_ls(patched_vip, "VipHandler.ls", encrypt=False)

        dll = _bind_engine_dll(engine_dll)
        L = dll.luaL_newstate()
        try:
            rc_ab = dll.luaL_loadbuffer(L, dec_abh, len(dec_abh), b"AllianceBuildHandler.ls")
            assert rc_ab == 0, f"[{ed}] AllianceBuildHandler.ls loadbuffer failed: {_lua_err(dll, L)}"
            rc_vp = dll.luaL_loadbuffer(L, dec_vip, len(dec_vip), b"VipHandler.ls")
            assert rc_vp == 0, f"[{ed}] VipHandler.ls loadbuffer failed: {_lua_err(dll, L)}"
        finally:
            dll.lua_close(L)

        _COMPILED_MODULES[ed] = {
            "dll": dll,
            "abh_dec": dec_abh,
            "vip_dec": dec_vip,
        }


def _build_prelude_lua(cache_dir):
    cache_lua = cache_dir.replace("\\", "/")
    if not cache_lua.endswith("/"):
        cache_lua += "/"
    return r"""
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
        local maxI, cnt = 0, 0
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

local autoMt
autoMt = {
    __index = function(t, k)
        local v = setmetatable({}, autoMt)
        rawset(t, k, v)
        return v
    end,
    __call = function()
        return setmetatable({}, autoMt)
    end,
}

Class = function(name, base)
    local t = {}
    _G[name] = t
    return t
end

Handler = setmetatable({}, autoMt)
UnityEngine = setmetatable({}, autoMt)
Common = setmetatable({}, autoMt)
ResourceMgr = setmetatable({}, autoMt)
WorldMapData = setmetatable({}, autoMt)
MapDataHandler = setmetatable({}, autoMt)
GameDatas = setmetatable({}, autoMt)
MessageRegister = setmetatable({}, autoMt)
GameEventMgr = setmetatable({}, autoMt)
EventMgr = setmetatable({}, autoMt)
EventDispatcher = setmetatable({}, autoMt)
UIObjectManager = setmetatable({}, autoMt)
Slua = setmetatable({}, autoMt)
VipData = setmetatable({}, autoMt)
ScenarioHandler = setmetatable({}, autoMt)
QuestHandler = setmetatable({}, autoMt)
QuestData = setmetatable({}, autoMt)
MailHandler = setmetatable({}, autoMt)
MailData = setmetatable({}, autoMt)
ActivityHandler = setmetatable({}, autoMt)
ActivityData = setmetatable({}, autoMt)
BattlePassHandler = setmetatable({}, autoMt)
BattlePassData = setmetatable({}, autoMt)
GiftHandler = setmetatable({}, autoMt)
RadarTaskHandler = setmetatable({}, autoMt)
CityBuildHandler = {
    GetMyCityLevel = function(self) return 15 end,
    GetMyCityPos = function(self) return { x = _SIM.cityPos.x, y = _SIM.cityPos.y } end,
}
TechniqueHandler = setmetatable({}, autoMt)
RssSearchHandler = setmetatable({}, autoMt)
StageHandler = setmetatable({}, autoMt)
AccountServerRoleHandler = setmetatable({}, autoMt)
AccountServerRoleData = { RolesList = {} }
SDKInterface = { userInfo = { appUid = 888001 } }
PopupDisconnect = setmetatable({}, autoMt)
TutorialMgr = { IsInFTE = function() return false end }

const_pb = {
    Food = 1,
    Wood = 2,
    Stone = 3,
    Coin = 4,
    Gem = 5,
    Denar = 5,
    Barracks = 7,
    ArcheryRange = 8,
    Stable = 9,
    SiegeWorkshop = 10,
    Lv1 = 1,
    Lv2 = 2,
    Lv3 = 3,
    Lv4 = 4,
    Lv5 = 5,
}

message_pb = {
    AllianceFlag = 1,
    AlliancePresetFlag = 2,
    AllianceFortress = 3,
    AllianceSubFortress = 4,
    AllianceFoodMine = 11,
    AllianceWoodMine = 12,
    AllianceStoneMine = 13,
    AllianceGoldMine = 14,
    AllianceRaidFortress = 15,
    AllianceSpotlightBunker = 16,
    AllianceFakeBuilding = 17,
}

error_pb = {
    OK = 0,
    FAIL = 1001,
}

api_module = setmetatable({}, autoMt)

_SIM = {
    cacheDir = "__CACHE_DIR__",
    nowMs = 1000000,
    playerId = 1001,
    serverId = 4100,
    targetServerId = 4100,
    allianceId = 7001,
    memberGrade = 4,
    hasConstructPriv = false,
    cityCharId = 50001,
    cityPos = { x = 1000, y = 1000 },
    srvOffsetX = 100,
    srvOffsetY = 200,
    troopQueueLimit = 5,
    myTroops = {},
    heroes = {
        { heroId = 201, leadership = 120000 },
    },
    units = {},
    unitData = {},
    flags = {},
    forts = {},
    mines = {},
    mineConfigs = {
        { ID = 901, Type = message_pb.AllianceFoodMine,  Num = 1 },
        { ID = 902, Type = message_pb.AllianceWoodMine,  Num = 2 },
        { ID = 903, Type = message_pb.AllianceStoneMine, Num = 3 },
        { ID = 904, Type = message_pb.AllianceGoldMine,  Num = 4 },
    },
    chars = {},
    dispatches = {},
    createCalls = {},
    stayAfterBuild = false,
    stayCalls = {},
    mineListReqCalls = 0,
    buildListReqCalls = 0,
    flagListReqCalls = 0,
    updateViewCalls = 0,
    fileExistsCalls = {},
    logs = {},
    dispatchAckMode = "ok",
    createAckMode = "ok",
    createdCharId = 99001,
    deferredCreateCbs = {},
    deferredDispatchCbs = {},
}

GameLoadingMgr = { isLogicLoadingPhaseEnd = true }
GameTimer = {
    ServerTime = function() return _SIM.nowMs end,
    ServerTimeForSession = function() return _SIM.nowMs end,
}
eng = {
    GetCachePath = function() return _SIM.cacheDir end,
    GetSavePath = function() return _SIM.cacheDir end,
}
Utils = {
    FileExists = function(self, p)
        local isColon = (self == Utils)
        _SIM.fileExistsCalls[#_SIM.fileExistsCalls + 1] = {
            colon = isColon,
            path = tostring(p or ""),
        }
        if not isColon or type(p) ~= "string" then
            return false
        end
        local f = io.open(p, "r")
        if f then f:close(); return true end
        return false
    end,
}

UserHandler = {
    GetPlayerId = function(self) return _SIM.playerId end,
    GetServerId = function(self) return _SIM.serverId end,
    GetAllianceId = function(self) return _SIM.allianceId end,
}

AllianceData = {
    Construct_Category = 10,
}

AllianceHandler = {
    GetMemberInfo = function(self, pid)
        if _SIM.allianceId <= 0 then return nil end
        return { rid = pid, grade = _SIM.memberGrade }
    end,
    IsHavePrivilege = function(self, cat)
        if cat == AllianceData.Construct_Category then
            return _SIM.hasConstructPriv == true
        end
        return false
    end,
}

AllianceBuildData = {
    AllianceBuildList = {},
    TerritoryFlagList = {},
    AllianceMineList = {},
}

UIHelper = {
    ShowToRealPos = function(self, tx, ty)
        return { x = tonumber(tx) * 6.0, y = tonumber(ty) * 6.0 }
    end,
}

KingdomGroupMgr = {
    ServerToLocalPos = function(self, sx, sy)
        return tonumber(sx) - _SIM.srvOffsetX, tonumber(sy) - _SIM.srvOffsetY
    end,
    LocalToServerPos = function(self, lx, ly)
        return tonumber(lx) + _SIM.srvOffsetX, tonumber(ly) + _SIM.srvOffsetY, _SIM.targetServerId
    end,
}

WorldMapHandler = {
    GetMyCityId = function(self) return _SIM.cityCharId end,
    GetChar = function(self, cid)
        if cid == _SIM.cityCharId then
            return { charId = cid, pos = { x = _SIM.cityPos.x, y = _SIM.cityPos.y } }
        end
        return _SIM.chars[cid]
    end,
    GetMyTroops = function(self) return _SIM.myTroops end,
    GetTroopLimit = function(self) return _SIM.troopQueueLimit end,
    SetStayAfterBuild = function(self, flag)
        local b = (flag == true)
        _SIM.stayAfterBuild = b
        _SIM.stayCalls[#_SIM.stayCalls + 1] = b
    end,
    IsStayAfterBuildAllianceBuild = function(self)
        return _SIM.stayAfterBuild == true
    end,
}

WorldMgr = {
    UpdateViewReq = function(self, x, y, lv, flag)
        _SIM.updateViewCalls = _SIM.updateViewCalls + 1
    end,
    DispatchTroopReq = function(self, heroIds, units, a3, dstPos, targetCharId, a6, a7, a8, cb, a10, a11, a12, isAllianceBuild)
        local hCopy = {}
        local hCnt = 0
        if type(heroIds) == "table" then
            for k, v in pairs(heroIds) do
                hCopy[k] = v
                hCnt = hCnt + 1
            end
        end
        local uCopy = {}
        local uTot = 0
        if type(units) == "table" then
            for uid, entry in pairs(units) do
                if type(entry) == "table" and entry.unitId ~= nil then
                    local c = tonumber(entry.unitCount) or 0
                    uCopy[tostring(entry.unitId)] = (uCopy[tostring(entry.unitId)] or 0) + c
                    uTot = uTot + c
                elseif type(entry) == "number" then
                    uCopy[tostring(uid)] = (uCopy[tostring(uid)] or 0) + entry
                    uTot = uTot + entry
                end
            end
        end
        local rec = {
            heroIds = hCopy,
            heroCount = hCnt,
            units = uCopy,
            totalUnits = uTot,
            dstPos = dstPos and { x = dstPos.x, y = dstPos.y } or nil,
            targetCharId = targetCharId,
            isAllianceBuild = (isAllianceBuild == true),
            stayAtDispatch = (_SIM.stayAfterBuild == true),
            hadCb = (type(cb) == "function"),
        }
        _SIM.dispatches[#_SIM.dispatches + 1] = rec
        if type(cb) == "function" then
            if _SIM.dispatchAckMode == "ok" then
                cb(error_pb.OK)
            elseif _SIM.dispatchAckMode == "err" then
                cb(error_pb.FAIL)
            elseif _SIM.dispatchAckMode == "deferred" then
                _SIM.deferredDispatchCbs[#_SIM.deferredDispatchCbs + 1] = cb
            end
        end
        return true
    end,
}

HeroHandler = {
    GetAllHero = function(self)
        local out = {}
        for _, h in ipairs(_SIM.heroes) do
            out[#out + 1] = { heroId = h.heroId, id = h.heroId }
        end
        return out
    end,
    GetHeroLeadershipWithVice = function(self, heroId, viceId, a3, a4)
        for _, h in ipairs(_SIM.heroes) do
            if h.heroId == heroId then return h.leadership end
        end
        return 10000
    end,
    GetHeroLeadership = function(self, heroId, a2)
        for _, h in ipairs(_SIM.heroes) do
            if h.heroId == heroId then return { totalValue = h.leadership } end
        end
        return { totalValue = 10000 }
    end,
}

TrainingHandler = {
    GetAllUnit = function(self)
        return _SIM.units
    end,
    GetUnitData = function(self, uid)
        return _SIM.unitData[uid]
    end,
}

NetMessageMgr = {
    HasRequest = function(self, api) return false end,
    GetStruct = function(self, api) return {} end,
    SendRequest = function(self, api, req, cb) return true end,
}

function GameServerLog(ev, a1, a2, a3)
    _SIM.logs[#_SIM.logs + 1] = {
        e = tostring(ev or ""),
        p1 = tostring(a1 or ""),
        p2 = tostring(a2 or ""),
        p3 = tostring(a3 or ""),
    }
end
""".replace("__CACHE_DIR__", cache_lua)


POST_ABH_LUA = r"""
AllianceBuildHandler.GetTerritoryFlagList = function(self) return _SIM.flags end
AllianceBuildHandler.GetAllianceBuildList = function(self) return _SIM.forts end
AllianceBuildHandler.GetAllianceMineList = function(self) return _SIM.mines end
AllianceBuildHandler.GetTerritoryMineConfigs = function(self) return _SIM.mineConfigs end
AllianceBuildHandler.AllianceMineListReq = function(self)
    _SIM.mineListReqCalls = _SIM.mineListReqCalls + 1
end
AllianceBuildHandler.AllianceBuildingListReq = function(self)
    _SIM.buildListReqCalls = _SIM.buildListReqCalls + 1
end
AllianceBuildHandler.TerritoryFlagListReq = function(self)
    _SIM.flagListReqCalls = _SIM.flagListReqCalls + 1
end
AllianceBuildHandler.BuildAllianceBuildingReq = function(self, pos, buildType, buildNo, cb, spotlightDefPos)
    local rec = {
        pos = pos and { x = pos.x, y = pos.y } or nil,
        buildType = buildType,
        buildNo = buildNo,
        hadCb = (type(cb) == "function"),
    }
    _SIM.createCalls[#_SIM.createCalls + 1] = rec
    if type(cb) == "function" then
        if _SIM.createAckMode == "ok" then
            cb(_SIM.createdCharId or 99001)
        elseif _SIM.createAckMode == "err" then
            cb(nil)
        elseif _SIM.createAckMode == "deferred" then
            _SIM.deferredCreateCbs[#_SIM.deferredCreateCbs + 1] = cb
        end
    end
    return true
end

function __tick(stepMs)
    _SIM.nowMs = _SIM.nowMs + (stepMs or 3000)
    AllianceBuildHandler:AutoAllianceBuildTick()
end
"""


class AllianceBuildLuaTests(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.mkdtemp(prefix="zigp_ab_lua_")
        self.cache_dir = os.path.join(self.temp_dir, "save")
        os.makedirs(self.cache_dir, exist_ok=True)

    def tearDown(self):
        shutil.rmtree(self.temp_dir, ignore_errors=True)

    def _set_flag(self, enabled=True):
        flag_path = os.path.join(self.cache_dir, "autoalli_build.on")
        if enabled:
            with open(flag_path, "w", encoding="ascii") as f:
                f.write("1")
        elif os.path.exists(flag_path):
            os.remove(flag_path)

    def _write_cfg(
        self,
        build_flag=1,
        flag_troops=0,
        build_fortress=1,
        fortress_troops=0,
        build_mine=1,
        mine_troops=0,
        auto_build_mine=0,
        mine_type="Stone",
        target_x=600,
        target_y=600,
        use_siege_only=1,
        radius_en=1,
        radius_km=50,
        troop_sort="ASC",
        allow_create=0,
    ):
        lines = [
            f"BUILD_FLAG={int(bool(build_flag))}",
            f"FLAG_TROOPS={int(flag_troops)}",
            f"BUILD_FORTRESS={int(bool(build_fortress))}",
            f"FORTRESS_TROOPS={int(fortress_troops)}",
            f"BUILD_MINE={int(bool(build_mine))}",
            f"MINE_TROOPS={int(mine_troops)}",
            f"AUTO_BUILD_MINE={int(bool(auto_build_mine))}",
            f"MINE_TYPE={mine_type}",
            f"TARGET_X={int(target_x)}",
            f"TARGET_Y={int(target_y)}",
            f"USE_SIEGE_ONLY={int(bool(use_siege_only))}",
            f"RADIUS_EN={int(bool(radius_en))}",
            f"RADIUS_KM={int(radius_km)}",
            f"TROOP_SORT={troop_sort}",
            f"ALLOW_CREATE={int(bool(allow_create))}",
        ]
        with open(os.path.join(self.cache_dir, "autoalli_build_cfg.txt"), "w", encoding="ascii") as f:
            f.write("\n".join(lines) + "\n")

    def _run_edition_scenario(self, edition, scenario_lua, load_vip=False):
        mod = _COMPILED_MODULES[edition]
        dll = mod["dll"]
        L = dll.luaL_newstate()
        self.assertTrue(L, f"[{edition}] luaL_newstate returned null")
        try:
            dll.luaL_openlibs(L)
            _exec_lua(dll, L, _build_prelude_lua(self.cache_dir), "@prelude.lua")
            _load_compiled_ls(dll, L, mod["abh_dec"], "AllianceBuildHandler.ls")
            if load_vip:
                _load_compiled_ls(dll, L, mod["vip_dec"], "VipHandler.ls")
            _exec_lua(dll, L, POST_ABH_LUA, "@post_abh.lua")
            _exec_lua(dll, L, scenario_lua, "@scenario.lua")

            dll.lua_getfield(L, LUA_GLOBALSINDEX, b"__TEST_RESULT")
            sz = ctypes.c_size_t(0)
            res_ptr = dll.lua_tolstring(L, -1, ctypes.byref(sz))
            self.assertTrue(res_ptr, f"[{edition}] __TEST_RESULT was not set")
            return json.loads(ctypes.string_at(res_ptr, sz.value).decode("utf-8"))
        finally:
            dll.lua_close(L)

    def test_01_flag_off_and_no_alliance_skips_cleanly(self):
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                self._set_flag(False)
                self._write_cfg()
                res_off = self._run_edition_scenario(
                    ed,
                    r"""
                    _SIM.units = { { unitId = 401, unitCount = 10000 } }
                    _SIM.unitData[401] = { Type = 4, BuildingType = const_pb.SiegeWorkshop, Tier = 1 }
                    _SIM.flags = { { charId = 101, buildType = message_pb.AllianceFlag, pos = { x = 1050, y = 1000 }, buildProgress = { remain = 120 } } }
                    __tick(3000)
                    __TEST_RESULT = __to_json({
                        dispatches = _SIM.dispatches,
                        creates = _SIM.createCalls,
                        logs = _SIM.logs,
                        feCalls = _SIM.fileExistsCalls,
                    })
                    """,
                )
                self.assertEqual(len(res_off["dispatches"]), 0)
                self.assertEqual(len(res_off["creates"]), 0)
                logs_off = res_off["logs"] if isinstance(res_off["logs"], list) else []
                self.assertEqual(
                    [lg for lg in logs_off if lg["e"] == "AutoFogAlliBuildStat"],
                    [],
                )
                self.assertTrue(any(c["colon"] for c in res_off["feCalls"]))
                self.assertFalse(any((not c["colon"]) for c in res_off["feCalls"]))

                # Flag ON, but player has no alliance (allianceId = 0)
                self._set_flag(True)
                res_no_alli = self._run_edition_scenario(
                    ed,
                    r"""
                    _SIM.allianceId = 0
                    _SIM.units = { { unitId = 401, unitCount = 10000 } }
                    _SIM.unitData[401] = { Type = 4, BuildingType = const_pb.SiegeWorkshop, Tier = 1 }
                    _SIM.flags = { { charId = 101, buildType = message_pb.AllianceFlag, pos = { x = 1050, y = 1000 }, buildProgress = { remain = 120 } } }
                    __tick(3000)
                    __TEST_RESULT = __to_json({
                        dispatches = _SIM.dispatches,
                        creates = _SIM.createCalls,
                        logs = _SIM.logs,
                    })
                    """,
                )
                self.assertEqual(len(res_no_alli["dispatches"]), 0)
                self.assertEqual(len(res_no_alli["creates"]), 0)
                stats = [lg for lg in res_no_alli["logs"] if lg["e"] == "AutoFogAlliBuildStat"]
                self.assertTrue(any(lg["p3"] == "NO_ALLIANCE" for lg in stats))

    def test_02_radius_filtering_within_vs_outside_km(self):
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                self._set_flag(True)
                self._write_cfg(
                    build_flag=1,
                    build_fortress=0,
                    build_mine=0,
                    use_siege_only=0,
                    radius_en=1,
                    radius_km=50,
                )
                # City at (1000, 1000).
                # Flag 101 at (1501, 1000) -> 50.1 km (> 50 km -> skip)
                # Flag 102 at (1490, 1000) -> 49.0 km (<= 50 km -> dispatch)
                res = self._run_edition_scenario(
                    ed,
                    r"""
                    _SIM.units = { { unitId = 101, unitCount = 50000 } }
                    _SIM.unitData[101] = { Type = 1, BuildingType = const_pb.Barracks, Tier = 1 }
                    _SIM.flags = {
                        { charId = 101, buildType = message_pb.AllianceFlag, pos = { x = 1501, y = 1000 }, buildProgress = { remain = 100 } },
                        { charId = 102, buildType = message_pb.AllianceFlag, pos = { x = 1490, y = 1000 }, buildProgress = { remain = 100 } },
                    }
                    __tick(3000)
                    __TEST_RESULT = __to_json({ dispatches = _SIM.dispatches, logs = _SIM.logs })
                    """,
                )
                self.assertEqual(len(res["dispatches"]), 1)
                self.assertEqual(res["dispatches"][0]["targetCharId"], 102)
                # Also verify LocalToServerPos conversion on dstPos
                self.assertEqual(res["dispatches"][0]["dstPos"], {"x": 1590, "y": 1200})

                # Only out-of-radius candidate -> 0 dispatches + OUT_OF_RADIUS status
                res_far = self._run_edition_scenario(
                    ed,
                    r"""
                    _SIM.units = { { unitId = 101, unitCount = 50000 } }
                    _SIM.unitData[101] = { Type = 1, BuildingType = const_pb.Barracks, Tier = 1 }
                    _SIM.flags = {
                        { charId = 101, buildType = message_pb.AllianceFlag, pos = { x = 1501, y = 1000 }, buildProgress = { remain = 100 } },
                    }
                    __tick(3000)
                    __TEST_RESULT = __to_json({ dispatches = _SIM.dispatches, logs = _SIM.logs })
                    """,
                )
                self.assertEqual(len(res_far["dispatches"]), 0)
                stats = [lg for lg in res_far["logs"] if lg["e"] == "AutoFogAlliBuildStat"]
                self.assertTrue(any(lg["p3"] == "OUT_OF_RADIUS" for lg in stats))

                # RADIUS_EN=0 ignores km limit and dispatches Flag 101
                self._write_cfg(
                    build_flag=1,
                    build_fortress=0,
                    build_mine=0,
                    use_siege_only=0,
                    radius_en=0,
                    radius_km=50,
                )
                res_unlim = self._run_edition_scenario(
                    ed,
                    r"""
                    _SIM.units = { { unitId = 101, unitCount = 50000 } }
                    _SIM.unitData[101] = { Type = 1, BuildingType = const_pb.Barracks, Tier = 1 }
                    _SIM.flags = {
                        { charId = 101, buildType = message_pb.AllianceFlag, pos = { x = 1501, y = 1000 }, buildProgress = { remain = 100 } },
                    }
                    __tick(3000)
                    __TEST_RESULT = __to_json({ dispatches = _SIM.dispatches })
                    """,
                )
                self.assertEqual(len(res_unlim["dispatches"]), 1)
                self.assertEqual(res_unlim["dispatches"][0]["targetCharId"], 101)

    def test_03_use_siege_only_selects_siege_and_aborts_when_no_siege(self):
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                self._set_flag(True)
                self._write_cfg(
                    build_flag=1,
                    flag_troops=30000,
                    build_fortress=0,
                    build_mine=0,
                    use_siege_only=1,
                    troop_sort="ASC",
                )
                # Mixed army -> must dispatch ONLY siege units (401, 403)
                res_mixed = self._run_edition_scenario(
                    ed,
                    r"""
                    _SIM.units = {
                        { unitId = 101, unitCount = 80000 },
                        { unitId = 301, unitCount = 80000 },
                        { unitId = 401, unitCount = 10000 },
                        { unitId = 403, unitCount = 25000 },
                    }
                    _SIM.unitData[101] = { Type = 1, BuildingType = const_pb.Barracks, Tier = 1 }
                    _SIM.unitData[301] = { Type = 3, BuildingType = const_pb.Stable, Tier = 1 }
                    _SIM.unitData[401] = { Type = 4, BuildingType = const_pb.SiegeWorkshop, Tier = 1 }
                    _SIM.unitData[403] = { Type = 4, BuildingType = const_pb.SiegeWorkshop, Tier = 3 }
                    _SIM.flags = {
                        { charId = 101, buildType = message_pb.AllianceFlag, pos = { x = 1100, y = 1000 }, buildProgress = { remain = 120 } },
                    }
                    __tick(3000)
                    __TEST_RESULT = __to_json({ dispatches = _SIM.dispatches })
                    """,
                )
                self.assertEqual(len(res_mixed["dispatches"]), 1)
                d = res_mixed["dispatches"][0]
                self.assertEqual(d["totalUnits"], 30000)
                self.assertNotIn("101", d["units"])
                self.assertNotIn("301", d["units"])
                self.assertEqual(d["units"].get("401"), 10000)
                self.assertEqual(d["units"].get("403"), 20000)

                # Zero siege units with USE_SIEGE_ONLY=1 -> abort with NO_SIEGE_TROOPS (NO infantry/cav fallback)
                res_no_siege = self._run_edition_scenario(
                    ed,
                    r"""
                    _SIM.units = {
                        { unitId = 101, unitCount = 80000 },
                        { unitId = 301, unitCount = 80000 },
                    }
                    _SIM.unitData[101] = { Type = 1, BuildingType = const_pb.Barracks, Tier = 1 }
                    _SIM.unitData[301] = { Type = 3, BuildingType = const_pb.Stable, Tier = 2 }
                    _SIM.flags = {
                        { charId = 101, buildType = message_pb.AllianceFlag, pos = { x = 1100, y = 1000 }, buildProgress = { remain = 120 } },
                    }
                    __tick(3000)
                    __TEST_RESULT = __to_json({ dispatches = _SIM.dispatches, logs = _SIM.logs })
                    """,
                )
                self.assertEqual(len(res_no_siege["dispatches"]), 0)
                stats = [lg for lg in res_no_siege["logs"] if lg["e"] == "AutoFogAlliBuildStat"]
                self.assertTrue(any(lg["p3"] == "NO_SIEGE_TROOPS" for lg in stats))

    def test_04_troop_sort_asc_desc_zero_cap_uses_hero_leadership_and_primary_only(self):
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                self._set_flag(True)
                # 1. TROOP_SORT=ASC, FLAG_TROOPS=50000 -> T1 then T2
                self._write_cfg(
                    build_flag=1,
                    flag_troops=50000,
                    build_fortress=0,
                    build_mine=0,
                    use_siege_only=0,
                    troop_sort="ASC",
                )
                res_asc = self._run_edition_scenario(
                    ed,
                    r"""
                    _SIM.units = {
                        { unitId = 104, unitCount = 40000 },
                        { unitId = 102, unitCount = 30000 },
                        { unitId = 101, unitCount = 30000 },
                    }
                    _SIM.unitData[101] = { Type = 1, BuildingType = const_pb.Barracks, Tier = 1 }
                    _SIM.unitData[102] = { Type = 1, BuildingType = const_pb.Barracks, Tier = 2 }
                    _SIM.unitData[104] = { Type = 1, BuildingType = const_pb.Barracks, Tier = 4 }
                    _SIM.flags = {
                        { charId = 101, buildType = message_pb.AllianceFlag, pos = { x = 1100, y = 1000 }, buildProgress = { remain = 120 } },
                    }
                    __tick(3000)
                    __TEST_RESULT = __to_json({ dispatches = _SIM.dispatches })
                    """,
                )
                self.assertEqual(len(res_asc["dispatches"]), 1)
                d_asc = res_asc["dispatches"][0]
                self.assertEqual(d_asc["heroCount"], 1)
                self.assertEqual(d_asc["totalUnits"], 50000)
                self.assertEqual(d_asc["units"].get("101"), 30000)
                self.assertEqual(d_asc["units"].get("102"), 20000)
                self.assertNotIn("104", d_asc["units"])

                # 2. TROOP_SORT=DESC, FLAG_TROOPS=50000 -> T4 then T2
                self._write_cfg(
                    build_flag=1,
                    flag_troops=50000,
                    build_fortress=0,
                    build_mine=0,
                    use_siege_only=0,
                    troop_sort="DESC",
                )
                res_desc = self._run_edition_scenario(
                    ed,
                    r"""
                    _SIM.units = {
                        { unitId = 101, unitCount = 30000 },
                        { unitId = 102, unitCount = 30000 },
                        { unitId = 104, unitCount = 40000 },
                    }
                    _SIM.unitData[101] = { Type = 1, BuildingType = const_pb.Barracks, Tier = 1 }
                    _SIM.unitData[102] = { Type = 1, BuildingType = const_pb.Barracks, Tier = 2 }
                    _SIM.unitData[104] = { Type = 1, BuildingType = const_pb.Barracks, Tier = 4 }
                    _SIM.flags = {
                        { charId = 101, buildType = message_pb.AllianceFlag, pos = { x = 1100, y = 1000 }, buildProgress = { remain = 120 } },
                    }
                    __tick(3000)
                    __TEST_RESULT = __to_json({ dispatches = _SIM.dispatches })
                    """,
                )
                self.assertEqual(len(res_desc["dispatches"]), 1)
                d_desc = res_desc["dispatches"][0]
                self.assertEqual(d_desc["heroCount"], 1)
                self.assertEqual(d_desc["totalUnits"], 50000)
                self.assertEqual(d_desc["units"].get("104"), 40000)
                self.assertEqual(d_desc["units"].get("102"), 10000)
                self.assertNotIn("101", d_desc["units"])

                # 3. FLAG_TROOPS=0 (max capacity) -> uses HeroHandler leadership (120000), NOT GetTroopLimit (5)!
                # Also verifies primary commander only (heroCount == 1 even when 2 heroes exist)
                self._write_cfg(
                    build_flag=1,
                    flag_troops=0,
                    build_fortress=0,
                    build_mine=0,
                    use_siege_only=0,
                    troop_sort="ASC",
                )
                res_zero = self._run_edition_scenario(
                    ed,
                    r"""
                    _SIM.troopQueueLimit = 5
                    _SIM.heroes = {
                        { heroId = 201, leadership = 120000 },
                        { heroId = 202, leadership = 80000 },
                    }
                    _SIM.units = {
                        { unitId = 101, unitCount = 150000 },
                    }
                    _SIM.unitData[101] = { Type = 1, BuildingType = const_pb.Barracks, Tier = 1 }
                    _SIM.flags = {
                        { charId = 101, buildType = message_pb.AllianceFlag, pos = { x = 1100, y = 1000 }, buildProgress = { remain = 120 } },
                    }
                    __tick(3000)
                    __TEST_RESULT = __to_json({ dispatches = _SIM.dispatches })
                    """,
                )
                self.assertEqual(len(res_zero["dispatches"]), 1)
                d_zero = res_zero["dispatches"][0]
                self.assertEqual(d_zero["heroCount"], 1)
                self.assertEqual(d_zero["totalUnits"], 120000)

    def test_05_stay_to_gather_on_mine_construction_vs_flag_fortress_and_completed_mine_gather(self):
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                self._set_flag(True)
                # 1. Constructing Alliance Mine -> SetStayAfterBuild(true) before DispatchTroopReq(..., true), then reset false
                self._write_cfg(
                    build_flag=0,
                    build_fortress=0,
                    build_mine=1,
                    mine_troops=40000,
                    use_siege_only=1,
                )
                res_mine = self._run_edition_scenario(
                    ed,
                    r"""
                    _SIM.units = { { unitId = 401, unitCount = 60000 } }
                    _SIM.unitData[401] = { Type = 4, BuildingType = const_pb.SiegeWorkshop, Tier = 1 }
                    _SIM.mines = {
                        {
                            charId = 301,
                            buildType = message_pb.AllianceStoneMine,
                            pos = { x = 1100, y = 1000 },
                            active = false,
                            buildProgress = { remain = 180 },
                        },
                    }
                    __tick(3000)
                    __TEST_RESULT = __to_json({
                        dispatches = _SIM.dispatches,
                        stayCalls = _SIM.stayCalls,
                        stayEnd = _SIM.stayAfterBuild,
                    })
                    """,
                )
                self.assertEqual(len(res_mine["dispatches"]), 1)
                dm = res_mine["dispatches"][0]
                self.assertEqual(dm["targetCharId"], 301)
                self.assertTrue(dm["isAllianceBuild"])
                self.assertTrue(dm["stayAtDispatch"])
                self.assertFalse(res_mine["stayEnd"])
                self.assertIn(True, res_mine["stayCalls"])
                self.assertEqual(res_mine["stayCalls"][-1], False)

                # 2. Constructing Flag & Fortress -> SetStayAfterBuild(false)
                self._write_cfg(
                    build_flag=1,
                    flag_troops=20000,
                    build_fortress=1,
                    fortress_troops=20000,
                    build_mine=0,
                    use_siege_only=1,
                )
                res_ff = self._run_edition_scenario(
                    ed,
                    r"""
                    _SIM.heroes = {
                        { heroId = 201, leadership = 100000 },
                        { heroId = 202, leadership = 90000 },
                    }
                    _SIM.units = { { unitId = 401, unitCount = 80000 } }
                    _SIM.unitData[401] = { Type = 4, BuildingType = const_pb.SiegeWorkshop, Tier = 1 }
                    _SIM.flags = {
                        { charId = 101, buildType = message_pb.AllianceFlag, pos = { x = 1050, y = 1000 }, buildProgress = { remain = 100 } },
                    }
                    _SIM.forts = {
                        { charId = 201, buildType = message_pb.AllianceFortress, pos = { x = 1080, y = 1000 }, buildProgress = { remain = 200 } },
                    }
                    __tick(3000)
                    __tick(3000)
                    __TEST_RESULT = __to_json({
                        dispatches = _SIM.dispatches,
                        stayEnd = _SIM.stayAfterBuild,
                    })
                    """,
                )
                self.assertEqual(len(res_ff["dispatches"]), 2)
                for d in res_ff["dispatches"]:
                    self.assertTrue(d["isAllianceBuild"])
                    self.assertFalse(d["stayAtDispatch"])
                self.assertFalse(res_ff["stayEnd"])

                # 3. Completed gatherable Alliance Mine -> dispatches gather march
                self._write_cfg(
                    build_flag=0,
                    build_fortress=0,
                    build_mine=1,
                    mine_troops=35000,
                    use_siege_only=1,
                )
                res_gather = self._run_edition_scenario(
                    ed,
                    r"""
                    _SIM.units = { { unitId = 401, unitCount = 60000 } }
                    _SIM.unitData[401] = { Type = 4, BuildingType = const_pb.SiegeWorkshop, Tier = 1 }
                    _SIM.mines = {
                        {
                            charId = 302,
                            buildType = message_pb.AllianceGoldMine,
                            pos = { x = 1120, y = 1000 },
                            active = true,
                            buildProgress = { remain = 0 },
                            mineCollectInfo = { remain = 500000 },
                        },
                    }
                    __tick(3000)
                    __TEST_RESULT = __to_json({
                        dispatches = _SIM.dispatches,
                        logs = _SIM.logs,
                    })
                    """,
                )
                self.assertEqual(len(res_gather["dispatches"]), 1)
                self.assertEqual(res_gather["dispatches"][0]["targetCharId"], 302)
                self.assertFalse(res_gather["dispatches"][0]["stayAtDispatch"])
                self.assertTrue(
                    any(
                        lg["e"] == "AutoFogAlliBuild" and lg["p1"] == "MINE_GATHER"
                        for lg in res_gather["logs"]
                    )
                )

    def test_06_auto_build_mine_all_four_types_coords_privs_and_ack(self):
        type_expectations = [
            ("Food", 11, 1),
            ("Wood", 12, 2),
            ("Stone", 13, 3),
            ("Gold", 14, 4),
        ]
        for ed in EDITIONS:
            for mine_type, expected_pb_type, expected_num in type_expectations:
                with self.subTest(edition=ed, mine_type=mine_type):
                    self._set_flag(True)
                    self._write_cfg(
                        build_flag=0,
                        build_fortress=0,
                        build_mine=0,
                        auto_build_mine=1,
                        mine_type=mine_type,
                        target_x=412,
                        target_y=789,
                        allow_create=1,
                    )
                    res = self._run_edition_scenario(
                        ed,
                        r"""
                        _SIM.memberGrade = 4
                        _SIM.mines = {}
                        __tick(3000)
                        __TEST_RESULT = __to_json({
                            creates = _SIM.createCalls,
                            mineListReqCalls = _SIM.mineListReqCalls,
                            logs = _SIM.logs,
                        })
                        """,
                    )
                    self.assertEqual(len(res["creates"]), 1)
                    c = res["creates"][0]
                    # ShowToRealPos(412, 789) = (2472, 4734); ServerToLocalPos (-100, -200) = (2372, 4534)
                    self.assertEqual(c["pos"], {"x": 2372, "y": 4534})
                    self.assertEqual(c["buildType"], expected_pb_type)
                    self.assertEqual(c["buildNo"], expected_num)
                    # OnAutoAllianceMineCreateAck(charId) triggers AllianceMineListReq() on success
                    self.assertGreaterEqual(res["mineListReqCalls"], 1)
                    self.assertTrue(
                        any(
                            lg["e"] == "AutoFogAlliBuildMineAck" and lg["p2"] == "1"
                            for lg in res["logs"]
                        )
                    )

            with self.subTest(edition=ed, checks="guards_and_error_non_mutation"):
                # 1. ALLOW_CREATE=0 -> never calls BuildAllianceBuildingReq
                self._set_flag(True)
                self._write_cfg(
                    build_flag=0,
                    build_fortress=0,
                    build_mine=0,
                    auto_build_mine=1,
                    mine_type="Gold",
                    target_x=500,
                    target_y=600,
                    allow_create=0,
                )
                res_no_allow = self._run_edition_scenario(
                    ed,
                    r"""
                    _SIM.memberGrade = 4
                    __tick(3000)
                    __TEST_RESULT = __to_json({ creates = _SIM.createCalls })
                    """,
                )
                self.assertEqual(len(res_no_allow["creates"]), 0)

                # 2. #AllianceMineList > 0 -> never calls BuildAllianceBuildingReq
                self._write_cfg(
                    build_flag=0,
                    build_fortress=0,
                    build_mine=0,
                    auto_build_mine=1,
                    mine_type="Gold",
                    target_x=500,
                    target_y=600,
                    allow_create=1,
                )
                res_exists = self._run_edition_scenario(
                    ed,
                    r"""
                    _SIM.memberGrade = 4
                    _SIM.mines = { { charId = 777, buildType = message_pb.AllianceGoldMine, pos = { x = 1100, y = 1000 }, active = true } }
                    __tick(3000)
                    __TEST_RESULT = __to_json({ creates = _SIM.createCalls })
                    """,
                )
                self.assertEqual(len(res_exists["creates"]), 0)

                # 3. Grade < 4 and no Construct_Category privilege -> NO_PRIVILEGE, 0 calls
                res_no_priv = self._run_edition_scenario(
                    ed,
                    r"""
                    _SIM.memberGrade = 3
                    _SIM.hasConstructPriv = false
                    __tick(3000)
                    __TEST_RESULT = __to_json({ creates = _SIM.createCalls, logs = _SIM.logs })
                    """,
                )
                self.assertEqual(len(res_no_priv["creates"]), 0)
                stats = [lg for lg in res_no_priv["logs"] if lg["e"] == "AutoFogAlliBuildStat"]
                self.assertTrue(any(lg["p3"] == "NO_PRIVILEGE" for lg in stats))

                # 4. R3 with Construct_Category privilege -> allowed
                res_priv = self._run_edition_scenario(
                    ed,
                    r"""
                    _SIM.memberGrade = 3
                    _SIM.hasConstructPriv = true
                    __tick(3000)
                    __TEST_RESULT = __to_json({ creates = _SIM.createCalls })
                    """,
                )
                self.assertEqual(len(res_priv["creates"]), 1)

                # 5. Placement error does NOT mutate (X, Y) or MineType on retry after cooldown
                res_err = self._run_edition_scenario(
                    ed,
                    r"""
                    _SIM.memberGrade = 4
                    _SIM.createAckMode = "err"
                    __tick(3000)
                    __tick(35000) -- wait > 30s error cooldown
                    __TEST_RESULT = __to_json({
                        creates = _SIM.createCalls,
                        mineListReqCalls = _SIM.mineListReqCalls,
                    })
                    """,
                )
                self.assertEqual(len(res_err["creates"]), 2)
                self.assertEqual(res_err["creates"][0], res_err["creates"][1])
                self.assertEqual(res_err["creates"][0]["pos"], {"x": 2900, "y": 3400})
                self.assertEqual(res_err["creates"][0]["buildType"], 14)

    def test_07_vip_handler_tick_hook_calls_auto_alliance_build_tick(self):
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                self._set_flag(True)
                self._write_cfg(
                    build_flag=1,
                    flag_troops=10000,
                    build_fortress=0,
                    build_mine=0,
                    use_siege_only=1,
                )
                res = self._run_edition_scenario(
                    ed,
                    r"""
                    _SIM.units = { { unitId = 401, unitCount = 20000 } }
                    _SIM.unitData[401] = { Type = 4, BuildingType = const_pb.SiegeWorkshop, Tier = 1 }
                    _SIM.flags = {
                        { charId = 101, buildType = message_pb.AllianceFlag, pos = { x = 1050, y = 1000 }, buildProgress = { remain = 120 } },
                    }
                    VipHandler:AutoGiftTick(_SIM.nowMs)
                    _SIM.nowMs = _SIM.nowMs + 5000 -- pass 4500ms bootElapsed gate
                    VipHandler:AutoGiftTick(_SIM.nowMs)
                    __TEST_RESULT = __to_json({ dispatches = _SIM.dispatches, logs = _SIM.logs })
                    """,
                    load_vip=True,
                )
                self.assertEqual(len(res["dispatches"]), 1)
                self.assertEqual(res["dispatches"][0]["targetCharId"], 101)

    def test_08_negative_r2_compliance_absent_in_p09_lua_patch(self):
        p09_path = os.path.join(LUA_PATCHES_DIR, "p09_alliance_build.py")
        self.assertTrue(os.path.isfile(p09_path), f"Missing {p09_path}")
        with open(p09_path, "r", encoding="utf-8") as f:
            src = f.read()
        for forbidden in (
            "RecallGarrison",
            "UseViceHero",
            "MaxBuildingMarchThreshold",
            "RECALL_GARRISON",
            "USE_VICE_HERO",
            "MAX_MARCH_THRES",
        ):
            self.assertNotRegex(
                src,
                re.compile(re.escape(forbidden), re.IGNORECASE),
                f"Forbidden R2 identifier {forbidden!r} found in p09_alliance_build.py",
            )

    def test_09_userdata_unitdata_and_get_units_for_build_siege_detection(self):
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                self._set_flag(True)
                self._write_cfg(
                    build_flag=1,
                    flag_troops=30000,
                    build_fortress=0,
                    build_mine=0,
                    use_siege_only=1,
                    troop_sort="ASC",
                )
                # Case A: GetUnitData returns Lua 5.1 userdata (like Unity/Tolua exceldata rows)
                res_ud = self._run_edition_scenario(
                    ed,
                    r"""
                    local function make_ud(tbl)
                        local p = newproxy(true)
                        getmetatable(p).__index = tbl
                        return p
                    end
                    _SIM.units = {
                        { unitId = 101, unitCount = 80000 },
                        { unitId = 401, unitCount = 12000 },
                        { unitId = 403, unitCount = 25000 },
                    }
                    _SIM.unitData[101] = make_ud({ Type = 1, BuildingType = const_pb.Barracks, Tier = 1 })
                    _SIM.unitData[401] = make_ud({ Type = 4, BuildingType = const_pb.SiegeWorkshop, Tier = 1 })
                    _SIM.unitData[403] = make_ud({ Type = 4, BuildingType = const_pb.SiegeWorkshop, Tier = 3 })
                    _SIM.flags = {
                        { charId = 101, buildType = message_pb.AllianceFlag, pos = { x = 1100, y = 1000 }, buildProgress = { remain = 120 } },
                    }
                    __tick(3000)
                    __TEST_RESULT = __to_json({ dispatches = _SIM.dispatches, logs = _SIM.logs })
                    """,
                )
                self.assertEqual(len(res_ud["dispatches"]), 1)
                d = res_ud["dispatches"][0]
                self.assertEqual(d["targetCharId"], 101)
                self.assertEqual(d["totalUnits"], 30000)
                self.assertNotIn("101", d["units"])
                self.assertEqual(d["units"].get("401"), 12000)
                self.assertEqual(d["units"].get("403"), 18000)

                # Case B: GetUnitData returns nil, native GetUnitsForBuild(SiegeWorkshop) provides siege unitIds
                res_fb = self._run_edition_scenario(
                    ed,
                    r"""
                    _SIM.units = {
                        { unitId = 101, unitCount = 80000 },
                        { unitId = 401, unitCount = 50000 },
                    }
                    _SIM.unitData = {}
                    TrainingHandler.GetUnitsForBuild = function(self, bldType)
                        if bldType == const_pb.SiegeWorkshop then
                            return { { unitId = 401, unitCount = 50000 } }
                        end
                        return {}
                    end
                    _SIM.flags = {
                        { charId = 101, buildType = message_pb.AllianceFlag, pos = { x = 1100, y = 1000 }, buildProgress = { remain = 120 } },
                    }
                    __tick(3000)
                    __TEST_RESULT = __to_json({ dispatches = _SIM.dispatches, logs = _SIM.logs })
                    """,
                )
                self.assertEqual(len(res_fb["dispatches"]), 1)
                d2 = res_fb["dispatches"][0]
                self.assertEqual(d2["targetCharId"], 101)
                self.assertEqual(d2["totalUnits"], 30000)
                self.assertEqual(d2["units"].get("401"), 30000)
                self.assertNotIn("101", d2["units"])


if __name__ == "__main__":
    unittest.main()
