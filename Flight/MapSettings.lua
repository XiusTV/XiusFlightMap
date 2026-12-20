--[[
    Xius Maps — Settings entry
    The gear and slash settings open the Maps page in Xius Core.
]]

local _, ns = ...

local MapSettings = {}
ns.MapSettings = MapSettings

function MapSettings.Toggle()
    local standalone = _G.XiusMapsFlightOptions
    if standalone then
        standalone:Hide()
    end
    if ns.Options and ns.Options.Open then
        ns.Options.Open()
    end
end
