-- Exercise the actual bridge with the supported provider contract, without the game.
local root = assert(arg[1], "repository root required")
local source = root .. "/panam-happy-ending/source/resources/bin/x64/plugins/cyber_engine_tweaks/mods/PanamHappyEnding/"
local factory = assert(loadfile(source .. "date_bridge.lua"))()
local presence = assert(loadfile(source .. "provider_presence.lua"))()

local function fixture()
  local events, provider = {}, {
    active = true, runtimeData = { inGame = true, inMenu = false },
    messenger = { forceIncoming = function() end },
    beach = { active = false }, shooting = { active = false }, autofix = { active = false }
  }
  local activity = { released = false, dispatched = false, failed = false, samples = {} }
  function activity:UpdateDateProvider(available, busy, inGame)
    self.samples[#self.samples + 1] = { available = available, busy = busy, inGame = inGame }
  end
  function activity:DateReady() return self.released and not self.dispatched end
  function activity:DispatchDate()
    if not self:DateReady() then return false end
    self.dispatched = true
    events[#events + 1] = "dispatch"
    return true
  end
  function activity:DateFailed()
    if self.samples[#self.samples].busy then self.held = true else self.failed = true end
  end
  function activity:ConfirmDateBooking()
    assert(self.dispatched and self.samples[#self.samples].busy)
    events[#events + 1] = "confirmed"
    return true
  end
  function activity:ReservesNativeActor() return self.reserved == true end
  function activity:OnDateProviderRemoved() events[#events + 1] = "provider removed" end
  function provider:sendMessageAndReact()
    assert(self == provider)
    events[#events + 1] = "book"
    self.currentCategory = "Shootingrange"
    self.shooting.active = true
  end
  function provider:startEventForCategory() error("unsupported direct activity start") end
  local api = {
    system = function(name) assert(name == "PanamHappyEnding.PHEActivities"); return activity end,
    GetMod = function(name) assert(name == "Dedrapanamgoondate"); return provider end,
    ModArchiveExists = function() return false end,
    log = function() end
  }
  api.providers = presence.new(api)
  local bridge = factory.new(api)
  return bridge, activity, provider, events, api
end

do
  local bridge, activity, _, events = fixture()
  bridge:tick(0.25)
  assert(#events == 0, "booking happened before native actor release")
  activity.released = true
  bridge:tick(0.25)
  assert(events[1] == "dispatch" and events[2] == "book" and events[3] == "confirmed" and #events == 3)
  bridge:tick(0.25)
  assert(#events == 3, "repeated update booked twice")
  assert(not activity.failed and activity.samples[#activity.samples].busy)
end
do
  local bridge, activity, provider, events = fixture()
  activity.released = true
  provider.runtimeData.inMenu = true
  bridge:tick(0.25)
  assert(#events == 0 and not activity.samples[#activity.samples].available)
end
do
  local bridge, activity, provider, events = fixture()
  activity.released = true
  provider.shooting.active = nil
  bridge:tick(0.25)
  assert(#events == 0 and #activity.samples == 0, "unknown provider state was treated as idle")
end
do
  local bridge, activity, _, events, api = fixture()
  activity.released = true
  api.GetMod = function() return nil end
  bridge:tick(0.25)
  assert(#events == 0 and #activity.samples == 0, "an absent provider affected a save without a reservation")
  activity.reserved = true
  bridge:tick(0.25)
  assert(#events == 1 and events[1] == "provider removed" and #activity.samples == 0)
end
do
  for _, mounted in ipairs({"Dedrapanamdatebeach.archive", "Dedrapanamdates.archive", "unavailable"}) do
    local bridge, activity, _, events, api = fixture()
    api.GetMod = function() return nil end
    api.ModArchiveExists = function(name)
      if mounted == "unavailable" then error("archive depot unavailable") end
      return name == mounted
    end
    activity.reserved = true
    bridge:tick(0.25)
    assert(#events == 0 and #activity.samples == 0, "unknown provider released the reservation")
  end
end
do
  local bridge, activity, _, events, api = fixture()
  bridge:tick(0.25)
  api.GetMod = function() return nil end
  activity.reserved = true
  bridge:tick(0.25)
  assert(#events == 0 and #activity.samples == 1, "lost Lua export released the reservation")
end
do
  local bridge, activity, provider = fixture()
  activity.reserved = true
  provider.runtimeData.inGame = false
  bridge:tick(0.25)
  assert(#activity.samples == 0, "initializing provider reported idle before the restored session")
  provider.beach.active = true
  bridge:tick(0.25)
  assert(#activity.samples == 1 and activity.samples[1].busy and not activity.samples[1].available
     and activity.samples[1].inGame == false)
  provider.beach.active = false
  bridge:tick(0.25)
  assert(#activity.samples == 1, "idle overwrote a busy reservation during a transition")
  provider.runtimeData.inGame = true
  bridge:tick(0.25)
  assert(#activity.samples == 2 and not activity.samples[2].busy and activity.samples[2].inGame)
end
do
  local bridge, activity, provider = fixture()
  activity.released = true
  function provider:sendMessageAndReact()
    self.beach.active = true
    error("partial provider failure")
  end
  bridge:tick(0.25)
  assert(activity.held and not activity.failed, "partial activity lost its reservation")
  assert(activity.samples[#activity.samples].busy)
end
do
  local bridge, activity, provider = fixture()
  activity.released = true
  function provider:sendMessageAndReact() end
  bridge:tick(0.25)
  assert(activity.failed, "an unconfirmed empty booking was accepted")
end
do
  local bridge, activity, provider = fixture()
  activity.released = true
  function provider:sendMessageAndReact() self.runtimeData.inGame = false end
  bridge:tick(0.25)
  assert(activity.dispatched and not activity.failed and #activity.samples == 1,
         "a session transition during dispatch was treated as a failed date")
end
do
  local bridge, activity, provider, events = fixture()
  activity.released = true
  provider.beach.active = true
  bridge:tick(0.25)
  assert(#events == 0 and activity.samples[#activity.samples].busy, "an existing date was booked over")
end
do
  for field,phase in pairs({beach="wait_near_beach_icon",shooting="go_start_marker",autofix="go_main_marker"}) do
    local bridge, activity, provider, events = fixture()
    activity.released = true
    provider[field]={active=true,phase=phase,uiShown=false,saveLocked=false,audioBusy=false}
    bridge:tick(0.25)
    assert(#events==0 and activity.samples[#activity.samples].busy, "a pending appointment was booked over: "..field)
    assert(provider[field].active and provider[field].phase==phase, "a pending appointment was changed")
  end
end
print("Date bridge contract checks passed: release-before-booking, exact public API, single dispatch, menu guard, unknown-state retention and partial-failure ownership.")
