# ==============================================================================
# PATCH GROUP 08: PAUSE GATE & 5 ACCOUNT / CITY OPS (100% LOCAL AUTOFOG LOGS)
#   1. PollPauseTasksFlag & IsTasksPaused (_G.__rok_tasks_paused)
#   2. AutoBindMailOp      (autobind_mail.on + autobind_mail_cfg.txt)
#   3. AutoSetPwdOp        (autoset_pwd.on + autoset_pwd_cfg.txt -> SECOND | ACCOUNT)
#   4. AutoRenameOp        (autorename.on + autorename_cfg.txt -> 0 Gem default)
#   5. AutoCityEditOp      (autocity_edit.on + autocity_edit_cfg.txt -> AUTO_ARRANGE | ENABLE_SLOT | OPEN_UI)
#   6. AutoBirthdayGiftOp  (autobirthday_gift.on + autobirthday_gift_cfg.txt -> 0 Gem + CdKey + PSPLua)
# ==============================================================================
from .core_codec import (
    crypt_ls, Reader, OPNAMES,
    ABC, ABx, RK, add_const, compile_lua_proto, encode_ls
)


def build_account_and_city_ops_patches(raw_or_patched_cbr):
    cbr_dec = crypt_ls(raw_or_patched_cbr, 'CityBuildRssHandler.ls', encrypt=False)
    cbr_r   = Reader(cbr_dec)
    cbr_top = cbr_r.proto()
    cbr_src = cbr_top['protos'][-1]['src']

    # -------------------------------------------------------------------------
    # 1. CityBuildRssHandler:IsTasksPaused(self)
    # -------------------------------------------------------------------------
    p_is_paused = compile_lua_proto(r"""
return function(self)
    return (_G.__rok_tasks_paused == true)
end
""", '@CBR_IsTasksPaused.lua')
    p_is_paused['src'] = cbr_src

    # -------------------------------------------------------------------------
    # 2. CityBuildRssHandler:PollPauseTasksFlag(self, curTime)
    #    Polls save/pause_tasks.on at ~600ms cadence, updates _G.__rok_tasks_paused,
    #    and logs GameServerLog("AutoFogBotControl", "PAUSED"/"RESUMED", "1", "0")
    #    strictly on state transitions (never uploads to server).
    # -------------------------------------------------------------------------
    p_poll_pause = compile_lua_proto(r"""
return function(self, curTime)
    if not eng or not eng.GetCachePath or not Utils or not Utils.FileExists then
        return (_G.__rok_tasks_paused == true)
    end
    local nowC = (os and os.clock and os.clock()) or 0
    local lastC = _G.__rok_pause_poll_c
    if type(lastC) == "number" and nowC >= lastC and (nowC - lastC) < 0.6 then
        return (_G.__rok_tasks_paused == true)
    end
    _G.__rok_pause_poll_c = nowC

    local cPath = eng.GetCachePath()
    if type(cPath) ~= "string" or cPath == "" then
        return (_G.__rok_tasks_paused == true)
    end

    local isPaused = (Utils:FileExists(cPath .. "pause_tasks.on") == true)
    local prev = _G.__rok_tasks_paused
    if prev ~= isPaused then
        _G.__rok_tasks_paused = isPaused
        if GameServerLog and (isPaused or prev == true) then
            pcall(GameServerLog, "AutoFogBotControl", isPaused and "PAUSED" or "RESUMED", "1", "0")
        end
    end
    return isPaused
end
""", '@CBR_PollPauseTasksFlag.lua')
    p_poll_pause['src'] = cbr_src

    # -------------------------------------------------------------------------
    # 3. CityBuildRssHandler:_InstallAccountOpHooks(self)
    #    Idempotent (_G.__rok_bind_hooked) hook installer for:
    #      - _G.LimPCEventResult (204103 AccountBindingSuccess / 204101 PasswordChangeSuccess)
    #      - LimPCHelperLua.ParseData
    #      - SDKInterface.SDK_onBindFinish
    #      - EVENT_SECOND_PASSWORD_ERROR listener
    # -------------------------------------------------------------------------
    p_install_hooks = compile_lua_proto(r"""
return function(self)
    if not _G.__rok_bind_hooked and (LimPCHelperLua or SDKInterface or _G.LimPCEventResult) then
        _G.__rok_bind_hooked = true

        local function getCache()
            return (eng and eng.GetCachePath and eng.GetCachePath()) or nil
        end

        local function readBindEmailFromDisk(cPath)
            if type(cPath) ~= "string" or not io or not io.open then return "" end
            local f = io.open(cPath .. "autobind_mail_cfg.txt", "rb")
            if not f then return "" end
            local line = f:read("*l") or ""
            f:close()
            line = string.gsub(line, "[\r\n]+$", "")
            local sep = string.find(line, "|", 1, true)
            if sep then
                return string.sub(line, 1, sep - 1)
            end
            return line
        end

        local function onBindSuccess()
            local cPath = getCache()
            local cbr = rawget(_G, "CityBuildRssHandler")
            local email = (cbr and cbr._pendingBindEmail) or ""
            if email == "" and cPath then
                email = readBindEmailFromDisk(cPath)
            end
            local hadPending = (email ~= "")
            if not hadPending and cPath and io and io.open then
                local f = io.open(cPath .. "autobind_mail.on", "rb")
                if f then f:close(); hadPending = true end
            end
            if cbr then
                cbr._pendingBindEmail = nil
                cbr._bindMailOpenedKey = nil
            end
            if cPath and os and os.remove then
                pcall(os.remove, cPath .. "autobind_mail.on")
                pcall(os.remove, cPath .. "autobind_mail_cfg.txt")
            end
            if hadPending and GameServerLog then
                pcall(GameServerLog, "AutoFogAccountOp", "BIND_MAIL_OK", tostring(email), "1")
            end
        end

        local function onAccPwdSuccess()
            local cPath = getCache()
            local cbr = rawget(_G, "CityBuildRssHandler")
            local hadPending = (cbr and cbr._accPwdOpened == true) or false
            if cbr then
                cbr._accPwdOpened = nil
            end
            if cPath and os and os.remove then
                pcall(os.remove, cPath .. "autoset_pwd.on")
                pcall(os.remove, cPath .. "autoset_pwd_cfg.txt")
            end
            if hadPending and GameServerLog then
                pcall(GameServerLog, "AutoFogAccountOp", "SET_ACC_PWD_OK", "1", "1")
            end
        end

        local function handleLimJson(rawData)
            if type(rawData) ~= "string" or rawData == "" then return end
            if not eng or not eng.json or not eng.json.DecodeJson then return end
            local okJ, tbl = pcall(eng.json.DecodeJson, rawData)
            if not okJ or type(tbl) ~= "table" then return end
            local okCode = (LimPCHelperLua and LimPCHelperLua.ErrorCode and LimPCHelperLua.ErrorCode.OK) or 0
            if tbl.err_code ~= nil and tbl.err_code ~= okCode then return end
            local evt = tonumber(tbl.evt_code)
            local bindCode = (LimPCHelperLua and LimPCHelperLua.EventCode and LimPCHelperLua.EventCode.AccountBindingSuccess) or 204103
            local pwdCode  = (LimPCHelperLua and LimPCHelperLua.EventCode and LimPCHelperLua.EventCode.PasswordChangeSuccess) or 204101
            if evt == bindCode or evt == 204103 then
                onBindSuccess()
            elseif evt == pwdCode or evt == 204101 then
                onAccPwdSuccess()
            end
        end

        if type(_G.LimPCEventResult) == "function" then
            local origLpe = _G.LimPCEventResult
            _G.LimPCEventResult = function(data, ...)
                pcall(handleLimJson, data)
                return origLpe(data, ...)
            end
        end

        if LimPCHelperLua and type(LimPCHelperLua.ParseData) == "function" then
            local origPd = LimPCHelperLua.ParseData
            LimPCHelperLua.ParseData = function(lSelf, func_name, data, silent, ...)
                if type(data) == "string" then
                    pcall(handleLimJson, data)
                elseif type(func_name) == "string" and string.find(func_name, "{", 1, true) then
                    pcall(handleLimJson, func_name)
                end
                return origPd(lSelf, func_name, data, silent, ...)
            end
        end

        if SDKInterface and type(SDKInterface.SDK_onBindFinish) == "function" then
            local origBf = SDKInterface.SDK_onBindFinish
            SDKInterface.SDK_onBindFinish = function(content, ...)
                local ok = false
                if type(content) == "table" then
                    local bs = content.bSuccess
                    ok = (bs == true or bs == "true" or bs == "True" or bs == "TRUE" or bs == "1")
                end
                if ok then
                    pcall(onBindSuccess)
                end
                return origBf(content, ...)
            end
        end
    end

    if not self._secPwdErrHooked and EventDispatcher and EventDispatcher.RegisterEvent and EVENT_SECOND_PASSWORD_ERROR then
        self._secPwdErrHooked = true
        pcall(EventDispatcher.RegisterEvent, EventDispatcher, EVENT_SECOND_PASSWORD_ERROR, self, function(cbrSelf, ev)
            local nowMs = (GameTimer and GameTimer.ServerTime and tonumber((GameTimer:ServerTime()))) or 0
            local pendUntil = cbrSelf and tonumber(cbrSelf._secPwdPendingUntil) or 0
            if pendUntil > 0 and (nowMs == 0 or nowMs <= pendUntil) then
                cbrSelf._secPwdPendingUntil = nil
                local errCode = (type(ev) == "table" and ev.code) or "ERR"
                if GameServerLog then
                    pcall(GameServerLog, "AutoFogAccountOp", "SET_SECOND_PWD_ERR", tostring(errCode), "0")
                end
            end
        end)
    end
end
""", '@CBR_InstallAccountOpHooks.lua')
    p_install_hooks['src'] = cbr_src

    # -------------------------------------------------------------------------
    # 4. CityBuildRssHandler:_RunBindMailOp(self, cPath, nowMs)
    # -------------------------------------------------------------------------
    p_bind_mail = compile_lua_proto(r"""
return function(self, cPath, nowMs)
    if self._InstallAccountOpHooks then
        pcall(self._InstallAccountOpHooks, self)
    end
    if not SDKInterface or not LimPCHelperLua then
        return
    end
    if GameLoadingMgr and not GameLoadingMgr.isLogicLoadingPhaseEnd then
        return
    end

    local email, pwd = "", ""
    if io and io.open then
        local cf = io.open(cPath .. "autobind_mail_cfg.txt", "rb")
        if cf then
            local line = cf:read("*l") or ""
            cf:close()
            line = string.gsub(line, "[\r\n]+$", "")
            local sep = string.find(line, "|", 1, true)
            if sep then
                email = string.sub(line, 1, sep - 1)
                pwd   = string.sub(line, sep + 1)
            else
                email = line
            end
        end
    end
    email = string.match(tostring(email or ""), "^%s*(.-)%s*$") or ""

    if SDKInterface.isAccountBindingEmail then
        local okB, isBound = pcall(SDKInterface.isAccountBindingEmail, SDKInterface)
        if okB and isBound == true then
            local code = (self._bindMailOpenedKey ~= nil) and "BIND_MAIL_OK" or "BIND_MAIL_ALREADY"
            self._pendingBindEmail = nil
            self._bindMailOpenedKey = nil
            if os and os.remove then
                pcall(os.remove, cPath .. "autobind_mail.on")
                pcall(os.remove, cPath .. "autobind_mail_cfg.txt")
            end
            if GameServerLog then
                pcall(GameServerLog, "AutoFogAccountOp", code, email, "1")
            end
            return
        end
    end

    if email == "" then
        if os and os.remove then
            pcall(os.remove, cPath .. "autobind_mail.on")
        end
        if GameServerLog then
            pcall(GameServerLog, "AutoFogAccountOp", "BIND_MAIL_ERR", "EMPTY_EMAIL", "0")
        end
        return
    end

    local opKey = email .. "|" .. tostring(pwd)
    if self._bindMailOpenedKey == opKey then
        return
    end
    if not LimPCHelperLua.AccountPageOpen then
        return
    end

    self._pendingBindEmail = email
    self._bindMailOpenedKey = opKey
    local okOpen = pcall(LimPCHelperLua.AccountPageOpen, LimPCHelperLua)
    if okOpen then
        if GameServerLog then
            pcall(GameServerLog, "AutoFogAccountOp", "BIND_MAIL_OPENED", email, "1")
        end
    else
        self._pendingBindEmail = nil
        self._bindMailOpenedKey = nil
        if os and os.remove then
            pcall(os.remove, cPath .. "autobind_mail.on")
            pcall(os.remove, cPath .. "autobind_mail_cfg.txt")
        end
        if GameServerLog then
            pcall(GameServerLog, "AutoFogAccountOp", "BIND_MAIL_ERR", "OPEN_FAIL", "0")
        end
    end
end
""", '@CBR_RunBindMailOp.lua')
    p_bind_mail['src'] = cbr_src

    # -------------------------------------------------------------------------
    # 5. CityBuildRssHandler:_RunSetPwdOp(self, cPath, nowMs)
    # -------------------------------------------------------------------------
    p_set_pwd = compile_lua_proto(r"""
return function(self, cPath, nowMs)
    if self._InstallAccountOpHooks then
        pcall(self._InstallAccountOpHooks, self)
    end
    if GameLoadingMgr and not GameLoadingMgr.isLogicLoadingPhaseEnd then
        return
    end

    local rawLine = ""
    if io and io.open then
        local cf = io.open(cPath .. "autoset_pwd_cfg.txt", "rb")
        if cf then
            rawLine = cf:read("*l") or ""
            cf:close()
        end
    end
    rawLine = string.gsub(rawLine, "[\r\n]+$", "")

    local parts = {}
    local pos = 1
    while true do
        local sep = string.find(rawLine, "|", pos, true)
        if not sep then
            parts[#parts + 1] = string.sub(rawLine, pos)
            break
        end
        parts[#parts + 1] = string.sub(rawLine, pos, sep - 1)
        pos = sep + 1
    end
    local mode   = string.upper(string.match(tostring(parts[1] or ""), "^%s*(.-)%s*$") or "")
    local newPwd = tostring(parts[2] or "")
    local oldPwd = tostring(parts[3] or "")
    if mode == "" then mode = "SECOND" end

    if mode == "ACCOUNT" then
        if not LimPCHelperLua or not LimPCHelperLua.AccountPageOpen then
            return
        end
        -- Remove plaintext config & flag immediately on execution
        if os and os.remove then
            pcall(os.remove, cPath .. "autoset_pwd.on")
            pcall(os.remove, cPath .. "autoset_pwd_cfg.txt")
        end
        self._accPwdOpened = true
        local okOpen = pcall(LimPCHelperLua.AccountPageOpen, LimPCHelperLua)
        if okOpen then
            if GameServerLog then
                pcall(GameServerLog, "AutoFogAccountOp", "SET_ACC_PWD_OPENED", "1", "1")
            end
        else
            self._accPwdOpened = nil
            if GameServerLog then
                pcall(GameServerLog, "AutoFogAccountOp", "SET_ACC_PWD_ERR", "OPEN_FAIL", "0")
            end
        end
        return
    end

    -- Branch SECOND: 100% Background Second Password via SecondPwdHandler
    if not SecondPwdHandler or not SecondPwdHandler.SecondPwdReq or not message_pb or not message_pb.SecondPasswordOpReq then
        return
    end

    -- Security: wipe plaintext password file & .on flag immediately before validation/RPC
    if os and os.remove then
        pcall(os.remove, cPath .. "autoset_pwd.on")
        pcall(os.remove, cPath .. "autoset_pwd_cfg.txt")
    end

    if #newPwd < 6 or #newPwd > 12 or not string.match(newPwd, "^[0-9a-zA-Z]+$") then
        if GameServerLog then
            pcall(GameServerLog, "AutoFogAccountOp", "SET_SECOND_PWD_ERR", "INVALID_FORMAT", "0")
        end
        return
    end

    local isEnabled = false
    if SecondPwdHandler.IsEnableSecondPwd then
        local okEn, enRes = pcall(SecondPwdHandler.IsEnableSecondPwd, SecondPwdHandler)
        isEnabled = (okEn and enRes == true)
    end

    if isEnabled and oldPwd == "" then
        if GameServerLog then
            pcall(GameServerLog, "AutoFogAccountOp", "SET_SECOND_PWD_ALREADY", "1", "1")
        end
        return
    end

    local opType = isEnabled and message_pb.SecondPasswordOpReq.Modify or message_pb.SecondPasswordOpReq.Set
    if not opType then
        if GameServerLog then
            pcall(GameServerLog, "AutoFogAccountOp", "SET_SECOND_PWD_ERR", "NO_OPTYPE", "0")
        end
        return
    end

    self._secPwdPendingUntil = (nowMs > 0) and (nowMs + 15000) or 15000
    local cbrSelf = self
    local cb = function()
        if cbrSelf then cbrSelf._secPwdPendingUntil = nil end
        if GameServerLog then
            pcall(GameServerLog, "AutoFogAccountOp", "SET_SECOND_PWD_OK", "1", "1")
        end
    end

    local okCall
    if isEnabled then
        okCall = pcall(SecondPwdHandler.SecondPwdReq, SecondPwdHandler, opType, cb, oldPwd, nil, newPwd)
    else
        okCall = pcall(SecondPwdHandler.SecondPwdReq, SecondPwdHandler, opType, cb, newPwd)
    end
    if not okCall then
        self._secPwdPendingUntil = nil
        if GameServerLog then
            pcall(GameServerLog, "AutoFogAccountOp", "SET_SECOND_PWD_ERR", "CALL_FAIL", "0")
        end
    end
end
""", '@CBR_RunSetPwdOp.lua')
    p_set_pwd['src'] = cbr_src

    # -------------------------------------------------------------------------
    # 6. CityBuildRssHandler:_RunRenameOp(self, cPath, nowMs, myCity)
    # -------------------------------------------------------------------------
    p_rename = compile_lua_proto(r"""
return function(self, cPath, nowMs, myCity)
    local mc = myCity or (CityBuildHandler and CityBuildHandler.GetMyCity and CityBuildHandler:GetMyCity()) or nil
    if not mc then return end
    if not UserHandler or not UserHandler.GetPlayerName then return end
    local curName = UserHandler:GetPlayerName()
    if curName == nil then return end

    if self._renameInFlight and nowMs > 0 and self._renameInFlightUntil and nowMs < self._renameInFlightUntil then
        return
    end

    local rawLine = ""
    if io and io.open then
        local cf = io.open(cPath .. "autorename_cfg.txt", "rb")
        if cf then
            rawLine = cf:read("*l") or ""
            cf:close()
        end
    end
    rawLine = string.gsub(rawLine, "[\r\n]+$", "")

    local parts = {}
    local pos = 1
    while true do
        local sep = string.find(rawLine, "|", pos, true)
        if not sep then
            parts[#parts + 1] = string.sub(rawLine, pos)
            break
        end
        parts[#parts + 1] = string.sub(rawLine, pos, sep - 1)
        pos = sep + 1
    end

    local targetName = string.match(tostring(parts[1] or ""), "^%s*(.-)%s*$") or ""
    local allowGem   = (tonumber(parts[2]) == 1)
    local autoSuffix = (tonumber(parts[3]) == 1)

    if os and os.remove then
        pcall(os.remove, cPath .. "autorename.on")
        pcall(os.remove, cPath .. "autorename_cfg.txt")
    end

    if targetName == "" then
        if GameServerLog then
            pcall(GameServerLog, "AutoFogAccountOp", "RENAME_ERR", "EMPTY_NAME", "0")
        end
        return
    end

    if tostring(curName) == targetName then
        if GameServerLog then
            pcall(GameServerLog, "AutoFogAccountOp", "RENAME_SKIP_SAME", targetName, "1")
        end
        return
    end

    local cardNum = 0
    if ItemHandler and ItemHandler.GetMyItemNum then
        local okCard, nCard = pcall(ItemHandler.GetMyItemNum, ItemHandler, 133)
        if okCard then cardNum = tonumber(nCard) or 0 end
    end
    if cardNum < 1 and not allowGem then
        if GameServerLog then
            pcall(GameServerLog, "AutoFogAccountOp", "RENAME_NO_CARD", targetName, "0")
        end
        return
    end

    if not NetMessageMgr or not NetMessageMgr.GetStruct or not NetMessageMgr.SendRequest
        or not api_module or not api_module.ApiPlayerCheckNameReq or not api_module.ApiRenameReq then
        if GameServerLog then
            pcall(GameServerLog, "AutoFogAccountOp", "RENAME_ERR", "NO_API", "0")
        end
        return
    end

    self._renameInFlight = true
    self._renameInFlightUntil = (nowMs > 0) and (nowMs + 20000) or 20000
    local cbrSelf = self

    local function sendFinalRename(finalName)
        local rReq = NetMessageMgr:GetStruct(api_module.ApiRenameReq)
        if not rReq then
            cbrSelf._renameInFlight = false
            if GameServerLog then pcall(GameServerLog, "AutoFogAccountOp", "RENAME_ERR", "NO_STRUCT", "0") end
            return
        end
        rReq.Name = finalName
        NetMessageMgr:SendRequest(api_module.ApiRenameReq, rReq, function(isOk, content)
            cbrSelf._renameInFlight = false
            local okCode = (error_pb and error_pb.OK) or 1
            if isOk and type(content) == "table" and content.Code == okCode then
                if PlayerInfoHandler and PlayerInfoHandler.SetNewPlayerName then
                    pcall(PlayerInfoHandler.SetNewPlayerName, PlayerInfoHandler, finalName)
                end
                if GameServerLog then
                    pcall(GameServerLog, "AutoFogAccountOp", "RENAME_OK", finalName, "1")
                end
            else
                local errC = (type(content) == "table" and content.Code) or "NET"
                if GameServerLog then
                    pcall(GameServerLog, "AutoFogAccountOp", "RENAME_ERR", tostring(errC), "0")
                end
            end
        end)
    end

    local function tryCheckName(candName, retryIdx)
        local cReq = NetMessageMgr:GetStruct(api_module.ApiPlayerCheckNameReq)
        if not cReq then
            cbrSelf._renameInFlight = false
            if GameServerLog then pcall(GameServerLog, "AutoFogAccountOp", "RENAME_ERR", "NO_CHECK_STRUCT", "0") end
            return
        end
        cReq.Name = candName
        NetMessageMgr:SendRequest(api_module.ApiPlayerCheckNameReq, cReq, function(isOk, content)
            local okCode = (error_pb and error_pb.OK) or 1
            local dupCode = error_pb and error_pb.PlayerNameExist
            if isOk and type(content) == "table" and content.Code == okCode then
                sendFinalRename(candName)
            elseif autoSuffix and retryIdx < 3 and type(content) == "table" and dupCode ~= nil and content.Code == dupCode then
                local rnd = math.random(10, 999)
                local base = (#targetName > 13) and string.sub(targetName, 1, 13) or targetName
                tryCheckName(base .. tostring(rnd), retryIdx + 1)
            else
                cbrSelf._renameInFlight = false
                local errC = (type(content) == "table" and content.Code) or "CHECK_FAIL"
                if GameServerLog then
                    pcall(GameServerLog, "AutoFogAccountOp", "RENAME_ERR", tostring(errC), "0")
                end
            end
        end)
    end

    tryCheckName(targetName, 0)
end
""", '@CBR_RunRenameOp.lua')
    p_rename['src'] = cbr_src

    # -------------------------------------------------------------------------
    # 7. CityBuildRssHandler:_RunCityEditOp(self, cPath, nowMs, myCity)
    # -------------------------------------------------------------------------
    p_city_edit = compile_lua_proto(r"""
return function(self, cPath, nowMs, myCity)
    local mc = myCity or (CityBuildHandler and CityBuildHandler.GetMyCity and CityBuildHandler:GetMyCity()) or nil
    if not mc then return end
    if NetMessageMgr and api_module and api_module.ApiMoveBuildingListReq
        and NetMessageMgr.HasRequest and NetMessageMgr:HasRequest(api_module.ApiMoveBuildingListReq) then
        return
    end

    local mode, slot = "", 1
    local hasFile = false
    if io and io.open then
        local cf = io.open(cPath .. "autocity_edit_cfg.txt", "rb")
        if cf then
            hasFile = true
            local line = cf:read("*l") or ""
            cf:close()
            line = string.gsub(line, "[\r\n]+$", "")
            local sep = string.find(line, "|", 1, true)
            if sep then
                mode = string.upper(string.match(string.sub(line, 1, sep - 1), "^%s*(.-)%s*$") or "")
                slot = math.floor(tonumber(string.sub(line, sep + 1)) or 1)
            else
                mode = string.upper(string.match(line, "^%s*(.-)%s*$") or "")
            end
        end
    end

    if os and os.remove then
        pcall(os.remove, cPath .. "autocity_edit.on")
        pcall(os.remove, cPath .. "autocity_edit_cfg.txt")
    end

    if mode == "" then mode = "AUTO_ARRANGE" end
    if slot < 1 then slot = 1 elseif slot > 6 then slot = 6 end

    if mode == "OPEN_UI" then
        if not UIObjectCityEditor and require then
            pcall(require, "UIObjectCityEditor")
        end
        if UIObjectCityEditor and UIObjectCityEditor.Launch then
            local okL = pcall(UIObjectCityEditor.Launch, UIObjectCityEditor, nil, nil, false)
            if okL then
                if GameServerLog then
                    pcall(GameServerLog, "AutoFogAccountOp", "CITY_EDIT_UI_OPENED", "1", "1")
                end
                return
            end
        end
        if GameServerLog then
            pcall(GameServerLog, "AutoFogAccountOp", "CITY_EDIT_ERR", "OPEN_UI", "0")
        end
        return
    end

    if mode == "ENABLE_SLOT" then
        if not CityBuildEditor and require then
            pcall(require, "CityBuildEditor")
        end
        if not CityBuildEditor or not CityBuildEditor.EnableLayout then
            if GameServerLog then
                pcall(GameServerLog, "AutoFogAccountOp", "CITY_EDIT_ERR", "NO_EDITOR", "0")
            end
            return
        end
        if not CityBuildEditor.layoutDataReady and CityBuildEditor.InitLayouts then
            pcall(CityBuildEditor.InitLayouts, CityBuildEditor)
            self._pendingCityEditSlot = slot
            self._pendingCityEditUntil = (nowMs > 0) and (nowMs + 12000) or 12000
            return
        end
        self._pendingCityEditSlot = nil
        local st = CityBuildEditor.GetLayoutState and CityBuildEditor:GetLayoutState(slot) or nil
        if not st or st.isFuncBuildingFull ~= true then
            if GameServerLog then
                pcall(GameServerLog, "AutoFogAccountOp", "CITY_EDIT_SLOT_EMPTY", tostring(slot), "0")
            end
            return
        end
        if CityBuildEditor.SetActiveLayoutIndex then
            pcall(CityBuildEditor.SetActiveLayoutIndex, CityBuildEditor, slot)
        else
            CityBuildEditor.ActiveLayoutIndex = slot
        end
        local okEn, enRes = pcall(CityBuildEditor.EnableLayout, CityBuildEditor, slot)
        if okEn and enRes then
            if GameServerLog then
                pcall(GameServerLog, "AutoFogAccountOp", "CITY_EDIT_OK", "SLOT_" .. tostring(slot), "1")
            end
        else
            if GameServerLog then
                pcall(GameServerLog, "AutoFogAccountOp", "CITY_EDIT_ERR", "SLOT_" .. tostring(slot), "0")
            end
        end
        return
    end

    -- Default: AUTO_ARRANGE
    if CityBuildHandler and CityBuildHandler.AutoArrangeCityLayout then
        local okA, arrOk, movedCnt = pcall(CityBuildHandler.AutoArrangeCityLayout, CityBuildHandler, mc, true)
        if okA and arrOk then
            if GameServerLog then
                pcall(GameServerLog, "AutoFogAccountOp", "CITY_EDIT_OK", "AUTO_ARRANGE", tostring(movedCnt or 0))
            end
        else
            if GameServerLog then
                pcall(GameServerLog, "AutoFogAccountOp", "CITY_EDIT_ERR", "AUTO_ARRANGE", "0")
            end
        end
    else
        if GameServerLog then
            pcall(GameServerLog, "AutoFogAccountOp", "CITY_EDIT_ERR", "NO_ARRANGE_FN", "0")
        end
    end
end
""", '@CBR_RunCityEditOp.lua')
    p_city_edit['src'] = cbr_src

    # -------------------------------------------------------------------------
    # 8. CityBuildRssHandler:_RunBirthdayGiftOp(self, cPath, nowMs, myCity)
    # -------------------------------------------------------------------------
    p_bday_gift = compile_lua_proto(r"""
return function(self, cPath, nowMs, myCity)
    if GameLoadingMgr and not GameLoadingMgr.isLogicLoadingPhaseEnd then return end
    local mc = myCity or (CityBuildHandler and CityBuildHandler.GetMyCity and CityBuildHandler:GetMyCity()) or nil
    if not mc then return end

    local rawLine = ""
    if io and io.open then
        local cf = io.open(cPath .. "autobirthday_gift_cfg.txt", "rb")
        if cf then
            rawLine = cf:read("*l") or ""
            cf:close()
        end
    end
    rawLine = string.gsub(rawLine, "[\r\n]+$", "")

    local parts = {}
    local pos = 1
    while true do
        local sep = string.find(rawLine, "|", pos, true)
        if not sep then
            parts[#parts + 1] = string.sub(rawLine, pos)
            break
        end
        parts[#parts + 1] = string.sub(rawLine, pos, sep - 1)
        pos = sep + 1
    end

    local claimInGame = (tonumber(parts[1]) ~= 0)
    local cdKey       = string.match(tostring(parts[2] or ""), "^%s*(.-)%s*$") or ""
    local openVipWeb  = (tonumber(parts[3]) == 1)

    if os and os.remove then
        pcall(os.remove, cPath .. "autobirthday_gift.on")
        pcall(os.remove, cPath .. "autobirthday_gift_cfg.txt")
    end

    local cnt = 0
    local tags = {}

    if claimInGame then
        tags[#tags + 1] = "CLAIM"
        local noopCb = function() end

        -- 1. Unclaimed free Mail attachments (0 Gem, non-interactive only)
        local MailData    = rawget(_G, "MailData")
        local MailHandler = rawget(_G, "MailHandler")
        if MailData and MailData.is_init and type(MailData.Box) == "table" and MailHandler and MailHandler.SetLoot
            and NetMessageMgr and api_module and api_module.ApiMailGetAllAttachmentReq then
            local boxKeys = { "SystemBox", "AllianceBox", "Report", "Inbox" }
            for bi = 1, #boxKeys do
                local boxId = MailData.Box[boxKeys[bi]]
                if boxId then
                    local okM, mails = pcall(MailData.GetMails, MailData, boxId)
                    if okM and type(mails) == "table" then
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
                        if #batch > 0 and not (NetMessageMgr.HasRequest and NetMessageMgr:HasRequest(api_module.ApiMailGetAllAttachmentReq)) then
                            local okSet = pcall(MailHandler.SetLoot, MailHandler, boxId, batch)
                            if okSet then
                                cnt = cnt + #batch
                                break
                            end
                        end
                    end
                end
            end
        end

        -- 2. VIP daily chest & VIP free points (0 Gem)
        if VipHandler and VipHandler.m_isInit and type(VipData) == "table" then
            if VipData.CanGetFreePoint == true and VipHandler.ClaimPoint then
                local okP = pcall(VipHandler.ClaimPoint, VipHandler, function()
                    if type(VipData) == "table" then VipData.CanGetFreePoint = false end
                end)
                if okP then cnt = cnt + 1 end
            end
            if VipData.CanGetFreeBox == true and VipHandler.ClaimDaily then
                local okB = pcall(VipHandler.ClaimDaily, VipHandler, function()
                    if type(VipData) == "table" then VipData.CanGetFreeBox = false end
                end)
                if okB then cnt = cnt + 1 end
            end
        end

        -- 3. Free Events / DailyFreeGift / WelcomeBack / Anniversary FreeLoot (0 Gem)
        if VipHandler and VipHandler.AutoGiftClaimEventsAndBP then
            local tmpSt = { total = 0, c1 = 0, c2 = 0, c3 = 0, c4 = 0, c5 = 0, c6 = 0 }
            pcall(VipHandler.AutoGiftClaimEventsAndBP, VipHandler, nowMs, tmpSt, {}, 8)
            cnt = cnt + (tonumber(tmpSt.total) or 0)
        end
    end

    -- 4. Optional Giftcode (ApiCdKeyLootReq)
    if cdKey ~= "" then
        tags[#tags + 1] = "CDKEY"
        if NetMessageMgr and NetMessageMgr.GetStruct and NetMessageMgr.SendRequest and api_module and api_module.ApiCdKeyLootReq then
            local req = NetMessageMgr:GetStruct(api_module.ApiCdKeyLootReq)
            if req then
                local devInfo = SDKInterface and SDKInterface.APPDeviceInfo or nil
                if devInfo and devInfo.GameID ~= nil then
                    req.AppId = tonumber(devInfo.AppID) or 2104267
                    local osT = devInfo.OSType
                    if osT == "ios" then
                        req.OsType = 0
                    elseif osT == "android" then
                        req.OsType = 1
                    elseif osT == "pc" or osT == "win" or (eng and eng.GetPlatform and eng.GetPlatform() == PLATFORM_WIN10) then
                        req.OsType = 2
                    else
                        req.OsType = 3
                    end
                    req.ChannelId = devInfo.ChannelID or "self-lilith-0.7"
                else
                    req.AppId = 2104267
                    req.OsType = 2
                    req.ChannelId = "self-lilith-0.7"
                end
                req.PlayerUuid = ""
                req.Cdkey = cdKey
                NetMessageMgr:SendRequest(api_module.ApiCdKeyLootReq, req, function(isCommonAck, content)
                    if isCommonAck and type(content) == "table" and content.Msg == "success" then
                        if GameServerLog then
                            pcall(GameServerLog, "AutoFogAccountOp", "BIRTHDAY_CDKEY_OK", cdKey, "1")
                        end
                    else
                        local errMsg = (type(content) == "table" and (content.Msg or content.Code)) or "NET"
                        if GameServerLog then
                            pcall(GameServerLog, "AutoFogAccountOp", "BIRTHDAY_CDKEY_ERR", tostring(errMsg), "0")
                        end
                    end
                end, api_module.ApiCdKeyLootAck)
            end
        end
    end

    -- 5. Optional PSPLua VIP/Customer Service Portal (uses PSPLua:Show(false))
    if openVipWeb then
        tags[#tags + 1] = "WEB"
        if PSPLua and PSPLua.Show then
            pcall(PSPLua.Show, PSPLua, false)
        end
    end

    local summary = (#tags > 0) and table.concat(tags, "|") or "NONE"
    if GameServerLog then
        pcall(GameServerLog, "AutoFogAccountOp", "BIRTHDAY_GIFT_OK", summary, tostring(cnt))
    end
end
""", '@CBR_RunBirthdayGiftOp.lua')
    p_bday_gift['src'] = cbr_src

    # -------------------------------------------------------------------------
    # 9. CityBuildRssHandler:AutoAccountOpsTick(self, curTime, myCity)
    #    Runs at ~600ms cadence EVEN WHEN _G.__rok_tasks_paused == true.
    # -------------------------------------------------------------------------
    p_acct_ops_tick = compile_lua_proto(r"""
return function(self, curTime, myCity)
    if not self then return end
    if self.PollPauseTasksFlag then
        pcall(self.PollPauseTasksFlag, self, curTime)
    end

    local nowC = (os and os.clock and os.clock()) or 0
    local lastC = self._acctOpsTickC
    if type(lastC) == "number" and nowC >= lastC and (nowC - lastC) < 0.6 then
        return
    end
    self._acctOpsTickC = nowC

    local nowMs = tonumber(curTime) or 0
    if nowMs <= 0 and GameTimer and GameTimer.ServerTime then
        nowMs = tonumber((GameTimer:ServerTime())) or 0
    end

    if self._InstallAccountOpHooks then
        pcall(self._InstallAccountOpHooks, self)
    end

    -- Finish deferred ENABLE_SLOT once CityBuildEditor.layoutDataReady flips true
    if self._pendingCityEditSlot then
        local pendSlot = self._pendingCityEditSlot
        if CityBuildEditor and CityBuildEditor.layoutDataReady then
            self._pendingCityEditSlot = nil
            local st = CityBuildEditor.GetLayoutState and CityBuildEditor:GetLayoutState(pendSlot) or nil
            if not st or st.isFuncBuildingFull ~= true then
                if GameServerLog then
                    pcall(GameServerLog, "AutoFogAccountOp", "CITY_EDIT_SLOT_EMPTY", tostring(pendSlot), "0")
                end
            else
                if CityBuildEditor.SetActiveLayoutIndex then
                    pcall(CityBuildEditor.SetActiveLayoutIndex, CityBuildEditor, pendSlot)
                else
                    CityBuildEditor.ActiveLayoutIndex = pendSlot
                end
                local okEn, enRes = pcall(CityBuildEditor.EnableLayout, CityBuildEditor, pendSlot)
                if okEn and enRes then
                    if GameServerLog then pcall(GameServerLog, "AutoFogAccountOp", "CITY_EDIT_OK", "SLOT_" .. tostring(pendSlot), "1") end
                else
                    if GameServerLog then pcall(GameServerLog, "AutoFogAccountOp", "CITY_EDIT_ERR", "SLOT_" .. tostring(pendSlot), "0") end
                end
            end
        elseif nowMs > 0 and self._pendingCityEditUntil and nowMs >= self._pendingCityEditUntil then
            self._pendingCityEditSlot = nil
            if GameServerLog then
                pcall(GameServerLog, "AutoFogAccountOp", "CITY_EDIT_ERR", "SLOT_TIMEOUT", "0")
            end
        end
    end

    if not eng or not eng.GetCachePath or not Utils or not Utils.FileExists then
        return
    end
    local cPath = eng.GetCachePath()
    if type(cPath) ~= "string" or cPath == "" then
        return
    end

    -- Verify .on existence against real disk when Utils:FileExists hits its 3s RAM cache
    local function hasRealOnFlag(flagName)
        local p = cPath .. flagName
        if not Utils:FileExists(p) then return false end
        if io and io.open then
            local f = io.open(p, "rb")
            if not f then return false end
            f:close()
        end
        return true
    end

    if hasRealOnFlag("autobind_mail.on") and self._RunBindMailOp then
        pcall(self._RunBindMailOp, self, cPath, nowMs)
    elseif self._bindMailOpenedKey ~= nil then
        -- Flag was cleared externally
        self._bindMailOpenedKey = nil
        self._pendingBindEmail = nil
    end

    if hasRealOnFlag("autoset_pwd.on") and self._RunSetPwdOp then
        pcall(self._RunSetPwdOp, self, cPath, nowMs)
    end

    if hasRealOnFlag("autorename.on") and self._RunRenameOp then
        pcall(self._RunRenameOp, self, cPath, nowMs, myCity)
    end

    if hasRealOnFlag("autocity_edit.on") and self._RunCityEditOp then
        pcall(self._RunCityEditOp, self, cPath, nowMs, myCity)
    end

    if hasRealOnFlag("autobirthday_gift.on") and self._RunBirthdayGiftOp then
        pcall(self._RunBirthdayGiftOp, self, cPath, nowMs, myCity)
    end
end
""", '@CBR_AutoAccountOpsTick.lua')
    p_acct_ops_tick['src'] = cbr_src

    # Attach all methods onto CityBuildRssHandler
    methods = [
        ('IsTasksPaused',         p_is_paused),
        ('PollPauseTasksFlag',    p_poll_pause),
        ('_InstallAccountOpHooks', p_install_hooks),
        ('_RunBindMailOp',        p_bind_mail),
        ('_RunSetPwdOp',          p_set_pwd),
        ('_RunRenameOp',          p_rename),
        ('_RunCityEditOp',        p_city_edit),
        ('_RunBirthdayGiftOp',    p_bday_gift),
        ('AutoAccountOpsTick',    p_acct_ops_tick),
    ]

    assert OPNAMES[cbr_top['code'][-1] & 0x3F] == 'RETURN', "Unexpected CityBuildRssHandler TOP tail"
    cbr_base_code  = cbr_top['code'][:-1]
    cbr_base_lines = cbr_top['lines'][:-1]
    cbr_last_ln    = cbr_top['lines'][-1]

    reg_base = max(cbr_top['stack'], 8)
    k_cbr_self = add_const(cbr_top, 'CityBuildRssHandler')
    cbr_tail = [ABx('GETGLOBAL', reg_base, k_cbr_self)]

    for m_name, m_proto in methods:
        m_idx = len(cbr_top['protos'])
        cbr_top['protos'].append(m_proto)
        k_m = add_const(cbr_top, m_name)
        cbr_tail.extend([
            ABx('LOADK',    reg_base + 1, k_m),
            ABx('CLOSURE',  reg_base + 2, m_idx),
            ABC('SETTABLE', reg_base, reg_base + 1, reg_base + 2),
        ])

    cbr_tail.append(ABC('RETURN', 0, 1, 0))
    cbr_top['code']  = cbr_base_code + cbr_tail
    cbr_top['lines'] = cbr_base_lines + [cbr_last_ln] * len(cbr_tail)
    cbr_top['stack'] = reg_base + 4
    for loc in cbr_top['locs']:
        if loc[2] >= len(cbr_base_code):
            loc[2] = len(cbr_top['code']) - 1

    return encode_ls(cbr_top, cbr_r.header, 'CityBuildRssHandler.ls', len(raw_or_patched_cbr))
