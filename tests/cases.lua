-- Simulation test cases for LootFilter Forever. Loaded by tests/run.lua after
-- tests/wow_stubs.lua and LootFilterForever/LootFilterForever.lua. The addon is loaded once
-- (the last section loads it again as an English client), so sections run in order and share
-- state on purpose.

local passed = 0
local function check(cond, msg)
    if not cond then error("FAIL: " .. msg, 2) end
    passed = passed + 1
    print("  ok  " .. msg)
end
local function section(title) wipe(LOG); print("== " .. title) end
local function has(s) for _, l in ipairs(LOG) do if l == s then return true end end return false end
local function count(prefix)
    local n = 0
    for _, l in ipairs(LOG) do if l:sub(1, #prefix) == prefix then n = n + 1 end end
    return n
end
local function chatLine(pattern)
    for _, l in ipairs(LOG) do if l:find(pattern) then return l end end
end
local function corpse(slots) SLOTS = slots end
local function loot() fire("LOOT_READY", false) end
local function closeLoot() fire("LOOT_CLOSED") end

ITEMS = {
    [100] = { class = 12, price = 0,    name = "Quest Drop",    stack = 1 },
    [101] = { class = 15, price = 5,    name = "Broken Fang",   stack = 5 },
    [102] = { class = 4,  price = 300,  name = "Green Bracers", stack = 1 },
    [103] = { class = 7,  price = 13,   name = "Linen Cloth",   stack = 20 },
    [104] = { class = 2,  price = 100,  name = "White Sword",   stack = 1 },
    [105] = { class = 15, price = 9000, name = "Ornate Goblet", stack = 1 },
    [106] = { class = 4,  price = 50,   name = "Locked Thing",  stack = 1 },
    [107] = { class = 15, name = "Uncached", uncached = true },
    [108] = { class = 0,  price = 600,  name = "Bread",         stack = 20 },
    [109] = { class = 15, price = 2,    name = "Grey Pebble",   stack = 10 },
    [213546] = { class = 15, price = 15, name = "Scroll: SHOOBEEDOOP", stack = 1 },
    [248682] = { class = 0,  price = 0,  name = "Waylaid Crate: Apprentice Herbs", stack = 1 },
}

-------------------------------------------------------------------------------
section("load: 1.0 saved variables are migrated")
LootFilterForeverDB = { minValue = 5000, mats = false, enabled = true, always = {}, never = {} }
fire("ADDON_LOADED", "SomeOtherAddon")
check(LootFilterForeverDB.unitPrice == nil, "ignores ADDON_LOADED for other addons")
fire("ADDON_LOADED", "LootFilterForever")
check(LootFilterForeverDB.minValue == nil and LootFilterForeverDB.unitPrice == 1000, "per-stack minValue dropped, unitPrice defaults to 10s")
check(LootFilterForeverDB.mats == false, "existing preference kept")
check(LootFilterForeverDB.stack == true and LootFilterForeverDB.useValue == true and LootFilterForeverDB.close == true, "new keys get defaults")
check(LootFilterForeverDB.mageScrolls == true, "mageScrolls defaults to on")
check(LootFilterForeverDB.waylaidCrates == true, "waylaidCrates defaults to on")
check(LootFilterForeverDB.destroy == false, "destroy defaults to off")
check(#SETTINGS_PAGES == 1 and SETTINGS_PAGES[1].name == "LootFilter Forever", "Blizzard Settings page registered")
check(type(LootFilterForeverCharDB) == "table" and not LootFilterForeverCharDB.own, "per-character data created, the character starts on the shared settings")
LootFilterForeverDB.mats = true

section("login: game auto loot is turned off, conflicts are reported")
EllesmereUIDB = { quickLoot = true }
fire("PLAYER_LOGIN")
check(CVARS.autoLootDefault == "0" and LootFilterForeverCharDB.turnedOffAutoLoot == true and LootFilterForeverDB.turnedOffAutoLoot == nil,
      "autoLootDefault set to 0 and remembered for this character")
check(chatLine("выключил автосбор") ~= nil, "login notice printed")
check(chatLine("Быстрый сбор") ~= nil, "EllesmereUI Quick Loot conflict reported")
check(chatLine("LootSieve") == nil, "no old-name warning while LootSieve is absent")
EllesmereUIDB = nil
LOADED_ADDONS.LootSieve = true
wipe(LOG); fire("PLAYER_LOGIN")
check(chatLine("старый LootSieve") ~= nil, "warns when the old LootSieve addon is still installed")
LOADED_ADDONS.LootSieve = nil

-------------------------------------------------------------------------------
section("rules: one corpse with every kind of slot")
BAGS = {}
corpse({
    { type = 2 },                                                          -- 1 money
    { type = 1, id = 100, name = "Quest Drop", q = 1, quest = true },      -- 2 quest
    { type = 1, id = 101, name = "Broken Fang", q = 0, qty = 2 },          -- 3 cheap grey
    { type = 1, id = 102, name = "Green Bracers", q = 2 },                 -- 4 quality
    { type = 1, id = 103, name = "Linen Cloth", q = 1, qty = 2 },          -- 5 mats
    { type = 1, id = 104, name = "White Sword", q = 1 },                   -- 6 cheap white
    { type = 1, id = 105, name = "Ornate Goblet", q = 0 },                 -- 7 valuable grey
    { type = 1, id = 106, name = "Locked Thing", q = 3, locked = true },   -- 8 locked
    { type = 1, id = 107, name = "Uncached", q = 1 },                      -- 9 no item data
})
loot()
check(has("LOOT 1") and has("LOOT 2") and has("LOOT 4") and has("LOOT 5") and has("LOOT 7") and has("LOOT 9"),
      "takes money, quest, quality, mats, unit price, uncached")
check(not has("LOOT 3") and not has("LOOT 6") and not has("LOOT 8"), "leaves cheap grey, cheap white, locked")
check(count("LOOT") == 6, "exactly six LootSlot calls")
local report = chatLine("оставлено")
check(report and report:find("Broken Fang%]|h|r×2") and report:find("White Sword") and not report:find("Locked"),
      "report lists skipped items with counts and omits locked slots")
check(not has("CLOSE"), "no CloseLoot before LOOT_OPENED")

section("closing: waits for every wanted slot")
loot()
check(count("LOOT") == 0, "second LOOT_READY for the same window is ignored")
fire("LOOT_OPENED", false, false)
check(not has("CLOSE"), "stays open while wanted slots are pending")
for _, s in ipairs({ 9, 7, 5, 4, 2 }) do fire("LOOT_SLOT_CLEARED", s) end
fire("LOOT_SLOT_CLEARED", 3)
check(not has("CLOSE"), "a non-wanted slot clearing does not close")
fire("LOOT_SLOT_CLEARED", 1)
check(count("CLOSE") == 1, "closes after the last wanted slot clears")
closeLoot()

section("closing: nothing wanted")
corpse({ { type = 1, id = 101, name = "Broken Fang", q = 0 } })
loot()
check(count("LOOT") == 0 and not has("CLOSE"), "nothing looted and not closed during LOOT_READY")
fire("LOOT_OPENED", false)
check(count("CLOSE") == 1, "closed on LOOT_OPENED")
closeLoot()

section("modifiers: Shift and Ctrl")
SHIFT = true
fire("LOOT_READY", true); fire("LOOT_OPENED", true)
check(count("LOOT") + count("CLOSE") + count("CHAT") == 0, "Shift: addon stays out, client auto-loots")
closeLoot(); SHIFT = false
CTRL = true
loot(); fire("LOOT_OPENED", false)
check(count("LOOT") + count("CLOSE") == 0, "Ctrl: window shown untouched")
closeLoot(); CTRL = false

-------------------------------------------------------------------------------
section("stacks and per-unit price")
BAGS = { [0] = { [1] = { 101, 3 }, [2] = { 109, 10 } }, [1] = { [5] = { 101, 5 } } }
corpse({
    { type = 1, id = 101, name = "Broken Fang", q = 0, qty = 2 },  -- 1 fits the 3/5 stack
    { type = 1, id = 101, name = "Broken Fang", q = 0, qty = 1 },  -- 2 room already used
    { type = 1, id = 104, name = "White Sword", q = 1 },           -- 3 does not stack
    { type = 1, id = 105, name = "Ornate Goblet", q = 0 },         -- 4 90s each
    { type = 1, id = 108, name = "Bread", q = 1, qty = 5 },        -- 5 6s each (30s stack)
    { type = 1, id = 109, name = "Grey Pebble", q = 0 },           -- 6 only a full stack
    { type = 1, id = 103, name = "Linen Cloth", q = 1, qty = 3 },  -- 7 mats
})
loot()
check(has("LOOT 1") and has("LOOT 4") and has("LOOT 7") and count("LOOT") == 3, "takes stack fill, unit price, mats")
check(not has("LOOT 2") and not has("LOOT 5") and not has("LOOT 6"),
      "leaves overflow, cheap-per-unit stack, full-stack item")
closeLoot(); wipe(LOG)

LootFilterForeverDB.stack = false
loot()
check(not has("LOOT 1") and has("LOOT 4"), "stack option off: no stack fill")
closeLoot(); LootFilterForeverDB.stack = true; wipe(LOG)

LootFilterForeverDB.never[101] = "Broken Fang"
loot()
check(not has("LOOT 1"), "never-list beats stack fill")
closeLoot(); LootFilterForeverDB.never[101] = nil; wipe(LOG)

LootFilterForeverDB.always[104] = "White Sword"
loot()
check(has("LOOT 3"), "always-list takes an item that matches no rule")
closeLoot(); LootFilterForeverDB.always[104] = nil; wipe(LOG)

section("price rule switched off")
LootFilterForeverDB.useValue = false
corpse({ { type = 1, id = 105, name = "Ornate Goblet", q = 0 }, { type = 1, id = 107, name = "Uncached", q = 0 } })
loot()
check(count("LOOT") == 0, "valuable and uncached items are left")
closeLoot(); LootFilterForeverDB.useValue = true; wipe(LOG)
loot()
check(has("LOOT 1") and has("LOOT 2"), "back on: both taken")
closeLoot()

section("mage scrolls")
corpse({ { type = 1, id = 213546, name = "Scroll: SHOOBEEDOOP", q = 1 } })
wipe(LOG); loot()
check(has("LOOT 1"), "mage: unidentified scroll taken")
closeLoot(); LootFilterForeverDB.mageScrolls = false; wipe(LOG)
loot()
check(count("LOOT") == 0 and chatLine("SHOOBEEDOOP") ~= nil, "option off: scroll left and reported")
closeLoot(); LootFilterForeverDB.mageScrolls = true; PLAYER_CLASS = "WARRIOR"; wipe(LOG)
loot()
check(count("LOOT") == 0, "not a mage: scroll left")
closeLoot(); PLAYER_CLASS = "MAGE"; LootFilterForeverDB.never[213546] = "Scroll: SHOOBEEDOOP"; wipe(LOG)
loot()
check(count("LOOT") == 0, "never-list beats the mage scroll rule")
closeLoot(); LootFilterForeverDB.never[213546] = nil

section("waylaid crates")
BAGS = {}
corpse({ { type = 1, id = 248682, name = "Waylaid Crate: Apprentice Herbs", q = 1 } })
wipe(LOG); loot()
check(has("LOOT 1"), "white Waylaid Crate taken")
closeLoot(); LootFilterForeverDB.waylaidCrates = false; wipe(LOG)
loot()
check(count("LOOT") == 0 and chatLine("Apprentice Herbs") ~= nil, "option off: crate left and reported")
closeLoot(); LootFilterForeverDB.waylaidCrates = true; LootFilterForeverDB.never[248682] = "Waylaid Crate: Apprentice Herbs"; wipe(LOG)
loot()
check(count("LOOT") == 0, "never-list beats the crate rule")
closeLoot(); LootFilterForeverDB.never[248682] = nil; PLAYER_CLASS = "WARRIOR"; wipe(LOG)
loot()
check(has("LOOT 1"), "not a mage: crate still taken")
closeLoot(); PLAYER_CLASS = "MAGE"

-------------------------------------------------------------------------------
section("options window")
SlashCmdList.LOOTFILTERFOREVER("")
local win = _G.LootFilterForeverOptions
check(win and win._shown, "/lootfilter opens the window")
local buttons, boxes = {}, {}
for _, f in ipairs(CREATED) do
    if f._kind == "Button" and f._scripts.OnClick then buttons[#buttons + 1] = f end
    if f._kind == "EditBox" then boxes[#boxes + 1] = f end
end
check(#buttons == 17 and #boxes == 3, "17 clickable controls and 3 price boxes")
-- buttons[1] is the Blizzard Settings page button, created at ADDON_LOADED.
local B = { page = buttons[1], own = buttons[2], enabled = buttons[3],
            q = { [0] = buttons[4], buttons[5], buttons[6], buttons[7], buttons[8] },
            useValue = buttons[9], mats = buttons[10], mageScrolls = buttons[11], waylaidCrates = buttons[12],
            stack = buttons[13], close = buttons[14], report = buttons[15], destroy = buttons[16], clear = buttons[17] }
check(boxes[1]._text == "0" and boxes[2]._text == "10" and boxes[3]._text == "0", "price shows 0g 10s 0c")
check(B.mageScrolls._alpha == 1, "mage scrolls check box is bright for a mage")
PLAYER_CLASS = "WARRIOR"; B.mats:Click(); B.mats:Click()
check(B.mageScrolls._alpha == 0.4, "mage scrolls check box is dimmed for other classes")
PLAYER_CLASS = "MAGE"
B.q[1]:Click(); check(LootFilterForeverDB.minQuality == 1, "quality button: Common")
B.q[3]:Click(); check(LootFilterForeverDB.minQuality == 3, "quality button: Rare")
for _, key in ipairs({ "useValue", "mats", "mageScrolls", "waylaidCrates", "stack", "close", "report" }) do
    B[key]:Click(); local off = LootFilterForeverDB[key] == false
    B[key]:Click(); check(off and LootFilterForeverDB[key] == true, "checkbox toggles " .. key)
end
B.destroy:Click(); local destroyOn = LootFilterForeverDB.destroy == true
B.destroy:Click(); check(destroyOn and LootFilterForeverDB.destroy == false, "checkbox toggles destroy")
boxes[1]:SetText("1"); boxes[2]:SetText("5"); boxes[3]:SetText("7"); boxes[1]:SetFocus(); boxes[1]:ClearFocus()
check(LootFilterForeverDB.unitPrice == 10507, "1g 5s 7c commits as 10507 copper")
boxes[2]:SetText("150"); boxes[2]:SetFocus(); boxes[2]:ClearFocus()
check(LootFilterForeverDB.unitPrice == 19907 and boxes[2]._text == "99", "silver is clamped to 99")
boxes[1]:SetText(""); boxes[2]:SetText(""); boxes[3]:SetText(""); boxes[3]:SetFocus(); boxes[3]:ClearFocus()
check(LootFilterForeverDB.unitPrice == 0 and boxes[1]._text == "0", "empty fields commit as 0")
B.enabled:Click()
check(LootFilterForeverDB.enabled == false and CVARS.autoLootDefault == "1", "disabling restores game auto loot")
B.enabled:Click()
check(LootFilterForeverDB.enabled == true and CVARS.autoLootDefault == "0", "enabling turns it off again")
SlashCmdList.LOOTFILTERFOREVER("add 104"); SlashCmdList.LOOTFILTERFOREVER("ignore 105")
check(next(LootFilterForeverDB.always) ~= nil and next(LootFilterForeverDB.never) ~= nil, "lists filled from slash commands")
B.clear:Click()
check(next(LootFilterForeverDB.always) == nil and next(LootFilterForeverDB.never) == nil, "Clear empties both lists")
win._shown = false
B.page:Click()
check(not win._shown, "Blizzard Settings page button waits for the next frame")
runTimers()
check(win._shown, "Blizzard Settings page button opens the window")
check(not pcall(function() win:SetTexure("x") end), "an unknown widget method is an error in the stubs")

-------------------------------------------------------------------------------
section("slash commands")
SlashCmdList.LOOTFILTERFOREVER("value 0,05")
check(LootFilterForeverDB.unitPrice == 5 and boxes[3]._text == "5", "value accepts a comma and refreshes the window")
SlashCmdList.LOOTFILTERFOREVER("quality 2")
check(LootFilterForeverDB.minQuality == 2, "quality 2")
SlashCmdList.LOOTFILTERFOREVER("quality 9")
check(LootFilterForeverDB.minQuality == 2, "out-of-range quality rejected")
SlashCmdList.LOOTFILTERFOREVER("add |cffffffff|Hitem:101::|h[Broken Fang]|h|r")
check(LootFilterForeverDB.always[101] == "|cffffffff|Hitem:101::|h[Broken Fang]|h|r", "add stores the full coloured link")
SlashCmdList.LOOTFILTERFOREVER("ignore 101")
check(LootFilterForeverDB.never[101] ~= nil and LootFilterForeverDB.always[101] == nil, "ignore moves an item between lists")
SlashCmdList.LOOTFILTERFOREVER("forget 101")
check(LootFilterForeverDB.never[101] == nil, "forget removes it")
wipe(LOG)
SlashCmdList.LOOTFILTERFOREVER("help")
local status = chatLine("Берёт")
check(status and status:find("зелёные|r и выше", 1, true) and not status:find("Зелёные", 1, true),
      "status uses the lowercase Cyrillic quality name")
check(status:find("свитки мага", 1, true), "status lists mage scrolls for a mage")
check(status:find("перехваченные ящики", 1, true), "status lists Waylaid Crates")
SlashCmdList.LOOTFILTERFOREVER("off")
check(CVARS.autoLootDefault == "1", "off restores game auto loot")
wipe(LOG); loot()
check(count("LOOT") == 0, "disabled: nothing looted")
closeLoot()
SlashCmdList.LOOTFILTERFOREVER("on")
check(CVARS.autoLootDefault == "0", "on turns game auto loot off again")

-------------------------------------------------------------------------------
section("destroy mode: the corpse is emptied, junk is queued once its slot clears")
LootFilterForeverDB.destroy, LootFilterForeverDB.minQuality, LootFilterForeverDB.unitPrice = true, 3, 1000
LootFilterForeverDB.never[103] = "Linen Cloth"
BAGS = {}
local createdBeforeDestroy = #CREATED
local function destroyButton()
    for i = createdBeforeDestroy + 1, #CREATED do
        if CREATED[i]._kind == "Button" then return CREATED[i] end
    end
end
local function lootOrder()
    local slots = {}
    for _, l in ipairs(LOG) do if l:find("^LOOT ") then slots[#slots + 1] = l:sub(6) end end
    return table.concat(slots, " ")
end
corpse({
    { type = 1, id = 105, name = "Ornate Goblet", q = 0 },
    { type = 1, id = 101, name = "Broken Fang", q = 0, qty = 2 },
    { type = 1, id = 102, name = "Green Bracers", q = 2 },
    { type = 1, id = 103, name = "Linen Cloth", q = 1, qty = 3 },
    { type = 1, id = 106, name = "Locked Thing", q = 3, locked = true },
    { type = 2 },
})
loot()
check(lootOrder() == "6 1 4 3 2", "takes all but the locked slot: wanted ones first, then junk, each from the top")
check(chatLine("оставлено") == nil, "no report: nothing is left on the corpse")
fire("LOOT_OPENED", false)
for _, s in ipairs({ 6, 1, 3 }) do fire("LOOT_SLOT_CLEARED", s) end
check(destroyButton() == nil, "wanted slots and a green reject queue nothing, so no button yet")
fire("LOOT_SLOT_CLEARED", 4)
local btn = destroyButton()
check(btn and btn._shown and btn._text:find("Linen Cloth%]|h|r×3"), "white never-list item queued once its slot clears")
check(not has("CLOSE"), "window stays open while a junk slot has not cleared (full bags)")
closeLoot()

section("destroy mode: one record per item, a queued item skips stack fill")
BAGS = { [0] = { [1] = { 103, 3 }, [2] = { 105, 1 }, [3] = { 102, 1 } } }
corpse({ { type = 1, id = 101, name = "Broken Fang", q = 0, qty = 2 }, { type = 1, id = 103, name = "Linen Cloth", q = 1, qty = 2 } })
loot(); fire("LOOT_OPENED", false); fire("LOOT_SLOT_CLEARED", 2); fire("LOOT_SLOT_CLEARED", 1)
check(count("CLOSE") == 1, "closes once the junk slots have cleared too")
check(btn._text:find("Linen Cloth%]|h|r×5"), "the same item from two corpses adds up in one record")
closeLoot()
BAGS[0][1], BAGS[0][4] = { 103, 5 }, { 101, 2 }
corpse({ { type = 1, id = 101, name = "Broken Fang", q = 0, qty = 1 } })
loot(); fire("LOOT_OPENED", false); fire("LOOT_SLOT_CLEARED", 1); closeLoot()

section("destroy button: one stack per click")
BAGS = { [0] = { [1] = { 103, 7 }, [2] = { 105, 1 }, [4] = { 101, 2 } }, [1] = { [1] = { 101, 1 } } }
btn:Click()
check(has("SPLIT 0 1 5") and has("DELETE 103x5") and BAGS[0][1][2] == 2, "stack holds the player's own too: exactly the queued 5 are split off")
check(btn._text:find("Broken Fang%]|h|r×3"), "the fang that fit a partial stack was queued, not taken as wanted")
wipe(LOG); btn:Click()
check(has("PICKUP 1 1") and has("DELETE 101x1") and count("DELETE") == 1, "a stack within the record is picked up whole, one destroy per click")
check(btn._shown and btn._text:find("Broken Fang%]|h|r×2"), "the record goes down by the stack")
wipe(LOG); btn:Click()
check(has("PICKUP 0 4") and has("DELETE 101x2") and not btn._shown, "queue empty: button hidden")

section("destroy button: missing item, wrong item on the cursor, right-click, drag")
BAGS = {}
corpse({ { type = 1, id = 109, name = "Grey Pebble", q = 0 }, { type = 1, id = 104, name = "White Sword", q = 1 },
         { type = 1, id = 108, name = "Bread", q = 1, qty = 5 } })
loot(); fire("LOOT_OPENED", false); for s = 1, 3 do fire("LOOT_SLOT_CLEARED", s) end; closeLoot()
BAGS = { [0] = { [1] = { 104, 1 }, [2] = { 108, 5 } } }
wipe(LOG); btn:Click()
check(count("PICKUP") + count("SPLIT") + count("DELETE") == 0 and btn._text:find("White Sword"),
      "item no longer in the bags: record dropped, nothing destroyed")
PICKUP_GIVES_ITEM = 999
btn:Click()
PICKUP_GIVES_ITEM = nil
check(has("PICKUP 0 1") and count("DELETE") == 0 and CURSOR == nil, "another item on the cursor: nothing destroyed, cursor cleared")
check(btn._text:find("White Sword"), "the record stays for another try")
btn:Click("RightButton")
check(count("DELETE") == 0 and BAGS[0][1] ~= nil and btn._text:find("Bread%]|h|r×5"), "right-click drops the record and keeps the item")
btn._scripts.OnDragStart(btn)
btn:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 50, -60)
btn._scripts.OnDragStop(btn)
local pos = LootFilterForeverDB.destroyPos
check(pos and pos[1] == "TOPLEFT" and pos[2] == "TOPLEFT" and pos[3] == 50 and pos[4] == -60, "dragging saves the button position")

section("destroy mode: Shift, Ctrl, switching it off")
corpse({ { type = 1, id = 101, name = "Broken Fang", q = 0 } })
BAGS = {}
SHIFT = true
wipe(LOG); fire("LOOT_READY", true); fire("LOOT_OPENED", true); fire("LOOT_SLOT_CLEARED", 1)
closeLoot(); SHIFT = false; CTRL = true
loot(); fire("LOOT_OPENED", false); fire("LOOT_SLOT_CLEARED", 1)
closeLoot(); CTRL = false
check(count("LOOT") == 0, "Shift and Ctrl: the addon takes nothing")
btn:Click("RightButton")
check(not btn._shown, "Shift and Ctrl queue nothing")
loot(); fire("LOOT_OPENED", false); fire("LOOT_SLOT_CLEARED", 1); closeLoot()
check(btn._shown, "queued again by a filtered loot")
B.destroy:Click()
check(LootFilterForeverDB.destroy == false and not btn._shown, "switching the mode off empties the queue and hides the button")
wipe(LOG); loot()
check(count("LOOT") == 0 and chatLine("оставлено") ~= nil, "mode off: junk stays on the corpse and is reported")
closeLoot(); LootFilterForeverDB.never[103] = nil

-------------------------------------------------------------------------------
section("own settings: the first tick copies the shared settings")
local shared, char = LootFilterForeverDB, LootFilterForeverCharDB
check(not char.own and char.settings == nil, "nothing is copied until the check box is ticked")
B.own:Click()
local own = char.settings
check(char.own == true and own ~= nil and own ~= shared and own.unitPrice == 1000 and own.minQuality == 3,
      "ticking gives the character its own copy of the shared settings")
check(own.always ~= shared.always and own.never ~= shared.never and own.destroyPos ~= shared.destroyPos and own.destroyPos[3] == 50,
      "the lists and the button position are copied, not shared")
SlashCmdList.LOOTFILTERFOREVER("value 100")
check(own.unitPrice == 10000 and shared.unitPrice == 1000 and boxes[1]._text == "1",
      "a price set on this character leaves the shared one alone")
SlashCmdList.LOOTFILTERFOREVER("ignore 104")
check(own.never[104] ~= nil and next(shared.never) == nil, "a list change stays with the character")
B.mats:Click()
check(own.mats == false and shared.mats == true, "window controls change the character's copy")
B.mats:Click()
corpse({ { type = 1, id = 105, name = "Ornate Goblet", q = 0 } })
wipe(LOG); loot()
check(count("LOOT") == 0, "own threshold of 1g: a goblet worth 90s is left")
closeLoot()
wipe(LOG); SlashCmdList.LOOTFILTERFOREVER("help")
check(chatLine("свои настройки персонажа") ~= nil, "status says the character's own settings are in effect")

section("own settings: unticking returns to the shared settings and keeps the copy")
B.own:Click()
check(not char.own and char.settings == own, "the copy is kept")
check(boxes[1]._text == "0" and boxes[2]._text == "10", "the window shows the shared price again")
wipe(LOG); loot()
check(has("LOOT 1"), "shared threshold of 10s: the goblet is taken")
closeLoot()
wipe(LOG); SlashCmdList.LOOTFILTERFOREVER("help")
check(chatLine("свои настройки персонажа") == nil, "status does not mention own settings")
B.own:Click()
check(char.own == true and char.settings == own and boxes[1]._text == "1", "ticking again brings the same copy back")

section("own settings: switching to settings without destroy mode empties the destroy queue")
shared.destroy = true
B.own:Click()
corpse({ { type = 1, id = 101, name = "Broken Fang", q = 0 } })
loot(); fire("LOOT_OPENED", false); fire("LOOT_SLOT_CLEARED", 1); closeLoot()
check(btn._shown, "junk queued under the shared settings")
B.own:Click()
check(not btn._shown, "own settings have the mode off: the queue is emptied and the button hidden")
shared.destroy = false

section("own settings: the filter switch belongs to the settings, the Auto Loot debt to the character")
SlashCmdList.LOOTFILTERFOREVER("off")
check(own.enabled == false and shared.enabled == true, "off switches the filter off for this character only")
check(CVARS.autoLootDefault == "1" and char.turnedOffAutoLoot == nil and own.turnedOffAutoLoot == nil,
      "its Auto Loot is restored and the debt is cleared")
B.own:Click()
check(CVARS.autoLootDefault == "0" and char.turnedOffAutoLoot == true,
      "back on shared settings with the filter on: Auto Loot goes off again")
B.own:Click()
check(CVARS.autoLootDefault == "1" and char.turnedOffAutoLoot == nil,
      "on own settings with the filter off: Auto Loot is restored")
B.own:Click()
CVARS.autoLootDefault, char.turnedOffAutoLoot = "0", nil
B.own:Click()
check(CVARS.autoLootDefault == "0", "no debt: switching to settings with the filter off does not turn Auto Loot on")

section("own settings: another character uses the shared settings")
local savedA = {}
for k, v in pairs(char) do savedA[k] = v end
wipe(char)
fire("ADDON_LOADED", "LootFilterForever"); fire("PLAYER_LOGIN")
check(LootFilterForeverCharDB == char and not char.own and char.settings == nil,
      "a character without saved data starts on the shared settings")
SlashCmdList.LOOTFILTERFOREVER("value 5")
check(shared.unitPrice == 500 and own.unitPrice == 10000, "its changes go to the shared settings, not to the first character's copy")
SlashCmdList.LOOTFILTERFOREVER("off")
check(shared.enabled == false and CVARS.autoLootDefault == "0", "it never had Auto Loot: switching the filter off does not turn it on")
SlashCmdList.LOOTFILTERFOREVER("on")

section("own settings: back on the first character")
savedA.settings.report, savedA.settings.mats = nil, false
wipe(char)
for k, v in pairs(savedA) do char[k] = v end
fire("ADDON_LOADED", "LootFilterForever")
check(own.report == true and own.mats == false, "a default added later reaches the character's copy, set values stay")
SlashCmdList.LOOTFILTERFOREVER("quality 1")
check(own.minQuality == 1 and shared.minQuality == 3, "its own settings are in effect again")

section("upgrade from 1.5.0: the account-wide Auto Loot debt goes to the first character")
wipe(char); shared.turnedOffAutoLoot = true
fire("ADDON_LOADED", "LootFilterForever")
check(char.turnedOffAutoLoot == true and shared.turnedOffAutoLoot == nil,
      "the first character to load takes the debt, the shared key is cleared")
SlashCmdList.LOOTFILTERFOREVER("off")
check(CVARS.autoLootDefault == "1", "switching the filter off on it restores Auto Loot")
SlashCmdList.LOOTFILTERFOREVER("on")
wipe(char)
fire("ADDON_LOADED", "LootFilterForever")
check(char.turnedOffAutoLoot == nil, "the next character gets none")
SlashCmdList.LOOTFILTERFOREVER("off")
check(CVARS.autoLootDefault == "0", "so switching the filter off does not turn its Auto Loot on")

-------------------------------------------------------------------------------
section("locale: every string is translated")
local src = assert(io.open(ADDON_FILE)):read("*a")
local translated, used, missing, unused = {}, {}, {}, {}
for key in src:match("local RU = (%b{})"):gmatch('%[(".-")%]%s*=') do translated[key] = true end
for key in src:gmatch('L%[(".-")%]') do used[key] = true end
for key in pairs(used) do if not translated[key] then missing[#missing + 1] = key end end
for key in pairs(translated) do if not used[key] then unused[#unused + 1] = key end end
check(#missing == 0, "every L[...] key has a Russian translation " .. table.concat(missing, " "))
check(#unused == 0, "every Russian translation is used " .. table.concat(unused, " "))
check(not src:gsub("local RU = %b{}", ""):find("[\208\209]"), "no Cyrillic outside the RU table")

section("locale: English client")
LOCALE, EVENTFRAME, LootFilterForeverDB, LootFilterForeverCharDB = "enUS", nil, nil, nil
dofile(ADDON_FILE)
fire("ADDON_LOADED", "LootFilterForever")
CVARS.autoLootDefault = "1"
fire("PLAYER_LOGIN")
check(chatLine("turned off the game's Auto Loot") ~= nil, "login notice in English")
SlashCmdList.LOOTFILTERFOREVER("help")
status = chatLine("Takes:")
check(status and status:find("uncommon|r and above", 1, true), "status in English with the lowercase quality name")

print(string.format("\nALL %d CHECKS PASSED", passed))
