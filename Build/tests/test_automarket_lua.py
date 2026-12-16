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
LUA_PATCHES_DIR = os.path.join(BUILD_DIR, "lua_patches")
if BUILD_DIR not in sys.path:
    sys.path.insert(0, BUILD_DIR)

from lua_patches import (  # noqa: E402
    core_codec,
    p05_gift_and_alliance,
    p07_market_merchant,
)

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
            raw_stage = zf.read("StageHandler.ls")
            raw_vip = zf.read("VipHandler.ls")

        patched_stage = p07_market_merchant.build_market_merchant_patch(raw_stage)
        patched_vip = p05_gift_and_alliance.build_gift_and_alliance_patch(raw_vip)

        dec_stage = core_codec.crypt_ls(patched_stage, "StageHandler.ls", encrypt=False)
        dec_vip = core_codec.crypt_ls(patched_vip, "VipHandler.ls", encrypt=False)

        dll = _bind_engine_dll(engine_dll)
        L = dll.luaL_newstate()
        try:
            rc_st = dll.luaL_loadbuffer(L, dec_stage, len(dec_stage), b"StageHandler.ls")
            assert rc_st == 0, f"[{ed}] StageHandler.ls loadbuffer failed: {_lua_err(dll, L)}"
            rc_vp = dll.luaL_loadbuffer(L, dec_vip, len(dec_vip), b"VipHandler.ls")
            assert rc_vp == 0, f"[{ed}] VipHandler.ls loadbuffer failed: {_lua_err(dll, L)}"
        finally:
            dll.lua_close(L)

        _COMPILED_MODULES[ed] = {
            "dll": dll,
            "stage_dec": dec_stage,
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
    local t = setmetatable({}, autoMt)
    _G[name] = t
    return t
end
Handler = setmetatable({}, autoMt)
GameDatas = setmetatable({}, autoMt)
MessageRegister = setmetatable({}, autoMt)
GameEventMgr = setmetatable({}, autoMt)
EventMgr = setmetatable({}, autoMt)
EventDispatcher = setmetatable({}, autoMt)
UIObjectManager = setmetatable({}, autoMt)
UIHelper = setmetatable({}, autoMt)
SDKInterface = { userInfo = { appUid = 777001 } }
AccountServerRoleHandler = setmetatable({}, autoMt)
AccountServerRoleData = { RolesList = {} }
CityBuildHandler = setmetatable({}, autoMt)
TechniqueHandler = setmetatable({}, autoMt)
HeroHandler = setmetatable({}, autoMt)
ScenarioHandler = setmetatable({}, autoMt)
AllianceHandler = setmetatable({}, autoMt)
AllianceData = setmetatable({}, autoMt)
QuestHandler = setmetatable({}, autoMt)
QuestData = setmetatable({}, autoMt)
MailHandler = setmetatable({}, autoMt)
MailData = setmetatable({}, autoMt)
VipData = setmetatable({}, autoMt)
ActivityHandler = setmetatable({}, autoMt)
ActivityData = setmetatable({}, autoMt)
BattlePassHandler = setmetatable({}, autoMt)
BattlePassData = setmetatable({}, autoMt)
GiftHandler = setmetatable({}, autoMt)
RadarTaskHandler = setmetatable({}, autoMt)
TutorialMgr = { IsInFTE = function() return false end }
PopupDisconnect = setmetatable({}, autoMt)

_SIM = {
    cacheDir = "__CACHE_DIR__",
    nowMs = 1000000,
    playerId = 1001,
    serverId = 4100,
    userRss = { [1] = 50000000, [2] = 50000000, [3] = 50000000, [4] = 50000000, [5] = 10000 },
    inFlight = {},
    reqs = {},
    logs = {},
    itemConfigs = {},
    autoAckMode = "ok", -- "ok", "err", or "deferred"
    deferredCbs = {},
    stageInfoCalls = 0,
    bagListCalls = 0,
    fileExistsCalls = {},
}

const_pb = {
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
        Speedup = 4,
    },
    EnumItemSpeedupTarget = {
        All = 1,
        Building = 2,
        Training = 3,
        Technique = 4,
        Healing = 5,
    },
}

error_pb = {
    OK = 0,
    FAIL = 1001,
}

api_module = {
    ApiStageInfoReq = 2001,
    ApiStageBuyReq = 2002,
    ApiStageRefreshReq = 2003,
    ApiItemListReq = 2004,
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
    -- Colon-strict mock matching real Utils.ls + p04_tutorial_and_load.py:
    -- Calling with `.` passes the path as `self` and `nil` as `p`, so `self ~= Utils` -> false!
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
    GetPlayerId = function() return _SIM.playerId end,
    GetServerId = function() return _SIM.serverId end,
}

CityBuildRssHandler = {
    GetUserRss = function(self, rt) return _SIM.userRss[rt] or 0 end,
}

ItemData = {
    MyItemListInited = true,
    MyItemList = {},
    ItemConfigs = _SIM.itemConfigs,
}

ItemHandler = {
    GetMyItemNum = function(self, id)
        local it = ItemData.MyItemList[id]
        if type(it) == "table" then
            return tonumber(it.itemCount) or 0
        end
        return 0
    end,
    GetMyItemList = function(self)
        _SIM.bagListCalls = _SIM.bagListCalls + 1
    end,
    GetItemData = function(self, id)
        return _SIM.itemConfigs[id]
    end,
}

StageData = {
    StageStatus = 0,
    UpdateTime = 0,
    CurLeftFreeTimes = 0,
    CurLeftRefreshTimes = 0,
    MaxRefreshTimes = 0,
    CurRefreshTimes = 0,
    RefreshCost = 0,
    ItemType = { Res = 1, Speed = 2, Gain = 3, Other = 4 },
    StageGoods = {},
}

NetMessageMgr = {
    HasRequest = function(self, api)
        return _SIM.inFlight[api] == true
    end,
    GetStruct = function(self, api)
        return { _api = api }
    end,
    SendRequest = function(self, api, req, cb)
        local rec = {
            api = api,
            id = req and req.Id or nil,
            cbRet = nil,
            hadCb = (type(cb) == "function"),
        }
        _SIM.reqs[#_SIM.reqs + 1] = rec
        if type(cb) == "function" then
            if _SIM.autoAckMode == "ok" then
                rec.cbRet = cb(true, { Code = error_pb.OK }, api)
            elseif _SIM.autoAckMode == "err" then
                rec.cbRet = cb(true, { Code = error_pb.FAIL }, api)
            elseif _SIM.autoAckMode == "deferred" then
                _SIM.deferredCbs[#_SIM.deferredCbs + 1] = { rec = rec, api = api, cb = cb }
            end
        end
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
""".replace("__CACHE_DIR__", cache_lua)


class AutoMarketLuaTests(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.mkdtemp(prefix="zigp_mkt_lua_")
        self.cache_dir = os.path.join(self.temp_dir, "save")
        os.makedirs(self.cache_dir, exist_ok=True)

    def tearDown(self):
        shutil.rmtree(self.temp_dir, ignore_errors=True)

    def _set_flag(self, enabled=True):
        flag_path = os.path.join(self.cache_dir, "automarket.on")
        if enabled:
            with open(flag_path, "w", encoding="ascii") as f:
                f.write("1")
        elif os.path.exists(flag_path):
            os.remove(flag_path)

    def _write_cfg(
        self,
        buy_rss=1,
        buy_gem=0,
        free_refresh=1,
        use_food=1,
        use_wood=1,
        use_stone=1,
        use_coin=1,
        min_gem=5000,
        cats=None,
        cap_grps=None,
    ):
        cats = cats or {
            1: (1, 0),
            2: (1, 0),
            3: (1, 0),
            4: (1, 0),
        }
        lines = [
            f"BUY_RSS={int(bool(buy_rss))}",
            f"BUY_GEM={int(bool(buy_gem))}",
            f"FREE_REFRESH={int(bool(free_refresh))}",
            f"USE_FOOD={int(bool(use_food))}",
            f"USE_WOOD={int(bool(use_wood))}",
            f"USE_STONE={int(bool(use_stone))}",
            f"USE_COIN={int(bool(use_coin))}",
            f"MIN_GEM_RESERVE={int(min_gem)}",
        ]
        for idx in (1, 2, 3, 4):
            rm, gm = cats.get(idx, (0, 0))
            lines.append(f"CAT={idx}:{int(rm)}:{int(gm)}")
        if cap_grps:
            for ids_str, cap_val in cap_grps:
                lines.append(f"CAP_GRP={ids_str}:{int(cap_val)}")
        with open(os.path.join(self.cache_dir, "automarket_cfg.txt"), "w", encoding="ascii") as f:
            f.write("\n".join(lines) + "\n")

    def _run_edition_scenario(self, edition, scenario_lua, load_vip=False):
        mod = _COMPILED_MODULES[edition]
        dll = mod["dll"]
        L = dll.luaL_newstate()
        self.assertTrue(L, f"[{edition}] luaL_newstate returned null")
        try:
            dll.luaL_openlibs(L)
            _exec_lua(dll, L, _build_prelude_lua(self.cache_dir), "@prelude.lua")
            _load_compiled_ls(dll, L, mod["stage_dec"], "StageHandler.ls")
            if load_vip:
                _load_compiled_ls(dll, L, mod["vip_dec"], "VipHandler.ls")

            # Wrap StageHandler.ReqStageInfo after loading StageHandler.ls so we record info syncs
            # deterministically without relying on internal StageHandler upvalues.
            _exec_lua(
                dll,
                L,
                r"""
                StageHandler.ReqStageInfo = function(self)
                    _SIM.stageInfoCalls = _SIM.stageInfoCalls + 1
                    _SIM.reqs[#_SIM.reqs + 1] = { api = api_module.ApiStageInfoReq }
                end
                function __tick(stepMs)
                    _SIM.nowMs = _SIM.nowMs + (stepMs or 2000)
                    StageHandler:AutoMarketTick(_SIM.nowMs)
                end
                """,
                "@post_stage.lua",
            )
            _exec_lua(dll, L, scenario_lua, "@scenario.lua")

            dll.lua_getfield(L, LUA_GLOBALSINDEX, b"__TEST_RESULT")
            sz = ctypes.c_size_t(0)
            res_ptr = dll.lua_tolstring(L, -1, ctypes.byref(sz))
            self.assertTrue(res_ptr, f"[{edition}] __TEST_RESULT was not set")
            return json.loads(ctypes.string_at(res_ptr, sz.value).decode("utf-8"))
        finally:
            dll.lua_close(L)

    def test_r1a_colon_file_exists_activation_and_idle_when_flag_absent(self):
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                # 1. Flag ON -> activates, calls colon Utils:FileExists, syncs StageInfo, buys RES + /boost (GAIN)
                self._set_flag(True)
                self._write_cfg(buy_rss=1, buy_gem=0, cats={1: (1, 0), 2: (0, 0), 3: (1, 0), 4: (0, 0)})
                res_on = self._run_edition_scenario(
                    ed,
                    r"""
                    StageData.StageStatus = 0
                    __tick(2000) -- SYNCING

                    StageData.StageStatus = 1
                    StageData.UpdateTime = math.floor(_SIM.nowMs / 1000) + 3600
                    StageData.StageGoods = {
                        [1] = {
                            { Id = 101, Item = { Id = 1, Cnt = 1 }, Limit = 1, Price = 10000, ResType = const_pb.Food, Discount = 0.2 },
                        },
                        [3] = {
                            { Id = 301, Item = { Id = 122, Cnt = 1 }, Limit = 1, Price = 50000, ResType = const_pb.Wood, Discount = 0.5 },
                        },
                    }
                    __tick(2000) -- buys GAIN 50% (score 1050)
                    __tick(2000) -- buys RES 20% (score 1020)
                    __TEST_RESULT = __to_json({
                        feCalls = _SIM.fileExistsCalls,
                        reqs = _SIM.reqs,
                        logs = _SIM.logs,
                        stat = StageHandler._mktStat,
                    })
                    """,
                )
                self.assertTrue(any(c["colon"] for c in res_on["feCalls"]))
                self.assertFalse(any((not c["colon"]) for c in res_on["feCalls"]))
                buy_ids = [r["id"] for r in res_on["reqs"] if r["api"] == 2002]
                self.assertEqual(buy_ids, [301, 101])
                stat_logs = [lg for lg in res_on["logs"] if lg["e"] == "AutoFogMarketStat"]
                self.assertTrue(any(lg["p1"].startswith("SYNCING|") for lg in stat_logs))
                self.assertTrue(any(lg["p1"].startswith("PRESENT|") for lg in stat_logs))
                self.assertEqual(res_on["stat"]["boughtRss"], 2)

                # 2. Flag OFF -> remains completely idle
                self._set_flag(False)
                res_off = self._run_edition_scenario(
                    ed,
                    r"""
                    StageData.StageStatus = 1
                    StageData.UpdateTime = math.floor(_SIM.nowMs / 1000) + 3600
                    StageData.CurLeftFreeTimes = 2
                    StageData.StageGoods = {
                        [1] = { { Id = 101, Item = { Id = 1, Cnt = 1 }, Limit = 1, Price = 10000, ResType = const_pb.Food, Discount = 0.5 } },
                    }
                    __tick(2000)
                    __tick(3000)
                    __TEST_RESULT = __to_json({ reqs = _SIM.reqs, logs = _SIM.logs })
                    """,
                )
                self.assertEqual(len(res_off["reqs"]), 0)
                logs_off = res_off["logs"] if isinstance(res_off["logs"], list) else []
                self.assertEqual([lg for lg in logs_off if lg["e"] == "AutoFogMarketStat"], [])

    def test_r1b_priority_modes_currencies_boost_limit_decrement_and_popup_suppression(self):
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                self._set_flag(True)
                self._write_cfg(
                    buy_rss=1,
                    buy_gem=1,
                    free_refresh=0,
                    use_food=0,
                    use_wood=1,
                    use_stone=0,
                    use_coin=1,
                    min_gem=1000,
                    cats={1: (2, 0), 2: (0, 0), 3: (1, 2), 4: (0, 0)},
                )
                res = self._run_edition_scenario(
                    ed,
                    r"""
                    _SIM.userRss[const_pb.Gem] = 5000
                    StageData.StageStatus = 1
                    StageData.UpdateTime = math.floor(_SIM.nowMs / 1000) + 3600
                    StageData.StageGoods = {
                        [1] = {
                            { Id = 11, Item = { Id = 1, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Wood, Discount = 0 },    -- RES mode=2 skips 0%
                            { Id = 12, Item = { Id = 2, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0.8 },  -- USE_FOOD=0 skips
                            { Id = 13, Item = { Id = 14, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Stone, Discount = 0.8 },-- USE_STONE=0 skips
                            { Id = 14, Item = { Id = 19, Cnt = 1 }, Limit = 2, Price = 1000, ResType = const_pb.Coin, Discount = 0.5 }, -- RES mode=2, Coin=1 -> OK
                        },
                        [3] = {
                            { Id = 31, Item = { Id = 113, Cnt = 1 }, Limit = 1, Price = 500, ResType = const_pb.Gem, Discount = 0 },    -- GAIN gem=2 skips 0%
                            { Id = 32, Item = { Id = 114, Cnt = 1 }, Limit = 1, Price = 500, ResType = const_pb.Gem, Discount = 0.5 },  -- GAIN gem=2, 50% -> OK (after RSS)
                            { Id = 33, Item = { Id = 122, Cnt = 1 }, Limit = 1, Price = 5000, ResType = const_pb.Wood, Discount = 0 },  -- GAIN rss=1, 0% -> OK (higher priority than Gem!)
                        },
                        [4] = {
                            { Id = 41, Item = { Id = 124, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Coin, Discount = 0.9 },-- OTHER mode=0 -> skipped
                        },
                    }
                    __tick(2000) -- Picks 14 (RSS 50%, score=1050), Limit 2 -> 1
                    __tick(2000) -- Picks 33 (RSS 0%, score=1000) over 32 (Gem 50%, score=50), Limit 1 -> 0
                    __tick(7000) -- slotCd(14) expired; Picks 14 again (Limit 1 -> 0)
                    __tick(2000) -- Picks 32 (Gem 50%, Limit 1 -> 0)
                    __tick(2000) -- Nothing left

                    -- Also verify BUY_RSS=0 / BUY_GEM=0 gates + error callback returning true
                    _SIM.autoAckMode = "err"
                    StageData.StageGoods[3][2].Limit = 1
                    StageData.StageGoods[1][4].Limit = 1
                    -- Write new config disabling BUY_RSS and BUY_GEM
                    local f = io.open(_SIM.cacheDir .. "automarket_cfg.txt", "w")
                    f:write("BUY_RSS=0\nBUY_GEM=1\nFREE_REFRESH=0\nUSE_WOOD=1\nUSE_COIN=1\nMIN_GEM_RESERVE=1000\nCAT=1:2:0\nCAT=2:0:0\nCAT=3:1:2\nCAT=4:0:0\n")
                    f:close()
                    __tick(7000) -- 14 skipped (BUY_RSS=0), 32 attempted with err ack

                    __TEST_RESULT = __to_json({
                        reqs = _SIM.reqs,
                        lim14 = StageData.StageGoods[1][4].Limit,
                        lim32 = StageData.StageGoods[3][2].Limit,
                        lim33 = StageData.StageGoods[3][3].Limit,
                        stat = StageHandler._mktStat,
                    })
                    """,
                )
                buy_reqs = [r for r in res["reqs"] if r["api"] == 2002]
                self.assertEqual([r["id"] for r in buy_reqs], [14, 33, 14, 32, 32])
                # Every ApiStageBuyReq callback must return truthy (true) to suppress ShowErrorCodeMsg!
                self.assertTrue(all(r["cbRet"] is True for r in buy_reqs))
                self.assertEqual(res["lim14"], 1)  # 14 was bought twice then reset to 1 for gate test (skipped by BUY_RSS=0)
                self.assertEqual(res["lim33"], 0)
                # 32 was reset to Limit=1 and failed with err ack, so Limit stayed 1 (not decremented on err)
                self.assertEqual(res["lim32"], 1)
                self.assertEqual(res["stat"]["boughtRss"], 3)
                self.assertEqual(res["stat"]["boughtGem"], 1)

    def test_r1c_free_refresh_with_nonzero_cost_zero_paid_left_and_expired_shelf_guard(self):
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                self._set_flag(True)
                self._write_cfg(buy_rss=1, buy_gem=0, free_refresh=1, cats={1: (1, 0), 2: (0, 0), 3: (0, 0), 4: (0, 0)})
                res = self._run_edition_scenario(
                    ed,
                    r"""
                    StageData.StageStatus = 1
                    StageData.UpdateTime = math.floor(_SIM.nowMs / 1000) + 3600
                    StageData.CurLeftFreeTimes = 1
                    StageData.CurLeftRefreshTimes = 0
                    StageData.RefreshCost = 100 -- Non-zero gem cost must NOT block Free Refresh!
                    StageData.StageGoods = {
                        [1] = { { Id = 101, Item = { Id = 1, Cnt = 1 }, Limit = 0, Price = 1000, ResType = const_pb.Food, Discount = 0 } },
                    }

                    __tick(2000) -- Sends FREE refresh despite RefreshCost=100 & CurLeftRefreshTimes=0
                    local freeAfterFirst = StageData.CurLeftFreeTimes

                    __tick(5000) -- CurLeftFreeTimes is now 0, RefreshCost=100 -> MUST NOT spend Gems!

                    -- Error ack on ApiStageRefreshReq still returns true to suppress ShowErrorCodeMsg
                    _SIM.autoAckMode = "err"
                    StageData.CurLeftFreeTimes = 1
                    __tick(5000)

                    -- FREE_REFRESH=0 guard
                    local f = io.open(_SIM.cacheDir .. "automarket_cfg.txt", "w")
                    f:write("BUY_RSS=1\nBUY_GEM=0\nFREE_REFRESH=0\nCAT=1:1:0\nCAT=2:0:0\nCAT=3:0:0\nCAT=4:0:0\n")
                    f:close()
                    StageData.CurLeftFreeTimes = 2
                    __tick(5000)

                    __TEST_RESULT = __to_json({
                        reqs = _SIM.reqs,
                        freeAfterFirst = freeAfterFirst,
                        stat = StageHandler._mktStat,
                        logs = _SIM.logs,
                    })
                    """,
                )
                ref_reqs = [r for r in res["reqs"] if r["api"] == 2003]
                self.assertEqual(len(ref_reqs), 2)  # 1 OK + 1 err; neither paid nor FREE_REFRESH=0 fired
                self.assertTrue(all(r["cbRet"] is True for r in ref_reqs))
                self.assertEqual(res["freeAfterFirst"], 0)
                stat_logs = [lg for lg in res["logs"] if lg["e"] == "AutoFogMarketStat"]
                self.assertTrue(any("REFRESH|FREE#" in lg["p3"] for lg in stat_logs))

                # Expired merchant window (UpdateTime already passed) -> SYNCING + 0 buys/refreshes
                self._write_cfg(buy_rss=1, buy_gem=0, free_refresh=1, cats={1: (1, 0), 2: (0, 0), 3: (0, 0), 4: (0, 0)})
                res_exp = self._run_edition_scenario(
                    ed,
                    r"""
                    StageData.StageStatus = 1
                    StageData.UpdateTime = math.floor(_SIM.nowMs / 1000) - 20 -- expired!
                    StageData.CurLeftFreeTimes = 1
                    StageData.StageGoods = {
                        [1] = { { Id = 101, Item = { Id = 1, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0.5 } },
                    }
                    __tick(2000)
                    __TEST_RESULT = __to_json({ reqs = _SIM.reqs, logs = _SIM.logs })
                    """,
                )
                self.assertEqual([r for r in res_exp["reqs"] if r["api"] in (2002, 2003)], [])
                self.assertTrue(any(r["api"] == 2001 for r in res_exp["reqs"]))
                self.assertTrue(any(lg["e"] == "AutoFogMarketStat" and lg["p1"].startswith("SYNCING|") for lg in res_exp["logs"]))

    def test_r2_item_reserve_caps_pending_bag_partial_update_rollback_gem_floor_and_role_switch(self):
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                self._set_flag(True)
                self._write_cfg(
                    buy_rss=1,
                    buy_gem=1,
                    free_refresh=0,
                    min_gem=5000,
                    cats={1: (0, 0), 2: (0, 0), 3: (1, 1), 4: (0, 0)},
                    cap_grps=[
                        ("122,112", 2),
                        ("49,53,50,51", 0),
                        ("113,114,134", 2),
                    ],
                )

                # 1. Group sum (122+112), cap=0 (including shield alias 52), slot-keyed MyItemList when GetMyItemNum==0, MinGemReserve
                res_caps = self._run_edition_scenario(
                    ed,
                    r"""
                    _SIM.userRss[const_pb.Gem] = 5200
                    -- Slot-keyed MyItemList where direct key GetMyItemNum(122) returns 0!
                    ItemData.MyItemList = {
                        ["slot_a"] = { itemId = 122, itemCount = 1, isBox = false },
                        ["slot_b"] = { itemId = 112, itemCount = 1, isBox = false },
                    }
                    StageData.StageStatus = 1
                    StageData.UpdateTime = math.floor(_SIM.nowMs / 1000) + 3600
                    StageData.StageGoods = {
                        [3] = {
                            { Id = 1, Item = { Id = 122, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0.5 }, -- blocked (1+1 >= 2)
                            { Id = 2, Item = { Id = 49, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0.5 },  -- blocked (cap=0)
                            { Id = 3, Item = { Id = 52, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0.5 },  -- blocked (52 aliases 49 -> cap=0)
                            { Id = 4, Item = { Id = 113, Cnt = 1 }, Limit = 1, Price = 300, ResType = const_pb.Gem, Discount = 0.5 },   -- blocked (5200-300=4900 < 5000)
                            { Id = 5, Item = { Id = 114, Cnt = 1 }, Limit = 1, Price = 200, ResType = const_pb.Gem, Discount = 0.5 },   -- allowed (5200-200=5000 >= 5000)
                        },
                    }
                    __tick(2000)
                    __tick(2000)
                    __TEST_RESULT = __to_json({ reqs = _SIM.reqs })
                    """,
                )
                self.assertEqual([r["id"] for r in res_caps["reqs"] if r["api"] == 2002], [5])

                # 2. Shield 52 fallback alias with non-zero cap (cap=2, bag has 2 of 49 -> blocks 52)
                self._write_cfg(
                    buy_rss=1,
                    buy_gem=0,
                    free_refresh=0,
                    cats={1: (0, 0), 2: (0, 0), 3: (1, 0), 4: (0, 0)},
                    cap_grps=[("49,53,50,51", 2)],
                )
                res_s52 = self._run_edition_scenario(
                    ed,
                    r"""
                    ItemData.MyItemList = { [49] = { itemId = 49, itemCount = 2, isBox = false } }
                    StageData.StageStatus = 1
                    StageData.UpdateTime = math.floor(_SIM.nowMs / 1000) + 3600
                    StageData.StageGoods = {
                        [3] = { { Id = 10, Item = { Id = 52, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0 } },
                    }
                    __tick(2000)
                    __TEST_RESULT = __to_json({ reqs = _SIM.reqs })
                    """,
                )
                self.assertEqual([r for r in res_s52["reqs"] if r["api"] == 2002], [])

                # 3. Multi-slot pendingBag accumulation, partial MyItemList update, & selective error rollback
                self._write_cfg(
                    buy_rss=1,
                    buy_gem=0,
                    free_refresh=0,
                    cats={1: (0, 0), 2: (0, 0), 3: (1, 0), 4: (0, 0)},
                    cap_grps=[("122,112", 2)],
                )
                res_pend = self._run_edition_scenario(
                    ed,
                    r"""
                    ItemData.MyItemList = {}
                    StageData.StageStatus = 1
                    StageData.UpdateTime = math.floor(_SIM.nowMs / 1000) + 3600
                    StageData.StageGoods = {
                        [3] = {
                            { Id = 21, Item = { Id = 122, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0.5 },
                            { Id = 22, Item = { Id = 122, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0.4 },
                            { Id = 23, Item = { Id = 122, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0.3 },
                            { Id = 24, Item = { Id = 122, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0.2 },
                        },
                    }
                    -- Defer acks so we can test partial update & selective error rollback precisely
                    _SIM.autoAckMode = "deferred"
                    __tick(1700) -- buys 21 (pending addCnt=1)
                    __tick(1700) -- buys 22 (pending addCnt=2)
                    -- Resolve buy 21 OK, buy 22 OK, and partially update MyItemList to 1 (not 2!)
                    _SIM.deferredCbs[1].cb(true, { Code = error_pb.OK }, 2002)
                    _SIM.deferredCbs[2].cb(true, { Code = error_pb.OK }, 2002)
                    ItemData.MyItemList = { [122] = { itemId = 122, itemCount = 1, isBox = false } }
                    __tick(1700) -- partial update curCnt=1 keeps remaining addCnt=1 -> total=2 -> 23 MUST be blocked!
                    local buyIdsAfterPartial = {}
                    for _, r in ipairs(_SIM.reqs) do
                        if r.api == 2002 then buyIdsAfterPartial[#buyIdsAfterPartial + 1] = r.id end
                    end

                    -- Reset for selective error rollback test: 2 buys pending, 2nd fails -> only 1 rolled back -> 3rd allowed, 4th blocked!
                    StageHandler._mktStat = nil
                    StageHandler._mktTick = nil
                    ItemData.MyItemList = {}
                    _SIM.reqs = {}
                    _SIM.deferredCbs = {}
                    StageData.StageGoods = {
                        [3] = {
                            { Id = 31, Item = { Id = 122, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0.5 },
                            { Id = 32, Item = { Id = 122, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0.4 },
                            { Id = 33, Item = { Id = 122, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0.3 },
                            { Id = 34, Item = { Id = 122, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0.2 },
                        },
                    }
                    __tick(1700) -- buys 31 (addCnt=1)
                    __tick(1700) -- buys 32 (addCnt=2)
                    _SIM.deferredCbs[1].cb(true, { Code = error_pb.OK }, 2002)
                    _SIM.deferredCbs[2].cb(true, { Code = error_pb.FAIL }, 2002) -- rolls back 1 -> addCnt becomes 1!
                    __tick(1700) -- buys 33 (addCnt becomes 2)
                    _SIM.deferredCbs[3].cb(true, { Code = error_pb.OK }, 2002)
                    __tick(1700) -- 34 MUST be blocked (addCnt=2 >= cap=2)
                    local rollbackBuyIds = {}
                    for _, r in ipairs(_SIM.reqs) do
                        if r.api == 2002 then rollbackBuyIds[#rollbackBuyIds + 1] = r.id end
                    end

                    __TEST_RESULT = __to_json({
                        buyIdsAfterPartial = buyIdsAfterPartial,
                        rollbackBuyIds = rollbackBuyIds,
                    })
                    """,
                )
                self.assertEqual(res_pend["buyIdsAfterPartial"], [21, 22])
                self.assertEqual(res_pend["rollbackBuyIds"], [31, 32, 33])

                # 4. Role-switch reset in VipHandler:AutoCharSwitchTick clears StageHandler._mktStat
                res_role = self._run_edition_scenario(
                    ed,
                    r"""
                    _SIM.playerId = 1001
                    StageData.StageStatus = 1
                    StageData.UpdateTime = math.floor(_SIM.nowMs / 1000) + 3600
                    StageData.StageGoods = {
                        [3] = { { Id = 51, Item = { Id = 122, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0 } },
                    }
                    VipHandler:AutoCharSwitchTick(_SIM.nowMs)
                    __tick(2000)
                    local hadStatBefore = (StageHandler._mktStat ~= nil)
                    local pidBefore = StageHandler._mktStat and StageHandler._mktStat.pid or 0

                    -- Switch player ID and tick AutoCharSwitchTick
                    _SIM.playerId = 1002
                    _SIM.nowMs = _SIM.nowMs + 3000
                    VipHandler:AutoCharSwitchTick(_SIM.nowMs)

                    __TEST_RESULT = __to_json({
                        hadStatBefore = hadStatBefore,
                        pidBefore = pidBefore,
                        statAfterNil = (StageHandler._mktStat == nil),
                        tickAfterNil = (StageHandler._mktTick == nil),
                        cfgAfterNil = (StageHandler._mktCfg == nil),
                    })
                    """,
                    load_vip=True,
                )
                self.assertTrue(res_role["hadStatBefore"])
                self.assertEqual(res_role["pidBefore"], 1001)
                self.assertTrue(res_role["statAfterNil"])
                self.assertTrue(res_role["tickAfterNil"])
                self.assertTrue(res_role["cfgAfterNil"])

    def test_r3_speedup_filtering_building_and_general_only(self):
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                self._set_flag(True)
                self._write_cfg(
                    buy_rss=1,
                    buy_gem=0,
                    free_refresh=0,
                    cats={1: (0, 0), 2: (1, 0), 3: (0, 0), 4: (0, 0)},
                )
                # 1. Metadata-driven filtering via ItemHandler:GetItemData & ItemData.ItemConfigs
                res_meta = self._run_edition_scenario(
                    ed,
                    r"""
                    local spd = const_pb.EnumItemOpType.Speedup
                    local tgt = const_pb.EnumItemSpeedupTarget
                    _SIM.itemConfigs[35] = { OpType = spd, Target = tgt.All }
                    _SIM.itemConfigs[58] = { OpType = spd, Target = tgt.All }
                    _SIM.itemConfigs[62] = { OpType = spd, Target = tgt.Building }
                    _SIM.itemConfigs[66] = { OpType = spd, Target = tgt.Building }
                    _SIM.itemConfigs[72] = { OpType = spd, Target = tgt.Training }
                    _SIM.itemConfigs[76] = { OpType = spd, Target = tgt.Training }
                    _SIM.itemConfigs[82] = { OpType = spd, Target = tgt.Technique }
                    _SIM.itemConfigs[86] = { OpType = spd, Target = tgt.Technique }
                    _SIM.itemConfigs[92] = { OpType = spd, Target = tgt.Healing }
                    _SIM.itemConfigs[96] = { OpType = spd, Target = tgt.Healing }

                    StageData.StageStatus = 1
                    StageData.UpdateTime = math.floor(_SIM.nowMs / 1000) + 3600
                    StageData.StageGoods = {
                        [2] = {
                            { Id = 201, Item = { Id = 72, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0.8 }, -- Training (excluded)
                            { Id = 202, Item = { Id = 82, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0.8 }, -- Research (excluded)
                            { Id = 203, Item = { Id = 92, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0.8 }, -- Healing (excluded)
                            { Id = 204, Item = { Id = 62, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0.5 }, -- Building (allowed)
                            { Id = 205, Item = { Id = 35, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0.4 }, -- General (allowed)
                            { Id = 206, Item = { Id = 66, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0.3 }, -- Building (allowed)
                            { Id = 207, Item = { Id = 58, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0.2 }, -- General (allowed)
                            { Id = 208, Item = { Id = 76, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0.9 }, -- Training (excluded)
                            { Id = 209, Item = { Id = 86, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0.9 }, -- Research (excluded)
                            { Id = 210, Item = { Id = 96, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0.9 }, -- Healing (excluded)
                        },
                    }
                    for i = 1, 6 do __tick(2000) end
                    __TEST_RESULT = __to_json({ reqs = _SIM.reqs })
                    """,
                )
                bought_meta = [r["id"] for r in res_meta["reqs"] if r["api"] == 2002]
                self.assertEqual(bought_meta, [204, 205, 206, 207])

                # 2. Fallback ID allowlist when ItemHandler:GetItemData and ItemData.ItemConfigs are nil
                res_fb = self._run_edition_scenario(
                    ed,
                    r"""
                    ItemHandler.GetItemData = nil
                    ItemData.ItemConfigs = nil
                    StageData.StageStatus = 1
                    StageData.UpdateTime = math.floor(_SIM.nowMs / 1000) + 3600
                    StageData.StageGoods = {
                        [2] = {
                            { Id = 301, Item = { Id = 43, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0.7 },  -- General (ITM_SPD_Day_3)
                            { Id = 302, Item = { Id = 61, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0.6 },  -- Building
                            { Id = 303, Item = { Id = 70, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0.5 },  -- Building
                            { Id = 304, Item = { Id = 57, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0.4 },  -- General
                            { Id = 305, Item = { Id = 44, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0.9 },  -- Teleport 44 (excluded!)
                            { Id = 309, Item = { Id = 33, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0.9 },  -- ITM_RSS_Gem_9 (excluded from SPD!)
                            { Id = 306, Item = { Id = 71, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0.9 },  -- Training (excluded)
                            { Id = 307, Item = { Id = 81, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0.9 },  -- Research (excluded)
                            { Id = 308, Item = { Id = 91, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0.9 },  -- Healing (excluded)
                        },
                    }
                    for i = 1, 6 do __tick(2000) end
                    __TEST_RESULT = __to_json({ reqs = _SIM.reqs })
                    """,
                )
                bought_fb = [r["id"] for r in res_fb["reqs"] if r["api"] == 2002]
                self.assertEqual(bought_fb, [301, 302, 303, 304])

    def test_r3_regression_exceldata_speedup_id_43_allowed_and_33_excluded_in_fallback(self):
        # Verified directly against game exceldata.bin (items_items, global & vn):
        #   ID 33 = ITM_RSS_Gem_9 (OpType=1, Target=5, OpValue=10000) -> NOT a speedup
        #   ID 43 = ITM_SPD_Day_3 (OpType=3, Target=1, OpValue=2592000) -> 30-day General Speedup
        #   ID 44 = ITM_TELEPORT_1 (OpType=6, Target=1) -> Teleport (NOT a speedup)
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                self._set_flag(True)
                self._write_cfg(
                    buy_rss=1,
                    buy_gem=0,
                    free_refresh=0,
                    cats={1: (0, 0), 2: (1, 0), 3: (0, 0), 4: (0, 0)},
                )
                res_fb = self._run_edition_scenario(
                    ed,
                    r"""
                    ItemHandler.GetItemData = nil
                    ItemData.ItemConfigs = nil
                    StageData.StageStatus = 1
                    StageData.UpdateTime = math.floor(_SIM.nowMs / 1000) + 3600
                    StageData.StageGoods = {
                        [2] = {
                            { Id = 401, Item = { Id = 43, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0.5 }, -- ITM_SPD_Day_3 (30d General Speedup -> MUST buy)
                            { Id = 402, Item = { Id = 33, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0.8 }, -- ITM_RSS_Gem_9 (10K Gem pack, NOT speedup -> MUST NOT buy as speedup)
                            { Id = 403, Item = { Id = 44, Cnt = 1 }, Limit = 1, Price = 1000, ResType = const_pb.Food, Discount = 0.9 }, -- ITM_TELEPORT_1 (NOT speedup -> MUST NOT buy)
                        },
                    }
                    for i = 1, 4 do __tick(2000) end
                    __TEST_RESULT = __to_json({ reqs = _SIM.reqs })
                    """,
                )
                bought_fb = [r["id"] for r in res_fb["reqs"] if r["api"] == 2002]
                self.assertEqual(bought_fb, [401])


if __name__ == "__main__":
    unittest.main()
