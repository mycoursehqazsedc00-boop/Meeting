# Meeting (Patched for WoW 1.12 / Turtle WoW)

> A group-finder / LFG assistant for Vanilla WoW 1.12.x and Turtle WoW that broadcasts and browses group listings over a shared addon channel (`LFT`) and passively detects LFG/LFM messages in chat.

## Client Mods & Optional Addons Used

| Mod / Addon | Purpose in this addon | Required? |
|---|---|---|
| **[ClassicAPI](https://github.com/brues-code/ClassicAPI)** | Uses `GetAverageItemLevel()` for applicant item level; `C_PlayerCache.GetPlayerInfoByName`, `GetCurrentChatGUID`, and `GetPlayerInfoByGUID` for cross-faction class colors; `C_QuestLog.GetTitleForQuestID` for English quest-link localization; `IsInIMECompositionMode()` for instant search input; and `FlashClientIcon(true)` + `IsChatAFK()` for applicant alerts. Falls back cleanly when absent. | Optional |
| **[Nampower](https://github.com/brues-code/nampower)** | Uses `GetEquippedItems("player")` + `GetItemLevel()` as an applicant item-level fallback, and `GetEquippedItems(guid)` for Cross-Faction Live Gear Peek (avg ilvl + enchant count) on applicant tooltips in `Manage`. | Optional |
| **[UnitXP SP3](https://codeberg.org/konaka/UnitXP_SP3)** | Calls `UnitXP("notify", "taskbarIcon")` (5s cooldown) when a new applicant applies to your group while alt-tabbed. | Optional |
| **[WoWTranslate](https://github.com/mycoursehqazsedc00-boop/WoWTranslate)** (Hub v3 fork) | Uses single-pass `WoWTranslate_ResolveOrQueue`, `WoWTranslate_LookupSync`, `WoWTranslate_ReconstructMessage`, `"LOW"` priority queue with `dedup_attached` callback fan-out, and `ON_TRANSLATED` push updates with Hub v3.4 `templateKey` sibling fan-out. | Optional |
| **[DifficultBulletinBoard (DBB2)](https://github.com/mycoursehqazsedc00-boop/DifficultBulletinBoard)** | Shared Blacklist / Block Words synergy (`DBB2.api.IsMessageBlacklisted`) and `Meeting.QuickApply(leaderName)` bridge (`Alt+Click` a leader in DBB2 to open Meeting's Apply prompt directly). | Optional |

No other client DLL mods (SuperWoW, VanillaHelpers, WeirdUtils) are required or called by this addon. Runs on strict Vanilla **Lua 5.0** (`## Interface: 11200`).

---

## Features

- **Group Listings (`Browse` & `Manage`):** Create, edit, and browse listings for Dungeons, Raids, Party Quests, Raid Quests, World Bosses, and other activities, with member count, class composition tooltip, and Hardcore (`HC`) indicator.
- **Multi-Activity & Keyword Filtering:** Filter by a single activity, multiple activities across categories, or live text search (with IME composition handling).
- **Passive Chat Scanning:** Detects LFG/LFM messages and quest links (`|Hquest:...|h`) in `world` / `china` / `lfg` and `hardcore` channels, surfacing listings even from players without the addon.
- **Role-Based Applications:** Apply to listings with Tank / Healer / Damage role selection and an optional note; leaders can accept, decline, or double-click to whisper applicants.
- **Block-Word Filtering:** Filter out unwanted listings by leader name or description via UI (`Block Words`) or `/meeting block` commands.
- **UI Customization:** Resizable main window, movable floating `Meeting` button, minimap button, configurable font size, background opacity, and Blizzard-style borders.
- **Protocol Compatibility:** Fully backward- and forward-compatible with all `Meeting` versions over the shared `LFT` channel.

---

## What Was Added / Improved

### Performance, Matching & Memory Overhaul
- **Zero-leak pooled `C_Timer` scheduler (`Compat.lua`):** Replaced per-call `CreateFrame("Frame")` creation (permanent C++ Frame leak when ClassicAPI is absent) with a single persistent scheduler frame that hides itself when idle and snapshots `timerCount` per frame to prevent same-frame infinite recursion on `C_Timer.After(0, ...)`.
- **`O(textLen)` Integer UTF-8 Prefix Bucket Index (`Message.lua`):** Replaced ~216 linear `string.find` calls per non-matching chat message with a 1–4 byte integer UTF-8 prefix bucket index (`GetLeadUTF8Key` + `nextByte`/`lastByte`/`minLen`), reducing keyword comparisons by `~69×`. Pre-lowercased `Meeting.blockWords` cache and removed duplicate `|Hquest:` / `string.lower` scans.
- **Zero-alloc `SetMathcKeyWords` & hoisted `UpdateList` (`Browser.lua`):** Eliminated per-message `ComputeCodesSignature()` table/sort/concat allocations on cache hits, pre-lowercased all filter keywords, added missing plain-search `1, true` flags in `MatchChatKeywords`, hoisted all 5 per-refresh closures out of `UpdateList`, reused the filtered `activities` array, and short-circuited `MatchTextSearch` using cached `_commentLower` / `_unitLower` / `_nameLower`.
- **`O(1)` activity indices & `0.15s` coalesced UI refresh (`Meeting.lua`):** Added `activitiesByCreator` and bucketed `activitiesByComment` hash maps (kept synchronized across `OnCreate`, `OnMembers`, `DeleteActivity`, 5s expiry ticker, and `ReFilterActivities`), shared a single `ACTIVITY_MT` metatable across all activities (zero per-activity method closures), and coalesced sorting + `FloatFrame`/`CreatorFrame`/`BrowserFrame` redraws into `Meeting.ScheduleUIUpdate()` (`0.15s` debounce).
- **Zero-closure packet split (`Util.lua`):** Replaced closure-allocating `string.gsub` in `string.meetingsplit` with `string.gfind` and localized stdlib functions.

### WoWTranslate Hub v3 Integration
- **Single-pass `WoWTranslate_ResolveOrQueue` (`WoWTranslate.lua`):** Eliminated duplicate `CheckGlossary` + `LookupSync` + 3× `CacheGet` lookups on every visible row. Added bounded (`400`-entry) `commentCache` and `negativeCache` that auto-reset whenever `WoWTranslateDB.incomingToLang` changes.
- **Hyperlink-safe `IsLikelyEnglish` & multilingual targets:** Strips `|c...|H...|h` metadata before computing ASCII ratios so Chinese messages containing item links are never skipped as English, and allows translating English listings when `incomingToLang ~= "en"`.
- **`O(1)` ring-buffer queue & backoff:** Replaced `table.remove(translateQueue, 1)` shifts with a ring-buffer (`qHead`/`qTail`), coalesced `ScheduleFinishTranslateBatch()` (`60+` timers → `1`), skipped translating already-English `info.name`, respected `WoWTranslate_API.GetRateLimitInfo()` on rate limits, and flushed waiters cleanly when the DLL is unavailable.
- **Filtered `ON_TRANSLATED` push updates:** Ignores unrelated Guild/Say/Whisper chat before `WoWTranslate_ReconstructMessage` / `SetCommentCache` so `commentCache` is never polluted, and triggers debounced `Meeting.ScheduleUIUpdate(false)` when an active listing matches.

### Earlier Bug Fixes (Retained)
- Fixed cross-faction listing visibility, raid member/class off-by-one counts, `OnMemberChange` auto-close, reverse removal loops, `ERR_DECLINE_GROUP_S` decline detection, `QuestLink` parsing, `dialogKey` frame pooling, Vanilla `print()` crashes, and `/meeting status` diagnostics.

---

## Usage

- `/meeting` — Show command help
- `/meeting status` — Show `LFT` channel, client-mod, `WoWTranslate` Hub, and `DBB2` synergy status
- `/meeting visible` — Show/hide the floating `Meeting` button
- `/meeting toggle` — Show/hide the main `Meeting` window
- `/meeting reset` — Reset window size, positions, settings, and default block words
- `/meeting block add <keyword>` / `del` / `list` / `clear` / `reset` — Manage block words

## Credits & License

- Original addon: 龟壳, 武藤纯子酱, Wind, Sunelegy (`Meeting` v1.1.5)
- License: Same as original addon.
