-- PMD 85 tape (on the PMD 85-2A, which loads what the 85-1 ends on "?"):
-- MGLD <file number> in the monitor, the number from the software list's
-- usage note (MGLD nn / LOAD nn) or the tape's first file header. Typed key
-- by key through the keyboard fields (the natural keyboard types only
-- digits here), 0.1 s down and 0.2 s up. The cassette runs from power-on: it
-- is stopped and rewound at once, played once the command is typed, and the
-- command entered half a second later (entered before the tape plays, the
-- load ends at once on "?"). A program that does not start itself leaves the
-- CPU in the monitor's ROM: JUMP to the start address in its header.
local game, hash, item = "@GAME@", "@HASH@", "@ITEM@"
local function readf(p)
  if p == "" or p:sub(1, 1) == "@" then return nil end
  local f = io.open(p, "rb"); if not f then return nil end
  local d = f:read("a"); f:close(); return d
end
local num, start = "00", ""
do
  local want
  local x = readf(hash)
  local s = x and x:find('<software name="' .. item .. '"', 1, true)
  if s then
    local body = x:sub(s, x:find("</software>", s, true) or #x)
    local u = body:match('<info name="usage" value="([^"]*)"') or ""
    want = u:match("MGLD (%x%x)") or u:match("LOAD (%x%x)")
  end
  -- PTP headers: eight zero bytes, a run of 0x55, then number, type, start
  local d = readf(game) or ""
  local p = 1
  while true do
    local a, b = d:find("\0\0\0\0\0\0\0\0\85\85\85\85\85\85\85\85\85\85+", p)
    if not a then break end
    local n, lo, hi = d:byte(b + 1), d:byte(b + 3), d:byte(b + 4)
    if n and (not want or tonumber(want, 16) == n) then
      num = string.format("%02X", n)
      if lo and hi then start = string.format("%04X", hi * 256 + lo) end
      break
    end
    p = b + 1
  end
  if want and num == "00" and tonumber(want, 16) ~= 0 then num = want:upper() end
end
local names = {[" "]="Space", ["\r"]="EOL1", ["0"]="0  -", ["1"]="1  !", ["2"]="2  \"",
  ["3"]="3  #", ["4"]="4  $", ["5"]="5  %", ["6"]="6  &", ["7"]="7  '", ["8"]="8  (", ["9"]="9  )"}
local function fname(c) return names[c] or (c:lower() .. "  " .. c:upper()) end
local function field(name)
  for tag, port in pairs(manager.machine.ioport.ports) do
    for n, f in pairs(port.fields) do if n == name then return f end end
  end
end
local q, qi, qt, held = {}, 1, 0, nil
local function type_text(s) q = {}; qi = 1; for c in s:gmatch(".") do q[#q + 1] = c end end
local stage, t1, stopped = 0, 0, false
gameflix_pmd = emu.add_machine_frame_notifier(function()
  local t = manager.machine.time:as_double()
  if qi <= #q and t >= qt then
    if held then held:clear_value(); held = nil; qi = qi + 1; qt = t + 0.2
    else held = field(fname(q[qi])); if held then held:set_value(1) else qi = qi + 1 end; qt = t + 0.1 end
  end
  local idle = qi > #q and not held
  if not stopped and t >= 0.5 then
    for _, c in pairs(manager.machine.cassettes) do c:stop(); pcall(function() c:seek(0, "set") end) end
    stopped = true
  end
  if stage == 0 and t >= 4 then type_text("MGLD " .. num); stage = 1
  elseif stage == 1 and idle then
    for _, c in pairs(manager.machine.cassettes) do c:play() end; t1 = t; stage = 2
  elseif stage == 2 and t >= t1 + 0.5 then type_text("\r"); stage = 3
  elseif stage == 3 and idle then
    for _, c in pairs(manager.machine.cassettes) do
      if c.length > 0 and c.position >= c.length - 0.2 then stage = 4; t1 = t end
    end
  elseif stage == 4 and t >= t1 + 3 then
    local pc = manager.machine.devices[":maincpu"].state["PC"].value
    if start ~= "" and pc >= 0x8000 and pc < 0x9000 then type_text("JUMP " .. start .. "\r") end
    stage = 5
  end
end)
