# ==============================================================================
# PATCH GROUP 03: CITY RSS HARVEST, TROOP TRAINING & 2-BUILDER CITY HALL ENGINE
# ==============================================================================
import copy
import struct
from .core_codec import (
    crypt_ls, Reader, Writer, OPNAMES, OPCODES,
    ABC, ABx, AsBx, RK, add_const, compile_lua_proto, encode_ls
)

_CACHED_CBH_AUTO_PROTOS = None

def get_cbh_auto_protos():
    return _CACHED_CBH_AUTO_PROTOS

def build_city_and_troops_patches(raw_cbr, raw_th, raw_cbh):
    # =========================================================================
    # D. Patch CityBuildRssHandler.ls (100% Background Auto City Harvest)
    #    - Proto #24 (RssCaclTimerCallback): checks save/autoharvest.on +
    #      autoharvest_r1..r4.on (Food/Wood/Stone/Coin), scans rssBuildings for
    #      ready production (rssValue >= gatherMin), logs AutoFogReapStat, and
    #      batches CityBuildRssHandler:RssBuidlingReap(ids) silently.
    #    - Proto #3 (OnRssBuildingPeapAck): logs server-confirmed AutoFogReap.
    # =========================================================================
    cbr_dec = crypt_ls(raw_cbr, 'CityBuildRssHandler.ls', encrypt=False)
    cbr_r   = Reader(cbr_dec)
    cbr_top = cbr_r.proto()

    # 1. Patch Proto #3 (OnRssBuildingPeapAck)
    cbr_p3 = cbr_top['protos'][3]
    kp3_CityBuildRssHandler = add_const(cbr_p3, 'CityBuildRssHandler')
    kp3_lastAutoReapStr     = add_const(cbr_p3, 'lastAutoReapStr')
    kp3_GameServerLog       = add_const(cbr_p3, 'GameServerLog')
    kp3_AutoFogReap         = add_const(cbr_p3, 'AutoFogReap')
    kp3_one_str             = add_const(cbr_p3, '1')
    kp3_empty               = add_const(cbr_p3, '')

    cbr3_orig_len = len(cbr_p3['code']) # 38 ([000]..[037])
    cbr_p3['code'][30] = AsBx('JMP', 0, cbr3_orig_len - 31) # [030] -> [038]
    p3_tail = [
        ABx('GETGLOBAL', 4, kp3_CityBuildRssHandler),              # [038]
        ABC('GETTABLE', 5, 4, RK(kp3_lastAutoReapStr)),            # [039]
        ABC('TEST', 5, 0, 0),                                      # [040]
        AsBx('JMP', 0, 7),                                         # [041] -> [049] RETURN
        ABC('LOADNIL', 6, 6, 0),                                   # [042]
        ABC('SETTABLE', 4, RK(kp3_lastAutoReapStr), 6),            # [043]
        ABx('GETGLOBAL', 6, kp3_GameServerLog),                    # [044]
        ABx('LOADK', 7, kp3_AutoFogReap),                          # [045]
        ABx('LOADK', 8, kp3_one_str),                              # [046]
        ABC('MOVE', 9, 5, 0),                                      # [047]
        ABx('LOADK', 10, kp3_empty),                               # [048]
        ABC('CALL', 6, 5, 1),                                      # [049] -> wait: fix jump offset below!
        ABC('RETURN', 0, 1, 0),                                    # [050]
    ]
    p3_tail[3] = AsBx('JMP', 0, 12 - 4) # [041] -> [050] (index 12 in p3_tail)
    cbr_p3['code'].extend(p3_tail)
    cbr_p3['lines'].extend([cbr_p3['lines'][-1]] * len(p3_tail))
    cbr_p3['stack'] = max(cbr_p3['stack'], 16)
    for loc in cbr_p3['locs']:
        if loc[0] in ('isCommonAck', 'content', 'api'):
            loc[2] = len(cbr_p3['code']) - 1

    # 2. Patch Proto #24 (RssCaclTimerCallback)
    cbr_p24 = cbr_top['protos'][24]
    kp24_CityBuildRssHandler = add_const(cbr_p24, 'CityBuildRssHandler')
    kp24_autoReapTick        = add_const(cbr_p24, 'autoReapTick')
    kp24_lastAutoReapStr     = add_const(cbr_p24, 'lastAutoReapStr')
    kp24_rssBuildings        = add_const(cbr_p24, 'rssBuildings')
    kp24_GetBuildingObj      = add_const(cbr_p24, 'GetBuildingObj')
    kp24_RssBuidlingReap     = add_const(cbr_p24, 'RssBuidlingReap')
    kp24_eng                 = add_const(cbr_p24, 'eng')
    kp24_GetCachePath        = add_const(cbr_p24, 'GetCachePath')
    kp24_Utils               = add_const(cbr_p24, 'Utils')
    kp24_FileExists          = add_const(cbr_p24, 'FileExists')
    kp24_autoharvest_on      = add_const(cbr_p24, 'autoharvest.on')
    kp24_autoharvest_r1      = add_const(cbr_p24, 'autoharvest_r1.on')
    kp24_autoharvest_r2      = add_const(cbr_p24, 'autoharvest_r2.on')
    kp24_autoharvest_r3      = add_const(cbr_p24, 'autoharvest_r3.on')
    kp24_autoharvest_r4      = add_const(cbr_p24, 'autoharvest_r4.on')
    kp24_ipairs              = add_const(cbr_p24, 'ipairs')
    kp24_state               = add_const(cbr_p24, 'state')
    kp24_const_pb            = add_const(cbr_p24, 'const_pb')
    kp24_Building            = add_const(cbr_p24, 'Building')
    kp24_Food                = add_const(cbr_p24, 'Food')
    kp24_Wood                = add_const(cbr_p24, 'Wood')
    kp24_Stone               = add_const(cbr_p24, 'Stone')
    kp24_Coin                = add_const(cbr_p24, 'Coin')
    kp24_rssType             = add_const(cbr_p24, 'rssType')
    kp24_rssValue            = add_const(cbr_p24, 'rssValue')
    kp24_gatherMin           = add_const(cbr_p24, 'gatherMin')
    kp24_math                = add_const(cbr_p24, 'math')
    kp24_floor               = add_const(cbr_p24, 'floor')
    kp24_tostring            = add_const(cbr_p24, 'tostring')
    kp24_GameServerLog       = add_const(cbr_p24, 'GameServerLog')
    kp24_AutoFogReapStat     = add_const(cbr_p24, 'AutoFogReapStat')
    kp24_slash               = add_const(cbr_p24, '/')
    kp24_pipe                = add_const(cbr_p24, '|')
    kp24_empty               = add_const(cbr_p24, '')
    kp24_zero                = add_const(cbr_p24, 0.0)
    kp24_one                 = add_const(cbr_p24, 1.0)
    kp24_ten                 = add_const(cbr_p24, 10.0)
    kp24_8000                = add_const(cbr_p24, 8000.0)
    kp24_TrainingHandler     = add_const(cbr_p24, 'TrainingHandler')
    kp24_AutoTrainTick       = add_const(cbr_p24, 'AutoTrainTick')
    kp24_CityBuildHandler    = add_const(cbr_p24, 'CityBuildHandler')
    kp24_AutoBuildTick       = add_const(cbr_p24, 'AutoBuildTick')
    kp24_TutorialMgr         = add_const(cbr_p24, 'TutorialMgr')
    kp24_AutoClearStuckTut   = add_const(cbr_p24, 'AutoClearStuckTutorial')
    kp24_VipHandler          = add_const(cbr_p24, 'VipHandler')
    kp24_AutoGiftTick        = add_const(cbr_p24, 'AutoGiftTick')
    kp24_TechniqueHandler    = add_const(cbr_p24, 'TechniqueHandler')
    kp24_AutoResearchTick    = add_const(cbr_p24, 'AutoResearchTick')
    kp24_HeroHandler         = add_const(cbr_p24, 'HeroHandler')
    kp24_AutoCommanderTick   = add_const(cbr_p24, 'AutoCommanderTick')
    kp24_ScenarioHandler     = add_const(cbr_p24, 'ScenarioHandler')
    kp24_AutoRiftTick        = add_const(cbr_p24, 'AutoRiftTick')
    kp24_autoSubTick         = add_const(cbr_p24, '_autoSubTick')
    kp24_600                 = add_const(cbr_p24, 600.0)
    kp24_PollPauseTasksFlag  = add_const(cbr_p24, 'PollPauseTasksFlag')
    kp24_AutoAccountOpsTick  = add_const(cbr_p24, 'AutoAccountOpsTick')
    kp24___rok_tasks_paused  = add_const(cbr_p24, '__rok_tasks_paused')
    kp24_CarriageHandler     = add_const(cbr_p24, 'CarriageHandler')
    kp24_AutoOrderTick       = add_const(cbr_p24, 'AutoOrderTick')

    # Slice off final [040] RETURN and append Auto-Harvest block at [040]
    p24_base_code  = cbr_p24['code'][:40]
    p24_base_lines = cbr_p24['lines'][:40]
    p24_last_ln    = cbr_p24['lines'][-1]
    p24_orig_len   = len(p24_base_code) # 40

    asm_c, lbl_c, fix_c = [], {}, []
    def emit_c(ins): asm_c.append(ins)
    def jmp_c(lbl):
        fix_c.append((len(asm_c), lbl))
        asm_c.append(0)
    def mark_c(lbl): lbl_c[lbl] = p24_orig_len + len(asm_c)

    # R1 = curTime (ms), R2 = myCity
    # Master 600ms sub-tick throttle to prevent redundant Sandboxie FileExists IPC & GC pressure
    emit_c(ABC('TEST', 1, 0, 0))
    jmp_c('final_ret_c')
    emit_c(ABx('GETGLOBAL', 3, kp24_CityBuildRssHandler))
    emit_c(ABC('TEST', 3, 0, 0))
    jmp_c('final_ret_c')
    emit_c(ABC('GETTABLE', 4, 3, RK(kp24_autoSubTick)))
    emit_c(ABC('TEST', 4, 0, 0))
    jmp_c('run_subtick_c')
    emit_c(ABC('SUB', 5, 1, 4))
    emit_c(ABC('LT', 1, 5, RK(kp24_zero)))
    jmp_c('run_subtick_c')
    emit_c(ABC('LT', 1, 5, RK(kp24_600)))
    jmp_c('final_ret_c')
    mark_c('run_subtick_c')
    emit_c(ABC('SETTABLE', 3, RK(kp24_autoSubTick), 1))

    # Poll pause_tasks.on (~600ms cadence) & run manual AutoAccountOpsTick BEFORE pause gate!
    emit_c(ABC('GETTABLE', 4, 3, RK(kp24_PollPauseTasksFlag)))
    emit_c(ABC('TEST', 4, 0, 0))
    jmp_c('after_poll_pause_c')
    emit_c(ABC('SELF', 4, 3, RK(kp24_PollPauseTasksFlag)))
    emit_c(ABC('MOVE', 6, 1, 0))
    emit_c(ABC('CALL', 4, 3, 1))
    mark_c('after_poll_pause_c')

    emit_c(ABC('GETTABLE', 4, 3, RK(kp24_AutoAccountOpsTick)))
    emit_c(ABC('TEST', 4, 0, 0))
    jmp_c('after_acct_ops_c')
    emit_c(ABC('SELF', 4, 3, RK(kp24_AutoAccountOpsTick)))
    emit_c(ABC('MOVE', 6, 1, 0))
    emit_c(ABC('MOVE', 7, 2, 0))
    emit_c(ABC('CALL', 4, 4, 1))
    mark_c('after_acct_ops_c')

    # Gate all background bot ticks (AutoClearStuckTutorial, AutoHarvest, Train/Build/Gift/Research/Commander/Rift) when paused
    emit_c(ABx('GETGLOBAL', 4, kp24___rok_tasks_paused))
    emit_c(ABC('TEST', 4, 0, 1))
    jmp_c('final_ret_c')

    # First clear any stuck tutorial / forced guide / RiftScenario
    emit_c(ABx('GETGLOBAL', 3, kp24_TutorialMgr))
    emit_c(ABC('TEST', 3, 0, 0))
    jmp_c('after_autotut_c')
    emit_c(ABC('GETTABLE', 4, 3, RK(kp24_AutoClearStuckTut)))
    emit_c(ABC('TEST', 4, 0, 0))
    jmp_c('after_autotut_c')
    emit_c(ABC('SELF', 4, 3, RK(kp24_AutoClearStuckTut)))
    emit_c(ABC('CALL', 4, 2, 1))

    mark_c('after_autotut_c')
    emit_c(ABx('GETGLOBAL', 3, kp24_CityBuildRssHandler))
    emit_c(ABx('GETGLOBAL', 4, kp24_eng))
    emit_c(ABC('GETTABLE', 4, 4, RK(kp24_GetCachePath)))
    emit_c(ABC('CALL', 4, 1, 2)) # R4 = cacheDir
    emit_c(ABC('TEST', 4, 0, 0))
    jmp_c('ret_c')

    # Check master flag Utils:FileExists(cacheDir .. "autoharvest.on") EVERY 1s so turning ON responds instantly!
    emit_c(ABx('GETGLOBAL', 5, kp24_Utils))
    emit_c(ABC('SELF', 5, 5, RK(kp24_FileExists)))
    emit_c(ABC('MOVE', 7, 4, 0))
    emit_c(ABx('LOADK', 8, kp24_autoharvest_on))
    emit_c(ABC('CONCAT', 7, 7, 8))
    emit_c(ABC('CALL', 5, 3, 2))
    emit_c(ABC('TEST', 5, 0, 0))
    jmp_c('flag_off_c')

    # Master flag is ON -> check 8000ms cooldown
    emit_c(ABC('GETTABLE', 5, 3, RK(kp24_autoReapTick)))
    emit_c(ABC('TEST', 5, 0, 0))
    jmp_c('run_reap_check')
    emit_c(ABC('SUB', 6, 1, 5))
    emit_c(ABC('LT', 1, 6, RK(kp24_8000)))
    jmp_c('ret_c')

    mark_c('run_reap_check')
    emit_c(ABC('SETTABLE', 3, RK(kp24_autoReapTick), 1))

    def emit_check_res_flag(dst_reg, k_fn):
        emit_c(ABx('GETGLOBAL', dst_reg, kp24_Utils))
        emit_c(ABC('SELF', dst_reg, dst_reg, RK(kp24_FileExists)))
        emit_c(ABC('MOVE', dst_reg + 2, 4, 0))
        emit_c(ABx('LOADK', dst_reg + 3, k_fn))
        emit_c(ABC('CONCAT', dst_reg + 2, dst_reg + 2, dst_reg + 3))
        emit_c(ABC('CALL', dst_reg, 3, 2))

    # R5=allowFood, R6=allowWood, R7=allowStone, R8=allowCoin
    emit_check_res_flag(5, kp24_autoharvest_r1)
    emit_check_res_flag(6, kp24_autoharvest_r2)
    emit_check_res_flag(7, kp24_autoharvest_r3)
    emit_check_res_flag(8, kp24_autoharvest_r4)

    # R9=ids, R10=readyCnt, R11=sumFood, R12=sumWood, R13=sumStone, R14=sumCoin, R15=totalBld
    emit_c(ABC('NEWTABLE', 9, 0, 0))
    emit_c(ABx('LOADK', 10, kp24_zero))
    emit_c(ABx('LOADK', 11, kp24_zero))
    emit_c(ABx('LOADK', 12, kp24_zero))
    emit_c(ABx('LOADK', 13, kp24_zero))
    emit_c(ABx('LOADK', 14, kp24_zero))
    emit_c(ABx('LOADK', 15, kp24_zero))

    emit_c(ABx('GETGLOBAL', 16, kp24_ipairs))
    emit_c(ABC('GETTABLE', 17, 3, RK(kp24_rssBuildings)))
    emit_c(ABC('CALL', 16, 2, 4))
    jmp_c('reap_loop_cond')

    mark_c('reap_loop_body')
    # R19 = idx, R20 = bid
    emit_c(ABC('SELF', 21, 2, RK(kp24_GetBuildingObj)))
    emit_c(ABC('MOVE', 23, 20, 0))
    emit_c(ABC('CALL', 21, 3, 2)) # R21 = bobj
    emit_c(ABC('TEST', 21, 0, 0))
    jmp_c('reap_loop_cond')

    emit_c(ABC('GETTABLE', 22, 21, RK(kp24_state)))
    emit_c(ABx('GETGLOBAL', 23, kp24_const_pb))
    emit_c(ABC('GETTABLE', 24, 23, RK(kp24_Building)))
    emit_c(ABC('EQ', 1, 22, 24))
    jmp_c('reap_loop_cond')

    emit_c(ABC('ADD', 15, 15, RK(kp24_one))) # totalBld++

    emit_c(ABC('GETTABLE', 22, 21, RK(kp24_rssValue)))
    emit_c(ABC('TEST', 22, 0, 0))
    jmp_c('reap_loop_cond')
    emit_c(ABC('LT', 1, 22, RK(kp24_one)))
    jmp_c('reap_loop_cond')

    emit_c(ABC('GETTABLE', 24, 21, RK(kp24_gatherMin)))
    emit_c(ABC('TEST', 24, 0, 0))
    jmp_c('gmin_def')
    emit_c(ABC('LE', 1, 24, RK(kp24_zero)))
    jmp_c('gmin_def')
    jmp_c('chk_gmin')
    mark_c('gmin_def')
    emit_c(ABx('LOADK', 24, kp24_ten))
    mark_c('chk_gmin')
    emit_c(ABC('LT', 1, 22, 24))
    jmp_c('reap_loop_cond')

    # R25 = math.floor(R22)
    emit_c(ABx('GETGLOBAL', 25, kp24_math))
    emit_c(ABC('GETTABLE', 25, 25, RK(kp24_floor)))
    emit_c(ABC('MOVE', 26, 22, 0))
    emit_c(ABC('CALL', 25, 2, 2))
    emit_c(ABC('LT', 1, 25, RK(kp24_one)))
    jmp_c('reap_loop_cond')

    # Match rssType (R26) against Food / Wood / Stone / Coin
    emit_c(ABC('GETTABLE', 26, 21, RK(kp24_rssType)))

    emit_c(ABC('GETTABLE', 27, 23, RK(kp24_Food)))
    emit_c(ABC('EQ', 0, 26, 27))
    jmp_c('chk_wood_c')
    emit_c(ABC('TEST', 5, 0, 0))
    jmp_c('reap_loop_cond')
    emit_c(ABC('ADD', 11, 11, 25))
    jmp_c('append_bid_c')

    mark_c('chk_wood_c')
    emit_c(ABC('GETTABLE', 27, 23, RK(kp24_Wood)))
    emit_c(ABC('EQ', 0, 26, 27))
    jmp_c('chk_stone_c')
    emit_c(ABC('TEST', 6, 0, 0))
    jmp_c('reap_loop_cond')
    emit_c(ABC('ADD', 12, 12, 25))
    jmp_c('append_bid_c')

    mark_c('chk_stone_c')
    emit_c(ABC('GETTABLE', 27, 23, RK(kp24_Stone)))
    emit_c(ABC('EQ', 0, 26, 27))
    jmp_c('chk_coin_c')
    emit_c(ABC('TEST', 7, 0, 0))
    jmp_c('reap_loop_cond')
    emit_c(ABC('ADD', 13, 13, 25))
    jmp_c('append_bid_c')

    mark_c('chk_coin_c')
    emit_c(ABC('GETTABLE', 27, 23, RK(kp24_Coin)))
    emit_c(ABC('EQ', 0, 26, 27))
    jmp_c('reap_loop_cond')
    emit_c(ABC('TEST', 8, 0, 0))
    jmp_c('reap_loop_cond')
    emit_c(ABC('ADD', 14, 14, 25))

    mark_c('append_bid_c')
    emit_c(ABC('ADD', 10, 10, RK(kp24_one)))
    emit_c(ABC('SETTABLE', 9, 10, 20))

    mark_c('reap_loop_cond')
    emit_c(ABC('TFORLOOP', 16, 0, 2))
    jmp_c('reap_loop_body')

    # Build R16 = sumFood .. "|" .. sumWood .. "|" .. sumStone .. "|" .. sumCoin
    emit_c(ABx('GETGLOBAL', 16, kp24_tostring))
    emit_c(ABC('MOVE', 17, 11, 0))
    emit_c(ABC('CALL', 16, 2, 2))
    emit_c(ABx('LOADK', 17, kp24_pipe))
    emit_c(ABx('GETGLOBAL', 18, kp24_tostring))
    emit_c(ABC('MOVE', 19, 12, 0))
    emit_c(ABC('CALL', 18, 2, 2))
    emit_c(ABx('LOADK', 19, kp24_pipe))
    emit_c(ABx('GETGLOBAL', 20, kp24_tostring))
    emit_c(ABC('MOVE', 21, 13, 0))
    emit_c(ABC('CALL', 20, 2, 2))
    emit_c(ABx('LOADK', 21, kp24_pipe))
    emit_c(ABx('GETGLOBAL', 22, kp24_tostring))
    emit_c(ABC('MOVE', 23, 14, 0))
    emit_c(ABC('CALL', 22, 2, 2))
    emit_c(ABC('CONCAT', 16, 16, 22)) # R16 = "F|W|S|C"

    # Build R17 = readyCnt .. "/" .. totalBld
    emit_c(ABx('GETGLOBAL', 17, kp24_tostring))
    emit_c(ABC('MOVE', 18, 10, 0))
    emit_c(ABC('CALL', 17, 2, 2))
    emit_c(ABx('LOADK', 18, kp24_slash))
    emit_c(ABx('GETGLOBAL', 19, kp24_tostring))
    emit_c(ABC('MOVE', 20, 15, 0))
    emit_c(ABC('CALL', 19, 2, 2))
    emit_c(ABC('CONCAT', 17, 17, 19)) # R17 = "readyCnt/totalBld"

    # GameServerLog("AutoFogReapStat", R17, R16, "")
    emit_c(ABx('GETGLOBAL', 18, kp24_GameServerLog))
    emit_c(ABx('LOADK', 19, kp24_AutoFogReapStat))
    emit_c(ABC('MOVE', 20, 17, 0))
    emit_c(ABC('MOVE', 21, 16, 0))
    emit_c(ABx('LOADK', 22, kp24_empty))
    emit_c(ABC('CALL', 18, 5, 1))

    # If readyCnt <= 0 -> return
    emit_c(ABC('LE', 1, 10, RK(kp24_zero)))
    jmp_c('ret_c')

    # Save CityBuildRssHandler.lastAutoReapStr = tostring(R10) .. "|" .. R16
    emit_c(ABx('GETGLOBAL', 18, kp24_tostring))
    emit_c(ABC('MOVE', 19, 10, 0))
    emit_c(ABC('CALL', 18, 2, 2))
    emit_c(ABx('LOADK', 19, kp24_pipe))
    emit_c(ABC('MOVE', 20, 16, 0))
    emit_c(ABC('CONCAT', 18, 18, 20))
    emit_c(ABC('SETTABLE', 3, RK(kp24_lastAutoReapStr), 18))

    # Dispatch CityBuildRssHandler:RssBuidlingReap(R9)
    emit_c(ABC('SELF', 18, 3, RK(kp24_RssBuidlingReap)))
    emit_c(ABC('MOVE', 20, 9, 0))
    emit_c(ABC('CALL', 18, 3, 1))
    jmp_c('ret_c')

    mark_c('flag_off_c')
    emit_c(ABC('LOADNIL', 5, 5, 0))
    emit_c(ABC('SETTABLE', 3, RK(kp24_autoReapTick), 5))

    mark_c('ret_c')
    # Also tick 100% Background Auto-Train & Auto-Collect Troops (TrainingHandler:AutoTrainTick(curTime, myCity))
    emit_c(ABx('GETGLOBAL', 4, kp24_TrainingHandler))
    emit_c(ABC('TEST', 4, 0, 0))
    jmp_c('tick_autobuild_c')
    emit_c(ABC('GETTABLE', 5, 4, RK(kp24_AutoTrainTick)))
    emit_c(ABC('TEST', 5, 0, 0))
    jmp_c('tick_autobuild_c')
    emit_c(ABC('SELF', 5, 4, RK(kp24_AutoTrainTick)))
    emit_c(ABC('MOVE', 7, 1, 0))
    emit_c(ABC('MOVE', 8, 2, 0))
    emit_c(ABC('CALL', 5, 4, 1))

    mark_c('tick_autobuild_c')
    # Also tick 100% Background Auto-Upgrade City Hall & Prerequisites (CityBuildHandler:AutoBuildTick(curTime, myCity))
    emit_c(ABx('GETGLOBAL', 4, kp24_CityBuildHandler))
    emit_c(ABC('TEST', 4, 0, 0))
    jmp_c('tick_autogift_c')
    emit_c(ABC('GETTABLE', 5, 4, RK(kp24_AutoBuildTick)))
    emit_c(ABC('TEST', 5, 0, 0))
    jmp_c('tick_autogift_c')
    emit_c(ABC('SELF', 5, 4, RK(kp24_AutoBuildTick)))
    emit_c(ABC('MOVE', 7, 1, 0))
    emit_c(ABC('MOVE', 8, 2, 0))
    emit_c(ABC('CALL', 5, 4, 1))

    mark_c('tick_autogift_c')
    # Also tick 100% Background Auto-Claim Free Rewards (VipHandler:AutoGiftTick(curTime, myCity))
    emit_c(ABx('GETGLOBAL', 4, kp24_VipHandler))
    emit_c(ABC('TEST', 4, 0, 0))
    jmp_c('tick_autoresearch_c')
    emit_c(ABC('GETTABLE', 5, 4, RK(kp24_AutoGiftTick)))
    emit_c(ABC('TEST', 5, 0, 0))
    jmp_c('tick_autoresearch_c')
    emit_c(ABC('SELF', 5, 4, RK(kp24_AutoGiftTick)))
    emit_c(ABC('MOVE', 7, 1, 0))
    emit_c(ABC('MOVE', 8, 2, 0))
    emit_c(ABC('CALL', 5, 4, 1))

    mark_c('tick_autoresearch_c')
    # Also tick 100% Background Scheduled Research (TechniqueHandler:AutoResearchTick(curTime, myCity))
    emit_c(ABx('GETGLOBAL', 4, kp24_TechniqueHandler))
    emit_c(ABC('TEST', 4, 0, 0))
    jmp_c('tick_autocommander_c')
    emit_c(ABC('GETTABLE', 5, 4, RK(kp24_AutoResearchTick)))
    emit_c(ABC('TEST', 5, 0, 0))
    jmp_c('tick_autocommander_c')
    emit_c(ABC('SELF', 5, 4, RK(kp24_AutoResearchTick)))
    emit_c(ABC('MOVE', 7, 1, 0))
    emit_c(ABC('MOVE', 8, 2, 0))
    emit_c(ABC('CALL', 5, 4, 1))

    mark_c('tick_autocommander_c')
    # Also tick Background Commander Recruit / Upgrade / Talent Engine
    emit_c(ABx('GETGLOBAL', 4, kp24_HeroHandler))
    emit_c(ABC('TEST', 4, 0, 0))
    jmp_c('tick_autorift_c')
    emit_c(ABC('GETTABLE', 5, 4, RK(kp24_AutoCommanderTick)))
    emit_c(ABC('TEST', 5, 0, 0))
    jmp_c('tick_autorift_c')
    emit_c(ABC('SELF', 5, 4, RK(kp24_AutoCommanderTick)))
    emit_c(ABC('MOVE', 7, 1, 0))
    emit_c(ABC('MOVE', 8, 2, 0))
    emit_c(ABC('CALL', 5, 4, 1))

    mark_c('tick_autorift_c')
    # Also tick Con Duong Bao Thu (RiftScenario / CanyonLevel) Engine
    emit_c(ABx('GETGLOBAL', 4, kp24_ScenarioHandler))
    emit_c(ABC('TEST', 4, 0, 0))
    jmp_c('tick_autoorder_c')
    emit_c(ABC('GETTABLE', 5, 4, RK(kp24_AutoRiftTick)))
    emit_c(ABC('TEST', 5, 0, 0))
    jmp_c('tick_autoorder_c')
    emit_c(ABC('SELF', 5, 4, RK(kp24_AutoRiftTick)))
    emit_c(ABC('MOVE', 7, 1, 0))
    emit_c(ABC('MOVE', 8, 2, 0))
    emit_c(ABC('CALL', 5, 4, 1))

    mark_c('tick_autoorder_c')
    # Also tick 100% Background RSS Order Delivery Engine (CarriageHandler:AutoOrderTick(curTime))
    emit_c(ABx('GETGLOBAL', 4, kp24_CarriageHandler))
    emit_c(ABC('TEST', 4, 0, 0))
    jmp_c('final_ret_c')
    emit_c(ABC('GETTABLE', 5, 4, RK(kp24_AutoOrderTick)))
    emit_c(ABC('TEST', 5, 0, 0))
    jmp_c('final_ret_c')
    emit_c(ABC('SELF', 5, 4, RK(kp24_AutoOrderTick)))
    emit_c(ABC('MOVE', 7, 1, 0))
    emit_c(ABC('CALL', 5, 3, 1))

    mark_c('final_ret_c')
    emit_c(ABC('RETURN', 0, 1, 0))

    for idx_f, lbl_f in fix_c:
        target_pc = lbl_c[lbl_f]
        curr_pc = p24_orig_len + idx_f
        asm_c[idx_f] = AsBx('JMP', 0, target_pc - (curr_pc + 1))

    cbr_p24['code']  = p24_base_code + asm_c
    cbr_p24['lines'] = p24_base_lines + [p24_last_ln] * len(asm_c)
    cbr_p24['stack'] = 30
    for loc in cbr_p24['locs']:
        if loc[0] in ('id', 'curTime', 'myCity'):
            loc[2] = len(cbr_p24['code']) - 1

    patched_cbr = encode_ls(cbr_top, cbr_r.header, 'CityBuildRssHandler.ls', len(raw_cbr))

    # =========================================================================
    # E. Patch TrainingHandler.ls (100% Background Auto Train & Collect Troops)
    #    1. Proto #0.0.0 (ApiTrainingBeginAck callback): log server-confirmed
    #       AutoFogTrain ("TRAIN", "slot|unitId|tier|count", "")
    #    2. Proto #2.0 (ApiTrainingEndAck callback): remove finished status via
    #       RemoveTrainingStatus(buildingId), reset autoTrainTick for immediate
    #       re-queue, and log AutoFogTrain ("COLLECT", "slot|unitId|tier|count", "")
    #    3. New Proto #72 (TrainingHandler:AutoTrainTick(curTime, myCity)):
    #       checks save/autotrain.on + autotrain_b1..b4.on + autotrain_t1.on,
    #       collects finished troops and queues max affordable troops WITHOUT
    #       ever spending Gems (Seckill = false & lackRes == 0 verified).
    # =========================================================================
    th_dec = crypt_ls(raw_th, 'TrainingHandler.ls', encrypt=False)
    th_r   = Reader(th_dec)
    th_top = th_r.proto()

    # --- E1. Patch Proto #0.0.0 (ApiTrainingBeginAck callback) ---
    # Note: callback signature is (isCommonAck, content, api) where R2 = api (number),
    # and buildingId is already captured in upvalue #1 (upvs[1] == 'buildingId').
    th_p000 = th_top['protos'][0]['protos'][0]['protos'][0]
    kb_TrainingHandler = add_const(th_p000, 'TrainingHandler')
    kb_autoTrainBids   = add_const(th_p000, 'autoTrainBids')
    kb_GameServerLog   = add_const(th_p000, 'GameServerLog')
    kb_AutoFogTrain    = add_const(th_p000, 'AutoFogTrain')
    kb_TRAIN           = add_const(th_p000, 'TRAIN')
    kb_empty           = add_const(th_p000, '')

    p000_orig_len = len(th_p000['code']) # 48 ([000]..[047])
    # Redirect [038] (end of isCommonAck==true block, originally JMP -> [039]) to [048]
    th_p000['code'][38] = AsBx('JMP', 0, p000_orig_len - 39)
    asm_b0, lbl_b0, fix_b0 = [], {}, []
    def emit_b0(ins): asm_b0.append(ins)
    def jmp_b0(lbl):
        fix_b0.append((len(asm_b0), lbl))
        asm_b0.append(0)
    def mark_b0(lbl): lbl_b0[lbl] = p000_orig_len + len(asm_b0)

    emit_b0(ABx('GETGLOBAL', 3, kb_TrainingHandler))
    emit_b0(ABC('TEST', 3, 0, 0))
    jmp_b0('back_039')
    emit_b0(ABC('GETTABLE', 4, 3, RK(kb_autoTrainBids)))
    emit_b0(ABC('TEST', 4, 0, 0))
    jmp_b0('back_039')
    emit_b0(ABC('GETUPVAL', 5, 1, 0)) # R5 = buildingId (upvalue #1)
    emit_b0(ABC('TEST', 5, 0, 0))
    jmp_b0('back_039')
    emit_b0(ABC('GETTABLE', 6, 4, 5))
    emit_b0(ABC('TEST', 6, 0, 0))
    jmp_b0('back_039')
    emit_b0(ABC('LOADNIL', 7, 7, 0))
    emit_b0(ABC('SETTABLE', 4, 5, 7))
    emit_b0(ABx('GETGLOBAL', 7, kb_GameServerLog))
    emit_b0(ABx('LOADK', 8, kb_AutoFogTrain))
    emit_b0(ABx('LOADK', 9, kb_TRAIN))
    emit_b0(ABC('MOVE', 10, 6, 0))
    emit_b0(ABx('LOADK', 11, kb_empty))
    emit_b0(ABC('CALL', 7, 5, 1))

    mark_b0('back_039')
    lbl_b0['orig_039'] = 39
    jmp_b0('orig_039')
    emit_b0(ABC('RETURN', 0, 1, 0))

    for idx_f, lbl_f in fix_b0:
        target_pc = lbl_b0[lbl_f]
        curr_pc = p000_orig_len + idx_f
        asm_b0[idx_f] = AsBx('JMP', 0, target_pc - (curr_pc + 1))

    th_p000['code'].extend(asm_b0)
    th_p000['lines'].extend([th_p000['lines'][-1]] * len(asm_b0))
    th_p000['stack'] = max(th_p000['stack'], 16)
    for loc in th_p000['locs']:
        if loc[0] in ('isCommonAck', 'content', 'api', 'ack', 'req'):
            loc[2] = len(th_p000['code']) - 1

    # --- E2. Patch Proto #2.0 (ApiTrainingEndAck callback) ---
    # Note: callback signature is (isCommonAck, content, api) where R2 = api (number).
    # Read buildingId from TrainingHandler.lastAutoCollectBid (set before TrainingEndReq).
    th_p20 = th_top['protos'][2]['protos'][0]
    ke_TrainingHandler      = add_const(th_p20, 'TrainingHandler')
    ke_autoCollectBids      = add_const(th_p20, 'autoCollectBids')
    ke_lastAutoCollectBid   = add_const(th_p20, 'lastAutoCollectBid')
    ke_RemoveTrainingStatus = add_const(th_p20, 'RemoveTrainingStatus')
    ke_autoTrainTick        = add_const(th_p20, 'autoTrainTick')
    ke_GameServerLog        = add_const(th_p20, 'GameServerLog')
    ke_AutoFogTrain         = add_const(th_p20, 'AutoFogTrain')
    ke_COLLECT              = add_const(th_p20, 'COLLECT')
    ke_empty                = add_const(th_p20, '')

    p20_orig_len = len(th_p20['code']) # 15 ([000]..[014])
    # [005] is the ack.Code == error_pb.OK branch (originally JMP -> [006])
    th_p20['code'][5] = AsBx('JMP', 0, p20_orig_len - 6)
    asm_e0, lbl_e0, fix_e0 = [], {}, []
    def emit_e0(ins): asm_e0.append(ins)
    def jmp_e0(lbl):
        fix_e0.append((len(asm_e0), lbl))
        asm_e0.append(0)
    def mark_e0(lbl): lbl_e0[lbl] = p20_orig_len + len(asm_e0)

    emit_e0(ABx('GETGLOBAL', 3, ke_TrainingHandler))
    emit_e0(ABC('TEST', 3, 0, 0))
    jmp_e0('back_006')
    emit_e0(ABC('GETTABLE', 4, 3, RK(ke_autoCollectBids)))
    emit_e0(ABC('TEST', 4, 0, 0))
    jmp_e0('back_006')
    emit_e0(ABC('GETTABLE', 5, 3, RK(ke_lastAutoCollectBid)))
    emit_e0(ABC('TEST', 5, 0, 0))
    jmp_e0('back_006')
    emit_e0(ABC('GETTABLE', 6, 4, 5))
    emit_e0(ABC('TEST', 6, 0, 0))
    jmp_e0('back_006')
    emit_e0(ABC('LOADNIL', 7, 7, 0))
    emit_e0(ABC('SETTABLE', 4, 5, 7))
    emit_e0(ABC('SETTABLE', 3, RK(ke_lastAutoCollectBid), 7))
    emit_e0(ABC('SETTABLE', 3, RK(ke_autoTrainTick), 7)) # reset tick so newly idle barracks queues immediately!
    emit_e0(ABC('SELF', 7, 3, RK(ke_RemoveTrainingStatus)))
    emit_e0(ABC('MOVE', 9, 5, 0))
    emit_e0(ABC('CALL', 7, 3, 1))
    emit_e0(ABx('GETGLOBAL', 7, ke_GameServerLog))
    emit_e0(ABx('LOADK', 8, ke_AutoFogTrain))
    emit_e0(ABx('LOADK', 9, ke_COLLECT))
    emit_e0(ABC('MOVE', 10, 6, 0))
    emit_e0(ABx('LOADK', 11, ke_empty))
    emit_e0(ABC('CALL', 7, 5, 1))

    mark_e0('back_006')
    lbl_e0['orig_006'] = 6
    jmp_e0('orig_006')
    emit_e0(ABC('RETURN', 0, 1, 0))

    for idx_f, lbl_f in fix_e0:
        target_pc = lbl_e0[lbl_f]
        curr_pc = p20_orig_len + idx_f
        asm_e0[idx_f] = AsBx('JMP', 0, target_pc - (curr_pc + 1))

    th_p20['code'].extend(asm_e0)
    th_p20['lines'].extend([th_p20['lines'][-1]] * len(asm_e0))
    th_p20['stack'] = max(th_p20['stack'], 16)
    for loc in th_p20['locs']:
        if loc[0] in ('isCommonAck', 'content', 'api', 'ack', 'req'):
            loc[2] = len(th_p20['code']) - 1

    # --- E3. Create Proto #72: TrainingHandler:AutoTrainTick(self, curTime, myCity) ---
    p_att = {
        'src': th_top['protos'][-1]['src'],
        'line': 1184, 'last': 1260,
        'nups': 0, 'params': 3, 'vararg': 0, 'stack': 48,
        'code': [], 'consts': [], 'protos': [],
        'lines': [], 'locs': [], 'upvs': []
    }
    kt_TrainingData               = add_const(p_att, 'TrainingData')
    kt_TrainingStatusList         = add_const(p_att, 'TrainingStatusList')
    kt_TrainingAdditionTimes      = add_const(p_att, 'TrainingAdditionTimes')
    kt_TrainingAdditionAdd        = add_const(p_att, 'TrainingAdditionAdd')
    kt_eng                        = add_const(p_att, 'eng')
    kt_GetCachePath               = add_const(p_att, 'GetCachePath')
    kt_Utils                      = add_const(p_att, 'Utils')
    kt_FileExists                 = add_const(p_att, 'FileExists')
    kt_TableLen                   = add_const(p_att, 'TableLen')
    kt_autotrain_on               = add_const(p_att, 'autotrain.on')
    kt_autotrain_t1               = add_const(p_att, 'autotrain_t1.on')
    kt_autotrain_b1               = add_const(p_att, 'autotrain_b1.on')
    kt_autotrain_b2               = add_const(p_att, 'autotrain_b2.on')
    kt_autotrain_b3               = add_const(p_att, 'autotrain_b3.on')
    kt_autotrain_b4               = add_const(p_att, 'autotrain_b4.on')
    kt_autoTrainTick              = add_const(p_att, 'autoTrainTick')
    kt_autoCollectBids            = add_const(p_att, 'autoCollectBids')
    kt_lastAutoCollectBid         = add_const(p_att, 'lastAutoCollectBid')
    kt_autoTrainBids              = add_const(p_att, 'autoTrainBids')
    kt_const_pb                   = add_const(p_att, 'const_pb')
    kt_Barracks                   = add_const(p_att, 'Barracks')
    kt_ArcheryRange               = add_const(p_att, 'ArcheryRange')
    kt_Stable                     = add_const(p_att, 'Stable')
    kt_SiegeWorkshop              = add_const(p_att, 'SiegeWorkshop')
    kt_Normal                     = add_const(p_att, 'Normal')
    kt_Food                       = add_const(p_att, 'Food')
    kt_Wood                       = add_const(p_att, 'Wood')
    kt_Stone                      = add_const(p_att, 'Stone')
    kt_Coin                       = add_const(p_att, 'Coin')
    kt_GetBuildingObjByType       = add_const(p_att, 'GetBuildingObjByType')
    kt_ipairs                     = add_const(p_att, 'ipairs')
    kt_state                      = add_const(p_att, 'state')
    kt_id                         = add_const(p_att, 'id')
    kt_lv                         = add_const(p_att, 'lv')
    kt_GetTraingStatus            = add_const(p_att, 'GetTraingStatus')
    kt_CanHarvest                 = add_const(p_att, 'CanHarvest')
    kt_GetUnitData                = add_const(p_att, 'GetUnitData')
    kt_unitId                     = add_const(p_att, 'unitId')
    kt_unitCount                  = add_const(p_att, 'unitCount')
    kt_endTime                    = add_const(p_att, 'endTime')
    kt_Tier                       = add_const(p_att, 'Tier')
    kt_Id                         = add_const(p_att, 'Id')
    kt_GetTrainingInfos           = add_const(p_att, 'GetTrainingInfos')
    kt_locked                     = add_const(p_att, 'locked')
    kt_data                       = add_const(p_att, 'data')
    kt_GetMaxAvaliableTrainingData= add_const(p_att, 'GetMaxAvaliableTrainingData')
    kt_GetTraingingLimitData      = add_const(p_att, 'GetTraingingLimitData')
    kt_TrainLimit                 = add_const(p_att, 'TrainLimit')
    kt_BuffHandler                = add_const(p_att, 'BuffHandler')
    kt_GetBuffTrainCnt            = add_const(p_att, 'GetBuffTrainCnt')
    kt_GetTrainingCost            = add_const(p_att, 'GetTrainingCost')
    kt_lackRes                    = add_const(p_att, 'lackRes')
    kt_CityBuildRssHandler        = add_const(p_att, 'CityBuildRssHandler')
    kt_GetUserRss                 = add_const(p_att, 'GetUserRss')
    kt_NetMessageMgr              = add_const(p_att, 'NetMessageMgr')
    kt_HasRequest                 = add_const(p_att, 'HasRequest')
    kt_api_module                 = add_const(p_att, 'api_module')
    kt_ApiTrainingEndReq          = add_const(p_att, 'ApiTrainingEndReq')
    kt_ApiTrainingBeginReq        = add_const(p_att, 'ApiTrainingBeginReq')
    kt_TrainingEndReq             = add_const(p_att, 'TrainingEndReq')
    kt_TrainingBeginReq           = add_const(p_att, 'TrainingBeginReq')
    kt_math                       = add_const(p_att, 'math')
    kt_floor                      = add_const(p_att, 'floor')
    kt_max                        = add_const(p_att, 'max')
    kt_tostring                   = add_const(p_att, 'tostring')
    kt_GameServerLog              = add_const(p_att, 'GameServerLog')
    kt_AutoFogTrainStat           = add_const(p_att, 'AutoFogTrainStat')
    kt_empty                      = add_const(p_att, '')
    kt_slash                      = add_const(p_att, '/')
    kt_pipe                       = add_const(p_att, '|')
    kt_colon                      = add_const(p_att, ':')
    kt_colonT                     = add_const(p_att, ':T')
    kt_x                          = add_const(p_att, 'x')
    kt_off_seg                    = add_const(p_att, ':OFF:0')
    kt_norss_seg                  = add_const(p_att, ':NORSS:0')
    kt_queue_seg                  = add_const(p_att, ':QUEUE:')
    kt_idle_seg                   = add_const(p_att, ':IDLE:')
    kt_zero                       = add_const(p_att, 0.0)
    kt_one                        = add_const(p_att, 1.0)
    kt_two                        = add_const(p_att, 2.0)
    kt_three                      = add_const(p_att, 3.0)
    kt_four                       = add_const(p_att, 4.0)
    kt_1000                       = add_const(p_att, 1000.0)
    kt_6500                       = add_const(p_att, 6500.0)
    kt_8000                       = add_const(p_att, 8000.0)

    asm_t, lbl_t, fix_t, for_fix_t = [], {}, [], []
    def emit_t(ins): asm_t.append(ins)
    def jmp_t(lbl):
        fix_t.append((len(asm_t), lbl))
        asm_t.append(0)
    def for_t(opn, reg, lbl):
        for_fix_t.append((len(asm_t), opn, reg, lbl))
        asm_t.append(0)
    def mark_t(lbl): lbl_t[lbl] = len(asm_t)

    def emit_append_detail_r35():
        # Appends R35 onto R11 (detailStr) with '|' separator if R11 ~= ''
        skip_lbl = f'ad_set_{len(asm_t)}'
        done_lbl = f'ad_done_{len(asm_t)}'
        emit_t(ABC('EQ', 1, 11, RK(kt_empty)))
        jmp_t(skip_lbl)
        emit_t(ABC('MOVE', 33, 11, 0))
        emit_t(ABx('LOADK', 34, kt_pipe))
        emit_t(ABC('MOVE', 35, 35, 0))
        emit_t(ABC('CONCAT', 11, 33, 35))
        jmp_t(done_lbl)
        mark_t(skip_lbl)
        emit_t(ABC('MOVE', 11, 35, 0))
        mark_t(done_lbl)

    # Guard: myCity (R2) and TrainingData.TrainingStatusList must exist
    emit_t(ABC('TEST', 2, 0, 0))
    jmp_t('ret_t')
    emit_t(ABx('GETGLOBAL', 3, kt_TrainingData))
    emit_t(ABC('TEST', 3, 0, 0))
    jmp_t('ret_t')
    emit_t(ABC('GETTABLE', 4, 3, RK(kt_TrainingStatusList)))
    emit_t(ABC('TEST', 4, 0, 0))
    jmp_t('ret_t')

    # R3 = eng.GetCachePath()
    emit_t(ABx('GETGLOBAL', 3, kt_eng))
    emit_t(ABC('GETTABLE', 3, 3, RK(kt_GetCachePath)))
    emit_t(ABC('CALL', 3, 1, 2))
    emit_t(ABC('TEST', 3, 0, 0))
    jmp_t('ret_t')

    # Check master flag: Utils:FileExists(R3 .. "autotrain.on")
    emit_t(ABx('GETGLOBAL', 4, kt_Utils))
    emit_t(ABC('SELF', 4, 4, RK(kt_FileExists)))
    emit_t(ABC('MOVE', 6, 3, 0))
    emit_t(ABx('LOADK', 7, kt_autotrain_on))
    emit_t(ABC('CONCAT', 6, 6, 7))
    emit_t(ABC('CALL', 4, 3, 2))
    emit_t(ABC('TEST', 4, 0, 0))
    jmp_t('master_off_t')

    # Check cooldown: self.autoTrainTick
    emit_t(ABC('GETTABLE', 4, 0, RK(kt_autoTrainTick)))
    emit_t(ABC('TEST', 4, 0, 0))
    jmp_t('run_train_scan')
    emit_t(ABC('SUB', 5, 1, 4))
    emit_t(ABC('LT', 1, 5, RK(kt_zero)))
    jmp_t('run_train_scan')
    emit_t(ABC('LT', 1, 5, RK(kt_8000)))
    jmp_t('ret_t')

    mark_t('run_train_scan')
    # R4 = preferT1 = Utils:FileExists(R3 .. "autotrain_t1.on")
    emit_t(ABx('GETGLOBAL', 4, kt_Utils))
    emit_t(ABC('SELF', 4, 4, RK(kt_FileExists)))
    emit_t(ABC('MOVE', 6, 3, 0))
    emit_t(ABx('LOADK', 7, kt_autotrain_t1))
    emit_t(ABC('CONCAT', 6, 6, 7))
    emit_t(ABC('CALL', 4, 3, 2))

    # Initialize counters:
    # R5=totalBld, R6=activeCnt, R7=readyCollectCnt, R8=idlePendingCnt, R9=noRssCnt, R10=dispatched, R11=detailStr
    emit_t(ABx('LOADK', 5, kt_zero))
    emit_t(ABx('LOADK', 6, kt_zero))
    emit_t(ABx('LOADK', 7, kt_zero))
    emit_t(ABx('LOADK', 8, kt_zero))
    emit_t(ABx('LOADK', 9, kt_zero))
    emit_t(ABC('LOADBOOL', 10, 0, 0))
    emit_t(ABx('LOADK', 11, kt_empty))

    # Numeric loop slot = 1..4 (R12..R15, R15 = slot)
    emit_t(ABx('LOADK', 12, kt_one))
    emit_t(ABx('LOADK', 13, kt_four))
    emit_t(ABx('LOADK', 14, kt_one))
    for_t('FORPREP', 12, 'slot_forloop')

    mark_t('slot_body')
    # Map slot (R15) -> R16=bType, R17=flagFileName
    emit_t(ABx('GETGLOBAL', 18, kt_const_pb))
    emit_t(ABC('EQ', 0, 15, RK(kt_one)))
    jmp_t('chk_slot_2')
    emit_t(ABC('GETTABLE', 16, 18, RK(kt_Barracks)))
    emit_t(ABx('LOADK', 17, kt_autotrain_b1))
    jmp_t('got_slot_cfg')

    mark_t('chk_slot_2')
    emit_t(ABC('EQ', 0, 15, RK(kt_two)))
    jmp_t('chk_slot_3')
    emit_t(ABC('GETTABLE', 16, 18, RK(kt_ArcheryRange)))
    emit_t(ABx('LOADK', 17, kt_autotrain_b2))
    jmp_t('got_slot_cfg')

    mark_t('chk_slot_3')
    emit_t(ABC('EQ', 0, 15, RK(kt_three)))
    jmp_t('chk_slot_4')
    emit_t(ABC('GETTABLE', 16, 18, RK(kt_Stable)))
    emit_t(ABx('LOADK', 17, kt_autotrain_b3))
    jmp_t('got_slot_cfg')

    mark_t('chk_slot_4')
    emit_t(ABC('GETTABLE', 16, 18, RK(kt_SiegeWorkshop)))
    emit_t(ABx('LOADK', 17, kt_autotrain_b4))

    mark_t('got_slot_cfg')
    # R17 = allowSlot = Utils:FileExists(R3 .. R17)
    emit_t(ABx('GETGLOBAL', 18, kt_Utils))
    emit_t(ABC('SELF', 18, 18, RK(kt_FileExists)))
    emit_t(ABC('MOVE', 20, 3, 0))
    emit_t(ABC('MOVE', 21, 17, 0))
    emit_t(ABC('CONCAT', 20, 20, 21))
    emit_t(ABC('CALL', 18, 3, 2))
    emit_t(ABC('MOVE', 17, 18, 0))

    # R18 = myCity:GetBuildingObjByType(R16)
    emit_t(ABC('SELF', 18, 2, RK(kt_GetBuildingObjByType)))
    emit_t(ABC('MOVE', 20, 16, 0))
    emit_t(ABC('CALL', 18, 3, 2))
    emit_t(ABC('TEST', 18, 0, 0))
    jmp_t('slot_forloop')

    # ipairs(R18) -> R19..R23 (R23 = bobj)
    emit_t(ABx('GETGLOBAL', 19, kt_ipairs))
    emit_t(ABC('MOVE', 20, 18, 0))
    emit_t(ABC('CALL', 19, 2, 4))
    jmp_t('bobj_loop_cond')

    mark_t('bobj_loop_body')
    emit_t(ABC('TEST', 23, 0, 0))
    jmp_t('bobj_loop_cond')
    # Must be Normal state (not Building / Upgrading)
    emit_t(ABC('GETTABLE', 24, 23, RK(kt_state)))
    emit_t(ABx('GETGLOBAL', 25, kt_const_pb))
    emit_t(ABC('GETTABLE', 25, 25, RK(kt_Normal)))
    emit_t(ABC('EQ', 0, 24, 25))
    jmp_t('bobj_loop_cond')

    emit_t(ABC('ADD', 5, 5, RK(kt_one))) # totalBld++
    emit_t(ABC('GETTABLE', 24, 23, RK(kt_id))) # R24 = bid
    emit_t(ABC('GETTABLE', 25, 23, RK(kt_lv))) # R25 = blv

    # R26 = self:GetTraingStatus(bid)
    emit_t(ABC('SELF', 26, 0, RK(kt_GetTraingStatus)))
    emit_t(ABC('MOVE', 28, 24, 0))
    emit_t(ABC('CALL', 26, 3, 2))
    emit_t(ABC('TEST', 26, 0, 0))
    jmp_t('barracks_is_idle')

    # --- CASE 1: tStatus ~= nil (Training or Finished) ---
    emit_t(ABC('SELF', 27, 0, RK(kt_CanHarvest)))
    emit_t(ABC('MOVE', 29, 26, 0))
    emit_t(ABC('CALL', 27, 3, 2)) # R27 = canHarvest

    emit_t(ABC('GETTABLE', 28, 26, RK(kt_unitId))) # R28 = unitId
    emit_t(ABC('SELF', 29, 0, RK(kt_GetUnitData)))
    emit_t(ABC('MOVE', 31, 28, 0))
    emit_t(ABC('CALL', 29, 3, 2)) # R29 = uData
    emit_t(ABx('LOADK', 30, kt_one)) # R30 = tier default 1
    emit_t(ABC('TEST', 29, 0, 0))
    jmp_t('got_tstatus_tier')
    emit_t(ABC('GETTABLE', 31, 29, RK(kt_Tier)))
    emit_t(ABC('TEST', 31, 0, 0))
    jmp_t('got_tstatus_tier')
    emit_t(ABC('MOVE', 30, 31, 0))
    mark_t('got_tstatus_tier')

    # R31 = math.floor(tStatus.unitCount or 0)
    emit_t(ABC('GETTABLE', 31, 26, RK(kt_unitCount)))
    emit_t(ABC('TEST', 31, 0, 1))
    jmp_t('floor_ucnt')
    emit_t(ABx('LOADK', 31, kt_zero))
    mark_t('floor_ucnt')
    emit_t(ABx('GETGLOBAL', 32, kt_math))
    emit_t(ABC('GETTABLE', 32, 32, RK(kt_floor)))
    emit_t(ABC('MOVE', 33, 31, 0))
    emit_t(ABC('CALL', 32, 2, 2))
    emit_t(ABC('MOVE', 31, 32, 0))

    emit_t(ABC('TEST', 27, 0, 0))
    jmp_t('tstatus_still_training')

    # Subcase 1a: Finished training (canHarvest == true)
    emit_t(ABC('TEST', 17, 0, 0)) # allowSlot?
    jmp_t('slot_disabled_seg')

    emit_t(ABC('ADD', 7, 7, RK(kt_one))) # readyCollectCnt++
    # detail segment: slot .. ":T" .. tier .. "x" .. cnt .. ":0"
    emit_t(ABx('GETGLOBAL', 35, kt_tostring))
    emit_t(ABC('MOVE', 36, 15, 0))
    emit_t(ABC('CALL', 35, 2, 2))
    emit_t(ABx('LOADK', 36, kt_colonT))
    emit_t(ABx('GETGLOBAL', 37, kt_tostring))
    emit_t(ABC('MOVE', 38, 30, 0))
    emit_t(ABC('CALL', 37, 2, 2))
    emit_t(ABx('LOADK', 38, kt_x))
    emit_t(ABx('GETGLOBAL', 39, kt_tostring))
    emit_t(ABC('MOVE', 40, 31, 0))
    emit_t(ABC('CALL', 39, 2, 2))
    emit_t(ABx('LOADK', 40, kt_colon))
    emit_t(ABx('LOADK', 41, kt_zero))
    emit_t(ABx('GETGLOBAL', 41, kt_tostring))
    emit_t(ABx('LOADK', 42, kt_zero))
    emit_t(ABC('CALL', 41, 2, 2))
    emit_t(ABC('CONCAT', 35, 35, 41))
    emit_append_detail_r35()

    # If not dispatchedThisTick and not NetMessageMgr:HasRequest(ApiTrainingEndReq), collect!
    emit_t(ABC('TEST', 10, 0, 1))
    jmp_t('bobj_loop_cond')
    emit_t(ABx('GETGLOBAL', 32, kt_NetMessageMgr))
    emit_t(ABC('SELF', 32, 32, RK(kt_HasRequest)))
    emit_t(ABx('GETGLOBAL', 34, kt_api_module))
    emit_t(ABC('GETTABLE', 34, 34, RK(kt_ApiTrainingEndReq)))
    emit_t(ABC('CALL', 32, 3, 2))
    emit_t(ABC('TEST', 32, 0, 1))
    jmp_t('bobj_loop_cond')

    # Ensure self.autoCollectBids exists
    emit_t(ABC('GETTABLE', 32, 0, RK(kt_autoCollectBids)))
    emit_t(ABC('TEST', 32, 0, 1))
    jmp_t('have_collect_map')
    emit_t(ABC('NEWTABLE', 32, 0, 0))
    emit_t(ABC('SETTABLE', 0, RK(kt_autoCollectBids), 32))
    mark_t('have_collect_map')

    # infoStr (R35) = slot .. "|" .. unitId .. "|" .. tier .. "|" .. cnt
    emit_t(ABx('GETGLOBAL', 35, kt_tostring))
    emit_t(ABC('MOVE', 36, 15, 0))
    emit_t(ABC('CALL', 35, 2, 2))
    emit_t(ABx('LOADK', 36, kt_pipe))
    emit_t(ABx('GETGLOBAL', 37, kt_tostring))
    emit_t(ABC('MOVE', 38, 28, 0))
    emit_t(ABC('CALL', 37, 2, 2))
    emit_t(ABx('LOADK', 38, kt_pipe))
    emit_t(ABx('GETGLOBAL', 39, kt_tostring))
    emit_t(ABC('MOVE', 40, 30, 0))
    emit_t(ABC('CALL', 39, 2, 2))
    emit_t(ABx('LOADK', 40, kt_pipe))
    emit_t(ABx('GETGLOBAL', 41, kt_tostring))
    emit_t(ABC('MOVE', 42, 31, 0))
    emit_t(ABC('CALL', 41, 2, 2))
    emit_t(ABC('CONCAT', 35, 35, 41))
    emit_t(ABC('SETTABLE', 32, 24, 35))

    # self.lastAutoCollectBid = bid; self:TrainingEndReq(bid, nil)
    emit_t(ABC('SETTABLE', 0, RK(kt_lastAutoCollectBid), 24))
    emit_t(ABC('SELF', 33, 0, RK(kt_TrainingEndReq)))
    emit_t(ABC('MOVE', 35, 24, 0))
    emit_t(ABC('LOADNIL', 36, 36, 0))
    emit_t(ABC('CALL', 33, 4, 1))
    emit_t(ABC('LOADBOOL', 10, 1, 0)) # dispatchedThisTick = true
    jmp_t('bobj_loop_cond')

    # Subcase 1b: Currently training (canHarvest == false)
    mark_t('tstatus_still_training')
    emit_t(ABC('ADD', 6, 6, RK(kt_one))) # activeCnt++
    # R32 = math.max(0, math.floor((tStatus.endTime - curTime) / 1000))
    emit_t(ABC('GETTABLE', 32, 26, RK(kt_endTime)))
    emit_t(ABC('SUB', 32, 32, 1))
    emit_t(ABC('DIV', 32, 32, RK(kt_1000)))
    emit_t(ABx('GETGLOBAL', 34, kt_math))
    emit_t(ABC('GETTABLE', 34, 34, RK(kt_floor)))
    emit_t(ABC('MOVE', 35, 32, 0))
    emit_t(ABC('CALL', 34, 2, 2)) # R34 = floor((endTime - curTime)/1000)
    emit_t(ABx('GETGLOBAL', 32, kt_math))
    emit_t(ABC('GETTABLE', 32, 32, RK(kt_max)))
    emit_t(ABx('LOADK', 33, kt_zero))
    emit_t(ABC('CALL', 32, 3, 2)) # math.max(R33=0, R34) -> R32

    # detail segment: slot .. ":T" .. tier .. "x" .. cnt .. ":" .. leftSec
    emit_t(ABx('GETGLOBAL', 35, kt_tostring))
    emit_t(ABC('MOVE', 36, 15, 0))
    emit_t(ABC('CALL', 35, 2, 2))
    emit_t(ABx('LOADK', 36, kt_colonT))
    emit_t(ABx('GETGLOBAL', 37, kt_tostring))
    emit_t(ABC('MOVE', 38, 30, 0))
    emit_t(ABC('CALL', 37, 2, 2))
    emit_t(ABx('LOADK', 38, kt_x))
    emit_t(ABx('GETGLOBAL', 39, kt_tostring))
    emit_t(ABC('MOVE', 40, 31, 0))
    emit_t(ABC('CALL', 39, 2, 2))
    emit_t(ABx('LOADK', 40, kt_colon))
    emit_t(ABx('GETGLOBAL', 41, kt_tostring))
    emit_t(ABC('MOVE', 42, 32, 0))
    emit_t(ABC('CALL', 41, 2, 2))
    emit_t(ABC('CONCAT', 35, 35, 41))
    emit_append_detail_r35()
    jmp_t('bobj_loop_cond')

    # --- CASE 2: tStatus == nil (Barracks is IDLE) ---
    mark_t('barracks_is_idle')
    emit_t(ABC('TEST', 17, 0, 0)) # allowSlot?
    jmp_t('slot_disabled_seg')

    # Pick unitData (R27): if preferT1 (R4) -> GetTrainingInfos[1], else GetMaxAvaliableTrainingData
    emit_t(ABC('LOADNIL', 27, 27, 0))
    emit_t(ABC('TEST', 4, 0, 0))
    jmp_t('pick_max_tier')
    emit_t(ABC('SELF', 28, 0, RK(kt_GetTrainingInfos)))
    emit_t(ABC('MOVE', 30, 16, 0))
    emit_t(ABC('MOVE', 31, 25, 0))
    emit_t(ABC('CALL', 28, 4, 2))
    emit_t(ABC('TEST', 28, 0, 0))
    jmp_t('check_picked_unit')
    emit_t(ABC('GETTABLE', 29, 28, RK(kt_one)))
    emit_t(ABC('TEST', 29, 0, 0))
    jmp_t('check_picked_unit')
    emit_t(ABC('GETTABLE', 30, 29, RK(kt_locked)))
    emit_t(ABC('TEST', 30, 0, 1))
    jmp_t('check_picked_unit')
    emit_t(ABC('GETTABLE', 27, 29, RK(kt_data)))
    jmp_t('check_picked_unit')

    mark_t('pick_max_tier')
    emit_t(ABC('SELF', 27, 0, RK(kt_GetMaxAvaliableTrainingData)))
    emit_t(ABC('MOVE', 29, 16, 0))
    emit_t(ABC('MOVE', 30, 25, 0))
    emit_t(ABC('CALL', 27, 4, 2))

    mark_t('check_picked_unit')
    emit_t(ABC('TEST', 27, 0, 0))
    jmp_t('bobj_loop_cond')

    # Compute maxTrainNum (R28) exactly as UIObjectTrainTroops:CalcMaxTrainNum
    emit_t(ABC('SELF', 28, 0, RK(kt_GetTraingingLimitData)))
    emit_t(ABC('MOVE', 30, 16, 0))
    emit_t(ABC('MOVE', 31, 25, 0))
    emit_t(ABC('CALL', 28, 4, 2))
    emit_t(ABC('TEST', 28, 0, 0))
    jmp_t('limit_zero')
    emit_t(ABC('GETTABLE', 28, 28, RK(kt_TrainLimit)))
    emit_t(ABC('TEST', 28, 0, 1))
    jmp_t('got_base_limit')
    mark_t('limit_zero')
    emit_t(ABx('LOADK', 28, kt_zero))
    mark_t('got_base_limit')

    emit_t(ABx('GETGLOBAL', 29, kt_BuffHandler))
    emit_t(ABC('SELF', 29, 29, RK(kt_GetBuffTrainCnt)))
    emit_t(ABC('CALL', 29, 2, 2))
    emit_t(ABC('ADD', 29, RK(kt_one), 29))
    emit_t(ABC('MUL', 29, 28, 29))
    emit_t(ABx('GETGLOBAL', 28, kt_math))
    emit_t(ABC('GETTABLE', 28, 28, RK(kt_floor)))
    emit_t(ABC('MOVE', 29, 29, 0))
    emit_t(ABC('CALL', 28, 2, 2)) # R28 = floor(base * (1 + buff))

    emit_t(ABx('GETGLOBAL', 29, kt_TrainingData))
    emit_t(ABC('GETTABLE', 30, 29, RK(kt_TrainingAdditionTimes)))
    emit_t(ABC('TEST', 30, 0, 0))
    jmp_t('done_add_buff')
    emit_t(ABC('LT', 0, RK(kt_zero), 30))
    jmp_t('done_add_buff')
    emit_t(ABC('GETTABLE', 31, 29, RK(kt_TrainingAdditionAdd)))
    emit_t(ABC('TEST', 31, 0, 0))
    jmp_t('done_add_buff')
    emit_t(ABC('ADD', 28, 28, 31))
    mark_t('done_add_buff')

    emit_t(ABC('LT', 1, 28, RK(kt_one)))
    jmp_t('bobj_loop_cond')

    # R30 = unitData.Id, R31 = unitData.Tier or 1
    emit_t(ABC('GETTABLE', 30, 27, RK(kt_Id)))
    emit_t(ABC('TEST', 30, 0, 0))
    jmp_t('bobj_loop_cond')
    emit_t(ABC('GETTABLE', 31, 27, RK(kt_Tier)))
    emit_t(ABC('TEST', 31, 0, 1))
    jmp_t('got_idle_tier')
    emit_t(ABx('LOADK', 31, kt_one))
    mark_t('got_idle_tier')

    # Check if full batch (R28) is affordable via GetTrainingCost(unitId, R28, bType, blv)
    emit_t(ABC('SELF', 32, 0, RK(kt_GetTrainingCost)))
    emit_t(ABC('MOVE', 34, 30, 0))
    emit_t(ABC('MOVE', 35, 28, 0))
    emit_t(ABC('MOVE', 36, 16, 0))
    emit_t(ABC('MOVE', 37, 25, 0))
    emit_t(ABC('CALL', 32, 6, 2)) # R32 = costFull
    emit_t(ABx('GETGLOBAL', 33, kt_Utils))
    emit_t(ABC('SELF', 33, 33, RK(kt_TableLen)))
    emit_t(ABC('GETTABLE', 35, 32, RK(kt_lackRes)))
    emit_t(ABC('CALL', 33, 3, 2)) # R33 = TableLen(lackRes)
    emit_t(ABC('MOVE', 29, 28, 0)) # R29 = trainCnt = maxTrainNum
    emit_t(ABC('EQ', 1, 33, RK(kt_zero)))
    jmp_t('train_cnt_verified')

    # Full batch lacks resources -> cap R29 by floor(GetUserRss(res) / unitData[res]) for Food/Wood/Stone/Coin
    def emit_cap_by_res(k_res):
        skip_r = f'cap_skip_{k_res}_{len(asm_t)}'
        emit_t(ABC('GETTABLE', 32, 27, RK(k_res)))
        emit_t(ABC('TEST', 32, 0, 0))
        jmp_t(skip_r)
        emit_t(ABC('LE', 1, 32, RK(kt_zero)))
        jmp_t(skip_r)
        emit_t(ABx('GETGLOBAL', 33, kt_CityBuildRssHandler))
        emit_t(ABC('SELF', 33, 33, RK(kt_GetUserRss)))
        emit_t(ABx('GETGLOBAL', 35, kt_const_pb))
        emit_t(ABC('GETTABLE', 35, 35, RK(k_res)))
        emit_t(ABC('CALL', 33, 3, 2)) # R33 = userRss
        emit_t(ABC('DIV', 33, 33, 32))
        emit_t(ABx('GETGLOBAL', 34, kt_math))
        emit_t(ABC('GETTABLE', 34, 34, RK(kt_floor)))
        emit_t(ABC('MOVE', 35, 33, 0))
        emit_t(ABC('CALL', 34, 2, 2)) # R34 = canN
        emit_t(ABC('LT', 0, 34, 29))
        jmp_t(skip_r)
        emit_t(ABC('MOVE', 29, 34, 0))
        mark_t(skip_r)

    emit_cap_by_res(kt_Food)
    emit_cap_by_res(kt_Wood)
    emit_cap_by_res(kt_Stone)
    emit_cap_by_res(kt_Coin)

    emit_t(ABC('LT', 1, 29, RK(kt_one)))
    jmp_t('not_enough_rss')

    # Double-verify GetTrainingCost(unitId, R29, bType, blv).lackRes == 0 so Gems can NEVER be spent!
    emit_t(ABC('SELF', 32, 0, RK(kt_GetTrainingCost)))
    emit_t(ABC('MOVE', 34, 30, 0))
    emit_t(ABC('MOVE', 35, 29, 0))
    emit_t(ABC('MOVE', 36, 16, 0))
    emit_t(ABC('MOVE', 37, 25, 0))
    emit_t(ABC('CALL', 32, 6, 2))
    emit_t(ABx('GETGLOBAL', 33, kt_Utils))
    emit_t(ABC('SELF', 33, 33, RK(kt_TableLen)))
    emit_t(ABC('GETTABLE', 35, 32, RK(kt_lackRes)))
    emit_t(ABC('CALL', 33, 3, 2))
    emit_t(ABC('EQ', 0, 33, RK(kt_zero)))
    jmp_t('not_enough_rss')

    mark_t('train_cnt_verified')
    emit_t(ABC('ADD', 8, 8, RK(kt_one))) # idlePendingCnt++

    # Try dispatching TrainingBeginReq if not dispatchedThisTick and no pending ApiTrainingBeginReq
    emit_t(ABC('TEST', 10, 0, 1))
    jmp_t('idle_wait_next_tick')
    emit_t(ABx('GETGLOBAL', 32, kt_NetMessageMgr))
    emit_t(ABC('SELF', 32, 32, RK(kt_HasRequest)))
    emit_t(ABx('GETGLOBAL', 34, kt_api_module))
    emit_t(ABC('GETTABLE', 34, 34, RK(kt_ApiTrainingBeginReq)))
    emit_t(ABC('CALL', 32, 3, 2))
    emit_t(ABC('TEST', 32, 0, 1))
    jmp_t('idle_wait_next_tick')

    # Ensure self.autoTrainBids exists
    emit_t(ABC('GETTABLE', 32, 0, RK(kt_autoTrainBids)))
    emit_t(ABC('TEST', 32, 0, 1))
    jmp_t('have_train_map')
    emit_t(ABC('NEWTABLE', 32, 0, 0))
    emit_t(ABC('SETTABLE', 0, RK(kt_autoTrainBids), 32))
    mark_t('have_train_map')

    # infoStr (R35) = slot .. "|" .. unitId .. "|" .. tier .. "|" .. trainCnt
    emit_t(ABx('GETGLOBAL', 35, kt_tostring))
    emit_t(ABC('MOVE', 36, 15, 0))
    emit_t(ABC('CALL', 35, 2, 2))
    emit_t(ABx('LOADK', 36, kt_pipe))
    emit_t(ABx('GETGLOBAL', 37, kt_tostring))
    emit_t(ABC('MOVE', 38, 30, 0))
    emit_t(ABC('CALL', 37, 2, 2))
    emit_t(ABx('LOADK', 38, kt_pipe))
    emit_t(ABx('GETGLOBAL', 39, kt_tostring))
    emit_t(ABC('MOVE', 40, 31, 0))
    emit_t(ABC('CALL', 39, 2, 2))
    emit_t(ABx('LOADK', 40, kt_pipe))
    emit_t(ABx('GETGLOBAL', 41, kt_tostring))
    emit_t(ABC('MOVE', 42, 29, 0))
    emit_t(ABC('CALL', 41, 2, 2))
    emit_t(ABC('CONCAT', 35, 35, 41))
    emit_t(ABC('SETTABLE', 32, 24, 35))

    # self:TrainingBeginReq(bid, unitId, trainCnt, false)  <-- Seckill = FALSE (0 Gems!)
    emit_t(ABC('SELF', 33, 0, RK(kt_TrainingBeginReq)))
    emit_t(ABC('MOVE', 35, 24, 0))
    emit_t(ABC('MOVE', 36, 30, 0))
    emit_t(ABC('MOVE', 37, 29, 0))
    emit_t(ABC('LOADBOOL', 38, 0, 0))
    emit_t(ABC('CALL', 33, 6, 1))
    emit_t(ABC('LOADBOOL', 10, 1, 0)) # dispatchedThisTick = true

    # detail segment: slot .. ":QUEUE:" .. trainCnt
    emit_t(ABx('GETGLOBAL', 35, kt_tostring))
    emit_t(ABC('MOVE', 36, 15, 0))
    emit_t(ABC('CALL', 35, 2, 2))
    emit_t(ABx('LOADK', 36, kt_queue_seg))
    emit_t(ABx('GETGLOBAL', 37, kt_tostring))
    emit_t(ABC('MOVE', 38, 29, 0))
    emit_t(ABC('CALL', 37, 2, 2))
    emit_t(ABC('CONCAT', 35, 35, 37))
    emit_append_detail_r35()
    jmp_t('bobj_loop_cond')

    mark_t('idle_wait_next_tick')
    emit_t(ABx('GETGLOBAL', 35, kt_tostring))
    emit_t(ABC('MOVE', 36, 15, 0))
    emit_t(ABC('CALL', 35, 2, 2))
    emit_t(ABx('LOADK', 36, kt_idle_seg))
    emit_t(ABx('GETGLOBAL', 37, kt_tostring))
    emit_t(ABC('MOVE', 38, 29, 0))
    emit_t(ABC('CALL', 37, 2, 2))
    emit_t(ABC('CONCAT', 35, 35, 37))
    emit_append_detail_r35()
    jmp_t('bobj_loop_cond')

    mark_t('not_enough_rss')
    emit_t(ABC('ADD', 9, 9, RK(kt_one))) # noRssCnt++
    emit_t(ABx('GETGLOBAL', 35, kt_tostring))
    emit_t(ABC('MOVE', 36, 15, 0))
    emit_t(ABC('CALL', 35, 2, 2))
    emit_t(ABx('LOADK', 36, kt_norss_seg))
    emit_t(ABC('CONCAT', 35, 35, 36))
    emit_append_detail_r35()
    jmp_t('bobj_loop_cond')

    mark_t('slot_disabled_seg')
    emit_t(ABx('GETGLOBAL', 35, kt_tostring))
    emit_t(ABC('MOVE', 36, 15, 0))
    emit_t(ABC('CALL', 35, 2, 2))
    emit_t(ABx('LOADK', 36, kt_off_seg))
    emit_t(ABC('CONCAT', 35, 35, 36))
    emit_append_detail_r35()

    mark_t('bobj_loop_cond')
    emit_t(ABC('TFORLOOP', 19, 0, 2))
    jmp_t('bobj_loop_body')

    mark_t('slot_forloop')
    for_t('FORLOOP', 12, 'slot_body')

    # Set self.autoTrainTick: fast 1.5s follow-up if dispatched or pending work, else 8s sleep
    emit_t(ABC('TEST', 10, 0, 1))
    jmp_t('set_fast_tick')
    emit_t(ABC('LT', 1, RK(kt_zero), 7))
    jmp_t('set_fast_tick')
    emit_t(ABC('LT', 1, RK(kt_zero), 8))
    jmp_t('set_fast_tick')
    emit_t(ABC('SETTABLE', 0, RK(kt_autoTrainTick), 1))
    jmp_t('emit_stat_log')

    mark_t('set_fast_tick')
    emit_t(ABC('SUB', 12, 1, RK(kt_6500)))
    emit_t(ABC('SETTABLE', 0, RK(kt_autoTrainTick), 12))

    mark_t('emit_stat_log')
    # R12 = activeCnt .. "/" .. totalBld
    emit_t(ABx('GETGLOBAL', 12, kt_tostring))
    emit_t(ABC('MOVE', 13, 6, 0))
    emit_t(ABC('CALL', 12, 2, 2))
    emit_t(ABx('LOADK', 13, kt_slash))
    emit_t(ABx('GETGLOBAL', 14, kt_tostring))
    emit_t(ABC('MOVE', 15, 5, 0))
    emit_t(ABC('CALL', 14, 2, 2))
    emit_t(ABC('CONCAT', 12, 12, 14))

    # R13 = readyCollectCnt .. "|" .. idlePendingCnt .. "|" .. noRssCnt
    emit_t(ABx('GETGLOBAL', 13, kt_tostring))
    emit_t(ABC('MOVE', 14, 7, 0))
    emit_t(ABC('CALL', 13, 2, 2))
    emit_t(ABx('LOADK', 14, kt_pipe))
    emit_t(ABx('GETGLOBAL', 15, kt_tostring))
    emit_t(ABC('MOVE', 16, 8, 0))
    emit_t(ABC('CALL', 15, 2, 2))
    emit_t(ABx('LOADK', 16, kt_pipe))
    emit_t(ABx('GETGLOBAL', 17, kt_tostring))
    emit_t(ABC('MOVE', 18, 9, 0))
    emit_t(ABC('CALL', 17, 2, 2))
    emit_t(ABC('CONCAT', 13, 13, 17))

    # GameServerLog("AutoFogTrainStat", R12, R13, R11)
    emit_t(ABx('GETGLOBAL', 14, kt_GameServerLog))
    emit_t(ABx('LOADK', 15, kt_AutoFogTrainStat))
    emit_t(ABC('MOVE', 16, 12, 0))
    emit_t(ABC('MOVE', 17, 13, 0))
    emit_t(ABC('MOVE', 18, 11, 0))
    emit_t(ABC('CALL', 14, 5, 1))
    jmp_t('ret_t')

    mark_t('master_off_t')
    emit_t(ABC('LOADNIL', 4, 4, 0))
    emit_t(ABC('SETTABLE', 0, RK(kt_autoTrainTick), 4))

    mark_t('ret_t')
    emit_t(ABC('RETURN', 0, 1, 0))

    for idx_f, lbl_f in fix_t:
        target_pc = lbl_t[lbl_f]
        asm_t[idx_f] = AsBx('JMP', 0, target_pc - (idx_f + 1))
    for idx_f, opn_f, reg_f, lbl_f in for_fix_t:
        target_pc = lbl_t[lbl_f]
        asm_t[idx_f] = AsBx(opn_f, reg_f, target_pc - (idx_f + 1))

    p_att['code']  = asm_t
    p_att['lines'] = [1200] * len(asm_t)

    new_proto_idx = len(th_top['protos']) # 72
    th_top['protos'].append(p_att)
    kt_top_AutoTrainTick = add_const(th_top, 'AutoTrainTick')
    th_top_base_code  = th_top['code'][:-1]
    th_top_base_lines = th_top['lines'][:-1]
    th_top_last_ln    = th_top['lines'][-1]
    th_top_tail = [
        ABx('CLOSURE', 8, new_proto_idx),
        ABC('SETTABLE', 0, RK(kt_top_AutoTrainTick), 8),
        ABC('RETURN', 0, 1, 0),
    ]
    th_top['code']  = th_top_base_code + th_top_tail
    th_top['lines'] = th_top_base_lines + [th_top_last_ln] * len(th_top_tail)
    th_top['stack'] = max(th_top['stack'], 10)

    patched_th = encode_ls(th_top, th_r.header, 'TrainingHandler.ls', len(raw_th))

    # =========================================================================
    # F. Patch CityBuildHandler.ls (100% Real-State, Unbuilt-First, Step-by-Step
    #    Auto-Build & Upgrade Engine, 0 Gems!)
    #      1. CityBuildHandler:InspectRealBuilding(myCity, bType, curTime)
    #      2. CityBuildHandler:CanAutoBuildNew(myCity, bType, reportUnreach)
    #      3. CityBuildHandler:PickAutoBuildPos(myCity, bType)
    #      4. CityBuildHandler:SolveAutoBuildTarget(myCity, goalType, goalLv, allowPre, allowNew)
    #      5. CityBuildHandler:AutoBuildTick(curTime, myCity)
    # =========================================================================
    cbh_dec  = crypt_ls(raw_cbh, 'CityBuildHandler.ls', encrypt=False)
    cbh_r    = Reader(cbh_dec)
    cbh_top  = cbh_r.proto()
    cbh_src  = cbh_top['protos'][-1]['src']

    p_irb = compile_lua_proto(r"""
return function(self, myCity, bType, curTime)
    local now = curTime or (GameTimer and GameTimer.ServerTime and GameTimer:ServerTime()) or 0
    local maxCap25, curCap, nextTcLv = 1, 1, 0
    if bType ~= const_pb.TownCenter then
        maxCap25, curCap, nextTcLv = self:GetBuildingMaxLimit(bType)
        maxCap25 = tonumber(maxCap25) or 0
        curCap   = tonumber(curCap) or 0
        nextTcLv = tonumber(nextTcLv) or 0
    end
    local pkgCnt = (myCity and myCity.GetPackageBuildingNum and myCity:GetPackageBuildingNum(bType)) or 0
    local list = (myCity and myCity.GetRealBuildingObjByType and myCity:GetRealBuildingObjByType(bType)) or nil
    local placedCnt = 0
    local normalCnt = 0
    local minNormalObj, minNormalLv = nil, 999
    local maxNormalObj, maxNormalLv = nil, 0
    local upgCnt = 0
    local minUpgObj, minUpgLv, maxUpgTargetLv = nil, 999, 0
    local bldCnt, activeBldCnt, readyUnveilCnt = 0, 0, 0

    if list then
        for i = 1, #list do
            local bObj = list[i]
            if bObj and bObj.state ~= const_pb.NoExist then
                placedCnt = placedCnt + 1
                local lv = tonumber(bObj.lv) or 0
                local st = bObj.state
                if st == const_pb.Normal then
                    if lv > 0 then
                        normalCnt = normalCnt + 1
                        local bId = tonumber(bObj.id) or 0
                        if lv < minNormalLv or (lv == minNormalLv and (minNormalObj == nil or bId < (tonumber(minNormalObj.id) or 0))) then
                            minNormalLv = lv
                            minNormalObj = bObj
                        end
                        if lv > maxNormalLv or (lv == maxNormalLv and (maxNormalObj == nil or bId < (tonumber(maxNormalObj.id) or 0))) then
                            maxNormalLv = lv
                            maxNormalObj = bObj
                        end
                    end
                elseif st == const_pb.Upgrading then
                    upgCnt = upgCnt + 1
                    local bId = tonumber(bObj.id) or 0
                    if lv < minUpgLv or (lv == minUpgLv and (minUpgObj == nil or bId < (tonumber(minUpgObj.id) or 0))) then
                        minUpgLv = lv
                        minUpgObj = bObj
                    end
                    if (lv + 1) > maxUpgTargetLv then
                        maxUpgTargetLv = lv + 1
                    end
                elseif st == const_pb.Building then
                    bldCnt = bldCnt + 1
                    local et = tonumber(bObj.endTime) or 0
                    if et > 0 and now < et then
                        activeBldCnt = activeBldCnt + 1
                    else
                        readyUnveilCnt = readyUnveilCnt + 1
                    end
                end
            end
        end
    end

    if minNormalObj == nil then minNormalLv = 0 end
    if minUpgObj == nil then minUpgLv = 0 end

    return {
        realCount        = placedCnt + pkgCnt,
        placedCount      = placedCnt,
        pkgCount         = pkgCnt,
        curCap           = curCap,
        maxCap25         = maxCap25,
        nextTcLv         = nextTcLv,
        normalCount      = normalCnt,
        minNormalObj     = minNormalObj,
        minNormalLv      = minNormalLv,
        maxNormalObj     = maxNormalObj,
        maxNormalLv      = maxNormalLv,
        upgradingCount   = upgCnt,
        minUpgradingObj  = minUpgObj,
        minUpgradingLv   = minUpgLv,
        maxUpgTargetLv   = maxUpgTargetLv,
        buildingCount    = bldCnt,
        activeBldCount   = activeBldCnt,
        readyUnveilCount = readyUnveilCnt,
    }
end
""", '@CBH_InspectRealBuilding.lua')
    p_irb['src'] = cbh_src

    p_cab = compile_lua_proto(r"""
return function(self, myCity, bType, reportUnreach)
    if not myCity or not bType or bType == const_pb.TownCenter then
        return false
    end
    local info = self:InspectRealBuilding(myCity, bType)
    if info.curCap <= 0 or info.pkgCount > 0 or info.realCount >= info.curCap then
        return false
    end
    if self:IsDHV107BuildingLocked(bType) then
        return false
    end
    if self:IsDeerHunterEarlyMode() and self:IsDeerHunterNeedIgnore(bType) then
        return false
    end
    if bType == const_pb.Quarry and info.realCount == 0 then
        local okSlg, inSlg = pcall(function()
            return UserHandler and UserHandler.IsInSLG2 and UserHandler:IsInSLG2()
                and TutorialMgr and TutorialMgr.IsInActionTriggeredTutorial and TutorialMgr:IsInActionTriggeredTutorial("slg_2_quarry")
        end)
        if okSlg and inSlg then
            return false
        end
    end
    if bType == const_pb.ExhibitionHall then
        local okM, mOpen = pcall(function() return MuseumHandler and MuseumHandler.IsOpen and MuseumHandler:IsOpen() end)
        if not okM or not mOpen then
            return false
        end
    end
    if bType == const_pb.Formation then
        local okF, fEn = pcall(function() return HeroFormationHandler and HeroFormationHandler.IsEnableFormation and HeroFormationHandler:IsEnableFormation() end)
        if not okF or not fEn then
            return false
        end
    end
    local bcfg = self:GetBuildingConfigByType(bType, 1)
    if not bcfg then
        return false
    end
    if (tonumber(bcfg.TimeLimit) or 0) ~= 0 then return false end
    if (tonumber(bcfg.NeedBagItem) or 0) > 0 then return false end
    if (tonumber(bcfg.Gem) or 0) > 0 then return false end
    if (tonumber(bcfg.Crystal) or 0) > 0 then return false end
    if (tonumber(bcfg.Amber) or 0) > 0 then return false end

    local preArr = self:MakePreCondArry(bcfg)
    if preArr then
        for i = 1, #preArr do
            local cond = preArr[i]
            if cond and cond.preType and cond.preLevel then
                local pInfo = self:InspectRealBuilding(myCity, cond.preType)
                if pInfo.maxNormalLv < cond.preLevel then
                    if reportUnreach then
                        return false, cond.preType, cond.preLevel
                    end
                    return false
                end
            end
        end
    end
    return true
end
""", '@CBH_CanAutoBuildNew.lua')
    p_cab['src'] = cbh_src

    p_pab = compile_lua_proto(r"""
return function(self, myCity, bType)
    if not myCity or not bType then
        return false, 0, 0
    end
    if bType == const_pb.CityWall or bType == const_pb.GuardTower then
        return true, 0, 0
    end

    local cmap = myCity:GetCityMap()
    if not cmap or #cmap <= 0 then
        return false, 0, 0
    end
    local mapSize = math.floor(math.pow(#cmap, 0.5) + 0.5)
    if mapSize < 15 then mapSize = 41 end
    local half = math.ceil((mapSize - 1) * 0.5)
    local minC = -half
    local maxC = mapSize - 1 - half

    local bw, bl = self:GetBuildSize(bType)
    bw = tonumber(bw) or 0
    bl = tonumber(bl) or 0
    if bw <= 0 then bw = 4 end
    if bl <= 0 then bl = 4 end

    -- Classify building into 4 clean dedicated city zones around (0, 0):
    -- 0=Center (TownCenter), 1=NE (Military), 2=SW (Resources), 3=NW (Civic/Academy/Trade), 4=SE (Overflow)
    local function getZone(bt)
        if bt == const_pb.TownCenter then return 0 end
        if bt == const_pb.BuildingCastle or bt == const_pb.Barracks or bt == const_pb.ArcheryRange
            or bt == const_pb.Stable or bt == const_pb.SiegeWorkshop or bt == const_pb.Hospital
            or bt == const_pb.ScoutCamp or bt == const_pb.Smithy or bt == const_pb.Formation then
            return 1
        end
        if bt == const_pb.Farm or bt == const_pb.Sawmill or bt == const_pb.Quarry
            or bt == const_pb.SilverMine or bt == const_pb.CrystalFactory then
            return 2
        end
        if bt == const_pb.Campus or bt == const_pb.AllianceCenter or bt == const_pb.Tavern
            or bt == const_pb.Market or bt == const_pb.Storage or bt == const_pb.CourierStation
            or bt == const_pb.BuilderHut or bt == const_pb.Shop or bt == const_pb.Library
            or bt == const_pb.Monument or bt == const_pb.BulletinBoard or bt == const_pb.ExhibitionHall then
            return 3
        end
        return 4
    end

    local zone = getZone(bType)
    local normalState = self.CITY_GRID_STATE_NORMAL
    local packX = self.CITY_EDIT_PACK_POS

    -- Collect existing buildings for overlap safety + same-type / same-zone alignment scoring
    local rects = {}
    local sameRects = {}
    local zoneRects = {}
    if myCity.buildingList then
        for _, bObj in pairs(myCity.buildingList) do
            if bObj and bObj.state ~= const_pb.NoExist and bObj.type ~= const_pb.CityWall and bObj.type ~= const_pb.GuardTower then
                local lp = bObj.GetLogicPosition and bObj:GetLogicPosition()
                if lp and lp.x and lp.y and lp.x ~= packX then
                    local ow, ol = self:GetBuildSize(bObj.type)
                    ow = tonumber(ow) or 0
                    ol = tonumber(ol) or 0
                    if ow <= 0 then ow = 4 end
                    if ol <= 0 then ol = 4 end
                    local rx1 = math.floor(lp.x + 0.5)
                    local ry1 = math.floor(lp.y + 0.5)
                    local rc = { rx1, ry1, rx1 + ow - 1, ry1 + ol - 1 }
                    rects[#rects + 1] = rc
                    if bObj.type == bType then
                        sameRects[#sameRects + 1] = rc
                    end
                    if getZone(bObj.type) == zone then
                        zoneRects[#zoneRects + 1] = rc
                    end
                end
            end
        end
    end

    -- Build 2D free grid across the FULL [-half .. +half] city map (1-tile precision!)
    local free = {}
    for x = minC, maxC do
        local col = {}
        for y = minC, maxC do
            local key = tonumber(self:MakeCityGridKey(x, y, mapSize))
            if key and cmap[key] == normalState and self:IsPositionInBounds({ x = x, y = y }, mapSize) then
                col[y] = true
            end
        end
        free[x] = col
    end
    for ri = 1, #rects do
        local rc = rects[ri]
        for ix = rc[1], rc[3] do
            local col = free[ix]
            if col then
                for iy = rc[2], rc[4] do
                    col[iy] = nil
                end
            end
        end
    end

    -- 2D prefix sum for O(1) rectangle vacancy test
    local pref = {}
    for x = minC - 1, maxC do
        local col = {}
        for y = minC - 1, maxC do
            col[y] = 0
        end
        pref[x] = col
    end
    for x = minC, maxC do
        local fcol = free[x]
        local pcol = pref[x]
        local pprev = pref[x - 1]
        for y = minC, maxC do
            local v = fcol[y] and 1 or 0
            pcol[y] = v + pprev[y] + pcol[y - 1] - pprev[y - 1]
        end
    end

    local needArea = bw * bl
    local bestScore = 1e12
    local bestX, bestY = nil, nil

    for x = minC, maxC - bw + 1 do
        local x2 = x + bw - 1
        local pX2 = pref[x2]
        local pX1 = pref[x - 1]
        for y = minC, maxC - bl + 1 do
            local y2 = y + bl - 1
            local area = pX2[y2] - pX1[y2] - pX2[y - 1] + pX1[y - 1]
            if area == needArea then
                local mx = x + bw * 0.5
                local my = y + bl * 0.5
                local score = 0

                if zone == 0 then
                    score = (math.abs(mx) + math.abs(my)) * 10
                elseif zone == 1 then
                    -- NE quadrant (Military): x >= 1, y >= 1 (avenue gap at 0)
                    local out = 0
                    if x < 1 then out = out + (1 - x) * 60 end
                    if y < 1 then out = out + (1 - y) * 60 end
                    if x < 0 or y < 0 then out = out + 4000 end
                    score = out + (math.abs(mx) + math.abs(my)) * 6
                elseif zone == 2 then
                    -- SW quadrant (Resources): x2 <= -1, y2 <= -1
                    local out = 0
                    if x2 > -1 then out = out + (x2 + 1) * 60 end
                    if y2 > -1 then out = out + (y2 + 1) * 60 end
                    if x2 > 0 or y2 > 0 then out = out + 4000 end
                    score = out + (math.abs(mx) + math.abs(my)) * 6
                elseif zone == 3 then
                    -- NW quadrant (Civic/Academy/Trade): x2 <= -1, y >= 1
                    local out = 0
                    if x2 > -1 then out = out + (x2 + 1) * 60 end
                    if y < 1 then out = out + (1 - y) * 60 end
                    if x2 > 0 or y < 0 then out = out + 4000 end
                    score = out + (math.abs(mx) + math.abs(my)) * 6
                else
                    -- SE quadrant (Overflow): x >= 1, y2 <= -1
                    local out = 0
                    if x < 1 then out = out + (1 - x) * 60 end
                    if y2 > -1 then out = out + (y2 + 1) * 60 end
                    if x < 0 or y2 > 0 then out = out + 4000 end
                    score = out + (math.abs(mx) + math.abs(my)) * 6
                end

                -- Strong clustering & row/column alignment with same-type buildings (e.g. 4 Farms, 4 Hospitals)
                for si = 1, #sameRects do
                    local sr = sameRects[si]
                    local smx = (sr[1] + sr[3] + 1) * 0.5
                    local smy = (sr[2] + sr[4] + 1) * 0.5
                    local dSame = math.abs(mx - smx) + math.abs(my - smy)
                    score = score + dSame * 2.5
                    if x == sr[1] or y == sr[2] then score = score - 18 end
                    if x == sr[3] + 1 or x2 + 1 == sr[1] or y == sr[4] + 1 or y2 + 1 == sr[2] then
                        if not (x2 + 1 < sr[1] or x > sr[3] + 1 or y2 + 1 < sr[2] or y > sr[4] + 1) then
                            score = score - 26
                        end
                    end
                end

                -- Edge-touching bonus with same-zone buildings (zero wasted gaps)
                for zi = 1, #zoneRects do
                    local zr = zoneRects[zi]
                    if x == zr[1] or y == zr[2] then score = score - 6 end
                    if (x == zr[3] + 1 or x2 + 1 == zr[1]) and not (y2 < zr[2] or y > zr[4]) then
                        score = score - 10
                    elseif (y == zr[4] + 1 or y2 + 1 == zr[2]) and not (x2 < zr[1] or x > zr[3]) then
                        score = score - 10
                    end
                end

                if score < bestScore then
                    if myCity:CalcPosValidForNewBuilding(bType, { x = x, y = y }) then
                        bestScore = score
                        bestX = x
                        bestY = y
                    end
                end
            end
        end
    end

    if bestX and bestY then
        return true, bestX, bestY
    end
    return false, 0, 0
end
""", '@CBH_PickAutoBuildPos.lua')
    p_pab['src'] = cbh_src

    p_aal = compile_lua_proto(r"""
return function(self, myCity, forceArrange)
    if not myCity or not myCity.buildingList then
        return false, 0
    end
    if self.IsMyCityAgeChanging and self:IsMyCityAgeChanging() then
        return false, 0
    end
    if NetMessageMgr and api_module and api_module.ApiMoveBuildingListReq
        and NetMessageMgr.HasRequest and NetMessageMgr:HasRequest(api_module.ApiMoveBuildingListReq) then
        return false, 0
    end
    if not self.BuildingMoveGroup then
        return false, 0
    end

    local cmap = myCity:GetCityMap()
    if not cmap or #cmap <= 0 then
        return false, 0
    end
    local mapSize = math.floor(math.pow(#cmap, 0.5) + 0.5)
    if mapSize < 15 then mapSize = 41 end
    local half = math.ceil((mapSize - 1) * 0.5)
    local minC = -half
    local maxC = mapSize - 1 - half
    local normalState = self.CITY_GRID_STATE_NORMAL
    local packX = self.CITY_EDIT_PACK_POS

    -- Zone & clean visual ordering inside each zone
    local function getZoneAndOrder(bt)
        if bt == const_pb.TownCenter then return 0, 1 end
        -- Zone 1 (NE): Military
        if bt == const_pb.BuildingCastle then return 1, 10 end
        if bt == const_pb.Barracks       then return 1, 20 end
        if bt == const_pb.ArcheryRange   then return 1, 21 end
        if bt == const_pb.Stable         then return 1, 22 end
        if bt == const_pb.SiegeWorkshop  then return 1, 23 end
        if bt == const_pb.Hospital       then return 1, 30 end
        if bt == const_pb.ScoutCamp      then return 1, 40 end
        if bt == const_pb.Smithy         then return 1, 41 end
        if bt == const_pb.Formation      then return 1, 42 end
        -- Zone 2 (SW): Resources
        if bt == const_pb.Farm           then return 2, 10 end
        if bt == const_pb.Sawmill        then return 2, 20 end
        if bt == const_pb.Quarry         then return 2, 30 end
        if bt == const_pb.SilverMine     then return 2, 40 end
        if bt == const_pb.CrystalFactory then return 2, 50 end
        -- Zone 3 (NW): Civic / Academy / Trade
        if bt == const_pb.Campus         then return 3, 10 end
        if bt == const_pb.AllianceCenter then return 3, 11 end
        if bt == const_pb.Tavern         then return 3, 12 end
        if bt == const_pb.Market         then return 3, 13 end
        if bt == const_pb.Storage        then return 3, 14 end
        if bt == const_pb.CourierStation then return 3, 15 end
        if bt == const_pb.Library        then return 3, 16 end
        if bt == const_pb.ExhibitionHall then return 3, 17 end
        if bt == const_pb.Monument       then return 3, 18 end
        if bt == const_pb.BuilderHut     then return 3, 19 end
        if bt == const_pb.Shop           then return 3, 20 end
        if bt == const_pb.BulletinBoard  then return 3, 21 end
        return 4, 90
    end

    -- Collect all movable functional buildings + all clearable obstacles (trees, rocks, roads, decorations)
    -- Obstacles are sent to the Warehouse (CITY_EDIT_PACK_POS) exactly like the in-game City Editor "Remove" tool,
    -- so nothing is ever deleted: the player can re-place them from the decoration storage at any time.
    local movables = {}
    local clears = {}
    for _, bObj in pairs(myCity.buildingList) do
        if bObj and bObj.id and bObj.type and bObj.state ~= const_pb.NoExist
            and bObj.type ~= const_pb.CityWall and bObj.type ~= const_pb.GuardTower then
            local lp = bObj.GetLogicPosition and bObj:GetLogicPosition()
            if lp and lp.x and lp.y and lp.x ~= packX then
                local isFunc = (self:IsFunctionBuilding(bObj.type) == true)
                local isDeco = (not isFunc) and (self:IsDecorationBuilding(bObj.type) == true)
                if isFunc or isDeco then
                    local bw, bl = self:GetBuildSize(bObj.type)
                    bw = tonumber(bw) or 0
                    bl = tonumber(bl) or 0
                    local ox = math.floor(lp.x + 0.5)
                    local oy = math.floor(lp.y + 0.5)
                    if isFunc and bw > 0 and bl > 0 then
                        local z, ord = getZoneAndOrder(bObj.type)
                        movables[#movables + 1] = {
                            obj = bObj, id = bObj.id, bType = bObj.type,
                            ox = ox, oy = oy, bw = bw, bl = bl,
                            area = bw * bl, zone = z, ord = ord
                        }
                    elseif isDeco then
                        if bw <= 0 then bw = 1 end
                        if bl <= 0 then bl = 1 end
                        clears[#clears + 1] = {
                            obj = bObj, id = bObj.id, bType = bObj.type,
                            ox = ox, oy = oy, bw = bw, bl = bl,
                            isRoad = (self:IsRoadBuilding(bObj.type) == true)
                        }
                    end
                end
            end
        end
    end

    if #movables < 2 then
        return false, 0
    end

    local sig = tostring(mapSize) .. ":" .. tostring(#movables)
    if not forceArrange and #clears == 0 and self._autoLayoutSig == sig then
        return false, 0
    end

    -- Build clean 2D free grid: all NORMAL cells + cells occupied by movable buildings + cells occupied by obstacles
    local free = {}
    for x = minC, maxC do
        local col = {}
        for y = minC, maxC do
            local key = tonumber(self:MakeCityGridKey(x, y, mapSize))
            if key and cmap[key] == normalState and self:IsPositionInBounds({ x = x, y = y }, mapSize) then
                col[y] = true
            end
        end
        free[x] = col
    end

    local function freeRect(rx, ry, rw, rl)
        for ix = rx, rx + rw - 1 do
            local col = free[ix]
            if col then
                for iy = ry, ry + rl - 1 do
                    if self:IsPositionInBounds({ x = ix, y = iy }, mapSize) then
                        col[iy] = true
                    end
                end
            end
        end
    end

    for i = 1, #movables do
        local m = movables[i]
        freeRect(m.ox, m.oy, m.bw, m.bl)
    end
    for i = 1, #clears do
        local c = clears[i]
        freeRect(c.ox, c.oy, c.bw, c.bl)
    end

    -- Sort: Zone 0 (TownCenter) first, then Zone 1 -> 2 -> 3 -> 4; inside each zone by clean group order then size desc
    table.sort(movables, function(a, b)
        if a.zone ~= b.zone then return a.zone < b.zone end
        if a.ord ~= b.ord then return a.ord < b.ord end
        if a.area ~= b.area then return a.area > b.area end
        if a.bType ~= b.bType then return a.bType < b.bType end
        return (tonumber(a.id) or 0) < (tonumber(b.id) or 0)
    end)

    local placed = {}
    local placedByType = {}
    local placedByZone = {}
    local allOk = true

    local function rectFree(x, y, bw, bl)
        local x2, y2 = x + bw - 1, y + bl - 1
        if x < minC or y < minC or x2 > maxC or y2 > maxC then return false end
        for ix = x, x2 do
            local col = free[ix]
            if not col then return false end
            for iy = y, y2 do
                if not col[iy] then return false end
            end
        end
        return true
    end

    local function markUsed(x, y, bw, bl)
        for ix = x, x + bw - 1 do
            local col = free[ix]
            if col then
                for iy = y, y + bl - 1 do
                    col[iy] = nil
                end
            end
        end
    end

    for i = 1, #movables do
        local m = movables[i]
        local bw, bl, zone = m.bw, m.bl, m.zone
        local bestScore = 1e12
        local bestX, bestY = nil, nil

        -- Keep TownCenter at its current spot if already centered within 2 tiles of (0,0) and free
        if zone == 0 then
            local tcMx = m.ox + bw * 0.5
            local tcMy = m.oy + bl * 0.5
            if math.abs(tcMx) <= 2.5 and math.abs(tcMy) <= 2.5 and rectFree(m.ox, m.oy, bw, bl) then
                bestX, bestY = m.ox, m.oy
                bestScore = -1
            end
        end

        if not bestX then
            local sList = placedByType[m.bType]
            local zList = placedByZone[zone]
            for x = minC, maxC - bw + 1 do
                local x2 = x + bw - 1
                for y = minC, maxC - bl + 1 do
                    if rectFree(x, y, bw, bl) then
                        local y2 = y + bl - 1
                        local mx = x + bw * 0.5
                        local my = y + bl * 0.5
                        local score = 0

                        if zone == 0 then
                            score = (math.abs(mx) + math.abs(my)) * 10
                        elseif zone == 1 then
                            local out = 0
                            if x < 1 then out = out + (1 - x) * 60 end
                            if y < 1 then out = out + (1 - y) * 60 end
                            if x < 0 or y < 0 then out = out + 4000 end
                            score = out + (math.abs(mx) + math.abs(my)) * 6
                        elseif zone == 2 then
                            local out = 0
                            if x2 > -1 then out = out + (x2 + 1) * 60 end
                            if y2 > -1 then out = out + (y2 + 1) * 60 end
                            if x2 > 0 or y2 > 0 then out = out + 4000 end
                            score = out + (math.abs(mx) + math.abs(my)) * 6
                        elseif zone == 3 then
                            local out = 0
                            if x2 > -1 then out = out + (x2 + 1) * 60 end
                            if y < 1 then out = out + (1 - y) * 60 end
                            if x2 > 0 or y < 0 then out = out + 4000 end
                            score = out + (math.abs(mx) + math.abs(my)) * 6
                        else
                            local out = 0
                            if x < 1 then out = out + (1 - x) * 60 end
                            if y2 > -1 then out = out + (y2 + 1) * 60 end
                            if x < 0 or y2 > 0 then out = out + 4000 end
                            score = out + (math.abs(mx) + math.abs(my)) * 6
                        end

                        if sList then
                            for si = 1, #sList do
                                local sr = sList[si]
                                local smx = (sr[1] + sr[3] + 1) * 0.5
                                local smy = (sr[2] + sr[4] + 1) * 0.5
                                score = score + (math.abs(mx - smx) + math.abs(my - smy)) * 3.0
                                if x == sr[1] or y == sr[2] then score = score - 22 end
                                if (x == sr[3] + 1 or x2 + 1 == sr[1]) and not (y2 < sr[2] or y > sr[4]) then
                                    score = score - 30
                                elseif (y == sr[4] + 1 or y2 + 1 == sr[2]) and not (x2 < sr[1] or x > sr[3]) then
                                    score = score - 30
                                end
                            end
                        end

                        if zList then
                            for zi = 1, #zList do
                                local zr = zList[zi]
                                if x == zr[1] or y == zr[2] then score = score - 6 end
                                if (x == zr[3] + 1 or x2 + 1 == zr[1]) and not (y2 < zr[2] or y > zr[4]) then
                                    score = score - 12
                                elseif (y == zr[4] + 1 or y2 + 1 == zr[2]) and not (x2 < zr[1] or x > zr[3]) then
                                    score = score - 12
                                end
                            end
                        end

                        if score < bestScore then
                            bestScore = score
                            bestX = x
                            bestY = y
                        end
                    end
                end
            end
        end

        if not bestX or not bestY then
            allOk = false
            break
        end

        markUsed(bestX, bestY, bw, bl)
        local rc = { bestX, bestY, bestX + bw - 1, bestY + bl - 1 }
        if not placedByType[m.bType] then placedByType[m.bType] = {} end
        placedByType[m.bType][#placedByType[m.bType] + 1] = rc
        if not placedByZone[zone] then placedByZone[zone] = {} end
        placedByZone[zone][#placedByZone[zone] + 1] = rc

        placed[#placed + 1] = { obj = m.obj, id = m.id, ox = m.ox, oy = m.oy, nx = bestX, ny = bestY }
    end

    if not allOk then
        return false, 0
    end

    local moveObjs = {}
    local movePayload = {}
    for i = 1, #placed do
        local p = placed[i]
        if p.nx ~= p.ox or p.ny ~= p.oy then
            moveObjs[#moveObjs + 1] = p
            movePayload[#movePayload + 1] = { id = p.id, x = p.nx, y = p.ny }
        end
    end
    -- Send every obstacle (tree / rock / road / decoration) to the Warehouse
    for i = 1, #clears do
        local c = clears[i]
        moveObjs[#moveObjs + 1] = { obj = c.obj, id = c.id, ox = c.ox, oy = c.oy, nx = packX, ny = packX, isRoad = c.isRoad }
        movePayload[#movePayload + 1] = { id = c.id, x = packX, y = packX }
    end

    self._autoLayoutSig = sig
    if #movePayload == 0 then
        return true, 0
    end

    -- Exact CityBuildEditor:EnableLayout sequence:
    --   pass 1: ClearCityMapGrids(true) on every changed building
    --   pass 2: SetLogicPosition / SetSaveLogicPosition / UpdateCityMapGrids(true) + barracks / builder / library / road refresh
    for i = 1, #moveObjs do
        local bObj = moveObjs[i].obj
        bObj:ClearCityMapGrids(true)
    end
    local roadMoved = false
    for i = 1, #moveObjs do
        local p = moveObjs[i]
        local bObj = p.obj
        local oldPos = bObj:GetLogicPosition()
        local oldX = (oldPos and oldPos.x) or p.ox
        local oldY = (oldPos and oldPos.y) or p.oy
        bObj:SetLogicPosition(p.nx, p.ny)
        bObj:SetSaveLogicPosition(p.nx, p.ny)
        bObj:UpdateCityMapGrids(true)
        if TrainingHandler and TrainingHandler.IsBuildTypeBarracks and TrainingHandler:IsBuildTypeBarracks(bObj.type) then
            bObj:OnBuildingMoved()
        end
        if (bObj.state == const_pb.Building or bObj.state == const_pb.Upgrading) and myCity.builderMgr then
            myCity.builderMgr:BuildingMove(bObj.id)
        end
        if bObj.type == const_pb.Library then
            if myCity.teacherMgr then myCity.teacherMgr:BuildingMove(bObj.id) end
            if myCity.studentMgr then myCity.studentMgr:BuildingMove(bObj.id) end
        elseif bObj.type == const_pb.Campus then
            if myCity.teacherMgr then myCity.teacherMgr:BuildingMove(bObj.id) end
        end
        if p.isRoad then
            roadMoved = true
            myCity:UpdateRoadList(oldX, oldY, nil, bObj.type)
            myCity:UpdateRoadList(p.nx, p.ny, bObj, bObj.type)
            myCity:UpdateRoadRoundPos(oldX, oldY, bObj.type)
            myCity:UpdateRoadLevel1(bObj)
        end
    end

    self:BuildingMoveGroup(movePayload)
    if roadMoved and myCity.CheckRoadInOne then
        myCity:CheckRoadInOne()
    end
    self:UpdateNewBuildingList()
    if GameServerLog then
        GameServerLog("AutoFogBuild", "LAYOUT_DETAIL", "MOVED|" .. tostring(#movePayload - #clears) .. "|CLEARED|" .. tostring(#clears), "0")
    end
    return true, #movePayload
end
""", '@CBH_AutoArrangeCityLayout.lua')
    p_aal['src'] = cbh_src

    p_sab = compile_lua_proto(r"""
return function(self, myCity, goalType, goalLv, allowPre, allowNew, canExecFn)
    if not myCity or not goalType or not goalLv or goalLv <= 0 then
        return "DONE_ONE", goalType, 0, 0, nil
    end

    local maxCfgLv = tonumber(self:GetBuildingConfigMaxLv(goalType)) or 25
    if maxCfgLv > 0 and goalLv > maxCfgLv then
        goalLv = maxCfgLv
    end

    local gInfo = self:InspectRealBuilding(myCity, goalType)

    -- 1. Only construct a new Lv0->1 copy when zero copies of goalType exist (realCount == 0)!
    if goalType ~= const_pb.TownCenter and allowNew and gInfo.curCap > 0 and gInfo.realCount == 0 then
        local okN, unPreType, unPreLv = self:CanAutoBuildNew(myCity, goalType, true)
        if okN then
            return "NEW", goalType, 0, 1, nil
        end
    end

    -- 2. Wait for a newly built Lv1 copy only when no Normal copy already meets goalLv or can be upgraded right now
    if gInfo.buildingCount > 0 then
        if gInfo.maxNormalLv >= goalLv then
            return "DONE_ONE", goalType, gInfo.maxNormalLv, goalLv, nil
        elseif gInfo.normalCount == 0 or gInfo.maxNormalObj == nil or gInfo.maxUpgTargetLv > gInfo.maxNormalLv then
            return "WAIT_UPG", goalType, 0, 1, nil
        end
    end

    local curType = goalType
    local curTargetLv = 1
    local startObj = nil

    if gInfo.realCount == 0 then
        if gInfo.curCap > 0 then
            if not allowNew then
                return "WAIT_NEW", goalType, 0, 1, nil
            end
            curType = goalType
            curTargetLv = 1
            startObj = nil
        else
            -- Locked until higher TownCenter -> step TownCenter +1 level at a time (NEVER jump to nextTcLv!)
            local tcInfo = self:InspectRealBuilding(myCity, const_pb.TownCenter)
            if tcInfo.buildingCount > 0 or tcInfo.upgradingCount > 0 then
                local uLv = (tcInfo.minUpgradingObj and tcInfo.minUpgradingObj.lv) or 1
                return "WAIT_UPG", const_pb.TownCenter, uLv, uLv + 1, nil
            end
            local tcFrom = (tcInfo.maxNormalLv > 0 and tcInfo.maxNormalLv) or 1
            if not allowPre or not tcInfo.maxNormalObj then
                return "WAIT_PRE", const_pb.TownCenter, tcFrom, tcFrom + 1, nil
            end
            curType = const_pb.TownCenter
            curTargetLv = tcFrom + 1
            startObj = tcInfo.maxNormalObj
        end
    elseif goalType == const_pb.TownCenter then
        if gInfo.upgradingCount > 0 then
            local uLv = (gInfo.minUpgradingObj and gInfo.minUpgradingObj.lv) or 1
            return "WAIT_UPG", goalType, uLv, uLv + 1, nil
        end
        if gInfo.maxNormalLv >= goalLv then
            return "DONE_ONE", goalType, gInfo.maxNormalLv, goalLv, nil
        end
        if not gInfo.maxNormalObj then
            return "WAIT_UPG", goalType, 0, 1, nil
        end
        curType = goalType
        curTargetLv = gInfo.maxNormalObj.lv + 1
        startObj = gInfo.maxNormalObj
    else
        if gInfo.maxNormalLv >= goalLv then
            return "DONE_ONE", goalType, gInfo.maxNormalLv, goalLv, nil
        elseif gInfo.maxUpgTargetLv > gInfo.maxNormalLv then
            local uFrom = math.max(1, gInfo.maxUpgTargetLv - 1)
            return "WAIT_UPG", goalType, uFrom, gInfo.maxUpgTargetLv, nil
        elseif gInfo.maxNormalObj and gInfo.maxNormalLv < goalLv then
            curType = goalType
            curTargetLv = gInfo.maxNormalObj.lv + 1
            startObj = gInfo.maxNormalObj
        elseif gInfo.upgradingCount > 0 and gInfo.minUpgradingObj and gInfo.minUpgradingLv < goalLv then
            return "WAIT_UPG", goalType, gInfo.minUpgradingLv, gInfo.minUpgradingLv + 1, nil
        else
            return "DONE_ONE", goalType, gInfo.maxNormalLv, goalLv, nil
        end
    end

    local function fbPriority(r)
        if r == "NO_QUEUE_TIME" then return 6 end
        if r == "NO_RSS" then return 5 end
        if r == "NO_SPACE" or r == "WAIT_PRE" or r == "WAIT_NEW" then return 3 end
        if r == "WAIT_UPG" then return 2 end
        if r == "NO_ITEM" then return 1 end
        return 0
    end

    -- 3. Multi-Branch Recursive Step-by-Step Prerequisite Solver
    --    - Explores ALL unmet prerequisite branches so if Branch #1 is upgrading, researching (Campus),
    --      or temporarily blocked (NO_ITEM / NO_RSS), sibling Branch #2..#N is immediately selected!
    --    - Multi-copy aware: if Copy #2 is upgrading 1->2 while Copy #1 is Normal at Lv5 (< preLevel 6),
    --      Copy #1 (5->6) is immediately upgraded instead of falsely waiting on Copy #2!
    local function solveNode(cType, cTargetLv, sObj, visited, depth)
        if depth > 16 then
            return "WAIT_PRE", cType, math.max(0, cTargetLv - 1), cTargetLv, nil
        end
        local vKey = cType * 100 + cTargetLv
        if visited[vKey] then
            return "WAIT_PRE", cType, math.max(0, cTargetLv - 1), cTargetLv, nil
        end
        visited[vKey] = true

        local bcfg = self:GetBuildingConfigByType(cType, cTargetLv)
        local preArr = bcfg and self:MakePreCondArry(bcfg) or nil
        local unmet = {}
        if preArr then
            for i = 1, #preArr do
                local cond = preArr[i]
                if cond and cond.preType and cond.preLevel then
                    local pInfo = self:InspectRealBuilding(myCity, cond.preType)
                    if pInfo.maxNormalLv < cond.preLevel then
                        unmet[#unmet + 1] = {
                            preType  = cond.preType,
                            preLevel = cond.preLevel,
                            pInfo    = pInfo,
                        }
                    end
                end
            end
        end

        if #unmet == 0 then
            if cTargetLv == 1 and sObj == nil then
                if self:CanAutoBuildNew(myCity, cType, false) then
                    return "NEW", cType, 0, 1, nil
                end
                return "WAIT_PRE", cType, 0, 1, nil
            end
            if sObj and sObj.state == const_pb.Normal and (tonumber(sObj.lv) or 0) > 0 then
                local fLv = tonumber(sObj.lv) or 1
                return "UPG", cType, fLv, fLv + 1, sObj
            end
            local cInfo = self:InspectRealBuilding(myCity, cType)
            if cInfo.maxNormalObj and cInfo.maxNormalLv < cTargetLv and cInfo.maxUpgTargetLv <= cInfo.maxNormalLv then
                local fLv = cInfo.maxNormalObj.lv
                return "UPG", cType, fLv, fLv + 1, cInfo.maxNormalObj
            end
            if cInfo.buildingCount > 0 then
                return "WAIT_UPG", cType, 0, 1, nil
            end
            if cInfo.upgradingCount > 0 then
                local uFrom = math.max(1, (cInfo.maxUpgTargetLv > 0 and (cInfo.maxUpgTargetLv - 1)) or cInfo.minUpgradingLv)
                return "WAIT_UPG", cType, uFrom, uFrom + 1, nil
            end
            return "WAIT_PRE", cType, cInfo.maxNormalLv, cTargetLv, nil
        end

        local u1 = unmet[1]
        local u1From = u1.pInfo.maxNormalLv
        local u1To = (u1From > 0 and (u1From + 1)) or 1
        if not allowPre then
            return "WAIT_PRE", u1.preType, u1From, u1To, nil
        end

        local fbReason, fbRank, fbType, fbFrom, fbTo, fbObj = nil, -1, u1.preType, u1From, u1To, nil
        local function saveFallback(r, t, fl, tl, obj)
            if not r then return end
            local pr = fbPriority(r)
            if not fbReason or pr > fbRank then
                fbReason, fbRank, fbType, fbFrom, fbTo, fbObj = r, pr, t, fl, tl, obj
            end
        end

        local function acceptOrDeferLeaf(rk, rt, rf, rto, robj)
            if type(canExecFn) == "function" then
                local okLeaf, leafWhy = canExecFn(rk, rt, rf, rto, robj)
                if not okLeaf then
                    -- NO_QUEUE_TIME means resources & items ARE 100% ready right now (only Queue #2 needs 150-Ruby / scroll extension!)
                    if leafWhy == "NO_QUEUE_TIME" then
                        saveFallback("NO_QUEUE_TIME", rt, rf, rto, robj)
                    else
                        saveFallback(leafWhy or "NO_RSS", rt, rf, rto, nil)
                    end
                    return false
                end
            end
            return true
        end

        for i = 1, #unmet do
            local u = unmet[i]
            local pInfo = u.pInfo

            if pInfo.realCount == 0 then
                if pInfo.buildingCount > 0 then
                    saveFallback("WAIT_UPG", u.preType, 0, 1)
                elseif pInfo.curCap > 0 then
                    if allowNew then
                        local subVis = {}
                        for k, v in pairs(visited) do subVis[k] = v end
                        local rk, rt, rf, rto, robj = solveNode(u.preType, 1, nil, subVis, depth + 1)
                        if rk == "UPG" or rk == "NEW" then
                            if acceptOrDeferLeaf(rk, rt, rf, rto, robj) then
                                return rk, rt, rf, rto, robj
                            end
                        else
                            saveFallback(rk, rt, rf, rto, robj)
                        end
                    else
                        saveFallback("WAIT_NEW", u.preType, 0, 1)
                    end
                else
                    local tcInfo = self:InspectRealBuilding(myCity, const_pb.TownCenter)
                    if tcInfo.buildingCount > 0 or tcInfo.upgradingCount > 0 then
                        local uLv = (tcInfo.minUpgradingObj and tcInfo.minUpgradingObj.lv) or 1
                        saveFallback("WAIT_UPG", const_pb.TownCenter, uLv, uLv + 1)
                    elseif tcInfo.maxNormalObj then
                        local subVis = {}
                        for k, v in pairs(visited) do subVis[k] = v end
                        local rk, rt, rf, rto, robj = solveNode(const_pb.TownCenter, tcInfo.maxNormalObj.lv + 1, tcInfo.maxNormalObj, subVis, depth + 1)
                        if rk == "UPG" or rk == "NEW" then
                            if acceptOrDeferLeaf(rk, rt, rf, rto, robj) then
                                return rk, rt, rf, rto, robj
                            end
                        else
                            saveFallback(rk, rt, rf, rto, robj)
                        end
                    end
                end
            elseif pInfo.maxUpgTargetLv > pInfo.maxNormalLv then
                -- Highest copy of u.preType is ALREADY upgrading toward u.preLevel on another builder!
                local uFrom = math.max(1, pInfo.maxUpgTargetLv - 1)
                saveFallback("WAIT_UPG", u.preType, uFrom, pInfo.maxUpgTargetLv)
            elseif pInfo.maxNormalObj and pInfo.maxNormalLv < u.preLevel then
                local subVis = {}
                for k, v in pairs(visited) do subVis[k] = v end
                local rk, rt, rf, rto, robj = solveNode(u.preType, pInfo.maxNormalObj.lv + 1, pInfo.maxNormalObj, subVis, depth + 1)
                if rk == "UPG" or rk == "NEW" then
                    if acceptOrDeferLeaf(rk, rt, rf, rto, robj) then
                        return rk, rt, rf, rto, robj
                    end
                else
                    saveFallback(rk, rt, rf, rto, robj)
                end
            elseif pInfo.buildingCount > 0 then
                saveFallback("WAIT_UPG", u.preType, 0, 1)
            elseif pInfo.upgradingCount > 0 then
                local uFrom = math.max(1, pInfo.minUpgradingLv)
                saveFallback("WAIT_UPG", u.preType, uFrom, uFrom + 1)
            end
        end

        return fbReason or "WAIT_UPG", fbType, fbFrom, fbTo, fbObj
    end

    return solveNode(curType, curTargetLv, startObj, {}, 1)
end
""", '@CBH_SolveAutoBuildTarget.lua')
    p_sab['src'] = cbh_src

    p_asp = compile_lua_proto(r"""
return function(self, curTime, myCity)
    if not self or not myCity or not myCity.buildingList then
        return
    end
    if not GameLoadingMgr or not GameLoadingMgr.isLogicLoadingPhaseEnd or _G.__rok_pending_role_switch then
        return
    end
    local function emitSpdDiag(tag)
        -- Normal gate states (HELP:x/17, FULL_WAIT1S, SENT_HELP, FTE) should not spam AutoFogBuildErr.
        return
    end

    if self.IsMyCityAgeChanging and self:IsMyCityAgeChanging() then
        return
    end
    if not eng or not eng.GetCachePath or not Utils or not Utils.FileExists then
        return
    end

    local cacheDir = eng.GetCachePath()
    if not cacheDir then
        return
    end

    local buildOn = Utils:FileExists(cacheDir .. "autobuild.on")
    local techOn  = Utils:FileExists(cacheDir .. "autoresearch.on")
    local trainOn = Utils:FileExists(cacheDir .. "autotrain.on")
    if not buildOn and not techOn and not trainOn then
        return
    end

    local hasAllianceEarly = (UserHandler and ((UserHandler.IsInAlliance and UserHandler:IsInAlliance() == true)
        or (UserHandler.GetAllianceId and (tonumber(UserHandler:GetAllianceId()) or 0) > 0))) or false
    local rushPreAlliance = (buildOn and (not hasAllianceEarly))

    if (not rushPreAlliance) and TutorialMgr and TutorialMgr.IsInFTE and TutorialMgr:IsInFTE() then
        emitSpdDiag("SPD_GATE:FTE")
        return
    end

    curTime = curTime or (GameTimer and GameTimer.ServerTime and GameTimer:ServerTime()) or 0
    if curTime <= 0 then return end

    local spdWait = self.autoSpdWait or 1800
    if self.autoSpdTick and curTime >= self.autoSpdTick and (curTime - self.autoSpdTick) < spdWait then
        return
    end
    self.autoSpdTick = curTime
    self.autoSpdWait = 1800

    if not ItemHandler or not ItemData or not const_pb or not message_pb or not message_pb.SpeedupReq then
        return
    end
    if not const_pb.EnumItemOpType or not const_pb.EnumItemSpeedupTarget then
        return
    end
    if NetMessageMgr and api_module then
        if (api_module.ApiSpeedupReq and NetMessageMgr:HasRequest(api_module.ApiSpeedupReq))
            or (api_module.ApiUpgradeBuildingReq and NetMessageMgr:HasRequest(api_module.ApiUpgradeBuildingReq))
            or (api_module.ApiNewBuildingReq and NetMessageMgr:HasRequest(api_module.ApiNewBuildingReq))
            or (api_module.ApiCompleteBuildingProgReq and NetMessageMgr:HasRequest(api_module.ApiCompleteBuildingProgReq)) then
            self.autoSpdWait = 1200
            return
        end
    end

    -- Read per-feature speedup flags from each feature's own config (cached 3s)
    if not self._spdCfg or not self._spdCfgMs or curTime < self._spdCfgMs or (curTime - self._spdCfgMs) >= 3000 then
        self._spdCfgMs = curTime
        local bSpd, bUniv, bHelpPct, bChLv, bChSec = false, false, 100, 0, 0
        if buildOn and io and io.open then
            local fb = io.open(cacheDir .. "autobuild_cfg.txt", "r")
            if fb then
                for line in fb:lines() do
                    if line then
                        local k, v = string.match(line, "^%s*([%w_]+)%s*=%s*(%d+)")
                        if k == "SPD" then bSpd = ((tonumber(v) or 0) ~= 0)
                        elseif k == "SPD_UNIV" then bUniv = ((tonumber(v) or 0) ~= 0)
                        elseif k == "SPD_HELP_PCT" then bHelpPct = math.max(0, math.min(100, tonumber(v) or 100))
                        elseif k == "SPD_CH_LV" then bChLv = math.max(0, math.min(25, tonumber(v) or 0))
                        elseif k == "SPD_CH_SEC" then bChSec = math.max(0, tonumber(v) or 0)
                        end
                    end
                end
                fb:close()
            end
        end

        local rSpd, rUniv = false, false
        if techOn and io and io.open then
            local fr = io.open(cacheDir .. "autoresearch_cfg.txt", "r")
            if fr then
                for line in fr:lines() do
                    if line then
                        local k, v = string.match(line, "^%s*([%w_]+)%s*=%s*(%d+)")
                        if k == "SPD" then rSpd = ((tonumber(v) or 0) ~= 0)
                        elseif k == "SPD_UNIV" then rUniv = ((tonumber(v) or 0) ~= 0)
                        end
                    end
                end
                fr:close()
            end
        end

        local tSpd  = trainOn and Utils:FileExists(cacheDir .. "autotrain_spd.on") or false
        local hSpd  = trainOn and Utils:FileExists(cacheDir .. "autotrain_spd_heal.on") or false
        local tUniv = trainOn and Utils:FileExists(cacheDir .. "autotrain_spd_univ.on") or false

        self._spdCfg = {
            build       = (buildOn and bSpd) or false,
            buildUniv   = bUniv,
            buildHelpPct = bHelpPct,
            buildChLv   = bChLv,
            buildChSec  = bChSec,
            tech        = (techOn and rSpd) or false,
            techUniv    = rUniv,
            train       = tSpd,
            heal        = hSpd,
            trainUniv   = tUniv,
            minSec      = 5,
        }
    end
    local cfg = self._spdCfg
    local effBuildSpd  = (cfg.build or rushPreAlliance) or false
    local effBuildUniv = (cfg.buildUniv or rushPreAlliance) or false
    if not effBuildSpd and not cfg.tech and not cfg.train and not cfg.heal then
        return
    end

    if not ItemData.MyItemListInited then
        if NetMessageMgr and api_module and api_module.ApiItemListReq
            and not NetMessageMgr:HasRequest(api_module.ApiItemListReq) and ItemHandler.GetMyItemList then
            ItemHandler:GetMyItemList()
        end
        self.autoSpdWait = 1200
        return
    end
    if type(ItemData.MyItemList) ~= "table" then
        return
    end

    local minSec = tonumber(cfg.minSec) or 5
    if minSec < 1 then minSec = 1 end

    if not self._spdHelped then
        self._spdHelped = {}
    end

    -- Phase A: Auto-harvest finished Hospital healing when Healing Speedup is enabled (and AutoHealTick is not already managing collection)
    local autoHealOn = trainOn and (not Utils:FileExists(cacheDir .. "autotrain_noheal.on")) or false
    if cfg.heal and not autoHealOn and HealingHandler and HealingHandler.GetHealingStatus and HealingHandler.HealingEndReq and myCity.GetRealBuildingObjByType then
        local hList0 = myCity:GetRealBuildingObjByType(const_pb.Hospital)
        if type(hList0) == "table" then
            for j = 1, #hList0 do
                local ho = hList0[j]
                if ho and ho.id and ho.state ~= const_pb.NoExist then
                    local hSt = HealingHandler:GetHealingStatus(ho.id)
                    if hSt and HealingHandler.IsHealingFinished and HealingHandler:IsHealingFinished(hSt) then
                        if not (NetMessageMgr and api_module and api_module.ApiHealingEndReq and NetMessageMgr:HasRequest(api_module.ApiHealingEndReq)) then
                            HealingHandler:HealingEndReq(ho.id)
                            self.autoSpdWait = 800
                            return
                        end
                    end
                end
            end
        end
    end

    local noopCb      = function() end
    local opSpeedup   = const_pb.EnumItemOpType.Speedup
    local tgtAll      = const_pb.EnumItemSpeedupTarget.All
    local hasAlliance = (UserHandler and ((UserHandler.IsInAlliance and UserHandler:IsInAlliance() == true)
        or (UserHandler.GetAllianceId and (tonumber(UserHandler:GetAllianceId()) or 0) > 0))) or false
    local myPlayerId  = (UserHandler and UserHandler.GetPlayerId and UserHandler:GetPlayerId()) or nil
    local anyUnivCfg  = (effBuildUniv or cfg.techUniv or cfg.trainUniv)

    if not self._spdBuildUpgKey then self._spdBuildUpgKey = {} end
    if not self._spdBuildAskedMs then self._spdBuildAskedMs = {} end
    if not self._spdBuildPollMs then self._spdBuildPollMs = {} end
    if not self._spdBuildFullMs then self._spdBuildFullMs = {} end
    if not self._spdBuildSeenMs then self._spdBuildSeenMs = {} end
    if not self._spdBuildLastHelpPair then self._spdBuildLastHelpPair = {} end
    if not self._spdBuildStuckMs then self._spdBuildStuckMs = {} end

    local acObj = (myCity.GetBuildingObjMaxLv and const_pb.AllianceCenter and myCity:GetBuildingObjMaxLv(const_pb.AllianceCenter)) or nil
    local acBuilt = (acObj ~= nil and acObj.state ~= const_pb.NoExist and acObj.state ~= const_pb.Building)

    -- Strict Full-Help Gate for Auto Build Speedup:
    -- 1. Must be in an Alliance (auto-requests Alliance Help first if not yet requested).
    -- 2. Must have received FULL Alliance Help (curHelp >= maxHelp, verified from server) before spending any speedup.
    local function isBuildHelpFullReady(pb, toLv)
        local tgtStr = tostring(pb.id)
        local upgKey = tgtStr .. ":" .. tostring(pb.state) .. ":" .. tostring(toLv)
        if self._spdBuildUpgKey[tgtStr] ~= upgKey then
            self._spdBuildUpgKey[tgtStr]  = upgKey
            self._spdBuildAskedMs[tgtStr] = 0
            self._spdBuildPollMs[tgtStr]  = 0
            self._spdBuildFullMs[tgtStr]  = 0
            self._spdBuildSeenMs[tgtStr]  = curTime
            if AllianceData and type(AllianceData.OneClickHelpList) == "table" then
                AllianceData.OneClickHelpList[tgtStr] = nil
                AllianceData.OneClickHelpList[pb.id]  = nil
            end
        end

        -- Chua vao Lien Minh: cho 2.5s on dinh sau khi bat dau nang/xay roi moi xa Tang toc (tranh xung dot goi tin)
        if not hasAlliance then
            local seenMs0 = tonumber(self._spdBuildSeenMs[tgtStr]) or curTime
            if curTime >= seenMs0 and (curTime - seenMs0) < 2500 then
                return false, false, "SETTLE_2S"
            end
            return true, false
        end

        local isDecorOrKvk = ((self.IsDecorationBuilding and self:IsDecorationBuilding(pb.type) == true)
            or (TopKVKHandler and TopKVKHandler.IsInTopKVK and TopKVKHandler:IsInTopKVK() == true)) or false
        if isDecorOrKvk then
            return true, false
        end

        if AllianceHandler and AllianceHandler.IsBuildCanRequestHelp then
            local canH, hArg = AllianceHandler:IsBuildCanRequestHelp(pb, true)
            if canH then
                local sentReq = false
                if hArg and AllianceHandler.RequestHelp then
                    local reqBusy = NetMessageMgr and api_module and api_module.ApiAsHelpRequestReq and NetMessageMgr:HasRequest(api_module.ApiAsHelpRequestReq)
                    if not reqBusy then
                        AllianceHandler:RequestHelp(hArg)
                        self._spdBuildAskedMs[tgtStr] = curTime
                        self._spdBuildFullMs[tgtStr]  = 0
                        if AllianceData and type(AllianceData.OneClickHelpList) == "table" then
                            AllianceData.OneClickHelpList[tgtStr] = nil
                            AllianceData.OneClickHelpList[pb.id]  = nil
                        end
                        sentReq = true
                    end
                end
                return false, sentReq
            end
        end

        local askedMs = tonumber(self._spdBuildAskedMs[tgtStr]) or 0
        if askedMs > 0 and curTime >= askedMs and (curTime - askedMs) < 2000 then
            return false, false
        end

        local hasAuth = false
        local hasFreshAuth = false
        local curH    = 0
        local maxH    = 0

        local oneList = (AllianceData and type(AllianceData.OneClickHelpList) == "table") and AllianceData.OneClickHelpList or nil
        local oneInfo = oneList and (oneList[tgtStr] or oneList[pb.id]) or nil
        if type(oneInfo) == "table" and (tonumber(oneInfo.MaximumCount) or 0) > 0 then
            hasAuth = true
            curH = math.max(curH, tonumber(oneInfo.CurrentCount) or 0)
            maxH = math.max(maxH, tonumber(oneInfo.MaximumCount) or 0)
        end

        if AllianceHandler and AllianceHandler.GetHelpData and message_pb and message_pb.HelpRequestTypeBuilding then
            local hd = AllianceHandler:GetHelpData(message_pb.HelpRequestTypeBuilding, pb.id)
                or AllianceHandler:GetHelpData(message_pb.HelpRequestTypeBuilding, tgtStr)
            if type(hd) == "table" then
                local hdCur = tonumber(hd.Count or hd.CurrentCount or hd.cnt)
                local hdMax = tonumber(hd.Base or hd.MaximumCount or hd.max)
                if hdMax ~= nil and hdMax > 0 then
                    hasAuth = true
                    hasFreshAuth = true
                    curH = math.max(curH, hdCur or 0)
                    maxH = math.max(maxH, hdMax)
                end
                if hd.Key and AllianceHandler.GetMyHelpInfo then
                    local okMhi, mhi = pcall(AllianceHandler.GetMyHelpInfo, AllianceHandler, hd.Key)
                    if okMhi and type(mhi) == "table" and (tonumber(mhi.max or mhi.Base or mhi.MaximumCount) or 0) > 0 then
                        hasAuth = true
                        hasFreshAuth = true
                        curH = math.max(curH, tonumber(mhi.cnt or mhi.Count or mhi.CurrentCount) or 0)
                        maxH = math.max(maxH, tonumber(mhi.max or mhi.Base or mhi.MaximumCount) or 0)
                    end
                end
            end
        end

        if AllianceHandler and AllianceHandler.GetHelpList and myPlayerId ~= nil and message_pb and message_pb.HelpRequestTypeBuilding then
            local hList = AllianceHandler:GetHelpList()
            if type(hList) == "table" then
                for hi = 1, #hList do
                    local hv = hList[hi]
                    if type(hv) == "table" and hv.Type == message_pb.HelpRequestTypeBuilding and tostring(hv.Id) == tgtStr then
                        local hp = hv.Player
                        if type(hp) == "table" and hp.PlayerId == myPlayerId and (tonumber(hv.Base) or 0) > 0 then
                            hasAuth = true
                            hasFreshAuth = true
                            curH = math.max(curH, tonumber(hv.Count) or 0)
                            maxH = math.max(maxH, tonumber(hv.Base) or 0)
                            break
                        end
                    end
                end
            end
        end

        local needPoll = (not hasAuth) or (maxH > 0 and curH < maxH) or (maxH == 0 and acBuilt)
        if needPoll and AllianceHandler and AllianceHandler.ReqOneHelpInfo and message_pb and message_pb.HelpRequestTypeBuilding then
            local lastPoll = tonumber(self._spdBuildPollMs[tgtStr]) or 0
            if lastPoll <= 0 or curTime < lastPoll or (curTime - lastPoll) >= 3500 then
                local cntBusy = NetMessageMgr and api_module and api_module.ApiAsHelpCountReq and NetMessageMgr:HasRequest(api_module.ApiAsHelpCountReq)
                if not cntBusy then
                    pcall(AllianceHandler.ReqOneHelpInfo, AllianceHandler, message_pb.HelpRequestTypeBuilding, pb.id)
                    self._spdBuildPollMs[tgtStr] = curTime
                end
            end
        end

        if hasAuth and (not hasFreshAuth) and maxH > 0 and curH < maxH then
            local pairStr = tostring(curH) .. "/" .. tostring(maxH)
            if self._spdBuildLastHelpPair[tgtStr] ~= pairStr then
                self._spdBuildLastHelpPair[tgtStr] = pairStr
                self._spdBuildStuckMs[tgtStr] = curTime
            else
                local stuckSince = tonumber(self._spdBuildStuckMs[tgtStr]) or curTime
                if curTime >= stuckSince and (curTime - stuckSince) >= 10000 then
                    if oneList then
                        oneList[tgtStr] = nil
                        oneList[pb.id] = nil
                    end
                    hasAuth = false
                    curH = 0
                    maxH = 0
                end
            end
        else
            self._spdBuildLastHelpPair[tgtStr] = nil
            self._spdBuildStuckMs[tgtStr] = nil
        end

        if not hasAuth then
            -- If help was already requested (IsBuildCanRequestHelp == false) and server already removed the completed help record after >8s of polling, allow speedup!
            local seenMs = tonumber(self._spdBuildSeenMs[tgtStr]) or curTime
            if curTime >= seenMs and (curTime - seenMs) >= 8000 then
                return true, false, "NO_AUTH_8S"
            end
            return false, false, "NO_AUTH"
        end

        local helpPctReq = tonumber(cfg.buildHelpPct)
        if helpPctReq == nil then helpPctReq = 100 end
        if helpPctReq <= 0 then
            return true, false, "HELP_PCT_0"
        end
        if maxH > 0 then
            local reqCount = (helpPctReq >= 100) and maxH or math.max(1, math.ceil(maxH * helpPctReq / 100))
            if curH >= reqCount then
                local fMs = tonumber(self._spdBuildFullMs[tgtStr]) or 0
                if fMs <= 0 then
                    self._spdBuildFullMs[tgtStr] = curTime
                    return false, false, "FULL_WAIT1S:" .. tostring(curH) .. "/" .. tostring(maxH)
                elseif curTime >= fMs and (curTime - fMs) < 1000 then
                    return false, false, "FULL_WAIT1S:" .. tostring(curH) .. "/" .. tostring(maxH)
                end
                return true, false, "OK:" .. tostring(curH) .. "/" .. tostring(maxH)
            else
                self._spdBuildFullMs[tgtStr] = 0
                return false, false, "HELP:" .. tostring(curH) .. "/" .. tostring(maxH)
            end
        end

        -- maxH == 0 while in Alliance: only valid when AllianceCenter is not built yet
        if not acBuilt then
            return true, false, "NO_AC"
        end
        return false, false, "MAXH_0"
    end

    -- Phase B: Collect active queues ONLY for the features that enabled their Auto-Speedup option
    local tasks = {}

    -- 1. Auto Xay -> Tang toc Xay dung:
    --    * Tang toc cho Nha Chinh (prio 1) va tat ca cong trinh dang xay/nang (prio 2)
    --    * CHI tang toc khi thoi gian con lai > 5 phut (rem > 300s, de phan <= 5p tu Mien Phi Hoan Thanh)
    --    * Chua co Lien Minh: xa ngay | Da vao Lien Minh: doi Full Help
    local buildFreeSec = 300
    if rushPreAlliance or (UserHandler and UserHandler.GetVipLevel and (tonumber(UserHandler:GetVipLevel()) or 0) == 0) then
        buildFreeSec = 120
    end
    if effBuildSpd and const_pb.EnumItemSpeedupTarget.Building and myCity.GetProgressBuildings then
        local bCnt, progList = myCity:GetProgressBuildings()
        if (tonumber(bCnt) or 0) > 0 and type(progList) == "table" then
            for i = 1, #progList do
                local pb = progList[i]
                if pb and pb.id and (pb.state == const_pb.Building or pb.state == const_pb.Upgrading) then
                    local et = tonumber(pb.endTime) or 0
                    if et > curTime then
                        local rem = math.floor((et - curTime) / 1000)
                        if rem > buildFreeSec then
                            local toLv = (pb.state == const_pb.Building) and 1 or ((tonumber(pb.lv) or 1) + 1)
                            local helpReady, justSentHelp, helpWhy = isBuildHelpFullReady(pb, toLv)
                            if justSentHelp then
                                emitSpdDiag("SPD_GATE:SENT_HELP")
                                self.autoSpdWait = 1200
                                return
                            end
                            if helpReady then
                                local bName = (self.GetBuildingName and self:GetBuildingName(pb.type, toLv)) or tostring(pb.type)
                                local bPrio = (pb.type == const_pb.TownCenter) and 1 or 2
                                tasks[#tasks + 1] = {
                                    prio      = bPrio,
                                    rem       = rem,
                                    reqType   = message_pb.SpeedupReq.Building,
                                    tgtStr    = tostring(pb.id),
                                    dedTgt    = const_pb.EnumItemSpeedupTarget.Building,
                                    allowUniv = effBuildUniv,
                                    catTag    = "BUILD",
                                    desc      = bName .. " Lv" .. tostring(toLv),
                                    helpKey   = nil,
                                    helpObj   = nil,
                                    helpIdx   = nil,
                                }
                            else
                                emitSpdDiag("SPD_GATE:" .. tostring(helpWhy))
                            end
                        end
                    end
                end
            end
        end
    end

    -- 2. Auto Nghien Cuu -> Tang toc Nghien cuu (prio 4)
    if cfg.tech and const_pb.EnumItemSpeedupTarget.Technique and TechniqueHandler and TechniqueHandler.GetProcessTechniqueList then
        if TechniqueHandler.UpdateProcessTechniqueList then
            pcall(TechniqueHandler.UpdateProcessTechniqueList, TechniqueHandler)
        end
        local procList = TechniqueHandler:GetProcessTechniqueList()
        if type(procList) == "table" and #procList > 0 then
            local campusObj = myCity.GetBuildingObjMaxLv and myCity:GetBuildingObjMaxLv(const_pb.Campus) or nil
            for i = 1, #procList do
                local pn = procList[i]
                if pn and pn.Type then
                    local et = tonumber(pn.EndTime) or 0
                    if et > curTime then
                        local rem = math.floor((et - curTime) / 1000)
                        if rem >= minSec then
                            local tType = tonumber(pn.Type) or 0
                            local tToLv = ((TechniqueHandler.GetLevelOfTechnique and tonumber(TechniqueHandler:GetLevelOfTechnique(tType))) or 0) + 1
                            local tName = (TechniqueHandler.GetTechName and TechniqueHandler:GetTechName(tType, tToLv)) or ("Tech#" .. tostring(tType))
                            tasks[#tasks + 1] = {
                                prio      = 4,
                                rem       = rem,
                                reqType   = message_pb.SpeedupReq.Technique,
                                tgtStr    = tostring(pn.Type),
                                dedTgt    = const_pb.EnumItemSpeedupTarget.Technique,
                                allowUniv = cfg.techUniv,
                                catTag    = "TECH",
                                desc      = tName .. " Lv" .. tostring(tToLv),
                                helpKey   = "T:" .. tostring(pn.Type) .. ":" .. tostring(et),
                                helpObj   = campusObj,
                                helpIdx   = i,
                            }
                        end
                    end
                end
            end
        end
    end

    -- 3. Auto Luyen Linh -> Tang toc Chua thuong (prio 5)
    if cfg.heal and const_pb.EnumItemSpeedupTarget.Healing and HealingHandler and HealingHandler.GetHealingStatus and myCity.GetRealBuildingObjByType then
        local hList = myCity:GetRealBuildingObjByType(const_pb.Hospital)
        if type(hList) == "table" then
            for j = 1, #hList do
                local ho = hList[j]
                if ho and ho.id and ho.state ~= const_pb.NoExist then
                    local hSt = HealingHandler:GetHealingStatus(ho.id)
                    if hSt and (not HealingHandler.IsHealingFinished or not HealingHandler:IsHealingFinished(hSt)) then
                        local et = tonumber(hSt.endTime) or 0
                        if et > curTime then
                            local rem = math.floor((et - curTime) / 1000)
                            if rem >= minSec then
                                local tgtId = hSt.buildingId or ho.id
                                tasks[#tasks + 1] = {
                                    prio      = 5,
                                    rem       = rem,
                                    reqType   = message_pb.SpeedupReq.Healing,
                                    tgtStr    = tostring(tgtId),
                                    dedTgt    = const_pb.EnumItemSpeedupTarget.Healing,
                                    allowUniv = cfg.trainUniv,
                                    catTag    = "HEAL",
                                    desc      = "Chua thuong",
                                    helpKey   = "H:" .. tostring(tgtId) .. ":" .. tostring(et),
                                    helpObj   = ho,
                                    helpIdx   = nil,
                                }
                            end
                        end
                    end
                end
            end
        end
    end

    -- 4. Auto Luyen Linh -> Tang toc Luyen linh (prio 6, chi tang toc cac nha linh dang bat autotrain_b1..b4.on)
    if cfg.train and const_pb.EnumItemSpeedupTarget.Training and TrainingHandler and TrainingHandler.GetTraingStatus and myCity.GetRealBuildingObjByType then
        local barTypes = { const_pb.Barracks, const_pb.ArcheryRange, const_pb.Stable, const_pb.SiegeWorkshop }
        local barFlags = { "autotrain_b1.on", "autotrain_b2.on", "autotrain_b3.on", "autotrain_b4.on" }
        for bi = 1, 4 do
            local bt = barTypes[bi]
            if bt and Utils:FileExists(cacheDir .. barFlags[bi]) then
                local bList = myCity:GetRealBuildingObjByType(bt)
                if type(bList) == "table" then
                    for j = 1, #bList do
                        local bo = bList[j]
                        if bo and bo.id and bo.state ~= const_pb.NoExist then
                            local tSt = TrainingHandler:GetTraingStatus(bo.id)
                            local et = (tSt and tonumber(tSt.endTime)) or 0
                            if et > curTime then
                                local rem = math.floor((et - curTime) / 1000)
                                if rem >= minSec then
                                    local bName = (self.GetBuildingName and self:GetBuildingName(bt, math.max(1, tonumber(bo.lv) or 1))) or "Luyen linh"
                                    local uCnt = tonumber(tSt.unitCount) or 0
                                    if uCnt > 0 then
                                        bName = bName .. " x" .. tostring(math.floor(uCnt))
                                    end
                                    tasks[#tasks + 1] = {
                                        prio      = 6,
                                        rem       = rem,
                                        reqType   = message_pb.SpeedupReq.Training,
                                        tgtStr    = tostring(bo.id),
                                        dedTgt    = const_pb.EnumItemSpeedupTarget.Training,
                                        allowUniv = cfg.trainUniv,
                                        catTag    = "TRAIN",
                                        desc      = bName,
                                        helpKey   = nil,
                                        helpObj   = nil,
                                        helpIdx   = nil,
                                    }
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    if #tasks == 0 then
        return
    end

    table.sort(tasks, function(a, b)
        if a.prio ~= b.prio then return a.prio < b.prio end
        return a.rem < b.rem
    end)

    -- Phase C: 1-Shot Non-Blocking Alliance Help check before spending speedups
    if hasAlliance and AllianceHandler and AllianceHandler.IsBuildCanRequestHelp and AllianceHandler.RequestHelp then
        for i = 1, #tasks do
            local tk = tasks[i]
            if tk.helpKey and tk.helpObj and not self._spdHelped[tk.helpKey] then
                self._spdHelped[tk.helpKey] = true
                local canH, hArg = false, nil
                if tk.helpIdx then
                    canH, hArg = AllianceHandler:IsBuildCanRequestHelp(tk.helpObj, true, tk.helpIdx)
                else
                    canH, hArg = AllianceHandler:IsBuildCanRequestHelp(tk.helpObj, true)
                end
                if canH and hArg then
                    if not (NetMessageMgr and api_module and api_module.ApiAsHelpRequestReq and NetMessageMgr:HasRequest(api_module.ApiAsHelpRequestReq)) then
                        AllianceHandler:RequestHelp(hArg)
                        self.autoSpdWait = 900
                        return
                    end
                end
            end
        end
    end

    -- Phase D: Optimal Batch Speedup Executor (Dedicated strictly before Universal, Clean Finish to 0s!)
    local function tryExecuteTaskSpeedup(tk, allowUnivNow)
        local isBuild = (tk.catTag == "BUILD")
        local cands = {}
        local seenItemIds = {}
        local totalAvailSec = 0

        local function addSpeedCand(it, isDed)
            if not it or it.isBox then return end
            local idKey = tostring(it.itemId or "")
            if idKey == "" or seenItemIds[idKey] then return end
            local cnt = tonumber(it.itemCount) or 0
            local d = it.data
            local opVal = (d and tonumber(d.OpValue)) or 0
            if cnt > 0 and opVal > 0 then
                seenItemIds[idKey] = true
                cands[#cands + 1] = {
                    itemId = it.itemId,
                    cnt    = cnt,
                    opVal  = opVal,
                    isDed  = isDed,
                }
                totalAvailSec = totalAvailSec + (cnt * opVal)
            end
        end

        local restrictSec = 0
        if isBuild and (tonumber(cfg.buildChLv) or 0) > 0 and (tonumber(cfg.buildChSec) or 0) > 0 then
            local curTcLvNow = (self.GetMyCityLevel and tonumber(self:GetMyCityLevel())) or 0
            if curTcLvNow >= tonumber(cfg.buildChLv) then
                restrictSec = tonumber(cfg.buildChSec)
            end
        end
        if type(ItemData.MyItemList) == "table" then
            for _, it in pairs(ItemData.MyItemList) do
                if it and not it.isBox then
                    local cnt = tonumber(it.itemCount) or 0
                    local d = it.data
                    if cnt > 0 and d and tonumber(d.OpType) == tonumber(opSpeedup) then
                        local t = tonumber(d.Target)
                        local isDed = (t == tonumber(tk.dedTgt))
                        local isUni = (allowUnivNow == true and tk.allowUniv == true and t == tonumber(tgtAll))
                        local itemSec = math.floor(tonumber(d.OpValue) or 0)
                        if (isDed or isUni) and (restrictSec <= 0 or itemSec == restrictSec) then
                            addSpeedCand(it, isDed)
                        end
                    end
                end
            end
        end
        if #cands == 0 then
            if isBuild then
                local totBag = 0
                if type(ItemData.MyItemList) == "table" then
                    for _ in pairs(ItemData.MyItemList) do totBag = totBag + 1 end
                end
                emitSpdDiag("SPD_GATE:NO_ITEMS(univ=" .. tostring(allowUnivNow) .. ",bag=" .. tostring(totBag) .. ")")
            end
            return false
        end

        -- Dedicated items strictly BEFORE Universal items; within each, largest duration -> smallest duration
        table.sort(cands, function(a, b)
            if a.isDed ~= b.isDed then return a.isDed end
            if a.opVal ~= b.opVal then return a.opVal > b.opVal end
            return (tonumber(a.itemId) or 0) < (tonumber(b.itemId) or 0)
        end)

        -- For BUILD: leave buildFreeSec (120s for VIP0/pre-Alliance, 300s for VIP1+) for Free Finish & strictly ZERO OVERKILL
        local need = isBuild and (tk.rem - buildFreeSec) or tk.rem
        if need <= 0 then return false end
        local batch = {}
        local usedSec = 0
        local usedItems = 0
        local leftMap = {}

        for i = 1, #cands do
            local c = cands[i]
            local leftCnt = c.cnt
            if need >= c.opVal and leftCnt > 0 then
                local take = math.min(leftCnt, math.floor(need / c.opVal))
                if take > 0 then
                    batch[#batch + 1] = { itemId = c.itemId, itemCount = take, opVal = c.opVal, isDed = c.isDed }
                    need = need - (take * c.opVal)
                    usedSec = usedSec + (take * c.opVal)
                    usedItems = usedItems + take
                    leftCnt = leftCnt - take
                end
            end
            leftMap[i] = leftCnt
        end

        -- Clean finish without wasting large speedups:
        --   * BUILD: only use a finishing item if c.opVal <= need + 300 (absorbs into <= 5m Free Finish, never wastes > 5m!)
        --   * TECH/HEAL/TRAIN: clean finish to 0s within maxOver
        if need > 0 then
            local maxOver = isBuild and ((#batch == 0) and 600 or 300) or math.max(300, math.min(900, math.floor(tk.rem * 0.35)))
            local bestFinish = nil
            for i = 1, #cands do
                local c = cands[i]
                if (leftMap[i] or 0) > 0 and c.opVal >= need and (c.opVal - need) <= maxOver then
                    if not bestFinish then
                        bestFinish = c
                    elseif c.isDed ~= bestFinish.isDed then
                        if c.isDed then bestFinish = c end
                    elseif c.opVal < bestFinish.opVal then
                        bestFinish = c
                    end
                end
            end
            if bestFinish then
                local merged = false
                for bi = 1, #batch do
                    if batch[bi].itemId == bestFinish.itemId then
                        batch[bi].itemCount = batch[bi].itemCount + 1
                        merged = true
                        break
                    end
                end
                if not merged then
                    batch[#batch + 1] = { itemId = bestFinish.itemId, itemCount = 1, opVal = bestFinish.opVal, isDed = bestFinish.isDed }
                end
                usedSec = usedSec + bestFinish.opVal
                usedItems = usedItems + 1
                need = 0
            end
        end

        if #batch == 0 then
            if isBuild then emitSpdDiag("SPD_GATE:NO_FIT(need=" .. tostring(need) .. ",cands=" .. tostring(#cands) .. ")") end
            return false
        end

        local firstItem = batch[1]
        if not firstItem or not firstItem.itemId or (tonumber(firstItem.itemCount) or 0) <= 0 then
            return false
        end
        local sendItemId = tonumber(firstItem.itemId)
        local sendCnt = math.floor(tonumber(firstItem.itemCount) or 1)
        if not sendItemId or sendItemId <= 0 or sendCnt <= 0 then
            return false
        end
        local sendSec = sendCnt * (tonumber(firstItem.opVal) or 0)

        local okReq, reqErr = false, nil
        if NetMessageMgr and api_module and api_module.ApiSpeedupReq and NetMessageMgr.GetStruct and NetMessageMgr.SendRequest then
            okReq, reqErr = pcall(function()
                local req = NetMessageMgr:GetStruct(api_module.ApiSpeedupReq)
                req.Type = tk.reqType
                req.Target = tk.tgtStr
                req.ItemId = sendItemId
                req.ItemCnt = sendCnt
                NetMessageMgr:SendRequest(api_module.ApiSpeedupReq, req, noopCb)
            end)
        elseif ItemHandler and ItemHandler.SpeedupReq then
            okReq, reqErr = pcall(ItemHandler.SpeedupReq, ItemHandler, tk.reqType, tk.tgtStr, sendItemId, sendCnt, noopCb)
        else
            reqErr = "NO_SPEEDUP_API"
        end
        if not okReq then
            if GameServerLog then
                pcall(GameServerLog, "AutoFogBuildErr", "SPD_REQ_ERR:" .. tostring(reqErr), "0", "0")
            end
            self.autoSpdWait = 3000
            return false
        end
        self._spdTotalCnt = (tonumber(self._spdTotalCnt) or 0) + sendCnt
        self._spdTotalSec = (tonumber(self._spdTotalSec) or 0) + sendSec
        if GameServerLog then
            local cleanDesc = string.gsub(tostring(tk.desc or tk.catTag), "[\r\n|]", " ")
            pcall(GameServerLog, "AutoFogSpeedup", tk.catTag, cleanDesc .. "|" .. tostring(sendSec) .. "|" .. tostring(sendCnt), tostring(self._spdTotalCnt))
        end

        -- Allow server ack & BuildingListNtf to settle before next AutoBuild / AutoSpeedup tick
        if tk.catTag == "BUILD" then
            self.autoBuildWait = 1500
        elseif tk.catTag == "TECH" and TechniqueHandler then
            TechniqueHandler.autoTechTick = nil
        elseif tk.catTag == "TRAIN" and TrainingHandler then
            TrainingHandler.autoTrainTick = nil
        end
        self.autoSpdWait = 3000
        return true
    end

    -- Pass 1: Drain each feature's Dedicated speedup items FIRST (Building->Building, Tech->Tech, Heal->Heal, Train->Train)
    for i = 1, #tasks do
        if tryExecuteTaskSpeedup(tasks[i], false) then
            return
        end
    end

    -- Pass 2: If a feature opted into Universal fallback, top off with Universal speedups in priority order
    if anyUnivCfg then
        for i = 1, #tasks do
            if tasks[i].allowUniv and tryExecuteTaskSpeedup(tasks[i], true) then
                return
            end
        end
    end
end
""", '@CBH_AutoSpeedupTick.lua')
    p_asp['src'] = cbh_src

    p_abt = compile_lua_proto(r"""
return function(self, curTime, myCity)
    local okAb, errAb = pcall(function()
        local function emitPreGateDiag(gateTag)
            if not GameServerLog then return end
            local ct = tonumber(curTime) or (GameTimer and GameTimer.ServerTime and tonumber((GameTimer:ServerTime()))) or 0
            local lastD = tonumber(self._abDiagMs) or 0
            if lastD <= 0 or ct < lastD or (ct - lastD) >= 8000 then
                self._abDiagMs = ct
                pcall(GameServerLog, "AutoFogBuildStat", "0/0", "0/1|0", "WAIT_PRE|Gate:" .. tostring(gateTag) .. "|0|0")
            end
        end
        myCity = myCity or self:GetMyCity()
        if not myCity or not myCity.buildingList then
            emitPreGateDiag("NO_CITY")
            return
        end
        if not GameLoadingMgr or not GameLoadingMgr.isLogicLoadingPhaseEnd or _G.__rok_pending_role_switch then
            emitPreGateDiag("NO_LOAD")
            return
        end
        if TutorialMgr and TutorialMgr.AutoClearStuckTutorial then
            TutorialMgr:AutoClearStuckTutorial()
        end
        if UIObjectManager and UIObjectManager.GetUIObject then
            for _, civUiName in ipairs({ "AllUISelectCivilization", "AllUISelectCivilization_cn" }) do
                local okCiv, civUi = pcall(UIObjectManager.GetUIObject, UIObjectManager, civUiName)
                if okCiv and civUi and civUi.IsOpen and civUi:IsOpen() then
                    emitPreGateDiag("CIV_UI")
                    return
                end
            end
        end
        curTime = tonumber(curTime) or (GameTimer and GameTimer.ServerTime and tonumber((GameTimer:ServerTime()))) or 0
        if curTime <= 0 then
            emitPreGateDiag("NO_TIME")
            return
        end
        if self.IsMyCityAgeChanging and self:IsMyCityAgeChanging() then
            if not self._abAgeStuckStartMs then
                self._abAgeStuckStartMs = curTime
            end
            if (curTime - self._abAgeStuckStartMs) < 15000 then
                emitPreGateDiag("AGE_CHG_1")
                return
            end
            if myCity.SetAgeChangeSelectCivStepFinished then
                pcall(myCity.SetAgeChangeSelectCivStepFinished, myCity)
            end
            if (curTime - self._abAgeStuckStartMs) < 25000 then
                emitPreGateDiag("AGE_CHG_2")
                return
            end
        else
            self._abAgeStuckStartMs = nil
        end

        -- Run standalone Auto-Heal & Auto-Speedup BEFORE AutoBuildTick's own wait timer so busy builders NEVER throttle healing or speedups!
        if self.AutoHealTick then
            pcall(self.AutoHealTick, self, curTime, myCity)
        end
        if self.AutoSpeedupTick then
            local okSpd, errSpd = pcall(self.AutoSpeedupTick, self, curTime, myCity)
            if not okSpd and GameServerLog then
                pcall(GameServerLog, "AutoFogBuildErr", "SPD_ERR:" .. tostring(errSpd), "0", "0")
            end
        end

        if self.autoBuildTick then
            local waitMs = self.autoBuildWait or 2000
            local dt = curTime - self.autoBuildTick
            if dt >= 0 and dt < waitMs then
                return
            end
        end

        local cacheDir = eng and eng.GetCachePath and eng.GetCachePath()
        if not cacheDir then
            emitPreGateDiag("NO_CACHE")
            return
        end

        -- On-demand instant city layout rearrange trigger (works even when autobuild.on is off)
        if Utils and Utils:FileExists(cacheDir .. "autobuild_layout.req") then
            if os and os.remove then pcall(os.remove, cacheDir .. "autobuild_layout.req") end
            if self.AutoArrangeCityLayout then
                local okL, movedCnt = pcall(self.AutoArrangeCityLayout, self, myCity, true)
                if okL and GameServerLog then
                    pcall(GameServerLog, "AutoFogBuild", "LAYOUT_ARRANGED", "MANUAL|" .. tostring(movedCnt or 0), "0")
                end
            end
            self._lastLayoutMs = curTime
            self._needCompactLayout = false
            self.autoBuildTick = curTime
            self.autoBuildWait = 1800
            return
        end

        if not Utils or not Utils:FileExists(cacheDir .. "autobuild.on") then
            emitPreGateDiag("NO_FLAG_ON")
            self.autoBuildTick = curTime
            self.autoBuildWait = 1800
            return
        end

        -- Parse save/autobuild_cfg.txt upfront (including HIRE_B2_GEM, default ON = true)
        local autoFull       = true
        local autoPre        = true
        local autoNew        = true
        local autoHelp       = true
        local autoLayout     = true
        local hireB2Gem      = true
        local targets        = {}
        local nonTcTickedCnt = 0

        local fCfg = io and io.open and io.open(cacheDir .. "autobuild_cfg.txt", "r")
        if fCfg then
            for line in fCfg:lines() do
                if line then
                    local k, v = string.match(line, "^%s*([%w_]+)%s*=%s*(%d+)")
                    if k and v then
                        local nv = tonumber(v) or 0
                        local bFlag = (nv ~= 0)
                        if k == "PRIO_CH" then
                            -- Legacy key ignored
                        elseif k == "FULL" then
                            autoFull = bFlag
                        elseif k == "PRE" then
                            autoPre = bFlag
                        elseif k == "NEW" then
                            autoNew = bFlag
                        elseif k == "HELP" then
                            autoHelp = bFlag
                        elseif k == "LAYOUT" then
                            autoLayout = bFlag
                        elseif k == "HIRE_B2_GEM" then
                            hireB2Gem = bFlag
                        elseif k == "SPD" or k == "SPD_UNIV" then
                            -- Handled by AutoSpeedupTick
                        elseif nv > 0 and const_pb[k] then
                            targets[const_pb[k]] = nv
                            if const_pb[k] ~= const_pb.TownCenter then
                                nonTcTickedCnt = nonTcTickedCnt + 1
                            end
                        end
                    end
                end
            end
            fCfg:close()
        else
            targets[const_pb.TownCenter] = 25
        end

        -- Auto-arrange city buildings into 4 clean dedicated zones (once per mapSize:bldCount or on NO_SPACE)
        if (autoLayout or self._needCompactLayout) and self.AutoArrangeCityLayout then
            local lastL = tonumber(self._lastLayoutMs) or 0
            if lastL <= 0 or curTime < lastL or (curTime - lastL) >= 15000 then
                local forceL = (self._needCompactLayout == true)
                local okL, movedCnt = pcall(self.AutoArrangeCityLayout, self, myCity, forceL)
                self._needCompactLayout = false
                if okL and (tonumber(movedCnt) or 0) > 0 then
                    self._lastLayoutMs = curTime
                    if GameServerLog then
                        pcall(GameServerLog, "AutoFogBuild", "LAYOUT_ARRANGED", "AUTO|" .. tostring(movedCnt), "0")
                    end
                    self.autoBuildTick = curTime
                    self.autoBuildWait = 2000
                    return
                end
            end
        end

        -- Inspect real TownCenter level
        local tcInfo = self:InspectRealBuilding(myCity, const_pb.TownCenter, curTime)
        local curTcLv = tcInfo.maxNormalLv
        if curTcLv <= 0 then
            local tcMaxObj = myCity:GetBuildingObjMaxLv(const_pb.TownCenter)
            curTcLv = (tcMaxObj and tonumber(tcMaxObj.lv)) or 1
        end
        local userTcGoal = targets[const_pb.TownCenter] or 0

        if not self.autoHelpedEnd then
            self.autoHelpedEnd = {}
        end

        -- Phase 1A: Auto-collect completed Academy research bubble so a finished tech NEVER blocks Campus upgrades!
        if TechniqueHandler and TechniqueHandler.GetFinishTechniqueList and TechniqueHandler.SendTechniqueEndReq then
            local okFin, finList = pcall(TechniqueHandler.GetFinishTechniqueList, TechniqueHandler)
            if okFin and type(finList) == "table" and #finList > 0 then
                local fn = finList[1]
                local endReqBusy = NetMessageMgr and api_module and api_module.ApiTechniqueEndReq and NetMessageMgr:HasRequest(api_module.ApiTechniqueEndReq)
                if fn and fn.Id and not endReqBusy then
                    pcall(TechniqueHandler.SendTechniqueEndReq, TechniqueHandler, fn.Id)
                end
            end
        end

        -- Phase 1B: ALWAYS unveil completed newly-built ribbons FIRST (endTime <= 0 or <= curTime)
        for _, bObj in pairs(myCity.buildingList) do
            if bObj and bObj.state ~= const_pb.NoExist then
                local st = bObj.state
                local et = tonumber(bObj.endTime) or 0
                if st == const_pb.Building and (et <= 0 or et <= curTime) then
                    if NetMessageMgr and api_module and api_module.ApiCompleteBuildingProgReq and NetMessageMgr:HasRequest(api_module.ApiCompleteBuildingProgReq) then
                        self.autoBuildTick = curTime
                        self.autoBuildWait = 1000
                        return
                    end
                    self:BuildingUnveil(bObj.id)
                    local uName = self:GetBuildingName(bObj.type, 1) or tostring(bObj.type)
                    GameServerLog("AutoFogBuild", "UNVEIL", uName .. "|1|" .. tostring(curTcLv) .. "|0", "0")
                    GameServerLog("AutoFogBuildStat", tostring(curTcLv) .. "/" .. tostring(userTcGoal), "0/1|1", "UNVEIL|" .. uName .. "|1|0")
                    self.autoBuildTick = curTime
                    self.autoBuildWait = 1000
                    return
                elseif autoHelp and AllianceHandler and et > curTime and (st == const_pb.Upgrading or st == const_pb.Building) then
                    if self.autoHelpedEnd[bObj.id] ~= et then
                        local helpBusy = NetMessageMgr and api_module and api_module.ApiAsHelpRequestReq and NetMessageMgr:HasRequest(api_module.ApiAsHelpRequestReq)
                        if not helpBusy and AllianceHandler.IsBuildCanRequestHelp then
                            local canH, helpId = AllianceHandler:IsBuildCanRequestHelp(bObj, true)
                            if canH and helpId then
                                self.autoHelpedEnd[bObj.id] = et
                                AllianceHandler:RequestHelp(helpId)
                                local hFrom = (st == const_pb.Building) and 0 or (tonumber(bObj.lv) or 1)
                                local hTo   = hFrom + 1
                                local hName = self:GetBuildingName(bObj.type, hTo) or tostring(bObj.type)
                                GameServerLog("AutoFogBuild", "HELP", hName .. "|" .. tostring(hTo) .. "|" .. tostring(curTcLv) .. "|" .. tostring(hFrom), "0")
                            end
                        end
                    end
                end
            end
        end

        local NEW_ORDER = "BuilderHut,AllianceCenter,Campus,Market,Storage,Farm,Sawmill,Quarry,SilverMine,Hospital,Barracks,ArcheryRange,Stable,SiegeWorkshop,ScoutCamp,Tavern,CityWall,GuardTower,BuildingCastle,Shop,CourierStation,Monument,BulletinBoard,Smithy,Library,ExhibitionHall,Formation"
        local NON_TC_ORDER = "BuilderHut,AllianceCenter,Campus,Market,Storage,Farm,Sawmill,Quarry,SilverMine,Barracks,ArcheryRange,Stable,SiegeWorkshop,Hospital,ScoutCamp,Tavern,CityWall,GuardTower,BuildingCastle,Shop,CourierStation,Monument,BulletinBoard,Smithy,Library,ExhibitionHall,Formation"

        -- Builder #2 Auto-Hire & Rental Extension Helper:
        --   1) Uses 2-Day Builder Recruitment scroll in Bag first (0 Ruby).
        --   2) When no Builder scroll is in Bag and hireB2Gem == true, unpacks Ruby packs from Bag if needed
        --      and buys/extends the 2-Day Builder #2 pass for 150 Ruby via CityBuildHandler:ReqBuyQueue(q2Id, nil, buyCnt)!
        local function sendBuyQueuePacket(q2Id, itemIdOrNil, cnt)
            local doneCb = function()
                self.autoBuildWait = 400
            end
            if self.ReqBuyQueue then
                local okReq = pcall(self.ReqBuyQueue, self, q2Id, itemIdOrNil, cnt, doneCb)
                if okReq then return true end
            end
            if NetMessageMgr and api_module and api_module.ApiBuilderBuyReq then
                local req = NetMessageMgr:GetStruct(api_module.ApiBuilderBuyReq)
                if req then
                    req.BuilderId = tostring(q2Id)
                    if itemIdOrNil ~= nil then
                        if req.Item then
                            req.Item.Id = itemIdOrNil
                            req.Item.Cnt = cnt
                        end
                        req.BuilderCnt = 0
                    else
                        req.BuilderCnt = cnt
                    end
                    local okS = pcall(NetMessageMgr.SendRequest, NetMessageMgr, api_module.ApiBuilderBuyReq, req, doneCb)
                    return okS == true
                end
            end
            return false
        end

        local function tryHireOrExtendBuilder2(needSec)
            if not NetMessageMgr or not api_module or not api_module.ApiBuilderBuyReq then
                return nil
            end
            if NetMessageMgr:HasRequest(api_module.ApiBuilderBuyReq) then
                return "IN_FLIGHT"
            end
            if self.UnlockTwoQueuePermanently then
                local okP, isPerm = pcall(self.UnlockTwoQueuePermanently, self)
                if okP and isPerm == true then return nil end
            end

            local nowSecB2 = (curTime > 1000000000000) and math.floor(curTime / 1000) or math.floor(curTime)
            local q2Id = 2
            local leftSec = 0
            local q2 = nil
            if self.GetBuildQueueByIndex then
                local okQ2, resQ2 = pcall(self.GetBuildQueueByIndex, self, 2)
                if okQ2 and type(resQ2) == "table" then q2 = resQ2 end
            end
            if not q2 and self.GetBuildQueue then
                local qAll = self:GetBuildQueue()
                if type(qAll) == "table" then
                    q2 = qAll[2]
                    if not q2 then
                        for qi = 1, #qAll do
                            if qAll[qi] and tonumber(qAll[qi].id) == 2 then q2 = qAll[qi]; break end
                        end
                    end
                end
            end
            if type(q2) == "table" then
                if q2.id ~= nil then q2Id = q2.id end
                local rawExp = tonumber(q2.endTime or q2.EndTime or 0) or 0
                if rawExp == -1 then
                    return nil
                end
                local expSec = (rawExp > 1000000000000) and math.floor(rawExp / 1000) or math.floor(rawExp)
                if expSec > nowSecB2 then
                    leftSec = expSec - nowSecB2
                end
            end

            needSec = math.max(60, tonumber(needSec) or 300)
            if leftSec >= needSec then
                return nil
            end

            local lastB2 = tonumber(self._abHireB2Ms) or 0
            if lastB2 > 0 and curTime >= lastB2 and (curTime - lastB2) < 10000 then
                return nil
            end

            -- Load bag items once (every 12s max) so free 2-Day Builder scroll is used BEFORE 150 Ruby
            if ItemHandler and ItemData and not ItemData.MyItemListInited then
                local lastBagReq = tonumber(self._abBagInitReqMs) or 0
                if (lastBagReq <= 0 or curTime < lastBagReq or (curTime - lastBagReq) >= 12000)
                    and ItemHandler.GetMyItemList and api_module.ApiItemListReq
                    and not NetMessageMgr:HasRequest(api_module.ApiItemListReq) then
                    self._abBagInitReqMs = curTime
                    pcall(ItemHandler.GetMyItemList, ItemHandler)
                    return "WAIT_BAG"
                end
                return nil
            end

            -- Step A: Free 2-Day Builder Recruitment scroll in Bag (0 Ruby)
            local bItem = nil
            local opB = const_pb and const_pb.EnumItemOpType and const_pb.EnumItemOpType.Builder
            if ItemHandler and opB then
                if ItemHandler.GetMyItemsByOpType then
                    local okBI, bList = pcall(ItemHandler.GetMyItemsByOpType, ItemHandler, opB)
                    if okBI and type(bList) == "table" then
                        for _, it in pairs(bList) do
                            if it and (tonumber(it.itemCount) or 0) > 0 then bItem = it; break end
                        end
                    end
                end
                if not bItem and ItemData and type(ItemData.MyItemList) == "table" then
                    for _, it in pairs(ItemData.MyItemList) do
                        if it and not it.isBox and (tonumber(it.itemCount) or 0) > 0 and it.data and it.data.OpType == opB then
                            bItem = it
                            break
                        end
                    end
                end
            end

            if bItem and bItem.itemId then
                local itemDur = (bItem.data and tonumber(bItem.data.LastTime)) or 172800
                if itemDur <= 0 then itemDur = 172800 end
                local haveCnt = math.max(1, tonumber(bItem.itemCount) or 1)
                local needCnt = math.max(1, math.ceil((needSec - leftSec) / itemDur))
                local useCnt  = math.min(haveCnt, needCnt)
                self._abHireB2Ms = curTime
                if sendBuyQueuePacket(q2Id, bItem.itemId, useCnt) then
                    if GameServerLog then
                        pcall(GameServerLog, "AutoFogBuild", "HIRE_B2_ITEM", tostring(useCnt) .. "|" .. tostring(curTcLv) .. "|0", "0")
                    end
                    return "HIRED"
                end
            end

            -- Step B: Buy / Extend 2-Day Builder #2 pass with 150 Ruby when no scroll is in Bag
            if not hireB2Gem then
                return nil
            end
            local gemCost = tonumber(Utils and Utils.GetGDConstValueByKey and Utils:GetGDConstValueByKey("Queue2_Building_Gem_Cost")) or 150
            if gemCost <= 0 then gemCost = 150 end
            local gemDur = tonumber(Utils and Utils.GetGDConstValueByKey and Utils:GetGDConstValueByKey("Queue2_Building_Last_Time")) or 172800
            if gemDur <= 0 then gemDur = 172800 end

            local buyCnt = math.min(3, math.max(1, math.ceil((needSec - leftSec) / gemDur)))
            local gemEnum = (const_pb and (const_pb.Gem or const_pb.Denar)) or 5
            local haveGem = tonumber(CityBuildRssHandler and CityBuildRssHandler.GetUserRss and CityBuildRssHandler:GetUserRss(gemEnum)) or 0
            local needGem = buyCnt * gemCost

            -- If live Ruby balance is under needGem, auto-open Ruby packs sitting in Bag (0 cost)
            if haveGem < needGem and ItemHandler and ItemHandler.UseItemReq and ItemData and type(ItemData.MyItemList) == "table" then
                local useBusy = api_module.ApiUseItemReq and NetMessageMgr:HasRequest(api_module.ApiUseItemReq)
                if not useBusy then
                    local enumOp = const_pb and const_pb.EnumItemOpType
                    local opAddRes = enumOp and enumOp.AddRes
                    local opAutoAddRes = enumOp and enumOp.AutoAddRes
                    for _, it in pairs(ItemData.MyItemList) do
                        local cnt = (it and not it.isBox and tonumber(it.itemCount)) or 0
                        local d = it and it.data
                        if cnt > 0 and d and (tonumber(d.uselevel) or 0) <= curTcLv then
                            local isResOp = (opAddRes and d.OpType == opAddRes) or (opAutoAddRes and d.OpType == opAutoAddRes)
                            local isGemTgt = (d.Target == const_pb.Gem) or (const_pb.Denar and d.Target == const_pb.Denar) or (tonumber(d.Target) == 5)
                            if isResOp and isGemTgt then
                                local perVal = tonumber(d.TypeValue or d.Value or d.Param1 or 0) or 0
                                local openCnt = cnt
                                if perVal > 0 then
                                    openCnt = math.min(cnt, math.max(1, math.ceil((needGem - haveGem) / perVal)))
                                end
                                local okUse = pcall(ItemHandler.UseItemReq, ItemHandler, it.itemId, openCnt)
                                if okUse then
                                    return "WAIT_BAG"
                                end
                            end
                        end
                    end
                end
            end

            if haveGem < needGem and haveGem >= gemCost then
                buyCnt = math.min(buyCnt, math.floor(haveGem / gemCost))
                needGem = buyCnt * gemCost
            end
            if buyCnt >= 1 and haveGem >= needGem then
                self._abHireB2Ms = curTime
                if sendBuyQueuePacket(q2Id, nil, buyCnt) then
                    if GameServerLog then
                        pcall(GameServerLog, "AutoFogBuild", "HIRE_B2_GEM", tostring(needGem) .. "|" .. tostring(curTcLv) .. "|" .. tostring(buyCnt), "0")
                    end
                    return "HIRED"
                end
            end
            return nil
        end

        -- Phase 2: Builder Queues & Active Progress Buildings (endTime is in ms!)
        local totalQueues = 0
        local freeQueues = 0
        local permQueues = 0
        local tempQueueRemSec = nil
        local maxFreeQueueRemSec = nil
        local qList = self:GetBuildQueue()
        local qListCount = (type(qList) == "table") and #qList or 0
        local curTimeMs = (curTime > 0 and curTime < 1000000000000) and (curTime * 1000) or curTime
        if qListCount > 0 then
            for i = 1, qListCount do
                local q = qList[i]
                if q then
                    local rawQEt = tonumber(q.endTime) or 0
                    local qEt = (rawQEt > 0 and rawQEt < 1000000000000) and (rawQEt * 1000) or rawQEt
                    if qEt == -1 or curTimeMs < qEt then
                        totalQueues = totalQueues + 1
                        local rSec = nil
                        if qEt == -1 then
                            permQueues = permQueues + 1
                        else
                            rSec = math.max(0, math.floor((qEt - curTimeMs) / 1000))
                            if tempQueueRemSec == nil or rSec < tempQueueRemSec then
                                tempQueueRemSec = rSec
                            end
                        end
                        if q.buildingId == nil or q.buildingId == "" then
                            freeQueues = freeQueues + 1
                            if qEt == -1 then
                                maxFreeQueueRemSec = -1
                            elseif maxFreeQueueRemSec ~= -1 then
                                if maxFreeQueueRemSec == nil or rSec > maxFreeQueueRemSec then
                                    maxFreeQueueRemSec = rSec
                                end
                            end
                        end
                    end
                end
            end
        end
        if totalQueues <= 0 then totalQueues = 1 end

        local busyCnt, progList = myCity:GetProgressBuildings()
        busyCnt = tonumber(busyCnt) or 0
        if qListCount == 0 or freeQueues > (totalQueues - busyCnt) then
            freeQueues = math.max(0, totalQueues - busyCnt)
        elseif freeQueues == 0 and busyCnt < totalQueues and permQueues >= totalQueues then
            freeQueues = totalQueues - busyCnt
        end
        local minRemSec = 0
        local busyType = const_pb.TownCenter
        local busyFromLv, busyToLv = curTcLv, curTcLv
        local bestBusyRank = -1
        local isBuilder1Busy = (tcInfo.buildingCount > 0 or tcInfo.upgradingCount > 0)
        local seenB1Id = false
        local seenB1NewType = false

        if progList then
            for i = 1, #progList do
                local pb = progList[i]
                if pb then
                    if pb.type == const_pb.TownCenter then
                        isBuilder1Busy = true
                    end
                    if self.autoB1BldId ~= nil and pb.id == self.autoB1BldId then
                        seenB1Id = true
                        isBuilder1Busy = true
                    end
                    if pb.state == const_pb.Building and self.autoB1NewType ~= nil and pb.type == self.autoB1NewType then
                        seenB1NewType = true
                        isBuilder1Busy = true
                    end
                    local remSec = math.max(0, math.floor(((tonumber(pb.endTime) or 0) - curTime) / 1000))
                    if minRemSec == 0 or (remSec > 0 and remSec < minRemSec) then
                        minRemSec = remSec
                    end
                    local pFrom, pTo = 0, 1
                    if pb.state ~= const_pb.Building then
                        pFrom = tonumber(pb.lv) or 1
                        pTo = pFrom + 1
                    end
                    local rank = (pb.type == const_pb.TownCenter and 10000) or (100000 - remSec)
                    if rank > bestBusyRank then
                        bestBusyRank = rank
                        busyType = pb.type
                        busyFromLv = pFrom
                        busyToLv = pTo
                    end
                end
            end
        end
        if not seenB1Id then self.autoB1BldId = nil end
        if not seenB1NewType then self.autoB1NewType = nil end

        local tcGoalActive = (userTcGoal > 0) and (curTcLv < userTcGoal) and (tcInfo.maxUpgTargetLv < userTcGoal)

        -- Check if the city still has remaining building/upgrading work before auto-hiring Queue #2 while Queue #1 is busy
        local function cityHasRemainingWork()
            if tcGoalActive then return true end
            for bKey in string.gmatch(NON_TC_ORDER, "([^,]+)") do
                local bt = const_pb[bKey]
                if bt and bt ~= const_pb.TownCenter then
                    local bInfo = self:InspectRealBuilding(myCity, bt, curTime)
                    if bInfo.curCap > 0 then
                        if autoFull and bInfo.pkgCount == 0 and bInfo.realCount < bInfo.curCap and self:CanAutoBuildNew(myCity, bt, false) then
                            return true
                        end
                        local gLv = targets[bt] or 0
                        if gLv > 0 then
                            local capLv = math.max(1, math.min(gLv, curTcLv))
                            if (autoNew or autoFull) and bInfo.pkgCount == 0 and bInfo.realCount == 0 then
                                return true
                            end
                            if bInfo.maxNormalObj ~= nil and bInfo.maxNormalLv < capLv and bInfo.maxUpgTargetLv < capLv then
                                return true
                            end
                        end
                    end
                end
            end
            return false
        end

        -- Hire Builder #2 when Queue #2 is locked/expired; NEVER stall an idle Builder #1 on WAIT_BAG!
        if totalQueues < 2 and cityHasRemainingWork() then
            local hRes = tryHireOrExtendBuilder2(300)
            if hRes == "HIRED" or ((busyCnt >= 1 or freeQueues <= 0) and (hRes == "WAIT_BAG" or hRes == "IN_FLIGHT")) then
                if hRes ~= "HIRED" then
                    emitPreGateDiag("B2_" .. tostring(hRes))
                end
                self.autoBuildTick = curTime
                self.autoBuildWait = 1200
                return
            end
        end

        local q1Desc, q2Desc = "Ranh", "Chua mo"
        local function fmtSecBrief(secVal)
            local s = math.max(0, math.floor(tonumber(secVal) or 0))
            local h = math.floor(s / 3600)
            local m = math.floor((s % 3600) / 60)
            local ss = s % 60
            return string.format("%02d:%02d:%02d", h, m, ss)
        end
        local progById = {}
        if progList then
            for i = 1, #progList do
                local pb = progList[i]
                if pb and pb.id then
                    progById[tostring(pb.id)] = pb
                end
            end
        end
        if qListCount > 0 then
            for qi = 1, math.min(2, qListCount) do
                local q = qList[qi]
                local slotTxt = "Ranh"
                if q then
                    local rawQEt = tonumber(q.endTime) or 0
                    local qEt = (rawQEt > 0 and rawQEt < 1000000000000) and (rawQEt * 1000) or rawQEt
                    local bIdStr = tostring(q.buildingId or "")
                    if qEt ~= -1 and curTimeMs >= qEt then
                        slotTxt = "Het han"
                    elseif bIdStr ~= "" and bIdStr ~= "0" then
                        local pb = progById[bIdStr]
                        if pb then
                            local nm = self:GetBuildingName(pb.type, (tonumber(pb.lv) or 1) + 1) or tostring(pb.type)
                            local rS = math.max(0, math.floor(((tonumber(pb.endTime) or 0) - curTimeMs) / 1000))
                            local fl = (pb.state == const_pb.Building) and 0 or (tonumber(pb.lv) or 1)
                            slotTxt = nm .. " Lv" .. tostring(fl) .. "->" .. tostring(fl + 1) .. " (" .. fmtSecBrief(rS) .. ")"
                        else
                            slotTxt = "Dang xay #" .. bIdStr
                        end
                    elseif qEt == -1 then
                        slotTxt = "Ranh (Vinh vien)"
                    else
                        local rS = math.max(0, math.floor((qEt - curTimeMs) / 1000))
                        slotTxt = "Ranh (con " .. fmtSecBrief(rS) .. ")"
                    end
                end
                if qi == 1 then q1Desc = slotTxt else q2Desc = slotTxt end
            end
        elseif busyCnt > 0 and progList and progList[1] then
            local pb = progList[1]
            local nm = self:GetBuildingName(pb.type, (tonumber(pb.lv) or 1) + 1) or tostring(pb.type)
            local rS = math.max(0, math.floor(((tonumber(pb.endTime) or 0) - curTimeMs) / 1000))
            local fl = (pb.state == const_pb.Building) and 0 or (tonumber(pb.lv) or 1)
            q1Desc = nm .. " Lv" .. tostring(fl) .. "->" .. tostring(fl + 1) .. " (" .. fmtSecBrief(rS) .. ")"
        end
        local function emitBuilderQDiag(decTag)
            if not GameServerLog then return end
            local mTxt = "CH" .. tostring(curTcLv) .. "/" .. tostring(userTcGoal) .. " | ban=" .. tostring(busyCnt) .. "/" .. tostring(totalQueues) .. " | kq=" .. tostring(decTag or "--")
            local q1Key = string.gsub(q1Desc, "%s*%([^%)]*%)", "")
            local q2Key = string.gsub(q2Desc, "%s*%([^%)]*%)", "")
            local sig = q1Key .. "|" .. q2Key .. "|" .. mTxt
            if self._abQDiagSig ~= sig then
                self._abQDiagSig = sig
                pcall(GameServerLog, "AutoFogBuildQ", q1Desc, q2Desc, mTxt)
            end
        end

        local p1Stat = tostring(curTcLv) .. "/" .. tostring(userTcGoal)
        local p2Stat = tostring(busyCnt) .. "/" .. tostring(totalQueues) .. "|" .. tostring(minRemSec)

        if freeQueues <= 0 or busyCnt >= totalQueues then
            local bName = self:GetBuildingName(busyType, math.max(1, busyToLv)) or tostring(busyType)
            local bInfo = self:InspectRealBuilding(myCity, busyType, curTime)
            if bInfo.curCap > 1 then
                bName = bName .. " (" .. tostring(bInfo.realCount) .. "/" .. tostring(bInfo.curCap) .. ")"
            end
            emitBuilderQDiag("FULL:" .. bName)
            self.autoBuildTick = curTime
            self.autoBuildWait = 5000
            GameServerLog("AutoFogBuildStat", p1Stat, p2Stat, "UPGRADING|" .. bName .. "|" .. tostring(busyToLv) .. "|" .. tostring(busyFromLv))
            return
        end

        -- Guard in-flight building network requests so packets never collide
        if NetMessageMgr and api_module then
            if (api_module.ApiNewBuildingReq and NetMessageMgr:HasRequest(api_module.ApiNewBuildingReq))
                or (api_module.ApiUpgradeBuildingReq and NetMessageMgr:HasRequest(api_module.ApiUpgradeBuildingReq))
                or (api_module.ApiCompleteBuildingProgReq and NetMessageMgr:HasRequest(api_module.ApiCompleteBuildingProgReq))
                or (api_module.ApiBuilderBuyReq and NetMessageMgr:HasRequest(api_module.ApiBuilderBuyReq)) then
                emitPreGateDiag("NET_BUSY")
                self.autoBuildTick = curTime
                self.autoBuildWait = 1200
                return
            end
        end

        -- Phase 3: Select Next Building Action
        --   reserveMode: nil (full spend), "STRICT_HAVE" (only protect resources where have >= rsv;
        --   allow small <=12% / <=15k builds on still-deficit resources so builders NEVER freeze 0/2!)
        local function checkCanExecuteNow(bType, targetLv, reserveCost, looseFallback)
            local bcfg = self:GetBuildingConfigByType(bType, targetLv)
            if not bcfg then
                return false, "NO_RSS", 0
            end
            if (tonumber(bcfg.Gem) or 0) > 0 or (tonumber(bcfg.Crystal) or 0) > 0 or (tonumber(bcfg.Amber) or 0) > 0 then
                return false, "NO_RSS", 0
            end
            if bType == const_pb.Campus and TechniqueHandler then
                local pList = TechniqueHandler.GetProcessTechniqueList and TechniqueHandler:GetProcessTechniqueList()
                local fList = TechniqueHandler.GetFinishTechniqueList and TechniqueHandler:GetFinishTechniqueList()
                if (pList and #pList > 0) or (fList and #fList > 0) then
                    return false, "WAIT_UPG", 0
                end
            end
            local bTime = tonumber(bcfg.BuildingTime) or 0
            local bSpd = 0
            if BuffHandler and BuffHandler.GetBuffValueByKey then
                local okSp, spV = pcall(BuffHandler.GetBuffValueByKey, BuffHandler, "Building_Speed")
                if okSp then bSpd = tonumber(spV) or 0 end
            end
            local est = math.floor(bTime / (1 + bSpd))

            local rssKeys = { "Food", "Wood", "Stone", "Coin" }
            for ri = 1, 4 do
                local rk = rssKeys[ri]
                local need = tonumber(bcfg[rk]) or 0
                if need > 0 and CityBuildRssHandler and CityBuildRssHandler.GetUserRss then
                    local have = tonumber(CityBuildRssHandler:GetUserRss(const_pb[rk])) or 0
                    if have < need then
                        return false, "NO_RSS", est
                    end
                    local rsv = (reserveCost and tonumber(reserveCost[ri])) or 0
                    if rsv > 0 then
                        if have >= rsv then
                            if (have - need) < rsv then
                                return false, "NO_RSS", est
                            end
                        else
                            local pctCap = looseFallback and 0.18 or 0.10
                            local minCap = looseFallback and 30000 or 12000
                            local shareCap = looseFallback and 0.40 or 0.30
                            local allowNeed = math.min(math.max(minCap, math.floor(rsv * pctCap)), math.floor(have * shareCap))
                            if need > allowNeed then
                                return false, "NO_RSS", est
                            end
                        end
                    end
                end
            end

            local itType = tonumber(bcfg.ItemType1) or 0
            local itCnt  = tonumber(bcfg.ItemCnt1) or 0
            if itType > 0 and itCnt > 0 and ItemHandler and ItemHandler.GetMyItemNum then
                local haveIt = tonumber(ItemHandler:GetMyItemNum(itType)) or 0
                if haveIt < itCnt then
                    return false, "NO_ITEM", est
                end
            end

            if qListCount > 0 then
                if maxFreeQueueRemSec == -1 then
                    return true, nil, est
                elseif maxFreeQueueRemSec ~= nil then
                    if maxFreeQueueRemSec <= est then
                        return false, "NO_QUEUE_TIME", est
                    end
                elseif self.CheckBuildQueue and (not self:CheckBuildQueue(est)) then
                    return false, "NO_QUEUE_TIME", est
                end
            end
            return true, nil, est
        end

        local pendingQueueExtendSec = nil
        local function noteQueueExtend(failWhy, candEst)
            if failWhy == "NO_QUEUE_TIME" then
                local needS = (tonumber(candEst) or 0) + 120
                if not pendingQueueExtendSec or needS > pendingQueueExtendSec then
                    pendingQueueExtendSec = needS
                end
            end
        end

        local actKind, focusType, fromLv, toLv, actObj = nil, const_pb.TownCenter, curTcLv, curTcLv, nil
        local newX, newY = 0, 0
        local estSec = 0
        local waitReason = nil
        local waitRank = -1
        local hasUnbuiltPending = false
        local tcBlockedRssCost = nil
        local tcWaitWhy = nil

        local function reasonPriority(r)
            if r == "NO_RSS" then return 5 end
            if r == "NO_QUEUE_TIME" then return 4 end
            if r == "NO_SPACE" or r == "WAIT_PRE" or r == "WAIT_NEW" then return 3 end
            if r == "WAIT_UPG" then return 2 end
            if r == "NO_ITEM" then return 1 end
            return 0
        end

        local function recordWait(r, fType, fFrom, fTo)
            if not r then return end
            if r == "NO_SPACE" then
                self._needCompactLayout = true
            end
            local rk = reasonPriority(r)
            if not waitReason or rk > waitRank then
                waitReason = r
                waitRank = rk
                focusType = fType
                fromLv = fFrom
                toLv = fTo
            end
        end

        local launchedByB1 = false
        local tcSk, tcType, tcFrom, tcTo, tcObj = nil, nil, 0, 0, nil

        -- 0. Stage 0 (HIGHEST PRIORITY when FULL=1): Build all unlocked Lv0->Lv1 warehouse buildings FIRST
        if autoFull and (busyCnt < totalQueues) then
            for bKey in string.gmatch(NEW_ORDER, "([^,]+)") do
                local bt = const_pb[bKey]
                if bt and bt ~= const_pb.TownCenter then
                    local bInfo = self:InspectRealBuilding(myCity, bt, curTime)
                    if bInfo.curCap > 0 and bInfo.pkgCount == 0 and bInfo.realCount < bInfo.curCap then
                        local okNew = self:CanAutoBuildNew(myCity, bt, true)
                        if okNew then
                            local okExec, failWhy, candEst = checkCanExecuteNow(bt, 1)
                            if okExec then
                                local okPos, gx, gy = self:PickAutoBuildPos(myCity, bt)
                                if okPos then
                                    hasUnbuiltPending = true
                                    actKind = "NEW"
                                    focusType, fromLv, toLv = bt, 0, 1
                                    newX, newY = gx, gy
                                    estSec = candEst
                                    if totalQueues == 1 then launchedByB1 = true end
                                    break
                                else
                                    recordWait("NO_SPACE", bt, 0, 1)
                                end
                            else
                                noteQueueExtend(failWhy, candEst)
                                recordWait(failWhy, bt, 0, 1)
                            end
                        end
                    end
                end
            end
        end

        local function b1LeafCheck(rk, rt, rf, rto)
            local tgtL = (rk == "NEW") and 1 or rto
            local okE, whyE, cEst = checkCanExecuteNow(rt, tgtL)
            if not okE then
                noteQueueExtend(whyE, cEst)
                return false, whyE
            end
            return true, nil
        end

        if (not actKind) and tcGoalActive then
            -- Multi-branch solver picks ANY immediately executable prerequisite for TownCenter!
            tcSk, tcType, tcFrom, tcTo, tcObj = self:SolveAutoBuildTarget(myCity, const_pb.TownCenter, curTcLv + 1, true, true, b1LeafCheck)
            if busyCnt > 0 and not isBuilder1Busy and tcSk == "WAIT_UPG" then
                -- Another builder is already finishing the prerequisite blocking TownCenter
                isBuilder1Busy = true
            end
        end

        -- 1. Builder 1 (Tho 1): TownCenter + Direct Prerequisites
        if (not actKind) and (not isBuilder1Busy) and tcGoalActive then
            if tcSk == "UPG" then
                local okExec, failWhy, candEst = checkCanExecuteNow(tcType, tcTo)
                if okExec then
                    actKind = "UPG"
                    focusType, fromLv, toLv, actObj = tcType, tcFrom, tcTo, tcObj
                    estSec = candEst
                    launchedByB1 = true
                else
                    tcWaitWhy = failWhy
                    noteQueueExtend(failWhy, candEst)
                    recordWait(failWhy, tcType, tcFrom, tcTo)
                end
            elseif tcSk == "NEW" then
                local okExec, failWhy, candEst = checkCanExecuteNow(tcType, 1)
                if okExec then
                    local okPos, gx, gy = self:PickAutoBuildPos(myCity, tcType)
                    if okPos then
                        actKind = "NEW"
                        focusType, fromLv, toLv = tcType, 0, 1
                        newX, newY = gx, gy
                        estSec = candEst
                        launchedByB1 = true
                    else
                        tcWaitWhy = "NO_SPACE"
                        recordWait("NO_SPACE", tcType, 0, 1)
                    end
                else
                    tcWaitWhy = failWhy
                    noteQueueExtend(failWhy, candEst)
                    recordWait(failWhy, tcType, 0, 1)
                end
            elseif tcSk and tcSk ~= "DONE_ONE" then
                tcWaitWhy = tcSk
                if tcSk == "NO_QUEUE_TIME" and tcType then
                    local _, wWhy, cEst = checkCanExecuteNow(tcType, math.max(1, tcTo))
                    noteQueueExtend(wWhy, cEst)
                end
                recordWait(tcSk, tcType, tcFrom, tcTo)
            end

            if tcWaitWhy == "NO_RSS" and tcType then
                local wCfg = self:GetBuildingConfigByType(tcType, math.max(1, tcTo))
                if type(wCfg) == "table" then
                    tcBlockedRssCost = {
                        [1] = tonumber(wCfg.Food)  or 0,
                        [2] = tonumber(wCfg.Wood)  or 0,
                        [3] = tonumber(wCfg.Stone) or 0,
                        [4] = tonumber(wCfg.Coin)  or 0,
                    }
                end
            end
        end

        -- If a ready Stage 0 or TownCenter upgrade only needs Queue #2 rental time extended, hire/extend Queue #2 right away!
        if (not actKind) and pendingQueueExtendSec then
            local hRes = tryHireOrExtendBuilder2(pendingQueueExtendSec)
            if hRes == "HIRED" or hRes == "WAIT_BAG" or hRes == "IN_FLIGHT" then
                self.autoBuildTick = curTime
                self.autoBuildWait = 1200
                return
            end
        end

        -- 2. Any free builder (Builder #2 OR Builder #1 when TownCenter is blocked/completed):
        --    TownCenter Lookahead Prerequisites -> Unbuilt Lv0->1 -> Explicitly Ticked Buildings (1 copy only)
        local canRunBuilder2 = (not actKind) and (busyCnt < totalQueues)

        -- Cap side-job duration when Queue #2 is temporary AND auto-150-Ruby extension is OFF or unavailable right now
        local b2MaxEstSec = nil
        if (not hireB2Gem) and canRunBuilder2 and busyCnt == 0 and tcGoalActive and permQueues < 2 and tempQueueRemSec ~= nil then
            b2MaxEstSec = math.max(300, tempQueueRemSec - 60)
        end

        local function b2LeafCheck(rk, rt, rf, rto, robj)
            if rt == const_pb.TownCenter then
                return false, "WAIT_PRE"
            end
            if (robj and self.autoB1BldId and robj.id == self.autoB1BldId)
                or (rk == "NEW" and self.autoB1NewType and rt == self.autoB1NewType) then
                return false, "WAIT_UPG"
            end
            local tgtL = (rk == "NEW") and 1 or rto
            local okE, whyE, cEst = checkCanExecuteNow(rt, tgtL)
            if not okE then
                noteQueueExtend(whyE, cEst)
                return false, whyE
            end
            if b2MaxEstSec and cEst > b2MaxEstSec then
                return false, "NO_QUEUE_TIME"
            end
            return true, nil
        end

        if canRunBuilder2 then
            -- Stage 2-0: HIGHEST PRIORITY — Parallel & Lookahead Prerequisites for TownCenter (curTcLv + 1 .. userTcGoal)
            if userTcGoal > curTcLv then
                for lookLv = curTcLv + 1, userTcGoal do
                    if actKind then break end
                    local tcCfgL = self:GetBuildingConfigByType(const_pb.TownCenter, lookLv)
                    local preArrL = tcCfgL and self:MakePreCondArry(tcCfgL) or nil
                    if preArrL then
                        for pi = 1, #preArrL do
                            local cond = preArrL[pi]
                            if cond and cond.preType and cond.preLevel and cond.preType ~= const_pb.TownCenter then
                                local prepGoal = cond.preLevel
                                if lookLv > (curTcLv + 1) or tcInfo.upgradingCount > 0 then
                                    prepGoal = math.min(cond.preLevel, curTcLv)
                                end
                                if prepGoal >= 1 then
                                    local sk, sType, sFrom, sTo, sObj = self:SolveAutoBuildTarget(myCity, cond.preType, prepGoal, true, true, b2LeafCheck)
                                    if sType and sType ~= const_pb.TownCenter then
                                        if sk == "UPG" then
                                            local okExec, failWhy, candEst = checkCanExecuteNow(sType, sTo)
                                            if okExec and (not b2MaxEstSec or candEst <= b2MaxEstSec) then
                                                actKind = "UPG"
                                                focusType, fromLv, toLv, actObj = sType, sFrom, sTo, sObj
                                                estSec = candEst
                                                break
                                            elseif not okExec then
                                                noteQueueExtend(failWhy, candEst)
                                                recordWait(failWhy, sType, sFrom, sTo)
                                            end
                                        elseif sk == "NEW" then
                                            local okExec, failWhy, candEst = checkCanExecuteNow(sType, 1)
                                            if okExec and (not b2MaxEstSec or candEst <= b2MaxEstSec) then
                                                local okPos, gx, gy = self:PickAutoBuildPos(myCity, sType)
                                                if okPos then
                                                    actKind = "NEW"
                                                    focusType, fromLv, toLv = sType, 0, 1
                                                    newX, newY = gx, gy
                                                    estSec = candEst
                                                    break
                                                else
                                                    recordWait("NO_SPACE", sType, 0, 1)
                                                end
                                            elseif not okExec then
                                                noteQueueExtend(failWhy, candEst)
                                                recordWait(failWhy, sType, 0, 1)
                                            end
                                        elseif sk == "NO_QUEUE_TIME" then
                                            local _, wWhy, cEst = checkCanExecuteNow(sType, math.max(1, sTo))
                                            noteQueueExtend(wWhy, cEst)
                                            recordWait(sk, sType, sFrom, sTo)
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end

            -- Stage 2A: Build unbuilt unlocked Lv0->Lv1 non-TC buildings (when FULL=1) — Lv1 warehouses cost pennies so never blocked by TC RSS reserve!
            if not actKind and autoFull then
                for bKey in string.gmatch(NEW_ORDER, "([^,]+)") do
                    local bt = const_pb[bKey]
                    if bt and bt ~= const_pb.TownCenter then
                        local bInfo = self:InspectRealBuilding(myCity, bt, curTime)
                        if bInfo.curCap > 0 and bInfo.pkgCount == 0 and bInfo.realCount < bInfo.curCap then
                            local okNew, unPreType, unPreLv = self:CanAutoBuildNew(myCity, bt, true)
                            if okNew then
                                local okExec, failWhy, candEst = checkCanExecuteNow(bt, 1)
                                if okExec and (not b2MaxEstSec or candEst <= b2MaxEstSec) then
                                    local okPos, gx, gy = self:PickAutoBuildPos(myCity, bt)
                                    if okPos then
                                        hasUnbuiltPending = true
                                        actKind = "NEW"
                                        focusType, fromLv, toLv = bt, 0, 1
                                        newX, newY = gx, gy
                                        estSec = candEst
                                        break
                                    else
                                        recordWait("NO_SPACE", bt, 0, 1)
                                    end
                                elseif not okExec then
                                    noteQueueExtend(failWhy, candEst)
                                    recordWait(failWhy, bt, 0, 1)
                                end
                            elseif unPreType and unPreType ~= const_pb.TownCenter and autoPre then
                                local sk, sType, sFrom, sTo, sObj = self:SolveAutoBuildTarget(myCity, unPreType, unPreLv, true, autoNew or autoFull, b2LeafCheck)
                                if sType and sType ~= const_pb.TownCenter then
                                    if sk == "UPG" then
                                        local okExec, failWhy, candEst = checkCanExecuteNow(sType, sTo)
                                        if okExec and (not b2MaxEstSec or candEst <= b2MaxEstSec) then
                                            hasUnbuiltPending = true
                                            actKind = "UPG"
                                            focusType, fromLv, toLv, actObj = sType, sFrom, sTo, sObj
                                            estSec = candEst
                                            break
                                        elseif not okExec then
                                            noteQueueExtend(failWhy, candEst)
                                            recordWait(failWhy, sType, sFrom, sTo)
                                        end
                                    elseif sk == "NEW" then
                                        local okExec, failWhy, candEst = checkCanExecuteNow(sType, 1)
                                        if okExec and (not b2MaxEstSec or candEst <= b2MaxEstSec) then
                                            local okPos, gx, gy = self:PickAutoBuildPos(myCity, sType)
                                            if okPos then
                                                hasUnbuiltPending = true
                                                actKind = "NEW"
                                                focusType, fromLv, toLv = sType, 0, 1
                                                newX, newY = gx, gy
                                                estSec = candEst
                                                break
                                            else
                                                recordWait("NO_SPACE", sType, 0, 1)
                                            end
                                        elseif not okExec then
                                            noteQueueExtend(failWhy, candEst)
                                            recordWait(failWhy, sType, 0, 1)
                                        end
                                    elseif sk ~= "DONE_ONE" then
                                        recordWait(sk, sType, sFrom, sTo)
                                    end
                                end
                            end
                        end
                    end
                end
            end

            -- Stage 2B: Upgrade ONLY explicitly ticked non-TC buildings (targets[bt] > 0), 1 copy to target level (no even-upgrade across unticked or multi-copy buildings!)
            if not actKind and not hasUnbuiltPending then
                local bestKind, bestType, bestScore, bestFrom, bestTo, bestObj = nil, nil, 999999, 0, 0, nil
                local bestX, bestY, bestEst = 0, 0, 0

                for pass = 1, 3 do
                    local passRsv = nil
                    local passLoose = false
                    if tcBlockedRssCost ~= nil then
                        if pass == 1 then
                            passRsv = tcBlockedRssCost
                            passLoose = false
                        elseif pass == 2 then
                            passRsv = tcBlockedRssCost
                            passLoose = true
                        else
                            passRsv = nil
                            passLoose = false
                        end
                    elseif pass > 1 then
                        break
                    end

                    local function s2bLeafCheck(rk, rt, rf, rto, robj)
                        if rt == const_pb.TownCenter then return false, "WAIT_PRE" end
                        if (robj and self.autoB1BldId and robj.id == self.autoB1BldId)
                            or (rk == "NEW" and self.autoB1NewType and rt == self.autoB1NewType) then
                            return false, "WAIT_UPG"
                        end
                        local tgtL = (rk == "NEW") and 1 or rto
                        local okE, whyE, cEst = checkCanExecuteNow(rt, tgtL, passRsv, passLoose)
                        if not okE then
                            noteQueueExtend(whyE, cEst)
                            return false, whyE
                        end
                        if b2MaxEstSec and cEst > b2MaxEstSec then
                            return false, "NO_QUEUE_TIME"
                        end
                        return true, nil
                    end

                    for bKey in string.gmatch(NON_TC_ORDER, "([^,]+)") do
                        local bt = const_pb[bKey]
                        if bt and bt ~= const_pb.TownCenter then
                            local gLv = targets[bt] or 0
                            if gLv > 0 then
                                local bInfo = self:InspectRealBuilding(myCity, bt, curTime)
                                if bInfo.curCap > 0 then
                                    local capLv = math.max(1, math.min(gLv, curTcLv))
                                    local needNewCopy = (autoNew or autoFull) and (bInfo.pkgCount == 0) and (bInfo.realCount == 0)
                                    local needUpgCopy = (bInfo.maxNormalObj ~= nil) and (bInfo.maxNormalLv < capLv) and (bInfo.maxUpgTargetLv <= bInfo.maxNormalLv)
                                    if needNewCopy or needUpgCopy then
                                        local sk, sType, sFrom, sTo, sObj = self:SolveAutoBuildTarget(myCity, bt, capLv, autoPre, autoNew or autoFull, s2bLeafCheck)
                                        if sType and sType ~= const_pb.TownCenter then
                                            if sk == "NEW" then
                                                local okExec, failWhy, candEst = checkCanExecuteNow(sType, 1, passRsv, passLoose)
                                                if okExec and (not b2MaxEstSec or candEst <= b2MaxEstSec) then
                                                    local okPos, gx, gy = self:PickAutoBuildPos(myCity, sType)
                                                    if okPos then
                                                        bestKind, bestType, bestScore, bestFrom, bestTo, bestObj = "NEW", sType, 0, 0, 1, nil
                                                        bestX, bestY, bestEst = gx, gy, candEst
                                                        break
                                                    else
                                                        recordWait("NO_SPACE", sType, 0, 1)
                                                    end
                                                elseif not okExec then
                                                    noteQueueExtend(failWhy, candEst)
                                                    recordWait(failWhy, sType, 0, 1)
                                                end
                                            elseif sk == "UPG" then
                                                local candFrom = tonumber(sFrom) or 1
                                                if candFrom < bestScore then
                                                    local okExec, failWhy, candEst = checkCanExecuteNow(sType, sTo, passRsv, passLoose)
                                                    if okExec and (not b2MaxEstSec or candEst <= b2MaxEstSec) then
                                                        bestKind, bestType, bestScore, bestFrom, bestTo, bestObj = "UPG", sType, candFrom, candFrom, sTo, sObj
                                                        bestX, bestY, bestEst = 0, 0, candEst
                                                    elseif not okExec then
                                                        noteQueueExtend(failWhy, candEst)
                                                        recordWait(failWhy, sType, sFrom, sTo)
                                                    end
                                                end
                                            elseif sk ~= "DONE_ONE" then
                                                if sk == "NO_QUEUE_TIME" then
                                                    local _, wWhy, cEst = checkCanExecuteNow(sType, math.max(1, sTo), passRsv, passLoose)
                                                    noteQueueExtend(wWhy, cEst)
                                                end
                                                recordWait(sk, sType, sFrom, sTo)
                                            end
                                        end
                                    elseif bInfo.maxUpgTargetLv > bInfo.maxNormalLv and bInfo.maxUpgTargetLv <= capLv then
                                        local uFrom = math.max(1, bInfo.maxUpgTargetLv - 1)
                                        recordWait("WAIT_UPG", bt, uFrom, bInfo.maxUpgTargetLv)
                                    elseif bInfo.buildingCount > 0 and bInfo.normalCount == 0 then
                                        recordWait("WAIT_UPG", bt, 0, 1)
                                    elseif curTcLv < gLv then
                                        recordWait("WAIT_PRE", const_pb.TownCenter, curTcLv, curTcLv + 1)
                                    end
                                end
                            end
                        end
                    end

                    if bestKind ~= nil then
                        break
                    end
                end

                if bestKind == "UPG" then
                    actKind = "UPG"
                    focusType, fromLv, toLv, actObj = bestType, bestFrom, bestTo, bestObj
                    estSec = bestEst
                elseif bestKind == "NEW" then
                    actKind = "NEW"
                    focusType, fromLv, toLv = bestType, 0, 1
                    newX, newY = bestX, bestY
                    estSec = bestEst
                end
            end
        end

        -- If Stage 2 found a ready building that only needs Queue #2 rental extended, hire/extend Queue #2 immediately!
        if (not actKind) and pendingQueueExtendSec then
            local hRes = tryHireOrExtendBuilder2(pendingQueueExtendSec)
            if hRes == "HIRED" or hRes == "WAIT_BAG" or hRes == "IN_FLIGHT" then
                self.autoBuildTick = curTime
                self.autoBuildWait = 1200
                return
            end
        end

        -- Phase 4: Execute or Emit Wait Status
        if not actKind then
            local nextWait = 6000
            if not waitReason then
                if busyCnt > 0 then
                    waitReason = "WAIT_UPG"
                    focusType, fromLv, toLv = busyType, busyFromLv, busyToLv
                    nextWait = 5000
                else
                    waitReason = "DONE"
                    focusType, fromLv, toLv = const_pb.TownCenter, curTcLv, curTcLv
                    nextWait = 8000
                end
            end
            if waitReason == "NO_RSS" and focusType and self.GetBuildingConfigByType then
                local wCfg = self:GetBuildingConfigByType(focusType, math.max(1, toLv))
                if type(wCfg) == "table" then
                    self._autoBuildNeedCost = {
                        [1] = tonumber(wCfg.Food)  or 0,
                        [2] = tonumber(wCfg.Wood)  or 0,
                        [3] = tonumber(wCfg.Stone) or 0,
                        [4] = tonumber(wCfg.Coin)  or 0,
                        ts  = curTime,
                    }
                else
                    self._autoBuildNeedCost = nil
                end
            else
                self._autoBuildNeedCost = nil
            end
            local fName = self:GetBuildingName(focusType, math.max(1, toLv)) or tostring(focusType)
            local fInfo = self:InspectRealBuilding(myCity, focusType, curTime)
            if fInfo.curCap > 1 then
                fName = fName .. " (" .. tostring(fInfo.realCount) .. "/" .. tostring(fInfo.curCap) .. ")"
            end
            emitBuilderQDiag(tostring(waitReason) .. ":" .. fName .. " Lv" .. tostring(fromLv) .. "->" .. tostring(toLv))
            self.autoBuildTick = curTime
            self.autoBuildWait = nextWait
            GameServerLog("AutoFogBuildStat", p1Stat, p2Stat, waitReason .. "|" .. fName .. "|" .. tostring(toLv) .. "|" .. tostring(fromLv))
            return
        end

        self._autoBuildNeedCost = nil

        local actInfo = self:InspectRealBuilding(myCity, focusType, curTime)
        local actName = self:GetBuildingName(focusType, math.max(1, toLv)) or tostring(focusType)

        if actKind == "UPG" and actObj and actObj.id then
            if launchedByB1 then
                self.autoB1BldId = actObj.id
            end
            if actInfo.curCap > 1 then
                actName = actName .. " (" .. tostring(actInfo.realCount) .. "/" .. tostring(actInfo.curCap) .. ")"
            end
            self:BuildingUpgrade(actObj.id, false)
            if NetMessageMgr and api_module and api_module.ApiUpgradeBuildingReq and not NetMessageMgr:HasRequest(api_module.ApiUpgradeBuildingReq) then
                if GameServerLog then
                    pcall(GameServerLog, "AutoFogBuildErr", "UPGRADE_REQ_NOT_SENT|" .. tostring(actObj.id) .. "|" .. tostring(focusType), "0", "0")
                end
                self.autoBuildTick = curTime
                self.autoBuildWait = 3000
                return
            end
            GameServerLog("AutoFogBuild", "UPGRADE", actName .. "|" .. tostring(toLv) .. "|" .. tostring(curTcLv) .. "|" .. tostring(fromLv), tostring(estSec))
        else
            if launchedByB1 then
                self.autoB1NewType = focusType
            end
            if actInfo.curCap > 1 then
                actName = actName .. " (" .. tostring(actInfo.realCount + 1) .. "/" .. tostring(actInfo.curCap) .. ")"
            end
            self:BuildNewBuilding(focusType, newX, newY, false)
            if NetMessageMgr and api_module and api_module.ApiNewBuildingReq and not NetMessageMgr:HasRequest(api_module.ApiNewBuildingReq) then
                if myCity.FindPositionForNewBuildingV2 then
                    local okV2, v2Pos = pcall(myCity.FindPositionForNewBuildingV2, myCity, focusType)
                    if okV2 and type(v2Pos) == "table" and v2Pos.x and v2Pos.y then
                        self:BuildNewBuilding(focusType, math.floor(v2Pos.x), math.floor(v2Pos.y), false)
                    end
                end
                if not NetMessageMgr:HasRequest(api_module.ApiNewBuildingReq) then
                    if GameServerLog then
                        pcall(GameServerLog, "AutoFogBuildErr", "BUILD_NEW_POS_REJECTED|" .. tostring(focusType) .. "|" .. tostring(newX) .. "," .. tostring(newY), "0", "0")
                    end
                    self.autoBuildTick = curTime
                    self.autoBuildWait = 3000
                    return
                end
            end
            GameServerLog("AutoFogBuild", "BUILD_NEW", actName .. "|1|" .. tostring(curTcLv) .. "|0", tostring(estSec))
        end

        local newBusy = busyCnt + 1
        local newRem = (minRemSec > 0 and minRemSec < estSec) and minRemSec or estSec
        local p2After = tostring(newBusy) .. "/" .. tostring(totalQueues) .. "|" .. tostring(newRem)
        emitBuilderQDiag("RUN:" .. tostring(actKind) .. " " .. actName .. " Lv" .. tostring(fromLv) .. "->" .. tostring(toLv))
        self.autoBuildTick = curTime
        self.autoBuildWait = 2800
        GameServerLog("AutoFogBuildStat", p1Stat, p2After, "UPGRADING|" .. actName .. "|" .. tostring(toLv) .. "|" .. tostring(fromLv))
    end)
    if not okAb then
        self.autoBuildTick = tonumber(curTime) or 0
        self.autoBuildWait = 3000
        if GameServerLog then
            pcall(GameServerLog, "AutoFogBuildErr", tostring(errAb), "0", "0")
        end
    end
end
""", '@CBH_AutoBuildTick.lua')
    p_abt['src'] = cbh_src

    # =========================================================================
    # HOSPITAL EVENT-DRIVEN INSTANT AUTO-HEAL ENGINE (0 GEM)
    #   - Hooks EVENT_UNIT_CHANGE & EVENT_HEALINGSTATUS_CHANGE (& EVENT_USER_RSS_CHANGE)
    #     so the exact instant wounded troops enter the Hospital (or finish healing),
    #     healing starts / collects / chains next batch immediately without timer polling!
    #   - Schedules an exact one-shot completion timer at (endTime - nowMs + 80ms)
    #     and auto-reschedules whenever Alliance Help shortens endTime.
    # =========================================================================
    p_ahl = compile_lua_proto(r"""
return function(self, curTime, myCity, forceImmediate)
    local okHl, errHl = pcall(function()
        if not self then return end
        if _G.__rok_pending_role_switch then return end
        if not GameLoadingMgr or not GameLoadingMgr.isLogicLoadingPhaseEnd then return end

        if not HealingHandler and require then
            pcall(require, "HealingData")
            pcall(require, "HealingHandler")
        end
        if not HealingHandler or not const_pb or not const_pb.Hospital then
            return
        end
        if not eng or not eng.GetCachePath or not Utils or not Utils.FileExists then
            return
        end

        myCity = myCity or (self.GetMyCity and self:GetMyCity()) or nil
        if not myCity or not myCity.buildingList then
            return
        end

        local cacheDir = eng.GetCachePath()
        if type(cacheDir) ~= "string" or cacheDir == "" then
            return
        end
        local lastCh = string.sub(cacheDir, -1)
        if lastCh ~= "/" and lastCh ~= "\\" then
            cacheDir = cacheDir .. "/"
        end

        local nowMs = tonumber(curTime) or 0
        if nowMs <= 0 and GameTimer then
            if GameTimer.ServerTimeForSession then
                nowMs = tonumber((GameTimer:ServerTimeForSession(nil))) or 0
            end
            if nowMs <= 0 and GameTimer.ServerTime then
                nowMs = tonumber((GameTimer:ServerTime())) or 0
            end
        end
        if nowMs <= 0 then return end

        -- Enabled whenever autotrain.on is ON and user has NOT explicitly disabled AutoHeal (autotrain_noheal.on)
        local trainOn = Utils:FileExists(cacheDir .. "autotrain.on") and true or false
        local noHeal  = Utils:FileExists(cacheDir .. "autotrain_noheal.on") and true or false
        local healEnabled = (trainOn and not noHeal)
        local prevEnabled = (self._healWasEnabled == true)
        self._healWasEnabled = healEnabled
        if not healEnabled then
            self._healWaitingRss = false
            return
        end

        local curPid = 0
        if UserHandler then
            local fnPid = UserHandler.GetPlayerId or UserHandler.GetPlayerID
            if fnPid then
                local okP, pv = pcall(fnPid, UserHandler)
                if okP then curPid = tonumber(pv) or 0 end
            end
        end
        local pidChanged = (curPid > 0 and self._healBoundPid ~= curPid)
        if pidChanged then
            self._healBoundPid = curPid
            self._healEndTimerTarget = nil
            self._healWaitingRss = false
            self._healHelpedEndMs = {}
            forceImmediate = true
        end
        if not prevEnabled then
            forceImmediate = true
        end

        -- Coalesced 60ms event wake helper (runs safely outside EventDispatcher.dispatching lock!)
        local function scheduleImmediateWake(delayMs)
            local dMs = math.max(50, tonumber(delayMs) or 60)
            if self._healWakeArmed then return end
            if GameTimer and GameTimer.RegisterEventTimer then
                self._healWakeArmed = true
                local okT = pcall(GameTimer.RegisterEventTimer, GameTimer, dMs, function()
                    self._healWakeArmed = false
                    self.autoHealTick = 0
                    if CityBuildHandler and CityBuildHandler.AutoHealTick then
                        pcall(CityBuildHandler.AutoHealTick, CityBuildHandler, nil, nil, true)
                    end
                end)
                if not okT then
                    self._healWakeArmed = false
                end
            end
        end

        -- Ensure EventDispatcher hooks stay attached (even if RegEventList was cleared on role-switch / reconnect!)
        if EventDispatcher and EventDispatcher.RegisterEvent and EventDispatcher.GetEventByID then
            if not self._healEvtOwner then
                self._healEvtOwner = {}
            end
            local owner = self._healEvtOwner
            local function ensureEvt(evId, onlyWhenWaitingRss)
                if not evId then return end
                local okE, evObj = pcall(EventDispatcher.GetEventByID, EventDispatcher, evId)
                local hasCb = (okE and type(evObj) == "table" and type(evObj.call_backs) == "table" and evObj.call_backs[owner] ~= nil)
                if not hasCb then
                    pcall(EventDispatcher.RegisterEvent, EventDispatcher, evId, owner, function()
                        if not self._healWasEnabled then return end
                        if onlyWhenWaitingRss and not self._healWaitingRss then return end
                        scheduleImmediateWake(60)
                    end)
                end
            end
            ensureEvt(_G.EVENT_UNIT_CHANGE, false)
            ensureEvt(_G.EVENT_HEALINGSTATUS_CHANGE, false)
            ensureEvt(_G.EVENT_USER_RSS_CHANGE, true)
        end

        -- Non-event background safety heartbeat: only runs every 3.5s as a packet-drop fallback;
        -- ALL event triggers (wounded arrival, finish timer, heal collect, flag toggle) pass forceImmediate = true and run in 0ms!
        if not forceImmediate then
            local safetyWait = tonumber(self.autoHealWait) or 3500
            if self.autoHealTick and nowMs >= self.autoHealTick and (nowMs - self.autoHealTick) < safetyWait then
                return
            end
        end
        self.autoHealTick = nowMs
        self.autoHealWait = 3500

        if NetMessageMgr and api_module then
            if (api_module.ApiHealingBeginReq and NetMessageMgr:HasRequest(api_module.ApiHealingBeginReq))
                or (api_module.ApiHealingEndReq and NetMessageMgr:HasRequest(api_module.ApiHealingEndReq)) then
                scheduleImmediateWake(350)
                return
            end
        end

        -- Pick best built Hospital: ALWAYS prefer const_pb.Normal first so an Upgrading Hospital never triggers GsProgLimit!
        local normalHosp = nil
        local fallbackHosp = nil
        local function considerHosp(ho)
            if not ho or not ho.id then return end
            if ho.state == const_pb.NoExist or ho.state == const_pb.Building then return end
            local hLv = tonumber(ho.lv) or 0
            if hLv <= 0 then return end
            if ho.state == const_pb.Normal then
                if not normalHosp or hLv > (tonumber(normalHosp.lv) or 0) then
                    normalHosp = ho
                end
            else
                if not fallbackHosp or hLv > (tonumber(fallbackHosp.lv) or 0) then
                    fallbackHosp = ho
                end
            end
        end

        if myCity.GetRealBuildingObjByType then
            local okHL, hList = pcall(myCity.GetRealBuildingObjByType, myCity, const_pb.Hospital)
            if okHL and type(hList) == "table" then
                for _, ho in pairs(hList) do
                    considerHosp(ho)
                end
            end
        end
        if not normalHosp and type(myCity.buildingList) == "table" then
            local packX = self.CITY_EDIT_PACK_POS
            for _, ho in pairs(myCity.buildingList) do
                if ho and ho.type == const_pb.Hospital then
                    local lp = ho.GetLogicPosition and ho:GetLogicPosition() or nil
                    if not lp or lp.x ~= packX then
                        considerHosp(ho)
                    end
                end
            end
        end

        local hospObj = normalHosp or fallbackHosp
        if not hospObj then
            self.autoHealWait = 6000
            return
        end

        local function emitHealStat(stateTag, healingCnt, woundedCnt, remSec)
            local lastS = tonumber(self._lastHealStatMs) or 0
            local sig = tostring(stateTag) .. "|" .. tostring(healingCnt) .. "|" .. tostring(woundedCnt)
            if sig == self._lastHealStatSig and nowMs >= lastS and (nowMs - lastS) < 12000 then
                return
            end
            self._lastHealStatSig = sig
            self._lastHealStatMs  = nowMs
            if GameServerLog then
                pcall(GameServerLog, "AutoFogHealStat", tostring(stateTag), tostring(healingCnt) .. "|" .. tostring(woundedCnt), tostring(math.max(0, math.floor(tonumber(remSec) or 0))))
            end
        end

        local function requestHospitalAllianceHelp(bObj, endMsKey)
            if not bObj or not bObj.id then return end
            if not self._healHelpedEndMs then self._healHelpedEndMs = {} end
            local k = tostring(bObj.id) .. ":" .. tostring(endMsKey or 0)
            if endMsKey and endMsKey > 0 and self._healHelpedEndMs[k] then return end
            local inAlli = (UserHandler and ((UserHandler.IsInAlliance and UserHandler:IsInAlliance() == true)
                or (UserHandler.GetAllianceId and (tonumber((UserHandler:GetAllianceId())) or 0) > 0))) or false
            if not inAlli or not AllianceHandler or not AllianceHandler.IsBuildCanRequestHelp or not AllianceHandler.RequestHelp then
                return
            end
            local reqBusy = NetMessageMgr and api_module and api_module.ApiAsHelpRequestReq and NetMessageMgr:HasRequest(api_module.ApiAsHelpRequestReq)
            if reqBusy then return end
            local okCanH, canH, hArg = pcall(AllianceHandler.IsBuildCanRequestHelp, AllianceHandler, bObj, true)
            if okCanH and canH == true and hArg then
                local okReq = pcall(AllianceHandler.RequestHelp, AllianceHandler, hArg)
                if okReq and endMsKey and endMsKey > 0 then
                    self._healHelpedEndMs[k] = true
                end
            end
        end

        -- Collect all wounded troops currently waiting in Hospital (with direct GetAllUnit fallback!)
        local function collectWoundedTable()
            local list = {}
            local seenUnit = {}
            local totalW = 0

            local function pushEntries(arr, kind)
                if type(arr) ~= "table" then return end
                for i = 1, #arr do
                    local src = arr[i]
                    local uid = src and tonumber(src.unitId) or 0
                    local bh = src and tonumber((kind == "unit") and src.badHurt or (src.badHurt or src.unitCount)) or 0
                    if uid > 0 and bh > 0 then
                        local key = kind .. ":" .. tostring(uid)
                        if not seenUnit[key] then
                            seenUnit[key] = true
                            local cp = (Utils.DeepCopy and Utils:DeepCopy(src)) or { unitId = uid }
                            cp.unitId = uid
                            cp.type = kind
                            cp.badHurt = math.floor(bh)
                            cp.toHealCount = 0
                            list[#list + 1] = cp
                            totalW = totalW + math.floor(bh)
                        end
                    end
                end
            end

            if HealingHandler.GetInjuredUnits then
                local ok1, u1 = pcall(HealingHandler.GetInjuredUnits, HealingHandler, nil)
                if ok1 then pushEntries(u1, "unit") end
            end
            if #list == 0 and TrainingHandler and TrainingHandler.GetAllUnit then
                local okAll, uAll = pcall(TrainingHandler.GetAllUnit, TrainingHandler, nil)
                if okAll and type(uAll) == "table" then
                    local tmp = {}
                    for _, u in pairs(uAll) do
                        if type(u) == "table" and (tonumber(u.badHurt) or 0) > 0 and u.unitId then
                            tmp[#tmp + 1] = u
                        end
                    end
                    pushEntries(tmp, "unit")
                end
            end
            if HealingHandler.GetInjuredLowUnits then
                local ok2, u2 = pcall(HealingHandler.GetInjuredLowUnits, HealingHandler, nil)
                if ok2 then pushEntries(u2, "lowUnit") end
            end
            if HealingHandler.GetInjuredSpotlightUnits then
                local ok3, u3 = pcall(HealingHandler.GetInjuredSpotlightUnits, HealingHandler, nil)
                if ok3 then pushEntries(u3, "spotlightUnit") end
            end
            return list, totalW
        end

        -- 1. Check active Hospital healing queue
        local hSt = nil
        if HealingHandler.GetHealingStatus then
            local okSt, resSt = pcall(HealingHandler.GetHealingStatus, HealingHandler, hospObj.id, nil)
            if okSt then hSt = resSt end
        end
        if not hSt and HealingHandler.GetAllHealingStatus then
            local okAllSt, listSt = pcall(HealingHandler.GetAllHealingStatus, HealingHandler, nil)
            if okAllSt and type(listSt) == "table" and #listSt > 0 then
                hSt = listSt[1]
            end
        end

        if hSt ~= nil then
            local curCnt = (tonumber(hSt.totalUnitCount) or 0)
                + (tonumber(hSt.totalUnitLowCount) or 0)
                + (tonumber(hSt.totalUnitSpotlightCount) or 0)
            if curCnt <= 0 then
                for _, arrKey in ipairs({ "units", "unitsLow", "unitsSpotlight" }) do
                    local arr = hSt[arrKey]
                    if type(arr) == "table" then
                        for i = 1, #arr do
                            curCnt = curCnt + (tonumber(arr[i] and arr[i].unitCount) or 0)
                        end
                    end
                end
            end

            local endMs = tonumber(hSt.endTime) or 0
            local remMs = math.max(0, endMs - nowMs)
            local isFin = (endMs > 0 and remMs <= 0)
            if HealingHandler.IsHealingFinished then
                local okF, rFin, rRemMs = pcall(HealingHandler.IsHealingFinished, HealingHandler, hSt, nil)
                if okF then
                    isFin = (rFin == true)
                    if tonumber(rRemMs) then
                        remMs = math.max(0, tonumber(rRemMs))
                    end
                end
            end
            local remSec = math.max(0, math.ceil(remMs / 1000))
            local targetBid = hSt.buildingId or hospObj.id

            if isFin then
                self._healEndTimerTarget = nil
                if HealingHandler.HealingEndReq then
                    local healedN = math.max(1, math.floor(curCnt))
                    local okEnd = pcall(HealingHandler.HealingEndReq, HealingHandler, targetBid, function(isCommonAck)
                        if isCommonAck and GameServerLog then
                            pcall(GameServerLog, "AutoFogTrain", "HEAL_COLLECT", tostring(healedN), tostring(targetBid))
                        end
                        -- Immediately chain next wounded batch the instant healed troops are collected!
                        scheduleImmediateWake(80)
                    end)
                    if okEnd then
                        self.autoHealWait = 800
                    end
                end
                return
            end

            -- Active healing in progress: request Alliance Help & arm exact one-shot timer for (remMs + 80ms)
            local helpHospObj = (myCity.GetBuildingObj and targetBid and myCity:GetBuildingObj(targetBid)) or hospObj
            requestHospitalAllianceHelp(helpHospObj, endMs)

            if endMs > 0 and self._healEndTimerTarget ~= endMs and GameTimer and GameTimer.RegisterEventTimer then
                self._healEndTimerTarget = endMs
                local waitExactMs = math.max(80, math.min(remMs + 80, 3600000))
                pcall(GameTimer.RegisterEventTimer, GameTimer, waitExactMs, function()
                    if self._healEndTimerTarget == endMs then
                        self._healEndTimerTarget = nil
                    end
                    self.autoHealTick = 0
                    if CityBuildHandler and CityBuildHandler.AutoHealTick then
                        pcall(CityBuildHandler.AutoHealTick, CityBuildHandler, nil, nil, true)
                    end
                end)
            end

            local _, remWounded = collectWoundedTable()
            self._healWaitingRss = false
            emitHealStat("HEALING", curCnt, remWounded, remSec)
            self.autoHealWait = (remMs <= 3500) and math.max(150, remMs + 100) or 4000
            return
        end

        self._healEndTimerTarget = nil

        -- 2. Hospital is IDLE -> check wounded troops & start healing immediately (0 Gems!)
        local unitsToHeal, totalWounded = collectWoundedTable()
        if totalWounded <= 0 or #unitsToHeal == 0 then
            self._healWaitingRss = false
            emitHealStat("IDLE", 0, 0, 0)
            self.autoHealWait = 5000
            return
        end

        -- Optional batch cap from save/autotrain_heal_batch.txt (0 = heal max affordable at once)
        local batchCap = 0
        if io and io.open then
            local fb = io.open(cacheDir .. "autotrain_heal_batch.txt", "r")
            if fb then
                local rawB = fb:read("*a") or ""
                fb:close()
                batchCap = tonumber((string.match(rawB, "(%d+)"))) or 0
            end
        end

        -- Compute exact affordable count per wounded stack directly (crash-proof, 0 assert, T5-buff aware!)
        local availRes = {
            Food  = (CityBuildRssHandler and CityBuildRssHandler.GetUserRss and tonumber((CityBuildRssHandler:GetUserRss(const_pb.Food))))  or 0,
            Wood  = (CityBuildRssHandler and CityBuildRssHandler.GetUserRss and tonumber((CityBuildRssHandler:GetUserRss(const_pb.Wood))))  or 0,
            Stone = (CityBuildRssHandler and CityBuildRssHandler.GetUserRss and tonumber((CityBuildRssHandler:GetUserRss(const_pb.Stone)))) or 0,
            Coin  = (CityBuildRssHandler and CityBuildRssHandler.GetUserRss and tonumber((CityBuildRssHandler:GetUserRss(const_pb.Coin))))  or 0,
        }
        local rssKeys = { "Food", "Wood", "Stone", "Coin" }

        local function calcStackResCost(baseVal, cnt, tier)
            baseVal = tonumber(baseVal) or 0
            if baseVal <= 0 or cnt <= 0 then return 0 end
            if HealingHandler.GetHealingResCost then
                local okC, cVal = pcall(HealingHandler.GetHealingResCost, HealingHandler, baseVal, cnt, nil, tier)
                if okC and type(cVal) == "number" then
                    return math.max(0, math.ceil(cVal))
                end
            end
            local raw = math.ceil(baseVal * cnt) * 0.4
            local buff = 0
            if BuffHandler and BuffHandler.GetBuffValueById and BuffData then
                if BuffData.Healing_Cost_Buff then
                    local okB1, b1 = pcall(BuffHandler.GetBuffValueById, BuffHandler, BuffData.Healing_Cost_Buff)
                    if okB1 then buff = buff + (tonumber(b1) or 0) end
                end
                if tonumber(tier) == 5 and BuffData.T5_Healing_Cost_Buff then
                    local okB5, b5 = pcall(BuffHandler.GetBuffValueById, BuffHandler, BuffData.T5_Healing_Cost_Buff)
                    if okB5 then buff = buff + (tonumber(b5) or 0) end
                end
            end
            if buff > 0 then
                raw = math.max(0, raw * (1.0 - buff))
            end
            return math.ceil(raw)
        end

        local lowCapRem = 99999999
        if HealingHandler.GetLowUnitCapacity then
            local okLC, lc = pcall(HealingHandler.GetLowUnitCapacity, HealingHandler, nil)
            if okLC and tonumber(lc) and tonumber(lc) > 0 then lowCapRem = math.floor(tonumber(lc)) end
        end
        local spotCapRem = 99999999
        if HealingHandler.GetSpotlightUnitCapacity then
            local okSC, sc = pcall(HealingHandler.GetSpotlightUnitCapacity, HealingHandler, nil)
            if okSC and tonumber(sc) and tonumber(sc) > 0 then spotCapRem = math.floor(tonumber(sc)) end
        end

        local remBatch = (batchCap > 0) and batchCap or 99999999
        local estHealSec = 0
        local healSpd = 0
        if BuffHandler and BuffHandler.GetBuffValueByKey then
            local okSp, spV = pcall(BuffHandler.GetBuffValueByKey, BuffHandler, "Heal_Speed")
            if okSp then healSpd = tonumber(spV) or 0 end
        end

        for i = 1, #unitsToHeal do
            local u = unitsToHeal[i]
            local want = math.max(0, math.floor(tonumber(u.badHurt) or 0))
            if want > remBatch then want = remBatch end
            if u.type == "lowUnit" and want > lowCapRem then want = lowCapRem end
            if u.type == "spotlightUnit" and want > spotCapRem then want = spotCapRem end

            local ud = (TrainingHandler and TrainingHandler.GetUnitData and u.unitId and TrainingHandler:GetUnitData(u.unitId)) or nil
            if want > 0 and type(ud) == "table" then
                u.Type = ud.Type
                u.Tier = ud.Tier
                local function fitsAvail(n)
                    if n <= 0 then return true end
                    for ri = 1, 4 do
                        local rk = rssKeys[ri]
                        local needR = calcStackResCost(ud[rk], n, ud.Tier)
                        if needR > availRes[rk] then
                            return false
                        end
                    end
                    return true
                end

                local chosen = 0
                if fitsAvail(want) then
                    chosen = want
                elseif fitsAvail(1) then
                    local lo, hi = 1, want - 1
                    while lo <= hi do
                        local mid = math.floor((lo + hi) / 2)
                        if fitsAvail(mid) then
                            chosen = mid
                            lo = mid + 1
                        else
                            hi = mid - 1
                        end
                    end
                end

                u.toHealCount = chosen
                if chosen > 0 then
                    for ri = 1, 4 do
                        local rk = rssKeys[ri]
                        local spentR = calcStackResCost(ud[rk], chosen, ud.Tier)
                        availRes[rk] = math.max(0, availRes[rk] - spentR)
                    end
                    remBatch = math.max(0, remBatch - chosen)
                    if u.type == "lowUnit" then lowCapRem = math.max(0, lowCapRem - chosen) end
                    if u.type == "spotlightUnit" then spotCapRem = math.max(0, spotCapRem - chosen) end
                    local rawT = (tonumber(ud.HealTime) or 0) * chosen
                    if rawT > 0 then
                        estHealSec = estHealSec + math.ceil(rawT / (1.0 + math.max(0, healSpd)))
                    end
                end
            else
                u.toHealCount = 0
            end
        end

        local function sumPlannedHeal()
            local s = 0
            for i = 1, #unitsToHeal do
                local n = math.max(0, math.floor(tonumber(unitsToHeal[i].toHealCount) or 0))
                unitsToHeal[i].toHealCount = n
                s = s + n
            end
            return s
        end

        local planned = sumPlannedHeal()
        local finalCost = nil

        -- Optional verification against HealingHandler:GetHealingCost (never aborts if GetHealingCost throws; only trims if lackRes > 0!)
        if planned > 0 and HealingHandler.GetHealingCost then
            for attempt = 1, 4 do
                local okCost, costTbl = pcall(HealingHandler.GetHealingCost, HealingHandler, unitsToHeal, nil, 0)
                if not okCost or type(costTbl) ~= "table" then
                    break
                end
                finalCost = costTbl
                local hasLack = false
                if type(costTbl.lackRes) == "table" then
                    for _, lv in pairs(costTbl.lackRes) do
                        if (tonumber(lv) or 0) > 0 then hasLack = true; break end
                    end
                end
                if not hasLack then
                    break
                end
                if attempt == 4 then
                    for i = 1, #unitsToHeal do unitsToHeal[i].toHealCount = 0 end
                    planned = 0
                    break
                end
                for i = 1, #unitsToHeal do
                    local oldN = unitsToHeal[i].toHealCount or 0
                    if oldN > 0 then
                        local newN = math.floor(oldN * 0.95)
                        if newN >= oldN then newN = oldN - 1 end
                        unitsToHeal[i].toHealCount = math.max(0, newN)
                    end
                end
                planned = sumPlannedHeal()
                if planned <= 0 then break end
            end
        end

        if planned <= 0 then
            self._healWaitingRss = true
            emitHealStat("NO_RSS", 0, totalWounded, 0)
            self.autoHealWait = 4500
            return
        end

        self._healWaitingRss = false
        if HealingHandler.HealingBeginReq then
            local estSec = math.max(3, math.ceil(tonumber((finalCost and finalCost.Time) or estHealSec) or 3))
            local sendPlanned = planned
            local sendTotalW  = totalWounded
            local sendHospObj = hospObj
            local okStart = pcall(HealingHandler.HealingBeginReq, HealingHandler, sendHospObj.id, unitsToHeal, false, function(isCommonAck)
                if isCommonAck then
                    if GameServerLog then
                        pcall(GameServerLog, "AutoFogTrain", "HEAL_START", tostring(sendPlanned) .. "|" .. tostring(sendTotalW), tostring(estSec))
                    end
                    requestHospitalAllianceHelp(sendHospObj, 0)
                    -- Wake immediately to arm the exact completion timer & confirm Alliance Help
                    scheduleImmediateWake(150)
                end
            end, nil, 0)
            if okStart then
                self.autoHealWait = 900
            end
        end
    end)
    if not okHl and GameServerLog then
        pcall(GameServerLog, "AutoFogHealErr", tostring(errHl), "0", "0")
    end
end
""", '@CBH_AutoHealTick.lua')
    p_ahl['src'] = cbh_src

    global _CACHED_CBH_AUTO_PROTOS
    _CACHED_CBH_AUTO_PROTOS = copy.deepcopy((p_irb, p_cab, p_pab, p_aal, p_sab, p_asp, p_ahl, p_abt))

    # Register InspectRealBuilding, CanAutoBuildNew, PickAutoBuildPos, AutoArrangeCityLayout, SolveAutoBuildTarget, AutoSpeedupTick, AutoHealTick, AutoBuildTick on CityBuildHandler
    cbh_idx_irb = len(cbh_top['protos']); cbh_top['protos'].append(p_irb)
    cbh_idx_cab = len(cbh_top['protos']); cbh_top['protos'].append(p_cab)
    cbh_idx_pab = len(cbh_top['protos']); cbh_top['protos'].append(p_pab)
    cbh_idx_aal = len(cbh_top['protos']); cbh_top['protos'].append(p_aal)
    cbh_idx_sab = len(cbh_top['protos']); cbh_top['protos'].append(p_sab)
    cbh_idx_asp = len(cbh_top['protos']); cbh_top['protos'].append(p_asp)
    cbh_idx_ahl = len(cbh_top['protos']); cbh_top['protos'].append(p_ahl)
    cbh_idx_abt = len(cbh_top['protos']); cbh_top['protos'].append(p_abt)

    k_cbh_top_self = add_const(cbh_top, 'CityBuildHandler')
    k_cbh_top_irb  = add_const(cbh_top, 'InspectRealBuilding')
    k_cbh_top_cab  = add_const(cbh_top, 'CanAutoBuildNew')
    k_cbh_top_pab  = add_const(cbh_top, 'PickAutoBuildPos')
    k_cbh_top_aal  = add_const(cbh_top, 'AutoArrangeCityLayout')
    k_cbh_top_sab  = add_const(cbh_top, 'SolveAutoBuildTarget')
    k_cbh_top_asp  = add_const(cbh_top, 'AutoSpeedupTick')
    k_cbh_top_ahl  = add_const(cbh_top, 'AutoHealTick')
    k_cbh_top_abt  = add_const(cbh_top, 'AutoBuildTick')

    cbh_top_base_code  = cbh_top['code'][:-1]
    cbh_top_base_lines = cbh_top['lines'][:-1]
    cbh_top_last_ln    = cbh_top['lines'][-1]
    cbh_top_tail = [
        ABx('GETGLOBAL', 4, k_cbh_top_self),
        ABx('LOADK',     5, k_cbh_top_irb),
        ABx('CLOSURE',   6, cbh_idx_irb),
        ABC('SETTABLE',  4, 5, 6),
        ABx('LOADK',     5, k_cbh_top_cab),
        ABx('CLOSURE',   6, cbh_idx_cab),
        ABC('SETTABLE',  4, 5, 6),
        ABx('LOADK',     5, k_cbh_top_pab),
        ABx('CLOSURE',   6, cbh_idx_pab),
        ABC('SETTABLE',  4, 5, 6),
        ABx('LOADK',     5, k_cbh_top_aal),
        ABx('CLOSURE',   6, cbh_idx_aal),
        ABC('SETTABLE',  4, 5, 6),
        ABx('LOADK',     5, k_cbh_top_sab),
        ABx('CLOSURE',   6, cbh_idx_sab),
        ABC('SETTABLE',  4, 5, 6),
        ABx('LOADK',     5, k_cbh_top_asp),
        ABx('CLOSURE',   6, cbh_idx_asp),
        ABC('SETTABLE',  4, 5, 6),
        ABx('LOADK',     5, k_cbh_top_ahl),
        ABx('CLOSURE',   6, cbh_idx_ahl),
        ABC('SETTABLE',  4, 5, 6),
        ABx('LOADK',     5, k_cbh_top_abt),
        ABx('CLOSURE',   6, cbh_idx_abt),
        ABC('SETTABLE',  4, 5, 6),
        ABC('RETURN',    0, 1, 0),
    ]
    cbh_top['code']  = cbh_top_base_code + cbh_top_tail
    cbh_top['lines'] = cbh_top_base_lines + [cbh_top_last_ln] * len(cbh_top_tail)
    cbh_top['stack'] = max(cbh_top['stack'], 10)
    for loc in cbh_top['locs']:
        if loc[2] >= len(cbh_top_base_code):
            loc[2] = len(cbh_top['code']) - 1

    patched_cbh = encode_ls(cbh_top, cbh_r.header, 'CityBuildHandler.ls', len(raw_cbh))
    return patched_cbr, patched_th, patched_cbh