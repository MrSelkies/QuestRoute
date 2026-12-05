# Guide data review

Headway calls its advice the best way to level, so everything it writes itself (rather than reads
from the game or from Questie) has to match what current leveling guides recommend. This page lists
that data, where it comes from, and when it was last checked.

**When to review:** before every major release (x.0), and whenever Blizzard posts patch notes or
hotfixes that touch talents, class quests, zone levels or dungeon levels. A quick check is fine:
skim the sources below for changes since the last date. If a guide now recommends something
different (a zone falls out of favor, a new leveling build), update the data, its `AsOf` date, and
the table below, and say so in the changelog.

**What doesn't need this:** quest data (Questie, kept current by the player), trainer lists, spell
reagents, flight paths and talent trees (read from the game at run time).

## The data

| Data | File | `AsOf` field | Last checked | Sources |
|---|---|---|---|---|
| Zone level ranges | `Zones.lua` (`QR.levelZones`) | `QR.levelZonesAsOf` | 4 Dec 2026 | Icy Veins "Every zone from 1 to 60" (Nov 2026); Wowhead ranges |
| Leveling path (both factions, Skyborne) | `PathData.lua` (`QR.pathData`) | `QR.pathDataAsOf` | 4 Dec 2026 | wow.gg "Where to level as Alliance / Horde" (17 Nov 2026); Icy Veins; Sam's Horde guide (Nov 2026) |
| Talent builds | `TalentBuilds.lua` | `QR.talentBuildsAsOf` | 30 Nov 2026 (hotfixes rechecked 4 Dec) | Icy Veins, Method, Mobalytics class guides |
| Class quests: core or optional | `ClassQuests.lua` | `QR.classQuestTiersAsOf` | 4 Dec 2026 | Method "All class quests" (26 Nov 2026) |
| Dungeon level bands | `Dungeon.lua` (`QR.dungeonLevels`) | `QR.dungeonLevelsAsOf` | 4 Dec 2026 | Blizzard's dungeon list (Krol'dok Stronghold forum post) for the nine new dungeons; community bands for classic ones |
| XP per level | `Plan.lua` (`QR.xpToLevel`) | none | 4 Dec 2026 | Forever keeps the Classic curve (Icy Veins, wow.gg) |

## Review log

### 5 December 2026 (druid feral build)
- Method's druid guide now shows its talent builds (rendered by script, so a plain page fetch shows
  none). The feral build follows Method's "Damage-focused Feral Leveling Build" point by point: Furor
  at 15-17, no Feral Instinct, no Lacerate, no Primal Bite.
- Before, the build mixed in Icy Veins' picks (Feral Instinct at 15-17, Lacerate at 25, Primal Bite at
  40). Icy Veins still takes Feral Instinct; shown as the alternative. Method's "Hybrid" build (bear
  and cat) also takes Feral Instinct and Lacerate.
- Balance not re-checked against Method's balance build yet.

### 4 December 2026 (for 4.0)

- **Zones:** ranges match Icy Veins. Added Mount Hyjal (60) and Deadwind Pass (50-60).
  Shen'dralas still has no published range (guides list it as a 35-45 alternative); kept at 40-45.
- **Path:** wrote the Alliance path and Skyborne (Zephras Isle, then Mulgore for Horde or Dalaran
  for Alliance). Horde now goes Thousand Needles, then Desolace, before Riverglades, as every
  current Horde route has it. Added the shared road to 60 with its alternatives.
- **Talents:** hotfixes since the 30 Nov check (25 Nov, 1 Dec) were checked. Balance's renamed
  talents (Starlight Wrath, Moon and Stars) were already in. Dreamstate replacing Moonfury doesn't
  touch the build. One report says Relentless Strikes moved in the Rogue tree (not confirmed in
  Blizzard's notes); the in-game check flags it if the build no longer fits the tree. Fixed the
  Balance summary (Moonkin Form at 48, as the build has it).
- **Class quests:** matched Method's list. Added the Mage's Research Access (Study) as optional.
- **Dungeons:** Excavation Site: Wetlands is 24-29 (was 26-31), per Blizzard. The other eight new
  dungeons match.
- **Not changed, on purpose:** the Horde 20-25 stretch (Stonetalon, then Ashenvale) follows Sam's
  guide and play; wow.gg lists the Barrens as the main zone at 20-25 with those two as alternatives.
  Revisit if players report the Barrens working better.
