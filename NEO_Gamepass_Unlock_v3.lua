-- ============================================================================
-- Neo Unlock All - standalone
-- ============================================================================
-- Extracted as-is from the big Yin Yang script (Neo_Source.lua).
-- The module code below (between the "UNLOCK ALL" markers) was not changed
-- at all: same lines, same order, byte for byte. It is already self-contained
-- in the original script (it loads everything it needs — Loadout, Registry,
-- Inventory, etc. — through its own `req` helper), so it only needed a small
-- toggle button added at the bottom to turn it on/off, since the original
-- toggle button lived in the big script's own menu library (TabExtra), which
-- is not included here.
--
-- WHAT THIS DOES (from the original script's own comments):
--   * Visual-only, local-only unlock: the inventory/emote-wheel/character
--     selectors in YOUR client show everything as unlocked. Picking something
--     you do not actually own is never sent to the server — it stays local.
--   * Menu: the inventory selector shows everything as unlocked.
--   * Emote wheel: the visual emote plays only on your own client.
--   * In a match: when YOUR character spawns, its Cosmetics list is changed
--     only on your client (applies on spawn/respawn, not to an already-spawned
--     character).
--   * Character: perks, carry animations, and nametags also show as unlocked
--     in the menu. In a match, perks and the nametag change on your client
--     only when the server updates that data for your character
--     (DataRegistry.SetTerm). The carry animation stays menu-only: the game
--     client does not read that value anywhere else.
--   * Turning the toggle off restores everything.
--
-- PUBLIC API (unchanged from the original):
--   getgenv().Neo_UnlockAll = { Enable, Disable, IsEnabled, Status, SetType,
--       SetInGame, Log, FakeEmotes, FakeCosmetics, LastBuild }
--   - Enable() / Disable(): turn the whole thing on/off.
--   - IsEnabled(): true/false.
--   - Status(): prints a status report to the console.
--   - SetType(name, state): enable/disable one category (menu items only
--     pretend to be unlocked for categories you enable).
--   - SetInGame(name, state): for "Perk" or "Nametag" only — controls whether
--     those also get faked once you are actually in a match.
--
-- NOT VERIFIED: this file has not been run in-game by me (the assistant).
-- It is a straight extraction; only the toggle UI at the bottom is new code.
-- ============================================================================

-- ============================================================================
-- UNLOCK ALL  (emotes + cosmeticos + personajes + auras)  -- SOLO VISUAL / LOCAL
-- Fusion de YY_EmoteUnlockVisual_TEST + YY_CosmeticUnlockVisual_TEST_v2.
-- No hace nada hasta que se activa el toggle "Unlock All" (pestana Extra).
--   * Menu: el selector del inventario muestra todo como desbloqueado; al elegir
--     algo que no tienes NO se manda nada al servidor (queda solo en local).
--   * Rueda de emotes: el emote visual se ve y se reproduce solo en tu cliente.
--   * Partida: al armarse TU personaje se cambia la lista Cosmetics solo en tu
--     cliente (se aplica al aparecer/reaparecer, no a uno ya armado).
--   * Personaje: ventajas (Perk), animaciones de arrastre (CarryAnimation) y
--     etiquetas de nombre (Nametag) tambien aparecen desbloqueadas en el menu.
--     En partida, ventajas y etiqueta se cambian solo en tu cliente cuando el
--     servidor actualiza esos datos de tu personaje (DataRegistry.SetTerm).
--     La animacion de arrastre queda SOLO en el menu: el cliente no lee ese dato.
--   * Apagar el toggle restaura todo.
-- API: getgenv().Neo_UnlockAll = { Enable, Disable, IsEnabled, Status, SetType,
--      Log, FakeEmotes, FakeCosmetics, LastBuild }
-- ============================================================================
-- NEO GAMEPASS UNLOCK  (Evade, Dec 2026 update)  -- visual / local only
-- Unlocks ONLY the Game Pass content on your client (not the whole game):
--   * Free Emote Slot        - emote slots 7-12 (MoreEmotes gamepass)
--   * Infinite Emote Slot    - (maybe) extra wheel pages with every gamepass emote
--   * Free Gamepass Emote    - (maybe) EmotePack emotes
--   * Free Gamepass Cosmetic - (maybe) cosmetics / carry / auras / etc. of every gamepass package
-- Gamepass emotes are played as a LOCAL animation only (no server state change), so they no longer glitch
-- while walking: they only start when you stand still and stop as soon as you move or jump.
-- API: getgenv().Neo_UnlockAll = { Enable, Disable, IsEnabled, SetFeature(name,state), GetFeatures, Status, Log }
-- ============================================================================
do
local GENV = (type(getgenv) == "function" and getgenv()) or _G
if GENV.Neo_UnlockAll and GENV.Neo_UnlockAll.Disable then
    pcall(GENV.Neo_UnlockAll.Disable)
end

GENV.Neo_UnlockAll = (function()
    local M = {}

    local Players = game:GetService("Players")
    local RS = game:GetService("ReplicatedStorage")
    local StarterGui = game:GetService("StarterGui")
    local LP = Players.LocalPlayer

    ------------------------------------------------------------------ log
    local PREFIX = "[Neo-UnlockAll]"
    local LOG = {}
    local function log(...)
        local parts = {}
        for i = 1, select("#", ...) do
            parts[i] = tostring((select(i, ...)))
        end
        local line = PREFIX .. " " .. table.concat(parts, " ")
        LOG[#LOG + 1] = line
        if #LOG > 200 then
            table.remove(LOG, 1)
        end
        print(line)
    end

    ------------------------------------------------------------------ carga de modulos
    local function path(root, ...)
        local cur = root
        for _, name in ipairs({ ... }) do
            if not cur then
                return nil
            end
            cur = cur:WaitForChild(name, 10)
        end
        return cur
    end

    local function req(label, ...)
        local names = { ... }
        local ok, res = pcall(function()
            local inst = path(RS, table.unpack(names))
            if not inst then
                error("no se encontro la ruta")
            end
            return require(inst)
        end)
        if not ok then
            log("FALLO cargando", label, "->", tostring(res))
            return nil
        end
        return res
    end

    -- The game moved its client data modules between updates. Try every known location (no 10s waits),
    -- accept the first one that really exposes the functions we patch, and log what was found.
    local function findPath(...)
        local cur = RS
        for _, name in ipairs({ ... }) do
            cur = cur and cur:FindFirstChild(name)
            if not cur then return nil end
        end
        return cur
    end
    local function reqAny(label, alternatives, mustHave)
        local firstLoaded
        for _, names in ipairs(alternatives) do
            local inst = findPath(table.unpack(names))
            if inst and inst:IsA("ModuleScript") then
                local ok, mod = pcall(require, inst)
                if ok and type(mod) == "table" then
                    firstLoaded = firstLoaded or mod
                    local good = false
                    for _, member in ipairs(mustHave) do
                        if mod[member] ~= nil then good = true end
                    end
                    log(label, "->", table.concat(names, "."), good and "(OK)" or "(loaded, expected functions missing)")
                    if good then return mod end
                end
            end
        end
        if firstLoaded then return firstLoaded end
        log("FALLO cargando", label, "-> ninguna ruta conocida existe")
        return nil
    end
    -- if the update renamed a function, take the closest one by name (logged, so it can be checked)
    local function alias(mod, name, patterns)
        if type(mod) ~= "table" then return nil end
        if type(mod[name]) == "function" then return mod[name] end
        for k, v in pairs(mod) do
            if type(v) == "function" then
                local lk = string.lower(tostring(k))
                for _, p in ipairs(patterns) do
                    if string.find(lk, p, 1, true) then
                        log("alias:", name, "->", tostring(k))
                        return v
                    end
                end
            end
        end
        log("alias: no replacement found for", name)
        return nil
    end
    local function probe(label, mod, names)
        if type(mod) ~= "table" then return end
        local missing, have = {}, {}
        for _, n in ipairs(names) do
            if mod[n] == nil then missing[#missing + 1] = n end
        end
        for k, v in pairs(mod) do
            if type(v) == "function" and #have < 60 then have[#have + 1] = tostring(k) end
        end
        table.sort(have)
        log("[probe]", label, "missing:", #missing == 0 and "none" or table.concat(missing, ", "))
        log("[probe]", label, "functions:", table.concat(have, ", "))
    end

    ------------------------------------------------------------------ estado
    local active = false -- parches aplicados
    local gen = 0 -- invalida un Enable en curso cuando se llama Disable/Enable de nuevo
    local patches = {}
    local patchResults = {}

    local fakeE = {} -- emotes:    [indiceSlot 1..12] = idEmoteVisual
    local fakeC = {} -- cosmeticos: [nombreSlot]      = idItemVisual (p.ej. "CosmeticSlot_1")
    local pending = nil -- ultimo slot pulsado en la rueda { slot, t }
    local popupInst = nil -- instancia del popup de la rueda
    local warnedOverlay = false
    local lastBuild = {} -- diagnostico del ultimo armado de TU personaje

    local emoteOn, cosOn = false, false

    -- update-list features
    local FEAT = { FreeEmoteSlot = true, InfiniteEmoteSlot = false, FreeGamepassEmote = true, FreeGamepassCosmetic = true }
    local pkgOwned = {} -- [itemId] = true for items that belong to a gamepass package opened by the features above
    local PkgCfg, PkgItems -- Config.Monetization.Packages / PackageItems
    local CharacterService, CharTask
    local lastRealEmotes, localRegistry = nil, nil -- real "Emotes" term from the server + the local DataRegistry
    local localEmoteFake, hookInstalled, hasRealMoreEmotes = false, false, false
    local moveConn = nil
    local buildWheelList, installEmoteHook -- defined below

    local function isGamepassPkg(name)
        local p = type(PkgCfg) == "table" and PkgCfg[name] or nil
        if type(p) ~= "table" or type(p.OwnedBy) ~= "table" then return false end
        for _, o in pairs(p.OwnedBy) do
            if type(o) == "table" and string.find(tostring(o.InfoType), "GamePass", 1, true) then return true end
        end
        return false
    end
    local function pkgOpen(name)
        if type(name) ~= "string" or not isGamepassPkg(name) then return false end
        if name == "MoreEmotes" then return FEAT.FreeEmoteSlot end
        if name == "EmotePack" then return FEAT.FreeGamepassEmote end
        return FEAT.FreeGamepassCosmetic
    end
    local function computePkgOwned()
        table.clear(pkgOwned)
        if type(PkgCfg) ~= "table" or type(PkgItems) ~= "table" or type(PkgItems.GetItemIds) ~= "function" then return end
        for name in pairs(PkgCfg) do
            if pkgOpen(name) then
                local okI, ids = pcall(PkgItems.GetItemIds, name)
                if okI and type(ids) == "table" then
                    for _, id in pairs(ids) do
                        if type(id) == "number" then pkgOwned[id] = true end
                    end
                end
            end
        end
    end

    -- Modulos del juego (se cargan en Enable)
    local Registry, Inventory, Loadout, PopupService, EmotePopup, EmoteClass, ItemSvc, RigClass, DataRegClass

    -- Originales para uso interno (nunca pasan por los parches)
    local origGetOwned, origOwns, origIsEquipped, origGetFromSlot, origSlotTypeForSlot, origSetEquipped

    -- Listas
    local ALL, ALLSET = {}, {} -- emotes
    -- Valores de EquipInfo.SlotType (Loadout.Config): CosmeticSlot_1/2, CharacterSlot, UnusualSlot,
    -- PerkSlot_1/2, CarryAnimationSlot, NametagSlot
    local TYPE_NAMES = { "Cosmetic", "Character", "Unusual", "Perk", "CarryAnimation", "Nametag" }
    local ENABLED, KNOWN = {}, {}
    for _, n in ipairs(TYPE_NAMES) do
        ENABLED[n] = true
        KNOWN[n] = true
    end
    -- En partida solo se cambian estos (el resto son visuales del menu / BuildRig)
    local INGAME = { Perk = true, Nametag = true }
    local function emptyByType()
        local t = {}
        for _, n in ipairs(TYPE_NAMES) do
            t[n] = {}
        end
        return t
    end
    local BYTYPE = emptyByType()
    local TYPE_OF = {} -- [id] = tipo

    M.Log = LOG
    M.FakeEmotes = fakeE
    M.FakeCosmetics = fakeC
    M.LastBuild = lastBuild

    ------------------------------------------------------------------ parches
    -- useInventory y useLoadout vienen con table.freeze: hay que poder escribirles
    local function writable(t)
        local function probe()
            return pcall(function()
                t.__neo_probe = nil
            end)
        end
        if probe() then
            return true
        end
        if type(setreadonly) == "function" then
            pcall(setreadonly, t, false)
        end
        if probe() then
            return true
        end
        if type(make_writeable) == "function" then
            pcall(make_writeable, t)
        end
        return probe()
    end

    local function patch(label, tbl, key, build)
        local orig = tbl[key]
        if type(orig) ~= "function" then
            log("PARCHE NO APLICADO (no existe la funcion):", label)
            patchResults[#patchResults + 1] = { label = label, ok = false }
            return false
        end
        if not writable(tbl) then
            log("PARCHE NO APLICADO (tabla de solo lectura, falta setreadonly):", label)
            patchResults[#patchResults + 1] = { label = label, ok = false }
            return false
        end
        -- safety net: a patch can NEVER throw into the game. If building it fails, it is skipped; if it errors while
        -- the game is running, the call falls back to the game's own original function (and is logged once).
        local okB, built = pcall(build, orig)
        if not okB or type(built) ~= "function" then
            log("PARCHE FALLO al crearse (se omite):", label, tostring(built))
            patchResults[#patchResults + 1] = { label = label, ok = false }
            return false
        end
        local inner, reported = built, false
        local function guarded(...)
            local res = table.pack(pcall(inner, ...))
            if res[1] then
                return table.unpack(res, 2, res.n)
            end
            if not reported then
                reported = true
                log("PARCHE FALLO en juego (usa la funcion original):", label, tostring(res[2]))
            end
            return orig(...)
        end
        patches[#patches + 1] = { tbl = tbl, key = key, orig = orig }
        tbl[key] = guarded
        patchResults[#patchResults + 1] = { label = label, ok = true }
        return true
    end

    ------------------------------------------------------------------ auxiliares: emotes
    local function slotIndex(slot)
        return tonumber(string.match(tostring(slot), "^EmoteSlot_(%d+)$"))
    end

    local function realSlotId(idx)
        local ok, id = pcall(origGetFromSlot, "EmoteSlot_" .. idx)
        if ok and type(id) == "number" then
            return id
        end
        return 0
    end

    local function owns(id)
        local ok, res = pcall(origOwns, id)
        return ok and res == true
    end

    local function pickBase()
        local ok, owned = pcall(origGetOwned, "Emote")
        if not ok or type(owned) ~= "table" then
            return nil
        end
        local list = table.clone(owned)
        table.sort(list)
        for _, id in ipairs(list) do
            if not origIsEquipped(id) then
                return id
            end
        end
        return nil
    end

    -- rueda de emotes
    local function getPopup()
        if popupInst and popupInst.Frame then
            return popupInst
        end
        if PopupService and type(PopupService.GetPopup) == "function" then
            local ok, p = pcall(PopupService.GetPopup, PopupService, "Emote")
            if ok and p then
                popupInst = p
                return p
            end
        end
        return nil
    end

    local function wheelSlotFrame(popup, idx)
        local wheel = popup.Frame:FindFirstChild(idx <= 6 and "Wheel" or "Wheel2")
        return wheel and wheel:FindFirstChild("Emote" .. ((idx - 1) % 6 + 1))
    end

    local function applyOverlay(popup)
        if not popup or not popup.Frame or type(popup.Emotes) ~= "table" then
            return
        end
        for idx, fid in pairs(fakeE) do
            if popup.Emotes[idx] then
                local ok, err = pcall(function()
                    local sf = wheelSlotFrame(popup, idx)
                    local item = ItemSvc:GetItemFromID(fid)
                    ItemSvc:ClearViewport(sf.ViewportFrame)
                    ItemSvc:CreateViewport(item, sf.ViewportFrame)
                    sf.TextLabel.Text = ItemSvc:GetName(item)
                end)
                if not ok and not warnedOverlay then
                    warnedOverlay = true
                    log("Aviso: no se pudo dibujar el visual en la rueda ->", tostring(err))
                end
            end
        end
    end

    -- NEW GAME: the wheel is fed by the "Emotes" registry term (list of {slotIndex, itemId}). We re-push the last real
    -- list through the patched DataRegistry.SetTerm, which substitutes the visual emotes (see buildWheelList).
    local function refreshWheel()
        if localRegistry and lastRealEmotes ~= nil then
            pcall(function() localRegistry:SetTerm("Emotes", lastRealEmotes) end)
        end
    end

    -- reproduccion local
    local function isLocalEmote(self)
        local char = self.Character
        local lc = LP.Character
        if not char or not lc then
            return false
        end
        if char == lc then
            return true
        end
        local a, b = char:GetAttribute("Tag"), lc:GetAttribute("Tag")
        return a ~= nil and a == b
    end

    -- Devuelve el id visual que corresponde al emote real que acaba de activarse
    local function resolveFake(self)
        local mod = self.EmoteModule
        local modId = mod and mod:GetAttribute("ID")
        if not modId then
            return nil
        end
        if pending and tick() - pending.t < 5 then
            local fid = fakeE[pending.slot]
            if fid and realSlotId(pending.slot) == modId then
                pending = nil
                return fid
            end
        end
        for idx = 1, 12 do
            local fid = fakeE[idx]
            if fid and realSlotId(idx) == modId then
                return fid
            end
        end
        return nil
    end

    local function swapTo(fid)
        if type(firesignal) ~= "function" then
            log("Tu ejecutor no tiene firesignal: no se puede cambiar el emote local")
            return
        end
        local char = LP.Character
        local tag = char and char:GetAttribute("Tag")
        if not tag then
            log("No se encontro el Tag del personaje; no se cambia el emote")
            return
        end
        local ok, err = pcall(function()
            local tagBuf = buffer.create(2)
            buffer.writeu16(tagBuf, 0, tag)
            firesignal(getgenv().NeoEventsProxy.UpdateCharacterDataRegistry.OnClientEvent, {
                buffer.fromstring("\24\1"),
                fid,
                tagBuf,
            })
        end)
        if not ok then
            log("Fallo el cambio local de emote ->", tostring(err))
        end
    end

    ------------------------------------------------------------------ auxiliares: cosmeticos
    -- slot type of an ITEM id. In the current game version Inventory.GetSlotType(x) expects a slot key
    -- ("CosmeticSlot_1"), so the item type is read from the item config: EquipInfo.SlotType.
    local function itemSlotType(id)
        local okI, st = pcall(function()
            return Inventory.GetItemSlotType and Inventory.GetItemSlotType(id)
        end)
        if okI and type(st) == "string" then return st end
        local okC, cfg = pcall(Registry.GetConfig, id)
        if okC and type(cfg) == "table" and type(cfg.EquipInfo) == "table" and type(cfg.EquipInfo.SlotType) == "string" then
            return cfg.EquipInfo.SlotType
        end
        local okO, st2 = pcall(Inventory.GetSlotType, id) -- very old game versions
        if okO and type(st2) == "string" then return st2 end
        return nil
    end

    local function slotType(slot)
        if type(slot) ~= "string" or type(origSlotTypeForSlot) ~= "function" then
            return nil
        end
        local ok, st = pcall(origSlotTypeForSlot, slot)
        if ok and KNOWN[st] then
            return st
        end
        return nil
    end

    ------------------------------------------------------------------ recoleccion de listas
    local function collectEmoteIds()
        local raw, seen = {}, {}
        local items = RS:FindFirstChild("Items")
        local walked = 0
        local function walk(parent)
            for _, child in ipairs(parent:GetChildren()) do
                walked = walked + 1
                if walked % 500 == 0 then if getgenv().NeoLazyWait then getgenv().NeoLazyWait(0.03) else task.wait(0.1) end end
                if child:IsA("Folder") then
                    if child.Name == "Emotes" then
                        for _, e in ipairs(child:GetChildren()) do
                            if e:IsA("ModuleScript") then
                                local id = e:GetAttribute("ID")
                                if type(id) == "number" and not seen[id] then
                                    seen[id] = true
                                    raw[#raw + 1] = id
                                end
                            end
                        end
                    else
                        walk(child)
                    end
                end
            end
        end
        if items then
            walk(items)
        end

        -- Solo ids que el juego reconoce como slot "Emote" y que existen en el Registry
        local filtered = {}
        for fi, id in ipairs(raw) do
            if fi % 500 == 0 then if getgenv().NeoLazyWait then getgenv().NeoLazyWait(0.03) else task.wait(0.1) end end
            local st = itemSlotType(id)
            local okReg, entry = pcall(Registry.GetById, id)
            if st == "Emote" and okReg and entry and entry.Module then
                filtered[#filtered + 1] = id
            end
        end
        if #filtered == 0 and #raw > 0 then
            log("Aviso: el filtro por slot 'Emote' dejo 0; se usa la lista sin filtrar (", #raw, ")")
            filtered = raw
        end
        table.sort(filtered)
        return filtered, #raw
    end

    -- Devuelve (porTipo, tipoDe, totalRegistry) o nil si Registry.GetAll falla
    local function collectCosmetics()
        local okAll, all = pcall(Registry.GetAll)
        if not okAll or type(all) ~= "table" then
            return nil
        end
        local bytype = emptyByType()
        local typeOf = {}
        local n = 0
        for id in pairs(all) do
            n = n + 1
            if n % 500 == 0 then
                if getgenv().NeoLazyWait then getgenv().NeoLazyWait(0.03) else task.wait(0.1) end
            end
            if type(id) == "number" then
                local st = itemSlotType(id)
                local ok = st ~= nil
                if ok and type(st) == "string" and st ~= "Emote" and st ~= "Consumable" and st ~= "None" and not KNOWN[st] then
                    -- a slot type this module did not know about (tool skins, boomboxes, boosters...): adopt it
                    KNOWN[st] = true
                    ENABLED[st] = true
                    TYPE_NAMES[#TYPE_NAMES + 1] = st
                    log("Tipo nuevo descubierto:", st)
                end
                if ok and KNOWN[st] then
                    local list = bytype[st]
                    if not list then
                        list = {}
                        bytype[st] = list
                    end
                    list[#list + 1] = id
                    typeOf[id] = st
                end
            end
        end
        for _, list in pairs(bytype) do
            table.sort(list)
        end
        return bytype, typeOf, n
    end

    ------------------------------------------------------------------ en partida: ventajas y etiqueta
    -- Perks: del listado que manda el servidor se quita la ventaja real de ese slot y se agrega la visual
    local function substitutePerks(value)
        if type(value) ~= "table" or not (INGAME.Perk and ENABLED.Perk) then
            return value
        end
        local removed, any = {}, false
        for slot in pairs(fakeC) do
            if slotType(slot) == "Perk" then
                any = true
                local okR, rid = pcall(origGetFromSlot, slot)
                if okR and type(rid) == "number" and rid ~= 0 then
                    removed[rid] = true
                end
            end
        end
        if not any then
            return value
        end
        local out, seen = {}, {}
        for _, id in ipairs(value) do
            if not removed[id] then
                out[#out + 1] = id
                seen[id] = true
            end
        end
        for slot, fid in pairs(fakeC) do
            if slotType(slot) == "Perk" and not seen[fid] then
                out[#out + 1] = fid
                seen[fid] = true
            end
        end
        return out
    end

    local function substituteNametag(value)
        local fid = fakeC["NametagSlot"]
        if type(fid) == "number" and INGAME.Nametag and ENABLED.Nametag then
            return fid
        end
        return value
    end

    ------------------------------------------------------------------ SMART UNLOCK (tools / skins / shop)
    -- Wide scan: every function of the client data modules that answers an OWNERSHIP question
    -- (Owns*, Has*Skin, IsUnlocked, CanEquip...) is forced to "yes", and every LOCK question
    -- (IsLocked, RequiresPurchase...) is forced to "no". Local/visual only, restored by Disable().
    -- Each patched function is listed in Diagnose() so problems can be traced to a single name.
    local SMART = false -- gamepass-only build: no wide ownership patches
    local smartApplied = {}
    local SMART_POS = { "^Owns", "^IsOwned", "^HasOwned", "^HasItem", "^HasSkin", "^HasVariant", "^HasTool",
        "^HasCosmetic", "^HasAccess", "^IsUnlocked", "^CanEquip", "^CanUse", "^CanAccess", "^IsAvailable",
        "^IsEntitled", "^IsPurchased", "^HasPurchased", "^CanSelect" }
    local SMART_NEG = { "^IsLocked", "^IsRestricted", "^IsPremiumOnly", "^RequiresPurchase", "^NeedsPurchase",
        "^IsSoldOut", "^IsOutOfStock", "^IsExpired", "^IsHidden" }
    -- core flows rely on these exact functions, never touch them
    local SMART_SKIP = { Owns = true, IsEquipped = true, GetSlotType = true }

    local function smartMatch(name, list)
        for _, p in ipairs(list) do
            if string.find(name, p) then return true end
        end
        return false
    end
    local function alreadyPatched(tbl, key)
        for _, p in ipairs(patches) do
            if p.tbl == tbl and p.key == key then return true end
        end
        return false
    end
    local function smartPatches()
        table.clear(smartApplied)
        if not SMART then return end
        local targets = { { "Inventory", Inventory }, { "Loadout", Loadout } }
        local function add(label, ...)
            local inst = findPath(...)
            if inst and inst:IsA("ModuleScript") then
                local ok, m = pcall(require, inst)
                if ok and type(m) == "table" then targets[#targets + 1] = { label, m } end
            end
        end
        local base = { "Client", "Services", "UserData" }
        local function sub(...) local t = { table.unpack(base) } for _, n in ipairs({ ... }) do t[#t + 1] = n end return t end
        add("Inventory.Store", table.unpack(sub("Inventory", "Store")))
        add("Inventory.ItemModifiers", table.unpack(sub("Inventory", "ItemModifiers")))
        add("Inventory.ItemProgression", table.unpack(sub("Inventory", "ItemProgression")))
        add("Shops", table.unpack(sub("Shops")))
        for _, n in ipairs({ "Shop", "Storefront", "Stock", "Ownership" }) do
            add("Shops." .. n, table.unpack(sub("Shops", n)))
        end
        local count = 0
        for _, t in ipairs(targets) do
            local label, mod = t[1], t[2]
            local keys = {}
            for k, v in pairs(mod) do
                if type(k) == "string" and type(v) == "function" then keys[#keys + 1] = k end
            end
            table.sort(keys)
            for ki, k in ipairs(keys) do
                if ki % 500 == 0 then if getgenv().NeoLazyWait then getgenv().NeoLazyWait(0.03) else task.wait(0.1) end end
                if not SMART_SKIP[k] and not alreadyPatched(mod, k) then
                    local forced = nil
                    if smartMatch(k, SMART_POS) then forced = true elseif smartMatch(k, SMART_NEG) then forced = false end
                    if forced ~= nil then
                        local ok = patch("smart:" .. label .. "." .. k, mod, k, function()
                            return function() return forced end
                        end)
                        if ok then
                            count = count + 1
                            smartApplied[#smartApplied + 1] = label .. "." .. k .. " -> " .. tostring(forced)
                        end
                    end
                end
            end
        end
        log("smart patches applied:", count)
    end


    ------------------------------------------------------------------ NEW emote wheel helpers
    local function realEmoteSet()
        local set = {}
        if type(lastRealEmotes) == "table" then
            for _, e in pairs(lastRealEmotes) do
                if type(e) == "table" then
                    local id = tonumber(e[2])
                    if id then set[id] = true end
                end
            end
        end
        return set
    end

    -- real list from the server -> list shown in the wheel (visual emotes swapped in, optional extra pages)
    function buildWheelList(real)
        local map = {}
        if type(real) == "table" then
            for _, e in pairs(real) do
                if type(e) == "table" then
                    local s, i = tonumber(e[1]), tonumber(e[2])
                    if s and i then map[s] = i end
                end
            end
        end
        for idx, fid in pairs(fakeE) do map[idx] = fid end
        if FEAT.InfiniteEmoteSlot then
            local seen, maxS = {}, 12
            for s, id in pairs(map) do
                seen[id] = true
                if s > maxS then maxS = s end
            end
            local nextS = math.ceil(maxS / 6) * 6
            for _, id in ipairs(ALL) do
                if not seen[id] then
                    nextS = nextS + 1
                    map[nextS] = id
                end
            end
        end
        local out = {}
        for s, i in pairs(map) do out[#out + 1] = { s, i } end
        table.sort(out, function(a, b) return a[1] < b[1] end)
        return out
    end

    local animTrack, animSound = nil, nil
    local EmoteService -- Services.Items.EmoteService (the game's own emote player)
    local activeEmote = nil
    local DEBUG = (type(getgenv) == "function" and getgenv().Neo_Gamepass_Debug ~= false) or false
    local function notifyUser(text)
        pcall(function() StarterGui:SetCore("SendNotification", { Title = "Gamepass Emote", Text = tostring(text), Duration = 3 }) end)
    end
    local function dbg(...)
        log("[dbg]", ...)
        if DEBUG then
            local t = {}
            for i = 1, select("#", ...) do t[i] = tostring((select(i, ...))) end
            notifyUser(table.concat(t, " "))
        end
    end
    local function stopLocalEmote()
        if moveConn then moveConn:Disconnect() moveConn = nil end
        if activeEmote then pcall(function() activeEmote:Deactivate() end) activeEmote = nil end
        if animTrack then pcall(function() animTrack:Stop(0.2) animTrack:Destroy() end) animTrack = nil end
        if animSound then pcall(function() animSound:Destroy() end) animSound = nil end
        localEmoteFake = false
        pcall(function()
            local gc = CharacterService and CharacterService:GetLocalCharacter()
            local rig = gc and gc.Rig and gc.Rig:GetRigModel()
            local em = rig and rig:FindFirstChild("EmoteModel")
            if em then em:Destroy() end
            local sp = rig and rig.PrimaryPart and rig.PrimaryPart:FindFirstChild("SoundPos")
            local snd = sp and sp:FindFirstChild("EmoteSound")
            if snd then snd:Destroy() end
        end)
    end

    -- The game does NOT animate your normal character: it animates a separate visual rig (character.Rig model).
    -- So we use the game's own Emote class through EmoteService:SetEmote, exactly like Animations.lua does.
    -- Local only: no registry term, no state change, nothing is sent to the server => no desync / no glitch.
    local function getRigModel(gc)
        local rig = gc and gc.Rig
        if not rig then return nil end
        local ok, m = pcall(function() return rig:GetRigModel() end)
        if ok and m then return m end
        local okM, m2 = pcall(function() return rig.Model end)
        return okM and m2 or nil
    end

    -- Evade uses its own movement system (Humanoid.MoveDirection is not reliable), so "moving" = any of:
    -- real speed, the game's own Speed value, or movement keys held.
    local function isMoving(char)
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        local hrp = char and char:FindFirstChild("HumanoidRootPart")
        if hum and hum.MoveDirection.Magnitude > 0.1 then return true end
        if hrp then
            local v = hrp.AssemblyLinearVelocity
            if Vector3.new(v.X, 0, v.Z).Magnitude > 2.5 then return true end
        end
        local gc = CharacterService and CharacterService:GetLocalCharacter()
        local sp = gc and gc.DataRegistry and gc.DataRegistry:Get("Speed")
        if type(sp) == "number" and sp > 0.5 then return true end
        local okK, down = pcall(function()
            local UIS = game:GetService("UserInputService")
            if UIS:GetFocusedTextBox() then return false end
            for _, k in ipairs({ "W", "A", "S", "D", "Up", "Down", "Left", "Right", "Space" }) do
                if UIS:IsKeyDown(Enum.KeyCode[k]) then return true end
            end
            return false
        end)
        return okK and down == true
    end

    local function playLocalEmote(id)
        local char = LP.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        local hrp = char and char:FindFirstChild("HumanoidRootPart")
        if not (char and hrp) then dbg("no character") return false end
        if isMoving(char) then
            notifyUser("Stand still to play this emote")
            return true
        end
        local okE, entry = pcall(Registry.GetById, id)
        local m = okE and entry and entry.Module
        if not m then dbg("emote", id, "has no module") return false end
        local gc = CharacterService and CharacterService:GetLocalCharacter()
        local rigModel = getRigModel(gc)
        stopLocalEmote()
        local started = false
        if EmoteService and rigModel then
            local okS, em = pcall(function() return EmoteService:SetEmote(char, m, false, gc, nil, rigModel) end)
            if okS and em then
                activeEmote = em
                started = true
            else
                dbg("SetEmote failed:", tostring(em))
            end
        end
        if not started then
            -- fallback: raw animation on the visual rig (or the character if there is no rig)
            local target = rigModel or char
            local h = target:FindFirstChildOfClass("Humanoid") or target:FindFirstChildOfClass("AnimationController")
            if not h then dbg("no Humanoid/AnimationController to animate") return false end
            local isR6 = h:IsA("Humanoid") and h.RigType == Enum.HumanoidRigType.R6
            local anim = (isR6 and m:FindFirstChild("AnimationR6")) or m:FindFirstChild("Animation") or m:FindFirstChild("AnimationClassic") or m:FindFirstChild("AnimationR6")
            if not anim then dbg("emote", id, "has no Animation") return false end
            local animator = h:FindFirstChildOfClass("Animator")
            if not animator then
                animator = Instance.new("Animator")
                animator.Parent = h
            end
            local track = animator:LoadAnimation(anim)
            track.Priority = Enum.AnimationPriority.Action4
            track.Looped = true
            track:Play(0.15)
            animTrack = track
            started = true
        end
        localEmoteFake = true
        local t0 = os.clock()
        moveConn = game:GetService("RunService").Heartbeat:Connect(function()
            if not localEmoteFake then return end
            local h2 = LP.Character and LP.Character:FindFirstChildOfClass("Humanoid")
            if LP.Character ~= char or (h2 and h2.Health <= 0) or (os.clock() - t0 > 0.3 and (isMoving(char) or (h2 and h2.Jump))) then
                stopLocalEmote()
            end
        end)
        return true
    end

    ------------------------------------------------------------------ backup emote menu (does not depend on the wheel)
    local menuGui = nil
    local function destroyMenu()
        if menuGui then pcall(function() menuGui:Destroy() end) menuGui = nil end
    end
    local function emoteName(id)
        local okC, cfg = pcall(Registry.GetConfig, id)
        local n = okC and type(cfg) == "table" and type(cfg.AppearanceInfo) == "table" and cfg.AppearanceInfo.Name
        return type(n) == "string" and n or ("Emote " .. tostring(id))
    end
    local function buildMenu()
        destroyMenu()
        local sg = Instance.new("ScreenGui")
        sg.Name = "NeoGamepassEmotes"
        sg.ResetOnSpawn = false
        sg.DisplayOrder = 50
        local okP = pcall(function()
            if type(gethui) == "function" then sg.Parent = gethui() else sg.Parent = LP:WaitForChild("PlayerGui") end
        end)
        if not okP or sg.Parent == nil then pcall(function() sg.Parent = LP:WaitForChild("PlayerGui") end) end
        menuGui = sg
        local toggle = Instance.new("TextButton")
        toggle.Size = UDim2.new(0, 120, 0, 30)
        toggle.Position = UDim2.new(0, 8, 0.35, 0)
        toggle.BackgroundColor3 = Color3.fromRGB(20, 20, 24)
        toggle.TextColor3 = Color3.new(1, 1, 1)
        toggle.TextSize = 13
        toggle.Text = "Gamepass Emotes"
        toggle.Parent = sg
        local frame = Instance.new("Frame")
        frame.Size = UDim2.new(0, 200, 0, 290)
        frame.Position = UDim2.new(0, 8, 0.35, 36)
        frame.BackgroundColor3 = Color3.fromRGB(14, 14, 18)
        frame.Visible = false
        frame.Parent = sg
        local stop = Instance.new("TextButton")
        stop.Size = UDim2.new(1, -8, 0, 28)
        stop.Position = UDim2.new(0, 4, 0, 4)
        stop.BackgroundColor3 = Color3.fromRGB(120, 30, 30)
        stop.TextColor3 = Color3.new(1, 1, 1)
        stop.Text = "Stop emote"
        stop.Parent = frame
        stop.MouseButton1Click:Connect(function() stopLocalEmote() end)
        local scroll = Instance.new("ScrollingFrame")
        scroll.Size = UDim2.new(1, -8, 1, -40)
        scroll.Position = UDim2.new(0, 4, 0, 36)
        scroll.BackgroundTransparency = 1
        scroll.ScrollBarThickness = 4
        scroll.CanvasSize = UDim2.new(0, 0, 0, 0)
        scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
        scroll.Parent = frame
        local layout = Instance.new("UIListLayout")
        layout.Padding = UDim.new(0, 3)
        layout.Parent = scroll
        local names = {}
        for _, id in ipairs(ALL) do names[#names + 1] = { id, emoteName(id) } end
        table.sort(names, function(a, b) return a[2] < b[2] end)
        if #names == 0 then
            local l = Instance.new("TextLabel")
            l.Size = UDim2.new(1, 0, 0, 40)
            l.BackgroundTransparency = 1
            l.TextColor3 = Color3.new(1, 1, 1)
            l.TextWrapped = true
            l.Text = "No gamepass emotes found"
            l.Parent = scroll
        end
        for _, e in ipairs(names) do
            local b = Instance.new("TextButton")
            b.Size = UDim2.new(1, -6, 0, 26)
            b.BackgroundColor3 = Color3.fromRGB(32, 32, 40)
            b.TextColor3 = Color3.new(1, 1, 1)
            b.TextSize = 13
            b.Text = e[2]
            b.Parent = scroll
            b.MouseButton1Click:Connect(function()
                local ok, res = pcall(playLocalEmote, e[1])
                if not ok then dbg("play error:", tostring(res)) end
            end)
        end
        toggle.MouseButton1Click:Connect(function() frame.Visible = not frame.Visible end)
    end

    -- returns true when the call must NOT reach the server
    local function handleEmoteCall(id)
        if id == 0 or id == nil then
            if localEmoteFake then stopLocalEmote() end
            return false
        end
        if type(id) ~= "number" then return false end
        dbg("wheel pick id", id)
        if owns(id) and realEmoteSet()[id] == true then return false end -- real, equipped, owned: the game handles it
        if not (ALLSET[id] or owns(id)) then return false end
        local ok, res = pcall(playLocalEmote, id)
        if not ok then
            log("Fallo al reproducir el emote local ->", tostring(res))
            return false
        end
        return res == true
    end

    function installEmoteHook()
        if hookInstalled or not CharTask then return end
        local wrap = type(newcclosure) == "function" and newcclosure or function(f) return f end
        if type(hookmetamethod) == "function" and type(getnamecallmethod) == "function" then
            local old
            old = hookmetamethod(game, "__namecall", wrap(function(self, ...)
                if active and emoteOn and self == CharTask and getnamecallmethod() == "FireServer" then
                    local a1, a2 = ...
                    if a1 == "Emote" then
                        local okH, block = pcall(handleEmoteCall, a2)
                        if okH and block then return end
                    end
                end
                return old(self, ...)
            end))
            hookInstalled = true
            dbg("emote hook ok (namecall)")
        elseif type(hookfunction) == "function" then
            local oldFS
            oldFS = hookfunction(CharTask.FireServer, wrap(function(self, ...)
                if active and emoteOn and self == CharTask then
                    local a1, a2 = ...
                    if a1 == "Emote" then
                        local okH, block = pcall(handleEmoteCall, a2)
                        if okH and block then return end
                    end
                end
                return oldFS(self, ...)
            end))
            hookInstalled = true
            dbg("emote hook ok (hookfunction)")
        else
            dbg("No hook support: use the Gamepass Emotes menu button")
        end
    end

    ------------------------------------------------------------------ aplicar parches
    local function applyPatches()
        -- Inventory.* are COPIES of the Loadout.* functions (the menu calls Inventory.Equip), so both tables are patched
        local BOTH = { { "Loadout", Loadout }, { "Inventory", Inventory } }
        local function patchEach(builder, tables, keys)
            for _, t in ipairs(tables) do
                for _, key in ipairs(keys) do
                    if type(t[2][key]) == "function" then
                        patch(t[1] .. "." .. key, t[2], key, builder)
                    end
                end
            end
        end
        -- 1) Selector: todo aparece como poseido (emotes y cosmeticos/personajes/auras)
        patch("useInventory.GetOwnedBySlotType", Inventory, "GetOwnedBySlotType", function(orig)
            return function(st, ...)
                local list = orig(st, ...)
                if type(list) ~= "table" then
                    return list
                end
                local extra
                if st == "Emote" then
                    if not emoteOn then
                        return list
                    end
                    extra = ALL
                elseif cosOn and ENABLED[st] then
                    extra = BYTYPE[st]
                else
                    return list
                end
                local have = {}
                for _, id in ipairs(list) do
                    have[id] = true
                end
                local out = table.clone(list)
                for _, id in ipairs(extra) do
                    if not have[id] then
                        out[#out + 1] = id
                    end
                end
                return out
            end
        end)

        -- 1b) Shop / store ownership checks (so skins show "owned" there too). Only for ids the Registry knows.
        local OWN_NAMES = { Owns = true, IsOwned = true, HasItem = true, Owned = true, CheckOwned = true, OwnsItem = true }
        for label, names in pairs({
            ["Inventory.Store"] = { "Client", "Services", "UserData", "Inventory", "Store" },
            ["Shops.Ownership"] = { "Client", "Services", "UserData", "Shops", "Ownership" },
            ["Shops.Shop"] = { "Client", "Services", "UserData", "Shops", "Shop" },
        }) do
            local inst = findPath(table.unpack(names))
            if inst and inst:IsA("ModuleScript") then
                local okm, mod = pcall(require, inst)
                if okm and type(mod) == "table" then
                    for fname in pairs(OWN_NAMES) do
                        if type(mod[fname]) == "function" then
                            patch(label .. "." .. fname, mod, fname, function(orig)
                                return function(a, b, ...)
                                    local r1, r2 = orig(a, b, ...)
                                    if cosOn and not r1 then
                                        local id = type(a) == "number" and a or (type(b) == "number" and b or nil)
                                        if id and TYPE_OF[id] and ENABLED[TYPE_OF[id]] then return true end
                                    end
                                    return r1, r2
                                end
                            end)
                        end
                    end
                end
            end
        end

        -- 1c) the NEW inventory menu asks Inventory.Owns / IsUnlocked: every enabled item counts as owned there too
        local function ownsBuilder(orig)
            return function(a, ...)
                local r = orig(a, ...)
                if r then return r end
                if type(a) == "number" then
                    if pkgOwned[a] then return true end
                    if emoteOn and ALLSET[a] then return true end
                    if cosOn and TYPE_OF[a] and ENABLED[TYPE_OF[a]] then return true end
                end
                return r
            end
        end
        patchEach(ownsBuilder, { { "Inventory", Inventory } }, { "Owns", "IsUnlocked" })

        -- 1d) slots locked behind packages (extra emote slots, boombox slot) are open while Unlock All is on
        local function slotAvailBuilder(orig)
            return function(slot, ...)
                local r = orig(slot, ...)
                if r then return r end
                if FEAT.FreeEmoteSlot and type(slot) == "string" and string.match(slot, "^EmoteSlot_") then return true end
                return r
            end
        end
        patchEach(slotAvailBuilder, BOTH, { "IsSlotAvailable" })
        do
            local pkgInst = findPath("Shared", "Marketplace", "UserOwnsPackage")
            if pkgInst and pkgInst:IsA("ModuleScript") then
                local okp, pkg = pcall(require, pkgInst)
                if okp and type(pkg) == "table" then
                    for _, fname in ipairs({ "Peek", "Owns" }) do
                        if type(pkg[fname]) == "function" then
                            patch("UserOwnsPackage." .. fname, pkg, fname, function(orig)
                                return function(plr, name, ...)
                                    if pkgOpen(name) then return true end
                                    return orig(plr, name, ...)
                                end
                            end)
                        end
                    end
                    if type(pkg.IsSlotUnlocked) == "function" then
                        patch("UserOwnsPackage.IsSlotUnlocked", pkg, "IsSlotUnlocked", function(orig)
                            return function(plr, slot, ...)
                                if FEAT.FreeEmoteSlot and type(slot) == "string" and string.match(slot, "^EmoteSlot_") then return true end
                                return orig(plr, slot, ...)
                            end
                        end)
                    end
                    if type(pkg.ConfirmSlotLocked) == "function" then
                        patch("UserOwnsPackage.ConfirmSlotLocked", pkg, "ConfirmSlotLocked", function(orig)
                            return function(plr, slot, ...)
                                if FEAT.FreeEmoteSlot and type(slot) == "string" and string.match(slot, "^EmoteSlot_") then return false end
                                return orig(plr, slot, ...)
                            end
                        end)
                    end
                    if type(pkg.OwnsViaPackage) == "function" then
                        patch("UserOwnsPackage.OwnsViaPackage", pkg, "OwnsViaPackage", function(orig)
                            return function(plr, itemId, ...)
                                if pkgOwned[itemId] then return true end
                                return orig(plr, itemId, ...)
                            end
                        end)
                    end
                    if type(pkg.GetOwnedItemIds) == "function" then
                        patch("UserOwnsPackage.GetOwnedItemIds", pkg, "GetOwnedItemIds", function(orig)
                            return function(plr, ...)
                                local set = orig(plr, ...)
                                if type(set) ~= "table" then return set end
                                local out = table.clone(set)
                                for id in pairs(pkgOwned) do out[id] = true end
                                return out
                            end
                        end)
                    end
                end
            end
        end

        -- 2) Equipar: si no lo tienes, no se manda al servidor
        local function equipBuilder(orig)
            return function(slot, id, ...)
                local idx = emoteOn and slotIndex(slot) or nil
                if idx then
                    if type(id) == "number" and id ~= 0 then
                        if (ALLSET[id] and not owns(id)) or (idx >= 7 and FEAT.FreeEmoteSlot and not hasRealMoreEmotes and owns(id)) then
                            fakeE[idx] = id
                            log("Slot", idx, "-> emote visual", id)
                            refreshWheel()
                            return
                        end
                        local had = fakeE[idx] ~= nil
                        fakeE[idx] = nil
                        local r = orig(slot, id, ...)
                        if had then
                            refreshWheel()
                        end
                        return r
                    end
                    if id == nil or id == 0 then
                        fakeE[idx] = nil
                    end
                    return orig(slot, id, ...)
                end

                local st = cosOn and slotType(slot) or nil
                if st and ENABLED[st] then
                    if type(id) == "number" and id ~= 0 then
                        if TYPE_OF[id] == st and not owns(id) then
                            fakeC[slot] = id
                            log("Slot", slot, "-> visual", id)
                            return
                        end
                        fakeC[slot] = nil
                        return orig(slot, id, ...)
                    end
                    if (id == nil or id == 0) and fakeC[slot] ~= nil then
                        fakeC[slot] = nil
                        log("Slot", slot, "-> visual quitado")
                        return
                    end
                end
                return orig(slot, id, ...)
            end
        end
        patchEach(equipBuilder, BOTH, { "Equip", "TryEquip" })

        -- 3) Quitar. Cosmeticos: primero quita el visual; un segundo quitar ya quita lo real
        local function unequipBuilder(orig)
            return function(slot, ...)
                if cosOn and fakeC[slot] ~= nil then
                    fakeC[slot] = nil
                    log("Slot", slot, "-> visual quitado")
                    return
                end
                local idx = emoteOn and slotIndex(slot) or nil
                local had = idx and fakeE[idx] ~= nil
                if idx then
                    fakeE[idx] = nil
                end
                local r = orig(slot, ...)
                if had then
                    refreshWheel()
                end
                return r
            end
        end
        patchEach(unequipBuilder, BOTH, { "Unequip", "TryUnequip" })

        -- 3b) SWAP (new menu: picking an item that is already equipped in another slot swaps the two slots)
        local function swapBuilder(orig)
            return function(a, b, ...)
                local function isFake(slot)
                    local idx = emoteOn and slotIndex(slot) or nil
                    if idx and fakeE[idx] then return true end
                    return cosOn and fakeC[slot] ~= nil
                end
                if not (isFake(a) or isFake(b)) then
                    return orig(a, b, ...)
                end
                local ia = Inventory.GetEquipped(a) -- already patched: includes the fake items
                local ib = Inventory.GetEquipped(b)
                local function put(slot, id)
                    if id == nil then Inventory.Unequip(slot) else Inventory.Equip(slot, id) end
                end
                put(b, ia)
                put(a, ib)
            end
        end
        patchEach(swapBuilder, BOTH, { "Swap" })

        -- 4) Grilla del inventario y vista previa del menu: muestran el visual
        local function getEquippedBuilder(orig)
            return function(a, ...)
                local real = orig(a, ...)
                if type(a) == "string" then -- current API: GetEquipped(slotKey) -> id
                    local idx = emoteOn and slotIndex(a) or nil
                    if idx and fakeE[idx] then return fakeE[idx] end
                    if cosOn and fakeC[a] ~= nil then return fakeC[a] end
                    return real
                end
                if type(real) ~= "table" or (next(fakeE) == nil and next(fakeC) == nil) then
                    return real
                end
                local out = table.clone(real) -- old API: GetEquipped() -> table
                for idx, fid in pairs(fakeE) do
                    local name = "EmoteSlot_" .. idx
                    if out[name] then out[name] = fid end
                end
                for slot, fid in pairs(fakeC) do out[slot] = fid end
                return table.freeze(out)
            end
        end
        patchEach(getEquippedBuilder, BOTH, { "GetEquipped" })

        -- whole loadout (menu preview / inventory grid): fake items are drawn as equipped
        local function getAllBuilder(orig)
            return function(...)
                local real = orig(...)
                if type(real) ~= "table" or (next(fakeE) == nil and next(fakeC) == nil) then
                    return real
                end
                local out = table.clone(real)
                for idx, fid in pairs(fakeE) do out["EmoteSlot_" .. idx] = fid end
                for slot, fid in pairs(fakeC) do out[slot] = fid end
                return out
            end
        end
        patchEach(getAllBuilder, { { "Loadout", Loadout } }, { "GetAll" })
        patchEach(getAllBuilder, { { "Inventory", Inventory } }, { "GetLoadout" })

        -- 5) El visual cuenta como equipado (no se ofrece dos veces en el selector)
        local function isEquippedBuilder(orig)
            return function(id)
                local eq, s = orig(id)
                if eq then
                    return eq, s
                end
                for idx, fid in pairs(fakeE) do
                    if fid == id then
                        return true, "EmoteSlot_" .. idx
                    end
                end
                for slot, fid in pairs(fakeC) do
                    if fid == id then
                        return true, slot
                    end
                end
                return false, nil
            end
        end
        patchEach(isEquippedBuilder, BOTH, { "IsEquipped" })

        if emoteOn then
            -- 6) NEW wheel: substitute the "Emotes" registry term of YOUR character (visual emotes + extra pages)
            if DataRegClass then
                patch("DataRegistry.SetTerm (emote wheel)", DataRegClass, "SetTerm", function(orig)
                    return function(self, term, value, ...)
                        if term == "Emotes" then
                            local isLocal = false
                            pcall(function() isLocal = self.Parent ~= nil and self.Parent.Local == true end)
                            if isLocal then
                                localRegistry = self
                                lastRealEmotes = value
                                local ok, res = pcall(buildWheelList, value)
                                if ok and type(res) == "table" then value = res end
                            end
                        end
                        return orig(self, term, value, ...)
                    end
                end)
            else
                log("PARCHE NO APLICADO (DataRegistry no disponible): la rueda de emotes no se modifica")
                patchResults[#patchResults + 1] = { label = "DataRegistry.SetTerm (emote wheel)", ok = false }
            end
            -- 7) pick of a non-owned emote -> play it on your client only (the server never sees it)
            installEmoteHook()
        end

        if cosOn then
            -- 9) EN PARTIDA: al armar TU personaje, la lista Cosmetics del servidor se
            --    cambia solo en tu cliente (quita lo real de ese slot, agrega el visual)
            if RigClass then
                patch("Rig.BuildRig (partida)", RigClass, "BuildRig", function(orig)
                    return function(self, ...)
                        if not self.Built
                            and type(self.Cosmetics) == "table"
                            and self.RigTerm and self.Actions and self.ToolSkins and self.Boombox
                            and next(fakeC) ~= nil
                        then
                            local isLocal = false
                            pcall(function()
                                isLocal = self.Parent ~= nil and self.Parent.Local == true
                            end)
                            if isLocal then
                                local ok, err = pcall(function()
                                    local real = self.Cosmetics
                                    local removed = {}
                                    for slot in pairs(fakeC) do
                                        local okR, rid = pcall(origGetFromSlot, slot)
                                        if okR and type(rid) == "number" and rid ~= 0 then
                                            removed[rid] = true
                                        end
                                    end
                                    local out, seen = {}, {}
                                    for _, id in ipairs(real) do
                                        if not removed[id] then
                                            out[#out + 1] = id
                                            seen[id] = true
                                        end
                                    end
                                    for _, fid in pairs(fakeC) do
                                        if not seen[fid] then
                                            out[#out + 1] = fid
                                            seen[fid] = true
                                        end
                                    end
                                    table.clear(lastBuild)
                                    lastBuild.Real = table.clone(real)
                                    lastBuild.Fake = table.clone(fakeC)
                                    lastBuild.Final = table.clone(out)
                                    self.Cosmetics = out
                                    log(
                                        "BuildRig local: real = {" .. table.concat(real, ",") .. "}",
                                        "| final = {" .. table.concat(out, ",") .. "}"
                                    )
                                end)
                                if not ok then
                                    log("Fallo al cambiar Cosmetics en BuildRig ->", tostring(err))
                                end
                            end
                        end
                        return orig(self, ...)
                    end
                end)
            else
                log("PARCHE NO APLICADO (no se pudo cargar Objects.Game.Character.Rig): cosmeticos en partida no funcionan")
                patchResults[#patchResults + 1] = { label = "Rig.BuildRig (partida)", ok = false }
            end

            -- 10) EN PARTIDA: ventajas y etiqueta de nombre. Cuando el servidor actualiza esos datos de
            --     TU personaje, se cambian solo en tu cliente. Si algo falla, se deja el valor original.
            if DataRegClass then
                patch("DataRegistry.SetTerm (ventajas/etiqueta)", DataRegClass, "SetTerm", function(orig)
                    return function(self, term, value, ...)
                        if (term == "Perks" or term == "Nametag") and next(fakeC) ~= nil then
                            local ok, res = pcall(function()
                                if self.Parent == nil or self.Parent.Local ~= true then
                                    return value
                                end
                                if term == "Perks" then
                                    return substitutePerks(value)
                                end
                                return substituteNametag(value)
                            end)
                            if ok and res ~= nil and res ~= value then
                                log("En partida:", term, "->", type(res) == "table" and ("{" .. table.concat(res, ",") .. "}") or tostring(res))
                                value = res
                            end
                        end
                        return orig(self, term, value, ...)
                    end
                end)
            else
                log("PARCHE NO APLICADO (no se pudo cargar Objects.Game.Character.DataRegistry): ventajas/etiqueta en partida no funcionan")
                patchResults[#patchResults + 1] = { label = "DataRegistry.SetTerm (ventajas/etiqueta)", ok = false }
            end
        end
    end

    ------------------------------------------------------------------ Disable
    function M.Disable()
        gen = gen + 1 -- cancela un Enable que este leyendo listas
        if not active then
            return
        end
        for i = #patches, 1, -1 do
            local p = patches[i]
            pcall(function()
                p.tbl[p.key] = p.orig
            end)
        end
        patches = {}
        table.clear(fakeE)
        table.clear(fakeC)
        table.clear(lastBuild)
        pending = nil
        emoteOn, cosOn = false, false
        active = false
        stopLocalEmote()
        destroyMenu()
        table.clear(pkgOwned)
        refreshWheel()
        log("Descargado: todo restaurado")
    end

    ------------------------------------------------------------------ Enable
    local function enableImpl(myGen)
        -- Si quedaron cargados los scripts de prueba sueltos, se descargan para no apilar parches
        for _, name in ipairs({ "Neo_CosmeticTest", "Neo_EmoteTest" }) do
            local ok, t = pcall(function()
                return GENV[name]
            end)
            if ok and type(t) == "table" and type(t.Unload) == "function" then
                pcall(t.Unload)
                log("Se descargo el script de prueba suelto:", name)
            end
        end

        Registry = req("Items.Registry", "Items", "Registry")
        Inventory = reqAny("Inventory", {
            { "Client", "Services", "UserData", "Inventory" },
            { "Shared", "UserData", "ClientHooks", "useInventory" },
        }, { "GetOwnedBySlotType", "Owns", "GetSlotType" })
        Loadout = reqAny("Loadout", {
            { "Client", "Services", "UserData", "Inventory", "Loadout" },
            { "Shared", "UserData", "ClientHooks", "useLoadout" },
        }, { "IsEquipped", "GetEquipped" })
        probe("Inventory", Inventory, { "GetSlotType", "GetOwnedBySlotType", "Owns" })
        probe("Loadout", Loadout, { "Equip", "Unequip", "GetEquipped", "IsEquipped", "GetAll", "GetSlotType" })
        if not (Registry and Inventory and Loadout) then
            log("ABORTADO: falta al menos un modulo necesario. No se aplico ningun parche.")
            return
        end
        RigClass = req("Objects.Game.Character.Rig", "Objects", "Game", "Character", "Rig")
        DataRegClass = req("Objects.Game.Character.DataRegistry", "Objects", "Game", "Character", "DataRegistry")
        -- NEW GAME: there is no PopupService.Types.Emote any more. The wheel is fed through DataRegistry ("Emotes" term)
        local function loadNoWait(...)
            local inst = findPath(...)
            if inst and inst:IsA("ModuleScript") then
                local okm, m = pcall(require, inst)
                if okm then return m end
            end
            return nil
        end
        CharacterService = loadNoWait("Services", "Asset", "CharacterService")
        do
            local rem = RS:FindFirstChild("Remotes")
            local ch = rem and rem:FindFirstChild("Character")
            CharTask = ch and ch:FindFirstChild("CharacterTask") or nil
        end
        EmoteService = loadNoWait("Services", "Items", "EmoteService")
        PkgCfg = loadNoWait("Config", "Monetization", "Packages")
        PkgItems = loadNoWait("Config", "Monetization", "PackageItems")
        computePkgOwned()
        local function gpFilter(list)
            local o = {}
            for _, id in ipairs(list) do if pkgOwned[id] then o[#o + 1] = id end end
            return o
        end
        local emoteMods = (DataRegClass and CharTask) and true or false
        log("emote modules -> DataRegistry:", tostring(DataRegClass ~= nil), "| CharacterService:", tostring(CharacterService ~= nil), "| CharacterTask:", tostring(CharTask ~= nil))
        if not emoteMods then
            log("Aviso: faltan modulos de emotes; Unlock All se aplica solo a cosmeticos/personajes/auras")
        end

        -- Listas (se arman en variables locales; recien al final se publican)
        local newAll, newAllSet, rawCount = {}, {}, 0
        if emoteMods then
            newAll, rawCount = collectEmoteIds()
            newAll = gpFilter(newAll)
            for _, id in ipairs(newAll) do
                newAllSet[id] = true
            end
            log("Emotes encontrados:", rawCount, "| validos:", #newAll)
        end

        local newBy, newTypeOf, regCount = collectCosmetics() -- puede ceder (task.wait)
        if myGen ~= gen then
            return -- se apago (o se re-encendio) mientras se leian las listas
        end
        if active then
            return
        end
        if not newBy then
            log("Aviso: Registry.GetAll no devolvio una tabla; cosmeticos/personajes/auras desactivados")
            newBy = emptyByType()
            newTypeOf = {}
            regCount = 0
        end
        for st, lst in pairs(newBy) do newBy[st] = gpFilter(lst) end
        for id in pairs(newTypeOf) do if not pkgOwned[id] then newTypeOf[id] = nil end end
        local cosTotal = 0
        local counts = {}
        for _, n in ipairs(TYPE_NAMES) do
            local lst = newBy[n] or {}
            newBy[n] = lst
            cosTotal = cosTotal + #lst
            counts[#counts + 1] = n .. ": " .. #lst
        end
        log("Items en Registry:", regCount, "|", table.concat(counts, " | "))

        if #newAll == 0 and cosTotal == 0 and not next(pkgOwned) and not FEAT.FreeEmoteSlot then
            log("ABORTADO: no se encontro ningun emote ni cosmetico. No se aplico ningun parche.")
            return
        end

        -- Publicar estado
        ALL, ALLSET = newAll, newAllSet
        BYTYPE, TYPE_OF = newBy, newTypeOf
        emoteOn = emoteMods
        cosOn = cosTotal > 0
        patches, patchResults = {}, {}
        table.clear(fakeE)
        table.clear(fakeC)
        pending = nil
        popupInst = nil
        warnedOverlay = false

        origGetOwned = Inventory.GetOwnedBySlotType
        origOwns = Inventory.Owns
        origIsEquipped = Loadout.IsEquipped
        -- current API: GetEquipped(slotKey) -> item id, GetSlotType(slotKey) -> "Cosmetic"/"Emote"/...
        origGetFromSlot = Loadout.GetEquippedFromSlot or Loadout.GetEquipped
        origSlotTypeForSlot = Loadout.GetSlotTypeForSlot or Loadout.GetSlotType
        origSetEquipped = EmotePopup and EmotePopup.SetEquipped or nil

        hasRealMoreEmotes = false
        do
            local inst = findPath("Shared", "Marketplace", "UserOwnsPackage")
            if inst and inst:IsA("ModuleScript") then
                local okp, pkg = pcall(require, inst)
                if okp and type(pkg) == "table" and type(pkg.Peek) == "function" then
                    local okq, v = pcall(pkg.Peek, LP, "MoreEmotes")
                    hasRealMoreEmotes = okq and v == true
                end
            end
        end
        computePkgOwned()
        applyPatches()
        pcall(smartPatches)
        active = true
        pcall(buildMenu)
        dbg("enabled | gamepass emotes:", #ALL, "| cosmetics:", cosTotal)
        -- seed the wheel with the list the game already has, then re-push it through the patched SetTerm
        pcall(function()
            local ch = CharacterService and CharacterService:GetLocalCharacter()
            local reg = ch and ch.DataRegistry
            if reg and emoteOn then
                localRegistry = reg
                local cur = reg:Get("Emotes")
                if type(cur) == "table" then lastRealEmotes = cur end
                refreshWheel()
            end
        end)

        local okCount = 0
        for _, r in ipairs(patchResults) do
            if r.ok then
                okCount = okCount + 1
            end
        end
        log("Listo:", okCount .. "/" .. #patchResults, "parches aplicados")
        if okCount < #patchResults then
            log("Algun parche fallo: ejecuta getgenv().Neo_UnlockAll.Status() y revisa cual")
        end
        pcall(function()
            StarterGui:SetCore("SendNotification", {
                Title = "Unlock All",
                Text = okCount .. "/" .. #patchResults .. " parches aplicados",
                Duration = 5,
            })
        end)
        -- write the diagnostic report (patch results, module APIs, slot types) so problems can be pinpointed
        -- diagnostic no longer auto-runs (heavy). Use the "Diagnose" button.
    end

    function M.Enable()
        if active then
            return
        end
        gen = gen + 1
        local myGen = gen
        task.spawn(function()
            local ok, err = pcall(enableImpl, myGen)
            if not ok then
                log("FALLO Enable ->", tostring(err))
            end
        end)
    end

    function M.Diagnose()
        local out = {}
        local function add(...)
            local t = {}
            for _, v in ipairs({ ... }) do t[#t + 1] = tostring(v) end
            out[#out + 1] = table.concat(t, " ")
        end
        add("NEO UNLOCK ALL - DIAGNOSTIC", os.date("%Y-%m-%d %H:%M:%S"), "PlaceId", game.PlaceId)
        add("enabled:", tostring(active), "emoteOn:", tostring(emoteOn), "cosOn:", tostring(cosOn))
        add("")
        add("Patches:")
        for _, r in ipairs(patchResults) do add("  ", r.ok and "OK  " or "FAIL", r.label) end
        add("")
        local function listModule(label, ...)
            local inst = findPath(...)
            if not inst then add(label, ": path missing") return end
            local ok, mod = pcall(require, inst)
            if not ok or type(mod) ~= "table" then add(label, ": require failed ->", tostring(mod)) return end
            local fns, other = {}, {}
            for k, v in pairs(mod) do
                if type(v) == "function" then fns[#fns + 1] = tostring(k) else other[#other + 1] = tostring(k) .. ":" .. type(v) end
            end
            table.sort(fns) table.sort(other)
            add(label, "functions:", table.concat(fns, ", "))
            if #other > 0 then add(label, "fields:", table.concat(other, ", ")) end
        end
        local base = { "Client", "Services", "UserData" }
        listModule("Inventory", "Client", "Services", "UserData", "Inventory")
        listModule("Inventory.Loadout", "Client", "Services", "UserData", "Inventory", "Loadout")
        listModule("Inventory.Store", "Client", "Services", "UserData", "Inventory", "Store")
        listModule("Inventory.ItemModifiers", "Client", "Services", "UserData", "Inventory", "ItemModifiers")
        listModule("Inventory.ItemProgression", "Client", "Services", "UserData", "Inventory", "ItemProgression")
        for _, n in ipairs({ "Shop", "Storefront", "Stock", "Ownership", "Pricing" }) do
            listModule("Shops." .. n, "Client", "Services", "UserData", "Shops", n)
        end
        listModule("Shops", "Client", "Services", "UserData", "Shops")
        for _, n in ipairs({ "Currency", "Progression", "Counters", "Revives", "Settings" }) do
            listModule(n, "Client", "Services", "UserData", n)
        end
        listModule("ClientHooks.useInventory (old)", "Shared", "UserData", "ClientHooks", "useInventory")
        listModule("Registry", "Items", "Registry")
        add("")
        add("Slot types (from Registry):")
        for _, st in ipairs(TYPE_NAMES) do
            add("  ", st, "items:", #(BYTYPE[st] or {}), ENABLED[st] and "(enabled)" or "(off)")
        end
        add("  Emote items:", #ALL)
        -- a few sample items per type, to see names / ids
        pcall(function()
            local all = Registry.GetAll()
            for _, st in ipairs(TYPE_NAMES) do
                local list = BYTYPE[st] or {}
                local samples = {}
                for i = 1, math.min(3, #list) do
                    local okE, e = pcall(Registry.GetById, list[i])
                    local nm = okE and type(e) == "table" and e.Module and e.Module.Name or "?"
                    samples[#samples + 1] = tostring(list[i]) .. "=" .. tostring(nm)
                end
                if #samples > 0 then add("  samples", st, table.concat(samples, " | ")) end
            end
        end)
        add("")
        add("Smart patches (" .. tostring(#smartApplied) .. "):")
        for _, line in ipairs(smartApplied) do add("   ", line) end
        add("")
        -- tool skins: every item module that has a Variants folder
        pcall(function()
            local items = RS:FindFirstChild("Items")
            add("Items with Variants (tool skins):")
            if items then
                for _, it in ipairs(items:GetChildren()) do
                    local v = it:FindFirstChild("Variants")
                    if v then
                        local names = {}
                        for _, x in ipairs(v:GetChildren()) do names[#names + 1] = x.Name end
                        add("   ", it.Name, "(" .. #names .. "):", table.concat(names, ", "))
                    end
                end
            end
        end)
        add("")
        add("Log tail:")
        for i = math.max(1, #LOG - 40), #LOG do add("  ", tostring(LOG[i])) end
        local text = table.concat(out, "\n")
        pcall(function()
            if makefolder and isfolder and not isfolder("Neo_Dump") then makefolder("Neo_Dump") end
            if writefile then writefile("Neo_Dump/UnlockAll_Diag.txt", text) end
        end)
        pcall(function() if setclipboard then setclipboard(text) end end)
        print("[Neo-UnlockAll] diagnostic saved to Neo_Dump/UnlockAll_Diag.txt and copied to clipboard")
        return text
    end

    -- presets: read / restore the fake loadout (used by the "Unlock Presets" card)
    function M.GetLoadoutState()
        local out = { E = {}, C = {} }
        for idx, id in pairs(fakeE) do out.E[tostring(idx)] = id end
        for slot, id in pairs(fakeC) do out.C[slot] = id end
        return out
    end
    function M.ApplyLoadoutState(st, replace)
        if not active or type(st) ~= "table" then return false end
        if replace then
            table.clear(fakeE)
            table.clear(fakeC)
        end
        local n = 0
        for idx, id in pairs(st.E or {}) do
            n = n + 1
            pcall(Inventory.Equip, "EmoteSlot_" .. tostring(idx), id)
        end
        for slot, id in pairs(st.C or {}) do
            n = n + 1
            pcall(Inventory.Equip, slot, id)
        end
        pcall(refreshWheel)
        return n
    end

    function M.IsEnabled()
        return active
    end

    ------------------------------------------------------------------ API publica
    function M.Status()
        log("---- ESTADO ---- activo:", tostring(active), "| emotes:", tostring(emoteOn), "| cosmeticos:", tostring(cosOn))
        for _, r in ipairs(patchResults) do
            log(r.ok and "OK     " or "FALLO  ", r.label)
        end
        for st in pairs(KNOWN) do
            log("Tipo", st, ENABLED[st] and "activo" or "desactivado", "| items:", #BYTYPE[st])
        end
        local any = false
        for idx = 1, 12 do
            if fakeE[idx] then
                any = true
                log("Emote slot", idx, "real:", realSlotId(idx), "| visual:", fakeE[idx])
            end
        end
        for slot, fid in pairs(fakeC) do
            any = true
            local okReal, real = pcall(Loadout.GetEquippedFromSlot or Loadout.GetEquipped, slot)
            log("Slot", slot, "real:", okReal and real or "?", "| visual:", fid)
        end
        if not any then
            log("Sin slots visuales activos")
        end
    end

    -- update-list features: FreeEmoteSlot | InfiniteEmoteSlot | FreeGamepassEmote | FreeGamepassCosmetic
    function M.SetFeature(name, state)
        if FEAT[name] == nil then
            log("Feature desconocida:", tostring(name), "(usa FreeEmoteSlot, InfiniteEmoteSlot, FreeGamepassEmote, FreeGamepassCosmetic)")
            return
        end
        FEAT[name] = state and true or false
        if active then
            if name == "InfiniteEmoteSlot" then
                refreshWheel()
            else
                M.Disable() -- the item lists depend on the features: rebuild them
                M.Enable()
            end
        end
        log("Feature", name, FEAT[name] and "ON" or "OFF", active and "" or "(se aplica al activar Unlock All)")
    end
    function M.GetFeatures()
        return table.clone(FEAT)
    end

    function M.SetSmart(state)
        SMART = state and true or false
        log("Smart unlock", SMART and "ON" or "OFF", "(applies the next time Unlock All is enabled)")
    end

    function M.SetType(name, state)
        if not KNOWN[name] then
            log("Tipo desconocido:", tostring(name), "(usa " .. table.concat(TYPE_NAMES, ", ") .. ")")
            return
        end
        ENABLED[name] = state and true or false
        if not ENABLED[name] then
            for slot in pairs(fakeC) do
                if slotType(slot) == name then
                    fakeC[slot] = nil
                end
            end
        end
        log("Tipo", name, ENABLED[name] and "activado" or "desactivado", "(se aplica la proxima vez que abras el selector)")
    end

    -- Activa/desactiva el cambio EN PARTIDA de "Perk" o "Nametag" (el menu no se afecta)
    function M.SetInGame(name, state)
        if INGAME[name] == nil then
            log("Solo se puede para Perk o Nametag")
            return
        end
        INGAME[name] = state and true or false
        log("En partida:", name, INGAME[name] and "activado" or "desactivado", "(aplica en la proxima actualizacion del servidor)")
    end

    return M
end)()
end

-- Neo alias compatibility
do
    local g = (type(getgenv) == "function" and getgenv()) or _G
    if g.Neo_UnlockAll then
        g.YY_UnlockAll = g.Neo_UnlockAll -- legacy alias
    end
end

-- ============================================================================
-- STANDALONE LOADER: runs Gamepass Unlock on its own (no hub needed).
-- Re-execute the script to turn it off/on again, or use getgenv().Neo_UnlockAll.Disable()
-- ============================================================================
do
    local g = (type(getgenv) == "function" and getgenv()) or _G
    local M = g.Neo_UnlockAll
    if M then
        if g.Neo_Gamepass_Running then
            g.Neo_Gamepass_Running = false
            pcall(M.Disable)
            pcall(function() game:GetService("StarterGui"):SetCore("SendNotification", { Title = "Neo Gamepass Unlock", Text = "Disabled (run again to enable)", Duration = 4 }) end)
        else
            g.Neo_Gamepass_Running = true
            M.Enable()
            pcall(function() game:GetService("StarterGui"):SetCore("SendNotification", { Title = "Neo Gamepass Unlock", Text = "Gamepass content unlocked (visual). Open inventory / emote wheel", Duration = 5 }) end)
        end
    end
end
