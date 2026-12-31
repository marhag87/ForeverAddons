-- The minimap icon - left click for your set, right click for the shopping list - and /prov.
local _, ns = ...

local ELIXIR_OF_THE_MONGOOSE = 13452 -- only its icon

local button = CreateFrame("Button", "ProvisionsMinimapButton", Minimap)
button:SetSize(31, 31)
button:SetFrameStrata("MEDIUM")
button:SetFrameLevel(8)
button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
button:RegisterForDrag("LeftButton")
button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
-- The usual minimap button, laid out as CraftTimers' is, with everything on its centre.
local background = button:CreateTexture(nil, "BACKGROUND")
background:SetSize(24, 24)
background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
background:SetPoint("CENTER")
local icon = button:CreateTexture(nil, "ARTWORK")
icon:SetSize(18, 18)
icon:SetTexture(ns.Icon(ELIXIR_OF_THE_MONGOOSE))
icon:SetPoint("CENTER")
local border = button:CreateTexture(nil, "OVERLAY")
border:SetSize(50, 50)
border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
border:SetPoint("TOPLEFT")
button:Hide()

local function Place()
	local angle = math.rad(ns.shared.minimap.angle or 170)
	local radius = Minimap:GetWidth() / 2 + 5
	button:ClearAllPoints()
	button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

button:SetScript("OnClick", function(_, mouse)
	GameTooltip:Hide()
	if mouse == "RightButton" then
		ns.ToggleShopping()
	else
		ns.ToggleSet()
	end
end)

button:SetScript("OnEnter", function(self)
	GameTooltip:SetOwner(self, "ANCHOR_LEFT")
	GameTooltip:SetText("Provisions")
	local n = #ns.ToBuy()
	GameTooltip:AddLine(n == 0 and "Nothing left to buy" or n == 1 and "1 item to buy" or n .. " items to buy", 1, 1, 1)
	GameTooltip:AddLine("Left-click: your set", 0.1, 1, 0.1)
	GameTooltip:AddLine("Right-click: shopping list", 0.1, 1, 0.1)
	GameTooltip:Show()
end)

button:SetScript("OnLeave", function()
	GameTooltip:Hide()
end)

button:SetScript("OnDragStart", function(self)
	GameTooltip:Hide()
	self:SetScript("OnUpdate", function()
		local x, y = GetCursorPosition()
		local scale = Minimap:GetEffectiveScale()
		local mx, my = Minimap:GetCenter()
		ns.shared.minimap.angle = math.deg(math.atan2(y / scale - my, x / scale - mx))
		Place()
	end)
end)

button:SetScript("OnDragStop", function(self)
	self:SetScript("OnUpdate", nil)
end)

function ns.OnLoad()
	Place()
	button:SetShown(not ns.shared.minimap.hide)
end

local function Say(text)
	print("|cffffd100Provisions:|r " .. text)
end

local function AddFrom(text, kind)
	local lines, bad = ns.Parse(text)
	for _, l in ipairs(lines) do
		ns.Add(l.items, kind, l.bring)
	end
	if #lines > 0 then
		Say(("added %d %s to your set."):format(#lines, #lines == 1 and "line" or "lines"))
	end
	if #bad > 0 then
		Say("not an item id or link: " .. table.concat(bad, " "))
	end
	if #lines + #bad == 0 then
		Say("give item ids or links, such as /prov add 13452x4 (four to bring), or 12662/20520x5 for either of two.")
	end
end

SLASH_PROVISIONS1 = "/prov"
SLASH_PROVISIONS2 = "/provisions"
SlashCmdList.PROVISIONS = function(msg)
	local command, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
	command = command:lower()
	if command == "" then
		ns.ToggleSet()
	elseif command == "shop" then
		ns.ToggleShopping()
	elseif command == "add" then
		AddFrom(rest)
	elseif command == "carry" then
		AddFrom(rest, "carry")
	elseif command == "remind" then
		if rest == "always" or rest == "raid" then
			ns.shared.remind = rest == "always" and "always" or nil
			ns.Refresh()
		end
		Say("reminders on Upkeep's row show " .. (ns.shared.remind == "always" and "everywhere" or "in raids only")
			.. ". /prov remind raid|always")
	elseif command == "minimap" then
		ns.shared.minimap.hide = not ns.shared.minimap.hide or nil
		button:SetShown(not ns.shared.minimap.hide)
		Say("the minimap icon is " .. (ns.shared.minimap.hide and "hidden" or "shown") .. ".")
	else
		Say("/prov opens your set, /prov shop the shopping list. /prov add <ids or links> adds items"
			.. " (13452x4 to bring four, 12662/20520 for either of two), /prov carry <ids or links> adds ones"
			.. " without a buff to keep up. /prov remind raid|always, /prov minimap.")
	end
end
