-- Окно «Сөз жолы»: дорожка сезонного пасса. Открывается из магазина, вкладка «Пасстар».
-- Только вид: уровней, наград и продажи у игры ещё нет, поэтому чисел здесь нет и ни одна кнопка не нажимается.

local StudKit = require(script.Parent.StudKit)

local PassUi = {}
PassUi.__index = PassUi

local make = StudKit.make
local WHITE = Color3.new(1, 1, 1)

-- px холста
local MARGIN = 8
local MAX_W, MAX_H = 740, 400
local PAD, GAP = 12, 8
local LEVELS = 10
local CELL_W = 138
local TOP_H, PILL_H, BAR = 28, 20, 8
local SOON = "Жақында"

local ROWS = {
	{ id = "Free", text = "Тегін", theme = "grass", icon = StudKit.REWARDS_ICON_ID },
	{ id = "Premium", text = "Премиум", theme = "violet", icon = StudKit.ICONS.lock },
}

function PassUi.new(canvas)
	return setmetatable({ _canvas = canvas, _metrics = nil, _window = nil }, PassUi)
end

function PassUi:isOpen()
	return self._window ~= nil
end

function PassUi:close()
	if self._window then
		self._window.root:Destroy()
		self._window = nil
	end
end

-- Экран изменился: открытое окно собирается заново
function PassUi:layout(m)
	self._metrics = m
	if self._window then
		self:open()
	end
end

local function pill(parent, name, text, color, x, y, w, h)
	local f = make("Frame", {
		Name = name,
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(w, h),
	}, parent)
	StudKit.corner(f, 8)
	StudKit.stroke(f, StudKit.COLORS.sheetEdge, 2)
	StudKit.text(
		f,
		{ Text = text, Max = 18, Position = UDim2.fromScale(0.04, 0.12), Size = UDim2.fromScale(0.92, 0.76) }
	)
end

local function cell(parent, row, x, y, w, h)
	local card = StudKit.card(parent, row.id, row.theme, x, y, w, h)
	local size = math.min(h - 8, w * 0.4)
	StudKit.picture(card, StudKit.ICONS.chest, 4, (h - size) / 2, size, size)
	StudKit.picture(card, StudKit.ICONS.lock, size - 10, h - 21, 18, 18).ZIndex = 3
	local textX = size + 10
	StudKit.text(card, {
		Name = "Prize",
		Text = "?",
		Color = StudKit.COLORS.gold,
		Max = 24,
		Position = UDim2.fromOffset(textX, 2),
		Size = UDim2.fromOffset(w - textX - 4, h * 0.46),
		ZIndex = 3,
	})
	pill(card, "Status", "Жабық", Color3.fromRGB(112, 106, 124), textX, h * 0.56, w - textX - 6, h * 0.36)
end

function PassUi:open()
	self:close()
	local m = self._metrics
	local win = StudKit.window(self._canvas, {
		Name = "Pass",
		W = math.min(m.W - MARGIN * 2, MAX_W),
		H = math.min(m.H - MARGIN * 2, MAX_H),
		Title = "Сөз жолы",
		Icon = StudKit.ICONS.ticket,
		Theme = "yellow",
		Sheet = StudKit.sheetHeader(m),
		ZIndex = 20,
		OnClose = function()
			self:close()
		end,
	})
	self._window = win
	local body, w = win.body, win.W - PAD * 2

	-- уровень, полоса опыта, срок сезона
	local levelW, seasonW = 96, math.min(190, w * 0.34)
	pill(body, "Level", "0-деңгей", Color3.fromRGB(246, 190, 50), PAD, PAD, levelW, TOP_H)
	pill(
		body,
		"Progress",
		"0",
		StudKit.COLORS.sheetEdge,
		PAD + levelW + GAP,
		PAD,
		w - levelW - seasonW - GAP * 2,
		TOP_H
	)
	StudKit.text(body, {
		Name = "Season",
		Text = "Маусым: жақында",
		Color = StudKit.COLORS.muted,
		Max = 20,
		AlignX = Enum.TextXAlignment.Right,
		Position = UDim2.fromOffset(PAD + w - seasonW, PAD + 3),
		Size = UDim2.fromOffset(seasonW, TOP_H - 6),
	})

	-- две дорожки: названия стоят на месте, уровни листаются вбок
	local footerH = m.compact and 42 or 50
	local y = PAD + TOP_H + GAP
	local trackH = win.H - y - footerH - PAD - GAP
	local rowH = (trackH - PILL_H - GAP * 2 - BAR - 6) / #ROWS
	local headW = m.portrait and 84 or 96
	local list = make("ScrollingFrame", {
		Name = "Track",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = BAR,
		ScrollBarImageColor3 = WHITE,
		ScrollingDirection = Enum.ScrollingDirection.X,
		ElasticBehavior = Enum.ElasticBehavior.WhenScrollable,
		CanvasSize = UDim2.fromOffset(4 + LEVELS * (CELL_W + GAP), 0),
		Position = UDim2.fromOffset(PAD + headW + GAP, y),
		Size = UDim2.fromOffset(w - headW - GAP, trackH),
	}, body)
	for level = 1, LEVELS do
		local x = 4 + (level - 1) * (CELL_W + GAP)
		pill(
			list,
			"Level" .. level,
			("%d-деңгей"):format(level),
			StudKit.COLORS.sheetEdge,
			x + 24,
			2,
			CELL_W - 48,
			PILL_H - 2
		)
	end
	for i, row in ROWS do
		local top = PILL_H + GAP + (i - 1) * (rowH + GAP)
		local head = StudKit.card(body, row.id, row.theme, PAD, y + top, headW, rowH)
		local size = math.min(rowH * 0.56, 44)
		StudKit.picture(head, row.icon, (headW - size) / 2, 3, size, size)
		StudKit.text(head, {
			Name = "Title",
			Text = row.text,
			Max = 18,
			Position = UDim2.fromOffset(4, rowH * 0.6),
			Size = UDim2.fromOffset(headW - 8, rowH * 0.34),
			ZIndex = 3,
		})
		for level = 1, LEVELS do
			cell(list, row, 4 + (level - 1) * (CELL_W + GAP), top, CELL_W, rowH)
		end
	end

	-- подписи честные: покупки и выдачи ещё нет
	local buttons = { { "Levels", "+5 деңгей" }, { "Premium", "Премиум алу" }, { "Claim", SOON } }
	local bw = (w - GAP * (#buttons - 1)) / #buttons
	for i, b in buttons do
		local made = StudKit.button(body, { Name = b[1], Text = b[2], Theme = "gray", Max = 20, Round = true })
		StudKit.place(made, PAD + (i - 1) * (bw + GAP), win.H - PAD - footerH, bw, footerH)
		made.Interactable = false
	end
end

return PassUi
