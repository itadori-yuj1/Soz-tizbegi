-- Всё, что вокруг партии: баннер, «Ботпен ойнау», меню уровней и окно результата.
-- Сам экран партии (и с людьми, и с ботом) — DuelHud. Размеры в px холста (StudKit.screen).

local StudKit = require(script.Parent.StudKit)

local MatchHud = {}
MatchHud.__index = MatchHud

local make = StudKit.make

local WHITE = Color3.new(1, 1, 1)
local GOLD = StudKit.COLORS.gold
local TOP, MARGIN = 8, 12 -- px холста

function MatchHud.new(canvas)
	local self = setmetatable({
		_gui = canvas,
		_overlayToken = 0,
		_onLeave = nil,
		_onBotOffer = nil,
		_compact = false,
		_canvasW = 390,
		_bannerTop = nil,
		_bannerLeft = 0,
		_bannerRight = 0,
		_strip = nil,
	}, MatchHud)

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

	return self
end

function MatchHud:layout(m)
	self._compact, self._canvasW, self._strip = m.compact, m.W, m.strip
	self:_placeBotOffer(m)
	self:_placeBanner()
end

function MatchHud:_placeBanner()
	local strip = self._strip
	if self._compact and not self._bannerTop then
		-- в топбаре: на низком экране под ним баннер лёг бы на окно результата
		local w = math.min(strip.w - 8 - MARGIN, 420)
		StudKit.place(self._bannerFrame, strip.x + strip.w - MARGIN - w, strip.y + (strip.h - 40) / 2, w, 40)
		return
	end
	-- в лобби баннер по центру, но между плитками слева и справа
	local left, right = self._bannerLeft + MARGIN, self._canvasW - self._bannerRight - MARGIN
	local w = math.min(right - left, 420)
	local x = math.max(math.min((self._canvasW - w) / 2, right - w), left)
	StudKit.place(self._bannerFrame, x, self._bannerTop or TOP, w, 48)
end

-- В лобби баннер опускается под полосу кнопок Roblox. left, right: сколько у краёв занято плитками на той же высоте
function MatchHud:setBannerTop(y, left, right)
	self._bannerLeft, self._bannerRight = left or 0, right or 0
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

-- info: { won, winner, reward = { cash }, streak, note, nextIn, buttons = { {text, theme, cb} } }
function MatchHud:showEnd(info)
	self:hideOverlay()
	self._overlayToken += 1
	local token = self._overlayToken

	local buttons = info.buttons
		-- за столом следующая партия начнётся сама, но выйти можно и с экрана результата
		or { { text = "Шығу", theme = "red", cb = function()
			self:_leavePressed()
		end } }

	-- партия с ботом: ещё очки (за партию и всего), info.total — профиль уже после начисления.
	-- Партия с людьми: ещё серия побед (info.streak)
	local points = info.reward and info.reward.points
	local total = info.total or {}
	local lines = (info.winner and 1 or 0) + 1 + (points and 1 or 0) + (info.streak and 1 or 0) + (info.nextIn and 1 or 0)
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
	end
	if info.streak then
		line(("Жеңіс сериясы: %d"):format(info.streak), WHITE)
	end
	local rewardText = ("Марапат: +$%d"):format(info.reward and info.reward.cash or 0)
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

return MatchHud
