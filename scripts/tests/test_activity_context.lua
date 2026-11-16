local Module=assert(loadfile(assert(arg[1])))()
local cases=0
local function check(name,fn) fn();cases=cases+1;print("PASS "..name) end
local function fresh(mods)
  local s={mods=mods or {},calls={},owners={},audio={},logs={},hooks={}}
  local native={}
  function native:UpdateExternalActivities(date,menu)
    if s.nativeError then error("temporary native failure") end
    s.calls[#s.calls+1]={date,menu}
  end
  function native:OnExternalVoice(entry,label) s.audio[#s.audio+1]={entry,label} end
  local life={}
  function life:UpdateProviders(gifts,wanted) s.owners[#s.owners+1]={gifts,wanted} end
  s.control=Module.new({
    GetMod=function(name) if s.readError then error("temporary read failure") end;return s.mods[name] end,
    system=function(name)
      if s.missingNative then return nil end
      return name=="PanamHappyEnding.PHEHomeLife" and life or native
    end,
    name=function(x) return {id=x} end,key=function(x) return assert(x.id) end,
    log=function(x) s.logs[#s.logs+1]=x end,
    Observe=function(class,method,callback) if s.hookError then error("signature unavailable") end;s.hooks[class..method]=callback end
  })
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
  s.mods.panam_gift_mod=nil;s:tick();assert(not s.owners[2][1] and s.owners[2][2])
  s.mods.dedra_wanted_mod=nil;s:tick();assert(not s.owners[3][1] and not s.owners[3][2])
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
