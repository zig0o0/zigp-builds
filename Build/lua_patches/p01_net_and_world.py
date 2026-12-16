# ==============================================================================
# PATCH GROUP 01: ANTI-CHEAT LOG FILTER, FOG MGR, WORLD MAP & RSS FARMING
# ==============================================================================
import struct
from .core_codec import (
    crypt_ls, Reader, Writer, OPNAMES, OPCODES,
    ABC, ABx, AsBx, RK, add_const, compile_lua_proto, encode_ls,
    proto_const_strs, find_proto, replace_const,
)

def build_net_and_world_patches(raw_net, raw_fog, raw_wmh, raw_wm, raw_rss):
    # =========================================================================
    # 0. Patch NetMessageMgr.ls
    #    Proto #7 (GameServerLog): Filter out any "AutoFog*" events so they ONLY
    #    write to local save/log.txt via GameRoot_ForceLogToConsole and NEVER
    #    get sent over the network via ApiClientLogReq or saved in ServerLogSav.
    # =========================================================================
    net_dec = crypt_ls(raw_net, 'NetMessageMgr.ls', encrypt=False)
    net_r = Reader(net_dec)
    net_top = net_r.proto()

    net_p7 = find_proto(
        net_top,
        required_strs=('LoginMgr', 'ServerLogSav', 'ApiClientLogReq', 'GameRoot_ForceLogToConsole'),
        label='NetMessageMgr:GameServerLog',
    )
    assert OPNAMES[net_p7['code'][12] & 0x3F] == 'GETGLOBAL', "Unexpected NetMessageMgr [12]"
    assert OPNAMES[net_p7['code'][75] & 0x3F] == 'GETUPVAL', "Unexpected NetMessageMgr [75]"
    assert OPNAMES[net_p7['code'][118] & 0x3F] == 'GETUPVAL', "Unexpected NetMessageMgr [118]"
    assert OPNAMES[net_p7['code'][153] & 0x3F] == 'RETURN' and len(net_p7['code']) == 154, "Unexpected NetMessageMgr len"
    k_net_string   = add_const(net_p7, 'string')
    k_net_find     = add_const(net_p7, 'find')
    k_net_AutoFog  = add_const(net_p7, 'AutoFog')
    k_net_LoginMgr = add_const(net_p7, 'LoginMgr')

    # Keep [000]..[153] at exact indices; append 3 trampolines at [154]:
    # 1) [012] -> [154]: if string.find(Ename, 'AutoFog') then JMP [106] (local log only, skip ServerLogSav)
    # 2) [118] -> [163]: if string.find(Ename, 'AutoFog') then JMP [153] (RETURN before ApiClientLogReq)
    # 3) [075] -> [172]: if string.find(stttt, 'AutoFog') then JMP [094] (FORLOOP, skip flushing old ServerLogSav)
    net_p7['code'][12]  = AsBx('JMP', 0, 154 - 13)
    net_p7['code'][118] = AsBx('JMP', 0, 163 - 119)
    net_p7['code'][75]  = AsBx('JMP', 0, 172 - 76)

    net_tail = [
        # [154] Trampoline 1 (from [012])
        ABx('GETGLOBAL', 6, k_net_string),
        ABC('GETTABLE', 6, 6, RK(k_net_find)),
        ABC('MOVE', 7, 0, 0),
        ABx('LOADK', 8, k_net_AutoFog),
        ABC('CALL', 6, 3, 2),
        ABC('TEST', 6, 0, 1),
        AsBx('JMP', 0, 106 - 161), # [160] -> [106]
        ABx('GETGLOBAL', 6, k_net_LoginMgr), # [161] original [012]: GETGLOBAL R6, 'LoginMgr'
        AsBx('JMP', 0, 13 - 163),  # [162] -> [013]

        # [163] Trampoline 2 (from [118])
        ABx('GETGLOBAL', 7, k_net_string),
        ABC('GETTABLE', 7, 7, RK(k_net_find)),
        ABC('MOVE', 8, 0, 0),
        ABx('LOADK', 9, k_net_AutoFog),
        ABC('CALL', 7, 3, 2),
        ABC('TEST', 7, 0, 1),
        AsBx('JMP', 0, 153 - 170), # [169] -> [153] RETURN
        ABC('GETUPVAL', 7, 4, 0),  # [170] original [118]: GETUPVAL R7, 4 (zlib_compress)
        AsBx('JMP', 0, 119 - 172), # [171] -> [119]

        # [172] Trampoline 3 (from [075])
        ABx('GETGLOBAL', 12, k_net_string),
        ABC('GETTABLE', 12, 12, RK(k_net_find)),
        ABC('MOVE', 13, 11, 0),
        ABx('LOADK', 14, k_net_AutoFog),
        ABC('CALL', 12, 3, 2),
        ABC('TEST', 12, 0, 1),
        AsBx('JMP', 0, 94 - 179),  # [178] -> [094] FORLOOP
        ABC('GETUPVAL', 12, 4, 0), # [179] original [075]: GETUPVAL R12, 4
        AsBx('JMP', 0, 76 - 181),  # [180] -> [076]
        ABC('RETURN', 0, 1, 0),    # [181] mandatory final OP_RETURN for luaG_checkcode
    ]
    net_p7['code'].extend(net_tail)
    net_p7['lines'].extend([net_p7['lines'][-1]] * len(net_tail))
    net_p7['stack'] = max(net_p7['stack'], 20)

    patched_net = encode_ls(net_top, net_r.header, 'NetMessageMgr.ls', len(raw_net))

    # =========================================================================
    # A. Patch FogMgr.ls
    #    1. Proto #60 (RebuildConnections): use WorldMapHandler:GetChar instead of WorldMgr:FindObjForId
    #    2. Proto #67 (HandleUpdateFogInfoNtf): set threshold 150.0 -> 0.0 so OpenFogs runs immediately
    # =========================================================================
    fog_dec = crypt_ls(raw_fog, 'FogMgr.ls', encrypt=False)
    fog_r = Reader(fog_dec)
    fog_top = fog_r.proto()

    fog_p60 = find_proto(
        fog_top,
        required_strs=('WorldMapHandler', 'GetMyCityId', 'WorldMgr', 'FindObjForId', 'm_isBuildConnection'),
        label='FogMgr:RebuildConnections',
    )
    replace_const(fog_p60, 'WorldMgr', 'WorldMapHandler', label='FogMgr:RebuildConnections')
    replace_const(fog_p60, 'FindObjForId', 'GetChar', label='FogMgr:RebuildConnections')

    fog_p67 = find_proto(
        fog_top,
        required_strs=('m_isInit', 'OpenFogs', 'BuildFogExpand'),
        required_nums=(150.0,),
        label='FogMgr:HandleUpdateFogInfoNtf',
    )
    replace_const(fog_p67, 150.0, 0.0, label='FogMgr:HandleUpdateFogInfoNtf')

    patched_fog = encode_ls(fog_top, fog_r.header, 'FogMgr.ls', len(raw_fog))

    # =========================================================================
    # B. Patch WorldMapHandler.ls
    #    - Proto #147 (HandleScoutUpdateNtf): [018] JMP -> [071] (sBx=52) so ScoutUpdateNtf
    #      always builds & updates charObj synchronously even while inside the City.
    #    - Proto #47 (HandleWorldMapNtf): [521] JMP -> [537] (sBx=15) so Caves in WorldMapNtf
    #      always build & classify synchronously into WorldMapData.CaveIdList inside the City.
    #    - Proto #150 (HandleCaveUpdateNtf): [001] JMP -> [019] (sBx=17) so CaveUpdateNtf
    #      always builds & classifies synchronously into WorldMapData.CaveIdList inside the City.
    # =========================================================================
    wmh_dec = crypt_ls(raw_wmh, 'WorldMapHandler.ls', encrypt=False)
    wmh_r = Reader(wmh_dec)
    wmh_top = wmh_r.proto()

    def _proto_consts_str(pr):
        return [c[1] for c in pr['consts'] if c[0] == 4]

    def _force_sync_build_branch(pr, start_pc=0, end_pc=None):
        """Find GETTABLE 'isEnableBuildCharAsync'; TEST; JMP +sBx -> replace TEST with JMP +(sBx+1) to sync _BuildCharObj."""
        if end_pc is None:
            end_pc = len(pr['code'])
        patched_cnt = 0
        for pc in range(start_pc, min(end_pc, len(pr['code']) - 2)):
            ins0 = pr['code'][pc]
            if OPNAMES[ins0 & 0x3F] == 'GETTABLE':
                c0 = (ins0 >> 14) & 0x1FF
                if c0 >= 256 and (c0 - 256) < len(pr['consts']) and pr['consts'][c0 - 256][0] == 4 and pr['consts'][c0 - 256][1] == 'isEnableBuildCharAsync':
                    if OPNAMES[pr['code'][pc + 1] & 0x3F] == 'TEST' and OPNAMES[pr['code'][pc + 2] & 0x3F] == 'JMP':
                        orig_sbx = ((pr['code'][pc + 2] >> 14) & 0x3FFFF) - 131071
                        pr['code'][pc + 1] = AsBx('JMP', 0, orig_sbx + 1)
                        patched_cnt += 1
        return patched_cnt

    # 1. HandleScoutUpdateNtf (consts contain 'Scout', 'HandleMapScout', 'InOrWillEnterFTE')
    wmh_scout = find_proto(
        wmh_top,
        required_strs=('Scout', 'HandleMapScout', 'InOrWillEnterFTE'),
        label='WorldMapHandler:HandleScoutUpdateNtf',
    )
    assert OPNAMES[wmh_scout['code'][18] & 0x3F] == 'TEST', "Unexpected WMH ScoutUpdateNtf [18]"
    wmh_scout['code'][18] = AsBx('JMP', 0, 52)

    # 2. HandleWorldMapNtf:
    #    - Always allocate local `char_list` (R3) at [024..026] even when self.isEnableBuildCharAsync == false,
    #      preventing Tag_114 L640 `attempt to index local 'char_list' (a nil value)` crash!
    #    - Force Castles, Caves, Villages sync _BuildCharObj.
    wmh_p47 = find_proto(
        wmh_top,
        required_strs=('OnWorldMapViewChange', 'Castles', 'Caves', 'Villages'),
        label='WorldMapHandler:HandleWorldMapNtf',
    )
    if (OPNAMES[wmh_p47['code'][24] & 0x3F] == 'GETTABLE' and
        OPNAMES[wmh_p47['code'][25] & 0x3F] == 'TEST' and
        OPNAMES[wmh_p47['code'][26] & 0x3F] == 'JMP' and
        OPNAMES[wmh_p47['code'][27] & 0x3F] == 'NEWTABLE'):
        wmh_p47['code'][25] = AsBx('JMP', 0, 1)  # 25 + 1 + 1 = 27 -> always initialize char_list table!
    for section_key in ('Castles', 'Squares', 'Rss', 'Caves', 'Villages'):
        sec_pcs = [
            pc for pc, ins in enumerate(wmh_p47['code'])
            if OPNAMES[ins & 0x3F] == 'GETTABLE'
            and ((ins >> 14) & 0x1FF) >= 256
            and wmh_p47['consts'][((ins >> 14) & 0x1FF) - 256][0] == 4
            and wmh_p47['consts'][((ins >> 14) & 0x1FF) - 256][1] == section_key
        ]
        assert sec_pcs, f"Missing {section_key} in WMH HandleWorldMapNtf"
        assert _force_sync_build_branch(wmh_p47, sec_pcs[0], sec_pcs[0] + 40) >= 1, f"Missing async branch after {section_key}"

    # 3. HandleSquareUpdateNtf, HandleSquareMoveNtf, HandleRssUpdateNtf, HandleCaveUpdateNtf & HandleCastleUpdateNtf
    wmh_square_ntf = find_proto(
        wmh_top,
        required_strs=('Square', 'HandleSquareUpdateNtf_BuildCharCB'),
        label='WorldMapHandler:HandleSquareUpdateNtf',
    )
    assert _force_sync_build_branch(wmh_square_ntf) == 1, "Unexpected WMH SquareUpdateNtf"

    wmh_square_move_ntf = find_proto(
        wmh_top,
        required_strs=('Square', 'HandleSquareMoveNtf_BuildCharCB', 'isEnableBuildCharAsync'),
        label='WorldMapHandler:HandleSquareMoveNtf',
    )
    assert _force_sync_build_branch(wmh_square_move_ntf) == 1, "Unexpected WMH SquareMoveNtf"

    wmh_rss_ntf = find_proto(
        wmh_top,
        required_strs=('Rss', 'HandleSimpleRssUpdateNtf', 'isEnableBuildCharAsync'),
        label='WorldMapHandler:HandleRssUpdateNtf',
    )
    assert _force_sync_build_branch(wmh_rss_ntf) == 1, "Unexpected WMH RssUpdateNtf"

    wmh_cave_ntf = find_proto(
        wmh_top,
        required_strs=('Cave', '_AddAndClassifyChar'),
        label='WorldMapHandler:HandleCaveUpdateNtf',
    )
    assert _force_sync_build_branch(wmh_cave_ntf) == 1, "Unexpected WMH CaveUpdateNtf"

    wmh_castle_ntf = find_proto(
        wmh_top,
        required_strs=('Castle', '_AddAndClassifyChar', 'OnCharUpdateNtf', 'isEnableBuildCharAsync'),
        label='WorldMapHandler:HandleCastleUpdateNtf',
    )
    assert _force_sync_build_branch(wmh_castle_ntf) == 1, "Unexpected WMH CastleUpdateNtf"

    # 4. IsStayAfterBattleForTarget: when GetChar(targetId) is nil (remote searched Barbarian outside City view),
    #    fall through to self:IsStayAfterBattle(nil) ([026]) instead of returning false ([042]) so StayAfterBattle works from City!
    wmh_stay_tgt = find_proto(
        wmh_top,
        required_strs=('IsInBattleField', 'selectedChar', 'NpcPlayer', 'IsStayAfterBattle'),
        label='WorldMapHandler:IsStayAfterBattleForTarget',
    )
    assert OPNAMES[wmh_stay_tgt['code'][14] & 0x3F] == 'TEST' and OPNAMES[wmh_stay_tgt['code'][15] & 0x3F] == 'JMP', "Unexpected WMH IsStayAfterBattleForTarget"
    wmh_stay_tgt['code'][15] = AsBx('JMP', 0, 26 - 16)

    patched_wmh = encode_ls(wmh_top, wmh_r.header, 'WorldMapHandler.ls', len(raw_wmh))

    # =========================================================================
    # B2. Patch WorldMgr.ls
    #     Proto #122 (DispatchTroopReq):
    #     - [002] JMP -> [005] (sBx=2) so DispatchTroopReq works even inside the City (not isEntered)
    #     - [046] JMP -> [049] (sBx=2) to skip SendAttackPlayTracking client tracking
    #     Proto #122 Child #0 (ApiDispatchTroopAck callback):
    #     - Log GameServerLog("AutoFogFarmAck", tostring(content.Code), "", "")
    # =========================================================================
    wm_dec = crypt_ls(raw_wm, 'WorldMgr.ls', encrypt=False)
    wm_r = Reader(wm_dec)
    wm_top = wm_r.proto()

    wm_p122 = find_proto(
        wm_top,
        required_strs=('isEntered', 'ApiDispatchTroopReq', 'SendAttackPlayTracking'),
        label='WorldMgr:DispatchTroopReq',
    )
    assert OPNAMES[wm_p122['code'][2] & 0x3F] == 'TEST', "Unexpected WorldMgr:DispatchTroopReq [2]"
    assert OPNAMES[wm_p122['code'][46] & 0x3F] == 'SELF', "Unexpected WorldMgr:DispatchTroopReq [46]"
    wm_p122['code'][2]  = AsBx('JMP', 0, 2) # -> [005]
    wm_p122['code'][46] = AsBx('JMP', 0, 2) # -> [049]

    wm_p122_c0 = wm_p122['protos'][0]
    assert OPNAMES[wm_p122_c0['code'][98] & 0x3F] == 'GETUPVAL' and len(wm_p122_c0['code']) == 108, "Unexpected WorldMgr DispatchTroopReq cb"
    k_wm_GameServerLog         = add_const(wm_p122_c0, 'GameServerLog')
    k_wm_AutoFogFarmAck        = add_const(wm_p122_c0, 'AutoFogFarmAck')
    k_wm_tostring              = add_const(wm_p122_c0, 'tostring')
    k_wm_empty                 = add_const(wm_p122_c0, '')
    k_wm_RssSearchHandler      = add_const(wm_p122_c0, 'RssSearchHandler')
    k_wm_OnAutoFarmDispatchAck = add_const(wm_p122_c0, 'OnAutoFarmDispatchAck')
    wm_c0_orig_len = len(wm_p122_c0['code']) # 108
    wm_p122_c0['code'][98] = AsBx('JMP', 0, wm_c0_orig_len - 99)
    wm_c0_tail = [
        ABx('GETGLOBAL', 4, k_wm_GameServerLog),
        ABx('LOADK', 5, k_wm_AutoFogFarmAck),
        ABx('GETGLOBAL', 6, k_wm_tostring),
        ABC('GETTABLE', 7, 1, 256), # content.Code
        ABC('CALL', 6, 2, 2),
        ABx('LOADK', 7, k_wm_empty),
        ABx('LOADK', 8, k_wm_empty),
        ABC('CALL', 4, 5, 1),
        ABx('GETGLOBAL', 4, k_wm_RssSearchHandler),
        ABC('TEST', 4, 0, 0),
        AsBx('JMP', 0, 4),          # skip if RssSearchHandler is nil
        ABC('GETTABLE', 5, 4, RK(k_wm_OnAutoFarmDispatchAck)),
        ABC('TEST', 5, 0, 0),
        AsBx('JMP', 0, 3),          # skip if OnAutoFarmDispatchAck is nil
        ABC('SELF', 4, 4, RK(k_wm_OnAutoFarmDispatchAck)),
        ABC('GETTABLE', 6, 1, 256), # content.Code
        ABC('CALL', 4, 3, 1),
        ABC('GETUPVAL', 4, 2, 0),   # original [098]
        AsBx('JMP', 0, 99 - (wm_c0_orig_len + 19)),
        ABC('RETURN', 0, 1, 0),     # mandatory final OP_RETURN for luaG_checkcode
    ]
    wm_c0_tail[10] = AsBx('JMP', 0, 17 - 11) # -> index 17 (GETUPVAL)
    wm_c0_tail[13] = AsBx('JMP', 0, 17 - 14) # -> index 17 (GETUPVAL)
    wm_p122_c0['code'].extend(wm_c0_tail)
    wm_p122_c0['lines'].extend([wm_p122_c0['lines'][-1]] * len(wm_c0_tail))
    wm_p122_c0['stack'] = max(wm_p122_c0['stack'], 16)

    patched_wm = encode_ls(wm_top, wm_r.header, 'WorldMgr.ls', len(raw_wm))

    # =========================================================================
    # B3. Patch RssSearchHandler.ls (Balanced Multi-Resource Auto-Farm Engine)
    #     - Dynamically balances Food / Wood / Stone / Gold by live city stockpile,
    #       active in-flight gathering marches, and AutoBuild NO_RSS deficits!
    #     - Fairly splits idle troops across multiple open march slots when troop
    #       count is smaller than total march capacity so 1 march never hogs all troops.
    #     - Auto-collects finished Academy research & auto-unlocks Quarrying (#101)
    #       and Metallurgy (#107) when Stone/Gold farming is enabled.
    #     - Searches from highest unlocked node level (Lv 6..1), prefers Gathering
    #       Commanders & Siege load capacity, and de-conflicts occupied/failed nodes.
    # =========================================================================
    rss_dec = crypt_ls(raw_rss, 'RssSearchHandler.ls', encrypt=False)
    rss_r = Reader(rss_dec)
    rss_top = rss_r.proto()

    # --- 1. Trampoline RssSearchHandler:Search(rssType, level) -> AutoFarmTick when rssType == 0 ---
    rss_p1 = find_proto(
        rss_top,
        required_strs=('DarkFort', 'NetMessageMgr', 'HasRequest'),
        predicate=lambda p: len(p['code']) == 116,
        label='RssSearchHandler:Search',
    )
    k1_zero         = add_const(rss_p1, 0.0)
    k1_AutoFarmTick = add_const(rss_p1, 'AutoFarmTick')

    rss1_orig_len = len(rss_p1['code']) # 116
    rss_p1['code'][0] = AsBx('JMP', 0, rss1_orig_len - 1) # -> [116]

    asm_r1 = [
        ABC('EQ', 1, 1, RK(k1_zero)),                      # [116] if R1 == 0.0 then JMP [120]
        AsBx('JMP', 0, 2),                                 # [117] -> [120]
        ABC('GETUPVAL', 3, 0, 0),                          # [118] normal call: original [000]
        AsBx('JMP', 0, 1 - (rss1_orig_len + 4)),           # [119] -> [001]
        ABC('SELF', 3, 0, RK(k1_AutoFarmTick)),            # [120] self:AutoFarmTick()
        ABC('CALL', 3, 2, 1),                              # [121]
        ABC('RETURN', 0, 1, 0),                            # [122]
    ]
    rss_p1['code'].extend(asm_r1)
    rss_p1['lines'].extend([rss_p1['lines'][-1]] * len(asm_r1))
    rss_p1['stack'] = max(rss_p1['stack'], 16)
    for loc in rss_p1['locs']:
        if loc[0] in ('self', 'type', 'level', 'rssType'):
            loc[2] = len(rss_p1['code']) - 1

    # --- 2. Trampoline RssSearchHandler:HandlePointsAfterSearch(rssType, level, content) ---
    rss_p2 = find_proto(
        rss_top,
        required_strs=('CalcServerViewLevel', 'SrotRssByRemain', 'UIObjectManager'),
        predicate=lambda p: len(p['code']) == 251,
        label='RssSearchHandler:HandlePointsAfterSearch',
    )
    k2_one                        = add_const(rss_p2, 1.0)
    k2_isAutoFarmSearch           = add_const(rss_p2, 'isAutoFarmSearch')
    k2_isAutoBarbSearch           = add_const(rss_p2, 'isAutoBarbSearch')
    k2_UIObjectManager            = add_const(rss_p2, 'UIObjectManager')
    k2_SrotRssByRemain            = add_const(rss_p2, 'SrotRssByRemain')
    k2_HandleAutoFarmSearchResult = add_const(rss_p2, 'HandleAutoFarmSearchResult')
    k2_HandleAutoBarbSearchResult = add_const(rss_p2, 'HandleAutoBarbSearchResult')

    # Safe viewLevel = 1.0 when inside City (WorldMgr.viewHeight == nil)
    rss_p2['code'][4] = ABx('LOADK', 6, k2_one)
    rss_p2['code'][5] = AsBx('JMP', 0, 3) # -> [009]

    rss2_orig_len = len(rss_p2['code']) # 251
    asm_r2, lbl_r2, fix_r2 = [], {}, []
    def emit_r2(ins): asm_r2.append(ins)
    def jmp_r2(lbl):
        fix_r2.append((len(asm_r2), lbl))
        asm_r2.append(0)
    def mark_r2(lbl): lbl_r2[lbl] = rss2_orig_len + len(asm_r2)
    lbl_r2['orig_099'] = 99
    lbl_r2['orig_214'] = 214

    # At [098] (#Points == 0): route AutoFarm or AutoBarb search results silently without UI warning popup
    mark_r2('on_empty_points')
    emit_r2(ABC('GETTABLE', 12, 0, RK(k2_isAutoFarmSearch)))
    emit_r2(ABC('TEST', 12, 0, 1))
    jmp_r2('run_autofarm_result')
    emit_r2(ABC('GETTABLE', 12, 0, RK(k2_isAutoBarbSearch)))
    emit_r2(ABC('TEST', 12, 0, 1))
    jmp_r2('run_autobarb_result')
    emit_r2(ABx('GETGLOBAL', 12, k2_UIObjectManager))
    jmp_r2('orig_099')

    # At [211] (#Points > 0, sorted by nearest distance to city):
    mark_r2('on_has_points')
    emit_r2(ABC('GETTABLE', 12, 0, RK(k2_isAutoFarmSearch)))
    emit_r2(ABC('TEST', 12, 0, 1))
    jmp_r2('run_autofarm_result')
    emit_r2(ABC('GETTABLE', 12, 0, RK(k2_isAutoBarbSearch)))
    emit_r2(ABC('TEST', 12, 0, 1))
    jmp_r2('run_autobarb_result')
    emit_r2(ABC('SELF', 12, 0, RK(k2_SrotRssByRemain)))
    emit_r2(ABC('MOVE', 14, 8, 0))
    emit_r2(ABC('CALL', 12, 3, 1))
    jmp_r2('orig_214')

    mark_r2('run_autofarm_result')
    emit_r2(ABC('SELF', 12, 0, RK(k2_HandleAutoFarmSearchResult)))
    emit_r2(ABC('MOVE', 14, 1, 0)) # rssType
    emit_r2(ABC('MOVE', 15, 2, 0)) # level
    emit_r2(ABC('MOVE', 16, 8, 0)) # key
    emit_r2(ABC('CALL', 12, 5, 1))
    emit_r2(ABC('RETURN', 0, 1, 0))

    mark_r2('run_autobarb_result')
    emit_r2(ABC('SELF', 12, 0, RK(k2_HandleAutoBarbSearchResult)))
    emit_r2(ABC('MOVE', 14, 1, 0)) # rssType
    emit_r2(ABC('MOVE', 15, 2, 0)) # level
    emit_r2(ABC('MOVE', 16, 8, 0)) # key
    emit_r2(ABC('CALL', 12, 5, 1))
    emit_r2(ABC('RETURN', 0, 1, 0))

    rss_p2['code'][98]  = AsBx('JMP', 0, lbl_r2['on_empty_points'] - 99)
    rss_p2['code'][211] = AsBx('JMP', 0, lbl_r2['on_has_points'] - 212)

    for idx_f, lbl_f in fix_r2:
        target_pc = lbl_r2[lbl_f]
        curr_pc = rss2_orig_len + idx_f
        asm_r2[idx_f] = AsBx('JMP', 0, target_pc - (curr_pc + 1))

    rss_p2['code'].extend(asm_r2)
    rss_p2['lines'].extend([rss_p2['lines'][-1]] * len(asm_r2))
    rss_p2['stack'] = max(rss_p2['stack'], 24)
    for loc in rss_p2['locs']:
        if loc[2] >= 250:
            loc[2] = len(rss_p2['code']) - 1

    # --- 3. Compile Balanced Auto-Farm Methods on RssSearchHandler ---
    rss_src = rss_top['protos'][-1]['src']

    p_rss_isgath = compile_lua_proto(r"""
return function(self, hid)
    if hid == nil then
        return false
    end
    local gatherHeroIds = {
        [15]  = true, -- Joan of Arc (4,9,14)
        [24]  = true, -- Centurion (4,9,12)
        [32]  = true, -- Cleopatra VII (4,9,14)
        [33]  = true, -- Constance (4,9,11)
        [34]  = true, -- Gaius Marius (5,9,11)
        [38]  = true, -- Sarka (4,9,11)
        [102] = true, -- Seondeok (4,9,12)
        [105] = true, -- Ishida Mitsunari (4,9,14)
        [116] = true, -- Matilda of Flanders (4,9,13)
        [134] = true, -- Queen Tamar (4,9,14)
        [463] = true, -- Wak Chanil Ajaw (4,9,13)
        [572] = true, -- Casimir III (4,9,13)
        [573] = true, -- Pepin III (4,9,14)
        [627] = true, -- Yahya ibn Khalid (4,9,15)
    }

    if HeroHandler and HeroHandler.GetHeroTags then
        local okT, tags = pcall(HeroHandler.GetHeroTags, HeroHandler, hid)
        if okT and type(tags) == "table" and #tags > 0 then
            for _, tag in ipairs(tags) do
                if tonumber(tag) == 9 then
                    return true
                end
            end
            return false
        end
    end

    if HeroHandler and HeroHandler.GetHeroConfig then
        local okC, cfg = pcall(HeroHandler.GetHeroConfig, HeroHandler, hid)
        local tCfg = type(cfg)
        if okC and (tCfg == "table" or tCfg == "userdata") then
            if type(cfg.Tag) == "string" and cfg.Tag ~= "" then
                for tok in string.gmatch(cfg.Tag, "[^,]+") do
                    if tonumber(tok) == 9 then
                        return true
                    end
                end
                return false
            elseif tonumber(cfg.Tag) ~= nil then
                return (tonumber(cfg.Tag) == 9)
            elseif cfg.Tag1 ~= nil or cfg.Tag2 ~= nil or cfg.Tag3 ~= nil then
                return (tonumber(cfg.Tag1) == 9 or tonumber(cfg.Tag2) == 9 or tonumber(cfg.Tag3) == 9)
            end
        end
    end

    return (gatherHeroIds[tonumber(hid) or 0] == true)
end
""", '@RSH_IsGatheringHero.lua')
    p_rss_isgath['src'] = rss_src

    p_rss_ack = compile_lua_proto(r"""
return function(self, code)
    if self and self._barbPendingHeroId and self.OnAutoBarbDispatchAck then
        self:OnAutoBarbDispatchAck(code)
    end
    if not self or not self._lastPendingHeroId then
        return
    end
    local nowMs = (GameTimer and GameTimer.ServerTime and tonumber((GameTimer:ServerTime()))) or 0
    local pendTs = tonumber(self._lastPendingTs) or 0
    if pendTs > 0 and nowMs > pendTs and (nowMs - pendTs) > 20000 then
        self._lastPendingHeroId = nil
        self._lastPendingCharId = nil
        self._lastPendingResIdx = nil
        return
    end

    local okCode = (error_pb and error_pb.OK) or 1
    local numCode = tonumber(code)
    local isOk = (code == okCode) or (numCode == 0) or (numCode == 1)

    if isOk then
        local rIdx = tonumber(self._lastPendingResIdx) or 0
        if rIdx >= 1 and rIdx <= 4 then
            if type(self._farmResCount) ~= "table" then self._farmResCount = {} end
            self._farmResCount[rIdx] = (tonumber(self._farmResCount[rIdx]) or 0) + 1
        end
        self._lastPendingHeroId = nil
        self._lastPendingCharId = nil
        self._lastPendingResIdx = nil
        self.autoFarmWaitMs = 50
        self.autoFarmTick = 0
        local wantBurst = (self._farmCanAckBurst == true)
        self._farmCanAckBurst = false
        if wantBurst and (not self._farmDispatching) and (not self._farmInAckChain) and self.AutoFarmTick then
            self._farmInAckChain = true
            pcall(self.AutoFarmTick, self)
            self._farmInAckChain = false
        end
        return
    else
        -- Code 164 = march queue full (not a bad node); other errors = node occupied/invalid -> blacklist node 5 min
        if numCode ~= 164 and self._lastPendingCharId then
            local badCid = tostring(self._lastPendingCharId)
            if type(self._farmBadNodes) ~= "table" then self._farmBadNodes = {} end
            self._farmBadNodes[badCid] = nowMs + 300000
            if type(self._farmClaimedNodes) == "table" then
                self._farmClaimedNodes[badCid] = nil
                if self.SyncAutoFarmClaimsFile then
                    local cDirAck = (eng and eng.GetCachePath and eng.GetCachePath()) or nil
                    pcall(self.SyncAutoFarmClaimsFile, self, cDirAck, nowMs)
                end
            end
        end
        if self._lastPendingHeroId and type(self._farmMarchByHero) == "table" then
            self._farmMarchByHero[self._lastPendingHeroId] = nil
        end
        self._farmSweepActive = false
        self._farmSteppingActive = false
        self._farmSweepBest = nil
        self._farmCurLv = 0
        self._farmSweepLv = 0
        self._farmOrderIdx = 1
        self._farmCanAckBurst = false
        self.autoFarmWaitMs = (numCode == 164) and 5000 or 150
    end

    self._lastPendingHeroId = nil
    self._lastPendingCharId = nil
    self._lastPendingResIdx = nil
end
""", '@RSH_OnAutoFarmDispatchAck.lua')
    p_rss_ack['src'] = rss_src

    p_rss_tick = compile_lua_proto(r"""
return function(self)
    if not self or not GameTimer or not GameTimer.ServerTime then
        return
    end
    if GameLoadingMgr and not GameLoadingMgr.isLogicLoadingPhaseEnd then
        return
    end
    local nowMs = tonumber((GameTimer:ServerTime())) or 0
    if nowMs <= 0 then
        return
    end

    local fastWake = false
    local cDirFast = (eng and eng.GetCachePath and eng.GetCachePath()) or nil
    if cDirFast and Utils and Utils.FileExists then
        local onNow = (Utils:FileExists(cDirFast .. "autofarm.on") == true)
        if onNow and (not self._farmLastOnSeen) then
            fastWake = true
            self._farmLastOnSeen = true
        elseif not onNow then
            self._farmLastOnSeen = false
        end
    end

    local waitMs = tonumber(self.autoFarmWaitMs) or 2500
    local prevTick = tonumber(self.autoFarmTick) or 0
    if (not fastWake) and prevTick > 0 and nowMs >= prevTick and (nowMs - prevTick) < waitMs then
        return
    end
    self.autoFarmTick = nowMs
    self.autoFarmWaitMs = 2500

    if not WorldMapHandler or not WorldMapHandler.GetMyCityId or not WorldMapHandler.GetChar then
        return
    end
    local cityId = WorldMapHandler:GetMyCityId()
    local cityChar = cityId and WorldMapHandler:GetChar(cityId) or nil
    if not cityChar then
        if CityBuildHandler and WorldMgr and WorldMgr.UpdateViewReq then
            local mp = (CityBuildHandler.GetMyCityPos and CityBuildHandler:GetMyCityPos()) or nil
            if mp == nil and CityBuildHandler.GetMyCity then
                local mc = CityBuildHandler:GetMyCity()
                mp = type(mc) == "table" and mc.pos or nil
            end
            local mpx, mpy = nil, nil
            if type(mp) == "table" then
                mpx = tonumber(mp.x or mp.X)
                mpy = tonumber(mp.y or mp.Y)
            elseif type(mp) == "userdata" then
                mpx = tonumber(mp.x)
                mpy = tonumber(mp.y)
            end
            if mpx and mpy then
                local lSync = tonumber(self._lastCityViewSyncMs) or 0
                if lSync <= 0 or nowMs < lSync or (nowMs - lSync) >= 5000 then
                    self._lastCityViewSyncMs = nowMs
                    WorldMgr:UpdateViewReq(mpx, mpy, 1, true)
                    self.autoFarmWaitMs = 400
                end
            end
        end
        if fastWake then
            self.autoFarmWaitMs = 400
        end
        return
    end

    if type(self._farmMarchByHero) ~= "table" then self._farmMarchByHero = {} end
    if type(self._farmBadNodes) ~= "table" then self._farmBadNodes = {} end
    if type(self._farmClaimedNodes) ~= "table" then self._farmClaimedNodes = {} end
    if type(self._resExhaustUntil) ~= "table" then self._resExhaustUntil = {} end
    if type(self._farmResCount) ~= "table" then self._farmResCount = {} end

    -- Prune expired blacklisted and claimed nodes
    for nk, expMs in pairs(self._farmBadNodes) do
        if (tonumber(expMs) or 0) <= nowMs then
            self._farmBadNodes[nk] = nil
        end
    end
    for ck, cv in pairs(self._farmClaimedNodes) do
        local expMs = (type(cv) == "table" and tonumber(cv.expMs)) or tonumber(cv) or 0
        if expMs <= nowMs then
            self._farmClaimedNodes[ck] = nil
        end
    end

    local resConst = {
        [1] = (const_pb and const_pb.Food)  or 1,
        [2] = (const_pb and const_pb.Wood)  or 2,
        [3] = (const_pb and const_pb.Stone) or 3,
        [4] = (const_pb and const_pb.Coin)  or 4,
    }
    local constToIdx = {
        [resConst[1]] = 1,
        [resConst[2]] = 2,
        [resConst[3]] = 3,
        [resConst[4]] = 4,
    }

    -- 1. Count ALL active marches (both marching Square AND stationed inside Rss/Alliance nodes!)
    -- R2: collect ALL active primary hero IDs (unlimited, never capped at 3) for AutoFogFarmStat field "3"
    local activeMarches = 0
    local busyCharIds   = {}
    local activeHeroSet = {}
    local activeHeroList = {}
    local activeHeroAdded = {}

    local myTroops = WorldMapHandler.GetMyTroops and WorldMapHandler:GetMyTroops()
    if type(myTroops) == "table" then
        for _, v in pairs(myTroops) do
            if type(v) == "table" and not v.isFakeTroop then
                local hId = nil
                local tr = v.troop
                if type(tr) == "table" and type(tr.heros) == "table" then
                    if type(tr.heros[1]) == "table" and tr.heros[1].heroId then
                        hId = tr.heros[1].heroId
                    end
                    for hi = 1, #tr.heros do
                        local hSub = tr.heros[hi]
                        if type(hSub) == "table" and hSub.heroId then
                            activeHeroSet[hSub.heroId] = true
                        end
                    end
                end
                local inHome = false
                if hId and HeroHandler and HeroHandler.IsHeroInHome then
                    inHome = (HeroHandler:IsHeroInHome(hId) == true)
                end
                if not inHome then
                    activeMarches = activeMarches + 1
                    if hId then
                        activeHeroSet[hId] = true
                        local hNum = tonumber(hId)
                        if hNum and hNum > 0 and not activeHeroAdded[hNum] then
                            activeHeroAdded[hNum] = true
                            activeHeroList[#activeHeroList + 1] = tostring(math.floor(hNum))
                        end
                    end
                    local rec = hId and self._farmMarchByHero[hId] or nil
                    local tgtCid = (type(v.target) == "table" and v.target.charId) or nil
                    local carCid = (type(v.carrier) == "table" and v.carrier.charId) or nil
                    local movCid = (type(v.moveTarget) == "table" and v.moveTarget.charId) or nil
                    if tgtCid then busyCharIds[tostring(tgtCid)] = true end
                    if carCid then busyCharIds[tostring(carCid)] = true end
                    if movCid then busyCharIds[tostring(movCid)] = true end
                    if v.charId then busyCharIds[tostring(v.charId)] = true end
                    local tCharId = tgtCid or carCid or movCid or v.charId or (type(rec) == "table" and rec.charId) or nil
                    if tCharId then
                        busyCharIds[tostring(tCharId)] = true
                    end
                end
            end
        end
    end
    local srvTroopCnt = (WorldMapData and type(WorldMapData.MyChars) == "table" and tonumber(WorldMapData.MyChars.TroopCount)) or 0
    if srvTroopCnt > activeMarches then
        activeMarches = srvTroopCnt
    end

    -- Clean up returned heroes from _farmMarchByHero & mark all active/in-flight farm targets busy
    for hk, hv in pairs(self._farmMarchByHero) do
        if not activeHeroSet[hk] then
            local age = nowMs - (type(hv) == "table" and tonumber(hv.ts) or 0)
            if age > 8000 then
                self._farmMarchByHero[hk] = nil
            else
                if type(hv) == "table" and hv.charId ~= nil then
                    busyCharIds[tostring(hv.charId)] = true
                end
                -- Recently dispatched (<3s) march not yet reflected in GetMyTroops(): reserve its hero & slot so burst dispatch never double-uses the same hero
                if age >= 0 and age < 3000 then
                    activeHeroSet[hk] = true
                    activeMarches = activeMarches + 1
                end
            end
        elseif type(hv) == "table" and hv.charId ~= nil then
            busyCharIds[tostring(hv.charId)] = true
        end
    end
    if self._lastPendingCharId ~= nil and (nowMs - (tonumber(self._lastPendingTs) or 0)) < 20000 then
        busyCharIds[tostring(self._lastPendingCharId)] = true
    end
    for ck, cv in pairs(self._farmClaimedNodes) do
        local expMs = (type(cv) == "table" and tonumber(cv.expMs)) or tonumber(cv) or 0
        if expMs > nowMs then
            busyCharIds[ck] = true
        end
    end

    if CarriageHandler and CarriageHandler.GetCarriageNum then
        local cNum = tonumber((CarriageHandler:GetCarriageNum())) or 0
        if cNum > 0 then
            activeMarches = activeMarches + cNum
        end
    end

    local maxMarches = (WorldMapHandler.GetTroopLimit and tonumber((WorldMapHandler:GetTroopLimit()))) or 1
    if maxMarches < 1 then maxMarches = 1 end

    -- 2. Collect ONLY idle home Gathering Commanders (1 primary Gathering commander per march, zero combat fallback)
    local sentHeroSet = {}
    if HeroHandler and HeroHandler.GetAllSendHeros then
        local okS, sRes = pcall(HeroHandler.GetAllSendHeros, HeroHandler)
        if okS and type(sRes) == "table" then
            for _, sv in ipairs(sRes) do
                if type(sv) == "number" or type(sv) == "string" then
                    sentHeroSet[sv] = true
                elseif type(sv) == "table" and (sv.Id or sv.heroId) then
                    sentHeroSet[sv.Id or sv.heroId] = true
                end
            end
            for sk, sv in pairs(sRes) do
                if sv == true then
                    sentHeroSet[sk] = true
                end
            end
        end
    end
    local pendHero = (self._lastPendingHeroId and (nowMs - (tonumber(self._lastPendingTs) or 0)) < 8000) and self._lastPendingHeroId or nil

    local idleGathHeroes = {}
    local idleNonGathCount = 0
    local seenHeroIds = {}
    if HeroHandler and type(HeroHandler.Heros) == "table" then
        for _, ho in pairs(HeroHandler.Heros) do
            local hid = type(ho) == "table" and ho.Id or nil
            if hid and not seenHeroIds[hid] and not sentHeroSet[hid] and not activeHeroSet[hid] and hid ~= pendHero then
                seenHeroIds[hid] = true
                local locked = HeroHandler.IsHeroLocked and (HeroHandler:IsHeroLocked(hid) == true)
                local atHome = (not HeroHandler.IsHeroInHome) or (HeroHandler:IsHeroInHome(hid) == true)
                if (not locked) and atHome then
                    local isGath = (self.IsGatheringHero and self:IsGatheringHero(hid) == true) or false
                    if isGath then
                        local rawCap = HeroHandler.GetHeroLeadershipWithVice and HeroHandler:GetHeroLeadershipWithVice(hid, nil, false, true) or nil
                        local cap = tonumber(rawCap) or 10000
                        idleGathHeroes[#idleGathHeroes + 1] = {
                            id  = hid,
                            cap = cap,
                        }
                    else
                        idleNonGathCount = idleNonGathCount + 1
                    end
                end
            end
        end
    end
    if #idleGathHeroes > 1 then
        table.sort(idleGathHeroes, function(a, b)
            if a.cap ~= b.cap then return a.cap > b.cap end
            return (tonumber(a.id) or 0) < (tonumber(b.id) or 0)
        end)
    end
    local mainHeroId = (#idleGathHeroes > 0) and idleGathHeroes[1].id or nil

    -- 3. Count total idle units in City
    local totalIdleUnits = 0
    local uList = TrainingHandler and TrainingHandler.GetAllUnit and TrainingHandler:GetAllUnit()
    if type(uList) == "table" then
        for i = 1, #uList do
            local u = uList[i]
            local uc = type(u) == "table" and (tonumber(u.unitCount) or 0) or 0
            if uc > 0 then
                totalIdleUnits = totalIdleUnits + uc
            end
        end
    end

    -- 4. Emit real-time telemetry (AutoFogFarmStat & AutoFogRss) for UI dashboard
    local curRss = { [1] = 0, [2] = 0, [3] = 0, [4] = 0 }
    local curGem = 0
    if CityBuildRssHandler and CityBuildRssHandler.GetUserRss and const_pb then
        curRss[1] = tonumber((CityBuildRssHandler:GetUserRss(resConst[1]))) or 0
        curRss[2] = tonumber((CityBuildRssHandler:GetUserRss(resConst[2]))) or 0
        curRss[3] = tonumber((CityBuildRssHandler:GetUserRss(resConst[3]))) or 0
        curRss[4] = tonumber((CityBuildRssHandler:GetUserRss(resConst[4]))) or 0
        if const_pb.Gem ~= nil then
            curGem = tonumber((CityBuildRssHandler:GetUserRss(const_pb.Gem))) or 0
        end
    end

    if GameServerLog then
        local activeHeroCsv = (#activeHeroList > 0) and table.concat(activeHeroList, ",") or ""
        GameServerLog(
            "AutoFogFarmStat",
            tostring(activeMarches) .. "/" .. tostring(maxMarches),
            tostring(#idleGathHeroes) .. "|" .. tostring(math.floor(totalIdleUnits)),
            activeHeroCsv
        )
        local pwr  = (UserHandler and UserHandler.GetPower and UserHandler:GetPower()) or 0
        local chLv = (UserHandler and UserHandler.GetCenterLevel and UserHandler:GetCenterLevel()) or 0
        local vipL = (VipHandler and VipHandler.GetLevel and VipHandler:GetLevel()) or 0
        local apC  = (PveHandler and PveHandler.GetAP and PveHandler:GetAP()) or 0
        local apM  = (PveHandler and PveHandler.GetMaxAP and PveHandler:GetMaxAP()) or 1000
        local civ  = (UserHandler and UserHandler.GetCivilization and UserHandler:GetCivilization()) or 0
        local pid  = (UserHandler and UserHandler.GetPlayerId and UserHandler:GetPlayerId()) or 0
        local sid  = (UserHandler and UserHandler.GetServerId and UserHandler:GetServerId()) or 0
        local pnm  = (UserHandler and UserHandler.GetPlayerName and UserHandler:GetPlayerName()) or ""
        local anm  = (UserHandler and UserHandler.GetAllianceName and UserHandler:GetAllianceName()) or ""
        GameServerLog(
            "AutoFogRss",
            tostring(curRss[1]) .. "|" .. tostring(curRss[2]) .. "|" .. tostring(curRss[3]) .. "|" .. tostring(curRss[4]) .. "|" .. tostring(curGem),
            tostring(pwr) .. "|" .. tostring(chLv) .. "|" .. tostring(vipL) .. "|" .. tostring(apC) .. "|" .. tostring(apM) .. "|" .. tostring(civ),
            tostring(pid) .. "|" .. tostring(sid) .. "|" .. tostring(pnm) .. "|" .. tostring(anm)
        )
    end

    -- 5. Check autofarm.on & order/restore yield gate (AFTER emitting AutoFogFarmStat & AutoFogRss)
    local cacheDir = (eng and eng.GetCachePath and eng.GetCachePath()) or nil
    local orderBusy = false
    if CarriageHandler and type(CarriageHandler._aoPendingFarmRestore) == "table" and #CarriageHandler._aoPendingFarmRestore > 0 then
        orderBusy = true
    elseif cacheDir and Utils and Utils.FileExists then
        if Utils:FileExists(cacheDir .. "autoorder.on") or Utils:FileExists(cacheDir .. "autoorder_farm_resume.txt") then
            orderBusy = true
        end
    end
    local farmFileOn = (cacheDir and Utils and Utils.FileExists and (Utils:FileExists(cacheDir .. "autofarm.on") == true)) or false
    if not farmFileOn then
        self._farmLastOnSeen = false
    else
        self._farmLastOnSeen = true
    end
    if orderBusy or not farmFileOn then
        self._farmWasEnabled = false
        self._farmStartReadyAtMs = 0
        self._farmSweepActive = false
        self._farmSteppingActive = false
        self._farmSweepBest = nil
        self._farmPendingVerify = nil
        self._farmCurLv = 0
        self._farmSweepLv = 0
        self._farmOrderIdx = 1
        return
    end

    -- Mid-march collision guard + keep autofarm_claims.txt synced for sibling boxes
    if self.CheckMidMarchFarmCollisions then
        pcall(self.CheckMidMarchFarmCollisions, self, nowMs)
    end
    if self.SyncAutoFarmClaimsFile then
        pcall(self.SyncAutoFarmClaimsFile, self, cacheDir, nowMs)
    end

    if TutorialMgr and TutorialMgr.IsInFTE and TutorialMgr:IsInFTE() then
        return
    end

    local enFlags = {
        [1] = (Utils:FileExists(cacheDir .. "autofarm_r1.on") == true),
        [2] = (Utils:FileExists(cacheDir .. "autofarm_r2.on") == true),
        [3] = (Utils:FileExists(cacheDir .. "autofarm_r3.on") == true),
        [4] = (Utils:FileExists(cacheDir .. "autofarm_r4.on") == true),
    }
    if not (enFlags[1] or enFlags[2] or enFlags[3] or enFlags[4]) then
        self._farmSweepActive = false
        self._farmSteppingActive = false
        self._farmSweepBest = nil
        if fastWake then
            self.autoFarmWaitMs = 200
        end
        return
    end

    -- 6. Auto-collect finished Academy research & auto-unlock Quarrying (#101 Stone) / Metallurgy (#107 Gold)
    if TechniqueHandler and WorldMapHandler.CanCollectRss then
        local finList = TechniqueHandler.GetFinishTechniqueList and TechniqueHandler:GetFinishTechniqueList()
        if type(finList) == "table" and #finList > 0 and TechniqueHandler.SendTechniqueEndReq then
            local endBusy = NetMessageMgr and api_module and api_module.ApiTechniqueEndReq and NetMessageMgr:HasRequest(api_module.ApiTechniqueEndReq)
            if not endBusy and type(finList[1]) == "table" and finList[1].Id then
                TechniqueHandler:SendTechniqueEndReq(finList[1].Id)
            end
        else
            local needStoneTech = enFlags[3] and (WorldMapHandler:CanCollectRss(resConst[3]) ~= true)
            local needGoldTech  = enFlags[4] and (WorldMapHandler:CanCollectRss(resConst[4]) ~= true)
            if (needStoneTech or needGoldTech)
                and CityBuildHandler and CityBuildHandler.GetMyCity
                and TechniqueHandler.SolveAutoResearchTarget and TechniqueHandler.SendTechniqueUpgradeReq then
                local myCity = CityBuildHandler:GetMyCity()
                local camObj = myCity and myCity.GetBuildingObjMaxLv and const_pb.Campus and myCity:GetBuildingObjMaxLv(const_pb.Campus) or nil
                if type(camObj) == "table" and camObj.state == const_pb.Normal then
                    local procL = TechniqueHandler.GetProcessTechniqueList and TechniqueHandler:GetProcessTechniqueList()
                    local upgBusy = NetMessageMgr and api_module and api_module.ApiTechniqueUpgradeReq and NetMessageMgr:HasRequest(api_module.ApiTechniqueUpgradeReq)
                    if (type(procL) ~= "table" or #procL == 0) and not upgBusy then
                        local camLv = tonumber(camObj.lv) or 1
                        local wantTech = needStoneTech and 101 or ((needGoldTech and camLv >= 10) and 107 or nil)
                        if wantTech then
                            local sk, sType, _, _, sInfo = TechniqueHandler:SolveAutoResearchTarget(wantTech, 1, camLv, true, {})
                            if sk == "RESEARCH" and type(sInfo) == "table"
                                and (tonumber(sInfo.Gem) or 0) <= 0
                                and (tonumber(sInfo.Crystal) or 0) <= 0
                                and (tonumber(sInfo.Amber) or 0) <= 0 then
                                if curRss[1] >= (tonumber(sInfo.Food) or 0)
                                    and curRss[2] >= (tonumber(sInfo.Wood) or 0)
                                    and curRss[3] >= (tonumber(sInfo.Stone) or 0)
                                    and curRss[4] >= (tonumber(sInfo.Coin) or 0) then
                                    TechniqueHandler:SendTechniqueUpgradeReq(sType, false)
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    -- 7. Alliance territory view sync when Territory Mode is active
    if Utils:FileExists(cacheDir .. "autofarm_territory.on") then
        local lastSync = tonumber(self._lastTerrSyncMs) or 0
        if (lastSync <= 0 or nowMs < lastSync or (nowMs - lastSync) >= 12000) and WorldMgr and WorldMgr.UpdateViewReq then
            local cPos = cityChar.pos
            if (type(cPos) == "table" or type(cPos) == "userdata") and tonumber(cPos.x) and tonumber(cPos.y) then
                WorldMgr:UpdateViewReq(tonumber(cPos.x), tonumber(cPos.y), 1, true)
                self._lastTerrSyncMs = nowMs
            end
        end
    end

    -- 8. Verify march capacity, idle Gathering commander, idle troops, and no pending search/dispatch
    -- Coordinate with AutoBarb (autobarb.on): reserve slots ONLY if AutoBarb has idle non-gathering commanders and troops
    local effMaxFarmMarches = maxMarches
    if Utils:FileExists(cacheDir .. "autobarb.on") then
        local apCur = (PveHandler and PveHandler.ClientCalcAP and tonumber((PveHandler:ClientCalcAP())))
            or (PveHandler and PveHandler.GetAP and tonumber((PveHandler:GetAP())))
            or 0
        if apCur >= 50 and idleNonGathCount > 0 and totalIdleUnits >= 120 then
            local barbWant = math.max(1, tonumber(self._barbCfgMaxMarches) or 1)
            local barbActiveNow = tonumber(self._barbActiveCount) or 0
            if barbActiveNow < barbWant then
                local needResv = math.min(idleNonGathCount, math.max(0, barbWant - barbActiveNow))
                if needResv > 0 then
                    if maxMarches >= 2 then
                        effMaxFarmMarches = math.max(1, maxMarches - math.min(maxMarches - 1, needResv))
                    else
                        effMaxFarmMarches = 0
                    end
                end
            end
        end
    end
    local minUnitsNeed = 1
    if self.isAutoBarbSearch then
        self._farmSteppingActive = false
        return
    end
    if activeMarches >= effMaxFarmMarches or not mainHeroId or totalIdleUnits < minUnitsNeed then
        self._farmSweepActive = false
        self._farmSteppingActive = false
        self._farmSweepBest = nil
        self._farmPendingVerify = nil
        self._farmCurLv = 0
        self._farmSweepLv = 0
        self._farmOrderIdx = 1
        return
    end
    if NetMessageMgr and api_module then
        local dispBusy = (not self._farmInAckChain)
            and api_module.ApiDispatchTroopReq
            and NetMessageMgr:HasRequest(api_module.ApiDispatchTroopReq)
        if (api_module.ApiSearchRssReq and NetMessageMgr:HasRequest(api_module.ApiSearchRssReq))
            or (api_module.ApiSearchNPCReq and NetMessageMgr:HasRequest(api_module.ApiSearchNPCReq))
            or dispBusy then
            self.autoFarmWaitMs = 100
            return
        end
    end

    -- 8b. R1 + R3 helpers
    local function calcFarmUnitsAndLoad(heroCap, openSlots, resType, rIdx, lvNum, nodeRem, isAllyMine)
        if self.CalcAutoFarmUnits then
            return self:CalcAutoFarmUnits(mainHeroId, heroCap, openSlots, resType, rIdx, lvNum, nodeRem, nil, isAllyMine)
        end
        return nil, 0, 0
    end

    -- Child 0.23.2: read autofarm_cfg.txt
    local function readAutoFarmCfg(cDir)
        local out = { MAX_KM = 50, MIN_RSS = 100, FARM_ALLIANCE = nil, FARM_STAGGER_MS = 0, BOX_COUNT = 1 }
        if cDir and cDir ~= "" and io and io.open then
            local f = io.open(cDir .. "autofarm_cfg.txt", "r")
            if f then
                for line in f:lines() do
                    local k, v = string.match(line, "^%s*([%w_]+)%s*=%s*(.-)%s*$")
                    if k == "MAX_KM" then
                        out.MAX_KM = tonumber(v) or 50
                    elseif k == "MIN_RSS" then
                        out.MIN_RSS = tonumber(v) or 100
                    elseif k == "FARM_ALLIANCE" then
                        out.FARM_ALLIANCE = tonumber(v)
                    elseif k == "FARM_STAGGER_MS" then
                        out.FARM_STAGGER_MS = tonumber(v) or 0
                    elseif k == "BOX_COUNT" then
                        out.BOX_COUNT = math.max(1, math.floor(tonumber(v) or 1))
                    end
                end
                f:close()
            end
        end
        return out
    end

    -- Child 0.23.3: check if API request is free
    local function canSendApiReq(apiId)
        if not apiId or not NetMessageMgr or not NetMessageMgr.HasRequest then return true end
        return not NetMessageMgr:HasRequest(apiId)
    end

    -- Child 0.23.4: R1 Alliance Resource Center (Mine) priority selector & dispatcher
    local function tryDispatchAllianceMine(cxVal, cyVal, openSlotsVal)
        if not AllianceBuildHandler or not AllianceBuildHandler.GetAllianceMineList then
            return false
        end
        local myAid = (UserHandler and UserHandler.GetAllianceId and tonumber((UserHandler:GetAllianceId()))) or 0
        if myAid <= 0 then
            return false
        end
        local maxDistKm = 50
        local minRemain = 100
        local farmAllyCfg = nil
        if cacheDir ~= "" and io and io.open then
            local fCfg = io.open(cacheDir .. "autofarm_cfg.txt", "r")
            if fCfg then
                for line in fCfg:lines() do
                    local k, v = string.match(line, "^%s*([%w_]+)%s*=%s*(.-)%s*$")
                    if k == "MAX_KM" then
                        maxDistKm = tonumber(v) or 50
                    elseif k == "MIN_RSS" then
                        minRemain = tonumber(v) or 100
                    elseif k == "FARM_ALLIANCE" then
                        farmAllyCfg = tonumber(v)
                    end
                end
                fCfg:close()
            end
        end
        local wantAlly = (Utils:FileExists(cacheDir .. "autofarm_alliance.on") == true)
        if farmAllyCfg ~= nil then
            wantAlly = (farmAllyCfg == 1)
        end
        if not wantAlly then
            return false
        end

        local mineList = AllianceBuildHandler:GetAllianceMineList()
        if type(mineList) ~= "table" then mineList = {} end
        local lastSync = tonumber(self._farmLastAllyMineSyncMs) or 0
        local syncGap = (#mineList == 0) and 15000 or 30000
        if (lastSync <= 0 or nowMs < lastSync or (nowMs - lastSync) >= syncGap)
            and AllianceBuildHandler.AllianceMineListReq
            and canSendApiReq(api_module and api_module.ApiAsMineListReq) then
            self._farmLastAllyMineSyncMs = nowMs
            pcall(AllianceBuildHandler.AllianceMineListReq, AllianceBuildHandler)
        end
        if #mineList == 0 or not cxVal or not cyVal then
            return false
        end

        local destroyedState = message_pb and message_pb.Destroyed or nil
        local abClaimCid = (AllianceBuildHandler._abPendingCharId ~= nil) and tostring(AllianceBuildHandler._abPendingCharId) or nil
        local bestMine = nil
        for i = 1, #mineList do
            local b = mineList[i]
            if type(b) == "table" and b.charId ~= nil then
                local cidStr = tostring(b.charId)
                local pass = (not busyCharIds[cidStr])
                    and ((tonumber(self._farmBadNodes[cidStr]) or 0) <= nowMs)
                    and (abClaimCid == nil or cidStr ~= abClaimCid)
                if pass and (b.destroyed == true or (destroyedState ~= nil and b.state == destroyedState)) then
                    pass = false
                end
                if pass and (b.state == "Destroyed" or b.durabilityState == "Destroyed") then
                    pass = false
                end
                if pass and (b.allianceId ~= nil or b.AllianceId ~= nil) then
                    local bAid = tonumber(b.allianceId or b.AllianceId) or 0
                    if bAid > 0 and bAid ~= myAid then
                        pass = false
                    end
                end
                if pass and (b.isConstruct == true or b.IsConstruct == true or b.active == false or b.Active == false or b.Destroyed == true) then
                    pass = false
                end
                if pass and AllianceBuildHandler.IsAllianceMine and b.buildType ~= nil then
                    local okMine, isM = pcall(AllianceBuildHandler.IsAllianceMine, AllianceBuildHandler, b.buildType)
                    if okMine and isM == false then
                        pass = false
                    end
                end
                if pass and b.buildProgress ~= nil then
                    local bp = b.buildProgress
                    if type(bp) == "number" and bp < 100 then
                        pass = false
                    elseif type(bp) == "table" then
                        local rawBpRem = bp.remain
                        local bpRem = tonumber(rawBpRem) or 0
                        if bpRem > 0 then
                            pass = false
                        end
                    end
                end
                if pass and (b.isFighting == true or b.IsFighting == true) then
                    pass = false
                end
                if pass and WorldMapHandler and WorldMapHandler.GetChar then
                    local mineObj = WorldMapHandler:GetChar(b.charId)
                    if type(mineObj) == "table" and (mineObj.isFighting == true or mineObj.IsFighting == true) then
                        pass = false
                    end
                end
                local rType = nil
                local rIdx = nil
                if pass then
                    if AllianceBuildHandler.GetResTypeByAllianceMineType and b.buildType ~= nil then
                        local okRt, rtVal = pcall(AllianceBuildHandler.GetResTypeByAllianceMineType, AllianceBuildHandler, b.buildType)
                        if okRt and rtVal ~= nil then
                            rType = rtVal
                        end
                    end
                    if rType == nil and message_pb and b.buildType ~= nil then
                        if b.buildType == message_pb.AllianceFoodMine then rType = resConst[1]
                        elseif b.buildType == message_pb.AllianceWoodMine then rType = resConst[2]
                        elseif b.buildType == message_pb.AllianceStoneMine then rType = resConst[3]
                        elseif b.buildType == message_pb.AllianceGoldMine then rType = resConst[4]
                        end
                    end
                    rIdx = (rType ~= nil) and constToIdx[tonumber(rType) or rType] or nil
                    if not rIdx or not enFlags[rIdx] then
                        pass = false
                    elseif WorldMapHandler.CanCollectRss and WorldMapHandler:CanCollectRss(resConst[rIdx]) ~= true then
                        pass = false
                    end
                end
                local remVal = 0
                if pass then
                    if type(b.mineCollectInfo) == "table" and b.mineCollectInfo.remain ~= nil then
                        remVal = tonumber(b.mineCollectInfo.remain) or 0
                    elseif b.remain ~= nil then
                        remVal = tonumber(b.remain) or 0
                    end
                    if remVal <= 0 or (minRemain > 0 and remVal < minRemain) then
                        pass = false
                    end
                end
                local mx, my = nil, nil
                if pass then
                    local bPos = b.pos
                    if type(bPos) == "table" then
                        mx = tonumber(bPos.x or bPos.X)
                        my = tonumber(bPos.y or bPos.Y)
                    elseif type(bPos) == "userdata" then
                        mx = tonumber(bPos.x)
                        my = tonumber(bPos.y)
                    end
                    if not mx or not my then
                        mx = tonumber(b.x or b.X)
                        my = tonumber(b.y or b.Y)
                    end
                    if not mx or not my then
                        pass = false
                    end
                end
                if pass then
                    local dx = mx - cxVal
                    local dy = my - cyVal
                    local distSq = dx * dx + dy * dy
                    local rawKm = math.sqrt(distSq) / 10.0
                    if maxDistKm <= 0 or rawKm <= maxDistKm then
                        local cand = {
                            b = b,
                            charId = b.charId,
                            cidStr = cidStr,
                            x = mx,
                            y = my,
                            distSq = distSq,
                            rawKm = rawKm,
                            dispKm = math.ceil(rawKm),
                            remain = math.floor(remVal),
                            rIdx = rIdx,
                            rType = rType or resConst[rIdx],
                        }
                        local better = (bestMine == nil)
                            or (cand.distSq < bestMine.distSq)
                            or (cand.distSq == bestMine.distSq and cand.remain > bestMine.remain)
                            or (cand.distSq == bestMine.distSq and cand.remain == bestMine.remain and cand.cidStr < bestMine.cidStr)
                        if better then
                            bestMine = cand
                        end
                    end
                end
            end
        end

        if not bestMine then
            return false
        end

        local rawHeroCap = HeroHandler and HeroHandler.GetHeroLeadershipWithVice and HeroHandler:GetHeroLeadershipWithVice(mainHeroId, nil, false, true) or nil
        local heroCap = tonumber(rawHeroCap) or 10000
        if heroCap <= 0 then heroCap = 10000 end
        local sendUnits, totalSelected, estCarryLoad = calcFarmUnitsAndLoad(heroCap, openSlotsVal, bestMine.rType, bestMine.rIdx, 1, bestMine.remain, true)
        if not sendUnits or totalSelected <= 0 or not WorldMgr or not WorldMgr.DispatchTroopReq then
            return false
        end

        self._farmMarchByHero[mainHeroId] = {
            resType = bestMine.rIdx,
            charId  = bestMine.charId,
            x       = bestMine.x,
            y       = bestMine.y,
            lv      = 1,
            estLoad = math.max(25000, math.min(estCarryLoad, bestMine.remain)),
            ts      = nowMs,
        }
        self._farmClaimedNodes[tostring(bestMine.charId)] = { expMs = nowMs + 90000, x = bestMine.x, y = bestMine.y }
        self._lastPendingHeroId = mainHeroId
        self._lastPendingCharId = bestMine.charId
        self._lastPendingResIdx = bestMine.rIdx
        self._lastPendingTs     = nowMs
        self._farmCanAckBurst   = (openSlotsVal >= 2)

        local troopTag = nil
        if UIDataWorldMapMgr and UIDataWorldMapMgr.GetCurCreateTroopTag then
            local okTag, tVal = pcall(UIDataWorldMapMgr.GetCurCreateTroopTag, UIDataWorldMapMgr)
            if okTag and type(tVal) == "string" and tVal ~= "" then
                troopTag = tVal
            end
        end
        if WorldMapHandler and WorldMapHandler.SetStayAfterBattle then
            WorldMapHandler:SetStayAfterBattle(false)
        end
        self._farmDispatching = true
        WorldMgr:DispatchTroopReq({ [1] = mainHeroId }, sendUnits, troopTag, { x = bestMine.x, y = bestMine.y }, bestMine.charId, false)
        self._farmDispatching = false

        if GameServerLog then
            GameServerLog(
                "AutoFogFarm",
                tostring(bestMine.rType) .. "|1",
                tostring(mainHeroId) .. "|" .. tostring(math.floor(totalSelected)),
                tostring(math.floor(bestMine.x)) .. "," .. tostring(math.floor(bestMine.y)) .. "|" .. tostring(bestMine.dispKm) .. "|" .. tostring(bestMine.remain)
            )
        end
        self.autoFarmWaitMs = 200
        return true
    end

    -- 9. R1 Alliance Mine priority, then R4 Nearest-First Multi-Level Sweep across ALL enabled resources
    local cx, cy = nil, nil
    if type(cityChar.pos) == "table" then
        cx = tonumber(cityChar.pos.x or cityChar.pos.X)
        cy = tonumber(cityChar.pos.y or cityChar.pos.Y)
    elseif type(cityChar.pos) == "userdata" then
        cx = tonumber(cityChar.pos.x)
        cy = tonumber(cityChar.pos.y)
    end
    local openSlotsNow = math.max(1, math.min(effMaxFarmMarches - activeMarches, #idleGathHeroes))
    local mainHeroCapNow = (#idleGathHeroes > 0 and tonumber(idleGathHeroes[1].cap)) or 10000
    if mainHeroCapNow <= 0 then mainHeroCapNow = 10000 end
    local _, _, maxCarryLoadNow = calcFarmUnitsAndLoad(mainHeroCapNow, 1, resConst[1], 1, 1, 999999999)
    self._farmMaxCarryLoad = tonumber(maxCarryLoadNow) or 0
    self._farmActiveMarches = activeMarches
    local cfgNow = readAutoFarmCfg(cacheDir)
    if not self._farmWasEnabled then
        self._farmWasEnabled = true
        local stagMs = (cfgNow and tonumber(cfgNow.FARM_STAGGER_MS)) or 0
        if cfgNow and (tonumber(cfgNow.BOX_COUNT) or 1) > 1 then
            stagMs = 0
        elseif stagMs > 4500 then
            stagMs = 4500
        end
        if stagMs > 0 then
            self._farmStartReadyAtMs = nowMs + stagMs
            self.autoFarmWaitMs = math.min(250, stagMs)
            return
        end
    end
    local readyAt = tonumber(self._farmStartReadyAtMs) or 0
    if readyAt > 0 and nowMs < readyAt then
        self.autoFarmWaitMs = math.min(250, readyAt - nowMs)
        return
    end
    self._farmStartReadyAtMs = 0
    local allyEnabled = (Utils:FileExists(cacheDir .. "autofarm_alliance.on") == true)
    if cfgNow and cfgNow.FARM_ALLIANCE ~= nil then
        allyEnabled = (cfgNow.FARM_ALLIANCE == 1)
    end
    if allyEnabled and (not self._farmSweepActive) then
        if tryDispatchAllianceMine(cx, cy, openSlotsNow) then
            return
        end
    end

    -- Resume pending view-sync verification for a remote farm node before starting a new search
    if type(self._farmPendingVerify) == "table" then
        local pv = self._farmPendingVerify
        self._farmPendingVerify = nil
        local pvTs = tonumber(pv.ts) or 0
        if self._farmSweepActive and self._farmSweepBest and (pvTs <= 0 or (nowMs >= pvTs and (nowMs - pvTs) <= 10000)) then
            self.autoFarmHeroId = mainHeroId
            self._farmOpenSlots = openSlotsNow
            self._farmBusyChars = busyCharIds
            self._farmVerifyResume = true
            self._farmVerifyAttempt = tonumber(pv.attempt) or 1
            self:HandleAutoFarmSearchResult(pv.rssType, pv.lvNum, nil)
            return
        end
    end

    local lastProg = tonumber(self._farmLastProgressMs) or tonumber(self._farmSweepStartMs) or tonumber(self._farmStepStartMs) or 0
    local stallAge = (lastProg > 0 and nowMs >= lastProg) and (nowMs - lastProg) or 0
    local cityMoved = false
    if type(self._farmSweepCityPos) == "table" and cx and cy then
        if self._farmSweepCityPos.x ~= cx or self._farmSweepCityPos.y ~= cy then
            cityMoved = true
        end
    end

    local inProgressSweep = (self._farmSweepActive == true)
        and (not cityMoved)
        and (stallAge <= 35000)
        and type(self._farmSearchOrder) == "table"
        and #self._farmSearchOrder > 0

    if self._farmSweepActive and not inProgressSweep then
        self._farmSweepActive = false
        self._farmSteppingActive = false
        self._farmSweepBest = nil
        self._farmCurLv = 0
        self._farmSweepLv = 0
        self._farmOrderIdx = 1
        self.isAutoFarmSearch = false
    end

    if not inProgressSweep then
        local eligible = {}
        local fallbackEligible = {}
        for r = 1, 4 do
            if enFlags[r] and (not WorldMapHandler.CanCollectRss or WorldMapHandler:CanCollectRss(resConst[r]) == true) then
                fallbackEligible[#fallbackEligible + 1] = r
                local exh = tonumber(self._resExhaustUntil[r]) or 0
                if exh <= nowMs then
                    eligible[#eligible + 1] = r
                end
            end
        end
        if #eligible == 0 then
            if #fallbackEligible == 0 then
                return
            end
            self._resExhaustUntil = {}
            eligible = fallbackEligible
        end

        -- Cache-First Fast Dispatch: if RssSearchData.LocalData ALREADY has fresh results for our
        -- enabled resources (e.g. from the previous march's sweep), dispatch immediately with 0 searches!
        self.autoFarmHeroId = mainHeroId
        self._farmOpenSlots = openSlotsNow
        self._farmBusyChars = busyCharIds
        if RssSearchData and type(RssSearchData.LocalData) == "table" and self.SelectBestAutoFarmPoint then
            local mapTick = (MapData and ((type(MapData.tick) == "table" and tonumber(MapData.tick.Tick)) or tonumber(MapData.tick))) or nil
            local cachedBest = nil
            local freshKeysCount = 0
            local totalKeysCount = 0
            local function isBetterCached(a, b)
                if not a then return false end
                if not b then return true end
                if (a.canClear == true) ~= (b.canClear == true) then return (a.canClear == true) end
                if a.distSq ~= b.distSq then return a.distSq < b.distSq end
                if a.lv ~= b.lv then return a.lv > b.lv end
                if a.remain ~= b.remain then return a.remain > b.remain end
                local ca = (type(a.pt) == "table" and a.pt.CharId ~= nil) and tostring(a.pt.CharId) or ""
                local cb = (type(b.pt) == "table" and b.pt.CharId ~= nil) and tostring(b.pt.CharId) or ""
                return ca < cb
            end
            for oi = 1, #eligible do
                local rI = eligible[oi]
                local rT = resConst[rI]
                local rMax = (type(RssSearchData.MaxLv) == "table" and tonumber(RssSearchData.MaxLv[rT])) or 0
                local mLv = (rMax and rMax >= 1) and math.min(6, math.floor(rMax)) or 6
                for olv = 1, mLv do
                    totalKeysCount = totalKeysCount + 1
                    local oKey = nil
                    if self.GetKey then
                        local okK, kVal = pcall(self.GetKey, self, rT, olv)
                        if okK then oKey = kVal end
                    end
                    local cEntry = (oKey ~= nil) and RssSearchData.LocalData[oKey] or nil
                    if type(cEntry) == "table" and type(cEntry.Points) == "table" then
                        local cTick = tonumber(cEntry.Tick)
                        local afTs = tonumber(cEntry._afTs)
                        local tickFresh = (not mapTick) or (not cTick) or ((mapTick - cTick) <= 15)
                        local tsFresh = (not afTs) or (nowMs >= afTs and (nowMs - afTs) <= 25000)
                        if tickFresh and tsFresh then
                            freshKeysCount = freshKeysCount + 1
                            if #cEntry.Points > 0 then
                                local cPt, cMeta = self:SelectBestAutoFarmPoint(cEntry.Points, olv, rI)
                                if cPt and not cMeta then
                                    cMeta = {
                                        pt     = cPt,
                                        distSq = 0,
                                        rawKm  = tonumber(self.autoFarmLastKm) or 0,
                                        dispKm = tonumber(self.autoFarmLastKm) or 0,
                                        lv     = olv,
                                        remain = tonumber(self.autoFarmLastRemain) or 0,
                                        resIdx = rI,
                                    }
                                end
                                if cMeta then
                                    cMeta.resIdx  = rI
                                    cMeta.rssType = rT
                                    cMeta.lv      = cMeta.lv or olv
                                    if isBetterCached(cMeta, cachedBest) then
                                        cachedBest = cMeta
                                    end
                                end
                            end
                        end
                    end
                end
            end
            if cachedBest ~= nil and freshKeysCount >= totalKeysCount then
                self._farmSearchOrder    = eligible
                self._farmSweepBest      = cachedBest
                self._farmSweepActive    = true
                self._farmSteppingActive = false
                self._farmSweepGen       = (tonumber(self._farmSweepGen) or 0) + 1
                self._farmLastProgressMs = nowMs
                self._farmSweepCityPos   = (cx and cy) and { x = cx, y = cy } or nil
                self._farmCacheFastDispatch = true
                self:HandleAutoFarmSearchResult(cachedBest.rssType, cachedBest.lv, nil)
                return
            end
        end

        self._farmSearchOrder    = eligible
        self._farmOrderIdx       = 1
        self._farmCurLv          = 1
        self._farmSweepLv        = 1
        self._farmSweepBest      = nil
        self._farmResHasValid    = {}
        self._farmSweepActive    = true
        self._farmSteppingActive = true
        self._farmSweepGen       = (tonumber(self._farmSweepGen) or 0) + 1
        self._farmSweepStartMs   = nowMs
        self._farmLastProgressMs = nowMs
        self._farmStepStartMs    = nowMs
        self._farmSweepQueryCnt  = 0
        self._farmSweepCityPos   = (cx and cy) and { x = cx, y = cy } or nil
    end

    local ordIdx = tonumber(self._farmOrderIdx) or 1
    if ordIdx < 1 or ordIdx > #self._farmSearchOrder then
        self._farmSweepActive = false
        self._farmSteppingActive = false
        self._farmSweepBest = nil
        self._farmCurLv = 0
        self._farmSweepLv = 0
        self._farmOrderIdx = 1
        return
    end
    local chosenIdx = self._farmSearchOrder[ordIdx]
    local chosenRes = resConst[chosenIdx]

    local rawMax = (RssSearchData and type(RssSearchData.MaxLv) == "table" and tonumber(RssSearchData.MaxLv[chosenRes])) or 0
    local maxLv = (rawMax and rawMax >= 1) and math.min(6, math.floor(rawMax)) or 6
    if maxLv < 1 then maxLv = 1 end

    local curLv = math.floor(tonumber(self._farmCurLv) or 1)
    if curLv < 1 then curLv = 1 end
    if curLv > maxLv then curLv = maxLv end
    self._farmCurLv = curLv
    self._farmSweepLv = curLv

    self.autoFarmHeroId     = mainHeroId
    self._farmOpenSlots     = math.max(1, math.min(effMaxFarmMarches - activeMarches, #idleGathHeroes))
    self._farmBusyChars     = busyCharIds
    self._farmSearchingIdx  = chosenIdx
    self._farmSweepQueryCnt = (tonumber(self._farmSweepQueryCnt) or 0) + 1
    self.isAutoFarmSearch   = true
    self:Search(chosenRes, curLv)
end
""", '@RSH_AutoFarmTick.lua')
    p_rss_tick['src'] = rss_src

    p_rss_handle = compile_lua_proto(r"""
return function(self, rssType, level, key)
    if not self then return end
    self.isAutoFarmSearch = false
    if not self._farmSweepActive then
        return
    end

    local nowMs = (GameTimer and GameTimer.ServerTime and tonumber((GameTimer:ServerTime()))) or 0
    self._farmLastProgressMs = nowMs

    local resConst = {
        [1] = (const_pb and const_pb.Food)  or 1,
        [2] = (const_pb and const_pb.Wood)  or 2,
        [3] = (const_pb and const_pb.Stone) or 3,
        [4] = (const_pb and const_pb.Coin)  or 4,
    }
    local constToIdx = {
        [resConst[1]] = 1,
        [resConst[2]] = 2,
        [resConst[3]] = 3,
        [resConst[4]] = 4,
    }

    local isVerifyResume = (self._farmVerifyResume == true)
    local isCacheFast = (self._farmCacheFastDispatch == true)
    local skipSweep = isVerifyResume or isCacheFast
    local verifyAttempt = isVerifyResume and (tonumber(self._farmVerifyAttempt) or 1) or 0
    self._farmVerifyResume = false
    self._farmVerifyAttempt = nil
    self._farmCacheFastDispatch = false

    local lvNum = math.max(1, math.floor(tonumber(level) or tonumber(self._farmSweepLv) or 1))
    local rIdx  = (rssType ~= nil and constToIdx[tonumber(rssType) or rssType]) or tonumber(self._farmSearchingIdx) or 1
    local curResType = rssType or resConst[rIdx]
    local rawMax = (RssSearchData and type(RssSearchData.MaxLv) == "table" and curResType ~= nil and tonumber(RssSearchData.MaxLv[curResType])) or 0
    local maxLv = (rawMax and rawMax >= 1) and math.min(6, math.floor(rawMax)) or 6
    if maxLv < 1 then maxLv = 1 end

    local function isBetterFarmCandidate(a, b)
        if not a then return false end
        if not b then return true end
        if (a.canClear == true) ~= (b.canClear == true) then return (a.canClear == true) end
        if a.distSq ~= b.distSq then return a.distSq < b.distSq end
        if a.lv ~= b.lv then return a.lv > b.lv end
        if a.remain ~= b.remain then return a.remain > b.remain end
        local ca = (type(a.pt) == "table" and a.pt.CharId ~= nil) and tostring(a.pt.CharId) or ""
        local cb = (type(b.pt) == "table" and b.pt.CharId ~= nil) and tostring(b.pt.CharId) or ""
        return ca < cb
    end

    local function readClanTargetAid(cDir)
        local cidVal = 0
        if cDir ~= "" and io and io.open then
            local fClan = io.open(cDir .. "autoclan_cfg.txt", "r")
            if fClan then
                for line in fClan:lines() do
                    local k, v = string.match(line, "^%s*([%w_]+)%s*=%s*(.-)%s*$")
                    if k == "TARGET_AID" then
                        cidVal = tonumber(v) or 0
                    end
                end
                fClan:close()
            end
        end
        return cidVal
    end

    local function chainNextSearch(nextOrdIdx, nextLvNum)
        local nIdx = self._farmSearchOrder[nextOrdIdx]
        local nRes = resConst[nIdx]
        self._farmOrderIdx = nextOrdIdx
        self._farmCurLv = nextLvNum
        self._farmSweepLv = nextLvNum
        self._farmSearchingIdx = nIdx
        self._farmSteppingActive = true
        self.autoFarmWaitMs = 150
        local depth = tonumber(self._farmSearchChainDepth) or 0
        if depth >= 24 then return end
        -- In real RoK, NetMessageMgr removes the completed ApiSearchRssReq callback AFTER cbFunc returns,
        -- so HasRequest(ApiSearchRssReq) is STILL true here; send directly via NetMessageMgr when available.
        if NetMessageMgr and NetMessageMgr.GetStruct and NetMessageMgr.SendRequest
            and api_module and api_module.ApiSearchRssReq and api_module.ApiSearchRssAck
            and self.HandlePointsAfterSearch then
            local okS, rq = pcall(NetMessageMgr.GetStruct, NetMessageMgr, api_module.ApiSearchRssReq)
            if okS and rq then
                rq.ResType = nRes
                rq.Level = nextLvNum
                self._farmSearchChainDepth = depth + 1
                self._farmSweepQueryCnt = (tonumber(self._farmSweepQueryCnt) or 0) + 1
                self.isAutoFarmSearch = true
                local okSend = pcall(
                    NetMessageMgr.SendRequest,
                    NetMessageMgr,
                    api_module.ApiSearchRssReq,
                    rq,
                    function(isErr, content)
                        if not isErr then
                            self:HandlePointsAfterSearch(nRes, nextLvNum, content)
                        else
                            self.isAutoFarmSearch = false
                            self.autoFarmWaitMs = 200
                        end
                    end,
                    api_module.ApiSearchRssAck
                )
                self._farmSearchChainDepth = depth
                if okSend then return end
                self.isAutoFarmSearch = false
            end
        end
        local reqBusy = NetMessageMgr and api_module and api_module.ApiSearchRssReq and NetMessageMgr:HasRequest(api_module.ApiSearchRssReq)
        if (not reqBusy) and self.Search then
            self._farmSearchChainDepth = depth + 1
            self._farmSweepQueryCnt = (tonumber(self._farmSweepQueryCnt) or 0) + 1
            self.isAutoFarmSearch = true
            pcall(self.Search, self, nRes, nextLvNum)
            self._farmSearchChainDepth = depth
        end
    end

    if not skipSweep then
        local points = nil
        if RssSearchData and type(RssSearchData.LocalData) == "table" and key ~= nil then
            local entry = RssSearchData.LocalData[key]
            if type(entry) == "table" then
                entry._afTs = nowMs
                if type(entry.Points) == "table" then
                    points = entry.Points
                end
            end
        end

        local bestPt, bestMeta = nil, nil
        if points and #points > 0 and self.SelectBestAutoFarmPoint then
            bestPt, bestMeta = self:SelectBestAutoFarmPoint(points, lvNum, rIdx)
        end
        if bestPt and not bestMeta then
            bestMeta = {
                pt     = bestPt,
                distSq = 0,
                rawKm  = tonumber(self.autoFarmLastKm) or 0,
                dispKm = tonumber(self.autoFarmLastKm) or 0,
                lv     = lvNum,
                remain = tonumber(self.autoFarmLastRemain) or 0,
                resIdx = rIdx,
            }
        end
        if bestMeta then
            bestMeta.resIdx  = rIdx
            bestMeta.rssType = curResType
            bestMeta.lv      = bestMeta.lv or lvNum
            bestMeta.gen     = self._farmSweepGen
            if type(self._farmResHasValid) ~= "table" then self._farmResHasValid = {} end
            self._farmResHasValid[rIdx] = true
            if isBetterFarmCandidate(bestMeta, self._farmSweepBest) then
                self._farmSweepBest = bestMeta
            end
        end

        -- Sweep ascending 1 .. maxLv, chaining immediately to next level without waiting for outer timer
        if lvNum < maxLv then
            local curOrd = tonumber(self._farmOrderIdx) or 1
            chainNextSearch(curOrd, lvNum + 1)
            return
        end

        -- Finished 1 .. maxLv for rIdx: mark exhausted ONLY if rIdx's own sweep yielded 0 valid nodes
        local curResFound = (type(self._farmResHasValid) == "table" and self._farmResHasValid[rIdx] == true)
        if not curResFound then
            if type(self._resExhaustUntil) ~= "table" then self._resExhaustUntil = {} end
            self._resExhaustUntil[rIdx] = nowMs + 45000
        end
    end

    -- Read MAX_KM / MIN_RSS / territory config for cross-resource check and pre-dispatch re-validation
    local maxDistKm = 50
    local minRemain = 100
    local isTerrMode = false
    local cacheDir = (eng and eng.GetCachePath and eng.GetCachePath()) or ""
    if cacheDir ~= "" then
        if Utils and Utils.FileExists and Utils:FileExists(cacheDir .. "autofarm_territory.on") then
            isTerrMode = true
        end
        local fCfg = io and io.open and io.open(cacheDir .. "autofarm_cfg.txt", "r")
        if fCfg then
            for line in fCfg:lines() do
                local k, v = string.match(line, "^%s*([%w_]+)%s*=%s*(.-)%s*$")
                if k == "MAX_KM" then
                    maxDistKm = tonumber(v) or 50
                elseif k == "MIN_RSS" then
                    minRemain = tonumber(v) or 100
                end
            end
            fCfg:close()
        end
    end

    -- Zero-cost cache scan across already-cached RssSearchData.LocalData for other enabled resources
    if (not skipSweep) and RssSearchData and type(RssSearchData.LocalData) == "table" and self.SelectBestAutoFarmPoint and type(self._farmSearchOrder) == "table" then
        local enabledSet = {}
        for oi = 1, #self._farmSearchOrder do
            enabledSet[self._farmSearchOrder[oi]] = true
        end
        local checkedKeys = {}
        local mapTick = (MapData and ((type(MapData.tick) == "table" and tonumber(MapData.tick.Tick)) or tonumber(MapData.tick))) or nil
        if self.GetKey then
            for oi = 1, #self._farmSearchOrder do
                local otherIdx = self._farmSearchOrder[oi]
                if otherIdx ~= rIdx then
                    local otherRes = resConst[otherIdx]
                    local oRawMax = (type(RssSearchData.MaxLv) == "table" and tonumber(RssSearchData.MaxLv[otherRes])) or 0
                    local oMaxLv = (oRawMax and oRawMax >= 1) and math.min(6, math.floor(oRawMax)) or 6
                    for olv = 1, oMaxLv do
                        local okK, oKey = pcall(self.GetKey, self, otherRes, olv)
                        if okK and oKey ~= nil and not checkedKeys[oKey] then
                            checkedKeys[oKey] = true
                            local cEntry = RssSearchData.LocalData[oKey]
                            if type(cEntry) == "table" and type(cEntry.Points) == "table" and #cEntry.Points > 0 then
                                local cTick = tonumber(cEntry.Tick)
                                local fresh = (not mapTick) or (not cTick) or ((mapTick - cTick) <= 15)
                                if fresh then
                                    local cPt, cMeta = self:SelectBestAutoFarmPoint(cEntry.Points, olv, otherIdx)
                                    if cPt and not cMeta then
                                        cMeta = {
                                            pt     = cPt,
                                            distSq = 0,
                                            rawKm  = tonumber(self.autoFarmLastKm) or 0,
                                            dispKm = tonumber(self.autoFarmLastKm) or 0,
                                            lv     = olv,
                                            remain = tonumber(self.autoFarmLastRemain) or 0,
                                            resIdx = otherIdx,
                                        }
                                    end
                                    if cMeta then
                                        cMeta.resIdx  = otherIdx
                                        cMeta.rssType = otherRes
                                        cMeta.lv      = cMeta.lv or olv
                                        cMeta.gen     = self._farmSweepGen
                                        if isBetterFarmCandidate(cMeta, self._farmSweepBest) then
                                            self._farmSweepBest = cMeta
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        for lKey, cEntry in pairs(RssSearchData.LocalData) do
            if not checkedKeys[lKey] and type(cEntry) == "table" and type(cEntry.Points) == "table" and #cEntry.Points > 0 and type(lKey) == "string" then
                local rtStr, lvStr = string.match(lKey, "^key_(%d+)_(%d+)_")
                local cRt = tonumber(rtStr)
                local cLv = tonumber(lvStr)
                local otherIdx = cRt and constToIdx[cRt] or nil
                if otherIdx and enabledSet[otherIdx] and cLv then
                    local cTick = tonumber(cEntry.Tick)
                    local fresh = (not mapTick) or (not cTick) or ((mapTick - cTick) <= 15)
                    if fresh then
                        local cPt, cMeta = self:SelectBestAutoFarmPoint(cEntry.Points, cLv, otherIdx)
                        if cPt and not cMeta then
                            cMeta = {
                                pt     = cPt,
                                distSq = 0,
                                rawKm  = tonumber(self.autoFarmLastKm) or 0,
                                dispKm = tonumber(self.autoFarmLastKm) or 0,
                                lv     = cLv,
                                remain = tonumber(self.autoFarmLastRemain) or 0,
                                resIdx = otherIdx,
                            }
                        end
                        if cMeta then
                            cMeta.resIdx  = otherIdx
                            cMeta.rssType = cRt
                            cMeta.lv      = cMeta.lv or cLv
                            cMeta.gen     = self._farmSweepGen
                            if isBetterFarmCandidate(cMeta, self._farmSweepBest) then
                                self._farmSweepBest = cMeta
                            end
                        end
                    end
                end
            end
        end
    end

    if not skipSweep then
        local nextOrd = (tonumber(self._farmOrderIdx) or 1) + 1
        local hasNextOrd = (type(self._farmSearchOrder) == "table" and nextOrd <= #self._farmSearchOrder)

        if self._farmSweepBest == nil then
            if hasNextOrd then
                chainNextSearch(nextOrd, 1)
                return
            end
            self._farmSweepActive = false
            self._farmSteppingActive = false
            self._farmSweepBest = nil
            self._farmCurLv = 0
            self._farmSweepLv = 0
            self._farmOrderIdx = 1
            self.autoFarmWaitMs = 4500
            return
        end

        -- R4: Continue sweeping remaining enabled resource types so we always pick the globally nearest node
        if hasNextOrd and (tonumber(self._farmSweepQueryCnt) or 0) < 24 then
            chainNextSearch(nextOrd, 1)
            return
        end
    end

    -- Restore winner metadata from _farmSweepBest
    local winner = self._farmSweepBest
    local bestPt = winner and winner.pt or nil
    if not bestPt then
        self._farmSweepActive = false
        self._farmSteppingActive = false
        self._farmSweepBest = nil
        self._farmCurLv = 0
        self._farmSweepLv = 0
        self._farmOrderIdx = 1
        self.autoFarmWaitMs = 4500
        return
    end

    rIdx = tonumber(winner.resIdx) or rIdx
    rssType = winner.rssType or resConst[rIdx] or rssType
    lvNum = tonumber(winner.lv) or lvNum
    self.autoFarmLastKm = winner.dispKm or self.autoFarmLastKm or 0
    self.autoFarmLastRemain = winner.remain or self.autoFarmLastRemain or 0

    -- Pre-dispatch re-validation via WorldMapHandler:GetChar(bestPt.CharId) + incoming troops scan
    local cidStr = (bestPt.CharId ~= nil) and tostring(bestPt.CharId) or ""
    local busyMap = type(self._farmBusyChars) == "table" and self._farmBusyChars or {}
    local badMap  = type(self._farmBadNodes) == "table" and self._farmBadNodes or {}
    local stillValid = (cidStr ~= "") and (not busyMap[cidStr]) and ((tonumber(badMap[cidStr]) or 0) <= nowMs)
    local bpx = tonumber(bestPt.X)
    local bpy = tonumber(bestPt.Y)
    local nodeObj = nil
    if stillValid and WorldMapHandler and WorldMapHandler.GetChar then
        nodeObj = WorldMapHandler:GetChar(bestPt.CharId)
    end

    -- Check real-game occupancy (rss.playerId, rss.rss_troops, player_name, isFighting, speed, etc.) AND ANY incoming march (enemy/ally/self)
    if stillValid and self.IsFarmNodeContested then
        if self:IsFarmNodeContested(bestPt.CharId, bpx, bpy, nodeObj) then
            stillValid = false
        end
    end

    -- If node is outside current client view (nodeObj == nil), sync view and wait up to 2 ticks (~1.8s)
    -- so we can see occupied nodes and enemy marches heading to this tile before dispatching!
    if stillValid and nodeObj == nil and bpx and bpy and WorldMgr and WorldMgr.UpdateViewReq then
        if not isVerifyResume then
            local lastSyncCid = self._farmViewSyncCid
            local lastSyncTs = tonumber(self._farmViewSyncTs) or 0
            local alreadySynced = (lastSyncCid == cidStr) and (lastSyncTs > 0) and (nowMs >= lastSyncTs) and ((nowMs - lastSyncTs) < 10000)
            if not alreadySynced then
                self._farmViewSyncCid = cidStr
                self._farmViewSyncTs = nowMs
                self._farmPendingVerify = {
                    rssType = rssType,
                    lvNum   = lvNum,
                    ts      = nowMs,
                    attempt = 1,
                }
                pcall(WorldMgr.UpdateViewReq, WorldMgr, bpx, bpy, 1, true)
                self.autoFarmWaitMs = 900
                return
            end
        elseif verifyAttempt < 2 then
            self._farmPendingVerify = {
                rssType = rssType,
                lvNum   = lvNum,
                ts      = nowMs,
                attempt = verifyAttempt + 1,
            }
            self.autoFarmWaitMs = 900
            return
        end
    end

    if stillValid and type(nodeObj) == "table" then
        if (tonumber(nodeObj.playerId) or 0) > 0 then
            stillValid = false
        elseif type(nodeObj.rss) == "table" and (tonumber(nodeObj.rss.troopId) or 0) > 0 then
            stillValid = false
        end
        local curRem = nil
        if type(nodeObj.RssInfo) == "table" and nodeObj.RssInfo.Remain ~= nil then
            curRem = tonumber(nodeObj.RssInfo.Remain)
        elseif type(nodeObj.rss) == "table" and nodeObj.rss.remain ~= nil then
            curRem = tonumber(nodeObj.rss.remain)
        end
        if curRem ~= nil then
            if curRem <= 0 or (minRemain > 0 and curRem < minRemain) then
                stillValid = false
            else
                self.autoFarmLastRemain = math.floor(curRem)
            end
        end
        if stillValid and isTerrMode then
            local myAsId = (UserHandler and UserHandler.GetAllianceId and tonumber((UserHandler:GetAllianceId()))) or 0
            local myClanAid = readClanTargetAid(cacheDir)
            local ownerAid = nil
            if bpx and bpy and WorldMapHandler.GetTerritoryAtPos then
                local okT, terr = pcall(WorldMapHandler.GetTerritoryAtPos, WorldMapHandler, bpx, bpy)
                if okT and type(terr) == "table" and terr.active and not terr.disable and not terr.isSys then
                    ownerAid = tonumber(terr.allianceId) or 0
                end
            end
            if (ownerAid == nil or ownerAid <= 0) and type(nodeObj.rss) == "table" and type(nodeObj.rss.ownerAs) == "table" then
                ownerAid = tonumber(nodeObj.rss.ownerAs.id)
            end
            local aidNum = tonumber(ownerAid) or 0
            if aidNum > 0 and not ((myAsId > 0 and aidNum == myAsId) or (myClanAid > 0 and aidNum == myClanAid)) then
                stillValid = false
            end
        end
    end

    -- Clear sweep state before dispatch or invalidation retry
    self._farmSweepActive = false
    self._farmSteppingActive = false
    self._farmSweepBest = nil
    self._farmPendingVerify = nil
    self._farmCurLv = 0
    self._farmSweepLv = 0
    self._farmOrderIdx = 1

    if not stillValid then
        if cidStr ~= "" then
            if type(self._farmBadNodes) ~= "table" then self._farmBadNodes = {} end
            self._farmBadNodes[cidStr] = nowMs + 120000
        end
        self.autoFarmWaitMs = 150
        return
    end

    local heroId = self.autoFarmHeroId
    if not heroId then return end
    if self.IsGatheringHero and self:IsGatheringHero(heroId) ~= true then
        return
    end
    if HeroHandler and HeroHandler.IsHeroInHome and HeroHandler:IsHeroInHome(heroId) ~= true then
        return
    end

    local rawHeroCap = HeroHandler and HeroHandler.GetHeroLeadershipWithVice and HeroHandler:GetHeroLeadershipWithVice(heroId, nil, false, true) or nil
    local heroCap = tonumber(rawHeroCap) or 10000
    if heroCap <= 0 then heroCap = 10000 end

    local openSlots = math.max(1, tonumber(self._farmOpenSlots) or 1)
    local nodeRem = tonumber(self.autoFarmLastRemain) or 0
    if not self.CalcAutoFarmUnits then
        return
    end
    local sendUnits, totalSelected, estCarryLoad = self:CalcAutoFarmUnits(heroId, heroCap, openSlots, rssType, rIdx, lvNum, nodeRem, nodeObj)
    if not sendUnits or totalSelected <= 0 or not WorldMgr or not WorldMgr.DispatchTroopReq then
        return
    end
    -- If we cannot clear this node completely and we already have marches out gathering, wait for troops to return
    -- instead of leaving a half-eaten node that won't despawn/respawn.
    if (tonumber(self._farmActiveMarches) or 0) > 0 then
        local chkRem = nodeRem
        local sch = (WorldMapHandler and WorldMapHandler.GetCurSchema and WorldMapHandler:GetCurSchema()) or 0
        if chkRem <= 0 and WorldMapHandler and WorldMapHandler.GetGatherTileConfig then
            local okGc, gcVal = pcall(WorldMapHandler.GetGatherTileConfig, WorldMapHandler, rssType, lvNum or 1, sch)
            if okGc and (type(gcVal) == "table" or type(gcVal) == "userdata") then
                local okM, mv = pcall(function() return gcVal.Max or gcVal.ResCount or gcVal.Amount or gcVal.Capacity end)
                if okM and tonumber(mv) and tonumber(mv) > 0 then chkRem = tonumber(mv) end
            end
        end
        if chkRem <= 0 and lvNum then
            local lvI = math.max(1, math.min(6, math.floor(tonumber(lvNum) or 1)))
            local defMaxH = {
                [1] = { 42000, 84000, 168000, 315000, 630000, 1260000 },
                [2] = { 42000, 84000, 168000, 315000, 630000, 1260000 },
                [3] = { 31500, 63000, 126000, 236250, 472500, 945000 },
                [4] = { 20000, 40000, 80000,  150000, 300000, 600000 },
            }
            chkRem = (defMaxH[rIdx] or defMaxH[1])[lvI] or 0
        end
        if chkRem > 0 then
            local chkRatio = nil
            if type(nodeObj) == "table" and type(nodeObj.rss) == "table" and tonumber(nodeObj.rss.loadRatio) and tonumber(nodeObj.rss.loadRatio) > 0 then
                chkRatio = tonumber(nodeObj.rss.loadRatio)
            elseif WorldMapHandler and WorldMapHandler.GetRssLoadRatio then
                local okR, rv = pcall(WorldMapHandler.GetRssLoadRatio, WorldMapHandler, rssType, lvNum or 1, sch)
                if okR and tonumber(rv) and tonumber(rv) > 0 then chkRatio = tonumber(rv) end
            end
            if not chkRatio or chkRatio <= 0 then
                local defR = { [1] = 1.0, [2] = 1.0, [3] = 1.4, [4] = 2.0 }
                chkRatio = defR[rIdx] or 1.0
            end
            local needNodeLoad = math.ceil(chkRem * chkRatio)
            if estCarryLoad + 0.001 < needNodeLoad then
                self.autoFarmWaitMs = 4500
                return
            end
        end
    end

    local estYield = (nodeRem > 0) and math.min(estCarryLoad, nodeRem) or estCarryLoad
    if type(self._farmMarchByHero) ~= "table" then self._farmMarchByHero = {} end
    if type(self._farmClaimedNodes) ~= "table" then self._farmClaimedNodes = {} end
    local dstX = tonumber(bestPt.X) or 0
    local dstY = tonumber(bestPt.Y) or 0
    self._farmMarchByHero[heroId] = {
        resType = rIdx,
        charId  = bestPt.CharId,
        x       = dstX,
        y       = dstY,
        lv      = lvNum,
        estLoad = math.max(25000, estYield),
        ts      = nowMs,
    }
    if cidStr ~= "" then
        self._farmClaimedNodes[cidStr] = { expMs = nowMs + 120000, x = dstX, y = dstY }
    end
    if self.SyncAutoFarmClaimsFile then
        local cDirDisp = (eng and eng.GetCachePath and eng.GetCachePath()) or nil
        pcall(self.SyncAutoFarmClaimsFile, self, cDirDisp, nowMs)
    end
    self._lastPendingHeroId = heroId
    self._lastPendingCharId = bestPt.CharId
    self._lastPendingResIdx = rIdx
    self._lastPendingTs     = nowMs
    self._farmCanAckBurst   = (openSlots >= 2)

    local troopTag = nil
    if UIDataWorldMapMgr and UIDataWorldMapMgr.GetCurCreateTroopTag then
        local okTag, tVal = pcall(UIDataWorldMapMgr.GetCurCreateTroopTag, UIDataWorldMapMgr)
        if okTag and type(tVal) == "string" and tVal ~= "" then
            troopTag = tVal
        end
    end
    local dstPos = { x = dstX, y = dstY }
    if WorldMapHandler and WorldMapHandler.SetStayAfterBattle then
        WorldMapHandler:SetStayAfterBattle(false)
    end
    self._farmDispatching = true
    WorldMgr:DispatchTroopReq({ [1] = heroId }, sendUnits, troopTag, dstPos, bestPt.CharId, false)
    self._farmDispatching = false

    if GameServerLog then
        local px = math.floor(dstX)
        local py = math.floor(dstY)
        local lKm = tostring(self.autoFarmLastKm or 0)
        local lRm = tostring(self.autoFarmLastRemain or 0)
        GameServerLog(
            "AutoFogFarm",
            tostring(rssType) .. "|" .. tostring(lvNum),
            tostring(heroId) .. "|" .. tostring(math.floor(totalSelected)),
            tostring(px) .. "," .. tostring(py) .. "|" .. lKm .. "|" .. lRm
        )
    end
    self.autoFarmWaitMs = (openSlots >= 2) and 50 or 600
end
""", '@RSH_HandleAutoFarmSearchResult.lua')
    p_rss_handle['src'] = rss_src

    p_rss_select = compile_lua_proto(r"""
return function(self, points, lvNum, rIdx)
    if type(points) ~= "table" or #points == 0 then
        return nil
    end

    local maxDistKm = 50
    local minRemain = 100
    local isTerrMode = false
    local boxIndex = 0
    local boxCount = 1

    local cacheDir = (eng and eng.GetCachePath and eng.GetCachePath()) or ""
    if cacheDir ~= "" then
        if Utils and Utils.FileExists and Utils:FileExists(cacheDir .. "autofarm_territory.on") then
            isTerrMode = true
        end
        local fCfg = io and io.open and io.open(cacheDir .. "autofarm_cfg.txt", "r")
        if fCfg then
            for line in fCfg:lines() do
                local k, v = string.match(line, "^%s*([%w_]+)%s*=%s*(.-)%s*$")
                if k == "MAX_KM" then
                    maxDistKm = tonumber(v) or 50
                elseif k == "MIN_RSS" then
                    minRemain = tonumber(v) or 100
                elseif k == "BOX_INDEX" then
                    boxIndex = math.max(0, math.floor(tonumber(v) or 0))
                elseif k == "BOX_COUNT" then
                    boxCount = math.max(1, math.floor(tonumber(v) or 1))
                end
            end
            fCfg:close()
        end
    end

    -- Resolve city coordinates (supports both Lua table and UnityEngine.Vector2 userdata); fail closed if unresolved
    local function extractXY(pt)
        local tp = type(pt)
        if tp == "table" then
            return tonumber(pt.x or pt.X or pt[1]), tonumber(pt.y or pt.Y or pt[2])
        elseif tp == "userdata" then
            local ok1, wx1, wy1 = pcall(function() return pt.x, pt.y end)
            if ok1 and tonumber(wx1) and tonumber(wy1) then
                return tonumber(wx1), tonumber(wy1)
            end
            local ok2, wx2, wy2 = pcall(function() return pt.X, pt.Y end)
            if ok2 and tonumber(wx2) and tonumber(wy2) then
                return tonumber(wx2), tonumber(wy2)
            end
        end
        return nil, nil
    end
    local cx, cy = nil, nil
    if WorldMapHandler and WorldMapHandler.GetMyCityId and WorldMapHandler.GetChar then
        local cid = WorldMapHandler:GetMyCityId()
        local cObj = cid and WorldMapHandler:GetChar(cid)
        if type(cObj) == "table" then
            cx, cy = extractXY(cObj.pos)
        end
    end
    if (not cx or not cy) and CityBuildHandler then
        local mp = (CityBuildHandler.GetMyCityPos and CityBuildHandler:GetMyCityPos()) or nil
        if mp == nil and CityBuildHandler.GetMyCity then
            local mc = CityBuildHandler:GetMyCity()
            mp = type(mc) == "table" and mc.pos or nil
        end
        cx, cy = extractXY(mp)
    end
    if not cx or not cy then
        return nil
    end

    -- Mode 2 = "Khong farm lanh tho LM khac": allow own Alliance/Clan territory + neutral tiles, block other alliances
    local myAsId = 0
    local myClanAid = 0
    if isTerrMode then
        myAsId = (UserHandler and UserHandler.GetAllianceId and tonumber((UserHandler:GetAllianceId()))) or 0
        if cacheDir ~= "" then
            local fClan = io and io.open and io.open(cacheDir .. "autoclan_cfg.txt", "r")
            if fClan then
                for line in fClan:lines() do
                    local k, v = string.match(line, "^%s*([%w_]+)%s*=%s*(.-)%s*$")
                    if k == "TARGET_AID" then
                        myClanAid = tonumber(v) or 0
                    end
                end
                fClan:close()
            end
        end
    end
    local function isFriendlyAid(aid)
        aid = tonumber(aid) or 0
        if aid <= 0 then return true end
        if myAsId > 0 and aid == myAsId then return true end
        if myClanAid > 0 and aid == myClanAid then return true end
        return false
    end

    local function isBetterCand(a, b)
        if not a then return false end
        if not b then return true end
        if (a.canClear == true) ~= (b.canClear == true) then return (a.canClear == true) end
        if a.distSq ~= b.distSq then return a.distSq < b.distSq end
        if a.lv ~= b.lv then return a.lv > b.lv end
        if a.remain ~= b.remain then return a.remain > b.remain end
        return tostring(a.pt.CharId) < tostring(b.pt.CharId)
    end

    local maxCarryLoad = tonumber(self._farmMaxCarryLoad) or 0
    local defRatiosSel = { [1] = 1.0, [2] = 1.0, [3] = 1.4, [4] = 2.0 }
    local resConstSel = {
        [1] = (const_pb and const_pb.Food)  or 1,
        [2] = (const_pb and const_pb.Wood)  or 2,
        [3] = (const_pb and const_pb.Stone) or 3,
        [4] = (const_pb and const_pb.Coin)  or 4,
    }
    local curSchemaSel = (WorldMapHandler and WorldMapHandler.GetCurSchema and WorldMapHandler:GetCurSchema()) or 0
    local selResType = (rIdx and resConstSel[rIdx]) or nil
    local baseLoadRatio = nil
    if selResType and WorldMapHandler and WorldMapHandler.GetRssLoadRatio then
        local okR, rv = pcall(WorldMapHandler.GetRssLoadRatio, WorldMapHandler, selResType, lvNum or 1, curSchemaSel)
        if okR and tonumber(rv) and tonumber(rv) > 0 then baseLoadRatio = tonumber(rv) end
    end
    if not baseLoadRatio or baseLoadRatio <= 0 then
        baseLoadRatio = (rIdx and defRatiosSel[rIdx]) or 1.0
    end

    local nowMs = (GameTimer and GameTimer.ServerTime and tonumber((GameTimer:ServerTime()))) or 0
    local busyMap = type(self._farmBusyChars) == "table" and self._farmBusyChars or {}
    local badMap  = type(self._farmBadNodes) == "table" and self._farmBadNodes or {}
    local contestedCids, destPoints = nil, nil
    if self.CollectContestedFarmTargets then
        contestedCids, destPoints = self:CollectContestedFarmTargets()
    end
    local bestCand = nil
    local allCands = {}

    for i = 1, #points do
        local pt = points[i]
        local px = type(pt) == "table" and tonumber(pt.X) or nil
        local py = type(pt) == "table" and tonumber(pt.Y) or nil
        local cidStr = (type(pt) == "table" and pt.CharId ~= nil) and tostring(pt.CharId) or nil
        if px and py and cidStr then
            local pass = true
            local dx = px - cx
            local dy = py - cy
            local distSq = dx * dx + dy * dy
            local rawKm = math.sqrt(distSq) / 10.0
            local dispKm = math.ceil(rawKm)

            -- 0. Skip nodes already targeted by our own marches, recently rejected, or marked with a PlayerId
            if busyMap[cidStr] or ((tonumber(badMap[cidStr]) or 0) > nowMs) then
                pass = false
            end
            if pass and ((tonumber(pt.PlayerId) or tonumber(pt.playerId) or 0) > 0
                or (type(pt.RssInfo) == "table" and (tonumber(pt.RssInfo.PlayerId) or tonumber(pt.RssInfo.playerId) or 0) > 0)
                or (type(pt.Rss) == "table" and (tonumber(pt.Rss.PlayerId) or tonumber(pt.Rss.playerId) or 0) > 0)) then
                pass = false
            end

            -- 1. Max Distance limit in Rise of Kingdoms UI km (0 <= rawKm <= maxDistKm)
            if pass and (rawKm < 0 or (maxDistKm > 0 and rawKm > maxDistKm)) then
                pass = false
            end

            -- 2. Minimum Remaining Resource, Unoccupied Node & Incoming March verification
            local rem = nil
            local nodeOwnerAid = nil
            local nodeLoadRatio = baseLoadRatio
            if pass then
                local nodeObj = nil
                if WorldMapHandler and WorldMapHandler.GetChar then
                    nodeObj = WorldMapHandler:GetChar(pt.CharId)
                    if type(nodeObj) == "table" then
                        if type(nodeObj.rss) == "table" and type(nodeObj.rss.ownerAs) == "table" then
                            nodeOwnerAid = tonumber(nodeObj.rss.ownerAs.id)
                        end
                        if type(nodeObj.rss) == "table" and tonumber(nodeObj.rss.loadRatio) and tonumber(nodeObj.rss.loadRatio) > 0 then
                            nodeLoadRatio = tonumber(nodeObj.rss.loadRatio)
                        end
                        if (tonumber(nodeObj.playerId) or 0) > 0 then
                            pass = false
                        elseif type(nodeObj.rss) == "table" and (tonumber(nodeObj.rss.troopId) or 0) > 0 then
                            pass = false
                        end
                        if type(nodeObj.RssInfo) == "table" and nodeObj.RssInfo.Remain ~= nil then
                            rem = tonumber(nodeObj.RssInfo.Remain)
                        elseif type(nodeObj.rss) == "table" and nodeObj.rss.remain ~= nil then
                            rem = tonumber(nodeObj.rss.remain)
                        end
                    end
                end
                if pass and self.IsFarmNodeContested then
                    if self:IsFarmNodeContested(pt.CharId, px, py, nodeObj, contestedCids, destPoints) then
                        pass = false
                    end
                end
                if rem == nil and type(pt.RssInfo) == "table" and pt.RssInfo.Remain ~= nil then
                    rem = tonumber(pt.RssInfo.Remain)
                end
                if rem == nil and type(pt.Rss) == "table" and pt.Rss.Remain ~= nil then
                    rem = tonumber(pt.Rss.Remain)
                end
                if rem ~= nil and rem <= 0 then
                    pass = false
                end
                if pass and minRemain > 0 and rem ~= nil and rem < minRemain then
                    pass = false
                end
            end

            -- 3. Mode 2 ("Khong farm lanh tho LM khac"): skip nodes inside ANOTHER alliance's territory.
            if pass and isTerrMode then
                local ownerAid = nil
                if WorldMapHandler and WorldMapHandler.GetTerritoryAtPos then
                    local okT, terr = pcall(WorldMapHandler.GetTerritoryAtPos, WorldMapHandler, px, py)
                    if okT and type(terr) == "table" and terr.active and not terr.disable and not terr.isSys then
                        ownerAid = tonumber(terr.allianceId) or 0
                    end
                end
                if (ownerAid == nil or ownerAid <= 0) and nodeOwnerAid and nodeOwnerAid > 0 then
                    ownerAid = nodeOwnerAid
                end
                if not isFriendlyAid(ownerAid) then
                    pass = false
                    badMap[cidStr] = nowMs + 600000
                    self._farmBadNodes = badMap
                end
            end

            if pass then
                local ptLv = tonumber(lvNum)
                    or (type(pt.RssInfo) == "table" and tonumber(pt.RssInfo.Level))
                    or (type(pt.Rss) == "table" and tonumber(pt.Rss.Level))
                    or tonumber(pt.Level)
                    or 1
                local remFloor = math.floor(rem or 0)
                local estRemForClear = remFloor
                if estRemForClear <= 0 then
                    if selResType and WorldMapHandler and WorldMapHandler.GetGatherTileConfig then
                        local okGc, gcVal = pcall(WorldMapHandler.GetGatherTileConfig, WorldMapHandler, selResType, math.floor(ptLv), curSchemaSel)
                        if okGc and (type(gcVal) == "table" or type(gcVal) == "userdata") then
                            local okM, mv = pcall(function() return gcVal.Max or gcVal.ResCount or gcVal.Amount or gcVal.Capacity end)
                            if okM and tonumber(mv) and tonumber(mv) > 0 then estRemForClear = tonumber(mv) end
                        end
                    end
                    if estRemForClear <= 0 then
                        local lvI = math.max(1, math.min(6, math.floor(ptLv)))
                        local defMaxS = {
                            [1] = { 42000, 84000, 168000, 315000, 630000, 1260000 },
                            [2] = { 42000, 84000, 168000, 315000, 630000, 1260000 },
                            [3] = { 31500, 63000, 126000, 236250, 472500, 945000 },
                            [4] = { 20000, 40000, 80000,  150000, 300000, 600000 },
                        }
                        estRemForClear = (defMaxS[rIdx] or defMaxS[1])[lvI] or 0
                    end
                end
                local reqNodeLoad = (estRemForClear > 0) and math.ceil(estRemForClear * (nodeLoadRatio or 1.0)) or 0
                local canClear = (maxCarryLoad <= 0) or (reqNodeLoad <= 0) or ((maxCarryLoad + 0.001) >= reqNodeLoad)
                local cand = {
                    pt       = pt,
                    distSq   = distSq,
                    rawKm    = rawKm,
                    dispKm   = dispKm,
                    lv       = math.floor(ptLv),
                    remain   = remFloor,
                    resIdx   = rIdx,
                    canClear = canClear,
                }
                allCands[#allCands + 1] = cand
                if isBetterCand(cand, bestCand) then
                    bestCand = cand
                end
            end
        end
    end

    if not bestCand then
        return nil
    end

    -- Multi-box deterministic nearby-node partitioning: when BOX_COUNT > 1 and multiple clean nodes
    -- lie within +4 km of the closest clean node, assign each box its own deterministic slot by BOX_INDEX
    if boxCount > 1 and #allCands >= 2 then
        table.sort(allCands, isBetterCand)
        local anchor = allCands[1]
        local cluster = { anchor }
        for ci = 2, #allCands do
            local cc = allCands[ci]
            if (cc.canClear == anchor.canClear) and (cc.rawKm <= (anchor.rawKm + 4.0)) then
                cluster[#cluster + 1] = cc
            end
        end
        if #cluster >= 2 then
            local slotIdx = (boxIndex % #cluster) + 1
            bestCand = cluster[slotIdx] or anchor
        end
    end

    self.autoFarmLastKm = bestCand.dispKm
    self.autoFarmLastRemain = bestCand.remain
    return bestCand.pt, bestCand
end
""", '@RSH_SelectBestAutoFarmPoint.lua')
    p_rss_select['src'] = rss_src

    # --- 4. Compile Auto-Barbarian ("Auto Danh Quai - Dieu Linh Vua Du & Nhan Qua") Methods ---
    p_barb_ack = compile_lua_proto(r"""
return function(self, code)
    if not self or not self._barbPendingHeroId then
        return
    end
    local nowMs = (GameTimer and GameTimer.ServerTime and tonumber((GameTimer:ServerTime()))) or 0
    local pendTs = tonumber(self._barbPendingTs) or 0
    if pendTs > 0 and nowMs > pendTs and (nowMs - pendTs) > 20000 then
        self._barbPendingHeroId = nil
        self._barbPendingCharId = nil
        return
    end

    local okCode = (error_pb and error_pb.OK) or 1
    local numCode = tonumber(code)
    local isOk = (code == okCode) or (numCode == 0) or (numCode == 1)

    if GameServerLog then
        GameServerLog("AutoFogBarbAck", tostring(code), isOk and "1" or "0", "")
    end

    if isOk then
        self._barbDispatchCnt = (tonumber(self._barbDispatchCnt) or 0) + 1
        self.autoBarbWaitMs = 2400
    else
        if numCode ~= 164 and self._barbPendingCharId then
            if type(self._barbBadNodes) ~= "table" then self._barbBadNodes = {} end
            self._barbBadNodes[tostring(self._barbPendingCharId)] = nowMs + 180000
        end
        if self._barbPendingHeroId and type(self._barbMarchByHero) == "table" then
            self._barbMarchByHero[self._barbPendingHeroId] = nil
        end
        self.autoBarbWaitMs = (numCode == 164) and 4500 or 1200
    end

    self._barbPendingHeroId = nil
    self._barbPendingCharId = nil
end
""", '@RSH_OnAutoBarbDispatchAck.lua')
    p_barb_ack['src'] = rss_src

    p_barb_tick = compile_lua_proto(r"""
return function(self)
    if not self or not GameTimer or not GameTimer.ServerTime then
        return
    end
    if GameLoadingMgr and not GameLoadingMgr.isLogicLoadingPhaseEnd then
        return
    end
    local nowMs = tonumber((GameTimer:ServerTime())) or 0
    if nowMs <= 0 then
        return
    end

    local waitMs = tonumber(self.autoBarbWaitMs) or 2200
    local prevTick = tonumber(self.autoBarbTick) or 0
    if prevTick > 0 and nowMs >= prevTick and (nowMs - prevTick) < waitMs then
        return
    end
    self.autoBarbTick = nowMs
    self.autoBarbWaitMs = 2400

    local cacheDir = (eng and eng.GetCachePath and eng.GetCachePath()) or nil
    local isBarbOn = (cacheDir and Utils and Utils.FileExists and Utils:FileExists(cacheDir .. "autobarb.on") == true) or false

    if not WorldMapHandler or not WorldMapHandler.GetMyCityId or not WorldMapHandler.GetChar then
        return
    end
    local cityId = WorldMapHandler:GetMyCityId()
    local cityChar = cityId and WorldMapHandler:GetChar(cityId) or nil
    if not cityChar then
        if isBarbOn and CityBuildHandler and WorldMgr and WorldMgr.UpdateViewReq then
            local mp = (CityBuildHandler.GetMyCityPos and CityBuildHandler:GetMyCityPos()) or nil
            if type(mp) ~= "table" and CityBuildHandler.GetMyCity then
                local mc = CityBuildHandler:GetMyCity()
                mp = type(mc) == "table" and mc.pos or nil
            end
            if type(mp) == "table" and mp.x and mp.y then
                local lSync = tonumber(self._lastCityViewSyncMs) or 0
                if lSync <= 0 or nowMs < lSync or (nowMs - lSync) >= 5000 then
                    self._lastCityViewSyncMs = nowMs
                    WorldMgr:UpdateViewReq(mp.x, mp.y, 1, true)
                end
            end
        end
        return
    end

    if type(self._barbMarchByHero) ~= "table" then self._barbMarchByHero = {} end
    if type(self._barbMarchByTroop) ~= "table" then self._barbMarchByTroop = {} end
    if type(self._barbBadNodes) ~= "table" then self._barbBadNodes = {} end

    -- Helper to recall a field-stationed barbarian army back to City
    local function recallTroopToCity(trId)
        if not trId or not WorldMgr or not WorldMgr.MoveReq or type(cityChar.pos) ~= "table" then
            return false
        end
        local cx = tonumber(cityChar.pos.x) or 0
        local cy = tonumber(cityChar.pos.y) or 0
        local sx, sy = cx, cy
        if KingdomGroupMgr and KingdomGroupMgr.LocalToServerPos then
            local r1, r2 = KingdomGroupMgr:LocalToServerPos(cx, cy)
            if tonumber(r1) and tonumber(r2) then sx, sy = tonumber(r1), tonumber(r2) end
        end
        if NetMessageMgr and api_module and api_module.ApiReceiveTroopReq then
            local rq = NetMessageMgr:GetStruct(api_module.ApiReceiveTroopReq)
            if rq then
                rq.TroopId = trId
                rq.Force = false
                if WorldMapHandler and WorldMapHandler.UpdateTroopOptTime then pcall(WorldMapHandler.UpdateTroopOptTime, WorldMapHandler, trId) end
                local okS = pcall(NetMessageMgr.SendRequest, NetMessageMgr, api_module.ApiReceiveTroopReq, rq, function(a1, a2)
                    if GameServerLog then
                        local code = (type(a2) == "table" and a2.Code ~= nil) and tostring(a2.Code) or ((type(a1) == "table" and a1.Code ~= nil) and tostring(a1.Code) or tostring(a1))
                        GameServerLog("AutoFogBarbRecall", "ACK", tostring(trId), code)
                    end
                end)
                if okS then return true end
            end
        end
        WorldMgr:MoveReq(trId, { x = 0, y = 0 }, { x = sx, y = sy }, nil, false, nil, function(a1, a2)
            if GameServerLog then
                local code = "?"
                if type(a2) == "table" and a2.Code ~= nil then code = tostring(a2.Code)
                elseif type(a1) == "table" and a1.Code ~= nil then code = tostring(a1.Code) end
                GameServerLog("AutoFogBarbRecall", "ACK", tostring(trId), tostring(a1) .. "|" .. code)
            end
        end)
        return true
    end

    local stStation = (message_pb and message_pb.TroopStateStation) or (const_pb and const_pb.TroopStateStation) or nil
    local stTrustIdle = (message_pb and message_pb.TroopStateTrustIdle) or (const_pb and const_pb.TroopStateTrustIdle) or nil
    local function isFieldIdleState(st)
        if st == nil then return false end
        if stStation ~= nil and st == stStation then return true end
        if stTrustIdle ~= nil and st == stTrustIdle then return true end
        return false
    end

    -- If AutoBarb was turned OFF, recall any remaining field-stationed barbarian march cleanly
    if not isBarbOn then
        self._barbSteppingActive = false
        self._barbActiveCount = 0
        if (next(self._barbMarchByHero) ~= nil or next(self._barbMarchByTroop) ~= nil) and WorldMapHandler.GetMyTroops then
            local myTr = WorldMapHandler:GetMyTroops()
            if type(myTr) == "table" then
                for kTr, v in pairs(myTr) do
                    if type(v) == "table" and not v.isFakeTroop then
                        local tr = v.troop
                        local trId = v.troopId or (type(tr) == "table" and tr.troopId) or tonumber(kTr)
                        local isRss = (tonumber(v.resType) or 0) > 0 or (tonumber(v.collectSpeed) or 0) > 0
                            or (type(v.carrier) == "table" and (tonumber(v.carrier.resType) or 0) > 0)
                        if trId and isFieldIdleState(v.state) and (not isRss) and (not v.isRally) then
                            recallTroopToCity(trId)
                        end
                    end
                end
            end
            self._barbMarchByHero = {}
            self._barbMarchByTroop = {}
        end
        return
    end

    if TutorialMgr and TutorialMgr.IsInFTE and TutorialMgr:IsInFTE() then
        return
    end

    if (CarriageHandler and type(CarriageHandler._aoPendingFarmRestore) == "table" and #CarriageHandler._aoPendingFarmRestore > 0)
       or (cacheDir and Utils and Utils.FileExists and (Utils:FileExists(cacheDir .. "autoorder.on") or Utils:FileExists(cacheDir .. "autoorder_farm_resume.txt"))) then
        self._barbSteppingActive = false
        return
    end

    -- 1. Read autobarb_cfg.txt
    local cfg = {
        TARGET_LV    = 0,
        MAX_MARCHES  = 1,
        MAX_KM       = 40,
        SAFETY_PCT   = 125,
        STAY_AFTER   = 1,
        USE_AP_ITEM  = 0,
        USE_VICE     = 1,
        CLAIM_REWARD = 1,
    }
    local fCfg = io and io.open and io.open(cacheDir .. "autobarb_cfg.txt", "r")
    if fCfg then
        for line in fCfg:lines() do
            local k, v = string.match(line, "^%s*([%w_]+)%s*=%s*(.-)%s*$")
            if k and cfg[k] ~= nil then
                cfg[k] = tonumber(v) or cfg[k]
            end
        end
        fCfg:close()
    end
    self._barbCfg = cfg
    self._barbCfgMaxMarches = math.max(1, math.min(5, math.floor(cfg.MAX_MARCHES)))

    -- Prune expired blacklisted barbarian nodes
    for nk, expMs in pairs(self._barbBadNodes) do
        if (tonumber(expMs) or 0) <= nowMs then
            self._barbBadNodes[nk] = nil
        end
    end

    -- 2. Sync PVE Info if BarLevel is not yet initialized
    local unlockedLv = 0
    if PveHandler then
        if PveHandler.GetBarLevel then
            unlockedLv = math.floor(tonumber((PveHandler:GetBarLevel())) or 0)
        end
        if unlockedLv <= 0 and PveHandler.PVEInfoReq then
            local lastPveSync = tonumber(self._lastPveInfoSyncMs) or 0
            if lastPveSync <= 0 or nowMs < lastPveSync or (nowMs - lastPveSync) >= 15000 then
                self._lastPveInfoSyncMs = nowMs
                PveHandler:PVEInfoReq()
            end
            unlockedLv = 1
        end
    end
    if unlockedLv < 1 then unlockedLv = 1 end

    -- 3. Inspect active marches & detect any idle field-stationed barbarian army for chain-hunting
    local activeMarches     = 0
    local activeBarbMarches = 0
    local busyCharIds       = {}
    local activeHeroSet     = {}
    local chainTroop        = nil

    local myTroops = WorldMapHandler.GetMyTroops and WorldMapHandler:GetMyTroops()
    local seenTroopIds = {}
    if type(myTroops) == "table" then
        for kTr, v in pairs(myTroops) do
            if type(v) == "table" and not v.isFakeTroop then
                local hId = nil
                local tr = v.troop
                local trId = v.troopId or (type(tr) == "table" and tr.troopId) or tonumber(kTr)
                if trId then seenTroopIds[trId] = true end
                if type(tr) == "table" and type(tr.heros) == "table" then
                    if type(tr.heros[1]) == "table" and tr.heros[1].heroId then
                        hId = tr.heros[1].heroId
                    end
                    for hi = 1, #tr.heros do
                        local hSub = tr.heros[hi]
                        if type(hSub) == "table" and hSub.heroId then
                            activeHeroSet[hSub.heroId] = true
                        end
                    end
                end
                if (not hId) and trId and type(self._barbMarchByTroop[trId]) == "table" then
                    hId = self._barbMarchByTroop[trId].heroId
                end
                local inHome = false
                if hId and HeroHandler and HeroHandler.IsHeroInHome then
                    inHome = (HeroHandler:IsHeroInHome(hId) == true)
                end
                if not inHome then
                    activeMarches = activeMarches + 1
                    if hId then activeHeroSet[hId] = true end
                    local tgtCid = (type(v.target) == "table" and v.target.charId) or nil
                    local carCid = (type(v.carrier) == "table" and v.carrier.charId) or nil
                    local movCid = (type(v.moveTarget) == "table" and v.moveTarget.charId) or nil
                    if tgtCid then busyCharIds[tostring(tgtCid)] = true end
                    if carCid then busyCharIds[tostring(carCid)] = true end
                    if movCid then busyCharIds[tostring(movCid)] = true end
                    if v.charId then busyCharIds[tostring(v.charId)] = true end

                    local isRssGather = (tonumber(v.resType) or 0) > 0
                        or (tonumber(v.collectSpeed) or 0) > 0
                        or (type(v.carrier) == "table" and (tonumber(v.carrier.resType) or 0) > 0)
                        or (type(v.target) == "table" and (tonumber(v.target.resType) or 0) > 0)

                    local bRec = (hId and self._barbMarchByHero[hId]) or (trId and self._barbMarchByTroop[trId]) or nil
                    local vState = v.state
                    if vState == nil and type(tr) == "table" then vState = tr.state end
                    local fieldIdle = trId and (not isRssGather) and (not v.isRally) and isFieldIdleState(vState)
                    if (not bRec) and fieldIdle then
                        bRec = { heroId = hId or 0, charId = tgtCid, lv = 1, initCnt = 0, ts = 0 }
                        self._barbMarchByTroop[trId] = bRec
                    elseif bRec and trId then
                        if hId and not bRec.heroId then bRec.heroId = hId end
                        self._barbMarchByTroop[trId] = bRec
                    end

                    if bRec then
                        activeBarbMarches = activeBarbMarches + 1
                        if bRec.charId then busyCharIds[tostring(bRec.charId)] = true end
                        if type(self._barbIdleSince) ~= "table" then self._barbIdleSince = {} end
                        if fieldIdle then
                            if not self._barbIdleSince[trId] then self._barbIdleSince[trId] = nowMs end
                        elseif trId then
                            self._barbIdleSince[trId] = nil
                        end
                        if fieldIdle and not chainTroop then
                            local curUnits = 0
                            local curStrength = 0
                            local tierW = { [1] = 1.0, [2] = 2.0, [3] = 3.2, [4] = 4.8, [5] = 10.0 }
                            local uArr = (type(tr) == "table" and type(tr.units) == "table" and tr.units) or nil
                            if uArr then
                                for ui = 1, #uArr do
                                    local uo = uArr[ui]
                                    if type(uo) == "table" then
                                        local cnt = tonumber(uo.count) or tonumber(uo.unitCount) or tonumber(uo.Count) or 0
                                        if cnt > 0 then
                                            curUnits = curUnits + cnt
                                            local ud = TrainingHandler and TrainingHandler.GetUnitData and TrainingHandler:GetUnitData(uo.unitId or uo.id or uo.UnitId) or nil
                                            local ut = (type(ud) == "table" and tonumber(ud.Tier)) or 1
                                            curStrength = curStrength + (cnt * (tierW[ut] or 1.0))
                                        end
                                    end
                                end
                            end
                            if curUnits <= 0 and v.charId and WorldMapHandler.GetChar then
                                local sqObj = WorldMapHandler:GetChar(v.charId)
                                local sqUnits = (type(sqObj) == "table" and type(sqObj.troop) == "table" and type(sqObj.troop.units) == "table") and sqObj.troop.units or nil
                                if sqUnits then
                                    for ui = 1, #sqUnits do
                                        local uo = sqUnits[ui]
                                        if type(uo) == "table" then
                                            local cnt = tonumber(uo.count) or tonumber(uo.unitCount) or tonumber(uo.Count) or 0
                                            if cnt > 0 then
                                                curUnits = curUnits + cnt
                                                local ud = TrainingHandler and TrainingHandler.GetUnitData and TrainingHandler:GetUnitData(uo.unitId or uo.id or uo.UnitId) or nil
                                                local ut = (type(ud) == "table" and tonumber(ud.Tier)) or 1
                                                curStrength = curStrength + (cnt * (tierW[ut] or 1.0))
                                            end
                                        end
                                    end
                                end
                            end
                            if curUnits <= 0 and (tonumber(bRec.initCnt) or 0) > 0 then
                                curUnits = tonumber(bRec.initCnt)
                                curStrength = tonumber(bRec.initStr) or curUnits
                            end
                            chainTroop = {
                                troopId  = trId,
                                heroId   = hId or bRec.heroId or 0,
                                pos      = v.pos or v.troopPos,
                                unitCnt  = curUnits,
                                strength = curStrength,
                                initCnt  = (tonumber(bRec.initCnt) and tonumber(bRec.initCnt) > 0) and tonumber(bRec.initCnt) or curUnits,
                                lastTs   = tonumber(bRec.ts) or 0,
                                idleSince = tonumber(self._barbIdleSince[trId]) or nowMs,
                            }
                        end
                    end
                end
            end
        end
    end
    for tk, _ in pairs(self._barbMarchByTroop) do
        if not seenTroopIds[tk] then
            self._barbMarchByTroop[tk] = nil
        end
    end
    if type(self._barbIdleSince) == "table" then
        for tk, _ in pairs(self._barbIdleSince) do
            if not seenTroopIds[tk] then self._barbIdleSince[tk] = nil end
        end
    end
    local srvTroopCnt = (WorldMapData and type(WorldMapData.MyChars) == "table" and tonumber(WorldMapData.MyChars.TroopCount)) or 0
    if srvTroopCnt > activeMarches then
        activeMarches = srvTroopCnt
    end
    if CarriageHandler and CarriageHandler.GetCarriageNum then
        local cNum = tonumber((CarriageHandler:GetCarriageNum())) or 0
        if cNum > 0 then activeMarches = activeMarches + cNum end
    end

    -- Prune returned heroes from _barbMarchByHero
    for hk, hv in pairs(self._barbMarchByHero) do
        if not activeHeroSet[hk] then
            local age = nowMs - (type(hv) == "table" and tonumber(hv.ts) or 0)
            if age > 8000 then
                self._barbMarchByHero[hk] = nil
            end
        end
    end
    self._barbActiveCount = activeBarbMarches

    local maxMarches = (WorldMapHandler.GetTroopLimit and tonumber((WorldMapHandler:GetTroopLimit()))) or 1
    if maxMarches < 1 then maxMarches = 1 end
    local effMaxBarbMarches = math.min(maxMarches, self._barbCfgMaxMarches)

    -- 4. Action Points (AP) check + Free Daily AP / Optional Bag AP Bottle (Strictly 0 Gems!)
    local curAP = (PveHandler and PveHandler.ClientCalcAP and tonumber((PveHandler:ClientCalcAP())))
        or (PveHandler and PveHandler.GetAP and tonumber((PveHandler:GetAP())))
        or 0
    local maxAP = (PveHandler and PveHandler.GetMaxAP and tonumber((PveHandler:GetMaxAP()))) or 1000

    -- Claim 100% Free Daily AP Refill if available (ONLY when ApFree == true and Cost == 0, NEVER Gems!)
    if curAP < 50 and PveData and PveData.ApFree == true and (tonumber(PveData.ApBuyCost) or 999) == 0 and PveHandler and PveHandler.BuyAp then
        local lastFreeApMs = tonumber(self._lastFreeApClaimMs) or 0
        if lastFreeApMs <= 0 or nowMs < lastFreeApMs or (nowMs - lastFreeApMs) >= 30000 then
            self._lastFreeApClaimMs = nowMs
            PveHandler:BuyAp()
        end
    end

    -- Optional: Use Free AP Recovery Bottle from Bag when AP < 50 and USE_AP_ITEM == 1 (0 Gems)
    if curAP < 50 and cfg.USE_AP_ITEM == 1 and ItemData and type(ItemData.MyItemList) == "table" and ItemHandler and ItemHandler.UseItemReq and const_pb and const_pb.EnumItemOpType then
        local lastApItemMs = tonumber(self._lastApBottleUseMs) or 0
        if lastApItemMs <= 0 or nowMs < lastApItemMs or (nowMs - lastApItemMs) >= 8000 then
            local opAp = const_pb.EnumItemOpType.AddPVEAP
            local bestBottle = nil
            local bestVal = 999999
            for _, it in pairs(ItemData.MyItemList) do
                if type(it) == "table" and not it.isBox and (tonumber(it.itemCount) or 0) > 0 then
                    local d = it.data
                    if d ~= nil and opAp ~= nil and d.OpType == opAp then
                        local v = tonumber(d.Value) or tonumber(d.Param1) or 100
                        if (curAP + v) <= (maxAP + 100) and v < bestVal then
                            bestBottle = it
                            bestVal = v
                        elseif not bestBottle then
                            bestBottle = it
                            bestVal = v
                        end
                    end
                end
            end
            if bestBottle and bestBottle.itemId then
                self._lastApBottleUseMs = nowMs
                pcall(ItemHandler.UseItemReq, ItemHandler, bestBottle.itemId, 1)
                self._barbRewardCount = (tonumber(self._barbRewardCount) or 0) + 1
                if GameServerLog then
                    GameServerLog("AutoFogBarbReward", "AP_BOTTLE", "Item#" .. tostring(bestBottle.itemId), tostring(math.floor(curAP)))
                end
                return
            end
        end
    end

    local minApNeeded = chainTroop and 38 or 40

    -- Recall field-stationed barbarian army if AP ran out, StayAfter was disabled, or troops are below 60%
    if chainTroop then
        local lowHp = (chainTroop.initCnt > 0 and chainTroop.unitCnt > 0 and chainTroop.unitCnt < (chainTroop.initCnt * 0.60))
        local idleTooLong = (nowMs - (tonumber(chainTroop.idleSince) or nowMs)) >= 15000
        if curAP < minApNeeded or cfg.STAY_AFTER == 0 or lowHp or idleTooLong then
            local lastRecMs = tonumber(self._lastBarbRecallMs) or 0
            if lastRecMs <= 0 or nowMs < lastRecMs or (nowMs - lastRecMs) >= 6000 then
                self._lastBarbRecallMs = nowMs
                if recallTroopToCity(chainTroop.troopId) then
                    if chainTroop.heroId then self._barbMarchByHero[chainTroop.heroId] = nil end
                    self._barbMarchByTroop[chainTroop.troopId] = nil
                    if type(self._barbIdleSince) == "table" then self._barbIdleSince[chainTroop.troopId] = nil end
                    if GameServerLog then GameServerLog("AutoFogBarbRecall", "RECALL", tostring(chainTroop.troopId) .. "/u" .. tostring(chainTroop.unitCnt) .. "/i" .. tostring(chainTroop.initCnt), idleTooLong and "IDLE" or "AP_HP") end
                end
            end
            chainTroop = nil
        end
    end

    -- 5. Select Peacekeeping / Combat Commander (+ Vice Commander) & calculate City combat strength
    local gatherHeroIds = {
        [15]  = true, [24]  = true, [32]  = true, [33]  = true, [34]  = true,
        [38]  = true, [102] = true, [105] = true, [116] = true, [134] = true,
        [463] = true, [572] = true, [573] = true, [627] = true,
    }
    -- Known RoK Peacekeeping / PVE commanders (bonus Barbarian DMG & -10 AP cost)
    local pveHeroIds = {
        [11] = true, [13] = true, [16] = true, [17] = true, [18] = true, [22] = true,
        [25] = true, [27] = true, [30] = true, [36] = true, [45] = true, [55] = true,
    }
    local sentHeros = (HeroHandler and HeroHandler.GetAllSendHeros and HeroHandler:GetAllSendHeros()) or nil
    if type(sentHeros) ~= "table" then sentHeros = {} end
    local pendFarmHero = (self._lastPendingHeroId and (nowMs - (tonumber(self._lastPendingTs) or 0)) < 8000) and self._lastPendingHeroId or nil
    local pendBarbHero = (self._barbPendingHeroId and (nowMs - (tonumber(self._barbPendingTs) or 0)) < 8000) and self._barbPendingHeroId or nil

    local idleHeroes = {}
    if HeroHandler and type(HeroHandler.Heros) == "table" then
        for i = 1, #HeroHandler.Heros do
            local ho = HeroHandler.Heros[i]
            local hid = type(ho) == "table" and ho.Id or nil
            if hid and not sentHeros[hid] and not activeHeroSet[hid] and hid ~= pendFarmHero and hid ~= pendBarbHero then
                local locked = HeroHandler.IsHeroLocked and (HeroHandler:IsHeroLocked(hid) == true)
                local atHome = (not HeroHandler.IsHeroInHome) or (HeroHandler:IsHeroInHome(hid) == true)
                if (not locked) and atHome then
                    local rawCap = HeroHandler.GetHeroLeadershipWithVice and HeroHandler:GetHeroLeadershipWithVice(hid, nil, false, true) or nil
                    local cap = tonumber(rawCap) or 10000
                    local numHid = tonumber(hid) or 0
                    local isGath
                    if self.IsGatheringHero then
                        isGath = (self:IsGatheringHero(hid) == true)
                    else
                        isGath = (gatherHeroIds[numHid] == true)
                    end
                    local isPve  = (pveHeroIds[numHid] == true)
                    if (not isPve) and HeroHandler.GetHeroConfig then
                        local hCfg = HeroHandler:GetHeroConfig(hid)
                        if type(hCfg) == "table" then
                            for _, fk in ipairs({ "Tag1", "Tag2", "Tag3", "Talent1", "Talent2", "Talent3" }) do
                                local tv = tostring(hCfg[fk] or "")
                                if string.find(string.upper(tv), "PVE", 1, true) or string.find(string.upper(tv), "PEACE", 1, true) or tv == "3" then
                                    isPve = true
                                end
                            end
                        end
                    end
                    local hLv   = tonumber(ho.Level) or 1
                    local hStar = tonumber(ho.Star) or 1
                    local hPwr  = tonumber(ho.Power) or 0
                    idleHeroes[#idleHeroes + 1] = {
                        id     = hid,
                        cap    = cap,
                        lv     = hLv,
                        star   = hStar,
                        pwr    = hPwr,
                        isPve  = isPve,
                        isGath = isGath,
                    }
                end
            end
        end
    end
    if #idleHeroes > 1 then
        table.sort(idleHeroes, function(a, b)
            if a.isGath ~= b.isGath then return not a.isGath end
            if a.isPve ~= b.isPve then return a.isPve end
            if a.pwr ~= b.pwr then return a.pwr > b.pwr end
            if a.lv ~= b.lv then return a.lv > b.lv end
            return (tonumber(a.id) or 0) < (tonumber(b.id) or 0)
        end)
    end

    local mainHero = (#idleHeroes > 0) and idleHeroes[1] or nil
    local viceHero = nil
    if mainHero and cfg.USE_VICE == 1 and mainHero.star >= 3 and #idleHeroes >= 2 then
        for vi = 2, #idleHeroes do
            if not idleHeroes[vi].isGath then
                viceHero = idleHeroes[vi]
                break
            end
        end
        if not viceHero then
            viceHero = idleHeroes[2]
        end
    end

    -- Calculate available combat troop count & tier-weighted strength in City
    local tierW = { [1] = 1.0, [2] = 2.0, [3] = 3.2, [4] = 4.8, [5] = 10.0 }
    local cityUnitsCnt = 0
    local cityStrength = 0
    local siegeBld = const_pb and const_pb.SiegeWorkshop or nil
    local uList = TrainingHandler and TrainingHandler.GetAllUnit and TrainingHandler:GetAllUnit()
    if type(uList) == "table" then
        for i = 1, #uList do
            local u = uList[i]
            local uc = type(u) == "table" and (tonumber(u.unitCount) or 0) or 0
            if uc > 0 then
                cityUnitsCnt = cityUnitsCnt + uc
                local uData = TrainingHandler.GetUnitData and TrainingHandler:GetUnitData(u.unitId) or nil
                local ut = (type(uData) == "table" and tonumber(uData.Tier)) or 1
                local isSiege = (type(uData) == "table" and ((siegeBld ~= nil and uData.BuildingType == siegeBld) or tonumber(uData.Type) == 4)) or false
                local w = (tierW[ut] or 1.0) * (isSiege and 0.55 or 1.0)
                cityStrength = cityStrength + (uc * w)
            end
        end
    end

    -- Status string for real-time UI telemetry
    local statusStr = "SCANNING"
    if curAP < minApNeeded then
        statusStr = "LOW_AP"
    elseif chainTroop then
        statusStr = "CHAINING"
    elseif activeBarbMarches >= effMaxBarbMarches or activeMarches >= maxMarches then
        statusStr = (activeBarbMarches > 0) and "HUNTING" or "QUEUE_FULL"
    elseif not mainHero then
        statusStr = "NO_HERO"
    elseif cityUnitsCnt < 120 then
        statusStr = "NO_TROOPS"
    end

    if GameServerLog then
        local lastStatMs = tonumber(self._lastBarbStatLogMs) or 0
        if lastStatMs <= 0 or nowMs < lastStatMs or (nowMs - lastStatMs) >= 3500 or self._lastBarbStatus ~= statusStr then
            self._lastBarbStatLogMs = nowMs
            self._lastBarbStatus = statusStr
            GameServerLog(
                "AutoFogBarbStat",
                tostring(activeBarbMarches) .. "/" .. tostring(effMaxBarbMarches) .. "|" .. tostring(unlockedLv),
                tostring(math.floor(curAP)) .. "/" .. tostring(math.floor(maxAP)) .. "|" .. tostring(tonumber(self._barbDispatchCnt) or 0) .. "|" .. tostring(tonumber(self._barbRewardCount) or 0),
                statusStr
            )
        end
    end

    -- 6. Decide whether we can attack now (either via chainTroop OR new dispatch from City)
    if curAP < minApNeeded then
        self._barbSteppingActive = false
        return
    end
    local canUseChain = (chainTroop ~= nil and (nowMs - chainTroop.lastTs) >= 2200)
    local canDispatchNew = (not canUseChain)
        and (activeBarbMarches < effMaxBarbMarches)
        and (activeMarches < maxMarches)
        and (mainHero ~= nil)
        and (cityUnitsCnt >= 120)

    if (not canUseChain) and (not canDispatchNew) then
        self._barbSteppingActive = false
        return
    end

    if self.isAutoFarmSearch or self.isAutoBarbSearch then
        return
    end
    if NetMessageMgr and api_module then
        if (api_module.ApiSearchNPCReq and NetMessageMgr:HasRequest(api_module.ApiSearchNPCReq))
            or (api_module.ApiSearchRssReq and NetMessageMgr:HasRequest(api_module.ApiSearchRssReq))
            or (api_module.ApiDispatchTroopReq and NetMessageMgr:HasRequest(api_module.ApiDispatchTroopReq))
            or (api_module.ApiMoveReq and NetMessageMgr:HasRequest(api_module.ApiMoveReq)) then
            return
        end
    end

    -- 7. Pick target Barbarian level capped by both governor unlock AND available troop strength ("vua du linh")
    local maxTargetLv = (cfg.TARGET_LV > 0) and math.min(math.floor(cfg.TARGET_LV), unlockedLv) or unlockedLv
    if maxTargetLv < 1 then maxTargetLv = 1 end

    local baseSugTbl = {
        [1] = 350,   [2] = 800,    [3] = 1500,   [4] = 2500,   [5] = 4000,
        [6] = 6000,  [7] = 8500,   [8] = 12000,  [9] = 16500,  [10] = 22000,
        [11] = 29000,[12] = 37500, [13] = 48000, [14] = 60000, [15] = 75000,
        [16] = 92000,[17] = 112000,[18] = 135000,[19] = 162000,[20] = 195000,
    }
    local availStr = canUseChain and math.max(cityStrength * 0.2, chainTroop.strength) or cityStrength
    if canDispatchNew and mainHero then
        local capLimit = HeroHandler.GetHeroLeadershipWithVice and tonumber((HeroHandler:GetHeroLeadershipWithVice(mainHero.id, viceHero and viceHero.id or nil, false, true))) or mainHero.cap
        -- Cap effective strength if commander capacity is small
        if capLimit and capLimit > 0 and cityUnitsCnt > capLimit then
            availStr = availStr * math.min(1.0, (capLimit * 1.35) / cityUnitsCnt)
        end
    end

    local affordableLv = 1
    for lv = maxTargetLv, 1, -1 do
        local baseNeed = baseSugTbl[lv] or (200000 + (lv - 20) * 35000)
        if availStr >= (baseNeed * 0.80) then
            affordableLv = lv
            break
        end
    end

    local stepAge = nowMs - (tonumber(self._barbStepStartMs) or 0)
    if (not self._barbSteppingActive) or stepAge > 18000 then
        self._barbCurLv = affordableLv
        self._barbStepStartMs = nowMs
    end
    local curLv = math.floor(tonumber(self._barbCurLv) or affordableLv)
    if curLv < 1 then curLv = 1 end
    if curLv > affordableLv then curLv = affordableLv end
    self._barbCurLv = curLv

    local barbSearchType = (RssSearchData and RssSearchData.Type and RssSearchData.Type.Barbarian) or 5
    self._barbChainTroop   = canUseChain and chainTroop or nil
    self.autoBarbHeroId    = mainHero and mainHero.id or nil
    self.autoBarbViceId    = viceHero and viceHero.id or nil
    self._barbBusyChars    = busyCharIds
    self.isAutoBarbSearch  = true
    self:Search(barbSearchType, curLv)
end
""", '@RSH_AutoBarbTick.lua')
    p_barb_tick['src'] = rss_src

    p_barb_handle = compile_lua_proto(r"""
return function(self, rssType, level, key)
    if not self then return end
    self.isAutoBarbSearch = false

    local nowMs = (GameTimer and GameTimer.ServerTime and tonumber((GameTimer:ServerTime()))) or 0
    local lvNum = math.max(1, math.floor(tonumber(level) or 1))
    local cfg   = type(self._barbCfg) == "table" and self._barbCfg or {
        SAFETY_PCT = 125,
        STAY_AFTER = 1,
        MAX_KM     = 40,
    }

    local points = nil
    if RssSearchData and type(RssSearchData.LocalData) == "table" and key ~= nil then
        local entry = RssSearchData.LocalData[key]
        if type(entry) == "table" and type(entry.Points) == "table" then
            points = entry.Points
        end
    end

    local bestPt = nil
    if points and #points > 0 and self.SelectBestAutoBarbPoint then
        bestPt = self:SelectBestAutoBarbPoint(points)
    end

    if not bestPt then
        if lvNum > 1 then
            self._barbCurLv = lvNum - 1
            self._barbSteppingActive = true
            self.autoBarbWaitMs = 1000
        else
            self._barbCurLv = 0
            self._barbSteppingActive = false
            self.autoBarbWaitMs = 5500
        end
        return
    end

    self._barbSteppingActive = false
    self._barbCurLv = 0

    -- 1. Resolve exact Barbarian NPC config (Strongth_P1, Strongth_P2, CostAP)
    local npcCfg = nil
    if WorldMapHandler and WorldMapHandler.GetChar and WorldMapHandler.GetNpcConfig then
        local tObj = WorldMapHandler:GetChar(bestPt.CharId)
        if type(tObj) == "table" and type(tObj.npcInfo) == "table" and tObj.npcInfo.npcType then
            npcCfg = WorldMapHandler:GetNpcConfig(tObj.npcInfo.npcType)
        end
    end
    if type(npcCfg) ~= "table" and GameDataFind and GameDatas and GameDatas.barbarian_Barbarian then
        local found = GameDataFind(GameDatas.barbarian_Barbarian, "Level", lvNum)
        if type(found) == "table" and tonumber(found.Strongth_P1) then
            npcCfg = found
        end
    end

    local baseSugTbl = {
        [1] = 350,   [2] = 800,    [3] = 1500,   [4] = 2500,   [5] = 4000,
        [6] = 6000,  [7] = 8500,   [8] = 12000,  [9] = 16500,  [10] = 22000,
        [11] = 29000,[12] = 37500, [13] = 48000, [14] = 60000, [15] = 75000,
        [16] = 92000,[17] = 112000,[18] = 135000,[19] = 162000,[20] = 195000,
    }
    local tierW = { [1] = 1.0, [2] = 2.0, [3] = 3.2, [4] = 4.8, [5] = 10.0 }
    local sugUnits = (type(npcCfg) == "table" and tonumber(npcCfg.Strongth_P1)) or 0
    local sugTier  = (type(npcCfg) == "table" and tonumber(npcCfg.Strongth_P2)) or 1
    if sugTier < 1 then sugTier = 1 elseif sugTier > 5 then sugTier = 5 end
    local costAp   = (type(npcCfg) == "table" and tonumber(npcCfg.CostAP)) or 50

    local baseT1Strength = (sugUnits > 0) and (sugUnits * (tierW[sugTier] or 1.0)) or (baseSugTbl[lvNum] or (200000 + (lvNum - 20) * 35000))
    local safetyMult = math.max(1.05, math.min(2.50, (tonumber(cfg.SAFETY_PCT) or 125) / 100.0))
    local reqStrength = baseT1Strength * safetyMult

    local curAP = (PveHandler and PveHandler.ClientCalcAP and tonumber((PveHandler:ClientCalcAP())))
        or (PveHandler and PveHandler.GetAP and tonumber((PveHandler:GetAP())))
        or 0

    local px = tonumber(bestPt.X) or 0
    local py = tonumber(bestPt.Y) or 0
    local lKm = tostring(self.autoBarbLastKm or 0)
    local stayFlag = (tonumber(cfg.STAY_AFTER) ~= 0)

    -- 2A. Chain-Attack using already-stationed field Barbarian march (-AP cost & 0 travel-out delay)
    local chain = self._barbChainTroop
    self._barbChainTroop = nil
    if type(chain) == "table" and chain.troopId and chain.heroId and WorldMgr and WorldMgr.MoveReq then
        if curAP >= math.max(30, costAp - 12) and chain.strength >= (baseT1Strength * 0.70) then
            if WorldMapHandler and WorldMapHandler.SetStayAfterBattle then
                WorldMapHandler:SetStayAfterBattle(stayFlag)
            end
            local sx, sy = px, py
            if KingdomGroupMgr and KingdomGroupMgr.LocalToServerPos then
                local r1, r2 = KingdomGroupMgr:LocalToServerPos(px, py)
                if tonumber(r1) and tonumber(r2) then sx, sy = tonumber(r1), tonumber(r2) end
            end
            if type(self._barbMarchByHero) ~= "table" then self._barbMarchByHero = {} end
            if type(self._barbMarchByTroop) ~= "table" then self._barbMarchByTroop = {} end
            local newRec = {
                heroId  = chain.heroId,
                charId  = bestPt.CharId,
                lv      = lvNum,
                initCnt = chain.initCnt,
                initStr = chain.strength,
                ts      = nowMs,
            }
            if chain.heroId and chain.heroId ~= 0 then
                self._barbMarchByHero[chain.heroId] = newRec
            end
            self._barbMarchByTroop[chain.troopId] = newRec
            self._barbDispatchCnt = (tonumber(self._barbDispatchCnt) or 0) + 1
            WorldMgr:MoveReq(chain.troopId, { x = 0, y = 0 }, { x = sx, y = sy }, bestPt.CharId, true)
            if GameServerLog then
                GameServerLog(
                    "AutoFogBarb",
                    "CHAIN|" .. tostring(lvNum),
                    tostring(chain.heroId) .. "|" .. tostring(math.floor(chain.unitCnt)) .. "|" .. tostring(math.floor(chain.initCnt)),
                    tostring(math.floor(px)) .. "," .. tostring(math.floor(py)) .. "|" .. lKm .. "|" .. tostring(math.floor(curAP))
                )
            end
            self.autoBarbWaitMs = 2800
            return
        end
    end

    -- 2B. Dispatch New March from City with JUST ENOUGH TROOPS ("dieu linh vua du")
    if curAP < math.max(40, costAp - 10) then
        return
    end
    local heroId = self.autoBarbHeroId
    local viceId = self.autoBarbViceId
    if not heroId then return end
    if HeroHandler and HeroHandler.IsHeroInHome and HeroHandler:IsHeroInHome(heroId) ~= true then
        return
    end
    if viceId and HeroHandler and HeroHandler.IsHeroInHome and HeroHandler:IsHeroInHome(viceId) ~= true then
        viceId = nil
    end

    local rawHeroCap = HeroHandler and HeroHandler.GetHeroLeadershipWithVice and HeroHandler:GetHeroLeadershipWithVice(heroId, viceId, false, true) or nil
    local heroCap = tonumber(rawHeroCap) or 10000
    if heroCap <= 0 then heroCap = 10000 end

    local rawUnits = TrainingHandler and TrainingHandler.GetAllUnit and TrainingHandler:GetAllUnit()
    if type(rawUnits) ~= "table" or #rawUnits == 0 then
        return
    end

    local uCands = {}
    local totalIdle = 0
    local maxAvailTierW = 1.0
    local siegeBld = const_pb and const_pb.SiegeWorkshop or nil
    for i = 1, #rawUnits do
        local u = rawUnits[i]
        if type(u) == "table" and u.unitId then
            local uc = math.floor(tonumber(u.unitCount) or 0)
            if uc > 0 then
                totalIdle = totalIdle + uc
                local uData = TrainingHandler.GetUnitData and TrainingHandler:GetUnitData(u.unitId) or nil
                local isSiege = false
                local tier = 1
                if type(uData) == "table" then
                    isSiege = ((siegeBld ~= nil and uData.BuildingType == siegeBld) or (tonumber(uData.Type) == 4))
                    tier = tonumber(uData.Tier) or 1
                end
                local tw = tierW[tier] or 1.0
                if (not isSiege) and tw > maxAvailTierW then maxAvailTierW = tw end
                uCands[#uCands + 1] = {
                    unitId    = u.unitId,
                    unitCount = uc,
                    isSiege   = isSiege,
                    tier      = tier,
                    weight    = tw * (isSiege and 0.55 or 1.0),
                }
            end
        end
    end
    if totalIdle <= 0 or #uCands == 0 then
        return
    end

    -- Prefer Combat Troops (Infantry/Cavalry/Archer, non-Siege) & Higher Tier first so Siege stays free for AutoFarm!
    if #uCands > 1 then
        table.sort(uCands, function(a, b)
            if a.isSiege ~= b.isSiege then return not a.isSiege end
            if a.tier ~= b.tier then return a.tier > b.tier end
            return (tonumber(a.unitCount) or 0) > (tonumber(b.unitCount) or 0)
        end)
    end

    -- Calculate exact "just enough" unit count:
    -- Add extra +20% cushion ifStayAfter chain-hunting is active so the squad can kill 2-3 barbarians before returning!
    local chainCushion = stayFlag and 1.20 or 1.00
    local targetStrength = reqStrength * chainCushion
    local minSquadFloor = math.min(heroCap, math.max((lvNum == 1 and 200 or 350), math.ceil((baseT1Strength * 0.90) / maxAvailTierW)))

    local sendUnits = {}
    local totalSelected = 0
    local accStrength = 0
    for i = 1, #uCands do
        local remCap = heroCap - totalSelected
        if remCap <= 0 then break end
        if accStrength >= targetStrength and totalSelected >= minSquadFloor then
            break
        end
        local uc = uCands[i]
        local needByStr = 0
        if accStrength < targetStrength then
            needByStr = math.ceil((targetStrength - accStrength) / math.max(0.5, uc.weight))
        end
        local needByFloor = 0
        if totalSelected < minSquadFloor then
            needByFloor = minSquadFloor - totalSelected
        end
        local wantTake = math.max(needByStr, needByFloor)
        local take = math.min(uc.unitCount, math.min(remCap, wantTake))
        if take > 0 then
            sendUnits[#sendUnits + 1] = { unitId = uc.unitId, unitCount = take }
            totalSelected = totalSelected + take
            accStrength = accStrength + (take * uc.weight)
        end
    end

    -- Safety check: if we couldn't even reach 70% of base barbarian strength (for lv >= 2), step down level instead of losing!
    if lvNum > 1 and accStrength < (baseT1Strength * 0.70) then
        self._barbCurLv = lvNum - 1
        self._barbSteppingActive = true
        self.autoBarbWaitMs = 1000
        return
    end
    if totalSelected <= 0 or not WorldMgr or not WorldMgr.DispatchTroopReq then
        return
    end

    if type(self._barbMarchByHero) ~= "table" then self._barbMarchByHero = {} end
    self._barbMarchByHero[heroId] = {
        heroId  = heroId,
        charId  = bestPt.CharId,
        lv      = lvNum,
        initCnt = totalSelected,
        initStr = accStrength,
        ts      = nowMs,
    }
    self._barbPendingHeroId = heroId
    self._barbPendingCharId = bestPt.CharId
    self._barbPendingTs     = nowMs

    if WorldMapHandler and WorldMapHandler.SetStayAfterBattle then
        WorldMapHandler:SetStayAfterBattle(stayFlag)
    end
    local troopTag = nil
    if UIDataWorldMapMgr and UIDataWorldMapMgr.GetCurCreateTroopTag then
        local okTag, tVal = pcall(UIDataWorldMapMgr.GetCurCreateTroopTag, UIDataWorldMapMgr)
        if okTag and type(tVal) == "string" and tVal ~= "" then
            troopTag = tVal
        end
    end
    local heroTbl = viceId and { [1] = heroId, [2] = viceId } or { [1] = heroId }
    local dstPos = { x = px, y = py }
    WorldMgr:DispatchTroopReq(heroTbl, sendUnits, troopTag, dstPos, bestPt.CharId, true)

    if GameServerLog then
        local heroTag = viceId and (tostring(heroId) .. "+" .. tostring(viceId)) or tostring(heroId)
        GameServerLog(
            "AutoFogBarb",
            "DISPATCH|" .. tostring(lvNum),
            heroTag .. "|" .. tostring(math.floor(totalSelected)) .. "|" .. tostring(math.floor(totalIdle)),
            tostring(math.floor(px)) .. "," .. tostring(math.floor(py)) .. "|" .. lKm .. "|" .. tostring(math.floor(curAP))
        )
    end
    self.autoBarbWaitMs = 2400
end
""", '@RSH_HandleAutoBarbSearchResult.lua')
    p_barb_handle['src'] = rss_src

    p_barb_select = compile_lua_proto(r"""
return function(self, points)
    if type(points) ~= "table" or #points == 0 then
        return nil
    end

    local cfg = type(self._barbCfg) == "table" and self._barbCfg or nil
    local maxDistKm = (cfg and tonumber(cfg.MAX_KM)) or 40

    local cx, cy = nil, nil
    if WorldMapHandler and WorldMapHandler.GetMyCityId and WorldMapHandler.GetChar then
        local cid = WorldMapHandler:GetMyCityId()
        local cObj = cid and WorldMapHandler:GetChar(cid)
        local cPos = type(cObj) == "table" and cObj.pos or nil
        if type(cPos) == "table" then
            cx = tonumber(cPos.x)
            cy = tonumber(cPos.y)
        end
    end
    if (not cx or not cy) and CityBuildHandler then
        local mp = (CityBuildHandler.GetMyCityPos and CityBuildHandler:GetMyCityPos()) or nil
        if type(mp) == "table" then
            cx = tonumber(mp.x)
            cy = tonumber(mp.y)
        end
    end

    local nowMs   = (GameTimer and GameTimer.ServerTime and tonumber((GameTimer:ServerTime()))) or 0
    local myPid   = (UserHandler and UserHandler.GetPlayerId and tonumber((UserHandler:GetPlayerId()))) or 0
    local busyMap = type(self._barbBusyChars) == "table" and self._barbBusyChars or {}
    local badMap  = type(self._barbBadNodes) == "table" and self._barbBadNodes or {}

    for i = 1, #points do
        local pt = points[i]
        local px = type(pt) == "table" and tonumber(pt.X) or nil
        local py = type(pt) == "table" and tonumber(pt.Y) or nil
        local cidStr = (type(pt) == "table" and pt.CharId ~= nil) and tostring(pt.CharId) or nil
        if px and py and cidStr then
            local pass = true
            local dispKm = 0

            if busyMap[cidStr] or ((tonumber(badMap[cidStr]) or 0) > nowMs) then
                pass = false
            end

            if pass and cx and cy then
                local dx = px - cx
                local dy = py - cy
                local rawKm = math.sqrt(dx * dx + dy * dy) / 10.0
                dispKm = math.ceil(rawKm)
                if maxDistKm > 0 and rawKm > maxDistKm then
                    pass = false
                end
            end

            if pass and WorldMapHandler and WorldMapHandler.GetChar then
                local bObj = WorldMapHandler:GetChar(pt.CharId)
                if type(bObj) == "table" then
                    if type(bObj.npcInfo) == "table" then
                        local evo = bObj.npcInfo.BarEvo
                        if type(evo) == "table" and (tonumber(evo.OwnerId) or 0) > 0 and tonumber(evo.OwnerId) ~= myPid then
                            pass = false
                        end
                    end
                    if bObj.cur_hp ~= nil and (tonumber(bObj.cur_hp) or 1) <= 0 then
                        pass = false
                    end
                end
            end

            if pass then
                self.autoBarbLastKm = dispKm
                return pt
            end
        end
    end

    return nil
end
""", '@RSH_SelectBestAutoBarbPoint.lua')
    p_barb_select['src'] = rss_src

    p_rss_collect_contested = compile_lua_proto(r"""
return function(self)
    local targetCids = {}
    local destPoints = {}
    local seenObjs = {}

    local zeroBuiltCidStr = nil
    if WorldMapHandler and WorldMapHandler.BuildCharId then
        local okZ, zVal = pcall(WorldMapHandler.BuildCharId, WorldMapHandler, 0)
        if okZ and zVal ~= nil then
            zeroBuiltCidStr = tostring(zVal)
        end
    end

    local function isNonZeroCid(v)
        if v == nil then return false end
        local s = tostring(v)
        if s == "" or s == "0" or s == "0.0" or s == "0_0" then return false end
        if zeroBuiltCidStr ~= nil and s == zeroBuiltCidStr then return false end
        if string.match(s, "^0+%.?0*[|_]") then return false end
        local n = tonumber(v)
        if n ~= nil and n == 0 then return false end
        return true
    end

    local function markCid(v)
        if isNonZeroCid(v) then
            targetCids[tostring(v)] = true
            local numV = tonumber(v)
            if numV ~= nil and WorldMapHandler and WorldMapHandler.BuildCharId then
                local okB, bCid = pcall(WorldMapHandler.BuildCharId, WorldMapHandler, numV)
                if okB and isNonZeroCid(bCid) then
                    targetCids[tostring(bCid)] = true
                end
            end
        end
    end

    local rssTypeConst = (message_pb and message_pb.Rss) or (const_pb and const_pb.Rss) or nil
    local cityTypeConst = (message_pb and message_pb.City) or (const_pb and const_pb.City) or nil
    local sqTypeConst = (message_pb and message_pb.Square) or (const_pb and const_pb.Square) or nil
    local idleState = (WorldMapHandler and type(WorldMapHandler.MoveState) == "table" and WorldMapHandler.MoveState.Idle) or nil
    local moveStateConst = (WorldMapHandler and type(WorldMapHandler.MoveState) == "table" and WorldMapHandler.MoveState.Move) or nil

    local function extractXY(pt)
        local tp = type(pt)
        if tp == "table" then
            return tonumber(pt.x or pt.X or pt[1]), tonumber(pt.y or pt.Y or pt[2])
        elseif tp == "userdata" then
            local ok1, wx1, wy1 = pcall(function() return pt.x, pt.y end)
            if ok1 and tonumber(wx1) and tonumber(wy1) then
                return tonumber(wx1), tonumber(wy1)
            end
            local ok2, wx2, wy2 = pcall(function() return pt.X, pt.Y end)
            if ok2 and tonumber(wx2) and tonumber(wy2) then
                return tonumber(wx2), tonumber(wy2)
            end
        end
        return nil, nil
    end

    local function addDestPos(pt, rSqVal)
        local wx, wy = extractXY(pt)
        if wx and wy and (wx ~= 0 or wy ~= 0) then
            local effRSq = rSqVal or 64
            if (wx > 1200 or wy > 1200) and effRSq < 1024 then
                effRSq = 1024
            end
            destPoints[#destPoints + 1] = { x = wx, y = wy, rSq = effRSq }
            if KingdomGroupMgr then
                if KingdomGroupMgr.ServerToLocalPos then
                    local okL, lx, ly = pcall(KingdomGroupMgr.ServerToLocalPos, KingdomGroupMgr, wx, wy)
                    lx = okL and tonumber(lx) or nil
                    ly = okL and tonumber(ly) or nil
                    if lx and ly and (lx ~= wx or ly ~= wy) then
                        local lRSq = rSqVal or 64
                        if (lx > 1200 or ly > 1200) and lRSq < 1024 then lRSq = 1024 end
                        destPoints[#destPoints + 1] = { x = lx, y = ly, rSq = lRSq }
                    end
                end
                if KingdomGroupMgr.ServerToLocalPosByServerId and UserHandler and UserHandler.GetServerId then
                    local okSid, sid = pcall(UserHandler.GetServerId, UserHandler)
                    if okSid and sid ~= nil then
                        local okL2, lx2, ly2 = pcall(KingdomGroupMgr.ServerToLocalPosByServerId, KingdomGroupMgr, wx, wy, sid)
                        lx2 = okL2 and tonumber(lx2) or nil
                        ly2 = okL2 and tonumber(ly2) or nil
                        if lx2 and ly2 and (lx2 ~= wx or ly2 ~= wy) then
                            local l2RSq = rSqVal or 64
                            if (lx2 > 1200 or ly2 > 1200) and l2RSq < 1024 then l2RSq = 1024 end
                            destPoints[#destPoints + 1] = { x = lx2, y = ly2, rSq = l2RSq }
                        end
                    end
                end
            end
        end
    end

    -- 0. Include our own in-flight / recently-claimed farm dispatches (prevents self-collision before GetMyTroops updates)
    local nowMs = (GameTimer and GameTimer.ServerTime and tonumber((GameTimer:ServerTime()))) or 0
    if self then
        if self._lastPendingCharId ~= nil and (nowMs <= 0 or (nowMs - (tonumber(self._lastPendingTs) or 0)) < 20000) then
            markCid(self._lastPendingCharId)
        end
        if type(self._farmMarchByHero) == "table" then
            for _, rec in pairs(self._farmMarchByHero) do
                if type(rec) == "table" then
                    markCid(rec.charId)
                    if rec.x and rec.y and (tonumber(rec.x) ~= 0 or tonumber(rec.y) ~= 0) then
                        destPoints[#destPoints + 1] = { x = tonumber(rec.x), y = tonumber(rec.y), rSq = 36 }
                    end
                end
            end
        end
        if type(self._farmClaimedNodes) == "table" then
            for ck, cv in pairs(self._farmClaimedNodes) do
                local expMs = (type(cv) == "table" and tonumber(cv.expMs)) or tonumber(cv) or 0
                if expMs > nowMs then
                    markCid(ck)
                    if type(cv) == "table" and cv.x and cv.y and (tonumber(cv.x) ~= 0 or tonumber(cv.y) ~= 0) then
                        destPoints[#destPoints + 1] = { x = tonumber(cv.x), y = tonumber(cv.y), rSq = 36 }
                    end
                end
            end
        end
    end

    -- Cross-box shared node claims: read BOTH host-aggregated autofarm_peer_claims.txt (always readable
    -- inside this box's own OpenFilePath save\ folder) AND direct sibling autofarm_claims.txt via ACCOUNTS_DIR
    if eng and eng.GetCachePath and io and io.open then
        local rawCDir = eng.GetCachePath()
        if type(rawCDir) == "string" and rawCDir ~= "" then
            local normCDir = rawCDir
            local lastC = string.sub(normCDir, -1)
            if lastC ~= "/" and lastC ~= "\\" then normCDir = normCDir .. "/" end
            local mySid = (UserHandler and UserHandler.GetServerId and tonumber((UserHandler:GetServerId()))) or 0
            local nowSec = (os and os.time and tonumber((os.time()))) or 0

            local function readClaimsFile(fPath)
                local fPeer = io.open(fPath, "r")
                if not fPeer then return end
                for pline in fPeer:lines() do
                    local sidS, cidS, xS, yS, expS = string.match(pline, "^([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)$")
                    if cidS and cidS ~= "" then
                        local pSid = tonumber(sidS) or 0
                        local pExp = tonumber(expS) or 0
                        if (nowSec <= 0 or pExp > nowSec) and (mySid <= 0 or pSid <= 0 or pSid == mySid) then
                            markCid(cidS)
                            local ppx = tonumber(xS)
                            local ppy = tonumber(yS)
                            if ppx and ppy and (ppx ~= 0 or ppy ~= 0) then
                                local peerRSq = (ppx > 1200 or ppy > 1200) and 1024 or 36
                                destPoints[#destPoints + 1] = { x = ppx, y = ppy, rSq = peerRSq }
                            end
                        end
                    end
                end
                fPeer:close()
            end

            -- 1. Host-aggregated peer claims inside this box's own save\ folder
            readClaimsFile(normCDir .. "autofarm_peer_claims.txt")

            -- 2. Direct sibling box claims (0ms latency when Sandboxie allows host reads)
            local peerListStr = nil
            local myBoxName = nil
            local cfgAccDir = nil
            local fCfg = io.open(normCDir .. "autofarm_cfg.txt", "r")
            if fCfg then
                for line in fCfg:lines() do
                    local k, v = string.match(line, "^%s*([%w_]+)%s*=%s*(.-)%s*$")
                    if k == "PEER_BOXES" then peerListStr = v
                    elseif k == "MY_BOX" then myBoxName = v
                    elseif k == "ACCOUNTS_DIR" then cfgAccDir = v
                    end
                end
                fCfg:close()
            end
            if type(peerListStr) == "string" and peerListStr ~= "" then
                local accountsDir = nil
                if type(cfgAccDir) == "string" and cfgAccDir ~= "" then
                    accountsDir = string.gsub(cfgAccDir, "\\", "/")
                    if string.sub(accountsDir, -1) ~= "/" then accountsDir = accountsDir .. "/" end
                else
                    local fwdDir = string.gsub(normCDir, "\\", "/")
                    accountsDir = string.match(fwdDir, "^(.+/)[^/]+/[sS][aA][vV][eE]/$")
                end
                if accountsDir then
                    for peer in string.gmatch(peerListStr, "[^,%s]+") do
                        if peer ~= myBoxName then
                            readClaimsFile(accountsDir .. peer .. "/save/autofarm_claims.txt")
                        end
                    end
                end
            end
        end
    end

    local function scanChar(ch)
        if type(ch) ~= "table" or seenObjs[ch] then return end
        seenObjs[ch] = true
        if ch.isFakeTroop == true then return end
        -- Skip resource nodes and cities themselves
        if ch.rss ~= nil or (rssTypeConst ~= nil and ch.charType == rssTypeConst) then return end
        if ch.city ~= nil or (cityTypeConst ~= nil and ch.charType == cityTypeConst) then return end

        -- 1. Explicit target CharIds & target positions on any visible troop/march (enemy, neutral, ally, or self)
        if type(ch.moveTarget) == "table" then
            markCid(ch.moveTarget.charId)
            markCid(ch.moveTarget.CharId)
            addDestPos(ch.moveTarget.pos or ch.moveTarget.Pos, 64)
        end
        if type(ch.target) == "table" then
            markCid(ch.target.charId)
            markCid(ch.target.CharId)
            addDestPos(ch.target.pos or ch.target.Pos, 64)
        end
        if type(ch.carrier) == "table" then
            markCid(ch.carrier.charId)
            markCid(ch.carrier.CharId)
        end
        markCid(ch.targetId)
        markCid(ch.TargetId)
        addDestPos(ch.targetPos or ch.TargetPos or ch.dstPos or ch.DstPos, 64)

        -- 2. Path destination of moving/pathed troops (supports both {X, Y} array and {x=X, y=Y} table)
        local ms = ch.moveState
        local isMoving = ((tonumber(ch.moveId) or 0) > 0)
            or (moveStateConst ~= nil and ms ~= nil and ms == moveStateConst)
            or (idleState ~= nil and ms ~= nil and ms ~= idleState)
            or (ms == 1)
            or ((tonumber(ch.speed) or 0) > 0)

        if type(ch.path) == "table" and #ch.path > 0 and (isMoving or #ch.path >= 2) then
            addDestPos(ch.path[#ch.path], 64)
        elseif ch.id ~= nil and WorldMapHandler and WorldMapHandler.GetCharPath then
            local okCp, cp = pcall(WorldMapHandler.GetCharPath, WorldMapHandler, ch.id)
            if okCp and type(cp) == "table" and #cp > 0 and (isMoving or #cp >= 2) then
                addDestPos(cp[#cp], 64)
            end
        end
        if ch.troop ~= nil or ch.isFighting == true or (sqTypeConst ~= nil and ch.charType == sqTypeConst) then
            -- Any visible troop (stationary, fighting, or arriving) right on top of a resource node (includes KvK ServerToLocalPos)
            addDestPos(ch.pos, 25)
        end
    end

    if WorldMapHandler and WorldMapHandler.GetAllChar then
        local okC, allChars = pcall(WorldMapHandler.GetAllChar, WorldMapHandler)
        if okC and type(allChars) == "table" then
            for _, ch in pairs(allChars) do
                scanChar(ch)
            end
        end
    elseif WorldMapData and type(WorldMapData.chars) == "table" then
        for _, ch in pairs(WorldMapData.chars) do
            scanChar(ch)
        end
    end

    if WorldMapHandler and WorldMapHandler.GetAllTroopIdList and WorldMapHandler.GetChar then
        local okT, tIds = pcall(WorldMapHandler.GetAllTroopIdList, WorldMapHandler)
        if okT and type(tIds) == "table" then
            for _, tid in pairs(tIds) do
                local ch = WorldMapHandler:GetChar(tid)
                if type(ch) == "table" then
                    scanChar(ch)
                end
            end
        end
    end

    if WorldMapHandler and WorldMapHandler.GetMyTroops then
        local okM, myTroops = pcall(WorldMapHandler.GetMyTroops, WorldMapHandler)
        if okM and type(myTroops) == "table" then
            for _, ch in pairs(myTroops) do
                scanChar(ch)
            end
        end
    end

    return targetCids, destPoints
end
""", '@RSH_CollectContestedFarmTargets.lua')
    p_rss_collect_contested['src'] = rss_src

    p_rss_is_contested = compile_lua_proto(r"""
return function(self, charId, px, py, nodeObj, contestedCids, destPoints)
    local cidStr = (charId ~= nil) and tostring(charId) or ""
    if nodeObj == nil and charId ~= nil and WorldMapHandler and WorldMapHandler.GetChar then
        nodeObj = WorldMapHandler:GetChar(charId)
    end

    -- 1. Check direct occupancy on nodeObj and nodeObj.rss (real RoK _BuildRss fields + legacy mock fields)
    if type(nodeObj) == "table" then
        if (tonumber(nodeObj.playerId) or tonumber(nodeObj.PlayerId) or 0) > 0 then
            return true, "node_player"
        end
        if nodeObj.isFighting == true or nodeObj.IsFighting == true then
            return true, "node_fighting"
        end
        if (tonumber(nodeObj.troopCount) or 0) > 0 then
            return true, "node_troop_count"
        end
        if type(nodeObj.troop) == "table" and next(nodeObj.troop) ~= nil then
            return true, "node_troop"
        end
        if type(nodeObj.troops) == "table" and next(nodeObj.troops) ~= nil then
            return true, "node_troops"
        end
        if nodeObj.sightType ~= nil and AsBattleFieldData and type(AsBattleFieldData.SightType) == "table"
            and nodeObj.sightType == AsBattleFieldData.SightType.OccupiedRss then
            return true, "simple_occupied"
        end
        local r = nodeObj.rss
        if type(r) == "table" then
            if (tonumber(r.playerId) or tonumber(r.PlayerId) or 0) > 0 then
                return true, "rss_player"
            end
            if (type(r.player_name) == "string" and r.player_name ~= "")
                or (type(r.Name) == "string" and r.Name ~= "") then
                return true, "rss_player_name"
            end
            if (tonumber(r.troopId) or 0) > 0 then
                return true, "rss_troop_id"
            end
            if type(r.rss_troops) == "table" and next(r.rss_troops) ~= nil then
                return true, "rss_troops"
            end
            if type(r.Troops) == "table" and next(r.Troops) ~= nil then
                return true, "rss_Troops"
            end
            if type(r.troop) == "table" and next(r.troop) ~= nil then
                return true, "rss_troop"
            end
            if r.isFighting == true or r.IsFighting == true then
                return true, "rss_fighting"
            end
            if (tonumber(r.speed) or tonumber(r.Speed) or 0) > 0 then
                return true, "rss_speed"
            end
            if (tonumber(r.end_time) or tonumber(r.EndTime) or 0) > 0 then
                return true, "rss_end_time"
            end
            if r.captain ~= nil then
                return true, "rss_captain"
            end
        end
    end

    -- 2. Check incoming troops/marches (enemy, neutral, ally, or self) targeting this node or marching to its coords
    if contestedCids == nil and self and self.CollectContestedFarmTargets then
        contestedCids, destPoints = self:CollectContestedFarmTargets()
    end
    if cidStr ~= "" and type(contestedCids) == "table" and contestedCids[cidStr] then
        return true, "incoming_target"
    end
    local nx = tonumber(px)
    local ny = tonumber(py)
    if (not nx or not ny) and type(nodeObj) == "table" and nodeObj.pos ~= nil then
        local tpPos = type(nodeObj.pos)
        if tpPos == "table" then
            nx = tonumber(nodeObj.pos.x or nodeObj.pos.X)
            ny = tonumber(nodeObj.pos.y or nodeObj.pos.Y)
        elseif tpPos == "userdata" then
            local okP, pxu, pyu = pcall(function() return nodeObj.pos.x, nodeObj.pos.y end)
            if okP then nx = tonumber(pxu); ny = tonumber(pyu) end
        end
    end
    if nx and ny and type(destPoints) == "table" then
        for i = 1, #destPoints do
            local dp = destPoints[i]
            local ddx = dp.x - nx
            local ddy = dp.y - ny
            if (ddx * ddx + ddy * ddy) <= (dp.rSq or 25) then
                return true, "incoming_march_pos"
            end
        end
    end

    return false, nil
end
""", '@RSH_IsFarmNodeContested.lua')
    p_rss_is_contested['src'] = rss_src

    p_rss_calc_units = compile_lua_proto(r"""
return function(self, heroId, heroCap, openSlots, rssType, rIdx, lvNum, nodeRem, nodeObj, isAllianceMine)
    local rawUnits = TrainingHandler and TrainingHandler.GetAllUnit and TrainingHandler:GetAllUnit()
    if type(rawUnits) ~= "table" or #rawUnits == 0 then
        return nil, 0, 0
    end

    local function isObj(v)
        local tv = type(v)
        return tv == "table" or tv == "userdata"
    end
    local function readField(obj, key)
        if not isObj(obj) then return nil end
        if type(obj) == "table" then return obj[key] end
        local ok, val = pcall(function() return obj[key] end)
        return ok and val or nil
    end

    -- 1. Resolve resource load ratio & remaining amount (matches real RoK UIObjectSendTroopsMain)
    local curSchema = (WorldMapHandler and WorldMapHandler.GetCurSchema and WorldMapHandler:GetCurSchema()) or 0
    local gCfg = nil
    if WorldMapHandler and WorldMapHandler.GetGatherTileConfig then
        local okG, cfgVal = pcall(WorldMapHandler.GetGatherTileConfig, WorldMapHandler, rssType, lvNum or 1, curSchema)
        if okG and isObj(cfgVal) then
            gCfg = cfgVal
        end
    end
    local loadRatio = nil
    if type(nodeObj) == "table" and type(nodeObj.rss) == "table" and tonumber(nodeObj.rss.loadRatio) and tonumber(nodeObj.rss.loadRatio) > 0 then
        loadRatio = tonumber(nodeObj.rss.loadRatio)
    end
    if (not loadRatio or loadRatio <= 0) and WorldMapHandler and WorldMapHandler.GetRssLoadRatio then
        local okR, rVal = pcall(WorldMapHandler.GetRssLoadRatio, WorldMapHandler, rssType, lvNum or 1, curSchema)
        if okR and tonumber(rVal) and tonumber(rVal) > 0 then
            loadRatio = tonumber(rVal)
        end
    end
    if (not loadRatio or loadRatio <= 0) and gCfg then
        local cfgLr = tonumber(readField(gCfg, "LoadRaito")) or tonumber(readField(gCfg, "LoadRatio"))
        if cfgLr and cfgLr > 0 then
            loadRatio = cfgLr
        end
    end
    if not loadRatio or loadRatio <= 0 then
        local defRatios = { [1] = 1.0, [2] = 1.0, [3] = 1.4, [4] = 2.0 }
        loadRatio = defRatios[rIdx] or 1.0
    end

    local effRem = tonumber(nodeRem) or 0
    if effRem <= 0 and type(nodeObj) == "table" then
        if type(nodeObj.RssInfo) == "table" and tonumber(nodeObj.RssInfo.Remain) and tonumber(nodeObj.RssInfo.Remain) > 0 then
            effRem = tonumber(nodeObj.RssInfo.Remain)
        elseif type(nodeObj.rss) == "table" then
            effRem = tonumber(nodeObj.rss.remain) or tonumber(nodeObj.rss.max) or 0
        end
    end
    if effRem <= 0 and gCfg then
        effRem = tonumber(readField(gCfg, "Max"))
            or tonumber(readField(gCfg, "ResCount"))
            or tonumber(readField(gCfg, "Amount"))
            or tonumber(readField(gCfg, "Capacity"))
            or 0
    end
    if effRem <= 0 and lvNum then
        local lvI = math.max(1, math.min(6, math.floor(tonumber(lvNum) or 1)))
        local defMax = {
            [1] = { 42000, 84000, 168000, 315000, 630000, 1260000 },
            [2] = { 42000, 84000, 168000, 315000, 630000, 1260000 },
            [3] = { 31500, 63000, 126000, 236250, 472500, 945000 },
            [4] = { 20000, 40000, 80000,  150000, 300000, 600000 },
        }
        local row = defMax[rIdx] or defMax[1]
        effRem = row[lvI] or 0
    end

    -- 2. Compute real RoK Troop Load Buff (BuffHandler "Troops_Load" + HeroHandler buff 8000)
    local loadBuff = 0
    if BuffHandler and BuffHandler.GetBuffValueByKey then
        local okB, bVal = pcall(BuffHandler.GetBuffValueByKey, BuffHandler, "Troops_Load")
        if okB and tonumber(bVal) and tonumber(bVal) > 0 then
            loadBuff = loadBuff + tonumber(bVal)
        end
    end
    if heroId and HeroHandler and HeroHandler.GetHeroBuffValue then
        local okH, hVal = pcall(HeroHandler.GetHeroBuffValue, HeroHandler, heroId, nil, 8000)
        if okH and tonumber(hVal) and tonumber(hVal) > 0 then
            loadBuff = loadBuff + tonumber(hVal)
        end
    end
    if loadBuff < 0 then loadBuff = 0 end
    if loadBuff > 10.0 then loadBuff = 10.0 end
    local loadMult = 1.0 + loadBuff

    -- 3. Collect all idle units with REAL uData.Load (supports BOTH table and Unity/Tolua userdata!)
    local uCands = {}
    local totalIdle = 0
    local siegeBld = const_pb and const_pb.SiegeWorkshop or nil
    local siegeType = (type(UnitType) == "table" and tonumber(UnitType.Siege))
        or (TrainingHandler and type(TrainingHandler.UnitType) == "table" and tonumber(TrainingHandler.UnitType.Siege))
        or 4
    local sFb = { [1] = 20, [2] = 24, [3] = 28, [4] = 32, [5] = 38 }
    local oFb = { [1] = 10, [2] = 12, [3] = 14, [4] = 16, [5] = 19 }
    for i = 1, #rawUnits do
        local u = rawUnits[i]
        if type(u) == "table" and u.unitId then
            local uc = math.floor(tonumber(u.unitCount) or 0)
            if uc > 0 then
                local uData = TrainingHandler.GetUnitData and TrainingHandler:GetUnitData(u.unitId) or nil
                local isSiege = false
                local tier = 1
                local bLd = nil
                if isObj(uData) then
                    local uType = tonumber(readField(uData, "Type"))
                    local uBld  = readField(uData, "BuildingType")
                    isSiege = ((siegeBld ~= nil and uBld == siegeBld)
                        or (uType ~= nil and (uType == siegeType or uType == 4)))
                    tier = math.max(1, math.floor(tonumber(readField(uData, "Tier")) or 1))
                    local rawLd = tonumber(readField(uData, "Load"))
                    if rawLd and rawLd > 0 then
                        bLd = rawLd
                    end
                end
                if (not bLd or bLd <= 0) and TrainingHandler.GetUnitLoad then
                    local okL, lv = pcall(TrainingHandler.GetUnitLoad, TrainingHandler, u.unitId)
                    if okL and tonumber(lv) and tonumber(lv) > 0 then
                        bLd = tonumber(lv)
                    end
                end
                if not bLd or bLd <= 0 then
                    bLd = isSiege and (sFb[tier] or 20) or (oFb[tier] or 10)
                end
                local uLoad = bLd * loadMult
                totalIdle = totalIdle + uc
                uCands[#uCands + 1] = {
                    unitId    = u.unitId,
                    unitCount = uc,
                    unitLoad  = uLoad,
                    isSiege   = isSiege,
                    tier      = tier,
                }
            end
        end
    end
    if totalIdle <= 0 or #uCands == 0 then
        return nil, 0, 0
    end

    -- 4. Prioritize Siege (highest load capacity) FIRST, then highest unitLoad, then highest tier
    if #uCands > 1 then
        table.sort(uCands, function(a, b)
            if a.isSiege ~= b.isSiege then return a.isSiege end
            if a.unitLoad ~= b.unitLoad then return a.unitLoad > b.unitLoad end
            if a.tier ~= b.tier then return a.tier > b.tier end
            return (tonumber(a.unitId) or 0) < (tonumber(b.unitId) or 0)
        end)
    end

    -- 5. Allocate exact units needed to CLEAR the full node load (never split by openSlots on normal nodes; only split on huge shared Alliance Mines or unknown remain)
    local effSlots = math.max(1, tonumber(openSlots) or 1)
    local slotCap = tonumber(heroCap) or 10000
    if slotCap <= 0 then slotCap = 10000 end
    local reqLoad = (effRem > 0) and math.ceil(effRem * loadRatio) or 0
    if (isAllianceMine == true or reqLoad <= 0) and effSlots >= 2 and totalIdle < (slotCap * effSlots) then
        slotCap = math.min(slotCap, math.max(1, math.ceil(totalIdle / effSlots)))
    end
    local sendUnits = {}
    local accUnits = 0
    local accLoad = 0
    for i = 1, #uCands do
        local uc = uCands[i]
        local capLeft = slotCap - accUnits
        if capLeft <= 0 then break end
        if reqLoad > 0 and accLoad >= reqLoad then break end
        local take = math.min(uc.unitCount, capLeft)
        if reqLoad > 0 then
            local remLoad = reqLoad - accLoad
            local needU = math.ceil(remLoad / uc.unitLoad)
            if needU < take then take = needU end
        end
        if take > 0 then
            sendUnits[#sendUnits + 1] = { unitId = uc.unitId, unitCount = take }
            accUnits = accUnits + take
            accLoad = accLoad + (take * uc.unitLoad)
        end
    end
    return sendUnits, accUnits, accLoad
end
""", '@RSH_CalcAutoFarmUnits.lua')
    p_rss_calc_units['src'] = rss_src

    p_rss_sync_claims = compile_lua_proto(r"""
return function(self, cacheDir, nowMs)
    if not self or type(cacheDir) ~= "string" or cacheDir == "" or not io or not io.open then
        return
    end
    local cDir = cacheDir
    local lastCh = string.sub(cDir, -1)
    if lastCh ~= "/" and lastCh ~= "\\" then cDir = cDir .. "/" end
    local curMs = tonumber(nowMs) or (GameTimer and GameTimer.ServerTime and tonumber((GameTimer:ServerTime()))) or 0
    local nowSec = (os and os.time and tonumber((os.time()))) or 0
    local mySid = (UserHandler and UserHandler.GetServerId and tonumber((UserHandler:GetServerId()))) or 0
    local lines = {}
    local seen = {}
    if type(self._farmClaimedNodes) == "table" then
        for ck, cv in pairs(self._farmClaimedNodes) do
            local expMs = (type(cv) == "table" and tonumber(cv.expMs)) or tonumber(cv) or 0
            if expMs > curMs then
                local cidS = tostring(ck)
                if cidS ~= "" and not seen[cidS] then
                    seen[cidS] = true
                    local cx = (type(cv) == "table" and tonumber(cv.x)) or 0
                    local cy = (type(cv) == "table" and tonumber(cv.y)) or 0
                    local ttlSec = math.max(15, math.floor((expMs - curMs) / 1000))
                    local expSec = (nowSec > 0) and (nowSec + ttlSec) or 9999999999
                    lines[#lines + 1] = tostring(mySid) .. "|" .. cidS .. "|" .. tostring(math.floor(cx)) .. "|" .. tostring(math.floor(cy)) .. "|" .. tostring(expSec)
                end
            end
        end
    end
    if WorldMapHandler and WorldMapHandler.GetMyTroops then
        local okM, myT = pcall(WorldMapHandler.GetMyTroops, WorldMapHandler)
        if okM and type(myT) == "table" then
            local expAct = (nowSec > 0) and (nowSec + 180) or 9999999999
            for _, v in pairs(myT) do
                if type(v) == "table" and not v.isFakeTroop then
                    local tCid = (type(v.moveTarget) == "table" and v.moveTarget.charId) or v.charId or nil
                    local tCidS = (tCid ~= nil) and tostring(tCid) or ""
                    if tCidS ~= "" and tCidS ~= "0" and tCidS ~= "0.0" and not string.match(tCidS, "^0+%.?0*[|_]") and not seen[tCidS] then
                        local nObj = WorldMapHandler.GetChar and WorldMapHandler:GetChar(tCid) or nil
                        if type(nObj) == "table" and nObj.rss ~= nil then
                            seen[tCidS] = true
                            local nx = (type(nObj.pos) == "table" and tonumber(nObj.pos.x)) or 0
                            local ny = (type(nObj.pos) == "table" and tonumber(nObj.pos.y)) or 0
                            lines[#lines + 1] = tostring(mySid) .. "|" .. tCidS .. "|" .. tostring(math.floor(nx)) .. "|" .. tostring(math.floor(ny)) .. "|" .. tostring(expAct)
                        end
                    end
                end
            end
        end
    end
    local f = io.open(cDir .. "autofarm_claims.txt", "w")
    if f then
        for i = 1, #lines do
            f:write(lines[i] .. "\n")
        end
        f:close()
    end
    return "claims_synced_ok_even_pad000001_pad000002"
end
""", '@RSH_SyncAutoFarmClaimsFile.lua')
    p_rss_sync_claims['src'] = rss_src

    p_rss_midmarch_guard = compile_lua_proto(r"""
return function(self, nowMs)
    if not self or not WorldMapHandler or not WorldMapHandler.GetMyTroops or not WorldMgr or not WorldMgr.ReceiveTroopReq then
        return 0
    end
    local curMs = tonumber(nowMs) or (GameTimer and GameTimer.ServerTime and tonumber((GameTimer:ServerTime()))) or 0
    local myPid = (UserHandler and UserHandler.GetPlayerId and tonumber((UserHandler:GetPlayerId()))) or 0
    local myAid = (UserHandler and UserHandler.GetAllianceId and tonumber((UserHandler:GetAllianceId()))) or 0
    local rssTypeConst = (message_pb and message_pb.Rss) or (const_pb and const_pb.Rss) or nil
    local cityTypeConst = (message_pb and message_pb.City) or (const_pb and const_pb.City) or nil
    local moveStateConst = (WorldMapHandler and type(WorldMapHandler.MoveState) == "table" and WorldMapHandler.MoveState.Move) or nil
    local idleState = (WorldMapHandler and type(WorldMapHandler.MoveState) == "table" and WorldMapHandler.MoveState.Idle) or nil
    if type(self._farmRecallCooldown) ~= "table" then self._farmRecallCooldown = {} end

    local function extractXY(pt)
        local tp = type(pt)
        if tp == "table" then
            return tonumber(pt.x or pt.X or pt[1]), tonumber(pt.y or pt.Y or pt[2])
        elseif tp == "userdata" then
            local ok1, wx1, wy1 = pcall(function() return pt.x, pt.y end)
            if ok1 and tonumber(wx1) and tonumber(wy1) then return tonumber(wx1), tonumber(wy1) end
            local ok2, wx2, wy2 = pcall(function() return pt.X, pt.Y end)
            if ok2 and tonumber(wx2) and tonumber(wy2) then return tonumber(wx2), tonumber(wy2) end
        end
        return nil, nil
    end

    local okM, myTroops = pcall(WorldMapHandler.GetMyTroops, WorldMapHandler)
    if not okM or type(myTroops) ~= "table" then return 0 end

    local myCharIds = {}
    local myMoving = {}
    for _, v in pairs(myTroops) do
        if type(v) == "table" and not v.isFakeTroop then
            if v.id ~= nil then myCharIds[tostring(v.id)] = true end
            local tr = v.troop
            local tid = (type(tr) == "table" and tr.troopId) or nil
            local ms = v.moveState
            local isMoving = ((tonumber(v.moveId) or 0) > 0)
                or (moveStateConst ~= nil and ms ~= nil and ms == moveStateConst)
                or (idleState ~= nil and ms ~= nil and ms ~= idleState)
                or (ms == 1)
                or ((tonumber(v.speed) or 0) > 0)
            local mt = type(v.moveTarget) == "table" and v.moveTarget.charId or nil
            local mtStr = (mt ~= nil) and tostring(mt) or ""
            if tid and isMoving and mtStr ~= "" and mtStr ~= "0" and mtStr ~= "0.0" and not string.match(mtStr, "^0+%.?0*[|_]") then
                local nodeObj = WorldMapHandler.GetChar and WorldMapHandler:GetChar(mt) or nil
                local isRssTarget = (type(nodeObj) == "table" and (nodeObj.rss ~= nil or (rssTypeConst ~= nil and nodeObj.charType == rssTypeConst)))
                if (not isRssTarget) and type(self._farmClaimedNodes) == "table" and self._farmClaimedNodes[mtStr] ~= nil then
                    isRssTarget = true
                end
                if isRssTarget and ((tonumber(self._farmRecallCooldown[tid]) or 0) <= curMs) then
                    local nx, ny = nil, nil
                    if type(nodeObj) == "table" then
                        nx, ny = extractXY(nodeObj.pos)
                    end
                    if (not nx or not ny) and type(self._farmClaimedNodes) == "table" and type(self._farmClaimedNodes[mtStr]) == "table" then
                        nx = tonumber(self._farmClaimedNodes[mtStr].x)
                        ny = tonumber(self._farmClaimedNodes[mtStr].y)
                    end
                    local mx, my = extractXY(v.pos)
                    myMoving[#myMoving + 1] = {
                        ch = v,
                        troopId = tid,
                        targetCid = mt,
                        targetCidStr = mtStr,
                        nodeObj = nodeObj,
                        nx = nx,
                        ny = ny,
                        mx = mx,
                        my = my,
                    }
                end
            end
        end
    end
    if #myMoving == 0 then return 0 end

    local allChars = nil
    if WorldMapHandler.GetAllChar then
        local okA, ac = pcall(WorldMapHandler.GetAllChar, WorldMapHandler)
        if okA and type(ac) == "table" then allChars = ac end
    end

    local recalled = 0
    for i = 1, #myMoving do
        local m = myMoving[i]
        local shouldRecall = false
        local reason = ""

        -- 1. Target node already occupied by another player!
        if type(m.nodeObj) == "table" then
            local rss = type(m.nodeObj.rss) == "table" and m.nodeObj.rss or nil
            local occPid = (rss and tonumber(rss.playerId)) or tonumber(m.nodeObj.playerId) or 0
            if occPid > 0 and (myPid <= 0 or occPid ~= myPid) then
                shouldRecall = true
                reason = "OCCUPIED"
            elseif rss and type(rss.rss_troops) == "table" then
                for _, rt in pairs(rss.rss_troops) do
                    if type(rt) == "table" then
                        local rPid = tonumber(rt.playerId or rt.PlayerId) or 0
                        if rPid > 0 and (myPid <= 0 or rPid ~= myPid) then
                            shouldRecall = true
                            reason = "OCCUPIED_TROOP"
                            break
                        end
                    end
                end
            end
        end

        -- 2. Another player's march is converging on the same node!
        if (not shouldRecall) and type(allChars) == "table" then
            local rSqLim = (m.nx and m.ny and (m.nx > 1200 or m.ny > 1200)) and 1024 or 64
            local myDistSq = (m.mx and m.my and m.nx and m.ny) and ((m.mx - m.nx) * (m.mx - m.nx) + (m.my - m.ny) * (m.my - m.ny)) or nil
            for _, other in pairs(allChars) do
                if type(other) == "table" and not other.isFakeTroop and other ~= m.ch then
                    local oIdStr = (other.id ~= nil) and tostring(other.id) or ""
                    local isOwn = (oIdStr ~= "" and myCharIds[oIdStr] == true)
                    local oPid = tonumber(other.playerId or (type(other.troop) == "table" and other.troop.playerId)) or 0
                    if (not isOwn) and (myPid <= 0 or oPid <= 0 or oPid ~= myPid)
                        and other.rss == nil and (rssTypeConst == nil or other.charType ~= rssTypeConst)
                        and other.city == nil and (cityTypeConst == nil or other.charType ~= cityTypeConst) then
                        local sameTarget = false
                        local omt = type(other.moveTarget) == "table" and other.moveTarget.charId or nil
                        if omt ~= nil and tostring(omt) == m.targetCidStr then
                            sameTarget = true
                        end
                        if (not sameTarget) and m.nx and m.ny then
                            local opath = other.path
                            if (type(opath) ~= "table" or #opath == 0) and other.id ~= nil and WorldMapHandler.GetCharPath then
                                local okCp, cp = pcall(WorldMapHandler.GetCharPath, WorldMapHandler, other.id)
                                if okCp and type(cp) == "table" then opath = cp end
                            end
                            if type(opath) == "table" and #opath > 0 then
                                local dx2, dy2 = extractXY(opath[#opath])
                                if dx2 and dy2 then
                                    local dSq = (dx2 - m.nx) * (dx2 - m.nx) + (dy2 - m.ny) * (dy2 - m.ny)
                                    if dSq <= rSqLim then sameTarget = true end
                                end
                            end
                        end
                        if sameTarget then
                            local oAid = tonumber(other.allianceId or (type(other.troop) == "table" and other.troop.allianceId)) or 0
                            local isEnemy = (myAid <= 0) or (oAid <= 0) or (oAid ~= myAid)
                            if isEnemy then
                                shouldRecall = true
                                reason = "ENEMY_CONVERGE"
                                break
                            else
                                local ox, oy = extractXY(other.pos)
                                local oDistSq = (ox and oy and m.nx and m.ny) and ((ox - m.nx) * (ox - m.nx) + (oy - m.ny) * (oy - m.ny)) or nil
                                if (myDistSq ~= nil and oDistSq ~= nil and myDistSq > oDistSq)
                                    or (myDistSq ~= nil and oDistSq ~= nil and myDistSq == oDistSq and myPid > oPid)
                                    or (myDistSq == nil) then
                                    shouldRecall = true
                                    reason = "ALLY_CLOSER"
                                    break
                                end
                            end
                        end
                    end
                end
            end
        end

        if shouldRecall then
            self._farmRecallCooldown[m.troopId] = curMs + 10000
            if type(self._farmBadNodes) ~= "table" then self._farmBadNodes = {} end
            self._farmBadNodes[m.targetCidStr] = curMs + 300000
            if type(self._farmClaimedNodes) == "table" then
                self._farmClaimedNodes[m.targetCidStr] = nil
            end
            pcall(WorldMgr.ReceiveTroopReq, WorldMgr, m.troopId)
            if self.SyncAutoFarmClaimsFile then
                local cDirR = (eng and eng.GetCachePath and eng.GetCachePath()) or nil
                pcall(self.SyncAutoFarmClaimsFile, self, cDirR, curMs)
            end
            if GameServerLog then
                GameServerLog("AutoFogFarm", "RECALL_" .. reason, tostring(m.troopId), m.targetCidStr)
            end
            recalled = recalled + 1
        end
    end
    return recalled
end
""", '@RSH_CheckMidMarchFarmCollisions.lua')
    p_rss_midmarch_guard['src'] = rss_src

    rss_idx_isgath  = len(rss_top['protos']); rss_top['protos'].append(p_rss_isgath)
    rss_idx_ack     = len(rss_top['protos']); rss_top['protos'].append(p_rss_ack)
    rss_idx_tick    = len(rss_top['protos']); rss_top['protos'].append(p_rss_tick)
    rss_idx_handle  = len(rss_top['protos']); rss_top['protos'].append(p_rss_handle)
    rss_idx_sel     = len(rss_top['protos']); rss_top['protos'].append(p_rss_select)
    rss_idx_back    = len(rss_top['protos']); rss_top['protos'].append(p_barb_ack)
    rss_idx_btick   = len(rss_top['protos']); rss_top['protos'].append(p_barb_tick)
    rss_idx_bhandle = len(rss_top['protos']); rss_top['protos'].append(p_barb_handle)
    rss_idx_bsel    = len(rss_top['protos']); rss_top['protos'].append(p_barb_select)
    rss_idx_ccont   = len(rss_top['protos']); rss_top['protos'].append(p_rss_collect_contested)
    rss_idx_iscont  = len(rss_top['protos']); rss_top['protos'].append(p_rss_is_contested)
    rss_idx_calcu   = len(rss_top['protos']); rss_top['protos'].append(p_rss_calc_units)
    rss_idx_sclaim  = len(rss_top['protos']); rss_top['protos'].append(p_rss_sync_claims)
    rss_idx_midgrd  = len(rss_top['protos']); rss_top['protos'].append(p_rss_midmarch_guard)

    k_rss_self    = add_const(rss_top, 'RssSearchHandler')
    k_rss_isgath  = add_const(rss_top, 'IsGatheringHero')
    k_rss_ack     = add_const(rss_top, 'OnAutoFarmDispatchAck')
    k_rss_tick    = add_const(rss_top, 'AutoFarmTick')
    k_rss_handle  = add_const(rss_top, 'HandleAutoFarmSearchResult')
    k_rss_sel     = add_const(rss_top, 'SelectBestAutoFarmPoint')
    k_barb_ack    = add_const(rss_top, 'OnAutoBarbDispatchAck')
    k_barb_tick   = add_const(rss_top, 'AutoBarbTick')
    k_barb_handle = add_const(rss_top, 'HandleAutoBarbSearchResult')
    k_barb_sel    = add_const(rss_top, 'SelectBestAutoBarbPoint')
    k_rss_ccont   = add_const(rss_top, 'CollectContestedFarmTargets')
    k_rss_iscont  = add_const(rss_top, 'IsFarmNodeContested')
    k_rss_calcu   = add_const(rss_top, 'CalcAutoFarmUnits')
    k_rss_sclaim  = add_const(rss_top, 'SyncAutoFarmClaimsFile')
    k_rss_midgrd  = add_const(rss_top, 'CheckMidMarchFarmCollisions')

    rss_base_code  = rss_top['code'][:-1]
    rss_base_lines = rss_top['lines'][:-1]
    rss_last_ln    = rss_top['lines'][-1]
    rss_tail = [
        ABx('GETGLOBAL', 1, k_rss_self),
        ABx('LOADK',     2, k_rss_isgath),
        ABx('CLOSURE',   3, rss_idx_isgath),
        ABC('SETTABLE',  1, 2, 3),
        ABx('LOADK',     2, k_rss_ack),
        ABx('CLOSURE',   3, rss_idx_ack),
        ABC('SETTABLE',  1, 2, 3),
        ABx('LOADK',     2, k_rss_tick),
        ABx('CLOSURE',   3, rss_idx_tick),
        ABC('SETTABLE',  1, 2, 3),
        ABx('LOADK',     2, k_rss_handle),
        ABx('CLOSURE',   3, rss_idx_handle),
        ABC('SETTABLE',  1, 2, 3),
        ABx('LOADK',     2, k_rss_sel),
        ABx('CLOSURE',   3, rss_idx_sel),
        ABC('SETTABLE',  1, 2, 3),
        ABx('LOADK',     2, k_barb_ack),
        ABx('CLOSURE',   3, rss_idx_back),
        ABC('SETTABLE',  1, 2, 3),
        ABx('LOADK',     2, k_barb_tick),
        ABx('CLOSURE',   3, rss_idx_btick),
        ABC('SETTABLE',  1, 2, 3),
        ABx('LOADK',     2, k_barb_handle),
        ABx('CLOSURE',   3, rss_idx_bhandle),
        ABC('SETTABLE',  1, 2, 3),
        ABx('LOADK',     2, k_barb_sel),
        ABx('CLOSURE',   3, rss_idx_bsel),
        ABC('SETTABLE',  1, 2, 3),
        ABx('LOADK',     2, k_rss_ccont),
        ABx('CLOSURE',   3, rss_idx_ccont),
        ABC('SETTABLE',  1, 2, 3),
        ABx('LOADK',     2, k_rss_iscont),
        ABx('CLOSURE',   3, rss_idx_iscont),
        ABC('SETTABLE',  1, 2, 3),
        ABx('LOADK',     2, k_rss_calcu),
        ABx('CLOSURE',   3, rss_idx_calcu),
        ABC('SETTABLE',  1, 2, 3),
        ABx('LOADK',     2, k_rss_sclaim),
        ABx('CLOSURE',   3, rss_idx_sclaim),
        ABC('SETTABLE',  1, 2, 3),
        ABx('LOADK',     2, k_rss_midgrd),
        ABx('CLOSURE',   3, rss_idx_midgrd),
        ABC('SETTABLE',  1, 2, 3),
        ABC('RETURN',    0, 1, 0),
    ]
    rss_top['code']  = rss_base_code + rss_tail
    rss_top['lines'] = rss_base_lines + [rss_last_ln] * len(rss_tail)
    rss_top['stack'] = max(rss_top['stack'], 6)
    for loc in rss_top['locs']:
        if loc[2] >= len(rss_base_code):
            loc[2] = len(rss_top['code']) - 1

    patched_rss = encode_ls(rss_top, rss_r.header, 'RssSearchHandler.ls', len(raw_rss))
    return patched_net, patched_fog, patched_wmh, patched_wm, patched_rss


def build_ui_worldmap_troop_list_patch(raw_uidwm):
    """Patch UIDataWorldMapMgr.ls:RefreshShowTroopList so untagged or duplicate-tag
    troops (e.g. from bot dispatches or rapid back-to-back marches) are never dropped
    from ShowTroopList while still counted by GetMyTroopsNum() (fixes 4/4 showing only 3)."""
    uid_dec = crypt_ls(raw_uidwm, 'UIDataWorldMapMgr.ls', encrypt=False)
    uid_r = Reader(uid_dec)
    uid_top = uid_r.proto()

    target_idx = None
    for idx, pr in enumerate(uid_top['protos']):
        strs = proto_const_strs(pr)
        if (
            'DungeonHandler' in strs
            and 'GetSessionData' in strs
            and 'ShowTroopList' in strs
            and 'GetDispatchTroopTagByIndex' in strs
            and 'GetTroopInfoByTag' in strs
        ):
            target_idx = idx
            break
    if target_idx is None:
        raise AssertionError("UIDataWorldMapMgr:RefreshShowTroopList proto not found")

    orig_p = uid_top['protos'][target_idx]
    assert orig_p['nups'] == 1 and orig_p['params'] == 2, (
        f"Unexpected UIDataWorldMapMgr:RefreshShowTroopList signature: nups={orig_p['nups']} params={orig_p['params']}"
    )

    p_refresh = compile_lua_proto(r"""
return function(self, session)
    local list
    local sessionData = nil
    if session ~= nil then
        sessionData = DungeonHandler:GetSessionData(session)
        if sessionData == nil then
            return
        end
        sessionData.ShowTroopList = {}
        list = sessionData.ShowTroopList
    else
        self.ShowTroopList = {}
        list = self.ShowTroopList
    end

    local seen = {}
    for i = 1, 7 do
        local tag = self:GetDispatchTroopTagByIndex(i, session)
        local troopInfo = self:GetTroopInfoByTag(tag, session)
        if troopInfo then
            table.insert(list, troopInfo)
            seen[troopInfo] = true
        end
    end

    local allTroops = nil
    if session ~= nil then
        if sessionData then
            allTroops = sessionData.AllTroops
        end
    elseif WorldMapHandler and WorldMapHandler.GetMyTroops then
        allTroops = WorldMapHandler:GetMyTroops()
    end
    if type(allTroops) == "table" then
        for _, v in pairs(allTroops) do
            if type(v) == "table" and v.troop and not seen[v] then
                table.insert(list, v)
                seen[v] = true
            end
        end
    end
end
""", '@UIDWM_RefreshShowTroopList.lua')
    assert p_refresh['params'] == 2, (
        f"Compiled RefreshShowTroopList params mismatch: params={p_refresh['params']}"
    )
    p_refresh['src'] = orig_p['src']
    p_refresh['nups'] = orig_p['nups']
    p_refresh['upvs'] = list(orig_p['upvs'])
    uid_top['protos'][target_idx] = p_refresh

    return encode_ls(uid_top, uid_r.header, 'UIDataWorldMapMgr.ls', len(raw_uidwm))


def build_ui_troops_manage_patch(raw_uitm):
    """Patch UIObjectAllUITroopsManage.ls so the troop list height is expanded
    to 484.8 instead of clamping to 220.0 (3 commanders) at low display levels."""
    ui_dec = crypt_ls(raw_uitm, 'UIObjectAllUITroopsManage.ls', encrypt=False)
    ui_r = Reader(ui_dec)
    ui_top = ui_r.proto()

    target_p = find_proto(
        ui_top,
        label='UIObjectAllUITroopsManage:OnShow',
        any_strs=('AllUITroopsManage_ListBox', 'GetDisplayLevel'),
        required_nums=(220.0, 484.8),
    )
    replace_const(target_p, 220.0, 484.8, label='UIObjectAllUITroopsManage:OnShow')
    return encode_ls(ui_top, ui_r.header, 'UIObjectAllUITroopsManage.ls', len(raw_uitm))