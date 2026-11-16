-- Proof storage only. A matching receipt may offer a choice; it never applies
-- story state, schedules a replay, or changes an already allocated identity.
local M = {}
local MAX = 2147483647
local MOD = 2147483648
local MAX_RECEIPTS = 128
local MAX_RAW = 65536
local FILES = { 'endings_a.json', 'endings_b.json' }

local function integer(value, minimum, maximum)
  return type(value) == 'number' and value == value and value >= minimum
    and value <= maximum and value == math.floor(value)
end

local function key(hi, lo)
  if not integer(hi, 1, MAX) or not integer(lo, 1, MAX) then return nil end
  return string.format('%.0f:%.0f', hi, lo)
end

local function campaignKey(value)
  return type(value) == 'string' and #value == 16 and value:match('^[0-9a-f]+$')
    and value ~= '0000000000000000' and value or nil
end

local function nonceParts(value)
  if type(value) ~= 'string' then return nil end
  local hi, lo = value:match('^(%d+):(%d+)$')
  hi, lo = tonumber(hi), tonumber(lo)
  if key(hi, lo) ~= value then return nil end
  return hi, lo
end

local function valid(document)
  if type(document) ~= 'table' or getmetatable(document) ~= nil then return false end
  for name in pairs(document) do
    if name ~= 'schema' and name ~= 'revision' and name ~= 'serial' and name ~= 'receipts'
      and name ~= 'campaigns' then return false end
  end
  if document.schema ~= 1 or not integer(document.revision, 1, MAX)
    or not integer(document.serial, 1, MAX) or type(document.receipts) ~= 'table'
    or getmetatable(document.receipts) ~= nil then return false end
  local count = 0
  for nonce, proof in pairs(document.receipts) do
    if type(nonce) ~= 'string' or proof ~= true then return false end
    local hi, lo = nonce:match('^(%d+):(%d+)$')
    hi, lo = tonumber(hi), tonumber(lo)
    if key(hi, lo) ~= nonce or lo > document.serial then return false end
    count = count + 1
    if count > MAX_RECEIPTS then return false end
  end
  -- Older schema-1 documents have no native campaign bindings. They remain
  -- readable and acquire this optional map only on a verified later commit.
  if document.campaigns ~= nil then
    if type(document.campaigns) ~= 'table' or getmetatable(document.campaigns) ~= nil then return false end
    local seen, campaigns = {}, 0
    for campaign, nonce in pairs(document.campaigns) do
      local hi, lo = nonceParts(nonce)
      if not campaignKey(campaign) or not hi or lo > document.serial or seen[nonce] then return false end
      seen[nonce] = true
      campaigns = campaigns + 1
      if campaigns > MAX_RECEIPTS then return false end
    end
  end
  return true
end

local function contains(newer, older)
  if newer.serial < older.serial then return false end
  for nonce in pairs(older.receipts) do
    if newer.receipts[nonce] ~= true then return false end
  end
  for campaign, nonce in pairs(older.campaigns or {}) do
    if not newer.campaigns or newer.campaigns[campaign] ~= nonce then return false end
  end
  return true
end

local function same(left, right)
  return left.revision == right.revision and left.serial == right.serial
    and contains(left, right) and contains(right, left)
end

function M.new(options)
  assert(type(options) == 'table', 'ending receipt options required')
  for _, name in ipairs({ 'read', 'write', 'encode', 'decode' }) do
    assert(type(options[name]) == 'function', 'ending receipts require ' .. name)
  end
  local clock = options.clock or os.time
  assert(type(clock) == 'function', 'ending receipts require a clock')
  local self = {}

  local function decode(raw)
    if type(raw) ~= 'string' or #raw == 0 or #raw > MAX_RAW then return nil end
    local ok, document = pcall(options.decode, raw)
    if not ok or not valid(document) then return nil end
    return document
  end

  local function load()
    local slots, present, damaged = {}, false, false
    for index, name in ipairs(FILES) do
      local ok, raw = pcall(options.read, name)
      -- nil means missing, never a swallowed I/O error. An unreadable slot
      -- could contain a newer serial, so an exception blocks this operation.
      if not ok then return nil end
      if raw ~= nil then present = true end
      slots[index] = decode(raw)
      if raw ~= nil and slots[index] == nil then damaged = true end
    end
    local left, right = slots[1], slots[2]
    if left and right then
      if left.revision == right.revision then
        if not same(left, right) then return nil end
        return left, 1
      end
      local newer, older, index = left, right, 1
      if right.revision > left.revision then newer, older, index = right, left, 2 end
      -- A valid-looking rollback or missing older proof is ambiguous. Do
      -- not overwrite either copy by guessing which one to trust.
      if not contains(newer, older) then return nil end
      return newer, index
    end
    if left then return left, 1, damaged end
    if right then return right, 2, damaged end
    if present then return nil end
    return { schema = 1, revision = 0, serial = 0, receipts = {} }, nil
  end

  local function copy(document)
    local nextDocument = { schema = 1, revision = document.revision + 1,
      serial = document.serial, receipts = {}, campaigns = {} }
    for nonce in pairs(document.receipts) do nextDocument.receipts[nonce] = true end
    for campaign, nonce in pairs(document.campaigns or {}) do nextDocument.campaigns[campaign] = nonce end
    return nextDocument
  end

  local function commit(document, active)
    if not valid(document) then return false end
    local ok, raw = pcall(options.encode, document)
    if not ok or not same(decode(raw) or {}, document) then return false end
    local target = active == 1 and FILES[2] or FILES[1]
    local wrote, result = pcall(options.write, target, raw)
    if not wrote or result ~= true then return false end
    local read, actual = pcall(options.read, target)
    if not read or actual ~= raw then return false end
    local verified = decode(actual)
    return verified ~= nil and same(verified, document)
  end

  function self:allocate()
    local document, active, damaged = load()
    -- The surviving copy can prove an old receipt, but a damaged sibling
    -- might have issued the next serial already. Never reuse that identity
    -- or erase this uncertainty by repairing the sibling automatically.
    if not document or damaged or document.serial >= MAX or document.revision >= MAX then return nil end
    local ok, now = pcall(clock)
    if not ok or not integer(now, 1, 9007199254740991) then return nil end
    local hi, lo = now % MOD, document.serial + 1
    if not key(hi, lo) then return nil end
    local nextDocument = copy(document)
    nextDocument.serial = lo
    if not commit(nextDocument, active) then return nil end
    return hi, lo
  end

  -- Called only after the adapter observes a selected native save load and a
  -- fresh attached world. Identification is not evidence of an earned ending.
  -- Nonzero save-local identities are never replaced or shared by campaigns.
  function self:identify(campaign, hi, lo)
    if not campaignKey(campaign) then return nil end
    local empty = (hi == nil or hi == 0) and (lo == nil or lo == 0)
    local supplied = not empty and key(hi, lo) or nil
    if not empty and not supplied then return nil end
    local document, active, damaged = load()
    if not document then return nil end
    local existing = (document.campaigns or {})[campaign]
    if existing then
      if supplied and existing ~= supplied then return nil end
      return nonceParts(existing)
    end
    if damaged or document.revision >= MAX then return nil end
    local count = 0
    for _, nonce in pairs(document.campaigns or {}) do
      if supplied and nonce == supplied then return nil end
      count = count + 1
    end
    if count >= MAX_RECEIPTS then return nil end
    local nextDocument = copy(document)
    if supplied then
      if lo > document.serial then return nil end
    else
      if document.serial >= MAX then return nil end
      local ok, now = pcall(clock)
      if not ok or not integer(now, 1, 9007199254740991) then return nil end
      hi, lo = now % MOD, document.serial + 1
      supplied = key(hi, lo)
      if not supplied then return nil end
      nextDocument.serial = lo
    end
    nextDocument.campaigns[campaign] = supplied
    if not commit(nextDocument, active) then return nil end
    return hi, lo
  end

  function self:record(hi, lo, evidence)
    local nonce = key(hi, lo)
    if not nonce or type(evidence) ~= 'table' or evidence.towerDone ~= true
      or evidence.lover ~= true or evidence.finalBoards ~= true then return false end
    local document, active, damaged = load()
    if not document or lo > document.serial then return false end
    if document.receipts[nonce] == true then return true end
    if damaged or document.revision >= MAX then return false end
    local count = 0
    for _ in pairs(document.receipts) do count = count + 1 end
    if count >= MAX_RECEIPTS then return false end
    local nextDocument = copy(document)
    nextDocument.receipts[nonce] = true
    return commit(nextDocument, active)
  end

  function self:has(hi, lo)
    local nonce = key(hi, lo)
    if not nonce then return false end
    local document = load()
    return document ~= nil and document.receipts[nonce] == true
  end

  return self
end

return M
