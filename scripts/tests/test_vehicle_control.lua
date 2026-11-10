-- Execute with Lua 5.1. Native mounting and AI behavior still require game verification.
local source = assert(arg[1], "Pass the path to vehicle_control.lua")
local module = assert(loadfile(source))()
local cases = 0
local function fresh()
  local s = {record="Character.Panam", squad=true, behavior="Passenger", player={IsDead=function() return false end},
    playerParent={hash="701ULL"}, panamParent={hash="701ULL"}, context={isInCar=true},
    sceneOwned=false, dead=false, calls=0, messages={},hooks={},seat="seat_front_right"}
  s.car={IsDestroyed=function() return s.destroyed end,IsFlippedOver=function() return s.flipped end,
    GetEntityID=function() return s.playerParent end}
  s.entity={IsDead=function() return s.dead end}
  s.npc={
    GetRecordID=function() return s.record end,
    IsSquad=function() return s.squad end,
    IsActiveBehavior=function(_,name) return s.behavior==name end,
    GetEntity=function() return s.entity end
  }
  local mounting={GetMountingInfoSingleWithObjects=function(_,entity)
    if s.queryError then error("mount unavailable") end
    if entity==s.player then return {parentId=s.playerParent} end
    assert(entity==s.entity)
    return {parentId=s.panamParent,slotId={id=s.seat}}
  end}
  module.new({
    TweakDBID={new=function(id) return id end},
    system=function(name)
      if name=="NightCityAllies.Persistence.ContextSystem" then return s.context end
      assert(name=="PanamHappyEnding.PHEAffection")
      return {SuppressesCompanionSpawn=function() return s.sceneOwned end}
    end,
    Game={GetPlayer=function() return s.player end,FindEntityByID=function() return s.car end,
      GetMountingFacility=function() if not s.noMounting then return mounting end end},
    log=function(message) s.messages[#s.messages+1]=message end,
    Override=function(class,method,fn)
      assert(class=="NightCityAllies.Npc.NpcHandle")
      s.hooks[method]=fn
    end
  }):install()
  function s.run()
    return s.hooks.SetCombatBehavior(s.npc,function() s.calls=s.calls+1;s.behavior="Combat";return "native" end)
  end
  cases=cases+1
  return s
end
do
  local s=fresh();s.run();s.run()
  assert(s.calls==0 and s.behavior=="Passenger")
  assert(s.messages[#s.messages]:find("retained Panam's passenger behavior",1,true))
end
for _,change in ipairs({
  function(s) s.record="Character.Judy" end,
  function(s) s.squad=false end,
  function(s) s.behavior="FollowPlayer" end,
  function(s) s.behavior="Driver" end,
  function(s) s.context.isInCar=false end, -- V is already exiting, mounting IDs lag behind
  function(s) s.context=nil end,
  function(s) s.playerParent={hash="0ULL"} end,
  function(s) s.panamParent={hash="0ULL"} end,
  function(s) s.panamParent={hash="702ULL"} end,
  function(s) s.playerParent=nil end,
  function(s) s.playerParent={} end,
  function(s) s.player=nil end,
  function(s) s.entity=nil end,
  function(s) s.dead=true end,
  function(s) s.player.IsDead=function() return true end end,
  function(s) s.destroyed=true end,
  function(s) s.flipped=true end,
  function(s) s.car=nil end,
  function(s) s.noMounting=true end,
  function(s) s.sceneOwned=true end,
  function(s) s.queryError=true end
}) do
  local s=fresh();change(s)
  assert(s.run()=="native" and s.calls==1 and s.behavior=="Combat")
end
do
  local s=fresh();s.run();assert(s.calls==0)
  s.context.isInCar=false;s.run();assert(s.calls==1 and s.behavior=="Combat")
end
do
  local s=fresh();local calls=0
  local function original(car,seat,instant)
    assert(car==s.car and seat==s.seat);calls=calls+1;return "native-seat"
  end
  s.run()
  assert(s.hooks.SetPassengerBehavior(s.npc,s.car,s.seat,false,original)==nil and calls==0)
  assert(s.hooks.SetPassengerBehavior(s.npc,s.car,s.seat,true,original)=="native-seat" and calls==1)
end
do
  local s=fresh();local calls=0
  local function original(car,seat,instant)
    assert(car==s.car and seat=="seat_back_right" and not instant);calls=calls+1
  end
  s.hooks.SetPassengerBehavior(s.npc,s.car,"seat_back_right",false,original)
  assert(calls==1) -- an actual seat change must run
end
do
  local s=fresh();s.context.isInCar=false;local calls=0
  s.hooks.SetPassengerBehavior(s.npc,s.car,s.seat,false,function() calls=calls+1 end)
  assert(calls==1)
end
print("Passenger combat model: "..cases.." cases passed (Lua mocks; native behavior unverified).")
