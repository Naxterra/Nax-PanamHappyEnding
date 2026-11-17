-- Read supported activity state and observe its audio requests. Never change a
-- third-party activity, actor, timer or settings table.
local M = {}

-- These initial phases wait for V to approach a meeting place. The provider
-- starts its physical date there. A reservation still belongs to
-- date_bridge; it does not by itself silence ordinary companion conversation.
local pendingDatePhases = {
  beach = "wait_near_beach_icon",
  shooting = "go_start_marker",
  autofix = "go_main_marker"
}
local performanceFlags = {
  "uiShown", "saveLocked", "audioBusy", "hudReduced",
  "practiceRunning", "watchStarted", "sfxMuted"
}
local startedFlags = {
  beach = {"manualStartFired", "voIntroPlayed", "voD2BeforePlayed", "voD2AfterPlayed", "voPreFinalPlayed", "voPreFinalScheduled"},
  shooting = {"sentArrivalMsg", "voNearPlayed", "rangeChosen", "panamd2Played"},
  autofix = {"voIntroPlayed", "buyDone", "placedDrink"}
}
local function anyFlag(state, fields)
  for _, field in ipairs(fields) do
    -- Missing optional fields are normal in the supported provider. A present
    -- non-boolean value cannot establish an inactive performance.
    if state[field] ~= nil and state[field] ~= false then return true end
  end
  return false
end
local function datePerformanceBusy(name, state)
  if anyFlag(state, performanceFlags) then return true end
  if not state.active then return false end
  -- Every later, missing or unrecognized phase remains reserved for the date.
  return state.phase ~= pendingDatePhases[name] or anyFlag(state, startedFlags[name])
end

function M.new(api)
  local self = { age=0, clock=0, sounds={}, channels={} }
  local function readDate()
    local mod = api.GetMod("Dedrapanamgoondate")
    if mod == nil then return false, true end
    local known, busy = true, false
    for _, name in ipairs({"beach", "shooting", "autofix"}) do
      local state = mod[name]
      if type(state) == "table" and type(state.active) == "boolean" then
        busy = busy or datePerformanceBusy(name, state)
      else
        known = false
      end
    end
    return busy, busy or known
  end
  local function readVoicemail()
    local mod = api.GetMod("dedra_wanted_mod")
    self.sounds = {}
    if mod == nil then return false, true end
    -- These are exported identifiers, not copied audio or dialogue content.
    for _, person in pairs(mod.characters or {}) do
      for _, name in pairs(person.audio or {}) do
        if type(name) == "string" then self.sounds[api.key(api.name(name))] = name end
      end
    end
    return mod.hubVisible == true, type(mod.hubVisible) == "boolean"
  end
  local function sample(channel, reader)
    local state = self.channels[channel] or {busy=false, seen=self.clock, warned=false}
    self.channels[channel] = state
    local ok, busy, known = pcall(reader)
    if ok and known then
      state.busy, state.seen, state.warned = busy, self.clock, false
    elseif self.clock - state.seen > 2 then
      if not state.warned then
        state.warned = true
        api.log("[PHE][compatibility] " .. channel .. " status unavailable; retaining its last observed activity state")
      end
    end
    return state.busy
  end
  function self:tick(delta)
    if type(delta) ~= "number" or delta < 0 then return end
    self.clock, self.age = self.clock + delta, self.age + delta
    if self.age < 0.25 then return end
    self.age = 0
    local date = sample("Panam date", readDate)
    local voicemail = sample("voicemail menu", readVoicemail)
    pcall(function()
      local gifts = api.GetMod("panam_gift_mod") ~= nil
      local wanted = api.GetMod("dedra_wanted_mod") ~= nil
      local life = api.system("PanamHappyEnding.PHEHomeLife")
      if life ~= nil then life:UpdateProviders(gifts, wanted) end
    end)
    pcall(function()
      local companion = api.system("PanamHappyEnding.PHECompanion")
      if companion ~= nil then companion:UpdateExternalActivities(date, voicemail) end
    end)
  end
  function self:install()
    -- Full three-argument SDK overload used by the supported voicemail mod.
    -- The installed compiled scripts expose this exact method name.
    local installed, failure = pcall(api.Observe, "AudioSystemExt", "Play;CNameEntityIDCName", function(_, event)
      local ok, err = pcall(function()
        local label = self.sounds[api.key(event)]
        if label == nil then return end
        local companion = api.system("PanamHappyEnding.PHECompanion")
        if companion ~= nil then companion:OnExternalVoice(event, label) end
      end)
      if not ok then api.log("[PHE][compatibility] could not inspect a voicemail request: " .. tostring(err)) end
    end)
    if not installed then
      api.log("[PHE][compatibility] voicemail audio observer unavailable: " .. tostring(failure))
    end
  end
  function self:shutdown()
    self.sounds = {}
    pcall(function()
      local companion = api.system("PanamHappyEnding.PHECompanion")
      if companion ~= nil then companion:UpdateExternalActivities(false, false) end
    end)
  end
  return self
end
return M
