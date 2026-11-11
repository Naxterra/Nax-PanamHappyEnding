-- Ownership model tests. These exercise isolation, exact identity, failure and
-- cleanup. They do not claim to execute CET RTTI or the native scene resolver.
local source = assert(arg[1], "Pass companion_control.lua")
local Module = assert(loadfile(source))()
local cases = 0
local function check(name, callback)
  callback(); cases = cases + 1; print("PASS " .. name)
end
local function fresh(options)
  options = options or {}
  local hooks, logs, deleted = {}, {}, {}
  local scene = { active = false, armed = false, aborts = 0 }
  function scene:BorrowEpoch() return self.epoch or 0 end
  function scene:BorrowProbeReady() return self.wantProbe and not self.attempted and not self.active end
  function scene:RejectBorrowProbe(reason) self.attempted=true;self.rejected=reason end
  function scene:Request(kind)
    assert(kind==5)
    self.attempted=true
    if self.requestFailure then return "refused" end
    self.active=true;return ""
  end
  function scene:ArmBorrow(id) self.id = id; self.armed = true; return true end
  function scene:DisarmBorrow() if not self.active then self.armed = false end end
  function scene:OwnsBorrowedEntity(id) return self.active and self.id.hash == id.hash end
  function scene:DebugAbort() self.aborts = self.aborts + 1 end
  local presentation = setmetatable({ active=false, armed=false, aborts=0 }, {__index=scene})
  local function npc(record, id)
    local n = { record = record, entityID = {hash=id}, live=true, behaviorPaused=false }
    function n:GetRecordID() return self.record end
    function n:IsSquad() return true end
    function n:IsResolved() return self.live end
    function n:IsSpawned() return self.live end
    function n:Despawn(temporary, delay)
      local function original(t, d)
        self.live=false; deleted[#deleted+1]=id
        self.lastTemporary=t; self.lastDelay=d
      end
      local h=hooks["NightCityAllies.Npc.NpcHandle.Despawn"]
      if h then return h(self, temporary, delay, original) end
      return original(temporary,delay)
    end
    return n
  end
  local panam, other = npc("Character.Panam",11), npc("Character.Judy",22)
  local managers = {}
  local function newManager(initial)
    local native = initial or {}
    local obj = { writes=0, wrappedCalls=0 }
    local methods = {}
    function methods:GetIndex(record)
      for i,n in ipairs(native) do if n.record==record then return i-1 end end
      return -1
    end
    function methods:FindHandle(record)
      for _,n in ipairs(native) do if n.record==record then return n end end
    end
    function methods:DespawnAll(temporary)
      local function original(t)
        self.wrappedCalls=self.wrappedCalls+1
        for _,n in ipairs(native) do n.live=false;deleted[#deleted+1]=n.entityID.hash end
        native={}
        if self.afterWrapped then self.afterWrapped(native) end
      end
      local h=hooks["NightCityAllies.Npc.NpcManager.DespawnAll;Bool"]
      if h then
        local view=options.proxyProbe and #managers>1 and {rttiTarget=self} or self
        return h(view,temporary,original)
      end
      return original(temporary)
    end
    setmetatable(obj, {
      __index=function(_,k)
        if k=="npcs" then
          if options.noArray then return nil end
          local out={};for i,v in ipairs(native) do out[i]=v end;return out
        end
        return methods[k]
      end,
      __newindex=function(t,k,v)
        if k=="npcs" then
          if options.shadowSetter then rawset(t,k,v);return end
          if t.failWrite then t.failWrite=false;error("injected setter failure") end
          local out={};for i,item in ipairs(v) do out[i]=item end;native=out
          rawset(t,"writes",t.writes+1)
        else rawset(t,k,v) end
      end
    })
    managers[#managers+1]=obj
    return obj
  end
  local manager=newManager({panam,other})
  local api={
    Game={["OperatorEqual;IScriptableIScriptable;Bool"]=function(a,b)
      return (a.rttiTarget or a)==(b.rttiTarget or b)
    end},
    TweakDBID={new=function(x) return x end},
    log=function(x) logs[#logs+1]=x end,
    system=function(name)
      if name=="PanamHappyEnding.PHEAffection" then return scene end
      if name=="PanamHappyEnding.PHEPartnerPresentation" then return presentation end
      if name=="NightCityAllies.Npc.NpcManager" then return manager end
    end,
    NewObject=function() return newManager() end,
    Override=function(class, method, fn)
      if not (options.missingHook and method=="DespawnAll;Bool") then hooks[class.."."..method]=fn end
    end
  }
  local control=Module.new(api);control:install()
  return { control=control, scene=scene, presentation=presentation, manager=manager,panam=panam,other=other,
    hooks=hooks,logs=logs,deleted=deleted,npc=npc,newManager=newManager,managers=managers }
end
local function begin(s)
  local ok,reason=s.control:begin();assert(ok,reason);s.scene.active=true
end
check("preflight mutates native membership and restores exact original order",function()
  local s=fresh();begin(s)
  assert(s.manager.writes==2 and s.manager:FindHandle("Character.Panam")==s.panam)
  assert(s.manager:GetIndex("Character.Judy")==1 and #s.deleted==0)
end)
check("missing exact overload refuses before a live companion can be deleted",function()
  local s=fresh({missingHook=true});local ok=s.control:begin()
  assert(not ok and s.panam.live and s.other.live and #s.deleted==0 and not s.scene.armed)
end)
check("unavailable private array refuses without any native deletion",function()
  local s=fresh({noArray=true});assert(not s.control:begin());assert(#s.deleted==0)
end)
check("Lua shadow property cannot masquerade as a native setter",function()
  local s=fresh({shadowSetter=true});assert(not s.control:begin())
  assert(s.manager:FindHandle("Character.Panam")==s.panam and #s.deleted==0)
end)
check("temporary cleanup deletes other companions and retains exact leased actor",function()
  local s=fresh();begin(s);s.manager:DespawnAll(true)
  assert(s.panam.live and not s.other.live and #s.deleted==1 and s.deleted[1]==22)
  assert(s.manager:FindHandle("Character.Panam")==s.panam and s.manager:GetIndex("Character.Judy")==-1)
  s.scene.active=false;s.control:tick();assert(s.control.lease==nil and s.panam.live)
end)
check("unrelated cleanup delegates to its original handler",function()
  local s=fresh();s.manager:DespawnAll(true)
  assert(not s.panam.live and not s.other.live and s.manager.wrappedCalls==1)
end)
check("another manager does not inherit the leased handle",function()
  local s=fresh();begin(s);local unrelated=s.newManager({s.npc("Character.Kerry",33)})
  unrelated:DespawnAll(true)
  assert(unrelated:FindHandle("Character.Panam")==nil and s.panam.live)
end)
check("permanent dismissal waits for scene release then removes original actor",function()
  local s=fresh();begin(s);s.manager:DespawnAll(false)
  assert(s.scene.aborts==1 and s.panam.live and not s.other.live)
  s.control:tick();assert(s.panam.live)
  s.scene.active=false;s.control:tick()
  assert(not s.panam.live and s.panam.lastTemporary==false and #s.deleted==2)
end)
check("direct borrowed-actor removal is deferred without affecting other actors",function()
  local s=fresh();begin(s);s.panam:Despawn(true,2)
  assert(s.panam.live and s.scene.aborts==1)
  s.other:Despawn(true,0);assert(not s.other.live)
  s.scene.active=false;s.control:tick();assert(not s.panam.live and s.panam.lastDelay==2)
end)
check("request refusal disarms the unused lease",function()
  local s=fresh();assert(s.control:begin());s.control:cancel()
  assert(not s.scene.armed and s.control.lease==nil and s.panam.live)
end)
check("pre-existing pause belongs to the other interaction",function()
  local s=fresh();s.panam.behaviorPaused=true
  assert(not s.control:begin());assert(s.panam.behaviorPaused and #s.deleted==0)
end)
check("missing reflected pause property refuses before native membership changes",function()
  local s=fresh();s.panam.behaviorPaused=nil
  assert(not s.control:begin())
  assert(s.manager.writes==0 and #s.deleted==0 and not s.scene.armed)
end)
check("setter error before wrapped restores others without deleting anyone",function()
  local s=fresh();begin(s);s.manager.failWrite=true;s.manager:DespawnAll(true)
  assert(s.control.fault and s.scene.aborts==1 and #s.deleted==0)
  assert(s.manager:FindHandle("Character.Panam")==s.panam and s.manager:FindHandle("Character.Judy")==s.other)
end)
check("post-cleanup restoration error never resurrects deleted handles",function()
  local s=fresh();begin(s);s.manager.afterWrapped=function() s.manager.failWrite=true end
  s.manager:DespawnAll(true)
  assert(s.control.fault and s.scene.aborts==1 and s.panam.live and not s.other.live)
  assert(s.manager:FindHandle("Character.Panam")==s.panam and s.manager:FindHandle("Character.Judy")==nil)
end)
check("new handles created during wrapped cleanup survive merge",function()
  local s=fresh();begin(s);local freshNpc=s.npc("Character.Kerry",44)
  s.manager.afterWrapped=function() s.manager.npcs={freshNpc} end
  s.manager:DespawnAll(true)
  assert(s.manager:FindHandle("Character.Kerry")==freshNpc and s.manager:FindHandle("Character.Panam")==s.panam)
end)
check("deferred action cannot delete a replacement Panam",function()
  local s=fresh();begin(s);s.panam:Despawn(true,0)
  local replacement=s.npc("Character.Panam",55);s.manager.npcs={replacement}
  s.scene.active=false;s.control:tick();assert(replacement.live and #s.deleted==0)
end)
check("shutdown aborts without resuming or deleting a scene-owned actor",function()
  local s=fresh();begin(s);s.control:shutdown()
  assert(s.scene.aborts==1 and s.panam.live and #s.deleted==0 and s.control.lease==nil)
end)
check("native reference equality recognizes a different Lua wrapper for the hook probe",function()
  local s=fresh({proxyProbe=true});begin(s);assert(s.control.probeSeen and #s.deleted==0)
end)
check("a second manager holding the same handle is not rewritten by our lease",function()
  local s=fresh();begin(s);local second=s.newManager({s.panam})
  second:DespawnAll(true)
  assert(second:FindHandle("Character.Panam")==nil and second.wrappedCalls==1)
end)
check("rebuilt handle with reused entity ID does not receive an old deferred deletion",function()
  local s=fresh();begin(s);s.panam:Despawn(true,0)
  local replacement=s.npc("Character.Panam",11);s.manager.npcs={replacement}
  s.scene.active=false;s.control:tick();assert(replacement.live and #s.deleted==0)
end)
check("save load drops deferred work even if native objects and IDs survive",function()
  local s=fresh();begin(s);s.panam:Despawn(true,0)
  s.scene.epoch=1;s.scene.active=false;s.control:tick()
  assert(s.control.lease==nil and s.panam.live and #s.deleted==0)
end)
check("automatic verification waits until ready and then requests only kind five",function()
  local s=fresh();s.control:verify(4);assert(not s.scene.attempted)
  s.scene.wantProbe=true;s.control:verify(1);assert(not s.scene.attempted)
  s.control:verify(2);assert(s.scene.attempted and s.scene.active and #s.deleted==0)
  s.control:verify(4);assert(s.scene.active and #s.deleted==0)
end)
check("failed automatic bridge check is recorded without retrying every update",function()
  local s=fresh({missingHook=true});s.scene.wantProbe=true;s.control:verify(3)
  assert(s.scene.attempted and s.scene.rejected and not s.scene.active)
  local n=#s.managers;s.control:verify(4);assert(#s.managers==n and #s.deleted==0)
end)
check("automatic scene request refusal disarms its unused ownership lease",function()
  local s=fresh();s.scene.wantProbe=true;s.scene.requestFailure=true;s.control:verify(3)
  assert(s.scene.rejected and not s.scene.armed and s.control.lease==nil and #s.deleted==0)
end)
check("presentation and affection cannot lease the same companion concurrently",function()
  local s=fresh();assert(s.control:begin("PanamHappyEnding.PHEPartnerPresentation"));s.presentation.active=true
  assert(s.presentation.armed and not s.scene.armed and s.control:owns(s.panam))
  assert(not s.control:begin())
  s.control:cancel("PanamHappyEnding.PHEAffection");assert(s.control.lease~=nil)
  s.presentation.active=false;s.control:tick();assert(s.control.lease==nil and s.panam.live)
end)
check("presentation temporary cleanup aborts then replays exact original removal",function()
  local s=fresh();assert(s.control:begin("PanamHappyEnding.PHEPartnerPresentation"));s.presentation.active=true
  s.manager:DespawnAll(true)
  assert(s.panam.live and not s.other.live and s.presentation.aborts==1 and s.scene.aborts==0)
  s.presentation.active=false;s.control:tick()
  assert(not s.panam.live and s.panam.lastTemporary==true and s.manager:FindHandle("Character.Panam")==nil)
end)
check("permanent dismissal cannot be downgraded by later temporary cleanup",function()
  local s=fresh();assert(s.control:begin("PanamHappyEnding.PHEPartnerPresentation"));s.presentation.active=true
  s.manager:DespawnAll(false);s.panam:Despawn(true,2)
  s.presentation.active=false;s.control:tick()
  assert(not s.panam.live and s.panam.lastTemporary==false and s.manager:FindHandle("Character.Panam")==nil)
end)
check("presentation reload cannot replay deletion against the restored actor",function()
  local s=fresh();assert(s.control:begin("PanamHappyEnding.PHEPartnerPresentation"));s.presentation.active=true
  s.panam:Despawn(false,0);s.presentation.epoch=1;s.control:tick()
  assert(s.control.lease==nil and s.panam.live)
end)
print("Companion ownership model: "..cases.." cases passed.")
