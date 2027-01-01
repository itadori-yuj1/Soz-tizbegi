-- Экранная казахская клавиатура. Не использует системную: никаких автозамен и проблем с раскладкой,
-- и системная клавиатура телефона никогда не закрывает поле ввода.
-- Набранное слово показывает MatchHud (событие Changed).
-- Использование:
--   local kb = Keyboard.new(canvas)
--   kb.Submitted:Connect(function(text) ... end)
--   kb.Cleared:Connect(function() ... end) -- нажали «Тазарту»: поле пустое, пора убрать ошибку
--   kb:setText("қал") -- «Көмек»: заменить набранное буквами подсказки
--   kb:setPrefix("т") -- буква хода: стоит первой, «Өшіру» и «Тазарту» её не трогают
--   kb:setEnabled(false) -- когда не твой ход
--   local top = kb:layout(metrics) -- верхний край клавиатуры, от него считается поле ввода

local TweenService = game:GetService("TweenService")

local KeySoundPlayer = require(script.Parent.KeySoundPlayer)
local StudKit = require(script.Parent.StudKit)

local Keyboard = {}
Keyboard.__index = Keyboard

-- Верхний ряд: специфические казахские буквы
local ROWS = {
	{ "ә", "і", "ң", "ғ", "ү", "ұ", "қ", "ө", "һ" },
	{ "й", "ц", "у", "к", "е", "н", "г", "ш", "щ", "з", "х", "ъ" },
	{ "ф", "ы", "в", "а", "п", "р", "о", "л", "д", "ж", "э" },
	{ "я", "ч", "с", "м", "и", "т", "ь", "б", "ю" },
}
local KAZAKH_ROW = 1

local MAX_LEN = 24

-- Сетка (docs/MATCH_SCREEN_UI.md, раздел 4): 12 колонок, клавиши одной ширины во всех рядах, размеры в px холста
-- На горизонтальном телефоне рядов 4, а не 5: «Өшіру» с «Тазарту» стоят справа в первом ряду, «Жіберу» в последнем.
local COLUMNS = 12
local MAX_WIDTH = 760 -- на мониторе клавиатура не растягивается на весь экран
local PAD, GAP = 5, 4
local ROOMY = { row = 5, top = 7, bottom = 8 } -- отступы по вертикали
local TIGHT = { row = 4, top = 5, bottom = 5 } -- телефон горизонтально
local KEY_H_PORTRAIT, KEY_H_LANDSCAPE = 48, 44
local COMPACT_KEY_MIN, COMPACT_KEY_MAX = 38, 46
Keyboard.COMPACT_TOP = 126 -- px холста над клавиатурой, которые нужны экрану партии (DuelHud)
local BLEED = 80 -- фон продолжается ниже холста: под полоской «домой» нет щели

local SLIDE = TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local make = StudKit.make

-- Клавиша: прозрачная кнопка на всю ячейку (зазоры тоже нажимаются) и видимая часть внутри неё
local function makeKey(parent, text, theme, big)
	local hit = make("TextButton", { Name = "Key_" .. text, BackgroundTransparency = 1, Text = "", AutoButtonColor = false }, parent)
	local lip = make("Frame", { Name = "Lip", BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0 }, hit)
	StudKit.corner(lip, 5)
	StudKit.gradient(lip, theme.lip)
	local face = make("Frame", {
		Name = "Face",
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 1, -4),
	}, lip)
	StudKit.corner(face, 5)
	StudKit.gradient(face, theme.face)
	local label = StudKit.text(face, {
		Text = text,
		Max = big and 22 or 24,
		Stroke = theme.text,
		Thickness = 1.5,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, big and -16 or 0, 0, 30),
	})
	-- Нажатие двигает только видимую часть: зона касания остаётся на месте
	StudKit.onPress(hit, function(down)
		face.Position = UDim2.fromOffset(0, down and 3 or 0)
	end)
	return { hit = hit, lip = lip, face = face, label = label }
end

function Keyboard.new(parent)
	-- _pending: слово отправлено, ждём ответа сервера; повторная отправка и правка заблокированы
	local self = setmetatable({ _text = "", _prefix = "", _enabled = true, _shown = false, _rows = {}, _pending = false, _pendingToken = 0 }, Keyboard)

	local changed = Instance.new("BindableEvent")
	local submitted = Instance.new("BindableEvent")
	local cleared = Instance.new("BindableEvent")
	self._changedEvent, self._submittedEvent, self._clearedEvent = changed, submitted, cleared
	self.Changed = changed.Event
	self.Submitted = submitted.Event
	self.Cleared = cleared.Event

	local frame = make("Frame", { Name = "KazakhKeyboard", BackgroundTransparency = 1, Active = true, ZIndex = 2 }, parent)
	self.frame = frame
	local back = make("Frame", {
		Name = "Back",
		BackgroundColor3 = Color3.fromRGB(16, 22, 28),
		BackgroundTransparency = 0.12,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 1, BLEED),
		ZIndex = 0,
	}, frame)
	StudKit.stroke(back, StudKit.COLORS.insetStroke, 2.5)

	local function addKey(row, text, theme, columns, onClick)
		local key = makeKey(frame, text, theme, columns > 1)
		key.wide = columns > 1 and columns or nil -- кнопки действий: сколько колонок занимают в нижнем ряду
		key.hit.Activated:Connect(function()
			if self._enabled then
				onClick()
			end
		end)
		table.insert(row, key)
	end

	-- Буквы
	for i, letters in ROWS do
		local row = {}
		for _, letter in letters do
			addKey(row, letter, i == KAZAKH_ROW and StudKit.THEMES.teal or StudKit.THEMES.slate, 1, function()
				KeySoundPlayer.PlayKey()
				self:_append(letter)
			end)
		end
		table.insert(self._rows, row)
	end

	-- Нижний ряд: очистить всё / стереть букву / отправить. «Өшіру» между ними: промах мимо неё не отправит слово
	local actions = {}
	addKey(actions, "Тазарту", StudKit.THEMES.gray, 2, function()
		KeySoundPlayer.PlayBackspace()
		self:clear() -- и пока ждём ответа сервера: поле нужно пустым сразу
		self._clearedEvent:Fire()
	end)
	addKey(actions, "Өшіру", StudKit.THEMES.red, 2, function()
		KeySoundPlayer.PlayBackspace()
		self:_backspace()
	end)
	addKey(actions, "Жіберу", StudKit.THEMES.green, 8, function()
		KeySoundPlayer.PlaySubmit()
		self:_submit()
	end)
	table.insert(self._rows, actions)

	return self
end

-- Чистый расчёт сетки для холста m: ширина клавиатуры, клавиша, высота клавиатуры, отступы
function Keyboard.grid(m)
	local w = math.min(m.W, MAX_WIDTH)
	local keyW = math.floor((w - 2 * PAD - (COLUMNS - 1) * GAP) / COLUMNS)
	local rows = m.compact and #ROWS or #ROWS + 1
	local pad = m.compact and TIGHT or ROOMY
	local fixed = pad.top + (rows - 1) * pad.row + pad.bottom
	local keyH = m.portrait and KEY_H_PORTRAIT or KEY_H_LANDSCAPE
	if m.compact then
		-- высокому телефону достаются клавиши крупнее
		keyH = math.clamp(math.floor((m.H - Keyboard.COMPACT_TOP - fixed) / rows), COMPACT_KEY_MIN, COMPACT_KEY_MAX)
	end
	return w, keyW, keyH, fixed + rows * keyH, pad
end

function Keyboard:layout(m)
	local w, keyW, keyH, h, pad = Keyboard.grid(m)
	local top = m.H - h
	self._openPos = UDim2.fromOffset((m.W - w) / 2, top)
	self._closedPos = UDim2.fromOffset((m.W - w) / 2, m.H + BLEED) -- целиком под краем экрана
	self:_slide(false)
	self.frame.Size = UDim2.fromOffset(w, h)

	local rows = self._rows
	if m.compact then
		local actions = rows[#rows]
		rows = table.clone(rows)
		rows[#rows] = nil
		-- «Тазарту» с краю: рядом с ней только «Өшіру», буквой её не задеть
		for i, extra in { [1] = { actions[2], actions[1] }, [#rows] = { actions[3] } } do
			local free = (COLUMNS - #rows[i]) / #extra
			rows[i] = table.clone(rows[i])
			for _, action in extra do
				action.columns = free -- может быть дробным: 1,5 колонки
				table.insert(rows[i], action)
			end
		end
	end
	for i, row in rows do
		for _, key in row do
			if not key.wide then
				key.columns = 1
			elseif not m.compact then
				key.columns = key.wide
			end
		end
		local columns = 0
		for _, key in row do
			columns += key.columns
		end
		local x = (w - columns * keyW - (columns - 1) * GAP) / 2
		local y = pad.top + (i - 1) * (keyH + pad.row)
		for n, key in row do
			local width = key.columns * keyW + (key.columns - 1) * GAP
			-- крайние клавиши ловят касания до самого края клавиатуры
			local left = n == 1 and 0 or x - GAP / 2
			local right = n == #row and w or x + width + GAP / 2
			key.hit.Position = UDim2.fromOffset(left, y - pad.row / 2)
			key.hit.Size = UDim2.fromOffset(right - left, keyH + pad.row)
			key.lip.Position = UDim2.fromOffset(x - left, pad.row / 2)
			key.lip.Size = UDim2.fromOffset(width, keyH)
			x += width + GAP
		end
	end
	return top
end

function Keyboard:_slide(animate)
	self._slideToken = (self._slideToken or 0) + 1
	local token = self._slideToken
	local goal = self._shown and self._openPos or self._closedPos
	if self._tween then
		self._tween:Cancel() -- экран сменился во время выезда: иначе анимация вернёт клавиатуру на старое место
		self._tween = nil
	end
	if not animate then
		self.frame.Position = goal
		self.frame.Visible = self._shown == true
		return
	end
	self.frame.Visible = true
	local tween = TweenService:Create(self.frame, SLIDE, { Position = goal })
	tween.Completed:Once(function()
		if self._slideToken == token then
			self.frame.Visible = self._shown == true
		end
	end)
	self._tween = tween
	tween:Play()
end

-- Выдвинуть клавиатуру или убрать за нижний край. animate = true: плавно
function Keyboard:setShown(shown, animate)
	if self._shown == shown then
		return
	end
	self._shown = shown
	self:_slide(animate == true)
end

function Keyboard:_refresh()
	self._changedEvent:Fire(self._text)
end

function Keyboard:_append(letter)
	if self._pending or utf8.len(self._text) >= MAX_LEN then
		return
	end
	self._text ..= letter
	self:_refresh()
end

function Keyboard:_backspace()
	if self._pending or #self._text <= #self._prefix then
		return
	end
	local pos = utf8.offset(self._text, -1)
	if pos then
		self._text = self._text:sub(1, pos - 1)
		self:_refresh()
	end
end

-- Сервер может молча отбросить отправку (лимит частоты, ход уже закрыт),
-- поэтому ожидание ответа снимается само через PENDING_TIMEOUT.
local PENDING_TIMEOUT = 1.5

function Keyboard:_submit()
	if self._pending or #self._text <= #self._prefix then
		return -- кроме заданной буквы ничего не набрано
	end
	-- Текст НЕ стираем: при отказе игрок правит слово, а не набирает заново
	self._pending = true
	self._pendingToken += 1
	local token = self._pendingToken
	task.delay(PENDING_TIMEOUT, function()
		if self._pendingToken == token then
			self._pending = false
		end
	end)
	self._submittedEvent:Fire(self._text)
end

-- Ответ сервера на отправку: accepted = true — слово принято (поле очищается),
-- false — отказ (текст остаётся для правки)
function Keyboard:resolve(accepted)
	self._pending = false
	self._pendingToken += 1
	if accepted then
		self:setPrefix("")
	end
end

function Keyboard:getText()
	return self._text
end

-- Сколько букв набрал сам игрок, без заданной
function Keyboard:typed()
	return (utf8.len(self._text) or 0) - (utf8.len(self._prefix) or 0)
end

-- Заменить набранное целиком (буквы подсказки, они начинаются с буквы хода). Сразу можно править, очищать и отправлять
function Keyboard:setText(text)
	self._pending = false
	self._pendingToken += 1
	self._text = text
	self:_refresh()
end

-- Стереть всё, кроме заданной буквы
function Keyboard:clear()
	self:setText(self._prefix)
end

-- Новый ход: в поле только заданная буква. "" — ход чужой или партия закончилась
function Keyboard:setPrefix(letter)
	self._prefix = letter
	self:clear()
end

function Keyboard:setEnabled(enabled)
	self._enabled = enabled
	-- цвет фона умножается на градиент: клавиши тускнеют, но буквы остаются читаемыми
	local tint = enabled and Color3.new(1, 1, 1) or Color3.fromRGB(125, 128, 140)
	for _, row in self._rows do
		for _, key in row do
			key.face.BackgroundColor3 = tint
			key.label.TextTransparency = enabled and 0 or 0.45
		end
	end
end

function Keyboard:destroy()
	self.frame:Destroy()
	self._changedEvent:Destroy()
	self._submittedEvent:Destroy()
	self._clearedEvent:Destroy()
end

return Keyboard
