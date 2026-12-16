# ==============================================================================
# PATCH GROUP 05: SAFECALL, AUTO FREE REWARDS (SLG2/QUEST/VIP), ALLIANCE & ROLE SWITCH
# ==============================================================================
import struct
from .core_codec import (
    crypt_ls, Reader, Writer, OPNAMES, OPCODES,
    ABC, ABx, AsBx, RK, add_const, compile_lua_proto, encode_ls
)

def build_gift_and_alliance_patch(raw_vip):
    # =========================================================================
    # I. Patch VipHandler.ls (100% Background Auto-Claim All Valid Free Rewards)
    #    - 0-Gem / 0-Key / 0-Item-Cost / 0-Popup Guarantee
    #    - Covers:
    #      1. Main Quests, Side Quests, Chapter Quests (V1/V2), Newbie 7-Day Quests & Chests, Age Breakthrough
    #      2. Daily Quests & Daily Activity Score Chests (20/40/60/80/100)
    #      3. VIP Daily Free Points Chest, VIP Daily Exclusive Free Chest, SVIP Free Spin
    #      4. Mail Valid Free Attachments (SystemBox, AllianceBox, Report, Inbox)
    #      5. Free Events (safe whitelist, 0 cost), Daily Special Offer Free Chest, Returnee Free Chest, BattlePass Free Tier
    #      6. Tavern Free Chests, Alliance Free Gifts/Crystal/BigGifts/TerritoryRss/FreeHelp, Achievements, Expedition & Sunset Rift
    # =========================================================================
    vip_dec = crypt_ls(raw_vip, 'VipHandler.ls', encrypt=False)
    vip_r   = Reader(vip_dec)
    vip_top = vip_r.proto()
    vip_src = vip_top['protos'][0]['src']

    p_agr = compile_lua_proto(r"""
return function(self, st, cdMap, nowMs, cdKey, cdDur, catIdx, catTag, desc)
    if cdMap and cdKey then
        cdMap[cdKey] = nowMs + (cdDur or 45000)
    end
    st.total = (st.total or 0) + 1
    local ck = "c" .. tostring(catIdx)
    st[ck] = (st[ck] or 0) + 1
    st.lastDesc = tostring(catTag) .. "|" .. tostring(desc)
    st.lastClaimMs = nowMs
    if GameServerLog then
        GameServerLog("AutoFogGift", tostring(catTag), tostring(desc), tostring(st.total))
    end
end
""", '@VH_AutoGiftRecord.lua')
    p_agr['src'] = vip_src

    p_agq = compile_lua_proto(r"""
return function(self, nowMs, st, cdMap, maxAct, doMain, doSide)
    local act = 0
    local noopCb = function() end

    local function notBusyApi(reqType)
        if reqType and NetMessageMgr and NetMessageMgr.HasRequest then
            if NetMessageMgr:HasRequest(reqType) then return false end
        end
        return true
    end

    local function canSendQuestReward()
        if st.sentQuestRewardMs == nowMs then return false end
        if not NetMessageMgr or not NetMessageMgr.GetStruct or not NetMessageMgr.SendRequest then return false end
        local reqId = api_module and api_module.ApiQuestGetRewardReq
        if not reqId then return false end
        return notBusyApi(reqId)
    end

    -- 1A. Main Quest — Modern SLG2 Chapter Quests & Chapter Chest (ChapterQuestData / ChapterQuestHandler, 0 Gem)
    if doMain and act < maxAct and ChapterQuestData and ChapterQuestHandler and ChapterQuestData.CurrentChapterId ~= nil then
        local curChId = ChapterQuestData.CurrentChapterId
        local achSt = (ChapterQuestData.kState and ChapterQuestData.kState.Achieved) or 2
        if (type(curChId) == "number" and curChId > 0) or (type(curChId) == "string" and curChId ~= "") then
            local cache = self._agSlg2Cache
            if not cache or cache.chId ~= curChId then
                local okL, qList = false, nil
                local okC, cCfg = false, nil
                if ChapterQuestHandler.GetChapterQuestList then
                    okL, qList = pcall(ChapterQuestHandler.GetChapterQuestList, ChapterQuestHandler, curChId)
                end
                if ChapterQuestHandler.GetChapterConfig then
                    okC, cCfg = pcall(ChapterQuestHandler.GetChapterConfig, ChapterQuestHandler, curChId)
                end
                cache = {
                    chId = curChId,
                    qList = (okL and type(qList) == "table") and qList or nil,
                    claimCfg = (okC and type(cCfg) == "table") and cCfg or nil
                }
                if cache.qList or cache.claimCfg then
                    self._agSlg2Cache = cache
                end
            end
            if ChapterQuestHandler.GetQuestState and ChapterQuestHandler.RequestChapterReward and notBusyApi(api_module and api_module.ApiChapterGetRewardReq) then
                local claimedSlg2 = false
                if type(cache.qList) == "table" then
                    for i = 1, #cache.qList do
                        local qcfg = cache.qList[i]
                        if type(qcfg) == "table" and qcfg.ID then
                            local qid = qcfg.ID
                            local ck = "slg2_ch_q_" .. tostring(qid)
                            if not cdMap[ck] or cdMap[ck] < nowMs then
                                local okSt, qSt = pcall(ChapterQuestHandler.GetQuestState, ChapterQuestHandler, qid)
                                if okSt and qSt == achSt then
                                    local okReq = pcall(ChapterQuestHandler.RequestChapterReward, ChapterQuestHandler, qid, noopCb)
                                    if okReq then
                                        self:AutoGiftRecord(st, cdMap, nowMs, ck, 12000, 1, "QUEST_CHAPTER_TASK", "ChapterTask#" .. tostring(qid))
                                        act = act + 1
                                        claimedSlg2 = true
                                        break
                                    end
                                end
                            end
                        end
                    end
                end
                if not claimedSlg2 and act < maxAct and type(cache.claimCfg) == "table" and cache.claimCfg.ID then
                    local cid = cache.claimCfg.ID
                    local ck = "slg2_ch_box_" .. tostring(cid)
                    if not cdMap[ck] or cdMap[ck] < nowMs then
                        local okSt, cSt = pcall(ChapterQuestHandler.GetQuestState, ChapterQuestHandler, cid)
                        if okSt and cSt == achSt then
                            local okReq = pcall(ChapterQuestHandler.RequestChapterReward, ChapterQuestHandler, cid, noopCb)
                            if okReq then
                                self:AutoGiftRecord(st, cdMap, nowMs, ck, 15000, 1, "QUEST_CHAPTER_BOX", "ChapterBox#" .. tostring(curChId))
                                act = act + 1
                            end
                        end
                    end
                end
            end
        end
    end

    if act >= maxAct then return act end
    if not QuestHandler or not QuestData or not message_pb then return act end
    local achVal  = message_pb.Quest and message_pb.Quest.Achieved
    local compVal = message_pb.Quest and message_pb.Quest.Complete
    if not achVal then return act end

    -- Wait for QuestHandler:HandleQuestListNtf to initialize QuestSave & MergeConfig cleanly (NEVER force isMerge early!)
    if not QuestHandler.isInit then
        local questPageOpen = false
        if UIObjectManager and UIObjectManager.GetUIObject then
            local qUi = UIObjectManager:GetUIObject("QuestSystemMainPage")
            if qUi and qUi.IsOpen and qUi:IsOpen() then questPageOpen = true end
        end
        local sk = "sync_quest_list_init"
        if QuestHandler.QuestListReq and not questPageOpen and (not cdMap[sk] or cdMap[sk] < nowMs) then
            if notBusyApi(api_module and api_module.ApiQuestListReq) then
                cdMap[sk] = nowMs + 30000
                pcall(QuestHandler.QuestListReq, QuestHandler)
            end
        end
        return act
    end

    -- Silent direct ApiQuestGetRewardReq sender:
    -- Avoids RewardHandler:GetRewardInfo() 100k-row synchronous freeze, NormalQuestConfig[schema] nil crashes,
    -- Submited[id] permanent lockup, and OnRewardGet() audio/toast prefab spam!
    local function sendQuestRewardSilent(qId, catKind, listTbl)
        if not qId or not canSendQuestReward() then return false end
        local reqId = api_module and api_module.ApiQuestGetRewardReq
        local req = NetMessageMgr:GetStruct(reqId)
        if not req then return false end
        req.Id = qId
        NetMessageMgr:SendRequest(reqId, req, noopCb)
        st.sentQuestRewardMs = nowMs

        if catKind == "STRATEGIC" then
            if compVal and type(QuestData.StrategicQuests) == "table" and QuestData.StrategicQuests.Id == qId then
                QuestData.StrategicQuests.Stat = compVal
            end
            if type(QuestData.StrategicAchievedQuests) == "table" then
                QuestData.StrategicAchievedQuests[qId] = nil
            end
            if QuestHandler.GetStrategic and QuestHandler.GetStrategicQuestConfig then
                local curSq = QuestData.StrategicQuests
                if type(curSq) == "table" and curSq.Id and type(QuestHandler:GetStrategicQuestConfig(curSq.Id)) == "table" then
                    pcall(QuestHandler.GetStrategic, QuestHandler)
                end
            end
        elseif type(listTbl) == "table" and QuestHandler.SubmitQuest then
            pcall(QuestHandler.SubmitQuest, QuestHandler, qId, listTbl)
        end

        if type(QuestData.MainCompleted) == "number" and QuestData.MainCompleted > 0 then
            QuestData.MainCompleted = QuestData.MainCompleted - 1
        else
            QuestData.MainCompleted = 0
        end

        if EventMgr and EventMgr.DispatchEvent and EVENT_QUEST_UPDATED and UIObjectManager and UIObjectManager.GetUIObject then
            if not st.lastQuestUiEvtMs or (nowMs - st.lastQuestUiEvtMs) >= 2500 then
                local qUi = UIObjectManager:GetUIObject("QuestSystemMainPage")
                local hUi = UIObjectManager:GetUIObject("MapHudPanel")
                local uiOpen = (qUi and qUi.IsOpen and qUi:IsOpen()) or (hUi and hUi.IsOpen and hUi:IsOpen())
                if uiOpen then
                    st.lastQuestUiEvtMs = nowMs
                    local evType = (catKind == "STRATEGIC") and "updateStrategic" or "removeNormal"
                    pcall(EventMgr.DispatchEvent, EventMgr, EVENT_QUEST_UPDATED, { type = evType, ids = { qId } })
                end
            end
        end
        return true
    end

    -- 1B. Main Quest — Legacy Chapter Tasks & Chapter Completion Chest (0 Gem)
    if doMain and act < maxAct and type(QuestData.ChapterTask) == "table" and #QuestData.ChapterTask > 0 then
        local chTasks = QuestData.ChapterTask
        local achChStat = QuestData.kChapterStatusAchieved
        local clmChStat = QuestData.kChapterStatusClaimed
        local claimedCnt = 0
        for i = 1, #chTasks do
            local ct = chTasks[i]
            if type(ct) == "table" and ct.Id then
                if clmChStat ~= nil and ct.Status == clmChStat then
                    claimedCnt = claimedCnt + 1
                elseif achChStat ~= nil and ct.Status == achChStat and act < maxAct and QuestHandler.ChapterQuestRewardsReq and notBusyApi(api_module and api_module.ApiChapterGetRewardReq) then
                    local ck = "q_ch_task_" .. tostring(ct.Id)
                    if not cdMap[ck] or cdMap[ck] < nowMs then
                        local okReq = pcall(QuestHandler.ChapterQuestRewardsReq, QuestHandler, ct.Id, nil)
                        if okReq then
                            self:AutoGiftRecord(st, cdMap, nowMs, ck, 12000, 1, "QUEST_CHAPTER_TASK", "ChapterTask#" .. tostring(ct.Id))
                            act = act + 1
                            break
                        end
                    end
                end
            end
        end
        if act < maxAct and (QuestData.RewardCanClaimed == true or claimedCnt == #chTasks) and QuestHandler.ChapterRewardsReq and QuestHandler.GetCurrentChapterID and notBusyApi(api_module and api_module.ApiChapterGetRewardReq) then
            local okCid, curChId = pcall(QuestHandler.GetCurrentChapterID, QuestHandler)
            curChId = okCid and tonumber(curChId) or 0
            if curChId > 0 then
                local ck = "q_ch_done_" .. tostring(curChId)
                if not cdMap[ck] or cdMap[ck] < nowMs then
                    local chCfg = nil
                    if QuestHandler.GetChapterRewardsConfig then
                        local okCfg, cfgRes = pcall(QuestHandler.GetChapterRewardsConfig, QuestHandler, curChId)
                        if okCfg and type(cfgRes) == "table" then chCfg = cfgRes end
                    end
                    local reqLv = (chCfg and tonumber(chCfg.Level)) or 0
                    local myLv = (CityBuildHandler and CityBuildHandler.GetMyCityLevel and tonumber(CityBuildHandler:GetMyCityLevel())) or 1
                    if myLv >= reqLv and (QuestData.RewardCanClaimed == true or chCfg ~= nil) then
                        local okReq = pcall(QuestHandler.ChapterRewardsReq, QuestHandler, curChId, function()
                            if type(QuestData) == "table" then QuestData.RewardCanClaimed = false end
                        end)
                        if okReq then
                            QuestData.RewardCanClaimed = false
                            self:AutoGiftRecord(st, cdMap, nowMs, ck, 30000, 1, "QUEST_CHAPTER_BOX", "ChapterDone#" .. tostring(curChId))
                            act = act + 1
                        end
                    end
                end
            end
        end
    end

    -- 1C. Main Quest — StrategicQuests & StrategicAchievedQuests
    if doMain and act < maxAct and canSendQuestReward() then
        local sq = QuestData.StrategicQuests
        if QuestHandler.GetStrategic and QuestHandler.GetStrategicQuestConfig then
            for adv = 1, 8 do
                if type(sq) == "table" and sq.Id and compVal and sq.Stat == compVal and type(QuestHandler:GetStrategicQuestConfig(sq.Id)) == "table" then
                    local okAdv, resSq = pcall(QuestHandler.GetStrategic, QuestHandler)
                    if okAdv and type(resSq) == "table" and resSq.Id ~= sq.Id then
                        sq = resSq
                    else
                        break
                    end
                else
                    break
                end
            end
        end
        local claimedStrat = false
        if type(sq) == "table" and sq.Id and sq.Stat == achVal then
            local ck = "q_strat_" .. tostring(sq.Id)
            if not cdMap[ck] or cdMap[ck] < nowMs then
                if sendQuestRewardSilent(sq.Id, "STRATEGIC", nil) then
                    self:AutoGiftRecord(st, cdMap, nowMs, ck, 12000, 1, "QUEST_MAIN", "MainQuest#" .. tostring(sq.Id))
                    act = act + 1
                    claimedStrat = true
                end
            end
        end
        if not claimedStrat and act < maxAct and canSendQuestReward() and type(QuestData.StrategicAchievedQuests) == "table" then
            for qKey, aq in pairs(QuestData.StrategicAchievedQuests) do
                local qid = (type(aq) == "table" and aq.Id) or (type(qKey) == "number" and qKey) or nil
                local qst = (type(aq) == "table" and aq.Stat) or nil
                if qid and qst == achVal then
                    local ck = "q_strat_" .. tostring(qid)
                    if not cdMap[ck] or cdMap[ck] < nowMs then
                        if sendQuestRewardSilent(qid, "STRATEGIC", nil) then
                            self:AutoGiftRecord(st, cdMap, nowMs, ck, 12000, 1, "QUEST_MAIN", "MainQuest#" .. tostring(qid))
                            act = act + 1
                            break
                        end
                    end
                end
            end
        end
    end

    -- 1D. Main/Growth Quest — Newbie 7-Day Quests & Chests (0 Gem)
    if doMain and act < maxAct and QuestHandler.IsEnableNewbieTaskPage then
        local okNb, nbEn = pcall(QuestHandler.IsEnableNewbieTaskPage, QuestHandler)
        if okNb and nbEn == true then
            if type(QuestData.NewbieQuests) == "table" and QuestHandler.GetNewbieQuestReward and notBusyApi(api_module and api_module.ApiLimitQuestRewardReq) then
                local function tryClaimNbItem(nq)
                    if act >= maxAct or type(nq) ~= "table" or not nq.Id or nq.Stat ~= achVal then return false end
                    local ck = "q_nb_" .. tostring(nq.Id)
                    if not cdMap[ck] or cdMap[ck] < nowMs then
                        local okReq = pcall(QuestHandler.GetNewbieQuestReward, QuestHandler, nq.Id)
                        if okReq then
                            if compVal then nq.Stat = compVal end
                            self:AutoGiftRecord(st, cdMap, nowMs, ck, 15000, 1, "QUEST_MAIN", "NewbieQuest#" .. tostring(nq.Id))
                            act = act + 1
                            return true
                        end
                    end
                    return false
                end
                for _, nEntry in pairs(QuestData.NewbieQuests) do
                    if act >= maxAct then break end
                    if type(nEntry) == "table" then
                        if nEntry.Id then
                            if tryClaimNbItem(nEntry) then break end
                        else
                            local doneGroup = false
                            for _, subNq in pairs(nEntry) do
                                if tryClaimNbItem(subNq) then doneGroup = true; break end
                            end
                            if doneGroup then break end
                        end
                    end
                end
            end
            if act < maxAct and type(QuestData.NewbieChests) == "table" and QuestHandler.CanGetNewbieChest and QuestHandler.GetNewbieChestReward and notBusyApi(api_module and api_module.ApiLimitQuestChestReq) then
                for idx = 1, #QuestData.NewbieChests do
                    if act >= maxAct then break end
                    local okC, cObj = pcall(QuestHandler.CanGetNewbieChest, QuestHandler, idx)
                    if okC and type(cObj) == "table" and cObj.ChestId and not cObj.Completed then
                        local ck = "q_nb_box_" .. tostring(cObj.ChestId)
                        if not cdMap[ck] or cdMap[ck] < nowMs then
                            local okReq = pcall(QuestHandler.GetNewbieChestReward, QuestHandler, idx, cObj)
                            if okReq then
                                cObj.Completed = true
                                self:AutoGiftRecord(st, cdMap, nowMs, ck, 20000, 1, "QUEST_MAIN", "NewbieChest#" .. tostring(cObj.ChestId))
                                act = act + 1
                                break
                            end
                        end
                    end
                end
            end
        end
    end

    -- 2. Side Quests (Nhiem Vu Phu — NormalQuests, KvkQuests, ReflowQuests)
    if doSide and act < maxAct and canSendQuestReward() then
        local sideLists = {
            { tbl = QuestData.NormalQuests, tag = "SideQuest#" },
            { tbl = QuestData.KvkQuests,    tag = "KvkQuest#"  },
            { tbl = QuestData.ReflowQuests, tag = "ReflowQuest#" }
        }
        for li = 1, #sideLists do
            if act >= maxAct or not canSendQuestReward() then break end
            local lst = sideLists[li].tbl
            local pfx = sideLists[li].tag
            if type(lst) == "table" then
                for _, q in pairs(lst) do
                    if act >= maxAct or not canSendQuestReward() then break end
                    if type(q) == "table" and q.Id and q.Stat == achVal then
                        local ck = "q_side_" .. tostring(q.Id)
                        if not cdMap[ck] or cdMap[ck] < nowMs then
                            if sendQuestRewardSilent(q.Id, "SIDE", lst) then
                                self:AutoGiftRecord(st, cdMap, nowMs, ck, 12000, 2, "QUEST_SIDE", pfx .. tostring(q.Id))
                                act = act + 1
                                break
                            end
                        end
                    end
                end
            end
        end
    end

    return act
end
""", '@VH_AutoGiftClaimQuests.lua')
    p_agq['src'] = vip_src

    p_agd = compile_lua_proto(r"""
return function(self, nowMs, st, cdMap, maxAct)
    local act = 0
    if not QuestHandler or not QuestData or not message_pb then return 0 end
    if not QuestHandler.isInit then return 0 end
    local achVal = message_pb.Quest and message_pb.Quest.Achieved
    if not achVal then return 0 end

    if QuestHandler.IsDailyQuestUnlocked then
        local okUnl, unl = pcall(QuestHandler.IsDailyQuestUnlocked, QuestHandler)
        if okUnl and not unl then return 0 end
    end

    local noopCb = function() end
    local function notBusyApi(reqType)
        if reqType and NetMessageMgr and NetMessageMgr.HasRequest then
            if NetMessageMgr:HasRequest(reqType) then return false end
        end
        return true
    end

    -- 1. Individual Daily Quests (direct ApiQuestGetRewardReq, zero RewardHandler:GetRewardInfo freeze!)
    local qReqId = api_module and api_module.ApiQuestGetRewardReq
    if act < maxAct and qReqId and st.sentQuestRewardMs ~= nowMs and type(QuestData.DailyQuests) == "table" and NetMessageMgr and NetMessageMgr.GetStruct and NetMessageMgr.SendRequest and notBusyApi(qReqId) then
        for _, dq in pairs(QuestData.DailyQuests) do
            if act >= maxAct then break end
            if type(dq) == "table" and dq.Id and dq.Stat == achVal then
                local ck = "dq_" .. tostring(dq.Id)
                if not cdMap[ck] or cdMap[ck] < nowMs then
                    local req = NetMessageMgr:GetStruct(qReqId)
                    if req then
                        req.Id = dq.Id
                        NetMessageMgr:SendRequest(qReqId, req, noopCb)
                        st.sentQuestRewardMs = nowMs
                        if QuestHandler.SubmitQuest then
                            pcall(QuestHandler.SubmitQuest, QuestHandler, dq.Id, QuestData.DailyQuests)
                        end
                        if type(QuestData.MainCompleted) == "number" and QuestData.MainCompleted > 0 then
                            QuestData.MainCompleted = QuestData.MainCompleted - 1
                        else
                            QuestData.MainCompleted = 0
                        end
                        self:AutoGiftRecord(st, cdMap, nowMs, ck, 12000, 3, "DAILY_QUEST", "DailyQuest#" .. tostring(dq.Id))
                        act = act + 1
                        break
                    end
                end
            end
        end
    end

    -- 2. Daily Activity Score Chests (20/40/60/80/100) — ensure DailyQuestChest table is initialized first!
    if act < maxAct and type(QuestData.Chests) == "table" and type(QuestData.QuestScores) == "number" and QuestHandler.CanGetChest and QuestHandler.GetChestReward and notBusyApi(api_module and api_module.ApiQuestChestRewardReq) then
        if not QuestHandler.isDailyQuestChestMerged and QuestHandler.InitDailyQuestChest then
            pcall(QuestHandler.InitDailyQuestChest, QuestHandler)
        end
        local chests = QuestData.Chests
        for i = 1, #chests do
            if act >= maxAct then break end
            local ch = chests[i]
            if type(ch) == "table" and not ch.Completed and ch.ChestId then
                local scoreOk = true
                if QuestHandler.GetDailyQuestChest then
                    local okDc, chCfg = pcall(QuestHandler.GetDailyQuestChest, QuestHandler, ch.ChestId)
                    if okDc and type(chCfg) == "table" and type(chCfg.Score) == "number" then
                        scoreOk = (QuestData.QuestScores >= chCfg.Score)
                    end
                end
                if scoreOk then
                    local okCan, cObj = pcall(QuestHandler.CanGetChest, QuestHandler, i)
                    if okCan and type(cObj) == "table" and cObj.ChestId and not cObj.Completed then
                        local ck = "dq_box_" .. tostring(cObj.ChestId)
                        if not cdMap[ck] or cdMap[ck] < nowMs then
                            local okReq = pcall(QuestHandler.GetChestReward, QuestHandler, cObj)
                            if okReq then
                                self:AutoGiftRecord(st, cdMap, nowMs, ck, 15000, 3, "DAILY_CHEST", "ActivityChest#" .. tostring(cObj.ChestId))
                                act = act + 1
                                break
                            end
                        end
                    end
                end
            end
        end
    end

    return act
end
""", '@VH_AutoGiftClaimDaily.lua')
    p_agd['src'] = vip_src

    p_agvm = compile_lua_proto(r"""
return function(self, nowMs, st, cdMap, maxAct, doVip)
    local act = 0
    if not doVip then return 0 end
    if not self or not self.m_isInit or type(VipData) ~= "table" then return 0 end

    -- Pure-Lua day-rollover check (NEVER call self:Update() without dt!)
    local rk = "vip_day_roll_chk"
    if (not cdMap[rk] or cdMap[rk] < nowMs) and GameRoot_IsMainLand and GameRoot_IsMainLand() == true and GameTimer and GameTimer.DayOffsetFromTime then
        cdMap[rk] = nowMs + 60000
        if not VipData.CanGetFreePoint and type(VipData.LastFreePointGet) == "number" and VipData.LastFreePointGet > 0 then
            local offP = GameTimer:DayOffsetFromTime(VipData.LastFreePointGet)
            if type(offP) == "number" and offP > 0 then
                VipData.CanGetFreePoint = true
            end
        end
        if not VipData.CanGetFreeBox and type(VipData.LastFreeGiftGetTime) == "number" and VipData.LastFreeGiftGetTime > 0 then
            local offB = GameTimer:DayOffsetFromTime(VipData.LastFreeGiftGetTime)
            if type(offB) == "number" and offB > 0 then
                VipData.CanGetFreeBox = true
            end
        end
    end

    local function canSendApi(reqType)
        if not reqType then return true end
        if NetMessageMgr and NetMessageMgr.HasRequest then
            if NetMessageMgr:HasRequest(reqType) then return false end
        end
        return true
    end

    -- 1. Ruong VIP (Ruong diem VIP mien phi moi ngay — ApiVipFreePointGetReq, 0 Gem)
    if act < maxAct and VipData.CanGetFreePoint == true and self.ClaimPoint and canSendApi(api_module and api_module.ApiVipFreePointGetReq) then
        local ck = "vip_free_pt"
        if not cdMap[ck] or cdMap[ck] < nowMs then
            self:ClaimPoint(function()
                if type(VipData) == "table" then VipData.CanGetFreePoint = false end
            end)
            self:AutoGiftRecord(st, cdMap, nowMs, ck, 120000, 4, "VIP_POINT", "VipDailyPointChest")
            act = act + 1
        end
    end

    -- 2. Ruong VIP Moi Ngay (Ruong dac quyen VIP mien phi moi ngay — ApiVipGiftGetReq, 0 Gem)
    if act < maxAct and VipData.CanGetFreeBox == true and self.ClaimDaily and canSendApi(api_module and api_module.ApiVipGiftGetReq) then
        local ck = "vip_free_box"
        if not cdMap[ck] or cdMap[ck] < nowMs then
            self:ClaimDaily(function()
                if type(VipData) == "table" then VipData.CanGetFreeBox = false end
            end)
            self:AutoGiftRecord(st, cdMap, nowMs, ck, 120000, 4, "VIP_BOX", "VipDailyFreeBox")
            act = act + 1
        end
    end

    return act
end
""", '@VH_AutoGiftClaimVipAndMail.lua')
    p_agvm['src'] = vip_src

    p_ageb = compile_lua_proto(r"""
return function(self, nowMs, st, cdMap, maxAct)
    local act = 0
    local nowSec = math.floor(nowMs / 1000)
    if GameTimer and GameTimer.ServerTimeSec then
        local okT, ts = pcall(GameTimer.ServerTimeSec, GameTimer)
        if okT and ts and ts > 0 then nowSec = ts end
    end

    -- 1. Daily Special Offer Free Chest (ApiGetDailyFreeGiftReq — 100% Free)
    if act < maxAct and IAPHandler and IAPHandler.GetDailyFreeGift and NetMessageMgr and api_module and api_module.ApiGetDailyFreeGiftReq then
        local okD, dfg = pcall(IAPHandler.GetDailyFreeGift, IAPHandler)
        if okD and type(dfg) == "table" and dfg.Opened == false then
            local ck = "iap_daily_free_gift"
            if not cdMap[ck] or cdMap[ck] < nowMs then
                local okH, inF = pcall(NetMessageMgr.HasRequest, NetMessageMgr, api_module.ApiGetDailyFreeGiftReq)
                if not (okH and inF) then
                    local okS = pcall(function()
                        local req = NetMessageMgr:GetStruct(api_module.ApiGetDailyFreeGiftReq)
                        NetMessageMgr:SendRequest(api_module.ApiGetDailyFreeGiftReq, req, function(isOk, content)
                            if isOk and content and IAPHandler and IAPHandler.SetDailyFreeGift then
                                pcall(IAPHandler.SetDailyFreeGift, IAPHandler, content)
                            end
                        end, api_module.ApiGetDailyFreeGiftAck)
                    end)
                    if okS then
                        self:AutoGiftRecord(st, cdMap, nowMs, ck, 90000, 5, "DAILY_OFFER_FREE", "DailySpecialFreeChest")
                        act = act + 1
                    end
                end
            end
        end
    end

    -- 2. Returnee / WelcomeBack Daily Free Chest (ApiGetReflowDailyFreeGiftReq — 100% Free)
    if act < maxAct and WelcomebackHandler and WelcomebackHandler.GetDailyFreeGift and NetMessageMgr and api_module and api_module.ApiGetReflowDailyFreeGiftReq then
        local okW, wfg = pcall(WelcomebackHandler.GetDailyFreeGift, WelcomebackHandler)
        if okW and type(wfg) == "table" and wfg.Opened == false then
            local ck = "wb_daily_free_gift"
            if not cdMap[ck] or cdMap[ck] < nowMs then
                local okH, inF = pcall(NetMessageMgr.HasRequest, NetMessageMgr, api_module.ApiGetReflowDailyFreeGiftReq)
                if not (okH and inF) then
                    local okS = pcall(function()
                        local req = NetMessageMgr:GetStruct(api_module.ApiGetReflowDailyFreeGiftReq)
                        NetMessageMgr:SendRequest(api_module.ApiGetReflowDailyFreeGiftReq, req, function(isOk, content)
                            if isOk and content and WelcomebackHandler and WelcomebackHandler.SetDailyFreeGift then
                                pcall(WelcomebackHandler.SetDailyFreeGift, WelcomebackHandler, content)
                            end
                        end, api_module.ApiGetReflowDailyFreeGiftAck)
                    end)
                    if okS then
                        self:AutoGiftRecord(st, cdMap, nowMs, ck, 90000, 5, "REFLOW_FREE", "WelcomeBackFreeChest")
                        act = act + 1
                    end
                end
            end
        end
    end

    -- 3. Event FreeLoot (Anniversary / Facebook / RushServer free daily loot)
    if act < maxAct and EventData and type(EventData.FreeLootData) == "table" and EventHandler and EventHandler.RequestFreeLoot then
        for flId, flObj in pairs(EventData.FreeLootData) do
            if act >= maxAct then break end
            if type(flObj) == "table" and flObj.GetLooted == false then
                local ck = "ev_freeloot_" .. tostring(flId)
                if not cdMap[ck] or cdMap[ck] < nowMs then
                    local okR = pcall(EventHandler.RequestFreeLoot, EventHandler, flId)
                    if okR then
                        self:AutoGiftRecord(st, cdMap, nowMs, ck, 90000, 5, "EVENT_FREELOOT", "FreeLoot#" .. tostring(flId))
                        act = act + 1
                    end
                end
            end
        end
    end

    -- 4. Server Events (Strict 0-Cost Safe Task/SignIn/Login UIType Whitelist)
    if act < maxAct and EventData and type(EventData.ServerEventData) == "table" and EventData.EventUIType and EventData.TaskState and EventHandler and EventHandler.GetTaskState and EventHandler.PlayerEventLootGetReq and message_pb and message_pb.PlayerEventLootGetReq then
        local uiT = EventData.EventUIType
        local finState = EventData.TaskState.Finished
        local lootTypeTask = message_pb.PlayerEventLootGetReq.EventLootTypeTask
        local safeTypes = {}
        local safeNames = {
            "NORMAL", "DAY", "ORDER_BY_DAY", "ORDER_BY_DAY_3", "PCLogin", "STAGE", "ORDER_BY_STAGE",
            "PVE", "PersonalPowerUp", "SpecialEventChallenge", "NewbieSigninGetHero", "Civilization_Login",
            "EGYPT_DLC_LOGIN", "ANNIVESARY_DLC_LOGIN", "HeroPath", "KvkMidEvent",
            "PersonalAchievement", "UnionAchievement", "KingdomAchievement"
        }
        for i = 1, #safeNames do
            local v = uiT[safeNames[i]]
            if v ~= nil then safeTypes[v] = true end
        end

        for evId, ev in pairs(EventData.ServerEventData) do
            if act >= maxAct then break end
            if type(ev) == "table" and ev.UIType and safeTypes[ev.UIType] and (not ev.EndTime or ev.EndTime <= 0 or ev.EndTime > nowSec) then
                local ownerId = ev.ID or evId
                local tSrv = ev.TargetServerId
                if type(ev.Tasks) == "table" then
                    for _, tk in ipairs(ev.Tasks) do
                        if act >= maxAct then break end
                        if type(tk) == "table" and tk.TaskID and not tk.CostGem and not tk.CostItem and (not tk.ExchangeMax or tk.ExchangeMax == 0) then
                            local okSt, tSt = pcall(EventHandler.GetTaskState, EventHandler, ownerId, tk.TaskID)
                            if okSt and tSt == finState then
                                local ck = "ev_tk_" .. tostring(ownerId) .. "_" .. tostring(tk.TaskID)
                                if not cdMap[ck] or cdMap[ck] < nowMs then
                                    local okR = pcall(EventHandler.PlayerEventLootGetReq, EventHandler, ownerId, tk.TaskID, tSrv, nil, lootTypeTask, 0)
                                    if okR then
                                        self:AutoGiftRecord(st, cdMap, nowMs, ck, 60000, 5, "EVENT_TASK", "Ev" .. tostring(ownerId) .. "#" .. tostring(tk.TaskID))
                                        act = act + 1
                                    end
                                end
                            end
                        end
                    end
                end
                if act < maxAct and type(ev.SubEvents) == "table" then
                    for _, sub in ipairs(ev.SubEvents) do
                        if act >= maxAct then break end
                        if type(sub) == "table" and sub.ID and type(sub.Tasks) == "table" then
                            local stageOk = true
                            if ev.UIType == uiT.STAGE and EventHandler.GetEventStage and EventData.EventStatus then
                                local okSg, sg = pcall(EventHandler.GetEventStage, EventHandler, sub)
                                if not (okSg and sg == EventData.EventStatus.Active) then stageOk = false end
                            end
                            if stageOk then
                                local subSrv = sub.TargetServerId or tSrv
                                for _, stk in ipairs(sub.Tasks) do
                                    if act >= maxAct then break end
                                    if type(stk) == "table" and stk.TaskID and not stk.CostGem and not stk.CostItem and (not stk.ExchangeMax or stk.ExchangeMax == 0) then
                                        local okSt, tSt = pcall(EventHandler.GetTaskState, EventHandler, sub.ID, stk.TaskID)
                                        if okSt and tSt == finState then
                                            local ck = "ev_sub_" .. tostring(sub.ID) .. "_" .. tostring(stk.TaskID)
                                            if not cdMap[ck] or cdMap[ck] < nowMs then
                                                local okR = pcall(EventHandler.PlayerEventLootGetReq, EventHandler, sub.ID, stk.TaskID, subSrv, nil, lootTypeTask, 0)
                                                if okR then
                                                    self:AutoGiftRecord(st, cdMap, nowMs, ck, 60000, 5, "EVENT_TASK", "SubEv" .. tostring(sub.ID) .. "#" .. tostring(stk.TaskID))
                                                    act = act + 1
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
    end

    -- 5. BattlePass Free Tier ONLY (Daily Free EXP + Finished Missions + Free Level Rewards)
    -- NOTE: CommonBattlePassHandler is a prototype class (m_TimeInfo == nil on class table), NOT a singleton!
    -- Always verify type(bp.m_TimeInfo) == "table" before calling bp:isDataValid() to avoid nil indexing.
    if act < maxAct and BattlePassData and EventData and EventData.TaskState then
        local finTask = EventData.TaskState.Finished
        local bpList = {
            { h = BattlePassHandler, tag = "BP" },
            { h = BeginnerBattlePassHandler, tag = "BegBP" },
            { h = NewbieBattlePassHandler, tag = "NewBP" }
        }
        if CommonBattlePassMgr and type(CommonBattlePassMgr.m_Handlers) == "table" then
            for k, inst in pairs(CommonBattlePassMgr.m_Handlers) do
                if type(inst) == "table" and type(inst.m_TimeInfo) == "table" then
                    bpList[#bpList + 1] = { h = inst, tag = "ComBP" .. tostring(k) }
                end
            end
        end
        for bi = 1, #bpList do
            if act >= maxAct then break end
            local bp = bpList[bi].h
            local bTag = bpList[bi].tag
            if type(bp) == "table" and type(bp.m_TimeInfo) == "table" and (bp.m_TimeInfo.EndTime or 0) > nowSec and bp.isDataValid then
                local okV, valid = pcall(bp.isDataValid, bp)
                if okV and valid then
                    -- 5a. Daily Free EXP
                    if act < maxAct and bp.GetDailyStatus and bp.RequestBattlePassDailyExp and BattlePassData.DailyStatusFinished then
                        local okD, dSt = pcall(bp.GetDailyStatus, bp)
                        if okD and dSt == BattlePassData.DailyStatusFinished then
                            local ck = bTag .. "_daily_exp"
                            if not cdMap[ck] or cdMap[ck] < nowMs then
                                local okR = pcall(bp.RequestBattlePassDailyExp, bp)
                                if okR then
                                    self:AutoGiftRecord(st, cdMap, nowMs, ck, 60000, 5, "BP_DAILY", bTag .. "_DailyExp")
                                    act = act + 1
                                end
                            end
                        end
                    end
                    -- 5b. Season & Weekly Tasks
                    if act < maxAct and bp.GetMissionList and bp.RequestBattlePassGetTaskReward then
                        local mSeason = BattlePassData.MissionTypeSeason or 2
                        local okMs, sList = pcall(bp.GetMissionList, bp, mSeason, 0)
                        if okMs and type(sList) == "table" then
                            for _, m in ipairs(sList) do
                                if act >= maxAct then break end
                                if type(m) == "table" and m.TaskID and m.TaskStatus == finTask then
                                    local ck = bTag .. "_stask_" .. tostring(m.TaskID)
                                    if not cdMap[ck] or cdMap[ck] < nowMs then
                                        local okR = pcall(bp.RequestBattlePassGetTaskReward, bp, mSeason, m.TaskID, 0)
                                        if okR then
                                            self:AutoGiftRecord(st, cdMap, nowMs, ck, 60000, 5, "BP_TASK", bTag .. "_Task#" .. tostring(m.TaskID))
                                            act = act + 1
                                        end
                                    end
                                end
                            end
                        end
                        local mWeek = BattlePassData.MissionTypeWeek or 1
                        local wMax = BattlePassData.WeekNum or 5
                        for w = 1, wMax do
                            if act >= maxAct then break end
                            local okMw, wList = pcall(bp.GetMissionList, bp, mWeek, w)
                            if okMw and type(wList) == "table" then
                                for _, m in ipairs(wList) do
                                    if act >= maxAct then break end
                                    if type(m) == "table" and m.TaskID and m.TaskStatus == finTask then
                                        local ck = bTag .. "_wtask_" .. tostring(w) .. "_" .. tostring(m.TaskID)
                                        if not cdMap[ck] or cdMap[ck] < nowMs then
                                            local okR = pcall(bp.RequestBattlePassGetTaskReward, bp, mWeek, m.TaskID, w - 1)
                                            if okR then
                                                self:AutoGiftRecord(st, cdMap, nowMs, ck, 60000, 5, "BP_TASK", bTag .. "_W" .. tostring(w) .. "#" .. tostring(m.TaskID))
                                                act = act + 1
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                    -- 5c. Free Level Rewards ONLY (RewardTypeFree = 1)
                    if act < maxAct and bp.GetLevelInfo and bp.GetRewardList and bp.RequestBattlePassGetLevelReward and BattlePassData.RewardTypeFree then
                        local okLv, lvInfo = pcall(bp.GetLevelInfo, bp)
                        local okRw, rwList = pcall(bp.GetRewardList, bp)
                        local curLv = (okLv and type(lvInfo) == "table" and lvInfo.Level) or 0
                        if okRw and type(rwList) == "table" and curLv > 0 then
                            for lv = 1, curLv do
                                if act >= maxAct then break end
                                local rw = rwList[lv]
                                if type(rw) == "table" and not rw.FreeGet and type(rw.FreeLoot) == "table" and (rw.FreeLoot.Type or 0) > 0 and (rw.FreeLoot.SubType or 0) > 0 and (rw.FreeLoot.Value or 0) > 0 then
                                    local targetLv = rw.Level or lv
                                    local ck = bTag .. "_frelv_" .. tostring(targetLv)
                                    if not cdMap[ck] or cdMap[ck] < nowMs then
                                        local okR = pcall(bp.RequestBattlePassGetLevelReward, bp, targetLv, BattlePassData.RewardTypeFree)
                                        if okR then
                                            self:AutoGiftRecord(st, cdMap, nowMs, ck, 60000, 5, "BP_FREE_LV", bTag .. "_Lv" .. tostring(targetLv))
                                            act = act + 1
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

    return act
end
""", '@VH_AutoGiftClaimEventsAndBP.lua')
    p_ageb['src'] = vip_src

    p_ago = compile_lua_proto(r"""
return function(self, nowMs, st, cdMap, maxAct)
    local act = 0
    local noopCb = function() end

    -- 1. Tavern Free Chests ONLY (0 Keys, 0 Gems — strictly TavernDrawReq.Free with Times = 1)
    if act < maxAct and TavernHandler and CityBuildHandler and const_pb and message_pb and message_pb.TavernDrawReq and message_pb.TavernDrawReq.Free then
        local okTv, tvObj = pcall(CityBuildHandler.GetBuildingObjMaxLv, CityBuildHandler, const_pb.Tavern)
        if okTv and tvObj ~= nil then
            local okInit, isInit = pcall(TavernHandler.IsInit, TavernHandler)
            if not (okInit and isInit) then
                local sk = "sync_tavern_info"
                if not cdMap[sk] or cdMap[sk] < nowMs then
                    cdMap[sk] = nowMs + 60000
                    if TavernHandler.RequestInfo then pcall(TavernHandler.RequestInfo, TavernHandler) end
                end
            elseif TavernHandler.Draw then
                local freeEnum = message_pb.TavernDrawReq.Free
                local pools = {
                    { chk = TavernHandler.IsLegendFree, pool = const_pb.ScriptPool,      tag = "TavernLegendFree" },
                    { chk = TavernHandler.IsEquipFree,  pool = const_pb.EquMaterialPool, tag = "TavernEquipFree"  },
                    { chk = TavernHandler.IsRareFree,   pool = const_pb.SeniorPool,      tag = "TavernGoldFree"   },
                    { chk = TavernHandler.IsNormalFree, pool = const_pb.NormalPool,      tag = "TavernSilverFree" }
                }
                for pi = 1, #pools do
                    if act >= maxAct then break end
                    local p = pools[pi]
                    if p.chk and p.pool then
                        local okF, isFree = pcall(p.chk, TavernHandler)
                        if okF and isFree then
                            local ck = "tav_free_" .. p.tag
                            if not _G.__rok_tav_cd then _G.__rok_tav_cd = {} end
                            if (not cdMap[ck] or cdMap[ck] < nowMs) and (not _G.__rok_tav_cd[p.tag] or _G.__rok_tav_cd[p.tag] < nowMs) then
                                local okD = pcall(TavernHandler.Draw, TavernHandler, p.pool, freeEnum, 1, noopCb)
                                if okD then
                                    _G.__rok_tav_cd[p.tag] = nowMs + 45000
                                    self:AutoGiftRecord(st, cdMap, nowMs, ck, 45000, 6, "TAVERN_FREE", p.tag)
                                    act = act + 1
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    -- 2. Alliance Free Gifts, Crystal Treasures, Big Gifts, Territory Rss & Free Help
    if act < maxAct and AllianceHandler and AllianceHandler.CheckInAlliance then
        local okIn, inAlli = pcall(AllianceHandler.CheckInAlliance, AllianceHandler)
        if okIn and inAlli then
            -- 2a. Free Alliance Help
            if act < maxAct and AllianceHandler.GetHelpList and AllianceHandler.HelpOthers then
                local okH, hList = pcall(AllianceHandler.GetHelpList, AllianceHandler)
                if okH and type(hList) == "table" and #hList > 0 then
                    local ck = "alli_free_help"
                    if not cdMap[ck] or cdMap[ck] < nowMs then
                        local okS = pcall(AllianceHandler.HelpOthers, AllianceHandler, nil, nil, true)
                        if okS then
                            self:AutoGiftRecord(st, cdMap, nowMs, ck, 12000, 6, "ALLIANCE_HELP", "HelpAllx" .. tostring(#hList))
                            act = act + 1
                        end
                    end
                end
            end
            -- 2b. Alliance Territory Resources
            if act < maxAct and AllianceHandler.GetMyAllianceRes and AllianceHandler.AsHarvestResReq then
                local okR, _, canHarv = pcall(AllianceHandler.GetMyAllianceRes, AllianceHandler)
                if okR and canHarv then
                    local ck = "alli_terr_rss"
                    if not cdMap[ck] or cdMap[ck] < nowMs then
                        local okS = pcall(AllianceHandler.AsHarvestResReq, AllianceHandler)
                        if okS then
                            self:AutoGiftRecord(st, cdMap, nowMs, ck, 120000, 6, "ALLIANCE_RSS", "AllianceTerritoryRss")
                            act = act + 1
                        end
                    end
                end
            end
            -- 2c. Alliance Normal Gifts, Crystal Treasures & Big Gifts
            if act < maxAct and AllianceGiftHandler then
                local okRdy, rdy = false, false
                if AllianceGiftHandler.IsReady then okRdy, rdy = pcall(AllianceGiftHandler.IsReady, AllianceGiftHandler) end
                if not (okRdy and rdy) then
                    local sk = "sync_alli_gift"
                    if not cdMap[sk] or cdMap[sk] < nowMs then
                        cdMap[sk] = nowMs + 90000
                        if AllianceGiftHandler.ReqAllGiftInfo then pcall(AllianceGiftHandler.ReqAllGiftInfo, AllianceGiftHandler) end
                    end
                else
                    if act < maxAct and AllianceGiftHandler.CalNormalCanOpenGift and AllianceGiftHandler.ReqOpenAllNormalGifts then
                        local okN, canOpen = pcall(AllianceGiftHandler.CalNormalCanOpenGift, AllianceGiftHandler)
                        if okN and type(canOpen) == "table" then
                            for q = 1, #canOpen do
                                if act >= maxAct then break end
                                if type(canOpen[q]) == "table" and #canOpen[q] > 0 then
                                    local ck = "alli_ngift_" .. tostring(q)
                                    if not cdMap[ck] or cdMap[ck] < nowMs then
                                        local cnt = #canOpen[q]
                                        local okS = pcall(AllianceGiftHandler.ReqOpenAllNormalGifts, AllianceGiftHandler, q, noopCb)
                                        if okS then
                                            self:AutoGiftRecord(st, cdMap, nowMs, ck, 25000, 6, "ALLIANCE_GIFT", "NormalGiftQ" .. tostring(q) .. "x" .. tostring(cnt))
                                            if cnt > 1 then
                                                st.total = (st.total or 0) + (cnt - 1)
                                                st.c6 = (st.c6 or 0) + (cnt - 1)
                                            end
                                            act = act + 1
                                        end
                                    end
                                end
                            end
                        end
                    end
                    if act < maxAct and AllianceGiftHandler.CollectOpenableTreasures and NetMessageMgr and api_module and api_module.ApiAsOpenGiftReq then
                        local okTr, trList = pcall(AllianceGiftHandler.CollectOpenableTreasures, AllianceGiftHandler, -1)
                        if okTr and type(trList) == "table" and #trList > 0 then
                            local ck = "alli_crystal_tr"
                            if not cdMap[ck] or cdMap[ck] < nowMs then
                                local okH, hasR = pcall(NetMessageMgr.HasRequest, NetMessageMgr, api_module.ApiAsOpenGiftReq)
                                if not (okH and hasR) then
                                    local cnt = #trList
                                    local okS = pcall(function()
                                        local req = NetMessageMgr:GetStruct(api_module.ApiAsOpenGiftReq)
                                        for _, tv in ipairs(trList) do
                                            if tv and tv.id then req.Ids:append(tv.id) end
                                        end
                                        NetMessageMgr:SendRequest(api_module.ApiAsOpenGiftReq, req, noopCb, api_module.ApiAsOpenGiftAck)
                                    end)
                                    if okS then
                                        self:AutoGiftRecord(st, cdMap, nowMs, ck, 30000, 6, "ALLIANCE_GIFT", "CrystalTreasurex" .. tostring(cnt))
                                        act = act + 1
                                    end
                                end
                            end
                        end
                    end
                    if act < maxAct and AllianceGiftHandler.GetBigGifts and AllianceGiftHandler.ReqOpenBigGift then
                        if AllianceGiftHandler.RemoveTimeOutBigGift then pcall(AllianceGiftHandler.RemoveTimeOutBigGift, AllianceGiftHandler) end
                        local okBg, bigs = pcall(AllianceGiftHandler.GetBigGifts, AllianceGiftHandler)
                        if okBg and type(bigs) == "table" and #bigs > 0 then
                            local ck = "alli_big_gift"
                            if not cdMap[ck] or cdMap[ck] < nowMs then
                                local okS = pcall(AllianceGiftHandler.ReqOpenBigGift, AllianceGiftHandler, noopCb)
                                if okS then
                                    self:AutoGiftRecord(st, cdMap, nowMs, ck, 20000, 6, "ALLIANCE_GIFT", "RareBigChest")
                                    act = act + 1
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    -- 3. Achievements (Stage Rewards, Individual Completed Rewards & Great Achievements)
    if act < maxAct and AchievementHandler then
        local skA = "sync_achieve_init"
        if not cdMap[skA] or cdMap[skA] < nowMs then
            cdMap[skA] = nowMs + 180000
            if AchievementHandler.MergeConfig then pcall(AchievementHandler.MergeConfig, AchievementHandler) end
            if AchievementHandler.RequestAchievementList then pcall(AchievementHandler.RequestAchievementList, AchievementHandler) end
        end
        if AchievementHandler.GetStages and AchievementHandler.IsRewardCanClaimed and AchievementHandler.GetReward then
            for t = 0, 12 do
                if act >= maxAct then break end
                local okSg, stages = pcall(AchievementHandler.GetStages, AchievementHandler, t)
                if okSg and type(stages) == "table" then
                    for _, stg in pairs(stages) do
                        if act >= maxAct then break end
                        if type(stg) == "table" and stg.ID then
                            local okC, canCl = pcall(AchievementHandler.IsRewardCanClaimed, AchievementHandler, stg.ID)
                            if okC and canCl then
                                local ck = "acv_stg_" .. tostring(stg.ID)
                                if not cdMap[ck] or cdMap[ck] < nowMs then
                                    local okR = pcall(AchievementHandler.GetReward, AchievementHandler, stg.ID, noopCb)
                                    if okR then
                                        self:AutoGiftRecord(st, cdMap, nowMs, ck, 60000, 6, "ACHIEVEMENT", "Stage#" .. tostring(stg.ID))
                                        act = act + 1
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        if act < maxAct and AchievementHandler.GetList and AchievementHandler.isAchievementRewardClaimed and AchievementHandler.RequestGetAchieveReward then
            for t = 1, 12 do
                if act >= maxAct then break end
                local okL, aList = pcall(AchievementHandler.GetList, AchievementHandler, t)
                if okL and type(aList) == "table" then
                    for _, acv in ipairs(aList) do
                        if act >= maxAct then break end
                        if type(acv) == "table" and acv.ID and (acv.CompletedTime or 0) > 0 then
                            local okCl, claimed = pcall(AchievementHandler.isAchievementRewardClaimed, AchievementHandler, acv.ID)
                            if okCl and not claimed then
                                local ck = "acv_item_" .. tostring(acv.ID)
                                if not cdMap[ck] or cdMap[ck] < nowMs then
                                    local okR = pcall(AchievementHandler.RequestGetAchieveReward, AchievementHandler, acv.ID, noopCb)
                                    if okR then
                                        self:AutoGiftRecord(st, cdMap, nowMs, ck, 60000, 6, "ACHIEVEMENT", "Achieve#" .. tostring(acv.ID))
                                        act = act + 1
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    -- 4. Expedition Daily Free Chest & Sunset Rift Hang-Up Free Chest
    if act < maxAct and ScenarioHandler then
        if ScenarioHandler.HasAnyDirectReward and ScenarioHandler.GetScenarioRewardReq then
            local okEx, hasEx = pcall(ScenarioHandler.HasAnyDirectReward, ScenarioHandler)
            if okEx and hasEx then
                local ck = "scen_exped_daily"
                if not cdMap[ck] or cdMap[ck] < nowMs then
                    local okR = pcall(ScenarioHandler.GetScenarioRewardReq, ScenarioHandler, 0, true, noopCb)
                    if okR then
                        self:AutoGiftRecord(st, cdMap, nowMs, ck, 90000, 6, "EXPEDITION", "ExpeditionDailyChest")
                        act = act + 1
                    end
                end
            end
        end
        if act < maxAct and ScenarioHandler.GetRiftScenarioReddotNum and ScenarioHandler.ReqGetRiftScenarioHangupReward then
            local okRf, rfNum = pcall(ScenarioHandler.GetRiftScenarioReddotNum, ScenarioHandler)
            if okRf and rfNum and rfNum > 0 then
                local ck = "scen_rift_hangup"
                if (not cdMap[ck] or cdMap[ck] < nowMs) and (not _G.__rok_rift_hangup_ms or _G.__rok_rift_hangup_ms < nowMs) then
                    local okR = pcall(ScenarioHandler.ReqGetRiftScenarioHangupReward, ScenarioHandler)
                    if okR then
                        _G.__rok_rift_hangup_ms = nowMs + 90000
                        self:AutoGiftRecord(st, cdMap, nowMs, ck, 90000, 6, "SUNSET_RIFT", "RiftHangupChest")
                        act = act + 1
                    end
                end
            end
        end
    end

    return act
end
""", '@VH_AutoGiftClaimOthers.lua')
    p_ago['src'] = vip_src

    p_safe_call = compile_lua_proto(r"""
return function(fn, ...)
    if type(fn) ~= "function" then return false, nil, nil end
    if Utils and Utils.Error and not Utils._rokOrigError then
        Utils._rokOrigError = Utils.Error
        Utils.Error = function(uSelf, msg, p2, p3, ...)
            if (_G.__rok_auto_safe_depth or 0) > 0 then
                return
            end
            if type(uSelf) == "table" and uSelf._rokOrigError then
                return uSelf._rokOrigError(uSelf, msg, p2, p3, ...)
            elseif Utils and Utils._rokOrigError then
                return Utils._rokOrigError(uSelf, msg, p2, p3, ...)
            end
        end
    end
    local d = _G.__rok_auto_safe_depth or 0
    _G.__rok_auto_safe_depth = d + 1
    local ok, r1, r2, r3 = pcall(fn, ...)
    _G.__rok_auto_safe_depth = d
    return ok, r1, r2, r3
end
""", '@VH_SafeCall.lua')
    p_safe_call['src'] = vip_src

    p_agt = compile_lua_proto(r"""
return function(self, curTime, myCity)
    if not self then return end
    if _G.__rok_tasks_paused then return end
    local sc = self.SafeCall or pcall
    if self.AutoCharSwitchTick then
        self:AutoCharSwitchTick(curTime)
    end
    if _G.__rok_pending_role_switch then return end
    local stgNow = curTime
    if (type(stgNow) ~= "number" or stgNow <= 0) and GameTimer and GameTimer.ServerTime then
        stgNow = GameTimer:ServerTime()
    end
    local bootElapsed = 99999
    if GameLoadingMgr and GameLoadingMgr.isLogicLoadingPhaseEnd and type(stgNow) == "number" and stgNow > 0 then
        if not _G.__rok_vip_boot_ms or stgNow < _G.__rok_vip_boot_ms then
            _G.__rok_vip_boot_ms = stgNow
        end
        bootElapsed = stgNow - _G.__rok_vip_boot_ms
    else
        _G.__rok_vip_boot_ms = nil
        bootElapsed = 0
    end
    if bootElapsed >= 2500 then
        if self.AutoAllianceTick then
            self:AutoAllianceTick(curTime)
        end
        if self.AutoClanTick then
            self:AutoClanTick(curTime)
        end
    end
    if bootElapsed >= 9000 and self.AutoEventTick then
        self:AutoEventTick(curTime)
    end
    if bootElapsed >= 11000 and StageHandler and StageHandler.AutoMarketTick then
        pcall(StageHandler.AutoMarketTick, StageHandler, curTime)
    end
    if GameLoadingMgr and GameLoadingMgr.isLogicLoadingPhaseEnd then
        if _G.__rok_locked_win_w then
            local gsh = rawget(_G, "GameSettingHandler")
            if type(gsh) == "table" and getmetatable(gsh) == nil then
                gsh.UpdateFullScreen = function() end
                gsh.PlayFullScreenAniamtion = function() end
                gsh.UpdateFullScreenAniamtion = function() end
            end
        end
        if bootElapsed >= 4500 then
            if not RssSearchHandler and require then
                pcall(require, "RssSearchData")
                pcall(require, "RssSearchHandler")
            end
            if RssSearchHandler and RssSearchHandler.AutoBarbTick then
                local okB, errB = pcall(RssSearchHandler.AutoBarbTick, RssSearchHandler)
                if not okB and GameServerLog then
                    pcall(GameServerLog, "AutoFogBarbErr", tostring(errB), "", "")
                end
            end
            if self.AutoBarbRewardTick then
                pcall(self.AutoBarbRewardTick, self, curTime)
            end
            if RssSearchHandler and RssSearchHandler.AutoFarmTick then
                local okF, errF = pcall(RssSearchHandler.AutoFarmTick, RssSearchHandler)
                if not okF and GameServerLog then
                    pcall(GameServerLog, "AutoFogFarmErr", tostring(errF), "", "")
                end
            end
            if not AllianceBuildHandler and require then
                pcall(require, "AllianceBuildData")
                pcall(require, "AllianceBuildHandler")
            end
            if AllianceBuildHandler and AllianceBuildHandler.AutoAllianceBuildTick then
                local okAB, errAB = pcall(AllianceBuildHandler.AutoAllianceBuildTick, AllianceBuildHandler)
                if not okAB and GameServerLog then
                    pcall(GameServerLog, "AutoFogAlliBuildErr", tostring(errAB), "", "")
                end
            end
        end
    end
    if self.CoordAndMarketSnapTick then
        pcall(self.CoordAndMarketSnapTick, self, curTime)
    end
    if not GameLoadingMgr or not GameLoadingMgr.isLogicLoadingPhaseEnd then return end
    if bootElapsed < 6500 then return end

    local nowMs = curTime
    if (type(nowMs) ~= "number" or nowMs <= 0) and GameTimer and GameTimer.ServerTime then
        nowMs = GameTimer:ServerTime()
    end
    if type(nowMs) ~= "number" or nowMs <= 0 then return end

    local waitMs = self._agWaitMs or 2500
    if self._agTick and nowMs >= self._agTick and (nowMs - self._agTick) < waitMs then
        return
    end
    self._agTick = nowMs

    sc(function()
        if TutorialMgr and TutorialMgr.IsInFTE and TutorialMgr:IsInFTE() then return end
        local cityLv = CityBuildHandler and CityBuildHandler.GetMyCityLevel and CityBuildHandler:GetMyCityLevel()
        if type(cityLv) ~= "number" or cityLv < 1 then return end
        if not eng or not eng.GetCachePath or not Utils or not Utils.FileExists then return end

        local cacheDir = eng.GetCachePath()
        if type(cacheDir) ~= "string" or cacheDir == "" then return end
        if not Utils:FileExists(cacheDir .. "autogift.on") then
            self._agWaitMs = 1800
            return
        end

        if not self._agSt then
            self._agSt = { total = 0, c1 = 0, c2 = 0, c3 = 0, c4 = 0, c5 = 0, c6 = 0, lastDesc = "SCANNING", lastClaimMs = 0, lastStatMs = 0 }
        end
        if not self._agCd then
            self._agCd = {}
        end
        local st = self._agSt
        local cdMap = self._agCd

        -- Periodically prune expired cooldown entries so _agCd never grows unboundedly
        if not st.lastPruneMs or nowMs < st.lastPruneMs or (nowMs - st.lastPruneMs) >= 60000 then
            st.lastPruneMs = nowMs
            for k, expMs in pairs(cdMap) do
                if type(expMs) ~= "number" or expMs < nowMs then
                    cdMap[k] = nil
                end
            end
        end

        local hasMarker = Utils:FileExists(cacheDir .. "autogift_cfg.marker")
        local c1 = Utils:FileExists(cacheDir .. "autogift_c1.on")
        local c2 = Utils:FileExists(cacheDir .. "autogift_c2.on")
        local c3 = Utils:FileExists(cacheDir .. "autogift_c3.on")
        local c4 = Utils:FileExists(cacheDir .. "autogift_c4.on")
        if not hasMarker and not c1 and not c2 and not c3 and not c4 then
            c1, c2, c3, c4 = true, true, true, true
        end

        local maxBudget = 4
        local rem = maxBudget
        if rem > 0 and (c1 or c2) then
            local ok, n = sc(self.AutoGiftClaimQuests, self, nowMs, st, cdMap, rem, c1, c2)
            if ok and n then rem = rem - n end
        end
        if rem > 0 and c3 then
            local ok, n = sc(self.AutoGiftClaimDaily, self, nowMs, st, cdMap, rem)
            if ok and n then rem = rem - n end
        end
        if rem > 0 and c4 then
            local ok, n = sc(self.AutoGiftClaimVipAndMail, self, nowMs, st, cdMap, rem, c4)
            if ok and n then rem = rem - n end
        end

        local claimedNow = (rem < maxBudget)
        self._agWaitMs = claimedNow and 2400 or 4500
        if claimedNow or not st.lastStatMs or (nowMs - st.lastStatMs) >= 8000 then
            st.lastStatMs = nowMs
            local s1 = tostring(st.total or 0) .. "|" .. tostring(st.c1 or 0) .. "|" .. tostring(st.c2 or 0)
            local s2 = tostring(st.c3 or 0) .. "|" .. tostring(st.c4 or 0) .. "|" .. tostring(st.c5 or 0) .. "|" .. tostring(st.c6 or 0)
            local desc = st.lastDesc or "IDLE"
            if not claimedNow and (st.total or 0) == 0 then
                desc = "IDLE"
            end
            if GameServerLog then
                GameServerLog("AutoFogGiftStat", s1, s2, desc)
            end
        end
    end)
end
""", '@VH_AutoGiftTick.lua')
    p_agt['src'] = vip_src

    p_dump_roles = compile_lua_proto(r"""
return function(self)
    if not eng or not eng.GetCachePath or not io or not io.open then return end
    if not AccountServerRoleData or type(AccountServerRoleData.RolesList) ~= "table" then return end
    local cacheDir = eng.GetCachePath()
    if not cacheDir then return end
    local function fmtId(v)
        if v == nil then return "" end
        if type(v) == "number" then return string.format("%.0f", v) end
        local s = tostring(v)
        return string.match(s, "^(%d+)") or s
    end
    local curUid = ""
    if SDKInterface and SDKInterface.userInfo and SDKInterface.userInfo.appUid then
        curUid = fmtId(SDKInterface.userInfo.appUid)
    elseif Utils and Utils.GetAppUidAsString then
        curUid = fmtId(Utils:GetAppUidAsString())
    end
    local lines = {}
    for _, r in pairs(AccountServerRoleData.RolesList) do
        if type(r) == "table" and r.PlayerId then
            local pid = fmtId(r.PlayerId)
            if pid ~= "" and pid ~= "0" then
                local sid = fmtId(r.ServerId)
                local reg = fmtId(r.Region)
                local clv = fmtId(r.CityLevel or 0)
                local pwr = fmtId(r.Power or 0)
                local ruid = fmtId(r.AppUid)
                if ruid == "" or ruid == "0" then ruid = curUid end
                local nm = string.gsub(tostring(r.PlayerName or ""), "[\r\n|]", " ")
                local kdShow = ""
                if Utils and Utils.GetKingdomNameByServerId and r.ServerId then
                    local okKd, kStr = pcall(Utils.GetKingdomNameByServerId, Utils, tonumber(r.ServerId) or r.ServerId)
                    if okKd and type(kStr) == "string" then
                        kdShow = string.gsub(kStr, "[\r\n|]", "")
                    end
                end
                local mkVal = tonumber(r.MarkTime or r.mark_time or r.markTime or 0) or 0
                local mkStr = (mkVal > 0) and string.format("%.0f", mkVal) or "0"
                lines[#lines + 1] = pid .. "|" .. sid .. "|" .. reg .. "|" .. clv .. "|" .. pwr .. "|" .. nm .. "|" .. ruid .. "|" .. kdShow .. "|" .. mkStr
            end
        end
    end
    if #lines == 0 then return end
    local body = curUid .. "\n" .. table.concat(lines, "\n") .. "\n"
    local f1 = io.open(cacheDir .. "account_roles.txt", "wb")
    if f1 then f1:write(body); f1:close() end
    if curUid ~= "" and curUid ~= "0" then
        local f2 = io.open(cacheDir .. "account_roles_" .. curUid .. ".txt", "wb")
        if f2 then f2:write(body); f2:close() end
    end
end
""", '@VH_DumpAccountRoles.lua')
    p_dump_roles['src'] = vip_src

    p_rh_comb = compile_lua_proto(r"""
return function(...)
    local r1, r2 = nil, nil
    if AccountServerRoleHandler and AccountServerRoleHandler._rokOrigCombain then
        r1, r2 = AccountServerRoleHandler._rokOrigCombain(...)
    end
    if VipHandler and VipHandler.DumpAccountRoles then
        local sc = VipHandler.SafeCall or pcall
        sc(VipHandler.DumpAccountRoles, VipHandler)
    end
    return r1, r2
end
""", '@VH_HookCombainRoles.lua')
    p_rh_comb['src'] = vip_src

    p_rh_login1 = compile_lua_proto(r"""
return function(asrhSelf, serverId, playerId, appUid, regionId, ...)
    if not _G.__rok_auto_char_switching and playerId then
        local sc = (VipHandler and VipHandler.SafeCall) or pcall
        sc(function()
            local sPid = (type(playerId) == "number" and string.format("%.0f", playerId)) or tostring(playerId)
            sPid = string.match(sPid, "^(%d+)") or sPid
            if _G.__rok_auto_char_switch_pid and sPid == _G.__rok_auto_char_switch_pid then return end
            if sPid ~= "" and sPid ~= "0" and eng and eng.GetCachePath and io and io.open then
                local sSid = (serverId and ((type(serverId) == "number" and string.format("%.0f", serverId)) or tostring(serverId))) or ""
                local sReg = (regionId and ((type(regionId) == "number" and string.format("%.0f", regionId)) or tostring(regionId))) or ""
                local f = io.open(eng.GetCachePath() .. "target_role.txt", "wb")
                if f then
                    f:write(sPid .. "|" .. sSid .. "|" .. sReg .. "|MANUAL\n")
                    f:close()
                end
                if GameServerLog then
                    GameServerLog("AutoFogChar", "MANUAL_SELECT", sPid, sSid)
                end
            end
        end)
    end
    if type(asrhSelf) == "table" and asrhSelf._rokOrigLoginUrl1 then
        return asrhSelf._rokOrigLoginUrl1(asrhSelf, serverId, playerId, appUid, regionId, ...)
    elseif AccountServerRoleHandler and AccountServerRoleHandler._rokOrigLoginUrl1 then
        return AccountServerRoleHandler._rokOrigLoginUrl1(asrhSelf, serverId, playerId, appUid, regionId, ...)
    end
end
""", '@VH_HookLoginUrl1.lua')
    p_rh_login1['src'] = vip_src

    p_rh_login2 = compile_lua_proto(r"""
return function(asrhSelf, serverId, playerId, appUid, ...)
    if not _G.__rok_auto_char_switching and playerId then
        local sc = (VipHandler and VipHandler.SafeCall) or pcall
        sc(function()
            local sPid = (type(playerId) == "number" and string.format("%.0f", playerId)) or tostring(playerId)
            sPid = string.match(sPid, "^(%d+)") or sPid
            if _G.__rok_auto_char_switch_pid and sPid == _G.__rok_auto_char_switch_pid then return end
            if sPid ~= "" and sPid ~= "0" and eng and eng.GetCachePath and io and io.open then
                local sSid = (serverId and ((type(serverId) == "number" and string.format("%.0f", serverId)) or tostring(serverId))) or ""
                local f = io.open(eng.GetCachePath() .. "target_role.txt", "wb")
                if f then
                    f:write(sPid .. "|" .. sSid .. "||MANUAL\n")
                    f:close()
                end
                if GameServerLog then
                    GameServerLog("AutoFogChar", "MANUAL_SELECT", sPid, sSid)
                end
            end
        end)
    end
    if type(asrhSelf) == "table" and asrhSelf._rokOrigLoginReq then
        return asrhSelf._rokOrigLoginReq(asrhSelf, serverId, playerId, appUid, ...)
    elseif AccountServerRoleHandler and AccountServerRoleHandler._rokOrigLoginReq then
        return AccountServerRoleHandler._rokOrigLoginReq(asrhSelf, serverId, playerId, appUid, ...)
    end
end
""", '@VH_HookLoginReq.lua')
    p_rh_login2['src'] = vip_src

    p_acs = compile_lua_proto(r"""
return function(self, curTime)
    if not self then return end
    if AccountServerRoleHandler and not AccountServerRoleHandler._rokRoleHooked then
        AccountServerRoleHandler._rokRoleHooked = true
        if AccountServerRoleHandler.CombainRoleDataAndServerData then
            AccountServerRoleHandler._rokOrigCombain = AccountServerRoleHandler.CombainRoleDataAndServerData
            AccountServerRoleHandler.CombainRoleDataAndServerData = VipHandler.HookCombainRoles
        end
        if AccountServerRoleHandler.AccLoginPlayerReqUrl1 then
            AccountServerRoleHandler._rokOrigLoginUrl1 = AccountServerRoleHandler.AccLoginPlayerReqUrl1
            AccountServerRoleHandler.AccLoginPlayerReqUrl1 = VipHandler.HookLoginPlayerUrl1
        end
        if AccountServerRoleHandler.AccLoginPlayerReq then
            AccountServerRoleHandler._rokOrigLoginReq = AccountServerRoleHandler.AccLoginPlayerReq
            AccountServerRoleHandler.AccLoginPlayerReq = VipHandler.HookLoginPlayerReq
        end
    end
    if not GameLoadingMgr or not GameLoadingMgr.isLogicLoadingPhaseEnd then return end

    local nowMs = curTime
    if (not nowMs or nowMs <= 0) and GameTimer and GameTimer.ServerTime then
        nowMs = GameTimer:ServerTime()
    end
    if not nowMs or nowMs <= 0 then return end

    if self._acsTick and nowMs >= self._acsTick and (nowMs - self._acsTick) < 2000 then
        return
    end
    self._acsTick = nowMs

    local sc = self.SafeCall or pcall
    sc(function()
        if not eng or not eng.GetCachePath or not io or not io.open then return end

        local cacheDir = eng.GetCachePath()
        if not cacheDir then return end

        local function fmtId(v)
            if v == nil then return "" end
            if type(v) == "number" then return string.format("%.0f", v) end
            local s = tostring(v)
            return string.match(s, "^(%d+)") or s
        end

        local curPid = ""
        if UserHandler and UserHandler.GetPlayerId then
            curPid = fmtId(UserHandler:GetPlayerId())
        end
        if curPid == "" or curPid == "0" then return end

        local curUid = ""
        if SDKInterface and SDKInterface.userInfo and SDKInterface.userInfo.appUid then
            curUid = fmtId(SDKInterface.userInfo.appUid)
        elseif Utils and Utils.GetAppUidAsString then
            curUid = fmtId(Utils:GetAppUidAsString())
        end
        local curSid = ""
        if UserHandler and UserHandler.GetServerId then
            curSid = fmtId(UserHandler:GetServerId())
        end

        local activeSig = curPid .. "|" .. curUid .. "|" .. curSid
        if _G.__rok_active_sig ~= activeSig then
            _G.__rok_active_sig = activeSig
            if _G.__rok_active_pid ~= curPid then
                _G.__rok_active_pid = curPid
                _G.__rok_autozone_tries = 0
                _G.__rok_autozone_ms = nil
                self._agSt = nil
                self._agCd = nil
                self._agTick = nil
                self._agSlg2Cache = nil
                self._alSt = nil
                self._alCd = nil
                self._alTick = nil
                if CityBuildHandler then
                    CityBuildHandler.autoHelpedEnd = nil
                    CityBuildHandler.autoBuildTick = nil
                    CityBuildHandler.autoB1BldId   = nil
                    CityBuildHandler.autoB1NewType = nil
                end
                if TechniqueHandler then
                    TechniqueHandler.autoTechTick = nil
                    TechniqueHandler.autoTechHelped = nil
                end
                if HeroHandler then
                    HeroHandler.autoCmdTick = nil
                    HeroHandler.lastSnapMs = nil
                    HeroHandler._cmdStat = nil
                end
                if ScenarioHandler then
                    ScenarioHandler.autoRiftTick = nil
                    ScenarioHandler.autoRiftCooldownUntil = nil
                    ScenarioHandler._riftStat = nil
                end
                self._auSt = nil
                self._auTick = nil
                self._aeSt = nil
                self._aeTick = nil
                self._acSt = nil
                self._acTick = nil
                if StageHandler then
                    StageHandler._mktStat = nil
                    StageHandler._mktTick = nil
                    StageHandler._mktCfg = nil
                    StageHandler._mktCfgMs = nil
                    StageHandler._mktFlagChkMs = nil
                end
            end
            local fa = io.open(cacheDir .. "active_role.txt", "wb")
            if fa then
                fa:write(activeSig .. "\n")
                fa:close()
            end
            if GameServerLog then
                GameServerLog("AutoFogChar", "ACTIVE_ROLE", curPid, curUid .. "|" .. curSid)
            end
        end

        local knownRolesCnt = 0
        if AccountServerRoleData and type(AccountServerRoleData.RolesList) == "table" then
            local starPids = {}
            local starredCnt = 0
            local playedList = {}
            for _, r in pairs(AccountServerRoleData.RolesList) do
                if type(r) == "table" and r.PlayerId then
                    knownRolesCnt = knownRolesCnt + 1
                    local mkV = tonumber(r.MarkTime or r.mark_time or r.markTime or 0) or 0
                    if mkV > 0 then
                        starredCnt = starredCnt + 1
                        starPids[#starPids + 1] = fmtId(r.PlayerId)
                    end
                    local cLv = tonumber(r.CityLevel or 0) or 0
                    local pwrV = tonumber(r.Power or 0) or 0
                    if cLv >= 3 or pwrV >= 2500 then
                        playedList[#playedList + 1] = r
                    end
                end
            end
            table.sort(starPids)
            local dumpSig = curUid .. ":" .. tostring(knownRolesCnt) .. ":" .. table.concat(starPids, ",")
            if knownRolesCnt > 0 and _G.__rok_dumped_roles_sig ~= dumpSig then
                _G.__rok_dumped_roles_sig = dumpSig
                pcall(self.DumpAccountRoles, self)
            end

            -- Auto-Star top 2 ALREADY-PLAYED characters (CityLevel >= 3 or Power >= 2500) ONLY when account has 0 starred characters!
            local rotFlagOn = (Utils and Utils.FileExists and Utils.FileExists(cacheDir .. "autorotate.on")) and true or false
            if rotFlagOn and knownRolesCnt > 0 and curUid ~= "" and curUid ~= "0" and AccountServerRoleHandler and _G.__rok_autostar_done_uid ~= curUid then
                if _G.__rok_autostar_q_uid ~= curUid then
                    _G.__rok_autostar_q_uid = curUid
                    if starredCnt > 0 then
                        _G.__rok_autostar_queue = nil
                        _G.__rok_autostar_done_uid = curUid
                    else
                        table.sort(playedList, function(a, b)
                            local la = tonumber(a.CityLevel or 0) or 0
                            local lb = tonumber(b.CityLevel or 0) or 0
                            if la ~= lb then return la > lb end
                            local pa = tonumber(a.Power or 0) or 0
                            local pb = tonumber(b.Power or 0) or 0
                            if pa ~= pb then return pa > pb end
                            local ida = tonumber(a.PlayerId or 0) or 0
                            local idb = tonumber(b.PlayerId or 0) or 0
                            return ida < idb
                        end)
                        local qMark = {}
                        for qi = 1, math.min(2, #playedList) do
                            qMark[#qMark + 1] = playedList[qi]
                        end
                        if #qMark == 0 then
                            _G.__rok_autostar_queue = nil
                            _G.__rok_autostar_done_uid = curUid
                        else
                            _G.__rok_autostar_queue = qMark
                        end
                    end
                end
                if type(_G.__rok_autostar_queue) == "table" and #_G.__rok_autostar_queue > 0 then
                    if not _G.__rok_autostar_ms or nowMs < _G.__rok_autostar_ms or (nowMs - _G.__rok_autostar_ms) >= 1600 then
                        _G.__rok_autostar_ms = nowMs
                        local targetR = table.remove(_G.__rok_autostar_queue, 1)
                        if type(targetR) == "table" and targetR.PlayerId then
                            local markSec = (GameTimer and GameTimer.ServerTimeSec and tonumber(GameTimer:ServerTimeSec())) or (os and os.time and os.time()) or 1700000000
                            if not markSec or markSec <= 0 then markSec = 1700000000 end
                            targetR.MarkTime = markSec
                            if targetR.fromUrl and AccountServerRoleHandler.AccMarkPlayerReqUrl then
                                pcall(AccountServerRoleHandler.AccMarkPlayerReqUrl, AccountServerRoleHandler, targetR, markSec)
                            elseif AccountServerRoleHandler.AccMarkPlayerReq then
                                pcall(AccountServerRoleHandler.AccMarkPlayerReq, AccountServerRoleHandler, targetR.PlayerId, markSec)
                            end
                            _G.__rok_dumped_roles_sig = nil
                            pcall(self.DumpAccountRoles, self)
                            if GameServerLog then
                                pcall(GameServerLog, "AutoFogChar", "AUTO_STAR", fmtId(targetR.PlayerId), tostring(targetR.CityLevel or 0) .. "|" .. tostring(targetR.Power or 0))
                            end
                        end
                        if #_G.__rok_autostar_queue == 0 then
                            _G.__rok_autostar_done_uid = curUid
                        end
                    end
                end
            end
        end

        -- Proactive background 1-time role list sync (0 UI popups) so account_roles.txt always discovers 2nd same-server character!
        if knownRolesCnt == 0 and curUid ~= "" and curUid ~= "0" and AccountServerRoleHandler and _G.__rok_bg_roles_sync_uid ~= curUid then
            if not (TutorialMgr and TutorialMgr.IsInFTE and TutorialMgr:IsInFTE()) then
                if not _G.__rok_bg_roles_enter_ms or nowMs < _G.__rok_bg_roles_enter_ms then
                    _G.__rok_bg_roles_enter_ms = nowMs
                elseif (nowMs - _G.__rok_bg_roles_enter_ms) >= 4000 then
                    _G.__rok_bg_roles_sync_uid = curUid
                    _G.__rok_bg_roles_enter_ms = nil
                    if AccountServerRoleData and AccountServerRoleData.enableWebRegion and not GameRoot_FastWin32 and AccountServerRoleHandler.AccGetPlayListReqUrl then
                        pcall(AccountServerRoleHandler.AccGetPlayListReqUrl, AccountServerRoleHandler, false, false)
                    elseif AccountServerRoleHandler.AccGetPlayListReq then
                        pcall(AccountServerRoleHandler.AccGetPlayListReq, AccountServerRoleHandler)
                    end
                end
            end
        end

        -- Auto Target Server & Starting Zone (save\autoserver.cfg: realServerId|zone1to6|dispKd)
        local fsrv = io.open(cacheDir .. "autoserver.cfg", "r")
        if fsrv then
            local rawSrv = fsrv:read("*l") or ""
            fsrv:close()
            rawSrv = string.gsub(rawSrv, "%s+", "")
            local sSidStr, sZoneStr, sDispStr = string.match(rawSrv, "^(%d+)|?(%d*)|?(%d*)$")
            local wantSid = tonumber(sSidStr or "") or 0
            local wantZone = tonumber(sZoneStr or "") or 0
            local dispKd = (sDispStr and sDispStr ~= "" and sDispStr) or tostring(wantSid + 1000)

            if wantSid > 0 and curSid ~= "" and curSid ~= "0" then
                local curSidNum = tonumber(curSid) or 0
                if not _G.__rok_autosrv_bad_pids then _G.__rok_autosrv_bad_pids = {} end
                if curSidNum ~= wantSid then
                    if curUid ~= "" and curUid ~= "0" and AccountServerRoleHandler then
                        if _G.__rok_autosrv_fetch_uid ~= curUid or (not _G.__rok_autosrv_fetch_ms or (nowMs - _G.__rok_autosrv_fetch_ms) > 20000) then
                            _G.__rok_autosrv_fetch_uid = curUid
                            _G.__rok_autosrv_fetch_ms = nowMs
                            if AccountServerRoleData and AccountServerRoleData.enableWebRegion and not GameRoot_FastWin32 and AccountServerRoleHandler.AccGetPlayListReqUrl then
                                pcall(AccountServerRoleHandler.AccGetPlayListReqUrl, AccountServerRoleHandler, false, false)
                            elseif AccountServerRoleHandler.AccGetPlayListReq then
                                pcall(AccountServerRoleHandler.AccGetPlayListReq, AccountServerRoleHandler)
                            end
                            return
                        end

                        if (nowMs - (_G.__rok_autosrv_fetch_ms or 0)) < 2500 then
                            return
                        end

                        local existRole = nil
                        local sameSrvCnt = 0
                        if AccountServerRoleData and type(AccountServerRoleData.RolesList) == "table" then
                            for _, r in pairs(AccountServerRoleData.RolesList) do
                                if type(r) == "table" and tonumber(r.ServerId or 0) == wantSid and r.PlayerId then
                                    sameSrvCnt = sameSrvCnt + 1
                                    local rPid = fmtId(r.PlayerId)
                                    if not _G.__rok_autosrv_bad_pids[rPid] then
                                        existRole = r
                                    end
                                end
                            end
                        end

                        if existRole then
                            if not _G.__rok_autosrv_act_ms or nowMs < _G.__rok_autosrv_act_ms or (nowMs - _G.__rok_autosrv_act_ms) >= 12000 then
                                _G.__rok_autosrv_act_ms = nowMs
                                if GameServerLog then
                                    pcall(GameServerLog, "AutoFogSrv", "SWITCH_TARGET_SRV", fmtId(existRole.PlayerId), dispKd)
                                end
                                _G.__rok_auto_char_switching = true
                                if AccountServerRoleData and AccountServerRoleData.enableWebRegion and not GameRoot_FastWin32 and AccountServerRoleHandler.AccLoginPlayerReqUrl1 then
                                    pcall(AccountServerRoleHandler.AccLoginPlayerReqUrl1, AccountServerRoleHandler, existRole.ServerId, existRole.PlayerId, existRole.AppUid or curUid, existRole.Region)
                                elseif AccountServerRoleHandler.AccLoginPlayerReq then
                                    pcall(AccountServerRoleHandler.AccLoginPlayerReq, AccountServerRoleHandler, existRole.ServerId, existRole.PlayerId, existRole.AppUid or curUid)
                                end
                                _G.__rok_auto_char_switching = false
                            end
                            return
                        end

                        if not _G.__rok_autosrv_act_ms or nowMs < _G.__rok_autosrv_act_ms or (nowMs - _G.__rok_autosrv_act_ms) >= 12000 then
                            local srvReg = GameRoot_ServerRegion or "global"
                            if AccountServerRoleHandler.GetServerData then
                                local okSd, sd = pcall(AccountServerRoleHandler.GetServerData, AccountServerRoleHandler, wantSid)
                                if okSd and type(sd) == "table" and sd.Region and tostring(sd.Region) ~= "" then
                                    srvReg = sd.Region
                                end
                            end
                            local canImmiFirst = false
                            if wantZone >= 1 and wantZone <= 6 and _G.__rok_autosrv_immi_uid ~= curUid
                                and ItemData and ItemData.MyItemListInited and ItemHandler and ItemHandler.GetNewbieImmiItemCnt
                                and ImmigrateHandler and ImmigrateHandler.RequestImmigrate then
                                local okIc, immiCnt = pcall(ItemHandler.GetNewbieImmiItemCnt, ItemHandler)
                                if okIc and type(immiCnt) == "number" and immiCnt > 0 then
                                    canImmiFirst = true
                                end
                            end
                            if canImmiFirst then
                                _G.__rok_autosrv_immi_uid = curUid
                                _G.__rok_autosrv_act_ms = nowMs - 8000
                                local pId = wantZone - 1
                                if GameServerLog then
                                    pcall(GameServerLog, "AutoFogSrv", "IMMIGRATE_TARGET_SRV", curPid, dispKd .. "|Khu_" .. tostring(wantZone))
                                end
                                pcall(ImmigrateHandler.RequestImmigrate, ImmigrateHandler, wantSid, pId, false, nil, tonumber(curPid))
                            elseif sameSrvCnt < 1 and _G.__rok_autosrv_created_uid ~= curUid then
                                _G.__rok_autosrv_act_ms = nowMs
                                _G.__rok_autosrv_created_uid = curUid
                                if GameServerLog then
                                    pcall(GameServerLog, "AutoFogSrv", "CREATE_TARGET_SRV", curPid, dispKd)
                                end
                                if AccountServerRoleData and AccountServerRoleData.enableWebRegion and not GameRoot_FastWin32 and AccountServerRoleHandler.AccCreatePlayerReqUrl then
                                    pcall(AccountServerRoleHandler.AccCreatePlayerReqUrl, AccountServerRoleHandler, wantSid, curUid, srvReg, false)
                                elseif AccountServerRoleHandler.AccCreatePlayerReq then
                                    pcall(AccountServerRoleHandler.AccCreatePlayerReq, AccountServerRoleHandler, wantSid, curUid, false)
                                end
                            end
                        end
                        return
                    end
                else
                    local doneKey = curPid .. "|" .. tostring(wantSid) .. "|" .. tostring(wantZone)
                    local doneVal = ""
                    local fd = io.open(cacheDir .. "autoserver_done.txt", "r")
                    if fd then
                        doneVal = string.gsub(fd:read("*a") or "", "%s+", "")
                        fd:close()
                    end
                    if doneVal ~= doneKey then
                        local civBlocking = false
                        if UIObjectManager and UIObjectManager.GetUIObject then
                            local c1 = UIObjectManager:GetUIObject("AllUISelectCivilization")
                            local c2 = UIObjectManager:GetUIObject("VideoPlayPanel")
                            if (c1 and c1.IsOpen and c1:IsOpen()) or (c2 and c2.IsOpen and c2:IsOpen()) then
                                civBlocking = true
                            end
                        end
                        local myCity = (CityBuildHandler and CityBuildHandler.GetMyCity and CityBuildHandler:GetMyCity()) or nil
                        if not civBlocking and myCity then
                            if wantZone < 1 or wantZone > 6 then
                                local fdw = io.open(cacheDir .. "autoserver_done.txt", "wb")
                                if fdw then fdw:write(doneKey .. "\n"); fdw:close() end
                                if GameServerLog then
                                    pcall(GameServerLog, "AutoFogSrv", "SERVER_OK", curPid, dispKd)
                                end
                            else
                                local wantProv = wantZone - 1
                                local curProv = -1
                                if UserHandler and UserHandler.GetHomeProvinceId then
                                    local okP, pv = pcall(UserHandler.GetHomeProvinceId, UserHandler)
                                    if okP and type(pv) == "number" then curProv = pv end
                                end
                                if curProv == wantProv then
                                    if os and os.remove then pcall(os.remove, cacheDir .. "autoserver_reroll.req") end
                                    local fdw = io.open(cacheDir .. "autoserver_done.txt", "wb")
                                    if fdw then fdw:write(doneKey .. "\n"); fdw:close() end
                                    if GameServerLog then
                                        pcall(GameServerLog, "AutoFogSrv", "ZONE_READY", curPid, dispKd .. "|Khu_" .. tostring(wantZone))
                                    end
                                else
                                    if _G.__rok_autozone_pid ~= curPid then
                                        _G.__rok_autozone_pid = curPid
                                        _G.__rok_autozone_tries = 0
                                        _G.__rok_autozone_locked = false
                                        _G.__rok_autozone_enter_ms = nowMs
                                        _G.__rok_autozone_area_req = false
                                    end
                                    local itemInited = (ItemData and ItemData.MyItemListInited == true) or ((nowMs - (_G.__rok_autozone_enter_ms or nowMs)) >= 9000)
                                    if not itemInited then
                                        return
                                    end
                                    if not _G.__rok_autozone_area_req and ItemHandler and ItemHandler.ReqAreaPlayers then
                                        _G.__rok_autozone_area_req = true
                                        pcall(ItemHandler.ReqAreaPlayers, ItemHandler)
                                    end
                                    local nbCnt = -1
                                    if ItemData and ItemData.MyItemListInited and ItemHandler and ItemHandler.GetNewbieTransItemCnt then
                                        local okNb, cntV = pcall(ItemHandler.GetNewbieTransItemCnt, ItemHandler)
                                        if okNb and type(cntV) == "number" then nbCnt = cntV end
                                    end
                                    if nbCnt == 0 then
                                        _G.__rok_autozone_locked = true
                                    end

                                    if not _G.__rok_autozone_locked and (_G.__rok_autozone_tries or 0) < 2 then
                                        if not _G.__rok_autozone_ms or nowMs < _G.__rok_autozone_ms or (nowMs - _G.__rok_autozone_ms) >= 5000 then
                                            _G.__rok_autozone_ms = nowMs
                                            _G.__rok_autozone_tries = (_G.__rok_autozone_tries or 0) + 1
                                            if NetMessageMgr and NetMessageMgr.GetStruct and NetMessageMgr.SendRequest and api_module and api_module.ApiRelocateReq and message_pb and message_pb.RelocateReq then
                                                local req = NetMessageMgr:GetStruct(api_module.ApiRelocateReq)
                                                if req then
                                                    req.Type = message_pb.RelocateReq.Area
                                                    req.AreaId = wantProv
                                                    NetMessageMgr:SendRequest(api_module.ApiRelocateReq, req, function(isOk, ack)
                                                        if ack and error_pb and ack.Code == error_pb.OK then
                                                            if UserHandler and UserHandler.SetHomeProvinceId then
                                                                pcall(UserHandler.SetHomeProvinceId, UserHandler, wantProv)
                                                            end
                                                            pcall(function()
                                                                if WorldMapHandler and WorldCamera and WorldCamera.HK_SetCameraInfo then
                                                                    local cObj = WorldMapHandler:GetChar(WorldMapHandler:GetMyCityId())
                                                                    if cObj and cObj.pos then
                                                                        WorldCamera:HK_SetCameraInfo({
                                                                            posx = cObj.pos.x,
                                                                            posy = cObj.pos.y,
                                                                            cameraDxf = WorldCamera:GetCameraDxf("dispatch"),
                                                                            serverId = UserHandler:GetServerId()
                                                                        })
                                                                        if WorldCamera.SetFollowObj then WorldCamera:SetFollowObj(nil) end
                                                                    end
                                                                end
                                                                if StateManager and StateManager.ClearUIToHud then
                                                                    StateManager:ClearUIToHud()
                                                                end
                                                            end)
                                                            if os and os.remove then pcall(os.remove, cacheDir .. "autoserver_reroll.req") end
                                                            local fdw = io.open(cacheDir .. "autoserver_done.txt", "wb")
                                                            if fdw then fdw:write(doneKey .. "\n"); fdw:close() end
                                                            if GameServerLog then
                                                                pcall(GameServerLog, "AutoFogSrv", "RELOCATE_OK", curPid, dispKd .. "|Khu_" .. tostring(wantZone))
                                                            end
                                                        else
                                                            local errCode = ack and tonumber(ack.Code) or -1
                                                            if errCode == 9611 or (_G.__rok_autozone_tries or 0) >= 2 then
                                                                _G.__rok_autozone_locked = true
                                                            end
                                                            if GameServerLog then
                                                                pcall(GameServerLog, "AutoFogSrv", "RELOCATE_RETRY", tostring(ack and ack.Code), dispKd .. "|Khu_" .. tostring(wantZone))
                                                            end
                                                        end
                                                    end)
                                                end
                                            end
                                        end
                                        return
                                    end

                                    -- Zone Beginner Teleport unavailable / blocked (e.g. error 9611 on older kingdoms):
                                    -- Keep the single character on wantSid (never roll a 2nd char on target server -> max 2 chars total per Box).
                                    if _G.__rok_autozone_reroll_pid ~= curPid then
                                        _G.__rok_autozone_reroll_pid = curPid
                                        local fdw = io.open(cacheDir .. "autoserver_done.txt", "wb")
                                        if fdw then fdw:write(doneKey .. "\n"); fdw:close() end
                                        if GameServerLog then
                                            pcall(GameServerLog, "AutoFogSrv", "ZONE_LOCKED_KEEP", curPid, dispKd .. "|Khu_" .. tostring((curProv or 0) + 1))
                                        end
                                    end
                                    return
                                end
                            end
                        end
                    end
                end
            end
        end

        if TutorialMgr and TutorialMgr.IsInFTE and TutorialMgr:IsInFTE() then
            _G.__rok_pending_role_switch = false
            return
        end

        local ft = io.open(cacheDir .. "target_role.txt", "r")
        if not ft then
            _G.__rok_pending_role_switch = false
            return
        end
        local rawTarget = ft:read("*a")
        ft:close()
        if not rawTarget then
            _G.__rok_pending_role_switch = false
            return
        end
        rawTarget = string.gsub(rawTarget, "^%s+", "")
        rawTarget = string.gsub(rawTarget, "%s+$", "")
        if rawTarget == "" then
            _G.__rok_pending_role_switch = false
            return
        end

        local p1, p2, p3, p4 = string.match(rawTarget, "^([^|]*)|?([^|]*)|?([^|]*)|?([^|]*)$")
        local targetPid = fmtId(p1 or "")
        local targetSid = p2 or ""
        local targetReg = p3 or ""
        local reqToken  = p4 or ""
        if targetPid == "" or targetPid == "0" or targetPid == curPid then
            _G.__rok_pending_role_switch = false
            if _G.__rok_auto_char_switch_pid == curPid then
                _G.__rok_auto_char_switch_pid = nil
            end
            return
        end

        _G.__rok_pending_role_switch = true

        if not AccountServerRoleHandler then return end
        local needFetch = false
        if _G.__rok_roles_req_uid ~= curUid then
            needFetch = true
        elseif not AccountServerRoleHandler.FetchedRolesFromUrl and (not _G.__rok_roles_req_ms or (nowMs - _G.__rok_roles_req_ms) > 25000) then
            needFetch = true
        end
        if needFetch then
            _G.__rok_roles_req_uid = curUid
            _G.__rok_roles_req_ms = nowMs
            if GameServerLog then
                GameServerLog("AutoFogChar", "FETCH_ROLES", curPid .. "->" .. targetPid, curUid)
            end
            if AccountServerRoleData and AccountServerRoleData.enableWebRegion and not GameRoot_FastWin32 and AccountServerRoleHandler.AccGetPlayListReqUrl then
                pcall(AccountServerRoleHandler.AccGetPlayListReqUrl, AccountServerRoleHandler, false, false)
            elseif AccountServerRoleHandler.AccGetPlayListReq then
                pcall(AccountServerRoleHandler.AccGetPlayListReq, AccountServerRoleHandler)
            end
            return
        end

        local matchedRole = nil
        if AccountServerRoleData and type(AccountServerRoleData.RolesList) == "table" then
            for _, r in pairs(AccountServerRoleData.RolesList) do
                if type(r) == "table" and r.PlayerId and fmtId(r.PlayerId) == targetPid then
                    matchedRole = r
                    break
                end
            end
        end

        if matchedRole then
            if _G.__rok_char_sw_ms and nowMs >= _G.__rok_char_sw_ms and (nowMs - _G.__rok_char_sw_ms) < 15000 then
                return
            end
            _G.__rok_char_sw_ms = nowMs
            if GameServerLog then
                GameServerLog("AutoFogChar", "SWITCHING", curPid .. "->" .. targetPid, fmtId(matchedRole.ServerId or targetSid))
            end
            _G.__rok_auto_char_switch_pid = fmtId(matchedRole.PlayerId)
            _G.__rok_auto_char_switching = true
            if AccountServerRoleData and AccountServerRoleData.enableWebRegion and not GameRoot_FastWin32 and AccountServerRoleHandler.AccLoginPlayerReqUrl1 then
                pcall(AccountServerRoleHandler.AccLoginPlayerReqUrl1, AccountServerRoleHandler, matchedRole.ServerId, matchedRole.PlayerId, matchedRole.AppUid or curUid, matchedRole.Region)
            elseif AccountServerRoleHandler.AccLoginPlayerReq then
                pcall(AccountServerRoleHandler.AccLoginPlayerReq, AccountServerRoleHandler, matchedRole.ServerId, matchedRole.PlayerId, matchedRole.AppUid or curUid)
            end
            _G.__rok_auto_char_switching = false
            return
        end

        local elapsedReq = nowMs - (_G.__rok_roles_req_ms or 0)
        if not AccountServerRoleHandler.FetchedRolesFromUrl and elapsedReq < 15000 then
            return
        end

        _G.__rok_pending_role_switch = false

        -- NEVER auto-open LimPCHelperLua.AccountSwitchPageOpen / CallSDK_SwitchAccount from background tick!
        -- Doing so kicks an already logged-in player out to the SDK Login/Captcha screen.
        local tok = (reqToken ~= "" and reqToken) or "DEFAULT"
        if tok == "MANUAL" then return end
        local lastAck = ""
        local fk = io.open(cacheDir .. "target_role_sdk_ack.txt", "r")
        if fk then
            lastAck = fk:read("*a") or ""
            fk:close()
            lastAck = string.gsub(lastAck, "%s+", "")
        end
        if lastAck == tok then
            return
        end
        local fkw = io.open(cacheDir .. "target_role_sdk_ack.txt", "wb")
        if fkw then
            fkw:write(tok .. "\n")
            fkw:close()
        end
        if GameServerLog then
            GameServerLog("AutoFogChar", "SKIP_CROSS_UID_SWITCH", curPid .. "->" .. targetPid, curUid)
        end
    end)
end
""", '@VH_AutoCharSwitchTick.lua')
    p_acs['src'] = vip_src

    p_aal = compile_lua_proto(r"""
return function(self, curTime)
    if not self then return end
    if not GameLoadingMgr or not GameLoadingMgr.isLogicLoadingPhaseEnd then return end

    local nowMs = curTime
    if (type(nowMs) ~= "number" or nowMs <= 0) and GameTimer and GameTimer.ServerTime then
        nowMs = GameTimer:ServerTime()
    end
    if type(nowMs) ~= "number" or nowMs <= 0 then return end

    local waitMs = self._alWaitMs or 3000
    if self._alTick and nowMs >= self._alTick and (nowMs - self._alTick) < waitMs then
        return
    end
    self._alTick = nowMs

    local sc = self.SafeCall or pcall
    sc(function()
        if TutorialMgr and TutorialMgr.IsInFTE and TutorialMgr:IsInFTE() then return end
        local cityLv = CityBuildHandler and CityBuildHandler.GetMyCityLevel and CityBuildHandler:GetMyCityLevel()
        if type(cityLv) ~= "number" or cityLv < 1 then return end
        if not eng or not eng.GetCachePath or not Utils or not Utils.FileExists then return end

        local cacheDir = eng.GetCachePath()
        if type(cacheDir) ~= "string" or cacheDir == "" then return end
        if not Utils:FileExists(cacheDir .. "autoalliance.on") then
            self._alWaitMs = 2000
            return
        end

        if not self._alSt then
            self._alSt = { help = 0, tech = 0, gift = 0, total = 0, lastDesc = "IDLE", lastStatMs = 0, lastActMs = 0 }
        end
        if not self._alCd then
            self._alCd = {}
        end
        local st = self._alSt
        local cd = self._alCd

        local inAlli = false
        if AllianceHandler and AllianceHandler.CheckInAlliance then
            inAlli = (AllianceHandler:CheckInAlliance() == true)
        end
        if not inAlli then
            self._alWaitMs = 6000
            if not st.lastStatMs or (nowMs - st.lastStatMs) >= 10000 then
                st.lastStatMs = nowMs
                if GameServerLog then
                    pcall(GameServerLog, "AutoFogAllianceStat", "0|0|0", "NO_ALLIANCE", "NO_ALLIANCE")
                end
            end
            return
        end

        if not self._alCfg or not self._alCfgMs or (nowMs - self._alCfgMs) >= 5000 then
            self._alCfgMs = nowMs
            local cHelp, cTech, cGift = true, true, true
            if io and io.open then
                local f = io.open(cacheDir .. "autoalliance_cfg.txt", "r")
                if f then
                    local txt = f:read("*a") or ""
                    f:close()
                    local vH = string.match(txt, "HELP=(%d)")
                    local vT = string.match(txt, "TECH=(%d)")
                    local vG = string.match(txt, "GIFT=(%d)")
                    if vH ~= nil then cHelp = (vH == "1") end
                    if vT ~= nil then cTech = (vT == "1") end
                    if vG ~= nil then cGift = (vG == "1") end
                end
            end
            self._alCfg = { help = cHelp, tech = cTech, gift = cGift }
        end
        local cfg = self._alCfg

        local function cdOk(k, gapMs)
            local prev = cd[k]
            if prev and nowMs >= prev and (nowMs - prev) < gapMs then return false end
            cd[k] = nowMs
            return true
        end
        local function hasNetReq(apiId)
            return (apiId ~= nil and NetMessageMgr and NetMessageMgr.HasRequest and NetMessageMgr:HasRequest(apiId) == true)
        end
        local noopCb = function() end
        local acted = false
        local function recAct(bucket, kind, desc, addCnt)
            local inc = tonumber(addCnt) or 1
            if inc < 1 then inc = 1 end
            st[bucket] = (st[bucket] or 0) + inc
            st.total = (st.total or 0) + inc
            st.lastDesc = tostring(desc or kind)
            st.lastActMs = nowMs
            acted = true
            if GameServerLog then
                pcall(GameServerLog, "AutoFogAlliance", tostring(kind), st.lastDesc, tostring(st.total))
            end
        end

        -- 1) Auto Tro giup Lien minh
        if cfg.help and AllianceHandler then
            if not AllianceHandler.isRequestHelpList and AllianceHandler.RequestHelpList and cdOk("req_help", 25000) then
                if not hasNetReq(api_module and api_module.ApiAsHelpListReq) then
                    AllianceHandler:RequestHelpList()
                end
            end
            local hList = AllianceHandler.GetHelpList and AllianceHandler:GetHelpList()
            if type(hList) == "table" and #hList > 0 and AllianceHandler.HelpOthers and cdOk("do_help", 2500) then
                if not hasNetReq(api_module and api_module.ApiAsHelpDoReq) then
                    local hCnt = #hList
                    AllianceHandler:HelpOthers(nil, nil, true)
                    recAct("help", "HELP", "HELP_" .. tostring(hCnt), hCnt)
                end
            end
        end

        -- 2) Auto Tang Cong nghe Lien minh (100% NormalDonate bang Tai nguyen, 0 Gem)
        if cfg.tech and AllianceResearchHandler and AllianceResearchData and const_pb and const_pb.NormalDonate then
            local ARH = AllianceResearchHandler
            local ARD = AllianceResearchData
            local hasCfg = (type(ARD.AllResearchConfig) == "table" and next(ARD.AllResearchConfig) ~= nil)
            local hasList = (type(ARD.DevelopResearchList) == "table" and next(ARD.DevelopResearchList) ~= nil)
                or (type(ARD.TerritoryResearchList) == "table" and next(ARD.TerritoryResearchList) ~= nil)
                or (type(ARD.BattleResearchList) == "table" and next(ARD.BattleResearchList) ~= nil)
            if (not hasCfg or not hasList)
                and ARH.Init and GameDatas and GameDatas.alliancetechnique_const
                and GameDatas.alliancetechnique_technique and GameDatas.alliancetechnique_skill
                and cdOk("init_tech", 15000) then
                pcall(ARH.Init, ARH)
                hasCfg = (type(ARD.AllResearchConfig) == "table" and next(ARD.AllResearchConfig) ~= nil)
                hasList = (type(ARD.DevelopResearchList) == "table" and next(ARD.DevelopResearchList) ~= nil)
                    or (type(ARD.TerritoryResearchList) == "table" and next(ARD.TerritoryResearchList) ~= nil)
                    or (type(ARD.BattleResearchList) == "table" and next(ARD.BattleResearchList) ~= nil)
            end
            local cdFull = tonumber(ARD.DonateCDRecoverFull) or -1
            if (cdFull < 0 or ARD.NeedRequrest == true) and ARH.ReqAllianceResearchInfo and cdOk("sync_tech", 15000) then
                if not hasNetReq(api_module and api_module.ApiAsTechniqueInfoReq) then
                    pcall(ARH.ReqAllianceResearchInfo, ARH)
                end
            end
            local techDiag = nil
            if not hasCfg or not hasList then
                techDiag = "NO_CFG"
            elseif cdFull < 0 then
                techDiag = "WAIT_SYNC_CD=" .. tostring(cdFull)
            else
                local canTimes = (ARH.GetCurDonateTimes and tonumber((ARH:GetCurDonateTimes()))) or 0
                if canTimes <= 0 then
                    techDiag = "CD_0_TIMES_FULL=" .. tostring(cdFull)
                elseif ARH.ReqResearchDonate and ARH.GetResearchConfig and ARH.CheckResearchUnlock
                    and CityBuildRssHandler and CityBuildRssHandler.GetUserRss and cdOk("do_tech", 2200) then
                    if not hasNetReq(api_module and api_module.ApiAsTechDonateReq) then
                        local nowSec = math.floor(nowMs / 1000)
                        local curRes = ARD.CurResearchingInfo
                        local curResType = (type(curRes) == "table" and (tonumber(curRes.end_time) or 0) > nowSec)
                            and (tonumber(curRes.type) or 0) or 0
                        local rejStat = { lv = 0, run = 0, unlk = 0, pt = 0, rss = 0, dt = 0, ok = 0 }

                        local function canDonate(rInfo)
                            if type(rInfo) ~= "table" then return false end
                            local rType = tonumber(rInfo.type) or 0
                            local rLv = tonumber(rInfo.level) or -1
                            local rMax = tonumber(rInfo.max_level) or 0
                            if rType <= 0 or rLv < 0 or rLv >= rMax then rejStat.lv = rejStat.lv + 1; return false end
                            local endTs = tonumber(rInfo.end_time) or 0
                            if endTs > nowSec or (curResType > 0 and rType == curResType) then
                                rejStat.run = rejStat.run + 1; return false
                            end
                            local rCfg = rInfo.config
                            if not rCfg or not rCfg.ID then
                                rCfg = ARH:GetResearchConfig(rType * 100 + (rLv <= 0 and 1 or rLv))
                            end
                            if not rCfg or not rCfg.ID then rejStat.lv = rejStat.lv + 1; return false end
                            if ARH:CheckResearchUnlock(rCfg.ID) ~= true then rejStat.unlk = rejStat.unlk + 1; return false end
                            local nextCfg = ARH:GetResearchConfig(rType * 100 + rLv + 1)
                            if not nextCfg then rejStat.lv = rejStat.lv + 1; return false end
                            local curPt = tonumber(rInfo.science_point) or 0
                            local maxPt = tonumber(nextCfg.TechniquePoint) or 0
                            if maxPt <= 0 or curPt >= maxPt then rejStat.pt = rejStat.pt + 1; return false end
                            local dType = nextCfg.DonateType or rCfg.DonateType
                            local dVal = tonumber(nextCfg.DonateValue or rCfg.DonateValue) or 0
                            if dType ~= const_pb.Food and dType ~= const_pb.Wood and dType ~= const_pb.Stone and dType ~= const_pb.Coin then
                                rejStat.dt = rejStat.dt + 1; return false
                            end
                            if dType == const_pb.Stone and cityLv < 4 then rejStat.rss = rejStat.rss + 1; return false end
                            if dType == const_pb.Coin and cityLv < 10 then rejStat.rss = rejStat.rss + 1; return false end
                            if dVal > 0 then
                                local haveRss = tonumber((CityBuildRssHandler:GetUserRss(dType))) or 0
                                if haveRss < dVal then rejStat.rss = rejStat.rss + 1; return false end
                            end
                            rejStat.ok = rejStat.ok + 1
                            return true
                        end

                        local picked = nil
                        local recType = tonumber(ARD.RecommendType) or 0
                        if recType > 0 and ARH.GetResearchInfoByType then
                            local recInfo = ARH:GetResearchInfoByType(recType)
                            if canDonate(recInfo) then picked = recInfo end
                        end
                        if not picked and ARH.GetLocalRecommentResearchType and ARH.GetResearchInfoByType then
                            local okLoc, locType = pcall(ARH.GetLocalRecommentResearchType, ARH)
                            if okLoc and type(locType) == "number" and locType > 0 and locType ~= recType then
                                local locInfo = ARH:GetResearchInfoByType(locType)
                                if canDonate(locInfo) then picked = locInfo end
                            end
                        end
                        if not picked then
                            local lists = { ARD.DevelopResearchList, ARD.TerritoryResearchList, ARD.BattleResearchList }
                            local bestType = nil
                            for li = 1, 3 do
                                local lst = lists[li]
                                if type(lst) == "table" then
                                    for _, rInfo in pairs(lst) do
                                        if canDonate(rInfo) then
                                            local rt = tonumber(rInfo.type) or 999999
                                            if not bestType or rt < bestType then
                                                bestType = rt
                                                picked = rInfo
                                            end
                                        end
                                    end
                                end
                            end
                        end

                        if picked then
                            ARH:ReqResearchDonate(picked.type, picked.level, const_pb.NormalDonate, 1, noopCb)
                            recAct("tech", "TECH_DONATE", "TECH_" .. tostring(picked.type) .. "_L" .. tostring(picked.level), 1)
                        else
                            techDiag = "NO_PICK_can=" .. tostring(canTimes)
                                .. "_lv=" .. tostring(rejStat.lv)
                                .. "_run=" .. tostring(rejStat.run)
                                .. "_unlk=" .. tostring(rejStat.unlk)
                                .. "_pt=" .. tostring(rejStat.pt)
                                .. "_rss=" .. tostring(rejStat.rss)
                                .. "_dt=" .. tostring(rejStat.dt)
                        end
                    end
                end
            end
            if techDiag and (st.tech or 0) == 0 and cdOk("diag_tech", 30000) and GameServerLog then
                pcall(GameServerLog, "AutoFogAllianceDiag", "TECH", techDiag, tostring(ARD.RecommendType or 0))
            end
        end

        -- 3) Auto Nhan Qua tang Lien minh & Tai nguyen Lanh tho
        if cfg.gift then
            local AGH = AllianceGiftHandler
            if AGH then
                local gReady = (AGH.IsReady and AGH:IsReady() == true)
                if not gReady then
                    if AGH.ReqAllGiftInfo and cdOk("sync_agift", 45000) then
                        if not hasNetReq(api_module and api_module.ApiAsGiftReq) then
                            AGH:ReqAllGiftInfo()
                        end
                    end
                elseif type(AllianceGiftData) == "table" then
                    local giftClaimed = false
                    if AGH.CalNormalCanOpenGift and AGH.ReqOpenAllNormalGifts and cdOk("agift_norm", 3000) then
                        local canOpen = AGH:CalNormalCanOpenGift()
                        if type(canOpen) == "table" then
                            for q = 1, #canOpen do
                                local qList = canOpen[q]
                                if type(qList) == "table" and #qList > 0 then
                                    if not hasNetReq(api_module and api_module.ApiAsOpenGiftReq) then
                                        local nCnt = #qList
                                        AGH:ReqOpenAllNormalGifts(q, noopCb)
                                        recAct("gift", "GIFT_NORMAL", "NORMAL_Q" .. tostring(q) .. "_" .. tostring(nCnt), nCnt)
                                        giftClaimed = true
                                    end
                                    break
                                end
                            end
                        end
                    end
                    if not giftClaimed and AGH.CollectOpenableTreasures and AGH.ReqClaimNumOfTreasures and cdOk("agift_tr", 3500) then
                        local trList = AGH:CollectOpenableTreasures(-1)
                        if type(trList) == "table" and #trList > 0 then
                            if not hasNetReq(api_module and api_module.ApiAsOpenGiftReq) then
                                local tCnt = #trList
                                AGH:ReqClaimNumOfTreasures(-1, noopCb)
                                recAct("gift", "GIFT_TREASURE", "TREASURE_" .. tostring(tCnt), tCnt)
                                giftClaimed = true
                            end
                        end
                    end
                    if not giftClaimed and AGH.GetBigGifts and AGH.ReqOpenBigGift and cdOk("agift_big", 4000) then
                        if AGH.RemoveTimeOutBigGift then AGH:RemoveTimeOutBigGift() end
                        local bigs = AGH:GetBigGifts()
                        if type(bigs) == "table" and #bigs > 0 then
                            if not hasNetReq(api_module and api_module.ApiAsOpenBigGiftReq) then
                                AGH:ReqOpenBigGift(noopCb)
                                recAct("gift", "GIFT_BIG", "BIG_GIFT", 1)
                                giftClaimed = true
                            end
                        end
                    end
                end
            end

            if AllianceHandler then
                if AllianceHandler.AsWarehouseReq and cdOk("sync_ares", 180000) then
                    if not hasNetReq(api_module and api_module.ApiAsWarehouseReq) then
                        AllianceHandler:AsWarehouseReq(noopCb)
                    end
                end
                if AllianceData and type(AllianceData.AllianceResSpeedLines) == "table"
                    and type(AllianceData.AllianceResLastHarvestTime) == "number"
                    and AllianceHandler.GetMyAllianceRes and AllianceHandler.AsHarvestResReq
                    and cdOk("harv_ares", 12000) then
                    local _, canHarv = AllianceHandler:GetMyAllianceRes()
                    if canHarv == true and not hasNetReq(api_module and api_module.ApiAsHarvestResReq) then
                        AllianceHandler:AsHarvestResReq(noopCb)
                        recAct("gift", "ALLIANCE_RSS", "TERRITORY_RSS", 1)
                    end
                end
            end
        end

        self._alWaitMs = acted and 1200 or 4000
        if acted or not st.lastStatMs or (nowMs - st.lastStatMs) >= 8000 then
            st.lastStatMs = nowMs
            local sCnt = tostring(st.help or 0) .. "|" .. tostring(st.tech or 0) .. "|" .. tostring(st.gift or 0)
            local sState = acted and "ACTIVE" or "IDLE"
            if GameServerLog then
                pcall(GameServerLog, "AutoFogAllianceStat", sCnt, sState, tostring(st.lastDesc or "IDLE"))
            end
        end
    end)
end
""", '@VH_AutoAllianceTick.lua')
    p_aal['src'] = vip_src

    p_cqm = compile_lua_proto(r"""
return function(self, curTime)
    if not self then return end
    if not GameLoadingMgr or not GameLoadingMgr.isLogicLoadingPhaseEnd then return end
    if not eng or not eng.GetCachePath or not Utils or not Utils.FileExists or not io or not io.open then return end

    local nowMs = curTime
    if (type(nowMs) ~= "number" or nowMs <= 0) and GameTimer and GameTimer.ServerTime then
        nowMs = GameTimer:ServerTime()
    end
    if type(nowMs) ~= "number" or nowMs <= 0 then return end

    local sc = self.SafeCall or pcall
    sc(function()
        local cacheDir = eng.GetCachePath()
        if type(cacheDir) ~= "string" or cacheDir == "" then return end

        -- 1. Export real Trading Post (Market) level, Tax rate & City UI (X, Y) every 15s
        if not self._mktSnapMs or nowMs < self._mktSnapMs or (nowMs - self._mktSnapMs) >= 15000 then
            self._mktSnapMs = nowMs
            local pid = UserHandler and UserHandler.GetPlayerId and tonumber(UserHandler:GetPlayerId()) or 0
            local srv = UserHandler and UserHandler.GetServerId and tonumber(UserHandler:GetServerId()) or 0
            local myCity = CityBuildHandler and CityBuildHandler.GetMyCity and CityBuildHandler:GetMyCity() or nil
            local mktLv = 0
            local taxRate = 0.0
            if myCity and myCity.GetBuildingObjMaxLv and const_pb and const_pb.Market then
                local mObj = myCity:GetBuildingObjMaxLv(const_pb.Market)
                mktLv = (mObj and tonumber(mObj.lv)) or 0
                if mktLv > 0 and CityBuildFunction and CityBuildFunction.GetBuildFunctionDatas then
                    local allDatas = CityBuildFunction:GetBuildFunctionDatas(const_pb.Market)
                    local cfg = (type(allDatas) == "table") and allDatas[mktLv] or nil
                    local cfgTax = cfg and tonumber(cfg.Tax) or nil
                    if cfgTax and cfgTax >= 0 and cfgTax <= 1 then
                        local dyn = (CarriageData and tonumber(CarriageData.DynamicRate)) or 0
                        if dyn > 0 and dyn < 1 then
                            cfgTax = math.min(1.0, cfgTax + dyn)
                        end
                        taxRate = cfgTax
                    end
                end
            end
            local showX, showY = 0, 0
            if CityBuildHandler and CityBuildHandler.GetMyCityPos then
                local cp = CityBuildHandler:GetMyCityPos()
                if cp and cp.x and cp.y then
                    local sx, sy = cp.x, cp.y
                    if KingdomGroupMgr and KingdomGroupMgr.LocalToServerPos then
                        local okLp, r1, r2 = pcall(KingdomGroupMgr.LocalToServerPos, KingdomGroupMgr, sx, sy)
                        if okLp and type(r1) == "number" and type(r2) == "number" then
                            sx, sy = r1, r2
                        end
                    end
                    showX = math.floor(sx / 6.0 + 0.5)
                    showY = math.floor(sy / 6.0 + 0.5)
                end
            end
            if pid > 0 then
                local line = string.format("%d|%d|%d|%.4f|%d|%d\n", pid, srv, mktLv, taxRate, showX, showY)
                if self._lastMktSnap ~= line then
                    self._lastMktSnap = line
                    local fm1 = io.open(cacheDir .. "market_tax.txt", "wb")
                    if fm1 then fm1:write(line); fm1:close() end
                    local fm2 = io.open(cacheDir .. "market_tax_" .. tostring(pid) .. ".txt", "wb")
                    if fm2 then fm2:write(line); fm2:close() end
                end
            end
        end

        -- 2. Live World Map Coordinate Lookup (coord_query.txt -> coord_result.txt)
        local qPath = cacheDir .. "coord_query.txt"
        if not Utils:FileExists(qPath) then return end

        local fq = io.open(qPath, "rb")
        if not fq then return end
        local rawQ = fq:read("*a")
        fq:close()
        if type(rawQ) ~= "string" or rawQ == "" then return end
        rawQ = string.gsub(rawQ, "[\r\n]+", "")

        local reqId, srvStr, xStr, yStr = string.match(rawQ, "^([^|]+)|([^|]*)|([^|]+)|([^|]+)$")
        local qx = tonumber(xStr)
        local qy = tonumber(yStr)
        if not reqId or not qx or not qy then return end
        if self._cqDoneId == reqId then return end

        local mySrv = UserHandler and UserHandler.GetServerId and tonumber(UserHandler:GetServerId()) or 0
        local targetSrv = tonumber(srvStr) or mySrv
        if targetSrv <= 0 then targetSrv = mySrv end
        if targetSrv ~= mySrv and targetSrv > 1000 and targetSrv < 10000 and (targetSrv - 1000) == mySrv then
            targetSrv = mySrv
        end

        local sendViewAt = function(vLv)
            if not WorldMgr then return end
            local rx, ry = qx * 6.0, qy * 6.0
            if type(WorldMgr.updateViewReqParams) == "table" and WorldMgr.DoUpdateViewReq then
                local sess = nil
                if targetSrv > 0 and mySrv > 0 and targetSrv ~= mySrv and NetMessageMgr and NetMessageMgr.ServerIdToSession then
                    local okSs, sVal = pcall(NetMessageMgr.ServerIdToSession, NetMessageMgr, targetSrv)
                    if okSs then sess = sVal end
                end
                WorldMgr.updateViewReqParams.isValid   = true
                WorldMgr.updateViewReqParams.posx      = rx
                WorldMgr.updateViewReqParams.posy      = ry
                WorldMgr.updateViewReqParams.viewLevel = vLv or 1
                WorldMgr.updateViewReqParams.session   = sess
                WorldMgr.updateViewReqLastTime         = 0
                pcall(WorldMgr.DoUpdateViewReq)
                return
            end
            if WorldMgr.UpdateViewReq then
                local lx, ly = rx, ry
                if KingdomGroupMgr and KingdomGroupMgr.ServerToLocalPosByServerId then
                    local okS, r1, r2 = pcall(KingdomGroupMgr.ServerToLocalPosByServerId, KingdomGroupMgr, rx, ry, targetSrv)
                    if okS and type(r1) == "number" and type(r2) == "number" then
                        lx, ly = r1, r2
                    end
                end
                WorldMgr.updateViewReqLastTime = 0
                pcall(WorldMgr.UpdateViewReq, WorldMgr, lx, ly, vLv or 1, (vLv == nil or vLv == 1), targetSrv)
                if WorldMgr.DoUpdateViewReq then
                    pcall(WorldMgr.DoUpdateViewReq)
                end
            end
        end

        local findNearestCity = function(maxTol)
            if not WorldMapHandler or not WorldMapHandler.GetAllCityIdList or not WorldMapHandler.GetChar then
                return nil
            end
            local okL, cList = pcall(WorldMapHandler.GetAllCityIdList, WorldMapHandler)
            if not okL or type(cList) ~= "table" then return nil end
            local tol = maxTol or 5
            local bestCh, bestD2, bestCx, bestCy = nil, 999999, qx, qy
            for _, cid in pairs(cList) do
                local ch = WorldMapHandler:GetChar(cid)
                if type(ch) == "table" and ch.pos and ch.pos.x and ch.pos.y and ch.name and ch.name ~= "" then
                    local sx, sy = ch.pos.x, ch.pos.y
                    if KingdomGroupMgr and KingdomGroupMgr.LocalToServerPos then
                        local okP, r1, r2 = pcall(KingdomGroupMgr.LocalToServerPos, KingdomGroupMgr, sx, sy)
                        if okP and type(r1) == "number" and type(r2) == "number" then
                            sx, sy = r1, r2
                        end
                    end
                    local cx = math.floor(sx / 6.0 + 0.5)
                    local cy = math.floor(sy / 6.0 + 0.5)
                    local dx = cx - qx
                    local dy = cy - qy
                    local d2 = dx * dx + dy * dy
                    if math.abs(dx) <= tol and math.abs(dy) <= tol and d2 < bestD2 then
                        bestCh = ch
                        bestD2 = d2
                        bestCx = cx
                        bestCy = cy
                    end
                end
            end
            return bestCh, bestCx, bestCy
        end

        local writeFound = function(hit, hx, hy)
            local gName = string.gsub(tostring(hit.name or ""), "[\r\n|]", " ")
            local aAbbr = ""
            if type(hit.allianceInfo) == "table" and hit.allianceInfo.abbr then
                aAbbr = string.gsub(tostring(hit.allianceInfo.abbr), "[\r\n|]", "")
            end
            local chLv = (type(hit.castle) == "table" and tonumber(hit.castle.townCenterLevel)) or 0
            local pId  = tonumber(hit.playerId) or 0
            local pwr  = (type(hit.castle) == "table" and tonumber(hit.castle.power)) or 0
            local outLine = string.format("%s|FOUND|%s|%s|%d|%d|%d|%d|%.0f\n", reqId, gName, aAbbr, chLv, pId, hx, hy, pwr)
            local fr = io.open(cacheDir .. "coord_result.txt", "wb")
            if fr then fr:write(outLine); fr:close() end
            self._cqDoneId = reqId
        end

        if not self._cqActive or self._cqActive.id ~= reqId then
            local preHit, px, py = findNearestCity(2)
            if preHit then
                writeFound(preHit, px, py)
                return
            end
            self._cqActive = { id = reqId, startMs = nowMs, sent = true, resent = false }
            sendViewAt(1)
            return
        end

        local st = self._cqActive
        local elapsed = nowMs - (st.startMs or nowMs)
        local hit, hx, hy = findNearestCity(5)
        if hit then
            writeFound(hit, hx, hy)
            return
        end
        if not st.resent and elapsed >= 1000 then
            st.resent = true
            sendViewAt(2)
            return
        end
        if elapsed >= 2800 then
            local outLine = string.format("%s|NOT_FOUND|||0|0|%d|%d|0\n", reqId, qx, qy)
            local fr = io.open(cacheDir .. "coord_result.txt", "wb")
            if fr then fr:write(outLine); fr:close() end
            self._cqDoneId = reqId
        end
    end)
end
""", '@VH_CoordAndMarketSnapTick.lua')
    p_cqm['src'] = vip_src

    p_aev = compile_lua_proto(r"""
return function(self, curTime)
    if not self then return end
    if not GameLoadingMgr or not GameLoadingMgr.isLogicLoadingPhaseEnd then return end

    local nowMs = curTime
    if (type(nowMs) ~= "number" or nowMs <= 0) and GameTimer and GameTimer.ServerTime then
        nowMs = GameTimer:ServerTime()
    end
    if type(nowMs) ~= "number" or nowMs <= 0 then return end

    local waitMs = self._aevWaitMs or 3000
    if type(self._aevTick) == "number" and nowMs >= self._aevTick and (nowMs - self._aevTick) < waitMs then
        return
    end
    self._aevTick = nowMs

    if TutorialMgr and TutorialMgr.IsInFTE and TutorialMgr:IsInFTE() then return end
    local cityLv = (CityBuildHandler and CityBuildHandler.GetMyCity and CityBuildHandler:GetMyCity() and CityBuildHandler.GetMyCityLevel and CityBuildHandler:GetMyCityLevel()) or 0
    if type(cityLv) ~= "number" or cityLv < 1 then return end
    if not eng or not eng.GetCachePath or not Utils or not Utils.FileExists then return end

    local cacheDir = eng.GetCachePath()
    if type(cacheDir) ~= "string" or cacheDir == "" then return end
    if not Utils:FileExists(cacheDir .. "autoevent.on") then
        self._aevWaitMs = 2500
        return
    end

    if not EventData or type(EventData.ServerEventData) ~= "table" or not EventHandler then return end
    if type(EventData.TaskState) ~= "table" or EventData.TaskState.Finished == nil then return end

    if not self._aevSt then
        self._aevSt = { total = 0, lastDesc = "IDLE", lastStatMs = 0, lastPruneMs = 0 }
    end
    if not self._aevCd then self._aevCd = {} end
    if not self._aevFetchCd then self._aevFetchCd = {} end

    local st = self._aevSt
    local cdMap = self._aevCd
    local fetchCd = self._aevFetchCd
    local nowSec = math.floor(nowMs / 1000)

    if nowMs < (st.lastPruneMs or 0) or (nowMs - (st.lastPruneMs or 0)) >= 60000 then
        st.lastPruneMs = nowMs
        for k, expMs in pairs(cdMap) do
            if type(expMs) ~= "number" or expMs < nowMs then cdMap[k] = nil end
        end
        for fk, fExp in pairs(fetchCd) do
            if type(fExp) ~= "number" or fExp < nowMs then fetchCd[fk] = nil end
        end
    end

    local function reqBusy(apiId)
        if apiId and NetMessageMgr and type(NetMessageMgr.HasRequest) == "function" then
            return NetMessageMgr:HasRequest(apiId)
        end
        return false
    end

    local maxAct = 3
    local act = 0
    local fetchedCnt = 0

    -- 1. Event Center FreeLootData (0-cost daily free event chests)
    if type(EventData.FreeLootData) == "table" and type(EventHandler.RequestFreeLoot) == "function" and not reqBusy(api_module and api_module.ApiFreeLootReq) then
        for flId, flObj in pairs(EventData.FreeLootData) do
            if act >= maxAct then break end
            if type(flObj) == "table" and flObj.GetLooted == false then
                local ck = "aev_free_" .. tostring(flId)
                if not cdMap[ck] or cdMap[ck] < nowMs then
                    cdMap[ck] = nowMs + 60000
                    EventHandler:RequestFreeLoot(flId)
                    st.total = (st.total or 0) + 1
                    st.lastDesc = "FreeEventLoot#" .. tostring(flId)
                    if GameServerLog then
                        GameServerLog("AutoFogEvent", "CLAIM", st.lastDesc, tostring(st.total))
                    end
                    act = act + 1
                end
            end
        end
    end

    -- 2. Regular Events (EventTabType.Normal) & Claim Commanders (NewbieSigninGetHero)
    local uiT = (type(EventData.EventUIType) == "table") and EventData.EventUIType or {}
    local tabNormal = (type(EventData.EventTabType) == "table") and EventData.EventTabType.Normal or nil
    local finState = EventData.TaskState.Finished
    local clmState = EventData.TaskState.Claimed
    local evStat = (type(EventData.EventStatus) == "table") and EventData.EventStatus or nil

    local excludeUi = {}
    local exNames = {
        "EXCHANGE", "Turntable", "FORTUNECAT", "FORTUNEWHEEL", "DIY_IAP_PACK",
        "EquipmentLottery", "EquipmentJar", "EquipmentJar2", "ClockGacha", "WarBookGacha",
        "HeroGacha", "TeamGacha", "GiftShop", "KVKItemsOnSale", "Season_Shop",
        "SeasonTreasure_Shop", "CommonTreasure_Shop", "ArmamentShop", "ARMAMENT_SHOP",
        "HarvestExchange", "LostLandExchange", "AfkAvatarExchange",
        "CumulativeRecharge", "FestivalRecharge", "CommanderRecharge",
        "PreDownload", "ForceUpdatePreDownload", "GOTO", "SCHEDULE", "IMAX", "Preview"
    }
    for i = 1, #exNames do
        local evVal = uiT[exNames[i]]
        if evVal ~= nil then excludeUi[evVal] = true end
    end

    local function getEventLabel(evObj)
        if uiT.NewbieSigninGetHero ~= nil and evObj.UIType == uiT.NewbieSigninGetHero then
            return "Claim Commanders"
        end
        local rawNm = evObj.EventName or evObj.Title or evObj.LC_Title
        if type(rawNm) == "string" and rawNm ~= "" then
            if Utils and type(Utils.GetText) == "function" and string.sub(rawNm, 1, 3) == "LC_" then
                local locTxt = Utils:GetText(rawNm)
                if type(locTxt) == "string" and locTxt ~= "" then
                    return string.gsub(locTxt, "[\r\n|\"\\]", " ")
                end
            end
            return string.gsub(rawNm, "[\r\n|\"\\]", " ")
        end
        return "RegularEvent#" .. tostring(evObj.ID)
    end

    local function buildPlayerTaskStatusMap(evId)
        if type(EventHandler.GetPlayerEventData) ~= "function" then return nil end
        local pData = EventHandler:GetPlayerEventData(evId)
        if type(pData) ~= "table" then return nil end
        local map = {}
        if type(pData.Tasks) == "table" then
            for pi = 1, #pData.Tasks do
                local pt = pData.Tasks[pi]
                if type(pt) == "table" and pt.TaskId ~= nil then
                    map[pt.TaskId] = pt.TaskStatus
                end
            end
        end
        return map
    end

    local function claimFromOwner(ownerEv, taskList, evLabel)
        if act >= maxAct or type(taskList) ~= "table" or type(EventHandler.LootGetReq) ~= "function" then
            return
        end
        if reqBusy(api_module and api_module.ApiPlayerEventLootGetReq) then
            return
        end
        local ownerId = ownerEv.ID
        if ownerId == nil then return end
        local stMap = buildPlayerTaskStatusMap(ownerId)
        if not stMap then return end

        for ti = 1, #taskList do
            if act >= maxAct then break end
            local tk = taskList[ti]
            if type(tk) == "table" and tk.TaskID ~= nil and not tk.CostGem and not tk.CostItem and (not tk.ExchangeMax or tk.ExchangeMax == 0) then
                if stMap[tk.TaskID] == finState then
                    local ck = "aev_tk_" .. tostring(ownerId) .. "_" .. tostring(tk.TaskID)
                    if not cdMap[ck] or cdMap[ck] < nowMs then
                        cdMap[ck] = nowMs + 45000
                        local capEvId = ownerId
                        local capTkId = tk.TaskID
                        EventHandler:LootGetReq(ownerEv, tk, function()
                            if EventHandler and type(EventHandler.SetTaskState) == "function" and clmState ~= nil then
                                EventHandler:SetTaskState(capEvId, capTkId, clmState)
                            end
                        end)
                        st.total = (st.total or 0) + 1
                        st.lastDesc = evLabel .. " (#" .. tostring(capTkId) .. ")"
                        if GameServerLog then
                            GameServerLog("AutoFogEvent", "CLAIM", st.lastDesc, tostring(st.total))
                        end
                        act = act + 1
                        break
                    end
                end
            end
        end
    end

    -- 1. ERA BREAKTHROUGH ("Nothing Can Stop Us": CH4 / CH7 / CH10 / CH13 / CH16...) via AgeBreakthroughHandler
    if act < maxAct and AgeBreakthroughHandler then
        if AgeBreakthroughHandler.HasInfo and not AgeBreakthroughHandler:HasInfo() then
            local ckReq = "aev_age_req"
            if (not cdMap[ckReq] or cdMap[ckReq] < nowMs) and AgeBreakthroughHandler.ReqInfo and not reqBusy(api_module and api_module.ApiCityLevelInfoReq) then
                cdMap[ckReq] = nowMs + 60000
                pcall(AgeBreakthroughHandler.ReqInfo, AgeBreakthroughHandler)
                fetchedCnt = fetchedCnt + 1
            end
        elseif AgeBreakthroughHandler.GetTasks and AgeBreakthroughHandler.ClaimTask and not reqBusy(api_module and api_module.ApiCityLevelClaimReq) then
            local okT, tasks = pcall(AgeBreakthroughHandler.GetTasks, AgeBreakthroughHandler)
            local doneState = (message_pb and message_pb.CityLevelTaskCompleted) or (const_pb and const_pb.CityLevelTaskCompleted)
            if okT and type(tasks) == "table" and doneState ~= nil then
                for i = 1, #tasks do
                    if act >= maxAct then break end
                    local tk = tasks[i]
                    if type(tk) == "table" and tk.State == doneState and type(tk.Level) == "number" then
                        local ck = "aev_age_" .. tostring(tk.Level)
                        if not cdMap[ck] or cdMap[ck] < nowMs then
                            cdMap[ck] = nowMs + 45000
                            pcall(AgeBreakthroughHandler.ClaimTask, AgeBreakthroughHandler, tk.Level)
                            st.total = (st.total or 0) + 1
                            st.lastDesc = "Era Breakthrough (CH" .. tostring(tk.Level) .. ")"
                            if GameServerLog then
                                GameServerLog("AutoFogEvent", "CLAIM", st.lastDesc, tostring(st.total))
                            end
                            act = act + 1
                            break
                        end
                    end
                end
            end
        end
    end

    -- 2. ADVENTURER'S CHOICE / BEGINNER & NEWBIE BATTLE PASS (Standard Free Track, 0 GEM)
    if act < maxAct then
        local bpList = {
            { h = BeginnerBattlePassHandler, tag = "Adventurer's Choice" },
            { h = NewbieBattlePassHandler,   tag = "Newbie BattlePass" }
        }
        local freeType = (message_pb and message_pb.RewardTypeFree) or (const_pb and const_pb.RewardTypeFree)
        for bi = 1, #bpList do
            if act >= maxAct then break end
            local h = bpList[bi].h
            local bTag = bpList[bi].tag
            if type(h) == "table" then
                local validOk = false
                if h.isDataValid then
                    local okV, v = pcall(h.isDataValid, h)
                    validOk = (okV and v == true)
                end
                if not validOk then
                    local ckR = "aev_bp_req_" .. tostring(bi)
                    if (not cdMap[ckR] or cdMap[ckR] < nowMs) and h.RequestMiniTask and not reqBusy(api_module and api_module.ApiMiniTaskReq) then
                        cdMap[ckR] = nowMs + 60000
                        pcall(h.RequestMiniTask, h)
                        fetchedCnt = fetchedCnt + 1
                    end
                elseif h.HasRewardClaimable and h.GetRewardList and h.RequestMiniTaskGetLevelReward and not reqBusy(api_module and api_module.ApiMiniTaskGetLevelRewardReq) then
                    local okC, canClaim = pcall(h.HasRewardClaimable, h)
                    if okC and canClaim == true then
                        local curLv = 999
                        if h.GetLevelInfo then
                            local okL, lInfo = pcall(h.GetLevelInfo, h)
                            if okL and type(lInfo) == "table" and tonumber(lInfo.Level) then
                                curLv = tonumber(lInfo.Level)
                            end
                        end
                        local okRL, rList = pcall(h.GetRewardList, h)
                        if okRL and type(rList) == "table" then
                            for ri = 1, #rList do
                                if act >= maxAct then break end
                                local rw = rList[ri]
                                if type(rw) == "table" and tonumber(rw.Level) and tonumber(rw.Level) <= curLv then
                                    local hasFree = (not rw.FreeGet) and type(rw.FreeLoot) == "table" and (#rw.FreeLoot > 0)
                                    if hasFree then
                                        local ck = "aev_bp_" .. tostring(bi) .. "_" .. tostring(rw.Level)
                                        if not cdMap[ck] or cdMap[ck] < nowMs then
                                            cdMap[ck] = nowMs + 45000
                                            pcall(h.RequestMiniTaskGetLevelReward, h, rw.Level, freeType)
                                            st.total = (st.total or 0) + 1
                                            st.lastDesc = bTag .. " (Lv" .. tostring(rw.Level) .. ")"
                                            if GameServerLog then
                                                GameServerLog("AutoFogEvent", "CLAIM", st.lastDesc, tostring(st.total))
                                            end
                                            act = act + 1
                                            break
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

    -- 3. ALL FREE EVENTS (New Kingdom Events: Rise of Kingdoms 7d + Chests, Glory of Battle, Wild Frontier, Meteoric Rise, Internal Reform + Regular Events)
    local regCount = 0
    for _, ev in pairs(EventData.ServerEventData) do
        if type(ev) == "table" and ev.ID ~= nil and (not ev.UIType or not excludeUi[ev.UIType]) then
            local notExpired = (not ev.EndTime or type(ev.EndTime) ~= "number" or ev.EndTime <= 0 or ev.EndTime > nowSec)
            local stageOk = true
            if evStat and type(EventHandler.GetEventStage) == "function" then
                local stg = EventHandler:GetEventStage(ev)
                if stg == evStat.Wait or stg == evStat.PreShow then
                    stageOk = false
                end
            end
            if notExpired and stageOk then
                local hasTasks = (type(ev.Tasks) == "table" and #ev.Tasks > 0) or (type(ev.SubEvents) == "table" and #ev.SubEvents > 0)
                if hasTasks then
                    regCount = regCount + 1
                    -- Auto-fetch missing PlayerEventData silently so Event Calendar UI never needs to be opened!
                    local needIds = {}
                    if type(EventHandler.GetPlayerEventData) == "function" then
                        if EventHandler:GetPlayerEventData(ev.ID) == nil then
                            needIds[#needIds + 1] = ev.ID
                        end
                        if type(ev.SubEvents) == "table" then
                            for si = 1, #ev.SubEvents do
                                local sub = ev.SubEvents[si]
                                if type(sub) == "table" and sub.ID ~= nil and EventHandler:GetPlayerEventData(sub.ID) == nil then
                                    needIds[#needIds + 1] = sub.ID
                                end
                            end
                        end
                    end
                    if #needIds > 0 and fetchedCnt < 3 and (not fetchCd[ev.ID] or fetchCd[ev.ID] < nowMs) and type(EventHandler.FetchPlayerEventData) == "function" and not reqBusy(api_module and api_module.ApiPlayerEventReq) then
                        fetchCd[ev.ID] = nowMs + 90000
                        EventHandler:FetchPlayerEventData(needIds, ev.TargetServerId)
                        fetchedCnt = fetchedCnt + 1
                    end

                    if act < maxAct then
                        local lbl = getEventLabel(ev)
                        if type(ev.Tasks) == "table" then
                            claimFromOwner(ev, ev.Tasks, lbl)
                        end
                        if act < maxAct and type(ev.SubEvents) == "table" then
                            for si = 1, #ev.SubEvents do
                                if act >= maxAct then break end
                                local sub = ev.SubEvents[si]
                                if type(sub) == "table" and sub.ID ~= nil and type(sub.Tasks) == "table" then
                                    local subOk = true
                                    if ev.UIType == uiT.STAGE and evStat and type(EventHandler.GetEventStage) == "function" then
                                        if EventHandler:GetEventStage(sub) ~= evStat.Active then
                                            subOk = false
                                        end
                                    end
                                    if subOk then
                                        if sub.TargetServerId == nil then sub.TargetServerId = ev.TargetServerId end
                                        claimFromOwner(sub, sub.Tasks, lbl)
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    self._aevWaitMs = (act > 0 or fetchedCnt > 0) and 2800 or 6500
    if act > 0 or not st.lastStatMs or (nowMs - st.lastStatMs) >= 10000 then
        st.lastStatMs = nowMs
        if GameServerLog then
            GameServerLog("AutoFogEventStat", tostring(st.total or 0) .. "|" .. tostring(regCount), st.lastDesc or "IDLE", "")
        end
    end
end
""", '@VH_AutoEventTick.lua')
    p_aev['src'] = vip_src

    p_aclan = compile_lua_proto(r"""
return function(self, curTime)
    if not self then return end
    if not GameLoadingMgr or not GameLoadingMgr.isLogicLoadingPhaseEnd then return end
    local nowMs = curTime
    if (type(nowMs) ~= "number" or nowMs <= 0) and GameTimer and GameTimer.ServerTime then
        nowMs = GameTimer:ServerTime()
    end
    if type(nowMs) ~= "number" or nowMs <= 0 then return end

    local st = self._autoClanState
    if not st then
        st = { lastTick = 0, lastStat = 0, lastCreate = 0, createTry = 0, lastJoin = 0, lastReportedAid = 0, invitedAt = {}, total = 0 }
        self._autoClanState = st
    end
    local okAid0, curAid0 = pcall(UserHandler and UserHandler.GetAllianceId or function() return 0 end, UserHandler)
    local needFlash = ((not okAid0 or (tonumber(curAid0) or 0) <= 0) or st.tempBonusMode == true)
    local minTickMs = needFlash and 1200 or 5000
    if (nowMs - st.lastTick) < minTickMs then return end
    st.lastTick = nowMs

    local cacheDir = ""
    if eng and eng.GetCachePath then
        local okP, p = pcall(eng.GetCachePath)
        if okP and type(p) == "string" then cacheDir = p end
    end
    if cacheDir == "" then return end
    if not Utils or not Utils.FileExists or not Utils:FileExists(cacheDir .. "autoclan.on") then
        return
    end
    if not UserHandler or not AllianceHandler or not NetMessageMgr or not api_module then return end

    local cfg = {
        role = "MEMBER", autoCreate = true, autoInvite = true, autoAccept = true,
        targetAid = 0, name = "Zigp Clan", abbr = "ZP", desc = "Auto Alliance", invitePids = {}
    }
    local f = io.open(cacheDir .. "autoclan_cfg.txt", "r")
    if f then
        for line in f:lines() do
            local k, v = string.match(line, "^%s*([A-Z0-9_]+)%s*=%s*(.-)%s*$")
            if k and v then
                if k == "ROLE" then cfg.role = string.upper(v)
                elseif k == "AUTO_CREATE" then cfg.autoCreate = (v ~= "0")
                elseif k == "AUTO_INVITE" then cfg.autoInvite = (v ~= "0")
                elseif k == "AUTO_ACCEPT" then cfg.autoAccept = (v ~= "0")
                elseif k == "TARGET_AID" then cfg.targetAid = tonumber(v) or 0
                elseif k == "NAME" and v ~= "" then cfg.name = v
                elseif k == "ABBR" and v ~= "" then cfg.abbr = string.upper(v)
                elseif k == "DESC" then cfg.desc = v
                elseif k == "INVITE_PIDS" and v ~= "" then
                    for pidStr in string.gmatch(v, "(%d+)") do
                        local pidNum = tonumber(pidStr)
                        if pidNum and pidNum > 0 then
                            table.insert(cfg.invitePids, pidNum)
                        end
                    end
                end
            end
        end
        f:close()
    end

    local okAid, myAid = pcall(UserHandler.GetAllianceId, UserHandler)
    myAid = (okAid and tonumber(myAid)) or 0
    local okPid, myPid = pcall(UserHandler.GetPlayerId, UserHandler)
    myPid = (okPid and tonumber(myPid)) or 0

    local myCityLv = 1
    if CityBuildHandler and CityBuildHandler.GetMyCityLevel then
        local okL, lv = pcall(CityBuildHandler.GetMyCityLevel, CityBuildHandler)
        if okL and tonumber(lv) then myCityLv = tonumber(lv) end
    end
    local unlockLv = 1
    if UnlockFunctionLV and UnlockFunctionLV.Alliance then
        unlockLv = tonumber(UnlockFunctionLV.Alliance) or 1
    end

    local myAbbr, myName = "", ""
    if myAid > 0 and AllianceHandler.GetAllianceBaseInfo then
        local okB, baseInfo = pcall(AllianceHandler.GetAllianceBaseInfo, AllianceHandler)
        if okB and type(baseInfo) == "table" then
            myAbbr = tostring(baseInfo.abbr or baseInfo.Abbr or "")
            myName = tostring(baseInfo.name or baseInfo.Name or "")
        end
    end

    local function emitStat(p1, p2, p3)
        if GameServerLog and ((nowMs - st.lastStat) >= 5000) then
            st.lastStat = nowMs
            pcall(GameServerLog, "AutoFogClanStat", tostring(p1), tostring(p2), tostring(p3))
        end
    end

    local function getMyGem()
        local gVal = 0
        if UserHandler.GetDenar then
            local okG, g = pcall(UserHandler.GetDenar, UserHandler)
            if okG and tonumber(g) then gVal = tonumber(g) end
        elseif UserHandler.GetResValue and const_pb and const_pb.Denar then
            local okG, g = pcall(UserHandler.GetResValue, UserHandler, const_pb.Denar)
            if okG and tonumber(g) then gVal = tonumber(g) end
        end
        return gVal
    end

    local function tryUseBagRubyPacks()
        if not ItemData or not ItemHandler or not ItemHandler.UseItemReq then return false end
        if not ItemData.MyItemListInited then
            if ItemHandler.GetMyItemList and not NetMessageMgr:HasRequest(api_module.ApiItemListReq) then
                pcall(ItemHandler.GetMyItemList, ItemHandler)
            end
            return false
        end
        if type(ItemData.MyItemList) ~= "table" then return false end
        local opAddRes = const_pb and const_pb.EnumItemOpType and const_pb.EnumItemOpType.AddRes
        local tGem = const_pb and (const_pb.Denar or const_pb.Gem)
        if not opAddRes or not tGem then return false end
        for _, it in pairs(ItemData.MyItemList) do
            if it and not it.isBox then
                local cnt = tonumber(it.itemCount) or 0
                local d = it.data
                if cnt > 0 and d and d.OpType == opAddRes and d.Target == tGem then
                    if not ItemHandler.MeetTheUseCondiftion or ItemHandler:MeetTheUseCondiftion(it) == true then
                        local okU = pcall(ItemHandler.UseItemReq, ItemHandler, it.itemId, cnt)
                        if okU and GameServerLog then
                            pcall(GameServerLog, "AutoFogClan", "USE_RUBY_PACK", tostring(it.itemId), tostring(cnt))
                        end
                        return true
                    end
                end
            end
        end
        return false
    end

    local function tryClaimJoinBonusMail()
        if not MailHandler then return end
        if MailHandler.GetAllMailRewards then
            pcall(MailHandler.GetAllMailRewards, MailHandler)
        elseif MailHandler.OneKeyReceiveMail then
            pcall(MailHandler.OneKeyReceiveMail, MailHandler)
        elseif MailHandler.ReadAndReceiveAllMail then
            pcall(MailHandler.ReadAndReceiveAllMail, MailHandler)
        end
    end

    if cfg.role == "LEADER" then
        -- Tip 300 Ruby: Dang o trong Lien Minh tu do tam thoi de lay 300 Ruby -> nhan thu/balo xong out LM ngay!
        if st.tempBonusMode and myAid > 0 then
            if not st.tempEnteredMs then st.tempEnteredMs = nowMs end
            tryClaimJoinBonusMail()
            local usedPack = tryUseBagRubyPacks()
            local gNow = getMyGem()
            if (not usedPack) and ((nowMs - st.tempEnteredMs) >= 2500 or gNow >= 500) then
                if api_module.ApiAsQuitReq and not NetMessageMgr:HasRequest(api_module.ApiAsQuitReq) then
                    local qReq = NetMessageMgr:GetStruct(api_module.ApiAsQuitReq)
                    if qReq then
                        pcall(NetMessageMgr.SendRequest, NetMessageMgr, api_module.ApiAsQuitReq, qReq)
                        st.tempBonusMode = false
                        st.didBonusJoin = true
                        st.lastBonusQuitMs = nowMs
                        if GameServerLog then
                            pcall(GameServerLog, "AutoFogClan", "BONUS_QUIT", "OUT_TEMP_LM|" .. tostring(gNow), tostring(myAid))
                        end
                    end
                end
            else
                emitStat("LEADER|" .. tostring(myAid), "BONUS_300", "COLLECT_RUBY")
            end
            return
        elseif st.tempBonusMode and myAid <= 0 and st.lastBonusJoinMs and (nowMs - st.lastBonusJoinMs) >= 25000 then
            st.tempBonusMode = false
        end

        if myAid <= 0 then
            if not cfg.autoCreate then
                emitStat("LEADER|0", "IDLE", "CREATE_OFF")
                return
            end
            if myCityLv < unlockLv then
                emitStat("LEADER|0", "WAIT_LV", tostring(myCityLv) .. "/" .. tostring(unlockLv))
                return
            end
            local curGem = getMyGem()
            local needGem = 500
            if Utils and Utils.GetGDConstValueByKey then
                local okC, gv = pcall(Utils.GetGDConstValueByKey, Utils, "Alliance_Create_Gem")
                if okC and tonumber(gv) and tonumber(gv) > 0 then needGem = tonumber(gv) end
            end
            if curGem < needGem then
                -- Buoc 1: Thu dung het goi Ruby dang co trong Balo (bao gom goi 300 Ruby vua nhan)
                if tryUseBagRubyPacks() then
                    emitStat("LEADER|0", "USE_RUBY", tostring(curGem) .. "/" .. tostring(needGem))
                    return
                end
                -- Buoc 2: Neu van < 500 Ruby & chua tung vao LM tu do lay qua 300 Ruby -> Vao nhanh LM tu do (0 can duyet)!
                if (not st.didBonusJoin) and (not st.tempBonusMode) and api_module.ApiAsJoinOneStepReq then
                    local lastTryJ = st.lastBonusJoinMs or 0
                    if (nowMs - lastTryJ) >= 5000 and not NetMessageMgr:HasRequest(api_module.ApiAsJoinOneStepReq) then
                        local jReq = NetMessageMgr:GetStruct(api_module.ApiAsJoinOneStepReq)
                        if jReq then
                            pcall(NetMessageMgr.SendRequest, NetMessageMgr, api_module.ApiAsJoinOneStepReq, jReq)
                            st.tempBonusMode = true
                            st.tempEnteredMs = nil
                            st.lastBonusJoinMs = nowMs
                            if GameServerLog then
                                pcall(GameServerLog, "AutoFogClan", "BONUS_JOIN", "JOIN_OPEN_LM_300_RUBY", tostring(curGem))
                            end
                            emitStat("LEADER|0", "BONUS_JOIN", tostring(curGem) .. "/" .. tostring(needGem))
                            return
                        end
                    end
                end
                emitStat("LEADER|0", "WAIT_GEM", tostring(curGem) .. "/" .. tostring(needGem))
                return
            end
            if (nowMs - st.lastCreate) >= 4000 then
                st.lastCreate = nowMs
                st.createTry = st.createTry + 1
                local sufNum = ((myPid % 90) + 10 + (st.createTry * 7)) % 100
                local baseAbbr = string.gsub(cfg.abbr, "[^A-Z0-9]", "")
                if #baseAbbr < 2 then baseAbbr = "ZP" end
                if #baseAbbr > 2 then baseAbbr = string.sub(baseAbbr, 1, 2) end
                local tryAbbr = baseAbbr .. string.format("%02d", sufNum)
                local tryName = cfg.name .. " " .. string.format("%02d", sufNum)
                if #tryName > 20 then tryName = string.sub(tryName, 1, 20) end
                if #tryName < 3 then tryName = "Zigp " .. string.format("%02d", sufNum) end
                local langId = 1
                if AllianceHandler.GetLanguageId and g_CurLanguage then
                    local okLg, lg = pcall(AllianceHandler.GetLanguageId, AllianceHandler, g_CurLanguage)
                    if okLg and tonumber(lg) then langId = tonumber(lg) end
                end
                local req = NetMessageMgr:GetStruct(api_module.ApiAsCreateReq)
                if req then
                    req.Name = tryName
                    req.Abbr = tryAbbr
                    req.Logo = "1"
                    req.Lang = langId
                    req.Desc = cfg.desc
                    req.Open = 1
                    req.Color = 1
                    pcall(NetMessageMgr.SendRequest, NetMessageMgr, api_module.ApiAsCreateReq, req, function()
                        if AllianceHandler and AllianceHandler.RequestAllianceInfo then
                            pcall(AllianceHandler.RequestAllianceInfo, AllianceHandler, false)
                        end
                    end, api_module.ApiAsCreateAck)
                    st.total = st.total + 1
                    if GameServerLog then
                        pcall(GameServerLog, "AutoFogClan", "CREATE_REQ", tryAbbr .. "|" .. tryName, tostring(st.total))
                    end
                end
            end
            emitStat("LEADER|0", "CREATING", tostring(st.createTry))
            return
        end

        -- Leader already has an alliance (myAid > 0)
        if st.lastReportedAid ~= myAid then
            st.lastReportedAid = myAid
            if AllianceHandler.RequestAllianceInfo then
                pcall(AllianceHandler.RequestAllianceInfo, AllianceHandler, false)
            end
            if GameServerLog then
                pcall(GameServerLog, "AutoFogClan", "CREATED", tostring(myAid) .. "|" .. myAbbr .. "|" .. myName, tostring(st.total))
            end
        end

        -- 1) Auto-approve any pending applications from same-server boxes
        if cfg.autoInvite and AllianceHandler.GetApplyInfo and api_module.ApiAsApproveReq then
            local okAp, applyList = pcall(AllianceHandler.GetApplyInfo, AllianceHandler)
            if okAp and type(applyList) == "table" and #applyList > 0 then
                for _, ap in ipairs(applyList) do
                    local apPid = ap and ap.player and tonumber(ap.player.id) or 0
                    if apPid > 0 then
                        local isTarget = false
                        for _, tpid in ipairs(cfg.invitePids) do
                            if tpid == apPid then isTarget = true; break end
                        end
                        if isTarget then
                            local reqAp = NetMessageMgr:GetStruct(api_module.ApiAsApproveReq)
                            if reqAp then
                                pcall(function() reqAp.Players:append(apPid) end)
                                pcall(function() reqAp.Action = message_pb.Agree end)
                                pcall(function() reqAp.IngoreE5 = false end)
                                pcall(NetMessageMgr.SendRequest, NetMessageMgr, api_module.ApiAsApproveReq, reqAp)
                                st.total = st.total + 1
                                if GameServerLog then
                                    pcall(GameServerLog, "AutoFogClan", "APPROVED", tostring(apPid) .. "|" .. tostring(myAid), tostring(st.total))
                                end
                                break
                            end
                        end
                    end
                end
            end
        end

        -- 2) Auto-invite same-server boxes (1 per tick to avoid server spam)
        if cfg.autoInvite and #cfg.invitePids > 0 and api_module.ApiAsInviteReq then
            for _, tpid in ipairs(cfg.invitePids) do
                if tpid > 0 and tpid ~= myPid then
                    local alreadyMem = false
                    if AllianceHandler.GetMemberInfo then
                        local okM, mem = pcall(AllianceHandler.GetMemberInfo, AllianceHandler, tpid)
                        if okM and mem ~= nil then alreadyMem = true end
                    end
                    local alreadyInv = false
                    if (not alreadyMem) and AllianceHandler.CheckInvited then
                        local okI, inv = pcall(AllianceHandler.CheckInvited, AllianceHandler, tpid)
                        if okI and inv then alreadyInv = true end
                    end
                    local prevTs = st.invitedAt[tpid] or 0
                    if (not alreadyMem) and (not alreadyInv) and ((nowMs - prevTs) >= 60000) then
                        local reqInv = NetMessageMgr:GetStruct(api_module.ApiAsInviteReq)
                        if reqInv then
                            reqInv.PlayerId = tpid
                            pcall(NetMessageMgr.SendRequest, NetMessageMgr, api_module.ApiAsInviteReq, reqInv)
                            st.invitedAt[tpid] = nowMs
                            st.total = st.total + 1
                            if GameServerLog then
                                pcall(GameServerLog, "AutoFogClan", "INVITED", tostring(tpid) .. "|" .. tostring(myAid), tostring(st.total))
                            end
                            break
                        end
                    end
                end
            end
        end

        emitStat("LEADER|" .. tostring(myAid), myAbbr, myName)
        return
    end

    -- ROLE == MEMBER: Auto-accept invite / join target alliance
    if myAid > 0 then
        if st.lastReportedAid ~= myAid then
            st.lastReportedAid = myAid
            if GameServerLog then
                pcall(GameServerLog, "AutoFogClan", "JOINED", tostring(myAid) .. "|" .. myAbbr .. "|" .. myName, tostring(st.total))
            end
        end
        emitStat("MEMBER|" .. tostring(myAid), myAbbr, myName)
        return
    end

    if (not cfg.autoAccept) or (cfg.targetAid <= 0) then
        emitStat("MEMBER|0", "WAIT_LEADER", "")
        return
    end
    if myCityLv < unlockLv then
        emitStat("MEMBER|0", "WAIT_LV", tostring(myCityLv) .. "/" .. tostring(unlockLv))
        return
    end

    if (nowMs - st.lastJoin) >= 12000 and api_module.ApiAsApplyJoinReq then
        st.lastJoin = nowMs
        local reqJ = NetMessageMgr:GetStruct(api_module.ApiAsApplyJoinReq)
        if reqJ then
            reqJ.AllianceId = cfg.targetAid
            pcall(function() reqJ.Invited = true end)
            pcall(function() reqJ.IngoreE5 = false end)
            pcall(function() reqJ.Source = 0 end)
            pcall(NetMessageMgr.SendRequest, NetMessageMgr, api_module.ApiAsApplyJoinReq, reqJ)
            st.total = st.total + 1
            if GameServerLog then
                pcall(GameServerLog, "AutoFogClan", "JOIN_REQ", tostring(cfg.targetAid), tostring(st.total))
            end
        end
    end
    emitStat("MEMBER|0", "JOINING", tostring(cfg.targetAid))
end
""", '@VH_AutoClanTick.lua')
    p_aclan['src'] = vip_src

    # =========================================================================
    # AUTO USE BAG ITEMS (3 CLEAN GROUPS: TAI NGUYEN, BUFF, KHAC -- 0 GEM)
    #   - Group 1 (Tai nguyen): Loose Packs (Food/Wood/Stone/Gold/Gem), Choice
    #     Resource Chests (8001..8004, 8062 / IsCustomResBox), Random Resource
    #     Boxes/Pouches, and Kingdom/Reserve Upgrade Resource Chests.
    #   - Group 2 (Buff): Simple live check per account -- if the checked buff
    #     is ALREADY active on this account -> skip; if NOT active -> use 1 scroll.
    #   - Group 3 (Khac): Treasure Chests, Silver/Gold Tavern Keys, VIP Points,
    #     and 2-Day 2nd Builder Card.
    # =========================================================================
    p_ause = compile_lua_proto(r"""
return function(self, nowMs)
  local okRun, errRun = pcall(function()
    if _G.__rok_pending_role_switch then return end
    if not eng or not eng.GetCachePath or not Utils or not Utils.FileExists then return end
    local cacheDir = eng.GetCachePath()
    if type(cacheDir) ~= "string" or cacheDir == "" then return end
    local lastCh = string.sub(cacheDir, -1)
    if lastCh ~= "/" and lastCh ~= "\\" then cacheDir = cacheDir .. "/" end

    if not Utils:FileExists(cacheDir .. "autouse.on") then
        if self._autoUseBoxSilenced and ItemHandler and ItemHandler.SetOpenItemBoxSilence then
            pcall(ItemHandler.SetOpenItemBoxSilence, ItemHandler, false)
            self._autoUseBoxSilenced = false
        end
        return
    end

    local bagOpen = false
    if UIObjectManager and UIObjectManager.GetUIObject then
        local okBag, bagUi = pcall(UIObjectManager.GetUIObject, UIObjectManager, "ItemBag")
        if okBag and bagUi and bagUi.IsOpen then
            local okOpen, isOpen = pcall(bagUi.IsOpen, bagUi)
            if okOpen and isOpen == true then bagOpen = true end
        end
    end
    if bagOpen and self._autoUseBoxSilenced and ItemHandler and ItemHandler.SetOpenItemBoxSilence then
        pcall(ItemHandler.SetOpenItemBoxSilence, ItemHandler, false)
        self._autoUseBoxSilenced = false
    end

    local tNow = tonumber(nowMs) or (GameTimer and GameTimer.ServerTime and tonumber((GameTimer:ServerTime()))) or (os and os.time and (os.time() * 1000)) or 0
    if self._autoUseLastMs and tNow >= self._autoUseLastMs and (tNow - self._autoUseLastMs) < 3500 then
        return
    end
    self._autoUseLastMs = tNow

    local myCity = CityBuildHandler and CityBuildHandler.GetMyCity and CityBuildHandler:GetMyCity()
    if not myCity then return end
    if not ItemData or not ItemHandler then return end
    if not ItemData.MyItemListInited then
        if NetMessageMgr and api_module and api_module.ApiItemListReq and not NetMessageMgr:HasRequest(api_module.ApiItemListReq) and ItemHandler.GetMyItemList then
            pcall(ItemHandler.GetMyItemList, ItemHandler)
        end
        return
    end
    if type(ItemData.MyItemList) ~= "table" then return end

    -- Read per-type toggles from save/autouse_cfg.txt
    local cfg = {
        CHEST = 0, RES_CHEST = 0, RES_SELECT = -1, RES_BOX = -1,
        KEY_SILVER = 0, KEY_GOLD = 0,
        FOOD = 0, WOOD = 0, STONE = 0, GOLD = 0,
        GEM = 0, B_BUILDER2 = 0, B_VIP = 0,
        B_GATHER = 0, B_PFOOD = 0, B_PWOOD = 0, B_PSTONE = 0, B_PGOLD = 0,
        B_SHIELD = 0, B_ATK = 0, B_DEF = 0, B_CAP = 0, B_ANTISCOUT = 0
    }
    local fCfg = io and io.open and io.open(cacheDir .. "autouse_cfg.txt", "r")
    if fCfg then
        local raw = fCfg:read("*a") or ""
        fCfg:close()
        for k, v in string.gmatch(raw, "([A-Z0-9_]+)%s*=%s*(%d+)") do
            cfg[k] = tonumber(v) or 0
        end
    end
    if cfg.RES_SELECT < 0 then cfg.RES_SELECT = cfg.RES_CHEST end
    if cfg.RES_BOX < 0 then cfg.RES_BOX = cfg.RES_CHEST end

    local anyRes    = (cfg.FOOD == 1 or cfg.WOOD == 1 or cfg.STONE == 1 or cfg.GOLD == 1)
    local anyResBox = (cfg.RES_SELECT == 1 or cfg.RES_BOX == 1 or cfg.RES_CHEST == 1)
    local anyBag    = (cfg.CHEST == 1 or anyResBox or cfg.GEM == 1 or cfg.B_BUILDER2 == 1 or cfg.B_VIP == 1)
    local anyKeys   = (cfg.KEY_SILVER == 1 or cfg.KEY_GOLD == 1)
    local anyBuff   = (cfg.B_GATHER == 1 or cfg.B_PFOOD == 1 or cfg.B_PWOOD == 1 or cfg.B_PSTONE == 1 or cfg.B_PGOLD == 1
                       or cfg.B_SHIELD == 1 or cfg.B_ATK == 1 or cfg.B_DEF == 1 or cfg.B_CAP == 1 or cfg.B_ANTISCOUT == 1)
    if not anyRes and not anyBag and not anyKeys and not anyBuff then return end

    local nowSec = math.floor(tNow / 1000)
    local noopCb = function() end

    local curCityLv = 1
    if CityBuildHandler and CityBuildHandler.GetMyCityLevel then
        local lv1 = tonumber((CityBuildHandler:GetMyCityLevel())) or 0
        if lv1 > curCityLv then curCityLv = lv1 end
    end
    if DungeonHandler and DungeonHandler.GetMyCityLevel then
        local lv2 = tonumber((DungeonHandler:GetMyCityLevel())) or 0
        if lv2 > 0 and lv2 < curCityLv then curCityLv = lv2 end
    end

    local hasUseReqInFlight = (NetMessageMgr and api_module and api_module.ApiUseItemReq and NetMessageMgr:HasRequest(api_module.ApiUseItemReq)) == true

    local function canUseBagItem(it)
        if type(it) ~= "table" then return false end
        local cnt = tonumber(it.itemCount) or 0
        local d = it.data
        if cnt <= 0 or d == nil then return false end
        if (tonumber(d.ItemHide) or 0) >= 1 then return false end
        local reqLv = tonumber(d.uselevel) or 0
        if reqLv > curCityLv then return false end
        if ItemHandler.ItemCanBeUse then
            local okC, canC = pcall(ItemHandler.ItemCanBeUse, ItemHandler, it)
            if not okC or canC ~= true then return false end
        else
            local u = tonumber(d.Use)
            if u == 0 or u == 2 then return false end
        end
        return true
    end

    -- =====================================================================
    -- 1. NHOM BUFF: Direct stateless check on the current account!
    --    - Da dung buff nay roi -> bo qua luon (khong dem gio cau ky).
    --    - Chua dung buff nay -> lay 1 bua trong Balo dung ngay.
    -- =====================================================================
    if anyBuff and not hasUseReqInFlight and ItemHandler.UseItemReq then
        local gatherId24 = tonumber(ItemData.S_ID_GATHER_BUFF_1) or 112
        local gatherId8  = tonumber(ItemData.S_ID_GATHER_BUFF_2) or 122
        local BUFF_META = {
            [gatherId8]  = { cat = "B_GATHER",    ord = 1 },
            [gatherId24] = { cat = "B_GATHER",    ord = 2 },
            [122]        = { cat = "B_GATHER",    ord = 1 },
            [112]        = { cat = "B_GATHER",    ord = 2 },
            [102]        = { cat = "B_PFOOD",     ord = 1 },
            [101]        = { cat = "B_PFOOD",     ord = 2 },
            [104]        = { cat = "B_PWOOD",     ord = 1 },
            [103]        = { cat = "B_PWOOD",     ord = 2 },
            [106]        = { cat = "B_PSTONE",    ord = 1 },
            [105]        = { cat = "B_PSTONE",    ord = 2 },
            [108]        = { cat = "B_PGOLD",     ord = 1 },
            [107]        = { cat = "B_PGOLD",     ord = 2 },
            [49]         = { cat = "B_SHIELD",    ord = 1 },
            [53]         = { cat = "B_SHIELD",    ord = 2 },
            [50]         = { cat = "B_SHIELD",    ord = 3 },
            [51]         = { cat = "B_SHIELD",    ord = 4 },
            [52]         = { cat = "B_SHIELD",    ord = 5 },
            [113]        = { cat = "B_ATK",       ord = 1 },
            [114]        = { cat = "B_ATK",       ord = 2 },
            [134]        = { cat = "B_ATK",       ord = 3 },
            [115]        = { cat = "B_DEF",       ord = 1 },
            [116]        = { cat = "B_DEF",       ord = 2 },
            [135]        = { cat = "B_DEF",       ord = 3 },
            [120]        = { cat = "B_CAP",       ord = 1 },
            [121]        = { cat = "B_CAP",       ord = 2 },
            [117]        = { cat = "B_ANTISCOUT", ord = 1 },
            [118]        = { cat = "B_ANTISCOUT", ord = 2 }
        }
        local CAT_PROBE_ITEM = {
            B_GATHER = gatherId8, B_PFOOD = 102, B_PWOOD = 104, B_PSTONE = 106, B_PGOLD = 108,
            B_SHIELD = 49, B_ATK = 113, B_DEF = 115, B_CAP = 120, B_ANTISCOUT = 117
        }

        local activeCats = {}
        local bMap = nil
        if BuffHandler and BuffHandler.GetBuffMap then
            local okM, rm = pcall(BuffHandler.GetBuffMap, BuffHandler)
            if okM and type(rm) == "table" then bMap = rm end
        end
        if not bMap and BuffData and type(BuffData.BuffMap) == "table" then
            bMap = BuffData.BuffMap
        end
        if type(bMap) == "table" then
            for _, nodeList in pairs(bMap) do
                if type(nodeList) == "table" then
                    for _, nd in ipairs(nodeList) do
                        if type(nd) == "table" and type(nd.Source) == "table" and nd.Source.sourceType == "item" then
                            local sid = tonumber(nd.Source.sourceId) or 0
                            local exp = tonumber(nd.Expire or nd.BuffEndTime or nd.EndTime or 0) or 0
                            if exp > 100000000000 then exp = math.floor(exp / 1000) end
                            local m = BUFF_META[sid]
                            if m and (exp <= 0 or exp > nowSec) then
                                activeCats[m.cat] = true
                            end
                        end
                    end
                end
            end
        end

        if BuffHandler then
            if BuffHandler.IsItemSameBuffOn then
                for catKey, probeId in pairs(CAT_PROBE_ITEM) do
                    if cfg[catKey] == 1 and not activeCats[catKey] then
                        local okS, isOn = pcall(BuffHandler.IsItemSameBuffOn, BuffHandler, probeId)
                        if okS and isOn == true then
                            activeCats[catKey] = true
                        end
                    end
                end
            end
            if cfg.B_SHIELD == 1 and not activeCats.B_SHIELD then
                if BuffHandler.IsItemShieldBuffOn then
                    local ok1, v1 = pcall(BuffHandler.IsItemShieldBuffOn, BuffHandler)
                    if ok1 and v1 == true then activeCats.B_SHIELD = true end
                end
                if not activeCats.B_SHIELD and BuffHandler.IsSystemShieldBuffOn then
                    local ok2, v2 = pcall(BuffHandler.IsSystemShieldBuffOn, BuffHandler)
                    if ok2 and v2 == true then activeCats.B_SHIELD = true end
                end
            end
        end

        if not self._autoUseBuffCd then self._autoUseBuffCd = {} end
        local buffOrder = { "B_GATHER", "B_SHIELD", "B_ANTISCOUT", "B_ATK", "B_DEF", "B_CAP", "B_PFOOD", "B_PWOOD", "B_PSTONE", "B_PGOLD" }
        for _, ck in ipairs(buffOrder) do
            if cfg[ck] == 1 and not activeCats[ck] then
                local lastCd = self._autoUseBuffCd[ck] or 0
                if tNow < lastCd or (tNow - lastCd) >= 8000 then
                    local bestIt = nil
                    local bestOrd = 999
                    for _, it in pairs(ItemData.MyItemList) do
                        if type(it) == "table" and not it.isBox and canUseBagItem(it) then
                            local m = BUFF_META[tonumber(it.itemId) or 0]
                            if m and m.cat == ck and m.ord < bestOrd then
                                bestIt = it
                                bestOrd = m.ord
                            end
                        end
                    end
                    if bestIt and bestIt.itemId then
                        local bid = tonumber(bestIt.itemId)
                        self._autoUseBuffCd[ck] = tNow
                        local okU = pcall(ItemHandler.UseItemReq, ItemHandler, bid, 1)
                        if okU then
                            if GameServerLog then
                                pcall(GameServerLog, "AutoFogUse", "USE_BUFF", ck, tostring(bid))
                            end
                            return
                        end
                    end
                end
            end
        end
    end

    local enumOp = const_pb and const_pb.EnumItemOpType
    local opAddRes = enumOp and enumOp.AddRes
    local opAutoAddRes = enumOp and enumOp.AutoAddRes
    local opVipExp = enumOp and (enumOp.VipExp or enumOp.AddVipExp or enumOp.AddVip)
    local opOpenBox = enumOp and (enumOp.OpenBox or enumOp.OpenGiftBox)
    local opAutoGacha = enumOp and enumOp.AutoUpgradeGacha
    local subTbl = const_pb and const_pb.ItemSubtype
    local subRes = subTbl and subTbl.ResourceType
    local subEquip = subTbl and subTbl.EquipType
    local tFood  = (const_pb and const_pb.Food)  or 1
    local tWood  = (const_pb and const_pb.Wood)  or 2
    local tStone = (const_pb and const_pb.Stone) or 3
    local tGold  = (const_pb and (const_pb.Coin or const_pb.Gold)) or 4
    local tGem   = (const_pb and (const_pb.Denar or const_pb.Gem)) or 5

    local function getCleanItemName(iid, d)
        local nm = ""
        if Utils and Utils.GetText and d ~= nil then
            local key = d.LC_T or d.LC_N or d.Name
            if type(key) == "string" and key ~= "" then
                local okT, txt = pcall(Utils.GetText, Utils, key)
                if okT and type(txt) == "string" and txt ~= "" then
                    nm = txt
                end
            end
        end
        if nm == "" then nm = "Item#" .. tostring(iid) end
        nm = string.gsub(nm, '["\r\n|\\]', " ")
        return nm
    end

    local function isChoiceResChest(iid, d)
        if not iid then return false end
        if ItemHandler.IsCustomResBox then
            local okR, isR = pcall(ItemHandler.IsCustomResBox, ItemHandler, iid)
            if okR and isR == true then return true end
        end
        if ItemData and type(ItemData.SelectRssBox) == "table" then
            for _, sid in pairs(ItemData.SelectRssBox) do
                if tonumber(sid) == tonumber(iid) then return true end
            end
        end
        if d and tonumber(d.OpType) == 2 and tonumber(d.Target) == 3 and subRes ~= nil and d.SubType == subRes then
            return true
        end
        return false
    end

    local skipSpecialIds = {
        [45] = true, [55] = true, [95] = true, [127] = true,
        [161] = true, [162] = true, [163] = true, [181] = true, [235] = true,
        [269] = true, [270] = true, [4070] = true, [4437] = true, [4444] = true,
        [4445] = true, [4492] = true, [8328] = true, [52077] = true, [60003] = true
    }

    local function isNonResourceChoiceOrSpecialBox(iid, d)
        if not iid then return true end
        if isChoiceResChest(iid, d) then return false end
        if skipSpecialIds[iid] then return true end
        if ItemData.S_ID_GIFT_BOX_4551 and iid == ItemData.S_ID_GIFT_BOX_4551 then return true end
        if ItemData.S_ID_HEROFAV_APPLE and iid == ItemData.S_ID_HEROFAV_APPLE then return true end
        if ItemData.KNewbiewS0TransLimitItemId and iid == ItemData.KNewbiewS0TransLimitItemId then return true end
        if ItemData.KNewbiewS0TransLimitItem2Id and iid == ItemData.KNewbiewS0TransLimitItem2Id then return true end
        local checks = {
            ItemHandler.IsCustomBox,
            ItemHandler.IsCustomSpecialBox,
            ItemHandler.IsNewCustomSkinBox,
            ItemHandler.IsNewCustomDecorateBox,
            ItemHandler.IsWishBoxItem,
            ItemHandler.IsTimedSelectBox,
            ItemHandler.IsWarBookBox,
            ItemHandler.IsIapBox,
            ItemHandler.IsNoRandomTrans,
            ItemHandler.IsSkinItem
        }
        for i = 1, #checks do
            local fn = checks[i]
            if fn then
                local okC, isC = pcall(fn, ItemHandler, iid)
                if okC and isC == true then return true end
            end
        end
        return false
    end

    -- 2A. AUTO OPEN 2ND BUILDER QUEUE IMMEDIATELY (2-Day Builder Recruitment card in bag, 0 GEM!)
    if cfg.B_BUILDER2 == 1 and CityBuildHandler and NetMessageMgr and api_module and api_module.ApiBuilderBuyReq then
        local q2Active = false
        local q2Id = 2
        if CityBuildHandler.UnlockTwoQueuePermanently then
            local okP, isPerm = pcall(CityBuildHandler.UnlockTwoQueuePermanently, CityBuildHandler)
            if okP and isPerm == true then q2Active = true end
        end
        if not q2Active and CityBuildHandler.GetBuildQueueByIndex then
            local okQ2, q2 = pcall(CityBuildHandler.GetBuildQueueByIndex, CityBuildHandler, 2)
            if okQ2 and type(q2) == "table" then
                if q2.id ~= nil then q2Id = q2.id end
                local exp = tonumber(q2.endTime or q2.EndTime or 0) or 0
                if exp > 1000000000000 then exp = math.floor(exp / 1000) end
                if exp == -1 or exp > (nowSec + 300) then
                    q2Active = true
                end
            end
        end
        if not q2Active and not NetMessageMgr:HasRequest(api_module.ApiBuilderBuyReq) then
            local lastB2 = self._autoUseB2Ms or 0
            if tNow < lastB2 or (tNow - lastB2) >= 20000 then
                local bItem = nil
                local opBuilder = enumOp and enumOp.Builder
                if opBuilder and ItemHandler.GetMyItemsByOpType then
                    local okBI, bList = pcall(ItemHandler.GetMyItemsByOpType, ItemHandler, opBuilder)
                    if okBI and type(bList) == "table" then
                        for _, it in pairs(bList) do
                            if it and (tonumber(it.itemCount) or 0) > 0 then
                                bItem = it
                                break
                            end
                        end
                    end
                end
                if not bItem and opBuilder then
                    for _, it in pairs(ItemData.MyItemList) do
                        if it and not it.isBox and (tonumber(it.itemCount) or 0) > 0 and it.data and it.data.OpType == opBuilder then
                            bItem = it
                            break
                        end
                    end
                end
                if bItem and bItem.itemId then
                    self._autoUseB2Ms = tNow
                    local sentB2 = false
                    if CityBuildHandler.ReqBuyQueue then
                        local okR = pcall(CityBuildHandler.ReqBuyQueue, CityBuildHandler, q2Id, bItem.itemId, 1)
                        sentB2 = (okR == true)
                    end
                    if not sentB2 then
                        local req = NetMessageMgr:GetStruct(api_module.ApiBuilderBuyReq)
                        if req then
                            req.BuilderId = tostring(q2Id)
                            if req.Item then
                                req.Item.Id = bItem.itemId
                                req.Item.Cnt = 1
                            end
                            req.BuilderCnt = 0
                            local okSend = pcall(NetMessageMgr.SendRequest, NetMessageMgr, api_module.ApiBuilderBuyReq, req)
                            sentB2 = (okSend == true)
                        end
                    end
                    if sentB2 and GameServerLog then
                        pcall(GameServerLog, "AutoFogUse", "USE_BUILDER2", "QUEUE" .. tostring(q2Id), tostring(bItem.itemId))
                    end
                    return
                end
            end
        end
    end

    -- 2B. AUTO USE SILVER & GOLDEN KEYS IN TAVERN (0 GEM, STRICTLY TavernDrawReq.Free / Item!)
    if anyKeys and TavernHandler and CityBuildHandler and const_pb and message_pb and message_pb.TavernDrawReq then
        local okTv, tvObj = pcall(CityBuildHandler.GetBuildingObjMaxLv, CityBuildHandler, const_pb.Tavern)
        if okTv and tvObj ~= nil then
            local okInit, isInit = pcall(TavernHandler.IsInit, TavernHandler)
            if not (okInit and isInit == true) then
                local lastTvSync = self._autoUseTavSyncMs or 0
                if tNow < lastTvSync or (tNow - lastTvSync) >= 15000 then
                    self._autoUseTavSyncMs = tNow
                    if TavernHandler.RequestInfo then pcall(TavernHandler.RequestInfo, TavernHandler) end
                end
            elseif TavernHandler.Draw and not (NetMessageMgr and api_module and api_module.ApiTavernDrawReq and NetMessageMgr:HasRequest(api_module.ApiTavernDrawReq)) then
                local tvBusy = false
                if UIObjectManager and UIObjectManager.GetUIObject then
                    local okTu, tvUi = pcall(UIObjectManager.GetUIObject, UIObjectManager, "TavernPage")
                    if okTu and tvUi and tvUi.IsOpen then
                        local okTo, isTo = pcall(tvUi.IsOpen, tvUi)
                        if okTo and isTo == true and tvUi.AnimationPlaying then tvBusy = true end
                    end
                end
                if not tvBusy then
                    if not self._autoUseKeyCd then self._autoUseKeyCd = {} end
                    local itemDrawEnum = message_pb.TavernDrawReq.Item
                    local freeDrawEnum = message_pb.TavernDrawReq.Free
                    local maxMul = (TavernData and tonumber(TavernData.MaxMulit)) or 100
                    if maxMul < 1 then maxMul = 1 end
                    if maxMul > 50 then maxMul = 50 end

                    if cfg.KEY_SILVER == 1 and const_pb.NormalPool then
                        local lastS = self._autoUseKeyCd.SILVER or 0
                        if tNow < lastS or (tNow - lastS) >= 8000 then
                            if freeDrawEnum and TavernHandler.IsNormalFree then
                                local okNF, isNF = pcall(TavernHandler.IsNormalFree, TavernHandler)
                                if okNF and isNF == true then
                                    self._autoUseKeyCd.SILVER = tNow
                                    local okDF = pcall(TavernHandler.Draw, TavernHandler, const_pb.NormalPool, freeDrawEnum, 1, noopCb)
                                    if okDF and GameServerLog then
                                        pcall(GameServerLog, "AutoFogUse", "USE_KEY_SILVER", "FreeSilver", "1")
                                    end
                                    return
                                end
                            end
                            if itemDrawEnum then
                                local stN = nil
                                if TavernHandler.GetNormalState then
                                    local okSt, rSt = pcall(TavernHandler.GetNormalState, TavernHandler)
                                    if okSt and type(rSt) == "table" then stN = rSt end
                                end
                                local silverId = (stN and tonumber(stN.ItemId)) or tonumber(ItemData.S_ID_KEY_SILVER) or 47
                                local ownedS = (ItemHandler.GetMyItemNum and tonumber((ItemHandler:GetMyItemNum(silverId)))) or 0
                                if stN and (tonumber(stN.DailyMaxTimes) or 0) > 0 then
                                    ownedS = math.min(ownedS, tonumber(stN.DailyLeftTimes) or 0)
                                end
                                if ownedS >= 1 then
                                    local drawS = math.min(ownedS, maxMul)
                                    self._autoUseKeyCd.SILVER = tNow
                                    local okDS = pcall(TavernHandler.Draw, TavernHandler, const_pb.NormalPool, itemDrawEnum, drawS, noopCb)
                                    if okDS and GameServerLog then
                                        pcall(GameServerLog, "AutoFogUse", "USE_KEY_SILVER", "SilverKey", tostring(drawS))
                                    end
                                    return
                                end
                            end
                        end
                    end

                    if cfg.KEY_GOLD == 1 and const_pb.SeniorPool then
                        local lastG = self._autoUseKeyCd.GOLD or 0
                        if tNow < lastG or (tNow - lastG) >= 8000 then
                            if freeDrawEnum and TavernHandler.IsRareFree then
                                local okRF, isRF = pcall(TavernHandler.IsRareFree, TavernHandler)
                                if okRF and isRF == true then
                                    self._autoUseKeyCd.GOLD = tNow
                                    local okDF = pcall(TavernHandler.Draw, TavernHandler, const_pb.SeniorPool, freeDrawEnum, 1, noopCb)
                                    if okDF and GameServerLog then
                                        pcall(GameServerLog, "AutoFogUse", "USE_KEY_GOLD", "FreeGold", "1")
                                    end
                                    return
                                end
                            end
                            if itemDrawEnum then
                                local stR = nil
                                if TavernHandler.GetRareState then
                                    local okSt, rSt = pcall(TavernHandler.GetRareState, TavernHandler)
                                    if okSt and type(rSt) == "table" then stR = rSt end
                                end
                                local goldId = (stR and tonumber(stR.ItemId)) or tonumber(ItemData.S_ID_KEY_GOLD) or 48
                                local ownedG = (ItemHandler.GetMyItemNum and tonumber((ItemHandler:GetMyItemNum(goldId)))) or 0
                                if stR and (tonumber(stR.DailyMaxTimes) or 0) > 0 then
                                    ownedG = math.min(ownedG, tonumber(stR.DailyLeftTimes) or 0)
                                end
                                if ownedG >= 1 then
                                    local drawG = math.min(ownedG, maxMul)
                                    self._autoUseKeyCd.GOLD = tNow
                                    local okDG = pcall(TavernHandler.Draw, TavernHandler, const_pb.SeniorPool, itemDrawEnum, drawG, noopCb)
                                    if okDG and GameServerLog then
                                        pcall(GameServerLog, "AutoFogUse", "USE_KEY_GOLD", "GoldKey", tostring(drawG))
                                    end
                                    return
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    if not self._autoUseChestCd then self._autoUseChestCd = {} end

    -- 2C-1. AUTO OPEN CHOICE RESOURCE CHESTS (Ruong Tu Chon Tai Nguyen Lv1..4: 8001..8004, 8062 & all IsCustomResBox!)
    if cfg.RES_SELECT == 1 and ItemHandler.ExchangeCustomBox and GameDatas and type(GameDatas.rewards_select_Rewards) == "table" then
        local selectBusy = (NetMessageMgr and api_module and api_module.ApiSelectBoxOpenReq and NetMessageMgr:HasRequest(api_module.ApiSelectBoxOpenReq)) == true
        if not selectBusy then
            local function pickBestChoiceSubItemId(boxIid)
                local opts = {}
                for _, row in pairs(GameDatas.rewards_select_Rewards) do
                    if type(row) == "table" and tonumber(row.ID) == tonumber(boxIid) and row.SubType then
                        local okSub, subCfg = pcall(ItemHandler.GetItemData, ItemHandler, row.SubType)
                        if okSub and type(subCfg) == "table" and subCfg.Target then
                            local rt = subCfg.Target
                            local unlocked = (rt == tFood) or (rt == tWood) or (rt == tStone and curCityLv >= 4) or (rt == tGold and curCityLv >= 10)
                            if unlocked then
                                local prefOn = (rt == tFood and cfg.FOOD == 1)
                                    or (rt == tWood and cfg.WOOD == 1)
                                    or (rt == tStone and cfg.STONE == 1)
                                    or (rt == tGold and cfg.GOLD == 1)
                                opts[#opts + 1] = { subId = row.SubType, resType = rt, pref = prefOn }
                            end
                        end
                    end
                end
                if #opts == 0 then return nil end
                local hasPref = false
                for i = 1, #opts do if opts[i].pref then hasPref = true; break end end
                local bestSubId = nil
                local bestScore = nil
                for i = 1, #opts do
                    local o = opts[i]
                    if (not hasPref) or o.pref then
                        local curBal = (CityBuildRssHandler and CityBuildRssHandler.GetUserRss and tonumber((CityBuildRssHandler:GetUserRss(o.resType)))) or 0
                        local weight = 1.0
                        if o.resType == tStone then weight = 1.33
                        elseif o.resType == tGold then weight = 2.0 end
                        local score = curBal * weight
                        if bestScore == nil or score < bestScore then
                            bestScore = score
                            bestSubId = o.subId
                        end
                    end
                end
                return bestSubId
            end

            for _, it in pairs(ItemData.MyItemList) do
                if type(it) == "table" and (tonumber(it.itemCount) or 0) > 0 and it.data and isChoiceResChest(it.itemId, it.data) then
                    local iid = it.itemId
                    local d = it.data
                    local reqLv = tonumber(d.uselevel) or 0
                    local lastC = self._autoUseChestCd[iid] or 0
                    if reqLv <= curCityLv and (tNow < lastC or (tNow - lastC) >= 6000) then
                        local chosenSubId = pickBestChoiceSubItemId(iid)
                        if chosenSubId ~= nil then
                            self._autoUseChestCd[iid] = tNow
                            local cnt = tonumber(it.itemCount) or 1
                            local maxOnce = tonumber(d.MaxUseLimit) or 0
                            if maxOnce <= 0 or maxOnce > 100 then maxOnce = 100 end
                            local openCnt = math.min(cnt, maxOnce)
                            if not bagOpen and ItemHandler.SetOpenItemBoxSilence then
                                pcall(ItemHandler.SetOpenItemBoxSilence, ItemHandler, true)
                                self._autoUseBoxSilenced = true
                            end
                            local itemName = getCleanItemName(iid, d)
                            local lootEnum = (const_pb and const_pb.LootItem) or 2
                            local okEx = pcall(ItemHandler.ExchangeCustomBox, ItemHandler, iid, openCnt, lootEnum, chosenSubId, true, noopCb)
                            if okEx and GameServerLog then
                                pcall(GameServerLog, "AutoFogUse", "OPEN_RES_SELECT", itemName, tostring(openCnt))
                            end
                            return
                        end
                    end
                end
            end
        end
    end

    -- 2C-2. AUTO CLAIM ACCUMULATED UPGRADE / RESERVE BOXES IN GachaBoxHandler (0 GEM)
    if cfg.RES_CHEST == 1 and GachaBoxHandler and GachaBoxHandler.ClaimBox and GachaBoxHandler.HasBoxInfo then
        local gachaBusy = (NetMessageMgr and api_module and api_module.ApiUpgradeBoxClaimReq and NetMessageMgr:HasRequest(api_module.ApiUpgradeBoxClaimReq)) == true
        if not gachaBusy then
            local lastGb = self._autoUseGachaMs or 0
            if tNow < lastGb or (tNow - lastGb) >= 15000 then
                local okHb, hasInfo = pcall(GachaBoxHandler.HasBoxInfo, GachaBoxHandler)
                if okHb and hasInfo == true and GachaBoxHandler.GetBoxInfo then
                    local okBi, bInfo = pcall(GachaBoxHandler.GetBoxInfo, GachaBoxHandler)
                    local boxCnt = (okBi and type(bInfo) == "table" and tonumber(bInfo.Count or bInfo.boxCount or bInfo.TotalCount or 0)) or 0
                    if boxCnt > 0 then
                        self._autoUseGachaMs = tNow
                        local okCl = pcall(GachaBoxHandler.ClaimBox, GachaBoxHandler, true, noopCb)
                        if okCl and GameServerLog then
                            pcall(GameServerLog, "AutoFogUse", "OPEN_RES_CHEST", "UpgradeReserveBox", tostring(boxCnt))
                        end
                        return
                    end
                end
            end
        end
    end

    if hasUseReqInFlight or not ItemHandler.UseItemReq then return end

    -- 2C-3. AUTO OPEN ALL RANDOM RESOURCE BOXES / POUCHES, RESERVE RESOURCE CHESTS & TREASURE CHESTS (0 GEM, SILENT!)
    if (cfg.CHEST == 1 or cfg.RES_BOX == 1 or cfg.RES_CHEST == 1) and (opOpenBox or opAutoGacha or opAutoAddRes) then
        for _, it in pairs(ItemData.MyItemList) do
            if canUseBagItem(it) then
                local iid = it.itemId
                local d = it.data
                local isGachaChest = (opAutoGacha and d.OpType == opAutoGacha)
                    or (GachaBoxHandler and GachaBoxHandler.IsChestItemId and select(2, pcall(GachaBoxHandler.IsChestItemId, GachaBoxHandler, iid)) == true)
                local isAutoAdd = (opAutoAddRes and d.OpType == opAutoAddRes)
                local isChestOp = (it.isBox == true) or (opOpenBox and d.OpType == opOpenBox) or isGachaChest or isAutoAdd
                if iid and d and isChestOp and not isChoiceResChest(iid, d) and not isNonResourceChoiceOrSpecialBox(iid, d) then
                    local picStr = tostring(d.PIC or d.Icon or "")
                    local isReserveIcon = (string.find(picStr, "item_70") ~= nil)
                        or (string.find(picStr, "item_71") ~= nil)
                        or (string.find(picStr, "item_72") ~= nil)
                        or (string.find(picStr, "item_73") ~= nil)
                        or (string.find(picStr, "item_155") ~= nil)
                    local isResSub = (subRes ~= nil and d.SubType == subRes)
                    local isEquipMatChest = (subEquip ~= nil and d.SubType == subEquip)
                    local allowChest = false
                    local logTag = "OPEN_CHEST"

                    if isGachaChest or isAutoAdd or (isResSub and isReserveIcon) or ((not isResSub) and isReserveIcon) then
                        if cfg.RES_CHEST == 1 then
                            allowChest = true
                            logTag = "OPEN_RES_CHEST"
                        end
                    elseif isResSub then
                        if cfg.RES_BOX == 1 or cfg.RES_CHEST == 1 then
                            allowChest = true
                            logTag = (cfg.RES_BOX == 1) and "OPEN_RES_BOX" or "OPEN_RES_CHEST"
                        end
                    elseif isEquipMatChest then
                        if cfg.CHEST == 1 then
                            allowChest = true
                            logTag = "OPEN_CHEST"
                        end
                    else
                        if cfg.CHEST == 1 then
                            allowChest = true
                            logTag = "OPEN_CHEST"
                        end
                    end

                    local lastC = self._autoUseChestCd[iid] or 0
                    if allowChest and (tNow < lastC or (tNow - lastC) >= 6000) then
                        self._autoUseChestCd[iid] = tNow
                        local cnt = tonumber(it.itemCount) or 1
                        local maxOnce = tonumber(d.MaxUseLimit) or 0
                        if maxOnce <= 0 or maxOnce > 100 then maxOnce = 100 end
                        local useN = math.min(cnt, maxOnce)
                        if not bagOpen and ItemHandler.SetOpenItemBoxSilence then
                            pcall(ItemHandler.SetOpenItemBoxSilence, ItemHandler, true)
                            self._autoUseBoxSilenced = true
                        end
                        local itemName = getCleanItemName(iid, d)
                        local okU = pcall(ItemHandler.UseItemReq, ItemHandler, iid, useN, noopCb, false, it)
                        if okU and GameServerLog then
                            pcall(GameServerLog, "AutoFogUse", logTag, itemName, tostring(useN))
                        end
                        return
                    end
                end
            end
        end
    end

    -- 2D. AUTO USE VIP POINTS IN BAG (0 GEM)
    if cfg.B_VIP == 1 then
        for _, it in pairs(ItemData.MyItemList) do
            if it and not it.isBox and canUseBagItem(it) and opVipExp and it.data.OpType == opVipExp then
                local cnt = tonumber(it.itemCount) or 1
                local okU = pcall(ItemHandler.UseItemReq, ItemHandler, it.itemId, cnt, noopCb, false, it)
                if okU and GameServerLog then
                    pcall(GameServerLog, "AutoFogUse", "USE_VIP", "VIP_PTS", tostring(cnt))
                end
                return
            end
        end
    end

    -- 2E. AUTO USE GEM (RUBY) PACKS IN BAG (0 GEM SPENT)
    if cfg.GEM == 1 and opAddRes then
        for _, it in pairs(ItemData.MyItemList) do
            if it and not it.isBox and canUseBagItem(it) then
                local cnt = tonumber(it.itemCount) or 0
                local d = it.data
                if (d.OpType == opAddRes or (opAutoAddRes and d.OpType == opAutoAddRes)) and d.Target == tGem then
                    local okU = pcall(ItemHandler.UseItemReq, ItemHandler, it.itemId, cnt)
                    if okU and GameServerLog then
                        pcall(GameServerLog, "AutoFogUse", "USE_GEM", "Ruby", tostring(cnt))
                    end
                    return
                end
            end
        end
    end

    -- 2F. AUTO USE RESOURCE PACKS IN BAG (0 GEM)
    if anyRes and opAddRes then
        local resBatch = {}
        local totalPacks = 0
        local typeFlags = {}
        for _, it in pairs(ItemData.MyItemList) do
            if #resBatch >= 12 then break end
            if it and not it.isBox and canUseBagItem(it) then
                local cnt = tonumber(it.itemCount) or 0
                local d = it.data
                if d.OpType == opAddRes then
                    local tgt = d.Target
                    local allow = false
                    local tag = ""
                    if tgt == tFood and cfg.FOOD == 1 then allow = true; tag = "Food"
                    elseif tgt == tWood and cfg.WOOD == 1 then allow = true; tag = "Wood"
                    elseif tgt == tStone and cfg.STONE == 1 then allow = true; tag = "Stone"
                    elseif tgt == tGold and cfg.GOLD == 1 then allow = true; tag = "Gold"
                    end
                    if allow then
                        resBatch[#resBatch + 1] = { item = it, num = cnt }
                        totalPacks = totalPacks + cnt
                        typeFlags[tag] = true
                    end
                end
            end
        end
        if #resBatch > 0 then
            local usedOk = false
            if ItemHandler.OneKeyUseResItems then
                local okCall = pcall(ItemHandler.OneKeyUseResItems, ItemHandler, resBatch, noopCb, noopCb)
                usedOk = okCall
            else
                local first = resBatch[1]
                local okCall = pcall(ItemHandler.UseItemReq, ItemHandler, first.item.itemId, first.num)
                usedOk = okCall
            end
            if usedOk and GameServerLog then
                local tags = {}
                for tk, _ in pairs(typeFlags) do tags[#tags + 1] = tk end
                table.sort(tags)
                pcall(GameServerLog, "AutoFogUse", "USE_RES", table.concat(tags, "+"), tostring(totalPacks))
            end
            return
        end
    end
  end)
  if not okRun and GameServerLog then
      local tE = (os and os.time and os.time()) or 0
      if not self._autoUseErrTs or (tE - self._autoUseErrTs) >= 20 then
          self._autoUseErrTs = tE
          pcall(GameServerLog, "AutoFogUseErr", string.sub(tostring(errRun), 1, 220), "", "")
      end
  end
end
""", '@VH_AutoUseItemTick.lua')
    p_ause['src'] = vip_src

    p_abarb_rw = compile_lua_proto(r"""
return function(self, curTime)
    if not self or not GameLoadingMgr or not GameLoadingMgr.isLogicLoadingPhaseEnd then
        return
    end
    if TutorialMgr and TutorialMgr.IsInFTE and TutorialMgr:IsInFTE() then
        return
    end
    local nowMs = tonumber(curTime) or 0
    if nowMs <= 0 and GameTimer and GameTimer.ServerTime then
        nowMs = tonumber((GameTimer:ServerTime())) or 0
    end
    if nowMs <= 0 then return end

    local prevMs = tonumber(self._abRwTickMs) or 0
    if prevMs > 0 and nowMs >= prevMs and (nowMs - prevMs) < 4200 then
        return
    end
    self._abRwTickMs = nowMs

    local cacheDir = (eng and eng.GetCachePath and eng.GetCachePath()) or nil
    if not cacheDir or not Utils or not Utils.FileExists or not Utils:FileExists(cacheDir .. "autobarb.on") then
        return
    end

    local claimRw = 1
    if RssSearchHandler and type(RssSearchHandler._barbCfg) == "table" and RssSearchHandler._barbCfg.CLAIM_REWARD ~= nil then
        claimRw = tonumber(RssSearchHandler._barbCfg.CLAIM_REWARD) or 1
    end
    if claimRw == 0 then
        return
    end

    if not self._abRwCd then self._abRwCd = {} end
    if not self._abRwSt then
        self._abRwSt = { total = 0, c1 = 0, c2 = 0, c3 = 0, c4 = 0, c5 = 0, c6 = 0, lastDesc = "" }
    end
    local cdMap = self._abRwCd
    local st    = self._abRwSt

    local function recBarbReward(cat, desc, countAdd)
        local nAdd = math.max(1, tonumber(countAdd) or 1)
        local tot = nAdd
        if RssSearchHandler then
            tot = (tonumber(RssSearchHandler._barbRewardCount) or 0) + nAdd
            RssSearchHandler._barbRewardCount = tot
        end
        if GameServerLog then
            GameServerLog("AutoFogBarbReward", tostring(cat), tostring(desc), tostring(tot))
        end
    end

    -- 1. Barbarian First-Kill Quests + Normal/Side/Chapter/Strategic Quests & Daily Quests (0 Gems)
    local prevTotal = tonumber(st.total) or 0
    if QuestHandler and QuestData and message_pb and message_pb.Quest and QuestHandler.isInit then
        local achVal = message_pb.Quest.Achieved
        local qReqId = api_module and api_module.ApiQuestGetRewardReq
        if achVal and qReqId and NetMessageMgr and not NetMessageMgr:HasRequest(qReqId) then
            -- Check NormalQuests (includes Barbarian First-Kill Quests & Side PVE Quests!)
            if type(QuestData.NormalQuests) == "table" then
                for _, nq in pairs(QuestData.NormalQuests) do
                    if type(nq) == "table" and nq.Id and nq.Stat == achVal then
                        local ck = "ab_nq_" .. tostring(nq.Id)
                        if not cdMap[ck] or cdMap[ck] < nowMs then
                            local req = NetMessageMgr:GetStruct(qReqId)
                            if req then
                                cdMap[ck] = nowMs + 12000
                                req.Id = nq.Id
                                NetMessageMgr:SendRequest(qReqId, req, function() end)
                                if QuestHandler.SubmitQuest then
                                    pcall(QuestHandler.SubmitQuest, QuestHandler, nq.Id, QuestData.NormalQuests)
                                end
                                local isFk = (type(QuestHandler.FirstKillQuests) == "table" and QuestHandler.FirstKillQuests[nq.Id] ~= nil)
                                recBarbReward(isFk and "FIRST_KILL" or "BARB_QUEST", (isFk and "FirstKill#" or "SideQuest#") .. tostring(nq.Id), 1)
                                return
                            end
                        end
                    end
                end
            end
        end
    end

    if self.AutoGiftClaimDaily then
        local dClaimed = self:AutoGiftClaimDaily(nowMs, st, cdMap, 1)
        if (tonumber(dClaimed) or 0) > 0 then
            recBarbReward("DAILY_QUEST", tostring(st.lastDesc or "DailyQuest"), 1)
            return
        end
    end
    if self.AutoGiftClaimQuests then
        local qClaimed = self:AutoGiftClaimQuests(nowMs, st, cdMap, 1, true, true)
        if (tonumber(qClaimed) or 0) > 0 or (tonumber(st.total) or 0) > prevTotal then
            recBarbReward("MAIN_QUEST", tostring(st.lastDesc or "MainQuest"), 1)
            return
        end
    end

    -- 2. Claim Barbarian / Battle Report & System Loot Mail Attachments (0 Gems, skip interactive)
    local MailData    = rawget(_G, "MailData")
    local MailHandler = rawget(_G, "MailHandler")
    if MailData and MailData.is_init and MailData.Box and MailHandler and MailHandler.SetLoot and NetMessageMgr and api_module and api_module.ApiMailGetAllAttachmentReq then
        local lastMailMs = tonumber(cdMap["ab_mail_loot"]) or 0
        if (lastMailMs <= 0 or nowMs < lastMailMs or (nowMs - lastMailMs) >= 8000) and not NetMessageMgr:HasRequest(api_module.ApiMailGetAllAttachmentReq) then
            local boxes = { MailData.Box.Report, MailData.Box.SystemBox }
            for _, boxId in ipairs(boxes) do
                if boxId then
                    local mails = MailData:GetMails(boxId)
                    if type(mails) == "table" then
                        local batch = {}
                        for _, m in ipairs(mails) do
                            local atts = type(m) == "table" and m.attachments or nil
                            local a1 = type(atts) == "table" and atts[1] or nil
                            if a1 and a1.loot and a1.status == 0 then
                                local isInter = MailHandler.IsAttachmentInteractiveFbDouble and MailHandler:IsAttachmentInteractiveFbDouble(m)
                                if not isInter then
                                    batch[#batch + 1] = m
                                    if #batch >= 50 then break end
                                end
                            end
                        end
                        if #batch > 0 then
                            cdMap["ab_mail_loot"] = nowMs
                            MailHandler:SetLoot(boxId, batch)
                            recBarbReward("BARB_MAIL", "MailLootx" .. tostring(#batch), #batch)
                            return
                        end
                    end
                end
            end
        end
    end

    -- 3. Claim Kingdom Radar Monster / MiniTask Rewards & Radar Level-Up Chests (0 Gems)
    if RadarTaskHandler and RadarTaskData and EventData and EventData.TaskState and NetMessageMgr and api_module then
        local okUnl = (not RadarTaskHandler.IsRadarUnlocked) or (RadarTaskHandler:IsRadarUnlocked() == true)
        if okUnl then
            local mList = RadarTaskData.MiniTaskInfo
            if (type(mList) ~= "table" or #mList == 0) and RadarTaskHandler.ReqRadarTaskInfo then
                local lastSync = tonumber(cdMap["ab_radar_sync"]) or 0
                if lastSync <= 0 or nowMs < lastSync or (nowMs - lastSync) >= 60000 then
                    cdMap["ab_radar_sync"] = nowMs
                    pcall(RadarTaskHandler.ReqRadarTaskInfo, RadarTaskHandler)
                end
            elseif type(mList) == "table" and RadarTaskHandler.RequestMiniTaskGetTaskReward then
                local finSt = EventData.TaskState.Finished
                for i = 1, #mList do
                    local tk = mList[i]
                    if type(tk) == "table" and tk.TaskID and tk.TaskStatus == finSt then
                        local ck = "ab_radar_tk_" .. tostring(tk.TaskID)
                        if not cdMap[ck] or cdMap[ck] < nowMs then
                            cdMap[ck] = nowMs + 15000
                            pcall(RadarTaskHandler.RequestMiniTaskGetTaskReward, RadarTaskHandler, tk.TaskType or 0, tk.TaskID, tk.GroupID or 0)
                            recBarbReward("RADAR_TASK", "RadarTask#" .. tostring(tk.TaskID), 1)
                            return
                        end
                    end
                end
            end
            if RadarTaskHandler.GetRadarLevelInfo and RadarTaskHandler.RequestMiniTaskLevelReward and api_module.ApiMiniTaskGetLevelRewardReq then
                local rLv, curCnt, maxCnt = RadarTaskHandler:GetRadarLevelInfo()
                local isMax = RadarTaskHandler.IsMaxLevel and (RadarTaskHandler:IsMaxLevel() == true)
                if (not isMax) and (tonumber(maxCnt) or 0) > 0 and (tonumber(curCnt) or 0) >= (tonumber(maxCnt) or 1) then
                    local ck = "ab_radar_lv_" .. tostring(rLv or 1)
                    if (not cdMap[ck] or cdMap[ck] < nowMs) and not NetMessageMgr:HasRequest(api_module.ApiMiniTaskGetLevelRewardReq) then
                        cdMap[ck] = nowMs + 20000
                        pcall(RadarTaskHandler.RequestMiniTaskLevelReward, RadarTaskHandler)
                        recBarbReward("RADAR_LEVEL", "RadarLv#" .. tostring(rLv or 1), 1)
                        return
                    end
                end
            end
        end
    end
end
""", '@VH_AutoBarbRewardTick.lua')
    p_abarb_rw['src'] = vip_src

    vip_idx_sc   = len(vip_top['protos']); vip_top['protos'].append(p_safe_call)
    vip_idx_agr  = len(vip_top['protos']); vip_top['protos'].append(p_agr)
    vip_idx_agq  = len(vip_top['protos']); vip_top['protos'].append(p_agq)
    vip_idx_agd  = len(vip_top['protos']); vip_top['protos'].append(p_agd)
    vip_idx_agvm = len(vip_top['protos']); vip_top['protos'].append(p_agvm)
    vip_idx_ageb = len(vip_top['protos']); vip_top['protos'].append(p_ageb)
    vip_idx_ago  = len(vip_top['protos']); vip_top['protos'].append(p_ago)
    vip_idx_agt  = len(vip_top['protos']); vip_top['protos'].append(p_agt)
    vip_idx_dmp  = len(vip_top['protos']); vip_top['protos'].append(p_dump_roles)
    vip_idx_rhc  = len(vip_top['protos']); vip_top['protos'].append(p_rh_comb)
    vip_idx_rhl1 = len(vip_top['protos']); vip_top['protos'].append(p_rh_login1)
    vip_idx_rhl2 = len(vip_top['protos']); vip_top['protos'].append(p_rh_login2)
    vip_idx_acs  = len(vip_top['protos']); vip_top['protos'].append(p_acs)
    vip_idx_aal  = len(vip_top['protos']); vip_top['protos'].append(p_aal)
    vip_idx_cqm  = len(vip_top['protos']); vip_top['protos'].append(p_cqm)
    vip_idx_aev  = len(vip_top['protos']); vip_top['protos'].append(p_aev)
    vip_idx_acln = len(vip_top['protos']); vip_top['protos'].append(p_aclan)
    vip_idx_ause = len(vip_top['protos']); vip_top['protos'].append(p_ause)
    vip_idx_abrw = len(vip_top['protos']); vip_top['protos'].append(p_abarb_rw)

    k_vip_self = add_const(vip_top, 'VipHandler')
    k_vip_sc   = add_const(vip_top, 'SafeCall')
    k_vip_agr  = add_const(vip_top, 'AutoGiftRecord')
    k_vip_agq  = add_const(vip_top, 'AutoGiftClaimQuests')
    k_vip_agd  = add_const(vip_top, 'AutoGiftClaimDaily')
    k_vip_agvm = add_const(vip_top, 'AutoGiftClaimVipAndMail')
    k_vip_ageb = add_const(vip_top, 'AutoGiftClaimEventsAndBP')
    k_vip_ago  = add_const(vip_top, 'AutoGiftClaimOthers')
    k_vip_agt  = add_const(vip_top, 'AutoGiftTick')
    k_vip_dmp  = add_const(vip_top, 'DumpAccountRoles')
    k_vip_rhc  = add_const(vip_top, 'HookCombainRoles')
    k_vip_rhl1 = add_const(vip_top, 'HookLoginPlayerUrl1')
    k_vip_rhl2 = add_const(vip_top, 'HookLoginPlayerReq')
    k_vip_acs  = add_const(vip_top, 'AutoCharSwitchTick')
    k_vip_aal  = add_const(vip_top, 'AutoAllianceTick')
    k_vip_cqm  = add_const(vip_top, 'CoordAndMarketSnapTick')
    k_vip_aev  = add_const(vip_top, 'AutoEventTick')
    k_vip_acln = add_const(vip_top, 'AutoClanTick')
    k_vip_ause = add_const(vip_top, 'AutoUseItemTick')
    k_vip_abrw = add_const(vip_top, 'AutoBarbRewardTick')

    vip_base_code  = vip_top['code'][:-1]
    vip_base_lines = vip_top['lines'][:-1]
    vip_last_ln    = vip_top['lines'][-1]
    vip_tail = [
        ABx('GETGLOBAL', 6, k_vip_self),
        ABx('LOADK',     7, k_vip_sc),
        ABx('CLOSURE',   8, vip_idx_sc),
        ABC('SETTABLE',  6, 7, 8),
        ABx('LOADK',     7, k_vip_agr),
        ABx('CLOSURE',   8, vip_idx_agr),
        ABC('SETTABLE',  6, 7, 8),
        ABx('LOADK',     7, k_vip_agq),
        ABx('CLOSURE',   8, vip_idx_agq),
        ABC('SETTABLE',  6, 7, 8),
        ABx('LOADK',     7, k_vip_agd),
        ABx('CLOSURE',   8, vip_idx_agd),
        ABC('SETTABLE',  6, 7, 8),
        ABx('LOADK',     7, k_vip_agvm),
        ABx('CLOSURE',   8, vip_idx_agvm),
        ABC('SETTABLE',  6, 7, 8),
        ABx('LOADK',     7, k_vip_ageb),
        ABx('CLOSURE',   8, vip_idx_ageb),
        ABC('SETTABLE',  6, 7, 8),
        ABx('LOADK',     7, k_vip_ago),
        ABx('CLOSURE',   8, vip_idx_ago),
        ABC('SETTABLE',  6, 7, 8),
        ABx('LOADK',     7, k_vip_agt),
        ABx('CLOSURE',   8, vip_idx_agt),
        ABC('SETTABLE',  6, 7, 8),
        ABx('LOADK',     7, k_vip_dmp),
        ABx('CLOSURE',   8, vip_idx_dmp),
        ABC('SETTABLE',  6, 7, 8),
        ABx('LOADK',     7, k_vip_rhc),
        ABx('CLOSURE',   8, vip_idx_rhc),
        ABC('SETTABLE',  6, 7, 8),
        ABx('LOADK',     7, k_vip_rhl1),
        ABx('CLOSURE',   8, vip_idx_rhl1),
        ABC('SETTABLE',  6, 7, 8),
        ABx('LOADK',     7, k_vip_rhl2),
        ABx('CLOSURE',   8, vip_idx_rhl2),
        ABC('SETTABLE',  6, 7, 8),
        ABx('LOADK',     7, k_vip_acs),
        ABx('CLOSURE',   8, vip_idx_acs),
        ABC('SETTABLE',  6, 7, 8),
        ABx('LOADK',     7, k_vip_aal),
        ABx('CLOSURE',   8, vip_idx_aal),
        ABC('SETTABLE',  6, 7, 8),
        ABx('LOADK',     7, k_vip_cqm),
        ABx('CLOSURE',   8, vip_idx_cqm),
        ABC('SETTABLE',  6, 7, 8),
        ABx('LOADK',     7, k_vip_aev),
        ABx('CLOSURE',   8, vip_idx_aev),
        ABC('SETTABLE',  6, 7, 8),
        ABx('LOADK',     7, k_vip_acln),
        ABx('CLOSURE',   8, vip_idx_acln),
        ABC('SETTABLE',  6, 7, 8),
        ABx('LOADK',     7, k_vip_ause),
        ABx('CLOSURE',   8, vip_idx_ause),
        ABC('SETTABLE',  6, 7, 8),
        ABx('LOADK',     7, k_vip_abrw),
        ABx('CLOSURE',   8, vip_idx_abrw),
        ABC('SETTABLE',  6, 7, 8),
        ABC('RETURN',    0, 1, 0),
    ]
    vip_top['code']  = vip_base_code + vip_tail
    vip_top['lines'] = vip_base_lines + [vip_last_ln] * len(vip_tail)
    vip_top['stack'] = max(vip_top['stack'], 12)
    for loc in vip_top['locs']:
        if loc[2] >= len(vip_base_code):
            loc[2] = len(vip_top['code']) - 1

    patched_vip = encode_ls(vip_top, vip_r.header, 'VipHandler.ls', len(raw_vip))
    return patched_vip