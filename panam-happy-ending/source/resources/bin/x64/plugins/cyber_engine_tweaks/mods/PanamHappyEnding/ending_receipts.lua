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

local function valid(document)
  if type(document) ~= 'table' or getmetatable(document) ~= nil then return false end
  for name in pairs(document) do
    if name ~= 'schema' and name ~= 'revision' and name ~= 'serial' and name ~= 'receipts' then return false end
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
  return true
end

local function contains(newer, older)
  if newer.serial < older.serial then return false end
  for nonce in pairs(older.receipts) do
    if newer.receipts[nonce] ~= true then return false end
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
      serial = document.serial, receipts = {} }
    for nonce in pairs(document.receipts) do nextDocument.receipts[nonce] = true end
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
