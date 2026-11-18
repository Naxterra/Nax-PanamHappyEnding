-- Supported booking API only. The provider retains its own activity, actors,
-- messages and outcome. Inactivity never earns a completed-date reward.
local M = {}
function M.new(api)
  local self = { age = 0 }
  local names = { Beach = "beach", Shootingrange = "shooting", Autofix = "autofix" }
  local function state(mod)
    if mod == nil then return false, false end
    local busy, known = false, true
    for _, name in pairs(names) do
      local item = mod[name]
      if type(item) ~= "table" or type(item.active) ~= "boolean" then known = false
      else busy = busy or item.active end
    end
    return busy, known
  end
  function self:tick(delta)
    if type(delta) ~= "number" or delta < 0 then return end
    self.age = self.age + delta
    if self.age < 0.25 then return end
    self.age = 0
    local ok, errorText = pcall(function()
      local activity = api.system("PanamHappyEnding.PHEActivities")
      if activity == nil then return end
      local mod, absent = api.providers.date()
      if mod == nil then
        if absent and activity:ReservesNativeActor() then activity:OnDateProviderRemoved() end
        return
      end
      local busy, known = state(mod)
      if not known then return end
      local inGame = mod.runtimeData ~= nil and mod.runtimeData.inGame == true
      -- A reported active date keeps its reservation during transitions.
      -- An idle report needs the provider's loaded-world signal.
      if not inGame and not busy then return end
      local ready = inGame and mod.active == true
        and type(mod.sendMessageAndReact) == "function" and mod.messenger ~= nil
        and type(mod.messenger.forceIncoming) == "function"
        and mod.runtimeData.inMenu ~= true
      activity:UpdateDateProvider(ready, busy, inGame)
      if not ready or busy or not activity:DateReady() then return end
      -- Dispatch marks the persistent request before the provider can reenter.
      if not activity:DispatchDate() then return end
      local called, why = pcall(function() mod:sendMessageAndReact() end)
      if mod.runtimeData == nil or mod.runtimeData.inGame ~= true then return end
      local afterBusy, afterKnown = state(mod)
      if afterKnown then activity:UpdateDateProvider(ready, afterBusy, true) end
      local key = names[mod.currentCategory]
      local accepted = afterKnown and key ~= nil and mod[key].active == true
      if not called or not accepted then
        api.log("[PHE][activities] supported date booking did not confirm: " .. tostring(why or mod.currentCategory))
        -- A partial activity still owns its actor until the provider releases it.
        if afterKnown and not afterBusy then activity:DateFailed() end
      elseif activity:ConfirmDateBooking() then
        api.log("[PHE][activities] supported date booking accepted: " .. mod.currentCategory)
      end
    end)
    if not ok then api.log("[PHE][activities] date bridge unavailable: " .. tostring(errorText)) end
  end
  return self
end
return M
