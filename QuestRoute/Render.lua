-- Headway: turns the route, travel advice and gear verdict into text rows.
-- Rows are { text = "...", pin = { uiMap, zx, zy, label } } so the window can add Pin buttons.

local _, ns = ...
local QR = ns.QR
local floor = math.floor

local function C(hex, s) return "|cff" .. hex .. s .. "|r" end
QR.Color = C

local GOLD, GREY, ORANGE, GREEN, MID = "ffd100", "9d9d9d", "ff8040", "40ff40", MID
local function UsePalette()
  local p = QR.Palette and QR.Palette()
  if p then GOLD, GREY, ORANGE, GREEN, MID = p.gold, p.dim, p.warn, p.good, p.mid end
end
QR.UsePalette = UsePalette

-- Cards: a section of the window with a title, a summary shown when folded, and its rows.
-- The text of the header row is kept for the plain-text export.
local function CardClose(rows)
  if rows._open then rows[#rows + 1] = { kind = "cardend", text = "" }; rows._open = nil end
end
local function CardOpen(rows, key, title, text, summary, accent)
  CardClose(rows)
  rows[#rows + 1] = { kind = "card", key = key, title = title, text = text, summary = summary, accent = accent }
  rows._open = key
end
QR.CardOpen, QR.CardClose = CardOpen, CardClose

local function QuestLabel(q, extras)
  local word = q.bucket ~= "turnin" and (QR.colorWord[q.color or "yellow"] or "") or ""
  local lvl = q.level and q.level > 0 and tostring(q.level) or "?"
  local s = C(QR.colorHex[q.color or "yellow"] or "ffffff", "[" .. lvl .. "] " .. (q.title or "?"))
  if word ~= "" then s = s .. " (" .. word .. ")" end
  if extras then
    if q.xp and q.xp > 0 then s = s .. C(GREY, "  +" .. QR.FormatNumber(q.xp) .. " xp") end
    if q.shared and #q.shared > 0 then s = s .. C(GREEN, "  with " .. table.concat(q.shared, ", ")) end
    if q.learned then s = s .. C(GREY, "  (spot learned from your play)") end
  end
  if extras and q.legacySub then s = s .. C(GOLD, "  Legacy: reveals " .. q.legacySub) end
  local cq = q.parentQ or q
  if cq.classTier == "core" then s = s .. C(GOLD, "  Class: " .. (cq.classWhat or "class quest")) end
  return s
end

local function RewardLine(q)
  local rw = q.reward
  if not rw then return nil end
  if rw.gs then
    local what = QR.GSDescribe(rw.pct, rw.slot)
    if rw.later then what = what .. ", usable at level " .. rw.later end
    local skill = QR.MissingSkill and QR.MissingSkill(rw.link or rw.item)
    if skill then what = what .. ", needs " .. skill .. " training" end
    return "      " .. C(GREEN, "Reward: ") .. rw.name .. C(GREY, "  (" .. what .. ", by GearScout)")
  end
  local what = rw.state == "empty" and "fills your empty " .. rw.slot .. " slot"
    or ("replaces your " .. (rw.state == "poor" and "white/gray " or "outdated ") .. rw.slot)
  return "      " .. C(GREEN, "Reward: ") .. rw.name .. C(GREY, "  (" .. what .. ")")
end

local function Remaining(q)
  local parts = {}
  for _, o in ipairs(q.objectives) do
    if not o.finished and o.text ~= "" then parts[#parts + 1] = o.text end
  end
  return table.concat(parts, "; ")
end

local function Where(zoneName, zx, zy)
  if zx and zy then return string.format("%s %.0f, %.0f", zoneName or "?", zx, zy) end
  return zoneName or "?"
end

local function Short(name) return (name or "?"):match("^([^,]+)") or name end

-- Distances rounded to what's worth reading: 10 yd steps up close, 50 yd under 1,000, 100 yd beyond.
local function Yards(d)
  local step = d < 100 and 10 or d < 1000 and 50 or 100
  return QR.FormatNumber(floor(d / step + 0.5) * step) .. " yd"
end
-- XP in short form for a summary line: 950, 2.3k, 22k.
local function ShortXP(n)
  if n < 1000 then return tostring(floor(n + 0.5)) end
  if n < 10000 then return (string.format("%.1fk", floor(n / 100 + 0.5) / 10):gsub("%.0k", "k")) end
  return floor(n / 1000 + 0.5) .. "k"
end

local function Approx(sec)
  if sec < 60 then return "<1 min" end
  return "~" .. QR.FormatTime(sec)
end

local function TravelLine(s, bind)
  local t = s.travel
  if not t then return nil end
  local walk = Approx(t.walkTime or t.time)
  if t.mode == "fly" then
    return C(GREEN, "FLY") .. " " .. Short(t.from) .. " > " .. Short(t.to) ..
      (t.after and t.after > 50 and (", then " .. Yards(t.after)) or "") ..
      C(GREY, "  (" .. Approx(t.time) .. " vs " .. walk .. " walking)")
  elseif t.mode == "hearth" then
    return C(GREEN, "HEARTH") .. (bind and (" to " .. bind) or "") .. (t.after and t.after > 50 and (", then " .. Yards(t.after)) or "") ..
      C(GREY, "  (" .. Approx(t.time) .. " vs " .. walk .. " walking)")
  elseif t.mode == "hearth+fly" then
    return C(GREEN, "HEARTH") .. (bind and (" to " .. bind) or "") .. ", then " .. C(GREEN, "FLY") .. " " .. Short(t.from) .. " > " .. Short(t.to) ..
      (t.after and t.after > 50 and (", then " .. Yards(t.after)) or "") ..
      C(GREY, "  (" .. Approx(t.time) .. " vs " .. walk .. " walking)")
  end
  return C(GREY, "walk " .. walk)
end

local hearthNow -- your Hearthstone right now (QR.Render sets it): the route's hearth line uses it
local planZone  -- the zone you're leveling in (QR.Render sets it): stops elsewhere add their zone

-- A stop's name: the place it's in ("Brill"), with its zone when that isn't the zone you're
-- leveling in ("Razor Hill, Durotar"); coordinates only when no named place is close (Sam, 4 Dec).
local function StopPlace(s)
  local zone = QR.MapName(s.uiMap)
  local place = QR.PlaceName and QR.PlaceName(s)
  if not place then return Where(zone, s.zx, s.zy) end
  local z = QR.ZoneMapOf and QR.ZoneMapOf(s.uiMap)
  if zone and planZone and z and z ~= planZone and place:lower() ~= zone:lower() then return place .. ", " .. zone end
  return place
end

local function StopRows(rows, s, prefix, withTravel, verdict, bind)
  local zone = QR.MapName(s.uiMap)
  local where = StopPlace(s)
  local head = prefix .. where
  local mode = withTravel and s.travel and s.travel.mode
  local how
  if mode == "fly" then how = "fly, " .. Approx(s.travel.time)
  elseif mode == "hearth+fly" then how = "hearth + fly, " .. Approx(s.travel.time)
  elseif mode == "hearth" then how = "hearth, " .. Approx(s.travel.time)
  elseif s.leg then how = "~" .. Yards(s.leg) end
  if how then head = head .. "  - " .. how end
  local pin
  if s.zx and s.uiMap then
    local ids = {}
    for _, it in ipairs(s.items or {}) do if it.q and it.q.id then ids[it.q.id] = true end end
    pin = { uiMap = s.uiMap, zx = s.zx, zy = s.zy, label = s.label or zone, ids = ids, kind = s.kind }
  end
  local num = tonumber(prefix:match("^(%d+)"))
  local right = how
  if s.ding then head = head .. "  [LEVEL " .. s.ding .. " AROUND HERE]" end
  local names = {}
  if s.kind then
    names[1] = (s.kind == "trainer" and "Class trainer") or (s.kind == "repair" and "Repair") or (s.kind == "vendor" and "Sell junk")
      or (s.kind == "ah" and "Auction house") or (s.kind == "dungeon" and ((s.label or "Dungeon") .. " entrance"))
      or (s.kind == "explore" and ("explore " .. (s.label or "subzone"))) or s.kind
  else
    for _, it in ipairs(s.items or {}) do
      local q = it.q
      local word = q.bucket == "turnin" and "turn in " or q.bucket == "pickup" and "pick up " or ""
      names[#names + 1] = word .. (q.title or "?")
    end
  end
  local brief = names[1] or ""
  if #names == 2 then brief = brief .. ", " .. names[2]
  elseif #names > 2 then brief = brief .. string.format(" +%d more", #names - 1) end
  if s.ding then brief = brief .. "  " .. C(GREEN, "- level " .. s.ding) end
  -- another zone's stop that's on the way (the plan never runs you past it)
  if s.passBy then brief = brief .. "  " .. C(GREY, "- on the way") ; head = head .. "  (on the way)" end
  rows[#rows + 1] = { text = head, pin = pin, kind = "stop", num = num, title = where, right = right,
    highlight = num == 1, stop = s, brief = brief }
  if s.ding then
    local lp = QR.LegacyLevelPoint and QR.LegacyLevelPoint(s.ding)
    rows[#rows + 1] = { kind = "note", icon = "trend", text = "   " .. C(GREEN, "Level " .. s.ding .. " around here") ..
      (lp and C(GOLD, "  - Legacy point: " .. lp) or "") ..
      (s.dingTrainFar and C(GREY, "  - new spells: visit your trainer next time you're in town") or "") }
  end
  if withTravel then
    local tl = TravelLine(s, bind)
    local mode = s.travel and s.travel.mode or "walk"
    local icon = (mode == "fly") and "fly" or (mode == "hearth" or mode == "hearth+fly") and "hearth" or "walk"
    if tl then
      local row = { text = "   " .. tl, kind = "note", icon = icon }
      -- The route's first hearth: a secure game button over the line (UI.lua, "hearthLeg"), so your
      -- click uses your Hearthstone, like an action bar button. Headway itself never uses it.
      if icon == "hearth" and hearthNow and hearthNow.have and not rows.hearthLeg then
        rows.hearthLeg = true
        row.secure = "hearthLeg"
        row.secureInfo = { bind = bind, ready = hearthNow.ready, remaining = hearthNow.remaining }
      end
      rows[#rows + 1] = row
    end
  end
  if withTravel and s.fpTip then
    local f = s.fpTip
    rows[#rows + 1] = { kind = "note", icon = "fly", text = "   " .. C(GOLD, "New flight path ") ..
      Yards(f.distance) .. " away" .. (f.zone and (" (" .. f.zone .. ")") or "") .. C(GREY, ": talk to " .. (f.name or "the flight master") .. " to learn it") }
  end
  if withTravel and s.hearthTip then
    local h = s.hearthTip
    rows[#rows + 1] = { kind = "note", icon = "hearth", text = "   " .. C(GOLD, "Set your hearth here: ") ..
      (h.inn.name or "the innkeeper") .. " is " .. Yards(h.distance) .. " away" ..
      C(GREY, ". Saves ~" .. QR.FormatTime(h.saving) .. " on the rest of this route") }
  end
  if s.kind == "ah" then
    local need = {}
    for _, e in ipairs(verdict and verdict.gearSlots or {}) do need[#need + 1] = e end
    rows[#rows + 1] = { text = "   " .. C(GOLD, "AUCTION HOUSE") .. (s.label and ("  > " .. s.label) or ""), kind = "item", icon = "ah" }
    if #need > 0 then rows[#rows + 1] = { text = "   Buy greens for: " .. table.concat(need, ", "), kind = "note" } end
    return
  end
  if s.kind == "explore" then
    rows[#rows + 1] = { text = "   " .. C(GOLD, "EXPLORE") .. "  > " .. (s.label or "?") ..
      C(GREY, "  - walk in to reveal it" .. (s.onTheWay and " (on the way: Legacy Explorer)" or "")), kind = "item", icon = "explore" }
    return
  end
  if s.kind == "dungeon" then
    rows[#rows + 1] = { text = "   " .. C(GOLD, "DUNGEON ENTRANCE") .. (s.label and ("  > " .. s.label) or "") ..
      C(GREY, "  - meet your group here"), kind = "item", icon = "dungeon" }
    return
  end
  if s.kind == "trainer" or s.kind == "repair" or s.kind == "vendor" then
    local word = s.kind == "trainer" and "CLASS TRAINER" or s.kind == "repair" and "REPAIR" or "SELL JUNK"
    rows[#rows + 1] = { text = "   " .. C(GOLD, word) .. (s.label and ("  > " .. s.label) or "") .. C(GREY, "  - " .. (s.why or "")),
      kind = "item", icon = s.kind }
    return
  end
  local where = s.zx and s.uiMap and { uiMap = s.uiMap, zx = s.zx, zy = s.zy } or nil
  for _, it in ipairs(s.items or {}) do
    local q = it.q
    local click = { id = q.id, title = q.title, where = where, notInLog = q.pickup, level = q.level }
    -- The NPC walks a path (#32): the stop is the nearest point of it; say so, so you look around.
    local patrol = QR.QuestPatrol and QR.QuestPatrol(q)
    local pTag = patrol and C(GREY, "  - Patrols") or ""
    local pNote = patrol and (". " .. patrol .. " walks a path: look along it") or ""
    if q.bucket == "turnin" and q.projected then
      rows[#rows + 1] = { text = "   " .. C(GREEN, "TURN IN") .. C(GREY, " (once it's done)") .. "  " .. QuestLabel(q, true) .. (q.npc and ("  > " .. q.npc) or "") .. pTag,
        quest = click, kind = "item", icon = "turnin", label = QuestLabel(q, true),
        detail = (q.npc and ("Turn in to " .. q.npc) or "Turn in") .. " once it's done" .. pNote }
    elseif q.bucket == "turnin" then
      rows[#rows + 1] = { text = "   " .. C(GREEN, "TURN IN") .. "  " .. QuestLabel(q, true) .. (q.npc and ("  > " .. q.npc) or "") .. pTag, quest = click,
        kind = "item", icon = "turnin", label = QuestLabel(q, true), detail = (q.npc and ("Turn in to " .. q.npc) or "Turn in") .. pNote }
    elseif q.bucket == "pickup" then
      rows[#rows + 1] = { text = "   " .. C(GOLD, "PICK UP") .. "  " .. QuestLabel(q, true) .. (q.npc and ("  > " .. q.npc) or "") .. pTag, quest = click,
        kind = "item", icon = "pickup", label = QuestLabel(q, true), detail = (q.npc and ("Pick up from " .. q.npc) or "Pick up") .. pNote }
    else
      local rem = Remaining(q)
      local have, need = 0, 0
      for _, o in ipairs(q.objectives or {}) do
        local h, n = o.have, o.need
        if not n then
          local a, b = (o.text or ""):match("(%d+)%s*/%s*(%d+)")
          h, n = tonumber(a), tonumber(b)
        end
        if n and n > 0 then have, need = have + math.min(h or 0, n), need + n
        else need = need + 1; have = have + (o.finished and 1 or 0) end
      end
      rows[#rows + 1] = { text = "   " .. QuestLabel(q, true) .. (rem ~= "" and ("  > " .. rem) or "") .. pTag, quest = click,
        kind = "item", icon = "objective", label = QuestLabel(q, true),
        detail = (rem ~= "" or patrol) and ((rem ~= "" and rem or "") .. pNote:gsub("^%. ", rem ~= "" and ". " or "")) or nil,
        progress = need > 0 and (have / need) or nil }
      local use = QR.QuestUseItem and QR.QuestUseItem(q)
      if use then
        rows[#rows + 1] = { kind = "note", icon = "objective", iconTex = use.icon,
          text = "      " .. C(GOLD, "Use: ") .. use.name .. C(GREY, " (in your bags)"),
          item = "item:" .. use.id, secure = "use:" .. use.id, secureInfo = { item = use.id, name = use.name } }
      end
    end
    local rl = RewardLine(q)
    if rl then
      local rw = q.reward
      rows[#rows + 1] = { text = rl, kind = "note", icon = "reward",
        item = rw.link or (rw.item and ("item:" .. rw.item)) or nil }
    end
    local ch = q.chain
    if ch and ch.first and ch.first.name then
      local t = "      " .. C(GOLD, "Leads to: ") .. ch.first.name
      if ch.first.xp and ch.first.xp > 0 then t = t .. C(GREY, "  +" .. QR.FormatNumber(ch.first.xp) .. " xp") end
      if ch.count > 1 then
        t = t .. C(GREY, string.format("  (%d follow-ups worth ~%s xp)", ch.count, QR.FormatNumber(ch.total)))
      end
      local tip = { "Leads to" }
      for _, f in ipairs(ch.list or { ch.first }) do
        tip[#tip + 1] = string.format("[%s] %s%s", f.level and f.level > 0 and f.level or "?", f.name or "?",
          (f.xp and f.xp > 0) and ("  +" .. QR.FormatNumber(f.xp) .. " xp") or "")
      end
      if ch.count > 1 then tip[#tip + 1] = "Total: ~" .. QR.FormatNumber(ch.total) .. " xp" end
      rows[#rows + 1] = { text = t, kind = "note", icon = "chain", tip = tip }
    end
  end
end

-- The first place, as "Now": the one step to do (Steps.lua), what comes next, and the rest of the
-- place folded into one line. On the way there it says where you're going and who's first.
QR.showRestOfPlace = false
QR.placeArrive = 150 -- yards from the place's nearest step: you're there

local function StepPin(step, p)
  local sp = QR.StepSpot and QR.StepSpot(step, p)
  if not (sp and sp.uiMap and sp.zx) then return nil end
  local ids = {}
  for _, it in ipairs(step.items or {}) do if it.q and it.q.id then ids[it.q.id] = true end end
  return { uiMap = sp.uiMap, zx = sp.zx, zy = sp.zy, label = step.name, ids = ids,
    kind = (#(step.items or {}) == 0 and step.services[1] and step.services[1].kind) or nil }
end

-- What a service step says to do. Every kind is named: anything unnamed used to fall through to
-- "SELL JUNK", so an explore stop's step said SELL JUNK with half-empty bags (Sam, 5 Dec).
local SERVICE_WORD = { trainer = "TRAIN", repair = "REPAIR", vendor = "SELL JUNK", ah = "AUCTION HOUSE",
  explore = "EXPLORE", dungeon = "DUNGEON ENTRANCE" }
function QR.ServiceStepWord(kind)
  if SERVICE_WORD[kind] then return SERVICE_WORD[kind] end
  local word = tostring(kind or ""):gsub("(%l)(%u)", "%1 %2") -- flightMaster: FLIGHT MASTER
  return string.upper(word)
end

local function NowRows(rows, s, r, st, verdict, bind, compact)
  local steps, now = r.steps or {}, r.now
  local p = st.player
  local named = QR.PlaceName and QR.PlaceName(s)
  local place = StopPlace(s)
  local idx = 1
  for k, step in ipairs(steps) do if step == now then idx = k end end
  -- there yet? (near any of the place's steps, or among its field work)
  local there = false
  for _, step in ipairs(steps) do
    local sp = QR.StepSpot(step, p)
    local d = sp and sp.x and p and p.x and sp.cont == p.cont and QR.Dist(p, sp)
    if d and d <= QR.placeArrive then there = true end
  end
  local stepTime = 0
  for _, step in ipairs(steps) do stepTime = stepTime + (step.time or 0) end
  local pin = StepPin(now, p)
  local function Distance(step)
    local sp = QR.StepSpot(step, p)
    local d = sp and sp.x and p and p.x and sp.cont == p.cont and QR.Dist(p, sp)
    return d and ("~" .. Yards(d)) or nil
  end
  local nextStep = steps[idx + 1] or (idx > 1 and steps[1] ~= now and steps[1]) or nil
  -- (one step in the place: no "go to" summary, the step itself, with how to get there)
  if not there and #steps > 1 then
    -- on the way: where to, what's there, who's first
    local how
    local mode = s.travel and s.travel.mode
    if mode == "fly" then how = "fly, " .. Approx(s.travel.time)
    elseif mode == "hearth+fly" then how = "hearth + fly, " .. Approx(s.travel.time)
    elseif mode == "hearth" then how = "hearth, " .. Approx(s.travel.time)
    elseif s.leg then how = "~" .. Yards(s.leg) end
    rows[#rows + 1] = { kind = "stop", num = 1, highlight = true, stop = s, pin = pin, right = how,
      title = "Go to " .. place .. (s.passBy and C(GREY, "  (on the way)") or ""),
      text = "Now: go to " .. place .. (s.passBy and "  (on the way)" or ""), brief = QR.PlaceSummary(s) }
    local count = #steps
    local what = QR.PlaceSummary(s)
    rows[#rows + 1] = { kind = "note", icon = "next", text = "   " .. (count > 1 and (count .. " steps: ") or "") .. what ..
      (stepTime > 60 and C(GREY, "  -  ~" .. QR.FormatTime(stepTime)) or "") }
    if now then
      rows[#rows + 1] = { kind = "note", icon = "pin", text = "   " .. C(GREY, "First: ") .. (now.name or "?") ..
        (now.kind == "unknown" and C(GREY, " (no location yet)") or "") }
    end
    if s.ding then rows[#rows + 1] = { kind = "note", icon = "trend", text = "   " .. C(GREEN, "Level " .. s.ding .. " there") } end
    if not compact then
      local tl = TravelLine(s, bind)
      if tl then
        local mode2 = s.travel and s.travel.mode or "walk"
        local icon = (mode2 == "fly") and "fly" or (mode2 == "hearth" or mode2 == "hearth+fly") and "hearth" or "walk"
        local row = { text = "   " .. tl, kind = "note", icon = icon }
        if icon == "hearth" and hearthNow and hearthNow.have and not rows.hearthLeg then
          rows.hearthLeg = true
          row.secure = "hearthLeg"
          row.secureInfo = { bind = bind, ready = hearthNow.ready, remaining = hearthNow.remaining }
        end
        rows[#rows + 1] = row
      end
    end
    return
  end
  if not now then return end
  -- there: the step to do now
  local title = now.name or "?"
  if now.kind == "field" then title = now.name end
  local right = now.kind == "unknown" and "no location yet" or Distance(now)
  if not there then
    local mode = s.travel and s.travel.mode
    if mode == "fly" then right = "fly, " .. Approx(s.travel.time)
    elseif mode == "hearth+fly" then right = "hearth + fly, " .. Approx(s.travel.time)
    elseif mode == "hearth" then right = "hearth, " .. Approx(s.travel.time) end
  end
  if now.kind == "field" and (now.time or 0) >= 120 then right = (right and (right .. "  -  ") or "") .. "~" .. QR.FormatTime(now.time) end
  -- The stop is named after its place ("Brill"), and the step you're on comes first under it
  -- ("Now: Shari Stilwell"). Without a named place nearby, the step names the stop itself
  -- (coordinates would say less). (Sam, 4 Dec)
  local header = named and place or title
  rows[#rows + 1] = { kind = "stop", num = 1, highlight = true, stop = s, pin = pin, right = right,
    title = header .. (s.passBy and C(GREY, "  (on the way)") or ""), text = "Now: " .. title .. (s.passBy and "  (on the way)" or ""),
    brief = QR.StepActions(now) }
  if named then
    rows[#rows + 1] = { kind = "note", icon = now.kind == "field" and "objective" or "pin", pin = pin,
      text = "   " .. C(GREY, "Now: ") .. C(GOLD, title) }
  end
  if not there and not compact then
    local tl = TravelLine(s, bind)
    if tl then
      local mode2 = s.travel and s.travel.mode or "walk"
      local icon = (mode2 == "fly") and "fly" or (mode2 == "hearth" or mode2 == "hearth+fly") and "hearth" or "walk"
      local row = { text = "   " .. tl, kind = "note", icon = icon }
      if icon == "hearth" and hearthNow and hearthNow.have and not rows.hearthLeg then
        rows.hearthLeg = true
        row.secure = "hearthLeg"
        row.secureInfo = { bind = bind, ready = hearthNow.ready, remaining = hearthNow.remaining }
      end
      rows[#rows + 1] = row
    end
  end
  if now.kind == "unknown" then
    rows[#rows + 1] = { kind = "note", icon = "alert", text = "   " .. C(GREY, "No location yet: Headway learns it as you play it") }
  end
  if not compact then
    -- the quests at this step, with their usual clicks (open in log, skip, hide...)
    local n0 = #rows
    if #now.items > 0 then
      StopRows(rows, { items = now.items, uiMap = s.uiMap, zx = s.zx, zy = s.zy, cont = s.cont }, "", false, verdict)
      table.remove(rows, n0 + 1) -- (StopRows' own header: the Now row is the header)
    end
    for _, sv in ipairs(now.services or {}) do
      local word = QR.ServiceStepWord(sv.kind)
      rows[#rows + 1] = { text = "   " .. C(GOLD, word) .. (sv.why and C(GREY, "  - " .. sv.why) or ""), kind = "item", icon = sv.kind }
    end
  else
    rows[#rows + 1] = { kind = "note", icon = "objective", text = "   " .. QR.StepActions(now) }
  end
  if s.ding and not nextStep then
    rows[#rows + 1] = { kind = "note", icon = "trend", text = "   " .. C(GREEN, "Level " .. s.ding .. " here") }
  end
  if nextStep then
    rows.nowThen = true
    rows[#rows + 1] = { kind = "note", icon = "next", text = "   " .. C(GREY, "Then: ") .. (nextStep.name or "?") ..
      C(GREY, "   " .. place .. " " .. idx .. " of " .. #steps) }
  elseif #steps > 1 then
    rows[#rows + 1] = { kind = "note", icon = "next", text = "   " .. C(GREY, place .. " " .. idx .. " of " .. #steps) }
  end
  -- the rest of the place, folded; open, any step can be clicked to make it Now
  local rest = #steps - 1
  if rest >= 1 and not compact then
    local restTime = stepTime - (now.time or 0)
    rows[#rows + 1] = { kind = "note", icon = QR.showRestOfPlace and "chevron_up" or "chevron_down",
      text = "   " .. C(GREY, (QR.showRestOfPlace and "Hide" or "The rest of") .. " " .. place ..
        " (" .. rest .. " more" .. (restTime > 60 and (", ~" .. QR.FormatTime(restTime)) or "") .. ")"),
      onClick = function() QR.showRestOfPlace = not QR.showRestOfPlace; if QR.Refresh then QR.Refresh() end end }
    if QR.showRestOfPlace then
      for k, step in ipairs(steps) do
        if step ~= now then
          local d = step.kind == "unknown" and C(GREY, "  (no location yet)")
            or ((step.time or 0) >= 120 and C(GREY, "  ~" .. QR.FormatTime(step.time))) or ""
          local key = step.key
          rows[#rows + 1] = { kind = "note", icon = (step.kind == "field") and "objective" or "pin",
            text = "      " .. k .. "  " .. (step.name or "?") .. C(GREY, ":  " .. QR.StepActions(step)) .. d,
            onClick = function() QR.ChooseStep(key) end,
            tip = { step.name or "?", QR.StepActions(step), "", { "Click to do this one now." } } }
        end
      end
    end
  end
end

local function WeakSlotLabels(g)
  local out = {}
  for _, s in ipairs(g.slots or {}) do
    if s.state ~= "ok" then out[#out + 1] = s.label end
  end
  return out
end

-- "You're here": the stop you're standing at, as a checklist ticked off as you go.
local function HereRows(rows, here, s, place)
  rows[#rows + 1] = { kind = "stop", icon = "check", title = C(GREEN, "You're here") ..
    (place and C(GREY, "  " .. place) or "") ..
    (here.total > 1 and C(GREY, "  -  " .. (here.total - here.left) .. " of " .. here.total .. " done") or ""),
    text = "1. You're here" .. (place and (" - " .. place) or ""), highlight = true, stop = s }
  for _, it in ipairs(here.items) do
    rows[#rows + 1] = { kind = "note", icon = it.done and "check" or "objective",
      text = "   " .. (it.done and C(GREY, it.text) or it.text) }
  end
end

function QR.Render(st, r, tinfo, verdict, dungeons, indexReady, abandon)
  hearthNow = tinfo and tinfo.hearthStatus
  planZone = st and st.plan and st.plan.uiMap
  UsePalette()
  local rows = {}
  local function add(text, pin, quest) rows[#rows + 1] = { text = text or "", pin = pin, quest = quest } end
  verdict.gearSlots = WeakSlotLabels(st.gear)

  local pausedIn = QR.InstancePaused and QR.InstancePaused()
  if pausedIn then
    rows[#rows + 1] = { kind = "meta", icon = "clock", text = C(GOLD, "Route paused") .. " while you're in " .. pausedIn ..
      C(GREY, ". It picks up where you left off when you're back outside.") }
  end

  -- Things to act on now go first. Dungeons aren't among them: a good dungeon is an option
  -- (it needs a group), shown in its own card further down, not a reason to drop the route.
  local allBag = QR.GSBagUpgrades and QR.GSBagUpgrades() or {}
  local bagUps, bagLater = {}, {}
  for _, b in ipairs(allBag) do
    if b.needs then bagLater[#bagLater + 1] = b else bagUps[#bagUps + 1] = b end
  end
  verdict.bagUpgrades = bagUps
  verdict.bagLater = bagLater
  if verdict.level == "high" or #bagUps > 0 then
    local n = (verdict.level == "high" and 1 or 0) + #bagUps
    CardOpen(rows, "priority", "High priority", C(ORANGE, "HIGH PRIORITY"), n .. (n == 1 and " thing" or " things") .. " to act on", "warn")
    if verdict.level == "high" then
      rows[#rows + 1] = { text = "   " .. C(GOLD, "Gear: ") .. (verdict.advice or "") .. C(GREY, "  (details in GEAR below)"),
        kind = "item", icon = "gear" }
    end
    for _, b in ipairs(bagUps) do
      local how = QR.GSDescribe(b.pct, b.slot)
      rows[#rows + 1] = { text = "   " .. C(GOLD, "Equip from your bags: ") .. b.name .. C(GREY, "  (" .. how .. ", by GearScout)"),
        kind = "item", icon = "gear", item = b.link or (b.item and ("item:" .. b.item)) or nil }
    end
    CardClose(rows)
  end

  local pct = st.xpMax > 0 and floor(st.xp / st.xpMax * 100) or 0
  local rested = st.xpMax > 0 and floor((st.rested or 0) / st.xpMax * 100) or 0
  local projXP = 0
  for _, s in ipairs(r.stops) do
    for _, it in ipairs(s.items or {}) do
      if it.q.bucket ~= "pickup" and not it.q.projected and it.q.xp then projXP = projXP + it.q.xp end
    end
  end
  rows[#rows + 1] = { text = C(GOLD, "Level " .. st.level .. "  (" .. pct .. "%)") ..
    (rested > 0 and ("  -  rested " .. rested .. "% of a level") or ""),
    kind = "xp", level = st.level, class = st.class, pct = st.xpMax > 0 and st.xp / st.xpMax or 0,
    rested = st.xpMax > 0 and (st.rested or 0) / st.xpMax or 0, restedPct = rested, xpPct = pct,
    proj = st.xpMax > 0 and projXP / st.xpMax or 0,
    secure = "character" }

  -- XP: this route, and your pace
  local routeXP = 0
  for _, s in ipairs(r.stops) do
    for _, it in ipairs(s.items or {}) do
      if it.q.bucket ~= "pickup" and not it.q.projected and it.q.xp then routeXP = routeXP + it.q.xp end
    end
  end
  -- One short line; the exact numbers and your pace are in its tooltip.
  local pace = QR.Pace and QR.Pace()
  local paceLine = pace and ("Your pace: " .. QR.FormatNumber(pace.perHour) .. " xp/hour, next level in ~" .. QR.FormatTime(pace.toLevel)) or nil
  local routeTime = tinfo.routeTime or 0
  if routeXP > 0 and st.xpMax > 0 then
    local tip = { "This route", "~" .. QR.FormatNumber(routeXP) .. string.format(" xp: %.1f levels", routeXP / st.xpMax) }
    if routeTime > 60 then
      tip[#tip + 1] = "About " .. QR.FormatTime(routeTime) .. string.format(", ~%s xp/hour", QR.FormatNumber(math.floor(routeXP / routeTime * 3600 / 100 + 0.5) * 100))
    end
    if paceLine then tip[#tip + 1] = paceLine end
    rows[#rows + 1] = { kind = "summary", text = "Route: ~" .. ShortXP(routeXP) .. string.format(" xp (%.1f levels)", routeXP / st.xpMax) ..
      (routeTime > 0 and ("  -  about " .. QR.FormatTime(routeTime)) or ""),
      tip = tip, routeXP = routeXP, routeTime = tinfo.routeTime, pace = pace and pace.perHour or nil }
  elseif paceLine then
    rows[#rows + 1] = { kind = "meta", text = C(GREY, paceLine) }
  end
  if r.hearthTip then
    local h = r.hearthTip
    rows[#rows + 1] = { kind = "meta", icon = "hearth", text = C(GOLD, "Tip: ") .. "set your hearth at " .. (h.inn.name or "the inn") ..
      " (" .. (QR.MapName(h.inn.uiMap) or "?") .. ") when you pass it at stop " .. h.stop .. C(GREY, ": saves ~" .. QR.FormatTime(h.saving)) }
  end
  local party = QR.PartySummary and QR.PartySummary(st) or {}
  if #party > 0 then rows[#rows + 1] = { kind = "meta", icon = "party", text = "Party with Headway: " .. table.concat(party, ", ") } end

  -- Travel status. The hearth line shows only when there's something to know: where it's set
  -- isn't learned yet, or the route hearths while the stone is missing or cooling down.
  if st.bind then
    local hs, h = tinfo.hearthStatus, tinfo.hearth
    local notes = {}
    local uses = tinfo.hearthUses or 0
    if uses > 0 and not hs.have then notes[#notes + 1] = "no hearthstone in bags"
    elseif uses > 0 and not hs.ready then notes[#notes + 1] = "cooldown " .. QR.FormatTime(hs.remaining) end
    if not h then notes[#notes + 1] = "location not learned yet: walk through that town once" end
    if uses > 1 then notes[#notes + 1] = "used " .. uses .. " times on this route" end
    -- With a Hearthstone in your bags, a secure game button sits over this line (UI.lua): your
    -- click uses it, the same way an action bar button does. Same for the quest log and level lines.
    if #notes > 0 then
      rows[#rows + 1] = { kind = "meta", icon = "hearth", text = "Hearth: " .. st.bind .. "  " .. C(GREY, "(" .. table.concat(notes, "; ") .. ")"),
        secure = hs.have and "hearth" or nil, secureInfo = { bind = st.bind, ready = hs.ready, remaining = hs.remaining } }
    end
  end
  -- The quest log line shows only when it's nearly full or the route's pick-ups won't fit.
  if abandon and (abandon.nearlyFull or abandon.overflow) then
    local full = C(ORANGE, "  (nearly full: see ABANDON)")
    if abandon.overflow then
      full = C(ORANGE, "  (no room for the route's pick-ups: see ABANDON)")
    end
    rows[#rows + 1] = { kind = "meta", icon = "log", text = "Quest log: " .. abandon.count .. " of " .. abandon.capacity .. full,
      secure = "questlog" }
  end
  local used, total, free
  if QR.BagSlots then used, total, free = QR.BagSlots() end
  if used then
    -- Clicking opens your backpack through a secure game button (UI.lua), like the quest log line.
    if free <= (QR.serviceRules.bagsWarnAt or 5) then
      local v = QR.NearestVendor and QR.NearestVendor(st)
      local pin = v and v.uiMap and { uiMap = v.uiMap, zx = v.zx, zy = v.zy, label = (v.name or "Vendor") .. " (sell junk)",
        kind = "sellJunk", tip = "Click: pin the nearest vendor on your map" } or nil
      rows[#rows + 1] = { pin = pin, kind = "meta", warn = true, iconFull = true, iconTex = "Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew",
        text = C(GOLD, "Bags: ") .. C("ff3333", used .. "/" .. total) .. C(GOLD, "  - Sell junk") ..
          C(GREY, "  (" .. free .. " free)"), secure = "bags", bigger = 2 }
    else
      rows[#rows + 1] = { kind = "meta", icon = "bags", text = "Bags: " .. used .. "/" .. total, secure = "bags" }
    end
  end
  if not st.hasDB then
    rows[#rows + 1] = { kind = "meta", warn = true, text = C(ORANGE, "Questie's database isn't loaded, so locations are unknown. Quests are grouped but not routed.") }
  elseif st.player and not st.player.x then
    rows[#rows + 1] = { kind = "meta", warn = true, text = C(ORANGE, "Can't read your position here (instances hide it), so the order ignores distance.") }
  end
  if verdict.level == "high" then
    rows[#rows + 1] = { kind = "meta", warn = true, text = C(ORANGE, "Gear is holding you back: see GEAR at the bottom.") }
  end
  if r.budget then
    local b = r.budget
    rows[#rows + 1] = { kind = "meta", icon = "clock", text = C(GOLD, "Time budget: ") .. b.minutes .. " min" .. C(GREY, string.format("  -  %d stop%s fit%s", b.stops,
      b.stops == 1 and "" or "s", b.cutCount > 0 and (", " .. b.cutCount .. " saved for next time (below)") or ", the whole route")) }
  end
  rows[#rows + 1] = { kind = "gap", text = "" }

  local nStops = #r.stops
  local done = QR.session and QR.session.stopsDone or 0
  local run = r.dungeonRun
  local xrun = r.exploreRun
  -- just the count: the header is short on room next to the style buttons
  local stopsText = (nStops == 0 and "nothing routable" or (nStops .. (nStops == 1 and " stop" or " stops")))
  if xrun then
    CardOpen(rows, "route", "Explore: " .. (xrun.zone or "done"), C(GOLD, "EXPLORE: " .. (xrun.zone or "ALL DONE"):upper()),
      xrun.zone and (xrun.left .. " of " .. xrun.total .. " subzones left") or "nothing left to explore")
    rows[#rows].button = { text = "Change zone", onClick = function() if QR.ShowExplorePicker then QR.ShowExplorePicker(QR.last) end end,
      tip = "Pick another zone to explore." }
    if xrun.zone then
      rows[#rows + 1] = { kind = "note", icon = "explore", text = "   " .. "Walk into each subzone to reveal it on your map." ..
        C(GREY, "  Explorer: " .. xrun.zonesDone .. " of " .. xrun.zonesTotal .. " zones done.") }
      if (xrun.unknown or 0) > 0 then
        rows[#rows + 1] = { kind = "note", icon = "dot", text = "   " .. C(GREY, xrun.unknown .. (xrun.unknown == 1 and " subzone has" or " subzones have") ..
          " no known spot yet: Headway learns it when you walk in, so look around the zone's edges.") }
      end
      if xrun.next then
        rows[#rows + 1] = { kind = "note", icon = "next", text = "   " .. C(GREY, "After this: ") .. xrun.next }
      end
    else
      add("   " .. C(GREEN, "Every zone near your level is explored. Change zone to pick one further afield, or come back as you level."))
    end
  elseif run then
    -- The route you're following is the run: it gets the route's card (numbers, focus).
    CardOpen(rows, "route", "Dungeon Run: " .. run.name, C(GOLD, "DUNGEON RUN: " .. run.name:upper()), stopsText)
    rows[#rows + 1] = { kind = "note", icon = "dungeon", text = "   " .. (run.entered
      and ("You've been inside. " .. (QR.styleNames[run.prev] or "Standard") .. " questing comes back when you leave.")
      or (run.pickups > 0 and "Pick up its quests on the way, then meet your group at the entrance."
        or "Nothing to pick up first: head to the entrance and meet your group.")) }
    if not run.entered then
      if (run.prep or 0) > 0 then
        rows[#rows + 1] = { kind = "note", icon = "dot", text = "   " .. C(GREY, "Includes the outside part of " .. run.prep ..
          (run.prep == 1 and " quest" or " quests") .. " for it, done on the way.") }
      end
      local inside = run.inside or {}
      if #inside > 0 then
        local tip = { #inside .. (#inside == 1 and " quest is" or " quests are") .. " picked up inside" }
        for _, a in ipairs(inside) do tip[#tip + 1] = { a.title .. ((a.starter and a.starter.name) and (" (from " .. a.starter.name .. ")") or "") } end
        rows[#rows + 1] = { kind = "note", icon = "dungeon", tip = tip,
          text = "   " .. C(GREY, #inside .. " more " .. (#inside == 1 and "quest is" or "quests are") .. " picked up inside.") }
      end
      -- Quests here that a chain of quests unlocks (from Questie): short ones near you are on the
      -- run already; click any to add it or take it off.
      local locked = run.d and run.d.locked or {}
      if #locked > 0 then
        rows[#rows + 1] = { kind = "note", icon = "chain", text = "   " .. C(GOLD, #locked .. (#locked == 1 and " quest here opens" or " quests here open") .. " after a chain") }
        for _, l in ipairs(locked) do
          local on = l.on
          local s0 = l.step.starter
          local stepTxt = l.step.inLog and ("next: finish " .. l.step.name)
            or (s0 and s0.x) and ("starts with " .. l.step.name .. (s0.name and (" from " .. s0.name) or ""))
            or ("starts with " .. l.step.name .. ", no location yet")
          local steps = l.left .. (l.left == 1 and " step" or " steps")
          local time = l.seconds and QR.FormatTime and (", about " .. QR.FormatTime(l.seconds)) or ""
          local id = l.id
          rows[#rows + 1] = { kind = "note", icon = on and "check" or "dot",
            onClick = function() QR.SetDungeonChain(id, not on) end,
            tip = { l.title, steps .. " before it opens" .. time .. " (a rough guess).",
              "", { on and "Click: take the chain off the run" or "Click: add the chain to the run" } },
            text = "     " .. QuestLabel(l) .. C(GREY, "  " .. steps .. time .. ", " .. stepTxt) ..
              (on and C(GREY, "  - on the run; click to remove") or C(GOLD, "  - click to add")) }
        end
      end
      -- Everything else for this dungeon, each with why it's not on the run.
      local left = run.leftOut or {}
      if #left > 0 then
        local open = QR.showDungeonLeftOut
        rows[#rows + 1] = { kind = "note", icon = open and "chevron_up" or "chevron_down",
          onClick = function() QR.showDungeonLeftOut = not open; if QR.Refresh then QR.Refresh() end end,
          text = "   " .. C(GREY, #left .. " more " .. (#left == 1 and "quest" or "quests") .. " for it not on the run" ..
            (open and "" or "  - click to see why")) }
        if open then
          for _, o in ipairs(left) do
            rows[#rows + 1] = { kind = "note", icon = "dot", text = "     " .. QuestLabel(o) .. C(GREY, "  " .. o.why) }
          end
        end
      end
    end
  else
    CardOpen(rows, "route", "Quest route", C(GOLD, "QUEST ROUTE"), stopsText)
    -- Quick style buttons in the header while questing (the session picker has the rest).
    local style = (QR.Opt and QR.Opt("routeStyle")) or "efficient"
    if style == "efficient" or style == "chill" or style == "group" or style == "legacy" then
      local budget = QR.Opt("budget") or 0
      local chips = {
        { kind = "efficient", text = "Standard", tip = "Standard: the most XP for your time." },
        { kind = "chill", text = "Chill", tip = "Chill: no long grinds or hard quests, fewer pick-ups." },
      }
      if style == "group" then chips[#chips + 1] = { kind = "group", text = "Group", tip = "Group: elite quests on the route, dungeons rank higher." } end
      if style == "legacy" or (QR.LegacyData and QR.LegacyData()) then
        chips[#chips + 1] = { kind = "legacy", text = "Legacy", tip = "Legacy leveling: Standard, plus quests and subzones that earn Legacy progress." }
      end
      for _, c in ipairs(chips) do
        c.active = c.kind == style and budget == 0
        local kind = c.kind
        c.onClick = function() QR.QuickStyle(kind) end
      end
      rows[#rows].chips = chips
    end
    if done > 0 and nStops > 0 then rows[#rows].progress = done / (done + nStops) end
    -- The plan (4.0): which zone the route is about, and a quiet question when it may be time to
    -- switch (left-click switches, right-click keeps the plan).
    local plan = st.plan
    if plan then
      rows[#rows + 1] = { kind = "meta", icon = "zone",
        text = "Questing in " .. plan.name .. (plan.quests > 0 and (": " .. plan.quests .. (plan.quests == 1 and " quest" or " quests"))
          or ((plan.pickups and (plan.pickups[plan.uiMap] or 0) > 0) and (": " .. plan.pickups[plan.uiMap] .. " to pick up")) or "") ..
          (plan.away and C(GREY, "  - your route continues there") or ""),
        onClick = function() if QR.ShowZoneChooser then QR.ShowZoneChooser() end end,
        tip = { "Where you're leveling",
          "Your route stays in " .. plan.name .. " wherever you are.",
          "", { "Click to see every zone and choose." } } }
      -- The question about switching: where you've been questing (plan.suggest), or else the
      -- zone chooser's best pick whenever it isn't your zone (the same ranking as the chooser:
      -- if the chooser says Recommended, the route says so too; Sam, 3 Dec). Clearly ahead
      -- (betterBy) reads "your best pick now", close reads "a little better now". Click switches,
      -- right-click stays.
      if not plan.suggest and QR.PlanZoneOptions then
        local okOpts, list, best = pcall(QR.PlanZoneOptions, { st = st })
        -- A zone you chose that has since become the best pick isn't a change of yours any more.
        if okOpts and best and best.current and plan.chosen then
          plan.chosen = nil
          local saved = QuestRouteCharDB and QuestRouteCharDB.plan
          if saved and saved.uiMap == plan.uiMap then saved.chosen = nil end
        end
        if okOpts and best and not best.current then
          local by = (QR.planRules and QR.planRules.betterBy) or 1.5
          local kept = QuestRouteCharDB and QuestRouteCharDB.plan and QuestRouteCharDB.plan.kept
          local keptIt = kept and kept.zone == best.uiMap and kept.at and ((time and time()) or 0) - kept.at < QR.planRules.keepFor
          for _, e in ipairs(list or {}) do
            if e.current and not keptIt then
              local clearly = best.score >= by * math.max(e.score, 0.1)
              plan.suggest = { uiMap = best.uiMap, name = best.name,
                text = best.name .. (clearly and " is your best pick now" or " is a little better now"),
                whyList = best.whyList }
            end
          end
        end
      end
      if plan.suggest then
        local sg, keepName = plan.suggest, plan.name
        rows[#rows + 1] = { kind = "meta", icon = "dot",
          text = C(GOLD, sg.text) .. C(GREY, "  - click to switch, right-click to stay in " .. keepName),
          onClick = function() QR.SetPlanZone(sg.uiMap) end,
          onRightClick = function() QR.KeepPlan(sg.uiMap) end,
          tip = (function()
            local t = { "Switch to " .. sg.name .. "?" }
            for _, w in ipairs(sg.whyList or {}) do t[#t + 1] = (w:gsub("^%l", string.upper)) end
            t[#t + 1] = ""
            t[#t + 1] = { "Click to switch. Right-click to stay in " .. keepName .. "." }
            return t
          end)() }
      end
    end
    if QR.LegacyLeveling and QR.LegacyLeveling() then
      local quests, subs = 0, 0
      for _, s in ipairs(r.stops) do
        if s.kind == "explore" then subs = subs + 1 end
        for _, it in ipairs(s.items or {}) do if it.q and it.q.legacySub then quests = quests + 1 end end
      end
      rows[#rows + 1] = { kind = "note", icon = "star", text = "   " .. C(GOLD, "Legacy leveling: ") ..
        (quests + subs > 0 and (quests .. (quests == 1 and " quest" or " quests") .. " in undiscovered subzones moved up, " ..
          subs .. (subs == 1 and " subzone" or " subzones") .. " on the way")
          or C(GREY, "nothing undiscovered near this route; it's plain Standard questing for now")) }
    end
  end
  if #r.stops == 0 then add("  Nothing routable right now.") end
  for i, s in ipairs(r.stops) do
    local n0 = #rows
    if i == 1 and r.now and not (run or xrun) then NowRows(rows, s, r, st, verdict, st.bind)
    else StopRows(rows, s, i .. ". ", true, verdict, st.bind) end
    rows[n0 + 1].stopIndex = i
    for j = n0 + 2, #rows do rows[j].detailOf = i; rows[j].detailSig = s.sig; rows[j].ownerStop = s end
  end
  -- (Your changes, what you skipped, hid or chose, live in the window's footer: UI.lua.)

  -- On a Dungeon Run (or exploring), your questing route waits in its own card, with a button to switch back.
  if run or xrun then
    local qs = r.questStops or {}
    local back = QR.styleNames[(run or xrun).prev] or "Standard"
    CardOpen(rows, "questroute", "Quest route", C(GOLD, "QUEST ROUTE") .. "  " .. C(GREY, "waiting"),
      #qs .. (#qs == 1 and " stop" or " stops") .. " waiting")
    if xrun then
      local prevStyle = xrun.prev or "efficient"
      rows[#rows].button = { text = "Switch", onClick = function() QR.SetRouteStyle(prevStyle) end,
        tip = "Stop exploring and go back to " .. back .. " questing." }
      rows[#rows + 1] = { kind = "note", icon = "clock", text = "   " .. C(GREY, "Your " .. back ..
        " route, waiting while you explore. Switch to follow it now.") }
    else
      rows[#rows].button = { text = "Switch", onClick = function() if QR.EndDungeonRun then QR.EndDungeonRun("cancel") end end,
        tip = "End the Dungeon Run and go back to " .. back .. " questing." }
      rows[#rows + 1] = { kind = "note", icon = "clock", text = "   " .. C(GREY, "Your " .. back ..
        " route, waiting until you've been in and come back out. Switch to follow it now.") }
    end
    local shown = 0
    for _, s in ipairs(qs) do
      if shown >= 5 then break end
      StopRows(rows, s, "- ", false, verdict)
      shown = shown + 1
    end
    if #qs > shown then add("   " .. C(GREY, "+" .. (#qs - shown) .. " more stops")) end
  end

  local function stopSection(key, cardTitle, title, note, list)
    if #list == 0 then return end
    CardOpen(rows, key, cardTitle, C(GOLD, title) .. "  " .. C(GREY, note), #list .. (#list == 1 and " stop" or " stops") .. " - " .. note)
    for _, s in ipairs(list) do StopRows(rows, s, "- ", false, verdict) end
  end
  -- Class quests: core ones on the route, optional ones you can add
  local cq = st.classQuests
  if cq and (#cq.core > 0 or #cq.optional > 0) then
    local held = 0
    for _, o in ipairs(cq.optional) do if not o.added then held = held + 1 end end
    CardOpen(rows, "classq", "Class quests", C(GOLD, "CLASS QUESTS"),
      (#cq.core > 0 and (#cq.core .. " on the route") or "") .. ((#cq.core > 0 and held > 0) and " - " or "") ..
      (held > 0 and (held .. " optional") or ""))
    local seen = {}
    for _, c in ipairs(cq.core) do
      if not seen[c.q.id or c.q.title] then
        seen[c.q.id or c.q.title] = true
        rows[#rows + 1] = { kind = "item", icon = "star", quest = { id = c.q.id, title = c.q.title },
          text = "   " .. (c.q.title or "?") .. C(GOLD, "  " .. (c.what or "class quest")) ..
            C(GREY, c.q.bucket == "pickup" and "  - pick up; moved up the route" or "  - moved up the route") }
      end
    end
    for _, o in ipairs(cq.optional) do
      local id = o.id
      rows[#rows + 1] = { kind = "meta", icon = o.added and "check" or "dot",
        onClick = function() QR.SetClassOptIn(id, not o.added) end,
        text = "   " .. (o.q.title or "?") .. C(GREY, "  " .. (o.what or "optional")) ..
          (o.added and C(GREY, "  - added; click to leave it off") or C(GOLD, "  - optional, left off; click to add")) }
    end
  end

  stopSection("outofway", "Out of the way", "OUT OF THE WAY", "small reward for a long trip; fit in when passing", r.outOfWay or {})
  if r.budget and r.cut and #r.cut > 0 then
    stopSection("cut", "Doesn't fit in " .. r.budget.minutes .. " min", "DOESN'T FIT IN " .. r.budget.minutes .. " MIN",
      "the least XP for the time they take; next session", r.cut)
  end
  stopSection("otherzones", "Other zones", "OTHER ZONES", "not in this zone's plan", r.otherZones or {})
  stopSection("elsewhere", "Other continent", "OTHER CONTINENT", "when you next travel there", r.elsewhere or {})

  -- Legacy: what's left of the challenges Headway can route, with one-click switches
  local L = QR.LegacyData and QR.LegacyData()
  if L then
    local ex = L.explore
    CardOpen(rows, "legacy", "Legacy", C(GOLD, "LEGACY") .. "  " .. C(GREY, "challenges Headway can route"),
      "Explorer " .. ex.done .. "/" .. ex.total .. " zones")
    local parts = {}
    for _, c in ipairs(ex.byCont) do parts[#parts + 1] = c.name .. " " .. c.done .. "/" .. c.total end
    rows[#rows + 1] = { kind = "note", icon = "explore", text = "   " .. C(GOLD, "Explorer: ") .. ex.done .. " of " .. ex.total ..
      " zones explored" .. C(GREY, "  (" .. table.concat(parts, ", ") .. ")") }
    local here = st.player and st.player.mapID and ex.zones[(QR.MapName(st.player.mapID) or ""):lower()]
    if here and not here.done and here.left > 0 then
      local names = {}
      for _, sz in ipairs(here.subs) do if not sz.done and #names < 3 then names[#names + 1] = sz.name end end
      local exploring = (QR.Opt and QR.Opt("routeStyle")) == "explore"
      rows[#rows + 1] = { kind = "note", icon = "zone",
        onClick = not exploring and function() QR.SetRouteStyle("explore", here.name) end or nil,
        tip = not exploring and { "Explore " .. here.name, "Click: route through its undiscovered subzones (your questing route waits)" } or nil,
        text = "     " .. here.name .. ": " .. here.left .. (here.left == 1 and " subzone" or " subzones") .. " left" ..
          C(GREY, " (" .. table.concat(names, ", ") .. (here.left > #names and ", ..." or "") .. ")") ..
          (exploring and "" or C(GOLD, "  - click to explore")) }
    end
    if QR.LegacyLeveling and QR.LegacyLeveling() then
      rows[#rows + 1] = { kind = "note", icon = "check", text = "     Explore while questing: " .. C(GREEN, "on") ..
        C(GREY, "  (part of Legacy leveling" .. ((r.exploreOnTheWay or 0) > 0 and (": " .. r.exploreOnTheWay .. " on this route") or "") .. ")") }
    elseif (QR.Opt and QR.Opt("routeStyle")) ~= "explore" then
      local on = QR.ExploreOnTheWayOn and QR.ExploreOnTheWayOn()
      rows[#rows + 1] = { kind = "note", icon = on and "check" or "dot",
        onClick = function() QR.SetExploreOnTheWay(not on) end,
        tip = { "Explore while questing", "Undiscovered subzones that are a short detour from your route go on it (up to " ..
          QR.legacyRules.onTheWayMax .. ")." },
        text = "     Explore while questing: " .. (on and (C(GREEN, "on") .. C(GREY, ((r.exploreOnTheWay or 0) > 0 and
          ("  (" .. r.exploreOnTheWay .. " on this route)") or "  (none close enough right now)") .. "  - click to turn off"))
          or (C(GREY, "off") .. C(GOLD, "  - click to turn on"))) }
    end
    for _, t in ipairs(L.spelunker.tiers) do
      if not t.done then
        rows[#rows + 1] = { kind = "note", icon = "dungeon",
          onClick = function() if QR.ShowDungeonPicker then QR.ShowDungeonPicker(QR.last) end end,
          tip = { t.name, "Click: pick a dungeon for a Dungeon Run (ones you still need are marked)" },
          text = "   " .. C(GOLD, t.name .. ": ") .. (t.total - #t.left) .. " of " .. t.total ..
            C(GREY, "  - left: " .. table.concat(t.left, ", ")) }
        break
      end
    end
    for _, lvl in ipairs({ 25, 45, 60 }) do
      local ct = L.classTiers[lvl]
      if ct and not ct.done then
        rows[#rows + 1] = { kind = "note", icon = "trend", text = "   " .. C(GOLD, ct.name .. ": ") .. "reach level " .. lvl ..
          C(GREY, st.level < lvl and ("  (" .. (lvl - st.level) .. " to go)") or "") }
        break
      end
    end
    if L.valthalak and not L.valthalak.done and (st.level or 0) >= 55 then
      add("   " .. C(GOLD, "Lord Valthalak Laid to Rest: ") .. C(GREY, "the questline from An Earnest Proposition (level 60 dungeons)"))
    end
  end

  local function section(title, list, note, showRemaining, key, cardTitle)
    if #list == 0 then return end
    CardOpen(rows, key, cardTitle, C(GOLD, title) .. "  " .. C(GREY, note), #list .. (#list == 1 and " quest" or " quests"))
    for _, q in ipairs(list) do
      local extra = ""
      if showRemaining then
        local rem = Remaining(q)
        if rem ~= "" then extra = extra .. "  > " .. rem end
      end
      local pin
      if q.spot and q.spot.uiMap and q.spot.zx then
        extra = extra .. "  (" .. Where(QR.MapName(q.spot.uiMap), q.spot.zx, q.spot.zy) .. ")"
        pin = { uiMap = q.spot.uiMap, zx = q.spot.zx, zy = q.spot.zy, label = q.title }
      end
      if q.header then extra = extra .. "  [" .. q.header .. "]" end
      rows[#rows + 1] = { text = "   " .. QuestLabel(q) .. extra, pin = pin, quest = { id = q.id, title = q.title, where = pin },
        kind = "item", icon = "objective" }
    end
  end
  QR.RenderDungeons(rows, st, r, dungeons, indexReady)
  section("GROUP / ELITE", r.buckets.group, "bring friends", true, "group", "Group and elite")
  local style = QR.QuestingStyle and QR.QuestingStyle() or "efficient"
  section("LATER", r.buckets.later, style == "chill" and "too high for now, or left out by the Chill style" or "too high for now", false, "later", "Later")
  section("NO LOCATION DATA", r.buckets.nodata, "learned as you make progress, or select it in your quest log and type /hw mark", true, "nodata", "No location yet")
  QR.RenderAbandon(rows, abandon)
  if QR.RenderSession then QR.RenderSession(rows) end

  -- Gear
  local g = st.gear
  local word = verdict.level == "high" and C(ORANGE, "HIGH") or verdict.level == "medium" and C(MID, "MEDIUM") or C(GREEN, "LOW")
  local weakN = #g.empty + #g.poor + #g.outdated
  CardOpen(rows, "gear", "Gear", C(GOLD, "GEAR") .. "  priority: " .. word,
    (verdict.level == "high" and "high" or verdict.level == "medium" and "medium" or "low") .. " priority" ..
    (weakN > 0 and (" - " .. weakN .. " weak slot" .. (weakN == 1 and "" or "s")) or ""),
    verdict.level == "high" and "warn" or nil)
  add("   " .. verdict.advice)
  for _, reason in ipairs(verdict.reasons) do add("   - " .. reason) end
  if #g.empty > 0 then add("   Empty: " .. table.concat(g.empty, ", ")) end
  if #g.poor > 0 then add("   White/gray: " .. table.concat(g.poor, ", ")) end
  if #g.outdated > 0 then add("   Outdated: " .. table.concat(g.outdated, ", ")) end
  if verdict.level ~= "low" then
    add("   " .. C(GREY, "Gold on hand: " .. QR.FormatMoney(st.money) .. ". Cheap greens are enough; the weapon matters most."))
  end
  if QR.GS and QR.GS() then
    local okR, role = pcall(QR.GS().GetRole)
    if not okR then role = nil end
    add("   " .. C(GREY, "Quest rewards and dungeon gear are scored by GearScout" .. (role and (" for your " .. role .. " stats") or "") .. "."))
  end
  for _, b in ipairs(verdict.bagLater or {}) do
    local need = b.needs:find("^level ") and ("usable at " .. b.needs) or ("needs " .. b.needs .. ": train it at a weapon master")
    if b.needs == "Mail" or b.needs == "Plate Mail" then need = "needs " .. b.needs .. ": learned at level 40"
    elseif b.needs == "Shield" then need = "needs Shield: learn it from your class trainer" end
    rows[#rows + 1] = { kind = "note", icon = "gear", text = "   " .. C(GOLD, "In your bags: ") .. b.name ..
      C(GREY, "  (" .. QR.GSDescribe(b.pct, b.slot) .. ", " .. need .. ")"), item = b.link or (b.item and ("item:" .. b.item)) or nil }
  end
  if not (QR.GS and QR.GS()) and QR.GSInstalled and QR.GSInstalled() and QR.Opt("useGearScout") ~= false then
    add("   " .. C(GREY, "GearScout is still scanning; its scores will show here shortly."))
  end
  if QR.GSInstalled and QR.GSInstalled() then
    rows[#rows + 1] = { kind = "note", icon = "gear", text = C(GOLD, "Open GearScout"),
      onClick = function() QR.OpenGearScout() end, tip = { "GearScout", "Click: open GearScout's window (/gs ui)" } }
  end
  CardClose(rows)
  return rows
end


local DUNGEON_WORD = {
  high = "GOOD", medium = "MAYBE", low = "IF INVITED", wait = "TOO LOW", outgrown = "OUTGROWN",
}
local function DUNGEON_COLOR(level)
  return ({ high = GREEN, medium = MID, low = GREY, wait = GREY, outgrown = GREY })[level] or GREY
end

function QR.RenderSession(rows)
  local sum = QR.SessionSummary and QR.SessionSummary()
  if not sum or sum.time < 60 then return end
  local summary = "+" .. QR.FormatNumber(sum.xp) .. " xp  -  " .. QR.FormatTime(sum.time)
  CardOpen(rows, "session", "This session", C(GOLD, "THIS SESSION"), summary)
  local perHour = sum.time > 300 and math.floor(sum.xp / sum.time * 3600 / 100 + 0.5) * 100 or nil
  rows[#rows + 1] = { kind = "note", icon = "trend", text = "XP: +" .. QR.FormatNumber(sum.xp) ..
    (perHour and C(GREY, "  (~" .. QR.FormatNumber(perHour) .. " xp/hour)") or "") ..
    (sum.levels > 0 and ("  -  " .. sum.levels .. " level" .. (sum.levels == 1 and "" or "s")) or "") }
  rows[#rows + 1] = { kind = "note", icon = "check", text = "Stops done: " .. sum.stops .. "  -  turn-ins: " .. sum.turnins }
  rows[#rows + 1] = { kind = "note", icon = "clock", text = "Played: " .. QR.FormatTime(sum.time) }
  if sum.best then
    rows[#rows + 1] = { kind = "note", icon = "star", text = "Best stop: " .. sum.best.name .. C(GREY, "  (+" .. QR.FormatNumber(sum.best.xp) .. " xp)") }
  end
  CardClose(rows)
end

function QR.RenderDungeons(rows, st, r, dungeons, indexReady)
  local function add(text, pin, quest) rows[#rows + 1] = { text = text or "", pin = pin, quest = quest } end
  dungeons = dungeons or {}
  local covered = {}
  if #dungeons > 0 or not indexReady then
    local parts = {}
    for i = 1, math.min(2, #dungeons) do
      local d = dungeons[i]
      parts[#parts + 1] = (d.name:gsub("^The ", "")) .. " " .. (DUNGEON_WORD[d.level] or "?"):lower()
    end
    CardOpen(rows, "dungeons", "Dungeons", C(GOLD, "DUNGEONS") .. "  " .. C(GREY, "options if you can get a group (Forever dungeons give most of their XP through quests)"),
      #parts > 0 and table.concat(parts, " - ") or "checking...")
  end
  if not indexReady then
    add("   " .. C(GREY, "Still checking which dungeon quests you could pick up..."))
  end
  for _, d in ipairs(dungeons) do
    local word = C(DUNGEON_COLOR(d.level), DUNGEON_WORD[d.level] or "?")
    rows[#rows + 1] = { text = string.format("%s (%d-%d)  %s", d.name, d.minL, d.maxL, word), pin = d.entrance,
      kind = "stop", title = string.format("%s (%d-%d)", d.name, d.minL, d.maxL), right = word, icon = "dungeon" }
    add("   " .. (d.advice or ""))
    if d.level ~= "wait" and d.level ~= "outgrown" then
      local cur = QR.DungeonRun and QR.DungeonRun()
      if cur and cur.name == d.name then
        rows[#rows + 1] = { kind = "note", icon = "check", text = "   " .. C(GREEN, "Dungeon Run under way") .. C(GREY, ": the route leads here") }
      else
        local target = d
        rows[#rows + 1] = { kind = "meta", icon = "next", onClick = function() if QR.BeginDungeonRun then QR.BeginDungeonRun(target) else QR.SetRouteStyle("dungeon", target) end end,
          text = "   " .. C(GOLD, "Start a Dungeon Run") .. C(GREY, ": quests to pick up, then the entrance") }
      end
    end
    for _, reason in ipairs(d.reasons) do add("   - " .. reason) end
    for _, q in ipairs(d.log) do
      covered[q] = true
      local rem = Remaining(q)
      add("   " .. QuestLabel(q) .. (rem ~= "" and ("  > " .. rem) or ""), nil, { id = q.id, title = q.title, where = d.entrance })
    end
    if d.level ~= "wait" and d.level ~= "outgrown" then
      local shown = 0
      for _, a in ipairs(d.avail) do
        if shown >= QR.dungeonRules.maxListed then
          add("   " .. C(GREY, "...and " .. (#d.avail - shown) .. " more"))
          break
        end
        shown = shown + 1
        local label = C(QR.colorHex[a.color] or "ffffff", "[" .. a.level .. "] " .. a.title)
        local word = QR.colorWord[a.color] or ""
        if word ~= "" then label = label .. " (" .. word .. ")" end
        local from = a.starter and a.starter.name or "unknown"
        local pin = a.starter and a.starter.uiMap and a.starter.zx and
          { uiMap = a.starter.uiMap, zx = a.starter.zx, zy = a.starter.zy, label = a.starter.name } or nil
        if pin then from = from .. " (" .. Where(QR.MapName(pin.uiMap), pin.zx, pin.zy) .. ")" end
        add("   " .. C(GREY, a.notYet and "Next level: " or "Pick up: ") .. label .. "  > " .. from, pin,
          { id = a.id, title = a.title, where = pin, notInLog = true })
      end
    end
  end
  -- Dungeon/raid quests the analysis doesn't cover (raids, or dungeons outside its list).
  local rest = {}
  for _, q in ipairs(r.buckets.dungeon or {}) do
    if not covered[q] then rest[#rest + 1] = q end
  end
  if #rest > 0 then
    CardOpen(rows, "raid", "Other dungeon and raid quests", C(GOLD, "OTHER DUNGEON / RAID QUESTS") .. "  " .. C(GREY, "need a group"),
      #rest .. (#rest == 1 and " quest" or " quests"))
    for _, q in ipairs(rest) do
      local rem = Remaining(q)
      add("   " .. QuestLabel(q) .. (rem ~= "" and ("  > " .. rem) or "") .. (q.header and ("  [" .. q.header .. "]") or ""),
        nil, { id = q.id, title = q.title })
    end
  end
end

function QR.RenderAbandon(rows, ab)
  if not ab or (#ab.entries == 0 and not ab.overflow) then return end
  local function add(text, quest) rows[#rows + 1] = { text = text or "", quest = quest, kind = quest and "item" or nil, icon = quest and "abandon" or nil } end
  local nA = 0
  for _, e in ipairs(ab.entries) do if e.tier == "abandon" then nA = nA + 1 end end
  CardOpen(rows, "abandon", "Abandon", C(GOLD, "ABANDON") .. "  " .. C(GREY, "frees quest log space (" .. ab.count .. " of " .. ab.capacity .. " used)"),
    (nA > 0 and (nA .. " to drop, ") or "") .. (#ab.entries - nA) .. " to consider - log " .. ab.count .. "/" .. ab.capacity,
    ab.overflow and "warn" or nil)
  local o = ab.overflow
  if o then
    rows[#rows + 1] = { kind = "note", icon = "alert", text = C(ORANGE, "The route's " .. o.pickups .. " pick-up" ..
      (o.pickups == 1 and "" or "s") .. " won't fit: ") .. "your log runs out of room at stop " .. o.stop ..
      ". Free " .. o.need .. " slot" .. (o.need == 1 and "" or "s") .. " before then" ..
      (#ab.entries > 0 and " (the quests below are the best to drop)" or ", or skip " .. (o.need == 1 and "a pick-up" or "some pick-ups")) .. "." }
  end
  local lastTier
  for _, e in ipairs(ab.entries) do
    if e.tier ~= lastTier then
      lastTier = e.tier
      if e.tier == "abandon" then
        add("   " .. C(ORANGE, "Abandon these:"))
      else
        add("   " .. C(MID, "Consider abandoning:") .. "  " ..
          C(GREY, ab.nearlyFull and "your log is nearly full, so these help too" or "optional while you have room"))
      end
    end
    local q = e.q
    add("   " .. QuestLabel(q) .. C(GREY, "  - " .. table.concat(e.reasons, "; ")),
      { id = q.id, title = q.title, where = q.spot })
  end
  add("   " .. C(GREY, "Click a quest to open it in your quest log, where you can abandon it."))
end

-- The compact tracker: the next two stops and the gear priority if it matters.
function QR.RenderCompact(st, r, tinfo, verdict, dungeons)
  UsePalette()
  local rows = {}
  local pausedIn = QR.InstancePaused and QR.InstancePaused()
  if pausedIn then
    rows[#rows + 1] = { kind = "note", icon = "clock", text = C(GOLD, "Route paused") .. C(GREY, " - " .. pausedIn) }
    local s1 = r.stops[1]
    if s1 then rows[#rows + 1] = { kind = "note", icon = "next", text = C(GREY, "Afterwards: ") .. Where(QR.MapName(s1.uiMap), s1.zx, s1.zy) } end
    return rows
  end
  local here = QR.ArrivalChecklist and QR.ArrivalChecklist()
  if r.now and r.stops[1] then NowRows(rows, r.stops[1], r, st, verdict, st.bind, true)
  elseif here then
    HereRows(rows, here, r.stops[1])
  elseif r.stops[1] then StopRows(rows, r.stops[1], "1. ", true, verdict, st.bind) end
  local s2 = r.stops[2]
  if s2 and not rows.nowThen then
    local mode = s2.travel and s2.travel.mode or "walk"
    local how = (mode == "fly") and " (fly)" or (mode == "hearth" or mode == "hearth+fly") and " (hearth)" or ""
    rows[#rows + 1] = { kind = "note", icon = "next", text = C(GREY, "Then: ") .. Where(QR.MapName(s2.uiMap), s2.zx, s2.zy) .. how }
  end
  if #r.stops == 0 then rows[#rows + 1] = { text = "Nothing routable right now." } end
  if verdict.level ~= "low" then
    rows[#rows + 1] = { kind = "note", icon = "gear", text = C(GOLD, "Gear: ") .. (verdict.level == "high" and C(ORANGE, "HIGH") or C(MID, "MEDIUM")) }
  end
  local top = dungeons and dungeons[1]
  if top and top.level == "high" and not r.dungeonRun then
    rows[#rows + 1] = { kind = "note", icon = "dungeon", text = C(GREY, "Option: ") .. top.name .. C(GREY, " with a group"), pin = top.entrance }
  end
  return rows
end

function QR.StripColors(s)
  return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- Plain text for pasting to Claude: raw facts first, then the addon's own plan.
function QR.ExportText(st, r, tinfo, verdict, rows)
  local L = {}
  local function add(s) L[#L + 1] = s or "" end
  add("== Headway export (WoW Forever) ==")
  add(string.format("%s - level %d %s (%s)", st.name or "?", st.level, st.class or "?", st.faction or "?"))
  if st.xpMax > 0 then
    add(string.format("XP: %d / %d (%.0f%%), rested: %d", st.xp, st.xpMax, st.xp / st.xpMax * 100, st.rested or 0))
  end
  local p = st.player
  add("Location: " .. (st.zone or "?") .. ((st.subzone and st.subzone ~= "") and (" / " .. st.subzone) or "") ..
    ((p and p.zx) and string.format(" @ %.1f, %.1f", p.zx, p.zy) or ""))
  local hs = tinfo.hearthStatus
  add("Hearth: " .. (st.bind or "?") .. " (" .. (not hs.have and "no hearthstone" or hs.ready and "ready" or ("cooldown " .. QR.FormatTime(hs.remaining))) .. ")")
  local names = {}
  for _, n in ipairs(QR.KnownTaxi()) do names[#names + 1] = n.name end
  add("Flight paths known: " .. (#names > 0 and table.concat(names, "; ") or "none recorded yet"))
  add("Gold: " .. QR.FormatMoney(st.money))
  add("Deaths in the last hour: " .. (verdict.deaths or 0))
  add("")

  add("== Quest log ==")
  local header
  for _, q in ipairs(st.quests) do
    if q.header ~= header then
      header = q.header
      add("# " .. (header or "?"))
    end
    local tags = {}
    if q.complete then tags[#tags + 1] = "COMPLETE" end
    if q.elite then tags[#tags + 1] = "elite" end
    if q.dungeon then tags[#tags + 1] = "dungeon" end
    tags[#tags + 1] = q.color or "?"
    add(string.format("[%s] %s (%s) id=%s", tostring(q.level or "?"), q.title or "?", table.concat(tags, ", "), tostring(q.id)))
    for _, o in ipairs(q.objectives) do add("   " .. (o.finished and "[x] " or "[ ] ") .. o.text) end
  end
  add("")

  add("== Equipped gear ==")
  for _, s in ipairs(st.gear.slots) do
    local line = s.label .. ": " .. (s.name or "(empty)")
    if s.state ~= "ok" then line = line .. "  <- " .. s.state end
    add(line)
  end
  add("")

  add("== Headway's plan ==")
  for _, row in ipairs(rows) do add(QR.StripColors(row.text)) end
  return table.concat(L, "\n")
end

-- One call that does everything; returns all the pieces the window needs.
function QR.Compute()
  if QR.ScanBags then QR.YPcall(QR.ScanBags) end
  local st = QR.Gather()
  QR.MaybeYield()
  local r = QR.BuildRoute(st)
  QR.MaybeYield()
  local verdict = QR.GearVerdict(st, r)
  QR.MaybeYield()
  local dungeons, indexReady = {}, true
  if QR.DungeonAnalysis then
    local ok, d, ready = QR.YPcall(QR.DungeonAnalysis, st, verdict)
    if ok then dungeons, indexReady = d or {}, ready end
  end
  QR.MaybeYield()
  -- A dungeon run (from the session picker) replaces the stops with the way to the dungeon.
  local inRun = false
  if QR.ApplyDungeonRun then
    local ok, applied = QR.YPcall(QR.ApplyDungeonRun, r, st, dungeons)
    inRun = ok and applied or false
  end
  -- Exploring (Legacy: Explorer) replaces them with the way through a zone's undiscovered subzones.
  if not inRun and QR.ApplyExploreRoute then
    local ok, applied = QR.YPcall(QR.ApplyExploreRoute, r, st)
    inRun = ok and applied or false
  end
  if not inRun and QR.ApplyExploreOnTheWay then QR.YPcall(QR.ApplyExploreOnTheWay, r, st) end
  if not inRun and verdict.ah and verdict.ah.x and not (QR.IsSkippedKind and QR.IsSkippedKind("ah")) then
    local ah = verdict.ah
    table.insert(r.stops, 1, {
      kind = "ah", cont = ah.cont, x = ah.x, y = ah.y, uiMap = ah.uiMap, zx = ah.zx, zy = ah.zy,
      label = ah.label, items = {}, value = 0,
    })
  end
  local tinfo = QR.AdviseLegs(r.stops, st)
  QR.MaybeYield()
  if QR.FoldHearthStops then
    local ok, moved = QR.YPcall(QR.FoldHearthStops, r, tinfo)
    if ok and moved then tinfo = QR.AdviseLegs(r.stops, st) end
  end
  if QR.MarkLevelUps then
    local ok, added = QR.YPcall(QR.MarkLevelUps, r, st)
    if ok and added then tinfo = QR.AdviseLegs(r.stops, st) end
  end
  -- neighbouring stops are one place (Steps.lua), with the trainer or turn-in next door in it
  if QR.MergeNearbyStops then
    local ok, merged = QR.YPcall(QR.MergeNearbyStops, r)
    if ok and merged then tinfo = QR.AdviseLegs(r.stops, st) end
  end
  if QR.ApplyBudget then
    local ok, t2 = QR.YPcall(QR.ApplyBudget, r, st, tinfo, QR.Opt and QR.Opt("budget") or 0)
    if ok and t2 then tinfo = t2 end
  end
  if r.cut and #r.cut > 0 and QR.MarkLevelUps then QR.YPcall(QR.MarkLevelUps, r, st, true) end
  if QR.HearthTip then QR.YPcall(QR.HearthTip, r, st, tinfo) end
  if QR.FlightPathTips then QR.YPcall(QR.FlightPathTips, r, st) end
  QR.MaybeYield()
  QR.MaybeYield()
  local abandon
  if QR.AbandonAnalysis then
    local ok, a = QR.YPcall(QR.AbandonAnalysis, st, r, dungeons)
    if ok then abandon = a end
  end
  QR.MaybeYield()
  -- the first place's steps, and the one that's Now (Steps.lua)
  if QR.BuildSteps and r.stops[1] then
    local ok, steps = QR.YPcall(QR.BuildSteps, r.stops[1], st.player)
    if ok then
      r.steps = steps
      local ok2, now = QR.YPcall(QR.PickNow, steps, st.player)
      if ok2 then r.now = now end
    end
  end
  local rows = QR.Render(st, r, tinfo, verdict, dungeons, indexReady, abandon)
  return { st = st, route = r, travel = tinfo, verdict = verdict, rows = rows, dungeons = dungeons, abandon = abandon,
    dungeonsReady = indexReady }
end
