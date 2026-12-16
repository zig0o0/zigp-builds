# ==============================================================================
# PATCH MODULE 07: StageHandler.ls (100% Background Auto Market / Courier Station)
#   - 4 Official Courier Station Groups: 1=RES, 2=SPD, 3=GAIN (Buff), 4=OTHER
#   - 2 Independent Purchase Currencies: Resources (Food/Wood/Stone/Coin) vs Ruby (Gem)
#   - Per-Group Mode: 0 = Off, 1 = Buy All (0%+), 2 = Discounted Only (>0%)
#   - Per-Buff Family Backpack Stock Target (e.g. keep 5 Gathering Buffs 8h/24h in Bag)
#   - Enforces minimum Ruby reserve safety floor (never drains Ruby below floor)
#   - Auto Free Refresh (0 Gems) when eligible items are bought & free refreshes > 0
# ==============================================================================
from .core_codec import (
    crypt_ls, Reader, add_const, compile_lua_proto, encode_ls, ABC, ABx
)


def build_market_merchant_patch(raw_stage):
    st_dec = crypt_ls(raw_stage, 'StageHandler.ls', encrypt=False)
    st_r = Reader(st_dec)
    st_top = st_r.proto()
    st_src = st_top['src']

    p_mkt_tick = compile_lua_proto(r"""
return function(self, curTime)
    if not self then return end
    if _G.__rok_pending_role_switch then return end
    if not GameLoadingMgr or not GameLoadingMgr.isLogicLoadingPhaseEnd then return end
    local nowMs = curTime
    if (type(nowMs) ~= "number" or nowMs <= 0) and GameTimer and GameTimer.ServerTime then
        nowMs = GameTimer:ServerTime()
    end
    if type(nowMs) ~= "number" or nowMs <= 0 then return end

    if self._mktTick and nowMs >= self._mktTick and (nowMs - self._mktTick) < 1600 then
        return
    end
    self._mktTick = nowMs

    local okMk, errMk = pcall(function()
        if not eng or not eng.GetCachePath or not Utils or not Utils.FileExists then return end
        local cacheDir = eng.GetCachePath()
        if type(cacheDir) ~= "string" or cacheDir == "" then return end
        local lastCh = string.sub(cacheDir, -1)
        if lastCh ~= "/" and lastCh ~= "\\" then cacheDir = cacheDir .. "/" end

        if not self._mktFlagChkMs or (nowMs - self._mktFlagChkMs) >= 2400 then
            self._mktFlagChkMs = nowMs
            self._mktEnabled = Utils:FileExists(cacheDir .. "automarket.on") and true or false
        end
        if not self._mktEnabled then return end

        local curPid = 0
        if UserHandler then
            local fnPid = UserHandler.GetPlayerId or UserHandler.GetPlayerID
            if fnPid then
                local okPid, pidV = pcall(fnPid, UserHandler)
                if okPid then curPid = tonumber(pidV) or 0 end
            end
        end
        if not self._mktStat or (curPid > 0 and self._mktStat.pid ~= curPid) then
            self._mktStat = {
                pid = curPid,
                boughtRss = 0,
                boughtGem = 0,
                refreshes = 0,
                acts = 0,
                lastAct = "READY",
                lastLogMs = 0,
                lastReqMs = 0,
                lastBagReqMs = 0,
                lastBuyMs = 0,
                lastRefMs = 0,
                lastSyncMs = 0,
                needSyncMs = 0,
                slotCd = {},
                pendingBag = {}
            }
            -- New character / role switch: force a fresh StageInfo sync so stale shelf data is never trusted
            self._mktCfg = nil
            self._mktCfgMs = nil
            self._mktStat.needSyncMs = nowMs
        end
        local st = self._mktStat

        local function emitStat(statusTag, leftSec, freeRef, maxRef, liveStr, force)
            if not GameServerLog then return end
            if not force and st.lastLogMs and (nowMs - st.lastLogMs) < 12000 then return end
            st.lastLogMs = nowMs
            local p1 = tostring(statusTag) .. "|" .. tostring(leftSec or 0) .. "|" .. tostring(freeRef or 0) .. "|" .. tostring(maxRef or 0)
            local p2 = tostring(st.boughtRss or 0) .. "|" .. tostring(st.boughtGem or 0) .. "|" .. tostring(st.refreshes or 0) .. "|" .. tostring(st.acts or 0)
            local p3 = tostring(st.lastAct or "READY") .. "#" .. tostring(liveStr or "")
            GameServerLog("AutoFogMarketStat", p1, p2, p3)
        end

        -- Helper: ask server for the latest merchant state (guarded, rate-limited)
        local function reqStageInfoSafe(minGapMs)
            if st.lastReqMs and nowMs >= st.lastReqMs and (nowMs - st.lastReqMs) < (minGapMs or 4000) then return false end
            if NetMessageMgr and api_module and api_module.ApiStageInfoReq
                and NetMessageMgr.HasRequest and NetMessageMgr:HasRequest(api_module.ApiStageInfoReq) then
                return false
            end
            if self.ReqStageInfo then
                st.lastReqMs = nowMs
                st.lastSyncMs = nowMs
                pcall(self.ReqStageInfo, self)
                return true
            elseif NetMessageMgr and api_module and api_module.ApiStageInfoReq and NetMessageMgr.GetStruct and NetMessageMgr.SendRequest then
                local rInfo = NetMessageMgr:GetStruct(api_module.ApiStageInfoReq)
                if rInfo then
                    st.lastReqMs = nowMs
                    st.lastSyncMs = nowMs
                    pcall(NetMessageMgr.SendRequest, NetMessageMgr, api_module.ApiStageInfoReq, rInfo, function() end)
                    return true
                end
            end
            return false
        end

        -- Parse save/automarket_cfg.txt periodically (every 3.5s)
        if not self._mktCfg or not self._mktCfgMs or (nowMs - self._mktCfgMs) >= 3500 then
            self._mktCfgMs = nowMs
            local cfg = {
                buyRss = true,
                buyGem = false,
                freeRefresh = true,
                useFood = true,
                useWood = true,
                useStone = true,
                useCoin = true,
                minGemReserve = 5000,
                hasBagCaps = false,
                cats = {
                    [1] = { rss = 1, gem = 0 },
                    [2] = { rss = 1, gem = 0 },
                    [3] = { rss = 2, gem = 0 },
                    [4] = { rss = 1, gem = 0 }
                },
                capByItem = {},
                items = {}
            }
            if io and io.open then
                local fc = io.open(cacheDir .. "automarket_cfg.txt", "r")
                if fc then
                    local raw = fc:read("*a") or ""
                    fc:close()
                    for line in string.gmatch(raw, "[^\r\n]+") do
                        local k, v = string.match(line, "^([A-Z_]+)=(.+)$")
                        if k == "BUY_RSS" then cfg.buyRss = (v == "1")
                        elseif k == "BUY_GEM" then cfg.buyGem = (v == "1")
                        elseif k == "FREE_REFRESH" then cfg.freeRefresh = (v == "1")
                        elseif k == "USE_FOOD" then cfg.useFood = (v == "1")
                        elseif k == "USE_WOOD" then cfg.useWood = (v == "1")
                        elseif k == "USE_STONE" then cfg.useStone = (v == "1")
                        elseif k == "USE_COIN" then cfg.useCoin = (v == "1")
                        elseif k == "MIN_GEM_RESERVE" then cfg.minGemReserve = tonumber(v) or 5000
                        elseif k == "CAT" then
                            local sC, sRm, sGm = string.match(v, "^(%d+):(%d+):(%d+)$")
                            local cIdx = tonumber(sC) or 0
                            if cIdx >= 1 and cIdx <= 4 then
                                cfg.cats[cIdx] = {
                                    rss = tonumber(sRm) or 0,
                                    gem = tonumber(sGm) or 0
                                }
                            end
                        elseif k == "CAP_GRP" then
                            local sIds, sCap = string.match(v, "^([%d,]+):(%d+)$")
                            if sIds and sCap ~= nil then
                                local capVal = tonumber(sCap) or 0
                                local idList = {}
                                for tok in string.gmatch(sIds, "%d+") do
                                    local tid = tonumber(tok) or 0
                                    if tid > 0 then
                                        idList[#idList + 1] = tid
                                    end
                                end
                                if #idList > 0 then
                                    if capVal > 0 then
                                        cfg.hasBagCaps = true
                                    end
                                    local grpObj = { ids = idList, cap = capVal }
                                    for j = 1, #idList do
                                        cfg.capByItem[idList[j]] = grpObj
                                    end
                                end
                            end
                        elseif k == "ITEM" then
                            local sId, sRp, sGp = string.match(v, "^(%d+):(%-?%d+):(%-?%d+)$")
                            local iid = tonumber(sId) or 0
                            if iid > 0 then
                                cfg.items[iid] = {
                                    rss = tonumber(sRp) or -1,
                                    gem = tonumber(sGp) or -1
                                }
                            end
                        end
                    end
                end
            end
            -- Fallback alias: SHIELD item 52 (7-day Peace Shield) shares B_SHIELD cap with item 49
            if cfg.capByItem[52] == nil and cfg.capByItem[49] ~= nil then
                local shGrp = cfg.capByItem[49]
                cfg.capByItem[52] = shGrp
                local has52 = false
                for j = 1, #shGrp.ids do
                    if shGrp.ids[j] == 52 then
                        has52 = true
                        break
                    end
                end
                if not has52 then
                    shGrp.ids[#shGrp.ids + 1] = 52
                end
            end
            self._mktCfg = cfg
        end
        local cfg = self._mktCfg

        -- Ensure Backpack ItemList is initialized when any Buff stock cap is configured
        local bagReady = (ItemData and (ItemData.MyItemListInited == true or (type(ItemData.MyItemList) == "table" and next(ItemData.MyItemList) ~= nil))) or false
        if cfg.hasBagCaps and not bagReady then
            if ItemHandler and ItemHandler.GetMyItemList and NetMessageMgr and api_module and api_module.ApiItemListReq then
                if (not st.lastBagReqMs or (nowMs - st.lastBagReqMs) >= 8000)
                    and (not NetMessageMgr.HasRequest or not NetMessageMgr:HasRequest(api_module.ApiItemListReq)) then
                    st.lastBagReqMs = nowMs
                    pcall(ItemHandler.GetMyItemList, ItemHandler)
                end
            end
        end

        local function getSingleBagCount(itemId)
            if ItemHandler and ItemHandler.GetMyItemNum then
                local okN, n = pcall(ItemHandler.GetMyItemNum, ItemHandler, itemId)
                if okN and type(n) == "number" and n > 0 then
                    return n
                end
            end
            local sum = 0
            if ItemData and type(ItemData.MyItemList) == "table" then
                for _, it in pairs(ItemData.MyItemList) do
                    if type(it) == "table" and not it.isBox and tonumber(it.itemId) == itemId then
                        sum = sum + (tonumber(it.itemCount) or 0)
                    end
                end
            end
            return math.max(0, sum)
        end

        local function isBagCapReached(itemId)
            local capRule = cfg.capByItem[itemId]
            if not capRule or (tonumber(capRule.cap) or 0) <= 0 then
                return false
            end
            if not bagReady then
                -- Wait for ItemData.MyItemListInited before buying capped items so we never overshoot target
                return true
            end
            local totalOwned = 0
            for j = 1, #capRule.ids do
                local tid = capRule.ids[j]
                local curCnt = getSingleBagCount(tid)
                local pend = st.pendingBag[tid]
                if pend then
                    local delta = curCnt - pend.baseCnt
                    if nowMs >= pend.expMs or delta >= pend.addCnt then
                        st.pendingBag[tid] = nil
                    else
                        if delta > 0 then
                            pend.baseCnt = curCnt
                            pend.addCnt = pend.addCnt - delta
                        end
                        curCnt = curCnt + pend.addCnt
                    end
                end
                totalOwned = totalOwned + curCnt
            end
            return (totalOwned >= capRule.cap)
        end

        -- Speedup allowlist: ONLY General (All: 34..43, 57..60) & Building (61..70) speedups allowed
        local ALLOWED_SPD_FALLBACK = {
            [34] = true, [35] = true, [36] = true, [37] = true, [38] = true,
            [39] = true, [40] = true, [41] = true, [42] = true, [43] = true,
            [57] = true, [58] = true, [59] = true, [60] = true,
            [61] = true, [62] = true, [63] = true, [64] = true, [65] = true,
            [66] = true, [67] = true, [68] = true, [69] = true, [70] = true
        }
        local function getItemMeta(iid)
            local d = nil
            if ItemHandler and ItemHandler.GetItemData then
                local okD, resD = pcall(ItemHandler.GetItemData, ItemHandler, iid)
                if okD and type(resD) == "table" then d = resD end
            end
            if not d and ItemData and type(ItemData.ItemConfigs) == "table" then
                d = ItemData.ItemConfigs[iid]
            end
            return d
        end
        local function isAllowedMarketSpeedup(iid, dOpt)
            local d = dOpt or getItemMeta(iid)
            local opSpd = const_pb and const_pb.EnumItemOpType and tonumber(const_pb.EnumItemOpType.Speedup)
            local tgtAll = const_pb and const_pb.EnumItemSpeedupTarget and tonumber(const_pb.EnumItemSpeedupTarget.All)
            local tgtBld = const_pb and const_pb.EnumItemSpeedupTarget and tonumber(const_pb.EnumItemSpeedupTarget.Building)
            if d and opSpd and tonumber(d.OpType) == opSpd and tgtAll and tgtBld then
                local t = tonumber(d.Target)
                return (t == tgtBld or t == tgtAll)
            end
            return ALLOWED_SPD_FALLBACK[iid] == true
        end

        local function modeToMinPct(modeVal)
            if modeVal == 1 then return 0 end
            if modeVal == 2 then return 1 end
            return -1
        end

        if not StageData then return end
        local status = tonumber(StageData.StageStatus) or 0

        -- Sync initial stage info if not loaded yet (retry every 8s)
        if status == 0 then
            reqStageInfoSafe(8000)
            emitStat("SYNCING", 0, 0, 0, "", false)
            return
        end

        -- Merchant not currently in city (StageStatus == 2): re-sync on arrival time AND every 75s as a safety net
        -- (a dropped StageInfoNtf must never leave the box thinking the market is still closed!)
        if status ~= 1 then
            local updT = tonumber(StageData.UpdateTime) or 0
            local nowSec = math.floor(nowMs / 1000)
            local updSec = (updT > 100000000000) and math.floor(updT / 1000) or updT
            if updSec > 0 and nowSec > (updSec + 3) then
                reqStageInfoSafe(12000)
            else
                reqStageInfoSafe(75000)
            end
            emitStat("ABSENT", 0, 0, 0, "", false)
            return
        end

        -- Merchant IS PRESENT (StageStatus == 1)
        local updT = tonumber(StageData.UpdateTime) or 0
        local nowSec = math.floor(nowMs / 1000)
        local updSec = (updT > 100000000000) and math.floor(updT / 1000) or updT
        local leftSec = (updSec > nowSec) and (updSec - nowSec) or 0
        local freeRef = tonumber(StageData.CurLeftFreeTimes) or 0
        local maxRef = tonumber(StageData.CurLeftRefreshTimes) or 0

        -- Merchant departure time already passed locally -> state is stale, resync now and abort tick
        if updSec > 0 and nowSec > (updSec + 3) then
            reqStageInfoSafe(8000)
            emitStat("SYNCING", 0, freeRef, maxRef, "", false)
            return
        end
        -- After a purchase, resync the shelf so sold-out slots (Limit = 0) are never re-bought
        if st.needSyncMs and st.needSyncMs > 0 and nowMs >= st.needSyncMs then
            if reqStageInfoSafe(2500) then st.needSyncMs = 0 end
        end

        local goodsRoot = StageData.StageGoods
        if type(goodsRoot) ~= "table" then
            reqStageInfoSafe(8000)
            emitStat("PRESENT", leftSec, freeRef, maxRef, "", false)
            return
        end

        local liveParts = {}
        local bestPick = nil
        local bestScore = -1
        local waitingBagInit = false

        local cats = { 1, 2, 3, 4 }
        for ci = 1, 4 do
            local catIdx = cats[ci]
            local catCfg = cfg.cats[catIdx] or { rss = 0, gem = 0 }
            local grp = goodsRoot[catIdx] or goodsRoot[tostring(catIdx)]
            if type(grp) == "table" then
                local iterTbl = (grp.Id ~= nil and grp.Item ~= nil) and { grp } or grp
                for _, g in pairs(iterTbl) do
                    if type(g) == "table" then
                        local gid = tonumber(g.Id) or 0
                        local iid = (type(g.Item) == "table" and tonumber(g.Item.Id)) or 0
                        local cnt = (type(g.Item) == "table" and tonumber(g.Item.Cnt)) or 1
                        local lim = tonumber(g.Limit) or 0
                        local price = tonumber(g.Price) or 0
                        local rType = g.ResType
                        local rawDisc = (tonumber(g.Discount) or 0) + (tonumber(g.ExtDiscount) or 0)
                        local discPct = (rawDisc > 1.0) and math.floor(rawDisc + 0.5) or math.floor(rawDisc * 100 + 0.5)
                        if discPct < 0 then discPct = 0 end
                        if rawDisc > 0 and discPct == 0 then discPct = 1 end

                        local isGem = (const_pb and const_pb.Gem ~= nil and rType == const_pb.Gem)
                        local isFood = (const_pb and const_pb.Food ~= nil and rType == const_pb.Food)
                        local isWood = (const_pb and const_pb.Wood ~= nil and rType == const_pb.Wood)
                        local isStone = (const_pb and const_pb.Stone ~= nil and rType == const_pb.Stone)
                        local isCoin = (const_pb and const_pb.Coin ~= nil and rType == const_pb.Coin)

                        local curCode = "O"
                        if isGem then curCode = "G"
                        elseif isFood then curCode = "F"
                        elseif isWood then curCode = "W"
                        elseif isStone then curCode = "S"
                        elseif isCoin then curCode = "C"
                        end

                        if #liveParts < 20 and iid > 0 then
                            liveParts[#liveParts + 1] = tostring(iid) .. ":" .. curCode .. ":" .. tostring(discPct) .. ":" .. tostring(price) .. ":" .. tostring(lim)
                        end

                        if lim > 0 and gid > 0 and iid > 0 and price > 0 then
                            local cdExp = st.slotCd[gid] or 0
                            if nowMs >= cdExp then
                                local legRule = cfg.items[iid]
                                local eligible = false

                                if isGem then
                                    if cfg.buyGem then
                                        local minPct = (legRule and legRule.gem) or modeToMinPct(catCfg.gem)
                                        if minPct >= 0 and discPct >= minPct then
                                            local haveGem = (CityBuildRssHandler and CityBuildRssHandler.GetUserRss and tonumber(CityBuildRssHandler:GetUserRss(const_pb.Gem))) or 0
                                            if haveGem >= price and (haveGem - price) >= cfg.minGemReserve then
                                                eligible = true
                                            end
                                        end
                                    end
                                elseif isFood or isWood or isStone or isCoin then
                                    local rssAllowed = cfg.buyRss and (
                                        (isFood and cfg.useFood) or
                                        (isWood and cfg.useWood) or
                                        (isStone and cfg.useStone) or
                                        (isCoin and cfg.useCoin)
                                    )
                                    if rssAllowed then
                                        local minPct = (legRule and legRule.rss) or modeToMinPct(catCfg.rss)
                                        if minPct >= 0 and discPct >= minPct then
                                            local haveRss = (CityBuildRssHandler and CityBuildRssHandler.GetUserRss and tonumber(CityBuildRssHandler:GetUserRss(rType))) or 0
                                            if haveRss >= price then
                                                eligible = true
                                            end
                                        end
                                    end
                                end

                                if eligible then
                                    local itemMeta = getItemMeta(iid)
                                    local opSpd = const_pb and const_pb.EnumItemOpType and tonumber(const_pb.EnumItemOpType.Speedup)
                                    if catIdx == 2 or (itemMeta and opSpd and tonumber(itemMeta.OpType) == opSpd) then
                                        if not isAllowedMarketSpeedup(iid, itemMeta) then
                                            eligible = false
                                        end
                                    end
                                end

                                if eligible and cfg.capByItem[iid] then
                                    local capRule = cfg.capByItem[iid]
                                    if (tonumber(capRule.cap) or 0) <= 0 then
                                        -- 0 = User explicitly disabled buying this Buff family!
                                        eligible = false
                                    elseif not bagReady then
                                        if ItemHandler and ItemHandler.GetMyItemList then
                                            waitingBagInit = true
                                        end
                                        eligible = false
                                    elseif isBagCapReached(iid) then
                                        eligible = false
                                    end
                                end

                                if eligible then
                                    -- Prioritize Resources over Gems, then highest discount %
                                    local score = (isGem and 0 or 1000) + discPct
                                    if score > bestScore then
                                        bestScore = score
                                        bestPick = {
                                            gRef = g,
                                            gid = gid,
                                            iid = iid,
                                            cnt = cnt,
                                            isGem = isGem,
                                            curCode = curCode,
                                            discPct = discPct,
                                            price = price
                                        }
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end

        local liveStr = table.concat(liveParts, ";")

        -- Execute 1 silent purchase per cycle (1.2s rate limit, 0 UI popups!)
        if bestPick and NetMessageMgr and api_module and api_module.ApiStageBuyReq then
            if (not st.lastBuyMs or (nowMs - st.lastBuyMs) >= 1200)
                and (not NetMessageMgr.HasRequest or not NetMessageMgr:HasRequest(api_module.ApiStageBuyReq)) then
                local req = NetMessageMgr:GetStruct(api_module.ApiStageBuyReq)
                if req then
                    req.Id = bestPick.gid
                    local preCnt = 0
                    local buyHasCap = (cfg.capByItem[bestPick.iid] and bagReady) and true or false
                    if buyHasCap then
                        preCnt = getSingleBagCount(bestPick.iid)
                    end
                    local buyGRef = bestPick.gRef
                    local buyIid = bestPick.iid
                    local buyAddAmt = math.max(1, tonumber(bestPick.cnt) or 1)
                    local buyAckDone = false
                    local buyErr = false
                    local buyPendApplied = false
                    local buyCb = function(isCommon, ack)
                        buyAckDone = true
                        local isErr = (isCommon and type(ack) == "table" and error_pb and error_pb.OK ~= nil and ack.Code ~= nil and ack.Code ~= error_pb.OK)
                        if isErr then
                            buyErr = true
                            if buyPendApplied and st.pendingBag and st.pendingBag[buyIid] then
                                local pend = st.pendingBag[buyIid]
                                pend.addCnt = (tonumber(pend.addCnt) or 0) - buyAddAmt
                                if pend.addCnt <= 0 then
                                    st.pendingBag[buyIid] = nil
                                end
                            end
                            st.needSyncMs = 1
                        else
                            if type(buyGRef) == "table" then
                                buyGRef.Limit = math.max(0, (tonumber(buyGRef.Limit) or 1) - 1)
                            end
                            st.needSyncMs = nowMs + 1200
                        end
                        return true
                    end
                    local okS = pcall(NetMessageMgr.SendRequest, NetMessageMgr, api_module.ApiStageBuyReq, req, buyCb)
                    if okS then
                        st.lastBuyMs = nowMs
                        st.slotCd[bestPick.gid] = nowMs + 6500
                        if not buyErr then
                            if not buyAckDone then
                                st.needSyncMs = nowMs + 1200
                            end
                            if buyHasCap then
                                buyPendApplied = true
                                local prevP = st.pendingBag[buyIid]
                                if prevP and nowMs < prevP.expMs and preCnt <= prevP.baseCnt then
                                    st.pendingBag[buyIid] = {
                                        baseCnt = prevP.baseCnt,
                                        addCnt = prevP.addCnt + buyAddAmt,
                                        expMs = nowMs + 5500
                                    }
                                else
                                    st.pendingBag[buyIid] = {
                                        baseCnt = preCnt,
                                        addCnt = buyAddAmt,
                                        expMs = nowMs + 5500
                                    }
                                end
                            end
                            if bestPick.isGem then
                                st.boughtGem = (st.boughtGem or 0) + 1
                            else
                                st.boughtRss = (st.boughtRss or 0) + 1
                            end
                            st.acts = (st.acts or 0) + 1
                            st.lastAct = "BUY|" .. tostring(bestPick.iid) .. "|" .. bestPick.curCode .. "|" .. tostring(bestPick.discPct) .. "|" .. tostring(bestPick.price)
                            emitStat("PRESENT", leftSec, freeRef, maxRef, liveStr, true)
                        end
                        return
                    end
                end
            end
        elseif not waitingBagInit and cfg.freeRefresh and freeRef > 0 and NetMessageMgr and api_module and api_module.ApiStageRefreshReq then
            -- No more eligible items on this shelf -> Free Refresh (strictly 0 Gems, gated only on CurLeftFreeTimes > 0)
            local buySettled = (not st.lastBuyMs) or ((nowMs - st.lastBuyMs) >= 2600)
            local refReady = (not st.lastRefMs) or ((nowMs - st.lastRefMs) >= 4500)
            if buySettled and refReady
                and (not NetMessageMgr.HasRequest or (not NetMessageMgr:HasRequest(api_module.ApiStageRefreshReq) and not NetMessageMgr:HasRequest(api_module.ApiStageBuyReq))) then
                local req = NetMessageMgr:GetStruct(api_module.ApiStageRefreshReq)
                if req then
                    local refAckDone = false
                    local refErr = false
                    local refCb = function(isCommon, ack)
                        refAckDone = true
                        local isErr = (isCommon and type(ack) == "table" and error_pb and error_pb.OK ~= nil and ack.Code ~= nil and ack.Code ~= error_pb.OK)
                        if isErr then
                            refErr = true
                            st.needSyncMs = 1
                        else
                            st.needSyncMs = nowMs + 1200
                        end
                        return true
                    end
                    local okR = pcall(NetMessageMgr.SendRequest, NetMessageMgr, api_module.ApiStageRefreshReq, req, refCb)
                    if okR then
                        st.lastRefMs = nowMs
                        st.slotCd = {}
                        if not refErr then
                            local newFreeRef = math.max(0, freeRef - 1)
                            StageData.CurLeftFreeTimes = newFreeRef
                            if not refAckDone then
                                st.needSyncMs = nowMs + 1200
                            end
                            st.refreshes = (st.refreshes or 0) + 1
                            st.acts = (st.acts or 0) + 1
                            st.lastAct = "REFRESH|FREE"
                            emitStat("PRESENT", leftSec, newFreeRef, maxRef, liveStr, true)
                        end
                        return
                    end
                end
            end
        end

        emitStat("PRESENT", leftSec, freeRef, maxRef, liveStr, false)
    end)
    if not okMk and GameServerLog then
        pcall(GameServerLog, "AutoFogMarketErr", tostring(errMk), "0", "0")
    end
end
""", '@Stage_AutoMarketTick.lua')
    p_mkt_tick['src'] = st_src

    st_idx_tick = len(st_top['protos'])
    st_top['protos'].append(p_mkt_tick)
    k_st_self = add_const(st_top, 'StageHandler')
    k_st_tick = add_const(st_top, 'AutoMarketTick')

    r_sb = max(st_top['stack'], 10)
    st_base_code  = st_top['code'][:-1]
    st_base_lines = st_top['lines'][:-1]
    st_last_ln    = st_top['lines'][-1]
    st_tail = [
        ABx('GETGLOBAL', r_sb,     k_st_self),
        ABx('LOADK',     r_sb + 1, k_st_tick),
        ABx('CLOSURE',   r_sb + 2, st_idx_tick),
        ABC('SETTABLE',  r_sb,     r_sb + 1, r_sb + 2),
        ABC('RETURN',    0, 1, 0),
    ]
    st_top['code']  = st_base_code + st_tail
    st_top['lines'] = st_base_lines + [st_last_ln] * len(st_tail)
    st_top['stack'] = r_sb + 5
    for loc in st_top['locs']:
        if loc[2] >= len(st_base_code):
            loc[2] = len(st_top['code']) - 1

    patched_stage = encode_ls(st_top, st_r.header, 'StageHandler.ls', len(raw_stage))
    return patched_stage
