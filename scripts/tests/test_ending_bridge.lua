-- Event-routing tests of the real CET adapter. Native credits/UI need the game.
local module=assert(loadfile(assert(arg[1], 'Pass ending_bridge.lua')))()
local cases=0
local function check(name,fn) fn();cases=cases+1;print('PASS '..name) end
local function fresh(aliasObservers)
  local s={facts={},hooks={},before={},after={},writes={},records=0,allocations=0,logs={},pregame=false,free=true,proofs={},campaigns={},identifications=0}
  local function before(c,m,f)
    local key=c..'.'..m;local prior=s.before[key]
    s.before[key]=prior and function(...)prior(...);f(...) end or f
  end
  local native={verified=false}
  function native:SetVerified(hi,lo,ok) self.hi=hi;self.lo=lo;self.verified=ok end
  function native:CanIdentifyTimeline() return s.free and (s.facts.q307_done or 0)==0 and (s.facts.q307_point_of_no_return or 0)==0 end
  function native:CanContinue() return self.verified and s.free end
  function native:CanIdentifyObservedTimeline() return s.worldReady~=false end
  local store={}
  function store:allocate()
    s.allocations=s.allocations+1
    if s.failAllocate then return nil end
    return 1700000000,6+s.allocations
  end
  function store:record(hi,lo,p)
    if not hi or not lo or hi<=0 or lo<=0 or not p.towerDone or not p.lover or not p.finalBoards then return false end
    s.records=s.records+1;s.proofs[hi..':'..lo]=true;return true
  end
  function store:has(hi,lo) return hi and lo and s.proofs[hi..':'..lo] or false end
  function store:identify(campaign,hi,lo)
    s.identifications=s.identifications+1
    if s.failIdentify then return nil end
    local saved=s.campaigns[campaign]
    if saved then
      if hi~=0 and (hi~=saved[1] or lo~=saved[2]) then return nil end
      return saved[1],saved[2]
    end
    if hi==0 and lo==0 then hi,lo=self:allocate() end
    if not hi then return nil end
    s.campaigns[campaign]={hi,lo};return hi,lo
  end
  s.adapter=module.new({store=store,
    system=function() return native end,
    getFact=function(k) return s.facts[k] or 0 end,
    setFact=function(k,v) assert(k:sub(1,4)=='phe_','native fact write');s.writes[#s.writes+1]=k;s.facts[k]=v end,
    preGame=function() return s.pregame end,
    Observe=function(c,m,f) s.hooks[c..'.'..m]=f;if aliasObservers then before(c,m,f) end end,
    ObserveBefore=before,
    ObserveAfter=function(c,m,f) s.after[c..'.'..m]=f end,
    log=function(x) s.logs[#s.logs+1]=x end})
  s.native=native;s.adapter:init()
  function s:credits(final) self.hooks['CreditsGameController.OnSetUserData']({}, {isFinalBoards=final}) end
  function s:select(campaign,index,dispatch,properties)
    self.pregame=true
    self.before['LoadGameMenuGameController.LoadGame']({},
      {GetPlaythroughID=properties and campaign or function()return campaign end,
       SaveIndex=properties and index or function()return index end})
    if dispatch~=false then self.before['gameuiSaveHandlingController.LoadSaveInGame']({},index) end
    self.after['LoadGameMenuGameController.LoadGame']()
  end
  function s:attach()
    self.hooks['PlayerPuppet.OnGameAttached']({});self.pregame=false
  end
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
local CAMPAIGN,FOREIGN='65119c4470fea4c1','6922234fd808cf51'
check('selected native ending and matching old checkpoint share identity but never auto continue',function()
  local s=fresh();s.facts={q307_done=1,sq027_panam_lover=1}
  s:select(CAMPAIGN,3);s:attach();s.adapter:tick(1)
  local hi,lo=s.facts.phe_timeline_hi,s.facts.phe_timeline_lo
  assert(hi and lo and s.records==0 and not s.native.verified)
  s:credits(true);assert(s.records==1)
  s.hooks['PlayerPuppet.OnDetach']();s.facts={sq027_panam_lover=1,q307_point_of_no_return=1}
  s:select(CAMPAIGN,7);s:attach();s.adapter:tick(1)
  assert(s.facts.phe_timeline_hi==hi and s.facts.phe_timeline_lo==lo and s.native.verified)
  assert(s.facts.phe_tower_continue==nil and s.records==1 and s.allocations==1)
end)
check('foreign native campaign cannot claim an earned mapped receipt',function()
  local s=fresh();s:select(CAMPAIGN,1);s:attach();s.adapter:tick(1)
  s.facts.q307_done=1;s.facts.sq027_panam_lover=1;s:credits(true)
  s.facts={q307_point_of_no_return=1};s:select(FOREIGN,2);s:attach();s.adapter:tick(1)
  assert(s.allocations==2 and not s.native.verified)
end)
check('unobserved quickload and Continue never adopt native campaign binding',function()
  for _,method in ipairs({'LoadLastCheckpoint','StartNewGame','StartGameDefinition','StartWorld'})do
    local s=fresh();s:select(CAMPAIGN,1)
    s.before['inkISystemRequestsHandler.'..method]();s.facts.q307_done=1
    s:attach();s.adapter:tick(1);assert(s.identifications==0 and #s.writes==0)
  end
end)
check('canceled failed and mismatched slot loads never adopt a campaign',function()
  for _,reason in ipairs({'cancel','not-dispatched','wrong-index','unobserved-load'})do
    local s=fresh();s:select(CAMPAIGN,1,reason~='not-dispatched')
    if reason=='cancel' then s.hooks['LoadGameMenuGameController.OnLoadSaveInGameCanceled']() end
    if reason=='wrong-index' then s.before['gameuiSaveHandlingController.LoadSaveInGame']({},2) end
    if reason=='unobserved-load' then s.before['inkISystemRequestsHandler.LoadSavedGame']({},1) end
    s.facts.q307_done=1;s:attach();s.adapter:tick(1)
    assert(s.identifications==0 and #s.writes==0,reason)
  end
end)
check('selection alone cannot change current world and fresh attach must settle first',function()
  local s=fresh();s:select(CAMPAIGN,1);s.adapter:tick(1)
  assert(s.identifications==0 and #s.writes==0)
  s:attach();s.worldReady=false;s.adapter:tick(1);assert(s.identifications==0)
  s.worldReady=true;s.adapter:tick(1);assert(s.identifications==1 and #s.writes==2)
end)
check('detach and an unobserved attach discard previously observed campaign',function()
  local s=fresh();s:select(CAMPAIGN,1);s:attach();s.adapter:tick(1)
  s.hooks['PlayerPuppet.OnDetach']();s.facts={q307_done=1}
  s:attach();local before=s.identifications;s.adapter:tick(1)
  assert(s.identifications==before and not s.native.verified)
end)
check('native binding failure preserves all nonzero save-local facts',function()
  local s=fresh();s.facts={phe_timeline_hi=5,phe_timeline_lo=6,q307_done=1}
  s.failIdentify=true;s:select(CAMPAIGN,1);s:attach();s.adapter:tick(1)
  assert(#s.writes==0 and s.facts.phe_timeline_hi==5 and s.facts.phe_timeline_lo==6 and not s.native.verified)
end)
check('delayed main-menu transition confirms the same selected slot',function()
  local s=fresh();s:select(CAMPAIGN,4,false)
  s.before['LoadGameMenuGameController.OnTransitionFinishedPreGame']()
  s.before['gameuiSaveHandlingController.LoadSaveInGame']({},4)
  s.before['inkISystemRequestsHandler.LoadSavedGame']({},4)
  s.after['LoadGameMenuGameController.OnTransitionFinishedPreGame']()
  s:attach();s.adapter:tick(1);assert(s.identifications==1)
end)
check('CET primitive getters and native method getters both identify selected save',function()
  for _,properties in ipairs({false,true})do
    local s=fresh();s.facts.q307_done=1;s:select(CAMPAIGN,4,true,properties)
    s:attach();s.adapter:tick(1);assert(s.identifications==1 and #s.writes==2)
  end
end)
check('an existing nonce that conflicts with the native binding is never overwritten',function()
  local s=fresh();s.campaigns[CAMPAIGN]={1700000000,7}
  s.facts={phe_timeline_hi=1700000000,phe_timeline_lo=8,q307_done=1}
  s:select(CAMPAIGN,4);s:attach();s.adapter:tick(1)
  assert(#s.writes==0 and s.facts.phe_timeline_lo==8 and not s.native.verified)
end)
check('a dispatched menu puppet teardown preserves only the pending load',function()
  local s=fresh();s:select(CAMPAIGN,4);s.hooks['PlayerPuppet.OnDetach']()
  assert(s.identifications==0);s:attach();s.adapter:tick(1);assert(s.identifications==1)
end)
check('migration diagnostics contain no native campaign ID and do not repeat every tick',function()
  local s=fresh();s:select(CAMPAIGN,4);s:attach();s.adapter:tick(1)
  local count=#s.logs;s.adapter:tick(1);s.adapter:tick(1);assert(#s.logs==count)
  for _,line in ipairs(s.logs)do assert(not line:find(CAMPAIGN,1,true)) end
  assert(count==4)
end)
check('actual CET Observe-before alias cannot close selected scope before native dispatch',function()
  local s=fresh(true);s:select(CAMPAIGN,4,true,true)
  s:attach();s.adapter:tick(1);assert(s.identifications==1 and #s.writes==2)
end)
check('native userdata callback arguments cannot become concatenated log reasons',function()
  local nativeObject=setmetatable({}, {__concat=function()error('native userdata must not be concatenated')end})
  for _,method in ipairs({'LoadLastCheckpoint','StartNewGame','StartGameDefinition','StartWorld'})do
    local s=fresh();s:select(CAMPAIGN,4)
    s.before['inkISystemRequestsHandler.'..method](nativeObject,1)
    s.facts.q307_done=1;s:attach();s.adapter:tick(1);assert(s.identifications==0)
  end
  local s=fresh();s:select(CAMPAIGN,4)
  s.hooks['LoadGameMenuGameController.OnLoadSaveInGameCanceled'](nativeObject)
  s.facts.q307_done=1;s:attach();s.adapter:tick(1);assert(s.identifications==0)
end)
print('Ending adapter checks passed: '..cases..' scenarios (Lua mocks).')
