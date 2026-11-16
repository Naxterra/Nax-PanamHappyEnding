-- Event-routing tests of the real CET adapter. Native credits/UI need the game.
local module=assert(loadfile(assert(arg[1], 'Pass ending_bridge.lua')))()
local cases=0
local function check(name,fn) fn();cases=cases+1;print('PASS '..name) end
local function fresh()
  local s={facts={},hooks={},writes={},records=0,allocations=0,logs={},pregame=false,free=true,proofs={}}
  local native={verified=false}
  function native:SetVerified(hi,lo,ok) self.hi=hi;self.lo=lo;self.verified=ok end
  function native:CanIdentifyTimeline() return s.free and (s.facts.q307_done or 0)==0 and (s.facts.q307_point_of_no_return or 0)==0 end
  function native:CanContinue() return self.verified and s.free end
  local store={}
  function store:allocate()
    s.allocations=s.allocations+1
    if s.failAllocate then return nil end
    return 1700000000,7
  end
  function store:record(hi,lo,p)
    if not hi or not lo or hi<=0 or lo<=0 or not p.towerDone or not p.lover or not p.finalBoards then return false end
    s.records=s.records+1;s.proofs[hi..':'..lo]=true;return true
  end
  function store:has(hi,lo) return hi and lo and s.proofs[hi..':'..lo] or false end
  s.adapter=module.new({store=store,
    system=function() return native end,
    getFact=function(k) return s.facts[k] or 0 end,
    setFact=function(k,v) assert(k:sub(1,4)=='phe_','native fact write');s.writes[#s.writes+1]=k;s.facts[k]=v end,
    preGame=function() return s.pregame end,
    Observe=function(c,m,f) s.hooks[c..'.'..m]=f end,
    log=function(x) s.logs[#s.logs+1]=x end})
  s.native=native;s.adapter:init()
  function s:credits(final) self.hooks['CreditsGameController.OnSetUserData']({}, {isFinalBoards=final}) end
  return s
end
check('identity committed only in a playable pre-ending world',function()
  local s=fresh();s.free=false;s.adapter:tick(1);assert(s.allocations==0)
  s.free=true;s.adapter:tick(1);assert(s.allocations==1 and #s.writes==2)
  s.adapter:tick(1);assert(s.allocations==1 and #s.writes==2)
end)
check('old Tower and PONR worlds never receive retroactive identity',function()
  for _,key in ipairs({'q307_done','q307_point_of_no_return'}) do
    local s=fresh();s.facts[key]=1;s.adapter:tick(1);assert(s.allocations==0 and #s.writes==0)
  end
end)
check('allocation failure leaves save facts untouched',function()
  local s=fresh();s.failAllocate=true;s.adapter:tick(1);assert(#s.writes==0 and not s.native.verified)
end)
check('partial identity is never overwritten',function()
  local s=fresh();s.facts.phe_timeline_hi=10;s.adapter:tick(1);assert(#s.writes==0 and not s.native.verified)
end)
check('ordinary credits cannot record Tower proof',function()
  local s=fresh();s.adapter:tick(1);s.facts.q307_done=1;s.facts.sq027_panam_lover=1;s:credits(false);assert(s.records==0)
end)
check('actual ending, earned romance and saved identity all required',function()
  for _,missing in ipairs({'q307_done','sq027_panam_lover','phe_timeline_hi','phe_timeline_lo'}) do
    local s=fresh();s.facts={q307_done=1,sq027_panam_lover=1,phe_timeline_hi=10,phe_timeline_lo=20}
    s.facts[missing]=nil;s:credits(true);assert(s.records==0)
  end
end)
check('earned proof offers only matching timeline without importing progress',function()
  local s=fresh();s.adapter:tick(1);s.facts.q307_done=1;s.facts.sq027_panam_lover=1;s:credits(true);assert(s.records==1)
  s.facts.q307_done=0;s.adapter:tick(1);assert(s.native.verified and s.facts.phe_tower_continue==nil and #s.writes==2)
  s.facts.phe_timeline_lo=8;s.adapter:tick(1);assert(not s.native.verified)
end)
check('menu state clears when player reattaches',function()
  local s=fresh();s.native.verified=true;s.hooks['PlayerPuppet.OnGameAttached']();assert(not s.native.verified)
end)
check('pregame cannot record or seed gameplay progress',function()
  local s=fresh();s.pregame=true;s.adapter:tick(1);s:credits(true);assert(s.allocations==0 and s.records==0 and #s.writes==0)
end)
print('Ending adapter checks passed: '..cases..' scenarios (Lua mocks).')
