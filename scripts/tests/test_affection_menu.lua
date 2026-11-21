-- Execute with a Lua 5.1-compatible runtime. Mocks exercise routing and cleanup, not CET itself.
local source = assert(arg[1], "Pass the path to the CET init.lua")
local cases = 0
local function fresh(withBodyApi, standalone, deferProvider)
  local events, keys, hooks, facts, requests, messages, logged, observed = {}, {}, {}, {}, {}, {}, {}, {}
  local npc = { record = "Character.Panam", performing = false, held = true }
  local entity = { id = {hash="10410343ULL"} }
  function entity:GetEntityID() return self.id end
  function npc:GetEntity() return entity end
  function npc:GetRecordID() return self.record end
  function npc:IsPerformingWithPlayer() return self.performing end
  function npc:StopPerformanceWithPlayer() self.performing = false end
  function npc:SetInteractionHold(value) self.held = value end
  local menu = { suppressed = false, hides = 0 }
  function menu:HideHub()
    self.hides = self.hides + 1
    if not self.suppressed then npc.held = false end
  end
  function menu:SetSuppressed(value) self.suppressed = value end
  local focus = { player={}, looked=nil, target=npc, updates=0 }
  function menu:UpdateHub()
    focus.updates=focus.updates+1
    local target=hooks["NightCityAllies.UI.NCAInteractionMenu.GetProximityTarget"](self,function() return focus.target end)
    if target==nil then self:HideHub();self.shown=false;self.button=false
    else self.shown=true;self.button=true;npc.held=true end
  end
  local scene = { reason = "" }
  function scene:Request(kind)
    requests[#requests+1] = kind
    if self.reason == "" then facts.phe_affection_request = kind end
    return self.reason
  end
  function scene:DebugAbort() facts.phe_affection_request = 0 end
  function scene:SuppressesCompanionSpawn() return self.suppressSpawn == true end
  local systems = {
    ["PanamHappyEnding.PHEAffection"] = scene,
    ["PanamHappyEnding.PHEStandaloneCompanion"] = {
      UsesStandalone=function() return standalone==true end,
      PollLoadingPlacement=function() end,
      TakeMenuAction=function() return 0 end
    },
    ["NightCityAllies.UI.NCAInteractionMenu"] = menu
  }
  local provider=systems["PanamHappyEnding.PHEStandaloneCompanion"]
  if deferProvider then systems["PanamHappyEnding.PHEStandaloneCompanion"]=nil end
  local overrideCounts={}
  local body = {available=withBodyApi,userEnabled=false,suspensions={OtherMod=true},disabled=0,enabled=0}
  -- Ownership transactions are covered by test_companion_control.lua. These
  -- scenarios isolate menu/body routing from the native controller interface.
  local control = { allowed=true }
  function control:install() end
  function control:begin() return self.allowed, "ownership preflight refused" end
  function control:cancel() end
  function control:tick() end
  function control:verify() end
  function control:owns() return false end
  function control:shutdown() end
  function body.Disable(name) body.suspensions[name]=true;body.disabled=body.disabled+1;return true end
  function body.Enable(name) body.suspensions[name]=nil;body.enabled=body.enabled+1;return true end
  local env = setmetatable({
    CName = {new=function(x) return x end}, TweakDBID = {new=function(x) return x end},
    Observe = function(class, method, callback)
      observed[class.."."..method]=callback
    end,
    require = function(name)
      if name=="ending_receipts" then return {new=function() return {} end} end
      if name=="ending_bridge" then return {new=function() return {init=function() end,tick=function() end} end} end
      if name=="provider_presence" then return {new=function() return {date=function() return nil,true end,giftsBlockTakeover=function() return false end} end} end
      assert(name=="companion_control" or name=="standalone_control" or name=="vehicle_control" or name=="activity_context" or name=="date_bridge")
      return {new=function() return control end}
    end,
    Override = function(class, method, callback)
      local key=class.."."..method;hooks[key]=callback;overrideCounts[key]=(overrideCounts[key] or 0)+1
    end,
    registerForEvent = function(event, callback) assert(events[event] == nil); events[event] = callback end,
    registerHotkey = function(id, _, callback) assert(keys[id] == nil); keys[id] = callback end,
    print = function(text) messages[#messages+1] = text end,
    io = {open=function() return {write=function(_, line) logged[#logged+1]=line end,close=function() end} end},
    spdlog = {info=function() end},
    json = {encode=function() return "{}" end,decode=function() return {} end},
    GetMod = function(name)
      if body.available and name=="ImmersiveFirstPerson" then
        if body.flat then return body end
        return {version="2.2.0",api=body}
      end
    end,
    Game = {
      GetPlayer=function() return focus.player end,
      GetTargetingSystem=function() return {GetLookAtObject=function(_, player, friendly)
        assert(player==focus.player and friendly==true)
        if focus.error then error("targeting unavailable") end
        return focus.looked
      end} end,
      GetScriptableSystemsContainer=function() return {Get=function(_, name) return systems[name] end} end,
      GetQuestsSystem=function() return {
        GetFactStr=function(_, name) return facts[name] or 0 end,
        SetFactStr=function(_, name, value) facts[name] = value end
      } end
    }
  }, {__index=_G})
  local chunk = assert(loadfile(source)); setfenv(chunk,env)
  local mod = chunk(); events.onInit()
  local function route(tag, type)
    local delegated = 0
    local result = hooks["NightCityAllies.Npc.NpcHandle.PlayRoutine"](npc,
      {type=type or "standing",tag=tag},function() delegated=delegated+1;return "original-result" end)
    return result, delegated
  end
  cases = cases + 1
  return {events=events,keys=keys,npc=npc,menu=menu,scene=scene,facts=facts,requests=requests,
          route=route,mod=mod,messages=messages,systems=systems,body=body,hooks=hooks,control=control,
          focus=focus,entity=entity,provider=provider,overrideCounts=overrideCounts,logged=logged,observed=observed}
end

for tag, kind in pairs({kiss_pm=1,talk_pm=4,phe_hug=2}) do
  local s=fresh();local ok, delegated=s.route(tag)
  assert(ok and delegated==0 and #s.requests==0 and not s.npc.held)
  s.npc.held=true -- NCA ConfirmSelection reopens its root page after the override returns.
  s.events.onUpdate(.1);assert(#s.requests==0)
  s.events.onUpdate(.2);assert(s.requests[1]==kind and not s.npc.held)
  assert(s.menu.suppressed)
  s.facts.phe_affection_request=0;s.facts.phe_affection_return=1
  s.events.onUpdate(.1);assert(s.menu.suppressed)
  s.facts.phe_affection_return=0;s.events.onUpdate(.1);assert(not s.menu.suppressed)
end
do local s=fresh();s.npc.record="Character.Judy";local r,n=s.route("kiss_pm");assert(r=="original-result" and n==1) end
do local s=fresh();local r,n=s.route("dance");assert(r=="original-result" and n==1) end
do local s=fresh();local r,n=s.route("kiss_pm","sitting");assert(r=="original-result" and n==1) end
do local s=fresh();s.scene.reason="a scene is running (scene tier 4)";s.route("kiss_pm");s.events.onUpdate(.3);assert(not s.menu.suppressed) end
do local s=fresh();s.route("kiss_pm");local ok=s.route("talk_pm");assert(not ok);s.events.onUpdate(.3);assert(#s.requests==1) end
do local s=fresh();s.route("kiss_pm");s.events.onUpdate(51);assert(not s.menu.suppressed and #s.requests==0) end
do local s=fresh();s.route("kiss_pm");s.events.onShutdown();assert(not s.menu.suppressed) end
do local s=fresh();s.route("kiss_pm");s.scene.Request=function() error("request failed") end;s.events.onUpdate(.3);assert(not s.menu.suppressed) end
do local s=fresh();s.route("kiss_pm");s.mod.AffectionAbort();s.events.onUpdate(.3);assert(not s.menu.suppressed and #s.requests==0) end
do
  local s=fresh(true);s.keys.phe_hug()
  s.facts.phe_affection_request=0;s.facts.phe_affection_running=1;s.facts.phe_affection_return=1
  s.mod.AffectionAbort()
  assert(s.menu.suppressed and s.body.enabled==0 and s.body.suspensions.PanamHappyEnding)
  s.events.onUpdate(.1)
  assert(s.menu.suppressed and s.body.enabled==0)
  s.facts.phe_affection_running=0;s.events.onUpdate(.1)
  assert(s.menu.suppressed and s.body.enabled==0)
  s.facts.phe_affection_return=0;s.events.onUpdate(.1)
  assert(not s.menu.suppressed and s.body.enabled==1 and s.body.suspensions.OtherMod)
  s.events.onUpdate(.1);assert(s.body.enabled==1)
end

do
  local s=fresh()
  for id,kind in pairs({phe_kiss=1,phe_hug=2,phe_greet=3,phe_hold_hands=4}) do
    assert(s.keys[id],id);s.keys[id]();assert(s.requests[#s.requests]==kind)
    s.facts.phe_affection_request=0;s.events.onUpdate(.1)
  end
end
do
  local s=fresh();s.keys.phe_kiss()
  assert(s.menu.suppressed and not s.npc.held)
  s.facts.phe_affection_request=0;s.events.onUpdate(.1);assert(not s.menu.suppressed)
end
do
  local s=fresh();s.scene.reason="Panam is speaking";s.keys.phe_hug()
  assert(not s.menu.suppressed)
end
do
  local s=fresh();s.keys.phe_kiss();s.scene.reason="a moment is already running"
  s.keys.phe_hug()
  assert(s.menu.suppressed and s.facts.phe_affection_request==1)
end
do
  local s=fresh();s.route("kiss_pm");s.keys.phe_hug()
  assert(#s.requests==0 and s.menu.suppressed)
  s.events.onUpdate(.3)
  assert(#s.requests==1 and s.requests[1]==1 and s.menu.suppressed)
end
do
  local s=fresh(true);s.keys.phe_kiss()
  assert(s.body.suspensions.PanamHappyEnding and s.body.disabled==1)
  s.scene.reason="a moment is already running";s.keys.phe_hug()
  assert(s.body.suspensions.PanamHappyEnding and s.body.enabled==0)
  s.facts.phe_affection_request=0;s.events.onUpdate(.1)
  assert(s.body.suspensions.PanamHappyEnding==nil and s.body.suspensions.OtherMod and not s.body.userEnabled)
end
do
  local s=fresh(true);s.scene.reason="Panam is speaking";s.keys.phe_kiss()
  assert(s.body.disabled==1 and s.body.enabled==1 and not s.body.suspensions.PanamHappyEnding)
end
do
  local s=fresh(true);s.keys.phe_kiss();s.events.onShutdown()
  assert(not s.body.suspensions.PanamHappyEnding and s.body.suspensions.OtherMod)
end
do
  local s=fresh(true);s.systems["NightCityAllies.UI.NCAInteractionMenu"]=nil
  s.keys.phe_kiss();assert(s.body.suspensions.PanamHappyEnding)
  s.facts.phe_affection_request=0;s.events.onUpdate(.1)
  assert(not s.body.suspensions.PanamHappyEnding)
end
do
  local s=fresh();s.keys.phe_kiss();s.body.available=true;s.keys.phe_hug()
  assert(s.menu.suppressed and s.body.disabled==0 and s.facts.phe_affection_request==1)
end
do
  local s=fresh(true);s.systems["NightCityAllies.UI.NCAInteractionMenu"]=nil
  s.keys.phe_kiss();local accepted=s.route("talk_pm")
  assert(not accepted and s.body.suspensions.PanamHappyEnding and #s.requests==1)
end
do
  local s=fresh(true);s.body.flat=true;s.keys.phe_kiss()
  assert(s.body.suspensions.PanamHappyEnding)
  s.events.onShutdown();assert(not s.body.suspensions.PanamHappyEnding)
end
do
  local s=fresh();local spawn=s.hooks['NightCityAllies.Npc.NpcHandle.SpawnAt']
  local count=0
  local function original(position,rotation)
    assert(position=='position' and rotation=='rotation');count=count+1
  end
  s.scene.suppressSpawn=true
  spawn(s.npc,'position','rotation',original);assert(count==0)
  s.npc.record='Character.Judy'
  spawn(s.npc,'position','rotation',original);assert(count==1)
  s.npc.record='Character.Panam';s.scene.suppressSpawn=false
  spawn(s.npc,'position','rotation',original);assert(count==2)
  s.systems['PanamHappyEnding.PHEAffection']=nil
  spawn(s.npc,'position','rotation',original);assert(count==3)
end
-- The native selection and HideHub remain responsible for context and hold cleanup.
do
  local s=fresh();s.focus.looked=s.entity;s.menu:UpdateHub()
  assert(s.menu.shown and s.menu.button and s.npc.held)
  s.focus.looked=nil;s.events.onUpdate(.09);assert(s.menu.shown)
  s.events.onUpdate(.02)
  assert(not s.menu.shown and not s.menu.button and not s.npc.held)
end
do
  local s=fresh();s.menu:UpdateHub()
  assert(not s.menu.shown and not s.menu.button) -- proximity alone is insufficient
  s.focus.looked=s.entity;s.events.onUpdate(.1);assert(s.menu.shown)
end
do
  local s=fresh();s.focus.looked={GetEntityID=function() return {hash="999ULL"} end};s.menu:UpdateHub()
  assert(not s.menu.shown and not s.npc.held) -- another NPC, car or prop
end
do
  local s=fresh();s.focus.looked={GetEntityID=function() return {hash="10410343ULL"} end};s.menu:UpdateHub()
  assert(s.menu.shown) -- distinct Lua wrappers for the same native entity
end
do
  local s=fresh();s.focus.looked=s.entity;s.focus.target=nil;s.menu:UpdateHub()
  assert(not s.menu.shown) -- preserve NCA combat, vehicle and range refusals
end
do
  local s=fresh();s.npc.record="Character.Judy";s.menu:UpdateHub()
  assert(s.menu.shown) -- other companions retain native behavior
end
do
  local s=fresh();s.focus.player=nil;s.focus.looked=s.entity;s.menu:UpdateHub()
  assert(not s.menu.shown)
end
do
  local s=fresh();s.focus.error=true;s.menu:UpdateHub()
  assert(not s.menu.shown)
end
do
  local s=fresh();s.focus.looked=s.entity;s.menu:UpdateHub();s.keys.phe_kiss()
  local updates=s.focus.updates;s.events.onUpdate(.2)
  assert(s.menu.suppressed and s.focus.updates==updates) -- scene owns its hold
end
do
  local s=fresh();s.focus.looked=s.entity;s.menu:UpdateHub();s.focus.looked=nil
  local ran=false
  s.hooks["NightCityAllies.UI.NCAInteractionMenu.HandleAction"](s.menu,"Gear","consumer",function(action,consumer)
    assert(action=="Gear" and consumer=="consumer")
    assert(not s.menu.button and not s.menu.shown and not s.npc.held)
    ran=true
  end)
  assert(ran) -- look-away followed by a key before the next 100 ms refresh
end
do
  local s=fresh(false,true)
  assert(s.hooks["NightCityAllies.Npc.NpcHandle.PlayRoutine"]==nil)
  assert(s.hooks["NightCityAllies.UI.NCAInteractionMenu.HandleAction"]==nil)
  s.mod.Kiss()
  assert(s.requests[1]==1 and s.menu.hides==0 and not s.menu.suppressed)
end
do
  local s=fresh(true,true);s.mod.Hug()
  assert(s.requests[1]==2 and s.body.suspensions.PanamHappyEnding)
  s.facts.phe_affection_request=0;s.events.onUpdate(.2)
  assert(not s.body.suspensions.PanamHappyEnding and s.body.suspensions.OtherMod)
  assert(s.menu.hides==0)
end
do
  local s=fresh(false,true,true)
  assert(s.hooks["PanamHappyEnding.PHEPartnerPresentation.Begin"]==nil)
  s.systems["PanamHappyEnding.PHEStandaloneCompanion"]=s.provider
  s.events.onUpdate(1.1)
  assert(s.hooks["PanamHappyEnding.PHEPartnerPresentation.Begin"]~=nil)
  s.events.onUpdate(1.1)
  assert(s.overrideCounts["PanamHappyEnding.PHEPartnerPresentation.Begin"]==1)
  s.mod.Kiss();assert(s.requests[1]==1)
end
do
  local s=fresh(true,true)
  local queued=6
  s.provider.TakeMenuAction=function() local kind=queued;queued=0;return kind end
  s.events.onUpdate(.2)
  assert(s.requests[1]==6 and #s.requests==1, "private time did not use the existing exact-actor request path")
  assert(s.body.suspensions.PanamHappyEnding and s.menu.hides==0)
  s.facts.phe_affection_request=0;s.facts.phe_affection_return=1
  s.events.onUpdate(.2)
  assert(s.body.suspensions.PanamHappyEnding, "private body lease released before the companion returned")
  s.facts.phe_affection_return=0;s.events.onUpdate(.2)
  assert(not s.body.suspensions.PanamHappyEnding and s.body.suspensions.OtherMod)
  assert(#s.requests==1, "private request was duplicated")
end
do
  local s=fresh(false,true)
  assert(s.mod.ArrangeDate("shooting")==false, "retired practice booking was accepted")
  assert(s.mod.ArrangeDate("range")==false, "unknown practice alias was accepted")
  assert(s.mod.ArrangeDate("out_range")==false, "saved internal practice kind was accepted")
end
do
  local s=fresh(false,true)
  s.provider.PollLoadingPlacement=nil -- The container can expose a tearing-down native handle.
  s.events.onUpdate(.1)
  local polls=0
  s.provider.PollLoadingPlacement=function() polls=polls+1 end
  s.events.onUpdate(0) -- Loading continues even while simulation time is paused.
  assert(polls==1, "placement polling did not resume after the native method returned")
end

do
  local s=fresh()
  local function failures()
    local total=0
    for _,line in ipairs(s.logged) do
      if line:find("placement poll deferred",1,true) then total=total+1 end
    end
    return total
  end
  s.provider.PollLoadingPlacement=function() error("native handle expired during menu transition") end
  s.route("kiss_pm")
  s.events.onUpdate(.3)
  assert(s.requests[1]==1, "placement teardown interrupted unrelated control updates")
  s.events.onUpdate(.1)
  assert(failures()==1, "placement failure was not logged once per failed interval")
  s.provider.PollLoadingPlacement=function() end
  s.events.onUpdate(0)
  s.provider.PollLoadingPlacement=function() error("another native handle expired") end
  s.events.onUpdate(.1)
  assert(failures()==2, "placement polling did not recover and report a later failure")
end

do
  local s=fresh(true,true)
  local verified=0
  s.control.verify=function() verified=verified+1 end
  s.mod.Hug()
  s.facts.phe_affection_request=0
  s.provider.TakeMenuAction=nil -- The native system can outlive its projected methods.
  s.events.onUpdate(0)
  assert(verified==1 and not s.body.suspensions.PanamHappyEnding,
    "missing menu method interrupted ownership/body cleanup")
  local queued=6
  s.provider.TakeMenuAction=function() local kind=queued;queued=0;return kind end
  s.events.onUpdate(0);s.events.onUpdate(0)
  assert(#s.requests==2 and s.requests[2]==6,
    "a recovered menu action was lost or replayed")
end

do
  local s=fresh(false,true)
  local menu={}
  s.systems["PanamHappyEnding.PHECompanionMenu"]=menu
  local verified,ticks=0,0
  s.control.verify=function() verified=verified+1 end
  s.events.onUpdate(0)
  assert(verified==1, "missing native menu Tick interrupted control cleanup")
  menu.Tick=function() ticks=ticks+1 end
  s.events.onUpdate(0)
  assert(ticks==1 and verified==2, "native menu did not recover on the next frame")
end

do
  local s=fresh(false,true)
  local menu={Tick=function() error("native menu expired during transition") end}
  s.systems["PanamHappyEnding.PHECompanionMenu"]=menu
  local verified,polls=0,0
  s.control.verify=function() verified=verified+1 end
  local queued=6
  s.provider.TakeMenuAction=function() polls=polls+1;local kind=queued;queued=0;return kind end
  local function failures()
    local count=0
    for _,line in ipairs(s.logged) do
      if line:find("standalone menu poll deferred",1,true) then count=count+1 end
    end
    return count
  end
  s.events.onUpdate(0);s.events.onUpdate(0)
  assert(verified==2 and polls==0 and #s.requests==0 and failures()==1,
    "failed menu polling consumed a request or interrupted/repeated transition handling")
  menu.Tick=function() end
  s.events.onUpdate(0);s.events.onUpdate(0)
  assert(#s.requests==1 and s.requests[1]==6, "menu recovery did not dispatch exactly once")
  s.provider.TakeMenuAction=function() error("native action method expired") end
  s.events.onUpdate(0);s.events.onUpdate(0)
  assert(verified==6 and failures()==2,
    "menu polling did not recover and report a later action-method failure once")
end

do
  local s=fresh(false,true)
  local verified=0
  s.control.verify=function() verified=verified+1 end
  setmetatable(s.systems,{__index=function(_,name)
    if name=="PanamHappyEnding.PHECompanionMenu" then error("native menu lookup unavailable") end
  end})
  s.events.onUpdate(0)
  assert(verified==1, "native menu lookup failure interrupted later control updates")
  setmetatable(s.systems,nil)
  local queued=6
  s.provider.TakeMenuAction=function() local kind=queued;queued=0;return kind end
  s.events.onUpdate(0);s.events.onUpdate(0)
  assert(#s.requests==1 and s.requests[1]==6, "lookup failure permanently disabled menu polling")
end
do
  local s=fresh(false,true)
  local calls=0
  s.scene.BindingVerified=function() return false end
  s.control.verify=function(_,delta,manual)
    assert(delta==0 and manual==true);calls=calls+1;return true
  end
  assert(s.mod.VerifyAffection() and calls==1 and #s.requests==0,
    "manual binding retry must not replay a visible affection request")
  s.scene.BindingVerified=function() return true end
  assert(s.mod.VerifyAffection() and calls==1,"an already verified binding was rechecked")
end
do
  local s=fresh(false,true)
  s.systems['PanamHappyEnding.PHEActivities']={RecoveryStatus=function() error('tearing down') end}
  s.focus.player=nil
  assert(pcall(s.mod.Status),"read-only diagnostics failed during a native transition")
end

do
  local s=fresh(false,true)
  local calls={}
  s.provider.RecoveryStatus=function() calls.recovery=true;error('native system restoring') end
  s.provider.NativeEligibilityStatus=function() calls.native=true;return 'native eligibility sentinel' end
  s.systems['PanamHappyEnding.PHEPartner']={Status=function() calls.partner=true;return 'partner sentinel' end}
  s.facts.phe_tower_reunion_arrived=1
  local before={};for key,value in pairs(s.facts)do before[key]=value end
  assert(pcall(s.mod.Status),'status must survive a partially restored system')
  assert(calls.recovery and calls.native and calls.partner,'Tower-only status replaced complete diagnostics')
  local output=table.concat(s.messages,'\n')
  assert(output:find('native eligibility sentinel',1,true) and output:find('partner sentinel',1,true))
  assert(output:find('phe_tower_reunion_arrived=1',1,true),'Tower facts lost from combined diagnostics')
  for key,value in pairs(before)do assert(s.facts[key]==value,'read-only status changed progress') end
  for key,value in pairs(s.facts)do assert(before[key]==value,'status added a progress fact') end
end
do
  local s=fresh(false,true)
  local prepared=0
  s.provider.PrepareUninstall=function() prepared=prepared+1;return false end
  s.provider.UninstallReady=function() return false end
  assert(not s.mod.PrepareUninstall() and prepared==1,"unfinished cleanup was reported ready")
  s.provider.UninstallReady=function() return true end
  assert(s.mod.PrepareUninstall() and prepared==2,"ready cleanup was not acknowledged")
end
do
  local s=fresh(true,true);s.mod.Kiss()
  s.events.onUpdate(60)
  assert(s.body.suspensions.PanamHappyEnding and s.body.enabled==0,
    "real-time expiry released the body while the native request was pending")
  s.facts.phe_affection_request=0;s.facts.phe_affection_running=1
  s.events.onUpdate(120) -- Native simulation may have progressed only a few seconds.
  assert(s.body.suspensions.PanamHappyEnding and s.body.enabled==0)
  s.facts.phe_affection_running=0;s.facts.phe_affection_go=1
  s.events.onUpdate(60)
  assert(s.body.suspensions.PanamHappyEnding, "body returned before go cleanup")
  s.facts.phe_affection_go=0;s.facts.phe_affection_return=1
  s.events.onUpdate(60)
  assert(s.body.suspensions.PanamHappyEnding, "body returned before companion handback")
  s.facts.phe_affection_return=0;s.scene.suppressSpawn=true
  s.events.onUpdate(60)
  assert(s.body.suspensions.PanamHappyEnding, "owner's native cleanup was ignored")
  s.scene.suppressSpawn=false;s.events.onUpdate(0)
  assert(s.body.enabled==1 and not s.body.suspensions.PanamHappyEnding
    and s.body.suspensions.OtherMod and not s.body.userEnabled)
end
do
  local s=fresh(true,true);s.mod.Hug()
  s.facts.phe_affection_request=0;s.scene.suppressSpawn=true
  for _=1,20 do s.events.onUpdate(0) end
  assert(s.body.enabled==0 and s.body.suspensions.PanamHappyEnding,
    "paused simulation released the native owner's lease")
  s.mod.AffectionAbort()
  assert(s.body.enabled==0, "abort released presentation before native owner acknowledged handback")
  s.scene.suppressSpawn=false;s.events.onUpdate(0)
  assert(s.body.enabled==1)
end
do
  local s=fresh(true,true);s.mod.Kiss()
  s.scene.SuppressesCompanionSpawn=function() error("native projection is temporarily unavailable") end
  s.facts.phe_affection_request=0;s.events.onUpdate(120)
  assert(s.body.enabled==0 and s.body.suspensions.PanamHappyEnding,
    "unknown owner state was treated as completed cleanup")
  s.scene.SuppressesCompanionSpawn=function() return false end;s.events.onUpdate(0)
  assert(s.body.enabled==1)
end
do
  local s=fresh(true,true);s.mod.Kiss();s.facts.phe_affection_request=0
  s.scene.SuppressesCompanionSpawn=nil;s.events.onUpdate(120)
  assert(s.body.enabled==0, "missing owner method was inferred to mean native idle")
  s.systems["PanamHappyEnding.PHEAffection"]=nil;s.events.onUpdate(0)
  assert(s.body.enabled==0, "missing owner was inferred to mean native idle")
  s.observed["PlayerPuppet.OnDetach"]()
  assert(s.body.enabled==1, "world detach did not release unknown stale ownership")
end
do
  local s=fresh(true,true);s.mod.Kiss()
  s.facts.phe_affection_running=1;s.scene.suppressSpawn=true
  s.observed["PlayerPuppet.OnDetach"]()
  assert(s.body.enabled==1 and not s.body.suspensions.PanamHappyEnding
    and s.body.suspensions.OtherMod, "detach retained the previous world's presentation lease")
  s.observed["PlayerPuppet.OnDetach"]()
  assert(s.body.enabled==1, "detach released the same body lease twice")
end
do
  local s=fresh(true,true);s.mod.Kiss()
  s.facts.phe_affection_running=1;s.focus.player=nil;s.events.onUpdate(0)
  assert(s.body.enabled==1 and not s.body.suspensions.PanamHappyEnding,
    "a detached player left the named body suspension behind")
end
do
  local s=fresh(true,true);s.mod.Kiss()
  s.facts.phe_affection_running=1
  s.control.shutdown=function() error("native ownership system already detached") end
  s.events.onShutdown()
  assert(s.body.enabled==1 and not s.body.suspensions.PanamHappyEnding
    and s.body.suspensions.OtherMod, "shutdown error skipped named body cleanup")
end
print("Affection menu checks passed: "..cases.." scenarios (Lua mocks; CET playback unverified).")
