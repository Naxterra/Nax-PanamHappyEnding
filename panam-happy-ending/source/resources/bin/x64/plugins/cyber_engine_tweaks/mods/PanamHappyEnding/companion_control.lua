-- Scoped NCA ownership lease. Native arrays are copied by CET, so changes are
-- assigned back and verified through NCA's native lookup, not Lua readback.
local M = {}

function M.new(api)
  local self = { api = api, lease = nil, fault = nil, probe = nil, probeSeen = false, verifyAge = 0 }
  local record = api.TweakDBID.new("Character.Panam")
  local function key(id) return tostring(id.hash) end
  local function same(npc, id) return npc ~= nil and key(npc.entityID) == key(id) end
  local function sameRef(a, b)
    return a ~= nil and b ~= nil and api.Game["OperatorEqual;IScriptableIScriptable;Bool"](a, b)
  end
  local function copy(array)
    assert(type(array) == "table", "NCA handle array is unavailable")
    local out = {}
    for i, value in ipairs(array) do out[i] = value end
    return out
  end
  local function manager() return api.system("NightCityAllies.Npc.NpcManager") end
  local affectionOwner = "PanamHappyEnding.PHEAffection"
  local presentationOwner = "PanamHappyEnding.PHEPartnerPresentation"
  local function owner(name) return api.system(name or (self.lease and self.lease.ownerName) or affectionOwner) end
  local function deferRemoval(temporary, delay, all)
    local previous = self.lease.deferredDespawn
    self.lease.deferredDespawn = {
      temporary = temporary and (previous == nil or previous.temporary),
      delay = delay or 0, all = all or (previous ~= nil and previous.all) or false
    }
  end
  local function currentLease()
    local scene = owner()
    return self.lease ~= nil and scene ~= nil and sameRef(scene, self.lease.owner)
      and scene:BorrowEpoch() == self.lease.epoch and scene:OwnsBorrowedEntity(self.lease.id)
  end
  local function reportFault(reason)
    self.fault = tostring(reason)
    api.log("[PHE][affection] companion ownership bridge failed: " .. self.fault)
    if currentLease() then owner():DebugAbort() end
  end
  local function restoreLeased(npcs, list)
    local existing = npcs:FindHandle(record)
    if existing == nil then
      list[#list + 1] = self.lease.npc
      npcs.npcs = list
    else
      assert(sameRef(existing, self.lease.npc) and same(existing, self.lease.id), "a different Panam handle took ownership")
    end
    assert(sameRef(npcs:FindHandle(record), self.lease.npc) and same(npcs:FindHandle(record), self.lease.id), "NCA did not retain the original handle and entity")
  end

  function self:install()
    -- Full name verified in the installed compiled scripts. The no-argument
    -- overload delegates here; selecting an arbitrary short overload is unsafe.
    api.Override("NightCityAllies.Npc.NpcManager", "DespawnAll;Bool", function(npcs, temporary, wrapped)
      if self.probe ~= nil and sameRef(npcs, self.probe) then self.probeSeen = true; return end
      if not currentLease() then return wrapped(temporary) end
      if not sameRef(npcs, self.lease.manager) then return wrapped(temporary) end
      local original, called
      local ok, err = pcall(function()
        original = copy(npcs.npcs)
        local filtered, found = {}, false
        for _, npc in ipairs(original) do
          if sameRef(npc, self.lease.npc) and same(npc, self.lease.id) then found = true
          else filtered[#filtered + 1] = npc end
        end
        -- A different manager/context is never rewritten.
        if not found then return wrapped(temporary) end
        npcs.npcs = filtered
        assert(npcs:GetIndex(record) < 0, "native handle-array write failed")
        called = true
        wrapped(temporary)
        restoreLeased(npcs, copy(npcs.npcs))
        if not temporary or self.lease.ownerName == presentationOwner then
          deferRemoval(temporary, 0, true)
          if currentLease() then owner():DebugAbort() end
        end
        api.log("[PHE][affection] NCA retained the borrowed entity through its scene-tier cleanup")
      end)
      if not ok then
        -- Never resurrect the other handles after wrapped already deleted them.
        pcall(function()
          local list = called and copy(npcs.npcs) or original
          if list ~= nil then
            if not called then npcs.npcs = list end
            restoreLeased(npcs, copy(npcs.npcs))
          end
        end)
        reportFault(err)
      end
    end)
    api.Override("NightCityAllies.Npc.NpcHandle", "Despawn", function(npc, temporary, delay, wrapped)
      if currentLease() and sameRef(npc, self.lease.npc) and same(npc, self.lease.id) then
        -- Dismissal/other legitimate removal runs after native scene release.
        deferRemoval(temporary, delay, false)
        owner():DebugAbort()
        return
      end
      return wrapped(temporary, delay)
    end)
  end

  function self:begin(ownerName)
    ownerName = ownerName or affectionOwner
    if ownerName ~= affectionOwner and ownerName ~= presentationOwner then return false, "unknown lease owner" end
    self:tick()
    if self.fault ~= nil then return false, self.fault end
    if self.lease ~= nil then return false, "the previous companion lease is still active" end
    local npcs, scene = manager(), owner(ownerName)
    if npcs == nil or scene == nil then return false, "NCA or affection is unavailable" end
    local original
    local ok, err = pcall(function()
      local npc = npcs:FindHandle(record)
      assert(npc ~= nil and npc:IsSquad() and npc:IsSpawned() and npc:IsResolved(), "Panam is not a resolved squad companion")
      -- Match the loaded RTTI names, which differ from NCA's source fields.
      assert(type(npc.behaviorPaused) == "boolean", "NCA's native pause state is unavailable")
      assert(not npc.behaviorPaused, "another interaction has already paused Panam's behavior")
      local id = npc.entityID
      -- Exercise this exact overload on an empty, unattached controller. A
      -- missing hook cannot delete a companion because the probe owns none.
      self.probe = assert(api.NewObject("NightCityAllies.Npc.NpcManager"), "cannot create the bridge probe")
      self.probeSeen = false
      self.probe:DespawnAll(true)
      self.probe = nil
      assert(self.probeSeen, "the exact NCA cleanup hook is unavailable")
      original = copy(npcs.npcs)
      local filtered, found = {}, false
      for _, item in ipairs(original) do
        if sameRef(item, npc) and same(item, id) then found = true else filtered[#filtered + 1] = item end
      end
      assert(found, "NCA's native handle is absent from its reflected array")
      npcs.npcs = filtered
      assert(npcs:GetIndex(record) < 0 and npcs:FindHandle(record) == nil, "NCA's native lookup did not observe array isolation")
      npcs.npcs = original
      assert(sameRef(npcs:FindHandle(record), npc) and same(npcs:FindHandle(record), id), "NCA's native lookup did not restore Panam")
      for i, item in ipairs(original) do
        assert(npcs:GetIndex(item:GetRecordID()) == i - 1, "NCA's original handle order changed")
      end
      self.lease = { npc = npc, id = id, manager = npcs, owner = scene, ownerName = ownerName, epoch = scene:BorrowEpoch() }
      assert(scene:ArmBorrow(id), "the affection controller could not arm the lease")
      api.log("[PHE][affection] companion bridge verified by native lookup; entity " .. key(id))
    end)
    self.probe = nil
    if not ok then
      if original ~= nil then pcall(function() npcs.npcs = original end) end
      self.lease = nil
      return false, tostring(err)
    end
    return true
  end

  function self:cancel(expectedOwner)
    if expectedOwner ~= nil and (self.lease == nil or self.lease.ownerName ~= expectedOwner) then return end
    local scene = owner()
    if scene ~= nil and self.lease ~= nil then scene:DisarmBorrow(self.lease.id) end
    self:tick()
  end

  function self:verify(delta, manual)
    self.verifyAge = self.verifyAge + delta
    if (not manual and self.verifyAge < 3) or self.lease ~= nil then return false end
    self.verifyAge = 0
    local scene = owner(affectionOwner)
    if scene == nil or not scene:BorrowProbeReady(manual == true) then return false end
    local ok, reason = self:begin()
    if not ok then scene:RejectBorrowProbe(tostring(reason)); return false end
    local called, result = pcall(function() return scene:Request(5) end)
    if not called or result ~= "" then
      self:cancel()
      scene:RejectBorrowProbe(tostring(result))
      return false
    end
    return true
  end

  function self:tick()
    if self.lease == nil then return end
    local scene = owner()
    if scene == nil or not sameRef(scene, self.lease.owner) or scene:BorrowEpoch() ~= self.lease.epoch then
      self.lease = nil
      return
    end
    if scene ~= nil and scene:OwnsBorrowedEntity(self.lease.id) then return end
    local lease = self.lease
    self.lease = nil
    if lease.deferredDespawn ~= nil then
      local npcs = manager()
      if npcs ~= nil and sameRef(npcs, lease.manager) and sameRef(npcs:FindHandle(record), lease.npc)
        and same(npcs:FindHandle(record), lease.id) then
        lease.npc:Despawn(lease.deferredDespawn.temporary, lease.deferredDespawn.delay)
        if lease.deferredDespawn.all then
          local list, kept = copy(npcs.npcs), {}
          for _, npc in ipairs(list) do
            if not sameRef(npc, lease.npc) then kept[#kept + 1] = npc end
          end
          npcs.npcs = kept
        end
      end
    end
  end

  function self:owns(npc)
    return currentLease() and sameRef(npc, self.lease.npc) and same(npc, self.lease.id)
  end

  function self:shutdown()
    local scene = owner()
    if currentLease() then scene:DebugAbort() end
    -- Native scene cleanup and behavior release belong to PHEAffection, which
    -- remains loaded across a CET reload. Never resume a scene-owned actor here.
    self.lease = nil
  end
  return self
end

return M
