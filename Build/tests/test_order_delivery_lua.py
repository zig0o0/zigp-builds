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
if BUILD_DIR not in sys.path:
    sys.path.insert(0, BUILD_DIR)

from lua_patches import (  # noqa: E402
    core_codec,
    p03_city_and_troops,
    p08_account_and_city_ops,
    p10_order_delivery,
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
            raw_ch = zf.read("CarriageHandler.ls")
            raw_cbr = zf.read("CityBuildRssHandler.ls")
            raw_th = zf.read("TrainingHandler.ls")
            raw_cbh = zf.read("CityBuildHandler.ls")

        patched_ch = p10_order_delivery.build_order_delivery_patch(raw_ch)
        patched_cbr, _, _ = p03_city_and_troops.build_city_and_troops_patches(
            raw_cbr, raw_th, raw_cbh
        )
        patched_cbr = p08_account_and_city_ops.build_account_and_city_ops_patches(patched_cbr)

        dec_ch = core_codec.crypt_ls(patched_ch, "CarriageHandler.ls", encrypt=False)
        dec_cbr = core_codec.crypt_ls(patched_cbr, "CityBuildRssHandler.ls", encrypt=False)

        dll = _bind_engine_dll(engine_dll)
        L = dll.luaL_newstate()
        try:
            rc_ch = dll.luaL_loadbuffer(L, dec_ch, len(dec_ch), b"CarriageHandler.ls")
            assert rc_ch == 0, f"[{ed}] CarriageHandler.ls loadbuffer failed: {_lua_err(dll, L)}"
            rc_cbr = dll.luaL_loadbuffer(L, dec_cbr, len(dec_cbr), b"CityBuildRssHandler.ls")
            assert rc_cbr == 0, f"[{ed}] CityBuildRssHandler.ls loadbuffer failed: {_lua_err(dll, L)}"
        finally:
            dll.lua_close(L)

        _COMPILED_MODULES[ed] = {
            "dll": dll,
            "ch_dec": dec_ch,
            "cbr_dec": dec_cbr,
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
UnityEngine = { Vector2 = function(x, y) return { x = x, y = y } end }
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
UIHelper = setmetatable({}, autoMt)
Slua = setmetatable({}, autoMt)
TutorialMgr = { IsInFTE = function() return false end }
PopupDisconnect = setmetatable({}, autoMt)
TrainingHandler = setmetatable({}, autoMt)
HeroHandler = setmetatable({}, autoMt)
VipHandler = setmetatable({}, autoMt)
TechniqueHandler = setmetatable({}, autoMt)
ScenarioHandler = setmetatable({}, autoMt)
AccountServerRoleHandler = setmetatable({}, autoMt)
AccountServerRoleData = { RolesList = {} }
SDKInterface = { userInfo = { appUid = 888001 } }

const_pb = {
    Food = 1,
    Wood = 2,
    Stone = 3,
    Coin = 4,
    Gem = 5,
    Denar = 5,
    Emblem = 6,
    Crystal = 7,
    SkinMallCoin = 8,
    IronOre = 9,
    Market = 15,
    Storage = 16,
    Building = 1,
}

error_pb = {
    OK = 1,
    FAIL = 1001,
    GsMarketLevelLimit = 2345,
}

api_module = {
    ApiDispatchCarriageReq = 3001,
    ApiDispatchCarriageAck = 3002,
    ApiCarriageTaxRateReq = 3003,
    ApiCarriageTaxRateAck = 3004,
}

_SIM = {
    cacheDir = "__CACHE_DIR__",
    nowMs = 1000000,
    playerId = 100003,
    serverId = 3134,
    allianceId = 7001,
    marketLv = 25,
    storageLv = 25,
    marketConfigs = {
        [25] = { Capacity = 5000000, Tax = 0.08 },
    },
    transferBuff = 0.0,
    isTransLimitByStorage = true,
    storageProtect = { [1] = 1000000, [2] = 1000000, [3] = 1000000, [4] = 1000000 },
    isTransAndSnatchLimit = false,
    transportLimit = 100000000,
    resStateByPid = {},
    repAvailable = false,
    repBan = false,
    repCapPenalty = false,
    myTroopsNum = 0,
    carriageNum = 0,
    troopLimit = 5,
    userRss = { [1] = 50000000, [2] = 50000000, [3] = 50000000, [4] = 50000000 },
    members = { [44556677] = { id = 44556677, grade = 1 } },
    memberCnt = 10,
    memberReqCalls = 0,
    cities = {},
    srvOffsetX = 120,
    srvOffsetY = 240,
    viewCalls = {},
    legacyViewCalls = {},
    taxRateCalls = 0,
    resStateCalls = 0,
    dispatchMode = "ok", -- "ok", "ok_zero", "err", "err_mkt_limit", "deferred", "send_fail"
    errCode = 1001,
    dispatches = {},
    deferredCbs = {},
    showErrorCalls = 0,
    inFlightDispatch = false,
    fileExistsCalls = {},
    logs = {},
    useUpdateViewParams = true,
}

GameLoadingMgr = { isLogicLoadingPhaseEnd = true }
GameTimer = {
    ServerTime = function() return _SIM.nowMs end,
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
        local f = io.open(p, "rb")
        if f then f:close(); return true end
        return false
    end,
    IsLostLandServer = function(self, srv) return false end,
}

UserHandler = {
    GetPlayerId = function(self) return _SIM.playerId end,
    GetServerId = function(self) return _SIM.serverId end,
    GetAllianceId = function(self) return _SIM.allianceId end,
}

AllianceHandler = {
    GetMemberCnt = function(self) return _SIM.memberCnt end,
    GetMemberInfo = function(self, pid)
        if _SIM.allianceId <= 0 then return nil end
        return _SIM.members[pid]
    end,
    RequestMemberInfo = function(self)
        _SIM.memberReqCalls = _SIM.memberReqCalls + 1
    end,
}

BuffData = { Transfer_Rss_Buff = 5501 }
BuffHandler = {
    GetBuffValueById = function(self, bid)
        if bid == BuffData.Transfer_Rss_Buff then return _SIM.transferBuff end
        return 0
    end,
}

ReputationHandler = {
    IsFeatureAvailable = function(self) return _SIM.repAvailable == true end,
    HasTransportBanPenalty = function(self) return _SIM.repBan == true end,
    HasTransportCapPenalty = function(self) return _SIM.repCapPenalty == true end,
}

CityBuildFunction = {
    GetBuildFunctionDatas = function(self, btype)
        if btype == const_pb.Market then return _SIM.marketConfigs end
        return {}
    end,
    IsTransLimitByStorage = function(self) return _SIM.isTransLimitByStorage == true end,
    GetStorageProtectRes = function(self, lv) return _SIM.storageProtect end,
    IsTransAndSnatchLimit = function(self) return _SIM.isTransAndSnatchLimit == true end,
}

CityBuildHandler = {
    GetMyCity = function(self)
        return {
            GetBuildingObjMaxLv = function(cSelf, btype)
                if btype == const_pb.Market then
                    if _SIM.marketLv <= 0 then return nil end
                    return { lv = _SIM.marketLv }
                elseif btype == const_pb.Storage then
                    return { lv = _SIM.storageLv }
                end
                return nil
            end,
            GetBuildingObj = function(cSelf, bid) return nil end,
        }
    end,
}

CityBuildRssHandler = {
    GetUserRss = function(self, rt) return _SIM.userRss[rt] or 0 end,
}

KingdomGroupMgr = {
    LocalToServerPos = function(self, lx, ly)
        return tonumber(lx) + _SIM.srvOffsetX, tonumber(ly) + _SIM.srvOffsetY, _SIM.serverId
    end,
    ServerToLocalPosByServerId = function(self, sx, sy, srv)
        return tonumber(sx) - _SIM.srvOffsetX, tonumber(sy) - _SIM.srvOffsetY
    end,
}

WorldMapHandler = {
    GetAllCityIdList = function(self)
        local ids = {}
        for cid, _ in pairs(_SIM.cities) do
            ids[#ids + 1] = cid
        end
        return ids
    end,
    GetChar = function(self, cid) return _SIM.cities[cid] end,
    GetCarriageList = function(self) return {} end,
    GetTroopLimit = function(self) return _SIM.troopLimit end,
}

UIDataWorldMapMgr = {
    GetMyTroopsNum = function(self) return _SIM.myTroopsNum end,
    GetTroopLimit = function(self) return _SIM.troopLimit end,
}

WorldMgr = {
    updateViewReqParams = {},
    updateViewReqLastTime = 0,
    DoUpdateViewReq = function()
        _SIM.viewCalls[#_SIM.viewCalls + 1] = {
            isValid = WorldMgr.updateViewReqParams.isValid,
            posx = WorldMgr.updateViewReqParams.posx,
            posy = WorldMgr.updateViewReqParams.posy,
            viewLevel = WorldMgr.updateViewReqParams.viewLevel,
            session = WorldMgr.updateViewReqParams.session,
        }
    end,
    UpdateViewReq = function(self, lx, ly, vLv, isForce, srv)
        _SIM.legacyViewCalls[#_SIM.legacyViewCalls + 1] = {
            lx = lx, ly = ly, vLv = vLv, isForce = isForce, srv = srv,
        }
    end,
}

CarriageData = {
    BaseRate = 0.08,
    DynamicRate = 0.0,
    ResState = {},
}

NetMessageMgr = {
    HasRequest = function(self, api)
        if api == api_module.ApiDispatchCarriageReq then
            return _SIM.inFlightDispatch == true
        end
        return false
    end,
    ServerIdToSession = function(self, srv)
        return "SESS_" .. tostring(srv)
    end,
    GetStruct = function(self, api)
        if api == api_module.ApiDispatchCarriageReq then
            local items = {}
            local r = {
                PlayerId = 0,
                Res = {
                    items = items,
                    add = function(rs)
                        local it = { Type = 0, Value = 0 }
                        items[#items + 1] = it
                        return it
                    end,
                },
            }
            return r
        end
        return { _api = api }
    end,
    ShowErrorCodeMsg = function(self, code, api, content)
        _SIM.showErrorCalls = _SIM.showErrorCalls + 1
    end,
    SendRequest = function(self, api, req, cb, ackApi)
        if api ~= api_module.ApiDispatchCarriageReq then
            return true
        end
        if _SIM.dispatchMode == "send_fail" then
            return false
        end
        local items = {}
        if req and req.Res and req.Res.items then
            for _, it in ipairs(req.Res.items) do
                items[tostring(it.Type)] = it.Value
            end
        end
        local rec = {
            api = api,
            ackApi = ackApi,
            playerId = req and req.PlayerId or 0,
            items = items,
            hadCb = (type(cb) == "function"),
            cbRet = nil,
        }
        _SIM.dispatches[#_SIM.dispatches + 1] = rec
        if type(cb) == "function" then
            local simulateAck = function(isCommonAck, content)
                local ret = cb(isCommonAck, content, ackApi)
                rec.cbRet = ret
                -- Simulate NetMessageMgr:ProcessAck popup gate:
                if isCommonAck and content and content.Code ~= error_pb.OK and not ret then
                    NetMessageMgr:ShowErrorCodeMsg(content.Code, ackApi, content)
                end
                return ret
            end
            if _SIM.dispatchMode == "ok" then
                simulateAck(true, { Code = error_pb.OK })
            elseif _SIM.dispatchMode == "ok_zero" then
                simulateAck(true, { Code = 0 })
            elseif _SIM.dispatchMode == "err" then
                simulateAck(true, { Code = _SIM.errCode })
            elseif _SIM.dispatchMode == "err_mkt_limit" then
                simulateAck(true, { Code = error_pb.GsMarketLevelLimit })
            elseif _SIM.dispatchMode == "deferred" then
                _SIM.deferredCbs[#_SIM.deferredCbs + 1] = {
                    rec = rec,
                    ack = simulateAck,
                }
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


POST_CH_LUA = r"""
CarriageHandler.GetCarriageNum = function(self) return _SIM.carriageNum end
CarriageHandler.ReqTaxRate = function(self, pid) _SIM.taxRateCalls = _SIM.taxRateCalls + 1 end
CarriageHandler.ReqResState = function(self, pid) _SIM.resStateCalls = _SIM.resStateCalls + 1 end
CarriageHandler.GetResState = function(self, pid) return _SIM.resStateByPid[pid] end
CarriageHandler.GetTransportLimit = function(self, isInLT) return _SIM.transportLimit end

function __tick(stepMs)
    _SIM.nowMs = _SIM.nowMs + (stepMs or 1600)
    CarriageHandler:AutoOrderTick(_SIM.nowMs)
end
"""


class OrderDeliveryLuaTests(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.mkdtemp(prefix="zigp_ord_lua_")
        self.cache_dir = os.path.join(self.temp_dir, "save")
        os.makedirs(self.cache_dir, exist_ok=True)

    def tearDown(self):
        shutil.rmtree(self.temp_dir, ignore_errors=True)

    def _set_flag(self, enabled=True):
        p = os.path.join(self.cache_dir, "autoorder.on")
        if enabled:
            with open(p, "w", encoding="ascii") as f:
                f.write("1")
        elif os.path.exists(p):
            os.remove(p)

    def _write_cfg(
        self,
        order_id="ORD-20261216-001",
        run_token="tok_1",
        sender_pid=100003,
        target_x=716,
        target_y=1089,
        target_pid=44556677,
        target_srv=3134,
        reserve=1000000,
        food=0,
        wood=0,
        stone=0,
        gold=0,
    ):
        lines = [
            f"ORDER_ID={order_id}",
            f"RUN_TOKEN={run_token}",
            f"SENDER_PID={int(sender_pid)}",
            f"TARGET_X={int(target_x)}",
            f"TARGET_Y={int(target_y)}",
            f"TARGET_PID={int(target_pid)}",
            f"TARGET_SRV={int(target_srv)}",
            f"RESERVE={int(reserve)}",
            f"FOOD={int(food)}",
            f"WOOD={int(wood)}",
            f"STONE={int(stone)}",
            f"GOLD={int(gold)}",
        ]
        with open(os.path.join(self.cache_dir, "autoorder_cfg.txt"), "w", encoding="ascii", newline="\n") as f:
            f.write("\n".join(lines) + "\n")

    def _run_edition_scenario(self, edition, scenario_lua, load_cbr=False):
        mod = _COMPILED_MODULES[edition]
        dll = mod["dll"]
        L = dll.luaL_newstate()
        self.assertTrue(L, f"[{edition}] luaL_newstate returned null")
        try:
            dll.luaL_openlibs(L)
            _exec_lua(dll, L, _build_prelude_lua(self.cache_dir), "@prelude.lua")
            _load_compiled_ls(dll, L, mod["ch_dec"], "CarriageHandler.ls")
            _exec_lua(dll, L, POST_CH_LUA, "@post_ch.lua")
            if load_cbr:
                _load_compiled_ls(dll, L, mod["cbr_dec"], "CityBuildRssHandler.ls")
            _exec_lua(dll, L, scenario_lua, "@scenario.lua")

            dll.lua_getfield(L, LUA_GLOBALSINDEX, b"__TEST_RESULT")
            sz = ctypes.c_size_t(0)
            res_ptr = dll.lua_tolstring(L, -1, ctypes.byref(sz))
            self.assertTrue(res_ptr, f"[{edition}] __TEST_RESULT was not set")
            return json.loads(ctypes.string_at(res_ptr, sz.value).decode("utf-8"))
        finally:
            dll.lua_close(L)

    def test_01_entry_guards_and_instant_stop_gate(self):
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                # 1. Flag missing -> idle, clears _aoState
                self._set_flag(False)
                self._write_cfg(food=5000000)
                res_no_flag = self._run_edition_scenario(
                    ed,
                    r"""
                    CarriageHandler._aoState = { runKey = "stale" }
                    __tick(1000)
                    __TEST_RESULT = __to_json({
                        dispatches = _SIM.dispatches,
                        logs = _SIM.logs,
                        aoState = CarriageHandler._aoState,
                        fe = _SIM.fileExistsCalls,
                    })
                    """,
                )
                self.assertEqual(len(res_no_flag["dispatches"]), 0)
                logs_no_flag = res_no_flag["logs"] if isinstance(res_no_flag["logs"], list) else []
                self.assertEqual(logs_no_flag, [])
                self.assertIsNone(res_no_flag.get("aoState"))
                self.assertTrue(any(c["colon"] for c in res_no_flag["fe"]))
                self.assertFalse(any((not c["colon"]) for c in res_no_flag["fe"]))

                # 2. Missing cfg -> instant stop
                self._set_flag(True)
                os.remove(os.path.join(self.cache_dir, "autoorder_cfg.txt"))
                res_no_cfg = self._run_edition_scenario(
                    ed,
                    r"""
                    CarriageHandler._aoState = { runKey = "stale" }
                    __tick(1000)
                    __TEST_RESULT = __to_json({
                        dispatches = _SIM.dispatches,
                        logs = _SIM.logs,
                        aoState = CarriageHandler._aoState,
                    })
                    """,
                )
                self.assertEqual(len(res_no_cfg["dispatches"]), 0)
                logs_no_cfg = res_no_cfg["logs"] if isinstance(res_no_cfg["logs"], list) else []
                self.assertEqual(logs_no_cfg, [])
                self.assertIsNone(res_no_cfg.get("aoState"))

                # 3. Loading / role switch / FTE guards + mid-run instant stop
                self._set_flag(True)
                self._write_cfg(food=10000000)
                res_guards = self._run_edition_scenario(
                    ed,
                    r"""
                    GameLoadingMgr.isLogicLoadingPhaseEnd = false
                    __tick(1000)
                    GameLoadingMgr.isLogicLoadingPhaseEnd = true

                    _G.__rok_pending_role_switch = true
                    __tick(1000)
                    _G.__rok_pending_role_switch = false

                    TutorialMgr.IsInFTE = function() return true end
                    __tick(1000)
                    TutorialMgr.IsInFTE = function() return false end

                    local cntBeforeActive = #_SIM.dispatches
                    __tick(1000) -- dispatches 5M
                    local cntAfterOne = #_SIM.dispatches
                    local stateActive = CarriageHandler._aoState ~= nil

                    -- Delete autoorder.on mid-run -> instant stop & state cleared
                    os.remove(_SIM.cacheDir .. "autoorder.on")
                    __tick(1600)
                    __TEST_RESULT = __to_json({
                        cntBeforeActive = cntBeforeActive,
                        cntAfterOne = cntAfterOne,
                        cntFinal = #_SIM.dispatches,
                        stateActive = stateActive,
                        stateAfterStop = CarriageHandler._aoState,
                    })
                    """,
                )
                self.assertEqual(res_guards["cntBeforeActive"], 0)
                self.assertEqual(res_guards["cntAfterOne"], 1)
                self.assertEqual(res_guards["cntFinal"], 1)
                self.assertTrue(res_guards["stateActive"])
                self.assertIsNone(res_guards.get("stateAfterStop"))

    def test_02_ack_error_pb_ok_1_zero_fallback_popup_suppression_and_backoff(self):
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                self._set_flag(True)
                self._write_cfg(order_id="ORD-ACK", run_token="r1", food=12000000)
                res = self._run_edition_scenario(
                    ed,
                    r"""
                    -- 1. error_pb.OK == 1 succeeds
                    _SIM.dispatchMode = "ok"
                    __tick(1000) -- sends 5M (rem=7M)

                    -- 2. Code == 0 fallback when isCommonAck == true also succeeds
                    _SIM.dispatchMode = "ok_zero"
                    __tick(1600) -- sends 5M (rem=2M)

                    -- 3. Error ACK 1001: cbRet MUST be true, ShowErrorCodeMsg MUST be 0, sent unchanged, 5000ms backoff
                    _SIM.dispatchMode = "err"
                    _SIM.errCode = 1001
                    __tick(1600) -- fails with 1001
                    local cntAtErr = #_SIM.dispatches
                    __tick(2000) -- still in 5000ms backoff -> no dispatch
                    local cntInBackoff = #_SIM.dispatches

                    -- 4. GsMarketLevelLimit -> 15000ms backoff
                    _SIM.dispatchMode = "err_mkt_limit"
                    __tick(3500) -- past 5000ms -> dispatches & hits GsMarketLevelLimit (2345)
                    local cntAtMktErr = #_SIM.dispatches
                    __tick(10000) -- still < 15000ms -> no dispatch
                    local cntInMktBackoff = #_SIM.dispatches

                    _SIM.dispatchMode = "ok"
                    __tick(6000) -- >= 15000ms -> succeeds with final 2M!

                    __TEST_RESULT = __to_json({
                        dispatches = _SIM.dispatches,
                        showErrorCalls = _SIM.showErrorCalls,
                        cntAtErr = cntAtErr,
                        cntInBackoff = cntInBackoff,
                        cntAtMktErr = cntAtMktErr,
                        cntInMktBackoff = cntInMktBackoff,
                        logs = _SIM.logs,
                        aoState = CarriageHandler._aoState,
                    })
                    """,
                )
                self.assertEqual(res["showErrorCalls"], 0)
                self.assertTrue(all(d["cbRet"] is True for d in res["dispatches"]))
                self.assertEqual(res["cntAtErr"], res["cntInBackoff"])
                self.assertEqual(res["cntAtMktErr"], res["cntInMktBackoff"])
                self.assertEqual(len(res["dispatches"]), 5)  # ok, ok_zero, err, err_mkt, final ok
                self.assertTrue(res["aoState"]["done"])
                send_logs = [lg for lg in res["logs"] if lg["e"] == "AutoFogOrderSend"]
                self.assertEqual(len(send_logs), 3)
                self.assertEqual(send_logs[0]["p1"], "ORD-ACK|r1|1|5000000|0|0|0")
                self.assertEqual(send_logs[1]["p1"], "ORD-ACK|r1|2|5000000|0|0|0")
                self.assertEqual(send_logs[2]["p1"], "ORD-ACK|r1|3|2000000|0|0|0")
                self.assertEqual(send_logs[2]["p2"], "12000000|0|0|0")
                self.assertEqual(send_logs[2]["p3"], "100003|44556677|0|0|0|0|DONE")
                stat_logs = [lg for lg in res["logs"] if lg["e"] == "AutoFogOrderStat"]
                self.assertTrue(any(lg["p1"] == "ORD-ACK|r1|ERR_1001" and lg["p3"].endswith("|1001") for lg in stat_logs))
                self.assertTrue(any(lg["p1"] == "ORD-ACK|r1|ERR_2345" and lg["p3"].endswith("|2345") for lg in stat_logs))

    def test_03_multi_trip_capleft_storage_reserve_reputation_and_done_hold(self):
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                self._set_flag(True)
                self._write_cfg(
                    order_id="ORD-MULTI",
                    run_token="r2",
                    reserve=1000000,
                    food=3000000,
                    wood=3000000,
                    stone=2000000,
                    gold=1000000,
                )
                res = self._run_edition_scenario(
                    ed,
                    r"""
                    -- cap = floor(4,000,000 * (1 + 0.25)) = 5,000,000
                    _SIM.marketConfigs[25] = { Capacity = 4000000, Tax = 0.08 }
                    _SIM.transferBuff = 0.25
                    __tick(1000) -- Trip 1: Food 3M + Wood 2M (capLeft=0)
                    __tick(1000) -- < 1500ms spacing -> COOLDOWN, no dispatch
                    __tick(800)  -- >= 1500ms -> Trip 2: Wood 1M + Stone 2M + Gold 1M = 4M -> DONE
                    __tick(3000) -- Done hold (< 5000ms since DONE send -> throttled)
                    __tick(3000) -- Done hold (>= 5000ms -> 1st DONE AutoFogOrderStat)
                    __tick(5200) -- Done hold (>= 5000ms -> 2nd DONE AutoFogOrderStat)
                    __TEST_RESULT = __to_json({
                        dispatches = _SIM.dispatches,
                        logs = _SIM.logs,
                        aoState = CarriageHandler._aoState,
                    })
                    """,
                )
                self.assertEqual(len(res["dispatches"]), 2)
                self.assertEqual(res["dispatches"][0]["items"], {"1": 3000000, "2": 2000000})
                self.assertEqual(res["dispatches"][1]["items"], {"2": 1000000, "3": 2000000, "4": 1000000})
                done_stats = [lg for lg in res["logs"] if lg["e"] == "AutoFogOrderStat" and lg["p1"] == "ORD-MULTI|r2|DONE"]
                self.assertEqual(len(done_stats), 2)

                # Test storage protection + RESERVE floor, Reputation cap/ban, & daily receiver limit
                self._write_cfg(order_id="ORD-LIM", run_token="r3", reserve=1000000, food=5000000, wood=5000000)
                res_lim = self._run_edition_scenario(
                    ed,
                    r"""
                    _SIM.marketConfigs[25] = { Capacity = 5000000, Tax = 0.0 }
                    CarriageData.BaseRate = 0.0
                    CarriageData.DynamicRate = 0.0
                    _SIM.isTransLimitByStorage = true
                    _SIM.storageProtect = { [1] = 1500000, [2] = 500000, [3] = 500000, [4] = 500000 }
                    -- Food floor = max(1.5M, 1M) = 1.5M; Wood floor = max(0.5M, 1M) = 1M
                    _SIM.userRss = { [1] = 2000000, [2] = 1500000, [3] = 0, [4] = 0 } -- avail: F=0.5M, W=0.5M
                    _SIM.repAvailable = true
                    _SIM.repCapPenalty = true -- cap halved: 5M -> 2.5M
                    _SIM.isTransAndSnatchLimit = true
                    _SIM.transportLimit = 10000000
                    _SIM.resStateByPid[44556677] = { transportNum = 9300000 } -- daily rem = 700,000!
                    __tick(1000) -- sends min(avail=1M, cap=2.5M, daily=0.7M) -> F=500k, W=200k

                    -- Now hit daily limit (10M used)
                    _SIM.resStateByPid[44556677] = { transportNum = 10000000 }
                    __tick(1600)

                    -- Now clear daily limit, test REP_BAN
                    _SIM.isTransAndSnatchLimit = false
                    _SIM.repBan = true
                    __tick(1600)

                    -- Clear ban, drop RSS below floor -> LOW_RSS
                    _SIM.repBan = false
                    _SIM.userRss = { [1] = 1400000, [2] = 900000, [3] = 0, [4] = 0 }
                    __tick(1600)

                    __TEST_RESULT = __to_json({
                        dispatches = _SIM.dispatches,
                        logs = _SIM.logs,
                    })
                    """,
                )
                self.assertEqual(len(res_lim["dispatches"]), 1)
                self.assertEqual(res_lim["dispatches"][0]["items"], {"1": 500000, "2": 200000})
                stat_states = [lg["p1"].split("|")[2] for lg in res_lim["logs"] if lg["e"] == "AutoFogOrderStat"]
                self.assertIn("TARGET_DAILY_LIMIT", stat_states)
                self.assertIn("REP_BAN", stat_states)
                self.assertIn("LOW_RSS", stat_states)

    def test_04_run_token_reset_wrong_role_and_self_target(self):
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                self._set_flag(True)
                self._write_cfg(order_id="ORD-TOK", run_token="tokA", sender_pid=100003, food=6000000)
                res = self._run_edition_scenario(
                    ed,
                    r"""
                    -- Wrong role first
                    _SIM.playerId = 100004
                    __tick(1000)
                    __tick(2000) -- throttled 5s
                    __tick(4000) -- >= 5s -> second WRONG_ROLE
                    local cntWrong = #_SIM.dispatches

                    -- Switch to correct role -> dispatches 5M under tokA
                    _SIM.playerId = 100003
                    __tick(1000)
                    local sentTokA = CarriageHandler._aoState.sent[1]

                    -- Transition RUN_TOKEN to tokB -> resets sent/rem/seq cleanly
                    local f = io.open(_SIM.cacheDir .. "autoorder_cfg.txt", "wb")
                    f:write("ORDER_ID=ORD-TOK\nRUN_TOKEN=tokB\nSENDER_PID=100003\nTARGET_X=716\nTARGET_Y=1089\nTARGET_PID=44556677\nTARGET_SRV=3134\nRESERVE=1000000\nFOOD=0\nWOOD=2000000\nSTONE=0\nGOLD=0\n")
                    f:close()
                    __tick(1600)
                    local stAfterTokB = CarriageHandler._aoState

                    -- SELF_TARGET test with new token tokC
                    local f2 = io.open(_SIM.cacheDir .. "autoorder_cfg.txt", "wb")
                    f2:write("ORDER_ID=ORD-TOK\nRUN_TOKEN=tokC\nSENDER_PID=100003\nTARGET_X=716\nTARGET_Y=1089\nTARGET_PID=100003\nTARGET_SRV=3134\nRESERVE=1000000\nFOOD=2000000\nWOOD=0\nSTONE=0\nGOLD=0\n")
                    f2:close()
                    __tick(1600)

                    __TEST_RESULT = __to_json({
                        cntWrong = cntWrong,
                        sentTokA = sentTokA,
                        stAfterTokB = stAfterTokB,
                        dispatches = _SIM.dispatches,
                        logs = _SIM.logs,
                    })
                    """,
                )
                self.assertEqual(res["cntWrong"], 0)
                self.assertEqual(res["sentTokA"], 5000000)
                self.assertEqual(res["stAfterTokB"]["runToken"], "tokB")
                self.assertEqual(res["stAfterTokB"]["seq"], 1)
                self.assertEqual(res["stAfterTokB"]["sent"], [0, 2000000, 0, 0])
                self.assertEqual(len(res["dispatches"]), 2)
                wrong_logs = [lg for lg in res["logs"] if lg["e"] == "AutoFogOrderStat" and lg["p1"].endswith("|WRONG_ROLE")]
                self.assertEqual(len(wrong_logs), 2)
                self.assertTrue(any(lg["p1"] == "ORD-TOK|tokC|SELF_TARGET" for lg in res["logs"]))

    def test_05_preconditions_march_slots_alliance_sync_and_inflight_timeout(self):
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                self._set_flag(True)
                self._write_cfg(order_id="ORD-PRE", run_token="p1", food=4000000)
                res = self._run_edition_scenario(
                    ed,
                    r"""
                    -- 1. NO_MARKET
                    _SIM.marketLv = 0
                    __tick(1000)
                    _SIM.marketLv = 25

                    -- 2. NO_ALLIANCE
                    _SIM.allianceId = 0
                    __tick(1000)
                    _SIM.allianceId = 7001

                    -- 3. DIFF_ALLIANCE with RequestMemberInfo (30s cooldown) & brief SYNC_ALLIANCE wait
                    _SIM.members = {}
                    _SIM.memberCnt = 0
                    __tick(1000) -- calls RequestMemberInfo -> SYNC_ALLIANCE
                    __tick(1000) -- < 3000ms -> still SYNC_ALLIANCE
                    __tick(2500) -- >= 3000ms -> DIFF_ALLIANCE (memberReqCalls still 1)
                    __tick(5000) -- < 30000ms -> does not re-call RequestMemberInfo
                    local reqCntBefore30s = _SIM.memberReqCalls
                    -- Target joins alliance
                    _SIM.members[44556677] = { id = 44556677, grade = 1 }
                    _SIM.memberCnt = 5

                    -- 4. WAIT_MARCH_SLOT
                    _SIM.myTroopsNum = 4
                    _SIM.carriageNum = 1
                    _SIM.troopLimit = 5
                    __tick(1000)
                    _SIM.carriageNum = 0

                    -- 5. Deferred ACK + 8000ms timeout clears inFlight WITHOUT incrementing sent
                    _SIM.dispatchMode = "deferred"
                    __tick(1600) -- dispatches #1 (inFlight = true)
                    __tick(2000) -- IN_FLIGHT (< 8000ms)
                    local cntWhileInFlight = #_SIM.dispatches
                    local sentWhileInFlight = CarriageHandler._aoState.sent[1]
                    _SIM.dispatchMode = "ok"
                    __tick(6500) -- >= 8000ms since dispatch #1 -> clears inFlight & retries #2 -> DONE!

                    __TEST_RESULT = __to_json({
                        reqCntBefore30s = reqCntBefore30s,
                        cntWhileInFlight = cntWhileInFlight,
                        sentWhileInFlight = sentWhileInFlight,
                        taxRateCalls = _SIM.taxRateCalls,
                        resStateCalls = _SIM.resStateCalls,
                        dispatches = _SIM.dispatches,
                        logs = _SIM.logs,
                        aoState = CarriageHandler._aoState,
                    })
                    """,
                )
                self.assertEqual(res["reqCntBefore30s"], 1)
                self.assertEqual(res["cntWhileInFlight"], 1)
                self.assertEqual(res["sentWhileInFlight"], 0)
                self.assertEqual(len(res["dispatches"]), 2)
                self.assertEqual(res["aoState"]["sent"], [4000000, 0, 0, 0])
                self.assertTrue(res["aoState"]["done"])
                self.assertGreaterEqual(res["taxRateCalls"], 1)
                self.assertGreaterEqual(res["resStateCalls"], 1)
                states = [lg["p1"].split("|")[2] for lg in res["logs"] if lg["e"] == "AutoFogOrderStat"]
                for expected_st in ("NO_MARKET", "NO_ALLIANCE", "SYNC_ALLIANCE", "DIFF_ALLIANCE", "WAIT_MARCH_SLOT", "IN_FLIGHT"):
                    self.assertIn(expected_st, states)

    def test_06_coord_lookup_doview_fallback_and_target_not_found(self):
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                self._set_flag(True)
                # Case A: TARGET_PID=0, city missing initially, 6 DoUpdateViewReq attempts -> TARGET_NOT_FOUND,
                # then slow retry discovers city in GetAllCityIdList (with LocalToServerPos) & dispatches!
                # Also verify TARGET_SRV=4134 normalizes to mySrv=3134 (1000..9999 prefix fallback -> session=nil).
                self._write_cfg(
                    order_id="ORD-MAP",
                    run_token="m1",
                    target_x=716,
                    target_y=1089,
                    target_pid=0,
                    target_srv=4134,
                    food=2000000,
                )
                res_view = self._run_edition_scenario(
                    ed,
                    r"""
                    -- 6 failed attempts spaced 2500ms apart
                    for i = 1, 6 do
                        __tick(2600)
                    end
                    local callsAt6 = #_SIM.viewCalls
                    -- Add city at server coord (716*6, 1089*6) -> local (716*6 - 120, 1089*6 - 240)
                    _SIM.members[55667788] = { id = 55667788, grade = 1 }
                    _SIM.cities[9001] = {
                        playerId = 55667788,
                        name = "BuyerCity",
                        pos = { x = 716 * 6 - _SIM.srvOffsetX, y = 1089 * 6 - _SIM.srvOffsetY },
                    }
                    __tick(2600) -- scans GetAllCityIdList immediately on tick, resolves 55667788 & dispatches!

                    __TEST_RESULT = __to_json({
                        callsAt6 = callsAt6,
                        viewCalls = _SIM.viewCalls,
                        dispatches = _SIM.dispatches,
                        logs = _SIM.logs,
                    })
                    """,
                )
                self.assertEqual(res_view["callsAt6"], 6)
                self.assertEqual([v["viewLevel"] for v in res_view["viewCalls"]], [1, 2, 1, 2, 1, 2])
                self.assertEqual(res_view["viewCalls"][0]["posx"], 716 * 6)
                self.assertEqual(res_view["viewCalls"][0]["posy"], 1089 * 6)
                self.assertIsNone(res_view["viewCalls"][0].get("session"))
                self.assertTrue(any(lg["p1"] == "ORD-MAP|m1|TARGET_NOT_FOUND" for lg in res_view["logs"]))
                self.assertEqual(len(res_view["dispatches"]), 1)
                self.assertEqual(res_view["dispatches"][0]["playerId"], 55667788)

                # Case B: Legacy UpdateViewReq fallback when updateViewReqParams is absent (uses ServerToLocalPosByServerId + isForce=true)
                self._write_cfg(
                    order_id="ORD-LEG",
                    run_token="m2",
                    target_x=500,
                    target_y=600,
                    target_pid=0,
                    target_srv=3134,
                    food=1000000,
                )
                res_leg = self._run_edition_scenario(
                    ed,
                    r"""
                    WorldMgr.updateViewReqParams = nil
                    WorldMgr.DoUpdateViewReq = nil
                    __tick(2600)
                    __TEST_RESULT = __to_json({ legacyViewCalls = _SIM.legacyViewCalls })
                    """,
                )
                self.assertEqual(len(res_leg["legacyViewCalls"]), 1)
                lv = res_leg["legacyViewCalls"][0]
                self.assertEqual(lv["lx"], 500 * 6 - 120)
                self.assertEqual(lv["ly"], 600 * 6 - 240)
                self.assertEqual(lv["vLv"], 1)
                self.assertTrue(lv["isForce"])
                self.assertEqual(lv["srv"], 3134)

    def test_07_city_build_rss_handler_calls_auto_order_tick_and_respects_pause(self):
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                self._set_flag(True)
                self._write_cfg(order_id="ORD-CBR", run_token="c1", food=3000000)
                res = self._run_edition_scenario(
                    ed,
                    r"""
                    CityBuildRssHandler.GetUserRss = function(self, rt) return _SIM.userRss[rt] or 0 end
                    CityBuildRssHandler.rssCaclTimerId = 42
                    CityBuildRssHandler.rssBuildings = {}
                    CityBuildRssHandler.rssLastCaclTime = _SIM.nowMs

                    -- 1. When paused, AutoOrderTick must NOT run
                    local fPause = io.open(_SIM.cacheDir .. "pause_tasks.on", "wb")
                    fPause:write("1")
                    fPause:close()
                    _SIM.nowMs = _SIM.nowMs + 1000
                    CityBuildRssHandler.RssCaclTimerCallback(42)
                    local cntWhilePaused = #_SIM.dispatches

                    -- 2. Unpause -> RssCaclTimerCallback triggers AutoOrderTick inside 600ms sub-tick
                    os.remove(_SIM.cacheDir .. "pause_tasks.on")
                    _G.__rok_pause_poll_c = -10
                    _SIM.nowMs = _SIM.nowMs + 1000
                    CityBuildRssHandler.RssCaclTimerCallback(42)
                    local cntAfterResume = #_SIM.dispatches

                    __TEST_RESULT = __to_json({
                        cntWhilePaused = cntWhilePaused,
                        cntAfterResume = cntAfterResume,
                        dispatches = _SIM.dispatches,
                    })
                    """,
                    load_cbr=True,
                )
                self.assertEqual(res["cntWhilePaused"], 0)
                self.assertEqual(res["cntAfterResume"], 1)
                self.assertEqual(res["dispatches"][0]["items"], {"1": 3000000})

    def test_08_stale_ack_after_inflight_timeout_ignored_no_double_credit(self):
        for ed in EDITIONS:
            with self.subTest(edition=ed):
                self._set_flag(True)
                self._write_cfg(order_id="ORD-RACE", run_token="race1", food=5000000)
                res = self._run_edition_scenario(
                    ed,
                    r"""
                    _SIM.dispatchMode = "deferred"

                    -- 1. Dispatch Trip 1 (5M)
                    __tick(1000)
                    local cntAfterTrip1 = #_SIM.dispatches
                    local dseq1 = CarriageHandler._aoState.dispatchSeq

                    -- 2. Advance past 8000ms timeout -> clears inFlight & immediately dispatches Trip 2 (5M)
                    __tick(8500)
                    local cntAfterTrip2 = #_SIM.dispatches
                    local dseq2 = CarriageHandler._aoState.dispatchSeq
                    local inFlightBeforeStaleAck = CarriageHandler._aoState.inFlight

                    -- 3. Delayed Trip 1 ACK arrives (both OK and error popup gate check) while Trip 2 is inFlight
                    local staleRet = _SIM.deferredCbs[1].ack(true, { Code = error_pb.OK })
                    local inFlightAfterStaleAck = CarriageHandler._aoState.inFlight
                    local sentAfterStaleAck = {
                        CarriageHandler._aoState.sent[1],
                        CarriageHandler._aoState.sent[2],
                        CarriageHandler._aoState.sent[3],
                        CarriageHandler._aoState.sent[4],
                    }
                    local seqAfterStaleAck = CarriageHandler._aoState.seq

                    -- 4. Trip 2 ACK arrives -> credits once (+5M), marks DONE
                    local liveRet = _SIM.deferredCbs[2].ack(true, { Code = error_pb.OK })

                    __TEST_RESULT = __to_json({
                        cntAfterTrip1 = cntAfterTrip1,
                        cntAfterTrip2 = cntAfterTrip2,
                        dseq1 = dseq1,
                        dseq2 = dseq2,
                        inFlightBeforeStaleAck = inFlightBeforeStaleAck,
                        staleRet = staleRet,
                        inFlightAfterStaleAck = inFlightAfterStaleAck,
                        sentAfterStaleAck = sentAfterStaleAck,
                        seqAfterStaleAck = seqAfterStaleAck,
                        liveRet = liveRet,
                        finalState = CarriageHandler._aoState,
                        sendLogs = _SIM.logs,
                        showErrorCalls = _SIM.showErrorCalls,
                    })
                    """,
                )
                self.assertEqual(res["cntAfterTrip1"], 1)
                self.assertEqual(res["cntAfterTrip2"], 2)
                self.assertEqual(res["dseq1"], 1)
                self.assertEqual(res["dseq2"], 2)
                self.assertTrue(res["inFlightBeforeStaleAck"])
                self.assertTrue(res["staleRet"])
                self.assertTrue(res["inFlightAfterStaleAck"])
                self.assertEqual(res["sentAfterStaleAck"], [0, 0, 0, 0])
                self.assertEqual(res["seqAfterStaleAck"], 0)
                self.assertTrue(res["liveRet"])
                self.assertFalse(res["finalState"]["inFlight"])
                self.assertTrue(res["finalState"]["done"])
                self.assertEqual(res["finalState"]["seq"], 1)
                self.assertEqual(res["finalState"]["sent"], [5000000, 0, 0, 0])
                self.assertEqual(res["finalState"]["rem"], [0, 0, 0, 0])
                self.assertEqual(res["showErrorCalls"], 0)
                send_logs = [lg for lg in res["sendLogs"] if lg["e"] == "AutoFogOrderSend"]
                self.assertEqual(len(send_logs), 1)
                self.assertEqual(send_logs[0]["p1"], "ORD-RACE|race1|1|5000000|0|0|0")
                self.assertEqual(send_logs[0]["p2"], "5000000|0|0|0")


if __name__ == "__main__":
    unittest.main()
