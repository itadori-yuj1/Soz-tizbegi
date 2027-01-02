-- Окно «Админ»: выдача себе cash для тестов. Создаётся, только когда сервер прислал разрешение (GameClient).
-- Здесь лишь кнопки: права, сумму и частоту проверяет сервер (AdminCash).

local StudKit = require(script.Parent.StudKit)

local AdminPanel = {}
AdminPanel.__index = AdminPanel

local make = StudKit.make

local MARGIN, PAD, GAP = 8, 12, 8
local MAX_W = 460
local CASH_H, BUTTON_H, NOTE_H = 32, 50, 26
local QUICK = { 100, 500, 1000 }
local MAX_DIGITS = 9
local REPLY_TIMEOUT = 3 -- с: столько кнопки ждут ответа сервера
local REASONS = {
	cooldown = "Сәл күте тұрыңыз",
	loading = "Профиль жүктелуде, сәл күтіңіз",
}

-- give(amount): отправить сумму на сервер; max: предел за один вызов, его присылает сервер
function AdminPanel.new(canvas, max, give)
	return setmetatable({
		_canvas = canvas,
		_max = max,
		_give = give,
		_cash = 0,
		_request = 0, -- номер запроса: запоздавший таймер не снимет ожидание следующего
		_waiting = false,
		_metrics = nil,
		_window = nil,
	}, AdminPanel)
end

function AdminPanel:isOpen()
	return self._window ~= nil
end

function AdminPanel:close()
	if self._window then
		self._window.root:Destroy()
		self._window, self._count, self._box, self._note = nil, nil, nil, nil
	end
end

-- Экран изменился: открытое окно собирается заново, введённая сумма остаётся
function AdminPanel:layout(m)
	self._metrics = m
	if self._window then
		local typed = self._box.Text
		self:open()
		self._box.Text = typed
	end
end

function AdminPanel:setProfile(profile)
	self._cash = profile.cash
	if self._window then
		self._count.Text = ("%d"):format(profile.cash)
	end
end

function AdminPanel:_say(text, color)
	if self._window then
		self._note.Text = text
		self._note.TextColor3 = color or StudKit.COLORS.muted
	end
end

function AdminPanel:_limitText()
	return ("1-ден %d-ға дейін бүтін сан"):format(self._max)
end

function AdminPanel:_send(amount)
	if self._waiting then
		return
	end
	if not amount or amount % 1 ~= 0 or amount < 1 or amount > self._max then
		self:_say(self:_limitText(), StudKit.COLORS.danger)
		return
	end
	self._waiting = true
	self._request += 1
	local request = self._request
	self:_say("...")
	self._give(amount)
	task.delay(REPLY_TIMEOUT, function()
		if self._waiting and self._request == request then
			self._waiting = false
			self:_say("Сервер жауап бермеді", StudKit.COLORS.danger)
		end
	end)
end

-- Ответ сервера: { ok, amount, cash, reason }
function AdminPanel:onResult(result)
	self._waiting = false
	if result.ok then
		self:_say(("+$%d"):format(result.amount), StudKit.COLORS.gold)
	else
		self:_say(REASONS[result.reason] or self:_limitText(), StudKit.COLORS.danger)
	end
end

function AdminPanel:open()
	self:close()
	local m = self._metrics
	local headerH = StudKit.sheetHeader(m)
	local win = StudKit.window(self._canvas, {
		Name = "Admin",
		W = math.min(m.W - MARGIN * 2, MAX_W),
		H = headerH + PAD * 2 + CASH_H + BUTTON_H * 2 + NOTE_H + GAP * 3,
		Title = "Админ",
		Icon = StudKit.ICONS.crown,
		Theme = "navy",
		Sheet = headerH,
		ZIndex = 20,
		OnClose = function()
			self:close()
		end,
	})
	self._window = win
	local width = win.W - PAD * 2

	local cash
	cash, self._count = StudKit.cashCounter(win.body, { Text = ("%d"):format(self._cash) })
	cash.Position = UDim2.fromOffset(PAD, PAD)
	cash.Size = UDim2.fromOffset(width, CASH_H)

	local buttonW = (width - GAP * (#QUICK - 1)) / #QUICK
	local y = PAD + CASH_H + GAP
	for i, amount in QUICK do
		local button = StudKit.button(win.body, {
			Name = "Add" .. amount,
			Text = "+" .. amount,
			Theme = "grass",
			Max = 24,
			Round = true,
			OnActivated = function()
				self:_send(amount)
			end,
		})
		StudKit.place(button, PAD + (i - 1) * (buttonW + GAP), y, buttonW, BUTTON_H)
	end

	y += BUTTON_H + GAP
	local boxW = width - buttonW - GAP
	local field = StudKit.inset(win.body, { Name = "Amount" })
	field.Position = UDim2.fromOffset(PAD, y)
	field.Size = UDim2.fromOffset(boxW, BUTTON_H)
	self._box = make("TextBox", {
		Name = "Input",
		BackgroundTransparency = 1,
		ClearTextOnFocus = false,
		FontFace = StudKit.FONT,
		PlaceholderText = "Сома",
		PlaceholderColor3 = StudKit.COLORS.muted,
		Text = "",
		TextColor3 = Color3.new(1, 1, 1),
		TextSize = 22,
		Position = UDim2.fromOffset(10, 0),
		Size = UDim2.new(1, -20, 1, 0),
		ZIndex = 2,
	}, field)
	local box = self._box
	box:GetPropertyChangedSignal("Text"):Connect(function()
		local digits = box.Text:gsub("%D", ""):sub(1, MAX_DIGITS) -- только цифры
		if digits ~= box.Text then
			box.Text = digits
		end
	end)
	local give = StudKit.button(win.body, {
		Name = "Give",
		Text = "Қосу",
		Theme = "sky",
		Max = 24,
		Round = true,
		OnActivated = function()
			self:_send(tonumber(box.Text))
		end,
	})
	StudKit.place(give, PAD + boxW + GAP, y, buttonW, BUTTON_H)

	self._note = StudKit.text(win.body, {
		Name = "Note",
		Text = self:_limitText(),
		Color = StudKit.COLORS.muted,
		Max = 18,
		Position = UDim2.fromOffset(PAD, y + BUTTON_H + GAP),
		Size = UDim2.fromOffset(width, NOTE_H),
	})
end

return AdminPanel
