-- HUD партии против бота. Окна (меню, результат) и баннер остаются в MatchHud.
--
-- Верх:  таймер-кольцо, «СӨЗ ТІЗБЕГІ» и чей ход, «X»; ниже по краям карточки сторон с сердцами.
--        На телефоне заголовок прижат вправо к «X»: середина экрана сверху остаётся лицу игрока или бота.
-- «Док»: слева данная буква, по центру слово плитками и строка ответа, справа «Көмек» и «+15 сек».
--        В свой ход док стоит над клавиатурой, в ход бота уезжает наверх и открывает сцену.
-- Размеры в px холста (StudKit.screen). На телефоне верхний ряд стоит в топбаре Roblox (m.strip).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Rules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("KazakhRules"))
local KeySoundPlayer = require(script.Parent.KeySoundPlayer)
local StudKit = require(script.Parent.StudKit)

local DuelHud = {}
DuelHud.__index = DuelHud

local make = StudKit.make
local WHITE = Color3.new(1, 1, 1)
local INK = Color3.fromRGB(28, 34, 44)
local GOLD = StudKit.COLORS.gold
local RED = Color3.fromRGB(255, 96, 104)
local GREEN = Color3.fromRGB(110, 230, 120)
local BLUE = Color3.fromRGB(64, 170, 255)
local HEART_OFF = Color3.fromRGB(70, 74, 84)

local MOVE = TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local POP = TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local LETTER_DELAY = 0.07 -- пауза между буквами слова соперника
local MAX_LETTERS = 24
local TILE_GAP = 4

-- Док: ширина боковых колонок, высота, строка плиток, строка ответа, кнопки, буква
local PHONE = { margin = 12, side = 126, h = 124, tileY = 55, tile = 40, statusY = 98, status = 25, buttonY = 38, buttonH = 41, letterY = 38, caption = 17, badge = 64, card = 34 }
local WIDE = { margin = 12, side = 168, h = 116, tileY = 8, tile = 60, statusY = 78, status = 32, buttonY = 0, buttonH = 54, letterY = 0, caption = 22, badge = 90, card = 48 }
local WIDE_COLUMN = 860

-- ===== детали =====

-- Кольцо из двух половин: градиент обводки поворачивается и прячет пройденную часть
local function ring(parent)
	local root = make("Frame", { Name = "Timer", BackgroundColor3 = StudKit.COLORS.inset, BackgroundTransparency = 0.1, BorderSizePixel = 0 }, parent)
	make("UICorner", { CornerRadius = UDim.new(0.5, 0) }, root)
	StudKit.stroke(root, StudKit.COLORS.insetStroke, 3)
	local halves = {}
	for i = 0, 1 do -- 0: правая половина, 1: левая
		local clip = make("Frame", {
			Name = "Half",
			BackgroundTransparency = 1,
			ClipsDescendants = true,
			Position = UDim2.fromScale(i == 0 and 0.5 or 0, 0),
			Size = UDim2.fromScale(0.5, 1),
		}, root)
		local circle = make("Frame", {
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(i == 0 and 0 or 1, 0.5),
			Size = UDim2.new(2, -10, 1, -10),
		}, clip)
		make("UICorner", { CornerRadius = UDim.new(0.5, 0) }, circle)
		local stroke = StudKit.stroke(circle, WHITE, 5)
		local gradient = make("UIGradient", {
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0),
				NumberSequenceKeypoint.new(0.5, 0),
				NumberSequenceKeypoint.new(0.501, 1),
				NumberSequenceKeypoint.new(1, 1),
			}),
		}, stroke)
		halves[i + 1] = { stroke = stroke, gradient = gradient }
	end
	local label = StudKit.text(root, {
		Name = "Seconds",
		Max = 30,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.7, 0.56),
		ZIndex = 3,
	})
	-- ratio: оставшаяся доля хода, color: цвет дуги
	return root, function(ratio, color, text)
		local angle = math.clamp(ratio, 0, 1) * 360
		halves[1].gradient.Rotation = math.clamp(angle, 0, 180)
		halves[2].gradient.Rotation = math.clamp(angle, 180, 360)
		halves[1].stroke.Color, halves[2].stroke.Color = color, color
		halves[1].stroke.Enabled, halves[2].stroke.Enabled = angle > 0, angle > 180
		root.Visible = text ~= "" -- между ходами таймера нет
		label.Text = text
	end
end

-- Сердце: красный кружок виден, только пока картинка не загрузилась
local function heart(parent, order)
	local holder = make("Frame", { Name = "Heart", BackgroundTransparency = 1, LayoutOrder = order }, parent)
	local dot = make("Frame", {
		Name = "Dot",
		BackgroundColor3 = RED,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.5, 0.5),
	}, holder)
	make("UICorner", { CornerRadius = UDim.new(0.5, 0) }, dot)
	local image = make("ImageLabel", {
		Name = "Image",
		BackgroundTransparency = 1,
		Image = StudKit.ICONS.heart,
		ScaleType = Enum.ScaleType.Fit,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 2,
	}, holder)
	return { holder = holder, dot = dot, image = image }
end

local function setHeart(h, alive)
	h.dot.BackgroundColor3 = alive and RED or HEART_OFF
	h.image.ImageColor3 = alive and WHITE or HEART_OFF
	h.image.ImageTransparency = alive and 0 or 0.35
end

local function setButtonText(b, text)
	b.Shadow.Text, b.Label.Text = text, text
end

-- ===== создание =====

function DuelHud.new(canvas)
	local self = setmetatable({
		_deadline = nil,
		_turnTime = 1,
		_lastTickSecond = nil,
		_typed = "",
		_letter = "",
		_hint = nil, -- { text, length }
		_mine = false, -- сейчас ход игрока
		_lives = {},
		_boosts = { hint = 0, time = 0 },
		_statusToken = 0,
		_wordToken = 0,
		_countToken = 0,
		_onLeave = nil,
		_onBoost = nil,
	}, DuelHud)

	local root = make("Frame", { Name = "DuelHud", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false }, canvas)
	self.root = root

	-- верхний ряд
	self._timer, self._setTimer = ring(root)
	self._title = StudKit.text(root, { Name = "Title", Text = "СӨЗ ТІЗБЕГІ", Color = GOLD, Max = 26 })
	self._turn = StudKit.text(root, { Name = "Turn", Max = 24 })
	self._leave = StudKit.button(root, {
		Name = "Leave",
		Text = "X",
		Theme = "red",
		Max = 28,
		OnActivated = function()
			if self._onLeave then
				self._onLeave()
			end
		end,
	})

	-- карточки сторон: 1 — игрок, 2 — бот
	self._cards = {}
	for i = 1, 2 do
		local card = StudKit.inset(root, { Name = "Seat" .. i })
		local name = make("TextLabel", {
			Name = "PlayerName",
			BackgroundTransparency = 1,
			FontFace = StudKit.FONT,
			TextColor3 = WHITE,
			TextTruncate = Enum.TextTruncate.AtEnd,
			TextXAlignment = Enum.TextXAlignment.Left,
			ZIndex = 2,
		}, card)
		local lives = make("Frame", { Name = "Lives", BackgroundTransparency = 1, ZIndex = 2 }, card)
		make("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			HorizontalAlignment = Enum.HorizontalAlignment.Right,
			VerticalAlignment = Enum.VerticalAlignment.Center,
			SortOrder = Enum.SortOrder.LayoutOrder,
			Padding = UDim.new(0, 2),
		}, lives)
		local glow = StudKit.stroke(card, GOLD, 3)
		glow.Name = "Active"
		glow.Enabled = false
		self._cards[i] = { frame = card, name = name, lives = lives, hearts = {}, glow = glow }
	end

	-- док
	local dock = make("Frame", { Name = "Dock", BackgroundTransparency = 1 }, root)
	self._dock = dock
	self._letterBox = make("Frame", { Name = "GivenLetter", BackgroundTransparency = 1 }, dock)
	self._caption = StudKit.text(self._letterBox, { Name = "Caption", Text = "БЕРІЛГЕН ӘРІП", Max = 18 })
	local badge = make("Frame", { Name = "Badge", BackgroundColor3 = WHITE, BorderSizePixel = 0 }, self._letterBox)
	StudKit.corner(badge, 8)
	StudKit.gradient(badge, StudKit.THEMES.yellow.face)
	StudKit.stroke(badge, StudKit.THEMES.yellow.edge, 3)
	self._badgeFrame = badge
	self._badge = StudKit.text(badge, {
		Name = "Letter",
		Max = 64,
		Thickness = 3,
		Stroke = StudKit.THEMES.yellow.text,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.48),
		Size = UDim2.fromScale(0.9, 0.86),
		ZIndex = 2,
	})

	self._word = make("Frame", { Name = "WordField", BackgroundTransparency = 1 }, dock)
	self._tiles = {}
	for i = 1, MAX_LETTERS do
		local tile = make("Frame", {
			Name = "Tile" .. i,
			BackgroundColor3 = WHITE,
			BorderSizePixel = 0,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Visible = false,
		}, self._word)
		StudKit.corner(tile, 6)
		local stroke = StudKit.stroke(tile, INK, 2)
		local label = make("TextLabel", {
			Name = "Letter",
			BackgroundTransparency = 1,
			FontFace = StudKit.FONT,
			TextColor3 = INK,
			TextScaled = true,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(0.9, 0.82),
		}, tile)
		self._tiles[i] = { frame = tile, label = label, stroke = stroke, scale = make("UIScale", {}, tile) }
	end
	self._caret = make("Frame", {
		Name = "Caret",
		BackgroundColor3 = WHITE,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Visible = false,
	}, self._word)
	StudKit.stroke(self._caret, INK, 1.5)

	self._status = StudKit.text(dock, { Name = "Status", Max = 26 })

	self._boostButtons = {}
	for i, b in { { "hint", "Көмек", "yellow" }, { "time", "+15 сек", "blue" } } do
		local kind = b[1]
		local button = StudKit.button(dock, {
			Name = "Boost_" .. kind,
			Text = b[2],
			Theme = b[3],
			Max = 24,
			OnActivated = function()
				if self._mine and self._boosts[kind] > 0 and self._onBoost then
					self._onBoost(kind)
				end
			end,
		})
		self._boostButtons[i] = { kind = kind, text = b[2], button = button }
	end

	self._conn = RunService.RenderStepped:Connect(function()
		self:_tick()
	end)
	self._setTimer(0, BLUE, "")
	return self
end

-- ===== раскладка =====

-- keyboardTop: верхний край открытой клавиатуры в px холста
function DuelHud:layout(m, keyboardTop)
	self._m, self._keyboardTop = m, keyboardTop
	local g = m.compact and PHONE or WIDE
	self._g = g
	local w = math.min(m.W - g.margin * 2, m.compact and 736 or WIDE_COLUMN)
	local x = (m.W - w) / 2
	self._x, self._w = x, w

	if m.compact then
		-- верхний ряд целиком в топбаре, карточки под ним
		local s = m.strip
		local h = math.min(s.h - 4, 46)
		local y = s.y + (s.h - h) / 2
		local right = s.x + s.w - g.margin
		StudKit.place(self._leave, right - 46, y, 46, h)
		StudKit.place(self._timer, s.x + 8, y, h, h)
		local tx = s.x + 8 + h + 8
		local tw = right - 46 - 8 - tx
		self._title.TextXAlignment, self._turn.TextXAlignment = Enum.TextXAlignment.Right, Enum.TextXAlignment.Right
		StudKit.place(self._title, tx, y, tw, h * 0.42)
		StudKit.place(self._turn, tx, y + h * 0.42, tw, h * 0.58)
		self._topEnd = 2
		StudKit.place(self._cards[1].frame, x, 2, g.side, g.card)
		StudKit.place(self._cards[2].frame, x + w - g.side, 2, g.side, g.card)
	else
		-- заголовок по центру, слева от него таймер; на узком экране карточки уходят под заголовок
		local narrow = w < 800
		local headW = math.min(300, w - 2 * 76)
		local hx = (m.W - headW) / 2
		self._title.TextXAlignment, self._turn.TextXAlignment = Enum.TextXAlignment.Center, Enum.TextXAlignment.Center
		StudKit.place(self._title, hx, 6, headW, 30)
		StudKit.place(self._turn, hx, 38, headW, 28)
		StudKit.place(self._timer, hx - 72, 4, 64, 64)
		StudKit.place(self._leave, m.W - g.margin - 50, 8, 50, 50)
		local cardY = narrow and 78 or 12
		StudKit.place(self._cards[1].frame, x, cardY, g.side, g.card)
		local cx = x + w - g.side
		if not narrow then
			cx = math.min(cx, m.W - g.margin - 50 - 12 - g.side)
		end
		StudKit.place(self._cards[2].frame, cx, cardY, g.side, g.card)
		self._topEnd = narrow and 134 or 78
	end
	for _, card in self._cards do
		self:_layoutCard(card, g)
	end

	-- док: колонки по краям, слово между ними; в узком окне слово занимает свою строку
	self._stacked = w < 600
	local dockH = self._stacked and g.h + 104 or g.h
	self._dock.Size = UDim2.fromOffset(w, dockH)
	local wordX, wordW, dy = g.side + 8, w - 2 * (g.side + 8), 0
	if self._stacked then
		wordX, wordW, dy = 0, w, 120
	end
	StudKit.place(self._letterBox, 0, g.letterY, g.side, g.caption + 3 + g.badge)
	StudKit.place(self._caption, 0, 0, g.side, g.caption)
	StudKit.place(self._badgeFrame, (g.side - g.badge) / 2, g.caption + 3, g.badge, g.badge)
	StudKit.place(self._word, wordX, g.tileY + dy, wordW, g.tile)
	StudKit.place(self._status, wordX, g.statusY + dy, wordW, g.status)
	self._wordW = wordW
	for i, b in self._boostButtons do
		StudKit.place(b.button, w - g.side, g.buttonY + (i - 1) * (g.buttonH + 4), g.side, g.buttonH)
	end
	self._dockH = dockH
	self:_placeDock(false)
	if self._last then
		self:_render(table.unpack(self._last, 1, 3)) -- экран повернули: то же слово в новой раскладке
	end
end

function DuelHud:_layoutCard(card, g)
	local heartSize = g.card - (g.card > 40 and 12 or 14)
	local livesW = 2 * heartSize + 2
	StudKit.place(card.lives, g.side - livesW - 5, 0, livesW, g.card)
	StudKit.place(card.name, 8, 0, g.side - livesW - 16, g.card)
	card.name.TextSize = g.card > 40 and 20 or 14
	for _, h in card.hearts do
		h.holder.Size = UDim2.fromOffset(heartSize, heartSize)
	end
end

function DuelHud:_placeDock(animate)
	if not self._m then
		return
	end
	local y = self._mine and self._keyboardTop - 6 - self._dockH or self._topEnd
	if self._m.compact and self._mine then
		y = self._keyboardTop - 2 - self._dockH
	end
	local goal = UDim2.fromOffset(self._x, y)
	self._dockY = y
	if self._dockTween then
		self._dockTween:Cancel() -- экран сменился во время переезда дока
		self._dockTween = nil
	end
	if animate then
		self._dockTween = TweenService:Create(self._dock, MOVE, { Position = goal })
		self._dockTween:Play()
	else
		self._dock.Position = goal
	end
end

-- Какую часть экрана закрывает интерфейс (для камеры): доли высоты сверху и снизу
function DuelHud:covered()
	local m = self._m
	local above = -m.strip.y -- полоса Roblox над холстом
	local total = m.H + above
	if self._mine then
		-- лицо игрока встаёт в просвет: на ПК между заголовком и доком, на телефоне от верха экрана до плиток
		if m.compact then
			return above * 0.3 / total, (m.H - self._dockY - self._g.tileY) / total
		end
		return (above + self._topEnd) / total, (m.H - self._dockY) / total
	end
	return (above + self._dockY + self._g.statusY + self._g.status) / total, 0
end

-- ===== слово плитками =====

-- cells: { { text, ghost } }, caretAt: после какой плитки стоит курсор (nil — без курсора)
function DuelHud:_render(cells, caretAt, color)
	self._last = { cells, caretAt, color }
	local n = math.min(#cells, MAX_LETTERS)
	local size = math.min(self._g.tile, (self._wordW - 8 - (math.max(n, 1) - 1) * TILE_GAP) / math.max(n, 1))
	local left = (self._wordW - n * size - math.max(n - 1, 0) * TILE_GAP) / 2
	local mid = self._g.tile / 2
	for i, tile in self._tiles do
		local cell = cells[i]
		tile.frame.Visible = cell ~= nil
		if cell then
			tile.frame.Size = UDim2.fromOffset(size, size)
			tile.frame.Position = UDim2.fromOffset(left + (i - 1) * (size + TILE_GAP) + size / 2, mid)
			tile.frame.BackgroundColor3 = color or WHITE
			tile.frame.BackgroundTransparency = cell.ghost and 0.62 or 0
			tile.stroke.Transparency = cell.ghost and 0.5 or 0
			tile.label.TextTransparency = cell.ghost and 0.3 or 0
			tile.label.Text = Rules.upper(cell.text)
			tile.scale.Scale = 1
		end
	end
	self._caretOn = caretAt ~= nil
	self._caret.Visible = self._caretOn
	if caretAt then
		local cx = caretAt == 0 and (n == 0 and self._wordW / 2 or left - 4) or left + caretAt * (size + TILE_GAP) - TILE_GAP / 2
		self._caret.Size = UDim2.fromOffset(3, math.max(size * 0.8, 18))
		self._caret.Position = UDim2.fromOffset(cx, mid)
	end
end

-- Набранное слово и пустые места до конца слова из подсказки: они видны, пока набор с ней совпадает.
-- Сами буквы подсказки уже в поле ввода и в строке под ним (onHint).
function DuelHud:_renderInput()
	if not self._mine then
		return
	end
	local typed = Rules.chars(self._typed)
	local cells = {}
	for i, ch in typed do
		cells[i] = { text = ch }
	end
	local hint = self._hint
	if hint then
		local known = Rules.chars(hint.text)
		local fits = #typed <= hint.length
		for i, ch in typed do
			if known[i] and known[i] ~= ch then
				fits = false
			end
		end
		if fits then
			for i = #typed + 1, hint.length do
				cells[i] = { text = "", ghost = true }
			end
		end
	end
	self:_render(cells, #typed)
end

local function wordCells(word)
	local cells = {}
	for i, ch in Rules.chars(word) do
		cells[i] = { text = ch }
	end
	return cells
end

-- Слово целиком; reveal: буквы появляются по одной
function DuelHud:_showWord(word, color, reveal)
	self._wordToken += 1
	local token = self._wordToken
	local cells = wordCells(word)
	self:_render(cells, nil, color)
	if not reveal then
		return
	end
	for i = 1, #cells do
		self._tiles[i].scale.Scale = 0
	end
	task.spawn(function()
		for i = 1, #cells do
			if self._wordToken ~= token then
				return
			end
			TweenService:Create(self._tiles[i].scale, POP, { Scale = 1 }):Play()
			task.wait(LETTER_DELAY)
		end
	end)
end

-- «...» вместо слова, пока соперник думает
function DuelHud:_showThinking()
	self._wordToken += 1
	local token = self._wordToken
	self:_render({ { text = "•" }, { text = "•" }, { text = "•" } })
	task.spawn(function()
		local step = 0
		while self._wordToken == token and self.root.Visible do
			step = step % 3 + 1
			for i = 1, 3 do
				self._tiles[i].label.TextTransparency = i <= step and 0 or 0.8
			end
			task.wait(0.35)
		end
	end)
end

-- ===== строка ответа =====

-- hold: через столько секунд вернуть обычную подпись хода
function DuelHud:_setStatus(text, color, hold)
	self._statusToken += 1
	local token = self._statusToken
	self._status.Text = text
	self._status.TextColor3 = color or WHITE
	if hold then
		task.delay(hold, function()
			if self._statusToken == token then
				self:_setStatus(self._prompt or "", self._promptColor)
			end
		end)
	end
end

function DuelHud:_setPrompt(text, color)
	self._prompt, self._promptColor = text, color
	self:_setStatus(text, color)
end

-- ===== таймер =====

function DuelHud:_tick()
	if not self.root.Visible then
		return
	end
	if self._caretOn then
		self._caret.Visible = os.clock() % 1 < 0.6
	end
	if not self._deadline then
		return
	end
	local remaining = math.max(0, self._deadline - workspace:GetServerTimeNow())
	local secs = math.ceil(remaining)
	local color = BLUE
	if remaining <= 3 then
		color = RED:Lerp(WHITE, 0.25 + 0.25 * math.sin(os.clock() * 10))
		if secs > 0 and secs ~= self._lastTickSecond then
			self._lastTickSecond = secs
			KeySoundPlayer.PlayTick()
		end
	end
	self._setTimer(remaining / self._turnTime, color, remaining < 10 and ("%.1f"):format(remaining) or tostring(secs))
end

function DuelHud:_stopTimer()
	self._deadline = nil
	self._setTimer(0, BLUE, "")
end

-- ===== стороны и усиления =====

function DuelHud:_setSeats(seats)
	for i, card in self._cards do
		local s = seats[i]
		if not s then
			continue
		end
		card.name.Text = i == 1 and "Сен" or s.name
		for k = #card.hearts + 1, s.lives do
			card.hearts[k] = heart(card.lives, k)
		end
		for k, h in card.hearts do
			setHeart(h, k <= s.lives)
		end
		self._lives[i] = s.lives
		self:_layoutCard(card, self._g)
	end
	self._botName = seats[2] and seats[2].name or ""
end

function DuelHud:_setActive(index)
	for i, card in self._cards do
		card.glow.Enabled = i == index
	end
end

function DuelHud:_refreshBoosts()
	for _, b in self._boostButtons do
		local left = self._boosts[b.kind] or 0
		b.button.Visible = self._mine
		setButtonText(b.button, ("%s ×%d"):format(b.text, left))
		b.button.Face.BackgroundColor3 = left > 0 and WHITE or Color3.fromRGB(110, 110, 118)
		b.button.Label.TextTransparency = left > 0 and 0 or 0.4
	end
end

function DuelHud:setLeaveHandler(fn)
	self._onLeave = fn
end

-- fn(kind): "hint" | "time"
function DuelHud:setBoostHandler(fn)
	self._onBoost = fn
end

-- ===== события партии =====

function DuelHud:_begin(p)
	self.root.Visible = true
	self._typed, self._hint = "", nil
	self._boosts = table.clone(p.boosts or { hint = 0, time = 0 })
	self:_stopTimer()
	self:_setSeats(p.seats)
end

function DuelHud:onStart(p)
	self._mine = false
	self:_begin(p)
	self:_setActive(nil)
	self:_refreshBoosts()
	self:_placeDock(false)
	self._letterBox.Visible = false
	self:_showWord(p.startWord, nil, true)
	self:_setPrompt("Бастапқы сөз", GOLD)
	self._countToken += 1
	local token = self._countToken
	task.spawn(function()
		local total = p.startsIn or 1
		self._turn.Text = "Ойын басталады"
		for t = total, 1, -1 do
			if self._countToken ~= token then
				return
			end
			self._setTimer(t / total, GOLD, tostring(t))
			task.wait(1)
		end
	end)
end

function DuelHud:onTurn(p, mine)
	self._countToken += 1
	self._wordToken += 1
	self._mine = mine
	self._typed, self._hint = "", nil
	self._letter = p.letter
	self._turnTime = math.max(p.turnTime, 1)
	self._deadline = p.deadline
	self._lastTickSecond = nil
	self:_setSeats(p.seats)
	self:_setActive(p.whoIndex)
	self._letterBox.Visible = true
	self._badge.Text = Rules.upper(p.letter)
	self._turn.Text = mine and "Сөз кезегі: Сенде" or "Сөз кезегі: " .. self._botName
	self:_refreshBoosts()
	self:_placeDock(true)
	local letter = Rules.upper(p.letter)
	if mine then
		self:_renderInput()
		if p.fromLetter then
			-- сработало правило: слово заканчивалось на букву, с которой слова не начинаются
			self:_setPrompt(("%s әрпінен сөз басталмайды → %s"):format(Rules.upper(p.fromLetter), letter), GOLD)
		else
			self:_setPrompt(("«%s» әрпінен басталатын сөз жаз"):format(letter))
		end
	else
		self:_showThinking()
		self:_setPrompt(self._botName .. " ойланып жатыр")
	end
end

-- Восстановление по полному снимку сервера
function DuelHud:applyState(p, mine)
	self:_begin(p)
	self:_setActive(p.whoIndex)
	if p.open then
		self:onTurn(p, mine)
	else
		self._mine = false
		self:_refreshBoosts()
		self:_placeDock(false)
		self:_showWord(p.chainTail and p.chainTail[#p.chainTail] or "")
		self:_setPrompt("")
	end
end

-- Текст из клавиатуры
function DuelHud:setInput(text)
	if text == self._typed then
		return
	end
	self._typed = text
	self:_renderInput()
end

function DuelHud:onWord(word, mine)
	self:_stopTimer()
	self._typed = ""
	if mine then
		-- ход закрыт, но док остаётся на месте до хода бота: видно, что слово принято
		self:_showWord(word, GREEN)
		self:_setPrompt("✓ ДҰРЫС!", GREEN)
	else
		self:_showWord(word, nil, true)
		self:_setPrompt(self._botName .. " жауап берді", GOLD)
	end
end

-- «Тазарту»: поле уже пустое, убираем ошибку и места подсказки. Её буквы остаются в строке под полем
function DuelHud:onCleared()
	self._typed, self._hint = "", nil
	self:_renderInput()
	if self._errorToken == self._statusToken then
		self:_setStatus(self._prompt or "", self._promptColor)
	end
end

function DuelHud:onReject(message)
	self:_setStatus("× " .. message, RED, 1.8) -- именно этот крестик: «✕» в шрифте нет
	self._errorToken = self._statusToken
	task.spawn(function()
		for _, dx in { -6, 6, -4, 4, 0 } do
			for _, tile in self._tiles do
				tile.frame.Rotation = dx
			end
			task.wait(0.04)
		end
	end)
end

function DuelHud:onTimeout(index, lives)
	self:_stopTimer()
	self._wordToken += 1
	self:_render({})
	self:_setPrompt("Уақыт бітті", RED)
	self._lives[index] = lives
	local h = self._cards[index] and self._cards[index].hearts[lives + 1]
	if h then
		local scale = h.holder:FindFirstChildOfClass("UIScale") or make("UIScale", {}, h.holder)
		scale.Scale = 1.7
		TweenService:Create(scale, TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		setHeart(h, false)
	end
end

-- «+15 сек» сработало
function DuelHud:onTime(p)
	self._deadline = p.deadline
	self._turnTime = math.max(p.turnTime, 1)
	self._lastTickSecond = nil
	self._boosts.time = p.left
	self:_refreshBoosts()
	self:_setStatus("+15 сек", GREEN, 1.2)
end

-- Подсказка встаёт в поле вместо набранного (клавиатуру меняет GameClient) и до конца хода видна строкой под ним
function DuelHud:onHint(p)
	self._hint = { text = p.text, length = p.length }
	self._typed = p.text
	self._boosts.hint = p.left
	self:_refreshBoosts()
	self:_renderInput()
	local rest = math.max(p.length - #Rules.chars(p.text), 0)
	self:_setPrompt("Көмек: " .. Rules.upper(p.text) .. string.rep("•", rest), GOLD) -- заодно убирает ошибку
end

function DuelHud:hide()
	self._countToken += 1
	self._wordToken += 1
	self:_stopTimer()
	self._mine = false
	self.root.Visible = false
end

return DuelHud
