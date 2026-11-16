-- Pure persistence-protocol tests. The injected deterministic codec isolates
-- this module from CET's JSON/native runtime; it does not test CET itself.
local Module = assert(loadfile(assert(arg[1], 'receipt module path required')))()
local cases = 0
local MAX, MOD = 2147483647, 2147483648
local PROOF = { towerDone = true, lover = true, finalBoards = true }
local function test(name, run)
  run(); cases = cases + 1; print('PASS ' .. name)
end
local function clone(value)
  if type(value) ~= 'table' then return value end
  local result = {}; for k, v in pairs(value) do result[k] = clone(v) end
  return result
end
local function fixture()
  local c = { files = {}, writes = {}, now = 1234567890 }
  local documents = {}
  local function serialize(value)
    if type(value) == 'boolean' or type(value) == 'number' then return tostring(value) end
    if type(value) == 'string' then return '"' .. value:gsub('\\', '\\\\'):gsub('"', '\\"') .. '"' end
    assert(type(value) == 'table')
    local keys, pairsOut = {}, {}
    for k in pairs(value) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do pairsOut[#pairsOut + 1] = serialize(k) .. ':' .. serialize(value[k]) end
    return '{' .. table.concat(pairsOut, ',') .. '}'
  end
  function c:raw(document)
    local raw = serialize(document); documents[raw] = clone(document); return raw
  end
  function c:decode(raw)
    assert(documents[raw], 'malformed encoded document')
    return clone(documents[raw])
  end
  function c:seed(name, document) self.files[name] = self:raw(document) end
  function c:restart()
    self.store = Module.new({
      read = function(name)
        assert(name == 'endings_a.json' or name == 'endings_b.json')
        if c.readFault then return c.readFault(name) end
        return c.files[name]
      end,
      write = function(name, raw)
        assert(name == 'endings_a.json' or name == 'endings_b.json')
        c.writes[#c.writes + 1] = { name = name, raw = raw }
        if c.writeFault then return c.writeFault(name, raw) end
        c.files[name] = raw; return true
      end,
      encode = function(document)
        if c.encodeFault then return c.encodeFault(document) end
        return c:raw(document)
      end,
      decode = function(raw)
        if c.decodeFault then return c.decodeFault(raw) end
        return c:decode(raw)
      end,
      clock = function()
        if c.clockFault then return c.clockFault() end
        return c.now
      end
    })
    return self.store
  end
  c:restart(); return c
end
local function allocated(c)
  local hi, lo = c.store:allocate(); assert(hi and lo); return hi, lo
end
local function earned(c)
  local hi, lo = allocated(c); assert(c.store:record(hi, lo, PROOF)); return hi, lo
end
local function doc(revision, serial, receipts)
  return { schema = 1, revision = revision, serial = serial, receipts = receipts or {} }
end

test('both missing files permit first durable positive identity', function()
  local c = fixture(); local hi, lo = allocated(c)
  assert(hi == c.now and lo == 1)
  assert(c.files['endings_a.json'] and not c.files['endings_b.json'])
  local saved = c:decode(c.files['endings_a.json'])
  assert(saved.schema == 1 and saved.revision == 1 and saved.serial == 1)
  assert(not c.store:has(hi, lo))
end)

test('clock wraps to31bits while persisted serial advances after restart', function()
  local c = fixture(); c.now = MOD + 17
  local hi, lo = allocated(c); assert(hi == 17 and lo == 1)
  c:restart(); local hi2, lo2 = allocated(c)
  assert(hi2 == hi and lo2 == 2)
end)

test('proof matches exact nonce only and never another campaign', function()
  local c = fixture(); local hi, lo = earned(c); local hi2, lo2 = allocated(c)
  assert(c.store:has(hi, lo)); assert(not c.store:has(hi2, lo2))
  assert(not c.store:has(hi + 1, lo)); assert(not c.store:has(hi, lo + 1))
end)

test('new campaign store cannot inherit an older receipt file implicitly', function()
  local old = fixture(); local hi, lo = earned(old)
  local fresh = fixture(); fresh.now = old.now + 1
  local newHi, newLo = allocated(fresh)
  assert(not fresh.store:has(hi, lo) and not old.store:has(newHi, newLo))
end)

test('all three earned facts must be boolean true', function()
  local c = fixture(); local hi, lo = allocated(c); local before = #c.writes
  local denied = {
    {}, { towerDone = true, finalBoards = true }, { towerDone = true, lover = false, finalBoards = true },
    { towerDone = false, lover = true, finalBoards = true }, { towerDone = true, lover = true, finalBoards = false },
    { towerDone = true, lover = true }, { towerDone = 1, lover = true, finalBoards = true }
  }
  for _, proof in ipairs(denied) do assert(not c.store:record(hi, lo, proof)) end
  assert(not c.store:record(hi, lo, nil)); assert(#c.writes == before)
  assert(not c.store:has(hi, lo)); assert(c.store:record(hi, lo, PROOF))
end)

test('unallocated serial cannot become a receipt', function()
  local c = fixture(); assert(not c.store:record(c.now, 1, PROOF)); assert(#c.writes == 0)
  local hi, lo = allocated(c)
  assert(not c.store:record(hi, lo + 1, PROOF)); assert(#c.writes == 1)
end)

test('restart and repeated final-board callbacks deduplicate without rewriting', function()
  local c = fixture(); local hi, lo = earned(c); local writes = #c.writes
  c:restart(); assert(c.store:has(hi, lo)); assert(c.store:record(hi, lo, PROOF))
  assert(c.store:record(hi, lo, PROOF)); assert(#c.writes == writes)
end)

test('second instance rereads newer serial and preserves its proof', function()
  local c = fixture(); local first = c.store; local hi, lo = earned(c)
  local second = c:restart(); local _, lo2 = allocated(c); assert(lo2 == lo + 1)
  local _, lo3 = first:allocate(); assert(lo3 == lo2 + 1)
  assert(second:has(hi, lo) and first:has(hi, lo))
end)

test('every commit alternates files and keeps the preceding valid copy', function()
  local c = fixture(); local hi, lo = allocated(c)
  local first = c.files['endings_a.json']; assert(c.store:record(hi, lo, PROOF))
  assert(c.files['endings_a.json'] == first)
  local second = c.files['endings_b.json']; allocated(c)
  assert(c.files['endings_b.json'] == second)
  assert(c.writes[1].name == 'endings_a.json' and c.writes[2].name == 'endings_b.json'
    and c.writes[3].name == 'endings_a.json')
end)

test('partial successful-looking write cannot issue an identity or lose old proof', function()
  local c = fixture(); local hi, lo = earned(c); local previous = c.files['endings_b.json']
  c.writeFault = function(name, raw) c.files[name] = raw:sub(1, 12); return true end
  assert(c.store:allocate() == nil); assert(c.files['endings_b.json'] == previous)
  c.writeFault = nil; c:restart(); assert(c.store:has(hi, lo))
  local damaged = c.files['endings_a.json']; local writes = #c.writes
  assert(c.store:allocate() == nil and #c.writes == writes)
  assert(c.files['endings_a.json'] == damaged)
end)

test('failed or thrown write preserves the previous valid slot', function()
  local c = fixture(); local hi, lo = earned(c); local previous = c.files['endings_b.json']
  c.writeFault = function() return false end; assert(c.store:allocate() == nil)
  c.writeFault = function(name) c.files[name] = 'partial'; error('disk interrupted') end
  assert(c.store:allocate() == nil); assert(c.files['endings_b.json'] == previous)
  c.writeFault = nil; c:restart(); assert(c.store:has(hi, lo))
end)

test('failed readback does not commit and restart never reuses written serial', function()
  local c = fixture(); local hi, lo = earned(c)
  c.writeFault = function(name, raw)
    c.files[name] = raw
    c.readFault = function() error('readback unavailable') end
    return true
  end
  assert(c.store:allocate() == nil)
  c.readFault, c.writeFault = nil, nil; c:restart()
  local _, nextLo = allocated(c); assert(nextLo == 3 and c.store:has(hi, lo))
end)

test('readback raw bytes must match even when both documents decode', function()
  local c = fixture(); local hi, lo = earned(c); local old = c.files['endings_b.json']
  c.writeFault = function(name)
    c.files[name] = c:raw(doc(3, 2, {})); return true
  end
  assert(c.store:allocate() == nil); assert(c.files['endings_b.json'] == old)
end)

test('one corrupt slot preserves readable proof without risking serial reuse', function()
  local c = fixture(); local hi, lo = earned(c); c.files['endings_a.json'] = 'damaged'
  c:restart(); local writes = #c.writes
  assert(c.store:has(hi, lo) and c.store:record(hi, lo, PROOF))
  assert(c.store:allocate() == nil and not c.store:record(hi + 1, lo, PROOF))
  assert(#c.writes == writes and c.files['endings_a.json'] == 'damaged')
end)

test('corrupt latest allocation cannot reissue its already returned nonce', function()
  local c = fixture(); local hi, lo = allocated(c); local hi2, lo2 = allocated(c)
  assert(hi == hi2 and lo2 == lo + 1)
  c.files['endings_b.json'] = 'lost committed allocation'
  c:restart(); assert(c.store:allocate() == nil)
  assert(c.files['endings_b.json'] == 'lost committed allocation' and #c.writes == 2)
end)

test('existing corruption never silently initializes a fresh store', function()
  for _, files in ipairs({ { ['endings_a.json'] = 'damaged' },
    { ['endings_a.json'] = '', ['endings_b.json'] = 'truncated' } }) do
    local c = fixture(); c.files = files; c:restart()
    assert(c.store:allocate() == nil and not c.store:record(1, 1, PROOF))
    assert(not c.store:has(1, 1) and #c.writes == 0)
  end
end)

test('read exceptions fail closed even if the other slot is missing', function()
  local c = fixture(); c.readFault = function() error('access denied') end
  assert(c.store:allocate() == nil and not c.store:has(1, 1)); assert(#c.writes == 0)
end)

test('unreadable sibling cannot roll back a known valid serial', function()
  local c = fixture(); local hi, lo = earned(c)
  c.readFault = function(name) if name == 'endings_a.json' then error('access denied') end return c.files[name] end
  assert(c.store:allocate() == nil and not c.store:has(hi, lo))
  c.readFault = nil; assert(c.store:has(hi, lo))
end)

test('encoder failure or malformed output writes nothing', function()
  local c = fixture(); c.encodeFault = function() error('codec unavailable') end
  assert(c.store:allocate() == nil and #c.writes == 0)
  c.encodeFault = function() return 'not a document' end
  assert(c.store:allocate() == nil and #c.writes == 0)
end)

test('decoder exceptions and nonstring present files fail closed', function()
  local c = fixture(); c.files['endings_a.json'] = false
  assert(c.store:allocate() == nil)
  c.files['endings_a.json'] = 'anything'; c.decodeFault = function() error('malformed') end
  assert(c.store:allocate() == nil and #c.writes == 0)
end)

test('invalid schema revision serial and extra replay fields are rejected', function()
  local invalid = { doc(0, 1), doc(1.5, 1), doc(MAX + 1, 1), doc(1, 0), doc(1, 1.5), doc(1, MAX + 1) }
  local wrongSchema = doc(1, 1); wrongSchema.schema = 2; invalid[#invalid + 1] = wrongSchema
  local replay = doc(1, 1); replay.applyNextLoad = true; invalid[#invalid + 1] = replay
  for _, value in ipairs(invalid) do
    local c = fixture(); c:seed('endings_a.json', value)
    assert(c.store:allocate() == nil and not c.store:has(1, 1) and #c.writes == 0)
  end
end)

test('malformed nonce keys and false proof values invalidate a slot', function()
  local keys = { '0:1', '-1:1', '1:0', '01:1', '1:01', '1.0:1', '1e1:1', '2147483648:1', '1:2', '1:1:1' }
  for _, nonce in ipairs(keys) do
    local c = fixture(); c:seed('endings_a.json', doc(1, 1, { [nonce] = true }))
    assert(c.store:allocate() == nil and #c.writes == 0)
  end
  local c = fixture(); c:seed('endings_a.json', doc(1, 1, { ['1:1'] = false }))
  assert(c.store:allocate() == nil)
end)

test('invalid caller nonce parts never create or match proof', function()
  local c = fixture(); local hi, lo = earned(c); local writes = #c.writes
  for _, value in ipairs({ 0, -1, 0.5, MAX + 1, math.huge, '1' }) do
    assert(not c.store:has(value, lo) and not c.store:has(hi, value))
    assert(not c.store:record(value, lo, PROOF) and not c.store:record(hi, value, PROOF))
  end
  assert(not c.store:has(0 / 0, lo) and not c.store:record(hi, nil, PROOF))
  assert(#c.writes == writes)
end)

test('conflicting equal revisions and monotonicity violations fail closed', function()
  local c = fixture(); c:seed('endings_a.json', doc(2, 2, { ['1:1'] = true }))
  c:seed('endings_b.json', doc(2, 2, {})); assert(c.store:allocate() == nil)
  c:seed('endings_b.json', doc(3, 1, { ['1:1'] = true })); assert(c.store:allocate() == nil)
  c:seed('endings_b.json', doc(3, 3, {})); assert(c.store:allocate() == nil)
  assert(#c.writes == 0)
end)

test('identical mirrored revisions remain usable without destroying their proof', function()
  local c = fixture(); local value = doc(2, 2, { ['1:1'] = true })
  c:seed('endings_a.json', value); c:seed('endings_b.json', value)
  local _, lo = allocated(c); assert(lo == 3 and c.store:has(1, 1))
end)

test('receipt cap rejects new proof without evicting old campaigns', function()
  local c = fixture(); local receipts = {}
  for lo = 1, 128 do receipts['1:' .. lo] = true end
  c:seed('endings_a.json', doc(1, 128, receipts)); local hi, lo = allocated(c)
  local writes = #c.writes; assert(not c.store:record(hi, lo, PROOF)); assert(#c.writes == writes)
  for oldLo = 1, 128 do assert(c.store:has(1, oldLo)) end
end)

test('oversized receipt map and raw input cannot be treated as fresh', function()
  local c = fixture(); local receipts = {}
  for lo = 1, 129 do receipts['1:' .. lo] = true end
  c:seed('endings_a.json', doc(1, 129, receipts)); assert(c.store:allocate() == nil)
  c.files['endings_a.json'] = string.rep('x', 65537); assert(c.store:allocate() == nil)
  assert(#c.writes == 0)
end)

test('31bit serial exhausts safely and maximum valid nonce is exact', function()
  local c = fixture(); c.now = MAX; c:seed('endings_a.json', doc(1, MAX - 1))
  local hi, lo = allocated(c); assert(hi == MAX and lo == MAX)
  assert(c.store:record(hi, lo, PROOF) and c.store:has(hi, lo))
  assert(c.store:allocate() == nil)
end)

test('revision exhaustion retains readable proof and never rewrites', function()
  local c = fixture(); c:seed('endings_a.json', doc(MAX, 2, { ['1:1'] = true }))
  assert(c.store:has(1, 1) and c.store:record(1, 1, PROOF))
  assert(c.store:allocate() == nil and not c.store:record(1, 2, PROOF) and #c.writes == 0)
end)

test('invalid clock values cannot issue zero fractional or nonfinite identities', function()
  local c = fixture()
  for _, now in ipairs({ 0, MOD, -1, 1.5, math.huge, '123' }) do c.now = now; assert(c.store:allocate() == nil) end
  c.clockFault = function() error('clock unavailable') end; assert(c.store:allocate() == nil)
  assert(#c.writes == 0)
end)

test('only proof and identity metadata persist and native game globals are never touched', function()
  local prior = _G.Game; _G.Game = setmetatable({}, { __index = function() error('native access forbidden') end })
  local c = fixture(); local hi, lo = allocated(c)
  assert(c.store:record(hi, lo, { towerDone = true, lover = true, finalBoards = true, applyNextLoad = true }))
  for _, raw in pairs(c.files) do
    local value = c:decode(raw)
    for field in pairs(value) do assert(field == 'schema' or field == 'revision' or field == 'serial' or field == 'receipts' or field == 'campaigns') end
    for _, proof in pairs(value.receipts) do assert(proof == true) end
  end
  _G.Game = prior
end)

local CAMPAIGN, FOREIGN = '65119c4470fea4c1', '6922234fd808cf51'
test('native campaign identification survives restart without earning proof', function()
  local c=fixture();local hi,lo=c.store:identify(CAMPAIGN,0,0)
  assert(hi==c.now and lo==1 and not c.store:has(hi,lo))
  local writes=#c.writes;c:restart();c.now=c.now+10
  local againHi,againLo=c.store:identify(CAMPAIGN,0,0)
  assert(againHi==hi and againLo==lo and #c.writes==writes)
  assert(c.store:record(hi,lo,PROOF) and c.store:has(hi,lo))
end)
test('foreign campaigns receive independent identities and cannot reuse proof', function()
  local c=fixture();local hi,lo=c.store:identify(CAMPAIGN,0,0)
  assert(c.store:record(hi,lo,PROOF))
  local hi2,lo2=c.store:identify(FOREIGN,0,0)
  assert(hi2==hi and lo2~=lo and not c.store:has(hi2,lo2))
  assert(c.store:identify(FOREIGN,hi,lo)==nil)
end)
test('existing own nonce binds once but a native campaign mismatch never overwrites it', function()
  local c=fixture();local hi,lo=allocated(c)
  local h,l=c.store:identify(CAMPAIGN,hi,lo);assert(h==hi and l==lo)
  local writes=#c.writes
  assert(c.store:identify(CAMPAIGN,hi+1,lo)==nil)
  assert(c.store:identify(FOREIGN,hi,lo)==nil and #c.writes==writes)
  assert(c.store:identify(CAMPAIGN,hi,lo)==hi)
end)
test('old schema one receipts upgrade without losing previously earned proof', function()
  local c=fixture();c:seed('endings_a.json',doc(2,3,{['12:2']=true}))
  assert(c.store:has(12,2));assert(c.store:identify(CAMPAIGN,12,2)==12)
  c:restart();assert(c.store:has(12,2) and c.store:identify(CAMPAIGN,0,0)==12)
end)
test('native campaign commit failure preserves the older valid slot', function()
  local c=fixture();local hi,lo=earned(c);local before=clone(c.files)
  c.writeFault=function(name,raw)c.files[name]='partial';return true end
  assert(c.store:identify(CAMPAIGN,0,0)==nil)
  local retained=false;for name,raw in pairs(before)do if c.files[name]==raw then retained=true end end
  assert(retained and c.store:has(hi,lo))
  assert(c.store:identify(CAMPAIGN,0,0)==nil)
end)
test('malformed campaign IDs and partial or unallocated nonces fail closed', function()
  local c=fixture()
  for _,id in ipairs({'','0000000000000000','65119C4470FEA4C1','65119c4470fea4c','../endings_a.json'})do
    assert(c.store:identify(id,0,0)==nil)
  end
  assert(c.store:identify(CAMPAIGN,1,0)==nil)
  assert(c.store:identify(CAMPAIGN,1,1)==nil and #c.writes==0)
end)
test('conflicting or rolled back native bindings are not silently selected', function()
  local c=fixture();local old=doc(2,2);old.campaigns={[CAMPAIGN]='12:1'}
  local changed=doc(3,3);changed.campaigns={[CAMPAIGN]='12:2'}
  c:seed('endings_a.json',old);c:seed('endings_b.json',changed)
  assert(c.store:identify(CAMPAIGN,0,0)==nil and #c.writes==0)
  local duplicate=doc(4,3);duplicate.campaigns={[CAMPAIGN]='12:1',[FOREIGN]='12:1'}
  c:seed('endings_a.json',duplicate)
  c.files['endings_b.json']=nil
  assert(c.store:identify(CAMPAIGN,0,0)==nil)
end)

print(cases .. ' ending receipt checks passed')
