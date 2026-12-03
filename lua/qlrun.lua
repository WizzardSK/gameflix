-- Sinclair QL: F1 at the start screen (monitor mode). A SuperBASIC listing
-- (.bas, given with -gameflix_nomedia) is then typed and RUN; a microdrive
-- (-utap1) boots its BOOT file by itself. Typing takes about 0.2 s a
-- character (the keyboard goes through the 8049).
local game = "@GAME@"
local prog = ""
if game:lower():sub(-4) == ".bas" then
  local f = io.open(game, "rb")
  if f then
    prog = f:read("a"):gsub("\r", ""); f:close()
    if prog:sub(-1) ~= "\n" then prog = prog .. "\n" end
  end
end
local stage, t1, f1 = 0, 0, nil
local function field(name)
  for tag, port in pairs(manager.machine.ioport.ports) do
    for n, f in pairs(port.fields) do if n == name then return f end end
  end
end
gameflix_ql = emu.add_machine_frame_notifier(function()
  local t = manager.machine.time:as_double()
  if stage == 0 and t >= 3 then
    f1 = field("F1"); if f1 then f1:set_value(1) end; stage = 1; t1 = t
  elseif stage == 1 and t >= t1 + 0.2 then
    if f1 then f1:clear_value() end; stage = 2; t1 = t
  elseif stage == 2 and t >= t1 + 4 then
    if prog ~= "" then manager.machine.natkeyboard:post(prog) end
    stage = 3
  elseif stage == 3 and manager.machine.natkeyboard.empty then
    if prog ~= "" then manager.machine.natkeyboard:post("RUN\n") end
    stage = 4
  end
end)
