-- Показ тира в начале партии за столом с людьми: капсула со всеми уровнями из Config.MATCH_TIERS,
-- маркер проезжает по ним по порядку и останавливается на том, который прислал сервер.
-- Сам клиент тир не выбирает и приз не считает.
-- Состояния уровня: active — выбранный, open — ниже него, locked — выше: на него баланса хватает не у всех.
-- Размеры в px холста (StudKit.screen).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Trove = require(Shared:WaitForChild("Trove"))
local LobbyBar = require(script.Parent.LobbyBar)
local StudKit = require(script.Parent.StudKit)

local TierReveal = {}
TierReveal.__index = TierReveal

local make = StudKit.make
local WHITE = Color3.new(1, 1, 1)
local THEME = StudKit.THEMES.yellow
local SLIDE_SHARE = 0.55 -- доля показа, пока маркер едет; остальное время видно тир и приз
local POP = TweenInfo.new(0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local PAD = 4 -- от края капсулы до маркера
local EDGE_GAP = 12 -- до баланса и до края экрана
-- Место под кнопку прыжка Roblox от правого края, px экрана: телефон и планшет
local JUMP_PHONE, JUMP_TABLET = 95, 170
local MIN_CELL = 48 -- уже этого четыре цифры мельчают: капсула встаёт над балансом

-- Высота подписи, капсулы и приза, предел ширины уровня, отступ снизу
local PHONE = { caption = 24, pill = 46, prize = 26, cell = 78, bottom = 10, text = 22 }
local WIDE = { caption = 32, pill = 62, prize = 34, cell = 104, bottom = 90, text = 30 }

local STATES = {
	active = { color = WHITE, transparency = 0, stroke = THEME.text, size = 1 },
	open = { color = WHITE, transparency = 0, stroke = StudKit.COLORS.textStroke, size = 0.86 },
	locked = { color = StudKit.COLORS.muted, transparency = 0.25, stroke = StudKit.COLORS.textStroke, size = 0.8 },
}

local function round(frame)
	local corner = frame:FindFirstChildOfClass("UICorner") or make("UICorner", {}, frame)
	corner.CornerRadius = UDim.new(0.5, 0)
end

-- Замок из рамок: отдельной картинки для него в игре нет
local function lock(parent)
	local root = make("Frame", {
		Name = "Lock",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.1),
		Size = UDim2.fromScale(0.3, 0.3),
		ZIndex = 3,
	}, parent)
	make("UIAspectRatioConstraint", { AspectRatio = 0.9 }, root)
	local shackle = make("Frame", {
		Name = "Shackle",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.1),
		Size = UDim2.fromScale(0.5, 0.7),
	}, root)
	round(shackle)
	StudKit.stroke(shackle, StudKit.COLORS.muted, 1.5)
	local body = make("Frame", {
		Name = "Body",
		BackgroundColor3 = StudKit.COLORS.muted,
		BorderSizePixel = 0,
		Position = UDim2.fromScale(0, 0.45),
		Size = UDim2.fromScale(1, 0.55),
		ZIndex = 2,
	}, root)
	StudKit.corner(body, 2)
	return root
end

function TierReveal.new(canvas)
	local self = setmetatable({ _trove = Trove.new(), _cells = {}, _g = WIDE }, TierReveal)
	local root = make("Frame", { Name = "TierReveal", BackgroundTransparency = 1, Visible = false, ZIndex = 4 }, canvas)
	self.root = root
	self._caption =
		StudKit.text(root, { Name = "Caption", Text = "Ойын деңгейі", Max = 26, Thickness = 2.5 })
	self._prize = StudKit.text(root, { Name = "Prize", Color = StudKit.COLORS.gold, Max = 26, Thickness = 2.5 })

	local pill = StudKit.inset(root, { Name = "Pill", Transparency = 0.06 })
	round(pill)
	round(pill.InnerLine)
	self._pill = pill
	self._marker = make("Frame", { Name = "Marker", BackgroundColor3 = WHITE, BorderSizePixel = 0, ZIndex = 2 }, pill)
	round(self._marker)
	StudKit.gradient(self._marker, THEME.face)
	StudKit.stroke(self._marker, THEME.edge, 2)
	self._pop = make("UIScale", {}, self._marker)

	for i, tier in Config.MATCH_TIERS do
		local frame = make("Frame", { Name = "Tier" .. i, BackgroundTransparency = 1, ZIndex = 3 }, pill)
		local label =
			StudKit.text(frame, { Name = "Level", Text = tostring(tier.MIN), AnchorPoint = Vector2.new(0.5, 0.5) })
		self._cells[i] = {
			frame = frame,
			label = label,
			limit = label.UITextSizeConstraint,
			stroke = label.UIStroke,
			lock = lock(frame),
			level = tier.MIN,
		}
	end
	return self
end

-- Слева внизу баланс, справа кнопка прыжка: капсула по центру между ними.
-- Не помещается (узкое окно) — встаёт над балансом.
function TierReveal:layout(m)
	local g = m.compact and PHONE or WIDE
	local count = #self._cells
	local bar = LobbyBar.measure(m)
	local w = math.min(count * g.cell + PAD * 2, m.W - (bar.x + bar.cashW + EDGE_GAP) * 2)
	local bottom = g.bottom
	if w < count * MIN_CELL + PAD * 2 then
		local jump = m.touch and (m.compact and JUMP_PHONE or JUMP_TABLET) / m.scale or 0
		w = math.min(count * g.cell + PAD * 2, m.W - (jump + EDGE_GAP) * 2)
		bottom = (m.touch and bar.cashBottom + bar.cashH or m.H - bar.cashY) + EDGE_GAP
	end
	local h = g.caption + g.pill + g.prize + PAD * 2
	self._g = g
	StudKit.place(self.root, (m.W - w) / 2, m.H - bottom - h, w, h)
	StudKit.place(self._caption, 0, 0, w, g.caption)
	StudKit.place(self._pill, 0, g.caption + PAD, w, g.pill)
	StudKit.place(self._prize, 0, h - g.prize, w, g.prize)
	local cell = (w - PAD * 2) / count
	for i, c in self._cells do
		StudKit.place(c.frame, PAD + (i - 1) * cell, PAD, cell, g.pill - PAD * 2)
	end
	self._marker.AnchorPoint = Vector2.new(0.5, 0.5)
	self._marker.Size = UDim2.fromOffset(cell, g.pill - PAD * 2)
	self:_setStates(self._index)
	if self._index then
		self._marker.Position = self:_at(self._index) -- экран изменился во время показа
	end
end

-- Центр уровня index внутри капсулы
function TierReveal:_at(index)
	return self._cells[index].frame.Position -- StudKit.place ставит якорь в центр
end

-- index: выбранный уровень; nil — маркер ещё едет, все уровни выглядят одинаково
function TierReveal:_setStates(index)
	for i, c in self._cells do
		local name = index and (i == index and "active" or i > index and "locked") or "open"
		local s = STATES[name]
		c.label.TextColor3, c.label.TextTransparency = s.color, s.transparency
		c.stroke.Color, c.stroke.Transparency = s.stroke, s.transparency
		c.limit.MaxTextSize = self._g.text * s.size
		c.lock.Visible = name == "locked"
		-- у закрытого уровня сверху замок, число опускается под него
		c.label.Position = UDim2.fromScale(0.5, name == "locked" and 0.66 or 0.5)
		c.label.Size = UDim2.fromScale(0.86, name == "locked" and 0.56 or 0.8)
		c.frame:SetAttribute("State", name)
	end
end

-- p: событие tier с сервера { tier, reward, time }
function TierReveal:play(p)
	self:hide()
	local index = nil
	for i, c in self._cells do
		if c.level == p.tier then
			index = i
		end
	end
	if not index then
		return -- у сервера другой список тиров: показывать нечего, на партию это не влияет
	end
	self:_setStates(nil)
	self._prize.Text = ""
	self._pop.Scale = 1
	self._marker.Position = self:_at(1)
	self.root.Visible = true

	local slide = TweenInfo.new(p.time * SLIDE_SHARE, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	self._trove:Add(TweenService:Create(self._marker, slide, { Position = self:_at(index) }), "Cancel"):Play()
	self._trove:Add(task.delay(p.time * SLIDE_SHARE, function()
		self._index = index
		self._marker.Position = self:_at(index)
		self:_setStates(index)
		self._prize.Text = ("Жеңімпазға +$%d"):format(p.reward)
		self._pop.Scale = 0.88
		self._trove:Add(TweenService:Create(self._pop, POP, { Scale = 1.06 }), "Cancel"):Play()
	end))
	self._trove:Add(task.delay(p.time, function()
		self.root.Visible = false
	end))
end

function TierReveal:hide()
	self._trove:Clean()
	self._index = nil
	self.root.Visible = false
end

return TierReveal
