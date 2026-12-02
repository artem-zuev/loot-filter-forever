# Roadmap

## Open items

In rough priority order:

2. **License.** Pick one (MIT suggested) and add `LICENSE`.
3. **Screenshots** for CurseForge. The logo is `art/logo.png`.
4. **Publish.** Create the CurseForge project and upload; see [CURSEFORGE.md](CURSEFORGE.md).
6. **Feature ideas:**
  - re-sync Auto Loot on `CVAR_UPDATE`;
  - a key binding for the destroy button (`Bindings.xml`), if players ask for one;
  - Alt-click an item (bag or loot window) to add it to the always or never list;
  - show and edit the lists in the window;
  - auction prices as a second price source (`TSM_API`, Auctionator API) if such an addon is
    confirmed on Forever. Not yet: TSM support there is unconfirmed, the auction addons are
    scattered (Auctioneer (Forever), auxForever, MarketSync…), and without fresh scans the take/leave
    decision would vary.

## Known limitations

- Filtering stops if Auto Loot is switched back on mid-session in the game options. It resumes at
  the next login or addon toggle.
- The loot window stays open when a wanted slot cannot be looted: a bind-on-pickup confirmation, a
  full inventory, or a roll. This is by design.
- Locked slots (rolls, other players' quest items) are neither taken nor reported.
- With the price rule on, items whose info is not cached yet are taken (safe default).
- Prices are vendor sell prices only, with no auction data.
- The lists can only be edited with slash commands; the window shows counts and a Clear button.
- `/lf` may clash with another addon's command; `/lootfilter` is the primary one.
- The destroy button destroys one stack per click: the client allows `DeleteCursorItem()` only on a
  key press or click, so junk cannot be destroyed automatically or all at once.
- The destroy queue is not saved: after `/reload` or a relog, queued junk stays in the bags.
- In destroy mode with full bags, junk stays on the corpse and the window stays open; destroying a
  queued stack frees room.
- After the update from 1.5.0 only the first character to log in gets Auto Loot back when the filter
  is disabled; on the others it is turned on in the game options.
- The Auto Loot flag is kept per character because retail clients store `autoLootDefault` per
  character. This is not yet confirmed in game on Forever (`C_CVar.GetCVarInfo("autoLootDefault")`).
