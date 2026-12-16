# ==============================================================================
# PATCH GROUP 02: SCOUT HANDLER (AUTO FOG EXPLORATION & AUTO CAVE/VILLAGE)
# ==============================================================================
import struct
from .core_codec import (
    crypt_ls, Reader, Writer, OPNAMES, OPCODES,
    ABC, ABx, AsBx, RK, add_const, compile_lua_proto, encode_ls,
    proto_const_strs, find_proto, find_proto_index, replace_const,
)

def build_scout_and_cave_patch(raw_scout):
    # =========================================================================
    # C. Patch ScoutHandler.ls
    # =========================================================================
    dec = crypt_ls(raw_scout, 'ScoutHandler.ls', encrypt=False)
    r = Reader(dec)
    top = r.proto()

    # 1. Patch GetScoutPostion:
    #    - Use WorldMapHandler:GetChar instead of WorldMgr:FindObjForId
    #    - At [044]-[047], return scout.pos immediately if non-nil (for Station/Explore/Investigate)
    p10 = find_proto(
        top,
        required_strs=('WorldMapHandler', 'GetMyCityId', 'WorldMgr', 'FindObjForId', 'AsBattleFieldMgr'),
        label='ScoutHandler:GetScoutPostion',
    )
    replace_const(p10, 'WorldMgr', 'WorldMapHandler', label='ScoutHandler:GetScoutPostion')
    replace_const(p10, 'FindObjForId', 'GetChar', label='ScoutHandler:GetScoutPostion')
    k10_pos = add_const(p10, 'pos')
    p10['code'][44] = ABC('GETTABLE', 8, 7, RK(k10_pos)) # R8 = scout.pos
    p10['code'][45] = ABC('TEST', 8, 0, 0)               # if not R8 then JMP -> [058]
    p10['code'][46] = AsBx('JMP', 0, 11)                 # 46 + 1 + 11 = 58
    p10['code'][47] = ABC('RETURN', 8, 2, 0)             # return R8

    # 2. Patch GetMarchTime:
    #    Calculate real remaining march/return seconds via WorldMapHandler:CalcLeftMoveTime(charObj)
    #    or remaining station/investigate seconds via (scout.endTime - GameTimer:ServerTime()) * 0.001
    p22 = find_proto(
        top,
        required_strs=('charId', 'WorldMgr', 'FindObjForId', 'GetLeftPathLen', 'WorldMapHandler', 'GetChar'),
        label='ScoutHandler:GetMarchTime',
    )
    k22_charId           = add_const(p22, 'charId')
    k22_zero             = add_const(p22, 0.0)
    k22_WorldMapHandler  = add_const(p22, 'WorldMapHandler')
    k22_GetChar          = add_const(p22, 'GetChar')
    k22_CalcLeftMoveTime = add_const(p22, 'CalcLeftMoveTime')
    k22_math             = add_const(p22, 'math')
    k22_floor            = add_const(p22, 'floor')
    k22_endTime          = add_const(p22, 'endTime')
    k22_GameTimer        = add_const(p22, 'GameTimer')
    k22_ServerTime       = add_const(p22, 'ServerTime')
    k22_ms               = add_const(p22, 0.001)

    asm22, labels22, fixups22 = [], {}, []
    def emit22(ins): asm22.append(ins)
    def jmp22(lbl):
        fixups22.append((len(asm22), lbl))
        asm22.append(0)
    def mark22(lbl): labels22[lbl] = len(asm22)

    emit22(ABC('GETTABLE', 2, 1, RK(k22_charId)))
    emit22(ABC('TEST', 2, 0, 0))
    jmp22('check_end')
    emit22(ABx('GETGLOBAL', 3, k22_WorldMapHandler))
    emit22(ABC('SELF', 3, 3, RK(k22_GetChar)))
    emit22(ABC('MOVE', 5, 2, 0))
    emit22(ABC('CALL', 3, 3, 2))
    emit22(ABC('TEST', 3, 0, 0))
    jmp22('check_end')
    emit22(ABx('GETGLOBAL', 4, k22_WorldMapHandler))
    emit22(ABC('SELF', 4, 4, RK(k22_CalcLeftMoveTime)))
    emit22(ABC('MOVE', 6, 3, 0))
    emit22(ABC('CALL', 4, 3, 2))
    emit22(ABC('TEST', 4, 0, 0))
    jmp22('check_end')
    emit22(ABC('LT', 0, RK(k22_zero), 4))
    jmp22('check_end')
    emit22(ABx('GETGLOBAL', 5, k22_math))
    emit22(ABC('GETTABLE', 5, 5, RK(k22_floor)))
    emit22(ABC('MOVE', 6, 4, 0))
    emit22(ABC('CALL', 5, 2, 2))
    emit22(ABC('RETURN', 5, 2, 0))

    mark22('check_end')
    emit22(ABC('GETTABLE', 2, 1, RK(k22_endTime)))
    emit22(ABC('TEST', 2, 0, 0))
    jmp22('ret_zero')
    emit22(ABx('GETGLOBAL', 3, k22_GameTimer))
    emit22(ABC('SELF', 3, 3, RK(k22_ServerTime)))
    emit22(ABC('CALL', 3, 2, 2))
    emit22(ABC('SUB', 4, 2, 3))
    emit22(ABC('MUL', 4, 4, RK(k22_ms)))
    emit22(ABC('LT', 0, RK(k22_zero), 4))
    jmp22('ret_zero')
    emit22(ABx('GETGLOBAL', 5, k22_math))
    emit22(ABC('GETTABLE', 5, 5, RK(k22_floor)))
    emit22(ABC('MOVE', 6, 4, 0))
    emit22(ABC('CALL', 5, 2, 2))
    emit22(ABC('RETURN', 5, 2, 0))

    mark22('ret_zero')
    emit22(ABx('LOADK', 2, k22_zero))
    emit22(ABC('RETURN', 2, 2, 0))
    emit22(ABC('RETURN', 0, 1, 0))

    for idx, lbl in fixups22:
        asm22[idx] = AsBx('JMP', 0, labels22[lbl] - (idx + 1))

    p22_ln = p22['lines'][0] if p22['lines'] else p22['line']
    p22['code'] = asm22
    p22['lines'] = [p22_ln] * len(asm22)
    p22['stack'] = max(p22['stack'], 10)
    p22['locs'] = p22['locs'][:2]
    for loc in p22['locs']:
        loc[2] = len(asm22) - 1

    # 3. Patch ExploreFog & Child #0 (ExploreAck callback):
    #    - [034] SETTABLE Station = True so scouts always stay on map
    #    - In Child #0, log GameServerLog("AutoFogAck", tostring(scoutId), tostring(content.Code), "")
    #      and skip IsInScoutTutorial, ViewScout, PlayOrderScoutAudio
    p18 = find_proto(
        top,
        required_strs=('FogMgr', 'IsFogOpenAt', 'ApiExploreReq', 'Station'),
        predicate=lambda p: len(p['protos']) >= 1 and 'PlayOrderScoutAudio' in proto_const_strs(p['protos'][0]),
        label='ScoutHandler:ExploreFog',
    )
    k18_Station = add_const(p18, 'Station')
    k18_True    = add_const(p18, True)
    p18['code'][34] = ABC('SETTABLE', 7, RK(k18_Station), RK(k18_True))
    p18['code'][49] = ABC('LOADBOOL', 10, 1, 0)
    p18['code'][50] = AsBx('JMP', 0, 3) # -> [054]
    p18['code'][53] = ABC('CALL', 10, 3, 2) # avoid C=0 open-op before [054] with B=3
    p18['code'][54] = ABC('CALL', 8, 3, 1)
    p18_child0 = p18['protos'][0]
    k18c_GameServerLog = add_const(p18_child0, 'GameServerLog')
    k18c_AutoFogAck    = add_const(p18_child0, 'AutoFogAck')
    k18c_tostring      = add_const(p18_child0, 'tostring')
    k18c_empty         = add_const(p18_child0, '')
    p18_child0['code'][9]  = ABx('GETGLOBAL', 3, k18c_GameServerLog)
    p18_child0['code'][10] = ABx('LOADK', 4, k18c_AutoFogAck)
    p18_child0['code'][11] = ABx('GETGLOBAL', 5, k18c_tostring)
    p18_child0['code'][12] = ABC('GETUPVAL', 6, 2, 0)
    p18_child0['code'][13] = ABC('CALL', 5, 2, 2)
    p18_child0['code'][14] = ABx('GETGLOBAL', 6, k18c_tostring)
    p18_child0['code'][15] = ABC('GETTABLE', 7, 1, 256)
    p18_child0['code'][16] = ABC('CALL', 6, 2, 2)
    p18_child0['code'][17] = ABx('LOADK', 7, k18c_empty)
    p18_child0['code'][18] = ABC('CALL', 3, 5, 1)
    p18_child0['code'][19] = ABC('GETTABLE', 3, 1, 256)
    p18_child0['code'][20] = ABx('GETGLOBAL', 4, 1)
    p18_child0['code'][21] = ABC('GETTABLE', 4, 4, 258)
    p18_child0['code'][22] = ABC('EQ', 0, 3, 4)
    p18_child0['code'][23] = AsBx('JMP', 0, 11) # -> [035]
    p18_child0['code'][24] = AsBx('JMP', 0, 3)  # -> [028]
    p18_child0['stack'] = max(p18_child0['stack'], 10)

    # 4. Patch HandleMapScout:
    #    Save scout.pos from BuildMapPosInfo, reset autoFogTick = 0, and log AutoFogNtf via GameServerLog
    p12 = find_proto(
        top,
        required_strs=('Idx', 'DungeonMgr', 'CheckCurSpecialSession', 'AllScouts'),
        label='ScoutHandler:HandleMapScout',
    )
    k12_WorldMapHandler = add_const(p12, 'WorldMapHandler')
    k12_BuildMapPosInfo = add_const(p12, 'BuildMapPosInfo')
    k12_Char            = add_const(p12, 'Char')
    k12_Pos             = add_const(p12, 'Pos')
    k12_X               = add_const(p12, 'X')
    k12_pos             = add_const(p12, 'pos')
    k12_x               = add_const(p12, 'x')
    k12_y               = add_const(p12, 'y')
    k12_autoFogTick     = add_const(p12, 'autoFogTick')
    k12_zero            = add_const(p12, 0.0)
    k12_GameServerLog   = add_const(p12, 'GameServerLog')
    k12_AutoFogNtf      = add_const(p12, 'AutoFogNtf')
    k12_tostring        = add_const(p12, 'tostring')
    k12_Idx             = add_const(p12, 'Idx')
    k12_ExploreRate     = add_const(p12, 'ExploreRate')
    k12_GetScoutLimit   = add_const(p12, 'GetScoutLimit')
    k12_slash           = add_const(p12, '/')
    k12_pipe            = add_const(p12, '|')
    k12_comma           = add_const(p12, ',')
    k12_math            = add_const(p12, 'math')
    k12_floor           = add_const(p12, 'floor')

    p12_base_code = p12['code'][:286]
    p12_base_lines = p12['lines'][:286]
    p12_last_ln = p12_base_lines[-1]
    p12_tail = [
        # R13 = WorldMapHandler:BuildMapPosInfo(mapScout.Char.Pos)
        ABx('GETGLOBAL', 13, k12_WorldMapHandler),
        ABC('SELF', 13, 13, RK(k12_BuildMapPosInfo)),
        ABC('GETTABLE', 15, 1, RK(k12_Char)),
        ABC('GETTABLE', 15, 15, RK(k12_Pos)),
        ABC('CALL', 13, 3, 2),
        ABC('GETTABLE', 14, 1, RK(k12_Char)),
        ABC('GETTABLE', 14, 14, RK(k12_Pos)),
        ABC('GETTABLE', 14, 14, RK(k12_X)),
        ABC('TEST', 14, 0, 0),
        AsBx('JMP', 0, 3),
        ABC('LT', 0, RK(k12_zero), 14),
        AsBx('JMP', 0, 1),
        ABC('SETTABLE', 12, RK(k12_pos), 13),
        ABC('SETTABLE', 0, RK(k12_autoFogTick), RK(k12_zero)),
        # GameServerLog("AutoFogNtf", tostring(Idx).."/"..tostring(self:GetScoutLimit(session)), tostring(state).."|"..tostring(ExploreRate), tostring(math.floor(x))..","..tostring(math.floor(y)))
        ABx('GETGLOBAL', 14, k12_GameServerLog),
        ABx('LOADK', 15, k12_AutoFogNtf),
        ABx('GETGLOBAL', 16, k12_tostring),
        ABC('GETTABLE', 17, 1, RK(k12_Idx)),
        ABC('CALL', 16, 2, 2),
        ABx('LOADK', 17, k12_slash),
        ABx('GETGLOBAL', 18, k12_tostring),
        ABC('SELF', 19, 0, RK(k12_GetScoutLimit)),
        ABC('MOVE', 21, 2, 0),
        ABC('CALL', 19, 3, 2),
        ABC('CALL', 18, 2, 2),
        ABC('CONCAT', 16, 16, 18),
        ABx('GETGLOBAL', 17, k12_tostring),
        ABC('MOVE', 18, 5, 0),
        ABC('CALL', 17, 2, 2),
        ABx('LOADK', 18, k12_pipe),
        ABx('GETGLOBAL', 19, k12_tostring),
        ABC('GETTABLE', 20, 1, RK(k12_ExploreRate)),
        ABC('CALL', 19, 2, 2),
        ABC('CONCAT', 17, 17, 19),
        ABx('GETGLOBAL', 18, k12_tostring),
        ABx('GETGLOBAL', 19, k12_math),
        ABC('GETTABLE', 19, 19, RK(k12_floor)),
        ABC('GETTABLE', 20, 13, RK(k12_x)),
        ABC('CALL', 19, 2, 2),
        ABC('CALL', 18, 2, 2),
        ABx('LOADK', 19, k12_comma),
        ABx('GETGLOBAL', 20, k12_tostring),
        ABx('GETGLOBAL', 21, k12_math),
        ABC('GETTABLE', 21, 21, RK(k12_floor)),
        ABC('GETTABLE', 22, 13, RK(k12_y)),
        ABC('CALL', 21, 2, 2),
        ABC('CALL', 20, 2, 2),
        ABC('CONCAT', 18, 18, 20),
        ABC('CALL', 14, 5, 1),
        ABC('RETURN', 4, 2, 0),
        ABC('RETURN', 0, 1, 0),
    ]
    p12['code'] = p12_base_code + p12_tail
    p12['lines'] = p12_base_lines + [p12_last_ln] * len(p12_tail)
    p12['stack'] = max(p12['stack'], 26)
    for loc in p12['locs']:
        if loc[2] >= 286:
            loc[2] = len(p12['code']) - 1

    # 4b. Patch ScoutTarget & Child #0 (ApiExploreAck for Cave):
    #     - When called with R4 == 2.0 (from AutoCaveTick): force req.Station = true
    #       and jump straight to [031] SendRequest, skipping Track_scout_station.
    #     - In Child #0: when autocave.on is active, log AutoFogCaveAck, skip
    #       PlayOrderScoutAudio, and if content.Code ~= OK, mark lastCaveId in caveSkipMap.
    p23 = find_proto(
        top,
        required_strs=('ApiExploreReq', 'Dst', 'X', 'Y', 'Idx'),
        forbidden_strs=('FogMgr',),
        predicate=lambda p: len(p['protos']) >= 1,
        label='ScoutHandler:ScoutTarget',
    )
    k23_Station = add_const(p23, 'Station')
    k23_two     = add_const(p23, 2.0)
    p23_orig_len = len(p23['code']) # 42 ([000]..[041])
    assert OPNAMES[p23['code'][17] & 0x3F] == 'GETGLOBAL', "Unexpected ScoutHandler ScoutTarget [17]"
    p23_orig_17 = p23['code'][17]
    p23['code'][17] = AsBx('JMP', 0, p23_orig_len - 18) # [017] -> [042]
    p23_tail = [
        ABC('EQ', 0, 4, RK(k23_two)),                              # [042] if R4 ~= 2.0 then skip -> [047]
        AsBx('JMP', 0, 3),                                         # [043] -> [047]
        ABC('LOADBOOL', 6, 1, 0),                                  # [044] R6 = true
        ABC('SETTABLE', 5, RK(k23_Station), 6),                    # [045] req.Station = true
        AsBx('JMP', 0, 31 - (p23_orig_len + 5)),                   # [046] -> [031] SendRequest
        p23_orig_17,                                               # [047] original [017]
        AsBx('JMP', 0, 18 - (p23_orig_len + 7)),                   # [048] -> [018]
        ABC('RETURN', 0, 1, 0),                                    # [049] mandatory final RETURN
    ]
    p23['code'].extend(p23_tail)
    p23['lines'].extend([p23['lines'][-1]] * len(p23_tail))
    p23['stack'] = max(p23['stack'], 14)
    for loc in p23['locs']:
        if loc[2] >= p23_orig_len - 1:
            loc[2] = len(p23['code']) - 1

    p23_c0 = p23['protos'][0]
    k23c_eng            = add_const(p23_c0, 'eng')
    k23c_GetCachePath   = add_const(p23_c0, 'GetCachePath')
    k23c_Utils          = add_const(p23_c0, 'Utils')
    k23c_FileExists     = add_const(p23_c0, 'FileExists')
    k23c_autocave_on    = add_const(p23_c0, 'autocave.on')
    k23c_GameServerLog  = add_const(p23_c0, 'GameServerLog')
    k23c_AutoFogCaveAck = add_const(p23_c0, 'AutoFogCaveAck')
    k23c_tostring       = add_const(p23_c0, 'tostring')
    k23c_empty          = add_const(p23_c0, '')
    k23c_ScoutHandler   = add_const(p23_c0, 'ScoutHandler')
    k23c_lastCaveId     = add_const(p23_c0, 'lastCaveId')
    k23c_caveSkipMap    = add_const(p23_c0, 'caveSkipMap')
    k23c_GameTimer      = add_const(p23_c0, 'GameTimer')
    k23c_ServerTime     = add_const(p23_c0, 'ServerTime')
    k23c_60000          = add_const(p23_c0, 60000.0)

    asm23c, lbl23c, fix23c = [], {}, []
    def emit23c(ins): asm23c.append(ins)
    def jmp23c(lbl):
        fix23c.append((len(asm23c), lbl))
        asm23c.append(0)
    def mark23c(lbl): lbl23c[lbl] = len(asm23c)

    # [000..002]: if isCommonAck then return end
    emit23c(ABC('TEST', 0, 0, 1))
    jmp23c('not_common')
    emit23c(ABC('RETURN', 0, 1, 0))
    mark23c('not_common')
    emit23c(ABx('GETGLOBAL', 3, k23c_eng))
    emit23c(ABC('GETTABLE', 3, 3, RK(k23c_GetCachePath)))
    emit23c(ABC('CALL', 3, 1, 2))
    emit23c(ABC('TEST', 3, 0, 0))
    jmp23c('manual_ack')
    emit23c(ABx('LOADK', 4, k23c_autocave_on))
    emit23c(ABC('CONCAT', 3, 3, 4))
    emit23c(ABx('GETGLOBAL', 4, k23c_Utils))
    emit23c(ABC('SELF', 4, 4, RK(k23c_FileExists)))
    emit23c(ABC('MOVE', 6, 3, 0))
    emit23c(ABC('CALL', 4, 3, 2))
    emit23c(ABC('TEST', 4, 0, 0))
    jmp23c('manual_ack')

    # Background Auto-Cave Ack: log AutoFogCaveAck and skip audio
    emit23c(ABx('GETGLOBAL', 3, k23c_GameServerLog))
    emit23c(ABx('LOADK', 4, k23c_AutoFogCaveAck))
    emit23c(ABx('GETGLOBAL', 5, k23c_tostring))
    emit23c(ABC('GETUPVAL', 6, 0, 0))
    emit23c(ABC('CALL', 5, 2, 2))
    emit23c(ABx('GETGLOBAL', 6, k23c_tostring))
    emit23c(ABC('GETTABLE', 7, 1, 256)) # content.Code
    emit23c(ABC('CALL', 6, 2, 2))
    emit23c(ABx('LOADK', 7, k23c_empty))
    emit23c(ABC('CALL', 3, 5, 1))

    # If content.Code ~= error_pb.OK, put ScoutHandler.lastCaveId into caveSkipMap for 60s
    emit23c(ABC('GETTABLE', 3, 1, 256)) # content.Code
    emit23c(ABx('GETGLOBAL', 4, 1))     # error_pb
    emit23c(ABC('GETTABLE', 4, 4, 258)) # error_pb.OK
    emit23c(ABC('EQ', 1, 3, 4))
    jmp23c('ret23c')
    emit23c(ABx('GETGLOBAL', 5, k23c_ScoutHandler))
    emit23c(ABC('GETTABLE', 6, 5, RK(k23c_lastCaveId)))
    emit23c(ABC('GETTABLE', 7, 5, RK(k23c_caveSkipMap)))
    emit23c(ABC('TEST', 6, 0, 0))
    jmp23c('ret23c')
    emit23c(ABC('TEST', 7, 0, 0))
    jmp23c('ret23c')
    emit23c(ABx('GETGLOBAL', 8, k23c_GameTimer))
    emit23c(ABC('SELF', 8, 8, RK(k23c_ServerTime)))
    emit23c(ABC('CALL', 8, 2, 2))
    emit23c(ABC('ADD', 8, 8, RK(k23c_60000)))
    emit23c(ABC('SETTABLE', 7, 6, 8))
    jmp23c('ret23c')

    mark23c('manual_ack')
    emit23c(ABC('GETTABLE', 3, 1, 256))
    emit23c(ABx('GETGLOBAL', 4, 1))
    emit23c(ABC('GETTABLE', 4, 4, 258))
    emit23c(ABC('EQ', 0, 3, 4))
    jmp23c('ret23c')
    emit23c(ABx('GETGLOBAL', 3, 3))
    emit23c(ABC('SELF', 3, 3, 260))
    emit23c(ABC('GETUPVAL', 5, 0, 0))
    emit23c(ABC('CALL', 3, 3, 1))

    mark23c('ret23c')
    emit23c(ABC('RETURN', 0, 1, 0))

    for idx_f, lbl_f in fix23c:
        asm23c[idx_f] = AsBx('JMP', 0, lbl23c[lbl_f] - (idx_f + 1))

    p23c_ln = p23_c0['lines'][0] if p23_c0['lines'] else p23_c0['line']
    p23_c0['code']  = asm23c
    p23_c0['lines'] = [p23c_ln] * len(asm23c)
    p23_c0['stack'] = max(p23_c0['stack'], 12)
    for loc in p23_c0['locs']:
        loc[2] = len(asm23c) - 1

    # 4c. Patch ScoutHandler:VisitVillageMultiNtf & compile ScoutHandler:AutoCaveTick
    p73_idx = find_proto_index(
        top,
        required_strs=('VisitVillageMultiRewards', 'ExploreRewardDialog'),
        nups=0,
        label='ScoutHandler:VisitVillageMultiNtf',
    )

    vil_multi_ntf_lua = """
return function(self, ntf)
    rawset(self, "VisitVillageMultiRewards", ntf)
    local UIHelper = rawget(_G, "UIHelper")
    if UIHelper then
        UIHelper:RefreshUserRssAll()
    end
    local eng = rawget(_G, "eng")
    local Utils = rawget(_G, "Utils")
    local cacheDir = eng and eng.GetCachePath and eng.GetCachePath() or nil
    if cacheDir and Utils and Utils:FileExists(cacheDir .. "autocave.on") then
        local cnt = 1
        if ntf and ntf.CharIdList then
            local n = #ntf.CharIdList
            if n and n > 0 then cnt = n end
        end
        local tot = (rawget(self, "autoVilClaimCnt") or 0) + cnt
        rawset(self, "autoVilClaimCnt", tot)
        local gsl = rawget(_G, "GameServerLog")
        if gsl then
            gsl("AutoFogVillage", "BATCH|" .. tostring(cnt) .. "|" .. tostring(tot), "", "")
        end
        return
    end
    if UIHelper then
        UIHelper:OpenUI("ExploreRewardDialog", nil, { animation = true })
    end
end
"""
    top['protos'][p73_idx] = compile_lua_proto(vil_multi_ntf_lua, '@ScoutHandler_VisitVillageMultiNtf.lua')

    auto_cave_lua = """
return function(self, session, scouts)
    local ok, ret = pcall(function()
        local eng = rawget(_G, "eng")
        local Utils = rawget(_G, "Utils")
        if not eng or not Utils then return false end
        local cacheDir = eng.GetCachePath and eng.GetCachePath() or nil
        if not cacheDir then return false end

        local isOn = Utils:FileExists(cacheDir .. "autocave.on")
        local message_pb = rawget(_G, "message_pb")
        local const_pb   = rawget(_G, "const_pb")

        if not isOn then
            if not rawget(self, "autoCaveWasOn") then
                return false
            end
            rawset(self, "autoCaveWasOn", false)
            rawset(self, "caveSkipMap", nil)
            rawset(self, "caveStreamTries", nil)
            rawset(self, "vilSkipMap", nil)
            rawset(self, "vilStreamTries", nil)
            rawset(self, "caveWaitStart", nil)
            rawset(self, "_autoCaveCfg", nil)
            rawset(self, "_autoCaveCfgMs", nil)
            rawset(self, "pendCaveScoutIdx", nil)
            rawset(self, "pendCaveUntilMs", nil)

            local fogOn = Utils:FileExists(cacheDir .. "autofog.on")
            if scouts and message_pb and const_pb then
                local ms = message_pb.MapScout
                for _, sc in ipairs(scouts) do
                    local st = sc.state
                    if st == ms.Chase and sc.targetSubType == const_pb.NormalCav then
                        self:ReceiveScout(sc.idx, session)
                    elseif (not fogOn) and st == ms.Station then
                        self:ReceiveScout(sc.idx, session)
                    end
                end
            end
            return false
        end

        rawset(self, "autoCaveWasOn", true)
        local GameTimer = rawget(_G, "GameTimer")
        local nowMs = GameTimer and GameTimer:ServerTime() or 0
        local NetMessageMgr = rawget(_G, "NetMessageMgr")
        local api_module    = rawget(_G, "api_module")
        local error_pb      = rawget(_G, "error_pb")
        local gsl           = rawget(_G, "GameServerLog")
        local fogOn         = Utils:FileExists(cacheDir .. "autofog.on")

        -- 0. Read autocave_cfg.txt (cached every 1500ms) with legacy .on fallback
        local cfg = rawget(self, "_autoCaveCfg")
        local lastCfgMs = rawget(self, "_autoCaveCfgMs") or 0
        if (not cfg) or lastCfgMs == 0 or (nowMs - lastCfgMs >= 1500) or (nowMs < lastCfgMs) then
            rawset(self, "_autoCaveCfgMs", nowMs)
            cfg = {
                hasFile   = false,
                maxScouts = 0,
                high      = Utils:FileExists(cacheDir .. "autocave_r3.on"),
                med       = Utils:FileExists(cacheDir .. "autocave_r2.on"),
                low       = Utils:FileExists(cacheDir .. "autocave_r1.on"),
                claimVil  = true,
                claimMail = true
            }
            local ioLib = rawget(_G, "io")
            if ioLib and ioLib.open then
                local f = ioLib.open(cacheDir .. "autocave_cfg.txt", "r")
                if f then
                    cfg.hasFile = true
                    for line in f:lines() do
                        local k, v = string.match(line, "^%s*([A-Z0-9_]+)%s*=%s*(.-)%s*$")
                        if k and v then
                            if k == "MAX_SCOUTS" then
                                local n = tonumber(v)
                                if n and n >= 0 then cfg.maxScouts = math.floor(n) end
                            elseif k == "CAVE_HIGH" then
                                cfg.high = (v == "1" or v == "true")
                            elseif k == "CAVE_MED" then
                                cfg.med = (v == "1" or v == "true")
                            elseif k == "CAVE_LOW" then
                                cfg.low = (v == "1" or v == "true")
                            elseif k == "CLAIM_VIL" then
                                cfg.claimVil = (v == "1" or v == "true")
                            elseif k == "CLAIM_MAIL" then
                                cfg.claimMail = (v == "1" or v == "true")
                            end
                        end
                    end
                    f:close()
                end
            end
            if (not cfg.hasFile) and (not cfg.low) and (not cfg.med) and (not cfg.high) then
                cfg.low, cfg.med, cfg.high = true, true, true
            end
            rawset(self, "_autoCaveCfg", cfg)
        end

        local allowLow     = cfg.low
        local allowMed     = cfg.med
        local allowHigh    = cfg.high
        local allowAnyCave = (allowLow or allowMed or allowHigh)
        local claimVil     = cfg.claimVil
        local claimMail    = cfg.claimMail
        local totalScouts  = scouts and #scouts or 0
        local effMaxScouts = 0
        if allowAnyCave and totalScouts > 0 then
            if cfg.maxScouts and cfg.maxScouts > 0 and cfg.maxScouts < totalScouts then
                effMaxScouts = cfg.maxScouts
            else
                effMaxScouts = totalScouts
            end
        end

        -- 1. Auto-claim exploration & system reward mails (Cave Treasure Chests & Exploration Rewards)
        local mailUnclaimed = 0
        if claimMail then
            local MailData    = rawget(_G, "MailData")
            local MailHandler = rawget(_G, "MailHandler")
            if MailData and MailData.is_init and MailData.Box and MailHandler and NetMessageMgr and api_module then
                local boxes = { MailData.Box.Report, MailData.Box.SystemBox }
                local claimBox = nil
                local claimBatch = nil
                for _, boxId in ipairs(boxes) do
                    if boxId then
                        local mails = MailData:GetMails(boxId)
                        if mails then
                            for _, m in ipairs(mails) do
                                local atts = m.attachments
                                local a1 = atts and atts[1] or nil
                                if a1 and a1.loot and a1.status == 0 then
                                    local isInteractive = MailHandler.IsAttachmentInteractiveFbDouble and MailHandler:IsAttachmentInteractiveFbDouble(m)
                                    if not isInteractive then
                                        mailUnclaimed = mailUnclaimed + 1
                                        if not claimBox then
                                            claimBox = boxId
                                            claimBatch = {}
                                        end
                                        if claimBox == boxId and #claimBatch < 50 then
                                            table.insert(claimBatch, m)
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
                local lastMailMs = rawget(self, "lastMailClaimMs") or 0
                if claimBatch and #claimBatch > 0 and (nowMs - lastMailMs >= 5000 or nowMs < lastMailMs) then
                    if not NetMessageMgr:HasRequest(api_module.ApiMailGetAllAttachmentReq) then
                        rawset(self, "lastMailClaimMs", nowMs)
                        MailHandler:SetLoot(claimBox, claimBatch)
                        local mTot = (rawget(self, "autoMailClaimCnt") or 0) + #claimBatch
                        rawset(self, "autoMailClaimCnt", mTot)
                        if mailUnclaimed >= #claimBatch then
                            mailUnclaimed = mailUnclaimed - #claimBatch
                        end
                        if gsl then
                            gsl("AutoFogCaveMail", tostring(#claimBatch) .. "|" .. tostring(mTot), tostring(claimBox), "")
                        end
                    end
                end
            end
        end

        -- 2. Ensure server scout fog records (Caves & Villages) are synced
        if (allowAnyCave or claimVil) and (not self:IsRequestDone()) then
            local waitStart = rawget(self, "caveWaitStart")
            if not waitStart then
                waitStart = nowMs
                rawset(self, "caveWaitStart", waitStart)
            end
            local lastReq = rawget(self, "caveReqTick") or 0
            if lastReq == 0 or (nowMs - lastReq >= 8000) or (nowMs < lastReq) then
                rawset(self, "caveReqTick", nowMs)
                self:ReqMapAllScoutFogRecords()
            end
            if (nowMs - waitStart) < 12000 then
                return (allowAnyCave and totalScouts > 0 and effMaxScouts >= totalScouts)
            end
        end

        -- 3. Scan unlocked scouts for active cave missions, enforce effMaxScouts & pick best available scout
        local activeCaveScouts = 0
        local availScout = nil
        local availPrio  = 0
        local pendIdx    = rawget(self, "pendCaveScoutIdx")
        local pendUntil  = rawget(self, "pendCaveUntilMs") or 0
        if pendIdx and nowMs >= pendUntil then
            pendIdx = nil
            rawset(self, "pendCaveScoutIdx", nil)
        end
        if scouts and message_pb and const_pb then
            local ms = message_pb.MapScout
            for _, sc in ipairs(scouts) do
                local st = sc.state
                if st == ms.Investigate then
                    if pendIdx == sc.idx then pendIdx = nil; rawset(self, "pendCaveScoutIdx", nil) end
                    activeCaveScouts = activeCaveScouts + 1
                elseif st == ms.Chase and sc.targetSubType == const_pb.NormalCav then
                    if pendIdx == sc.idx then pendIdx = nil; rawset(self, "pendCaveScoutIdx", nil) end
                    if activeCaveScouts >= effMaxScouts then
                        self:ReceiveScout(sc.idx, session)
                    else
                        activeCaveScouts = activeCaveScouts + 1
                    end
                elseif pendIdx and sc.idx == pendIdx and nowMs < pendUntil then
                    activeCaveScouts = activeCaveScouts + 1
                elseif st == ms.Station then
                    if availPrio < 3 then availScout = sc; availPrio = 3 end
                elseif st == ms.Idle then
                    if availPrio < 2 then availScout = sc; availPrio = 2 end
                elseif st == ms.Back then
                    if availPrio < 1 then availScout = sc; availPrio = 1 end
                end
            end
        end

        -- Reference local coordinates (City first, then available scout)
        local refX, refY = 3600, 3600
        local CityBuildHandler = rawget(_G, "CityBuildHandler")
        if CityBuildHandler then
            local myCity = CityBuildHandler:GetMyCity()
            if myCity and myCity.pos and myCity.pos.x and myCity.pos.y then
                refX = myCity.pos.x
                refY = myCity.pos.y
            end
        end
        if availScout then
            local sp = self:GetScoutPostion(availScout.idx)
            if sp and sp.x and sp.x > 0 and sp.y then
                refX = sp.x
                refY = sp.y
            end
        end

        -- 4. Resolve Kingdom CavePoints & VillagePoints + periodic open-fog supplement scan
        local UserHandler     = rawget(_G, "UserHandler")
        local KingdomGroupMgr = rawget(_G, "KingdomGroupMgr")
        local FogMgr          = rawget(_G, "FogMgr")
        local WorldMapHandler = rawget(_G, "WorldMapHandler")
        local WorldMgr        = rawget(_G, "WorldMgr")

        local cavePoints, vilPoints = nil, nil
        if UserHandler and KingdomGroupMgr then
            local srvId = UserHandler.GetOriServerId and UserHandler:GetOriServerId() or nil
            if not srvId or srvId == 0 then
                srvId = UserHandler:GetServerId()
            end
            if srvId and srvId ~= 0 then
                local tblName = KingdomGroupMgr:GetCaveInfoByServer(srvId)
                local mapTbl = tblName and rawget(_G, tblName) or nil
                if mapTbl then
                    cavePoints = rawget(mapTbl, "CavePoints")
                    vilPoints  = rawget(mapTbl, "VillagePoints")
                end
            end
        end

        local lastSupMs = rawget(self, "lastFogSupMs") or 0
        if FogMgr and FogMgr.m_isInit and (lastSupMs == 0 or (nowMs - lastSupMs >= 10000) or (nowMs < lastSupMs)) then
            rawset(self, "lastFogSupMs", nowMs)
            local supCaves = {}
            local cTot = 0
            if cavePoints then
                for cid, pt in pairs(cavePoints) do
                    cTot = cTot + 1
                    if pt and pt.x and pt.y and FogMgr:IsFogOpenAt(pt.x, pt.y) then
                        table.insert(supCaves, { caviId = cid, pos = { x = pt.x, y = pt.y }, ext = pt.ext })
                    end
                end
            end
            rawset(self, "supOpenCaves", supCaves)
            rawset(self, "supCaveTotal", cTot)

            local supVils = {}
            local vTot = 0
            if vilPoints then
                for vid, pt in pairs(vilPoints) do
                    vTot = vTot + 1
                    if pt and pt.x and pt.y and FogMgr:IsFogOpenAt(pt.x, pt.y) then
                        table.insert(supVils, { caviId = vid, pos = { x = pt.x, y = pt.y } })
                    end
                end
            end
            rawset(self, "supOpenVils", supVils)
            rawset(self, "supVilTotal", vTot)
        end

        -- 5. All-in-One Tribal Village Gift Claiming ("nhan het 1 the")
        local vilSkipMap = rawget(self, "vilSkipMap")
        if not vilSkipMap then vilSkipMap = {}; rawset(self, "vilSkipMap", vilSkipMap) end
        local vilTriesMap = rawget(self, "vilStreamTries")
        if not vilTriesMap then vilTriesMap = {}; rawset(self, "vilStreamTries", vilTriesMap) end

        local vilDiscovered   = 0
        local vilVisited      = 0
        local vilScoutPending = 0
        local vilPending      = 0
        local bestVilId, bestVilLx, bestVilLy, bestVilD2 = nil, 0, 0, 999999999999.0

        do
            local seenVil = {}
            local pVilList = self:GetPlayerScoutVillageList() or {}
            for _, v in ipairs(pVilList) do
                local vid = v and v.caviId
                if vid and not seenVil[vid] then
                    seenVil[vid] = true
                    vilDiscovered = vilDiscovered + 1
                    if self:IsVillageInvestigated(vid) then
                        vilVisited = vilVisited + 1
                    elseif claimVil then
                        local skipUntil = vilSkipMap[vid]
                        if not skipUntil or nowMs >= skipUntil then
                            vilScoutPending = vilScoutPending + 1
                            vilPending = vilPending + 1
                            if v.pos and KingdomGroupMgr then
                                local lx, ly = KingdomGroupMgr:ServerToLocalPos(v.pos.x, v.pos.y)
                                if lx and ly then
                                    local d2 = (lx - refX) * (lx - refX) + (ly - refY) * (ly - refY)
                                    if d2 < bestVilD2 then
                                        bestVilD2 = d2; bestVilId = vid; bestVilLx = lx; bestVilLy = ly
                                    end
                                end
                            end
                        end
                    end
                end
            end
            local supVils = rawget(self, "supOpenVils")
            if supVils then
                for _, v in ipairs(supVils) do
                    local vid = v.caviId
                    if vid and not seenVil[vid] then
                        seenVil[vid] = true
                        vilDiscovered = vilDiscovered + 1
                        if self:IsVillageInvestigated(vid) then
                            vilVisited = vilVisited + 1
                        elseif claimVil then
                            local skipUntil = vilSkipMap[vid]
                            if not skipUntil or nowMs >= skipUntil then
                                vilPending = vilPending + 1
                                if v.pos and KingdomGroupMgr then
                                    local lx, ly = KingdomGroupMgr:ServerToLocalPos(v.pos.x, v.pos.y)
                                    if lx and ly then
                                        local d2 = (lx - refX) * (lx - refX) + (ly - refY) * (ly - refY)
                                        if d2 < bestVilD2 then
                                            bestVilD2 = d2; bestVilId = vid; bestVilLx = lx; bestVilLy = ly
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end

            if claimVil and vilPending > 0 and NetMessageMgr and api_module and error_pb then
                local scLv = 0
                if CityBuildHandler and const_pb then
                    local scObj = CityBuildHandler:GetBuildingObjMaxLv(const_pb.ScoutCamp)
                    if scObj and scObj.lv then scLv = scObj.lv end
                end
                local multiFails = rawget(self, "vilMultiFailCnt") or 0
                local lastMulti  = rawget(self, "lastVilMultiMs") or 0

                if vilScoutPending > 0 and scLv >= 1 and multiFails < 3 then
                    if (lastMulti == 0 or (nowMs - lastMulti >= 4000) or (nowMs < lastMulti))
                        and (not NetMessageMgr:HasRequest(api_module.ApiVisitVillageManyReq)) then
                        rawset(self, "lastVilMultiMs", nowMs)
                        local req = NetMessageMgr:GetStruct(api_module.ApiVisitVillageManyReq)
                        NetMessageMgr:SendRequest(api_module.ApiVisitVillageManyReq, req, function(isCommon, content)
                            if isCommon then return end
                            if content and content.Code == error_pb.OK then
                                rawset(self, "vilMultiFailCnt", 0)
                                local uih = rawget(_G, "UIHelper")
                                if uih then uih:RefreshUserRssAll() end
                            else
                                rawset(self, "vilMultiFailCnt", (rawget(self, "vilMultiFailCnt") or 0) + 1)
                            end
                        end)
                    end
                end

                -- Individual claim for open-fog villages not in ScoutList or fallback if batch unavailable
                if bestVilId and (vilPending > vilScoutPending or scLv < 1 or multiFails >= 3) then
                    local vilCharMap = WorldMapHandler and WorldMapHandler:GetAllVillageIdList() or nil
                    local vCharId = vilCharMap and vilCharMap[bestVilId] or nil
                    if vCharId then
                        local lastSingle = rawget(self, "lastVilSingleMs") or 0
                        if (lastSingle == 0 or (nowMs - lastSingle >= 1800) or (nowMs < lastSingle))
                            and (not NetMessageMgr:HasRequest(api_module.ApiVisitVillageReq)) then
                            rawset(self, "lastVilSingleMs", nowMs)
                            vilTriesMap[bestVilId] = 0
                            local req = NetMessageMgr:GetStruct(api_module.ApiVisitVillageReq)
                            req.CharId = WorldMapHandler:SplitCharId(vCharId)
                            local claimedVid = bestVilId
                            NetMessageMgr:SendRequest(api_module.ApiVisitVillageReq, req, function(isCommon, content)
                                if isCommon then return end
                                if content and content.Code == error_pb.OK then
                                    local tot = (rawget(self, "autoVilClaimCnt") or 0) + 1
                                    rawset(self, "autoVilClaimCnt", tot)
                                    local uih = rawget(_G, "UIHelper")
                                    if uih then uih:RefreshUserRssAll() end
                                    if gsl then
                                        gsl("AutoFogVillage", "SINGLE|1|" .. tostring(tot), tostring(claimedVid), "")
                                    end
                                else
                                    vilSkipMap[claimedVid] = nowMs + 60000
                                end
                            end)
                        end
                    elseif WorldMgr then
                        local lastVStream = rawget(self, "lastVilStreamMs") or 0
                        if lastVStream == 0 or (nowMs - lastVStream >= 2200) or (nowMs < lastVStream) then
                            rawset(self, "lastVilStreamMs", nowMs)
                            local tr = (vilTriesMap[bestVilId] or 0) + 1
                            if tr <= 4 then
                                vilTriesMap[bestVilId] = tr
                                WorldMgr:UpdateViewReq(bestVilLx, bestVilLy, 1.0, true)
                            else
                                vilTriesMap[bestVilId] = 0
                                vilSkipMap[bestVilId] = nowMs + 60000
                            end
                        end
                    end
                end
            end
        end

        -- 6. Mysterious Cave Discovery, Smart Scout Split-Routing & Exploration
        local caveSkipMap = rawget(self, "caveSkipMap")
        if not caveSkipMap then caveSkipMap = {}; rawset(self, "caveSkipMap", caveSkipMap) end
        local caveTriesMap = rawget(self, "caveStreamTries")
        if not caveTriesMap then caveTriesMap = {}; rawset(self, "caveStreamTries", caveTriesMap) end

        -- FIXED: WorldMapHandler:GetAllCaveIdList() (GetCaveIdList was nil and caused game force-exit!)
        local caveCharMap = WorldMapHandler and WorldMapHandler:GetAllCaveIdList() or nil

        local caveDiscovered   = 0
        local caveInvestigated = 0
        local eligiblePending  = 0
        local bestCaveId, bestRisk, bestLx, bestLy, bestD2 = nil, 1, 0, 0, 999999999999.0

        local function considerCave(cid, cpos)
            if self:IsCaveInvestigated(cid) then
                caveInvestigated = caveInvestigated + 1
                return
            end
            if not allowAnyCave then return end
            local riskNum = 1
            if cavePoints then
                local cp = cavePoints[cid]
                if cp and cp.ext then
                    local rn = tonumber(cp.ext)
                    if rn then riskNum = rn end
                end
            end
            if riskNum == 1 then
                if not allowLow then return end
            elseif riskNum == 2 then
                if not allowMed then return end
            else
                if not allowHigh then return end
            end

            local skipUntil = caveSkipMap[cid]
            if skipUntil and nowMs < skipUntil then return end
            if self:IsGoToCave(cid) then return end
            if self:IsCaveInvestigating(cid) then return end
            if caveCharMap then
                local chId = caveCharMap[cid]
                if chId and self:IsCaveInvestigating(chId) then return end
            end
            if not cpos or not KingdomGroupMgr then return end
            local lx, ly = KingdomGroupMgr:ServerToLocalPos(cpos.x, cpos.y)
            if not lx or not ly then return end

            eligiblePending = eligiblePending + 1
            local d2 = (lx - refX) * (lx - refX) + (ly - refY) * (ly - refY)
            if d2 < bestD2 then
                bestD2 = d2
                bestCaveId = cid
                bestRisk = riskNum
                bestLx = lx
                bestLy = ly
            end
        end

        do
            local seenCave = {}
            local pCaveList = self:GetPlayerScoutCaveList() or {}
            for _, c in ipairs(pCaveList) do
                local cid = c and c.caviId
                if cid and not seenCave[cid] then
                    seenCave[cid] = true
                    caveDiscovered = caveDiscovered + 1
                    considerCave(cid, c.pos)
                end
            end
            local supCaves = rawget(self, "supOpenCaves")
            if supCaves then
                for _, c in ipairs(supCaves) do
                    local cid = c.caviId
                    if cid and not seenCave[cid] then
                        seenCave[cid] = true
                        caveDiscovered = caveDiscovered + 1
                        considerCave(cid, c.pos)
                    end
                end
            end
        end

        local caveMapTotal = self:GetMapCaveCount() or 0
        if caveMapTotal <= 0 then
            caveMapTotal = rawget(self, "supCaveTotal") or 0
        end

        -- Emit rich telemetry for PowerShell UI & Session-Done Orchestration
        if gsl then
            local s1 = tostring(math.floor(caveInvestigated)) .. "/" .. tostring(math.floor(caveDiscovered)) .. "|" .. tostring(math.floor(caveMapTotal))
            local s2 = tostring(math.floor(eligiblePending)) .. "|" .. tostring(math.floor(activeCaveScouts)) .. "|" .. tostring(math.floor(effMaxScouts))
            local vClaimed = rawget(self, "autoVilClaimCnt") or 0
            local mClaimed = rawget(self, "autoMailClaimCnt") or 0
            local s3 = tostring(math.floor(vilVisited)) .. "/" .. tostring(math.floor(vilDiscovered))
                .. "|" .. tostring(math.floor(vilPending))
                .. "|" .. tostring(math.floor(vClaimed))
                .. "|" .. tostring(math.floor(mClaimed))
                .. "|" .. tostring(math.floor(mailUnclaimed))
            gsl("AutoFogCaveStat", s1, s2, s3)
        end

        if allowAnyCave and eligiblePending > 0 and effMaxScouts > 0 then
            if activeCaveScouts < effMaxScouts then
                if not availScout then return false end
                if not bestCaveId or not NetMessageMgr or not api_module then return false end
                if NetMessageMgr:HasRequest(api_module.ApiExploreReq) then
                    return (effMaxScouts >= totalScouts)
                end

                local cCharId = caveCharMap and caveCharMap[bestCaveId] or nil
                if not cCharId then
                    local tr = (caveTriesMap[bestCaveId] or 0) + 1
                    if tr <= 4 and WorldMgr then
                        caveTriesMap[bestCaveId] = tr
                        WorldMgr:UpdateViewReq(bestLx, bestLy, 1.0, true)
                        return (effMaxScouts >= totalScouts)
                    else
                        caveTriesMap[bestCaveId] = 0
                        caveSkipMap[bestCaveId] = nowMs + 60000
                        return false
                    end
                end

                local lastDisp = rawget(self, "lastDispatchTick") or 0
                if lastDisp > 0 and nowMs >= lastDisp and (nowMs - lastDisp) < 3000 then
                    return (effMaxScouts >= totalScouts)
                end
                rawset(self, "lastDispatchTick", nowMs)
                caveTriesMap[bestCaveId] = 0
                rawset(self, "lastCaveId", bestCaveId)
                rawset(self, "pendCaveScoutIdx", availScout.idx)
                rawset(self, "pendCaveUntilMs", nowMs + 4500)

                local infoStr = tostring(bestCaveId) .. "|R" .. tostring(math.floor(bestRisk)) .. "@" .. tostring(math.floor(bestLx)) .. "," .. tostring(math.floor(bestLy))
                rawset(self, "lastCaveInfo", infoStr)

                local sIdx = availScout.idx
                self:ScoutTarget(sIdx, cCharId, session, 2.0)
                if gsl then
                    gsl(
                        "AutoFogCave",
                        tostring(sIdx) .. "/" .. tostring(effMaxScouts),
                        tostring(bestCaveId) .. "|" .. tostring(math.floor(bestRisk)),
                        tostring(math.floor(bestLx)) .. "," .. tostring(math.floor(bestLy))
                    )
                end
                if (activeCaveScouts + 1) >= effMaxScouts and effMaxScouts < totalScouts then
                    return false
                end
                return true
            else
                -- Cave scout quota reached: if AutoFog is OFF, recall surplus Station scouts to Camp;
                -- always return false so AutoFog (if ON) can use the remaining scouts in parallel!
                if (not fogOn) and scouts and message_pb then
                    local ms = message_pb.MapScout
                    for _, sc in ipairs(scouts) do
                        if sc.state == ms.Station and sc.idx ~= pendIdx then
                            self:ReceiveScout(sc.idx, session)
                        end
                    end
                end
                return false
            end
        end

        -- 0 caves pending (or cave scouting disabled): if AutoFog is OFF, recall Station scouts to Camp cleanly
        if activeCaveScouts == 0 and (not fogOn) and scouts and message_pb then
            local ms = message_pb.MapScout
            for _, sc in ipairs(scouts) do
                if sc.state == ms.Station and sc.idx ~= pendIdx then
                    self:ReceiveScout(sc.idx, session)
                end
            end
        end
        return false
    end)
    if ok and ret then
        return true
    end
    return false
end
"""
    p_cave = compile_lua_proto(auto_cave_lua, '@ScoutHandler_AutoCaveTick.lua')

    cave_proto_idx = len(top['protos'])
    top['protos'].append(p_cave)
    k_top_AutoCaveTick = add_const(top, 'AutoCaveTick')
    top_base_code  = top['code'][:-1]
    top_base_lines = top['lines'][:-1]
    top_last_ln    = top['lines'][-1]
    top_tail = [
        ABx('CLOSURE', 7, cave_proto_idx),
        ABC('SETTABLE', 0, RK(k_top_AutoCaveTick), 7),
        ABC('RETURN', 0, 1, 0),
    ]
    top['code']  = top_base_code + top_tail
    top['lines'] = top_base_lines + [top_last_ln] * len(top_tail)
    top['stack'] = max(top['stack'], 10)

    # 5. Patch GetAllSendScouts:
    #    - Only iterate over unlocked scouts via self:GetAllScouts(session) (1 .. self:GetScoutLimit(session))
    #    - Log AutoFogStat via GameServerLog for all unlocked scouts
    #    - Run self:AutoCaveTick(session, scouts) first (prioritizes Caves before Fog when autocave.on is active)
    #    - Dispatch Idle/Back/Station unlocked scouts via FogMgr:FindClosestAtViewCenter -> self:ExploreFog
    p1 = find_proto(
        top,
        required_strs=('AllScouts', 'DungeonHandler', 'GetAllScouts', 'MapScout', 'Explore', 'Chase', 'sort'),
        forbidden_strs=('Idx',),
        label='ScoutHandler:GetAllSendScouts',
    )
    k_None                    = add_const(p1, None)
    k_GameLoadingMgr          = add_const(p1, 'GameLoadingMgr')
    k_isLogicLoadingPhaseEnd  = add_const(p1, 'isLogicLoadingPhaseEnd')
    k_GetAllScouts            = add_const(p1, 'GetAllScouts')
    k_ipairs                  = add_const(p1, 'ipairs')
    k_state                   = add_const(p1, 'state')
    k_exploreRate             = add_const(p1, 'exploreRate')
    k_message_pb              = add_const(p1, 'message_pb')
    k_MapScout                = add_const(p1, 'MapScout')
    k_Station                 = add_const(p1, 'Station')
    k_FogMgr                  = add_const(p1, 'FogMgr')
    k_m_isInit                = add_const(p1, 'm_isInit')
    k_RebuildConnections      = add_const(p1, 'RebuildConnections')
    k_TutorialMgr             = add_const(p1, 'TutorialMgr')
    k_IsInFTE                 = add_const(p1, 'IsInFTE')
    k_GameTimer               = add_const(p1, 'GameTimer')
    k_ServerTime              = add_const(p1, 'ServerTime')
    k_autoFogTick             = add_const(p1, 'autoFogTick')
    k_zero                    = add_const(p1, 0.0)
    k_cooldown                = add_const(p1, 2500.0)
    k_Idle                    = add_const(p1, 'Idle')
    k_idx                     = add_const(p1, 'idx')
    k_GetMarchTime            = add_const(p1, 'GetMarchTime')
    k_GetScoutPostion         = add_const(p1, 'GetScoutPostion')
    k_x                       = add_const(p1, 'x')
    k_y                       = add_const(p1, 'y')
    k_Pos2Tile                = add_const(p1, 'Pos2Tile')
    k_FindClosestAtViewCenter = add_const(p1, 'FindClosestAtViewCenter')
    k_GameServerLog           = add_const(p1, 'GameServerLog')
    k_AutoFogStat             = add_const(p1, 'AutoFogStat')
    k_AutoFogTry              = add_const(p1, 'AutoFogTry')
    k_tostring                = add_const(p1, 'tostring')
    k_math                    = add_const(p1, 'math')
    k_floor                   = add_const(p1, 'floor')
    k_slash                   = add_const(p1, '/')
    k_pipe                    = add_const(p1, '|')
    k_comma                   = add_const(p1, ',')
    k_ExploreFog              = add_const(p1, 'ExploreFog')
    k_eng                     = add_const(p1, 'eng')
    k_GetCachePath            = add_const(p1, 'GetCachePath')
    k_autofog_on              = add_const(p1, 'autofog.on')
    k_autocave_on             = add_const(p1, 'autocave.on')
    k_AutoCaveTick            = add_const(p1, 'AutoCaveTick')
    k_Utils                   = add_const(p1, 'Utils')
    k_FileExists              = add_const(p1, 'FileExists')
    k_autoFogStopped          = add_const(p1, 'autoFogStopped')
    k_ReceiveScout            = add_const(p1, 'ReceiveScout')
    k_AutoFogStop             = add_const(p1, 'AutoFogStop')
    k_lastDispatchTick        = add_const(p1, 'lastDispatchTick')
    k_dispatchCooldown        = add_const(p1, 3000.0)
    k_RssSearchHandler        = add_const(p1, 'RssSearchHandler')
    k_Search                  = add_const(p1, 'Search')
    k_Explore                 = add_const(p1, 'Explore')
    k_Back                    = add_const(p1, 'Back')
    k___rok_tasks_paused      = add_const(p1, '__rok_tasks_paused')

    base_code = p1['code'][:65]
    base_lines = p1['lines'][:65]
    last_ln = base_lines[-1]

    asm = []
    labels = {}
    fixups = []

    def emit(ins):
        asm.append(ins)

    def emit_jmp(target_label):
        idx = len(asm)
        asm.append(0)
        fixups.append((idx, target_label))

    def mark(label):
        labels[label] = len(asm)

    # Condition 1: session == nil
    emit(ABC('EQ', 0, 1, RK(k_None)))
    emit_jmp('ret')

    # Condition 1b: GameLoadingMgr and GameLoadingMgr.isLogicLoadingPhaseEnd
    emit(ABx('GETGLOBAL', 4, k_GameLoadingMgr))
    emit(ABC('TEST', 4, 0, 0))
    emit_jmp('ret')
    emit(ABC('GETTABLE', 5, 4, RK(k_isLogicLoadingPhaseEnd)))
    emit(ABC('TEST', 5, 0, 0))
    emit_jmp('ret')

    # Condition 2: FogMgr and FogMgr.m_isInit
    emit(ABx('GETGLOBAL', 4, k_FogMgr))
    emit(ABC('TEST', 4, 0, 0))
    emit_jmp('ret')
    emit(ABC('GETTABLE', 5, 4, RK(k_m_isInit)))
    emit(ABC('TEST', 5, 0, 0))
    emit_jmp('ret')

    # Condition 3: not TutorialMgr:IsInFTE()
    emit(ABx('GETGLOBAL', 4, k_TutorialMgr))
    emit(ABC('SELF', 4, 4, RK(k_IsInFTE)))
    emit(ABC('CALL', 4, 2, 2))
    emit(ABC('TEST', 4, 0, 1))
    emit_jmp('ret')

    # Condition 4: Cooldown (2500 ms)
    emit(ABx('GETGLOBAL', 4, k_GameTimer))
    emit(ABC('SELF', 4, 4, RK(k_ServerTime)))
    emit(ABC('CALL', 4, 2, 2))
    emit(ABC('GETTABLE', 5, 0, RK(k_autoFogTick)))
    emit(ABC('TEST', 5, 0, 0))
    emit_jmp('set_tick')
    emit(ABC('SUB', 6, 4, 5))
    emit(ABC('LT', 1, 6, RK(k_zero)))
    emit_jmp('set_tick')
    emit(ABC('LT', 1, 6, RK(k_cooldown)))
    emit_jmp('ret')

    mark('set_tick')
    emit(ABC('SETTABLE', 0, RK(k_autoFogTick), 4))

    # Trigger Auto-Farm background tick: RssSearchHandler:Search(0, 0) (skip when paused)
    emit(ABx('GETGLOBAL', 4, k___rok_tasks_paused))
    emit(ABC('TEST', 4, 0, 1))
    emit_jmp('after_autofarm_call')
    emit(ABx('GETGLOBAL', 4, k_RssSearchHandler))
    emit(ABC('TEST', 4, 0, 0))
    emit_jmp('after_autofarm_call')
    emit(ABC('SELF', 4, 4, RK(k_Search)))
    emit(ABx('LOADK', 6, k_zero))
    emit(ABx('LOADK', 7, k_zero))
    emit(ABC('CALL', 4, 4, 1))
    mark('after_autofarm_call')

    # R4 = self:GetAllScouts(session) -> ONLY unlocked scouts (1 .. self:GetScoutLimit(session))
    emit(ABC('SELF', 4, 0, RK(k_GetAllScouts)))
    emit(ABC('MOVE', 6, 1, 0))
    emit(ABC('CALL', 4, 3, 2))
    emit(ABC('TEST', 4, 0, 0))
    emit_jmp('ret')
    emit(ABC('LEN', 5, 4, 0))
    emit(ABC('LT', 0, RK(k_zero), 5))
    emit_jmp('ret')

    # Phase A: Log AutoFogStat for ALL unlocked scouts first
    emit(ABx('GETGLOBAL', 6, k_ipairs))
    emit(ABC('MOVE', 7, 4, 0))
    emit(ABC('CALL', 6, 2, 4))
    emit_jmp('stat_loop_cond')

    mark('stat_loop_body')
    emit(ABC('GETTABLE', 11, 10, RK(k_state)))
    emit(ABC('GETTABLE', 12, 10, RK(k_idx)))
    emit(ABC('SELF', 13, 0, RK(k_GetMarchTime)))
    emit(ABC('MOVE', 15, 10, 0))
    emit(ABC('CALL', 13, 3, 2))
    emit(ABC('SELF', 14, 0, RK(k_GetScoutPostion)))
    emit(ABC('MOVE', 16, 12, 0))
    emit(ABC('CALL', 14, 3, 2))
    emit(ABC('TEST', 14, 0, 0))
    emit_jmp('stat_loop_cond')
    emit(ABC('GETTABLE', 15, 14, RK(k_x)))
    emit(ABC('TEST', 15, 0, 0))
    emit_jmp('stat_loop_cond')
    emit(ABC('LT', 0, RK(k_zero), 15))
    emit_jmp('stat_loop_cond')
    emit(ABC('GETTABLE', 16, 14, RK(k_y)))
    emit(ABC('TEST', 16, 0, 0))
    emit_jmp('stat_loop_cond')

    emit(ABx('GETGLOBAL', 17, k_GameServerLog))
    emit(ABx('LOADK', 18, k_AutoFogStat))
    emit(ABx('GETGLOBAL', 19, k_tostring))
    emit(ABC('MOVE', 20, 12, 0))
    emit(ABC('CALL', 19, 2, 2))
    emit(ABx('LOADK', 20, k_slash))
    emit(ABx('GETGLOBAL', 21, k_tostring))
    emit(ABC('MOVE', 22, 5, 0))
    emit(ABC('CALL', 21, 2, 2))
    emit(ABC('CONCAT', 19, 19, 21))

    emit(ABx('GETGLOBAL', 20, k_tostring))
    emit(ABC('MOVE', 21, 11, 0))
    emit(ABC('CALL', 20, 2, 2))
    emit(ABx('LOADK', 21, k_pipe))
    emit(ABx('GETGLOBAL', 22, k_tostring))
    emit(ABC('MOVE', 23, 13, 0))
    emit(ABC('CALL', 22, 2, 2))
    emit(ABx('LOADK', 23, k_pipe))
    emit(ABx('GETGLOBAL', 24, k_tostring))
    emit(ABC('GETTABLE', 25, 10, RK(k_exploreRate)))
    emit(ABC('CALL', 24, 2, 2))
    emit(ABC('CONCAT', 20, 20, 24))

    emit(ABx('GETGLOBAL', 21, k_tostring))
    emit(ABx('GETGLOBAL', 22, k_math))
    emit(ABC('GETTABLE', 22, 22, RK(k_floor)))
    emit(ABC('MOVE', 23, 15, 0))
    emit(ABC('CALL', 22, 2, 2))
    emit(ABC('CALL', 21, 2, 2))
    emit(ABx('LOADK', 22, k_comma))
    emit(ABx('GETGLOBAL', 23, k_tostring))
    emit(ABx('GETGLOBAL', 24, k_math))
    emit(ABC('GETTABLE', 24, 24, RK(k_floor)))
    emit(ABC('MOVE', 25, 16, 0))
    emit(ABC('CALL', 24, 2, 2))
    emit(ABC('CALL', 23, 2, 2))
    emit(ABC('CONCAT', 21, 21, 23))
    emit(ABC('CALL', 17, 5, 1))

    mark('stat_loop_cond')
    emit(ABC('TFORLOOP', 6, 0, 2))
    emit_jmp('stat_loop_body')

    # Skip AutoCaveTick and AutoFog loop when _G.__rok_tasks_paused == true
    emit(ABx('GETGLOBAL', 6, k___rok_tasks_paused))
    emit(ABC('TEST', 6, 0, 1))
    emit_jmp('ret')

    # Phase B1: Run AutoCaveTick(session, scouts) first (prioritizes eligible caves; falls through to fog when 0 caves pending)
    emit(ABC('SELF', 6, 0, RK(k_AutoCaveTick)))
    emit(ABC('MOVE', 8, 1, 0))
    emit(ABC('MOVE', 9, 4, 0))
    emit(ABC('CALL', 6, 4, 2))
    emit(ABC('TEST', 6, 0, 1))
    emit_jmp('ret')

    # Phase B2: Auto-Fog loop over ipairs(R4)
    emit(ABx('GETGLOBAL', 6, k_ipairs))
    emit(ABC('MOVE', 7, 4, 0))
    emit(ABC('CALL', 6, 2, 4))
    emit_jmp('loop_cond')

    mark('loop_body')
    emit(ABC('GETTABLE', 11, 10, RK(k_state)))
    emit(ABC('GETTABLE', 12, 10, RK(k_idx)))
    emit(ABC('SELF', 14, 0, RK(k_GetScoutPostion)))
    emit(ABC('MOVE', 16, 12, 0))
    emit(ABC('CALL', 14, 3, 2))
    emit(ABC('TEST', 14, 0, 0))
    emit_jmp('loop_cond')
    emit(ABC('GETTABLE', 15, 14, RK(k_x)))
    emit(ABC('TEST', 15, 0, 0))
    emit_jmp('loop_cond')
    emit(ABC('LT', 0, RK(k_zero), 15))
    emit_jmp('loop_cond')
    emit(ABC('GETTABLE', 16, 14, RK(k_y)))
    emit(ABC('TEST', 16, 0, 0))
    emit_jmp('loop_cond')

    # Master Controller Check: Utils:FileExists(eng.GetCachePath() .. "autofog.on")
    emit(ABx('GETGLOBAL', 17, k_eng))
    emit(ABC('GETTABLE', 17, 17, RK(k_GetCachePath)))
    emit(ABC('CALL', 17, 1, 2))
    emit(ABx('LOADK', 18, k_autofog_on))
    emit(ABC('CONCAT', 17, 17, 18))
    emit(ABx('GETGLOBAL', 18, k_Utils))
    emit(ABC('SELF', 18, 18, RK(k_FileExists)))
    emit(ABC('MOVE', 20, 17, 0))
    emit(ABC('CALL', 18, 3, 2))
    emit(ABC('TEST', 18, 0, 1))
    emit_jmp('autofog_enabled')

    # autofog.on is OFF:
    emit(ABC('GETTABLE', 19, 0, RK(k_autoFogStopped)))
    emit(ABC('TEST', 19, 0, 1))
    emit_jmp('ret')

    # Recall Explore (2) always; recall Station (8) ONLY if autocave.on is ALSO OFF
    emit(ABx('GETGLOBAL', 19, k_message_pb))
    emit(ABC('GETTABLE', 19, 19, RK(k_MapScout)))
    emit(ABC('GETTABLE', 20, 19, RK(k_Explore)))
    emit(ABC('EQ', 1, 11, 20))
    emit_jmp('do_recall')

    emit(ABx('GETGLOBAL', 20, k_eng))
    emit(ABC('GETTABLE', 20, 20, RK(k_GetCachePath)))
    emit(ABC('CALL', 20, 1, 2))
    emit(ABx('LOADK', 21, k_autocave_on))
    emit(ABC('CONCAT', 20, 20, 21))
    emit(ABx('GETGLOBAL', 21, k_Utils))
    emit(ABC('SELF', 21, 21, RK(k_FileExists)))
    emit(ABC('MOVE', 23, 20, 0))
    emit(ABC('CALL', 21, 3, 2))
    emit(ABC('TEST', 21, 0, 1))
    emit_jmp('loop_cond')

    emit(ABC('GETTABLE', 20, 19, RK(k_Station)))
    emit(ABC('EQ', 0, 11, 20))
    emit_jmp('loop_cond')

    mark('do_recall')
    emit(ABx('GETGLOBAL', 21, k_GameServerLog))
    emit(ABx('LOADK', 22, k_AutoFogStop))
    emit(ABx('GETGLOBAL', 23, k_tostring))
    emit(ABC('MOVE', 24, 12, 0))
    emit(ABC('CALL', 23, 2, 2))
    emit(ABx('GETGLOBAL', 24, k_tostring))
    emit(ABC('MOVE', 25, 11, 0))
    emit(ABC('CALL', 24, 2, 2))
    emit(ABx('LOADK', 25, k_slash))
    emit(ABC('CALL', 21, 5, 1))

    emit(ABC('SELF', 21, 0, RK(k_ReceiveScout)))
    emit(ABC('MOVE', 23, 12, 0))
    emit(ABC('CALL', 21, 3, 1))
    emit_jmp('loop_cond')

    mark('autofog_enabled')
    # self.autoFogStopped = false
    emit(ABC('LOADBOOL', 19, 0, 0))
    emit(ABC('SETTABLE', 0, RK(k_autoFogStopped), 19))

    # Check if scout.state == Idle (1), Back (4), or Station (8) when autofog.on is ON
    emit(ABx('GETGLOBAL', 17, k_message_pb))
    emit(ABC('GETTABLE', 17, 17, RK(k_MapScout)))
    emit(ABC('GETTABLE', 18, 17, RK(k_Idle)))
    emit(ABC('EQ', 1, 11, 18))
    emit_jmp('dispatch')
    emit(ABC('GETTABLE', 18, 17, RK(k_Back))) # 'Back' (state 4)
    emit(ABC('EQ', 1, 11, 18))
    emit_jmp('dispatch')
    emit(ABC('GETTABLE', 18, 17, RK(k_Station)))
    emit(ABC('EQ', 0, 11, 18))
    emit_jmp('loop_cond')

    mark('dispatch')
    # Enforce 3000ms per-dispatch cooldown (self.lastDispatchTick) so we never burst ApiExploreReq packets
    emit(ABx('GETGLOBAL', 17, k_GameTimer))
    emit(ABC('SELF', 17, 17, RK(k_ServerTime)))
    emit(ABC('CALL', 17, 2, 2))
    emit(ABC('GETTABLE', 18, 0, RK(k_lastDispatchTick)))
    emit(ABC('TEST', 18, 0, 0))
    emit_jmp('set_dispatch_tick')
    emit(ABC('SUB', 19, 17, 18))
    emit(ABC('LT', 1, 19, RK(k_zero)))
    emit_jmp('set_dispatch_tick')
    emit(ABC('LT', 1, 19, RK(k_dispatchCooldown)))
    emit_jmp('loop_cond')

    mark('set_dispatch_tick')
    emit(ABC('SETTABLE', 0, RK(k_lastDispatchTick), 17))

    # FogMgr:RebuildConnections()
    emit(ABx('GETGLOBAL', 17, k_FogMgr))
    emit(ABC('SELF', 17, 17, RK(k_RebuildConnections)))
    emit(ABC('CALL', 17, 2, 1))

    # tx, ty = FogMgr:Pos2Tile(pos.x, pos.y)
    emit(ABx('GETGLOBAL', 17, k_FogMgr))
    emit(ABC('SELF', 17, 17, RK(k_Pos2Tile)))
    emit(ABC('MOVE', 19, 15, 0))
    emit(ABC('MOVE', 20, 16, 0))
    emit(ABC('CALL', 17, 4, 3))

    # px, py = FogMgr:FindClosestAtViewCenter(tx, ty)
    emit(ABx('GETGLOBAL', 19, k_FogMgr))
    emit(ABC('SELF', 19, 19, RK(k_FindClosestAtViewCenter)))
    emit(ABC('MOVE', 21, 17, 0))
    emit(ABC('MOVE', 22, 18, 0))
    emit(ABC('CALL', 19, 4, 3))
    emit(ABC('TEST', 19, 0, 0))
    emit_jmp('loop_cond')
    emit(ABC('TEST', 20, 0, 0))
    emit_jmp('loop_cond')

    # GameServerLog("AutoFogTry", tostring(idx).."/"..tostring(#scouts), tostring(floor(px))..","..tostring(floor(py)), tostring(floor(pos.x))..","..tostring(floor(pos.y)))
    emit(ABx('GETGLOBAL', 21, k_GameServerLog))
    emit(ABx('LOADK', 22, k_AutoFogTry))
    emit(ABx('GETGLOBAL', 23, k_tostring))
    emit(ABC('MOVE', 24, 12, 0))
    emit(ABC('CALL', 23, 2, 2))
    emit(ABx('LOADK', 24, k_slash))
    emit(ABx('GETGLOBAL', 25, k_tostring))
    emit(ABC('MOVE', 26, 5, 0))
    emit(ABC('CALL', 25, 2, 2))
    emit(ABC('CONCAT', 23, 23, 25))

    emit(ABx('GETGLOBAL', 24, k_tostring))
    emit(ABx('GETGLOBAL', 25, k_math))
    emit(ABC('GETTABLE', 25, 25, RK(k_floor)))
    emit(ABC('MOVE', 26, 19, 0))
    emit(ABC('CALL', 25, 2, 2))
    emit(ABC('CALL', 24, 2, 2))
    emit(ABx('LOADK', 25, k_comma))
    emit(ABx('GETGLOBAL', 26, k_tostring))
    emit(ABx('GETGLOBAL', 27, k_math))
    emit(ABC('GETTABLE', 27, 27, RK(k_floor)))
    emit(ABC('MOVE', 28, 20, 0))
    emit(ABC('CALL', 27, 2, 2))
    emit(ABC('CALL', 26, 2, 2))
    emit(ABC('CONCAT', 24, 24, 26))

    emit(ABx('GETGLOBAL', 25, k_tostring))
    emit(ABx('GETGLOBAL', 26, k_math))
    emit(ABC('GETTABLE', 26, 26, RK(k_floor)))
    emit(ABC('MOVE', 27, 15, 0))
    emit(ABC('CALL', 26, 2, 2))
    emit(ABC('CALL', 25, 2, 2))
    emit(ABx('LOADK', 26, k_comma))
    emit(ABx('GETGLOBAL', 27, k_tostring))
    emit(ABx('GETGLOBAL', 28, k_math))
    emit(ABC('GETTABLE', 28, 28, RK(k_floor)))
    emit(ABC('MOVE', 29, 16, 0))
    emit(ABC('CALL', 28, 2, 2))
    emit(ABC('CALL', 27, 2, 2))
    emit(ABC('CONCAT', 25, 25, 27))
    emit(ABC('CALL', 21, 5, 1))

    # self:ExploreFog(scout.idx, px, py)
    emit(ABC('SELF', 21, 0, RK(k_ExploreFog)))
    emit(ABC('MOVE', 23, 12, 0))
    emit(ABC('MOVE', 24, 19, 0))
    emit(ABC('MOVE', 25, 20, 0))
    emit(ABC('CALL', 21, 5, 1))
    emit_jmp('ret')

    mark('loop_cond')
    emit(ABC('TFORLOOP', 6, 0, 2))
    emit_jmp('loop_body')

    # If loop finished while autofog.on is OFF, mark autoFogStopped = true so we only recall once
    emit(ABx('GETGLOBAL', 17, k_eng))
    emit(ABC('GETTABLE', 17, 17, RK(k_GetCachePath)))
    emit(ABC('CALL', 17, 1, 2))
    emit(ABx('LOADK', 18, k_autofog_on))
    emit(ABC('CONCAT', 17, 17, 18))
    emit(ABx('GETGLOBAL', 18, k_Utils))
    emit(ABC('SELF', 18, 18, RK(k_FileExists)))
    emit(ABC('MOVE', 20, 17, 0))
    emit(ABC('CALL', 18, 3, 2))
    emit(ABC('TEST', 18, 0, 1))
    emit_jmp('ret')
    emit(ABC('LOADBOOL', 19, 1, 0))
    emit(ABC('SETTABLE', 0, RK(k_autoFogStopped), 19))

    mark('ret')
    emit(ABC('RETURN', 3, 2, 0))
    emit(ABC('RETURN', 0, 1, 0))

    for idx, target_label in fixups:
        target_idx = labels[target_label]
        sbx = target_idx - (idx + 1)
        asm[idx] = AsBx('JMP', 0, sbx)

    p1['code'] = base_code + asm
    p1['lines'] = base_lines + [last_ln] * len(asm)
    p1['stack'] = 32
    for loc in p1['locs']:
        if loc[0] in ('self', 'session', 'AllScouts', 'list'):
            loc[2] = len(p1['code']) - 1

    patched_scout = encode_ls(top, r.header, 'ScoutHandler.ls', len(raw_scout))
    return patched_scout