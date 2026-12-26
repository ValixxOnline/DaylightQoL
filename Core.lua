-- Separate width and height for Daylight's buff bars and unit-frame auras.
-- Daylight keeps one size and derives the other from a fixed aspect, so the
-- sliders here take over only while a row is on. Further tweaks are more
-- pages beside Buffs, the way a plugin's section lists its pages.

local ADDON, ns = ...

local DUI = DaylightUI
local API = DUI and DUI.API
if not API or API.major ~= 1 or (API.minor or 0) < 3 then return end

local ICON = "Interface\\AddOns\\DaylightQoL\\Media\\icon.png"
local MIN_PX, MAX_PX = 8, 96
-- Unit-frame icons are a bit wider than they are tall. Used only so turning a
-- row on starts from the shape already on screen.
local FRAME_ASPECT = 0.88

local KIND_ROW = {
    buff = "buff", selfbuff = "buff", tilebuff = "buff",
    debuff = "debuff", selfdebuff = "debuff", gdebuff = "debuff",
    gcc = "cc",
}
local GROUP_KIND = { tilebuff = true, gdebuff = true, gcc = true }
local SOLO = { player = true, target = true, focus = true, pet = true }

local FRAME_SETTING = {
    player = { buff = "playerAuras.buffSize", debuff = "playerAuras.debuffSize" },
    target = { buff = "targetAuras.buffSize", debuff = "targetAuras.debuffSize" },
    focus = { buff = "focusAuras.buffSize", debuff = "focusAuras.debuffSize" },
    pet = { buff = "petAuras.buffSize", debuff = "petAuras.debuffSize" },
    party = {
        buff = "party.auras.buffs.size",
        debuff = "party.auras.debuffs.size",
        cc = "party.auras.cc.size",
    },
    raid = {
        buff = "raid.auras.buffs.size",
        debuff = "raid.auras.debuffs.size",
        cc = "raid.auras.cc.size",
    },
}

local function frameBox(width)
    return { on = false, width = width, height = math.floor(width * FRAME_ASPECT + 0.5) }
end

local function frameDefaults(buffW, debuffW, ccW)
    local t = { buff = frameBox(buffW), debuff = frameBox(debuffW) }
    if ccW then t.cc = frameBox(ccW) end
    return t
end

local DEFAULTS = {
    bars = {
        buff = { on = false, width = 30, height = 30 },
        debuff = { on = false, width = 36, height = 36 },
    },
    frames = {
        -- The line between health and power. Daylight keeps it at 2 px and treats
        -- 0 as unset, so the frame's border slider cannot clear it.
        hidePowerBorder = false,
        -- The frame shadow continues under a power line. On, so the look from
        -- the first build stays until the toggle is switched off.
        powerShadow = true,
        player = frameDefaults(16, 26),
        target = frameDefaults(16, 26),
        focus = frameDefaults(16, 22),
        pet = frameDefaults(14, 18),
        party = frameDefaults(14, 18, 18),
        raid = frameDefaults(14, 12, 16),
    },
}

local me
local sizing
local barsHooked, aurasHooked
local auraWait

local function moduleNS(name)
    if type(DUI.GetModule) ~= "function" then return nil end
    local mod = DUI:GetModule(name)
    local box = mod and mod.ns
    if type(box) ~= "table" then return nil end
    return box
end

local function enabled(name)
    if type(API.IsModuleEnabled) ~= "function" then return true end
    return API.IsModuleEnabled(name) == true
end

local function px(n)
    n = tonumber(n)
    if not n then return nil end
    n = math.floor(n + 0.5)
    if n < MIN_PX or n > MAX_PX then return nil end
    return n
end

local function saved(path)
    return API.GetSetting(ADDON, path)
end

local function dims(path)
    if saved(path .. ".on") ~= true then return nil end
    local w, h = px(saved(path .. ".width")), px(saved(path .. ".height"))
    if not w or not h then return nil end
    return w, h
end

local function secret(v)
    return issecretvalue and issecretvalue(v)
end

local function scoped(which, orig, ...)
    local prev = sizing
    sizing = which
    local packed = { pcall(orig, ...) }
    sizing = prev
    if not packed[1] then error(packed[2], 0) end
    return unpack(packed, 2)
end

local function barWhich(bar)
    if bar and type(bar.IsDebuff) == "function" and bar:IsDebuff() then return "debuff" end
    return "buff"
end

local function liveBar(which)
    local BL = moduleNS("Buffs")
    if BL and type(BL.GetSetting) == "function" then
        local n = px(BL.GetSetting("iconSize", which == "debuff" and "debuff" or nil))
        if n then return n end
    end
    local path = which == "debuff" and "settings.debuff.iconSize" or "settings.iconSize"
    return px(API.GetSetting("Buffs", path))
end

local function stillDefault(path, def)
    return saved(path .. ".width") == def.width and saved(path .. ".height") == def.height
end

local function seedBar(which)
    local def = DEFAULTS.bars[which]
    local path = "bars." .. which
    if not stillDefault(path, def) then return end
    local live = liveBar(which)
    if not live then return end
    DUI:Set(ADDON, path .. ".width", live)
    DUI:Set(ADDON, path .. ".height", live)
end

local function seedFrame(frame, row)
    local def = DEFAULTS.frames[frame] and DEFAULTS.frames[frame][row]
    local setting = FRAME_SETTING[frame] and FRAME_SETTING[frame][row]
    if not def or not setting then return end
    local path = "frames." .. frame .. "." .. row
    if not stillDefault(path, def) then return end
    local live = px(API.GetSetting("UnitFrames", setting))
    if not live then return end
    DUI:Set(ADDON, path .. ".width", live)
    DUI:Set(ADDON, path .. ".height", math.max(MIN_PX, math.floor(live * FRAME_ASPECT + 0.5)))
end

local function repaintBars()
    if not enabled("Buffs") then return end
    local BL = moduleNS("Buffs")
    if not BL then return end
    if type(BL.PlaceAnchor) == "function" then DUI.SafeCall(BL.PlaceAnchor) end
    if type(BL.EachBar) ~= "function" then return end
    BL.EachBar(function(bar)
        if type(bar.ApplyAll) == "function" then DUI.SafeCall(bar.ApplyAll, bar) end
        if type(bar.UpdateWeapons) == "function" then DUI.SafeCall(bar.UpdateWeapons, bar) end
    end)
end

local function buttonPx(btn, method)
    if type(btn) ~= "table" or type(btn[method]) ~= "function" then return nil end
    local ok, v = pcall(btn[method], btn)
    if not ok or secret(v) or type(v) ~= "number" or v <= 0 then return nil end
    return v
end

local wrapped = {}

local function hooked(tbl, name, fn)
    if type(tbl) ~= "table" then return false end
    local seen = wrapped[tbl]
    if not seen then
        seen = {}
        wrapped[tbl] = seen
    end
    if seen[name] then return true end
    if type(tbl[name]) ~= "function" then return false end
    if type(me.Wrap(tbl, name, fn)) ~= "table" then return false end
    seen[name] = true
    return true
end

local function hookBars()
    if barsHooked then return true end
    if not me or not enabled("Buffs") then return false end
    local BL = moduleNS("Buffs")
    local W = BL and BL.Widgets
    if type(W) ~= "table" or type(BL.Bar) ~= "table" then return false end

    local function wrapBar(bar)
        if type(bar) ~= "table" or type(bar.Size) ~= "function" then return false end
        local function which() return barWhich(bar) end
        if not hooked(bar, "Size", function(orig, self)
            local w = dims("bars." .. which())
            if w then return w end
            return orig(self)
        end) then return false end
        if not hooked(bar, "Height", function(orig, self)
            local _, h = dims("bars." .. which())
            if h then return h end
            return orig(self)
        end) then return false end
        local function wrapScoped(name)
            if type(bar[name]) ~= "function" then return true end
            return hooked(bar, name, function(orig, self, ...)
                return scoped(which(), orig, self, ...)
            end)
        end
        return wrapScoped("GroupLayout") and wrapScoped("StyleButton") and wrapScoped("StylePopoutButton")
            and wrapScoped("LayoutWeapons") and wrapScoped("ShowPopout")
    end

    if not wrapBar(BL.Bar) then return false end
    if BL.DebuffBar and not wrapBar(BL.DebuffBar) then return false end

    -- PlaceAnchor asks for the debuff icon's height and nothing else's.
    if type(BL.PlaceAnchor) == "function" and not hooked(BL, "PlaceAnchor", function(orig)
        return scoped("debuff", orig)
    end) then return false end

    if not hooked(W, "Height", function(orig, size)
        if sizing then
            local _, h = dims("bars." .. sizing)
            if h then return h end
        end
        return orig(size)
    end) then return false end

    if not hooked(W, "Fit", function(orig, btn, size, borderPx)
        orig(btn, size, borderPx)
        if not sizing or type(btn) ~= "table" or type(btn.Icon) ~= "table" then return end
        local w, h = buttonPx(btn, "GetWidth"), buttonPx(btn, "GetHeight")
        if not w or not h or h <= w then return end
        -- Daylight crops the top and bottom of a wide icon. A tall one needs the sides cropped instead.
        local span = 0.84 * w / h
        pcall(btn.Icon.SetTexCoord, btn.Icon, 0.5 - span / 2, 0.5 + span / 2, 0.08, 0.92)
    end) then return false end

    barsHooked = true
    return true
end

local function unitToken(c)
    if type(c) ~= "table" or type(c.GetUnit) ~= "function" then return nil end
    local ok, unit = pcall(c.GetUnit, c)
    if not ok or secret(unit) or type(unit) ~= "string" or unit == "" then return nil end
    return unit
end

local function auraHome(c)
    local kind = type(c) == "table" and c.dluiKind
    local row = type(kind) == "string" and KIND_ROW[kind]
    if not row then return nil end
    local unit = unitToken(c)
    if GROUP_KIND[kind] then
        if type(unit) ~= "string" then return nil end
        if unit:find("^raid") then return "raid", row end
        if unit:find("^party") then return "party", row end
        return nil
    end
    if SOLO[unit] then return unit, row end
end

local function auraDims(c)
    local frame, row = auraHome(c)
    if not frame then return nil end
    return dims("frames." .. frame .. "." .. row)
end

local function hookAuras()
    if aurasHooked then return true end
    if not me or not enabled("UnitFrames") then return false end
    local UF = moduleNS("UnitFrames")
    local Auras = UF and UF.Auras
    if type(Auras) ~= "table" or type(Auras.SetOwnSize) ~= "function" then return false end

    if not hooked(Auras, "SetOwnSize", function(orig, c, width, gap)
        local w, h = auraDims(c)
        if w then width = w end
        width = tonumber(width) or 0
        if not h or width <= 0 then return orig(c, width, gap) end
        -- SetOwnSize keeps the previous box while width and gap are unchanged,
        -- so a height-only edit has to miss that check once.
        local old = Auras.ASPECT
        Auras.ASPECT = (h - 0.499) / width
        local ok, s = pcall(orig, c, width, gap)
        if ok and type(s) == "table" and s[2] ~= h then
            pcall(orig, c, width + 1, gap)
            ok, s = pcall(orig, c, width, gap)
        end
        Auras.ASPECT = old
        if not ok then error(s, 0) end
        return s
    end) then return false end

    aurasHooked = true
    return true
end

local function layoutGroup(group, cfg)
    if type(group) ~= "table" or type(cfg) ~= "table" or type(group.LayoutAuras) ~= "function" then return end
    local buttons = group.buttons
    if type(buttons) ~= "table" then return end
    for i = 1, #buttons do
        DUI.SafeCall(group.LayoutAuras, group, buttons[i], cfg)
    end
end

local function applyAuras()
    if not enabled("UnitFrames") or type(DUI.GetModule) ~= "function" then return end
    local mod = DUI:GetModule("UnitFrames")
    local UF, db = mod and mod.ns, mod and mod.db
    if type(UF) ~= "table" or type(db) ~= "table" then return end
    local A = UF.Auras
    local frames = UF.frames
    if A and UF.auras and frames and frames.target and db.targetAuras then
        DUI.SafeCall(A.Apply, UF.auras, db.targetAuras)
        DUI.SafeCall(A.Place, UF.auras, frames.target, db.target)
    end
    if type(UF.PlacePlayerAuras) == "function" then DUI.SafeCall(UF.PlacePlayerAuras, db) end
    if type(UF.PlaceFocusAuras) == "function" then DUI.SafeCall(UF.PlaceFocusAuras, db) end
    if type(UF.PlacePetAuras) == "function" then DUI.SafeCall(UF.PlacePetAuras, db) end
    if type(UF.Personal) == "table" and type(UF.Personal.PlaceAuras) == "function" then
        DUI.SafeCall(UF.Personal.PlaceAuras)
    end
    if UF.Party then layoutGroup(UF.Party.group, db.party) end
    if UF.Raid then layoutGroup(UF.Raid.group, db.raid) end
end

local function repaintAuras()
    if auraWait then return end
    auraWait = true
    C_Timer.After(0, function()
        auraWait = false
        if DUI.AfterCombat then
            DUI.AfterCombat(applyAuras, "DaylightQoL:auras")
        else
            applyAuras()
        end
    end)
end

local function hidePowerBorder()
    return saved("frames.hidePowerBorder") == true
end

local function powerShadow()
    return saved("frames.powerShadow") == true
end

local function zeroBorderPx()
    return 0
end

-- The health fill stops inside the frame's border. A borderless power line
-- is pinned to the frame's outer edge, so it sticks out by that border.
local function frameInset(f)
    local style, pixel = DUI.Style, DUI.Pixel
    if not (style and pixel and type(style.BorderPx) == "function" and type(pixel.Px) == "function") then
        return 0
    end
    local px = style.BorderPx(f)
    if type(px) ~= "number" or px <= 0 then return 0 end
    return pixel.Px(f, px) or 0
end

local function powerShell(frame, hide)
    if type(frame) ~= "table" then return end
    local shell = DUI.Style and DUI.Style.GetShell and DUI.Style.GetShell(frame)
    if type(shell) ~= "table" or type(shell.opts) ~= "table" then return end
    if hide then
        shell.opts.borderPx = zeroBorderPx
        shell.opts.noBorder = true
        return
    end
    if shell.opts.noBorder then shell.opts.noBorder = nil end
end

-- The power line is its own frame under the health bar, so the frame shadow
-- stops there and the line paints over it. A second shadow on the line would
-- stack on the one dropped down from the frame.
local function powerDrop(frame)
    local line = frame.line
    if type(line) ~= "table" or type(line.IsShown) ~= "function" then return 0 end
    local ok, shown = pcall(line.IsShown, line)
    if not ok or shown ~= true then return 0 end
    local foot = frame.foot
    if type(foot) == "number" and foot > 0 then return foot end
    return 0
end

-- 0 is unset in Daylight (it falls through to the general size), same as nil.
local function shadowReach(shell)
    local px = shell.opts and shell.opts.shadowPx
    if type(px) ~= "number" or px <= 0 then
        local general = DUI.DB and DUI.DB.General and DUI.DB.General()
        px = general and general.shadowPx
    end
    if type(px) ~= "number" or px <= 0 then return 0 end
    return px
end

-- How much further in the angled edge is at the bottom of the line than at
-- the bottom of the frame. A flipped end leans back out, so the shift reverses.
local function slantExtra(frame, drop, side)
    local ends = frame.ends
    if ends ~= side and ends ~= "both" then return 0 end
    local height = frame.GetHeight and frame:GetHeight()
    if type(height) ~= "number" or height <= 0 then return 0 end
    local cut = frame.endCut or frame.cut or 0
    if type(cut) ~= "number" or cut <= 0 then return 0 end
    local extra = cut / height * drop
    local under = frame.under
    if under == side or under == "both" then extra = -extra end
    return extra
end

local function nudgeBottom(tex, shell, drop, leftExtra, rightExtra)
    if type(tex) ~= "table" or type(tex.GetNumPoints) ~= "function" or type(tex.GetPoint) ~= "function" then return end
    local count = tex:GetNumPoints()
    if type(count) ~= "number" or count <= 0 then return end
    local points = {}
    for i = 1, count do
        local point, relative, relativePoint, x, y = tex:GetPoint(i)
        if point then points[i] = { point, relative, relativePoint, x or 0, y or 0 } end
    end
    tex:ClearAllPoints()
    for i = 1, count do
        local saved = points[i]
        if saved then
            local point, relative, relativePoint, x, y = saved[1], saved[2], saved[3], saved[4], saved[5]
            if relative == shell and type(relativePoint) == "string" and relativePoint:find("BOTTOM", 1, true) then
                y = y - drop
                if relativePoint:find("LEFT", 1, true) and not relativePoint:find("RIGHT", 1, true) then
                    x = x + leftExtra
                elseif relativePoint:find("RIGHT", 1, true) then
                    x = x - rightExtra
                end
            end
            tex:SetPoint(point, relative, relativePoint, x, y)
        end
    end
end

local function dropFrameShadow(shell, frame)
    if not powerShadow() then return end
    local drop = powerDrop(frame)
    if drop <= 0 or shadowReach(shell) <= 0 then return end
    local shadow = shell.shadow
    if type(shadow) ~= "table" then return end
    local left = slantExtra(frame, drop, "left")
    local right = slantExtra(frame, drop, "right")
    nudgeBottom(shadow.BOTTOM, shell, drop, left, right)
    nudgeBottom(shadow.LEFT, shell, drop, left, right)
    nudgeBottom(shadow.RIGHT, shell, drop, left, right)
    nudgeBottom(shadow.BOTTOMLEFT, shell, drop, left, right)
    nudgeBottom(shadow.BOTTOMRIGHT, shell, drop, left, right)
end

-- Negative is truthy, so LayoutShell treats it as a size and then hides the
-- pieces (a size of 0 would be read as "use the general shadow").
local function holdLineShadow(shell, hold)
    if type(shell.opts) ~= "table" then return end
    if hold then
        shell.opts.shadowPx = -1
        return
    end
    if shell.opts.shadowPx == -1 then shell.opts.shadowPx = nil end
end

local function hookFrames()
    if not me or not enabled("UnitFrames") then return false end
    local UF = moduleNS("UnitFrames")
    local frames = UF and UF.UF
    if type(frames) ~= "table" then return false end
    local ok = hooked(frames, "SepPx", function(orig, f, cfg)
        if hidePowerBorder() then
            if type(f) == "table" then f.sepPx = 0 end
            return 0
        end
        return orig(f, cfg)
    end)
    ok = hooked(frames, "ApplyShell", function(orig, f, cfg)
        orig(f, cfg)
        local hide = hidePowerBorder()
        if type(f) ~= "table" then return end
        powerShell(f.line, hide)
        powerShell(f.freePower, hide)
    end) and ok
    local bars = UF.PowerBar
    if type(bars) == "table" then
        ok = hooked(bars, "LayoutLine", function(orig, f, cfg, ...)
            orig(f, cfg, ...)
            if not hidePowerBorder() or type(f) ~= "table" or type(f.line) ~= "table" then return end
            local inset = frameInset(f)
            if inset <= 0 then return end
            local _, gap = bars.LineSize(f, cfg)
            f.line:ClearAllPoints()
            f.line:SetPoint("TOPLEFT", f, "BOTTOMLEFT", inset, -(gap or 0))
            f.line:SetPoint("TOPRIGHT", f, "BOTTOMRIGHT", -inset, -(gap or 0))
        end) and ok
    end
    local style = DUI.Style
    if type(style) == "table" then
        ok = hooked(style, "LayoutShell", function(orig, shell)
            local lineOwner
            if type(shell) == "table" and type(shell.GetParent) == "function" then
                local parent = shell:GetParent()
                local owner = type(parent) == "table" and parent.GetParent and parent:GetParent()
                if type(owner) == "table" and owner.line == parent and type(owner.spec) == "table" then
                    lineOwner = owner
                    local frameShell = style.GetShell and style.GetShell(owner)
                    holdLineShadow(shell, powerShadow() and type(frameShell) == "table" and shadowReach(frameShell) > 0)
                end
            end
            orig(shell)
            if lineOwner or type(shell) ~= "table" or type(shell.GetParent) ~= "function" then return end
            local parent = shell:GetParent()
            if type(parent) ~= "table" or type(parent.spec) ~= "table" or type(parent.health) ~= "table" then return end
            pcall(dropFrameShadow, shell, parent)
        end) and ok
    end
    local personal = UF.Personal
    if type(personal) == "table" then
        ok = hooked(personal, "Shape", function(orig, h, cfg, made)
            if not hidePowerBorder() then return orig(h, cfg, made) end
            local style = DUI.Style
            local was = style and style.SEPARATOR_PX
            if style then style.SEPARATOR_PX = 0 end
            local packed = { pcall(orig, h, cfg, made) }
            if style then style.SEPARATOR_PX = was end
            if not packed[1] then return orig(h, cfg, made) end
            return unpack(packed, 2)
        end) and ok
    end
    return ok
end

local function repaintFrames()
    local mod = DUI.GetModule and DUI:GetModule("UnitFrames")
    local nsUF = mod and mod.ns
    if type(nsUF) ~= "table" or type(nsUF.Refresh) ~= "function" then return end
    nsUF.Refresh(mod)
end

local function boot()
    if not me then return end
    local bars = hookBars()
    local auras = hookAuras()
    local frames = hookFrames()
    if bars then repaintBars() end
    if auras then repaintAuras() end
    if frames and (hidePowerBorder() or powerShadow()) then repaintFrames() end
end

local function offOf(path)
    return function(get)
        if type(get) == "function" then return get(path .. ".on") ~= true end
        return saved(path .. ".on") ~= true
    end
end

local function sizeRows(entry)
    local path, name = entry.path, entry.name
    return {
        {
            type = "toggle",
            key = path .. ".on",
            label = name,
            desc = entry.desc,
            onSet = function(v)
                if v == true and entry.seed then entry.seed() end
                if entry.refresh then entry.refresh() end
                if v == true and type(API.RefreshOptions) == "function" then API.RefreshOptions() end
            end,
        },
        {
            type = "slider",
            key = path .. ".width",
            label = name .. " width",
            min = MIN_PX, max = MAX_PX, step = 1, unit = "px",
            desc = "Icon width.",
            disabled = offOf(path),
            onSet = entry.refresh,
        },
        {
            type = "slider",
            key = path .. ".height",
            label = name .. " height",
            min = MIN_PX, max = MAX_PX, step = 1, unit = "px",
            desc = "Icon height.",
            disabled = offOf(path),
            onSet = entry.refresh,
        },
    }
end

local function addRows(items, entry)
    local rows = sizeRows(entry)
    for i = 1, #rows do items[#items + 1] = rows[i] end
end

local BAR_DESC = "On: width and height below replace Icon size. Off: Icon size still sets both."
local AURA_DESC = "On: width and height below replace the size slider. Off: that slider still sets both."
local PLAYER_DESC = AURA_DESC .. " The personal resource display follows this too."

local function barEntry(which, name)
    return {
        path = "bars." .. which,
        name = name,
        desc = BAR_DESC,
        seed = function() seedBar(which) end,
        refresh = repaintBars,
    }
end

local function auraEntry(frame, row, name, desc)
    return {
        path = "frames." .. frame .. "." .. row,
        name = name,
        desc = desc or AURA_DESC,
        seed = function() seedFrame(frame, row) end,
        refresh = repaintAuras,
    }
end

local function auraGroup(label, frame, withCC, player)
    local items = {}
    local desc = player and PLAYER_DESC or AURA_DESC
    addRows(items, auraEntry(frame, "buff", "Buffs", desc))
    addRows(items, auraEntry(frame, "debuff", "Debuffs", desc))
    if withCC then addRows(items, auraEntry(frame, "cc", "Crowd control", AURA_DESC)) end
    return { label = label, items = items }
end

local barItems = {}
addRows(barItems, barEntry("buff", "Buff bar"))
addRows(barItems, barEntry("debuff", "Debuff bar"))

local pluginSpec = {
    needs = { 1, 3 },
    icon = ICON,
    title = "Valixx's QoL",
    short = "QoL",
    blurb = "Separate width and height for buffs and auras.",
}

local moduleSpec = {
    plugin = ADDON,
    label = "QoL",
    defaults = DEFAULTS,
    options = { pages = {
        {
            id = "main",
            label = "Overview",
            desc = "Interface tweaks for Daylight UI. Each one has its own page.",
            groups = {
                {
                    label = "Buffs",
                    items = {
                        {
                            type = "button",
                            label = "Width and height",
                            text = "Open",
                            desc = "Buff bars and unit-frame auras, each with its own width and height.",
                            func = function() API.OpenOptions(ADDON .. ".buffs") end,
                        },
                    },
                },
                {
                    label = "Frames",
                    items = {
                        {
                            type = "button",
                            label = "Power bar",
                            text = "Open",
                            desc = "The line between health and power, and the shadow behind a power line.",
                            func = function() API.OpenOptions(ADDON .. ".frames") end,
                        },
                    },
                },
            },
        },
        {
            id = "buffs",
            label = "Buffs",
            desc = "Separate width and height. Off, Daylight's own size slider stays in charge.",
            groups = {
                {
                    label = "Buff bars",
                    desc = "The icons beside the info panel. Icon size on Daylight's Buffs page keeps working while a row here is off.",
                    items = barItems,
                },
                auraGroup("Player", "player", false, true),
                auraGroup("Target", "target"),
                auraGroup("Focus", "focus"),
                auraGroup("Pet", "pet"),
                auraGroup("Party", "party", true),
                auraGroup("Raid", "raid", true),
            },
        },
        {
            id = "frames",
            label = "Frames",
            desc = "The power bar's outline, and the frame shadow behind a power line. The frame's own border stays.",
            groups = {
                {
                    label = "Power bar",
                    items = {
                        {
                            type = "toggle",
                            key = "frames.hidePowerBorder",
                            label = "Hide power bar border",
                            desc = "Removes the line between health and power on player, target, focus, pet, party and raid. A power line under the frame, and a power bar on its own, lose their outline too. Off, Daylight draws them as usual.",
                            onSet = function()
                                if hookFrames() then repaintFrames() end
                            end,
                        },
                        {
                            type = "toggle",
                            key = "frames.powerShadow",
                            label = "Shadow behind power bar",
                            desc = "On: the frame's shadow continues behind a power line under the frame, on player, target, focus, pet, party and raid. Off, the shadow stops at the frame, the way Daylight draws it.",
                            onSet = function()
                                if hookFrames() then repaintFrames() end
                            end,
                        },
                    },
                },
            },
        },
    } },
    OnEnable = function() boot() end,
}

local plugin
if ns.Hub then
    plugin = ns.Hub.Join({
        addon = ADDON,
        dui = DUI,
        plugin = pluginSpec,
        module = moduleSpec,
        hubIcon = ICON,
    })
else
    plugin = DUI:RegisterPlugin(ADDON, pluginSpec)
    if plugin and not plugin.off then DUI:RegisterModule(ADDON, moduleSpec) end
end
if not plugin or plugin.off then return end

me = API.For(ADDON)
boot()
if me and me.On then
    me.On("Login", function()
        boot()
        C_Timer.After(0, boot)
        C_Timer.After(1, boot)
    end)
end

ns.Repaint = boot
