# ==============================================================================
# PATCH MODULE 09: AllianceBuildHandler.ls (100% Background Auto Alliance Build)
#   - Dispatches primary commander only to construct Alliance Flags, Fortresses,
#     and Alliance Resource Centers (Mines) within configured radius (km)
#   - Enables SetStayAfterBuild(true) on Alliance Mine construction so troops
#     remain inside to gather after construction completes
#   - Supports Auto Place Alliance Mine at exact (X, Y) and MineType
#   - 0-Gem / 0-Popup / 0-Mouse-Hijack Guarantee
# ==============================================================================
from .core_codec import (
    crypt_ls, Reader, add_const, compile_lua_proto, encode_ls, ABC, ABx
)


def build_alliance_build_patch(raw_abh):
    abh_dec = crypt_ls(raw_abh, 'AllianceBuildHandler.ls', encrypt=False)
    abh_r = Reader(abh_dec)
    abh_top = abh_r.proto()
    abh_src = abh_top['src']

    p_ab_ack = compile_lua_proto(r"""
return function(self, code)
    if not self then return end
    local nowMs = (GameTimer and GameTimer.ServerTime and tonumber((GameTimer:ServerTime()))) or 0
    local pendCid = self._abPendingCharId
    self._abPendingHeroId = nil
    self._abPendingCharId = nil
    self._abPendingTs = nil

    local numCode = tonumber(code)
    local isOk = false
    if error_pb and error_pb.OK ~= nil then
        local okNum = tonumber(error_pb.OK)
        isOk = (code == error_pb.OK) or (okNum ~= nil and numCode ~= nil and numCode == okNum)
    else
        isOk = (numCode == 0) or (numCode == 1)
    end

    if GameServerLog then
        GameServerLog("AutoFogAlliBuildAck", tostring(code), isOk and "1" or "0", tostring(pendCid or ""))
    end

    if isOk then
        self._abDispatchCnt = (tonumber(self._abDispatchCnt) or 0) + 1
        self._abWaitMs = 2400
    else
        if pendCid ~= nil then
            if type(self._alliBuildBadTargets) ~= "table" then self._alliBuildBadTargets = {} end
            self._alliBuildBadTargets[tostring(pendCid)] = nowMs + 45000
        end
        self._abWaitMs = (numCode == 164) and 4500 or 2200
    end
end
""", '@ABH_OnAutoAllianceBuildDispatchAck.lua')
    p_ab_ack['src'] = abh_src

    p_ab_mack = compile_lua_proto(r"""
return function(self, charId)
    if not self then return end
    local nowMs = (GameTimer and GameTimer.ServerTime and tonumber((GameTimer:ServerTime()))) or 0
    local cidStr = (charId ~= nil and charId ~= false) and tostring(charId) or ""
    local isOk = (cidStr ~= "" and cidStr ~= "0")

    local meta = type(self._abPendingMineMeta) == "table" and self._abPendingMineMeta or {}
    local mType = tostring(meta.mineType or "")
    local tx = tostring(meta.tx or 0)
    local ty = tostring(meta.ty or 0)
    self._abPendingMineMeta = nil

    if isOk then
        self._abPlaceCnt = (tonumber(self._abPlaceCnt) or 0) + 1
        self._abLastCreateAttemptMs = nowMs
        self._abCreateErrUntilMs = 0
        if self.AllianceMineListReq then
            pcall(self.AllianceMineListReq, self)
        end
    else
        self._abCreateErrUntilMs = nowMs + 30000
    end

    if GameServerLog then
        GameServerLog("AutoFogAlliBuildMineAck", isOk and cidStr or "0", isOk and "1" or "0", mType .. "|" .. tx .. "," .. ty)
    end
end
""", '@ABH_OnAutoAllianceMineCreateAck.lua')
    p_ab_mack['src'] = abh_src

    p_ab_tick = compile_lua_proto(r"""
return function(self, curTime)
    if not self then return end
    if _G.__rok_tasks_paused or _G.__rok_pending_role_switch then return end
    if not GameLoadingMgr or GameLoadingMgr.isLogicLoadingPhaseEnd ~= true then return end
    if TutorialMgr and TutorialMgr.IsInFTE and TutorialMgr:IsInFTE() then return end

    local nowMs = tonumber(curTime) or 0
    if nowMs <= 0 and GameTimer and GameTimer.ServerTime then
        nowMs = tonumber((GameTimer:ServerTime())) or 0
    end
    if nowMs <= 0 then return end

    local waitMs = tonumber(self._abWaitMs) or 2200
    local prevTick = tonumber(self._abTickMs) or 0
    if prevTick > 0 and nowMs >= prevTick and (nowMs - prevTick) < waitMs then
        return
    end
    self._abTickMs = nowMs
    self._abWaitMs = 2200

    local curPid = (UserHandler and UserHandler.GetPlayerId and tostring(UserHandler:GetPlayerId() or "")) or ""
    if curPid ~= "" and self._abPid ~= curPid then
        self._abPid = curPid
        self._alliBuildBadTargets = {}
        self._abPendingHeroId = nil
        self._abPendingCharId = nil
        self._abPendingTs = nil
        self._abPendingMineMeta = nil
        self._abLastCreateAttemptMs = 0
        self._abCreateErrUntilMs = 0
        self._abLastListSyncMs = 0
        self._abLastStatMs = 0
        self._abLastStatSig = nil
    end

    if not eng or not eng.GetCachePath or not Utils or not Utils.FileExists then return end
    local cacheDir = eng.GetCachePath()
    if type(cacheDir) ~= "string" or cacheDir == "" then return end
    local lastCh = string.sub(cacheDir, -1)
    if lastCh ~= "/" and lastCh ~= "\\" then cacheDir = cacheDir .. "/" end

    if not Utils:FileExists(cacheDir .. "autoalli_build.on") then
        self._alliBuildBadTargets = {}
        self._abPendingHeroId = nil
        self._abPendingCharId = nil
        self._abPendingTs = nil
        self._abPendingMineMeta = nil
        self._abLastCreateAttemptMs = 0
        self._abCreateErrUntilMs = 0
        return
    end

    local function isObj(v)
        local tv = type(v)
        return tv == "table" or tv == "userdata"
    end

    -- 1. Parse autoalli_build_cfg.txt
    local cfg = {
        BUILD_FLAG = 1,
        FLAG_TROOPS = 0,
        BUILD_FORTRESS = 1,
        FORTRESS_TROOPS = 0,
        BUILD_MINE = 1,
        MINE_TROOPS = 0,
        AUTO_BUILD_MINE = 0,
        MINE_TYPE = "Stone",
        TARGET_X = 0,
        TARGET_Y = 0,
        USE_SIEGE_ONLY = 1,
        RADIUS_EN = 1,
        RADIUS_KM = 50,
        TROOP_SORT = "ASC",
        ALLOW_CREATE = 0,
    }
    if io and io.open then
        local fCfg = io.open(cacheDir .. "autoalli_build_cfg.txt", "r")
        if fCfg then
            for line in fCfg:lines() do
                local k, v = string.match(line, "^%s*([A-Z0-9_]+)%s*=%s*(.-)%s*$")
                if k and cfg[k] ~= nil then
                    if k == "MINE_TYPE" or k == "TROOP_SORT" then
                        cfg[k] = v
                    else
                        local nv = tonumber(v)
                        if nv ~= nil then cfg[k] = nv end
                    end
                end
            end
            fCfg:close()
        end
    end
    local sortOrder = (string.upper(tostring(cfg.TROOP_SORT or "ASC")) == "DESC") and "DESC" or "ASC"

    -- 2. Alliance & Construct Privilege Check
    local myAid = (UserHandler and UserHandler.GetAllianceId and tonumber((UserHandler:GetAllianceId()))) or 0
    local grade = 0
    local hasRank = false
    local hasPriv = false
    if myAid > 0 and AllianceHandler then
        if AllianceHandler.GetMemberInfo and UserHandler and UserHandler.GetPlayerId then
            local okMi, mInfo = pcall(AllianceHandler.GetMemberInfo, AllianceHandler, UserHandler:GetPlayerId())
            if okMi and type(mInfo) == "table" then
                grade = tonumber(mInfo.grade) or 0
                local lv4 = (const_pb and tonumber(const_pb.Lv4)) or 4
                if grade >= lv4 then hasRank = true end
            end
        end
        if AllianceHandler.IsHavePrivilege and AllianceData and AllianceData.Construct_Category ~= nil then
            local okPr, privRes = pcall(AllianceHandler.IsHavePrivilege, AllianceHandler, AllianceData.Construct_Category)
            if okPr and privRes == true then hasPriv = true end
        end
    end
    local canCreate = (hasRank or hasPriv)

    local function emitStat(cx, cy, flagCnt, fortCnt, mineCnt, openSlots, statusStr, force)
        if not GameServerLog then return end
        local sig = tostring(myAid) .. "|" .. (canCreate and "1" or "0") .. "|" .. tostring(grade) .. "|" .. tostring(statusStr) .. "|" .. tostring(openSlots)
        local lastMs = tonumber(self._abLastStatMs) or 0
        if (not force) and self._abLastStatSig == sig and lastMs > 0 and nowMs >= lastMs and (nowMs - lastMs) < 4000 then
            return
        end
        self._abLastStatMs = nowMs
        self._abLastStatSig = sig
        local p1 = tostring(myAid) .. "|" .. (canCreate and "1" or "0") .. "|" .. tostring(grade) .. "|" .. tostring(math.floor(cx or 0)) .. "," .. tostring(math.floor(cy or 0))
        local p2 = tostring(flagCnt or 0) .. "|" .. tostring(fortCnt or 0) .. "|" .. tostring(mineCnt or 0) .. "|" .. tostring(openSlots or 0)
        GameServerLog("AutoFogAlliBuildStat", p1, p2, tostring(statusStr or "IDLE"))
    end

    if myAid <= 0 then
        emitStat(0, 0, 0, 0, 0, 0, "NO_ALLIANCE", false)
        return
    end

    -- 3. Resolve local city coordinates (cx, cy)
    local cx, cy = nil, nil
    if WorldMapHandler and WorldMapHandler.GetMyCityId and WorldMapHandler.GetChar then
        local cid = WorldMapHandler:GetMyCityId()
        local cObj = cid and WorldMapHandler:GetChar(cid) or nil
        local cPos = type(cObj) == "table" and cObj.pos or nil
        if type(cPos) == "table" then
            cx = tonumber(cPos.x or cPos.X)
            cy = tonumber(cPos.y or cPos.Y)
        end
    end
    if (not cx or not cy) and CityBuildHandler then
        local mp = (CityBuildHandler.GetMyCityPos and CityBuildHandler:GetMyCityPos()) or nil
        if type(mp) ~= "table" and CityBuildHandler.GetMyCity then
            local mc = CityBuildHandler:GetMyCity()
            mp = type(mc) == "table" and mc.pos or nil
        end
        if type(mp) == "table" then
            local mx = tonumber(mp.x or mp.X)
            local my = tonumber(mp.y or mp.Y)
            if mx and my then
                cx, cy = mx, my
                if WorldMgr and WorldMgr.UpdateViewReq then
                    local lSync = tonumber(self._abLastCityViewMs) or 0
                    if lSync <= 0 or nowMs < lSync or (nowMs - lSync) >= 5000 then
                        self._abLastCityViewMs = nowMs
                        pcall(WorldMgr.UpdateViewReq, WorldMgr, mx, my, 1, true)
                    end
                end
            end
        end
    end
    if not cx or not cy then
        return
    end

    -- 4. Sync alliance building lists when empty or stale
    local flagList = (self.GetTerritoryFlagList and self:GetTerritoryFlagList()) or {}
    local buildList = (self.GetAllianceBuildList and self:GetAllianceBuildList()) or {}
    local mineList = (self.GetAllianceMineList and self:GetAllianceMineList()) or {}
    if type(flagList) ~= "table" then flagList = {} end
    if type(buildList) ~= "table" then buildList = {} end
    if type(mineList) ~= "table" then mineList = {} end

    local listsEmpty = (#flagList == 0 and #buildList == 0 and #mineList == 0)
    local lastListSync = tonumber(self._abLastListSyncMs) or 0
    local syncGap = listsEmpty and 15000 or 30000
    if lastListSync <= 0 or nowMs < lastListSync or (nowMs - lastListSync) >= syncGap then
        self._abLastListSyncMs = nowMs
        local function canSendApi(apiId)
            if not apiId or not NetMessageMgr or not NetMessageMgr.HasRequest then return true end
            return not NetMessageMgr:HasRequest(apiId)
        end
        if self.AllianceBuildingListReq and canSendApi(api_module and api_module.ApiAllianceBuildingListReq) then
            pcall(self.AllianceBuildingListReq, self)
        end
        if self.TerritoryFlagListReq and canSendApi(api_module and api_module.ApiTerritoryFlagListReq) then
            pcall(self.TerritoryFlagListReq, self)
        end
        if self.AllianceMineListReq and canSendApi(api_module and api_module.ApiAsMineListReq) then
            pcall(self.AllianceMineListReq, self)
        end
    end

    -- 5. Inspect active marches & open march slots
    local activeMarches = 0
    local busyCharIds = {}
    local busyCoords = {}
    local activeHeroSet = {}
    local myTroops = WorldMapHandler and WorldMapHandler.GetMyTroops and WorldMapHandler:GetMyTroops() or nil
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
                if type(v.heros) == "table" then
                    for hi = 1, #v.heros do
                        local hSub = v.heros[hi]
                        if type(hSub) == "table" and (hSub.heroId or hSub.HeroId) then
                            local sh = hSub.heroId or hSub.HeroId
                            activeHeroSet[sh] = true
                            if not hId then hId = sh end
                        end
                    end
                end
                local inHome = false
                if hId and HeroHandler and HeroHandler.IsHeroInHome then
                    inHome = (HeroHandler:IsHeroInHome(hId) == true)
                end
                if not inHome then
                    activeMarches = activeMarches + 1
                    local tgtCid = (type(v.target) == "table" and (v.target.charId or v.target.CharId)) or nil
                    local carCid = (type(v.carrier) == "table" and (v.carrier.charId or v.carrier.CharId)) or nil
                    local movCid = (type(v.moveTarget) == "table" and (v.moveTarget.charId or v.moveTarget.CharId)) or nil
                    if tgtCid then busyCharIds[tostring(tgtCid)] = true end
                    if carCid then busyCharIds[tostring(carCid)] = true end
                    if movCid then busyCharIds[tostring(movCid)] = true end
                    if v.targetId then busyCharIds[tostring(v.targetId)] = true end
                    if v.TargetId then busyCharIds[tostring(v.TargetId)] = true end
                    if v.charId then busyCharIds[tostring(v.charId)] = true end
                    local dstP = v.dstPos or v.targetPos or (type(v.target) == "table" and v.target.pos) or nil
                    if type(dstP) == "table" then
                        local dpx = tonumber(dstP.x or dstP.X)
                        local dpy = tonumber(dstP.y or dstP.Y)
                        if dpx and dpy then
                            busyCoords[tostring(math.floor(dpx + 0.5)) .. "," .. tostring(math.floor(dpy + 0.5))] = true
                        end
                    end
                end
            end
        end
    end
    local srvTroopCnt = (WorldMapData and type(WorldMapData.MyChars) == "table" and tonumber(WorldMapData.MyChars.TroopCount)) or 0
    if srvTroopCnt > activeMarches then activeMarches = srvTroopCnt end
    if CarriageHandler and CarriageHandler.GetCarriageNum then
        local cNum = tonumber((CarriageHandler:GetCarriageNum())) or 0
        if cNum > 0 then activeMarches = activeMarches + cNum end
    end
    local maxMarches = (WorldMapHandler and WorldMapHandler.GetTroopLimit and tonumber((WorldMapHandler:GetTroopLimit()))) or 1
    if maxMarches < 1 then maxMarches = 1 end
    local openSlots = math.max(0, maxMarches - activeMarches)

    -- 6. Auto Place Alliance Resource Center (when enabled, allowed, & #mineList == 0)
    local placeIssue = nil
    if cfg.AUTO_BUILD_MINE == 1 and cfg.ALLOW_CREATE == 1 and #mineList == 0 then
        local tx = math.floor(tonumber(cfg.TARGET_X) or 0)
        local ty = math.floor(tonumber(cfg.TARGET_Y) or 0)
        if not ((tx > 0 or ty > 0) and tx >= 0 and tx <= 1200 and ty >= 0 and ty <= 1200) then
            placeIssue = "NO_COORD"
        elseif not canCreate then
            placeIssue = "NO_PRIVILEGE"
        else
            local lastCreate = tonumber(self._abLastCreateAttemptMs) or 0
            local errUntil = tonumber(self._abCreateErrUntilMs) or 0
            local cdOk = (lastCreate <= 0 or nowMs < lastCreate or (nowMs - lastCreate) >= 15000) and (nowMs >= errUntil)
            if cdOk and self.BuildAllianceBuildingReq and message_pb then
                local mTypeStr = tostring(cfg.MINE_TYPE or "")
                local mTypeMap = {
                    Food  = message_pb.AllianceFoodMine,
                    Wood  = message_pb.AllianceWoodMine,
                    Stone = message_pb.AllianceStoneMine,
                    Gold  = message_pb.AllianceGoldMine,
                }
                local buildType = mTypeMap[mTypeStr]
                if buildType ~= nil then
                    local buildNo = 1
                    if self.GetTerritoryMineConfigs then
                        local okCfgs, mineCfgs = pcall(self.GetTerritoryMineConfigs, self)
                        if okCfgs and type(mineCfgs) == "table" then
                            local foundCfg = false
                            for i = 1, #mineCfgs do
                                local cr = mineCfgs[i]
                                if isObj(cr) and cr.Type == buildType then
                                    buildNo = tonumber(cr.Num or cr.No) or 1
                                    foundCfg = true
                                    break
                                end
                            end
                            if not foundCfg then
                                for _, cr in pairs(mineCfgs) do
                                    if isObj(cr) and cr.Type == buildType then
                                        buildNo = tonumber(cr.Num or cr.No) or 1
                                        break
                                    end
                                end
                            end
                        end
                    end

                    local sx, sy = tx * 6.0, ty * 6.0
                    if UIHelper and UIHelper.ShowToRealPos then
                        local okR, rx, ry = pcall(UIHelper.ShowToRealPos, UIHelper, tx, ty)
                        if okR and isObj(rx) then
                            local vx = tonumber(rx.x or rx.X)
                            local vy = tonumber(rx.y or rx.Y)
                            if vx and vy then sx, sy = vx, vy end
                        elseif okR and tonumber(rx) and tonumber(ry) then
                            sx, sy = tonumber(rx), tonumber(ry)
                        end
                    end
                    local lx, ly = sx, sy
                    if KingdomGroupMgr and KingdomGroupMgr.ServerToLocalPos then
                        local okL, rlx, rly = pcall(KingdomGroupMgr.ServerToLocalPos, KingdomGroupMgr, sx, sy)
                        if okL and tonumber(rlx) and tonumber(rly) then
                            lx, ly = tonumber(rlx), tonumber(rly)
                        end
                    end
                    local sameSrv = true
                    local mySrvId = (UserHandler and UserHandler.GetServerId and UserHandler:GetServerId()) or nil
                    if mySrvId ~= nil and KingdomGroupMgr and KingdomGroupMgr.LocalToServerPos then
                        local okS, _, _, srvId = pcall(KingdomGroupMgr.LocalToServerPos, KingdomGroupMgr, lx, ly)
                        if okS and srvId ~= nil and srvId ~= mySrvId then
                            sameSrv = false
                        end
                    end

                    if sameSrv then
                        self._abLastCreateAttemptMs = nowMs
                        self._abPendingMineMeta = {
                            mineType = mTypeStr,
                            tx = tx,
                            ty = ty,
                        }
                        local okPlace = pcall(self.BuildAllianceBuildingReq, self, { x = lx, y = ly }, buildType, buildNo, function(charId)
                            if AllianceBuildHandler and AllianceBuildHandler.OnAutoAllianceMineCreateAck then
                                AllianceBuildHandler:OnAutoAllianceMineCreateAck(charId)
                            end
                        end)
                        if okPlace then
                            emitStat(cx, cy, #flagList, #buildList, #mineList, openSlots, "PLACED_MINE", true)
                            return
                        else
                            self._abPendingMineMeta = nil
                            self._abCreateErrUntilMs = nowMs + 30000
                        end
                    end
                end
            end
        end
    end

    -- 7. Prune bad-target cooldowns
    if type(self._alliBuildBadTargets) ~= "table" then self._alliBuildBadTargets = {} end
    local badMap = self._alliBuildBadTargets
    for bk, expMs in pairs(badMap) do
        if (tonumber(expMs) or 0) <= nowMs then
            badMap[bk] = nil
        end
    end

    local pendCid = (self._abPendingCharId ~= nil and (nowMs - (tonumber(self._abPendingTs) or 0)) < 8000) and tostring(self._abPendingCharId) or nil

    -- 8. Collect candidates from Flag / Fortress / Alliance Mine lists
    local function isConstructing(b)
        local bpRem = (type(b.buildProgress) == "table" and tonumber(b.buildProgress.remain)) or 0
        return (b.buildProgress ~= nil and bpRem > 0) or (b.active == false)
    end

    local rawCandidates = {}
    local destroyedState = message_pb and message_pb.Destroyed or nil

    if cfg.BUILD_FLAG == 1 then
        local flagType = message_pb and message_pb.AllianceFlag or nil
        local presetType = message_pb and message_pb.AlliancePresetFlag or nil
        for i = 1, #flagList do
            local b = flagList[i]
            if type(b) == "table" and b.charId ~= nil then
                local okType = (flagType == nil or b.buildType == flagType) and (presetType == nil or b.buildType ~= presetType)
                local notDestroyed = (destroyedState == nil or b.state ~= destroyedState)
                if okType and notDestroyed and isConstructing(b) then
                    rawCandidates[#rawCandidates + 1] = {
                        b = b,
                        kind = "FLAG",
                        configuredCap = math.max(0, math.floor(tonumber(cfg.FLAG_TROOPS) or 0)),
                        isMine = false,
                        isConstruct = true,
                        wantStay = false,
                    }
                end
            end
        end
    end

    if cfg.BUILD_FORTRESS == 1 then
        local fortType = message_pb and message_pb.AllianceFortress or nil
        local subFortType = message_pb and message_pb.AllianceSubFortress or nil
        for i = 1, #buildList do
            local b = buildList[i]
            if type(b) == "table" and b.charId ~= nil then
                local okType = (fortType ~= nil and b.buildType == fortType) or (subFortType ~= nil and b.buildType == subFortType)
                local notDestroyed = (destroyedState == nil or b.state ~= destroyedState)
                if okType and notDestroyed and isConstructing(b) then
                    rawCandidates[#rawCandidates + 1] = {
                        b = b,
                        kind = "FORT",
                        configuredCap = math.max(0, math.floor(tonumber(cfg.FORTRESS_TROOPS) or 0)),
                        isMine = false,
                        isConstruct = true,
                        wantStay = false,
                    }
                end
            end
        end
    end

    if cfg.BUILD_MINE == 1 then
        local foodMine = message_pb and message_pb.AllianceFoodMine or nil
        local woodMine = message_pb and message_pb.AllianceWoodMine or nil
        local stoneMine = message_pb and message_pb.AllianceStoneMine or nil
        local goldMine = message_pb and message_pb.AllianceGoldMine or nil
        for i = 1, #mineList do
            local b = mineList[i]
            if type(b) == "table" and b.charId ~= nil then
                local isMineType = false
                if self.IsAllianceMine then
                    local okM, mRes = pcall(self.IsAllianceMine, self, b.buildType)
                    if okM and mRes == true then isMineType = true end
                end
                if not isMineType and b.buildType ~= nil then
                    if (foodMine ~= nil and b.buildType == foodMine)
                        or (woodMine ~= nil and b.buildType == woodMine)
                        or (stoneMine ~= nil and b.buildType == stoneMine)
                        or (goldMine ~= nil and b.buildType == goldMine) then
                        isMineType = true
                    end
                end
                local notDestroyed = (destroyedState == nil or b.state ~= destroyedState)
                if isMineType and notDestroyed then
                    local mineCap = math.max(0, math.floor(tonumber(cfg.MINE_TROOPS) or 0))
                    if isConstructing(b) then
                        rawCandidates[#rawCandidates + 1] = {
                            b = b,
                            kind = "MINE",
                            configuredCap = mineCap,
                            isMine = true,
                            isConstruct = true,
                            wantStay = true,
                        }
                    elseif b.active == true
                        and (not b.buildProgress or (tonumber(b.buildProgress.remain) or 0) <= 0)
                        and type(b.mineCollectInfo) == "table"
                        and (tonumber(b.mineCollectInfo.remain) or 0) > 0 then
                        rawCandidates[#rawCandidates + 1] = {
                            b = b,
                            kind = "MINE_GATHER",
                            configuredCap = mineCap,
                            isMine = true,
                            isConstruct = false,
                            wantStay = false,
                        }
                    end
                end
            end
        end
    end

    -- 9. Filter by busy/cooldown & Radius (km)
    local eligible = {}
    local hadOutOfRadius = false
    for i = 1, #rawCandidates do
        local cand = rawCandidates[i]
        local b = cand.b
        local cidStr = tostring(b.charId)
        local pObj = b.pos
        if type(pObj) ~= "table" and WorldMapHandler and WorldMapHandler.GetChar then
            local ch = WorldMapHandler:GetChar(b.charId)
            if type(ch) == "table" then pObj = ch.pos end
        end
        local bx = type(pObj) == "table" and tonumber(pObj.x or pObj.X) or nil
        local by = type(pObj) == "table" and tonumber(pObj.y or pObj.Y) or nil
        if bx and by then
            local sx, sy = bx, by
            if KingdomGroupMgr and KingdomGroupMgr.LocalToServerPos then
                local okS, rsx, rsy = pcall(KingdomGroupMgr.LocalToServerPos, KingdomGroupMgr, bx, by)
                if okS and tonumber(rsx) and tonumber(rsy) then
                    sx, sy = tonumber(rsx), tonumber(rsy)
                end
            end
            local lKey = tostring(math.floor(bx + 0.5)) .. "," .. tostring(math.floor(by + 0.5))
            local sKey = tostring(math.floor(sx + 0.5)) .. "," .. tostring(math.floor(sy + 0.5))
            local isBusy = busyCharIds[cidStr] or (pendCid ~= nil and cidStr == pendCid) or busyCoords[lKey] or busyCoords[sKey]
            local isBad = (tonumber(badMap[cidStr]) or 0) > nowMs
            if not isBusy and not isBad then
                local rawKm = math.sqrt((bx - cx) * (bx - cx) + (by - cy) * (by - cy)) / 10.0
                if cfg.RADIUS_EN == 1 and cfg.RADIUS_KM > 0 and rawKm > cfg.RADIUS_KM then
                    hadOutOfRadius = true
                else
                    cand.bx = bx
                    cand.by = by
                    cand.sx = sx
                    cand.sy = sy
                    cand.rawKm = rawKm
                    eligible[#eligible + 1] = cand
                end
            end
        end
    end

    if #eligible == 0 then
        local stTag = hadOutOfRadius and "OUT_OF_RADIUS" or (placeIssue or "IDLE")
        emitStat(cx, cy, #flagList, #buildList, #mineList, openSlots, stTag, false)
        return
    end

    if #eligible > 1 then
        table.sort(eligible, function(a, b)
            if a.isConstruct ~= b.isConstruct then return a.isConstruct end
            if a.rawKm ~= b.rawKm then return a.rawKm < b.rawKm end
            return tostring(a.b.charId) < tostring(b.b.charId)
        end)
    end

    if openSlots <= 0 then
        emitStat(cx, cy, #flagList, #buildList, #mineList, openSlots, "SLOTS_FULL", false)
        return
    end

    -- 10. Select 1 idle primary commander (primary commander only)
    local sentHeros = (HeroHandler and HeroHandler.GetAllSendHeros and HeroHandler:GetAllSendHeros()) or nil
    if type(sentHeros) ~= "table" then sentHeros = {} end
    local pendHero = (self._abPendingHeroId and (nowMs - (tonumber(self._abPendingTs) or 0)) < 8000) and self._abPendingHeroId or nil

    local heroSrc = nil
    if HeroHandler then
        if type(HeroHandler.Heros) == "table" and next(HeroHandler.Heros) ~= nil then
            heroSrc = HeroHandler.Heros
        elseif HeroHandler.GetHeros then
            local okH, hTbl = pcall(HeroHandler.GetHeros, HeroHandler)
            if okH and type(hTbl) == "table" and next(hTbl) ~= nil then heroSrc = hTbl end
        end
        if not heroSrc and HeroHandler.GetAllHero then
            local okH, hTbl = pcall(HeroHandler.GetAllHero, HeroHandler)
            if okH and type(hTbl) == "table" and next(hTbl) ~= nil then heroSrc = hTbl end
        end
    end

    local bestHero = nil
    if type(heroSrc) == "table" then
        for _, ho in pairs(heroSrc) do
            local hid = type(ho) == "table" and (ho.Id or ho.id or ho.HeroId or ho.heroId) or nil
            if hid and not sentHeros[hid] and not activeHeroSet[hid] and hid ~= pendHero then
                local locked = HeroHandler.IsHeroLocked and (HeroHandler:IsHeroLocked(hid) == true)
                local atHome = (not HeroHandler.IsHeroInHome) or (HeroHandler:IsHeroInHome(hid) == true)
                if (not locked) and atHome then
                    local rawCap = nil
                    if HeroHandler.GetHeroLeadershipWithVice then
                        local okCap, capV = pcall(HeroHandler.GetHeroLeadershipWithVice, HeroHandler, hid, nil, false, true)
                        if okCap then rawCap = tonumber(capV) end
                    end
                    if (not rawCap or rawCap <= 0) and HeroHandler.GetHeroLeadership then
                        local okL, lObj = pcall(HeroHandler.GetHeroLeadership, HeroHandler, hid, true)
                        if okL and type(lObj) == "table" then
                            rawCap = tonumber(lObj.totalValue)
                        elseif okL and type(lObj) == "number" then
                            rawCap = lObj
                        end
                    end
                    local cap = (rawCap and rawCap > 0) and rawCap or 10000
                    if not bestHero or cap > bestHero.cap or (cap == bestHero.cap and (tonumber(hid) or 0) < (tonumber(bestHero.id) or 0)) then
                        bestHero = { id = hid, cap = cap }
                    end
                end
            end
        end
    end

    if not bestHero then
        emitStat(cx, cy, #flagList, #buildList, #mineList, openSlots, "NO_HERO", false)
        return
    end

    -- 11. Select valid troops (Siege-only filter if USE_SIEGE_ONLY == 1, sorted ASC or DESC)
    local rawUnits = TrainingHandler and TrainingHandler.GetAllUnit and TrainingHandler:GetAllUnit() or nil
    if type(rawUnits) ~= "table" or #rawUnits == 0 then
        emitStat(cx, cy, #flagList, #buildList, #mineList, openSlots, (cfg.USE_SIEGE_ONLY == 1) and "NO_SIEGE_TROOPS" or "NO_TROOPS", false)
        return
    end

    local uCands = {}
    local siegeBld = const_pb and const_pb.SiegeWorkshop or nil
    local siegeType = (UnitType and tonumber(UnitType.Siege)) or 4
    local siegeIdSet = {}
    if siegeBld ~= nil and TrainingHandler and TrainingHandler.GetUnitsForBuild then
        local okSb, sbUnits = pcall(TrainingHandler.GetUnitsForBuild, TrainingHandler, siegeBld)
        if okSb and type(sbUnits) == "table" then
            for si = 1, #sbUnits do
                local su = sbUnits[si]
                if isObj(su) and su.unitId ~= nil then
                    siegeIdSet[su.unitId] = true
                end
            end
        end
    end

    for i = 1, #rawUnits do
        local u = rawUnits[i]
        if isObj(u) and u.unitId then
            local uc = math.floor(tonumber(u.unitCount) or 0)
            if uc > 0 then
                local uData = TrainingHandler.GetUnitData and TrainingHandler:GetUnitData(u.unitId) or nil
                local isSiege = (siegeIdSet[u.unitId] == true)
                local tier = 1
                if isObj(uData) then
                    local okF, bType, uType, uTier = pcall(function()
                        return uData.BuildingType, uData.Type, uData.Tier
                    end)
                    if okF then
                        if not isSiege then
                            isSiege = ((siegeBld ~= nil and bType == siegeBld) or (tonumber(uType) == siegeType))
                        end
                        tier = tonumber(uTier) or 1
                    end
                end
                if cfg.USE_SIEGE_ONLY ~= 1 or isSiege then
                    uCands[#uCands + 1] = {
                        unitId = u.unitId,
                        unitCount = uc,
                        isSiege = isSiege,
                        tier = tier,
                    }
                end
            end
        end
    end

    if #uCands == 0 then
        emitStat(cx, cy, #flagList, #buildList, #mineList, openSlots, (cfg.USE_SIEGE_ONLY == 1) and "NO_SIEGE_TROOPS" or "NO_TROOPS", false)
        return
    end

    if #uCands > 1 then
        table.sort(uCands, function(a, b)
            if a.tier ~= b.tier then
                if sortOrder == "DESC" then
                    return a.tier > b.tier
                end
                return a.tier < b.tier
            end
            if a.isSiege ~= b.isSiege then return a.isSiege end
            if sortOrder == "DESC" then
                return (tonumber(a.unitId) or 0) > (tonumber(b.unitId) or 0)
            end
            return (tonumber(a.unitId) or 0) < (tonumber(b.unitId) or 0)
        end)
    end

    local picked = eligible[1]
    local effectiveMax = bestHero.cap
    if type(picked.b.buildProgress) == "table" then
        local dLim = tonumber(picked.b.buildProgress.dispatchLimit)
        if dLim and dLim > 0 then
            effectiveMax = math.min(effectiveMax, dLim)
        end
    end
    local targetCap = (picked.configuredCap <= 0) and effectiveMax or math.min(picked.configuredCap, effectiveMax)

    local sendUnits = {}
    local totalSelected = 0
    for i = 1, #uCands do
        local remCap = targetCap - totalSelected
        if remCap <= 0 then break end
        local uc = uCands[i]
        local take = math.min(uc.unitCount, remCap)
        if take > 0 then
            sendUnits[#sendUnits + 1] = { unitId = uc.unitId, unitCount = take }
            totalSelected = totalSelected + take
        end
    end

    if totalSelected <= 0 or not WorldMgr or not WorldMgr.DispatchTroopReq then
        emitStat(cx, cy, #flagList, #buildList, #mineList, openSlots, "NO_TROOPS", false)
        return
    end

    -- 12. Dispatch march with StayAfterBuild handling
    self._abPendingHeroId = bestHero.id
    self._abPendingCharId = picked.b.charId
    self._abPendingTs = nowMs

    local dstPos = { x = picked.sx, y = picked.sy }
    local cb = function(code)
        if AllianceBuildHandler and AllianceBuildHandler.OnAutoAllianceBuildDispatchAck then
            AllianceBuildHandler:OnAutoAllianceBuildDispatchAck(code)
        end
    end

    local troopTag = nil
    if UIDataWorldMapMgr and UIDataWorldMapMgr.GetCurCreateTroopTag then
        local okTag, tVal = pcall(UIDataWorldMapMgr.GetCurCreateTroopTag, UIDataWorldMapMgr)
        if okTag and type(tVal) == "string" and tVal ~= "" then
            troopTag = tVal
        end
    end

    local okDispatch = false
    if picked.isMine and picked.isConstruct then
        if WorldMapHandler and WorldMapHandler.SetStayAfterBuild then
            pcall(WorldMapHandler.SetStayAfterBuild, WorldMapHandler, true)
        end
        okDispatch = pcall(WorldMgr.DispatchTroopReq, WorldMgr, { [1] = bestHero.id }, sendUnits, troopTag, dstPos, picked.b.charId, false, nil, nil, cb, nil, nil, nil, true)
        if WorldMapHandler and WorldMapHandler.SetStayAfterBuild then
            pcall(WorldMapHandler.SetStayAfterBuild, WorldMapHandler, false)
        end
    elseif picked.isConstruct then
        if WorldMapHandler and WorldMapHandler.SetStayAfterBuild then
            pcall(WorldMapHandler.SetStayAfterBuild, WorldMapHandler, false)
        end
        okDispatch = pcall(WorldMgr.DispatchTroopReq, WorldMgr, { [1] = bestHero.id }, sendUnits, troopTag, dstPos, picked.b.charId, false, nil, nil, cb, nil, nil, nil, true)
    else
        if WorldMapHandler and WorldMapHandler.SetStayAfterBuild then
            pcall(WorldMapHandler.SetStayAfterBuild, WorldMapHandler, false)
        end
        okDispatch = pcall(WorldMgr.DispatchTroopReq, WorldMgr, { [1] = bestHero.id }, sendUnits, troopTag, dstPos, picked.b.charId, false, nil, nil, cb)
    end

    if okDispatch then
        local tx = math.floor(picked.sx / 6.0 + 0.5)
        local ty = math.floor(picked.sy / 6.0 + 0.5)
        if UIHelper and UIHelper.RealToShowPos then
            local okT, rtx, rty = pcall(UIHelper.RealToShowPos, UIHelper, picked.sx, picked.sy)
            if okT and isObj(rtx) then
                local vx = tonumber(rtx.x or rtx.X)
                local vy = tonumber(rtx.y or rtx.Y)
                if vx and vy then
                    tx = math.floor(vx + 0.5)
                    ty = math.floor(vy + 0.5)
                end
            elseif okT and tonumber(rtx) and tonumber(rty) then
                tx = math.floor(tonumber(rtx) + 0.5)
                ty = math.floor(tonumber(rty) + 0.5)
            end
        end
        local kmStr = string.format("%.1f", picked.rawKm)
        if GameServerLog then
            GameServerLog(
                "AutoFogAlliBuild",
                picked.kind,
                tostring(picked.b.charId) .. "|" .. tostring(bestHero.id) .. "|" .. tostring(math.floor(totalSelected)) .. "|" .. (picked.wantStay and "1" or "0"),
                tostring(tx) .. "," .. tostring(ty) .. "|" .. kmStr
            )
        end
        emitStat(cx, cy, #flagList, #buildList, #mineList, math.max(0, openSlots - 1), "DISPATCHED", true)
    else
        self._abPendingHeroId = nil
        self._abPendingCharId = nil
        self._abPendingTs = nil
    end
end
""", '@ABH_AutoAllianceBuildTick.lua')
    p_ab_tick['src'] = abh_src

    abh_idx_ack = len(abh_top['protos'])
    abh_top['protos'].append(p_ab_ack)
    abh_idx_mack = len(abh_top['protos'])
    abh_top['protos'].append(p_ab_mack)
    abh_idx_tick = len(abh_top['protos'])
    abh_top['protos'].append(p_ab_tick)

    k_abh_self = add_const(abh_top, 'AllianceBuildHandler')
    k_abh_ack  = add_const(abh_top, 'OnAutoAllianceBuildDispatchAck')
    k_abh_mack = add_const(abh_top, 'OnAutoAllianceMineCreateAck')
    k_abh_tick = add_const(abh_top, 'AutoAllianceBuildTick')

    r_sb = max(abh_top['stack'], 10)
    abh_base_code  = abh_top['code'][:-1]
    abh_base_lines = abh_top['lines'][:-1]
    abh_last_ln    = abh_top['lines'][-1]
    abh_tail = [
        ABx('GETGLOBAL', r_sb,     k_abh_self),
        ABx('LOADK',     r_sb + 1, k_abh_ack),
        ABx('CLOSURE',   r_sb + 2, abh_idx_ack),
        ABC('SETTABLE',  r_sb,     r_sb + 1, r_sb + 2),
        ABx('LOADK',     r_sb + 1, k_abh_mack),
        ABx('CLOSURE',   r_sb + 2, abh_idx_mack),
        ABC('SETTABLE',  r_sb,     r_sb + 1, r_sb + 2),
        ABx('LOADK',     r_sb + 1, k_abh_tick),
        ABx('CLOSURE',   r_sb + 2, abh_idx_tick),
        ABC('SETTABLE',  r_sb,     r_sb + 1, r_sb + 2),
        ABC('RETURN',    0, 1, 0),
    ]
    abh_top['code']  = abh_base_code + abh_tail
    abh_top['lines'] = abh_base_lines + [abh_last_ln] * len(abh_tail)
    abh_top['stack'] = max(abh_top['stack'], r_sb + 5)
    for loc in abh_top['locs']:
        if loc[2] >= len(abh_base_code):
            loc[2] = len(abh_top['code']) - 1

    patched_abh = encode_ls(abh_top, abh_r.header, 'AllianceBuildHandler.ls', len(raw_abh))
    return patched_abh
