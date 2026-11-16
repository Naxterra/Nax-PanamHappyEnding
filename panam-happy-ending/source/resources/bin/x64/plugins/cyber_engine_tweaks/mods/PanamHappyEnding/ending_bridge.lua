-- Records earned Tower proof separately from saves. A matching receipt only
-- offers the native companion-menu choice, never automatic progress on load.
local M = {}

function M.new(env)
  local self = { age=0, notice=nil }
  local store = env.store
  local function identity()
    return env.getFact('phe_timeline_hi'), env.getFact('phe_timeline_lo')
  end
  local function clear()
    local bridge=env.system('PanamHappyEnding.PHEEndingBridge')
    if bridge then bridge:SetVerified(0,0,false) end
    self.notice=nil
  end
  function self:init()
    env.Observe('PlayerPuppet','OnGameAttached',clear)
    env.Observe('CreditsGameController','OnSetUserData',function(_,data)
      if not data or not data.isFinalBoards or env.preGame() then return end
      local hi,lo=identity()
      local ok=store:record(hi,lo,{
        towerDone=env.getFact('q307_done')>0,
        lover=env.getFact('sq027_panam_lover')>0,
        finalBoards=true
      })
      if ok then env.log('[PHE][ending] Tower completion recorded for the saved PHE timeline; no original facts changed.') end
    end)
  end
  function self:tick(delta)
    self.age=self.age+(tonumber(delta) or 0)
    if self.age<1 then return end
    self.age=0
    if env.preGame() then clear();return end
    local bridge=env.system('PanamHappyEnding.PHEEndingBridge')
    if not bridge then return end
    local hi,lo=identity()
    if hi==0 and lo==0 and bridge:CanIdentifyTimeline() then
      hi,lo=store:allocate()
      if not hi then bridge:SetVerified(0,0,false);return end
      -- Allocation is durably committed before either save-local fact is set.
      env.setFact('phe_timeline_hi',hi)
      env.setFact('phe_timeline_lo',lo)
    end
    local verified=store:has(hi,lo)
    bridge:SetVerified(hi or 0,lo or 0,verified)
    if verified and bridge:CanContinue() then
      local key=tostring(hi)..':'..tostring(lo)
      if self.notice~=key then
        self.notice=key
        env.log('[PHE][ending] Earned Tower follow-up available. Choose it in Panam\'s controls to continue from this checkpoint.')
      end
    end
  end
  return self
end

return M
