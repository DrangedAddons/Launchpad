-- What Launchpad needs on top of mock.lua: stand-in libraries, the addon list, gear sets,
-- dual spec, key bindings and a clock. Tests change the tables below to set a scene.
local dbi = { objects = {}, callbacks = {} }
function dbi:Register(name, obj, db)
    local b = NewObj("Button", "LibDBIcon10_" .. name, Minimap)
    b.db, b.dataObject = db, obj
    b._shown = not (db and db.hide)
    self.objects[name] = b
    for _, cb in ipairs(self.callbacks) do cb("LibDBIcon_IconCreated", b, name) end
end
function dbi.RegisterCallback(_, _, fn) dbi.callbacks[#dbi.callbacks + 1] = fn end
function dbi:GetMinimapButton(name) return self.objects[name] end
function dbi:IsRegistered(name) return self.objects[name] ~= nil end
function dbi:GetButtonList()
    local t = {}
    for name in pairs(self.objects) do t[#t + 1] = name end
    table.sort(t)
    return t
end
function dbi:Show(name) self.objects[name]:Show() end
function dbi:Hide(name) self.objects[name]:Hide() end

local ldb = { objects = {} }
function ldb:NewDataObject(name, t) self.objects[name] = t; return t end
function ldb:GetDataObjectByName(name) return self.objects[name] end

-- LibSummaryPanel: the settings window keeps what its builder returns, so a test can read the rows
local lsp = {}
function lsp:NewPanel(opts)
    local p = NewObj("Frame", opts.name, UIParent)
    p._shown = false
    function p:Refresh() self.entries = opts.build() end
    function p:Toggle() if self:IsShown() then self:Hide() else self:Show(); self:Refresh() end end
    function p:ResetPosition() end
    return p
end
function lsp:NewMinimapButton(name, opts)
    local obj = ldb:NewDataObject(name, { type = "launcher", icon = opts.icon, OnClick = opts.onClick,
        OnTooltipShow = opts.tooltip })
    dbi:Register(name, obj, opts.db)
    return { Toggle = function() opts.db.hide = not opts.db.hide; return not opts.db.hide end }
end

local libs = { ["LibDBIcon-1.0"] = dbi, ["LibDataBroker-1.1"] = ldb, ["LibSummaryPanel-1.0"] = lsp }
LibStub = setmetatable({ minors = {} }, { __call = function(_, name) return libs[name] end })
DBI, LDB, LIBS = dbi, ldb, libs

-- another addon's launcher; its clicks land in CLICKS
CLICKS = {}
function Launcher(name, hide)
    local obj = ldb:NewDataObject(name, { type = "launcher", icon = "Interface\\Icons\\INV_Misc_Gem_01", label = name,
        OnClick = function(_, button) CLICKS[#CLICKS + 1] = name .. ":" .. tostring(button) end })
    local sv = { hide = hide or false }
    dbi:Register(name, obj, sv)
    return sv
end

-- installed addons: folder, title, notes, loaded
ADDONS = {
    { "Bazaar", "Bazaar", "Auction house analysis", true },
    { "Launchpad", "Launchpad", "A start menu", true },
    { "Questie", "|cFF00FF00Questie|r", "Quest helper", true },
    -- addons with no minimap icon (smoke.lua gives some of them something to open)
    { "SKTools", "|cff00E5EESKTools|r", "Raid helpers", true },
    { "SKTools_Data", "SKTools Data", "", true },
    { "PlainCmd", "PlainCmd", "", true },
    { "AceThing", "Ace Thing", "", true },
    { "NothingHere", "Nothing Here", "", true },
    { "Unloaded", "Unloaded", "", false },
}
local function Find(x)
    if type(x) == "number" then return ADDONS[x] end
    for _, a in ipairs(ADDONS) do if a[1] == x then return a end end
end
C_AddOns = {
    GetNumAddOns = function() return #ADDONS end,
    GetAddOnInfo = function(i) local a = Find(i); if a then return a[1], a[2], a[3] end end,
    GetAddOnMetadata = function(name, field)
        if field == "Version" then return (VERSIONS and VERSIONS[name]) or "test" end
    end,
    IsAddOnLoaded = function(n) local a = Find(n); return a and a[4] or false end,
}

-- gear sets and dual spec
SETS, USED = {}, {}
C_EquipmentSet = {
    GetEquipmentSetIDs = function()
        local ids = {}
        for id in pairs(SETS) do ids[#ids + 1] = id end
        table.sort(ids)
        return ids
    end,
    GetEquipmentSetInfo = function(id)
        local s = SETS[id]
        if s then return s.name, 134400, id, s.worn or false, 10, 10, 0, 0, 0 end
    end,
    UseEquipmentSet = function(id) USED[#USED + 1] = SETS[id].name; return true end,
    CreateEquipmentSet = function() end, SaveEquipmentSet = function() end, DeleteEquipmentSet = function() end,
}
ACTIVE_GROUP, NUM_GROUPS = 1, 2
function GetNumSpecGroups() return NUM_GROUPS end
C_SpecializationInfo = {
    GetActiveSpecGroup = function() return ACTIVE_GROUP end,
    SetActiveSpecGroup = function() end,
    GetCombatConfigIDForSpecGroup = function() return nil end,
}
function UnitClass() return "Priest", "PRIEST" end
function UnitLevel() return 60 end
function UnitFactionGroup() return "Alliance" end
function SetPortraitTexture() end
RAID_CLASS_COLORS = { PRIEST = { r = 1, g = 1, b = 1 } }

-- key bindings: action -> key, and what each key runs
BINDINGS, SAVED_BINDINGS = {}, 0
function GetBindingKey(action)
    local keys = {}
    for key, a in pairs(BINDINGS) do if a == action then keys[#keys + 1] = key end end
    table.sort(keys)
    return unpack(keys)
end
function GetBindingAction(key) return BINDINGS[key] or "" end
function GetBindingText(key) return key end
function SetBinding(key, action)
    BINDINGS[key] = action
    return true
end
function GetCurrentBindingSet() return 1 end
function SaveBindings() SAVED_BINDINGS = SAVED_BINDINGS + 1 end
MODS = {}
function IsShiftKeyDown() return MODS.shift or false end
function IsControlKeyDown() return MODS.ctrl or false end
function IsAltKeyDown() return MODS.alt or false end

COMBAT = false
function InCombatLockdown() return COMBAT end
NOW = 100
function GetTime() return NOW end
function RegisterStateDriver() end
function SetOverrideBindingClick() end
function ClearOverrideBindings() end
function ToggleFrame(f) if f:IsShown() then f:Hide() else f:Show() end end
DEFAULT_CHAT_FRAME = { editBox = {} }
MinimapCluster = NewObj("Frame", "MinimapCluster", UIParent)

-- test helpers
FAILS = FAILS or 0
function check(ok, label, detail)
    if ok then return true end
    FAILS = FAILS + 1
    Say("FAIL  " .. label .. (detail ~= nil and ("  [" .. tostring(detail) .. "]") or ""))
    return false
end
function printed(pattern)
    for _, line in ipairs(PRINTED) do if line:find(pattern) then return true end end
    return false
end
