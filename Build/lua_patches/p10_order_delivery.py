# ==============================================================================
# PATCH MODULE 10: CarriageHandler.ls (100% Background RSS Order Delivery Engine)
#   - Silent background Trading Post delivery via NetMessageMgr:SendRequest
#     (ApiDispatchCarriageReq / ApiDispatchCarriageAck) with unconditional
#     `return true` in ACK callback to suppress all error popups (ShowErrorCodeMsg)
#   - Instant stop gate on missing save/autoorder.on or save/autoorder_cfg.txt
#   - RUN_TOKEN + ORDER_ID session tracking, SENDER_PID role guard, DONE hold
#   - Target (X, Y) -> PlayerId lookup via WorldMapHandler:GetAllCityIdList()
#     with silent server-coord fallback via WorldMgr:DoUpdateViewReq / UpdateViewReq
#   - Multi-trip batch calculation across Food/Wood/Stone/Coin with capLeft
#     decrement, storage protection + RESERVE floor, ReputationHandler checks,
#     march slot availability, and daily receiver cap (IsTransAndSnatchLimit)
#   - Zero mouse/keyboard simulation & zero Gem spend
# ==============================================================================
from .core_codec import (
    crypt_ls, Reader, add_const, compile_lua_proto, encode_ls, ABC, ABx
)


def build_order_delivery_patch(raw_ch):
    ch_dec = crypt_ls(raw_ch, 'CarriageHandler.ls', encrypt=False)
    ch_r = Reader(ch_dec)
    ch_top = ch_r.proto()
    ch_src = ch_top['src']

    p_ao_tick = compile_lua_proto(r"""
return function(self, curTime)
    if not self then return end
    if not GameLoadingMgr or GameLoadingMgr.isLogicLoadingPhaseEnd ~= true then return end
    if _G.__rok_pending_role_switch then return end
    if TutorialMgr and TutorialMgr.IsInFTE and TutorialMgr:IsInFTE() then return end

    local nowMs = tonumber(curTime) or 0
    if nowMs <= 0 and GameTimer and GameTimer.ServerTime then
        nowMs = tonumber((GameTimer:ServerTime())) or 0
    end
    if nowMs <= 0 then return end

    local prevTick = tonumber(self._aoTickMs) or 0
    if prevTick > 0 and nowMs >= prevTick and (nowMs - prevTick) < 750 then
        return
    end
    self._aoTickMs = nowMs

    if not eng or not eng.GetCachePath or not Utils or not Utils.FileExists then return end
    local cacheDir = eng.GetCachePath()
    if type(cacheDir) ~= "string" or cacheDir == "" then return end
    local lastCh = string.sub(cacheDir, -1)
    if lastCh ~= "/" and lastCh ~= "\\" then cacheDir = cacheDir .. "/" end

    -- 1. Instant Stop Gate (check both Utils:FileExists and real disk io.open)
    local onPath = cacheDir .. "autoorder.on"
    local cfgPath = cacheDir .. "autoorder_cfg.txt"
    if not Utils:FileExists(onPath) or not Utils:FileExists(cfgPath) then
        self._aoState = nil
        return
    end
    local rawCfg = nil
    if io and io.open then
        local fOn = io.open(onPath, "rb")
        if not fOn then
            self._aoState = nil
            return
        end
        fOn:close()
        local fCfg = io.open(cfgPath, "rb")
        if not fCfg then
            self._aoState = nil
            return
        end
        rawCfg = fCfg:read("*a")
        fCfg:close()
    end
    if type(rawCfg) ~= "string" or rawCfg == "" then
        self._aoState = nil
        return
    end

    -- 2. Parse autoorder_cfg.txt & Session Init / RUN_TOKEN Transition
    local cfg = {
        ORDER_ID = "",
        RUN_TOKEN = "",
        SENDER_PID = 0,
        TARGET_X = -1,
        TARGET_Y = -1,
        TARGET_PID = 0,
        TARGET_SRV = 0,
        RESERVE = 0,
        FOOD = 0,
        WOOD = 0,
        STONE = 0,
        GOLD = 0,
    }
    for line in string.gmatch(rawCfg, "[^\r\n]+") do
        local k, v = string.match(line, "^%s*([A-Z0-9_]+)%s*=%s*(.-)%s*$")
        if k and cfg[k] ~= nil then
            if k == "ORDER_ID" or k == "RUN_TOKEN" then
                cfg[k] = tostring(v or "")
            else
                local nv = tonumber(v)
                if nv ~= nil then cfg[k] = math.floor(nv) end
            end
        end
    end
    if cfg.ORDER_ID == "" then
        self._aoState = nil
        return
    end

    local runKey = cfg.ORDER_ID .. "|" .. cfg.RUN_TOKEN
    if type(self._aoState) ~= "table" or self._aoState.runKey ~= runKey then
        self._aoState = {
            runKey = runKey,
            orderId = cfg.ORDER_ID,
            runToken = cfg.RUN_TOKEN,
            rem = {
                [1] = math.max(0, cfg.FOOD),
                [2] = math.max(0, cfg.WOOD),
                [3] = math.max(0, cfg.STONE),
                [4] = math.max(0, cfg.GOLD),
            },
            sent = { [1] = 0, [2] = 0, [3] = 0, [4] = 0 },
            seq = 0,
            dispatchSeq = 0,
            done = false,
            inFlight = false,
            inFlightMs = 0,
            targetPid = math.max(0, cfg.TARGET_PID),
            lastState = "INIT",
            lastErr = "",
            lastStatMs = 0,
            lastStatState = "",
            lastDispatchMs = 0,
            lastViewReqMs = 0,
            viewAttempts = 0,
            lastTaxReqMs = 0,
            lastMemberReqMs = 0,
            memberWaitStartMs = 0,
            backoffUntilMs = 0,
        }
    end
    local st = self._aoState

    local myPid = 0
    if UserHandler and UserHandler.GetPlayerId then
        local okP, pVal = pcall(UserHandler.GetPlayerId, UserHandler)
        if okP then myPid = math.floor(tonumber(pVal) or 0) end
    end

    local function fmtInt(n)
        return string.format("%.0f", math.floor(tonumber(n) or 0))
    end

    local function emitStat(stateStr, minIntervalMs, force)
        st.lastState = stateStr
        if not GameServerLog then return end
        local gap = minIntervalMs or 2500
        local prevMs = tonumber(st.lastStatMs) or 0
        if (not force) and st.lastStatState == stateStr and prevMs > 0 and nowMs >= prevMs and (nowMs - prevMs) < gap then
            return
        end
        st.lastStatMs = nowMs
        st.lastStatState = stateStr
        local p1 = tostring(st.orderId) .. "|" .. tostring(st.runToken) .. "|" .. tostring(stateStr)
        local p2 = fmtInt(st.sent[1]) .. "|" .. fmtInt(st.sent[2]) .. "|" .. fmtInt(st.sent[3]) .. "|" .. fmtInt(st.sent[4])
        local p3 = fmtInt(myPid) .. "|" .. fmtInt(st.targetPid)
            .. "|" .. fmtInt(st.rem[1]) .. "|" .. fmtInt(st.rem[2]) .. "|" .. fmtInt(st.rem[3]) .. "|" .. fmtInt(st.rem[4])
            .. "|" .. tostring(st.lastErr or "")
        pcall(GameServerLog, "AutoFogOrderStat", p1, p2, p3)
    end

    -- 3. Done Hold (5000ms telemetry until PowerShell deletes autoorder.on)
    if st.done then
        emitStat("DONE", 5000, false)
        return
    end

    -- 4. Role Guard (SENDER_PID)
    if cfg.SENDER_PID > 0 and myPid ~= cfg.SENDER_PID then
        emitStat("WRONG_ROLE", 5000, false)
        return
    end

    -- 5. Target Coordinate (TARGET_X, TARGET_Y) -> targetPid Resolution
    if st.targetPid <= 0 then
        if cfg.TARGET_X < 0 or cfg.TARGET_Y < 0 then
            emitStat("INVALID_COORD", 5000, false)
            return
        end
        local bestPid, bestD2 = 0, 999999
        if WorldMapHandler and WorldMapHandler.GetAllCityIdList and WorldMapHandler.GetChar then
            local okL, cList = pcall(WorldMapHandler.GetAllCityIdList, WorldMapHandler)
            if okL and type(cList) == "table" then
                for _, cid in pairs(cList) do
                    local okCh, ch = pcall(WorldMapHandler.GetChar, WorldMapHandler, cid)
                    if okCh and type(ch) == "table" and type(ch.pos) == "table" then
                        local sx = tonumber(ch.pos.x or ch.pos.X)
                        local sy = tonumber(ch.pos.y or ch.pos.Y)
                        local cPid = math.floor(tonumber(ch.playerId or ch.PlayerId) or 0)
                        if sx and sy and cPid > 0 then
                            if KingdomGroupMgr and KingdomGroupMgr.LocalToServerPos then
                                local okP, r1, r2 = pcall(KingdomGroupMgr.LocalToServerPos, KingdomGroupMgr, sx, sy)
                                if okP and type(r1) == "number" and type(r2) == "number" then
                                    sx, sy = r1, r2
                                end
                            end
                            local cx = math.floor(sx / 6.0 + 0.5)
                            local cy = math.floor(sy / 6.0 + 0.5)
                            local dx = cx - cfg.TARGET_X
                            local dy = cy - cfg.TARGET_Y
                            local d2 = dx * dx + dy * dy
                            if math.abs(dx) <= 2 and math.abs(dy) <= 2 and d2 < bestD2 then
                                bestPid = cPid
                                bestD2 = d2
                            end
                        end
                    end
                end
            end
        end
        if bestPid > 0 then
            st.targetPid = bestPid
            st.viewAttempts = 0
        else
            local mySrv = 0
            if UserHandler and UserHandler.GetServerId then
                local okS, sVal = pcall(UserHandler.GetServerId, UserHandler)
                if okS then mySrv = math.floor(tonumber(sVal) or 0) end
            end
            local targetSrv = (cfg.TARGET_SRV and cfg.TARGET_SRV > 0) and cfg.TARGET_SRV or mySrv
            if targetSrv <= 0 then targetSrv = mySrv end
            if mySrv > 0 and targetSrv ~= mySrv and targetSrv > 1000 and targetSrv < 10000 and (targetSrv - 1000) == mySrv then
                targetSrv = mySrv
            end

            local viewGap = (st.viewAttempts >= 6) and 10000 or 2500
            if st.lastViewReqMs <= 0 or nowMs < st.lastViewReqMs or (nowMs - st.lastViewReqMs) >= viewGap then
                st.lastViewReqMs = nowMs
                local vLv = ((st.viewAttempts % 2) == 0) and 1 or 2
                st.viewAttempts = st.viewAttempts + 1
                if WorldMgr then
                    local rx, ry = cfg.TARGET_X * 6.0, cfg.TARGET_Y * 6.0
                    if type(WorldMgr.updateViewReqParams) == "table" and WorldMgr.DoUpdateViewReq then
                        local sess = nil
                        if targetSrv > 0 and mySrv > 0 and targetSrv ~= mySrv and NetMessageMgr and NetMessageMgr.ServerIdToSession then
                            local okSs, sVal = pcall(NetMessageMgr.ServerIdToSession, NetMessageMgr, targetSrv)
                            if okSs then sess = sVal end
                        end
                        WorldMgr.updateViewReqParams.isValid   = true
                        WorldMgr.updateViewReqParams.posx      = rx
                        WorldMgr.updateViewReqParams.posy      = ry
                        WorldMgr.updateViewReqParams.viewLevel = vLv
                        WorldMgr.updateViewReqParams.session   = sess
                        WorldMgr.updateViewReqLastTime         = 0
                        pcall(WorldMgr.DoUpdateViewReq)
                    elseif WorldMgr.UpdateViewReq then
                        local lx, ly = rx, ry
                        if KingdomGroupMgr and KingdomGroupMgr.ServerToLocalPosByServerId then
                            local okS, r1, r2 = pcall(KingdomGroupMgr.ServerToLocalPosByServerId, KingdomGroupMgr, rx, ry, targetSrv)
                            if okS and type(r1) == "number" and type(r2) == "number" then
                                lx, ly = r1, r2
                            end
                        elseif KingdomGroupMgr and KingdomGroupMgr.ServerToLocalPos then
                            local okS, r1, r2 = pcall(KingdomGroupMgr.ServerToLocalPos, KingdomGroupMgr, rx, ry)
                            if okS and type(r1) == "number" and type(r2) == "number" then
                                lx, ly = r1, r2
                            end
                        end
                        WorldMgr.updateViewReqLastTime = 0
                        pcall(WorldMgr.UpdateViewReq, WorldMgr, lx, ly, vLv, true, targetSrv)
                        if WorldMgr.DoUpdateViewReq then
                            pcall(WorldMgr.DoUpdateViewReq)
                        end
                    end
                end
            end
            if st.viewAttempts >= 6 then
                emitStat("TARGET_NOT_FOUND", 5000, false)
            else
                emitStat("RESOLVING_TARGET", 2500, false)
            end
            return
        end
    end

    if myPid > 0 and st.targetPid == myPid then
        emitStat("SELF_TARGET", 5000, false)
        return
    end

    -- 6. Preconditions & Capacity
    local myCity = (CityBuildHandler and CityBuildHandler.GetMyCity and CityBuildHandler:GetMyCity()) or nil
    local mObj = (myCity and myCity.GetBuildingObjMaxLv and const_pb and const_pb.Market) and myCity:GetBuildingObjMaxLv(const_pb.Market) or nil
    local mktLv = (type(mObj) == "table" and tonumber(mObj.lv)) or 0
    if mktLv <= 0 then
        emitStat("NO_MARKET", 2500, false)
        return
    end

    local myAid = 0
    if UserHandler and UserHandler.GetAllianceId then
        local okA, aVal = pcall(UserHandler.GetAllianceId, UserHandler)
        if okA then myAid = math.floor(tonumber(aVal) or 0) end
    end
    if myAid <= 0 then
        emitStat("NO_ALLIANCE", 2500, false)
        return
    end

    if AllianceHandler and AllianceHandler.GetMemberInfo then
        local memberCnt = nil
        if AllianceHandler.GetMemberCnt then
            local okMc, mc = pcall(AllianceHandler.GetMemberCnt, AllianceHandler)
            if okMc then memberCnt = tonumber(mc) or 0 end
        end
        local okMi, mInfo = pcall(AllianceHandler.GetMemberInfo, AllianceHandler, st.targetPid)
        local listEmpty = (memberCnt ~= nil and memberCnt == 0)
        if listEmpty or not okMi or mInfo == nil then
            if st.lastMemberReqMs <= 0 or nowMs < st.lastMemberReqMs or (nowMs - st.lastMemberReqMs) >= 30000 then
                st.lastMemberReqMs = nowMs
                st.memberWaitStartMs = nowMs
                if AllianceHandler.RequestMemberInfo then
                    pcall(AllianceHandler.RequestMemberInfo, AllianceHandler)
                end
                emitStat("SYNC_ALLIANCE", 2500, false)
                return
            elseif st.memberWaitStartMs > 0 and nowMs >= st.memberWaitStartMs and (nowMs - st.memberWaitStartMs) < 3000 then
                emitStat("SYNC_ALLIANCE", 2500, false)
                return
            elseif not okMi or mInfo == nil then
                emitStat("DIFF_ALLIANCE", 2500, false)
                return
            end
        end
    end

    if st.lastTaxReqMs <= 0 or nowMs < st.lastTaxReqMs or (nowMs - st.lastTaxReqMs) >= 15000 then
        st.lastTaxReqMs = nowMs
        if self.ReqTaxRate then
            pcall(self.ReqTaxRate, self, st.targetPid)
        end
        if self.ReqResState then
            pcall(self.ReqResState, self, st.targetPid)
        end
    end

    if st.inFlight then
        if st.inFlightMs > 0 and nowMs >= st.inFlightMs and (nowMs - st.inFlightMs) < 8000 then
            emitStat("IN_FLIGHT", 2500, false)
            return
        end
        st.inFlight = false
        st.inFlightMs = 0
    end
    if NetMessageMgr and NetMessageMgr.HasRequest and api_module and api_module.ApiDispatchCarriageReq then
        local okHr, hasReq = pcall(NetMessageMgr.HasRequest, NetMessageMgr, api_module.ApiDispatchCarriageReq)
        if okHr and hasReq == true then
            emitStat("IN_FLIGHT", 2500, false)
            return
        end
    end

    if st.backoffUntilMs > 0 and nowMs < st.backoffUntilMs then
        emitStat(st.lastState ~= "" and st.lastState or "BACKOFF", 2500, false)
        return
    end

    local repAvail = true
    if ReputationHandler and ReputationHandler.IsFeatureAvailable then
        local okRa, ra = pcall(ReputationHandler.IsFeatureAvailable, ReputationHandler)
        repAvail = (okRa and ra == true)
    end
    if repAvail and ReputationHandler and ReputationHandler.HasTransportBanPenalty then
        local okBan, banned = pcall(ReputationHandler.HasTransportBanPenalty, ReputationHandler)
        if okBan and banned == true then
            emitStat("REP_BAN", 2500, false)
            return
        end
    end

    local myTroopsNum = 0
    if UIDataWorldMapMgr and UIDataWorldMapMgr.GetMyTroopsNum then
        local okMt, mt = pcall(UIDataWorldMapMgr.GetMyTroopsNum, UIDataWorldMapMgr)
        if okMt then myTroopsNum = tonumber(mt) or 0 end
    end
    local carriageNum = 0
    if self.GetCarriageNum then
        local okCn, cn = pcall(self.GetCarriageNum, self)
        if okCn then carriageNum = tonumber(cn) or 0 end
    end
    local troopLimit = 0
    if UIDataWorldMapMgr and UIDataWorldMapMgr.GetTroopLimit then
        local okTl, tl = pcall(UIDataWorldMapMgr.GetTroopLimit, UIDataWorldMapMgr)
        if okTl then troopLimit = tonumber(tl) or 0 end
    end
    if troopLimit <= 0 and WorldMapHandler and WorldMapHandler.GetTroopLimit then
        local okTl2, tl2 = pcall(WorldMapHandler.GetTroopLimit, WorldMapHandler)
        if okTl2 then troopLimit = tonumber(tl2) or 0 end
    end
    if troopLimit <= 0 then troopLimit = 1 end
    if (myTroopsNum + carriageNum) >= troopLimit then
        emitStat("WAIT_MARCH_SLOT", 2500, false)
        return
    end

    if st.lastDispatchMs > 0 and nowMs >= st.lastDispatchMs and (nowMs - st.lastDispatchMs) < 1500 then
        emitStat("COOLDOWN", 2500, false)
        return
    end

    -- 7. Multi-Trip Batch Computation
    if (st.rem[1] + st.rem[2] + st.rem[3] + st.rem[4]) <= 0 then
        st.done = true
        emitStat("DONE", 0, true)
        return
    end

    local mCfg = nil
    local baseCap = 0
    if CityBuildFunction and CityBuildFunction.GetBuildFunctionDatas and const_pb and const_pb.Market then
        local okD, allDatas = pcall(CityBuildFunction.GetBuildFunctionDatas, CityBuildFunction, const_pb.Market)
        mCfg = (okD and type(allDatas) == "table") and allDatas[mktLv] or nil
        if type(mCfg) == "table" and tonumber(mCfg.Capacity) then
            baseCap = tonumber(mCfg.Capacity) or 0
        end
    end
    if baseCap <= 0 then baseCap = 100000 end

    local rssBuff = 0
    if BuffHandler and BuffHandler.GetBuffValueById and BuffData and BuffData.Transfer_Rss_Buff ~= nil then
        local okB, bVal = pcall(BuffHandler.GetBuffValueById, BuffHandler, BuffData.Transfer_Rss_Buff)
        if okB and tonumber(bVal) then rssBuff = tonumber(bVal) or 0 end
    end
    local cap = math.floor(baseCap * (1.0 + rssBuff))
    if repAvail and ReputationHandler and ReputationHandler.HasTransportCapPenalty then
        local okCp, capPen = pcall(ReputationHandler.HasTransportCapPenalty, ReputationHandler)
        if okCp and capPen == true then
            cap = math.floor(cap / 2.0)
        end
    end

    local isDailyLimit = CityBuildFunction and CityBuildFunction.IsTransAndSnatchLimit and (CityBuildFunction:IsTransAndSnatchLimit() == true)
    if isDailyLimit then
        local resState = self.GetResState and self:GetResState(st.targetPid) or nil
        if type(resState) == "table" then
            local isInLT = false
            if Utils and Utils.IsLostLandServer and UserHandler and UserHandler.GetServerId then
                local okLt, ltVal = pcall(Utils.IsLostLandServer, Utils, UserHandler:GetServerId())
                if okLt then isInLT = (ltVal == true) end
            end
            local tLimit = self.GetTransportLimit and tonumber((self:GetTransportLimit(isInLT))) or 0
            local tUsed = tonumber(resState.transportNum) or 0
            local canRevCnt = math.max(0, tLimit - tUsed)
            if canRevCnt <= 0 then
                emitStat("TARGET_DAILY_LIMIT", 2500, false)
                return
            end
            local taxRate = (type(mCfg) == "table" and tonumber(mCfg.Tax)) or 0
            if CarriageData and tonumber(CarriageData.BaseRate) and tonumber(CarriageData.DynamicRate) then
                taxRate = math.min(1.0, math.max(0.0, tonumber(CarriageData.BaseRate) + tonumber(CarriageData.DynamicRate)))
            end
            local grossLim = canRevCnt
            if taxRate > 0 and taxRate < 1.0 then
                grossLim = math.floor(canRevCnt / (1.0 - taxRate) + 0.5)
            end
            cap = math.min(cap, grossLim)
        end
    end

    if cap <= 0 then
        emitStat("NO_CAP", 2500, false)
        return
    end

    local prot = { [1] = 0, [2] = 0, [3] = 0, [4] = 0 }
    if CityBuildFunction and CityBuildFunction.IsTransLimitByStorage and CityBuildFunction:IsTransLimitByStorage() then
        local stLv = 1
        if myCity and myCity.GetBuildingObjMaxLv and const_pb and const_pb.Storage then
            local sObj = myCity:GetBuildingObjMaxLv(const_pb.Storage)
            if type(sObj) == "table" and tonumber(sObj.lv) and tonumber(sObj.lv) > 0 then
                stLv = math.max(1, math.floor(tonumber(sObj.lv)))
            end
        end
        if CityBuildFunction.GetStorageProtectRes then
            local okP, pTbl = pcall(CityBuildFunction.GetStorageProtectRes, CityBuildFunction, stLv)
            if okP and type(pTbl) == "table" then
                for i = 1, 4 do
                    prot[i] = math.max(0, tonumber(pTbl[i]) or 0)
                end
            end
        end
    end

    local resTypes = {
        (const_pb and const_pb.Food) or 1,
        (const_pb and const_pb.Wood) or 2,
        (const_pb and const_pb.Stone) or 3,
        (const_pb and const_pb.Coin) or 4,
    }
    local orderRes = math.max(0, tonumber(cfg.RESERVE) or 0)
    local capLeft = cap
    local batch = { [1] = 0, [2] = 0, [3] = 0, [4] = 0 }
    local batchSum = 0
    for i = 1, 4 do
        local floorVal = math.max(prot[i], orderRes)
        local curRss = 0
        if CityBuildRssHandler and CityBuildRssHandler.GetUserRss then
            local okR, rVal = pcall(CityBuildRssHandler.GetUserRss, CityBuildRssHandler, resTypes[i])
            if okR then curRss = tonumber(rVal) or 0 end
        end
        local avail = math.max(0, math.floor(curRss - floorVal))
        local take = math.floor(math.min(st.rem[i], avail, capLeft))
        if take < 0 then take = 0 end
        batch[i] = take
        batchSum = batchSum + take
        capLeft = capLeft - take
    end

    if batchSum <= 0 then
        emitStat("LOW_RSS", 2500, false)
        return
    end

    -- 8. Silent Dispatch & Confirmed Accounting
    if not NetMessageMgr or not NetMessageMgr.GetStruct or not NetMessageMgr.SendRequest
       or not api_module or not api_module.ApiDispatchCarriageReq or not api_module.ApiDispatchCarriageAck then
        emitStat("NO_NET", 2500, false)
        return
    end
    local req = NetMessageMgr:GetStruct(api_module.ApiDispatchCarriageReq)
    if not req then
        emitStat("NO_STRUCT", 2500, false)
        return
    end
    req.PlayerId = st.targetPid
    for i = 1, 4 do
        if batch[i] > 0 and req.Res and req.Res.add then
            local item = req.Res:add()
            item.Type = resTypes[i]
            item.Value = batch[i]
        end
    end

    local snapBatch = { batch[1], batch[2], batch[3], batch[4] }
    local snapRunKey = st.runKey
    local snapOrderId = st.orderId
    local snapRunToken = st.runToken
    local snapTargetPid = st.targetPid
    local snapMyPid = myPid
    local chSelf = self

    st.dispatchSeq = (st.dispatchSeq or 0) + 1
    local snapDispatchSeq = st.dispatchSeq
    st.inFlight = true
    st.inFlightMs = nowMs
    st.lastDispatchMs = nowMs

    local silentAckCb = function(isCommonAck, content, api)
        local curSt = chSelf._aoState
        if (not curSt) or curSt.runKey ~= snapRunKey or curSt.dispatchSeq ~= snapDispatchSeq then
            return true
        end
        curSt.inFlight = false
        curSt.inFlightMs = 0

        local okCode = (error_pb and tonumber(error_pb.OK)) or 1
        local codeNum = (type(content) == "table" and content.Code ~= nil) and tonumber(content.Code) or nil
        local isOk = (isCommonAck == true) and (type(content) ~= "table" or content.Code == nil or codeNum == okCode or codeNum == 0)
        local ackNowMs = (GameTimer and GameTimer.ServerTime and tonumber((GameTimer:ServerTime()))) or nowMs

        if isOk then
            curSt.seq = (curSt.seq or 0) + 1
            local remSum = 0
            for i = 1, 4 do
                curSt.sent[i] = (curSt.sent[i] or 0) + snapBatch[i]
                curSt.rem[i] = math.max(0, (curSt.rem[i] or 0) - snapBatch[i])
                remSum = remSum + curSt.rem[i]
            end
            local newState = (remSum <= 0) and "DONE" or "ACTIVE"
            curSt.done = (remSum <= 0)
            curSt.lastErr = ""
            curSt.lastState = newState
            curSt.lastStatState = newState
            curSt.lastStatMs = ackNowMs
            if GameServerLog then
                local p1 = tostring(snapOrderId) .. "|" .. tostring(snapRunToken) .. "|" .. string.format("%.0f", curSt.seq)
                    .. "|" .. string.format("%.0f", snapBatch[1]) .. "|" .. string.format("%.0f", snapBatch[2])
                    .. "|" .. string.format("%.0f", snapBatch[3]) .. "|" .. string.format("%.0f", snapBatch[4])
                local p2 = string.format("%.0f", curSt.sent[1]) .. "|" .. string.format("%.0f", curSt.sent[2])
                    .. "|" .. string.format("%.0f", curSt.sent[3]) .. "|" .. string.format("%.0f", curSt.sent[4])
                local p3 = string.format("%.0f", snapMyPid) .. "|" .. string.format("%.0f", snapTargetPid)
                    .. "|" .. string.format("%.0f", curSt.rem[1]) .. "|" .. string.format("%.0f", curSt.rem[2])
                    .. "|" .. string.format("%.0f", curSt.rem[3]) .. "|" .. string.format("%.0f", curSt.rem[4])
                    .. "|" .. newState
                pcall(GameServerLog, "AutoFogOrderSend", p1, p2, p3)
            end
        else
            local errStr = (type(content) == "table" and content.Code ~= nil) and tostring(content.Code) or "-1"
            local errNum = tonumber(errStr) or -1
            local mktLimCode = (error_pb and tonumber(error_pb.GsMarketLevelLimit)) or nil
            local backoffMs = (mktLimCode ~= nil and errNum == mktLimCode) and 15000 or 5000
            curSt.lastErr = errStr
            curSt.backoffUntilMs = ackNowMs + backoffMs
            local errState = "ERR_" .. errStr
            curSt.lastState = errState
            curSt.lastStatState = errState
            curSt.lastStatMs = ackNowMs
            if GameServerLog then
                local p1 = tostring(snapOrderId) .. "|" .. tostring(snapRunToken) .. "|" .. errState
                local p2 = string.format("%.0f", curSt.sent[1]) .. "|" .. string.format("%.0f", curSt.sent[2])
                    .. "|" .. string.format("%.0f", curSt.sent[3]) .. "|" .. string.format("%.0f", curSt.sent[4])
                local p3 = string.format("%.0f", snapMyPid) .. "|" .. string.format("%.0f", snapTargetPid)
                    .. "|" .. string.format("%.0f", curSt.rem[1]) .. "|" .. string.format("%.0f", curSt.rem[2])
                    .. "|" .. string.format("%.0f", curSt.rem[3]) .. "|" .. string.format("%.0f", curSt.rem[4])
                    .. "|" .. errStr
                pcall(GameServerLog, "AutoFogOrderStat", p1, p2, p3)
            end
        end
        -- Unconditionally return true so NetMessageMgr:ProcessAck never invokes ShowErrorCodeMsg popups
        return true
    end

    local okSend, sendRes = pcall(
        NetMessageMgr.SendRequest,
        NetMessageMgr,
        api_module.ApiDispatchCarriageReq,
        req,
        silentAckCb,
        api_module.ApiDispatchCarriageAck
    )
    if not okSend or sendRes == false then
        if self._aoState and self._aoState.runKey == snapRunKey then
            self._aoState.inFlight = false
            self._aoState.inFlightMs = 0
            self._aoState.backoffUntilMs = nowMs + 3000
        end
        emitStat("SEND_FAIL", 2500, true)
    elseif self._aoState and self._aoState.runKey == snapRunKey and self._aoState.inFlight then
        emitStat("DISPATCHING", 2500, false)
    end
end
""", '@CH_AutoOrderTick.lua')
    p_ao_tick['src'] = ch_src

    idx_ao = len(ch_top['protos'])
    ch_top['protos'].append(p_ao_tick)

    k_ch_self = add_const(ch_top, 'CarriageHandler')
    k_ao_tick = add_const(ch_top, 'AutoOrderTick')

    r_sb = max(ch_top['stack'], 10)
    ch_base_code  = ch_top['code'][:-1]
    ch_base_lines = ch_top['lines'][:-1]
    ch_last_ln    = ch_top['lines'][-1]
    ch_tail = [
        ABx('GETGLOBAL', r_sb,     k_ch_self),
        ABx('LOADK',     r_sb + 1, k_ao_tick),
        ABx('CLOSURE',   r_sb + 2, idx_ao),
        ABC('SETTABLE',  r_sb,     r_sb + 1, r_sb + 2),
        ABC('RETURN',    0, 1, 0),
    ]
    ch_top['code']  = ch_base_code + ch_tail
    ch_top['lines'] = ch_base_lines + [ch_last_ln] * len(ch_tail)
    ch_top['stack'] = max(ch_top['stack'], r_sb + 5)
    for loc in ch_top['locs']:
        if loc[2] >= len(ch_base_code):
            loc[2] = len(ch_top['code']) - 1

    return encode_ls(ch_top, ch_r.header, 'CarriageHandler.ls', len(raw_ch))
