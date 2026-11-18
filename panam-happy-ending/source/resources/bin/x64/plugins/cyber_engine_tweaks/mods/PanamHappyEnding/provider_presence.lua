-- A Lua export can be unavailable while a provider's native assets are still
-- mounted. Use both loader signals before handing off a supported feature.
local M = {}

function M.new(api)
  local mounted = {}
  local dateSeen, giftsSeen = false, false
  local function archiveAbsent(name)
    if mounted[name] == nil and type(api.ModArchiveExists) == "function" then
      local ok, present = pcall(api.ModArchiveExists, name)
      -- The native archive list belongs to this game process. An unavailable
      -- result can be retried, but cannot establish absence.
      if ok and type(present) == "boolean" then mounted[name] = present end
    end
    return mounted[name] == false
  end

  return {
    date = function()
      local mod = api.GetMod("Dedrapanamgoondate")
      if mod ~= nil then dateSeen = true; return mod, false end
      local absent = not dateSeen
        and archiveAbsent("Dedrapanamdatebeach.archive")
        and archiveAbsent("Dedrapanamdates.archive")
      return nil, absent
    end,
    giftsBlockTakeover = function()
      if api.GetMod("panam_gift_mod") ~= nil then giftsSeen = true end
      return giftsSeen or not archiveAbsent("dedrapanamgiftra.archive")
    end
  }
end

return M
