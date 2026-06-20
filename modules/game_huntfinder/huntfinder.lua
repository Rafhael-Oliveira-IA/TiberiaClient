HuntFinder = {
  widget = nil,
  searchInputBox = nil,
  teamSizeBox = nil,
  filterBox = nil,
  listPanel = nil,
  huntInfoPanel = nil,
  vocationFilter = nil,

  vocation = "Knight",
  teamSize = "Solo",
  level = 1,
  sortType = 1,
}

local huntFinderButton = nil
local retryCreateButtonEvent = nil
local buttonCreateAttempts = 0
local buttonSource = nil

local function ensureToggleButton()
  local hasMainPanel = modules.game_mainpanel and modules.game_mainpanel.addToggleButton

  if huntFinderButton then
    if buttonSource == 'topmenu' and hasMainPanel then
      g_logger.info('[huntfinder] mainpanel became available, migrating button from topmenu')
      huntFinderButton:destroy()
      huntFinderButton = nil
      buttonSource = nil
    else
      g_logger.info('[huntfinder] ensureToggleButton: button already exists')
      return
    end
  end

  buttonCreateAttempts = buttonCreateAttempts + 1
  g_logger.info(string.format('[huntfinder] ensureToggleButton attempt=%d mainpanel=%s topmenu=%s',
    buttonCreateAttempts,
    tostring(hasMainPanel ~= nil),
    tostring(modules.client_topmenu and modules.client_topmenu.addRightGameToggleButton ~= nil)))

  -- Keep Hunt Finder grouped with Task Board on the main panel.
  if modules.game_mainpanel and modules.game_mainpanel.addToggleButton then
    g_logger.info('[huntfinder] creating button via game_mainpanel.addToggleButton order=1007')
    huntFinderButton = modules.game_mainpanel.addToggleButton('huntFinderButton', tr('Hunt Finder'),
      '/images/topbuttons/huntfinder-mini', toggle, false, 1007)

    -- Some layouts clamp/ignore orders above known slots.
    if not huntFinderButton then
      g_logger.warning('[huntfinder] order 1007 returned nil, retrying with order=1006')
      huntFinderButton = modules.game_mainpanel.addToggleButton('huntFinderButton', tr('Hunt Finder'),
        '/images/topbuttons/huntfinder-mini', toggle, false, 1006)
    end

    if huntFinderButton then
      buttonSource = 'mainpanel'
    end
  elseif modules.client_topmenu and modules.client_topmenu.addRightGameToggleButton then
    -- Fallback for layouts/clients without game_mainpanel.
    g_logger.warning('[huntfinder] game_mainpanel unavailable, fallback to client_topmenu')
    huntFinderButton = modules.client_topmenu.addRightGameToggleButton(
      'huntFinderButton',
      tr('Hunt Finder'),
      '/images/topbuttons/huntfinder-mini',
      toggle
    )

    if huntFinderButton then
      buttonSource = 'topmenu'
    end
  end

  if huntFinderButton then
    g_logger.info('[huntfinder] button created successfully')
    huntFinderButton:setOn(false)
    if retryCreateButtonEvent then
      removeEvent(retryCreateButtonEvent)
      retryCreateButtonEvent = nil
    end
  elseif not retryCreateButtonEvent then
    g_logger.warning('[huntfinder] button creation returned nil, scheduling retry in 500ms')
    -- Retry once main UI modules finish loading.
    retryCreateButtonEvent = scheduleEvent(function()
      retryCreateButtonEvent = nil
      ensureToggleButton()
    end, 500)
  else
    g_logger.warning('[huntfinder] retry already scheduled, waiting')
  end
end

function HuntFinder.init()
  g_logger.info('[huntfinder] init()')
  HuntFinder.widget = g_ui.displayUI('styles/huntfinder')
  HuntFinder.widget:hide()

  ensureToggleButton()

  HuntFinder.searchInputBox = HuntFinder.widget:recursiveGetChildById('searchInputBox')
  HuntFinder.teamSizeBox = HuntFinder.widget:recursiveGetChildById('teamSizeBox')
  HuntFinder.filterBox = HuntFinder.widget:recursiveGetChildById('filterBox')

  HuntFinder.listPanel = HuntFinder.widget:recursiveGetChildById('listPanel')
  HuntFinder.huntInfoPanel = HuntFinder.widget:recursiveGetChildById('huntInfoPanel')
  HuntFinder.backButton = HuntFinder.widget:recursiveGetChildById('backButton')
  HuntFinder.vocationFilter = HuntFinder.widget:recursiveGetChildById('vocationBox')
  HuntFinder.searchText = HuntFinder.widget:recursiveGetChildById('searchText')
  HuntFinder.searchIcon = HuntFinder.widget:recursiveGetChildById('searchIcon')

  if HuntFinder.searchText then
    HuntFinder.searchText.onTextChange = function(widget, text)
      HuntFinder.searchQuery = text:len() > 0 and text:lower() or nil
      if HuntFinder.searchIcon then
        HuntFinder.searchIcon:setEnabled(text:len() > 0)
      end
      HuntFinder:showListPanel()
      ListPanel:displayHunts()
    end
  end

  HuntConfig:loadJson()
  connect(g_game, {
    onGameStart = onGameStart,
    onGameEnd = offline,
    onMonsterInfo = onMonsterInfo,
  })
end

function HuntFinder.terminate()
  g_logger.info('[huntfinder] terminate()')
  disconnect(g_game, {
    onGameStart = onGameStart,
    onGameEnd = offline,
    onMonsterInfo = onMonsterInfo,
  })

  ListPanel:clear()
  MapFinder:clear()
  HuntInfo:clear()
  if HuntFinder.widget then
    HuntFinder.widget:destroy()
    HuntFinder.widget = nil
  end

  if huntFinderButton then
    huntFinderButton:destroy()
    huntFinderButton = nil
    buttonSource = nil
  end

  if retryCreateButtonEvent then
    removeEvent(retryCreateButtonEvent)
    retryCreateButtonEvent = nil
  end

  HuntFinder.searchInputBox = nil
  HuntFinder.teamSizeBox = nil
  HuntFinder.filterBox = nil
  HuntFinder.listPanel = nil
  HuntFinder.huntInfoPanel = nil
  HuntFinder.vocationFilter = nil
end

function HuntFinder:setVocation(vocation)
  HuntFinder.vocation = vocation
  HuntFinder:showListPanel()
  ListPanel:displayHunts()
end

function HuntFinder:setTeamSize(teamSize)
  if teamSize ~= "Solo" and teamSize ~= "Duo" and teamSize ~= "Party x4" then
    teamSize = "Solo"
  end
  HuntFinder.teamSize = teamSize

  if HuntFinder.teamSizeBox then
    HuntFinder.teamSizeBox:setCurrentOption(teamSize)
  end

  HuntFinder:showListPanel()
  ListPanel:displayHunts()
end

function HuntFinder:setSortType(sortType)
  HuntFinder.sortType = sortType
  HuntFinder:showListPanel()
  ListPanel:displayHunts()
end

function HuntFinder:onLevelEdit(newLevel)
  local level = tonumber(newLevel)
  if not level then
    return
  end
  HuntFinder.level = level
  HuntFinder:showListPanel()
  ListPanel:displayHunts()
end

function HuntFinder:showListPanel()
  if not HuntFinder.widget then
    return
  end
  if HuntFinder.listPanel:isVisible() then
    return
  end
  HuntFinder.listPanel:setVisible(true)
  HuntFinder.huntInfoPanel:setVisible(false)
  HuntFinder.backButton:setVisible(false)
  HuntFinder.widget:setWidth(747)
end

function HuntFinder:showHuntInfo(hunt)
  if not HuntFinder.widget then
    return
  end
  if HuntFinder.huntInfoPanel:isVisible() then
    return
  end
  HuntFinder.listPanel:setVisible(false)
  HuntFinder.huntInfoPanel:setVisible(true)
  HuntFinder.backButton:setVisible(true)
  HuntFinder.widget:setWidth(920)
  HuntInfo:displayHunt(hunt)
end

function onGameStart()
  g_logger.info('[huntfinder] onGameStart()')
  ensureToggleButton()
  ListPanel.init()
  HuntInfo.init()
  MapFinder.init()
end

function offline()
  hide()
end

function toggle()
  if not HuntFinder.widget then
    return
  end

  if HuntFinder.widget:isVisible() then
    hide()
  else
    show()
  end
end

function show()
  g_logger.info('[huntfinder] show()')
  HuntFinder.widget:show(true)
  HuntFinder.widget:raise()
  HuntFinder.widget:focus()
  HuntFinder:showListPanel()
  ListPanel:displayHunts()
  g_client.setInputLockWidget(HuntFinder.widget)

  HuntFinder.searchText:setText("")
  HuntFinder.searchQuery = nil
  if HuntFinder.searchIcon then
    HuntFinder.searchIcon:setEnabled(false)
  end

  local player = g_game.getLocalPlayer()
  if huntFinderButton then
    huntFinderButton:setOn(true)
  end

  if not player then
    return
  end

  HuntFinder.searchInputBox:setValue(HuntConfig:getPlayerFloorLevel(player:getLevel()))
  HuntFinder.vocationFilter:setCurrentOption(translateVocationName(player:getVocation()))

end

function hide()
  g_logger.info('[huntfinder] hide()')
  HuntFinder.widget:hide()
  g_client.setInputLockWidget(nil)

  if huntFinderButton then
    huntFinderButton:setOn(false)
  end
end

function onMonsterInfo(monsters)
  local count = 0
  if type(monsters) == 'table' then
    for _ in pairs(monsters) do
      count = count + 1
    end
  end
  g_logger.info(string.format('[huntfinder] onMonsterInfo payload=%s entries=%d', tostring(type(monsters) == 'table'), count))
  HuntInfo:setMonsters(monsters)
end