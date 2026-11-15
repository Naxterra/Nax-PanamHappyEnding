-- Lease isolation and restoration tests, without claiming native AI playback.
local Module = assert(loadfile(assert(arg[1])))()
local count = 0
local function fresh()
  local id, actor = {}, {}
  function actor:GetEntityID() return id end
  local provider = { available=true, canBorrow=true }
  function provider:Actor() return self.available and actor or nil end
  function provider:CanBorrow(value) return value == id and self.canBorrow end
  local function owner()
    local s={epoch=0,active=false,armed=false,aborts=0}
    function s:BorrowEpoch() return self.epoch end
    function s:ArmBorrow(value) self.id=value;self.armed=true;return not self.armFailure end
    function s:DisarmBorrow(value) if value==self.id and not self.active then self.armed=false end end
    function s:OwnsBorrowedEntity(value) return self.active and self.id==value end
    function s:BorrowProbeReady() return self.probeReady end
    function s:RejectBorrowProbe(reason) self.rejected=reason end
    function s:Request(kind) assert(kind==5);self.active=not self.requestFailure;return self.requestFailure and 'refused' or '' end
    function s:DebugAbort() self.aborts=self.aborts+1 end
    return s
  end
  local a,p=owner(),owner()
  local systems={['PanamHappyEnding.PHEAffection']=a,['PanamHappyEnding.PHEPartnerPresentation']=p,
    ['PanamHappyEnding.PHEStandaloneCompanion']=provider}
  local api={system=function(name) return systems[name] end,Game={}}
  api.Game['OperatorEqual;IScriptableIScriptable;Bool']=function(x,y) return x==y end
  return Module.new(api),a,p,provider,systems,id
end
local function test(name,fn) fn();count=count+1;print('PASS '..name) end
test('active affection excludes presentation until actual release',function()
  local c,a,p=fresh();assert(c:begin());a.active=true
  assert(not c:begin('PanamHappyEnding.PHEPartnerPresentation'))
  a.active=false;c:tick();assert(c:begin('PanamHappyEnding.PHEPartnerPresentation'))
end)
test('scene restoration invalidates stale lease without aborting new owner',function()
  local c,a=fresh();assert(c:begin());a.active=true;a.epoch=1;c:tick();assert(c.lease==nil);assert(a.aborts==0)
end)
test('replaced native owner invalidates old reference',function()
  local c,a,p,provider,systems=fresh();assert(c:begin());a.active=true
  systems['PanamHappyEnding.PHEAffection']=p;c:tick();assert(c.lease==nil);assert(a.aborts==0)
end)
test('busy companion is never armed',function()
  local c,a,p,provider=fresh();provider.canBorrow=false;assert(not c:begin());assert(not a.armed)
end)
test('missing actor cannot acquire a lease',function()
  local c,a,p,provider=fresh();provider.available=false;assert(not c:begin());assert(c.lease==nil)
end)
test('wrong owner cancellation does not disarm active scene',function()
  local c,a=fresh();assert(c:begin());a.active=true;c:cancel('PanamHappyEnding.PHEPartnerPresentation');assert(c.lease~=nil)
end)
test('failed request cancels only its unstarted reservation',function()
  local c,a=fresh();a.probeReady=true;a.requestFailure=true;c:verify(3);assert(c.lease==nil);assert(not a.armed);assert(a.rejected=='refused')
end)
test('shutdown requests native abort without changing actor control',function()
  local c,a=fresh();assert(c:begin());a.active=true;c:shutdown();assert(a.aborts==1);assert(a.active);assert(c.lease==nil)
end)
print(count..' standalone lease checks passed')
