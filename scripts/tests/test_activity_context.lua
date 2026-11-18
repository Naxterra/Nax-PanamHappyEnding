local path=assert(arg[1])
local Module=assert(loadfile(path))()
local presence=assert(loadfile((path:gsub("activity_context%.lua$", "provider_presence.lua"))))()
local cases=0
local function check(name,fn) fn();cases=cases+1;print("PASS "..name) end
local function fresh(mods,archives)
  local s={mods=mods or {},archives=archives or {},calls={},owners={},audio={},logs={},hooks={}}
  local native={}
  function native:UpdateExternalActivities(date,menu)
    if s.nativeError then error("temporary native failure") end
    s.calls[#s.calls+1]={date,menu}
  end
  function native:OnExternalVoice(entry,label) s.audio[#s.audio+1]={entry,label} end
  local life={}
  function life:UpdateProviders(gifts,wanted) s.owners[#s.owners+1]={gifts,wanted} end
  local api={
    GetMod=function(name) if s.readError then error("temporary read failure") end;return s.mods[name] end,
    ModArchiveExists=function(name) if s.archiveError then error("archive status unavailable") end;return s.archives[name] == true end,
    system=function(name)
      if s.missingNative then return nil end
      return name=="PanamHappyEnding.PHEHomeLife" and life or native
    end,
    name=function(x) return {id=x} end,key=function(x) return assert(x.id) end,
    log=function(x) s.logs[#s.logs+1]=x end,
    Observe=function(class,method,callback) if s.hookError then error("signature unavailable") end;s.hooks[class..method]=callback end
  }
  api.providers=presence.new(api)
  s.control=Module.new(api)
  s.control:install()
  function s:tick(seconds) self.control:tick(seconds or 0.25);return self.calls[#self.calls] end
  function s:play(name) self.hooks["AudioSystemExtPlay;CNameEntityIDCName"]({}, {id=name}) end
  return s
end
check("missing optional mods report no activity",function()
  local s=fresh();local v=s:tick();assert(not v[1] and not v[2] and #s.logs==0)
  assert(#s.owners==1 and not s.owners[1][1] and not s.owners[1][2])
end)
check("installed gift and wanted providers retain their features",function()
  local gift={active=true};local wanted={enabled=false,hubVisible=false}
  local s=fresh({panam_gift_mod=gift,dedra_wanted_mod=wanted});s:tick()
  assert(s.owners[1][1] and s.owners[1][2] and gift.active and wanted.enabled==false)
  s.mods.panam_gift_mod=nil;s:tick();assert(s.owners[2][1] and s.owners[2][2])
  s.mods.dedra_wanted_mod=nil;s:tick();assert(s.owners[3][1] and not s.owners[3][2])
  local restarted=fresh(s.mods);restarted:tick();assert(not restarted.owners[1][1])
end)
check("gift assets without their Lua module block delivery takeover",function()
  local s=fresh({}, {["dedrapanamgiftra.archive"]=true});s:tick()
  assert(s.owners[1][1] and not s.owners[1][2])
end)
check("gift archive lookup can recover from an unconfirmed read",function()
  local s=fresh();s.archiveError=true;s:tick()
  assert(s.owners[1][1] and not s.owners[1][2])
  s.archiveError=false;s:tick()
  assert(not s.owners[2][1] and not s.owners[2][2])
end)
check("a failed provider read cannot authorize a takeover",function()
  local s=fresh();s:tick();local before=#s.owners
  s.readError=true;s:tick();assert(#s.owners==before)
  s.readError=false;s:tick();assert(#s.owners==before+1)
end)
check("all supported Panam date categories pause own content",function()
  for _,field in ipairs({"beach","shooting","autofix"}) do
    local mod={beach={active=false},shooting={active=false},autofix={active=false}}
    mod[field].active=true;local s=fresh({Dedrapanamgoondate=mod});local v=s:tick()
    assert(v[1] and not v[2] and mod[field].active==true)
    mod[field].active=false;assert(not s:tick()[1])
  end
end)
local pendingPhases={beach="wait_near_beach_icon",shooting="go_start_marker",autofix="go_main_marker"}
local function dates()
  return {beach={active=false,phase="idle"},shooting={active=false,phase="idle"},autofix={active=false,phase="idle"}}
end
check("a remote appointment allows conversation without consuming its reservation",function()
  for field,phase in pairs(pendingPhases) do
    local mod=dates();local appointment={active=true,phase=phase,uiShown=false,saveLocked=false,audioBusy=false}
    mod[field]=appointment
    local s=fresh({Dedrapanamgoondate=mod})
    assert(not s:tick()[1] and not s:tick(3)[1])
    assert(mod[field]==appointment and appointment.active and appointment.phase==phase)
    assert(not appointment.uiShown and not appointment.saveLocked and not appointment.audioBusy)
  end
end)
check("every entered physical date phase pauses conversation even between lines",function()
  local physical={
    beach={"truck_supplies_ui","anchor_prepare_ui","wait6_then_back_marker","back_cook_ui","wait5_then_blinkteleport","wait1_then_reward","go_pos4","pre_final_hold_and_wait_move","final_marker"},
    shooting={"go_step_marker","practice_running","after_practice","camp_branches_ui","camp_build_ui","camp_wait_still","camp_face_panamd2","return_marker"},
    autofix={"go_step2_marker","buy_ui","place_drink_ui","watch_ui","performance_ui"}
  }
  for field,phases in pairs(physical) do
    for _,phase in ipairs(phases) do
      local mod=dates();mod[field]={active=true,phase=phase,uiShown=false,saveLocked=false,audioBusy=false}
      local s=fresh({Dedrapanamgoondate=mod});assert(s:tick()[1],field.." "..phase)
    end
  end
end)
check("physical signals override a pending appointment or a lingering idle flag",function()
  for field,phase in pairs(pendingPhases) do
    for _,flag in ipairs({"uiShown","saveLocked","audioBusy","hudReduced","practiceRunning","watchStarted","sfxMuted"}) do
      for _,active in ipairs({true,false}) do
        local mod=dates();mod[field]={active=active,phase=phase};mod[field][flag]=true
        local s=fresh({Dedrapanamgoondate=mod});assert(s:tick()[1],field.." "..flag)
        mod[field][flag]=false;assert(not s:tick()[1])
      end
    end
  end
end)
check("started performance flags cannot masquerade as a remote appointment",function()
  local started={beach={"manualStartFired","voIntroPlayed","voD2BeforePlayed","voD2AfterPlayed","voPreFinalPlayed","voPreFinalScheduled"},shooting={"sentArrivalMsg","voNearPlayed","rangeChosen","panamd2Played"},autofix={"voIntroPlayed","buyDone","placedDrink"}}
  for field,flags in pairs(started) do
    for _,flag in ipairs(flags) do
      local mod=dates();mod[field]={active=true,phase=pendingPhases[field]};mod[field][flag]=true
      local s=fresh({Dedrapanamgoondate=mod});assert(s:tick()[1],field.." "..flag)
    end
  end
end)
check("unknown active phases fail closed on first sample and after a reservation",function()
  for field,phase in pairs(pendingPhases) do
    for _,unknown in ipairs({"idle","new_provider_phase",false,17}) do
      local mod=dates();mod[field]={active=true,phase=unknown}
      local s=fresh({Dedrapanamgoondate=mod});assert(s:tick()[1])
      mod[field].phase=phase;assert(not s:tick()[1])
      mod[field].phase=unknown;assert(s:tick()[1])
    end
    local mod=dates();mod[field]={active=true}
    assert(fresh({Dedrapanamgoondate=mod}):tick()[1])
  end
end)
check("one pending appointment cannot mask another date's physical activity",function()
  local mod=dates();mod.shooting={active=true,phase="go_start_marker"}
  mod.beach={active=true,phase="anchor_prepare_ui",audioBusy=false}
  local s=fresh({Dedrapanamgoondate=mod});assert(s:tick()[1])
  mod.beach={active=false,phase="idle"};assert(not s:tick()[1] and mod.shooting.active)
end)
check("malformed performance flags cannot authorize companion conversation",function()
  local mod=dates();mod.shooting={active=true,phase="go_start_marker",audioBusy="unknown"}
  local s=fresh({Dedrapanamgoondate=mod});assert(s:tick()[1])
end)
check("a read failure retains a physical performance until a known pending phase",function()
  local mod=dates();mod.shooting={active=true,phase="practice_running"}
  local s=fresh({Dedrapanamgoondate=mod});assert(s:tick()[1])
  s.readError=true;assert(s:tick(3)[1])
  s.readError=false;mod.shooting.phase="go_start_marker";assert(not s:tick()[1])
  assert(mod.shooting.active)
end)
check("voicemail prompt is independent of a date",function()
  local s=fresh({dedra_wanted_mod={hubVisible=true,characters={}}});local v=s:tick()
  assert(not v[1] and v[2]);s.mods.dedra_wanted_mod.hubVisible=false;assert(not s:tick()[2])
end)
check("audio observer identifies only exported recording events",function()
  local source={hubVisible=false,characters={PANAM={audio={voicemail="vm_panam",call_masc="call_panam"}}}}
  local s=fresh({dedra_wanted_mod=source});s:tick();s:play("random_sfx");assert(#s.audio==0)
  s:play("vm_panam");assert(#s.audio==1 and s.audio[1][2]=="vm_panam")
  assert(source.hubVisible==false and source.characters.PANAM.audio.voicemail=="vm_panam")
end)
check("all exported character recordings preserve unrelated audio",function()
  local s=fresh({dedra_wanted_mod={hubVisible=false,characters={
    PANAM={audio={voicemail="panam"}},JUDY={audio={voicemail="judy"}}}}})
  s:tick();s:play("panam");s:play("judy");s:play("differentmod")
  assert(#s.audio==2)
end)
check("temporary API failure retains an observed activity until known idle",function()
  local s=fresh({Dedrapanamgoondate={beach={active=true}}});assert(s:tick()[1])
  s.readError=true;assert(s:tick(1)[1]);assert(s:tick(1.1)[1]);assert(#s.logs==2)
  s:tick(1);assert(#s.logs==2);s.readError=false;assert(s:tick()[1])
end)
check("partial idle date state cannot release a different active category",function()
  local mod={beach={active=true},shooting={active=false},autofix={active=false}}
  local s=fresh({Dedrapanamgoondate=mod});assert(s:tick()[1])
  mod.beach=nil;assert(s:tick(3)[1])
  mod.beach={active=false};assert(not s:tick()[1])
end)
check("unsupported API does not mute indefinitely or flood logs",function()
  local s=fresh({Dedrapanamgoondate={changedAPI=true}});s:tick();s:tick(2.1)
  assert(#s.logs==1 and not s.calls[#s.calls][1]);s:tick(3);assert(#s.logs==1)
end)
check("native lookup failure cannot stop polling",function()
  local s=fresh();s.missingNative=true;s:tick();s.missingNative=false;assert(s:tick()~=nil)
  s.nativeError=true;s:tick();s.nativeError=false;assert(s:tick()~=nil)
end)
check("polling cadence does not run every frame",function()
  local s=fresh();s.control:tick(0.1);s.control:tick(0.1);assert(#s.calls==0)
  s.control:tick(0.1);assert(#s.calls==1)
end)
check("shutdown clears own flags without changing another mod",function()
  local state={beach={active=true}};local s=fresh({Dedrapanamgoondate=state});s:tick();s.control:shutdown()
  local v=s.calls[#s.calls];assert(not v[1] and not v[2] and state.beach.active)
end)
check("observer registration failure is reported and state polling survives",function()
  local s=fresh();s.hookError=true;s.control:install();assert(#s.logs==1)
  assert(s:tick()~=nil)
end)
print("Activity compatibility: "..cases.." cases passed.")
