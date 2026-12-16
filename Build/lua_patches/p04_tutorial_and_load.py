# ==============================================================================
# PATCH GROUP 04: ANTI-STUCK TUTORIAL/RIFT GUARD & MULTI-BOX LOGIN TIMEOUT
# ==============================================================================
import copy
import struct
from .core_codec import (
    crypt_ls, Reader, Writer, OPNAMES, OPCODES,
    ABC, ABx, AsBx, RK, add_const, compile_lua_proto, encode_ls,
    proto_const_strs, find_proto, find_proto_index, replace_const,
)
from .p03_city_and_troops import get_cbh_auto_protos

def build_tutorial_and_load_patches(raw_tm, raw_glms, raw_slb=None, raw_pd=None, raw_gr=None):
    # =========================================================================
    # G. Patch TutorialMgr.ls (100% Automatic Stuck-Tutorial & RiftScenario Guard)
    #    1. TutorialMgr:AutoClearStuckTutorial():
    #       - Throttled to 1000ms; active when save/autotut.on exists
    #       - Suppresses & finishes Triggered tutorials (slg_2_towncenter_*, etc.)
    #       - Clears FTE tutorials immediately when CH Lv >= 2 (or stuck >= 6s at Lv1)
    #         while respecting Civilization Selection UI (AllUISelectCivilization)
    #       - Hides orphaned FTECover / Dialog / TutorialHitBox / DungeonDialog /
    #         TutorialSkipPage / Arraw and restores UI, Camera & SLG2 free camera
    #       - Auto-exits RiftScenario / Tutorial Scenario stages (Stage 8001 Canyon)
    #    2. TutorialMgr:StartTutorial wrapper: blocks Triggered tutorials & CH Lv2+
    #       FTE tutorials BEFORE DisableUIElementControl() ever runs.
    #    3. TutorialMgr:Update wrapper: ticks AutoClearStuckTutorial every second.
    # =========================================================================
    tm_dec = crypt_ls(raw_tm, 'TutorialMgr.ls', encrypt=False)
    tm_r   = Reader(tm_dec)
    tm_top = tm_r.proto()

    # --- G1. TutorialMgr:AutoClearStuckTutorial(self) ---
    # Safe Tag_114 ("tutorialVersion":"v2") implementation:
    # NEVER calls ForceEndTutorialTrigger (which loops FinishCurStep -> EnterNextStep -> C# NullRef -> ExitGame).
    # Uses pcall around Lilith's official ForceEndFTE("1") and FinishCurrentTriggerTutorial(true).
    p_tm_clear = compile_lua_proto(r"""
return function(self)
    if not GameLoadingMgr or not GameLoadingMgr.isLogicLoadingPhaseEnd then
        return
    end
    if not GameTimer or not GameTimer.ServerTime then
        return
    end
    local curTime = GameTimer:ServerTime()
    if type(curTime) ~= "number" or curTime <= 0 then
        return
    end

    local lastTick = self._autoTutTick
    if type(lastTick) == "number" and curTime >= lastTick and (curTime - lastTick) < 1000 then
        return
    end
    self._autoTutTick = curTime

    if not eng or not eng.GetCachePath or not Utils or not Utils.FileExists then
        return
    end
    local cPath = eng.GetCachePath()
    if type(cPath) ~= "string" or not Utils:FileExists(cPath .. "autotut.on") then
        return
    end

    if DebugConfig then
        DebugConfig.skipTutorial = true
    end
    if self.SetTriggerTutorialSuppress then
        pcall(self.SetTriggerTutorialSuppress, self, true)
    end

    -- Respect Civilization Selection screen first so starter civ choice is never interrupted
    if UIObjectManager and UIObjectManager.GetUIObject then
        local civNames = { "AllUISelectCivilization", "AllUISelectCivilization_cn", "AllUISelectCivilization_SLG" }
        for i = 1, #civNames do
            local cn = civNames[i]
            if not UIObjectManager.HasUIObject or UIObjectManager:HasUIObject(cn) then
                local cu = UIObjectManager:GetUIObject(cn)
                if cu and cu.IsOpen and cu:IsOpen() then
                    return
                end
            end
        end
    end

    local myChLv = 0
    if CityBuildHandler and CityBuildHandler.GetMyCity and CityBuildHandler:GetMyCity() and CityBuildHandler.GetMyCityLevel then
        local okLv, chLv = pcall(CityBuildHandler.GetMyCityLevel, CityBuildHandler)
        if okLv and type(chLv) == "number" then
            myChLv = chLv
        end
    end

    local clearedAny = false

    -- 0) Auto-dismiss full-screen feature-unlock, celebration, reward, age-up & IAP modals that cover the entire City
    if UIObjectManager and UIObjectManager.GetUIObject and UIHelper and UIHelper.CloseUI then
        local nf = (not UIObjectManager.HasUIObject or UIObjectManager:HasUIObject("NewFeaturesUnlockedPage")) and UIObjectManager:GetUIObject("NewFeaturesUnlockedPage") or nil
        if nf and nf.IsOpen and nf:IsOpen() then
            nf.canClick = true
            if type(nf.unlockItems) == "table" and nf.FlyFuncIconToDst then
                nf:FlyFuncIconToDst()
            end
            UIHelper:CloseUI("NewFeaturesUnlockedPage", nil, { animation = false, immediately = true })
            clearedAny = true
        end

        local dh = (not UIObjectManager.HasUIObject or UIObjectManager:HasUIObject("DeerHunterUnlockedPage")) and UIObjectManager:GetUIObject("DeerHunterUnlockedPage") or nil
        if dh and dh.IsOpen and dh:IsOpen() then
            dh.canClick = true
            if type(dh.unlockItems) == "table" and dh.FlyFuncIconToDst then
                dh:FlyFuncIconToDst()
            end
            UIHelper:CloseUI("DeerHunterUnlockedPage", nil, { animation = false, immediately = true })
            clearedAny = true
        end

        local popCloseList = {
            "NewFeaturesUnlockedPop",
            "LGFTEBlackBGText",
            "AllUIHeroCheckIn",
            "NewbieSighinGetHeroGachaPage",
            "NewbieSighinGetHeroPopup",
            "RoutineRewardsCollect",
            "RoutineRewardsCollect_SVIP",
            "UniversalRewardsCollect",
            "RewardsCollectMassive",
            "EventRewardsCollect",
            "AllUIAgeEvolution1",
            "AllUIAgeEvolution2",
            "VipUpgradePop",
            "AllUIIAPTrigger",
            "AllUIIAPTriggerMainPage",
            "AllUIIAPTriggerMainPageNew",
            "AllUIIcebreakingTriggerMainPage",
            "AllUIBulletinBoardMainPage",
            "BulletinBoard",
            "battlePassPopWindow_LevelUp"
        }
        for i = 1, #popCloseList do
            local pName = popCloseList[i]
            local pu = (not UIObjectManager.HasUIObject or UIObjectManager:HasUIObject(pName)) and UIObjectManager:GetUIObject(pName) or nil
            if pu and pu.IsOpen and pu:IsOpen() then
                if pName == "NewFeaturesUnlockedPop" and type(pu.reachTragetCallback) == "function" then
                    pu.reachTragetCallback()
                end
                UIHelper:CloseUI(pName, nil, { animation = false, immediately = true })
            end
        end
    end

    -- 1) Active Triggered Tutorial -> finish safely WITHOUT ForceEndTutorialTrigger!
    if self.IsInTriggeredTutorial and self:IsInTriggeredTutorial() then
        local trigCfg = TutorialData and TutorialData.CurConfigName or nil
        if self.FinishCurrentTriggerTutorial then
            self:FinishCurrentTriggerTutorial(true)
        end
        if trigCfg and self.MarkSaveTriggerTutorialFinished then
            self:MarkSaveTriggerTutorialFinished(trigCfg)
        end
        clearedAny = true
        if GameServerLog then
            GameServerLog("AutoFogTut", "SKIP_TRIGGER", tostring(trigCfg), "")
        end
    end

    -- 1b) LGFteMgr v2 flows -> only act when an actual flow is running!
    if LGFteMgr and LGFteMgr.ClearRunningFlows and LGFteRuntime and LGFteRuntime._runtime and LGFteRuntime._runtime.GetSnapshot then
        local snap = LGFteRuntime._runtime:GetSnapshot()
        local hasActiveLgFlow = (snap and type(snap.flows) == "table" and #snap.flows > 0) or false
        if hasActiveLgFlow then
            local clearLgFte = (myChLv >= 2)
            if not clearLgFte then
                if type(self._lgFteOpenTick) == "number" and curTime >= self._lgFteOpenTick then
                    if (curTime - self._lgFteOpenTick) >= 8000 then
                        clearLgFte = true
                    end
                else
                    self._lgFteOpenTick = curTime
                end
            end
            if clearLgFte then
                self._lgFteOpenTick = nil
                LGFteMgr:ClearRunningFlows()
                clearedAny = true
            end
        else
            self._lgFteOpenTick = nil
        end
    end

    -- 2) Active FTE Tutorial -> clear immediately at CH Lv >= 2, or if stuck on the same CurStep for >= 10000ms at CH Lv 1.
    if self.IsInFTE and self:IsInFTE() then
        local doClearFte = (myChLv >= 2)
        if not doClearFte then
            local curStep = (TutorialData and TutorialData.CurStep) or -1
            if self._autoFteStep == curStep and type(self._autoFteStepTick) == "number" and curTime >= self._autoFteStepTick then
                if (curTime - self._autoFteStepTick) >= 10000 then
                    doClearFte = true
                end
            else
                self._autoFteStep = curStep
                self._autoFteStepTick = curTime
            end
        end

        if doClearFte then
            self._autoFteStep = nil
            self._autoFteStepTick = nil
            local fteCfg = TutorialData and TutorialData.CurConfigName or nil
            if self.ForceEndFTE then
                self:ForceEndFTE("1")
            end
            clearedAny = true
            if GameServerLog then
                GameServerLog("AutoFogTut", "SKIP_FTE", tostring(fteCfg), "")
            end
        end
    end

    -- 3) Orphaned Tutorial Cover / UI & Camera Restore
    if not clearedAny then
        local inTut = (self.IsInTutorial and self:IsInTutorial()) or false
        if (not inTut or myChLv >= 2) and UIObjectManager and UIObjectManager.GetUIObject then
            local orphNames = { "FTECover", "LGFTECover", "LGFTEDialog", "LGFTEBlackBGText", "TutorialSkipPage", "HunterUINew_FTE", "RushServerFTEMask" }
            for i = 1, #orphNames do
                local uo = UIObjectManager:GetUIObject(orphNames[i])
                if uo and uo.IsOpen and uo:IsOpen() then
                    clearedAny = true
                end
            end
        end
    end

    if clearedAny then
        if UIObjectManager and UIObjectManager.GetUIObject then
            local hideList = { "FTECover", "LGFTECover", "LGFTEDialog", "LGFTEBlackBGText", "Dialog", "TutorialHitBox", "DungeonDialog", "TutorialSkipPage", "Arraw", "StoryConversation", "HunterUINew_FTE", "RushServerFTEMask" }
            for i = 1, #hideList do
                local hName = hideList[i]
                local uo = UIObjectManager:GetUIObject(hName)
                if uo and uo.IsOpen and uo:IsOpen() then
                    if UIHelper and UIHelper.CloseUI then
                        UIHelper:CloseUI(hName, nil, { animation = false, immediately = true })
                    elseif uo.HideUI then
                        uo:HideUI()
                    end
                end
            end
        end
        if self.EnableUIElementControl then self:EnableUIElementControl() end
        if self.SetCameraEnable then self:SetCameraEnable(true) end
        if self.SetMapEnableClick then self:SetMapEnableClick(true) end
        if SubGameSLG2Handler and SubGameSLG2Handler.SetCameraFreeOperation then
            SubGameSLG2Handler:SetCameraFreeOperation(true)
        end
    end

    -- 4) Active RiftScenario / Tutorial Scenario Auto-Exit (unless autorift_push.on is active)
    if Utils:FileExists(cPath .. "autorift_push.on") then
        return
    end
    if ScenarioMgr and ScenarioMgr.IsInScenarioMode and ScenarioMgr:IsInScenarioMode() then
        local isRift = (ScenarioMgr.IsRiftStage and ScenarioMgr:IsRiftStage()) or false
        local isTutStage = false
        if not isRift and ScenarioHandler and ScenarioHandler.IsTutorialStage and ScenarioMgr.currentCfgId then
            local okTs, resTs = pcall(ScenarioHandler.IsTutorialStage, ScenarioHandler, ScenarioMgr.currentCfgId)
            isTutStage = (okTs and resTs) or false
        end
        if isRift or isTutStage then
            local rTick = self._autoExitRiftTick
            if type(rTick) == "number" and curTime >= rTick and (curTime - rTick) < 4000 then
                return
            end
            self._autoExitRiftTick = curTime
            if ScenarioHandler and ScenarioHandler.SaveRiftScenarioLocalData then
                pcall(ScenarioHandler.SaveRiftScenarioLocalData, ScenarioHandler, {
                    HasTriggeredFirstLevelTut = true,
                    HasTriggeredAutoSkill = true,
                    HasTriggeredSpeedUp = true,
                    IsAutoSkill = true,
                    IsSpeedUp = true
                })
            end
            local sess = ScenarioData and ScenarioData.RunningDungeonSession
            local hudOpen = false
            if UIObjectManager and UIObjectManager.GetUIObject then
                local chud = UIObjectManager:GetUIObject("CanyonLevelHUD")
                hudOpen = (chud and chud.IsOpen and chud:IsOpen()) or false
            end
            if sess and hudOpen and ScenarioMgr.TryExitRiftScenarioFromHud then
                pcall(ScenarioMgr.TryExitRiftScenarioFromHud, ScenarioMgr)
            elseif ScenarioMgr.ExitRiftScenarioFromDefeatPage then
                pcall(ScenarioMgr.ExitRiftScenarioFromDefeatPage, ScenarioMgr)
            elseif ScenarioMgr.ExitScenarioMode then
                pcall(ScenarioMgr.ExitScenarioMode, ScenarioMgr)
            end
            if GameServerLog then
                pcall(GameServerLog, "AutoFogTut", "EXIT_RIFT", tostring(ScenarioMgr.currentCfgId), "")
            end
        end
    end
end
""", '@TM_AutoClear.lua')
    p_tm_clear['src'] = tm_top['protos'][-1]['src']

    # --- G2. TutorialMgr:StartTutorial(self, cfgName, tutType, startStep) Wrapper ---
    p_tm_start = {
        'src': tm_top['protos'][-1]['src'],
        'line': 3925, 'last': 3980,
        'nups': 0, 'params': 4, 'vararg': 0, 'stack': 20,
        'code': [], 'consts': [], 'protos': [],
        'lines': [], 'locs': [], 'upvs': []
    }
    ks_eng                        = add_const(p_tm_start, 'eng')
    ks_GetCachePath               = add_const(p_tm_start, 'GetCachePath')
    ks_Utils                      = add_const(p_tm_start, 'Utils')
    ks_FileExists                 = add_const(p_tm_start, 'FileExists')
    ks_autotut_on                 = add_const(p_tm_start, 'autotut.on')
    ks_DebugConfig                = add_const(p_tm_start, 'DebugConfig')
    ks_skipTutorial               = add_const(p_tm_start, 'skipTutorial')
    ks_SetTriggerTutorialSuppress = add_const(p_tm_start, 'SetTriggerTutorialSuppress')
    ks_TutorialData               = add_const(p_tm_start, 'TutorialData')
    ks_TutorialTypeEnum           = add_const(p_tm_start, 'TutorialTypeEnum')
    ks_TRIGGERED                  = add_const(p_tm_start, 'TRIGGERED')
    ks_FTE                        = add_const(p_tm_start, 'FTE')
    ks_MarkSaveTriggerTutFinished = add_const(p_tm_start, 'MarkSaveTriggerTutorialFinished')
    ks_CityBuildHandler           = add_const(p_tm_start, 'CityBuildHandler')
    ks_GetMyCity                  = add_const(p_tm_start, 'GetMyCity')
    ks_GetMyCityLevel             = add_const(p_tm_start, 'GetMyCityLevel')
    ks_ForceEndFTE                = add_const(p_tm_start, 'ForceEndFTE')
    ks_EnableUIElementControl     = add_const(p_tm_start, 'EnableUIElementControl')
    ks_SetCameraEnable            = add_const(p_tm_start, 'SetCameraEnable')
    ks_SetMapEnableClick          = add_const(p_tm_start, 'SetMapEnableClick')
    ks_OrigStartTutorial          = add_const(p_tm_start, '_OrigStartTutorial')
    ks_GameServerLog              = add_const(p_tm_start, 'GameServerLog')
    ks_AutoFogTut                 = add_const(p_tm_start, 'AutoFogTut')
    ks_BLOCK_TRIGGER              = add_const(p_tm_start, 'BLOCK_TRIGGER')
    ks_BLOCK_FTE                  = add_const(p_tm_start, 'BLOCK_FTE')
    ks_tostring                   = add_const(p_tm_start, 'tostring')
    ks_str1                       = add_const(p_tm_start, '1')
    ks_empty                      = add_const(p_tm_start, '')
    ks_two                        = add_const(p_tm_start, 2.0)

    asm_ms, lbl_ms, fix_ms = [], {}, []
    def emit_ms(ins): asm_ms.append(ins)
    def jmp_ms(lbl):
        fix_ms.append((len(asm_ms), lbl))
        asm_ms.append(0)
    def mark_ms(lbl): lbl_ms[lbl] = len(asm_ms)

    emit_ms(ABx('GETGLOBAL', 4, ks_eng))
    emit_ms(ABC('TEST', 4, 0, 0))
    jmp_ms('call_orig_ms')
    emit_ms(ABC('GETTABLE', 4, 4, RK(ks_GetCachePath)))
    emit_ms(ABC('TEST', 4, 0, 0))
    jmp_ms('call_orig_ms')
    emit_ms(ABC('CALL', 4, 1, 2))
    emit_ms(ABC('TEST', 4, 0, 0))
    jmp_ms('call_orig_ms')

    emit_ms(ABx('GETGLOBAL', 5, ks_Utils))
    emit_ms(ABC('SELF', 5, 5, RK(ks_FileExists)))
    emit_ms(ABC('MOVE', 7, 4, 0))
    emit_ms(ABx('LOADK', 8, ks_autotut_on))
    emit_ms(ABC('CONCAT', 7, 7, 8))
    emit_ms(ABC('CALL', 5, 3, 2))
    emit_ms(ABC('TEST', 5, 0, 0))
    jmp_ms('call_orig_ms')

    emit_ms(ABx('GETGLOBAL', 5, ks_DebugConfig))
    emit_ms(ABC('TEST', 5, 0, 0))
    jmp_ms('after_dbg_ms')
    emit_ms(ABC('LOADBOOL', 6, 1, 0))
    emit_ms(ABC('SETTABLE', 5, RK(ks_skipTutorial), 6))
    mark_ms('after_dbg_ms')

    emit_ms(ABC('GETTABLE', 5, 0, RK(ks_SetTriggerTutorialSuppress)))
    emit_ms(ABC('TEST', 5, 0, 0))
    jmp_ms('after_supp_ms')
    emit_ms(ABC('SELF', 5, 0, RK(ks_SetTriggerTutorialSuppress)))
    emit_ms(ABC('LOADBOOL', 7, 1, 0))
    emit_ms(ABC('CALL', 5, 3, 1))
    mark_ms('after_supp_ms')

    emit_ms(ABx('GETGLOBAL', 5, ks_TutorialData))
    emit_ms(ABC('TEST', 5, 0, 0))
    jmp_ms('call_orig_ms')
    emit_ms(ABC('GETTABLE', 5, 5, RK(ks_TutorialTypeEnum)))
    emit_ms(ABC('TEST', 5, 0, 0))
    jmp_ms('call_orig_ms')

    # If tutType == TRIGGERED -> mark finished, log & return before DisableUIElementControl
    emit_ms(ABC('GETTABLE', 6, 5, RK(ks_TRIGGERED)))
    emit_ms(ABC('EQ', 0, 2, 6))
    jmp_ms('chk_fte_ms')
    emit_ms(ABC('TEST', 1, 0, 0))
    jmp_ms('log_blk_trig_ms')
    emit_ms(ABC('GETTABLE', 7, 0, RK(ks_MarkSaveTriggerTutFinished)))
    emit_ms(ABC('TEST', 7, 0, 0))
    jmp_ms('log_blk_trig_ms')
    emit_ms(ABC('SELF', 7, 0, RK(ks_MarkSaveTriggerTutFinished)))
    emit_ms(ABC('MOVE', 9, 1, 0))
    emit_ms(ABC('CALL', 7, 3, 1))

    mark_ms('log_blk_trig_ms')
    emit_ms(ABx('GETGLOBAL', 7, ks_GameServerLog))
    emit_ms(ABx('LOADK', 8, ks_AutoFogTut))
    emit_ms(ABx('LOADK', 9, ks_BLOCK_TRIGGER))
    emit_ms(ABx('GETGLOBAL', 10, ks_tostring))
    emit_ms(ABC('MOVE', 11, 1, 0))
    emit_ms(ABC('CALL', 10, 2, 2))
    emit_ms(ABx('LOADK', 11, ks_empty))
    emit_ms(ABC('CALL', 7, 5, 1))
    emit_ms(ABC('RETURN', 0, 1, 0))

    # If tutType == FTE and CH Lv >= 2 -> ForceEndFTE('1'), restore UI/Camera & return
    mark_ms('chk_fte_ms')
    emit_ms(ABC('GETTABLE', 6, 5, RK(ks_FTE)))
    emit_ms(ABC('EQ', 0, 2, 6))
    jmp_ms('call_orig_ms')
    emit_ms(ABx('GETGLOBAL', 7, ks_CityBuildHandler))
    emit_ms(ABC('TEST', 7, 0, 0))
    jmp_ms('call_orig_ms')
    emit_ms(ABC('SELF', 8, 7, RK(ks_GetMyCity)))
    emit_ms(ABC('CALL', 8, 2, 2))
    emit_ms(ABC('TEST', 8, 0, 0))
    jmp_ms('call_orig_ms')
    emit_ms(ABC('SELF', 8, 7, RK(ks_GetMyCityLevel)))
    emit_ms(ABC('CALL', 8, 2, 2))
    emit_ms(ABC('TEST', 8, 0, 0))
    jmp_ms('call_orig_ms')
    emit_ms(ABC('LT', 1, 8, RK(ks_two)))
    jmp_ms('call_orig_ms')

    emit_ms(ABC('GETTABLE', 9, 0, RK(ks_ForceEndFTE)))
    emit_ms(ABC('TEST', 9, 0, 0))
    jmp_ms('after_fefte_ms')
    emit_ms(ABC('SELF', 9, 0, RK(ks_ForceEndFTE)))
    emit_ms(ABx('LOADK', 11, ks_str1))
    emit_ms(ABC('CALL', 9, 3, 1))
    mark_ms('after_fefte_ms')

    emit_ms(ABC('GETTABLE', 9, 0, RK(ks_EnableUIElementControl)))
    emit_ms(ABC('TEST', 9, 0, 0))
    jmp_ms('after_en_ui_ms')
    emit_ms(ABC('SELF', 9, 0, RK(ks_EnableUIElementControl)))
    emit_ms(ABC('CALL', 9, 2, 1))
    mark_ms('after_en_ui_ms')

    emit_ms(ABC('GETTABLE', 9, 0, RK(ks_SetCameraEnable)))
    emit_ms(ABC('TEST', 9, 0, 0))
    jmp_ms('after_en_cam_ms')
    emit_ms(ABC('SELF', 9, 0, RK(ks_SetCameraEnable)))
    emit_ms(ABC('LOADBOOL', 11, 1, 0))
    emit_ms(ABC('CALL', 9, 3, 1))
    mark_ms('after_en_cam_ms')

    emit_ms(ABC('GETTABLE', 9, 0, RK(ks_SetMapEnableClick)))
    emit_ms(ABC('TEST', 9, 0, 0))
    jmp_ms('after_en_map_ms')
    emit_ms(ABC('SELF', 9, 0, RK(ks_SetMapEnableClick)))
    emit_ms(ABC('LOADBOOL', 11, 1, 0))
    emit_ms(ABC('CALL', 9, 3, 1))
    mark_ms('after_en_map_ms')

    emit_ms(ABx('GETGLOBAL', 9, ks_GameServerLog))
    emit_ms(ABx('LOADK', 10, ks_AutoFogTut))
    emit_ms(ABx('LOADK', 11, ks_BLOCK_FTE))
    emit_ms(ABx('GETGLOBAL', 12, ks_tostring))
    emit_ms(ABC('MOVE', 13, 1, 0))
    emit_ms(ABC('CALL', 12, 2, 2))
    emit_ms(ABx('LOADK', 13, ks_empty))
    emit_ms(ABC('CALL', 9, 5, 1))
    emit_ms(ABC('RETURN', 0, 1, 0))

    mark_ms('call_orig_ms')
    emit_ms(ABC('SELF', 4, 0, RK(ks_OrigStartTutorial)))
    emit_ms(ABC('MOVE', 6, 1, 0))
    emit_ms(ABC('MOVE', 7, 2, 0))
    emit_ms(ABC('MOVE', 8, 3, 0))
    emit_ms(ABC('TAILCALL', 4, 5, 0))
    emit_ms(ABC('RETURN', 4, 0, 0))
    emit_ms(ABC('RETURN', 0, 1, 0))

    for idx_f, lbl_f in fix_ms:
        asm_ms[idx_f] = AsBx('JMP', 0, lbl_ms[lbl_f] - (idx_f + 1))
    p_tm_start['code']  = asm_ms
    p_tm_start['lines'] = [3940] * len(asm_ms)

    # --- G2b. TutorialMgr:AutoOnboardingCivTick(self, fTick) ---
    p_tm_civ = compile_lua_proto(r"""
return function(self, fTick)
    if not eng or not eng.GetCachePath or not UIObjectManager or not UIObjectManager.GetUIObject then
        return
    end
    local cPath = eng.GetCachePath()
    if type(cPath) ~= "string" then
        return
    end
    if not Utils or not Utils.FileExists or not Utils:FileExists(cPath .. "autotut.on") then
        return
    end

    local tickNow = tonumber(fTick) or 0

    -- 1. Auto-skip intro CG video immediately (VideoPlayPanel -> OnCloseClick / Close -> EVENT_VIDEO_FINISHED)
    local vp = UIObjectManager:GetUIObject("VideoPlayPanel")
    if vp and vp.IsOpen and vp:IsOpen() then
        local lastSkip = self._vpLastSkipTick or -99
        if tickNow < lastSkip or (tickNow - lastSkip) >= 1 then
            self._vpLastSkipTick = tickNow
            pcall(function()
                if vp.OnCloseClick then
                    vp:OnCloseClick()
                elseif vp.Close then
                    vp:Close(true, "completed")
                end
                if UIHelper and UIHelper.CloseUI then
                    UIHelper:CloseUI("VideoPlayPanel", nil, { animation = false, immediately = true })
                end
            end)
            if not self._vpSkipLogged and GameServerLog then
                self._vpSkipLogged = true
                pcall(GameServerLog, "AutoFogTut", "SKIP_CG_VIDEO", "1", "")
            end
        end
        return
    else
        self._vpOpenTick = nil
        self._vpSkipLogged = nil
    end

    -- 2. Auto-advance SLG2 Welcome screen if shown on new kingdoms
    local slgWel = UIObjectManager:GetUIObject("AllUISLGWelcome")
    if slgWel and slgWel.IsOpen and slgWel:IsOpen() then
        local lastWel = self._slgWelTick or -99
        if tickNow < lastWel or (tickNow - lastWel) >= 1 then
            self._slgWelTick = tickNow
            pcall(function()
                if slgWel.AllUISLGWelcome_PrivacyChooseBox and UnityEngine and UnityEngine.UI and UnityEngine.UI.Toggle then
                    local tog = slgWel.AllUISLGWelcome_PrivacyChooseBox:GetComponent(UnityEngine.UI.Toggle)
                    if tog then tog.isOn = true end
                end
                if slgWel.OnClickBtnGoto then
                    slgWel:OnClickBtnGoto()
                end
            end)
        end
        return
    end

    -- 3. Auto-select & confirm Starter Civilization on brand-new accounts (isChangeMode == false)
    local civNames = { "AllUISelectCivilization", "AllUISelectCivilization_cn", "AllUISelectCivilization_SLG" }
    for i = 1, #civNames do
        local civUi = UIObjectManager:GetUIObject(civNames[i])
        if civUi and civUi.IsOpen and civUi:IsOpen() then
            if civUi.isChangeMode or civUi.callonchoose then
                return
            end

            local targetCivId = 6
            if io and io.open then
                local cf = io.open(cPath .. "autociv.cfg", "rb")
                if cf then
                    local rawLine = cf:read("*l")
                    cf:close()
                    local parsedCiv = tonumber(rawLine)
                    if parsedCiv and parsedCiv >= 1 then
                        targetCivId = math.floor(parsedCiv)
                    end
                end
            end

            pcall(function()
                if civUi.AllUISelectCivilization_PrivacyChooseBox and UnityEngine and UnityEngine.UI and UnityEngine.UI.Toggle then
                    local tog = civUi.AllUISelectCivilization_PrivacyChooseBox:GetComponent(UnityEngine.UI.Toggle)
                    if tog then tog.isOn = true end
                end
            end)

            local targetIdx = 1
            if civUi.GetIndexOfCivi then
                local okIdx, foundIdx = pcall(civUi.GetIndexOfCivi, civUi, targetCivId)
                if okIdx and type(foundIdx) == "number" and foundIdx >= 1 then
                    local maxSz = tonumber(civUi.civisize) or 99
                    if foundIdx <= maxSz then
                        targetIdx = foundIdx
                    end
                end
            end

            local curStatus = tonumber(civUi.status) or 1
            local welStatus = tonumber(civUi.STATUS_WELCOME) or 1
            local waitStatus = tonumber(civUi.STATUS_WAIT_CONFIRM) or 5

            if curStatus == welStatus or civUi.curSelectIndex ~= targetIdx then
                local lastSel = self._autoCivSelTick or -99
                if tickNow < lastSel or (tickNow - lastSel) >= 1 then
                    self._autoCivSelTick = tickNow
                    self._autoCivReadyTick = tickNow + 1
                    pcall(function()
                        if type(civUi.Select) == "function" then
                            civUi.Select(targetIdx)
                        end
                    end)
                end
                return
            end

            local readyAt = self._autoCivReadyTick or (tickNow + 1)
            if tickNow >= readyAt then
                local lastCh = self._autoCivChooseTick or -99
                if tickNow < lastCh or (tickNow - lastCh) >= 2 then
                    self._autoCivChooseTick = tickNow
                    pcall(function()
                        civUi.curSelectIndex = targetIdx
                        civUi.status = waitStatus
                        if type(civUi.Choose) == "function" then
                            civUi.Choose()
                        end
                    end)
                    if GameServerLog then
                        pcall(GameServerLog, "AutoFogTut", "AUTO_CHOOSE_CIV", tostring(targetCivId), tostring(targetIdx))
                    end
                end
            end
            return
        end
    end
end
""", '@TM_AutoCiv.lua')
    p_tm_civ['src'] = tm_top['protos'][-1]['src']

    # --- G3. TutorialMgr:Update(self, dt) Wrapper ---
    p_tm_upd = compile_lua_proto(r"""
return function(self, dt)
    local nowMs = GameTimer and GameTimer.ServerTime and GameTimer:ServerTime()
    local runSub = false
    local runFastCiv = false
    local loadingEnd = (GameLoadingMgr and GameLoadingMgr.isLogicLoadingPhaseEnd == true) or false
    local hasCity = (CityBuildHandler and CityBuildHandler.GetMyCity and CityBuildHandler:GetMyCity() ~= nil) or false
    local inFastOnboarding = false
    if loadingEnd and not _G.__rok_tasks_paused then
        if self.IsInFTE and self:IsInFTE() then
            inFastOnboarding = true
        elseif UIObjectManager and UIObjectManager.GetUIObject then
            local vpObj = UIObjectManager:GetUIObject("VideoPlayPanel")
            local welObj = UIObjectManager:GetUIObject("AllUISLGWelcome")
            local civObj = UIObjectManager:GetUIObject("AllUISelectCivilization")
            if (vpObj and vpObj.IsOpen and vpObj:IsOpen())
                or (welObj and welObj.IsOpen and welObj:IsOpen())
                or (civObj and civObj.IsOpen and civObj:IsOpen()) then
                inFastOnboarding = true
            end
        end
    end

    if type(nowMs) == "number" and nowMs > 0 then
        if not self._tmSubMs or nowMs < self._tmSubMs or (nowMs - self._tmSubMs) >= 500 then
            self._tmSubMs = nowMs
            runSub = true
        end
        if inFastOnboarding and (not self._tmCivFastMs or nowMs < self._tmCivFastMs or (nowMs - self._tmCivFastMs) >= 160) then
            self._tmCivFastMs = nowMs
            runFastCiv = true
        end
    else
        local stepDt = tonumber(dt) or 0.033
        local acc = (self._tmSubDt or 0) + stepDt
        if acc >= 0.5 then
            self._tmSubDt = 0
            runSub = true
        else
            self._tmSubDt = acc
        end
        if inFastOnboarding then
            local accC = (self._tmCivFastDt or 0) + stepDt
            if accC >= 0.16 then
                self._tmCivFastDt = 0
                runFastCiv = true
            else
                self._tmCivFastDt = accC
            end
        end
    end

    if runFastCiv and (not runSub) and (not _G.__rok_tasks_paused) and self.AutoOnboardingCivTick then
        local cTick = (self._civFastCnt or 0) + 1
        self._civFastCnt = cTick
        pcall(self.AutoOnboardingCivTick, self, cTick)
    end

    if runSub then
        local fTick = (self._fpsCapSubCnt or 0) + 1
        self._fpsCapSubCnt = fTick
        -- Unified Lua IPC Flag Cache: caches Utils:FileExists("...*.on") for 3.0s in RAM
        -- Cuts Sandboxie SbieDrv.sys kernel filesystem syscalls by >90% across all 15 bot modules!
        if fTick == 1 and Utils and Utils.FileExists and not _G.__rok_fe_wrapped then
            _G.__rok_fe_wrapped = true
            local origFE = Utils.FileExists
            local feCache = {}
            Utils.FileExists = function(uSelf, pArg)
                local p = (type(uSelf) == "string") and uSelf or pArg
                if type(p) == "string" and #p > 3 and string.sub(p, -3) == ".on" then
                    local nowC = os and os.clock and os.clock() or 0
                    local ent = feCache[p]
                    if ent and (nowC - ent.t) < 3.0 and nowC >= ent.t then
                        return ent.v
                    end
                    local okF, vRes = pcall(origFE, uSelf, pArg)
                    local bVal = (okF and vRes == true) and true or false
                    feCache[p] = { t = nowC, v = bVal }
                    return bVal
                end
                return origFE(uSelf, pArg)
            end
        end

        local cPath = (eng and eng.GetCachePath and eng.GetCachePath()) or nil
        if fTick == 1 or (fTick % 20) == 0 then
            if type(cPath) == "string" and io and io.open then
                local ff = io.open(cPath .. "fps_cap.txt", "rb")
                if ff then
                    local fLine = ff:read("*l")
                    ff:close()
                    local tFps = tonumber(fLine) or 0
                    if tFps >= 4 and tFps <= 240 then
                        self._cachedTargetFps = tFps
                    else
                        self._cachedTargetFps = 0
                    end
                end
                local wf = io.open(cPath .. "win_size_lock.txt", "rb")
                if wf then
                    local wLine = wf:read("*l") or ""
                    wf:close()
                    local lw, lh = string.match(wLine, "(%d+)|(%d+)")
                    lw, lh = tonumber(lw) or 0, tonumber(lh) or 0
                    if lw >= 320 and lh >= 180 then
                        _G.__rok_locked_win_w = lw
                        _G.__rok_locked_win_h = lh
                        local gsh = rawget(_G, "GameSettingHandler")
                        if type(gsh) == "table" and getmetatable(gsh) == nil then
                            gsh.UpdateFullScreen = function() end
                            gsh.PlayFullScreenAniamtion = function() end
                            gsh.UpdateFullScreenAniamtion = function() end
                        end
                        local cachedMb = _G.__rok_disabled_win_mb
                        if cachedMb then
                            pcall(function()
                                if (not Slua or not Slua.IsNull or not Slua.IsNull(cachedMb)) and cachedMb.enabled == true then
                                    cachedMb.enabled = false
                                end
                            end)
                        elseif not _G.__rok_win_mb_scanned then
                            _G.__rok_win_mb_scanned = true
                            if UnityEngine and UnityEngine.Object and UnityEngine.Object.FindObjectsOfType and UnityEngine.Behaviour and Slua and Slua.iter then
                                local arr = UnityEngine.Object.FindObjectsOfType(UnityEngine.Behaviour)
                                if arr then
                                    for mb in Slua.iter(arr) do
                                        if not Slua.IsNull(mb) then
                                            local s = tostring(mb)
                                            local tName = type(s) == "string" and (string.match(s, "%(([^%(%)]+)%)%s*$") or "") or ""
                                            if tName == "WindowsWrapper" or tName == "WindowsAPI" then
                                                _G.__rok_disabled_win_mb = mb
                                                if mb.enabled == true then
                                                    mb.enabled = false
                                                    if GameServerLog then pcall(GameServerLog, "AutoFogWinLock", "DISABLED_MB", s, "") end
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    else
                        _G.__rok_locked_win_w = nil
                        _G.__rok_locked_win_h = nil
                        if _G.__rok_disabled_win_mb then
                            pcall(function() _G.__rok_disabled_win_mb.enabled = true end)
                            _G.__rok_disabled_win_mb = nil
                        end
                    end
                else
                    _G.__rok_locked_win_w = nil
                    _G.__rok_locked_win_h = nil
                    if _G.__rok_disabled_win_mb then
                        pcall(function() _G.__rok_disabled_win_mb.enabled = true end)
                        _G.__rok_disabled_win_mb = nil
                    end
                end
            end
        end

        -- Determine boot vs post-boot/gate/manual state for FPS Inversion Fix
        local isBooting = (not loadingEnd) and (not hasCity)
        local atGate = false
        if GR_GameStates then
            local cs = GR_GameStates.m_curState
            if cs ~= nil and (cs == GR_GameStates.StateTapToStart or cs == GR_GameStates.StateWaitingSDK) then
                atGate = true
            end
        end
        local hasAutoTut = (type(cPath) == "string" and Utils and Utils.FileExists and Utils:FileExists(cPath .. "autotut.on") == true) or false
        local isManualAfterBoot = (not isBooting) and (not hasAutoTut)

        -- Safe Multi-Box Power Saver (ONLY after city entry / loading end / gate / manual):
        local cFps = self._cachedTargetFps or 0
        if (not isBooting or atGate) and cFps >= 4 and cFps <= 15 and UnityEngine and UnityEngine.Application then
            if hasCity then
                local inRift = (ScenarioMgr and ScenarioMgr.IsInScenarioMode and ScenarioMgr:IsInScenarioMode() == true) or false
                local isFoc = true
                pcall(function() isFoc = (UnityEngine.Application.isFocused == true) end)
                local desiredMode = inRift and 2 or (isFoc and 1 or 0)
                if self._lastBgFocusState ~= desiredMode then
                    self._lastBgFocusState = desiredMode
                    if desiredMode == 2 then
                        pcall(function() UnityEngine.Application.targetFrameRate = 30 end)
                    elseif desiredMode == 1 then
                        pcall(function() UnityEngine.Application.targetFrameRate = math.max(cFps, 30) end)
                    else
                        pcall(function() UnityEngine.Application.targetFrameRate = math.min(cFps, 5) end)
                    end
                end
            end
        end

        -- Lightest-possible graphics profile + audio mute (applied early & re-asserted every ~10s)
        if UnityEngine and UnityEngine.Application then
            local lightTick = (self._lightGfxCnt or 0) + 1
            self._lightGfxCnt = lightTick
            if lightTick == 1 or (lightTick % 20) == 0 then
                if hasCity and not self._lightGfxPresetDone then
                    self._lightGfxPresetDone = true
                    local okQ = false
                    if GameSettingHandler and GameSettingHandler.ChangeQuality then
                        okQ = pcall(GameSettingHandler.ChangeQuality, 0)
                    end
                    if Common and Common.SetQualitySettingShadowMode then pcall(Common.SetQualitySettingShadowMode, 0) end
                    if GameServerLog then pcall(GameServerLog, "AutoFogFps", "LIGHT_PRESET", tostring(okQ), tostring(cFps)) end
                end
                local QS = UnityEngine.QualitySettings
                if QS then
                    pcall(function() if QS.antiAliasing ~= 0 then QS.antiAliasing = 0 end end)
                    pcall(function() if QS.pixelLightCount ~= 0 then QS.pixelLightCount = 0 end end)
                    pcall(function() if QS.shadowDistance ~= 0 then QS.shadowDistance = 0 end end)
                    pcall(function() if QS.softParticles ~= false then QS.softParticles = false end end)
                    pcall(function() if QS.realtimeReflectionProbes ~= false then QS.realtimeReflectionProbes = false end end)
                    pcall(function() if QS.lodBias > 0.35 then QS.lodBias = 0.3 end end)
                    pcall(function() if QS.particleRaycastBudget > 4 then QS.particleRaycastBudget = 4 end end)
                    pcall(function() if QS.anisotropicFiltering ~= 0 then QS.anisotropicFiltering = 0 end end)
                    pcall(function() if QS.skinWeights ~= 1 then QS.skinWeights = 1 end end)
                    pcall(function() if QS.softVegetation ~= false then QS.softVegetation = false end end)
                    pcall(function() if QS.billboardsFaceCameraPosition ~= false then QS.billboardsFaceCameraPosition = false end end)
                end
                if UnityEngine.AudioListener then
                    pcall(function() if UnityEngine.AudioListener.volume ~= 0 then UnityEngine.AudioListener.volume = 0 end end)
                    pcall(function() if UnityEngine.AudioListener.pause ~= true then UnityEngine.AudioListener.pause = true end end)
                end
                pcall(function() if UnityEngine.Application.runInBackground ~= true then UnityEngine.Application.runInBackground = true end end)
            end

            -- Boot-FPS Inversion Fix:
            -- During active boot/loading (not isLogicLoadingPhaseEnd and not hasCity and not atGate),
            -- keep vSyncCount=0 and targetFrameRate=60 (NEVER 0/uncapped).
            -- Apply fps_cap.txt throttle once loadingEnd or hasCity or atGate or isManualAfterBoot.
            local wantFps = nil
            if isBooting and not atGate then
                wantFps = 60
            elseif (loadingEnd or hasCity or atGate or isManualAfterBoot) and cFps >= 4 and cFps <= 240 then
                wantFps = cFps
                if cFps <= 15 and hasCity then
                    local bm = self._lastBgFocusState
                    if bm == 2 then wantFps = 30 elseif bm == 1 then wantFps = math.max(cFps, 20) elseif bm == 0 then wantFps = math.min(cFps, 5) end
                end
            end
            if wantFps ~= nil then
                pcall(function()
                    if UnityEngine.QualitySettings and UnityEngine.QualitySettings.vSyncCount ~= 0 then
                        UnityEngine.QualitySettings.vSyncCount = 0
                    end
                    if UnityEngine.Application.targetFrameRate ~= wantFps then
                        local prevFps = UnityEngine.Application.targetFrameRate
                        UnityEngine.Application.targetFrameRate = wantFps
                        local nFix = (self._fpsFixCnt or 0) + 1
                        self._fpsFixCnt = nFix
                        if nFix <= 3 and GameServerLog then
                            pcall(GameServerLog, "AutoFogFps", "FIX", tostring(prevFps), tostring(wantFps))
                        end
                    end
                end)
            end
        end
        if CityBuildRssHandler and CityBuildRssHandler.PollPauseTasksFlag then
            pcall(CityBuildRssHandler.PollPauseTasksFlag, CityBuildRssHandler, nowMs)
        elseif eng and eng.GetCachePath and Utils and Utils.FileExists then
            local nowC = (os and os.clock and os.clock()) or 0
            local lastP = _G.__rok_pause_poll_c
            if type(lastP) ~= "number" or nowC < lastP or (nowC - lastP) >= 0.6 then
                _G.__rok_pause_poll_c = nowC
                local cPath = eng.GetCachePath()
                if type(cPath) == "string" and cPath ~= "" then
                    local isP = (Utils:FileExists(cPath .. "pause_tasks.on") == true)
                    local prevP = _G.__rok_tasks_paused
                    if prevP ~= isP then
                        _G.__rok_tasks_paused = isP
                        if GameServerLog and (isP or prevP == true) then
                            pcall(GameServerLog, "AutoFogBotControl", isP and "PAUSED" or "RESUMED", "1", "0")
                        end
                    end
                end
            end
        end
        if GameLoadingMgr and GameLoadingMgr.isLogicLoadingPhaseEnd and CityBuildHandler and CityBuildHandler.GetMyCity then
            local okMcF, mcNowF = pcall(CityBuildHandler.GetMyCity, CityBuildHandler)
            if okMcF and mcNowF then
                if CityBuildRssHandler and not CityBuildRssHandler.rssCaclTimerId and CityBuildRssHandler.StartRssCacl then
                    pcall(CityBuildRssHandler.StartRssCacl, CityBuildRssHandler)
                end
                if not CityBuildHandler.AutoBuildTick and self._cbh_AutoBuildTick then
                    CityBuildHandler.InspectRealBuilding   = CityBuildHandler.InspectRealBuilding   or self._cbh_InspectRealBuilding
                    CityBuildHandler.CanAutoBuildNew       = CityBuildHandler.CanAutoBuildNew       or self._cbh_CanAutoBuildNew
                    CityBuildHandler.PickAutoBuildPos      = CityBuildHandler.PickAutoBuildPos      or self._cbh_PickAutoBuildPos
                    CityBuildHandler.AutoArrangeCityLayout = CityBuildHandler.AutoArrangeCityLayout or self._cbh_AutoArrangeCityLayout
                    CityBuildHandler.SolveAutoBuildTarget  = CityBuildHandler.SolveAutoBuildTarget  or self._cbh_SolveAutoBuildTarget
                    CityBuildHandler.AutoSpeedupTick       = CityBuildHandler.AutoSpeedupTick       or self._cbh_AutoSpeedupTick
                    CityBuildHandler.AutoHealTick          = CityBuildHandler.AutoHealTick          or self._cbh_AutoHealTick
                    CityBuildHandler.AutoBuildTick         = self._cbh_AutoBuildTick
                    if GameServerLog then
                        pcall(GameServerLog, "AutoFogBuild", "ATTACH_FALLBACK", "OK", "0")
                    end
                end
            end
        end
        if CityBuildRssHandler and CityBuildRssHandler.AutoAccountOpsTick then
            local mcOps = nil
            if CityBuildHandler and CityBuildHandler.GetMyCity then
                local okMcO, resMcO = pcall(CityBuildHandler.GetMyCity, CityBuildHandler)
                if okMcO then mcOps = resMcO end
            end
            pcall(CityBuildRssHandler.AutoAccountOpsTick, CityBuildRssHandler, nowMs, mcOps)
        end
        if not _G.__rok_tasks_paused then
            if self.AutoOnboardingCivTick then
                pcall(self.AutoOnboardingCivTick, self, fTick)
            end
            if self.AutoClearStuckTutorial then
                pcall(self.AutoClearStuckTutorial, self)
            end
            if VipHandler and VipHandler.AutoCharSwitchTick then
                pcall(VipHandler.AutoCharSwitchTick, VipHandler, nowMs)
            end
            if not _G.__rok_pending_role_switch then
                if GameLoadingMgr and GameLoadingMgr.isLogicLoadingPhaseEnd and CityBuildHandler and CityBuildHandler.GetMyCity then
                    local okMc, myCityNow = pcall(CityBuildHandler.GetMyCity, CityBuildHandler)
                    if okMc and myCityNow then
                        if CityBuildHandler.AutoHealTick then
                            pcall(CityBuildHandler.AutoHealTick, CityBuildHandler, nowMs, myCityNow, false)
                        end
                        if CityBuildHandler.AutoBuildTick then
                            pcall(CityBuildHandler.AutoBuildTick, CityBuildHandler, nowMs, myCityNow)
                        elseif GameServerLog and (not self._abNilLogMs or (nowMs - self._abNilLogMs) >= 10000) then
                            self._abNilLogMs = nowMs
                            pcall(GameServerLog, "AutoFogBuildStat", "0/0", "0/1|0", "WAIT_PRE|Gate:ABT_NIL|0|0")
                        end
                        if TrainingHandler and TrainingHandler.AutoTrainTick then
                            pcall(TrainingHandler.AutoTrainTick, TrainingHandler, nowMs, myCityNow)
                        end
                        if TechniqueHandler and TechniqueHandler.AutoResearchTick then
                            pcall(TechniqueHandler.AutoResearchTick, TechniqueHandler, nowMs, myCityNow)
                        end
                    elseif GameServerLog and (not self._abNoCityMs or (nowMs - self._abNoCityMs) >= 10000) then
                        self._abNoCityMs = nowMs
                        pcall(GameServerLog, "AutoFogBuildStat", "0/0", "0/1|0", "WAIT_PRE|Gate:NO_MYCITY|0|0")
                    end
                elseif GameServerLog and GameLoadingMgr and GameLoadingMgr.isLogicLoadingPhaseEnd and (not self._abNoCbhMs or (nowMs - self._abNoCbhMs) >= 10000) then
                    self._abNoCbhMs = nowMs
                    pcall(GameServerLog, "AutoFogBuildStat", "0/0", "0/1|0", "WAIT_PRE|Gate:NO_CBH|0|0")
                end
                if not StageHandler and require and GameLoadingMgr and GameLoadingMgr.isLogicLoadingPhaseEnd then
                    if not self._mktReqTryMs or nowMs < self._mktReqTryMs or (nowMs - self._mktReqTryMs) >= 5000 then
                        self._mktReqTryMs = nowMs
                        local engM = eng
                        local cPathM = engM and engM.GetCachePath and engM.GetCachePath()
                        if cPathM and Utils and Utils.FileExists and Utils:FileExists(cPathM .. "automarket.on") then
                            pcall(require, "StageData")
                            pcall(require, "StageHandler")
                        end
                    end
                end
                if StageHandler and StageHandler.AutoMarketTick then
                    pcall(StageHandler.AutoMarketTick, StageHandler, nowMs)
                end
                if ScenarioHandler and ScenarioHandler.AutoRiftTick then
                    pcall(ScenarioHandler.AutoRiftTick, ScenarioHandler, nowMs, nil)
                end
                if HeroHandler and HeroHandler.AutoCommanderTick then
                    pcall(HeroHandler.AutoCommanderTick, HeroHandler, nowMs, nil)
                end
                if VipHandler and VipHandler.CoordAndMarketSnapTick then
                    pcall(VipHandler.CoordAndMarketSnapTick, VipHandler, nowMs)
                end
                if VipHandler and VipHandler.AutoUseItemTick then
                    pcall(VipHandler.AutoUseItemTick, VipHandler, nowMs)
                end
            end
        end
    end
    return self:_OrigUpdate(dt)
end
""", '@TM_Update.lua')
    p_tm_upd['src'] = tm_top['protos'][-1]['src']

    # Register on tm_top using scratch registers R19..R22 (preserving locals R0..R18!)
    tm_idx_clear = len(tm_top['protos'])
    tm_top['protos'].append(p_tm_clear)
    tm_idx_civ   = len(tm_top['protos'])
    tm_top['protos'].append(p_tm_civ)
    tm_idx_start = len(tm_top['protos'])
    tm_top['protos'].append(p_tm_start)
    tm_idx_upd   = len(tm_top['protos'])
    tm_top['protos'].append(p_tm_upd)

    ktm_TutorialMgr   = add_const(tm_top, 'TutorialMgr')
    ktm_AutoClear     = add_const(tm_top, 'AutoClearStuckTutorial')
    ktm_AutoCiv       = add_const(tm_top, 'AutoOnboardingCivTick')
    ktm_OrigStart     = add_const(tm_top, '_OrigStartTutorial')
    ktm_StartTutorial = add_const(tm_top, 'StartTutorial')
    ktm_OrigUpdate    = add_const(tm_top, '_OrigUpdate')
    ktm_Update        = add_const(tm_top, 'Update')

    tm_base_code  = tm_top['code'][:-1]
    tm_base_lines = tm_top['lines'][:-1]
    tm_last_ln    = tm_top['lines'][-1]
    tm_tail = [
        ABx('GETGLOBAL', 19, ktm_TutorialMgr),
        ABx('LOADK',     20, ktm_AutoClear),
        ABx('CLOSURE',   21, tm_idx_clear),
        ABC('SETTABLE',  19, 20, 21),

        ABx('LOADK',     20, ktm_AutoCiv),
        ABx('CLOSURE',   21, tm_idx_civ),
        ABC('SETTABLE',  19, 20, 21),

        ABx('LOADK',     20, ktm_OrigStart),
        ABx('LOADK',     21, ktm_StartTutorial),
        ABC('GETTABLE',  22, 19, 21),
        ABC('SETTABLE',  19, 20, 22),
        ABx('CLOSURE',   22, tm_idx_start),
        ABC('SETTABLE',  19, 21, 22),

        ABx('LOADK',     20, ktm_OrigUpdate),
        ABx('LOADK',     21, ktm_Update),
        ABC('GETTABLE',  22, 19, 21),
        ABC('SETTABLE',  19, 20, 22),
        ABx('CLOSURE',   22, tm_idx_upd),
        ABC('SETTABLE',  19, 21, 22),
    ]

    cbh_fallback_protos = get_cbh_auto_protos()
    if cbh_fallback_protos:
        cbh_fb_names = [
            '_cbh_InspectRealBuilding', '_cbh_CanAutoBuildNew', '_cbh_PickAutoBuildPos',
            '_cbh_AutoArrangeCityLayout', '_cbh_SolveAutoBuildTarget', '_cbh_AutoSpeedupTick',
            '_cbh_AutoHealTick', '_cbh_AutoBuildTick',
        ]
        tm_fb_src = tm_top['protos'][-1]['src']
        for fb_proto, fb_name in zip(cbh_fallback_protos, cbh_fb_names):
            fb_copy = copy.deepcopy(fb_proto)
            fb_copy['src'] = tm_fb_src
            fb_idx = len(tm_top['protos'])
            tm_top['protos'].append(fb_copy)
            k_fb = add_const(tm_top, fb_name)
            tm_tail.extend([
                ABx('LOADK',    20, k_fb),
                ABx('CLOSURE',  21, fb_idx),
                ABC('SETTABLE', 19, 20, 21),
            ])

    tm_tail.append(ABC('RETURN', 0, 1, 0))
    tm_top['code']  = tm_base_code + tm_tail
    tm_top['lines'] = tm_base_lines + [tm_last_ln] * len(tm_tail)
    tm_top['stack'] = max(tm_top['stack'], 25)
    for loc in tm_top['locs']:
        if loc[2] >= len(tm_base_code):
            loc[2] = len(tm_top['code']) - 1

    patched_tm = encode_ls(tm_top, tm_r.header, 'TutorialMgr.ls', len(raw_tm))

    # =========================================================================
    # H. Patch GameLoadingMgrStep.ls
    #    1) Raise CheckStepTimeOut default & minimum floor from 20s/1s -> 180,000ms (180s),
    #       and raise per-step timeouts (20s/40s/60s/100s -> 180s) + NetMessageMgr
    #       heartbeat timeout (15s -> 60s).
    #    2) Skip SHADER_WARMUP (mark Step_Done[Step.SHADER_WARMUP] = true immediately
    #       and skip LoadShaderWarmer() / WarmupNextStartupShaderVariant()).
    #    3) In Step DONE, auto-dismiss any stale timeout PopupDisconnect
    #       (where PlayerBanStr == nil and ErrorType == nil) once LoginMgr.isLoggedIn.
    # =========================================================================
    glms_dec = crypt_ls(raw_glms, 'GameLoadingMgrStep.ls', encrypt=False)
    glms_r   = Reader(glms_dec)
    glms_top = glms_r.proto()

    p_clear = find_proto(
        glms_top,
        required_strs=('CheckStepTimeOut', 'CLEAR_ALL_DATA', 'Step_Done'),
        required_nums=(40000.0,),
        label='GLMS:CLEAR_ALL_DATA',
    )
    replace_const(p_clear, 40000.0, 180000.0, label='GLMS:CLEAR_ALL_DATA')

    p_reg = find_proto(
        glms_top,
        required_strs=('PopupDisconnect', 'UserHandler', 'IsInTestGroup'),
        required_nums=(20000.0, 60000.0),
        label='GLMS:REGISITER_AND_LOGING',
    )
    replace_const(p_reg, 20000.0, 180000.0, label='GLMS:REGISITER_AND_LOGING_base')
    replace_const(p_reg, 60000.0, 180000.0, label='GLMS:REGISITER_AND_LOGING_ext')

    p_sdk = find_proto(
        glms_top,
        required_strs=('GET_SDK_USER_INFO', 'LC_COMMON_LOGIN_FAILED', 'sdk timeout'),
        required_nums=(20000.0,),
        label='GLMS:GET_SDK_USER_INFO',
    )
    replace_const(p_sdk, 20000.0, 180000.0, label='GLMS:GET_SDK_USER_INFO')

    p_res = find_proto(
        glms_top,
        required_strs=('CheckStepTimeOut', 'RES_CITY_LOAD_END', 'Step_Done'),
        required_nums=(100000.0,),
        label='GLMS:RES_CITY_LOAD_END',
    )
    replace_const(p_res, 100000.0, 180000.0, label='GLMS:RES_CITY_LOAD_END')

    p_hb = find_proto(
        glms_top,
        required_strs=('NetMessageMgr', 'TIMEOUT_INTERVAL', 'ResBankHandler'),
        required_nums=(15000.0,),
        recursive=True,
        label='GLMS:NetMessageMgr.TIMEOUT_INTERVAL',
    )
    replace_const(p_hb, 15000.0, 60000.0, label='GLMS:NetMessageMgr.TIMEOUT_INTERVAL')

    p_chk = find_proto(
        glms_top,
        required_strs=('curStepStartTime', 'eng', 'getSysTime', 'number'),
        forbidden_strs=('CheckStepTimeOut',),
        required_nums=(20000.0, 1000.0),
        label='GLMS:CheckStepTimeOut',
    )
    replace_const(p_chk, 20000.0, 180000.0, label='GLMS:CheckStepTimeOut_default')
    replace_const(p_chk, 1000.0, 180000.0, label='GLMS:CheckStepTimeOut_floor')

    # Skip SHADER_WARMUP start (LoadShaderWarmer) & update (WarmupNextStartupShaderVariant)
    p_sw_start = find_proto(
        glms_top,
        required_strs=('in GameLoadingMgr.Step.SHADER_WARMUP', 'LoadShaderWarmer'),
        label='GLMS:SHADER_WARMUP_Start',
    )
    assert OPNAMES[p_sw_start['code'][6] & 0x3F] == 'GETGLOBAL' and len(p_sw_start['code']) == 22, (
        f"Unexpected GLMS SHADER_WARMUP_Start layout: len={len(p_sw_start['code'])}"
    )
    ksw_flag = add_const(p_sw_start, '__rok_enable_shader_warmup')
    ksw_glm  = add_const(p_sw_start, 'GameLoadingMgr')
    ksw_sd   = add_const(p_sw_start, 'Step_Done')
    ksw_step = add_const(p_sw_start, 'Step')
    ksw_sw   = add_const(p_sw_start, 'SHADER_WARMUP')
    ksw_true = add_const(p_sw_start, True)
    sw_s_orig_len = len(p_sw_start['code'])
    sw_s_orig6 = p_sw_start['code'][6]
    sw_s_tail, sw_s_lbl, sw_s_fix = [], {'orig_7': 7, 'orig_17': 17}, []
    def emit_sws(ins): sw_s_tail.append(ins)
    def jmp_sws(lbl):
        sw_s_fix.append((len(sw_s_tail), lbl))
        sw_s_tail.append(0)
    def mark_sws(lbl): sw_s_lbl[lbl] = sw_s_orig_len + len(sw_s_tail)

    emit_sws(ABx('GETGLOBAL', 1, ksw_flag))
    emit_sws(ABC('TEST', 1, 0, 0))
    jmp_sws('skip_warmup')
    emit_sws(sw_s_orig6)
    jmp_sws('orig_7')
    mark_sws('skip_warmup')
    emit_sws(ABx('GETGLOBAL', 1, ksw_glm))
    emit_sws(ABC('TEST', 1, 0, 0))
    jmp_sws('orig_17')
    emit_sws(ABC('GETTABLE', 2, 1, RK(ksw_sd)))
    emit_sws(ABC('TEST', 2, 0, 0))
    jmp_sws('orig_17')
    emit_sws(ABC('GETTABLE', 3, 1, RK(ksw_step)))
    emit_sws(ABC('TEST', 3, 0, 0))
    jmp_sws('orig_17')
    emit_sws(ABC('GETTABLE', 3, 3, RK(ksw_sw)))
    emit_sws(ABC('TEST', 3, 0, 0))
    jmp_sws('orig_17')
    emit_sws(ABC('SETTABLE', 2, 3, RK(ksw_true)))
    jmp_sws('orig_17')
    emit_sws(ABC('RETURN', 0, 1, 0))
    for i_f, l_f in sw_s_fix:
        sw_s_tail[i_f] = AsBx('JMP', 0, sw_s_lbl[l_f] - (sw_s_orig_len + i_f + 1))
    p_sw_start['code'][6] = AsBx('JMP', 0, sw_s_orig_len - 7)
    p_sw_start['code'].extend(sw_s_tail)
    p_sw_start['lines'].extend([p_sw_start['lines'][-1]] * len(sw_s_tail))
    p_sw_start['stack'] = max(p_sw_start['stack'], 6)

    p_sw_upd = find_proto(
        glms_top,
        required_strs=('WarmupNextStartupShaderVariant', 'SHADER_WARMUP', 'Step_Done'),
        label='GLMS:SHADER_WARMUP_Update',
    )
    assert (
        OPNAMES[p_sw_upd['code'][0] & 0x3F] == 'GETGLOBAL'
        and OPNAMES[p_sw_upd['code'][8] & 0x3F] == 'GETUPVAL'
        and len(p_sw_upd['code']) == 55
    ), f"Unexpected GLMS SHADER_WARMUP_Update layout: len={len(p_sw_upd['code'])}"
    kswu_flag = add_const(p_sw_upd, '__rok_enable_shader_warmup')
    sw_u_orig_len = len(p_sw_upd['code'])
    sw_u_orig0 = p_sw_upd['code'][0]
    p_sw_upd['code'][0] = AsBx('JMP', 0, sw_u_orig_len - 1)
    sw_u_tail = [
        ABx('GETGLOBAL', 1, kswu_flag),               # [55]
        ABC('TEST', 1, 0, 0),                         # [56] if not __rok_enable_shader_warmup -> [008]
        AsBx('JMP', 0, 8 - (sw_u_orig_len + 3)),      # [57] -> [008] Step_Done[SHADER_WARMUP]=true; return true
        sw_u_orig0,                                   # [58] original [000]
        AsBx('JMP', 0, 1 - (sw_u_orig_len + 5)),      # [59] -> [001]
        ABC('RETURN', 0, 1, 0),                       # [60]
    ]
    p_sw_upd['code'].extend(sw_u_tail)
    p_sw_upd['lines'].extend([p_sw_upd['lines'][-1]] * len(sw_u_tail))
    p_sw_upd['stack'] = max(p_sw_upd['stack'], 4)

    p84 = find_proto(
        glms_top,
        required_strs=('ConnectingNetwork', 'StateManager', 'StateGlobal', 'curTypeLoading'),
        label='GLMS:DONE',
    )
    assert OPNAMES[p84['code'][41] & 0x3F] == 'RETURN' and len(p84['code']) == 43, (
        f"Unexpected GameLoadingMgrStep DONE tail: len={len(p84['code'])}"
    )
    kp84_UIHelper     = add_const(p84, 'UIHelper')
    kp84_CloseUI      = add_const(p84, 'CloseUI')
    kp84_PopupDisc    = add_const(p84, 'PopupDisconnect')
    kp84_StateMgr     = add_const(p84, 'StateManager')
    kp84_StateGlobal  = add_const(p84, 'StateGlobal')
    kp84_LoginMgr     = add_const(p84, 'LoginMgr')
    kp84_isLoggedIn   = add_const(p84, 'isLoggedIn')
    kp84_UIObjMgr     = add_const(p84, 'UIObjectManager')
    kp84_GetUIObj     = add_const(p84, 'GetUIObject')
    kp84_IsShow       = add_const(p84, 'IsShow')
    kp84_PlayerBanStr = add_const(p84, 'PlayerBanStr')
    kp84_ErrorType    = add_const(p84, 'ErrorType')

    p84_ret_idx = 30
    p84_tail = [
        ABx('GETGLOBAL', 2, kp84_LoginMgr),                  # [00] R2 = LoginMgr
        ABC('TEST',      2, 0, 0),                           # [01] if not R2 -> ret
        AsBx('JMP',      0, p84_ret_idx - 3),                # [02]
        ABC('GETTABLE',  2, 2, RK(kp84_isLoggedIn)),         # [03] R2 = R2.isLoggedIn
        ABC('TEST',      2, 0, 0),                           # [04] if not R2 -> ret
        AsBx('JMP',      0, p84_ret_idx - 6),                # [05]
        ABx('GETGLOBAL', 2, kp84_UIObjMgr),                  # [06] R2 = UIObjectManager
        ABC('TEST',      2, 0, 0),                           # [07] if not R2 -> ret
        AsBx('JMP',      0, p84_ret_idx - 9),                # [08]
        ABC('SELF',      2, 2, RK(kp84_GetUIObj)),           # [09] R3 = R2; R2 = R2.GetUIObject
        ABx('LOADK',     4, kp84_PopupDisc),                 # [10] R4 = 'PopupDisconnect'
        ABC('CALL',      2, 3, 2),                           # [11] R2 = pop
        ABC('TEST',      2, 0, 0),                           # [12] if not pop -> ret
        AsBx('JMP',      0, p84_ret_idx - 14),               # [13]
        ABC('SELF',      3, 2, RK(kp84_IsShow)),             # [14] R4 = pop; R3 = pop.IsShow
        ABC('CALL',      3, 2, 2),                           # [15] R3 = pop:IsShow()
        ABC('TEST',      3, 0, 0),                           # [16] if not R3 -> ret
        AsBx('JMP',      0, p84_ret_idx - 18),               # [17]
        ABC('GETTABLE',  3, 2, RK(kp84_PlayerBanStr)),       # [18] R3 = pop.PlayerBanStr
        ABC('TEST',      3, 0, 1),                           # [19] if R3 ~= nil -> ret
        AsBx('JMP',      0, p84_ret_idx - 21),               # [20]
        ABC('GETTABLE',  3, 2, RK(kp84_ErrorType)),          # [21] R3 = pop.ErrorType
        ABC('TEST',      3, 0, 1),                           # [22] if R3 ~= nil -> ret
        AsBx('JMP',      0, p84_ret_idx - 24),               # [23]
        ABx('GETGLOBAL', 3, kp84_UIHelper),                  # [24] R3 = UIHelper
        ABC('SELF',      3, 3, RK(kp84_CloseUI)),            # [25] R4 = UIHelper; R3 = CloseUI
        ABx('LOADK',     5, kp84_PopupDisc),                 # [26] R5 = 'PopupDisconnect'
        ABx('GETGLOBAL', 6, kp84_StateMgr),                  # [27] R6 = StateManager
        ABC('GETTABLE',  6, 6, RK(kp84_StateGlobal)),        # [28] R6 = StateManager.StateGlobal
        ABC('CALL',      3, 4, 1),                           # [29] UIHelper:CloseUI(...)
        ABC('RETURN',    1, 2, 0),                           # [30] return R1
        ABC('RETURN',    0, 1, 0),                           # [31]
    ]
    p84_last_ln = p84['lines'][41]
    p84['code']  = p84['code'][:41] + p84_tail
    p84['lines'] = p84['lines'][:41] + [p84_last_ln] * len(p84_tail)
    p84['stack'] = max(p84['stack'], 10)
    for loc in p84['locs']:
        if loc[2] >= 41:
            loc[2] = len(p84['code']) - 1

    _append_init_closure(glms_top, r"""
return function()
    local glm = rawget(_G, "GameLoadingMgr")
    if type(glm) ~= "table" then return end
    local function ensureBootLoadingFps()
        pcall(function()
            local loadingEnd = (glm and glm.isLogicLoadingPhaseEnd == true) or false
            local hasCity = (CityBuildHandler and CityBuildHandler.GetMyCity and CityBuildHandler:GetMyCity() ~= nil) or false
            if (not loadingEnd) and (not hasCity) then
                if GR_GameStates and GR_GameStates.StateWaitingSDK then
                    GR_GameStates.StateWaitingSDK._idleFpsCapped = nil
                end
                if UnityEngine then
                    if UnityEngine.QualitySettings then UnityEngine.QualitySettings.vSyncCount = 0 end
                    if UnityEngine.Application then UnityEngine.Application.targetFrameRate = 60 end
                end
            end
        end)
    end
    local function wrapStepTbl(tbl)
        if type(tbl) ~= "table" then return end
        local doneStep = glm.Step and glm.Step.DONE
        for k, fn in pairs(tbl) do
            if k ~= doneStep and type(fn) == "function" then
                tbl[k] = function(...)
                    ensureBootLoadingFps()
                    return fn(...)
                end
            end
        end
    end
    wrapStepTbl(glm.fun_FocusInStep)
    wrapStepTbl(glm.fun_UpdateStep)
end
""", '@GLMS_BootFpsRestore.lua')
    patched_glms = encode_ls(glms_top, glms_r.header, 'GameLoadingMgrStep.ls', len(raw_glms))

    # =========================================================================
    # I. Patch StartLoadingBar.ls
    #    Zero-delay splash & TapToStart + Boot-FPS 60 + cached win_size_lock:
    #    1) Wraps PlayVideo (+ PlaySplashVideo alias) and OnUpdateSplash to hide
    #       SplashVideo, mark PlaySplashVideo.PlayFinish = true, skip HLSVideoPlayer.Play
    #       and PlaySplashMusic, and avoid 1000ms+ splashvideo_moveout/movein fadeouts.
    #    2) Wraps ShowTapToStart to enforce 60 FPS during boot (never 0/uncapped),
    #       apply minimal headless graphics + audio mute, cache FindObjectsOfType
    #       for WindowsWrapper/WindowsAPI, skip _OrigShowTapToStart animation overhead,
    #       and invoke ResetTipsAndButton() + OnAnimationEnd() immediately (0ms delay).
    # =========================================================================
    if raw_slb is None:
        return patched_tm, patched_glms

    slb_dec = crypt_ls(raw_slb, 'StartLoadingBar.ls', encrypt=False)
    slb_r   = Reader(slb_dec)
    slb_top = slb_r.proto()

    # Signature sanity checks across Global & VN
    find_proto(slb_top, required_strs=('PlaySplashRandomValue', 'Canvas2/txt_BG/SplashVideo'), label='SLB:PlayVideo')
    find_proto(slb_top, required_strs=('Canvas2/txt_BG/SplashVideo/Splash/Click', 'LC_COMMON_MAIN_TAPTOSTART'), label='SLB:ShowTapToStart')
    find_proto(slb_top, required_strs=('splashvideo_moveout', 'splashvideo_movein'), label='SLB:OnUpdateSplash')
    find_proto(slb_top, required_strs=('ErrorMsgBox', 'txt_hint', 'txt_title', 'ErrorType', 'LC_COMMON_CONFIRM'), label='SLB:ShowErrorDialog')

    p_slb_install = compile_lua_proto(r"""
return function()
    local slb = rawget(_G, "StartLoadingBar")
    if type(slb) ~= "table" then
        return
    end

    local function hideSplashObjects(self)
        pcall(function()
            if UnityEngine and UnityEngine.GameObject and UnityEngine.GameObject.Find then
                local sv = UnityEngine.GameObject.Find("Canvas2/txt_BG/SplashVideo")
                if sv and (not Slua or not Slua.IsNull or not Slua.IsNull(sv)) then
                    if sv.gameObject and sv.gameObject.SetActive then
                        sv.gameObject:SetActive(false)
                    elseif sv.SetActive then
                        sv:SetActive(false)
                    end
                end
            end
        end)
        pcall(function()
            if self and self.splashVideoGO and (not Slua or not Slua.IsNull or not Slua.IsNull(self.splashVideoGO)) then
                if self.splashVideoGO.gameObject and self.splashVideoGO.gameObject.SetActive then
                    self.splashVideoGO.gameObject:SetActive(false)
                elseif self.splashVideoGO.SetActive then
                    self.splashVideoGO:SetActive(false)
                end
            end
        end)
        if self then
            self.isPlayingVideo = false
            self.splashvideo_moveout = nil
            self.splashvideo_movein = nil
            self.splashvideo_moveout_total = nil
            self.splashvideo_movein_total = nil
        end
        if eng and eng.LoadTable and eng.SaveTable then
            local okT, t = pcall(eng.LoadTable, "PlaySplashVideo")
            if not okT or type(t) ~= "table" then
                t = {}
            end
            t.PlayFinish = true
            pcall(eng.SaveTable, "PlaySplashVideo", t)
        end
    end

    local function applyBootGfxAndWinLock(isIdleGate)
        pcall(function()
            local loadingEnd = (GameLoadingMgr and GameLoadingMgr.isLogicLoadingPhaseEnd == true) or false
            local hasCity = (CityBuildHandler and CityBuildHandler.GetMyCity and CityBuildHandler:GetMyCity() ~= nil) or false
            local atGate = (isIdleGate == true)
            if GR_GameStates and GR_GameStates.m_curState ~= nil then
                local cs = GR_GameStates.m_curState
                if cs == GR_GameStates.StateWaitingSDK or (GR_GameStates.StateTapToStart ~= nil and cs == GR_GameStates.StateTapToStart) then
                    atGate = true
                end
            end

            if UnityEngine then
                if UnityEngine.QualitySettings then
                    local QS = UnityEngine.QualitySettings
                    pcall(function() QS.vSyncCount = 0 end)
                    pcall(function() QS.antiAliasing = 0 end)
                    pcall(function() QS.pixelLightCount = 0 end)
                    pcall(function() QS.softParticles = false end)
                    pcall(function() QS.shadowDistance = 0 end)
                    pcall(function() QS.realtimeReflectionProbes = false end)
                    pcall(function() QS.lodBias = 0.3 end)
                    pcall(function() QS.skinWeights = 1 end)
                end
                if UnityEngine.AudioListener then
                    pcall(function() UnityEngine.AudioListener.volume = 0 end)
                    pcall(function() UnityEngine.AudioListener.pause = true end)
                end
                if UnityEngine.Application then
                    pcall(function() UnityEngine.Application.runInBackground = true end)
                    if (not loadingEnd) and (not hasCity) and (not atGate) then
                        UnityEngine.Application.targetFrameRate = 60
                    end
                end
            end

            if eng and eng.GetCachePath and io and io.open then
                local cPath = eng.GetCachePath()
                if type(cPath) == "string" then
                    if loadingEnd or hasCity or atGate then
                        local ff = io.open(cPath .. "fps_cap.txt", "rb")
                        if ff then
                            local tFps = tonumber(ff:read("*l")) or 0
                            ff:close()
                            if tFps >= 4 and tFps <= 240 and UnityEngine and UnityEngine.Application then
                                UnityEngine.Application.targetFrameRate = tFps
                            end
                        end
                    end
                    local wf = io.open(cPath .. "win_size_lock.txt", "rb")
                    if wf then
                        local wLine = wf:read("*l") or ""
                        wf:close()
                        local lw, lh = string.match(wLine, "(%d+)|(%d+)")
                        lw, lh = tonumber(lw) or 0, tonumber(lh) or 0
                        if lw >= 320 and lh >= 180 then
                            _G.__rok_locked_win_w = lw
                            _G.__rok_locked_win_h = lh
                            local gsh = rawget(_G, "GameSettingHandler")
                            if type(gsh) == "table" and getmetatable(gsh) == nil then
                                gsh.UpdateFullScreen = function() end
                                gsh.PlayFullScreenAniamtion = function() end
                                gsh.UpdateFullScreenAniamtion = function() end
                            end
                            local cachedMb = _G.__rok_disabled_win_mb
                            if cachedMb then
                                pcall(function()
                                    if (not Slua or not Slua.IsNull or not Slua.IsNull(cachedMb)) and cachedMb.enabled == true then
                                        cachedMb.enabled = false
                                    end
                                end)
                            elseif not _G.__rok_win_mb_scanned then
                                _G.__rok_win_mb_scanned = true
                                if UnityEngine and UnityEngine.Object and UnityEngine.Object.FindObjectsOfType and UnityEngine.Behaviour and Slua and Slua.iter then
                                    local arr = UnityEngine.Object.FindObjectsOfType(UnityEngine.Behaviour)
                                    if arr then
                                        for mb in Slua.iter(arr) do
                                            if not Slua.IsNull(mb) then
                                                local s = tostring(mb)
                                                local tName = type(s) == "string" and (string.match(s, "%(([^%(%)]+)%)%s*$") or "") or ""
                                                if tName == "WindowsWrapper" or tName == "WindowsAPI" then
                                                    _G.__rok_disabled_win_mb = mb
                                                    if mb.enabled == true then
                                                        mb.enabled = false
                                                        if GameServerLog then pcall(GameServerLog, "AutoFogWinLock", "DISABLED_MB", s, "") end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end)
    end

    slb._OrigPlayVideo = slb.PlayVideo
    local function fastPlaySplash(self)
        _G.__rok_err_dlg_retries = 0
        applyBootGfxAndWinLock()
        hideSplashObjects(self)
        if self and self.touchBtn ~= nil and self.ResetTipsAndButton then
            pcall(self.ResetTipsAndButton, self)
        end
        if GR_GameStates and GR_GameStates.StateTapToStart and GR_GameStates.m_curState == GR_GameStates.StateTapToStart then
            if self and self.OnAnimationEnd then
                pcall(self.OnAnimationEnd, self)
            end
        end
    end
    slb.PlayVideo = fastPlaySplash
    slb.PlaySplashVideo = fastPlaySplash

    slb._OrigOnUpdateSplash = slb.OnUpdateSplash
    slb.OnUpdateSplash = function(self, dt)
        if self and (self.splashvideo_moveout or self.splashvideo_movein or self.isPlayingVideo) then
            hideSplashObjects(self)
            if self.touchBtn ~= nil and self.ResetTipsAndButton then
                pcall(self.ResetTipsAndButton, self)
            end
            if GR_GameStates and GR_GameStates.StateTapToStart and self.OnAnimationEnd then
                pcall(self.OnAnimationEnd, self)
            end
        end
    end

    slb._OrigShowTapToStart = slb.ShowTapToStart
    slb.ShowTapToStart = function(self)
        _G.__rok_err_dlg_retries = 0
        applyBootGfxAndWinLock(true)
        hideSplashObjects(self)
        if self then
            if self.tips and self.tips.gameObject and self.tips.gameObject.SetActive then
                pcall(self.tips.gameObject.SetActive, self.tips.gameObject, false)
            end
            if self.SetTipsVisible then
                pcall(self.SetTipsVisible, self, false)
            end
            if self.ShowLoadingBar then
                pcall(self.ShowLoadingBar, self, false)
            end
            if self.touchBtn ~= nil and self.ResetTipsAndButton then
                pcall(self.ResetTipsAndButton, self)
            end
            if self.OnAnimationEnd then
                pcall(self.OnAnimationEnd, self)
            end
        end
    end

    slb._OrigShowErrorDialog = slb.ShowErrorDialog
    slb.ShowErrorDialog = function(self, msg, title, errorType, extra)
        local cleanMsg = string.gsub(tostring(msg or ""), "[\r\n]+", " ")
        print("ZIGP_ERR_DLG|" .. tostring(errorType or "") .. "|" .. cleanMsg)
        if StartHelper and StartHelper.ErrorType and errorType == StartHelper.ErrorType.RESTART_DOWNLOADRES then
            if not string.find(cleanMsg, "ff8888", 1, true) and GR_GameStates and GR_GameStates.SetCurState and GR_GameStates.StateDoingDownLoadFile then
                pcall(function()
                    if LoginRecorder and LoginRecorder.Record then
                        LoginRecorder:Record("DownLoadFileCYes", 1)
                    end
                    if HttpTracking and HttpTracking.LLHSDKRecordFunnel then
                        HttpTracking:LLHSDKRecordFunnel("game_state_downloadfileyes")
                    end
                end)
                print("ZIGP_AUTO_ACCEPT_DLC")
                GR_GameStates:SetCurState(GR_GameStates.StateDoingDownLoadFile)
                return
            end
        end
        if self._OrigShowErrorDialog then
            return self._OrigShowErrorDialog(self, msg, title, errorType, extra)
        end
    end
end
""", '@SLB_InstallWrappers.lua')
    p_slb_install['src'] = slb_top['protos'][-1]['src']
    slb_idx_install = len(slb_top['protos'])
    slb_top['protos'].append(p_slb_install)

    slb_base_code  = slb_top['code'][:-1]
    slb_base_lines = slb_top['lines'][:-1]
    slb_last_ln    = slb_top['lines'][-1]
    reg_slb = max(slb_top['stack'], 16)
    slb_tail = [
        ABx('CLOSURE', reg_slb, slb_idx_install),
        ABC('CALL',    reg_slb, 1, 1),
        ABC('RETURN',  0, 1, 0),
    ]
    slb_top['code']  = slb_base_code + slb_tail
    slb_top['lines'] = slb_base_lines + [slb_last_ln] * len(slb_tail)
    slb_top['stack'] = reg_slb + 2
    for loc in slb_top['locs']:
        if loc[2] >= len(slb_base_code):
            loc[2] = len(slb_top['code']) - 1

    patched_slb = encode_ls(slb_top, slb_r.header, 'StartLoadingBar.ls', len(raw_slb))
    if raw_pd is None:
        return patched_tm, patched_glms, patched_slb

    # =========================================================================
    # J. Patch UIObjectPopupDisconnect.ls
    #    Auto-confirm & reconnect non-ban "NETWORK DISCONNECTED" (PopupDisconnect)
    #    at ANY loading % (6%, 10%, 75%) or in-game after a 3-second settle delay.
    # =========================================================================
    pd_dec = crypt_ls(raw_pd, 'UIObjectPopupDisconnect.ls', encrypt=False)
    pd_r   = Reader(pd_dec)
    pd_top = pd_r.proto()

    pd_upd_idx = find_proto_index(
        pd_top,
        required_strs=('UpdatePlayerBanText', 'UpdateErrorTypeInfo', 'precountdown'),
        label='PopupDisconnect:OnUpdate',
    )
    p_pd_upd = compile_lua_proto(r"""
return function(self, dt)
    if self.PlayerBanStr ~= nil or self.PlayerBanParam ~= nil then
        local t = os.time()
        if self.precountdown ~= t then
            self:UpdatePlayerBanText()
            self.precountdown = t
        end
    elseif self.ErrorType ~= nil then
        self:UpdateErrorTypeInfo()
    else
        local nowSec = os.time()
        if not self._autoReconSec or nowSec < self._autoReconSec or (nowSec - self._autoReconSec) > 15 then
            self._autoReconSec = nowSec
        elseif (nowSec - self._autoReconSec) >= 3 then
            self._autoReconSec = nowSec + 6
            self.pretime = nil
            if GameServerLog then
                pcall(GameServerLog, "AutoFogTut", "AUTO_RECONNECT_DISC", tostring(self.ErrorCode or ""), "")
            end
            if self.OnRestartGameClick then
                pcall(self.OnRestartGameClick, self)
            elseif self.Reconnect then
                pcall(self.Reconnect, self)
            end
        end
    end
end
""", '@PD_OnUpdate.lua')
    p_pd_upd['src'] = pd_top['protos'][pd_upd_idx]['src']
    pd_top['protos'][pd_upd_idx] = p_pd_upd

    patched_pd = encode_ls(pd_top, pd_r.header, 'UIObjectPopupDisconnect.ls', len(raw_pd))
    if raw_gr is None:
        return patched_tm, patched_glms, patched_slb, patched_pd

    # =========================================================================
    # K. Patch GR_GameStates.ls (Multi-Box 4G Proxy Startup Resilience + Boot-FPS/Gfx)
    #    1. Set 15000ms TimerOut thresholds to 18000ms.
    #    2. Remove broken raw-IP 'https://34.98.74.90/' and deduplicate gateUrl.
    #    3. Stop "errororororororo" log flood in StateShowErrorDialog & auto-retry.
    #    4. GR_InitGate: Boot-FPS 60 (never 0/uncapped), minimal headless graphics
    #       & muted audio from earliest boot; throttle idle Login/SDK/Captcha gate.
    # =========================================================================
    gr_dec = crypt_ls(raw_gr, 'GR_GameStates.ls', encrypt=False)
    gr_r   = Reader(gr_dec)
    gr_top = gr_r.proto()

    def _raise_gr_timeouts(p):
        p_strs = {c[1] for c in p['consts'] if c[0] == 4}
        if 'TimerOut' in p_strs and 'SetTimeOutValue' in p_strs:
            for ci, c in enumerate(p['consts']):
                if c[0] == 3 and abs(float(c[1]) - 15000.0) < 1.0:
                    p['consts'][ci] = (3, 18000.0, struct.pack('<d', 18000.0))
        for sp in p['protos']:
            _raise_gr_timeouts(sp)

    _raise_gr_timeouts(gr_top)

    idx_err_gain = find_proto_index(
        gr_top,
        required_strs=('StateShowErrorDialog:OnFocusGain',),
        label='GR_GameStates:StateShowErrorDialog:OnFocusGain',
    )
    idx_err_upd = find_proto_index(
        gr_top,
        predicate=lambda p: any('errororororororo' in s for s in proto_const_strs(p)),
        label='GR_GameStates:StateShowErrorDialog:OnUpdate',
    )
    idx_err_lost = idx_err_upd + 1
    assert idx_err_lost == idx_err_gain + 2 and idx_err_lost < len(gr_top['protos']) and not gr_top['protos'][idx_err_lost]['consts'], (
        f"Unexpected StateShowErrorDialog:OnFocusLost layout around {idx_err_gain}/{idx_err_upd}"
    )

    p_gr_gain = compile_lua_proto(r"""
return function(self, prevState)
    print("StateShowErrorDialog:OnFocusGain")
    self._autoErrStartSec = (os and os.time and os.time()) or 0
    self._autoErrFrames = 0
    self._autoErrLogged = false
    if GameRoot_UseLimPC and LimPCHelper and not LimPCHelper.IsInitialized and LimPCHelperLua and LimPCHelperLua.Init then
        LimPCHelperLua:Init()
    end
end
""", '@GR_ErrGain.lua')
    p_gr_gain['src'] = gr_top['protos'][idx_err_gain]['src']
    gr_top['protos'][idx_err_gain] = p_gr_gain

    p_gr_upd = compile_lua_proto(r"""
return function(self, dt)
    if not self._autoErrLogged then
        self._autoErrLogged = true
        print("StateShowErrorDialog:WaitingRetry")
    end
    self._autoErrFrames = (self._autoErrFrames or 0) + 1
    local nowSec = (os and os.time and os.time()) or 0
    local startSec = self._autoErrStartSec or nowSec
    local ready = false
    if nowSec > 0 and startSec > 0 then
        if nowSec < startSec or (nowSec - startSec) >= 3 then
            ready = true
        end
    elseif self._autoErrFrames >= 75 then
        ready = true
    end
    if not ready then
        return
    end
    local canRestart = false
    pcall(function()
        if StartLoadingBar and StartHelper and StartHelper.ErrorType then
            local et = StartLoadingBar.ErrorType
            if et == StartHelper.ErrorType.RESTART or et == StartHelper.ErrorType.RESTART_REPORT then
                canRestart = true
            end
        end
    end)
    if canRestart and CallForRestartGame then
        local retries = (tonumber(_G.__rok_err_dlg_retries) or 0) + 1
        _G.__rok_err_dlg_retries = retries
        self._autoErrStartSec = nowSec + 10
        self._autoErrFrames = -300
        pcall(function()
            if StartLoadingBar and StartLoadingBar.ErrorMsgBox and StartLoadingBar.ErrorMsgBox.unityObj then
                local uo = StartLoadingBar.ErrorMsgBox.unityObj
                if (not Slua or not Slua.IsNull or not Slua.IsNull(uo)) and uo.gameObject then
                    uo.gameObject:SetActive(false)
                end
            end
        end)
        print("AUTO_RETRY_ERROR_DIALOG|" .. tostring(retries))
        pcall(CallForRestartGame)
    end
end
""", '@GR_ErrUpd.lua')
    p_gr_upd['src'] = gr_top['protos'][idx_err_upd]['src']
    gr_top['protos'][idx_err_upd] = p_gr_upd

    p_gr_lost = compile_lua_proto(r"""
return function(self, nextState)
    print("StateShowErrorDialog:OnFocusLost")
end
""", '@GR_ErrLost.lua')
    p_gr_lost['src'] = gr_top['protos'][idx_err_lost]['src']
    gr_top['protos'][idx_err_lost] = p_gr_lost

    p_gr_init = compile_lua_proto(r"""
return function()
    pcall(function()
        if UnityEngine then
            if UnityEngine.QualitySettings then
                local QS = UnityEngine.QualitySettings
                pcall(function() QS.vSyncCount = 0 end)
                pcall(function() QS.antiAliasing = 0 end)
                pcall(function() QS.pixelLightCount = 0 end)
                pcall(function() QS.softParticles = false end)
                pcall(function() QS.shadowDistance = 0 end)
                pcall(function() QS.realtimeReflectionProbes = false end)
                pcall(function() QS.lodBias = 0.3 end)
                pcall(function() QS.skinWeights = 1 end)
                pcall(function() QS.anisotropicFiltering = 0 end)
                pcall(function() QS.softVegetation = false end)
            end
            if UnityEngine.AudioListener then
                pcall(function() UnityEngine.AudioListener.volume = 0 end)
                pcall(function() UnityEngine.AudioListener.pause = true end)
            end
            if UnityEngine.Application then
                pcall(function() UnityEngine.Application.runInBackground = true end)
                local loadingEnd = (GameLoadingMgr and GameLoadingMgr.isLogicLoadingPhaseEnd == true) or false
                local hasCity = (CityBuildHandler and CityBuildHandler.GetMyCity and CityBuildHandler:GetMyCity() ~= nil) or false
                if (not loadingEnd) and (not hasCity) then
                    UnityEngine.Application.targetFrameRate = 60
                elseif eng and eng.GetCachePath and io and io.open then
                    local cPath = eng.GetCachePath()
                    if type(cPath) == "string" then
                        local ff = io.open(cPath .. "fps_cap.txt", "rb")
                        if ff then
                            local tFps = tonumber(ff:read("*l")) or 0
                            ff:close()
                            if tFps >= 4 and tFps <= 240 then
                                UnityEngine.Application.targetFrameRate = tFps
                            end
                        end
                    end
                end
            end
        end
        local function restoreBootFps60()
            pcall(function()
                local loadingEnd = (GameLoadingMgr and GameLoadingMgr.isLogicLoadingPhaseEnd == true) or false
                local hasCity = (CityBuildHandler and CityBuildHandler.GetMyCity and CityBuildHandler:GetMyCity() ~= nil) or false
                if (not loadingEnd) and (not hasCity) and UnityEngine then
                    if UnityEngine.QualitySettings then UnityEngine.QualitySettings.vSyncCount = 0 end
                    if UnityEngine.Application then UnityEngine.Application.targetFrameRate = 60 end
                end
            end)
        end
        if GR_GameStates and GR_GameStates.StateWaitingSDK then
            local sdk = GR_GameStates.StateWaitingSDK
            if type(sdk.OnFocusGain) == "function" then
                local origSdkGain = sdk.OnFocusGain
                sdk.OnFocusGain = function(self, prevState)
                    self._idleFpsCapped = nil
                    self._idleFpsCapWaitStart = nil
                    return origSdkGain(self, prevState)
                end
            end
            if type(sdk.OnFocusLost) == "function" then
                local origSdkLost = sdk.OnFocusLost
                sdk.OnFocusLost = function(self, nextState)
                    self._idleFpsCapped = nil
                    self._idleFpsCapWaitStart = nil
                    local r = origSdkLost(self, nextState)
                    restoreBootFps60()
                    return r
                end
            end
            if type(sdk.OnUpdate) == "function" then
                local origSdkUpd = sdk.OnUpdate
                sdk.OnUpdate = function(self, dt)
                    pcall(function()
                        local wStart = tonumber(self.waitingtime) or 0
                        if wStart > 0 and self._idleFpsCapWaitStart ~= wStart then
                            self._idleFpsCapWaitStart = wStart
                            self._idleFpsCapped = nil
                        end
                        local nowS = (os and os.time and os.time()) or 0
                        if wStart > 0 and nowS >= (wStart + 2) then
                            if eng and eng.GetCachePath and io and io.open and UnityEngine and UnityEngine.Application then
                                local cPath = eng.GetCachePath()
                                if type(cPath) == "string" then
                                    local ff = io.open(cPath .. "fps_cap.txt", "rb")
                                    if ff then
                                        local tFps = tonumber(ff:read("*l")) or 0
                                        ff:close()
                                        if tFps >= 4 and tFps <= 240 then
                                            local curFps = tonumber(UnityEngine.Application.targetFrameRate) or 0
                                            if (not self._idleFpsCapped) or curFps > tFps then
                                                self._idleFpsCapped = true
                                                if UnityEngine.QualitySettings then UnityEngine.QualitySettings.vSyncCount = 0 end
                                                UnityEngine.Application.targetFrameRate = tFps
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end)
                    return origSdkUpd(self, dt)
                end
            end
        end
        if GR_GameStates then
            local loadStates = { GR_GameStates.StateCheckDLCFile, GR_GameStates.StateDownLoadDLCFile, GR_GameStates.StateDoLoadDLCFile }
            for i = 1, #loadStates do
                local st = loadStates[i]
                if type(st) == "table" and type(st.OnFocusGain) == "function" then
                    local origStGain = st.OnFocusGain
                    st.OnFocusGain = function(self, prevState)
                        if GR_GameStates.StateWaitingSDK then
                            GR_GameStates.StateWaitingSDK._idleFpsCapped = nil
                            GR_GameStates.StateWaitingSDK._idleFpsCapWaitStart = nil
                        end
                        restoreBootFps60()
                        return origStGain(self, prevState)
                    end
                end
            end
        end
        if GR_GameStates and type(GR_GameStates.gateUrl) == "table" then
            local clean = {}
            local seen = {}
            for i = 1, #GR_GameStates.gateUrl do
                local u = GR_GameStates.gateUrl[i]
                if type(u) == "string" and u ~= "" and not string.find(u, "34.98.74.90", 1, true) and not seen[u] then
                    seen[u] = true
                    table.insert(clean, u)
                end
            end
            if #clean > 0 then
                GR_GameStates.gateUrl = clean
                if FinalConfig and type(FinalConfig.gateUrl) == "table" and (not GameRoot_IsMainLand or not GameRoot_IsMainLand()) then
                    FinalConfig.gateUrl = clean
                end
            end
        end
    end)
end
""", '@GR_InitGate.lua')
    p_gr_init['src'] = gr_top['protos'][-1]['src']

    gr_idx_init = len(gr_top['protos'])
    gr_top['protos'].append(p_gr_init)

    reg_init = max(gr_top['stack'], 16)
    gr_base_code  = gr_top['code'][:-1]
    gr_base_lines = gr_top['lines'][:-1]
    gr_last_ln    = gr_top['lines'][-1]
    gr_tail = [
        ABx('CLOSURE', reg_init, gr_idx_init),
        ABC('CALL',    reg_init, 1, 1),
        ABC('RETURN',  0, 1, 0),
    ]
    gr_top['code']  = gr_base_code + gr_tail
    gr_top['lines'] = gr_base_lines + [gr_last_ln] * len(gr_tail)
    gr_top['stack'] = reg_init + 2
    for loc in gr_top['locs']:
        if loc[2] >= len(gr_base_code):
            loc[2] = len(gr_top['code']) - 1

    patched_gr = encode_ls(gr_top, gr_r.header, 'GR_GameStates.ls', len(raw_gr))
    return patched_tm, patched_glms, patched_slb, patched_pd, patched_gr


def _append_init_closure(top, lua_src, chunk_name):
    p_init = compile_lua_proto(lua_src, chunk_name)
    p_init['src'] = top['protos'][-1]['src'] if top['protos'] else top['src']
    fn_idx = len(top['protos'])
    top['protos'].append(p_init)

    reg = max(top['stack'], 16)
    base_code  = top['code'][:-1]
    base_lines = top['lines'][:-1]
    last_ln    = top['lines'][-1]
    tail = [
        ABx('CLOSURE', reg, fn_idx),
        ABC('CALL',    reg, 1, 1),
        ABC('RETURN',  0, 1, 0),
    ]
    top['code']  = base_code + tail
    top['lines'] = base_lines + [last_ln] * len(tail)
    top['stack'] = reg + 2
    for loc in top['locs']:
        if loc[2] >= len(base_code):
            loc[2] = len(top['code']) - 1
    return top


def build_boot_media_and_gfx_patches(raw_glm, raw_gs, raw_vpp, raw_eff, raw_aud, raw_root):
    # =========================================================================
    # L. GameLoadingMgr.ls: Keep m_instatiate_number_per_frame = 9999 during load
    # =========================================================================
    glm_dec = crypt_ls(raw_glm, 'GameLoadingMgr.ls', encrypt=False)
    glm_r   = Reader(glm_dec)
    glm_top = glm_r.proto()
    find_proto(glm_top, required_strs=('m_instatiate_number_per_frame', 'curTypeLoading'), label='GameLoadingMgr:InitLoading')
    find_proto(glm_top, required_strs=('UpdateInstatiateNumber', 'Step_Done', 'curStepStartTime'), label='GameLoadingMgr:StartNextStep')
    _append_init_closure(glm_top, r"""
return function()
    local glm = rawget(_G, "GameLoadingMgr")
    if type(glm) ~= "table" then return end
    local function ensureFullInst(self)
        local loadingEnd = (self and self.isLogicLoadingPhaseEnd == true) or false
        local hasCity = (CityBuildHandler and CityBuildHandler.GetMyCity and CityBuildHandler:GetMyCity() ~= nil) or false
        if not loadingEnd then
            self.m_instatiate_number_per_frame = 9999
            pcall(function()
                if ResourceMgr and ResourceMgr.GetInstance then
                    local rm = ResourceMgr:GetInstance()
                    if rm then rm.m_instatiate_number_per_frame = 9999 end
                end
            end)
            if not hasCity then
                pcall(function()
                    if GR_GameStates and GR_GameStates.StateWaitingSDK then
                        GR_GameStates.StateWaitingSDK._idleFpsCapped = nil
                    end
                    if UnityEngine then
                        if UnityEngine.QualitySettings then UnityEngine.QualitySettings.vSyncCount = 0 end
                        if UnityEngine.Application then UnityEngine.Application.targetFrameRate = 60 end
                    end
                end)
            end
        end
    end
    glm._OrigInitLoading = glm.InitLoading
    glm.InitLoading = function(self, loadType)
        ensureFullInst(self)
        local r = nil
        if self._OrigInitLoading then r = self._OrigInitLoading(self, loadType) end
        ensureFullInst(self)
        return r
    end
    glm._OrigStartNextStep = glm.StartNextStep
    glm.StartNextStep = function(self, loadType)
        ensureFullInst(self)
        local r = nil
        if self._OrigStartNextStep then r = self._OrigStartNextStep(self, loadType) end
        ensureFullInst(self)
        return r
    end
    if type(glm.UpdateLoading) == "function" then
        glm._OrigUpdateLoading = glm.UpdateLoading
        glm.UpdateLoading = function(self, loadType)
            ensureFullInst(self)
            return self._OrigUpdateLoading(self, loadType)
        end
    end
    ensureFullInst(glm)
end
""", '@GLM_BootInstRate.lua')
    patched_glm = encode_ls(glm_top, glm_r.header, 'GameLoadingMgr.ls', len(raw_glm))

    # =========================================================================
    # M. GraphicSetting.ls: Minimal headless graphics + full instantiation rate during load
    # =========================================================================
    gs_dec = crypt_ls(raw_gs, 'GraphicSetting.ls', encrypt=False)
    gs_r   = Reader(gs_dec)
    gs_top = gs_r.proto()
    find_proto(gs_top, required_strs=('InitGraphicLevel', 'GetGPUVersion'), label='GraphicSetting:GetInitGraphicLevel')
    find_proto(gs_top, required_strs=('m_instatiate_number_per_frame', 'GRAPHIC_LEVEL_HIGH', 'GRAPHIC_LEVEL_MID'), params=1, label='GraphicSetting:UpdateInstatiateNumber')
    find_proto(gs_top, required_strs=('SETTING_VFX', 'High', 'Low'), forbidden_strs=('IsEffectLow',), label='GraphicSetting:GetVFXQuality')
    _append_init_closure(gs_top, r"""
return function()
    local gs = rawget(_G, "GraphicSetting")
    if type(gs) ~= "table" then return end

    local function applyMinimalQuality()
        if UnityEngine then
            local QS = UnityEngine.QualitySettings
            if QS then
                pcall(function() QS.vSyncCount = 0 end)
                pcall(function() QS.antiAliasing = 0 end)
                pcall(function() QS.pixelLightCount = 0 end)
                pcall(function() QS.softParticles = false end)
                pcall(function() QS.shadowDistance = 0 end)
                pcall(function() QS.realtimeReflectionProbes = false end)
                pcall(function() QS.lodBias = 0.3 end)
                pcall(function() QS.skinWeights = 1 end)
                pcall(function() QS.anisotropicFiltering = 0 end)
                pcall(function() QS.softVegetation = false end)
            end
            if UnityEngine.AudioListener then
                pcall(function() UnityEngine.AudioListener.volume = 0 end)
                pcall(function() UnityEngine.AudioListener.pause = true end)
            end
        end
    end

    local lowLv = gs.GRAPHIC_LEVEL_LOWEST or gs.GRAPHIC_LEVEL_LOW or 0
    gs.InitGraphicLevel = lowLv
    gs._OrigGetInitGraphicLevel = gs.GetInitGraphicLevel
    gs.GetInitGraphicLevel = function(self)
        applyMinimalQuality()
        if self then self.InitGraphicLevel = lowLv end
        return lowLv
    end

    gs._OrigUpdateInstatiateNumber = gs.UpdateInstatiateNumber
    gs.UpdateInstatiateNumber = function(self)
        if not (GameLoadingMgr and GameLoadingMgr.isLogicLoadingPhaseEnd == true) then
            if self and self.SetInstatiateNumber then
                pcall(self.SetInstatiateNumber, self, 9999)
            end
            if GameLoadingMgr then GameLoadingMgr.m_instatiate_number_per_frame = 9999 end
            return
        end
        if self and self._OrigUpdateInstatiateNumber then
            return self._OrigUpdateInstatiateNumber(self)
        end
    end

    gs._OrigGetVFXQuality = gs.GetVFXQuality
    gs.GetVFXQuality = function(self)
        return (kVFXQuality and kVFXQuality.Low) or 0
    end

    gs._OrigIsLowVF = gs.IsLowVF
    gs.IsLowVF = function(self)
        return true
    end

    gs.SetVsync = function(self, v)
        pcall(function() if Common and Common.SetVsync then Common.SetVsync(0) end end)
        pcall(function() if UnityEngine and UnityEngine.QualitySettings then UnityEngine.QualitySettings.vSyncCount = 0 end end)
    end

    gs.SetMSAA = function(self, v)
        pcall(function() if Common and Common.SetMSAA then Common.SetMSAA(0) end end)
        pcall(function() if UnityEngine and UnityEngine.QualitySettings then UnityEngine.QualitySettings.antiAliasing = 0 end end)
    end

    gs.EnableShadow = function(self, enable)
        pcall(function() if Common and Common.SetQualitySettingShadowMode then Common.SetQualitySettingShadowMode(0) end end)
        pcall(function() if UnityEngine and UnityEngine.QualitySettings then UnityEngine.QualitySettings.shadowDistance = 0 end end)
    end

    applyMinimalQuality()
end
""", '@GS_BootMinimal.lua')
    patched_gs = encode_ls(gs_top, gs_r.header, 'GraphicSetting.ls', len(raw_gs))

    # =========================================================================
    # N. UIObjectVideoPlayPanel.ls: Immediate auto-close preserving onCloseReason
    # =========================================================================
    vpp_dec = crypt_ls(raw_vpp, 'UIObjectVideoPlayPanel.ls', encrypt=False)
    vpp_r   = Reader(vpp_dec)
    vpp_top = vpp_r.proto()
    find_proto(vpp_top, required_strs=('IsVideoSupport', 'UseUnityVideoPlayer', 'needMoveOutAni'), label='VPP:Launch')
    find_proto(vpp_top, required_strs=('VideoPlayPanel_Screen_Unity', 'ResetUIState', 'PlayVideo'), label='VPP:OnInit')
    find_proto(vpp_top, required_strs=('trackCB', 'EVENT_VIDEO_FULLSCREEN_WILL_CLOSE'), label='VPP:Close')
    _append_init_closure(vpp_top, r"""
return function()
    local targets = {}
    if UIObjectManager and UIObjectManager.GetUIObject then
        local ok, obj = pcall(UIObjectManager.GetUIObject, UIObjectManager, "VideoPlayPanel")
        if ok and type(obj) == "table" then
            table.insert(targets, obj)
        end
    end
    local gVpp = rawget(_G, "UIObjectVideoPlayPanel")
    if type(gVpp) == "table" then
        local dup = false
        for i = 1, #targets do
            if targets[i] == gVpp then dup = true break end
        end
        if not dup then table.insert(targets, gVpp) end
    end

    local function patchPanel(panel)
        if type(panel) ~= "table" then return end
        panel._OrigLaunch = panel.Launch
        panel._OrigOnInit = panel.OnInit
        panel._OrigClose  = panel.Close
        panel._OrigLaunchKVKVideo = panel.LaunchKVKVideo

        local function isLoadingStillActive()
            return (GameLoadingMgr ~= nil and GameLoadingMgr.isLogicLoadingPhaseEnd ~= true)
        end

        local function immediateClose(self, immediately, reason)
            if not self then return end
            if isLoadingStillActive() and self._OrigClose then
                return self._OrigClose(self, immediately, reason)
            end
            if self._closeHandled then return end
            self._closeHandled = true
            local finalReason = reason or "completed"
            self._pendingCloseReason = finalReason

            if type(self.trackCB) == "function" then
                pcall(self.trackCB, 0, true)
            end
            if not self._reasonNotified then
                self._reasonNotified = true
                self._notifiedParams = self.params
                if type(self.params) == "table" and type(self.params.onCloseReason) == "function" then
                    pcall(self.params.onCloseReason, finalReason)
                end
            end
            pcall(function()
                if EventDispatcher and EventDispatcher.DisPatchEvent then
                    if EVENT_VIDEO_FULLSCREEN_WILL_CLOSE then
                        EventDispatcher:DisPatchEvent(EVENT_VIDEO_FULLSCREEN_WILL_CLOSE)
                    end
                    if EVENT_VIDEO_FULLSCREEN_CLOSE then
                        EventDispatcher:DisPatchEvent(EVENT_VIDEO_FULLSCREEN_CLOSE)
                    end
                    if EVENT_SHOW_LEAGUE_GLASS_UI then
                        EventDispatcher:DisPatchEvent(EVENT_SHOW_LEAGUE_GLASS_UI)
                    end
                end
            end)
            if UIHelper and UIHelper.CloseUI then
                local uiName = "VideoPlayPanel"
                if type(self.GetName) == "function" then
                    local okN, nm = pcall(self.GetName, self)
                    if okN and type(nm) == "string" and nm ~= "" then uiName = nm end
                end
                pcall(UIHelper.CloseUI, UIHelper, uiName, nil, { immediately = true })
            elseif self._OrigClose then
                pcall(self._OrigClose, self, true, finalReason)
            end
        end

        panel.Close = immediateClose

        local function fastLaunch(self, ...)
            if not self then return end
            if isLoadingStillActive() and self._OrigLaunch then
                return self._OrigLaunch(self, ...)
            end
            local args = { ... }
            local pTbl = nil
            for i = #args, 1, -1 do
                if type(args[i]) == "table" and (args[i].onCloseReason or args[i].OnClose or args[i].callback) then
                    pTbl = args[i]
                    break
                end
            end
            if not pTbl and type(args[8]) == "table" then
                pTbl = args[8]
            end
            self.params = pTbl or {}
            self._closeHandled = false
            self._reasonNotified = false
            self._notifiedParams = nil
            self._pendingCloseReason = "completed"
            self:Close(true, "completed")
        end

        panel.Launch = fastLaunch
        panel.LaunchKVKVideo = function(self, ...)
            if not self then return end
            if isLoadingStillActive() and self._OrigLaunchKVKVideo then
                return self._OrigLaunchKVKVideo(self, ...)
            end
            return fastLaunch(self, ...)
        end
        panel.OnInit = function(self)
            if not self then return end
            if isLoadingStillActive() and self._OrigOnInit then
                return self._OrigOnInit(self)
            end
            if self._closeHandled or (self._reasonNotified and self._notifiedParams == self.params) then
                return
            end
            self._closeHandled = false
            self._reasonNotified = false
            self:Close(true, "completed")
        end
    end

    for i = 1, #targets do
        patchPanel(targets[i])
    end
end
""", '@VPP_AutoClose.lua')
    patched_vpp = encode_ls(vpp_top, vpp_r.header, 'UIObjectVideoPlayPanel.ls', len(raw_vpp))

    # =========================================================================
    # O. EffectMgr.ls: Clamp VFX quality to Low & cap effect count
    # =========================================================================
    eff_dec = crypt_ls(raw_eff, 'EffectMgr.ls', encrypt=False)
    eff_r   = Reader(eff_dec)
    eff_top = eff_r.proto()
    find_proto(eff_top, required_strs=('GraphicSetting', 'GetVFXQuality', 'isGreatManySqureInScreen'), label='EffectMgr:UpdateVFXQuality')
    find_proto(eff_top, required_strs=('SimpleModeSetting', 'GetSkillEffectCount', 'SetMaxEffectCount'), label='EffectMgr:UpdateMaxEffectCount')
    find_proto(eff_top, required_strs=('Formation_PlayBeHitEffectS', 'GetNormalHitEffectName'), label='EffectMgr:PlayNormalHitEffectNow')
    _append_init_closure(eff_top, r"""
return function()
    local em = rawget(_G, "EffectMgr")
    if type(em) ~= "table" then return end

    em._OrigUpdateVFXQuality = em.UpdateVFXQuality
    em.UpdateVFXQuality = function(self)
        local lowV = (kVFXQuality and kVFXQuality.Low) or 0
        if self then
            self.vfxQuality = lowV
            self.isLowCitySkinEffect = true
        end
    end

    em._OrigUpdateMaxEffectCount = em.UpdateMaxEffectCount
    em.UpdateMaxEffectCount = function(self)
        if self and self.SetMaxEffectCount then
            pcall(self.SetMaxEffectCount, self, 1)
        end
    end

    em._OrigPlayNormalHitEffectNow = em.PlayNormalHitEffectNow
    em.PlayNormalHitEffectNow = function(self, ...)
        if not (GameLoadingMgr and GameLoadingMgr.isLogicLoadingPhaseEnd == true) then
            return
        end
        return
    end

    em._OrigPlayNormalHitEffect = em.PlayNormalHitEffect
    em.PlayNormalHitEffect = function(self, ...)
        return
    end

    pcall(em.UpdateVFXQuality, em)
    pcall(em.UpdateMaxEffectCount, em)
end
""", '@EFF_MinimalVfx.lua')
    patched_eff = encode_ls(eff_top, eff_r.header, 'EffectMgr.ls', len(raw_eff))

    # =========================================================================
    # P. AudioMgr.ls: Mute AudioListener & non-essential AudioMgr playback
    # =========================================================================
    aud_dec = crypt_ls(raw_aud, 'AudioMgr.ls', encrypt=False)
    aud_r   = Reader(aud_dec)
    aud_top = aud_r.proto()
    find_proto(aud_top, required_strs=('IsMusicMute', 'HasAsset', 'traceback'), label='AudioMgr:PlayBgm')
    find_proto(aud_top, required_strs=('PlayOneShot', 'StopByName', 'PlayLoop', 'PlayBgm'), label='AudioMgr:AlwaysMute')
    _append_init_closure(aud_top, r"""
return function()
    local am = rawget(_G, "AudioMgr")
    if type(am) ~= "table" then return end
    am.delayBgmNames = am.delayBgmNames or {}
    am.excludeTutorialAudioCfg = am.excludeTutorialAudioCfg or {}
    if am.AlwaysMute then
        pcall(am.AlwaysMute, am)
    end
    local noop = function() end
    am.IsSFXMute = function() return true end
    am.IsMusicMute = function() return true end
    am.SchedulePlaySplashLoop = noop
    am.PlayBgm = noop
    am.PlayOneShot = noop
    am.PlayTwoShot = noop
    am.PlayOneShot3D = noop
    am.PlayOneShotAtPos = noop
    am.PlayOneShotAtPosUnpack = noop
    am.PlaySkillSfxOneShotAtPosUnpack = noop
    am.PlayLoop = noop
    am.PlayLoop2D = noop
    am.PlayLoop3D = noop
    am.PlayLoopAtPos = noop
    am.PlayLoopAtPosUnpack = noop
    am.AddPlayList = function(self, lst) return lst end
    am.ExecutePlayList = noop
    am.AddIndividualAudioSource = noop
    if UnityEngine and UnityEngine.AudioListener then
        pcall(function() UnityEngine.AudioListener.volume = 0 end)
        pcall(function() UnityEngine.AudioListener.pause = true end)
    end
end
""", '@AUD_Mute.lua')
    patched_aud = encode_ls(aud_top, aud_r.header, 'AudioMgr.ls', len(raw_aud))

    # =========================================================================
    # Q. GameRoot.ls: Skip PlaySplashMusic / UpdateSplashMusic & mute AudioListener
    # =========================================================================
    root_dec = crypt_ls(raw_root, 'GameRoot.ls', encrypt=False)
    root_r   = Reader(root_dec)
    root_top = root_r.proto()
    find_proto(root_top, required_strs=('g_splashBgmIsPlaying', 'BGM_dynamic_loading', 'PlaySplashBgm'), label='GameRoot:PlaySplashMusic')
    find_proto(root_top, required_strs=('g_splashBgmScheduleTime', 'BGM_dynamic_loading_loop'), label='GameRoot:UpdateSplashMusic')
    _append_init_closure(root_top, r"""
return function()
    _G.g_splashBgmIsPlaying = false
    _G.g_splashBgmScheduleTime = nil
    _G.g_splashBgmVolume = 0
    _G.PlaySplashMusic = function()
        _G.g_splashBgmIsPlaying = false
        _G.g_splashBgmScheduleTime = nil
    end
    _G.UpdateSplashMusic = function()
        _G.g_splashBgmScheduleTime = nil
    end
    if UnityEngine and UnityEngine.AudioListener then
        pcall(function() UnityEngine.AudioListener.volume = 0 end)
        pcall(function() UnityEngine.AudioListener.pause = true end)
    end
end
""", '@GameRoot_BootMute.lua')
    patched_root = encode_ls(root_top, root_r.header, 'GameRoot.ls', len(raw_root))

    return patched_glm, patched_gs, patched_vpp, patched_eff, patched_aud, patched_root