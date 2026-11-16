-- Exclusive scene lease for the companion owned by this mod.
local M = {}
function M.new(api)
  local self = { lease = nil, age = 0 }
  local affection = "PanamHappyEnding.PHEAffection"
  local presentation = "PanamHappyEnding.PHEPartnerPresentation"
  local function provider() return api.system("PanamHappyEnding.PHEStandaloneCompanion") end
  local function same(a, b)
    return a ~= nil and b ~= nil and api.Game["OperatorEqual;IScriptableIScriptable;Bool"](a, b)
  end
  function self:install() return true end
  function self:begin(name)
    name = name or affection
    if name ~= affection and name ~= presentation then return false, "unknown scene owner" end
    self:tick()
    if self.lease ~= nil then return false, "another companion scene still owns Panam" end
    local actor, scene = provider(), api.system(name)
    if actor == nil or scene == nil then return false, "companion control is unavailable" end
    local entity = actor:Actor()
    if entity == nil then return false, "Panam has not arrived" end
    local id = entity:GetEntityID()
    if not actor:CanBorrow(id) then return false, "Panam is occupied" end
    if not scene:ArmBorrow(id) then return false, "scene ownership could not be reserved" end
    self.lease = { owner=scene, name=name, epoch=scene:BorrowEpoch(), id=id }
    return true
  end
  function self:tick()
    local lease = self.lease
    if lease == nil then return end
    local scene = api.system(lease.name)
    if not same(scene, lease.owner) or scene:BorrowEpoch() ~= lease.epoch
      or not scene:OwnsBorrowedEntity(lease.id) then self.lease = nil end
  end
  function self:cancel(name)
    if self.lease == nil or (name ~= nil and name ~= self.lease.name) then return end
    self.lease.owner:DisarmBorrow(self.lease.id)
    self:tick()
  end
  function self:verify(delta, manual)
    self.age = self.age + delta
    if (not manual and self.age < 3) or self.lease ~= nil then return false end
    self.age = 0
    local scene = api.system(affection)
    if scene == nil or not scene:BorrowProbeReady(manual == true) then return false end
    local ok, why = self:begin()
    if not ok then scene:RejectBorrowProbe(tostring(why)); return false end
    local called, result = pcall(function() return scene:Request(5) end)
    if not called or result ~= "" then self:cancel(); scene:RejectBorrowProbe(tostring(result)); return false end
    return true
  end
  function self:owns() return false end
  function self:shutdown()
    if self.lease ~= nil then self.lease.owner:DebugAbort() end
    self.lease = nil
  end
  return self
end
return M
