local MarketProtocol = {}

-- Client -> server requests
-- Server mapping (15.24): 0xF4 leave, 0xF5 browse, 0xF6 create, 0xF7 cancel, 0xF8 accept.
-- There is no dedicated "open market" request opcode on this server branch.
local OPCODE_MARKET_LEAVE = 0xF4
local OPCODE_MARKET_BROWSE = 0xF5
local OPCODE_MARKET_CREATE = 0xF6
local OPCODE_MARKET_CANCEL = 0xF7
local OPCODE_MARKET_ACCEPT = 0xF8
local OPCODE_MARKET_SEND = 0xDB

-- Server -> client responses (15.24):
-- 0xF6 enter, 0xF7 leave, 0xF8 detail, 0xF9 browse/list.
-- Keeping these separate avoids hijacking 0xF5 (PlayerInventory).
local OPCODE_MARKET_ENTER_IN = 0xF6
local OPCODE_MARKET_LEAVE_IN = 0xF7
local OPCODE_MARKET_DETAIL_IN = 0xF8
local OPCODE_MARKET_BROWSE_IN = 0xF9

local RESP_MESSAGE = 0
local RESP_ENTER = 1
local RESP_LEAVE = 2
local RESP_BROWSE = 3
local RESP_DETAIL = 4

local MARKET_REQUEST_MY_OFFERS = 0xFFFE
local MARKET_REQUEST_MY_HISTORY = 0xFFFF

local registered = false
local enterItems = {}
local lastBrowseTier = 0
local marketProtocolDebug = true

local function marketProtocolLog(message)
  if not marketProtocolDebug then
    return
  end

  consoleln('[market-protocol] ' .. tostring(message))
end

local MARKETREQUEST_OWN_HISTORY = 1
local MARKETREQUEST_OWN_OFFERS = 2
local MARKETREQUEST_ITEM_BROWSE = 3

local function itemHasTier(itemId)
  local thingType = g_things.getThingType(itemId)
  return thingType and thingType:getClassification() > 0
end

local function getProtocolGame()
  return g_game.getProtocolGame()
end

local function sendMessage(msg)
  local protocolGame = getProtocolGame()
  if protocolGame then
    protocolGame:send(msg)
  end
end

local function readBrowseOffer(msg)
  return {
    timestamp = msg:getU32(),
    counter = msg:getU16(),
    amount = msg:getU16(),
    price = msg:getU64(),
    holder = msg:getString()
  }
end

local function readBrowseOfferList(msg)
  local offers = {}
  local count = msg:getU32()
  for i = 1, count do
    offers[#offers + 1] = readBrowseOffer(msg)
  end
  return offers
end

local function readOwnOffer(msg, withState)
  local itemId = msg:getU16()
  local itemTier = 0
  if itemHasTier(itemId) then
    itemTier = msg:getU8()
  end

  local offer = {
    itemId = itemId,
    itemTier = itemTier,
    amount = msg:getU16(),
    price = msg:getU64(),
    holder = ''
  }

  if withState then
    offer.state = msg:getU8()
  end

  return offer
end

local function readOwnOfferList(msg, withState)
  local offers = {}
  local count = msg:getU32()
  for i = 1, count do
    local timestamp = msg:getU32()
    local counter = msg:getU16()
    local offer = readOwnOffer(msg, withState)
    offer.timestamp = timestamp
    offer.counter = counter
    offers[#offers + 1] = offer
  end
  return offers
end

local function filterOffersByTier(offers, tier)
  local filtered = {}
  tier = tier or 0
  for _, offer in ipairs(offers) do
    if (offer.itemTier or 0) == tier then
      filtered[#filtered + 1] = offer
    end
  end
  return filtered
end

local function readStatistics(msg)
  local statistics = {}
  if msg:getU8() ~= 0 then
    statistics[#statistics + 1] = {
      numTransactions = msg:getU32(),
      totalPrice = msg:getU64(),
      highestPrice = msg:getU64(),
      lowestPrice = msg:getU64()
    }
  end
  return statistics
end

local function parseMarketEnter(msg)
  local offerCount = msg:getU8()
  local itemCount = msg:getU16()
  marketProtocolLog('recv enter offerCount=' .. tostring(offerCount) .. ' itemCount=' .. tostring(itemCount))
  enterItems = {}

  for i = 1, itemCount do
    local itemId = msg:getU16()
    local tier = 0
    if itemHasTier(itemId) then
      tier = msg:getU8()
    end
    local amount = msg:getU16()
    enterItems[#enterItems + 1] = { itemId, tier, amount }
  end

  signalcall(g_game.onMarketEnter, offerCount, enterItems)
end

local function parseMarketBrowse(msg)
  local requestType = msg:getU8()
  marketProtocolLog('recv browse requestType=' .. tostring(requestType))

  if requestType == MARKETREQUEST_ITEM_BROWSE then
    local browseId = msg:getU16()
    local browseTier = 0
    if itemHasTier(browseId) then
      browseTier = msg:getU8()
    end

    local buyOffers = readBrowseOfferList(msg)
    local sellOffers = readBrowseOfferList(msg)
    marketProtocolLog('recv browse/item itemId=' .. tostring(browseId) .. ' tier=' .. tostring(browseTier) .. ' buy=' .. tostring(#buyOffers) .. ' sell=' .. tostring(#sellOffers))

    signalcall(g_game.onMarketBrowse, browseId, browseTier, buyOffers, sellOffers)
    return
  end

  if requestType == MARKETREQUEST_OWN_OFFERS then
    local buyOffers = readOwnOfferList(msg, false)
    local sellOffers = readOwnOfferList(msg, false)
    marketProtocolLog('recv browse/ownOffers buy=' .. tostring(#buyOffers) .. ' sell=' .. tostring(#sellOffers))
    signalcall(g_game.onParseMyOffers, buyOffers, sellOffers)
    return
  end

  if requestType == MARKETREQUEST_OWN_HISTORY then
    local buyOffers = readOwnOfferList(msg, true)
    local sellOffers = readOwnOfferList(msg, true)
    marketProtocolLog('recv browse/ownHistory buy=' .. tostring(#buyOffers) .. ' sell=' .. tostring(#sellOffers))
    signalcall(g_game.onParseMarketHistory, buyOffers, sellOffers)
  end
end

local function parseMarketDetail(msg)
  local itemId = msg:getU16()
  local itemTier = 0
  if itemHasTier(itemId) then
    itemTier = msg:getU8()
  end

  -- Server sends a fixed list of strings/U16-empty placeholders.
  local details = {}
  for i = 0, 25 do
    details[i] = msg:getString()
  end

  local purchase = readStatistics(msg)
  local sale = readStatistics(msg)
  marketProtocolLog('recv detail itemId=' .. tostring(itemId) .. ' tier=' .. tostring(itemTier))
  signalcall(g_game.onMarketDetail, itemId, itemTier, details, purchase, sale)
end

local function parseMarketMessage(protocolGame, msg)
  local response = msg:getU8()
  marketProtocolLog('recv multiplex response=' .. tostring(response))
  if response == RESP_MESSAGE then
    local message = msg:getString()
    marketProtocolLog('recv message text=' .. tostring(message))
    if modules.game_textmessage and modules.game_textmessage.displayFailureMessage then
      modules.game_textmessage.displayFailureMessage(message)
    else
      displayInfoBox(tr("Market"), message)
    end
  elseif response == RESP_ENTER then
    parseMarketEnter(msg)
  elseif response == RESP_LEAVE then
    signalcall(g_game.onMarketLeave)
  elseif response == RESP_BROWSE then
    parseMarketBrowse(msg)
  elseif response == RESP_DETAIL then
    parseMarketDetail(msg)
  end
  return true
end

local function parseMarketEnterOpcode(protocolGame, msg)
  marketProtocolLog('recv opcode enter')
  parseMarketEnter(msg)
  return true
end

local function parseMarketLeaveOpcode(protocolGame, msg)
  marketProtocolLog('recv opcode leave')
  signalcall(g_game.onMarketLeave)
  return true
end

local function parseMarketDetailOpcode(protocolGame, msg)
  marketProtocolLog('recv opcode detail')
  parseMarketDetail(msg)
  return true
end

local function parseMarketBrowseOpcode(protocolGame, msg)
  marketProtocolLog('recv opcode browse')
  parseMarketBrowse(msg)
  return true
end

function MarketProtocol.register()
  if registered then
    return
  end

  ProtocolGame.unregisterOpcode(OPCODE_MARKET_SEND)
  ProtocolGame.unregisterOpcode(OPCODE_MARKET_ENTER_IN)
  ProtocolGame.unregisterOpcode(OPCODE_MARKET_LEAVE_IN)
  ProtocolGame.unregisterOpcode(OPCODE_MARKET_DETAIL_IN)
  ProtocolGame.unregisterOpcode(OPCODE_MARKET_BROWSE_IN)

  ProtocolGame.registerOpcode(OPCODE_MARKET_SEND, parseMarketMessage)
  ProtocolGame.registerOpcode(OPCODE_MARKET_ENTER_IN, parseMarketEnterOpcode)
  ProtocolGame.registerOpcode(OPCODE_MARKET_LEAVE_IN, parseMarketLeaveOpcode)
  ProtocolGame.registerOpcode(OPCODE_MARKET_DETAIL_IN, parseMarketDetailOpcode)
  ProtocolGame.registerOpcode(OPCODE_MARKET_BROWSE_IN, parseMarketBrowseOpcode)

  marketProtocolLog('register handlers')
  registered = true
end

function MarketProtocol.unregister()
  if not registered then
    return
  end

  ProtocolGame.unregisterOpcode(OPCODE_MARKET_SEND)
  ProtocolGame.unregisterOpcode(OPCODE_MARKET_ENTER_IN)
  ProtocolGame.unregisterOpcode(OPCODE_MARKET_LEAVE_IN)
  ProtocolGame.unregisterOpcode(OPCODE_MARKET_DETAIL_IN)
  ProtocolGame.unregisterOpcode(OPCODE_MARKET_BROWSE_IN)

  marketProtocolLog('unregister handlers')
  registered = false
  enterItems = {}
end

function MarketProtocol.open()
  -- Trigger market enter by issuing an item browse for itemId=0.
  -- The server sends MarketEnter before validating the item id.
  marketProtocolLog('send synthetic open via browse itemId=0')
  local msg = OutputMessage.create()
  msg:addU8(OPCODE_MARKET_BROWSE)
  msg:addU8(MARKETREQUEST_ITEM_BROWSE)
  msg:addU16(0)
  sendMessage(msg)
end

function MarketProtocol.leave()
  marketProtocolLog('send leave opcode=' .. tostring(OPCODE_MARKET_LEAVE))
  local msg = OutputMessage.create()
  msg:addU8(OPCODE_MARKET_LEAVE)
  sendMessage(msg)
end

function MarketProtocol.browse(browseId, tier)
  lastBrowseTier = tier or 0
  marketProtocolLog('send browse browseId=' .. tostring(browseId) .. ' tier=' .. tostring(lastBrowseTier))
  local msg = OutputMessage.create()
  msg:addU8(OPCODE_MARKET_BROWSE)

  if browseId == MARKET_REQUEST_MY_HISTORY then
    msg:addU8(MARKETREQUEST_OWN_HISTORY)
  elseif browseId == MARKET_REQUEST_MY_OFFERS then
    msg:addU8(MARKETREQUEST_OWN_OFFERS)
  else
    msg:addU8(MARKETREQUEST_ITEM_BROWSE)
    msg:addU16(browseId)
    if itemHasTier(browseId) then
      msg:addU8(lastBrowseTier)
    end
  end

  sendMessage(msg)
end

function MarketProtocol.action(action, itemId, tier)
  marketProtocolLog('send action=' .. tostring(action) .. ' itemId=' .. tostring(itemId) .. ' tier=' .. tostring(tier or 0))
  if action == 1 then
    MarketProtocol.browse(MARKET_REQUEST_MY_HISTORY, 0)
  elseif action == 2 then
    MarketProtocol.browse(MARKET_REQUEST_MY_OFFERS, 0)
  elseif action == 3 and itemId then
    MarketProtocol.browse(itemId, tier or 0)
  end
end

function MarketProtocol.createOffer(actionType, itemId, tier, amount, price, anonymous)
  marketProtocolLog('send createOffer type=' .. tostring(actionType) .. ' itemId=' .. tostring(itemId) .. ' tier=' .. tostring(tier or 0) .. ' amount=' .. tostring(amount) .. ' price=' .. tostring(price) .. ' anonymous=' .. tostring(anonymous and 1 or 0))
  local msg = OutputMessage.create()
  msg:addU8(OPCODE_MARKET_CREATE)
  msg:addU8(actionType)
  msg:addU16(itemId)
  if itemHasTier(itemId) then
    msg:addU8(tier or 0)
  end
  msg:addU16(amount)
  msg:addU64(price)
  msg:addU8(anonymous and 1 or 0)
  sendMessage(msg)
end

function MarketProtocol.cancelOffer(timestamp, counter)
  marketProtocolLog('send cancelOffer timestamp=' .. tostring(timestamp) .. ' counter=' .. tostring(counter))
  local msg = OutputMessage.create()
  msg:addU8(OPCODE_MARKET_CANCEL)
  msg:addU32(timestamp)
  msg:addU16(counter)
  sendMessage(msg)
end

function MarketProtocol.acceptOffer(timestamp, counter, amount)
  marketProtocolLog('send acceptOffer timestamp=' .. tostring(timestamp) .. ' counter=' .. tostring(counter) .. ' amount=' .. tostring(amount))
  local msg = OutputMessage.create()
  msg:addU8(OPCODE_MARKET_ACCEPT)
  msg:addU32(timestamp)
  msg:addU16(counter)
  msg:addU16(amount)
  sendMessage(msg)
end

function initMarketProtocol()
  connect(g_game, {
    onGameStart = MarketProtocol.register,
    onGameEnd = MarketProtocol.unregister
  })

  g_game.openMarket = MarketProtocol.open
  g_game.sendMarketLeave = MarketProtocol.leave
  g_game.sendMarketAction = MarketProtocol.action
  g_game.sendMarketCreateOffer = MarketProtocol.createOffer
  g_game.sendMarketCancelOffer = MarketProtocol.cancelOffer
  g_game.sendMarketAcceptOffer = MarketProtocol.acceptOffer

  if g_game.isOnline() then
    MarketProtocol.register()
  end
end

function terminateMarketProtocol()
  disconnect(g_game, {
    onGameStart = MarketProtocol.register,
    onGameEnd = MarketProtocol.unregister
  })
  MarketProtocol.unregister()
end
