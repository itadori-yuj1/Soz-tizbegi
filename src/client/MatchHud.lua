-- HUD партии. Раскладка (доли высоты экрана под топбаром Roblox; клавиатура занимает низ, от ~0.595):
--   0.02-0.13  карточки игроков (ник, жизни, чей ход)
--   0.14-0.34  бейдж целевой буквы        0.345-0.395 пояснение правила (ң -> а)
--   0.40-0.44  полоса таймера             0.45-0.50   подсказка / последние слова
--   0.51-0.585 поле ввода (над клавиатурой)
-- Все размеры в Scale, поэтому на телефоне и на мониторе выглядит одинаково.

local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local KeySoundPlayer = require(script.Parent.KeySoundPlayer)

local MatchHud = {}
MatchHud.__index = MatchHud

local FONT = Enum.Font.Arimo
local WHITE = Color3.new(1, 1, 1)
local GOLD = Color3.fromRGB(255, 200, 60)
local RED = Color3.fromRGB(230, 70, 80)
local GREEN = Color3.fromRGB(70, 200, 110)
local PANEL = Color3.fromRGB(28, 28, 36)
local FIELD = Color3.fromRGB(240, 240, 245)
local DOT_OFF = Color3.fromRGB(95, 95, 105)

local function make(class, props, parent)
	local inst = Instance.new(class)
	for k, v in props do
		inst[k] = v
	end
	inst.Parent = parent
	return inst
end

local function corner(parent, radius)
	return make("UICorner", { CornerRadius = UDim.new(radius or 0.2, 0) }, parent)
end

function MatchHud.new(gui)
	local self = setmetatable({
		_gui = gui,
		_seats = {},
		_dots = {}, -- [имя] = { Frame жизни }
		_active = nil,
		_maxLives = 3,
		_chain = {},
		_deadline = nil,
		_turnTime = 1,
		_lastTickSecond = nil,
		_typed = "",
		_inputToken = 0,
		_infoToken = 0,
		_infoDefault = "",
		_overlayToken = 0,
		_onLeave = nil,
	}, MatchHud)

	local root = make("Frame", { Name = "MatchHud", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false }, gui)
	self.root = root

	-- Игроки
	self._players = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.02),
		Size = UDim2.fromScale(0.84, 0.11), -- справа остаётся место под «Шығу»
		BackgroundTransparency = 1,
	}, root)
	make("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		Padding = UDim.new(0.01, 0),
	}, self._players)

	-- «Шығу»
	local leave = make("TextButton", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(0.995, 0.02),
		Size = UDim2.fromScale(0.12, 0.07),
		BackgroundColor3 = Color3.fromRGB(150, 60, 60),
		TextColor3 = WHITE,
		Font = FONT,
		TextScaled = true,
		Text = "Шығу",
	}, root)
	corner(leave, 0.2)
	leave.Activated:Connect(function()
		if self._onLeave then
			self._onLeave()
		end
	end)

	-- Бейдж буквы
	self._badge = make("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.14),
		Size = UDim2.fromScale(0.14, 0.2),
		BackgroundColor3 = GOLD,
		TextColor3 = Color3.fromRGB(40, 30, 10),
		Font = FONT,
		TextScaled = true,
		Text = "",
	}, root)
	make("UIAspectRatioConstraint", { AspectRatio = 1 }, self._badge)
	corner(self._badge, 0.15)
	make("UIStroke", { Color = Color3.fromRGB(120, 80, 10), Thickness = 3 }, self._badge)

	-- Пояснение правила предпоследней буквы
	self._note = make("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.345),
		Size = UDim2.fromScale(0.7, 0.05),
		BackgroundTransparency = 1,
		TextColor3 = GOLD,
		TextStrokeTransparency = 0.5,
		Font = FONT,
		TextScaled = true,
		Text = "",
	}, root)

	-- Таймер
	self._barBack = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.40),
		Size = UDim2.fromScale(0.5, 0.04),
		BackgroundColor3 = Color3.fromRGB(50, 50, 60),
	}, root)
	corner(self._barBack, 0.5)
	self._barFill = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = GREEN }, self._barBack)
	corner(self._barFill, 0.5)
	self._barText = make("TextLabel", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		TextColor3 = WHITE,
		Font = FONT,
		TextScaled = true,
		Text = "",
		ZIndex = 2,
	}, self._barBack)

	-- Подсказка / последние слова
	self._info = make("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.45),
		Size = UDim2.fromScale(0.9, 0.05),
		BackgroundTransparency = 1,
		TextColor3 = WHITE,
		TextStrokeTransparency = 0.5,
		Font = FONT,
		TextScaled = true,
		Text = "",
	}, root)

	-- Поле ввода (прямо над клавиатурой)
	self._inputFrame = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.51),
		Size = UDim2.fromScale(0.9, 0.075),
		BackgroundColor3 = FIELD,
	}, root)
	corner(self._inputFrame, 0.2)
	self._inputPos = self._inputFrame.Position
	self._input = make("TextLabel", {
		Position = UDim2.fromScale(0.02, 0.07),
		Size = UDim2.fromScale(0.96, 0.86),
		BackgroundTransparency = 1,
		TextColor3 = Color3.fromRGB(20, 20, 28),
		Font = FONT,
		TextScaled = true,
		Text = "",
	}, self._inputFrame)

	-- Баннер ожидания (виден и вне партии)
	self._banner = make("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.02),
		Size = UDim2.fromScale(0.7, 0.09),
		BackgroundColor3 = PANEL,
		BackgroundTransparency = 0.2,
		TextColor3 = GOLD,
		Font = FONT,
		TextScaled = true,
		Text = "",
		Visible = false,
	}, gui)
	corner(self._banner, 0.25)

	self._conn = RunService.RenderStepped:Connect(function()
		self:_tick()
	end)

	return self
end

function MatchHud:setLeaveHandler(fn)
	self._onLeave = fn
end

-- ===== таймер =====

function MatchHud:_tick()
	if not self._deadline then
		return
	end
	local remaining = math.max(0, self._deadline - workspace:GetServerTimeNow())
	local ratio = math.clamp(remaining / self._turnTime, 0, 1)
	local secs = math.ceil(remaining)
	self._barFill.Size = UDim2.fromScale(ratio, 1)
	if remaining <= 3 then
		-- последние 3 секунды: красный, пульсация, тик каждую секунду
		local pulse = 0.5 + 0.5 * math.sin(os.clock() * 10)
		self._barFill.BackgroundColor3 = RED:Lerp(Color3.fromRGB(255, 160, 160), pulse)
		if secs > 0 and secs ~= self._lastTickSecond then
			self._lastTickSecond = secs
			KeySoundPlayer.PlayTick()
		end
	else
		self._barFill.BackgroundColor3 = Color3.fromHSV(0.33 * ratio, 0.75, 0.9)
	end
	self._barText.Text = tostring(secs)
end

function MatchHud:_stopTimer()
	self._deadline = nil
	self._barText.Text = ""
end

-- ===== игроки и жизни =====

function MatchHud:setSeats(seats)
	self._seats = seats
	self._dots = {}
	for _, child in self._players:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	local count = math.max(#seats, 1)
	for i, s in seats do
		self._maxLives = math.max(self._maxLives, s.lives)
		local active = (i == self._active) and s.alive
		local card = make("Frame", {
			Size = UDim2.fromScale(math.min(0.23, 0.97 / count - 0.01), 1),
			LayoutOrder = i,
			BackgroundColor3 = active and GOLD or Color3.fromRGB(60, 64, 84),
			BackgroundTransparency = s.alive and 0 or 0.65,
		}, self._players)
		corner(card, 0.15)
		make("TextLabel", {
			Position = UDim2.fromScale(0.03, 0.04),
			Size = UDim2.fromScale(0.94, 0.5),
			BackgroundTransparency = 1,
			TextColor3 = active and Color3.fromRGB(40, 30, 10) or WHITE,
			Font = FONT,
			TextScaled = true,
			Text = s.name,
		}, card)
		local lives = make("Frame", {
			Position = UDim2.fromScale(0, 0.58),
			Size = UDim2.fromScale(1, 0.36),
			BackgroundTransparency = 1,
		}, card)
		make("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
			VerticalAlignment = Enum.VerticalAlignment.Center,
			Padding = UDim.new(0.06, 0),
		}, lives)
		local dots = {}
		for k = 1, self._maxLives do
			local dot = make("Frame", {
				Size = UDim2.fromScale(0.2, 0.8),
				LayoutOrder = k,
				BackgroundColor3 = (k <= s.lives) and RED or DOT_OFF,
			}, lives)
			make("UIAspectRatioConstraint", { AspectRatio = 1, DominantAxis = Enum.DominantAxis.Height }, dot)
			corner(dot, 0.5)
			dots[k] = dot
		end
		self._dots[i] = dots
	end
end

-- Анимация потери жизни: потерянная точка вспыхивает, уменьшается и становится серой
function MatchHud:_animateLifeLost(seatIndex, livesLeft)
	local dots = self._dots[seatIndex]
	local dot = dots and dots[livesLeft + 1]
	if not dot then
		return
	end
	dot.BackgroundColor3 = WHITE
	local scale = make("UIScale", { Scale = 1.9 }, dot)
	TweenService:Create(scale, TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	TweenService:Create(dot, TweenInfo.new(0.6), { BackgroundColor3 = DOT_OFF }):Play()
end

-- ===== вспомогательное =====

function MatchHud:_setInfo(text, color, hold)
	self._infoToken += 1
	local token = self._infoToken
	self._info.Text = text
	self._info.TextColor3 = color or WHITE
	if hold then
		task.delay(hold, function()
			if self._infoToken == token then
				self._info.Text = self._infoDefault
				self._info.TextColor3 = WHITE
			end
		end)
	end
end

function MatchHud:_showInput(text, hold)
	self._inputToken += 1
	local token = self._inputToken
	self._input.Text = text
	if hold then
		task.delay(hold, function()
			if self._inputToken == token then
				self._input.Text = self._typed
			end
		end)
	end
end

function MatchHud:_flashInput(color)
	local frame = self._inputFrame
	frame.BackgroundColor3 = color
	TweenService:Create(frame, TweenInfo.new(0.5), { BackgroundColor3 = FIELD }):Play()
end

function MatchHud:_shake()
	local base = self._inputPos
	task.spawn(function()
		for i = 1, 8 do
			local amp = 10 * (1 - i / 9)
			local dir = (i % 2 == 0) and 1 or -1
			self._inputFrame.Position = base + UDim2.fromOffset(dir * amp, 0)
			task.wait(0.035)
		end
		self._inputFrame.Position = base
	end)
end

-- Текст из клавиатуры (Keyboard.Changed)
function MatchHud:setInput(text)
	self._typed = text
	self._inputToken += 1 -- набор отменяет показ чужого слова
	self._input.Text = text
end

-- ===== события партии =====

function MatchHud:onStart(startWord, seats)
	self._chain = { startWord }
	self._active = nil
	self._maxLives = 3
	self.root.Visible = true
	self._badge.Text = ""
	self._note.Text = ""
	self._typed = ""
	self._input.Text = ""
	self._infoDefault = startWord
	self:_setInfo(startWord)
	self:_stopTimer()
	self:setSeats(seats)
end

function MatchHud:onTurn(p)
	self._active = p.whoIndex -- номер места: имена не уникальны
	self._turnTime = p.turnTime
	self._deadline = p.deadline
	self._lastTickSecond = nil
	self._badge.Text = p.letter
	if p.fromLetter then
		-- сработало правило: слово заканчивалось на букву, с которой слова не начинаются
		self._note.Text = ("%s әрпінен сөз басталмайды → %s"):format(p.fromLetter, p.letter)
	else
		self._note.Text = ""
	end
	self:setSeats(p.seats)
end

-- Восстановление по полному снимку сервера (после пропуска события или пересоздания HUD)
function MatchHud:applyState(p)
	self._chain = table.clone(p.chainTail or {})
	self._maxLives = 3
	self.root.Visible = true
	self._typed = ""
	self._input.Text = ""
	local recent = {}
	for i = math.max(1, #self._chain - 2), #self._chain do
		table.insert(recent, self._chain[i])
	end
	self._infoDefault = table.concat(recent, "  >  ")
	self:_setInfo(self._infoDefault)
	if p.open then
		self:onTurn(p) -- таймер считается от deadline, поэтому сразу верный
	else
		self:_stopTimer()
		self._active = p.whoIndex
		self._badge.Text = p.letter or ""
		self:setSeats(p.seats)
	end
end

function MatchHud:onWord(by, word, mine)
	self:_stopTimer()
	table.insert(self._chain, word)
	local recent = {}
	for i = math.max(1, #self._chain - 2), #self._chain do
		table.insert(recent, self._chain[i])
	end
	self._infoDefault = table.concat(recent, "  >  ")
	self:_setInfo(self._infoDefault)
	if mine then
		self:_flashInput(GREEN)
		self:_showInput(word, 0.9)
	else
		self:_flashInput(Color3.fromRGB(190, 215, 255))
		self:_showInput(word, 1.2)
	end
end

function MatchHud:onReject(message)
	self:_flashInput(RED)
	self:_shake()
	self:_setInfo(message, RED, 1.6)
end

-- seatIndex: номер места из события (идентичность), who: имя только для подписи
function MatchHud:onTimeout(seatIndex, who, lives)
	self:_stopTimer()
	local s = self._seats and self._seats[seatIndex]
	if s then
		s.lives = lives
	end
	self:setSeats(self._seats)
	self:_animateLifeLost(seatIndex, lives)
	self:_setInfo((who or "") .. ": уақыт бітті", RED, 1.6)
end

function MatchHud:onEliminated(seatIndex)
	local s = self._seats and self._seats[seatIndex]
	if s then
		s.alive = false
	end
	self:setSeats(self._seats)
end

function MatchHud:setBanner(text)
	self._banner.Visible = text ~= nil
	self._banner.Text = text or ""
end

-- ===== меню и результат =====

function MatchHud:showMenu(onPick, onBack)
	self:hideOverlay()
	self.root.Visible = false
	local menu = make("Frame", {
		Name = "Menu",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(24, 26, 38),
	}, self._gui)
	self._overlay = menu
	make("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.1),
		Size = UDim2.fromScale(0.8, 0.18),
		BackgroundTransparency = 1,
		TextColor3 = GOLD,
		Font = FONT,
		TextScaled = true,
		Text = "Сөз Тізбегі",
	}, menu)
	make("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.3),
		Size = UDim2.fromScale(0.6, 0.07),
		BackgroundTransparency = 1,
		TextColor3 = WHITE,
		Font = FONT,
		TextScaled = true,
		Text = "Жаттығу (бот)",
	}, menu)
	local levels = { { "easy", "Оңай" }, { "medium", "Орташа" }, { "hard", "Қиын" } }
	for i, lv in levels do
		local b = make("TextButton", {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(0.5, 0.4 + (i - 1) * 0.17),
			Size = UDim2.fromScale(0.4, 0.14),
			BackgroundColor3 = Color3.fromRGB(50, 110, 200),
			TextColor3 = WHITE,
			Font = FONT,
			TextScaled = true,
			Text = lv[2],
		}, menu)
		corner(b, 0.2)
		b.Activated:Connect(function()
			onPick(lv[1])
		end)
	end
	if onBack then
		local back = make("TextButton", {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(0.5, 0.91),
			Size = UDim2.fromScale(0.3, 0.08),
			BackgroundColor3 = Color3.fromRGB(70, 74, 92),
			TextColor3 = WHITE,
			Font = FONT,
			TextScaled = true,
			Text = "Артқа",
		}, menu)
		corner(back, 0.2)
		back.Activated:Connect(onBack)
	end
end

-- info: { won, winner, reward = { coins }, nextIn, buttons = { {text, color, cb} } }
function MatchHud:showEnd(info)
	self:hideOverlay()
	self:_stopTimer()
	self._overlayToken += 1
	local token = self._overlayToken

	local o = make("Frame", {
		Name = "EndScreen",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.35,
		ZIndex = 10,
	}, self._gui)
	self._overlay = o

	local function label(y, h, text, color)
		return make("TextLabel", {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(0.5, y),
			Size = UDim2.fromScale(0.8, h),
			BackgroundTransparency = 1,
			TextColor3 = color,
			Font = FONT,
			TextScaled = true,
			Text = text,
			ZIndex = 11,
		}, o)
	end

	label(0.12, 0.16, info.won and "Жеңіс!" or "Ойын бітті", info.won and GOLD or WHITE)
	if info.winner then
		label(0.30, 0.09, "Жеңімпаз: " .. info.winner, WHITE)
	end
	-- Заглушка наград: потом сюда придут реальные монеты/очки
	local coins = info.reward and info.reward.coins or 0
	local rewardText = ("Марапат: +%d"):format(coins)
	if info.note then
		rewardText ..= " · " .. info.note
	end
	label(0.41, 0.07, rewardText, GOLD)

	if info.nextIn then
		local countdown = label(0.50, 0.08, "", WHITE)
		task.spawn(function()
			for t = info.nextIn, 1, -1 do
				if self._overlayToken ~= token or not countdown.Parent then
					return
				end
				countdown.Text = ("Келесі ойын: %d"):format(t)
				task.wait(1)
			end
		end)
	end

	if info.buttons then
		for i, b in info.buttons do
			local btn = make("TextButton", {
				AnchorPoint = Vector2.new(0.5, 0),
				Position = UDim2.fromScale(0.5, 0.52 + (i - 1) * 0.19),
				Size = UDim2.fromScale(0.4, 0.14),
				BackgroundColor3 = b.color,
				TextColor3 = WHITE,
				Font = FONT,
				TextScaled = true,
				Text = b.text,
				ZIndex = 11,
			}, o)
			corner(btn, 0.2)
			btn.Activated:Connect(b.cb)
		end
	end
end

function MatchHud:hideOverlay()
	self._overlayToken += 1
	if self._overlay then
		self._overlay:Destroy()
		self._overlay = nil
	end
end

function MatchHud:hideHUD()
	self.root.Visible = false
end

return MatchHud
