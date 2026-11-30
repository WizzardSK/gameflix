-- DEC Rainbow 100, CP/M in drive A and a game disk in drive B (TOSEC's games,
-- all STORY.CMD). The keyboard-language menu, shown while the NVRAM holds no
-- setting, starts on the empty line under United Kingdom, where Select does
-- nothing: seven Ups to United States, Select. A at the boot menu, then B: and
-- STORY (B:STORY from A> looks for its data on drive A). Keys are LK201 fields.
local plan = {}
local function hold(t, n, d)
  plan[#plan + 1] = {t, n, 1}; plan[#plan + 1] = {t + d, n, 0}
end
local function typ(t, keys)
  for _, n in ipairs(keys) do hold(t, n, 0.3); t = t + 0.6 end
end
for k = 0, 6 do hold(38 + k, "Up", 0.2) end
hold(46, "Select", 0.8)
hold(64, "A", 0.5)
hold(87, "B", 0.3); hold(88, "Shift", 1.0); hold(88.3, ";", 0.3); hold(90, "Return", 0.3)
typ(97, {"S", "T", "O", "R", "Y", "Return"})
table.sort(plan, function(x, y) return x[1] < y[1] end)
-- The NVRAM with the language in it would start the machine past that menu, so
-- none is kept: removed when the machine stops, which is after MAME saves it,
-- and one from before is removed at the start, with a hard reset.
local function forget()
  local dir, gone = manager.machine.options.entries["nvram_directory"]:value(), false
  for _, n in ipairs({"nvram", "rtc"}) do
    if os.remove(dir .. "/rainbow/" .. n) then gone = true end
  end
  return gone
end
gameflix_rainbowstop = emu.add_machine_stop_notifier(forget)
local i, fields = 1, nil
gameflix_rainbow = emu.add_machine_frame_notifier(function()
  local t = manager.machine.time:as_double()
  if not fields then
    if forget() then manager.machine:hard_reset() end
    fields = {}
    for tag, port in pairs(manager.machine.ioport.ports) do
      if tag:find("lk201") then for n, fl in pairs(port.fields) do fields[n] = fl end end
    end
  end
  while plan[i] and t >= plan[i][1] do
    local fl = fields[plan[i][2]]
    if fl then if plan[i][3] == 1 then fl:set_value(1) else fl:clear_value() end end
    i = i + 1
  end
end)
