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
BUNDLE_ZIP = os.path.join(APP_ROOT, "tools", "patch_bundle", "ls_patch_bundle.zip")

if BUILD_DIR not in sys.path:
    sys.path.insert(0, BUILD_DIR)

from lua_patches import core_codec  # noqa: E402

LUA_GLOBALSINDEX = -10002

BOOT_MODULES = [
    "GraphicSetting.ls",
    "AudioMgr.ls",
    "EffectMgr.ls",
    "GameLoadingMgr.ls",
    "StartLoadingBar.ls",
    "GR_GameStates.ls",
    "UIObjectVideoPlayPanel.ls",
    "TutorialMgr.ls",
    "GameRoot.ls",
]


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
    raw = dll.lua_tolstring(L, -1, None)
    return raw.decode("utf-8", errors="replace") if raw else "<unknown lua error>"


def _exec_lua_code(dll, L, code_str, name="@test.lua"):
    b = code_str.encode("utf-8")
    rc = dll.luaL_loadbuffer(L, b, len(b), name.encode("utf-8"))
    if rc != 0:
        raise AssertionError(f"luaL_loadbuffer failed ({rc}) for {name}: {_lua_err(dll, L)}")
    rc = dll.lua_pcall(L, 0, 1, 0)
    if rc != 0:
        raise AssertionError(f"lua_pcall failed ({rc}) for {name}: {_lua_err(dll, L)}")
    raw = dll.lua_tolstring(L, -1, None)
    return raw.decode("utf-8", errors="replace") if raw else None


def _build_prelude_lua(cache_dir):
    cache_lua = cache_dir.replace("\\", "/")
    if not cache_lua.endswith("/"):
        cache_lua += "/"
    return f"""
local function escStr(s)
    s = tostring(s)
    s = s:gsub('\\\\', '\\\\\\\\'):gsub('"', '\\\\"'):gsub('\\n', '\\\\n'):gsub('\\r', '\\\\r'):gsub('\\t', '\\\\t')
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
            local parts = {{}}
            for i = 1, maxI do parts[i] = __to_json(v[i]) end
            return "[" .. table.concat(parts, ",") .. "]"
        else
            local parts = {{}}
            for k, val in pairs(v) do
                parts[#parts + 1] = escStr(k) .. ":" .. __to_json(val)
            end
            return "{{" .. table.concat(parts, ",") .. "}}"
        end
    end
    return "null"
end

_G.__gem_spend_calls = 0
_G.__hls_play_calls = 0
_G.__shader_warmer_load_calls = 0
_G.__shader_variant_step_calls = 0
_G.__quality_change_calls = {{}}
_G.__video_close_reasons = {{}}
_G.__saved_tables = {{}}
_G.__splash_video_active = true
_G.__sys_time_ms = 1000
_G.__server_time_ms = 1000
_G.__my_city = nil

local autoMt
autoMt = {{
    __index = function(t, k)
        local v = setmetatable({{}}, autoMt)
        rawset(t, k, v)
        return v
    end,
    __call = function()
        return setmetatable({{}}, autoMt)
    end,
}}

_G.GameRoot_Platform = "WIN10"
_G.GameRoot_PlatformWIN10 = true
_G.GameRoot_PlatformAND = false
_G.GameRoot_PlatformIOS = false
_G.GameRoot_PlatformHMOS = false
_G.GameRoot_PlatformWebGL = false
_G.GameRoot_Channel = "lilith"
_G.GameRoot_ServerRegion = "global"
_G.GameRoot_LgChannel = "lilith"
_G.GameRoot_SdkType = "lilith"
_G.GameRoot_IsEditor = false
_G.eng_GetAppVersionByPlatform = "1.0.0.0"
_G.GameRoot_GetAppVerCode = function() return 10000 end
_G.GameRoot_IsMainLand = function() return false end
_G.GameRoot_UseLimPC = true
_G.DebugConfig = {{}}
_G.FinalConfig = {{}}

_G.require = function(m)
    if m == "GameLoadingMgrStep.ls" and _G.__run_glms then
        return _G.__run_glms()
    end
    return {{}}
end
_G.dofile = function(m) return {{}} end

_G.eng = setmetatable({{
    GetPlatform = function() return "WIN10" end,
    GetCachePath = function() return "{cache_lua}" end,
    GetSavePath = function() return "{cache_lua}" end,
    GetDebugConfigValue = function() return "false" end,
    SetDebugConfigValue = function() end,
    LoadTable = function(name)
        return _G.__saved_tables[name] or {{}}
    end,
    SaveTable = function(name, tbl)
        _G.__saved_tables[name] = tbl
    end,
    getSysTime = function() return _G.__sys_time_ms end,
    GetDeviceLanguage = function() return "en" end,
    GetAppVersion = function() return "1.0.0.0" end,
    GetAppVersionByPlatform = function() return "1.0.0.0" end,
    rawLoadGameText = function() return "{{}}" end,
    EventLog = function() end,
    require = _G.require,
    json = {{
        decode = function() return {{}} end,
        DecodeJson = function() return {{}} end,
        encode = function() return "{{}}" end,
        EncodeJson = function() return "{{}}" end,
    }},
}}, {{
    __index = function() return function() return "" end end,
}})

_G.Utils = {{
    FileExists = function(self, p)
        local path = (type(self) == "string") and self or p
        if type(path) ~= "string" then return false end
        local f = io.open(path, "rb")
        if f then f:close(); return true end
        return false
    end,
}}

_G.Slua = {{
    IsNull = function(x) return x == nil end,
    iter = function(arr)
        local i = 0
        return function()
            i = i + 1
            return arr and arr[i] or nil
        end
    end,
}}

_G.__splash_go = {{
    SetActive = function(self, active)
        _G.__splash_video_active = active
    end,
}}
_G.__splash_go.gameObject = _G.__splash_go

_G.UnityEngine = setmetatable({{
    Screen = {{
        width = 1280,
        height = 720,
        fullScreen = false,
        SetResolution = function() end,
    }},
    SystemInfo = {{
        graphicsDeviceName = "TestGPU",
    }},
    QualitySettings = {{
        vSyncCount = 1,
        antiAliasing = 4,
        pixelLightCount = 4,
        softParticles = true,
        shadowDistance = 150,
        realtimeReflectionProbes = true,
        lodBias = 2.0,
        particleRaycastBudget = 256,
        anisotropicFiltering = 2,
        skinWeights = 4,
        softVegetation = true,
        billboardsFaceCameraPosition = true,
    }},
    AudioListener = {{
        volume = 1,
        pause = false,
    }},
    Application = {{
        targetFrameRate = 10,
        runInBackground = false,
        isFocused = false,
    }},
    GameObject = {{
        Find = function(name)
            if name == "Canvas2/txt_BG/SplashVideo" then
                return _G.__splash_go
            end
            return setmetatable({{}}, autoMt)
        end,
    }},
    Object = {{
        FindObjectsOfType = function() return {{}} end,
    }},
    Behaviour = {{}},
}}, {{
    __index = function(t, k)
        local sub = setmetatable({{}}, {{ __index = function() return function() end end }})
        rawset(t, k, sub)
        return sub
    end,
}})

_G.HLSVideoPlayer = {{
    Play = function(...)
        _G.__hls_play_calls = _G.__hls_play_calls + 1
    end,
}}

_G.ResourceMgr = {{
    _inst = setmetatable({{
        m_instatiate_number_per_frame = 20,
        LoadShaderWarmer = function()
            _G.__shader_warmer_load_calls = _G.__shader_warmer_load_calls + 1
        end,
        WarmupNextStartupShaderVariant = function()
            _G.__shader_variant_step_calls = _G.__shader_variant_step_calls + 1
        end,
    }}, {{
        __index = function() return function() return nil end end,
    }}),
    GetInstance = function() return _G.ResourceMgr._inst end,
}}

_G.Common = setmetatable({{
    GetSetting = function() return 0 end,
    GetLocalLanguage = function() return "en" end,
    GetAppVer = function() return "1.0.0.0" end,
    SetQualitySettingShadowMode = function() end,
    SetVsync = function() end,
    SetMSAA = function() end,
}}, {{
    __index = function() return function() return 0 end end,
}})

_G.GameTimer = {{
    ServerTime = function() return _G.__server_time_ms end,
}}

_G.GameSettingHandler = {{
    ChangeQuality = function(q)
        table.insert(_G.__quality_change_calls, q)
        return true
    end,
}}

_G.CityBuildHandler = {{
    GetMyCity = function() return _G.__my_city end,
    GetMyCityLevel = function() return _G.__my_city and _G.__my_city.level or 0 end,
}}

local function gemSink()
    _G.__gem_spend_calls = _G.__gem_spend_calls + 1
end
_G.ShopHandler = {{ BuyItemByGem = gemSink, BuyVipByGem = gemSink, Purchase = gemSink }}
_G.ItemHandler = {{ UseGemToBuyAndUse = gemSink, BuyAndUse = gemSink }}
_G.SpeedupHandler = {{ BuySpeedupWithGem = gemSink, UseGemFinish = gemSink }}
_G.NetMessageMgr = setmetatable({{
    SendShopBuy = gemSink,
    SendGemSpeedup = gemSink,
}}, {{
    __index = function(t, k)
        if type(k) == "string" and (string.find(k, "Gem") or string.find(k, "Buy") or string.find(k, "Shop")) then
            return gemSink
        end
        return function() end
    end,
}})

_G.__ui_objs = {{
    VideoPlayPanel = {{
        IsOpen = function() return false end,
        GetName = function() return "VideoPlayPanel" end,
    }},
}}
_G.UIObjectManager = {{
    HasUIObject = function(self, name) return _G.__ui_objs[name] ~= nil end,
    GetUIObject = function(self, name) return _G.__ui_objs[name] end,
}}
_G.UIHelper = {{
    CloseUI = function(self, name)
        local o = _G.__ui_objs[name]
        if o then o._closed = true end
    end,
}}

local stubNames = {{
    "UIObject", "EventDispatcher", "LoginMgr", "LoginRecorder", "HttpTracking",
    "StartHelper", "ScenarioMgr", "ScenarioData", "VipHandler", "TrainingHandler",
    "TechniqueHandler", "StageHandler", "ScenarioHandler", "HeroHandler",
    "PopupDisconnect", "StateManager", "LimPCHelper", "LimPCHelperLua",
    "UICommon", "LLHSDKUtils", "SDKParkData", "LGFteMgr", "LGFteRuntime",
    "SubGameSLG2Handler", "FixedWrap", "ConfigFile",
    "CSAudioMgr", "UserHandler", "ResBankHandler", "AdaptivePerformance",
    "VfxScalable", "CommonWrap", "SimpleModeSetting", "EventSystem",
    "TutorialFightMgr", "Class", "Handler", "BaseState", "ExtHttp", "extHttp",
    "NEPHelper", "NEPHandler", "ConfigSetting", "FileDownloadManager",
    "OptionalDLCManager", "ObjectPoolMgr", "PCGraphicHelper", "SDKInterface",
    "Sentry", "TrackSocket", "WebglHandler", "WorldCamera", "NotifyTray",
    "NetDiagnosticTools", "NetDiagnosticUIHelper", "LightingManager",
    "LightingMgr", "NewBgmMgr", "BgmConfigMgr", "LimHelperLua",
    "VideoPlayerUGUI", "Unity3dUtils", "UIEventTrigger", "GraphicSettingMgr",
    "GameStatesBlackboard", "StartUrlContent", "StartUrlReturnContent",
    "StartUrlReturnContent_Others", "StartUrlReturnContent_innernet",
    "api_module", "const_pb", "message_pb", "DLC_FILE_VERSION",
    "CloseServerNotifyMgr", "CommonMsgBox", "LG", "LGIMHelper", "EventHandler",
    "GameVideoHandler", "HSVCAdjustmentParams", "HTTPRequest", "ResBankHandler",
    "Canvas", "UICamera", "MainCamera", "CSWorldCamera", "GameSettingData",
    "GameDatas", "MultiLayerSFXMgr", "ParticleCustomTimeScale", "TimelineMgr",
    "MapViewLevel", "MapViewLevelMgr", "SandTableMgr", "SandTableLevelMgr",
    "DungeonMgr", "DungeonType", "CityManager", "WorldMgr", "WorldMapHandler",
    "FogMgr", "ScoutHandler", "CityBuildRssHandler", "MapDataHandler",
    "MapDataManager", "MapPopupMgr", "MapUIMgr", "QuestData", "QuestHandler",
    "QuestGuiderHandler", "UserData", "ItemData", "BuffData", "BuffHandler",
    "EquipHandler", "SkinHandler", "AllianceData", "AllianceHandler",
    "HealingHandler", "RallyHandler", "ChatHandler", "MailHandler",
    "ShortcutKeyMgr", "SecondPwdHandler", "UnlockFunctionModule", "SquareHelper",
    "AniCurve", "FTEReflowVillageTeam", "BattlePassData", "BattlePassHandler",
    "CrossServerData", "CrossServerHandler", "CrossServerMgr",
    "AccountServerRoleData", "AccountServerRoleHandler", "DInGame",
    "HudShowType", "StoryDialogType", "StoryStyleType", "EGraphicSwitch",
    "GameCommonDatasHandler", "SwitchCharacterDuringLoadingHandler",
    "StartLoadingBar", "GameLoadingMgr", "GameRoot",
    "WelcomebackData", "WelcomebackHandler", "ChapterQuestData",
    "ChapterQuestHandler", "RadarTaskData", "RadarTaskHandler",
    "InvasionKingdomData", "InvasionKingdomHandler", "KvkPreviewData",
    "KvkPreviewHandler", "Battle5V5Data", "Battle5V5Handler",
    "SubGameMgr", "SubGameDeerHunterHandler", "SubGameplayHandler",
    "RushServerHandler", "RushServerBuildingShowSystem", "KingdomGroupMgr",
    "TeamDungeonMgr", "RaidBossMgr", "RaidHandler", "TavernHandler",
    "ImmigrateHandler", "NewsPaperHandler", "MuseumHandler",
    "TempleHandler", "StrategicMapHandler", "SocialLinkHandler",
    "BulletScreenDataHandler", "ContentReviewHandler", "GrandPrixHandler",
    "EvolutionHandler", "ExaminationHandler", "ExaminationV2Handler",
    "ReadyCheckHandler", "RecruitPlazaHandler", "ReputationHandler",
    "RewardHandler", "SpiritHuntHandler", "TitleAppointHandler",
    "TopKVKHandler", "KVKDuelOfS20Handler", "KvkSeasonReviewHandler",
    "KVHandler", "LostLandHandler", "AvatarHandler", "AlertHandler",
    "AllianceBuildHandler", "AllianceShopHandler", "ArmyGroupHandler",
    "AsBattleFieldCustomHandler", "AsBattleFieldHandler",
    "AsBattleFieldLeagueHandler", "AsBattleFieldMgr",
    "AsBattleFieldSilverHandler", "AsyncAllianceBattleMgr",
    "BigDreamHandler", "BigDreamMgr", "BookmarkHandler",
    "CarriageHandler", "CityBuildUIMenu", "FormationDispatchHandler",
    "FormationVisitHeroHandler", "GVGLeagueInvitationHandler",
    "HeroFormationHandler", "IAPHandler", "LilithChatSDKHandler",
    "LimDelayTaskQueue", "PlayerInfoHandler", "SpineAni",
    "UIObjectCommanderAssistPage", "UIObjectPediaChooseCivilizedPage",
    "UIObjectPediaMainPage", "UIObjectStrategicViewProvinceTittle",
    "UIObjectAllUISelectCivilization_cn", "WebTaskMgr",
    "BugReport", "BugCenter", "CommonGameNotify", "EventDownLoadManager",
}}
for _, nm in ipairs(stubNames) do
    _G[nm] = setmetatable({{}}, autoMt)
end
_G.TutorialData = {{
    TargetTypeEnum = setmetatable({{}}, autoMt),
    TutorialTypeEnum = setmetatable({{}}, autoMt),
}}
_G.kVFXQuality = {{ Low = 0, Mid = 1, High = 2 }}
_G.eng_GetBundleIdentifer = "com.lilithgame.roc.gp"
_G.GameRoot_FastWin32 = false
_G.IsCloneBundle = function() return false end
_G.IsOverseaVersion = function() return true end
_G.GetAppID = function() return "1234567890" end
_G.GetPackageName = function() return "com.lilithgame.roc.gp" end
_G.CallForCheckPermission = function() return true end
_G.CallForCheckHasAgreePrivacy = function() return true end
_G.CallForGetPermission = function() return true end
_G.CallForRestartGame = function() end
_G.CheckAndDoAndroidBackKey = function() return false end
_G.CheckIsSkipDLC_infotxt = function() return false end
_G.CleanSkipDlc_Saved = function() end
_G.InitTextZipFile = function() end
_G.LoadSplashMusicVolume = function() return 0 end
_G.SaveSplashMusicVolume = function() end
_G.Resume_CheckGateUrl_Start = function() end
_G.SaveCustomerSaveInfo = function() end
_G.sprint = function() end
_G.printError = function() end
_G.StartHelper.ErrorType = {{ RESTART = 1, RESTART_REPORT = 2, RESTART_DOWNLOADRES = 3 }}
_G.StartHelper.GetText = function() return "" end
_G.Common.GetPlatform = function() return "WIN10" end
_G.Common.GetScreenSize = function() return 1280, 720 end
_G.Common.GetDebugConfigValue = function() return "false" end
_G.Common.SetDebugConfigValue = function() end
"""


class BootOptimizationLuaTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if not os.path.isfile(BUNDLE_ZIP):
            raise RuntimeError(f"Missing bundle: {BUNDLE_ZIP}")
        cls.tmp_dir = tempfile.mkdtemp(prefix="zigp_boot_lua_test_")
        with zipfile.ZipFile(BUNDLE_ZIP, "r") as zf:
            cls.bundle_names = zf.namelist()
            cls.manifest = json.loads(zf.read("_manifest.json").decode("utf-8"))
        cls.dlls = {
            ed: _bind_engine_dll(core_codec.get_edition_paths(ed)["engine_dll"])
            for ed in ("global", "vn")
        }

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.tmp_dir, ignore_errors=True)

    def _boot_vm_for_edition(self, edition, fps_cap="12", autotut=True):
        cache_dir = os.path.join(self.tmp_dir, f"cache_{edition}_{id(self)}")
        os.makedirs(cache_dir, exist_ok=True)
        with open(os.path.join(cache_dir, "fps_cap.txt"), "w", encoding="ascii") as f:
            f.write(str(fps_cap))
        if autotut:
            with open(os.path.join(cache_dir, "autotut.on"), "w", encoding="ascii") as f:
                f.write("1")

        dll = self.dlls[edition]
        L = dll.luaL_newstate()
        dll.luaL_openlibs(L)
        with zipfile.ZipFile(BUNDLE_ZIP, "r") as zf:
            glms_dec = core_codec.crypt_ls(
                zf.read(f"{edition}/GameLoadingMgrStep.ls"),
                "GameLoadingMgrStep.ls",
                encrypt=False,
            )
            rc = dll.luaL_loadbuffer(L, glms_dec, len(glms_dec), b"GameLoadingMgrStep.ls")
            self.assertEqual(rc, 0, f"{edition}/GameLoadingMgrStep.ls load failed")
            dll.lua_setfield(L, LUA_GLOBALSINDEX, b"__run_glms")

            _exec_lua_code(dll, L, _build_prelude_lua(cache_dir), "@prelude.lua")

            for mod in BOOT_MODULES:
                dec = core_codec.crypt_ls(zf.read(f"{edition}/{mod}"), mod, encrypt=False)
                rc = dll.luaL_loadbuffer(L, dec, len(dec), mod.encode("ascii"))
                self.assertEqual(rc, 0, f"{edition}/{mod} luaL_loadbuffer failed: {_lua_err(dll, L)}")
                rc = dll.lua_pcall(L, 0, 0, 0)
                self.assertEqual(rc, 0, f"{edition}/{mod} lua_pcall failed: {_lua_err(dll, L)}")

            # GameRoot.ls initializes eng.GetCachePath; point it back to our isolated temp cache_dir
            cache_lua = cache_dir.replace("\\", "/")
            if not cache_lua.endswith("/"):
                cache_lua += "/"
            _exec_lua_code(
                dll,
                L,
                f'eng.GetCachePath = function() return "{cache_lua}" end; eng.GetSavePath = eng.GetCachePath',
                "@restore_cache_path.lua",
            )
        return dll, L, cache_dir

    def test_01_bundle_structure_and_no_flat_ls(self):
        self.assertIn("_manifest.json", self.bundle_names)
        self.assertEqual(self.manifest.get("bundle_version"), 2)

        flat_ls = [n for n in self.bundle_names if "/" not in n and n.lower().endswith(".ls")]
        self.assertEqual(flat_ls, [], f"Forbidden flat top-level .ls files found: {flat_ls}")

        editions = self.manifest.get("editions", {})
        self.assertIn("global", editions)
        self.assertIn("vn", editions)

        for ed in ("global", "vn"):
            ed_ls = [n for n in self.bundle_names if n.startswith(f"{ed}/") and n.endswith(".ls")]
            self.assertEqual(len(ed_ls), 29, f"Expected 29 {ed}/*.ls modules, got {len(ed_ls)}")
            self.assertEqual(len(editions[ed].get("modules", {})), 29)
            self.assertIn(f"{ed}/AllianceBuildHandler.ls", ed_ls)
            self.assertIn(f"{ed}/UIDataWorldMapMgr.ls", ed_ls)
            self.assertIn(f"{ed}/UIObjectAllUITroopsManage.ls", ed_ls)
            self.assertTrue(editions[ed].get("source_md5s"))

    def test_02_all_modules_loadbuffer_both_editions(self):
        with zipfile.ZipFile(BUNDLE_ZIP, "r") as zf:
            for ed in ("global", "vn"):
                dll = self.dlls[ed]
                L = dll.luaL_newstate()
                try:
                    ed_entries = sorted(
                        n for n in self.bundle_names if n.startswith(f"{ed}/") and n.endswith(".ls")
                    )
                    self.assertEqual(len(ed_entries), 29)
                    for arc_name in ed_entries:
                        mod_name = os.path.basename(arc_name)
                        dec = core_codec.crypt_ls(zf.read(arc_name), mod_name, encrypt=False)
                        rc = dll.luaL_loadbuffer(L, dec, len(dec), arc_name.encode("ascii"))
                        self.assertEqual(
                            rc, 0, f"{arc_name} failed luaL_loadbuffer (rc={rc}): {_lua_err(dll, L)}"
                        )
                finally:
                    dll.lua_close(L)

    def test_03_boot_optimizations_runtime_both_editions(self):
        for ed in ("global", "vn"):
            with self.subTest(edition=ed):
                dll, L, _ = self._boot_vm_for_edition(ed, fps_cap="12", autotut=True)
                try:
                    raw = _exec_lua_code(
                        dll,
                        L,
                        r"""
                        local res = {}
                        -- 1. Earliest boot profile from GR_InitGate / GraphicSetting / AudioMgr / GameRoot
                        res.init_fps = UnityEngine.Application.targetFrameRate
                        res.init_vsync = UnityEngine.QualitySettings.vSyncCount
                        res.init_aa = UnityEngine.QualitySettings.antiAliasing
                        res.init_lights = UnityEngine.QualitySettings.pixelLightCount
                        res.init_shadow = UnityEngine.QualitySettings.shadowDistance
                        res.init_vol = UnityEngine.AudioListener.volume
                        res.init_pause = UnityEngine.AudioListener.pause
                        res.init_inst = GameLoadingMgr.m_instatiate_number_per_frame

                        -- UpdateInstatiateNumber mid-load must preserve 9999
                        GameLoadingMgr.isLogicLoadingPhaseEnd = false
                        GraphicSetting:UpdateInstatiateNumber()
                        res.mid_load_inst = GameLoadingMgr.m_instatiate_number_per_frame

                        -- 2. StartLoadingBar PlaySplashVideo (StateDoingLoad -> 60 FPS) + ShowTapToStart (StateTapToStart -> fps_cap 12)
                        StartLoadingBar.isPlayingVideo = true
                        StartLoadingBar.splashvideo_moveout = true
                        local resetCount, animEndCount = 0, 0
                        StartLoadingBar.ResetTipsAndButton = function() resetCount = resetCount + 1 end
                        StartLoadingBar.OnAnimationEnd = function() animEndCount = animEndCount + 1 end
                        GR_GameStates.m_curState = GR_GameStates.StateDoingLoad
                        StartLoadingBar:PlaySplashVideo()
                        res.after_splash_active = _G.__splash_video_active
                        res.after_splash_playing = StartLoadingBar.isPlayingVideo
                        res.after_splash_finish = (_G.__saved_tables["PlaySplashVideo"] and _G.__saved_tables["PlaySplashVideo"].PlayFinish) or false
                        res.after_splash_hls = _G.__hls_play_calls
                        res.fps_after_splash_during_load = UnityEngine.Application.targetFrameRate

                        GR_GameStates.m_curState = GR_GameStates.StateTapToStart
                        StartLoadingBar:ShowTapToStart()
                        res.tap_reset_calls = resetCount
                        res.tap_anim_end_calls = animEndCount
                        res.fps_during_load_tap = UnityEngine.Application.targetFrameRate

                        -- PlaySplashMusic must remain muted/no-op
                        _G.PlaySplashMusic()
                        res.splash_bgm_playing = _G.g_splashBgmIsPlaying

                        -- 3. SHADER_WARMUP immediate skip without LoadShaderWarmer/WarmupNextStartupShaderVariant
                        GR_GameStates.m_curState = GR_GameStates.StateDoingLoad
                        UnityEngine.Application.targetFrameRate = 12
                        GameLoadingMgr.isLogicLoadingPhaseEnd = false
                        GameLoadingMgr.Step_Done[GameLoadingMgr.Step.SHADER_WARMUP] = false
                        local stepStart = GameLoadingMgr.fun_FocusInStep and GameLoadingMgr.fun_FocusInStep[GameLoadingMgr.Step.SHADER_WARMUP]
                        local stepUpd = GameLoadingMgr.fun_UpdateStep and GameLoadingMgr.fun_UpdateStep[GameLoadingMgr.Step.SHADER_WARMUP]
                        if stepStart then stepStart(GameLoadingMgr) end
                        res.sw_done_after_start = GameLoadingMgr.Step_Done[GameLoadingMgr.Step.SHADER_WARMUP] == true
                        res.fps_after_step_start = UnityEngine.Application.targetFrameRate
                        GameLoadingMgr.Step_Done[GameLoadingMgr.Step.SHADER_WARMUP] = false
                        local updRet = stepUpd and stepUpd(GameLoadingMgr)
                        res.sw_done = GameLoadingMgr.Step_Done[GameLoadingMgr.Step.SHADER_WARMUP] == true
                        res.sw_upd_finished = (updRet == false)
                        res.sw_load_calls = _G.__shader_warmer_load_calls
                        res.sw_variant_calls = _G.__shader_variant_step_calls

                        -- 4. TutorialMgr:Update during loading keeps 60 FPS (not 12 FPS, not 0)
                        GR_GameStates.m_curState = GR_GameStates.StateDoingLoad
                        UnityEngine.Application.targetFrameRate = 10
                        _G.__server_time_ms = 2000
                        TutorialMgr:Update(0.033)
                        res.fps_boot_loading = UnityEngine.Application.targetFrameRate
                        res.vsync_boot_loading = UnityEngine.QualitySettings.vSyncCount

                        -- 5. Post-city entry: GetMyCity() succeeds -> applies fps_cap (12 / bg 5) + VeryLow quality
                        GameLoadingMgr.isLogicLoadingPhaseEnd = true
                        _G.__my_city = { level = 4 }
                        UnityEngine.Application.isFocused = false
                        _G.__server_time_ms = 3000
                        TutorialMgr:Update(0.033)
                        res.fps_post_city = UnityEngine.Application.targetFrameRate

                        -- 6. UIObjectVideoPlayPanel auto-close (post-loading) invokes onCloseReason exactly once across Launch + OnInit
                        local panel = _G.__ui_objs.VideoPlayPanel
                        panel:Launch("intro.mp4", nil, nil, nil, nil, nil, nil, {
                            onCloseReason = function(reason)
                                table.insert(_G.__video_close_reasons, tostring(reason))
                            end
                        })
                        if panel.OnInit then panel:OnInit() end
                        res.video_closed = panel._closed == true
                        res.video_reason = _G.__video_close_reasons[1] or ""
                        res.video_close_count = #_G.__video_close_reasons
                        for stepI = 1, 20 do
                            _G.__server_time_ms = 3000 + stepI * 500
                            TutorialMgr:Update(0.033)
                        end
                        res.quality_calls = #_G.__quality_change_calls
                        res.quality_val = _G.__quality_change_calls[1]
                        res.post_aa = UnityEngine.QualitySettings.antiAliasing
                        res.post_lights = UnityEngine.QualitySettings.pixelLightCount
                        res.post_shadow = UnityEngine.QualitySettings.shadowDistance
                        res.post_vol = UnityEngine.AudioListener.volume
                        res.post_pause = UnityEngine.AudioListener.pause

                        -- 7. Manual/idle gate check (BUG-2.1: 1st & 2nd StateWaitingSDK entries apply fps_cap >= 2s)
                        _G.StartUrlReturnContent = _G.StartUrlReturnContent or setmetatable({}, { __index = function() return function() end end })
                        GameLoadingMgr.isLogicLoadingPhaseEnd = false
                        _G.__my_city = nil
                        local origT = os.time
                        local fakeTime = 100
                        os.time = function() return fakeTime end
                        UnityEngine.Application.targetFrameRate = 60
                        GR_GameStates.StateWaitingSDK.waitingtime = 100
                        if GR_GameStates.StateWaitingSDK.OnFocusGain then
                            pcall(GR_GameStates.StateWaitingSDK.OnFocusGain, GR_GameStates.StateWaitingSDK, GR_GameStates.StateDoingLoad)
                        end
                        fakeTime = 105
                        if GR_GameStates.StateWaitingSDK.OnUpdate then
                            pcall(GR_GameStates.StateWaitingSDK.OnUpdate, GR_GameStates.StateWaitingSDK, 0.033)
                        end
                        res.fps_idle_sdk_gate = UnityEngine.Application.targetFrameRate

                        -- BUG-2.2: Leaving throttled StateWaitingSDK -> StateDoLoadDLCFile / InitLoading restores 60 FPS
                        if GR_GameStates.StateWaitingSDK.OnFocusLost then
                            pcall(GR_GameStates.StateWaitingSDK.OnFocusLost, GR_GameStates.StateWaitingSDK, GR_GameStates.StateDoLoadDLCFile)
                        end
                        res.fps_after_sdk_lost = UnityEngine.Application.targetFrameRate

                        UnityEngine.Application.targetFrameRate = 12
                        if GR_GameStates.StateDoLoadDLCFile and GR_GameStates.StateDoLoadDLCFile.OnFocusGain then
                            pcall(GR_GameStates.StateDoLoadDLCFile.OnFocusGain, GR_GameStates.StateDoLoadDLCFile, GR_GameStates.StateWaitingSDK)
                        end
                        res.fps_after_dlc_gain = UnityEngine.Application.targetFrameRate

                        UnityEngine.Application.targetFrameRate = 12
                        if GameLoadingMgr.InitLoading then
                            pcall(GameLoadingMgr.InitLoading, GameLoadingMgr)
                        end
                        res.fps_after_init_loading = UnityEngine.Application.targetFrameRate

                        -- BUG-2.1 2nd entry to StateWaitingSDK re-applies fps_cap (12) after targetFrameRate=60
                        fakeTime = 200
                        GR_GameStates.StateWaitingSDK.waitingtime = 200
                        if GR_GameStates.StateWaitingSDK.OnFocusGain then
                            pcall(GR_GameStates.StateWaitingSDK.OnFocusGain, GR_GameStates.StateWaitingSDK, GR_GameStates.StateDoLoadDLCFile)
                        end
                        fakeTime = 205
                        if GR_GameStates.StateWaitingSDK.OnUpdate then
                            pcall(GR_GameStates.StateWaitingSDK.OnUpdate, GR_GameStates.StateWaitingSDK, 0.033)
                        end
                        res.fps_idle_sdk_second_entry = UnityEngine.Application.targetFrameRate
                        os.time = origT

                        res.gem_spend_calls = _G.__gem_spend_calls
                        return __to_json(res)
                        """,
                        f"@verify_{ed}.lua",
                    )
                    data = json.loads(raw)

                    self.assertEqual(data["init_fps"], 60)
                    self.assertEqual(data["init_vsync"], 0)
                    self.assertEqual(data["init_aa"], 0)
                    self.assertEqual(data["init_lights"], 0)
                    self.assertEqual(data["init_shadow"], 0)
                    self.assertEqual(data["init_vol"], 0)
                    self.assertTrue(data["init_pause"])
                    self.assertEqual(data["init_inst"], 9999)
                    self.assertEqual(data["mid_load_inst"], 9999)

                    self.assertFalse(data["after_splash_active"])
                    self.assertFalse(data["after_splash_playing"])
                    self.assertTrue(data["after_splash_finish"])
                    self.assertEqual(data["after_splash_hls"], 0)
                    self.assertEqual(data["fps_after_splash_during_load"], 60)
                    self.assertGreaterEqual(data["tap_reset_calls"], 2)
                    self.assertGreaterEqual(data["tap_anim_end_calls"], 1)
                    self.assertEqual(data["fps_during_load_tap"], 12)
                    self.assertFalse(data["splash_bgm_playing"])

                    self.assertTrue(data["sw_done_after_start"])
                    self.assertEqual(data["fps_after_step_start"], 60)
                    self.assertTrue(data["sw_done"])
                    self.assertTrue(data["sw_upd_finished"])
                    self.assertEqual(data["sw_load_calls"], 0)
                    self.assertEqual(data["sw_variant_calls"], 0)

                    self.assertEqual(data["fps_boot_loading"], 60)
                    self.assertEqual(data["vsync_boot_loading"], 0)

                    self.assertTrue(data["video_closed"])
                    self.assertEqual(data["video_reason"], "completed")
                    self.assertEqual(data["video_close_count"], 1)

                    self.assertLessEqual(data["fps_post_city"], 12)
                    self.assertGreaterEqual(data["fps_post_city"], 4)
                    self.assertGreaterEqual(data["quality_calls"], 1)
                    self.assertEqual(data["quality_val"], 0)
                    self.assertEqual(data["post_aa"], 0)
                    self.assertEqual(data["post_lights"], 0)
                    self.assertEqual(data["post_shadow"], 0)
                    self.assertEqual(data["post_vol"], 0)
                    self.assertTrue(data["post_pause"])

                    self.assertEqual(data["fps_idle_sdk_gate"], 12)
                    self.assertEqual(data["fps_after_sdk_lost"], 60)
                    self.assertEqual(data["fps_after_dlc_gain"], 60)
                    self.assertEqual(data["fps_after_init_loading"], 60)
                    self.assertEqual(data["fps_idle_sdk_second_entry"], 12)
                    self.assertEqual(data["gem_spend_calls"], 0)
                finally:
                    dll.lua_close(L)

    def test_04_simulated_frame_step_boot_benchmark_both_editions(self):
        # Baseline (unpatched behavior): 10 FPS boot cap, 120 shader variants @ 1/frame,
        # 1000ms splash video fadeout, 20 prefabs/frame instantiate rate for 600 prefabs, 45 logic frames.
        for ed in ("global", "vn"):
            with self.subTest(edition=ed):
                dll, L, _ = self._boot_vm_for_edition(ed, fps_cap="10", autotut=True)
                try:
                    raw = _exec_lua_code(
                        dll,
                        L,
                        r"""
                        local function simUnpatchedBootMs()
                            local splashMs = 1000
                            local baseFps = 10
                            local warmupFrames = 120
                            local instFrames = math.ceil(600 / 20)
                            local logicFrames = 45
                            local totalFrames = warmupFrames + instFrames + logicFrames
                            local frameMs = 1000.0 / baseFps
                            return totalFrames, splashMs + (totalFrames * frameMs)
                        end

                        local function simPatchedBootMs()
                            GameLoadingMgr.isLogicLoadingPhaseEnd = false
                            _G.__my_city = nil
                            GR_GameStates.m_curState = GR_GameStates.StateDoingLoad

                            -- Splash skip (1 call -> 0ms video delay)
                            StartLoadingBar.ResetTipsAndButton = StartLoadingBar.ResetTipsAndButton or function() end
                            StartLoadingBar.OnAnimationEnd = function() end
                            StartLoadingBar:PlaySplashVideo()
                            StartLoadingBar:ShowTapToStart()
                            local splashMs = _G.__hls_play_calls > 0 and 1000 or 0

                            -- Shader warmup skip
                            local warmupFrames = 0
                            GameLoadingMgr.Step_Done[GameLoadingMgr.Step.SHADER_WARMUP] = false
                            local stepStart = GameLoadingMgr.fun_FocusInStep and GameLoadingMgr.fun_FocusInStep[GameLoadingMgr.Step.SHADER_WARMUP]
                            local stepUpd = GameLoadingMgr.fun_UpdateStep and GameLoadingMgr.fun_UpdateStep[GameLoadingMgr.Step.SHADER_WARMUP]
                            if stepStart then stepStart(GameLoadingMgr) end
                            while warmupFrames < 200 and not GameLoadingMgr.Step_Done[GameLoadingMgr.Step.SHADER_WARMUP] do
                                warmupFrames = warmupFrames + 1
                                if stepUpd and (stepUpd(GameLoadingMgr) == false) then break end
                            end

                            -- Prefab instantiation at active m_instatiate_number_per_frame
                            GraphicSetting:UpdateInstatiateNumber()
                            local instRate = math.max(1, tonumber(GameLoadingMgr.m_instatiate_number_per_frame) or 20)
                            local instFrames = math.ceil(600 / instRate)

                            -- 45 logic frames at active TutorialMgr:Update targetFrameRate
                            local logicFrames = 45
                            _G.__server_time_ms = 2000
                            TutorialMgr:Update(0.016)
                            local activeFps = math.max(1, tonumber(UnityEngine.Application.targetFrameRate) or 10)
                            local totalFrames = warmupFrames + instFrames + logicFrames
                            local totalMs = splashMs + (totalFrames * (1000.0 / activeFps))
                            return totalFrames, totalMs, activeFps, instRate
                        end

                        local uFrames, uMs = simUnpatchedBootMs()
                        local pFrames, pMs, pFps, pInst = simPatchedBootMs()
                        return __to_json({
                            unpatched_frames = uFrames,
                            unpatched_ms = uMs,
                            patched_frames = pFrames,
                            patched_ms = pMs,
                            patched_fps = pFps,
                            patched_inst_rate = pInst,
                            gem_spend_calls = _G.__gem_spend_calls,
                        })
                        """,
                        f"@bench_{ed}.lua",
                    )
                    b = json.loads(raw)
                    self.assertEqual(b["patched_fps"], 60)
                    self.assertEqual(b["patched_inst_rate"], 9999)
                    self.assertLess(b["patched_frames"], b["unpatched_frames"] * 0.3)
                    self.assertLess(b["patched_ms"], 1500.0, f"{ed} Lua boot exceeded budget: {b}")
                    self.assertGreater(b["unpatched_ms"], 15000.0)
                    self.assertLess(b["patched_ms"], b["unpatched_ms"] * 0.1)
                    self.assertEqual(b["gem_spend_calls"], 0)
                finally:
                    dll.lua_close(L)


if __name__ == "__main__":
    unittest.main()
