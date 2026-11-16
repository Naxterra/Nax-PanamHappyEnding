-- Records earned Tower proof separately from saves. A matching receipt only
-- offers the native companion-menu choice, never automatic progress on load.
local M = {}

function M.new(env)
  local self = { age=0, notice=nil }
  local store = env.store
  local selected, selecting, nativeCampaign, identified
  local function validCampaign(value)
    return type(value)=='string' and #value==16 and value:match('^[0-9a-f]+$')
      and value~='0000000000000000'
  end
  local function identity()
    return env.getFact('phe_timeline_hi'), env.getFact('phe_timeline_lo')
  end
  local function clear()
    local bridge=env.system('PanamHappyEnding.PHEEndingBridge')
    if bridge then bridge:SetVerified(0,0,false) end
    self.notice=nil
  end
  local function discardLoad(reason)
    if (selected or nativeCampaign) and type(reason)=='string' then
      env.log('[PHE][ending] native campaign attribution discarded: '..reason)
    end
    selected,selecting,nativeCampaign,identified=nil,false,nil,false
    clear()
  end
  function self:init()
    -- The selected native slot supplies the campaign ID. Observing a list of
    -- saves or guessing the latest save cannot identify the world being loaded.
    -- Migration is deliberately limited to explicit main-menu selections.
    if type(env.ObserveBefore)=='function' and type(env.ObserveAfter)=='function' then
      env.ObserveBefore('LoadGameMenuGameController','LoadGame',function(_,controller)
        discardLoad()
        if not env.preGame() or not controller then return end
        local ok,campaign,index=pcall(function()
          -- CET can project a native getter as its primitive property.
          local campaign=controller.GetPlaythroughID
          if type(campaign)~='string' then campaign=controller:GetPlaythroughID() end
          local index=controller.SaveIndex
          if type(index)~='number' then index=controller:SaveIndex() end
          return campaign,index
        end)
        if not ok or not validCampaign(campaign) or type(index)~='number'
          or index<0 or index~=math.floor(index) then return end
        selected={campaign=campaign,index=index,dispatched=false}
        selecting=true
        env.log('[PHE][ending] native campaign selected from an explicit main-menu save row; awaiting its load dispatch.')
      end)
      -- CET's Observe aliases ObserveBefore. Only explicit ObserveAfter can
      -- close this scope after the selected method actually dispatches a load.
      env.ObserveAfter('LoadGameMenuGameController','LoadGame',function() selecting=false end)
      for _,method in ipairs({'OnTransitionFinished','OnTransitionFinishedPreGame'}) do
        env.ObserveBefore('LoadGameMenuGameController',method,function()
          selecting=selected~=nil and not selected.dispatched and env.preGame()
        end)
        env.ObserveAfter('LoadGameMenuGameController',method,function() selecting=false end)
      end
      local function dispatch(_,index)
        if not selecting or not selected or selected.index~=index or not env.preGame() then
          discardLoad('save dispatch did not match the active main-menu selection.');return
        end
        if not selected.dispatched then
          env.log('[PHE][ending] selected save reached native load dispatch; awaiting a fresh player attach.')
        end
        selected.dispatched=true
      end
      env.ObserveBefore('gameuiSaveHandlingController','LoadSaveInGame',dispatch)
      env.ObserveBefore('gameuiSaveHandlingController','LoadModdedSave',dispatch)
      env.ObserveBefore('inkISystemRequestsHandler','LoadSavedGame',function(_,index)
        if not selecting or not selected or not selected.dispatched or selected.index~=index then
          discardLoad('native save request arrived outside the confirmed selected-slot dispatch.');
        end
      end)
      for _,method in ipairs({'LoadLastCheckpoint','StartNewGame','StartGameDefinition','StartWorld'}) do
        env.ObserveBefore('inkISystemRequestsHandler',method,discardLoad)
      end
      env.Observe('LoadGameMenuGameController','OnLoadSaveInGameCanceled',function()
        discardLoad('the selected load was canceled.')
      end)
    end
    env.Observe('PlayerPuppet','OnGameAttached',function()
      local loaded=selected and selected.dispatched and selected.campaign or nil
      selected,selecting,nativeCampaign,identified=nil,false,loaded,false
      clear()
      if loaded then
        env.log('[PHE][ending] fresh player attached after the selected native load; awaiting world readiness before identity correlation.')
      end
    end)
    env.Observe('PlayerPuppet','OnDetach',function()
      nativeCampaign,identified=nil,false
      -- A dispatched main-menu load may detach its menu puppet first. It has
      -- not identified any gameplay world yet; only the fresh attach can do so.
      if not selected or not selected.dispatched then selected,selecting=nil,false end
      clear()
    end)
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
    if nativeCampaign then
      if bridge.CanIdentifyObservedTimeline==nil or not bridge:CanIdentifyObservedTimeline() then
        bridge:SetVerified(0,0,false);return
      end
      local mappedHi,mappedLo=store:identify(nativeCampaign,hi,lo)
      if not mappedHi then bridge:SetVerified(0,0,false);return end
      if hi==0 and lo==0 then
        -- The native campaign binding and nonce are durably committed first.
        env.setFact('phe_timeline_hi',mappedHi)
        env.setFact('phe_timeline_lo',mappedLo)
        hi,lo=mappedHi,mappedLo
      elseif hi~=mappedHi or lo~=mappedLo then
        bridge:SetVerified(0,0,false);return
      end
      if not identified then
        identified=true
        env.log('[PHE][ending] native campaign correlation confirmed for this attached world; own identity only, no completion awarded.')
      end
    elseif hi==0 and lo==0 and bridge:CanIdentifyTimeline() then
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
