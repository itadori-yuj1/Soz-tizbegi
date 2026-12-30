-- HUD партии. Размеры в px холста (StudKit.screen), сверху вниз:
--   полоса таймера + «Шығу»
--   карточки игроков (ник, жизни, чей ход)
--   бейдж целевой буквы, под ним пояснение правила (ң -> а)
--   ... свободное место: видна сцена стола ...
--   подсказка / последние слова
--   поле ввода (привязано к верху клавиатуры, поэтому не может оказаться под ней)
-- Верх отсчитывается от верха холста, низ — от клавиатуры: layout(metrics, keyboardTop).
-- Телефон горизонтально (m.compact): таймер и «Шығу» в топбаре, карточки игроков по бокам от буквы.

local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local KeySoundPlayer = require(script.Parent.KeySoundPlayer)
local StudKit = require(script.Parent.StudKit)

local MatchHud = {}
MatchHud.__index = MatchHud

local make = StudKit.make

local WHITE = Color3.new(1, 1, 1)
local GOLD = StudKit.COLORS.gold
local RED = Color3.fromRGB(230, 70, 80)
local GREEN = Color3.fromRGB(70, 200, 110)
local FIELD = StudKit.COLORS.inset
local DOT_OFF = Color3.fromRGB(95, 95, 105)

-- Раскладка, px холста
local TOP, MARGIN = 8, 12
local MAX_COLUMN = 640 -- на мониторе HUD остаётся колонкой по центру
local LEAVE_W, LEAVE_H = 104, 44
local SEATS_Y, SEATS_H, SEAT_GAP, SEAT_MAX_W = 60, 54, 8, 150
local BADGE_Y, BADGE = 124, 84
local NOTE_H, INFO_H, INPUT_H = 24, 28, 50
-- Телефон горизонтально: 3 + 54 + 4 + 20 + 3 + 38 + 4 = 126 px (Keyboard.COMPACT_TOP)
local C_TOP, C_ROW, C_INFO_H, C_INPUT_H, C_LEAVE_W = 3, 54, 20, 38, 96

function MatchHud.new(canvas)
	local self = setmetatable({
		_gui = canvas,
		_seats = {},
		_dots = {}, -- [номер места] = { Frame жизни }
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
		_onBotOffer = nil,
		_compact = false,
		_infoRect = { 0, 0, 366, INFO_H },
		_columnW = 366,
		_canvasW = 390,
		_bannerTop = nil,
		_bannerLeft = 0,
		_strip = nil,
	}, MatchHud)

	local root = make("Frame", { Name = "MatchHud", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false }, canvas)
	self.root = root

	-- Таймер. Цвет задаёт _tick, градиент только затемняет низ полосы.
	self._barBack = StudKit.inset(root, { Name = "Timer", Transparency = 0 })
	self._barFill = make("Frame", {
		Name = "Fill",
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = GREEN,
	}, self._barBack)
	StudKit.corner(self._barFill, 6)
	StudKit.gradient(self._barFill, ColorSequence.new(WHITE, Color3.fromRGB(190, 190, 190)))
	self._barText = StudKit.text(self._barBack, {
		Name = "Seconds",
		Max = 24,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, 0, 0, 28),
		ZIndex = 3,
	})

	-- «Шығу»
	self._leave = StudKit.button(root, {
		Name = "Leave",
		Text = "Шығу",
		Theme = "red",
		OnActivated = function()
			self:_leavePressed()
		end,
	})

	-- Игроки
	self._players = make("Frame", { Name = "Players", BackgroundTransparency = 1 }, root)
	make("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, SEAT_GAP),
	}, self._players)

	-- Бейдж буквы
	local badge = make("Frame", { Name = "Badge", BackgroundColor3 = WHITE, BorderSizePixel = 0 }, root)
	self._badgeFrame = badge
	StudKit.corner(badge, 8)
	StudKit.gradient(badge, StudKit.THEMES.yellow.face)
	StudKit.stroke(badge, StudKit.THEMES.yellow.edge, 3)
	local badgeLine = make("Frame", {
		Name = "InnerLine",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(4, 4),
		Size = UDim2.new(1, -8, 1, -8),
	}, badge)
	StudKit.corner(badgeLine, 5)
	StudKit.stroke(badgeLine, WHITE, 1.4, 0.35)
	self._badge = StudKit.text(badge, {
		Name = "Letter",
		Max = 60,
		Thickness = 3,
		Stroke = StudKit.THEMES.yellow.text,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, -2),
		Size = UDim2.new(1, -8, 0.82, 0),
		ZIndex = 2,
	})

	-- Пояснение правила предпоследней буквы
	self._note = StudKit.text(root, { Name = "Note", Color = GOLD, Max = 18 })

	-- Подсказка / последние слова
	self._info = StudKit.text(root, { Name = "Info", Max = 20 })

	-- Поле ввода (прямо над клавиатурой)
	self._inputFrame = StudKit.inset(root, { Name = "WordField", Color = FIELD, Transparency = 0 })
	self._input = StudKit.text(self._inputFrame, {
		Name = "Word",
		Max = 30,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, -20, 0, 34),
		ZIndex = 2,
	})

	-- Баннер ожидания (виден и вне партии, поверх окна результата)
	self._bannerFrame = StudKit.inset(canvas, { Name = "Banner", ZIndex = 15 })
	self._bannerFrame.Visible = false
	self._banner = StudKit.text(self._bannerFrame, {
		Color = GOLD,
		Max = 18,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, -20, 1, -8),
		ZIndex = 2,
	})

	-- «Ботпен ойнау»: игрок сидит за столом один и ждёт соперника
	self._botOffer = StudKit.button(canvas, {
		Name = "BotOffer",
		Text = "Ботпен ойнау",
		Theme = "blue",
		Max = 26,
		ZIndex = 3,
		OnActivated = function()
			if self._onBotOffer then
				self._onBotOffer()
			end
		end,
	})
	self._botOffer.Visible = false

	self._conn = RunService.RenderStepped:Connect(function()
		self:_tick()
	end)

	return self
end

-- keyboardTop: верхний край клавиатуры в px холста
function MatchHud:layout(m, keyboardTop)
	self._compact, self._canvasW, self._strip = m.compact, m.W, m.strip
	if m.compact then
		self:_layoutCompact(m, keyboardTop)
	else
		self:_layoutColumn(m, keyboardTop)
	end
	self._inputPos = self._inputFrame.Position
	self:_placeInfo()
	self:_placeBotOffer(m)
	self:_placeBanner()
	self:setSeats(self._seats)
end

function MatchHud:_layoutCompact(m, keyboardTop)
	local w = math.min(m.W - MARGIN * 2, 736)
	local x = (m.W - w) / 2
	self._columnW = w

	local strip = m.strip
	local h = math.min(strip.h - 4, 40)
	local y = strip.y + (strip.h - h) / 2
	local right = strip.x + strip.w - MARGIN
	StudKit.place(self._leave, right - C_LEAVE_W, y, C_LEAVE_W, h)
	local barX = strip.x + 8
	StudKit.place(self._barBack, barX, y + 4, right - C_LEAVE_W - 10 - barX, h - 8)

	StudKit.place(self._players, x, C_TOP, w, C_ROW)
	StudKit.place(self._badgeFrame, (m.W - C_ROW) / 2, C_TOP, C_ROW, C_ROW)
	local inputY = keyboardTop - 4 - C_INPUT_H
	StudKit.place(self._inputFrame, x, inputY, w, C_INPUT_H)
	self._infoRect = { x, inputY - 3 - C_INFO_H, w, C_INFO_H }
end

function MatchHud:_layoutColumn(m, keyboardTop)
	local w = math.min(m.W - MARGIN * 2, MAX_COLUMN)
	local x = (m.W - w) / 2
	self._columnW = w

	StudKit.place(self._barBack, x, TOP + 5, w - LEAVE_W - 10, 34)
	StudKit.place(self._leave, x + w - LEAVE_W, TOP, LEAVE_W, LEAVE_H)
	StudKit.place(self._players, x, SEATS_Y, w, SEATS_H)
	StudKit.place(self._badgeFrame, (m.W - BADGE) / 2, BADGE_Y, BADGE, BADGE)
	StudKit.place(self._note, x, BADGE_Y + BADGE + 5, w, NOTE_H)

	local inputY = keyboardTop - 8 - INPUT_H
	StudKit.place(self._inputFrame, x, inputY, w, INPUT_H)
	self._infoRect = { x, inputY - 6 - INFO_H, w, INFO_H }
end

-- На горизонтальном телефоне пояснение правила делит строку с последними словами
function MatchHud:_placeInfo()
	local x, y, w, h = table.unpack(self._infoRect)
	if self._compact and self._note.Text ~= "" then
		local half = (w - 12) / 2
		StudKit.place(self._info, x, y, half, h)
		StudKit.place(self._note, x + half + 12, y, half, h)
	else
		StudKit.place(self._info, x, y, w, h)
	end
end

function MatchHud:_setNote(text)
	self._note.Text = text
	self:_placeInfo()
end

function MatchHud:_placeBanner()
	local strip = self._strip
	if self._compact and not self._bannerTop then
		-- в топбаре: на низком экране под ним баннер лёг бы на окно результата
		local w = math.min(strip.w - 8 - MARGIN, 420)
		StudKit.place(self._bannerFrame, strip.x + strip.w - MARGIN - w, strip.y + (strip.h - 40) / 2, w, 40)
		return
	end
	-- в лобби баннер по центру, но не шире просвета рядом с плитками
	local w = math.min(self._canvasW - MARGIN * 2, 420, self._canvasW - (self._bannerLeft + MARGIN) * 2)
	StudKit.place(self._bannerFrame, (self._canvasW - w) / 2, self._bannerTop or TOP, w, 48)
end

-- В лобби баннер опускается под полосу кнопок Roblox. left: правый край плиток, если они на той же высоте
function MatchHud:setBannerTop(y, left)
	self._bannerLeft = left or 0
	self._bannerTop = y and math.max(y, 4) -- не выше холста: там кнопки Roblox
	self:_placeBanner()
end

-- Снизу по центру, между джойстиком и прыжком. Размер в px экрана: на мониторе кнопка не раздувается
function MatchHud:_placeBotOffer(m)
	local px = 1 / m.scale
	local h = (m.compact and 46 or 54) * px
	local w = (m.compact and 176 or 210) * px
	StudKit.place(self._botOffer, (m.W - w) / 2, m.H - h - (m.compact and 8 or 24) * px, w, h)
end

function MatchHud:setBotOffer(visible)
	self._botOffer.Visible = visible
end

function MatchHud:setBotOfferHandler(fn)
	self._onBotOffer = fn
end

function MatchHud:setLeaveHandler(fn)
	self._onLeave = fn
end

function MatchHud:_leavePressed()
	if self._onLeave then
		self._onLeave()
	end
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
	local width = math.min(SEAT_MAX_W, math.floor((self._columnW - (count - 1) * SEAT_GAP) / count))
	local side = math.ceil(count / 2)
	if self._compact then
		-- поровну слева и справа от буквы; при нечётном числе справа пустое место, чтобы буква осталась по центру
		width = math.min(SEAT_MAX_W, math.floor((self._columnW - C_ROW - side * 2 * SEAT_GAP) / (side * 2)))
		local function spacer(order, w)
			make("Frame", {
				Name = "Spacer",
				BackgroundTransparency = 1,
				LayoutOrder = order,
				Size = UDim2.fromOffset(w, SEATS_H),
			}, self._players)
		end
		spacer(side * 10 + 5, C_ROW)
		if count % 2 == 1 then
			spacer((count + 1) * 10, width)
		end
	end
	for i, s in seats do
		self._maxLives = math.max(self._maxLives, s.lives)
		local active = (i == self._active) and s.alive
		local card = StudKit.inset(self._players, {
			Name = "Seat" .. i,
			LayoutOrder = i * 10,
			Color = active and WHITE or Color3.fromRGB(52, 62, 78),
			Transparency = s.alive and 0 or 0.65,
		})
		card.Size = UDim2.fromOffset(width, SEATS_H)
		if active then
			StudKit.gradient(card, StudKit.THEMES.yellow.face)
		end
		-- Имя не ужимается, а обрезается многоточием: у всех карточек один размер букв
		make("TextLabel", {
			Name = "PlayerName",
			Position = UDim2.fromOffset(6, 5),
			Size = UDim2.new(1, -12, 0, 22),
			BackgroundTransparency = 1,
			TextColor3 = active and StudKit.THEMES.yellow.text or WHITE,
			TextTransparency = s.alive and 0 or 0.4,
			FontFace = StudKit.FONT,
			TextSize = 16,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Text = s.name,
			ZIndex = 2,
		}, card)
		local lives = make("Frame", {
			Name = "Lives",
			Position = UDim2.fromOffset(0, 29),
			Size = UDim2.new(1, 0, 0, 18),
			BackgroundTransparency = 1,
			ZIndex = 2,
		}, card)
		make("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
			VerticalAlignment = Enum.VerticalAlignment.Center,
			SortOrder = Enum.SortOrder.LayoutOrder,
			Padding = UDim.new(0, 7),
		}, lives)
		local dots = {}
		for k = 1, self._maxLives do
			local dot = make("Frame", {
				Size = UDim2.fromOffset(13, 13),
				LayoutOrder = k,
				BorderSizePixel = 0,
				BackgroundColor3 = (k <= s.lives) and RED or DOT_OFF,
			}, lives)
			make("UICorner", { CornerRadius = UDim.new(0.5, 0) }, dot)
			StudKit.stroke(dot, StudKit.COLORS.insetStroke, 1.5)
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
	self._flash = TweenService:Create(frame, TweenInfo.new(0.5), { BackgroundColor3 = FIELD })
	self._flash:Play()
end

function MatchHud:_shake()
	task.spawn(function()
		for _, dx in { -5, 5, -3, 3, 0 } do
			-- _inputPos читаем каждый раз: экран мог повернуться во время тряски
			self._inputFrame.Position = self._inputPos + UDim2.fromOffset(dx, 0)
			task.wait(0.04)
		end
	end)
end

-- Текст из клавиатуры (Keyboard.Changed)
function MatchHud:setInput(text)
	if text == self._typed then
		return -- поле и так пустое: очистка клавиатуры не должна стирать показ принятого слова
	end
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
	self:_setNote("")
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
		self:_setNote(("%s әрпінен сөз басталмайды → %s"):format(p.fromLetter, p.letter))
	else
		self:_setNote("")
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
		self._typed = "" -- клавиатура уже очищена, но её событие может прийти позже (Deferred-сигналы)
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
	self._errorToken = self._infoToken
end

-- «Тазарту»: поле уже пустое, вместе с ним убираем ошибку
function MatchHud:onCleared()
	self:setInput("")
	if self._errorToken == self._infoToken then
		self._flash:Cancel()
		self._inputFrame.BackgroundColor3 = FIELD
		self:_setInfo(self._infoDefault)
	end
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
	self._bannerFrame.Visible = text ~= nil
	self._banner.Text = text or ""
end

-- ===== меню и результат =====

local WINDOW_PAD = 20

-- Размеры окна: на горизонтальном телефоне оно широкое и низкое, кнопки в два столбца
function MatchHud:_windowSize()
	if self._compact then
		return { w = 480, columns = 2, buttonH = 54, gap = 10, line = 30 }
	end
	return { w = 340, columns = 1, buttonH = 58, gap = 12, line = 36 }
end

local function buttonsHeight(s, count)
	return math.ceil(count / s.columns) * (s.buttonH + s.gap)
end

-- Кнопки сеткой; одинокая кнопка в последнем ряду занимает всю ширину
local function buttonGrid(win, s, y, buttons)
	for i, b in buttons do
		local col = (i - 1) % s.columns
		local row = (i - 1) // s.columns
		local inRow = math.min(s.columns, #buttons - row * s.columns)
		local w = (win.W - WINDOW_PAD * 2 - (inRow - 1) * s.gap) / inRow
		local btn = StudKit.button(win.body, { Name = "Choice" .. i, Text = b.text, Theme = b.theme, Max = 26, OnActivated = b.cb })
		StudKit.place(btn, WINDOW_PAD + col * (w + s.gap), y + row * (s.buttonH + s.gap), w, s.buttonH)
	end
end

-- onClose: крестик в углу
function MatchHud:showMenu(onPick, onClose)
	self:hideOverlay()
	self.root.Visible = false
	local s = self:_windowSize()
	if self._compact then
		s.columns = 3 -- три уровня в один ряд
	end
	local win = StudKit.window(self._gui, {
		Name = "Menu",
		W = s.w,
		H = 58 + 52 + buttonsHeight(s, 3) + 8,
		Title = "Сөз Тізбегі",
		Theme = "blue",
		OnClose = onClose,
	})
	self._overlay = win.root
	StudKit.text(win.body, {
		Name = "Subtitle",
		Text = "Ботпен ойын: деңгейді таңда",
		Color = StudKit.COLORS.muted,
		Max = 20,
		Position = UDim2.fromOffset(WINDOW_PAD, 14),
		Size = UDim2.fromOffset(win.W - WINDOW_PAD * 2, 26),
	})
	local buttons = {}
	for i, lv in { { "easy", "Жеңіл", "green" }, { "medium", "Орта", "yellow" }, { "hard", "Қиын", "red" } } do
		buttons[i] = { text = lv[2], theme = lv[3], cb = function()
			onPick(lv[1])
		end }
	end
	buttonGrid(win, s, 52, buttons)
end

-- info: { won, winner, reward = { coins }, note, nextIn, buttons = { {text, theme, cb} } }
function MatchHud:showEnd(info)
	self:hideOverlay()
	self:_stopTimer()
	self.root.Visible = false -- результат в своём окне, HUD под ним не просвечивает
	self._overlayToken += 1
	local token = self._overlayToken

	local buttons = info.buttons
		-- за столом следующая партия начнётся сама, но выйти можно и с экрана результата
		or { { text = "Шығу", theme = "red", cb = function()
			self:_leavePressed()
		end } }

	-- партия с ботом: ещё очки (за партию и всего) и серия побед. info.total — профиль уже после начисления
	local points = info.reward and info.reward.points
	local total = info.total or {}
	local lines = (info.winner and 1 or 0) + 1 + (points and 2 or 0) + (info.nextIn and 1 or 0)
	local s = self:_windowSize()
	local win = StudKit.window(self._gui, {
		Name = "EndScreen",
		W = s.w,
		H = 58 + 16 + lines * s.line + 10 + buttonsHeight(s, #buttons) + 8,
		Title = info.won and "Жеңіс!" or "Ойын бітті",
		Theme = info.won and "yellow" or "blue",
	})
	self._overlay = win.root

	local y = 16
	local function line(text, color)
		local label = StudKit.text(win.body, {
			Text = text,
			Color = color,
			Max = 22,
			Position = UDim2.fromOffset(WINDOW_PAD, y),
			Size = UDim2.fromOffset(win.W - WINDOW_PAD * 2, 28),
		})
		y += s.line
		return label
	end

	if info.winner then
		line("Жеңімпаз: " .. info.winner, WHITE)
	end
	if points then
		line(("Ұпай: +%d · барлығы: %d"):format(points, total.points or points), WHITE)
		line(("Жеңіс сериясы: %d"):format(total.streak or info.reward.streak or 0), WHITE)
	end
	local coins = info.reward and info.reward.coins or 0
	local rewardText = ("Марапат: +%d"):format(coins)
	if points then
		rewardText ..= " монета"
	end
	if info.reward and info.reward.capped then
		rewardText ..= " · күндік шек"
	end
	if info.note then
		rewardText ..= " · " .. info.note
	end
	line(rewardText, GOLD)

	if info.nextIn then
		local countdown = line("", WHITE)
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

	buttonGrid(win, s, y + 10, buttons)
end

-- Закрыть окно, только если открыто именно оно: name = "Menu" | "EndScreen"
function MatchHud:closeOverlay(name)
	if self._overlay and self._overlay.Name == name then
		self:hideOverlay()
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
