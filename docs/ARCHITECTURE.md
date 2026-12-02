# LootFilter Forever architecture

LootFilter Forever is a single Lua file, `LootFilterForever/LootFilterForever.lua`, with no libraries. It is laid out top to
bottom as:

1. the Russian translations (`RU`) and the locale lookup `L`
2. defaults and lookup tables
3. state for the open loot window
4. the loot decision (`Decide`, `StackRoom`)
5. the loot window handling (`HandleLoot`, `TryClose`)
6. the Auto Loot setting (`SyncAutoLootCVar`), the conflict warning and the switch between shared
   and own settings (`ApplyOwnSettings`)
7. the settings window
8. the destroy queue and its button
9. slash commands
10. the event frame

## Localization

Every user-facing string is written in English as a key into `L`: `L["Filter enabled"]`. `L` is the
`RU` table when `GetLocale() == "ruRU"`, otherwise an empty table; a metatable returns the key
itself for any missing entry, so English needs no table of its own. Strings with values use
`L["take by quality: %s and above"]:format(...)`, so word order can differ per language.

Quality names have two key sets: `Poor`…`Epic` for the window buttons and `poor`…`epic` for chat,
because `string.lower` cannot lowercase Cyrillic.

The TOC carries an English `## Notes` and a Russian `## Notes-ruRU`. The addon list icon is
`## IconTexture: Interface\AddOns\LootFilterForever\icon`, which points at `icon.tga` (64×64,
32-bit uncompressed TGA); the settings window shows the same texture next to its title.

## Event flow

| Event | Handler |
| --- | --- |
| `ADDON_LOADED` (`arg1 == "LootFilterForever"`) | Create or migrate `LootFilterForeverDB` and `LootFilterForeverCharDB`, fill missing defaults, point `db` at the settings in effect. Register the Blizzard Settings page. |
| `PLAYER_LOGIN` | `SyncAutoLootCVar(true)`, then `WarnConflicts()`. The warning covers EllesmereUI Quick Loot, and the old LootSieve addon still being loaded. |
| `LOOT_READY` | `HandleLoot(autoLoot)`. |
| `LOOT_OPENED` | `HandleLoot(autoLoot)` (no-op if already handled), set `opened`, `TryClose()`. |
| `LOOT_SLOT_CLEARED` | If the slot was one we asked for, decrement `npending`; if it was junk taken in destroy mode, queue it (`Doom`); then `TryClose()`. |
| `LOOT_CLOSED` | Reset per-window state: `handled`, `managing`, `opened`, `pending`, `npending`. |

Both `LOOT_READY` and `LOOT_OPENED` call `HandleLoot`, guarded by `handled`, so the filter runs
exactly once per window whichever event arrives first.

## Handling one loot window

`HandleLoot(autoLoot)`:

1. Returns without touching anything (and without setting `managing`) when any of these hold:
   - the addon is disabled;
   - the client is auto-looting (`autoLoot == true`, i.e. Shift held with Auto Loot off);
   - Shift is down;
   - Ctrl is down.
2. Clears `pending` and `roomCache`, then runs `Decide(slot)` on every slot.
   - `true`: the slot is added to `pending` as `true` and counted in `npending`.
   - `false` with `destroy` on: the slot is added to `pending` as a record (`id`, `count`, `label`,
     `quality`) and counted in `npending`.
   - `false` with `destroy` off: the item's link is added to the skipped list.
   - `nil`: the slot is ignored silently.
3. Calls `LootSlot` for each wanted slot, **highest index first**, synchronously; then, in a
   second pass, the same for each junk record. With nearly full bags the room goes to wanted loot.
4. Prints the skipped list if `report` is on. In destroy mode it is empty: nothing is left.
5. Calls `TryClose()`.

`TryClose()` calls `CloseLoot()` only when all of these hold:

- `managing`: this window is under our control;
- `opened`: `LOOT_OPENED` has fired, so the frame exists;
- `close` is on;
- `npending <= 0`.

So the window:

- stays open while any wanted slot has not cleared, e.g. a bind-on-pickup confirmation, a full
  inventory or a roll;
- closes right after `LOOT_OPENED` when nothing was wanted;
- closes as soon as the last wanted slot clears.

When everything on the corpse was taken, the client closes the window by itself.

## Decision order (`Decide`)

The first matching rule wins:

| # | Condition | Result |
| --- | --- | --- |
| 1 | Slot type is Money or Currency | take |
| 2 | Slot type is not Item | ignore (`nil`) |
| 3 | `locked` from `GetLootSlotInfo` (rolls, other players' quest items) | ignore (`nil`) |
| 4 | item ID in `db.never` | leave |
| 5 | item ID in `db.always` | take |
| 6 | `isQuestItem`, `questID`, or class Questitem (12), Container (1) or Key (13) | take |
| 7 | `db.mageScrolls`, item ID in `MAGE_SCROLLS`, and the character is a mage | take |
| 8 | `db.waylaidCrates` and item ID in `WAYLAID_CRATES` | take |
| 9 | `quality >= db.minQuality` | take |
| 10 | `db.mats` and class Tradegoods (7), Recipe (9), Gem (3) or Reagent (5) | take |
| 11 | `db.useValue` and the vendor price is unknown (item not cached) | take (safe default) |
| 12 | `db.useValue` and vendor price per unit `>= db.unitPrice` | take |
| 13 | `db.stack`, the item is not in the destroy queue, and `StackRoom(itemID) >= quantity` | take; the room is reduced by `quantity` |
| 14 | otherwise | leave |

Class IDs come from `Enum.ItemClass`, with the numeric fallbacks above.

"Leave" returns `false, label, quantity, itemID, quality`; destroy mode needs the last two. An item
waiting in the destroy queue skips the stack rule: its stack in the bags is junk, and the next drop
of it would otherwise be taken as wanted and leave a tail that is never destroyed.

`MAGE_SCROLLS` maps the item IDs of the 17 unidentified mage scrolls ("Scroll: CWAL" and the like) to
their English names. 13 reuse Season of Discovery IDs (211xxx, 213xxx); 4 are Forever-only
(281015–281018). Matching by ID keeps the rule independent of the client language. The class check
is `select(2, UnitClass("player")) == "MAGE"`, made on every decision.

`WAYLAID_CRATES` maps the item IDs of the 31 Waylaid Crates to their English names: the base
"Waylaid Crate" 248549 and the labelled crates 248682–248699 (gathered goods, white) and
248702–248713 (crafted goods, green). 248700 and 248701 do not exist, so the table lists IDs, not a
range. The green crates are in the table too, so the check box covers every crate at any quality
threshold. With the check box off, there is just no crate rule: the green crates still pass the
quality rule, and any crate passes the price rule at a threshold of 0.

Vendor price is field 11 of `C_Item.GetItemInfo`. Maximum stack size is field 8.

### Stack fill (`StackRoom`)

`StackRoom(itemID)` returns the free room in the partial stacks of that item already in the bags:

- It scans bags `0 .. NUM_TOTAL_EQUIPPED_BAG_SLOTS` (fallback `NUM_BAG_SLOTS`, then 4). The range
  includes the reagent bag where the client has one.
- It reads `C_Container.GetContainerItemInfo(bag, slot).itemID` and `.stackCount`.
- It sums `maxStack - stackCount` over every stack of that item below the maximum. Items with a
  maximum stack of 1 have no room.
- The result is cached per loot window in `roomCache` and reduced as slots are claimed. Two slots of
  the same item on one corpse cannot both claim the same room.

An item is taken only when its **whole** quantity fits. Partial overflow would need a new slot, so
it is left.

## Destroy queue and button

A corpse can be skinned only once it is empty. With `db.destroy` on, junk is taken too and queued
for destruction. The client allows `DeleteCursorItem()` only on a hardware event, one call per key
press or click, and never from `/run` or macros, so destruction waits for a click on a button.

- **Queue:** `doomed`, a local array of records `{ id, count, label }`, oldest first. It is not
  saved: after `/reload` it is empty and the items stay in the bags.
- **What gets queued:** a junk slot is queued by `Doom()` only after its `LOOT_SLOT_CLEARED`, and
  only with an item ID and `quality <= MAX_DESTROY_QUALITY` (1, common). Green and better junk is
  taken and stays in the bags. A slot that never clears (full bags) is never queued. Records of the
  same item add up their counts.
- **Button:** built on the first queue entry by `BuildDestroyButton()`: `UIPanelButtonTemplate`, no
  global name, parented to `UIParent`. `UpdateDestroyButton()` shows it with the first record
  ("Destroy [item]×N") while the queue is not empty and hides it otherwise. It can be dragged; the
  place is saved in `db.destroyPos` as `{ point, relativePoint, x, y }`.
- **Left-click (`DestroyNext()`):** finds the smallest stack of the first record's item in bags
  `0 .. LAST_BAG`. If none is left, the record is dropped. Otherwise it clears the cursor, picks the
  whole stack up (`C_Container.PickupContainerItem`) when it is not larger than the record, or
  splits off exactly the record's count (`C_Container.SplitContainerItem`), checks with
  `GetCursorInfo()` that the item on the cursor is that item, then calls `DeleteCursorItem()` once
  and lowers the record by the amount destroyed. Any other item on the cursor is put back with
  `ClearCursor()` and nothing is destroyed.
- **Right-click:** drops the first record; the item stays in the bags.
- **Switching the check box off** empties the queue and hides the button, so the addon behaves as
  without the mode.

## Auto Loot setting

The game setting `autoLootDefault` must be off. Otherwise the client loots every slot before
`LOOT_READY` handlers can choose, and `LOOT_READY` reports `autoLoot == true`, so the addon steps
aside.

`SyncAutoLootCVar(announce)` runs at login, whenever the addon is switched on or off, and when the
character switches between the shared settings and its own:

- **Enabled, and `autoLootDefault` is on:** sets it to `0` and records
  `char.turnedOffAutoLoot = true`. Prints a notice when `announce` is set.
- **Disabled, and `char.turnedOffAutoLoot` is set:** restores `autoLootDefault` to `1` and clears the
  flag. Disabling never turns on Auto Loot for a player who had it off before installing.

"Enabled" is `db.enabled` of the settings in effect. The flag is not a setting: it lives in the
per-character data (`char` is `LootFilterForeverCharDB`) whichever settings are in effect, because
retail clients store `autoLootDefault` per character. That scope is not yet confirmed on the Forever
client. If it were account-wide there, a character that did not switch Auto Loot off itself would
not get it back when the filter is disabled.

Turning Auto Loot back on in the game settings mid-session disables filtering until the next login
or toggle. Re-checking on `CVAR_UPDATE` is an open idea.

## Saved variables

The TOC declares two variables:

- `LootFilterForeverDB` (`## SavedVariables`, account-wide): the settings shared by all characters.
- `LootFilterForeverCharDB` (`## SavedVariablesPerCharacter`): per-character data.

`db` points at the settings in effect: `LootFilterForeverCharDB.settings` when
`LootFilterForeverCharDB.own` is set, otherwise `LootFilterForeverDB`. The rules, the window and the
slash commands read and write through `db`.

Settings keys, the same in the shared settings and in a character's copy:

| Key | Type | Default | Meaning |
| --- | --- | --- | --- |
| `enabled` | boolean | `true` | filter on/off |
| `minQuality` | number 0–4 | `2` | take items of this quality and above |
| `useValue` | boolean | `true` | price rule on/off |
| `unitPrice` | number (copper) | `1000` | per-unit vendor price threshold |
| `mats` | boolean | `true` | take profession materials |
| `mageScrolls` | boolean | `true` | take unidentified mage scrolls; applies to mages only |
| `waylaidCrates` | boolean | `true` | take Waylaid Crates |
| `stack` | boolean | `true` | take items that fit existing partial stacks |
| `close` | boolean | `true` | close the loot window when done |
| `report` | boolean | `true` | print skipped items in chat |
| `destroy` | boolean | `false` | take junk too and queue grey and white junk for the destroy button |
| `destroyPos` | table / nil | nil | destroy button position `{ point, relativePoint, x, y }`; set on drag |
| `always` | table `itemID → link` | `{}` | always take |
| `never` | table `itemID → link` | `{}` | never take |

The list values are display strings: the item link if known, else `"item <id>"`. Only the keys
matter for filtering.

Per-character data in `LootFilterForeverCharDB`:

| Key | Type | Meaning |
| --- | --- | --- |
| `own` | boolean / nil | this character uses its own settings |
| `settings` | table / nil | the character's copy of the settings; kept when `own` is switched off |
| `turnedOffAutoLoot` | boolean / nil | we switched this character's `autoLootDefault` off and owe a restore |

### Own settings (`ApplyOwnSettings`)

The *Own settings for this character* check box toggles `own` and calls `ApplyOwnSettings()`:

- On the first tick it creates `settings` as a deep copy of the shared settings (`Copy`), so the
  lists and `destroyPos` are separate tables. Later ticks reuse the existing copy.
- It points `db` at the settings now in effect.
- It calls `SyncAutoLootCVar(false)`, because `enabled` may differ between the two.
- It empties the destroy queue and hides the button when the settings now in effect have `destroy`
  off, as switching that check box off does.

### Migration

Version 1.0 stored a per-stack threshold in `minValue`. On load it is set to `nil`, and `unitPrice`
takes its default.

Version 1.5.0 kept `turnedOffAutoLoot` in `LootFilterForeverDB`. On load the character logging in
takes it over into its own data and the shared key is cleared, so only the first character after
the update inherits it.

To add a key, give it a default in `DEFAULTS`. `FillDefaults` runs on load for the shared settings
and for the character's copy, and fills only keys that are `nil`, so existing choices survive.

## Settings window

The window is built lazily the first time it is opened.

- **Frame:** global name `LootFilterForeverOptions`. It is in `UISpecialFrames` (Esc closes it), movable,
  clamped, strata `DIALOG`.
- **Look:** flat dark panels with 1 px borders, drawn with `BackdropTemplate` and the
  `Interface\Buttons\WHITE8X8` texture. The accent colour is `ACCENT = {0.05, 0.82, 0.62}`, the teal
  that EllesmereUI uses.
- **Own settings:** the first check box. `Checkbox` takes an optional `store` table; this one
  passes the per-character data, so it toggles `own` there instead of a key in `db`.
- **Controls:** check boxes are custom `Button` + texture widgets, not `UICheckButtonTemplate`.
  Quality buttons are five backdrop buttons. Price inputs are three `EditBox` frames with
  `SetNumeric(true)`.
- **Mage scrolls:** the check box is dimmed (alpha 0.4) on a non-mage character, like the price row
  when the price rule is off. It still toggles the setting.
- **Price input:** the value is committed in `OnEditFocusLost` (Enter, Esc, Tab or a click elsewhere
  all end up there). Silver and copper are clamped to 99, and empty fields count as 0. Tab cycles
  through the three boxes.
- **Refresh:** every control registers a refresher closure in `refreshers`. `Refresh()` runs them
  all; it is a no-op until the window exists. Any setting change, from the window or a slash command,
  calls `Refresh()`.
- **Height:** computed from the running `y` offset after layout.
- **Blizzard Settings entry:** `RegisterBlizzardPage()` registers a canvas category with one button.
  The button hides `SettingsPanel` and opens our window on the next frame, the same pattern
  EllesmereUI uses on this client.

## Slash commands

`SLASH_LOOTFILTERFOREVER1 = "/lootfilter"`, `SLASH_LOOTFILTERFOREVER2 = "/lf"`. The handler splits the input into a
command and an argument.

- Item arguments accept a full link (`|c…|Hitem:ID…|h[Name]|h|r`), a bare `|H…|h…|h` link, or a
  numeric ID.
- `value` accepts a comma or a dot as the decimal separator.

After every successful command the window is refreshed.

## Tests

`tests/wow_stubs.lua` stubs the client:

- **Loot and items:** loot slots, item info and bag contents are plain tables that the cases fill
  (`SLOTS`, `ITEMS`, `BAGS`).
- **Side effects:** `LootSlot`, `CloseLoot`, `SetCVar` and chat output are appended to `LOG`.
- **Cursor:** `PickupContainerItem` and `SplitContainerItem` put a bag item on `CURSOR` and log
  `PICKUP`/`SPLIT`; `DeleteCursorItem` logs `DELETE` and removes the amount from `BAGS`.
  `PICKUP_GIVES_ITEM` puts a different item on the cursor.
- **Frames:** generic mocks that accept any method call. `CreateFrame` raises an error for any
  template other than `BackdropTemplate`, `UIPanelButtonTemplate` and `UIPanelCloseButton`, the ones
  verified on the WoW Forever client. `SetBackdrop` errors unless the frame used `BackdropTemplate`.

`GetLocale()` returns the `LOCALE` global, `"ruRU"` by default.

`tests/cases.lua` loads the addon once and runs 135 checks in order; only the last section loads it
again, as an English client. They cover:

- saved-variable migration
- the login Auto Loot notice and conflict warnings
- every decision rule
- window closing
- Shift and Ctrl
- stack fill
- the price toggle
- mage scrolls: taken by a mage, left with the option off, left by other classes, beaten by the
  never list
- Waylaid Crates: a white crate taken, left with the option off, beaten by the never list, taken by
  any class
- every control in the settings window
- the slash commands
- destroy mode: every slot but a locked one taken, wanted first; junk queued only after its slot
  clears and only grey or white; one record per item; a queued item skips stack fill; the button
  splits or picks up, destroys once per click, drops a missing item, refuses a wrong cursor item,
  right-click, drag position; Shift and Ctrl; switching the mode off
- own settings: the first tick copies the shared settings with the lists and the button position;
  changes stay with the character; unticking keeps the copy; a switch to settings without destroy
  mode empties the queue; the filter switch follows the settings while the Auto Loot flag stays
  with the character; another character and back (the per-character table is refilled and
  `ADDON_LOADED` fired again); the 1.5.0 account-wide flag goes to the first character
- the locale table: read from the source file, every `L["..."]` key must have an `RU` entry, every
  `RU` entry must be used, and no Cyrillic may appear outside `RU`
- an English client (`LOCALE = "enUS"`): the login notice and the status line

The simulation cannot catch layout problems, font issues or real client API differences, so check
changes in game as well.
