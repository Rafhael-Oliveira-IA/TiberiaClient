if not MapFinder then
    MapFinder = {
        widget = nil
    }
    MapFinder.__index = MapFinder
end

local self = MapFinder

local function isValidPosition(pos)
    return type(pos) == 'table'
        and tonumber(pos.x) and tonumber(pos.y) and tonumber(pos.z)
        and (tonumber(pos.x) ~= 0 or tonumber(pos.y) ~= 0 or tonumber(pos.z) ~= 0)
end

local function isNonEmptyTable(t)
    return type(t) == 'table' and next(t) ~= nil
end

function MapFinder.init()
    self.widget = HuntFinder.widget:recursiveGetChildById('minimap')
    if not self.widget then
        return
    end

    local player = g_game.getLocalPlayer()
    if not player then
        return
    end

    local playerPos = player:getPosition()
    if not isValidPosition(playerPos) then
        return
    end

    RealMap.setRegion(self.widget)
    RealMap.setCameraPosition(self.widget, playerPos)
    RealMap.setCrossPosition(self.widget, playerPos)
    RealMap.setZoom(self.widget, 2)

---@diagnostic disable-next-line: inject-field
    self.widget.view = "minimap"
    self.widget:setCurrentView(self.widget.view)
    self.widget:setBackgroundColor("#274DA6")
    self.widget:setDrawWaypoints(true)

    self.widget.onFloorChange = function(widget, newPos, oldPos)
        self:onFloorChange(widget, newPos, oldPos)
    end

    self.widget:clearWaypoints()
    self.widget:clearRoutePath()
    self.widget:resetCustomMouseEvent()
    self.widget:setDrawRegions(false)
end

function MapFinder:clear()
    if not self.widget then
        return
    end

    self.widget:destroyChildren()
    self.widget = nil
end

function MapFinder:onFloorChange(widget, newPos, oldPos)
    if newPos.z > 7 then
        self.widget.view = "minimap"
        self.widget:setBackgroundColor("#000000ff")
    else
        self.widget.view = "minimap"
        self.widget:setBackgroundColor("#274DA6")
    end
    self.widget:setCurrentView(self.widget.view)
end

function MapFinder:setHuntPosition(position)
    if not self.widget or not isValidPosition(position) then
        return
    end
    RealMap.setCameraPosition(self.widget, position)
    RealMap.setCrossPosition(self.widget, position)

    MapFinder:onFloorChange(self.widget, position, {x = 0, y = 0, z = 0})
end

function MapFinder:setPath(coordinates)
    if not self.widget then
        return
    end

    self.widget:clearWaypoints()

    if not isNonEmptyTable(coordinates) then
        return
    end

    for floor, coordinate in pairs(coordinates) do
        if tonumber(floor) then
            self.widget:makeWaypoints(coordinate, tonumber(floor))
        end
    end
end


function MapFinder:setRoutePath(routePath)
    if not self.widget then
        return
    end

    self.widget:clearRoutePath()

    if not isNonEmptyTable(routePath) then
        return
    end

    for floor, coordinate in pairs(routePath) do
        if tonumber(floor) then
            self.widget:makeRouth(coordinate, tonumber(floor))
        end
    end
end
