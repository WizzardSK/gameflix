-- DEC Rainbow 100: United States at the keyboard-language menu (seven Ups from
-- the empty line it starts on, Select; shown while the NVRAM holds no setting),
-- then A at the boot menu for a disk that starts by itself in drive A. A disk
-- with a program only is started from CP/M-86/80 2.1 in drive C or MS-DOS 2.11
-- in drive D (A: and the program's name). Keys are LK201 fields.
local item = "@ITEM@"
local cpm = {mbasic86 = "MBASIC", gsx86 = "UTILITY", sysover = "LEARN"}
local dos = {wp4 = "WP", decnet = "SETHOST"}
local drive, cmd, t0 = "A", nil, 90
if cpm[item] then drive, cmd = "C", cpm[item]
elseif dos[item] then drive, cmd, t0 = "D", dos[item], 100
elseif item:find("^WPS%-PLUS Rainbow") then drive, cmd, t0 = "D", item:find("Disk 5") and "INSTALL" or "WPS", 100
elseif item:find("^WPS%-PLUS WKST") then drive, cmd, t0 = "D", "PATCH", 100 end
local plan = {}
local function hold(t, n, d)
  plan[#plan + 1] = {t, n, 1}; plan[#plan + 1] = {t + d, n, 0}
end
for k = 0, 6 do hold(38 + k, "Up", 0.2) end
hold(46, "Select", 0.8)
hold(64, drive, 0.5)
if cmd then
  local t = t0
  -- MS-DOS asks for the date and the time first
  if drive == "D" then hold(t, "Return", 0.3); hold(t + 6, "Return", 0.3); t = t + 12 end
  hold(t, "A", 0.3); hold(t + 0.6, "Shift", 1.0); hold(t + 0.9, ";", 0.3)
  hold(t + 2, "Return", 0.3); t = t + 10
  for ch in cmd:gmatch(".") do hold(t, ch, 0.3); t = t + 0.6 end
  hold(t, "Return", 0.3)
end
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
gameflix_rainbowboot = emu.add_machine_frame_notifier(function()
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
