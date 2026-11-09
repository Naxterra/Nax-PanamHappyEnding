-- Panam Happy Ending: CET helper.
-- Writes the mod's single log file (PanamHappyEnding.log in this folder) and offers test commands
-- in the CET console. Every line from the Redscript side arrives through PHELogSink.Write.
--
-- CET runs every mod in its own environment, so the console cannot see this file's globals.
-- The commands are reached through the table this file returns:
--   GetMod("PanamHappyEnding").VoiceTest()

local PHE = {}

local sinceKick = 0

-- CET's own spdlog file keeps recent lines in memory, so a test could not be read until the
-- game closed. Each line is appended and the file closed again, which writes it out at once.
-- spdlog stays the fallback if the file cannot be opened.
local logFile = "PanamHappyEnding.log"

local function log(line)
  local ok, written = pcall(function()
    local handle = io.open(logFile, "a")
    if handle == nil then
      return false
    end
    handle:write("[" .. os.date("%Y-%m-%d %H:%M:%S") .. "] " .. line .. "\n")
    handle:close()
    return true
  end)
  if not ok or not written then
    spdlog.info(line)
  end
end

local function say(line)
  print(line)
  log(line)
end

local function quests()
  return Game.GetQuestsSystem()
end

local function setFact(name, value)
  quests():SetFactStr(name, value)
end

local function getFact(name)
  return quests():GetFactStr(name)
end

local function system(name)
  local container = Game.GetScriptableSystemsContainer()
  if container == nil then
    return nil
  end
  return container:Get(CName.new(name))
end

-- Collects lines that Redscript wrote before this helper was observing them. The ready state
-- lives in the Redscript sink, so a sink created for a new game session is picked up again.
local function takeBacklog()
  local sink = system("PanamHappyEnding.PHELogSink")
  if sink == nil or sink:IsReady() then
    return
  end
  local backlog = sink:TakeBacklog()
  for _, line in ipairs(backlog) do
    log(line)
  end
end

registerForEvent("onInit", function()
  -- Lines that arrive before the sink is ready stay in its backlog and are logged once from there.
  Observe("PanamHappyEnding.PHELogSink", "Write", function(sink, line)
    if sink:IsReady() then
      log(line)
    end
  end)
  log("[PHE][cet] helper loaded")
end)

-- Every 5 seconds: collect the start-up backlog once, and let the companion's watchdog restart
-- its tick loop if it ever stopped.
registerForEvent("onUpdate", function(delta)
  sinceKick = sinceKick + delta
  if sinceKick < 5 then
    return
  end
  sinceKick = 0
  takeBacklog()
  local companion = system("PanamHappyEnding.PHECompanion")
  if companion ~= nil then
    companion:Kick()
  end
end)

-- Voice tests ---------------------------------------------------------------

function PHE.VoiceTest()
  local companion = system("PanamHappyEnding.PHECompanion")
  if companion == nil then
    say("[PHE][cet] the companion system is not running yet; load a save first")
    return
  end
  say("[PHE][cet] PHE.VoiceTest(): asking Panam to say the test line")
  companion:TestLine(false)
end

function PHE.VoiceTestVariant()
  local companion = system("PanamHappyEnding.PHECompanion")
  if companion == nil then
    say("[PHE][cet] the companion system is not running yet; load a save first")
    return
  end
  say("[PHE][cet] PHE.VoiceTestVariant(): asking Panam to say the line that has a separate male V recording")
  companion:TestLine(true)
end

function PHE.VoiceStatus()
  local companion = system("PanamHappyEnding.PHECompanion")
  if companion == nil then
    say("[PHE][cet] the companion system is not running yet; load a save first")
    return
  end
  say("[PHE][status] " .. companion:Status())
end

-- Shared epilogue test helpers ------------------------------------------------

local function epilogue()
  local system = system("PanamHappyEnding.PHEEpilogue")
  if system == nil then
    say("[PHE][cet] the epilogue system is not running yet; load a save first")
  end
  return system
end

-- Prints V's position, for example to measure where a quest marker is.
function PHE.Here()
  local position = Game.GetPlayer():GetWorldPosition()
  say(string.format("[PHE][position] V is at %.2f, %.2f, %.2f", position.x, position.y, position.z))
end

-- Partner test helpers --------------------------------------------------------

local function partner()
  local system = system("PanamHappyEnding.PHEPartner")
  if system == nil then
    say("[PHE][cet] the partner system is not running yet; load a save first")
  end
  return system
end

function PHE.PartnerStatus()
  local system = partner()
  if system ~= nil then
    say("[PHE][partner] " .. system:Status())
  end
end

-- Sends her next text now (moves the clock to noon if it is night).
function PHE.PartnerNextText()
  local system = partner()
  if system ~= nil then
    system:DebugNextText()
  end
end

-- Acts as if V had just slept in a bed (moves the clock to 08:00 if needed). With Panam within
-- 12 m, the morning conversation follows.
function PHE.SimulateSleep()
  local system = partner()
  if system ~= nil then
    system:DebugSleep()
  end
end

-- Opens an evening invitation for tonight and moves the clock to 20:00.
function PHE.PartnerInvite()
  local system = partner()
  if system ~= nil then
    system:DebugInvite()
  end
end

-- Relationship model helpers ---------------------------------------------------

local function relationship()
  local system = system("PanamHappyEnding.PHERelationship")
  if system == nil then
    say("[PHE][cet] the relationship model is not running yet; load a save first")
  end
  return system
end

-- Stage, closeness, mood, grudges and when V last saw her.
function PHE.RelationStatus()
  local system = relationship()
  if system ~= nil then
    say("[PHE][relationship] " .. system:Status())
  end
end

-- Sets her mood for the given game hours (0 keeps it until they make up).
-- Moods: 0 calm, 1 happy, 2 worried, 3 annoyed, 4 angry, 5 hurt.
function PHE.SetMood(mood, hours)
  local system = relationship()
  if system ~= nil then
    system:DebugSetMood(mood, hours or 2)
    PHE.RelationStatus()
  end
end

function PHE.SetCloseness(value)
  local system = relationship()
  if system ~= nil then
    system:DebugSetCloseness(value)
    PHE.RelationStatus()
  end
end

-- Starts the grudge for days without seeing her. Her text arrives between 09:00 and 22:00.
function PHE.SimulateAbsence()
  local system = relationship()
  if system ~= nil then
    system:DebugAbsence()
    PHE.RelationStatus()
  end
end

-- Starts the grudge for a missed evening.
function PHE.SimulateMissed()
  local system = relationship()
  if system ~= nil then
    system:DebugMissed()
    PHE.RelationStatus()
  end
end

-- Ends every grudge as if they had made up at the camp.
function PHE.MakeUp()
  local system = relationship()
  if system ~= nil then
    system:DebugMakeUp()
    PHE.RelationStatus()
  end
end

-- Jealousy and anger helpers ----------------------------------------------------

local function events()
  local system = system("PanamHappyEnding.PHEEvents")
  if system == nil then
    say("[PHE][cet] the events system is not running yet; load a save first")
  end
  return system
end

-- Reacts as if V had paid a Jig-Jig Street joytoy.
function PHE.SimulateJoytoy()
  local system = events()
  if system ~= nil then
    system:DebugJoytoy()
    PHE.RelationStatus()
  end
end

-- Reacts as if V had spent a night with Kerry.
function PHE.SimulateRival()
  local system = events()
  if system ~= nil then
    system:DebugRival()
    PHE.RelationStatus()
  end
end

-- Counts one civilian killed by V with Panam along (run it twice to make her angry).
function PHE.SimulateViolence()
  local system = events()
  if system ~= nil then
    system:DebugViolence()
    PHE.RelationStatus()
  end
end

-- Kiss, hug and greeting as scenes ----------------------------------------------

local function affection()
  local system = system("PanamHappyEnding.PHEAffection")
  if system == nil then
    say("[PHE][cet] the scene moments are not running yet; load a save first")
  end
  return system
end

local function request(kind, name)
  local system = affection()
  if system ~= nil then
    local reason = system:Request(kind)
    if reason ~= "" then
      say("[PHE][affection] no " .. name .. ": " .. reason)
    end
  end
end

function PHE.Kiss() request(1, "kiss") end
function PHE.Hug() request(2, "hug") end
function PHE.Greet() request(3, "greeting") end
function PHE.HoldHands() request(4, "hand-holding") end

function PHE.AffectionStatus()
  local system = affection()
  if system ~= nil then
    say("[PHE][affection] " .. system:Status())
  end
end

-- Ends a stuck moment and brings the companion Panam back.
function PHE.AffectionAbort()
  local system = affection()
  if system ~= nil then
    system:DebugAbort()
  end
end

-- Keys can be set in the Cyber Engine Tweaks overlay under Bindings, Panam Happy Ending.
registerHotkey("phe_kiss", "Kiss Panam", function() PHE.Kiss() end)
registerHotkey("phe_hug", "Hug Panam", function() PHE.Hug() end)
registerHotkey("phe_greet", "Greet Panam with a kiss", function() PHE.Greet() end)
-- Hand-holding has no hotkey while its animation is broken in game (camera at the floor). It can
-- still be tried from the console with the experimental switch on.

-- Romance animation helpers ----------------------------------------------------

-- Shows which of her routines is playing.
function PHE.RomanceStatus()
  local system = system("PanamHappyEnding.PHERomance")
  if system == nil then
    say("[PHE][cet] the romance system is not running yet; load a save first")
    return
  end
  say("[PHE][romance] " .. system:Status())
end

-- Moves V's placement for one of her routines ("kiss", "hug" or "hold") from its next start.
-- Example: PHE.RomanceOffset("kiss", 0.55, -0.005, 0.008, 172.2)
function PHE.RomanceOffset(tag, forward, right, up, yaw)
  local system = system("PanamHappyEnding.PHERomance")
  if system == nil then
    say("[PHE][cet] the romance system is not running yet; load a save first")
    return
  end
  say("[PHE][romance] " .. system:SetOffset(tag, forward, right, up, yaw))
end

-- Lists every Panam within 120 m of V with her position.
function PHE.FindPanam()
  local system = epilogue()
  if system ~= nil then
    say("[PHE][position] " .. system:NearbyPanams())
  end
end

function PHE.EpilogueStatus()
  local system = epilogue()
  if system ~= nil then
    say("[PHE][epilogue] " .. system:Status())
  end
end

function PHE.StartEpilogue()
  local system = epilogue()
  if system ~= nil then
    system:DebugStart()
  end
end

function PHE.EpilogueFallback()
  local system = epilogue()
  if system ~= nil then
    system:DebugFallback()
  end
end

function PHE.EpilogueNext()
  local system = epilogue()
  if system ~= nil then
    system:DebugNext()
  end
end

-- Tower route test helpers (development saves only) --------------------------

-- Never writes the base game romance fact and never resets a reunion that already happened.
function PHE.StartTower()
  if getFact("sq027_panam_lover") == 0 then
    say("[PHE][quest] Tower test start refused: Panam is not romanced in this save. Load a save where she is.")
    return
  end
  if getFact("phe_tower_reunion_scene_done") > 0 then
    say("[PHE][quest] Tower test start refused: the Tower reunion already happened in this save.")
    return
  end
  setFact("phe_epilogue_active", 0)
  setFact("phe_tower_reunion_arrived", 0)
  setFact("phe_route_selected", 2)
  setFact("phe_tower_followup_ready", 1)
  setFact("phe_panam_reconciled", 1)

  say("[PHE][quest] Tower playable test started. Track 'No More Goodbyes' and follow its camp marker.")
end

function PHE.StartTowerScene()
  if getFact("phe_route_selected") ~= 2 then
    say("[PHE][quest] Tower camp scene recovery refused: this save is not on the Tower route (run GetMod(\"PanamHappyEnding\").StartTower() first).")
    return
  end
  setFact("phe_tower_reunion_started", 1)
  setFact("phe_tower_reunion_objective_active", 1)
  setFact("phe_tower_reunion_arrived", 1)

  say("[PHE][quest] Tower camp scene recovery requested.")
end

function PHE.Status()
  local names = {
    "sq027_panam_lover",
    "phe_tower_followup_ready",
    "phe_panam_reconciled",
    "phe_tower_reunion_started",
    "phe_tower_reunion_objective_active",
    "phe_tower_reunion_arrival_watch",
    "phe_tower_reunion_arrived",
    "phe_epilogue_active",
    "phe_tower_reunion_scene_done"
  }

  say("[PHE][quest] Tower status")
  for _, name in ipairs(names) do
    say("[PHE][quest]   " .. name .. "=" .. tostring(getFact(name)))
  end
end

registerHotkey("phe_start_tower_scene", "Panam Happy Ending: recover Tower camp scene", function()
  PHE.StartTowerScene()
end)

registerHotkey("phe_voice_test", "Panam Happy Ending: voice test line", function()
  PHE.VoiceTest()
end)

return PHE
