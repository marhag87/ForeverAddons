-- Provisions' two windows: your set (lines to drag into order, amounts to bring, what's on
-- you) and the shopping list.
local _, ns = ...

local ROW, LABEL, TITLE, PAD = 24, 20, 26, 16
local MIN_HEIGHT = 110 -- in a lower window, the border art's corners don't fit and its sides stick out
local GREEN, YELLOW, RED, GREY = { 0.1, 1, 0.1 }, { 1, 0.82, 0 }, { 1, 0.25, 0.25 }, { 0.6, 0.6, 0.6 }
local LOW_CHOICES = { 2, 5, 10, 15, 20, 30 } -- minutes

local function TimeText(seconds)
	if seconds == math.huge then
		return "On"
	elseif seconds >= 3600 then
		return ("%dh %dm"):format(math.floor(seconds / 3600), math.floor(seconds % 3600 / 60))
	elseif seconds >= 60 then
		return ("%d min"):format(math.floor(seconds / 60))
	end
	return ("%d sec"):format(math.max(0, math.floor(seconds)))
end
ns.TimeText = TimeText

--------------------------------------------------------------------------------
-- Both windows
--------------------------------------------------------------------------------

-- A window that can be dragged, closes with Escape and opens again where it was left.
local function NewWindow(name, title, width, key, x)
	local f = CreateFrame("Frame", name, UIParent, "DefaultPanelFlatTemplate")
	f:Hide()
	f:SetWidth(width)
	f:SetFrameStrata("HIGH") -- above the auction house
	f:SetToplevel(true)
	f:SetClampedToScreen(true)
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f.TitleContainer.TitleText:SetText(title)
	local close = CreateFrame("Button", nil, f, "UIPanelCloseButtonDefaultAnchors")
	close:SetScript("OnClick", function()
		f:Hide()
	end)
	local at = ns.shared[key]
	if type(at) == "table" then
		f:SetPoint(at[1], UIParent, at[2], at[3], at[4])
	else
		f:SetPoint("TOP", UIParent, "TOP", x, -140)
	end
	f:SetScript("OnDragStart", function(self)
		self:StartMoving()
	end)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local point, _, relative, px, py = self:GetPoint(1)
		if point then
			ns.shared[key] = { point, relative, px, py }
		end
		self:SetUserPlaced(false) -- the position is ours to keep, not the layout cache's
	end)
	table.insert(UISpecialFrames, name) -- Escape closes it
	return f
end

-- Fits a window to its rows, smaller if there are more than the screen has room for.
local function Fit(f, height)
	height = math.max(height, MIN_HEIGHT)
	f:SetHeight(height)
	f:SetScale(math.min(1, UIParent:GetHeight() * 0.9 / height))
end

local function Text(parent, font, justify, width, x)
	local t = parent:CreateFontString(nil, "OVERLAY", font)
	t:SetJustifyH(justify)
	t:SetWidth(width)
	t:SetHeight(ROW)
	t:SetWordWrap(false)
	t:SetPoint("LEFT", parent, "LEFT", x, 0)
	return t
end

local function NewRow(f, onEnter)
	local row = CreateFrame("Button", nil, f)
	row:SetHeight(ROW)
	row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(20, 20)
	row.icon:SetPoint("LEFT", row, "LEFT", 0, 0)
	row:SetScript("OnEnter", onEnter)
	row:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)
	return row
end

local function PutRow(row, f, top)
	row:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -top)
	row:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -top)
	row:Show()
end

-- An item link clicked with a modifier goes where Blizzard's would: into chat, or dressed up.
local function Linked(id)
	local _, link = C_Item.GetItemInfo(id)
	return IsModifiedClick() and link and HandleModifiedItemClick(link)
end

-- Searches the open auction house for an item, as typing its name in the search box would.
-- Buying stays in Blizzard's window.
local function Search(id)
	local house = AuctionHouseFrame
	if not (house and house:IsShown() and house.SearchBar) then
		return
	end
	house:GetCategoriesList():SetSelectedCategory(nil) -- or it would search in that category only
	house.SearchBar:SetSearchText(ns.Name(id))
	house.SearchBar:StartSearch()
end

--------------------------------------------------------------------------------
-- Your set
--------------------------------------------------------------------------------

local COLUMNS = { bags = 236, bring = 284, on = 330 }
local set              -- the window, made when it's first opened
local rows = {}
local sections = {}    -- kind -> { top = where its first row starts, n = how many }
local dragged          -- the line being dragged
local removed = {}     -- { line, place }, latest last, to undo while the window is open

-- Where a line dropped this far down the window goes: the kind, and its place among the lines
-- of that kind (as ns.Move takes it), and how far down the marker belongs.
function ns.DropPlace(y)
	local kind = y < sections.carry.top - LABEL / 2 and "buff" or "carry"
	local s = sections[kind]
	local place = math.max(0, math.min(s.n, math.floor((y - s.top) / ROW + 0.5)))
	return kind, place + 1, s.top + place * ROW
end

local function CursorDepth()
	local _, y = GetCursorPosition()
	return set:GetTop() - y / set:GetEffectiveScale()
end

-- The item on the cursor, taken off it.
local function TakeCursorItem()
	local kind, id = GetCursorInfo()
	if kind == "item" and id then
		ClearCursor()
		return id
	end
end

-- The item a line shows: the first one carried, or else the first.
local function ShownItem(line)
	for _, id in ipairs(line.items) do
		if ns.Bags(id) > 0 then
			return id
		end
	end
	return line.items[1]
end

-- The item's own tooltip, with nothing added (the user's choice), as on the shopping list.
local function RowTooltip(self)
	if dragged then
		return
	end
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:SetItemByID(ShownItem(self.line))
	GameTooltip:Show()
end

local function TakeOff(line)
	removed[#removed + 1] = { line = line, place = ns.Remove(line) }
end

local function OpenMenu(row)
	local line = row.line
	MenuUtil.CreateContextMenu(row, function(_, root)
		root:CreateTitle(ns.LineName(line))
		local function IsKind(kind)
			return line.kind == kind
		end
		local function SetKind(kind)
			ns.Move(line, kind, #ns.Section(kind) + 1)
		end
		root:CreateRadio("Keep up", IsKind, SetKind, "buff")
		root:CreateRadio("Carry", IsKind, SetKind, "carry")
		if line.kind ~= "carry" then
			local low = root:CreateButton("Remind me")
			local function IsLow(minutes)
				return (line.low or 0) == minutes * 60
			end
			local function SetLow(minutes)
				ns.SetLow(line, minutes > 0 and minutes * 60 or nil)
			end
			low:CreateRadio("Default (10 min)", IsLow, SetLow, 0)
			for _, minutes in ipairs(LOW_CHOICES) do
				low:CreateRadio(minutes .. " min", IsLow, SetLow, minutes)
			end
		end
		if #line.items > 1 then
			for _, id in ipairs(line.items) do
				root:CreateButton("Take off " .. ns.Name(id), function()
					ns.RemoveItem(line, id)
				end)
			end
		end
		root:CreateButton("Remove", function()
			TakeOff(line)
		end)
	end)
end

local function DropItem(row)
	local id = TakeCursorItem()
	if id then
		if row and row.line then
			ns.AddAlternative(row.line, id)
		else
			ns.Add({ id })
		end
	end
	return id ~= nil
end

local function NewSetRow()
	local row = NewRow(set, RowTooltip)
	row.name = Text(row, "GameFontHighlightSmall", "LEFT", COLUMNS.bags - 32, 26)
	row.bags = Text(row, "GameFontHighlightSmall", "RIGHT", 36, COLUMNS.bags)
	local slash = Text(row, "GameFontDisableSmall", "CENTER", 10, COLUMNS.bags + 37)
	slash:SetText("/")
	row.on = Text(row, "GameFontHighlightSmall", "LEFT", 46, COLUMNS.on)

	local box = CreateFrame("EditBox", nil, row, "InputBoxTemplate")
	box:SetSize(28, 18)
	box:SetPoint("LEFT", row, "LEFT", COLUMNS.bring + 4, 0)
	box:SetAutoFocus(false)
	box:SetNumeric(true)
	box:SetMaxLetters(3)
	box:SetFontObject(GameFontHighlightSmall)
	box:SetScript("OnEditFocusGained", function(self)
		self.line = row.line
		self:HighlightText()
	end)
	box:SetScript("OnEnterPressed", box.ClearFocus)
	box:SetScript("OnEscapePressed", function(self)
		self.line = nil -- leave it as it was
		self:ClearFocus()
	end)
	box:SetScript("OnEditFocusLost", function(self)
		local n = tonumber(self:GetText())
		if self.line and n then
			ns.SetBring(self.line, n)
		end
		self.line = nil
		self:HighlightText(0, 0)
		ns.Refresh()
	end)
	row.box = box

	local x = CreateFrame("Button", nil, row)
	x:SetSize(14, 14)
	x:SetPoint("RIGHT", row, "RIGHT", 0, 0)
	x:SetNormalTexture("Interface\\Buttons\\UI-StopButton")
	x:SetHighlightTexture("Interface\\Buttons\\UI-StopButton", "ADD")
	x:SetScript("OnClick", function()
		TakeOff(row.line)
	end)
	x:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Remove")
		GameTooltip:Show()
	end)
	x:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)
	row.x = x

	row:RegisterForDrag("LeftButton")
	row:SetScript("OnClick", function(self, mouse)
		if DropItem(self) or Linked(self.line.items[1]) then
			return
		end
		if mouse == "RightButton" then
			GameTooltip:Hide()
			OpenMenu(self)
			return
		end
		for _, id in ipairs(self.line.items) do
			if ns.Buyable(id) then
				Search(id)
				return
			end
		end
	end)
	row:SetScript("OnReceiveDrag", DropItem)
	row:SetScript("OnDragStart", function(self)
		if GetCursorInfo() then
			return
		end
		GameTooltip:Hide()
		dragged = self.line
		set.ghost:SetTexture(ns.Icon(dragged.items[1]))
		set.ghost:Show()
		set.marker:Show()
	end)
	row:SetScript("OnDragStop", function()
		if not dragged then
			return
		end
		local line = dragged
		dragged = nil
		set.ghost:Hide()
		set.marker:Hide()
		local kind, place = ns.DropPlace(CursorDepth())
		ns.Move(line, kind, place)
	end)
	return row
end

local function AddTyped(box)
	local lines = ns.Parse(box:GetText())
	for _, l in ipairs(lines) do
		ns.Add(l.items, nil, l.bring)
	end
	if #lines > 0 then
		box:SetText("")
	end
	box:ClearFocus()
end

local function Label(f, text, x)
	local t = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	t:SetText(text)
	t.x = x
	return t
end

local function PutLabel(t, f, top)
	t:ClearAllPoints()
	t:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + (t.x or 0), -top - 4)
end

local function MakeSet()
	set = NewWindow("ProvisionsFrame", "Provisions", 426, "setAt", 0)
	set.heads = {
		Label(set, "Keep up", 0), Label(set, "Bags / bring", COLUMNS.bags), Label(set, "On you", COLUMNS.on),
	}
	set.carry = Label(set, "Carry", 0)

	local layer = CreateFrame("Frame", nil, set) -- above the rows
	layer:SetAllPoints()
	layer:SetFrameLevel(set:GetFrameLevel() + 20)
	set.marker = layer:CreateTexture(nil, "OVERLAY")
	set.marker:SetHeight(2)
	set.marker:SetColorTexture(1, 0.82, 0)
	set.marker:Hide()
	set.ghost = layer:CreateTexture(nil, "OVERLAY")
	set.ghost:SetSize(24, 24)
	set.ghost:SetAlpha(0.8)
	set.ghost:Hide()

	local add = CreateFrame("EditBox", nil, set, "InputBoxTemplate")
	add:SetSize(230, 20)
	add:SetAutoFocus(false)
	add:SetFontObject(GameFontHighlightSmall)
	add.hint = add:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	add.hint:SetPoint("LEFT", add, "LEFT", 2, 0)
	add.hint:SetText("Drop an item here, or type a link or ID")
	local function Hint()
		add.hint:SetShown(add:GetText() == "" and not add:HasFocus())
	end
	add:SetScript("OnEditFocusGained", Hint)
	add:SetScript("OnEditFocusLost", Hint)
	add:SetScript("OnTextChanged", Hint)
	add:SetScript("OnEnterPressed", AddTyped)
	add:SetScript("OnEscapePressed", add.ClearFocus)
	add:SetScript("OnReceiveDrag", function()
		DropItem()
	end)
	add:SetScript("OnMouseDown", function()
		DropItem()
	end)
	set.add = add
	-- A shift-click on an item puts its link here while you're typing here.
	if ChatFrameUtil and ChatFrameUtil.InsertLink then
		hooksecurefunc(ChatFrameUtil, "InsertLink", function(link)
			if add:HasFocus() and link then
				add:Insert(link .. " ")
			end
		end)
	end

	local undo = CreateFrame("Button", nil, set, "UIPanelButtonTemplate")
	undo:SetSize(60, 20)
	undo:SetText("Undo")
	undo:SetScript("OnClick", function()
		local last = table.remove(removed)
		if last then
			ns.Restore(last.line, last.place)
		end
	end)
	set.undo = undo
	set.undone = set:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	set.undone:SetPoint("RIGHT", undo, "LEFT", -6, 0)
	set.undone:SetJustifyH("RIGHT")
	set.undone:SetWordWrap(false)
	set.undone:SetWidth(200)

	local shop = CreateFrame("Button", nil, set, "UIPanelButtonTemplate")
	shop:SetSize(100, 20)
	shop:SetText("Shopping list")
	shop:SetScript("OnClick", function()
		ns.ToggleShopping()
	end)
	set.shop = shop

	set:SetScript("OnReceiveDrag", function()
		DropItem()
	end)
	set:SetScript("OnMouseUp", function()
		DropItem()
	end)
	set:SetScript("OnUpdate", function()
		if dragged then
			local x, y = GetCursorPosition()
			local scale = set:GetEffectiveScale()
			set.ghost:ClearAllPoints()
			set.ghost:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x / scale, y / scale)
			local _, _, top = ns.DropPlace(CursorDepth())
			set.marker:ClearAllPoints()
			set.marker:SetPoint("TOPLEFT", set, "TOPLEFT", PAD, 1 - top)
			set.marker:SetPoint("TOPRIGHT", set, "TOPRIGHT", -PAD, 1 - top)
		end
	end)
	set:SetScript("OnHide", function()
		dragged = nil
		set.ghost:Hide()
		set.marker:Hide()
		for i = #removed, 1, -1 do
			removed[i] = nil
		end
	end)
end

local function DrawLine(row, line)
	row.line = line
	row.icon:SetTexture(ns.Icon(ShownItem(line)))
	row.name:SetText(ns.LineName(line))
	local have = ns.Have(line)
	row.bags:SetText(have)
	row.bags:SetTextColor(unpack(have < line.bring and RED or { 1, 1, 1 }))
	if not row.box:HasFocus() then
		row.box:SetText(tostring(line.bring))
	end
	local text, color = "", GREY
	if line.kind ~= "carry" then
		local state, ends = ns.State(line)
		if state == "up" then
			text, color = TimeText(ends - GetTime()), GREEN
		elseif state == "low" then
			text, color = TimeText(ends - GetTime()), YELLOW
		elseif state == "missing" then
			text, color = "Missing", RED
		elseif state == "none" then
			text = "No buff"
		else
			text = "?"
		end
	end
	row.on:SetText(text)
	row.on:SetTextColor(unpack(color))
end

local function DrawSet()
	local top = TITLE
	for _, head in ipairs(set.heads) do
		PutLabel(head, set, top)
	end
	top = top + LABEL
	local n = 0
	for _, kind in ipairs({ "buff", "carry" }) do
		if kind == "carry" then
			PutLabel(set.carry, set, top)
			top = top + LABEL
		end
		local lines = ns.Section(kind)
		sections[kind] = { top = top, n = #lines }
		for _, line in ipairs(lines) do
			n = n + 1
			rows[n] = rows[n] or NewSetRow()
			DrawLine(rows[n], line)
			PutRow(rows[n], set, top)
			top = top + ROW
		end
	end
	for i = n + 1, #rows do
		rows[i]:Hide()
	end
	top = top + 6
	set.add:SetPoint("TOPLEFT", set, "TOPLEFT", PAD + 6, -top)
	local last = removed[#removed]
	set.undo:SetShown(last ~= nil)
	set.undone:SetShown(last ~= nil)
	set.undone:SetText(last and "Removed " .. ns.LineName(last.line) or "")
	top = top + 28
	set.shop:SetPoint("TOPLEFT", set, "TOPLEFT", PAD, -top)
	set.undo:SetPoint("TOPRIGHT", set, "TOPRIGHT", -PAD, -top)
	Fit(set, top + 20 + 10)
end

--------------------------------------------------------------------------------
-- The shopping list
--------------------------------------------------------------------------------

local shopping
local buyRows = {}

-- The item's own tooltip, with nothing added.
local function BuyTooltip(self)
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:SetItemByID(self.row.ids[1])
	GameTooltip:Show()
end

local function NewBuyRow()
	local row = NewRow(shopping, BuyTooltip)
	row.name = Text(row, "GameFontHighlightSmall", "LEFT", 160, 26)
	row.note = Text(row, "GameFontDisableSmall", "RIGHT", 90, 188)
	row.need = Text(row, "GameFontNormal", "RIGHT", 34, 282)
	row:SetScript("OnClick", function(self, mouse)
		local ids = self.row.ids
		if not Linked(ids[1]) and not self.row.farm then
			Search(mouse == "RightButton" and ids[2] or ids[1])
		end
	end)
	return row
end

local function DrawShopping()
	local top = TITLE + 4
	local list = ns.ToBuy()
	shopping.farm:Hide()
	for i, item in ipairs(list) do
		if item.farm and not shopping.farm:IsShown() then
			shopping.farm:Show()
			PutLabel(shopping.farm, shopping, top)
			top = top + LABEL
		end
		local row = buyRows[i] or NewBuyRow()
		buyRows[i] = row
		row.row = item
		row.icon:SetTexture(ns.Icon(item.ids[1]))
		local names = {}
		for k, id in ipairs(item.ids) do
			names[k] = ns.Name(id)
		end
		row.name:SetText(table.concat(names, " or "))
		local bank, alts = item.bank > 0, item.alts > 0
		row.note:SetText(bank and alts and ("%d bank, %d alts"):format(item.bank, item.alts)
			or bank and item.bank .. " in bank" or alts and item.alts .. " on alts" or "")
		row.need:SetText(item.need)
		PutRow(row, shopping, top)
		top = top + ROW
	end
	for i = #list + 1, #buyRows do
		buyRows[i]:Hide()
	end
	shopping.empty:SetShown(#list == 0)
	if #list == 0 then
		PutLabel(shopping.empty, shopping, top)
		top = top + ROW
	end
	Fit(shopping, top + 10)
end

--------------------------------------------------------------------------------

function ns.Showing()
	return set and set:IsShown() or shopping and shopping:IsShown() or false
end

function ns.Draw()
	if set and set:IsShown() and not dragged then
		DrawSet()
	end
	if shopping and shopping:IsShown() then
		DrawShopping()
	end
end

function ns.ToggleSet()
	if not set then
		MakeSet()
	end
	set:SetShown(not set:IsShown())
	ns.Update()
end

function ns.ToggleShopping()
	if not shopping then
		shopping = NewWindow("ProvisionsShoppingFrame", "Shopping list", 352, "shopAt", 430)
		shopping.farm = Label(shopping, "Can't be bought", 0)
		shopping.empty = Label(shopping, "Nothing left to buy", 0)
		shopping.empty:SetFontObject(GameFontHighlightSmall)
	end
	shopping:SetShown(not shopping:IsShown())
	ns.Update()
end
