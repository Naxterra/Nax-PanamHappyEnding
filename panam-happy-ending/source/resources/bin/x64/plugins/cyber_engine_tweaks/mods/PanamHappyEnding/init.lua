-- Panam Happy Ending: CET helper.
-- Writes the mod's single log file (PanamHappyEnding.log in this folder) and offers test commands
-- in the CET console. Every line from the Redscript side arrives through PHELogSink.Write.
--
-- CET runs every mod in its own environment, so the console cannot see this file's globals.
-- The commands are reached through the table this file returns:
--   GetMod("PanamHappyEnding").VoiceTest()

local PHE = {}

local sinceKick = 0
local menuRequest, menuLease
local bodyLease
local tickMenuRequest, installMenuBridge, releaseMenu
local companionControl
local activityContext
local dateBridge
local endingBridge
local standaloneMode = false
local bridgeInstalled, bridgeAge = false, 0
local overlayOpen = false
local focusWatch, focusAge = false, 0
local tickInteractionFocus
local placementPollFailed = false
local standaloneMenuPollFailed = false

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
  Observe("PlayerPuppet", "OnDetach", function()
    -- The world is leaving; stale scene facts from that world cannot retain
    -- our named presentation leases in the menu or the next loaded save.
    releaseMenu(true)
  end)
  local endingOk,endingError=pcall(function()
  local receipts = require("ending_receipts").new({
    read=function(name)
      local file,reason,code=io.open(name,"rb")
      if not file then
        if code==2 then return nil end
        error(reason or "Ending receipt could not be read")
      end
      local raw,readReason=file:read("*a")
      file:close()
      if raw==nil then error(readReason or "Existing ending receipt could not be read") end
      return raw
    end,
    write=function(name,raw)
      local file=io.open(name,"wb")
      if not file then return false end
      local ok=pcall(function() assert(file:write(raw));assert(file:flush()) end)
      local closed=file:close()
      return ok and closed~=nil
    end,
    encode=json.encode,decode=json.decode,clock=os.time
  })
  endingBridge=require("ending_bridge").new({
    store=receipts,system=system,getFact=getFact,setFact=setFact,Observe=Observe,ObserveBefore=ObserveBefore,ObserveAfter=ObserveAfter,log=log,
    preGame=function() return Game.GetSystemRequestsHandler():IsPreGame() end
  })
  endingBridge:init()
  end)
  if not endingOk then
    endingBridge=nil
    log("[PHE][ending] completion receipts unavailable: "..tostring(endingError))
  end
  installMenuBridge()
end)

-- Every 5 seconds: collect the start-up backlog once, and let the companion's watchdog restart
-- its tick loop if it ever stopped.
registerForEvent("onUpdate", function(delta)
  -- Sim-time callbacks stop at the loading-screen continue gate. Keep the
  -- exact-ID wait restoration available there even when delta is zero.
  -- Native handles can lose their methods while returning to the main menu.
  -- Retry on the next frame without interrupting the other helper updates.
  local placementOk, placementError = pcall(function()
    local placement = system("PanamHappyEnding.PHEStandaloneCompanion")
    if placement ~= nil and placement.PollLoadingPlacement ~= nil then placement:PollLoadingPlacement() end
  end)
  if not placementOk and not placementPollFailed then
    log("[PHE][companion] placement poll deferred during a native transition: "..tostring(placementError))
  end
  placementPollFailed = not placementOk
  if not bridgeInstalled then
    bridgeAge = bridgeAge + delta
    if bridgeAge >= 1 then bridgeAge = 0; installMenuBridge() end
  end
  if activityContext ~= nil then activityContext:tick(delta) end
  if dateBridge ~= nil then dateBridge:tick(delta) end
  if endingBridge ~= nil then
    local ok,reason=pcall(function() endingBridge:tick(delta) end)
    if not ok then
      endingBridge=nil
      log("[PHE][ending] completion receipts stopped safely: "..tostring(reason))
    end
  end
  tickMenuRequest(delta)
  tickInteractionFocus(delta)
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

local function affectionLeaseBusy()
  local owner = system("PanamHappyEnding.PHEAffection")
  if owner == nil or owner.SuppressesCompanionSpawn == nil then
    error("native affection ownership is unavailable")
  end
  -- Native handback can outlive the running fact. Preserve the body until
  -- the exact owner's normal cleanup also stops reserving the companion.
  if owner:SuppressesCompanionSpawn() then return true end
  return getFact("phe_affection_request") > 0 or getFact("phe_affection_running") > 0
    or getFact("phe_affection_go") > 0 or getFact("phe_affection_return") > 0
end

local function request(kind, name, roadsideActor)
  if menuRequest ~= nil then
    say("[PHE][affection] a menu request is already queued")
    return false
  end
  local system = affection()
  if system ~= nil then
    if (menuLease ~= nil or bodyLease ~= nil) and (getFact("phe_affection_request") > 0
      or getFact("phe_affection_running") > 0 or getFact("phe_affection_return") > 0) then
      say("[PHE][affection] a moment is already running or returning Panam")
      return false
    end
    if companionControl == nil then
      say("[PHE][affection] no " .. name .. ": the companion ownership bridge is unavailable")
      return false
    end
    local borrowOk, borrowReason = companionControl:begin()
    if not borrowOk then
      say("[PHE][affection] no " .. name .. ": " .. tostring(borrowReason))
      return false
    end
    local acquiredMenu = false
    local acquiredBody = false
    if bodyLease == nil and GetMod ~= nil then
      local ok, module = pcall(GetMod, "ImmersiveFirstPerson")
      local api = ok and module and (module.api or module) or nil
      if ok and api ~= nil and type(api.Disable) == "function" and type(api.Enable) == "function" then
        local called, accepted = pcall(api.Disable, "PanamHappyEnding")
        if called and accepted then
          bodyLease = api; acquiredBody = true
          log("[PHE][affection] first-person body suspended for the scene")
        end
      end
    end
    if menuLease == nil and not standaloneMode then
      local container = Game.GetScriptableSystemsContainer()
      local menu = container and container:Get(CName.new("NightCityAllies.UI.NCAInteractionMenu")) or nil
      if menu ~= nil then
        menu:HideHub()
        menu:SetSuppressed(true)
        menuLease = menu
        acquiredMenu = true
      end
    end
    local called, reason = pcall(function()
      if roadsideActor ~= nil then return system:RequestRoadsideHold(roadsideActor) end
      return system:Request(kind)
    end)
    if not called then reason = "the scene request failed: " .. tostring(reason) end
    if reason ~= "" then
      companionControl:cancel()
      say("[PHE][affection] no " .. name .. ": " .. reason)
      if acquiredMenu or acquiredBody then releaseMenu() end
    end
    return reason == ""
  end
  return false
end

-- NCA's generic workspots do not load this mod's paired scene clips. Replace only Panam's
-- affection selections, leaving every other companion and routine with its original handler.
releaseMenu = function(detached)
  if not detached then
    local known, busy = pcall(affectionLeaseBusy)
    -- A read failure is not proof that the native scene ended. Shutdown and
    -- player detach are the separate, explicit world-lifecycle cleanup paths.
    if not known or busy then return false end
  end
  menuRequest = nil
  local menu = menuLease
  menuLease = nil
  if menu ~= nil then pcall(function() menu:SetSuppressed(false) end) end
  -- The named API lease does not alter IFP's user toggle or another mod's suspension.
  local body = bodyLease
  bodyLease = nil
  if body ~= nil then
    local ok, accepted = pcall(body.Enable, "PanamHappyEnding")
    log(ok and accepted and "[PHE][affection] first-person body suspension released"
      or "[PHE][affection] first-person body suspension release failed")
  end
  return true
end

-- NCA offers its nearest companion even when the camera faces another object.
-- Keep its context/range checks, but require a current native look-at for Panam.
local function isLookingAtPanam(npc)
  local player = Game.GetPlayer()
  local entity = npc:GetEntity()
  if player == nil or entity == nil then return false end
  local targeting = Game.GetTargetingSystem()
  if targeting == nil then return false end
  local looked = targeting:GetLookAtObject(player, true)
  if looked == nil then return false end
  local expected, actual = entity:GetEntityID(), looked:GetEntityID()
  return expected ~= nil and actual ~= nil and expected.hash ~= nil and actual.hash ~= nil
    and tostring(expected.hash) ~= "0ULL" and tostring(expected.hash) ~= "0"
    and tostring(expected.hash) == tostring(actual.hash)
end

tickInteractionFocus = function(delta)
  if not focusWatch or menuLease ~= nil then focusAge = 0; return end
  focusAge = focusAge + delta
  if focusAge < 0.1 then return end
  focusAge = 0
  -- Close both the compact buttons and an open page promptly after looking away.
  -- HideHub owns NCA's interaction hold and leaves native quest/car prompts alone.
  pcall(function()
    local menu = system("NightCityAllies.UI.NCAInteractionMenu")
    if menu ~= nil then menu:UpdateHub() end
  end)
end

installMenuBridge = function()
  if activityContext == nil then
    local providers = require("provider_presence").new({ GetMod=GetMod, ModArchiveExists=ModArchiveExists })
    dateBridge = require("date_bridge").new({ providers=providers, system=system, log=log })
    activityContext = require("activity_context").new({
      providers=providers,
      GetMod=GetMod, system=system, Observe=Observe, log=log,
      name=function(value) return CName.new(value) end,
      key=function(value)
        assert(value.hash_hi ~= nil and value.hash_lo ~= nil, "CName hash is unavailable")
        return tostring(value.hash_hi) .. ":" .. tostring(value.hash_lo)
      end
    })
    activityContext:install()
  end
  if bridgeInstalled then return end
  local provider = system("PanamHappyEnding.PHEStandaloneCompanion")
  if provider == nil then return end
  standaloneMode = provider:UsesStandalone()
  companionControl = require(standaloneMode and "standalone_control" or "companion_control").new({
    system = system, log = log, Override = Override, NewObject = NewObject, TweakDBID = TweakDBID, Game = Game
  })
  companionControl:install()
  Override("PanamHappyEnding.PHEPartnerPresentation", "Begin", function(owner, actor, line, request, duration, wrapped)
    local name = "PanamHappyEnding.PHEPartnerPresentation"
    local ok, reason = companionControl:begin(name)
    if not ok then log("[PHE][presentation] lease refused: " .. tostring(reason)); return false end
    local called, accepted = pcall(wrapped, actor, line, request, duration)
    if not called or not accepted then
      companionControl:cancel(name)
      log("[PHE][presentation] native request refused: " .. tostring(accepted))
      return false
    end
    return true
  end)

  if standaloneMode then
    bridgeInstalled = true
    log("[PHE][cet] standalone companion control registered; Night City Allies is not required")
    return
  end

  local focusOk, focusError = pcall(function()
    Override("NightCityAllies.UI.NCAInteractionMenu", "GetProximityTarget", function(menu, wrapped)
      local npc = wrapped()
      focusWatch = npc ~= nil and npc:GetRecordID() == TweakDBID.new("Character.Panam")
      if not focusWatch then return npc end
      local ok, looking = pcall(isLookingAtPanam, npc)
      if ok and looking then return npc end
      return nil
    end)
    Override("NightCityAllies.UI.NCAInteractionMenu", "HandleAction", function(menu, action, consumer, wrapped)
      -- NCA's F/Gear shortcuts can use a cached NPC before its next menu tick.
      -- Refresh before dispatch as well, without consuming native game input.
      if focusWatch and menuLease == nil then
        local ok = pcall(function() menu:UpdateHub() end)
        if not ok then pcall(function() menu:HideHub() end) end
      end
      return wrapped(action, consumer)
    end)
  end)
  log(focusOk and "[PHE][cet] Panam interaction prompts require looking at her"
    or "[PHE][cet] Panam interaction focus unavailable: " .. tostring(focusError))

  require("vehicle_control").new({
    system = system, log = log, Override = Override, TweakDBID = TweakDBID, Game = Game
  }):install()
  local spawnOk, spawnError = pcall(function()
    Override("NightCityAllies.Npc.NpcHandle", "SpawnAt", function(npc, position, rotation, wrapped)
      if npc:GetRecordID() == TweakDBID.new("Character.Panam") then
        local scene = system("PanamHappyEnding.PHEAffection")
        if (scene ~= nil and scene:SuppressesCompanionSpawn()) or companionControl:owns(npc) then
          log("[PHE][affection] companion spawn deferred until the scene handoff")
          return
        end
      end
      return wrapped(position, rotation)
    end)
  end)
  log(spawnOk and "[PHE][cet] Panam scene spawn guard registered"
    or "[PHE][cet] Panam scene spawn guard unavailable: " .. tostring(spawnError))
  local ok, err = pcall(function()
    Override("NightCityAllies.Npc.NpcHandle", "PlayRoutine", function(npc, routine, wrapped)
      local kind, name
      if npc:GetRecordID() == TweakDBID.new("Character.Panam") and routine ~= nil
        and routine.type == CName.new("standing") then
        if routine.tag == CName.new("kiss_pm") then kind, name = 1, "kiss"
        elseif routine.tag == CName.new("talk_pm") then kind, name = 4, "hand-holding"
        elseif routine.tag == CName.new("phe_hug") then kind, name = 2, "hug" end
      end
      if kind == nil then return wrapped(routine) end
      if menuRequest ~= nil or menuLease ~= nil or bodyLease ~= nil then return false end
      if affection() == nil then return false end
      local menu = system("NightCityAllies.UI.NCAInteractionMenu")
      -- Hide before suppression: suppressed HideHub intentionally retains its NPC's hold.
      if menu ~= nil then menu:HideHub(); menu:SetSuppressed(true) end
      menuLease = menu
      if npc:IsPerformingWithPlayer() then npc:StopPerformanceWithPlayer() end
      menuRequest = { npc = npc, kind = kind, name = name, age = 0 }
      say("[PHE][affection] " .. name .. " queued from Night City Allies menu")
      return true
    end)
  end)
  log(ok and "[PHE][cet] Panam menu routing registered" or "[PHE][cet] Panam menu routing unavailable: " .. tostring(err))
  bridgeInstalled = true
end

tickMenuRequest = function(delta)
  if standaloneMode then
    -- Native systems can briefly remain visible after their methods disappear
    -- during loading. Retry polling without interrupting ownership cleanup.
    local ok, kind, roadsideActor, partner = pcall(function()
      local menu = system("PanamHappyEnding.PHECompanionMenu")
      if menu ~= nil and menu.Tick ~= nil then menu:Tick() end
      local actor = system("PanamHappyEnding.PHEStandaloneCompanion")
      local action = actor ~= nil and actor.TakeMenuAction ~= nil and actor:TakeMenuAction() or 0
      if action > 0 then return action end
      local roadside = system("PanamHappyEnding.PHEPartner")
      if roadside ~= nil and roadside.TakeRoadsideHold ~= nil then return 0, roadside:TakeRoadsideHold(), roadside end
      return action
    end)
    if not ok and not standaloneMenuPollFailed then
      log("[PHE][cet] standalone menu poll deferred during a native transition: "..tostring(kind))
    end
    standaloneMenuPollFailed = not ok
    if ok and type(kind) == "number" and kind > 0 then
      request(kind, ({[1]="kiss", [2]="hug", [3]="greeting", [4]="hand-holding", [6]="private time"})[kind])
    elseif ok and roadsideActor ~= nil then
      if not request(4, "hand-holding", roadsideActor) then
        local handled, reason = pcall(function() partner:OnRoadsideHoldRefused(roadsideActor) end)
        if not handled then log("[PHE][cet] roadside scene refusal could not be handed back: " .. tostring(reason)) end
      end
    end
  end
  if companionControl ~= nil then
    companionControl:tick()
    companionControl:verify(delta)
  end
  if menuRequest == nil and menuLease == nil and bodyLease == nil then return end
  local ok, err = pcall(function()
    if Game.GetPlayer() == nil then releaseMenu(true); return end
    local pending = menuRequest
    if pending ~= nil then
      pending.age = pending.age + delta
      -- This bounds only an undispatched menu selection. Once a request has
      -- reached the native scene, real-time delta cannot expire its body lease.
      if pending.age > 50 then releaseMenu(); return end
      if pending.age < 0.25 then return end
      -- ConfirmSelection reopens the root page after PlayRoutine returns. Release that hold too.
      if menuLease ~= nil then menuLease:HideHub() end
      pending.npc:SetInteractionHold(false)
      if pending.npc:IsPerformingWithPlayer() and pending.age < 2 then return end
      menuRequest = nil
      if not request(pending.kind, pending.name) then releaseMenu() end
    else releaseMenu() end
  end)
  if not ok then
    say("[PHE][affection] menu routing failed: " .. tostring(err))
    releaseMenu()
  end
end

registerForEvent("onShutdown", function()
  if activityContext ~= nil then
    local ok, reason = pcall(function() activityContext:shutdown() end)
    if not ok then log("[PHE][cet] activity shutdown failed: " .. tostring(reason)) end
  end
  if companionControl ~= nil then
    local ok, reason = pcall(function() companionControl:shutdown() end)
    if not ok then log("[PHE][affection] ownership shutdown failed: " .. tostring(reason)) end
  end
  releaseMenu(true)
end)

local function companionAction(action)
  local actor = system("PanamHappyEnding.PHEStandaloneCompanion")
  if actor == nil or not actor:Enabled() then return end
  if action == "call" then actor:CallFromPlayer()
  elseif action == "wait" then actor:WaitHere()
  elseif action == "dismiss" then actor:Dismiss() end
end
function PHE.CallPanam() companionAction("call") end
function PHE.WaitHere() companionAction("wait") end
function PHE.DismissPanam() companionAction("dismiss") end
function PHE.ArrangeDate(venue)
  local activity = system("PanamHappyEnding.PHEActivities")
  local kinds = { beach="out_beach", bar="out_bar" }
  local kind = kinds[venue or "beach"]
  if activity == nil or kind == nil then return false end
  return activity:StartOuting(CName.new(kind))
end
function PHE.PrivateTime()
  local activity = system("PanamHappyEnding.PHEActivities")
  return activity ~= nil and activity:StartPrivate()
end
function PHE.StayTogether()
  local activity = system("PanamHappyEnding.PHEActivities")
  return activity ~= nil and activity:ConfirmPrivate()
end
function PHE.CancelPlan()
  local activity = system("PanamHappyEnding.PHEActivities")
  if activity ~= nil then activity:Cancel(); say("[PHE][activities] " .. activity:Status()) end
end
function PHE.BlockLine(id)
  local companion = system("PanamHappyEnding.PHECompanion")
  if companion ~= nil then return companion:BlockLine(tostring(id), true) end
  return false
end
function PHE.UnblockLine(id)
  local companion = system("PanamHappyEnding.PHECompanion")
  if companion ~= nil then return companion:BlockLine(tostring(id), false) end
  return false
end
registerHotkey("phe_call_panam", "Call Panam / resume following", PHE.CallPanam)
registerHotkey("phe_dismiss_panam", "Send Panam home", PHE.DismissPanam)
registerForEvent("onOverlayOpen", function() overlayOpen = true end)
registerForEvent("onOverlayClose", function() overlayOpen = false end)
registerForEvent("onDraw", function()
  if not overlayOpen then return end
  local ending=system("PanamHappyEnding.PHEEndingBridge")
  local canContinue=ending~=nil and ending:CanContinue()
  if not standaloneMode and not canContinue then return end
  if ImGui.Begin("Panam", ImGuiWindowFlags.AlwaysAutoResize) then
    if canContinue then
      ImGui.TextWrapped("You completed the Tower ending on this playthrough. Continue Panam's separate follow-up from this checkpoint?")
      if ImGui.Button("Continue Panam's story after the Tower") then PHE.ContinueTower() end
    end
    if standaloneMode then
    if ImGui.Button("Join me / follow me") then PHE.CallPanam() end
    if ImGui.Button("Wait here") then PHE.WaitHere() end
    local activity = system("PanamHappyEnding.PHEActivities")
    if activity ~= nil then
      ImGui.TextWrapped(activity:Status())
      if activity:CanOuting(CName.new("out_beach")) and ImGui.Button("Go to the coast") then PHE.ArrangeDate("beach") end
      if activity:CanOuting(CName.new("out_bar")) and ImGui.Button("Get a drink together") then PHE.ArrangeDate("bar") end
      if activity:CanPrivate(Game.GetPlayer()) and ImGui.Button("Some time alone?") then PHE.PrivateTime() end
      if activity:CanConfirmPrivate() and ImGui.Button("Yes. Stay with me") then PHE.StayTogether() end
      if activity:Active() and ImGui.Button("Cancel our current plan") then PHE.CancelPlan() end
      if activity:CanRecoverTravellingActor() and ImGui.Button("Resume travelling together") then activity:RecoverTravellingActor() end
    end
    if ImGui.Button("Go home") then PHE.DismissPanam() end
    end
  end
  ImGui.End()
end)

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

-- A manual binding check still uses the native idle/identity guards. It never
-- retries the kiss, hug or other visible moment which the player requested.
function PHE.VerifyAffection()
  local scene = affection()
  if scene == nil or companionControl == nil then
    say("[PHE][affection] Load a save before checking scene binding.")
    return false
  end
  if scene:BindingVerified() then say("[PHE][affection] Scene binding is already verified."); return true end
  local started = companionControl:verify(0, true)
  say(started and "[PHE][affection] Binding check started; wait for the native return result."
    or "[PHE][affection] Binding check is currently blocked. Run GetMod(\"PanamHappyEnding\").Status() for details.")
  return started
end

-- Read-only diagnostics continue past an unavailable system during transitions.
function PHE.Status()
  local checks = {
    {"PHEStandaloneCompanion", "RecoveryStatus"}, {"PHEStandaloneCompanion", "NativeEligibilityStatus"}, {"PHEAffection", "Status"},
    {"PHEActivities", "RecoveryStatus"}, {"PHECompanion", "Status"}, {"PHEHomeArea", "Status"},
    {"PHEPartner", "Status"}, {"PHERelationship", "Status"}, {"PHEEpilogue", "Status"}
  }
  for _, entry in ipairs(checks) do
    local ok, value = pcall(function()
      local target = system("PanamHappyEnding." .. entry[1])
      if target == nil or target[entry[2]] == nil then return "unavailable during this transition" end
      return target[entry[2]](target)
    end)
    say("[PHE][status] " .. entry[1] .. ": " .. tostring(ok and value or "unavailable during this transition"))
  end
  local ok, facts = pcall(function() return "affection facts: request=" .. tostring(getFact("phe_affection_request"))
    .. ", running=" .. tostring(getFact("phe_affection_running")) .. ", go=" .. tostring(getFact("phe_affection_go"))
    .. ", return=" .. tostring(getFact("phe_affection_return")) end)
  say("[PHE][status] " .. tostring(ok and facts or "facts unavailable during this transition"))
  local names = {
    "sq027_panam_lover", "phe_tower_followup_ready", "phe_panam_reconciled",
    "phe_tower_reunion_started", "phe_tower_reunion_objective_active",
    "phe_tower_reunion_arrival_watch", "phe_tower_reunion_arrived",
    "phe_epilogue_active", "phe_tower_reunion_scene_done",
    "phe_tower_scene_entered_count", "phe_tower_scene_int_count", "phe_tower_scene_ret_count"
  }
  for _, name in ipairs(names) do
    local available, value = pcall(getFact, name)
    say("[PHE][status] " .. name .. "=" .. tostring(available and value or "unavailable during this transition"))
  end
end

function PHE.PrepareUninstall()
  local actor = system("PanamHappyEnding.PHEStandaloneCompanion")
  if actor == nil or actor.PrepareUninstall == nil then
    say("[PHE][uninstall] Load a save with the current mod before preparing it for removal.")
    return false
  end
  actor:PrepareUninstall()
  if not actor:UninstallReady() then
    say("[PHE][uninstall] Panam has not been released yet. Finish the current activity, then run this command again.")
    return false
  end
  say("[PHE][uninstall] Save now, close the game, then run uninstall-alpha.ps1 -PreparedSave. Older saves need their own preparation.")
  return true
end

-- Ends a stuck moment and brings the companion Panam back.
function PHE.AffectionAbort()
  -- Cancel a queued menu choice, while keeping presentation leases through
  -- native scene cleanup and the return of companion control.
  menuRequest = nil
  local system = affection()
  if system ~= nil then
    local ok, reason = pcall(function() system:DebugAbort() end)
    if not ok then say("[PHE][affection] abort request failed: " .. tostring(reason)) end
  end
  releaseMenu()
end

-- Keys can be set in the Cyber Engine Tweaks overlay under Bindings, Panam Happy Ending.
registerHotkey("phe_kiss", "Kiss Panam", function() log("[PHE][input] kiss hotkey"); PHE.Kiss() end)
registerHotkey("phe_hug", "Hug Panam", function() log("[PHE][input] hug hotkey"); PHE.Hug() end)
registerHotkey("phe_greet", "Greet Panam with a kiss", function() log("[PHE][input] greeting hotkey"); PHE.Greet() end)
registerHotkey("phe_hold_hands", "Hold Panam's hands", function() log("[PHE][input] hand-holding hotkey"); PHE.HoldHands() end)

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

function PHE.ContinueTower()
  local bridge=system("PanamHappyEnding.PHEEndingBridge")
  return bridge~=nil and bridge:Continue() or false
end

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

registerHotkey("phe_start_tower_scene", "Panam Happy Ending: recover Tower camp scene", function()
  PHE.StartTowerScene()
end)

registerHotkey("phe_voice_test", "Panam Happy Ending: voice test line", function()
  PHE.VoiceTest()
end)

return PHE
