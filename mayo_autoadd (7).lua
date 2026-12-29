-- Mayo Trade Values: MM2 value labels and trade balance panel.
-- Auto-add can offer YOUR items when switched on. It never accepts a trade.
local VALUES_URL = "https://raw.githubusercontent.com/Namedadude/Supreme-Values-MM2-Scraper/refs/heads/main/scraper/values.json"
local TOGGLE_KEY = Enum.KeyCode.RightShift

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local RS = game:GetService("ReplicatedStorage")
local UIS = game:GetService("UserInputService")
local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local env = (type(getgenv) == "function" and getgenv()) or _G
if env.MayoValuesStop then pcall(env.MayoValuesStop) end

local alive, showLabels = true, true
local connections, labels = {}, {}
local values, byName, byKey = {}, {}, {}
local kinds, cache = {}, {} -- knife/gun per game item, remembered prices

----------------------------------------------------------------- data
local function norm(s)
	s = tostring(s or ""):lower():gsub("’", "'")
	s = s:gsub("%b()", ""):gsub("^chroma%s+", ""):gsub("%s*x%s*%d+%s*$", "")
	s = s:gsub("%s+knife%s*$", ""):gsub("%s+gun%s*$", ""):gsub("[%s%-]", "")
	return s
end

local function loadValues()
	local ok, data = pcall(function()
		return HttpService:JSONDecode(game:HttpGet(VALUES_URL .. "?t=" .. os.time()))
	end)
	if not ok or type(data) ~= "table" then return false end
	local fresh, count = {}, 0
	for key, info in pairs(data.items or data) do
		if type(info) == "table" then
			local name = info.name or tostring(key)
			local raw = tostring(info.value or "")
			local num = tonumber(info.numericValue) or tonumber((raw:gsub(",", "")))
			if raw:lower():match("^x") or raw:lower():find("t1") then num = nil end
			local rarity = tostring(info.rarity or ""):lower()
			local n = norm(name)
			fresh[n] = fresh[n] or {}
			table.insert(fresh[n], {
				value = num,
				chroma = info.isChroma == true or rarity == "chroma" or tostring(key):lower():find("^chroma") ~= nil,
				type = tostring(info.type or ""):lower(),
				gunName = name:lower():find("%s+gun%s*$") ~= nil,
				rarity = rarity,
				trend = tostring(info.stability or ""),
				demand = tonumber(info.demand),
				year = tonumber(info.year),
			})
			count += 1
		end
	end
	if count == 0 then return false end
	values, cache = fresh, {}
	return true, count
end

local function imageId(s)
	s = tostring(s or ""):lower()
	-- Take the asset id, not the width or height at the end of a thumbnail link.
	return s:match("assetid=(%d+)") or s:match("[?&:/]id=(%d+)") or s:match("rbxassetid://(%d+)") or s:match("^(%d+)$")
end

task.spawn(function()
	local ok, sync = pcall(function()
		return require(RS:WaitForChild("Database", 10):WaitForChild("Sync", 10))
	end)
	if not ok or type(sync) ~= "table" then return end
	for _, bag in pairs(sync) do
		if type(bag) == "table" then
			for key, item in pairs(bag) do
				if type(item) == "table" and (item.ItemName or item.Name) then
					local n = norm(item.ItemName or item.Name)
					byName[n] = byName[n] or {}
					table.insert(byName[n], item)
					local t = tostring(item.ItemType or item.Type or ""):lower()
					if t ~= "knife" and t ~= "gun" then
						local k = tostring(key):lower()
						t = (k:find("knife") or k:find("_k$") or k:find("_k_")) and "knife"
							or (k:find("gun") or k:find("_g$") or k:find("_g_")) and "gun" or t
					end
					kinds[item] = t
					if not byKey[key] or bag == sync.Weapons or bag == sync.Item then byKey[key] = item end
				end
			end
		end
	end
	cache = {}
end)

-- The game item must match the shown name. The picture only breaks ties.
local function findItem(name, icon)
	local pool = byName[norm(name)]
	if not pool then return nil end
	local id = icon and imageId(icon.Image)
	local same = {}
	for _, item in ipairs(pool) do
		if id and imageId(item.Image) == id then table.insert(same, item) end
	end
	if #same > 0 then pool = same end
	for _, item in ipairs(pool) do
		if item.Rarity ~= pool[1].Rarity or item.Chroma ~= pool[1].Chroma then return nil end
	end
	return pool[1]
end

-- Returns value (or nil if unknown) and whether it is uncertain.
local function price(name, icon)
	local item = findItem(name, icon)
	local real = item and (item.ItemName or item.Name) or name
	local pool = values[norm(real)]
	if not pool then return nil, false end
	local chroma = tostring(name):lower():find("chroma") ~= nil
		or (item and (item.Chroma == true or tostring(item.Rarity):lower() == "chroma")) or false
	if not item and not chroma then
		for _, e in ipairs(pool) do
			if e.chroma then return nil, true end
		end
	end
	local function narrow(test)
		local out = {}
		for _, e in ipairs(pool) do
			if test(e) then table.insert(out, e) end
		end
		if #out > 0 then pool = out end
	end
	-- Never give a chroma the normal price, or the reverse.
	local matched = {}
	for _, e in ipairs(pool) do
		if e.chroma == chroma then table.insert(matched, e) end
	end
	if #matched == 0 then return nil, false end
	pool = matched
	if item then
		local t = kinds[item] or tostring(item.ItemType or item.Type or ""):lower()
		local r = tostring(item.Rarity or ""):lower()
		narrow(function(e) return e.rarity == r end)
		narrow(function(e) return e.type == t end)
		if t == "knife" then
			narrow(function(e) return e.type ~= "gun" and not e.gunName end)
		elseif t == "gun" then
			narrow(function(e) return e.type ~= "knife" end)
		end
		if tonumber(item.Year) then narrow(function(e) return e.year == tonumber(item.Year) end) end
	end
	-- If matches still disagree, do not guess.
	for _, e in ipairs(pool) do
		if e.value ~= pool[1].value then return nil, true end
	end
	return pool[1].value, false, pool[1].trend, pool[1].demand
end

local function fmt(n)
	local v = string.format("%.3f", math.abs(n))
	local whole, frac = v:match("^(%d+)%.(%d+)$")
	frac = frac:gsub("0+$", "")
	whole = whole:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	return (n < 0 and "-" or "") .. whole .. (frac ~= "" and "." .. frac or "")
end

----------------------------------------------------------------- interface
local INK, PANEL = Color3.fromRGB(19, 10, 14), Color3.fromRGB(52, 22, 30)
local TEXT, MUTED = Color3.fromRGB(240, 228, 212), Color3.fromRGB(170, 140, 138)
local BLOOD = Color3.fromRGB(165, 18, 36)
local YOU, THEM = Color3.fromRGB(236, 64, 72), Color3.fromRGB(78, 160, 255) -- murderer, sheriff
local GOOD, BAD = Color3.fromRGB(92, 214, 120), Color3.fromRGB(255, 92, 92)     -- innocent, caught

local function make(class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props) do o[k] = v end
	o.Parent = parent
	return o
end
local function round(o, r) make("UICorner", { CornerRadius = UDim.new(0, r) }, o) end
local function text(parent, str, x, y, w, h, size, color, align)
	return make("TextLabel", {
		BackgroundTransparency = 1, Text = str, TextSize = size, TextColor3 = color,
		Font = Enum.Font.GothamBold, Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h),
		TextXAlignment = align or Enum.TextXAlignment.Left,
	}, parent)
end

local gui = make("ScreenGui", { Name = "MayoValues", ResetOnSpawn = false, DisplayOrder = 50 }, playerGui)
local panel = make("Frame", { Size = UDim2.fromOffset(280, 198), Position = UDim2.new(1, -296, 0, 80), BackgroundColor3 = INK, Active = true }, gui)
round(panel, 14)
make("UIStroke", { Color = BLOOD, Thickness = 2 }, panel)
-- Blood dripping from the title bar.
make("Frame", { Position = UDim2.fromOffset(10, 37), Size = UDim2.fromOffset(260, 3), BackgroundColor3 = BLOOD, BorderSizePixel = 0 }, panel)
for i, d in ipairs({ { 26, 9 }, { 37, 5 }, { 118, 7 }, { 205, 10 }, { 216, 4 }, { 252, 6 } }) do
	local drip = make("Frame", { Position = UDim2.fromOffset(d[1], 37), Size = UDim2.fromOffset(i % 2 == 0 and 3 or 5, d[2]), BackgroundColor3 = BLOOD, BorderSizePixel = 0 }, panel)
	round(drip, 3)
end
-- A small knife beside the title.
local function piece(x, y, w, h, color)
	local f = make("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h), Rotation = -45, BackgroundColor3 = color, BorderSizePixel = 0 }, panel)
	round(f, 2)
end
piece(25, 16, 18, 5, Color3.fromRGB(215, 220, 228))
piece(18, 23, 3, 11, TEXT)
piece(15, 26, 8, 5, BLOOD)
local scale = make("UIScale", {}, panel)
if UIS.TouchEnabled then scale.Scale = 0.75 end

local header = text(panel, "Mayo values", 40, 7, 190, 26, 23, TEXT)
header.Font = Enum.Font.Creepster
header.Active = true
local mini = make("TextButton", { Text = "–", TextSize = 18, Font = Enum.Font.GothamBold, TextColor3 = TEXT, BackgroundColor3 = PANEL, Position = UDim2.fromOffset(242, 8), Size = UDim2.fromOffset(26, 24) }, panel)
round(mini, 7)
local body = make("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 50), Size = UDim2.fromOffset(280, 148) }, panel)

text(body, "You give", 14, 0, 120, 16, 12, MUTED)
text(body, "You get", 146, 0, 120, 16, 12, MUTED, Enum.TextXAlignment.Right)
local youNum = text(body, "0", 14, 17, 126, 26, 22, YOU)
local themNum = text(body, "0", 140, 17, 126, 26, 22, THEM, Enum.TextXAlignment.Right)
local bar = make("Frame", { Position = UDim2.fromOffset(14, 49), Size = UDim2.fromOffset(252, 8), BackgroundColor3 = PANEL, BorderSizePixel = 0 }, body)
local youBar = make("Frame", { Size = UDim2.fromScale(0.5, 1), BackgroundColor3 = YOU, BorderSizePixel = 0 }, bar)
local themBar = make("Frame", { Position = UDim2.fromScale(0.5, 0), Size = UDim2.fromScale(0.5, 1), BackgroundColor3 = THEM, BorderSizePixel = 0 }, bar)
local verdict = text(body, "Open a trade to compare", 14, 63, 252, 18, 13, TEXT, Enum.TextXAlignment.Center)
local notice = text(body, "Loading values...", 14, 82, 252, 28, 11, MUTED, Enum.TextXAlignment.Center)
notice.TextWrapped = true

local function button(str, x)
	local b = make("TextButton", { Text = str, TextSize = 12, Font = Enum.Font.GothamBold, TextColor3 = TEXT, BackgroundColor3 = PANEL, Position = UDim2.fromOffset(x, 114), Size = UDim2.fromOffset(80, 26) }, body)
	round(b, 8)
	return b
end
local labelsBtn, refreshBtn, closeBtn = button("Hide labels", 14), button("Refresh", 100), button("Unload", 186)

local function setMin()
	body.Visible = not body.Visible
	panel.Size = UDim2.fromOffset(280, body.Visible and 198 or 50)
	mini.Text = body.Visible and "–" or "+"
end
local function clearLabels()
	for l in pairs(labels) do l:Destroy() end
	labels = {}
end
local loading = false
local function refresh()
	if loading then return end
	loading = true
	notice.Text = "Loading values..."
	local ran, ok, count = pcall(loadValues)
	ok = ran and ok
	notice.Text = ok and (count .. " values loaded") or "Could not load values. Press Refresh to retry."
	loading = false
end

mini.Activated:Connect(setMin)
labelsBtn.Activated:Connect(function()
	showLabels = not showLabels
	labelsBtn.Text = showLabels and "Hide labels" or "Show labels"
	if not showLabels then clearLabels() end
end)
refreshBtn.Activated:Connect(function() task.spawn(refresh) end)

local dragFrom, startPos
header.InputBegan:Connect(function(i)
	if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
		dragFrom, startPos = i.Position, panel.Position
	end
end)
table.insert(connections, UIS.InputChanged:Connect(function(i)
	if dragFrom and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
		local d = i.Position - dragFrom
		panel.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
	end
end))
table.insert(connections, UIS.InputEnded:Connect(function(i)
	if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then dragFrom = nil end
end))
table.insert(connections, UIS.InputBegan:Connect(function(i, typing)
	if not typing and i.KeyCode == TOGGLE_KEY then panel.Visible = not panel.Visible end
end))

local function stop()
	alive = false
	for _, c in ipairs(connections) do c:Disconnect() end
	clearLabels()
	gui:Destroy()
end
env.MayoValuesStop = stop
closeBtn.Activated:Connect(stop)

----------------------------------------------------------------- theme
local Tween = game:GetService("TweenService")
local WET = Color3.fromRGB(196, 24, 42)
local badge = make("Frame", { Position = UDim2.fromOffset(0, -46), Size = UDim2.fromOffset(280, 38), BackgroundColor3 = INK, BorderSizePixel = 0 }, panel)
round(badge, 10)
local edge = make("UIStroke", { Color = BLOOD, Thickness = 2 }, badge)
local amount = text(badge, "Mayo MM2", 12, 8, 256, 28, 22, TEXT, Enum.TextXAlignment.Center)
amount.Font = Enum.Font.Creepster
local pop = make("UIScale", {}, amount)
-- Blood pooled on the very top, running down the sides of the number.
local cap = make("Frame", { Position = UDim2.fromOffset(6, -3), Size = UDim2.fromOffset(268, 9), BackgroundColor3 = BLOOD, BorderSizePixel = 0 }, badge)
round(cap, 5)
local drops = {}
for i, d in ipairs({ { 12, 20 }, { 22, 11 }, { 38, 27 }, { 54, 8 }, { 222, 9 }, { 238, 25 }, { 250, 12 }, { 263, 18 } }) do
	local w = i % 3 == 0 and 7 or 5
	local drip = make("Frame", { Position = UDim2.fromOffset(d[1], 3), Size = UDim2.fromOffset(w, d[2]), BackgroundColor3 = BLOOD, BorderSizePixel = 0 }, badge)
	round(drip, 4)
	if d[2] > 15 then
		local drop = make("Frame", { BackgroundColor3 = WET, BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.fromOffset(w, w + 2), ZIndex = 2 }, badge)
		round(drop, 4)
		table.insert(drops, { drop, d[1], d[2] })
	end
end
task.spawn(function()
	local i = 0
	while alive do
		i = i % #drops + 1
		local d = drops[i]
		d[1].Position, d[1].BackgroundTransparency = UDim2.fromOffset(d[2], d[3]), 0
		Tween:Create(d[1], TweenInfo.new(0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Position = UDim2.fromOffset(d[2], 40), BackgroundTransparency = 1 }):Play()
		task.wait(1.3)
	end
end)
make("UIGradient", { Rotation = 90, Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), Color3.fromRGB(120, 100, 105)) }, panel)

local shownBadge
local function setBadge(str, color)
	if str == shownBadge then return end
	shownBadge = str
	amount.Text, amount.TextColor3, edge.Color = str, color, color
	pop.Scale = 1.25
	Tween:Create(pop, TweenInfo.new(0.25), { Scale = 1 }):Play()
end

----------------------------------------------------------------- reading the game
local function visible(o)
	while o and o:IsA("GuiObject") do
		if not o.Visible then return false end
		o = o.Parent
	end
	return o == nil or not o:IsA("ScreenGui") or o.Enabled
end

local function scan(root)
	local total, unknown, unsure, items, details = 0, 0, 0, {}, {}
	local slots = {}
	local function walk(parent)
		for _, child in ipairs(parent:GetChildren()) do
			if child:IsA("GuiObject") then
				if not child.Visible then continue end
				if child:FindFirstChild("Container") then table.insert(slots, child) end
			end
			walk(child)
		end
	end
	if visible(root) and (not root:IsA("ScreenGui") or root.Enabled) then walk(root) end
	for _, slot in ipairs(slots) do
		local box = slot:FindFirstChild("Container")
		local icon = box and (box:FindFirstChild("Icon") or box:FindFirstChild("ItemIcon"))
		if not icon or not icon:IsA("ImageLabel") or icon.Image == "" or not icon.Visible or not box.Visible then
			local old = box and box:FindFirstChild("MayoTag")
			if old then old:Destroy() end
			continue
		end
		local label = slot:FindFirstChild("ItemName") or box:FindFirstChild("ItemName")
		if label and not label:IsA("TextLabel") then label = label:FindFirstChildWhichIsA("TextLabel") end
		if not label then continue end
		if label.Text == "" or label.Text == "Loading..." then
			unknown += 1
			continue
		end
		local amount = slot:FindFirstChild("Amount", true)
		local n = amount and amount:IsA("TextLabel") and amount.Visible and tonumber((amount.Text:gsub(",", ""):match("%d+")))
		n = n or tonumber(label.Text:match("[xX]%s*(%d+)%s*$")) or 1
		local key = label.Text .. "|" .. icon.Image
		local hit = cache[key]
		if not hit then
			hit = { price(label.Text, icon) }
			cache[key] = hit
		end
		local v, q, trend, demand = hit[1], hit[2], hit[3], hit[4]
		table.insert(details, { name = label.Text, n = n, value = v, trend = trend, demand = demand })
		if v then total += v * n else unknown += 1 end
		if q then unsure += 1 end
		table.insert(items, label.Text .. ":" .. n .. ":" .. icon.Image)
		if showLabels then
			local tag = box:FindFirstChild("MayoTag")
			if not tag then
				tag = make("TextLabel", { Name = "MayoTag", Position = UDim2.fromOffset(3, 3), Size = UDim2.new(0.8, 0, 0, 15), BackgroundColor3 = INK, BackgroundTransparency = 0.25, TextColor3 = TEXT, TextScaled = true, Font = Enum.Font.GothamBold, ZIndex = 150 }, box)
				round(tag, 4)
				labels[tag] = true
				tag.Destroying:Connect(function() labels[tag] = nil end)
			end
			tag.Text = v and fmt(v * n) or "?"
			-- Trend from the value list, shown under the price.
			local line = tag:FindFirstChild("Trend")
			if not line then
				line = make("TextLabel", { Name = "Trend", Position = UDim2.new(0, 0, 1, 1), Size = UDim2.new(1, 0, 0, 12), BackgroundColor3 = INK, BackgroundTransparency = 0.25, TextScaled = true, Font = Enum.Font.GothamBold, ZIndex = 150 }, tag)
				round(line, 3)
			end
			trend = trend or ""
			local t = trend:lower()
			local falling = t:find("decreas") or t:find("drop") or t:find("underpaid")
			local rising = t:find("increas") or t:find("rising") or t:find("doing well") or t:find("overpaid")
			line.Text = (demand and "D" .. demand .. " " or "") .. (trend ~= "N/A" and trend or "")
			line.Visible = line.Text ~= ""
			line.TextColor3 = falling and BAD or rising and GOOD or TEXT
		end
	end
	table.sort(items)
	return total, unknown, unsure, table.concat(items, "|"), details
end

local tradeFrame
local function findTrade()
	if tradeFrame and tradeFrame:IsDescendantOf(playerGui) and visible(tradeFrame) then return tradeFrame end
	for _, name in ipairs({ "TradeGUI", "TradeGUI_Phone" }) do
		local g = playerGui:FindFirstChild(name)
		if not g or not g.Enabled then continue end
		for _, d in ipairs(g:GetDescendants()) do
			if d.Name == "Trade" and d:IsA("GuiObject") and d:FindFirstChild("YourOffer") and d:FindFirstChild("TheirOffer") and visible(d) then
				tradeFrame = d
				return d
			end
		end
	end
	return nil
end

local lastTheirs, warnUntil = nil, 0
local function update()
	-- Label inventory screens too.
	if showLabels then
		for _, g in ipairs(playerGui:GetChildren()) do
			if g.Name == "MainGUI" or g.Name:find("Inventory") or g.Name:find("TradeGUI") then scan(g) end
		end
	end
	local trade = findTrade()
	if not trade then
		lastTheirs, warnUntil = nil, 0
		youNum.Text, themNum.Text = "0", "0"
		youBar.Size, themBar.Size, themBar.Position = UDim2.fromScale(0.5, 1), UDim2.fromScale(0.5, 1), UDim2.fromScale(0.5, 0)
		verdict.Text, verdict.TextColor3 = "Open a trade to compare", TEXT
		setBadge("Mayo MM2", TEXT)
		if not loading and next(values) then notice.Text, notice.TextColor3 = "Right Shift hides this panel", MUTED end
		return
	end
	local you, u1, q1 = scan(trade.YourOffer)
	local them, u2, q2, theirs = scan(trade.TheirOffer)
	if lastTheirs ~= nil and theirs ~= lastTheirs then warnUntil = os.clock() + 5 end
	lastTheirs = theirs
	youNum.Text, themNum.Text = fmt(you), fmt(them)
	local share = (you + them > 0) and you / (you + them) or 0.5
	youBar.Size = UDim2.fromScale(share, 1)
	themBar.Position, themBar.Size = UDim2.fromScale(share, 0), UDim2.fromScale(1 - share, 1)
	local diff, missing = math.floor((them - you) * 1000 + 0.5) / 1000, u1 + u2
	if missing > 0 then
		verdict.Text, verdict.TextColor3 = "Incomplete: " .. missing .. " item(s) unpriced", YOU
	elseif you == 0 and them == 0 then
		verdict.Text, verdict.TextColor3 = "Nothing of value offered yet", TEXT
	elseif diff == 0 then
		verdict.Text, verdict.TextColor3 = "Even trade", TEXT
	else
		verdict.Text = (diff > 0 and "You gain " or "You lose ") .. fmt(math.abs(diff))
		verdict.TextColor3 = diff > 0 and GOOD or BAD
	end
	if missing > 0 or not next(values) then
		setBadge("? value", MUTED)
	elseif you == 0 and them == 0 then
		setBadge("Waiting for offers", TEXT)
	elseif diff == 0 then
		setBadge("Fair trade", TEXT)
	else
		local pct = you > 0 and " (" .. math.floor(math.abs(diff) / you * 100 + 0.5) .. "%)" or ""
		setBadge((diff > 0 and "+" or "-") .. fmt(math.abs(diff)) .. " value" .. pct, diff > 0 and GOOD or BAD)
	end
	if not next(values) then
		notice.Text, notice.TextColor3 = "Values not loaded. Press Refresh.", BAD
	elseif os.clock() < warnUntil then
		notice.Text, notice.TextColor3 = "Their offer changed. Check it again.", BAD
	elseif u1 + u2 > 0 then
		notice.Text, notice.TextColor3 = "? means unknown value. Check Supreme Values", YOU
	else
		notice.Text, notice.TextColor3 = "Check big trades on Supreme Values", MUTED
	end
end

task.spawn(function()
	refresh()
	while alive do
		local ok, err = pcall(update)
		if not ok then warn("[MayoValues] " .. tostring(err)) end
		task.wait(0.5)
	end
end)

-- Download fresh values every 10 minutes.
task.spawn(function()
	while alive do
		task.wait(600)
		if alive then refresh() end
	end
end)

----------------------------------------------------------------- auto-add
do
local OFFER_SLOTS = 4
local GAPS, UPGRADES = { 10, 20, 50, 100 }, { "auto", "upgrades first", "upgrades only", "any" }
local DEMANDS = { "Any", "No worse", "Better" }
local cfg = { gap = 20, style = 1, opener = true, show = {}, sweet = true, made = 0, over = 0, demand = 2, keepRising = true, keepOne = false, preview = true, locked = {} }
local FILE = "mayo_autoadd.json"
pcall(function()
	for k, v in pairs(HttpService:JSONDecode(readfile(FILE))) do cfg[k] = v end
end)
local function save() pcall(function() writefile(FILE, HttpService:JSONEncode(cfg)) end) end

-- Pure planner: best stacks to offer without going over budget.
-- list = { {key, name, value, demand, own} }, returns picks, total, average demand
local function plan(list, budget, slots, maxDemand, least)
	if budget <= 0 or slots <= 0 then return nil end
	table.sort(list, function(a, b) return a.value > b.value end)
	local states = { start = { total = 0, dem = 0, used = 0, picks = {} } }
	local function score(s) -- close to budget, giving away as little demand as possible
		return s.total - (s.total > 0 and s.dem / s.total or 0) * 0.001 - s.used * 0.0001
	end
	for i, it in ipairs(list) do
		if task and i % 8 == 0 then task.wait() end -- spread the work so the game does not freeze
		local add = {}
		for _, s in pairs(states) do
			if s.used < slots then
				local most = math.min(it.own, math.floor((budget - s.total) / it.value + 1e-9), 20)
				for q = 1, most do
					local picks = table.clone(s.picks)
					table.insert(picks, { key = it.key, name = it.name, n = q })
					local n = { total = s.total + it.value * q, dem = s.dem + it.demand * it.value * q, used = s.used + 1, picks = picks }
					local id = n.used .. ":" .. math.floor(n.total / budget * 300)
					if not add[id] or score(n) > score(add[id]) then add[id] = n end
				end
			end
		end
		for id, n in pairs(add) do
			if not states[id] or score(n) > score(states[id]) then states[id] = n end
		end
	end
	local best
	for _, s in pairs(states) do
		if s.total > 0 and s.used >= (least or 1) and (not maxDemand or s.dem / s.total <= maxDemand + 1e-9) and (not best or score(s) > score(best)) then
			best = s
		end
	end
	if not best then return nil end
	return best.picks, best.total, best.dem / best.total
end

-- How much more (+) or less (-) to pay for their item, by trend.
local PAY = {
	{ "underpaid", -0.10 }, { "overpaid", 0.08 },
	{ "decreas", -0.15 }, { "drop", -0.15 }, { "reced", -0.15 },
	{ "fluctuat", -0.08 }, { "unstable", -0.08 },
	{ "rising", 0.08 }, { "increas", 0.08 }, { "doing well", 0.05 }, { "improv", 0.05 },
}
local move = {} -- last 7 days: below 0 = falling, above 0 = going up
local function moved(name, value)
	return value and move[norm(name) .. "|" .. tostring(value)] or 0
end
local function adjust(t, name, value)
	local m = name and moved(name, value) or 0
	t = tostring(t or ""):lower()
	for _, rule in ipairs(PAY) do
		if t:find(rule[1]) then
			if m < 0 then return math.min(rule[2], m) end
			if m > 0 then return math.max(rule[2], math.min(rule[2] < 0 and rule[2] or m, m)) end
			return rule[2]
		end
	end
	return m -- no label: go by the week, or equal value at most
end
local function rising(t)
	t = tostring(t or ""):lower()
	return t:find("doing well") or t:find("rising") or t:find("increas") or t:find("overpaid")
end

-- Totals for one side. With byTrend, each item counts at what we are willing to pay.
local function sum(details, byTrend)
	local total, dem, unknown = 0, 0, 0
	for _, d in ipairs(details) do
		if d.value then
			local v = d.value * d.n * (byTrend and 1 + adjust(d.trend, d.name, d.value) or 1)
			total += v
			dem += (d.demand or 0) * v
		else
			unknown += 1
		end
	end
	return total, total > 0 and dem / total or 0, unknown
end

local function inventory(skip)
	local ok, owned = pcall(function()
		return require(RS.Modules.ProfileData).Weapons.Owned
	end)
	if not ok or type(owned) ~= "table" then return nil end
	local list = {}
	for key, count in pairs(owned) do
		local item = byKey[key]
		local name = item and (item.ItemName or item.Name)
		if name and not skip[norm(name)] and not cfg.locked[norm(name)] then
			local shown = (item.Chroma and not name:lower():find("chroma")) and "Chroma " .. name or name
			local v, unsure, trend, demand = price(shown, { Image = tostring(item.Image or "") })
			local own = (tonumber(count) or 1) - (cfg.keepOne and 1 or 0)
			if v and v > 0 and not unsure and own > 0 and not (cfg.keepRising and (rising(trend) or moved(name, v) > 0)) then
				table.insert(list, { key = key, name = name, value = v, demand = demand or 0, own = own, trend = trend })
			end
		end
	end
	return list
end

---------------- demand history
local function isFalling(d)
	return moved(d.name, d.value) < 0
end
local function loadHistory()
	local ok = pcall(function()
		local REPO = "Namedadude/Supreme-Values-MM2-Scraper"
		local when = os.date("!%Y-%m-%dT%H:%M:%SZ", os.time() - 7 * 86400)
		local commit = HttpService:JSONDecode(game:HttpGet("https://api.github.com/repos/" .. REPO .. "/commits?path=scraper/values.json&per_page=1&until=" .. when))
		local function get(ref)
			local d = HttpService:JSONDecode(game:HttpGet("https://raw.githubusercontent.com/" .. REPO .. "/" .. ref .. "/scraper/values.json"))
			return d.items or d
		end
		local old, now = get(commit[1].sha), get("refs/heads/main")
		for key, v in pairs(now) do
			local o = old[key]
			if o then
				local was, is = tonumber(o.numericValue), tonumber(v.numericValue)
				local d0, d1 = tonumber(o.demand) or 0, tonumber(v.demand) or 0
				if was and is and was > 0 then
					local m = 0
					if is < was or d1 < d0 then -- a drop in either one counts as falling
						m = -math.max(0.05, math.min(0.15, (was - is) / was))
					elseif is > was or d1 > d0 then
						m = 0.02
					end
					move[norm(v.name) .. "|" .. tostring(is)] = m ~= 0 and m or nil
				end
			end
		end
	end)
	if not ok then warn("[MayoAutoAdd] Couldn't load last week's values") end
end
task.spawn(function()
	while alive do
		loadHistory()
		task.wait(1800)
	end
end)

---------------- interface
local box = make("Frame", { Size = UDim2.fromOffset(280, 262), Position = UDim2.fromOffset(0, 206), BackgroundColor3 = INK, Active = true }, panel)
round(box, 14)
make("UIStroke", { Color = BLOOD, Thickness = 2 }, box)
local title = text(box, "Auto-add", 14, 7, 150, 26, 21, TEXT)
title.Font = Enum.Font.Creepster
local function button(x, y, w)
	local b = make("TextButton", { Text = "", TextSize = 12, Font = Enum.Font.GothamBold, TextColor3 = TEXT, BackgroundColor3 = PANEL, Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, 26) }, box)
	round(b, 8)
	return b
end
local power = button(186, 8, 80)
local fold = button(152, 8, 26)
box.ClipsDescendants = true
local open = not UIS.TouchEnabled
local function size() box.Size, fold.Text = UDim2.fromOffset(280, open and 358 or 42), open and "–" or "+" end
fold.Activated:Connect(function() open = not open size() end)
size()
local mode, profit = button(14, 42, 123), button(143, 42, 123)
local demandBtn, riseBtn = button(14, 74, 123), button(143, 74, 123)
local oneBtn, backBtn = button(14, 106, 123), button(143, 106, 123)
local upBtn = button(14, 138, 252)
local sweetBtn = button(14, 202, 252)
local openBtn = button(14, 234, 100)
local showBox = make("TextBox", { PlaceholderText = "Item + Enter: show", Text = "", ClearTextOnFocus = false, TextSize = 12, Font = Enum.Font.Gotham, TextColor3 = TEXT, PlaceholderColor3 = MUTED, BackgroundColor3 = PANEL, Position = UDim2.fromOffset(120, 234), Size = UDim2.fromOffset(146, 26) }, box)
round(showBox, 8)
local lockBox = make("TextBox", { PlaceholderText = "Item name + Enter to lock", Text = "", ClearTextOnFocus = false, TextSize = 12, Font = Enum.Font.Gotham, TextColor3 = TEXT, PlaceholderColor3 = MUTED, BackgroundColor3 = PANEL, Position = UDim2.fromOffset(14, 170), Size = UDim2.fromOffset(252, 26) }, box)
round(lockBox, 8)
local status = text(box, "Off", 14, 266, 252, 84, 12, MUTED, Enum.TextXAlignment.Center)
status.TextWrapped = true
status.TextYAlignment = Enum.TextYAlignment.Top

local on, busy, added, lastSig, since = false, false, {}, nil, 0
local approved, counted, wasOver = 0, false, false
local function say(msg, color) status.Text, status.TextColor3 = msg, color or MUTED end
local function paint()
	power.Text, power.BackgroundColor3 = on and "ON" or "OFF", on and Color3.fromRGB(34, 120, 62) or PANEL
	mode.Text = cfg.preview and "Preview only" or "Adds items"
	profit.Text = "Range " .. cfg.gap .. " or 5%"
	openBtn.Text = cfg.opener and "Opener: on" or "Opener: off"
	upBtn.Text = "Style: " .. UPGRADES[cfg.style]
	sweetBtn.Text = cfg.sweet and "Upgrade overpay: up to 2%" or "Upgrade overpay: off"
	demandBtn.Text = "Demand: " .. DEMANDS[cfg.demand]
	riseBtn.Text = cfg.keepRising and "Keep rising: yes" or "Keep rising: no"
	oneBtn.Text = cfg.keepOne and "Keep 1 copy: yes" or "Keep 1 copy: no"
	backBtn.Text = "Take back"
end
local function changed() save() paint() lastSig = nil end

local function remote(name)
	local folder = RS:FindFirstChild("Trade")
	return folder and folder:FindFirstChild(name)
end
local function retract()
	if #added == 0 then return end
	local r = remote("RemoveOffer")
	if not r then
		say("Can't remove items here. Take them out by hand.", BAD)
		added = {}
		return
	end
	while #added > 0 do
		local key = table.remove(added)
		r:FireServer(key, "Weapons")
		task.wait(0.35)
	end
end
local function toggle()
	on = not on
	lastSig = nil -- rebuild as soon as it is switched on
	say(on and "Watching for a trade" or "Off")
	paint()
end

power.Activated:Connect(toggle)
table.insert(connections, UIS.InputBegan:Connect(function(i, typing)
	if not typing and i.KeyCode == Enum.KeyCode.RightControl then toggle() end
end))
mode.Activated:Connect(function() cfg.preview = not cfg.preview changed() end)
profit.Activated:Connect(function()
	cfg.gap = GAPS[(table.find(GAPS, cfg.gap) or 0) % #GAPS + 1]
	changed()
end)
upBtn.Activated:Connect(function() cfg.style = cfg.style % #UPGRADES + 1 changed() end)
sweetBtn.Activated:Connect(function() cfg.sweet = not cfg.sweet changed() end)
demandBtn.Activated:Connect(function() cfg.demand = cfg.demand % #DEMANDS + 1 changed() end)
riseBtn.Activated:Connect(function() cfg.keepRising = not cfg.keepRising changed() end)
oneBtn.Activated:Connect(function() cfg.keepOne = not cfg.keepOne changed() end)
backBtn.Activated:Connect(function()
	on = false
	paint()
	if busy then return end
	busy = true
	pcall(retract)
	busy = false
	say("Off. Bot items taken back.")
end)
lockBox.FocusLost:Connect(function(enter)
	local n = norm(lockBox.Text)
	if not enter or n == "" then return end
	if not values[n] then say("No item called " .. lockBox.Text, BAD) return end
	cfg.locked[n] = not cfg.locked[n] or nil
	changed()
	say((cfg.locked[n] and "Locked " or "Unlocked ") .. lockBox.Text, GOOD)
	lockBox.Text = ""
end)
openBtn.Activated:Connect(function() cfg.opener = not cfg.opener changed() end)
showBox.FocusLost:Connect(function(enter)
	local n = norm(showBox.Text)
	if not enter or n == "" then return end
	if not values[n] then say("No item called " .. showBox.Text, BAD) return end
	local i = table.find(cfg.show, n)
	if i then table.remove(cfg.show, i) else table.insert(cfg.show, n) end
	save()
	say((i and "Removed from" or "Added to") .. " opening offer: " .. showBox.Text .. "\n" .. (#cfg.show > 0 and "List: " .. table.concat(cfg.show, ", ") or "List empty: your highest demand items."), GOOD)
	showBox.Text = ""
end)
mini.Activated:Connect(function() box.Position = UDim2.fromOffset(0, body.Visible and 206 or 58) end)
paint()

---------------- brain
local done = false -- have we already answered their current offer?
local START, STEP, WAIT = 30, 10, 30 -- declining demand trade: win this much, give up STEP every WAIT seconds
local margin, offeredAt = START, nil
local SWAP = 8 -- seconds one close item is shown before trying two
local stage, swapAt = 1, nil

local function names(picks)
	local out = {}
	for _, p in ipairs(picks) do table.insert(out, p.name .. ((p.n or 1) > 1 and " x" .. p.n or "")) end
	return table.concat(out, ", ")
end

-- Best offer for their items, chosen as if your side were empty.
local function choose(theirs, ignoreDecline)
	local get, getDem = sum(theirs, true)
	local raw = sum(theirs)
	local mayOver = cfg.over + 1 <= (cfg.made + 1) * 0.1 + 1e-9
	local gap = cfg.gap <= 10 and cfg.gap or math.max(cfg.gap, raw * 0.05) -- 10 stays strict, others grow on big trades
	local hi = get > raw and mayOver and math.min(get, raw + 20, raw * 1.02) or math.min(get, raw - 0.01)
	local list = inventory({})
	if not list then return nil, "Couldn't read your inventory" end
	local maxDemand
	if cfg.demand == 2 then maxDemand = getDem elseif cfg.demand == 3 then maxDemand = getDem - 0.5 end
	local top, theirShaky = 0, false
	for _, d in ipairs(theirs) do
		if d.value then
			top = math.max(top, d.value)
			if adjust(d.trend, d.name, d.value) < 0 then theirShaky = true end
		end
	end
	local smaller, info = {}, {}
	for _, it in ipairs(list) do
		info[it.key] = it
		if it.value < top then table.insert(smaller, it) end
	end
	-- Auto reads their offer: 3+ items means they want something bigger, so give 1 or 2.
	local theirCount = 0
	for _, d in ipairs(theirs) do
		if d.value then theirCount += d.n end
	end
	local few
	if cfg.style == 1 and theirCount >= 3 then
		few = { slots = 2 }
		for _, it in ipairs(list) do
			local one = table.clone(it)
			one.own = 1
			table.insert(few, one)
		end
	end
	-- 2 items first, then 3, then 4 only if needed
	local ladder
	if few then
		ladder = { few }
		for slots = 3, 4 do
			local step = table.clone(few)
			step.slots = slots
			table.insert(ladder, step)
		end
	end
	local pools = ladder
		or (cfg.style == 1 or cfg.style == 2) and { smaller, list }
		or cfg.style == 3 and { smaller } or { list }
	local declining = false
	for _, d in ipairs(theirs) do
		if not ignoreDecline and isFalling(d) then declining = true end
	end
	local hot = getDem >= 6 and not theirShaky and not declining
	local lo = math.max(hi - gap, hi * 0.8)
	if hot and theirCount > 1 then hi, lo = math.max(hi, raw * 1.02), raw - gap end
	if declining then -- must win at least the margin, never lose value
		hi = math.min(get, raw - margin)
		lo = math.max(hi - gap, raw * 0.5)
	end
	local downgrade = theirCount == 1 -- they trade one big item for several of mine
	if downgrade then
		hi = math.min(hi, raw - math.min(raw * 0.02, cfg.gap <= 10 and 5 or math.huge)) -- win a little
		lo = math.min(lo, math.max(hi - gap, raw * 0.5))
		if cfg.style == 1 then
			local function copies(from, least)
				local out = { slots = 4, least = least }
				for _, it in ipairs(from) do
					for _ = 1, math.min(it.own, 4) do
						local one = table.clone(it)
						one.own = 1
						table.insert(out, one)
					end
				end
				return out
			end
			few = copies(smaller, 2)
			local any = copies(list) -- fallback: still 4 items at most
			pools = { few, any }
		end
	end
	local function best(pool, limit)
		local p, t, d = plan(table.clone(pool), limit, pool.slots or OFFER_SLOTS, maxDemand, pool.least)
		if not p then return nil end
		local merged, at = {}, {}
		for _, x in ipairs(p) do -- two copies of one item become "x2"
			if at[x.key] then
				at[x.key].n += x.n
			else
				at[x.key] = { key = x.key, name = x.name, n = x.n }
				table.insert(merged, at[x.key])
			end
		end
		return merged, t, d
	end
	local function search(limit, floor)
		for _, pool in ipairs(pools) do
			local p, t, d = best(pool, limit)
			if p and t >= floor - 1e-6 then return p, t, d end
		end
		return nil
	end
	local picks, total, dem
	local single = false
	if cfg.style == 1 and not declining then
		local one, two
		local function fits(value, demand, count)
			if value < lo - 1e-6 or value > hi + 1e-6 then return false end
			if maxDemand and demand > maxDemand + 1e-9 then return false end
			local better = demand - getDem
			return not (count > theirCount and better > 0.5) or value <= raw * (1 - math.min(0.15, 0.03 * better)) + 1e-6
		end
		for i, a in ipairs(list) do
			if fits(a.value, a.demand, 1) and (not one or a.value > one.total) then
				one = { total = a.value, dem = a.demand, picks = { { key = a.key, name = a.name, n = 1 } } }
			end
			for j = i, #list do
				local b = list[j]
				local value = a.value + b.value
				local demand = (a.demand * a.value + b.demand * b.value) / value
				if (j > i or a.own >= 2) and fits(value, demand, 2) and (not two or value > two.total) then
					local p = { { key = a.key, name = a.name, n = j == i and 2 or 1 } }
					if j > i then table.insert(p, { key = b.key, name = b.name, n = 1 }) end
					two = { total = value, dem = demand, picks = p }
				end
			end
		end
		if one then
			local use = stage == 2 and two or one
			picks, total, dem = use.picks, use.total, use.dem
			single = stage == 1 and two ~= nil
		end
	end
	-- Several of mine for their 1 or 2: pay a little extra if theirs is worth having.
	if not picks and cfg.sweet and not declining and theirCount == 2 and not theirShaky and getDem >= 3 then
		local premium = 0.02
		local p, t, d = search(raw * (1 + premium), math.max(raw - gap, raw * 0.95))
		if p and d <= getDem + 1e-9 then
			local n = 0
			for _, x in ipairs(p) do n += x.n end
			if n > theirCount then picks, total, dem = p, t, d end
		end
	end
	if not picks then picks, total, dem = search(hi, lo) end
	if not picks and not downgrade and not hot and not declining and mayOver and not theirShaky then
		local p, t, d = search(raw + math.min(10, raw * 0.02), raw)
		if p then
			local reason = getDem >= d + 0.5
			for _, x in ipairs(p) do
				if adjust(info[x.key].trend) < 0 then reason = true end
			end
			if reason then picks, total, dem = p, t, d end
		end
	end
	if not picks then -- nothing in range: the closest without going over
		for _, pool in ipairs(pools) do
			local p, t, d = best(pool, hi)
			if p and (not total or t > total * (few and 1.11 or 1)) then picks, total, dem = p, t, d end -- keeps 1-2 items if nearly as close
		end
	end
	-- Several of mine for fewer of theirs: better demand on my side lowers what their item is worth.
	local lowered = false
	for attempt = 1, 6 do
		if not picks then break end
		local n = 0
		for _, x in ipairs(picks) do n += x.n end
		local better = dem - getDem
		if n <= theirCount or better <= 0.5 then break end
		local most = math.min(hi, raw * (1 - math.min(0.15, 0.03 * better)))
		if total <= most + 1e-6 then break end
		lowered = true
		if attempt < 6 then picks, total, dem = search(most, 0) else picks = nil end
	end
	local hint = cfg.keepOne and "\nKeep 1 copy is hiding your single items." or ""
	local cap = declining and raw - margin or nil
	if not picks then
		return nil, (declining and "Declining demand: nothing of yours wins " .. margin .. "+." or "None of your usable items fit under their price.") .. hint, cap
	end
	-- the rule is for similar demand: if theirs is clearly higher than mine, trade normally
	if declining and getDem > dem + 1 then return choose(theirs, true) end
	if total < raw * 0.5 and not downgrade then
		return nil, "Closest is only " .. fmt(total) .. " of " .. fmt(raw) .. ": " .. names(picks) .. hint, cap
	end
	for _, p in ipairs(picks) do p.value = info[p.key].value end
	return { single = single, declining = declining, lowered = lowered, picks = picks, total = total, dem = dem, raw = raw, getDem = getDem, hi = hi }
end

-- Swap only what differs, so your side never goes empty.
local function apply(trade, best, theirSig, mine)
	local offer, take = remote("OfferItem"), remote("RemoveOffer")
	if not offer or not take then say("Trade remote not found. The game may have updated.", BAD) return false end
	local ok, owned = pcall(function() return require(RS.Modules.ProfileData).Weapons.Owned end)
	if not ok then return false end
	local want = table.clone(best.picks)
	local adds, removes, used = {}, {}, #mine
	for _, d in ipairs(mine) do
		local match
		for i, p in ipairs(want) do
			if norm(p.name) == norm(d.name) and d.value and math.abs(d.value - p.value) < 1e-6 then
				match = table.remove(want, i)
				break
			end
		end
		if match then
			if d.n > match.n then table.insert(removes, { keys = { match.key }, n = d.n - match.n }) end
			if match.n > d.n then table.insert(adds, { key = match.key, n = match.n - d.n }) end
		else
			local keys = {}
			for key in pairs(owned) do
				local item = byKey[key]
				local name = item and (item.ItemName or item.Name)
				if name and norm(name) == norm(d.name) then table.insert(keys, key) end
			end
			table.insert(removes, { keys = keys, n = d.n, slot = true })
		end
	end
	for _, p in ipairs(want) do table.insert(adds, { key = p.key, n = p.n, slot = true }) end

	local over = sum(mine) > best.raw
	while #adds > 0 or #removes > 0 do
		if not findTrade() then added = {} return false end
		local _, _, _, now = scan(trade.TheirOffer)
		if not on or not alive or now ~= theirSig then return false end -- the next pass starts over
		local pick
		for i, a in ipairs(adds) do
			if (not a.slot or used < OFFER_SLOTS) and not (over and used > 1 and #removes > 0) then pick = i break end
		end
		if pick then -- add first while there is room
			local a = adds[pick]
			if a.slot then used += 1 a.slot = false end
			offer:FireServer(a.key, "Weapons")
			table.insert(added, a.key)
			a.n -= 1
			if a.n <= 0 then table.remove(adds, pick) end
		elseif #removes > 0 then
			local r = removes[1]
			for _, key in ipairs(r.keys) do
				take:FireServer(key, "Weapons")
				local i = table.find(added, key)
				if i then table.remove(added, i) end
			end
			r.n -= 1
			if r.n <= 0 then
				if r.slot then used -= 1 end
				table.remove(removes, 1)
			end
		else
			break
		end
		task.wait(0.3)
	end
	added = {} -- everything now in the offer counts as the bot's, for Take back
	for _, p in ipairs(best.picks) do
		for _ = 1, p.n do table.insert(added, p.key) end
	end
	return true
end

local function trim(trade, raw, theirSig)
	local take = remote("RemoveOffer")
	local ok, owned = pcall(function() return require(RS.Modules.ProfileData).Weapons.Owned end)
	if not take or not ok then return end
	for _ = 1, 100 do
		if not findTrade() then return end
		local _, _, _, now = scan(trade.TheirOffer)
		local give, _, _, _, mine = scan(trade.YourOffer)
		if now ~= theirSig or give <= raw then return end
		local big
		for _, d in ipairs(mine) do
			if d.value and (not big or d.value > big.value) then big = d end
		end
		if not big then return end
		for key in pairs(owned) do
			local item = byKey[key]
			local name = item and (item.ItemName or item.Name)
			if name and norm(name) == norm(big.name) then
				take:FireServer(key, "Weapons")
				local i = table.find(added, key)
				if i then table.remove(added, i) end
			end
		end
		task.wait(0.3)
	end
end

local opened = false -- one opening offer per trade
local function openingPicks()
	local list = inventory({})
	if not list then return {} end
	local picks = {}
	if #cfg.show > 0 then -- your list, in the order you added it
		for _, want in ipairs(cfg.show) do
			for _, it in ipairs(list) do
				if norm(it.name) == want and #picks < OFFER_SLOTS then table.insert(picks, it) break end
			end
		end
	else -- no list: best demand first, then value
		table.sort(list, function(a, b)
			if a.demand ~= b.demand then return a.demand > b.demand end
			return a.value > b.value
		end)
		for i = 1, math.min(OFFER_SLOTS, #list) do table.insert(picks, list[i]) end
	end
	return picks
end

local function step()
	local trade = findTrade()
	if not trade then
		added, lastSig, done = {}, nil, false
		opened = false
		if on then say("Watching for a trade") end
		return
	end
	local _, _, _, theirSig, theirs = scan(trade.TheirOffer)
	local raw = sum(theirs)
	if theirSig ~= lastSig then
		lastSig, since, done = theirSig, os.clock(), false
		margin, offeredAt = START, nil
		stage, swapAt = 1, nil
		-- switched off or preview: pull the bot's items. Otherwise they get adjusted, not removed.
		if not on or cfg.preview then
			local had = #added > 0
			retract()
			if had and not on then say("Off. Their offer changed, so I took my items back.") end
		end
		return
	end
	if not on then return end
	if done and offeredAt and margin > 0 and os.clock() - offeredAt >= WAIT then
		margin, offeredAt, done = margin - STEP, nil, false -- no answer: offer a bit more
	end
	if done and swapAt and os.clock() - swapAt >= SWAP then
		stage, swapAt, done = 2, nil, false -- one item got no answer: try two
	end
	if done then return end
	if os.clock() - since < 0.8 then say("Waiting for their offer to settle") return end
	if raw <= 0 then
		local _, loading, _, _, mine = scan(trade.YourOffer)
		if cfg.opener and not opened and #theirs == 0 and #mine == 0 and loading == 0 then
			local picks = openingPicks()
			local offer = remote("OfferItem")
			if #picks == 0 or not offer then return end
			if cfg.preview then say("Would open with: " .. names(picks)) return end
			opened = true
			say("Opening with: " .. names(picks))
			for _, p in ipairs(picks) do
				local _, _, _, now = scan(trade.TheirOffer)
				if not findTrade() or not on or not alive or now ~= theirSig then return end
				offer:FireServer(p.key, "Weapons")
				table.insert(added, p.key)
				task.wait(0.3)
			end
		elseif not opened then
			say("Their side has nothing priced. Your items are left as they are.")
		end
		return
	end
	opened = true
	local _, myUnknown, _, _, mine = scan(trade.YourOffer)
	local best, why, cap = choose(theirs)
	if not best then
		local give = sum(mine)
		done = true
		if cap and not cfg.preview then offeredAt = os.clock() end
		if give > (cap or raw) and not cfg.preview then
			trim(trade, cap or raw, theirSig)
			say("Took items out so you're not overpaying. " .. why, BAD)
		else
			say(why .. (give > 0 and "\nYour offer is unchanged at " .. fmt(give) .. "." or ""))
		end
		return
	end
	local summary = names(best.picks) .. string.format("\nGive %s for %s, demand %.1f for %.1f", fmt(best.total), fmt(best.raw), best.dem, best.getDem)
		.. (best.single and "\nTrying 1 item. 2 items in " .. SWAP .. "s if nothing changes." or "")
		.. (best.lowered and "\nPaying less: your items have more demand." or "")
		.. (best.declining and "\nDeclining demand: keeping +" .. margin .. (margin > 0 and ", less in 30s." or ", lowest.") or "")
	if cfg.preview then done = true say("Would offer: " .. summary) return end
	say("Adjusting: " .. summary)
	if not apply(trade, best, theirSig, mine) then return end
	for _ = 1, 16 do
		task.wait(0.5)
		if not findTrade() then return end
		if math.abs(scan(trade.YourOffer) - best.total) < 1e-6 then break end
	end
	local _, _, _, now = scan(trade.TheirOffer)
	if now ~= theirSig then return end
	local give, unknown = scan(trade.YourOffer)
	done = true
	if unknown > 0 or give > best.total + 1e-6 or give < best.total - 1e-6 then
		on = false
		paint()
		say("Your offer doesn't match the plan. CHECK IT before accepting. Turned off.", BAD)
		return
	end
	offeredAt = best.declining and os.clock() or nil
	swapAt = best.single and os.clock() or nil
	cfg.made += 1
	if give > best.raw then cfg.over += 1 end
	save()
	say("Added: " .. summary .. "\nCheck it, then accept yourself.", give > best.raw and MUTED or GOOD)
end

task.spawn(function()
	while alive do
		if not busy then
			busy = true
			local ok, err = pcall(step)
			busy = false
			if not ok then
				on = false
				paint()
				say("Error, turned off. See console.", BAD)
				warn("[MayoAutoAdd] " .. tostring(err))
			end
		end
		task.wait(0.5)
	end
	while busy do task.wait(0.1) end
	pcall(retract)
end)

---------------- what's in the trade (works with auto-add on or off)
local info = make("Frame", { Size = UDim2.fromOffset(280, 164), BackgroundColor3 = INK, Active = true }, panel)
round(info, 14)
make("UIStroke", { Color = BLOOD, Thickness = 2 }, info)
local function side(y, color)
	local l = text(info, "", 12, y, 256, 74, 12, color)
	l.TextYAlignment = Enum.TextYAlignment.Top
	l.TextTruncate = Enum.TextTruncate.AtEnd
	return l
end
local giveList, getList = side(7, Color3.fromRGB(255, 150, 150)), side(85, Color3.fromRGB(140, 200, 255))

local function describe(title, frame)
	local _, unknown, _, _, details = scan(frame)
	local lines, total, dem, known = {}, 0, 0, 0
	for _, d in ipairs(details) do
		local worth = d.value and d.value * d.n
		if worth then
			total += worth
			if d.demand then
				dem += d.demand * worth
				known += worth
			end
		end
		table.insert(lines, d.name .. (d.n > 1 and " x" .. d.n or "") .. "  |  " .. (worth and fmt(worth) or "?") .. "  |  D" .. (d.demand or "?") .. (isFalling(d) and " falling" or moved(d.name, d.value) > 0 and " rising" or ""))
	end
	local head = title .. ": " .. fmt(total) .. (unknown > 0 and " + ?" or "")
	if known > 0 then head ..= string.format("  |  avg D%.1f", dem / known) end
	return head .. "\n" .. (#lines > 0 and table.concat(lines, "\n") or "nothing yet")
end

task.spawn(function()
	while alive do
		info.Position = UDim2.fromOffset(0, box.Position.Y.Offset + box.Size.Y.Offset + 8)
		local trade = findTrade()
		if trade then
			giveList.Text, getList.Text = describe("YOU GIVE", trade.YourOffer), describe("YOU GET", trade.TheirOffer)
		else
			giveList.Text, getList.Text = "YOU GIVE\nno trade open", "YOU GET\nno trade open"
		end
		-- shrink the whole panel if it would run off the bottom of the screen
		pcall(function()
			local height = workspace.CurrentCamera.ViewportSize.Y
			local needed = 80 + box.Position.Y.Offset + box.Size.Y.Offset + 8 + 164 + 40
			scale.Scale = math.min(UIS.TouchEnabled and 0.75 or 1, height / needed)
		end)
		task.wait(0.3)
	end
end)
end
