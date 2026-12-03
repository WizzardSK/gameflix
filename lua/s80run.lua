-- Super-80 tape: BASIC from the monitor (GD000) and LOAD for a "LOAD while in
-- BASIC" note, else the monitor's L; the tape played once the command is
-- typed; RUN or the note's G<addr> when it has run out. Each step waits for
-- the one before it: typed all at once, the keys were lost while BASIC
-- started. The model is the one the software list names for the tape
-- (-gameflix_compat in the table): on the plain V1.2 hardly any loaded.
local hash, item = "@HASH@", "@ITEM@"
local basic, go = true, ""
local function readf(p)
  if p == "" or p:sub(1, 1) == "@" then return nil end
  local f = io.open(p, "rb"); if not f then return nil end
  local d = f:read("a"); f:close(); return d
end
do
  local x = readf(hash)
  local s = x and x:find('<software name="' .. item .. '"', 1, true)
  if s then
    local body = x:sub(s, x:find("</software>", s, true) or #x)
    local u = body:match('<info name="usage" value="([^"]*)"') or ""
    local g = u:match("(G%x+) to run")
    if g and not u:find("LOAD while in BASIC", 1, true) then basic, go = false, g end
  end
end
local s, t1 = 0, 0
local function post(x) manager.machine.natkeyboard:post(x) end
gameflix_s80 = emu.add_machine_frame_notifier(function()
  local t = manager.machine.time:as_double()
  if s == 0 and t >= 3 then
    if basic then post("GD000\r"); s = 1 else post("L\r"); s = 2; t1 = t end
  elseif s == 1 and t >= 9 then post("LOAD\r"); s = 2; t1 = t
  elseif s == 2 and t >= t1 + 2 and manager.machine.natkeyboard.empty then
    for _, c in pairs(manager.machine.cassettes) do c:play() end
    s = 3
  elseif s == 3 then
    for _, c in pairs(manager.machine.cassettes) do
      if c.length > 0 and c.position >= c.length - 0.2 then s = 4; t1 = t end
    end
  elseif s == 4 and t >= t1 + 3 then
    if basic then post("RUN\r") else post(go .. "\r") end
    s = 5
  end
end)
