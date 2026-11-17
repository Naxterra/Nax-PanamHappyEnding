-- Exercise the actual bridge with the supported provider contract, without the game.
local root = assert(arg[1], "repository root required")
local factory = assert(loadfile(root .. "/panam-happy-ending/source/resources/bin/x64/plugins/cyber_engine_tweaks/mods/PanamHappyEnding/date_bridge.lua"))()

local function fixture()
  local events, provider = {}, {
    active = true, runtimeData = { inGame = true, inMenu = false },
    messenger = { forceIncoming = function() end },
    beach = { active = false }, shooting = { active = false }, autofix = { active = false }
  }
  local activity = { released = false, dispatched = false, failed = false, samples = {} }
  function activity:UpdateDateProvider(available, busy)
    self.samples[#self.samples + 1] = { available = available, busy = busy }
  end
  function activity:DateReady() return self.released and not self.dispatched end
  function activity:DispatchDate()
    if not self:DateReady() then return false end
    self.dispatched = true
    events[#events + 1] = "dispatch"
    return true
  end
  function activity:DateFailed() self.failed = true end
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
    log = function() end
  }
  local bridge = factory.new(api)
  return bridge, activity, provider, events, api
end

do
  local bridge, activity, _, events = fixture()
  bridge:tick(0.25)
  assert(#events == 0, "booking happened before native actor release")
  activity.released = true
  bridge:tick(0.25)
  assert(events[1] == "dispatch" and events[2] == "book" and #events == 2)
  bridge:tick(0.25)
  assert(#events == 2, "repeated update booked twice")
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
  assert(#events == 0 and #activity.samples == 0, "missing provider was treated as an idle receipt")
end
do
  local bridge, activity, provider = fixture()
  activity.released = true
  function provider:sendMessageAndReact()
    self.beach.active = true
    error("partial provider failure")
  end
  bridge:tick(0.25)
  assert(not activity.failed, "partial activity lost its reservation")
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
