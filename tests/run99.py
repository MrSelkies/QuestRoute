exec(open("run20.py").read().split('if sc == "route":')[0])
# What a service step says to do, for every kind of service stop. An explore stop's step said
# SELL JUNK with half-empty bags (Sam, 5 Dec: Darkcloud Pinnacle), because every kind without its
# own word fell through to SELL JUNK. Also: the steps of a real explore stop.
rt.execute("""
  TL = {}
  local function tl(s) TL[#TL+1] = s end
  local ok, e = pcall(function()
  local QR = QuestRouteCore
  for _, k in ipairs({ 'trainer', 'repair', 'vendor', 'ah', 'explore', 'dungeon', 'flightMaster' }) do
    tl(k .. ': ' .. QR.ServiceStepWord(k))
  end
  local steps = QR.BuildSteps({ kind = 'explore', label = 'Darkcloud Pinnacle', why = 'explore Darkcloud Pinnacle',
    cont = 1, x = 0, y = 0, uiMap = 1441, zx = 40, zy = 40, items = {} })
  for _, st in ipairs(steps) do
    for _, sv in ipairs(st.services or {}) do tl('explore stop step: ' .. QR.ServiceStepWord(sv.kind) .. ' - ' .. tostring(sv.why)) end
  end
  end)
  if not ok then TL[#TL+1] = 'ERROR: ' .. tostring(e) end
""")
for l in rt.eval("TL").values(): print(l)
