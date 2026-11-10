-- Keep Panam's existing passenger command when combat starts in V's vehicle.
-- NCA otherwise replaces it with on-foot combat, then dismisses unseated riders.
local M = {}

function M.new(api)
  local self = {}
  local record = api.TweakDBID.new("Character.Panam")
  local reportedError = false
  local function key(id)
    local hash = id ~= nil and id.hash or nil
    if hash == nil then return nil end
    local value = tostring(hash)
    if value:match("^0[UuLl]*$") then return nil end
    return value
  end
  local function sharedPassenger(npc)
    if npc:GetRecordID() ~= record or not npc:IsSquad() or not npc:IsActiveBehavior("Passenger") then return nil end
    -- NCA clears this before V's exit animation finishes. Native mount data
    -- alone can still name the old car while he is getting out.
    local context = api.system("NightCityAllies.Persistence.ContextSystem")
    if context == nil or context.isInCar ~= true then return nil end
    local scene = api.system("PanamHappyEnding.PHEAffection")
    if scene ~= nil and scene:SuppressesCompanionSpawn() then return nil end
    local player, entity = api.Game.GetPlayer(), npc:GetEntity()
    if player == nil or entity == nil or player:IsDead() or entity:IsDead() then return nil end
    local mounting = api.Game.GetMountingFacility()
    if mounting == nil then return nil end
    local playerMount = mounting:GetMountingInfoSingleWithObjects(player)
    local panamMount = mounting:GetMountingInfoSingleWithObjects(entity)
    local vehicle = playerMount ~= nil and key(playerMount.parentId) or nil
    if vehicle ~= nil and panamMount ~= nil and vehicle == key(panamMount.parentId) then
      local car = api.Game.FindEntityByID(playerMount.parentId)
      if car == nil or car:IsDestroyed() or car:IsFlippedOver() then return nil end
      return vehicle, panamMount.slotId ~= nil and panamMount.slotId.id or nil
    end
    return nil
  end

  function self:install()
    api.Override("NightCityAllies.Npc.NpcHandle", "SetCombatBehavior", function(npc, wrapped)
      local ok, vehicle = pcall(sharedPassenger, npc)
      if ok and vehicle ~= nil then
        api.log("[PHE][vehicle] retained Panam's passenger behavior during vehicle combat; vehicle " .. vehicle .. ".")
        return
      end
      if not ok and not reportedError then
        reportedError = true
        api.log("[PHE][vehicle] passenger check unavailable; using NCA behavior: " .. tostring(vehicle))
      end
      return wrapped()
    end)
    api.Override("NightCityAllies.Npc.NpcHandle", "SetPassengerBehavior", function(npc, car, seat, instant, wrapped)
      local ok, seated = pcall(function()
        if instant then return false end -- explicit spawn/load restoration still runs
        local vehicle, currentSeat = sharedPassenger(npc)
        return vehicle ~= nil and car ~= nil and currentSeat ~= nil
          and key(car:GetEntityID()) == vehicle and currentSeat == seat
      end)
      -- Combat-end DetermineBehavior reapplies the passenger behavior. Replacing
      -- an identical occupied seat would cancel its command before recreating it.
      if ok and seated then
        api.log("[PHE][vehicle] Panam kept her occupied passenger seat after the behavior refresh.")
        return
      end
      return wrapped(car, seat, instant)
    end)
    api.log("[PHE][cet] Panam passenger combat guard registered")
  end
  return self
end

return M
