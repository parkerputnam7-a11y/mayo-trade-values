-- Mayo Trade Values: MM2 value labels and trade balance panel.
-- Read-only: never fires remotes, never sends data, only downloads the value list.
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
local values, byImage, byName = {}, {}, {}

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
				year = tonumber(info.year),
			})
			count += 1
		end
	end
	if count == 0 then return false end
	values = fresh
	return true, count
end

local function imageId(s)
	return tostring(s or ""):match("(%d+)%D*$")
end

task.spawn(function()
	local ok, sync = pcall(function()
		return require(RS:WaitForChild("Database", 10):WaitForChild("Sync", 10))
	end)
	if not ok or type(sync) ~= "table" then return end
	for _, bag in pairs(sync) do
		if type(bag) == "table" then
			for _, item in pairs(bag) do
				if type(item) == "table" and (item.ItemName or item.Name) then
					local id = imageId(item.Image)
					if id then byImage[id] = item end
					byName[norm(item.ItemName or item.Name)] = item
				end
			end
		end
	end
end)

-- Returns value (or nil if unknown) and whether it is uncertain.
local function price(name, icon)
	local item = (icon and byImage[imageId(icon.Image) or ""]) or byName[norm(name)]
	local real = item and (item.ItemName or item.Name) or name
	local pool = values[norm(real)]
	if not pool then return nil, false end
	local chroma = tostring(name):lower():find("chroma") ~= nil
		or (item and (item.Chroma == true or tostring(item.Rarity):lower() == "chroma")) or false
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
		local t = tostring(item.ItemType or item.Type or ""):lower()
		narrow(function(e) return e.type == t end)
		if tonumber(item.Year) then narrow(function(e) return e.year == tonumber(item.Year) end) end
	end
	-- If matches still disagree, show the lowest and flag it.
	local low, unsure = pool[1].value, false
	for _, e in ipairs(pool) do
		if e.value ~= pool[1].value then unsure = true end
		if e.value and (not low or e.value < low) then low = e.value end
	end
	return low, unsure
end

local function fmt(n)
	local s = tostring(math.floor(math.abs(n) + 0.5))
	s = s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	if math.abs(n) > 0 and math.abs(n) < 1 then s = string.format("%.2f", math.abs(n)) end
	return (n < 0 and "-" or "") .. s
end

----------------------------------------------------------------- interface
local INK, PANEL = Color3.fromRGB(24, 20, 38), Color3.fromRGB(39, 33, 60)
local TEXT, MUTED = Color3.fromRGB(246, 243, 255), Color3.fromRGB(166, 156, 196)
local YOU, THEM = Color3.fromRGB(255, 184, 76), Color3.fromRGB(91, 208, 255)
local GOOD, BAD = Color3.fromRGB(105, 224, 150), Color3.fromRGB(255, 105, 120)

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
local panel = make("Frame", { Size = UDim2.fromOffset(280, 188), Position = UDim2.new(1, -296, 0, 80), BackgroundColor3 = INK, Active = true }, gui)
round(panel, 14)
make("UIStroke", { Color = PANEL, Thickness = 2 }, panel)
local scale = make("UIScale", {}, panel)
if UIS.TouchEnabled then scale.Scale = 0.75 end

local header = text(panel, "Mayo values", 14, 8, 180, 24, 16, TEXT)
header.Active = true
local mini = make("TextButton", { Text = "–", TextSize = 18, Font = Enum.Font.GothamBold, TextColor3 = TEXT, BackgroundColor3 = PANEL, Position = UDim2.fromOffset(242, 8), Size = UDim2.fromOffset(26, 24) }, panel)
round(mini, 7)
local body = make("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 40), Size = UDim2.fromOffset(280, 148) }, panel)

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
	panel.Size = UDim2.fromOffset(280, body.Visible and 188 or 40)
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
	local ok, count = loadValues()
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

----------------------------------------------------------------- reading the game
local function visible(o)
	while o and o:IsA("GuiObject") do
		if not o.Visible then return false end
		o = o.Parent
	end
	return o == nil or not o:IsA("ScreenGui") or o.Enabled
end

local function scan(root)
	local total, unknown, unsure, items = 0, 0, 0, {}
	for _, slot in ipairs(root:GetDescendants()) do
		if not slot:IsA("GuiObject") then continue end
		local box = slot:FindFirstChild("Container")
		local icon = box and (box:FindFirstChild("Icon") or box:FindFirstChild("ItemIcon"))
		if not icon or not icon:IsA("ImageLabel") or icon.Image == "" or not visible(icon) then
			local old = box and box:FindFirstChild("MayoTag")
			if old then old:Destroy() end
			continue
		end
		local label = slot:FindFirstChild("ItemName") or box:FindFirstChild("ItemName")
		if label and not label:IsA("TextLabel") then label = label:FindFirstChildWhichIsA("TextLabel") end
		if not label or label.Text == "" or label.Text == "Loading..." then continue end
		local amount = slot:FindFirstChild("Amount", true)
		local n = amount and amount:IsA("TextLabel") and amount.Visible and tonumber(amount.Text:match("%d+")) or 1
		local v, q = price(label.Text, icon)
		if v then total += v * n else unknown += 1 end
		if q then unsure += 1 end
		table.insert(items, label.Text .. ":" .. n)
		if showLabels then
			local tag = box:FindFirstChild("MayoTag")
			if not tag then
				tag = make("TextLabel", { Name = "MayoTag", Position = UDim2.fromOffset(3, 3), Size = UDim2.new(0.8, 0, 0, 15), BackgroundColor3 = INK, BackgroundTransparency = 0.25, TextColor3 = TEXT, TextScaled = true, Font = Enum.Font.GothamBold, ZIndex = 150 }, box)
				round(tag, 4)
				labels[tag] = true
			end
			tag.Text = v and (fmt(v * n) .. (q and "?" or "")) or "N/A"
		end
	end
	table.sort(items)
	return total, unknown, unsure, table.concat(items, "|")
end

local function findTrade()
	for _, name in ipairs({ "TradeGUI", "TradeGUI_Phone" }) do
		local g = playerGui:FindFirstChild(name)
		if not g or not g.Enabled then continue end
		for _, d in ipairs(g:GetDescendants()) do
			if d.Name == "Trade" and d:IsA("GuiObject") and d:FindFirstChild("YourOffer") and d:FindFirstChild("TheirOffer") and visible(d) then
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
	local diff, missing = them - you, u1 + u2
	if missing > 0 then
		verdict.Text, verdict.TextColor3 = "Incomplete: " .. missing .. " item(s) unpriced", YOU
	elseif diff == 0 then
		verdict.Text, verdict.TextColor3 = "Even trade", TEXT
	else
		verdict.Text = (diff > 0 and "You gain " or "You lose ") .. fmt(math.abs(diff))
		verdict.TextColor3 = diff > 0 and GOOD or BAD
	end
	if os.clock() < warnUntil then
		notice.Text, notice.TextColor3 = "Their offer changed. Check it again.", BAD
	elseif q1 + q2 > 0 then
		notice.Text, notice.TextColor3 = "? means several matches; lowest used", YOU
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
