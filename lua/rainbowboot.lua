-- DEC Rainbow 100, a disk that starts by itself in drive A: United States at
-- the keyboard-language menu (seven Ups from the empty line it starts on,
-- Select; shown while the NVRAM holds no setting), then A at the boot menu.
-- Keys are LK201 fields.
local plan = {}
local function hold(t, n, d)
  plan[#plan + 1] = {t, n, 1}; plan[#plan + 1] = {t + d, n, 0}
end
for k = 0, 6 do hold(38 + k, "Up", 0.2) end
hold(46, "Select", 0.8)
hold(64, "A", 0.5)
table.sort(plan, function(x, y) return x[1] < y[1] end)
local i, fields = 1, nil
gameflix_rainbowboot = emu.add_machine_frame_notifier(function()
  local t = manager.machine.time:as_double()
  if not fields then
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
