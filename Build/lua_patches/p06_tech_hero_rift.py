# ==============================================================================
# PATCH GROUP 06: ACADEMY SCHEDULED RESEARCH, COMMANDER ENGINE & CANYON RIFT
# ==============================================================================
import struct
from .core_codec import (
    crypt_ls, Reader, Writer, OPNAMES, OPCODES,
    ABC, ABx, AsBx, RK, add_const, compile_lua_proto, encode_ls
)

def build_tech_hero_rift_patches(raw_tech, raw_hero, raw_scen):
    # =========================================================================
    # H. Patch TechniqueHandler.ls (100% Background Scheduled Research Engine,
    #    0 Gems, Auto-Collect Completed Research, Auto-Prerequisite & Alliance Help!)
    #      1. TechniqueHandler:GetTechName(techType, lv)
    #      2. TechniqueHandler:SolveAutoResearchTarget(techType, goalLv, campusLv, allowPre, inProgSet)
    #      3. TechniqueHandler:AutoResearchTick(curTime, myCity)
    # =========================================================================
    tech_dec = crypt_ls(raw_tech, 'TechniqueHandler.ls', encrypt=False)
    tech_r   = Reader(tech_dec)
    tech_top = tech_r.proto()
    tech_src = tech_top['protos'][-1]['src']

    p_tech_name = compile_lua_proto(r"""
return function(self, techType, lv)
    local info = self:GetLocalTechniqueInfo(techType, lv or 1)
    local nm = (info and info.LC_N and Utils and Utils.GetText and Utils:GetText(info.LC_N)) or nil
    if not nm or nm == "" then
        nm = "Tech#" .. tostring(techType)
    end
    nm = string.gsub(tostring(nm), "[\r\n|]", " ")
    return nm
end
""", '@TH_GetTechName.lua')
    p_tech_name['src'] = tech_src

    p_tech_solve = compile_lua_proto(r"""
return function(self, techType, goalLv, campusLv, allowPre, inProgSet)
    local curType = tonumber(techType) or 0
    local curGoal = tonumber(goalLv) or 1
    if curType <= 0 or curGoal <= 0 then
        return "DONE_ONE", curType, 0, 0, nil, 0
    end
    local visited = {}
    for depth = 1, 32 do
        if visited[curType] then
            return "WAIT_PRE", curType, 0, 1, nil, 0
        end
        visited[curType] = true

        local maxLv = tonumber(self:GetMaxLevelOfType(curType)) or 0
        if maxLv <= 0 then
            return "DONE_ONE", curType, 0, 0, nil, 0
        end
        if curGoal > maxLv then
            curGoal = maxLv
        end
        local curLv = tonumber(self:GetLevelOfTechnique(curType)) or 0
        if inProgSet and inProgSet[curType] then
            return "WAIT_RESEARCH", curType, curLv, math.min(maxLv, curLv + 1), nil, 0
        end
        if curLv >= curGoal then
            return "DONE_ONE", curType, curLv, curLv, nil, 0
        end

        local nextLv = curLv + 1
        local info = self:GetLocalTechniqueInfo(curType, nextLv)
        if not info then
            return "DONE_ONE", curType, curLv, curLv, nil, 0
        end

        local missingPreType, missingPreLv = nil, nil
        for pk = 1, 4 do
            local pType = tonumber(info["PreType" .. tostring(pk)]) or 0
            local pLv   = tonumber(info["PreLevel" .. tostring(pk)]) or 0
            if pType > 0 and pLv > 0 then
                local havePre = tonumber(self:GetLevelOfTechnique(pType)) or 0
                if havePre < pLv then
                    missingPreType = pType
                    missingPreLv   = pLv
                    break
                end
            end
        end

        if missingPreType then
            if not allowPre then
                local haveP = tonumber(self:GetLevelOfTechnique(missingPreType)) or 0
                return "WAIT_PRE", missingPreType, haveP, haveP + 1, nil, 0
            end
            curType = missingPreType
            curGoal = missingPreLv
        else
            local reqCampus = tonumber(info.BuildLevel) or 1
            if campusLv < reqCampus then
                return "WAIT_CAMPUS", curType, curLv, nextLv, info, reqCampus
            end
            return "RESEARCH", curType, curLv, nextLv, info, reqCampus
        end
    end
    return "WAIT_PRE", curType, 0, 1, nil, 0
end
""", '@TH_SolveAutoResearchTarget.lua')
    p_tech_solve['src'] = tech_src

    p_tech_tick = compile_lua_proto(r"""
return function(self, curTime, myCity)
    if not self then return end
    if not GameLoadingMgr or not GameLoadingMgr.isLogicLoadingPhaseEnd then return end

    local nowMs = curTime
    if (not nowMs or nowMs <= 0) and GameTimer and GameTimer.ServerTime then
        nowMs = GameTimer:ServerTime()
    end
    if not nowMs or nowMs <= 0 then return end

    local waitMs = self.autoTechWait or 2200
    if self.autoTechTick and nowMs >= self.autoTechTick and (nowMs - self.autoTechTick) < waitMs then
        return
    end

    local sc = (VipHandler and VipHandler.SafeCall) or pcall
    sc(function()
        if TutorialMgr and TutorialMgr.IsInFTE and TutorialMgr:IsInFTE() then return end
        if not eng or not eng.GetCachePath or not Utils or not Utils.FileExists then return end

        local cacheDir = eng.GetCachePath()
        if not cacheDir then return end

        -- Always export live researched tech levels every 15s while in-game
        if io and io.open and self.GetLevelOfTechnique and (not self.lastTechSnapMs or nowMs < self.lastTechSnapMs or (nowMs - self.lastTechSnapMs) >= 15000) then
            self.lastTechSnapMs = nowMs
            local kv = {}
            for tt = 101, 128 do
                local lv = tonumber(self:GetLevelOfTechnique(tt)) or 0
                if lv > 0 then kv[#kv + 1] = tostring(tt) .. ":" .. tostring(lv) end
            end
            for tt = 201, 243 do
                local lv = tonumber(self:GetLevelOfTechnique(tt)) or 0
                if lv > 0 then kv[#kv + 1] = tostring(tt) .. ":" .. tostring(lv) end
            end
            local fts = io.open(cacheDir .. "tech_snap.txt", "wb")
            if fts then
                fts:write(table.concat(kv, ",") .. "\n")
                fts:close()
            end
        end

        if not Utils:FileExists(cacheDir .. "autoresearch.on") then
            self.autoTechTick = nowMs
            self.autoTechWait = 2000
            return
        end

        if not myCity and CityBuildHandler and CityBuildHandler.GetMyCity then
            myCity = CityBuildHandler:GetMyCity()
        end
        if not myCity then return end

        -- Ensure server technique list has been synchronized on login
        if GameLoadingMgr.Step and GameLoadingMgr.Step.REFRESH_TECHNIQUE_DATA and GameLoadingMgr.Step_Done then
            if not GameLoadingMgr.Step_Done[GameLoadingMgr.Step.REFRESH_TECHNIQUE_DATA] then
                if NetMessageMgr and api_module and api_module.ApiTechniqueReq and not NetMessageMgr:HasRequest(api_module.ApiTechniqueReq) then
                    self:SendTechniqueReq()
                end
                self.autoTechTick = nowMs
                self.autoTechWait = 2500
                return
            end
        end

        if self.UpdateProcessTechniqueList then
            self:UpdateProcessTechniqueList()
        end

        -- Parse user research schedule from save/autoresearch_cfg.txt
        local autoPre  = true
        local skipBlk  = true
        local autoHelp = true
        local plan     = {}
        local fCfg = io and io.open and io.open(cacheDir .. "autoresearch_cfg.txt", "r") or nil
        if fCfg then
            for line in fCfg:lines() do
                local k, v = string.match(line, "^%s*([%w_]+)%s*=%s*(.-)%s*$")
                if k and v then
                    if k == "PRE" then
                        autoPre = ((tonumber(v) or 0) ~= 0)
                    elseif k == "SKIP" then
                        skipBlk = ((tonumber(v) or 0) ~= 0)
                    elseif k == "HELP" then
                        autoHelp = ((tonumber(v) or 0) ~= 0)
                    elseif k == "PLAN" then
                        for ts, ls in string.gmatch(v, "(%d+)%s*:%s*(%d+)") do
                            local tt = tonumber(ts) or 0
                            local tl = tonumber(ls) or 0
                            if tt > 0 and tl > 0 then
                                plan[#plan + 1] = { t = tt, g = tl }
                            end
                        end
                    end
                end
            end
            fCfg:close()
        else
            local defStr = "101:1,102:3,103:3,201:1,202:3,203:3,204:3,205:3,105:5,104:5,106:5,206:1,207:1,208:1,209:1,107:1,109:5,108:5,110:5,112:5,114:5,111:5,113:5,115:1,120:10,121:10"
            for ts, ls in string.gmatch(defStr, "(%d+):(%d+)") do
                plan[#plan + 1] = { t = tonumber(ts), g = tonumber(ls) }
            end
        end

        local totalPlan = #plan
        local donePlan  = 0
        for i = 1, totalPlan do
            local item = plan[i]
            local cLv  = tonumber(self:GetLevelOfTechnique(item.t)) or 0
            local mLv  = tonumber(self:GetMaxLevelOfType(item.t)) or item.g
            local effG = math.min(item.g, mLv)
            if effG <= 0 or cLv >= effG then
                donePlan = donePlan + 1
            end
        end

        -- Locate Academy (const_pb.Campus)
        local campusObj = nil
        if myCity.GetRealBuildingObjByType then
            local cList = myCity:GetRealBuildingObjByType(const_pb.Campus)
            if cList then
                for i = 1, #cList do
                    local bo = cList[i]
                    if bo and bo.state ~= const_pb.NoExist then
                        if not campusObj or (tonumber(bo.lv) or 0) > (tonumber(campusObj.lv) or 0) then
                            campusObj = bo
                        end
                    end
                end
            end
        end
        if not campusObj and myCity.GetBuildingObjMaxLv then
            campusObj = myCity:GetBuildingObjMaxLv(const_pb.Campus)
        end

        if not campusObj or campusObj.state == const_pb.NoExist then
            local camName = (CityBuildHandler and CityBuildHandler.GetBuildingName and CityBuildHandler:GetBuildingName(const_pb.Campus, 1)) or "Hoc vien"
            self.autoTechTick = nowMs
            self.autoTechWait = 7000
            if GameServerLog then
                GameServerLog("AutoFogTechStat", "0|" .. tostring(donePlan) .. "/" .. tostring(totalPlan), "0/1|0", "NO_CAMPUS|" .. camName .. "|1|0|1")
            end
            return
        end

        local campusLv = tonumber(campusObj.lv) or 0
        local p1Stat   = tostring(campusLv) .. "|" .. tostring(donePlan) .. "/" .. tostring(totalPlan)
        local slotMax  = math.max(1, tonumber(self:GetProcessSlotCount()) or 1)

        -- Phase 1: Collect Completed Research (ResearchFinishNode) immediately!
        local finList = self:GetFinishTechniqueList()
        if finList and #finList > 0 then
            if NetMessageMgr and api_module and api_module.ApiTechniqueEndReq and NetMessageMgr:HasRequest(api_module.ApiTechniqueEndReq) then
                self.autoTechTick = nowMs
                self.autoTechWait = 1200
                return
            end
            local fn = finList[1]
            if fn and fn.Id then
                local fType = tonumber(fn.Type) or 0
                local fFrom = tonumber(self:GetLevelOfTechnique(fType)) or 0
                local fTo   = fFrom + 1
                local fName = self:GetTechName(fType, fTo)
                self:SendTechniqueEndReq(fn.Id)
                if GameServerLog then
                    GameServerLog("AutoFogTech", "FINISH", fName .. "|" .. tostring(fTo) .. "|" .. tostring(campusLv) .. "|" .. tostring(fFrom), "0")
                    GameServerLog("AutoFogTechStat", p1Stat, "0/" .. tostring(slotMax) .. "|0", "COLLECT|" .. fName .. "|" .. tostring(fTo) .. "|" .. tostring(fFrom) .. "|" .. tostring(campusLv))
                end
                self.autoTechTick = nowMs
                self.autoTechWait = 1400
                return
            end
        end

        -- Phase 2: Inspect Active Research Queue & Request Alliance Help
        if not self.autoTechHelped then
            self.autoTechHelped = {}
        end
        local procList  = self:GetProcessTechniqueList() or {}
        local activeCnt = #procList
        local inProgSet = {}
        local minRemSec = 0
        local busyType, busyFromLv, busyToLv = 0, 0, 0

        for i = 1, activeCnt do
            local pn = procList[i]
            if pn and pn.Type then
                local pType = tonumber(pn.Type) or 0
                inProgSet[pType] = true
                local et = tonumber(pn.EndTime) or 0
                local rem = math.max(0, math.floor((et - nowMs) / 1000))
                local pFrom = tonumber(self:GetLevelOfTechnique(pType)) or 0
                local pTo   = pFrom + 1
                if minRemSec == 0 or (rem > 0 and rem < minRemSec) then
                    minRemSec  = rem
                    busyType   = pType
                    busyFromLv = pFrom
                    busyToLv   = pTo
                end

                if autoHelp and et > nowMs and AllianceHandler and AllianceHandler.IsBuildCanRequestHelp and AllianceHandler.RequestHelp then
                    local helpKey = tostring(pType) .. ":" .. tostring(pTo)
                    if self.autoTechHelped[helpKey] ~= et then
                        local helpBusy = NetMessageMgr and api_module and api_module.ApiAsHelpRequestReq and NetMessageMgr:HasRequest(api_module.ApiAsHelpRequestReq)
                        if not helpBusy then
                            local canH, helpObj = AllianceHandler:IsBuildCanRequestHelp(campusObj, true, i)
                            if canH and helpObj then
                                self.autoTechHelped[helpKey] = et
                                AllianceHandler:RequestHelp(helpObj)
                                local hName = self:GetTechName(pType, pTo)
                                if GameServerLog then
                                    GameServerLog("AutoFogTech", "HELP", hName .. "|" .. tostring(pTo) .. "|" .. tostring(campusLv) .. "|" .. tostring(pFrom), "0")
                                end
                            end
                        end
                    end
                end
            end
        end

        local p2Stat = tostring(activeCnt) .. "/" .. tostring(slotMax) .. "|" .. tostring(minRemSec)

        -- If all research queue slots are currently busy, emit live status & return
        if not self:HasUsableProcessSlot() or activeCnt >= slotMax then
            local bName = self:GetTechName(busyType, math.max(1, busyToLv))
            self.autoTechTick = nowMs
            self.autoTechWait = 5000
            if GameServerLog then
                GameServerLog("AutoFogTechStat", p1Stat, p2Stat, "RESEARCHING|" .. bName .. "|" .. tostring(busyToLv) .. "|" .. tostring(busyFromLv) .. "|" .. tostring(campusLv))
            end
            return
        end

        -- If Academy itself is currently constructing or upgrading, wait for Academy upgrade to complete
        if campusObj.state == const_pb.Building or campusObj.state == const_pb.Upgrading then
            local camRem  = math.max(0, math.floor(((tonumber(campusObj.endTime) or 0) - nowMs) / 1000))
            local camFrom = (campusObj.state == const_pb.Building) and 0 or campusLv
            local camTo   = camFrom + 1
            local camName = (CityBuildHandler and CityBuildHandler.GetBuildingName and CityBuildHandler:GetBuildingName(const_pb.Campus, math.max(1, camTo))) or "Hoc vien"
            self.autoTechTick = nowMs
            self.autoTechWait = 5000
            if GameServerLog then
                GameServerLog("AutoFogTechStat", p1Stat, "0/" .. tostring(slotMax) .. "|" .. tostring(camRem), "CAMPUS_UPG|" .. camName .. "|" .. tostring(camTo) .. "|" .. tostring(camFrom) .. "|" .. tostring(camTo))
            end
            return
        end

        -- Guard in-flight upgrade packet
        if NetMessageMgr and api_module and api_module.ApiTechniqueUpgradeReq and NetMessageMgr:HasRequest(api_module.ApiTechniqueUpgradeReq) then
            self.autoTechTick = nowMs
            self.autoTechWait = 1500
            return
        end

        -- Helper: strict 0-Gem & 100% resource validation
        local function checkTechCanExecuteNow(info)
            if not info then return false, "NO_RSS", 0 end
            if (tonumber(info.Gem) or 0) > 0 or (tonumber(info.Crystal) or 0) > 0 or (tonumber(info.Amber) or 0) > 0 then
                return false, "NO_RSS", 0
            end
            local cTime = tonumber(info.CostTime) or 0
            local rSpd  = (BuffHandler and BuffHandler.GetBuffValueByKey and BuffHandler:GetBuffValueByKey("Research_Speed")) or 0
            local est   = math.max(1, math.floor(cTime / (1 + (tonumber(rSpd) or 0))))
            local rssKeys = { "Food", "Wood", "Stone", "Coin" }
            for ri = 1, 4 do
                local rk = rssKeys[ri]
                local need = tonumber(info[rk]) or 0
                if need > 0 and CityBuildRssHandler and CityBuildRssHandler.GetUserRss then
                    local have = tonumber(CityBuildRssHandler:GetUserRss(const_pb[rk])) or 0
                    if have < need then
                        return false, "NO_RSS", est
                    end
                end
            end
            return true, nil, est
        end

        -- Phase 3: Walk Scheduled Plan in Exact User Priority Order!
        local chosenType, chosenFrom, chosenTo, chosenEst = nil, 0, 0, 0
        local firstWaitReason, firstWaitType, firstWaitFrom, firstWaitTo, firstWaitExtra = nil, 0, 0, 0, 0

        local function recordFirstWait(wReason, wType, wFrom, wTo, wExtra)
            if not firstWaitReason then
                firstWaitReason = wReason
                firstWaitType   = wType
                firstWaitFrom   = wFrom
                firstWaitTo     = wTo
                firstWaitExtra  = wExtra or 0
            end
        end

        for i = 1, totalPlan do
            local item = plan[i]
            local sk, sType, sFrom, sTo, sInfo, sReqCampus = self:SolveAutoResearchTarget(item.t, item.g, campusLv, autoPre, inProgSet)
            if sk == "RESEARCH" then
                local okExec, failWhy, candEst = checkTechCanExecuteNow(sInfo)
                if okExec then
                    chosenType = sType
                    chosenFrom = sFrom
                    chosenTo   = sTo
                    chosenEst  = candEst
                    break
                else
                    recordFirstWait(failWhy, sType, sFrom, sTo, sReqCampus)
                    if not skipBlk then
                        break
                    end
                end
            elseif sk ~= "DONE_ONE" then
                recordFirstWait(sk, sType, sFrom, sTo, sReqCampus)
                if not skipBlk then
                    break
                end
            end
        end

        if not chosenType then
            local nextWait = 6000
            if not firstWaitReason then
                if activeCnt > 0 then
                    firstWaitReason = "RESEARCHING"
                    firstWaitType   = busyType
                    firstWaitFrom   = busyFromLv
                    firstWaitTo     = busyToLv
                    firstWaitExtra  = campusLv
                    nextWait        = 5000
                else
                    firstWaitReason = "DONE"
                    firstWaitType   = (totalPlan > 0 and plan[totalPlan].t) or 101
                    firstWaitFrom   = tonumber(self:GetLevelOfTechnique(firstWaitType)) or 0
                    firstWaitTo     = firstWaitFrom
                    firstWaitExtra  = campusLv
                    nextWait        = 8000
                end
            end
            local wName = self:GetTechName(firstWaitType, math.max(1, firstWaitTo))
            self.autoTechTick = nowMs
            self.autoTechWait = nextWait
            if GameServerLog then
                GameServerLog("AutoFogTechStat", p1Stat, p2Stat, firstWaitReason .. "|" .. wName .. "|" .. tostring(firstWaitTo) .. "|" .. tostring(firstWaitFrom) .. "|" .. tostring(firstWaitExtra))
            end
            return
        end

        -- Phase 4: Start Scheduled Research (Seckill = false => Strict 0 Gems!)
        local actName = self:GetTechName(chosenType, math.max(1, chosenTo))
        self:SendTechniqueUpgradeReq(chosenType, false)
        if GameServerLog then
            GameServerLog("AutoFogTech", "START", actName .. "|" .. tostring(chosenTo) .. "|" .. tostring(campusLv) .. "|" .. tostring(chosenFrom), tostring(chosenEst))
        end

        local newBusy  = activeCnt + 1
        local newRem   = (minRemSec > 0 and minRemSec < chosenEst) and minRemSec or chosenEst
        local p2After  = tostring(newBusy) .. "/" .. tostring(slotMax) .. "|" .. tostring(newRem)
        self.autoTechTick = nowMs
        self.autoTechWait = 2500
        if GameServerLog then
            GameServerLog("AutoFogTechStat", p1Stat, p2After, "RESEARCHING|" .. actName .. "|" .. tostring(chosenTo) .. "|" .. tostring(chosenFrom) .. "|" .. tostring(campusLv))
        end
    end)
end
""", '@TH_AutoResearchTick.lua')
    p_tech_tick['src'] = tech_src

    tech_idx_nm   = len(tech_top['protos']); tech_top['protos'].append(p_tech_name)
    tech_idx_slv  = len(tech_top['protos']); tech_top['protos'].append(p_tech_solve)
    tech_idx_tick = len(tech_top['protos']); tech_top['protos'].append(p_tech_tick)

    k_tech_self = add_const(tech_top, 'TechniqueHandler')
    k_tech_nm   = add_const(tech_top, 'GetTechName')
    k_tech_slv  = add_const(tech_top, 'SolveAutoResearchTarget')
    k_tech_tick = add_const(tech_top, 'AutoResearchTick')

    tech_base_code  = tech_top['code'][:-1]
    tech_base_lines = tech_top['lines'][:-1]
    tech_last_ln    = tech_top['lines'][-1]
    tech_tail = [
        ABx('GETGLOBAL', 4, k_tech_self),
        ABx('LOADK',     5, k_tech_nm),
        ABx('CLOSURE',   6, tech_idx_nm),
        ABC('SETTABLE',  4, 5, 6),
        ABx('LOADK',     5, k_tech_slv),
        ABx('CLOSURE',   6, tech_idx_slv),
        ABC('SETTABLE',  4, 5, 6),
        ABx('LOADK',     5, k_tech_tick),
        ABx('CLOSURE',   6, tech_idx_tick),
        ABC('SETTABLE',  4, 5, 6),
        ABC('RETURN',    0, 1, 0),
    ]
    tech_top['code']  = tech_base_code + tech_tail
    tech_top['lines'] = tech_base_lines + [tech_last_ln] * len(tech_tail)
    tech_top['stack'] = max(tech_top['stack'], 10)
    for loc in tech_top['locs']:
        if loc[2] >= len(tech_base_code):
            loc[2] = len(tech_top['code']) - 1

    patched_tech = encode_ls(tech_top, tech_r.header, 'TechniqueHandler.ls', len(raw_tech))

    # =========================================================================
    # I. Patch HeroHandler.ls (100% Background Commander Engine, 0 Gems!)
    #      1. HeroHandler:GetHeroDisplayName(heroId)
    #      2. HeroHandler:ExportCommanderSnapshot(cacheDir, nowMs)
    #      3. HeroHandler:TryAllocateCommanderTalent(heroId, hero, modeStr)
    #      4. HeroHandler:TryUpgradeCommanderExp(heroId, hero, targetLv)
    #      5. HeroHandler:AutoCommanderTick(curTime, myCity)
    # =========================================================================
    hero_dec = crypt_ls(raw_hero, 'HeroHandler.ls', encrypt=False)
    hero_r   = Reader(hero_dec)
    hero_top = hero_r.proto()
    hero_src = hero_top['protos'][-1]['src']

    p_hero_name = compile_lua_proto(r"""
return function(self, heroId)
    local cfg = self.GetHeroConfig and self:GetHeroConfig(heroId)
    local nm = (cfg and cfg.Name and Utils and Utils.GetText and Utils:GetText(cfg.Name)) or nil
    if not nm or nm == "" then
        nm = "Hero#" .. tostring(heroId)
    end
    nm = string.gsub(tostring(nm), "[\r\n|]", " ")
    return nm
end
""", '@HH_GetHeroDisplayName.lua')
    p_hero_name['src'] = hero_src

    p_hero_snap = compile_lua_proto(r"""
return function(self, cacheDir, nowMs, forceWrite)
    if not cacheDir or not io or not io.open then return end
    if type(self.HeroMap) ~= "table" then return end
    if not forceWrite and self.lastSnapMs and nowMs >= self.lastSnapMs and (nowMs - self.lastSnapMs) < 12000 then
        return
    end
    self.lastSnapMs = nowMs

    local pid = ""
    if UserHandler and UserHandler.GetPlayerId then
        local v = UserHandler:GetPlayerId()
        if type(v) == "number" then
            pid = string.format("%.0f", v)
        elseif v ~= nil then
            pid = string.match(tostring(v), "^(%d+)") or tostring(v)
        end
    end

    local arr = {}
    for hid, h in pairs(self.HeroMap) do
        local numId = tonumber(hid) or 0
        if numId > 0 and type(h) == "table" then
            local cfg = (self.GetHeroConfig and self:GetHeroConfig(numId)) or {}
            local rare = tonumber(cfg.Rare) or 2
            local lv = tonumber(h.Level) or 1
            local star = tonumber(h.Star) or 1
            local pwr = tonumber(h.Power) or 0
            local s1, s2, s3, s4, awk = 1, 0, 0, 0, 0
            if type(h.Skills) == "table" then
                s1 = (h.Skills[1] and tonumber(h.Skills[1].Level)) or 1
                s2 = (h.Skills[2] and tonumber(h.Skills[2].Level)) or 0
                s3 = (h.Skills[3] and tonumber(h.Skills[3].Level)) or 0
                s4 = (h.Skills[4] and tonumber(h.Skills[4].Level)) or 0
                if h.Skills[5] and (tonumber(h.Skills[5].Level) or 0) > 0 then awk = 1 end
            end
            local avail = 0
            if self.GetTalentAvailablePoint then
                avail = tonumber(self:GetTalentAvailablePoint(numId)) or 0
            end
            local pieceNum = 0
            if self.GetHeroPieceNum then
                pieceNum = tonumber(self:GetHeroPieceNum(numId)) or 0
            end
            local nm = self:GetHeroDisplayName(numId)
            arr[#arr + 1] = {
                id = numId, rare = rare, lv = lv, star = star, pwr = pwr,
                line = string.format("%d|%d|%d|%d,%d,%d,%d|%d|%d|%.0f|%d|%d|%s",
                    numId, lv, star, s1, s2, s3, s4, awk, avail, pwr, rare, pieceNum, nm)
            }
        end
    end

    table.sort(arr, function(a, b)
        if a.rare ~= b.rare then return a.rare > b.rare end
        if a.lv ~= b.lv then return a.lv > b.lv end
        if a.pwr ~= b.pwr then return a.pwr > b.pwr end
        return a.id < b.id
    end)

    local lines = { pid }
    for i = 1, #arr do
        lines[#lines + 1] = arr[i].line
    end
    local body = table.concat(lines, "\n") .. "\n"
    local f1 = io.open(cacheDir .. "commander_snap.txt", "wb")
    if f1 then f1:write(body); f1:close() end
    if pid ~= "" and pid ~= "0" then
        local f2 = io.open(cacheDir .. "commander_snap_" .. pid .. ".txt", "wb")
        if f2 then f2:write(body); f2:close() end
    end
end
""", '@HH_ExportCommanderSnapshot.lua')
    p_hero_snap['src'] = hero_src

    p_hero_tal = compile_lua_proto(r"""
return function(self, heroId, hero, modeStr)
    if not modeStr or modeStr == "" or modeStr == "NONE" then return false, 0, 0 end
    if self.CheckBattleField and self:CheckBattleField() then return false, 0, 0 end
    if NetMessageMgr and NetMessageMgr.HasRequest and api_module and api_module.ApiHeroUpgradeTalentReq then
        if NetMessageMgr:HasRequest(api_module.ApiHeroUpgradeTalentReq) then return false, 0, 0 end
    end
    if not self.GetTalentAvailablePoint or not self.AddTalentPoint or not self.IsTalentCanAdd or not self.GetTalentConfig then
        return false, 0, 0
    end
    local avail = tonumber(self:GetTalentAvailablePoint(heroId)) or 0
    if avail <= 0 then return false, 0, 0 end

    local page = hero.CurrentPage or 1
    local function getLv(tid)
        if self.GetTalentLevel then
            return tonumber(self:GetTalentLevel(heroId, tid, page)) or 0
        end
        local tp = hero.TalentPage and hero.TalentPage[page]
        local tm = tp and tp.TalentMap
        return (tm and tonumber(tm[tid])) or 0
    end

    local function isUnlocked(tid)
        local cfg = self:GetTalentConfig(tid)
        if not cfg then return false end
        local cond = cfg.Condition
        if type(cond) ~= "table" or not cond[1] or tonumber(cond[1]) == 0 then
            return true
        end
        for _, preId in pairs(cond) do
            local pNum = tonumber(preId) or 0
            if pNum <= 0 then return true end
            local pCfg = self:GetTalentConfig(pNum)
            local pMax = (pCfg and tonumber(pCfg.MaxLv)) or 1
            if getLv(pNum) >= pMax then
                return true
            end
        end
        return false
    end

    local chosenTid, chosenNextLv = nil, 0
    if string.sub(modeStr, 1, 7) == "CUSTOM_" then
        for sTid, sGoal in string.gmatch(modeStr, "(%d+)x(%d+)") do
            local tid = tonumber(sTid) or 0
            local gLv = tonumber(sGoal) or 1
            if tid > 0 then
                local tCfg = self:GetTalentConfig(tid)
                local maxLv = (tCfg and tonumber(tCfg.MaxLv)) or gLv
                local effGoal = math.min(gLv, maxLv)
                local curLv = getLv(tid)
                if curLv < effGoal and isUnlocked(tid) and self:IsTalentCanAdd(heroId, tid, page) then
                    chosenTid = tid
                    chosenNextLv = curLv + 1
                    break
                end
            end
        end
    end

    local presetIdx = tonumber(string.match(modeStr, "^PRESET_(%d+)"))
    if not chosenTid and presetIdx and GameDatas and type(GameDatas.Talent_Preset_talent) == "table" then
        local plans = {}
        for _, row in pairs(GameDatas.Talent_Preset_talent) do
            if type(row) == "table" and tonumber(row.HeroID) == heroId and type(row.Talent) == "string" and row.Talent ~= "" then
                plans[#plans + 1] = row
            end
        end
        table.sort(plans, function(a, b) return (tonumber(a.PlanID) or 0) < (tonumber(b.PlanID) or 0) end)
        local pick = plans[presetIdx] or plans[1]
        if pick and type(pick.Talent) == "string" then
            for sTid, sGoal in string.gmatch(pick.Talent, "(%d+):(%d+)") do
                local tid = tonumber(sTid) or 0
                local gLv = tonumber(sGoal) or 1
                if tid > 0 then
                    local tCfg = self:GetTalentConfig(tid)
                    local maxLv = (tCfg and tonumber(tCfg.MaxLv)) or gLv
                    local effGoal = math.min(gLv, maxLv)
                    local curLv = getLv(tid)
                    if curLv < effGoal and isUnlocked(tid) and self:IsTalentCanAdd(heroId, tid, page) then
                        chosenTid = tid
                        chosenNextLv = curLv + 1
                        break
                    end
                end
            end
        end
    end

    if not chosenTid then
        local prefTree = tonumber(string.match(modeStr, "^TAG_(%d+)")) or 0
        local htCfg = (self.GetHeroTalentConfig and self:GetHeroTalentConfig(heroId)) or nil
        local treeOrder = {}
        local seen = {}
        local function pushTree(tr)
            local tn = tonumber(tr) or 0
            if tn > 0 and not seen[tn] then
                seen[tn] = true
                treeOrder[#treeOrder + 1] = tn
            end
        end
        if htCfg then
            if prefTree > 0 and (tonumber(htCfg.TalentTree1) == prefTree or tonumber(htCfg.TalentTree2) == prefTree or tonumber(htCfg.TalentTree3) == prefTree) then
                pushTree(prefTree)
            elseif presetIdx == 2 then
                pushTree(htCfg.TalentTree3)
            elseif presetIdx == 3 then
                pushTree(htCfg.TalentTree2)
            end
            pushTree(htCfg.TalentTree1)
            pushTree(htCfg.TalentTree3)
            pushTree(htCfg.TalentTree2)
        elseif prefTree > 0 then
            pushTree(prefTree)
        end

        if self.GetTreeTalents then
            for i = 1, #treeOrder do
                local tNodes = self:GetTreeTalents(treeOrder[i])
                if type(tNodes) == "table" then
                    local sorted = {}
                    for _, nd in pairs(tNodes) do
                        if type(nd) == "table" and nd.ID then
                            sorted[#sorted + 1] = nd
                        end
                    end
                    table.sort(sorted, function(a, b)
                        local ia = tonumber(a.TreeIndex) or 999
                        local ib = tonumber(b.TreeIndex) or 999
                        if ia ~= ib then return ia < ib end
                        return (tonumber(a.ID) or 0) < (tonumber(b.ID) or 0)
                    end)
                    for j = 1, #sorted do
                        local nd = sorted[j]
                        local tid = tonumber(nd.ID) or 0
                        local maxLv = tonumber(nd.MaxLv) or 1
                        local curLv = getLv(tid)
                        if tid > 0 and curLv < maxLv and isUnlocked(tid) and self:IsTalentCanAdd(heroId, tid, page) then
                            chosenTid = tid
                            chosenNextLv = curLv + 1
                            break
                        end
                    end
                    if chosenTid then break end
                end
            end
        end
    end

    if not chosenTid then
        return false, 0, 0
    end

    self:AddTalentPoint(heroId, chosenTid, page, function() end)
    return true, chosenTid, chosenNextLv
end
""", '@HH_TryAllocateCommanderTalent.lua')
    p_hero_tal['src'] = hero_src

    p_hero_exp = compile_lua_proto(r"""
return function(self, heroId, hero, targetLv)
    local curLv = tonumber(hero.Level) or 1
    local goalLv = tonumber(targetLv) or 1
    if curLv >= goalLv then return false, 0, curLv end
    if self.CheckBattleField and self:CheckBattleField() then return false, 0, curLv end
    if not NetMessageMgr or not api_module or not api_module.ApiHeroAddExpReq or not ItemHandler then
        return false, 0, curLv
    end
    if NetMessageMgr.HasRequest and NetMessageMgr:HasRequest(api_module.ApiHeroAddExpReq) then
        return false, 0, curLv
    end

    local star = tonumber(hero.Star) or 1
    local starTbl = GameDatas and GameDatas.hero_Star and GameDatas.hero_Star[star]
    local capLv = (starTbl and tonumber(starTbl.LevelLimit)) or (star * 10)
    if self.EnabledHeroLevelLock and self:EnabledHeroLevelLock() and self.GetHeroLevelLimitByTownCenter and CityBuildHandler and CityBuildHandler.GetMyCityLevel then
        local tcCap = tonumber(self:GetHeroLevelLimitByTownCenter(CityBuildHandler:GetMyCityLevel())) or 0
        if tcCap > 0 and tcCap < capLv then
            capLv = tcCap
        end
    end
    local effLv = math.min(goalLv, capLv)
    if curLv >= effLv then return false, 0, curLv end
    if not self.GetLevelNeedExp then return false, 0, curLv end

    local needExp = 0
    for lv = curLv, effLv - 1 do
        needExp = needExp + (tonumber(self:GetLevelNeedExp(heroId, lv + 1)) or 0)
    end
    needExp = needExp - (tonumber(hero.LevelExp) or 0)
    if needExp <= 0 then return false, 0, curLv end

    local cfgList = ItemHandler:GetItemConfigByOpType(16)
    if type(cfgList) ~= "table" then return false, 0, curLv end
    local books = {}
    for _, icfg in pairs(cfgList) do
        if type(icfg) == "table" and icfg.ID then
            local cnt = tonumber(ItemHandler:GetMyItemNum(icfg.ID)) or 0
            local val = tonumber(icfg.OpValue) or 0
            if cnt > 0 and val > 0 then
                books[#books + 1] = { id = icfg.ID, cnt = cnt, val = val, used = 0 }
            end
        end
    end
    if #books == 0 then return false, 0, curLv end

    table.sort(books, function(a, b) return a.val > b.val end)
    local rem = needExp
    local totalAdd = 0
    for i = 1, #books do
        local b = books[i]
        if rem >= b.val and b.cnt > 0 then
            local take = math.min(b.cnt, math.floor(rem / b.val))
            if take > 0 then
                b.used = take
                rem = rem - (take * b.val)
                totalAdd = totalAdd + (take * b.val)
            end
        end
    end
    if rem > 0 then
        for i = #books, 1, -1 do
            local b = books[i]
            if b.used < b.cnt then
                b.used = b.used + 1
                totalAdd = totalAdd + b.val
                rem = rem - b.val
                break
            end
        end
    end
    if totalAdd <= 0 then return false, 0, curLv end

    local req = NetMessageMgr:GetStruct(api_module.ApiHeroAddExpReq)
    req.HeroId = heroId
    for i = 1, #books do
        local b = books[i]
        if b.used > 0 then
            local sub = req.Items:add()
            sub.ItemId = b.id
            sub.ItemCnt = b.used
        end
    end
    req.ItemId = 0
    req.ItemCnt = 0
    NetMessageMgr:SendRequest(api_module.ApiHeroAddExpReq, req, function() end)
    return true, totalAdd, effLv
end
""", '@HH_TryUpgradeCommanderExp.lua')
    p_hero_exp['src'] = hero_src

    p_hero_tick = compile_lua_proto(r"""
return function(self, curTime, myCity)
    if not self then return end
    if not GameLoadingMgr or not GameLoadingMgr.isLogicLoadingPhaseEnd then return end

    local nowMs = curTime
    if (not nowMs or nowMs <= 0) and GameTimer and GameTimer.ServerTime then
        nowMs = GameTimer:ServerTime()
    end
    if not nowMs or nowMs <= 0 then return end

    local waitMs = self.autoCmdWait or 3000
    if self.autoCmdTick and nowMs >= self.autoCmdTick and (nowMs - self.autoCmdTick) < waitMs then
        return
    end
    self.autoCmdTick = nowMs
    self.autoCmdWait = 3200

    local sc = (VipHandler and VipHandler.SafeCall) or pcall
    sc(function()
        if TutorialMgr and TutorialMgr.IsInFTE and TutorialMgr:IsInFTE() then return end
        if not CityBuildHandler or not CityBuildHandler.GetMyCityLevel or CityBuildHandler:GetMyCityLevel() < 1 then return end
        if not eng or not eng.GetCachePath or not Utils or not Utils.FileExists then return end

        local cacheDir = eng.GetCachePath()
        if not cacheDir then return end

        -- Always refresh live Commander Snapshot every 12s while in City/Map
        if not (ScenarioMgr and ScenarioMgr.IsInScenarioMode and ScenarioMgr:IsInScenarioMode()) then
            self:ExportCommanderSnapshot(cacheDir, nowMs, false)
        end

        if not Utils:FileExists(cacheDir .. "autocommander.on") then
            return
        end
        if ScenarioMgr and ScenarioMgr.IsInScenarioMode and ScenarioMgr:IsInScenarioMode() then
            return
        end

        if not self._cmdStat then
            self._cmdStat = { draws = 0, ups = 0, lastAct = "IDLE", lastStatMs = 0 }
        end
        local st = self._cmdStat

        -- Parse save/autocommander_cfg.txt
        local freeRecruit = true
        local autoCompose = false
        local defRule = { en = false, lv = 1, star = 1, skill = false, tal = "NONE" }
        local heroRules = {}
        local heroOrder = {}

        if io and io.open then
            local fc = io.open(cacheDir .. "autocommander_cfg.txt", "r")
            if fc then
                local raw = fc:read("*a") or ""
                fc:close()
                for line in string.gmatch(raw, "[^\r\n]+") do
                    local k, v = string.match(line, "^([A-Z_]+)=(.+)$")
                    if k == "FREE_RECRUIT" then
                        freeRecruit = (v == "1")
                    elseif k == "AUTO_COMPOSE" then
                        autoCompose = (v == "1")
                    elseif k == "DEFAULT" then
                        local se, sl, ss, sk, stMode = string.match(v, "^(%d+):(%d+):(%d+):(%d+):([A-Za-z0-9_]+)")
                        if se then
                            defRule = {
                                en = (se == "1"),
                                lv = tonumber(sl) or 1,
                                star = tonumber(ss) or 1,
                                skill = (sk == "1"),
                                tal = stMode or "NONE"
                            }
                        end
                    elseif k == "HERO" then
                        local sh, se, sl, ss, sk, stMode = string.match(v, "^(%d+):(%d+):(%d+):(%d+):(%d+):([A-Za-z0-9_]+)")
                        local hid = tonumber(sh) or 0
                        if hid > 0 then
                            heroRules[hid] = {
                                en = (se == "1"),
                                lv = tonumber(sl) or 1,
                                star = tonumber(ss) or 1,
                                skill = (sk == "1"),
                                tal = stMode or "NONE"
                            }
                            heroOrder[#heroOrder + 1] = hid
                        end
                    end
                end
            end
        end

        local noopCb = function() end
        local didAction = false

        -- 1. Free Tavern Recruitment (0 Gems, strictly TavernDrawReq.Free!)
        if freeRecruit and TavernHandler and const_pb and message_pb and message_pb.TavernDrawReq and message_pb.TavernDrawReq.Free then
            local okTv, tvObj = pcall(CityBuildHandler.GetBuildingObjMaxLv, CityBuildHandler, const_pb.Tavern)
            if okTv and tvObj ~= nil then
                local okInit, isInit = pcall(TavernHandler.IsInit, TavernHandler)
                if not (okInit and isInit) then
                    if not self._tavSyncMs or (nowMs - self._tavSyncMs) > 45000 then
                        self._tavSyncMs = nowMs
                        if TavernHandler.RequestInfo then pcall(TavernHandler.RequestInfo, TavernHandler) end
                    end
                elseif TavernHandler.Draw then
                    if not _G.__rok_tav_cd then _G.__rok_tav_cd = {} end
                    local freeEnum = message_pb.TavernDrawReq.Free
                    local pools = {
                        { chk = TavernHandler.IsLegendFree, pool = const_pb.ScriptPool,      tag = "TavernLegendFree" },
                        { chk = TavernHandler.IsEquipFree,  pool = const_pb.EquMaterialPool, tag = "TavernEquipFree"  },
                        { chk = TavernHandler.IsRareFree,   pool = const_pb.SeniorPool,      tag = "TavernGoldFree"   },
                        { chk = TavernHandler.IsNormalFree, pool = const_pb.NormalPool,      tag = "TavernSilverFree" }
                    }
                    for pi = 1, #pools do
                        local p = pools[pi]
                        if p.chk and p.pool and (not _G.__rok_tav_cd[p.tag] or _G.__rok_tav_cd[p.tag] < nowMs) then
                            local okF, isFree = pcall(p.chk, TavernHandler)
                            if okF and isFree then
                                local okD = pcall(TavernHandler.Draw, TavernHandler, p.pool, freeEnum, 1, noopCb)
                                if okD then
                                    _G.__rok_tav_cd[p.tag] = nowMs + 45000
                                    st.draws = (st.draws or 0) + 1
                                    st.lastAct = "RECRUIT|" .. p.tag
                                    didAction = true
                                    if GameServerLog then
                                        GameServerLog("AutoFogCmd", "RECRUIT_FREE", p.tag, tostring(st.draws))
                                    end
                                    break
                                end
                            end
                        end
                    end
                end
            end
        end

        -- 2. Optional Commander Summon from Sculptures (ComposePiece)
        if not didAction and autoCompose and GameDatas and type(GameDatas.hero_Hero) == "table" and self.HasHero and self.GetHeroPieceNum and self.ComposePiece then
            if not (self.CheckBattleField and self:CheckBattleField()) then
                for _, hcfg in pairs(GameDatas.hero_Hero) do
                    if type(hcfg) == "table" and tonumber(hcfg.Star) == 1 and tonumber(hcfg.Display) == 1 then
                        local hid = tonumber(hcfg.ID) or 0
                        local needP = tonumber(hcfg.Compose) or 10
                        if hid > 0 and needP > 0 and not self:HasHero(hid) then
                            local haveP = tonumber(self:GetHeroPieceNum(hid)) or 0
                            if haveP >= needP and (not self._composeCd or not self._composeCd[hid] or self._composeCd[hid] < nowMs) then
                                if not self._composeCd then self._composeCd = {} end
                                self._composeCd[hid] = nowMs + 30000
                                self:ComposePiece(hid, noopCb)
                                local hName = self:GetHeroDisplayName(hid)
                                st.ups = (st.ups or 0) + 1
                                st.lastAct = "SUMMON|" .. hName
                                didAction = true
                                if ScenarioHandler then ScenarioHandler.autoRiftCooldownUntil = 0 end
                                if GameServerLog then
                                    GameServerLog("AutoFogCmd", "SUMMON", hName .. "|" .. tostring(hid), tostring(haveP) .. "/" .. tostring(needP))
                                end
                                break
                            end
                        end
                    end
                end
            end
        end

        -- 3. Upgrade Owned Commanders (Skill -> Star -> Level -> Talent, 0 Gems!)
        if not didAction and type(self.HeroMap) == "table" and not (self.CheckBattleField and self:CheckBattleField()) then
            local evalList = {}
            local added = {}
            for i = 1, #heroOrder do
                local hid = heroOrder[i]
                if self.HeroMap[hid] and heroRules[hid] and heroRules[hid].en and not added[hid] then
                    added[hid] = true
                    evalList[#evalList + 1] = { id = hid, rule = heroRules[hid] }
                end
            end
            if defRule.en then
                for hid, _ in pairs(self.HeroMap) do
                    local numId = tonumber(hid) or 0
                    if numId > 0 and not added[numId] and heroRules[numId] == nil then
                        added[numId] = true
                        evalList[#evalList + 1] = { id = numId, rule = defRule }
                    end
                end
            end

            for i = 1, #evalList do
                local item = evalList[i]
                local hid = item.id
                local rule = item.rule
                local hero = self.HeroMap[hid]
                if type(hero) == "table" then
                    local hName = self:GetHeroDisplayName(hid)

                    -- 3a. Skill Upgrade (Commander's own sculptures only, 0 Universal Gold Heads!)
                    if rule.skill and self.CanHeroUpgradeSkill and self.UpgradeSkill then
                        local okSk, canSk = pcall(self.CanHeroUpgradeSkill, self, hid)
                        if okSk and canSk and (not self._skCd or not self._skCd[hid] or self._skCd[hid] < nowMs) then
                            if not self._skCd then self._skCd = {} end
                            self._skCd[hid] = nowMs + 4000
                            self:UpgradeSkill(hid, noopCb)
                            st.ups = (st.ups or 0) + 1
                            st.lastAct = "SKILL_UP|" .. hName
                            didAction = true
                            if ScenarioHandler then ScenarioHandler.autoRiftCooldownUntil = 0 end
                            if GameServerLog then
                                GameServerLog("AutoFogCmd", "SKILL_UP", hName .. "|" .. tostring(hid), "")
                            end
                            break
                        end
                    end

                    -- 3b. Star Upgrade (Starlight Sculptures ONLY via StarPieceItemOpType!)
                    local curStar = tonumber(hero.Star) or 1
                    local maxStar = (HeroData and tonumber(HeroData.MaxStar)) or 6
                    local effStar = math.min(tonumber(rule.star) or 1, maxStar)
                    local starTbl = GameDatas and GameDatas.hero_Star and GameDatas.hero_Star[curStar]
                    local starCapLv = (starTbl and tonumber(starTbl.LevelLimit)) or (curStar * 10)
                    if curStar < effStar and (tonumber(hero.Level) or 1) >= starCapLv and self.UpgradeStar and ItemHandler and HeroData and HeroData.StarPieceItemOpType then
                        local starUnlocked = true
                        if self.IsHeroStarUpgradeUnlocked then
                            local okSu, uVal = pcall(self.IsHeroStarUpgradeUnlocked, self)
                            if okSu and not uVal then starUnlocked = false end
                        end
                        if starUnlocked and (not self._starCd or not self._starCd[hid] or self._starCd[hid] < nowMs) then
                            local hCfg = (self.GetHeroConfig and self:GetHeroConfig(hid)) or {}
                            local hRare = tonumber(hCfg.Rare) or 0
                            local sItems = ItemHandler:GetItemConfigByOpType(HeroData.StarPieceItemOpType)
                            local candIds = {}
                            if type(sItems) == "table" and hRare > 0 then
                                for _, scfg in pairs(sItems) do
                                    if type(scfg) == "table" and scfg.ID and tonumber(scfg.Target) == hRare then
                                        local cnt = tonumber(ItemHandler:GetMyItemNum(scfg.ID)) or 0
                                        if cnt > 0 then
                                            candIds[#candIds + 1] = tonumber(scfg.ID)
                                        end
                                    end
                                end
                            end
                            if #candIds > 0 then
                                table.sort(candIds)
                                if not self._starCd then self._starCd = {} end
                                self._starCd[hid] = nowMs + 3500
                                self:UpgradeStar(hid, { candIds[1] }, noopCb)
                                st.ups = (st.ups or 0) + 1
                                st.lastAct = "STAR_UP|" .. hName .. "|" .. tostring(curStar + 1)
                                didAction = true
                                if ScenarioHandler then ScenarioHandler.autoRiftCooldownUntil = 0 end
                                if GameServerLog then
                                    GameServerLog("AutoFogCmd", "STAR_UP", hName .. "|" .. tostring(curStar) .. "->" .. tostring(curStar + 1), tostring(candIds[1]))
                                end
                                break
                            end
                        end
                    end

                    -- 3c. Level Upgrade (EXP Tomes OpType == 16, 0 Gems!)
                    if (tonumber(hero.Level) or 1) < (tonumber(rule.lv) or 1) then
                        local okExp, addExp, effGoalLv = self:TryUpgradeCommanderExp(hid, hero, rule.lv)
                        if okExp then
                            st.ups = (st.ups or 0) + 1
                            st.lastAct = "LEVEL_UP|" .. hName .. "|Lv" .. tostring(effGoalLv)
                            didAction = true
                            if ScenarioHandler then ScenarioHandler.autoRiftCooldownUntil = 0 end
                            if GameServerLog then
                                GameServerLog("AutoFogCmd", "LEVEL_UP", hName .. "|Lv" .. tostring(hero.Level) .. "->Lv" .. tostring(effGoalLv), "+" .. tostring(addExp) .. "EXP")
                            end
                            break
                        end
                    end

                    -- 3d. Talent Tree Allocation (Preset or Branch Priority, 0 Reset Scrolls!)
                    if rule.tal and rule.tal ~= "NONE" then
                        local okTal, tid, nextTlv = self:TryAllocateCommanderTalent(hid, hero, rule.tal)
                        if okTal then
                            st.ups = (st.ups or 0) + 1
                            st.lastAct = "TALENT_UP|" .. hName .. "|#" .. tostring(tid)
                            didAction = true
                            if ScenarioHandler then ScenarioHandler.autoRiftCooldownUntil = 0 end
                            if GameServerLog then
                                GameServerLog("AutoFogCmd", "TALENT_UP", hName .. "|Talent#" .. tostring(tid) .. ":Lv" .. tostring(nextTlv), tostring(rule.tal))
                            end
                            break
                        end
                    end
                end
            end
        end

        if didAction then
            self.autoCmdWait = 1600
            self:ExportCommanderSnapshot(cacheDir, nowMs, true)
        end

        local ownedCnt = 0
        if self.GetOwnedHeroNum then
            ownedCnt = tonumber(self:GetOwnedHeroNum()) or 0
        elseif type(self.HeroMap) == "table" then
            for _ in pairs(self.HeroMap) do ownedCnt = ownedCnt + 1 end
        end

        if didAction or not st.lastStatMs or (nowMs - st.lastStatMs) >= 8000 then
            st.lastStatMs = nowMs
            if GameServerLog then
                GameServerLog("AutoFogCmdStat", tostring(ownedCnt) .. "|" .. tostring(#heroOrder), tostring(st.draws or 0) .. "|" .. tostring(st.ups or 0), tostring(st.lastAct or "IDLE"))
            end
        end
    end)
end
""", '@HH_AutoCommanderTick.lua')
    p_hero_tick['src'] = hero_src

    hero_idx_nm   = len(hero_top['protos']); hero_top['protos'].append(p_hero_name)
    hero_idx_snap = len(hero_top['protos']); hero_top['protos'].append(p_hero_snap)
    hero_idx_tal  = len(hero_top['protos']); hero_top['protos'].append(p_hero_tal)
    hero_idx_exp  = len(hero_top['protos']); hero_top['protos'].append(p_hero_exp)
    hero_idx_tick = len(hero_top['protos']); hero_top['protos'].append(p_hero_tick)

    k_hero_self = add_const(hero_top, 'HeroHandler')
    k_hero_nm   = add_const(hero_top, 'GetHeroDisplayName')
    k_hero_snap = add_const(hero_top, 'ExportCommanderSnapshot')
    k_hero_tal  = add_const(hero_top, 'TryAllocateCommanderTalent')
    k_hero_exp  = add_const(hero_top, 'TryUpgradeCommanderExp')
    k_hero_tick = add_const(hero_top, 'AutoCommanderTick')

    r_hb = max(hero_top['stack'], 84)
    hero_base_code  = hero_top['code'][:-1]
    hero_base_lines = hero_top['lines'][:-1]
    hero_last_ln    = hero_top['lines'][-1]
    hero_tail = [
        ABx('GETGLOBAL', r_hb,     k_hero_self),
        ABx('LOADK',     r_hb + 1, k_hero_nm),
        ABx('CLOSURE',   r_hb + 2, hero_idx_nm),
        ABC('SETTABLE',  r_hb,     r_hb + 1, r_hb + 2),
        ABx('LOADK',     r_hb + 1, k_hero_snap),
        ABx('CLOSURE',   r_hb + 2, hero_idx_snap),
        ABC('SETTABLE',  r_hb,     r_hb + 1, r_hb + 2),
        ABx('LOADK',     r_hb + 1, k_hero_tal),
        ABx('CLOSURE',   r_hb + 2, hero_idx_tal),
        ABC('SETTABLE',  r_hb,     r_hb + 1, r_hb + 2),
        ABx('LOADK',     r_hb + 1, k_hero_exp),
        ABx('CLOSURE',   r_hb + 2, hero_idx_exp),
        ABC('SETTABLE',  r_hb,     r_hb + 1, r_hb + 2),
        ABx('LOADK',     r_hb + 1, k_hero_tick),
        ABx('CLOSURE',   r_hb + 2, hero_idx_tick),
        ABC('SETTABLE',  r_hb,     r_hb + 1, r_hb + 2),
        ABC('RETURN',    0, 1, 0),
    ]
    hero_top['code']  = hero_base_code + hero_tail
    hero_top['lines'] = hero_base_lines + [hero_last_ln] * len(hero_tail)
    hero_top['stack'] = r_hb + 5
    for loc in hero_top['locs']:
        if loc[2] >= len(hero_base_code):
            loc[2] = len(hero_top['code']) - 1

    patched_hero = encode_ls(hero_top, hero_r.header, 'HeroHandler.ls', len(raw_hero))

    # =========================================================================
    # J. Patch ScenarioHandler.ls (Con Duong Bao Thu / RiftScenario Auto-Push &
    #    AFK Hangup / Stage Reward Auto-Claim Engine!)
    #      1. ScenarioHandler:AutoRiftTick(curTime, myCity)
    # =========================================================================
    scen_dec = crypt_ls(raw_scen, 'ScenarioHandler.ls', encrypt=False)
    scen_r   = Reader(scen_dec)
    scen_top = scen_r.proto()
    scen_src = scen_top['protos'][-1]['src']

    p_scen_tick = compile_lua_proto(r"""
return function(self, curTime, myCity)
    if not self then return end
    if not GameLoadingMgr or not GameLoadingMgr.isLogicLoadingPhaseEnd then return end

    local nowMs = curTime
    if (not nowMs or nowMs <= 0) and GameTimer and GameTimer.ServerTime then
        nowMs = GameTimer:ServerTime()
    end
    if not nowMs or nowMs <= 0 then return end

    local waitMs = self.autoRiftWait or 1500
    if self.autoRiftTick and nowMs >= self.autoRiftTick and (nowMs - self.autoRiftTick) < waitMs then
        return
    end
    self.autoRiftTick = nowMs
    self.autoRiftWait = 1500

    local sc = (VipHandler and VipHandler.SafeCall) or pcall
    sc(function()
        if TutorialMgr and TutorialMgr.IsInFTE and TutorialMgr:IsInFTE() then return end
        if not eng or not eng.GetCachePath or not Utils or not Utils.FileExists then return end

        local cacheDir = eng.GetCachePath()
        if not cacheDir then return end
        if not Utils:FileExists(cacheDir .. "autorift.on") then
            return
        end

        local nowSec = math.floor(nowMs / 1000)
        if GameTimer and GameTimer.ServerTimeSec then
            nowSec = tonumber(GameTimer:ServerTimeSec()) or nowSec
        end

        local claimEn  = true
        local pushEn   = Utils:FileExists(cacheDir .. "autorift_push.on")
        local maxStage = 500
        local retrySec = 300

        if io and io.open then
            local fc = io.open(cacheDir .. "autorift_cfg.txt", "r")
            if fc then
                local raw = fc:read("*a") or ""
                fc:close()
                for line in string.gmatch(raw, "[^\r\n]+") do
                    local k, v = string.match(line, "^([A-Z_]+)=(.+)$")
                    if k == "CLAIM" then
                        claimEn = (v == "1")
                    elseif k == "PUSH" then
                        if v == "0" then pushEn = false end
                    elseif k == "MAX_STAGE" then
                        maxStage = tonumber(v) or 500
                    elseif k == "RETRY_SEC" then
                        retrySec = tonumber(v) or 300
                    end
                end
            end
        end

        if not self._riftStat then
            self._riftStat = { wins = 0, hangup = 0, state = "IDLE", lastStatMs = 0 }
        end
        local st = self._riftStat
        local startLv = (self.GetRiftStartLevel and tonumber(self:GetRiftStartLevel())) or 8000
        local inScen = (ScenarioMgr and ScenarioMgr.IsInScenarioMode and ScenarioMgr:IsInScenarioMode()) or false

        -- =====================================================================
        -- CASE 1: Inside Scenario Mode (Driving Con Duong Bao Thu Dungeon!)
        -- =====================================================================
        if inScen then
            if not (ScenarioMgr.IsRiftStage and ScenarioMgr:IsRiftStage()) then
                return
            end
            local curCfgId = tonumber(ScenarioMgr.currentCfgId) or (startLv + 1)
            local stgNum = math.max(1, curCfgId - startLv)
            self.autoRiftWait = 1000

            local defUi = UIObjectManager and UIObjectManager.GetUIObject and UIObjectManager:GetUIObject("CanyonLevelDefeatPage")
            if defUi and defUi.IsOpen and defUi:IsOpen() then
                if not self._defSeenMs then
                    self._defSeenMs = nowMs
                    return
                end
                if (nowMs - self._defSeenMs) < 1200 then return end
                self._defSeenMs = nil
                self.autoRiftCooldownUntil = nowSec + math.max(60, retrySec)
                st.state = "COOLDOWN|" .. tostring(stgNum)
                if GameServerLog then
                    GameServerLog("AutoFogRift", "DEFEAT", tostring(stgNum), tostring(retrySec))
                end
                if ScenarioMgr.ExitRiftScenarioFromDefeatPage then
                    pcall(ScenarioMgr.ExitRiftScenarioFromDefeatPage, ScenarioMgr)
                else
                    if UIHelper and UIHelper.CloseUI and defUi.GetName then
                        pcall(UIHelper.CloseUI, UIHelper, defUi:GetName(), nil, { animation = false })
                    end
                    if ScenarioMgr.ExitScenarioMode then
                        pcall(ScenarioMgr.ExitScenarioMode, ScenarioMgr)
                    end
                end
                if GameServerLog then
                    GameServerLog("AutoFogRiftStat", tostring(stgNum) .. "|" .. tostring(maxStage), tostring(st.wins or 0) .. "|" .. tostring(st.hangup or 0), st.state)
                end
                return
            else
                self._defSeenMs = nil
            end

            local vicUi = UIObjectManager and UIObjectManager.GetUIObject and UIObjectManager:GetUIObject("CanyonLevelVictoryPage")
            if vicUi and vicUi.IsOpen and vicUi:IsOpen() then
                if not self._vicSeenMs then
                    self._vicSeenMs = nowMs
                    return
                end
                if (nowMs - self._vicSeenMs) < 1400 then return end
                self._vicSeenMs = nil

                if self._lastWinCfgId ~= curCfgId then
                    self._lastWinCfgId = curCfgId
                    st.wins = (st.wins or 0) + 1
                    if GameServerLog then
                        GameServerLog("AutoFogRift", "WIN", tostring(stgNum), tostring(st.wins))
                    end
                end

                local allPassed = (ScenarioData and ScenarioData.RiftScenarioInfo and ScenarioData.RiftScenarioInfo.IsAllPassed) or false
                if not pushEn or stgNum >= maxStage or allPassed then
                    st.state = allPassed and "ALL_PASSED" or ("REACHED_MAX|" .. tostring(stgNum))
                    if UIHelper and UIHelper.CloseUI and vicUi.GetName then
                        pcall(UIHelper.CloseUI, UIHelper, vicUi:GetName(), nil, { animation = false })
                    end
                    if ScenarioMgr.ExitScenarioMode then
                        pcall(ScenarioMgr.ExitScenarioMode, ScenarioMgr)
                    end
                else
                    local nextCfgId = curCfgId + 1
                    st.state = "NEXT_STAGE|" .. tostring(stgNum + 1)
                    if vicUi.DisableRewardList then
                        pcall(vicUi.DisableRewardList, vicUi)
                    end
                    if UIHelper and UIHelper.CloseUI and vicUi.GetName then
                        pcall(UIHelper.CloseUI, UIHelper, vicUi:GetName(), nil, { animation = false })
                    end
                    if ScenarioData then
                        ScenarioData.IsOpenAutoNextLevel = false
                    end
                    if ScenarioMgr.StartScenario then
                        pcall(ScenarioMgr.StartScenario, ScenarioMgr, nextCfgId, nil, function() end)
                    end
                end
                if GameServerLog then
                    GameServerLog("AutoFogRiftStat", tostring(stgNum) .. "|" .. tostring(maxStage), tostring(st.wins or 0) .. "|" .. tostring(st.hangup or 0), st.state)
                end
                return
            else
                self._vicSeenMs = nil
            end

            local hud = UIObjectManager and UIObjectManager.GetUIObject and UIObjectManager:GetUIObject("CanyonLevelHUD")
            if hud and hud.IsOpen and hud:IsOpen() then
                local mode = tonumber(hud.m_curShowMode) or 0
                if mode == 1 then
                    st.state = "DEPLOYING|" .. tostring(stgNum)
                    if self._prepCfgId ~= curCfgId then
                        self._prepCfgId = curCfgId
                        self._prepSeenMs = nowMs
                        if hud.AutoSetTroop then pcall(hud.AutoSetTroop, hud) end
                        return
                    end
                    if (nowMs - (self._prepSeenMs or nowMs)) >= 900 and (not self._landMs or (nowMs - self._landMs) >= 3500) then
                        self._landMs = nowMs
                        if hud.AutoSetTroop then pcall(hud.AutoSetTroop, hud) end
                        if ScenarioMgr.DoLandDungeonMap then
                            pcall(ScenarioMgr.DoLandDungeonMap, ScenarioMgr)
                            if GameServerLog then
                                GameServerLog("AutoFogRift", "BATTLE", tostring(stgNum), "")
                            end
                        end
                    end
                elseif mode == 2 then
                    st.state = "IN_BATTLE|" .. tostring(stgNum)
                    if self._battleCfgId ~= curCfgId then
                        self._battleCfgId = curCfgId
                        self._battleStartMs = nowMs
                    end
                    if self._buffCfgId ~= curCfgId then
                        self._buffCfgId = curCfgId
                        if self.AutoCastSkillReq then pcall(self.AutoCastSkillReq, self, true) end
                        if self.SpeedUpRiftScenarioReq then pcall(self.SpeedUpRiftScenarioReq, self, 2) end
                        hud.m_isAuto = true
                        hud.m_isSpeedUp = true
                    end
                    -- Anti-hang watchdog: if a Rift battle stalls > 75s without Victory/Defeat, exit cleanly to City!
                    local bElapsed = nowMs - (self._battleStartMs or nowMs)
                    if bElapsed >= 75000 then
                        self._battleCfgId = nil
                        self._battleStartMs = nil
                        self.autoRiftCooldownUntil = nowSec + math.max(90, retrySec)
                        st.state = "TIMEOUT_EXIT|" .. tostring(stgNum)
                        if GameServerLog then
                            GameServerLog("AutoFogRift", "TIMEOUT_EXIT", tostring(stgNum), tostring(math.floor(bElapsed / 1000)) .. "s")
                        end
                        if ScenarioMgr.ExitScenarioMode then
                            pcall(ScenarioMgr.ExitScenarioMode, ScenarioMgr)
                        end
                        return
                    end
                end
            else
                st.state = "LOADING_STAGE|" .. tostring(stgNum)
            end

            if not st.lastStatMs or (nowMs - st.lastStatMs) >= 5000 then
                st.lastStatMs = nowMs
                if GameServerLog then
                    GameServerLog("AutoFogRiftStat", tostring(stgNum) .. "|" .. tostring(maxStage), tostring(st.wins or 0) .. "|" .. tostring(st.hangup or 0), st.state)
                end
            end
            return
        end

        -- =====================================================================
        -- CASE 2: Outside Scenario Mode (City / World Map: Sync Info, Claim AFK
        --         Rewards & Enter Con Duong Bao Thu if PUSH == 1!)
        -- =====================================================================
        self.autoRiftWait = 3500
        if not CityBuildHandler or not CityBuildHandler.GetMyCityLevel or CityBuildHandler:GetMyCityLevel() < 2 then
            return
        end

        local info = ScenarioData and ScenarioData.RiftScenarioInfo
        if (not info or not self._riftSyncMs or (nowMs - self._riftSyncMs) >= 60000) and self.ReqGetRiftScenarioInfo then
            self._riftSyncMs = nowMs
            pcall(self.ReqGetRiftScenarioInfo, self, false, false)
        end
        if not info then return end

        local curLvId = tonumber(info.CurLevel) or (startLv + 1)
        local curStage = math.max(1, curLvId - startLv)

        -- 2a. Auto Claim AFK Hangup Chest & Direct Stage Rewards
        if claimEn then
            if curLvId > (startLv + 1) and self.ReqGetRiftScenarioHangupReward then
                local hStart = tonumber(info.HangUpStartTime) or 0
                local minInt = tonumber(info.HangUpGetRewardMinInterval) or 600
                local redNum = (self.GetRiftScenarioReddotNum and tonumber(self:GetRiftScenarioReddotNum())) or 0
                local canHangup = (redNum > 0) or (hStart > 0 and (nowSec - hStart) >= math.max(300, minInt))
                if canHangup and (not _G.__rok_rift_hangup_ms or _G.__rok_rift_hangup_ms < nowMs) then
                    _G.__rok_rift_hangup_ms = nowMs + 90000
                    pcall(self.ReqGetRiftScenarioHangupReward, self)
                    st.hangup = (st.hangup or 0) + 1
                    st.state = "CLAIM_AFK|" .. tostring(curStage)
                    if GameServerLog then
                        GameServerLog("AutoFogRift", "HANGUP", tostring(curStage), tostring(st.hangup))
                    end
                end
            end
            if self.HasAnyDirectReward and self.GetScenarioRewardReq then
                local okDr, hasDr = pcall(self.HasAnyDirectReward, self)
                if okDr and hasDr and (not self._directRwdMs or self._directRwdMs < nowMs) then
                    self._directRwdMs = nowMs + 60000
                    pcall(self.GetScenarioRewardReq, self, 0, true, function() end)
                    st.hangup = (st.hangup or 0) + 1
                    if GameServerLog then
                        GameServerLog("AutoFogRift", "STAGE_REWARD", tostring(curStage), "")
                    end
                end
            end
        end

        -- 2b. Auto Enter Con Duong Bao Thu Stage if PUSH == 1
        if pushEn then
            if info.IsAllPassed then
                st.state = "ALL_PASSED|" .. tostring(curStage)
            elseif info.IsClosed then
                st.state = "CLOSED|" .. tostring(curStage)
            elseif curStage > maxStage then
                st.state = "REACHED_MAX|" .. tostring(curStage)
            elseif self.autoRiftCooldownUntil and nowSec < self.autoRiftCooldownUntil then
                st.state = "WAIT_RETRY|" .. tostring(self.autoRiftCooldownUntil - nowSec) .. "s"
            else
                local ownedHeroes = (HeroHandler and HeroHandler.GetOwnedHeroNum and tonumber(HeroHandler:GetOwnedHeroNum())) or 0
                local sState = ScenarioData and tonumber(ScenarioData.ScenarioState)
                local stateReady = (not sState) or (sState == ScenarioData.STATE_NONE) or (sState == ScenarioData.STATE_NORMAL)
                if ownedHeroes > 0 and stateReady and ScenarioMgr and ScenarioMgr.StartScenario and (not self._enterMs or (nowMs - self._enterMs) >= 8000) then
                    self._enterMs = nowMs
                    if self.SaveRiftScenarioLocalData then
                        pcall(self.SaveRiftScenarioLocalData, self, {
                            HasTriggeredFirstLevelTut = true,
                            HasTriggeredAutoSkill = true,
                            HasTriggeredSpeedUp = true,
                            IsAutoSkill = true,
                            IsSpeedUp = true
                        })
                    end
                    if ScenarioData then
                        ScenarioData.IsOpenAutoNextLevel = false
                    end
                    st.state = "ENTERING|" .. tostring(curStage)
                    pcall(ScenarioMgr.StartScenario, ScenarioMgr, curLvId, nil, function() end)
                    if GameServerLog then
                        GameServerLog("AutoFogRift", "START", tostring(curStage), tostring(curLvId))
                    end
                end
            end
        else
            st.state = "AFK_ONLY|" .. tostring(curStage)
        end

        if not st.lastStatMs or (nowMs - st.lastStatMs) >= 8000 then
            st.lastStatMs = nowMs
            if GameServerLog then
                GameServerLog("AutoFogRiftStat", tostring(curStage) .. "|" .. tostring(maxStage), tostring(st.wins or 0) .. "|" .. tostring(st.hangup or 0), st.state)
            end
        end
    end)
end
""", '@SH_AutoRiftTick.lua')
    p_scen_tick['src'] = scen_src

    scen_idx_tick = len(scen_top['protos']); scen_top['protos'].append(p_scen_tick)
    k_scen_self = add_const(scen_top, 'ScenarioHandler')
    k_scen_tick = add_const(scen_top, 'AutoRiftTick')

    r_sb = max(scen_top['stack'], 17)
    scen_base_code  = scen_top['code'][:-1]
    scen_base_lines = scen_top['lines'][:-1]
    scen_last_ln    = scen_top['lines'][-1]
    scen_tail = [
        ABx('GETGLOBAL', r_sb,     k_scen_self),
        ABx('LOADK',     r_sb + 1, k_scen_tick),
        ABx('CLOSURE',   r_sb + 2, scen_idx_tick),
        ABC('SETTABLE',  r_sb,     r_sb + 1, r_sb + 2),
        ABC('RETURN',    0, 1, 0),
    ]
    scen_top['code']  = scen_base_code + scen_tail
    scen_top['lines'] = scen_base_lines + [scen_last_ln] * len(scen_tail)
    scen_top['stack'] = r_sb + 5
    for loc in scen_top['locs']:
        if loc[2] >= len(scen_base_code):
            loc[2] = len(scen_top['code']) - 1

    patched_scen = encode_ls(scen_top, scen_r.header, 'ScenarioHandler.ls', len(raw_scen))
    return patched_tech, patched_hero, patched_scen