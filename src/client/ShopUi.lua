-- Магазин «Дүкен» и инвентарь «Заттар»: слева крупная карточка выбранного звукового пака, справа сетка паков.
-- Кнопки: треугольник (прослушать), «$N» (купить за виртуальные доллары), R$ (за Robux, если у пака есть продукт),
-- «Таңдау» (выбрать). Сам ничего не покупает: вызывает колбэки, а решения принимает сервер.
-- Вкладка «Пасстар» — только вид: пассов у игры ещё нет, кнопки не нажимаются, окон Roblox они не открывают.
-- Инвентарь — те же карточки, но только свои паки и без цен; первая карточка ведёт в магазин.

local KeySoundsConfig =
	require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("KeySoundsConfig"))
local StudKit = require(script.Parent.StudKit)

local ShopUi = {}
ShopUi.__index = ShopUi

local make = StudKit.make
local WHITE = Color3.new(1, 1, 1)
local LEFT = Enum.TextXAlignment.Left

-- px холста
local MARGIN = 8
local MAX_W, MAX_H = 800, 450
local MAX_H_TALL = 600 -- узкое высокое окно
local PAD, GAP = 12, 12
local INNER = 7 -- запас внутри прокрутки: рамка выбранной карточки не обрезается
local BAR = 8 -- толщина полосы прокрутки
local CARD_MIN_W = 128
local CARD_MIN_H, CARD_MAX_H = 128, 190
local BUY_H = 42
local SOON = "Жақында"

local TABS = {
	{ id = "sounds", text = "Дыбыстар" },
	{ id = "passes", text = "Пасстар", icon = StudKit.ICONS.ticket },
}
-- Заглушки: цен и ID нет, пока пассы не заведены
local PASSES = {
	{ "Vip", "VIP", "yellow", StudKit.ICONS.crown },
	{ "Cash", "x2 Ақша", "grass", StudKit.ICONS.cash },
	{ "Wins", "x2 Жеңіс", "sky", StudKit.ICONS.trophy },
	{ "Streak", "x2 Серия", "coral", StudKit.ICONS.fire },
}

-- callbacks: { buyCash(id), buyRobux(id), equip(id), preview(id), openShop(), openPass() }.
-- inventory = true: окно «Заттар»
function ShopUi.new(canvas, callbacks, inventory)
	return setmetatable({
		_canvas = canvas,
		_cb = callbacks,
		_inventory = inventory == true,
		_tab = TABS[1].id,
		_selected = nil, -- Id пака на крупной карточке; nil — выбранный в профиле
		_profile = nil,
		_metrics = nil,
		_window = nil,
		_content = nil,
		_scroll = nil,
		_cash = nil,
	}, ShopUi)
end

function ShopUi:setProfile(profile)
	self._profile = profile
	self:_render()
end

function ShopUi:isOpen()
	return self._window ~= nil
end

function ShopUi:close()
	if self._window then
		self._window.root:Destroy()
		self._window, self._content, self._scroll, self._cash = nil, nil, nil, nil
		self._selected = nil
	end
end

-- Экран изменился: окно зависит от размера, поэтому открытое собирается заново
function ShopUi:layout(m)
	self._metrics = m
	if self._window then
		local selected = self._selected
		self:close()
		self._selected = selected
		self:open()
	end
end

-- tab: вкладка магазина; nil — та, что была открыта последней
function ShopUi:open(tab)
	if self._window then
		self:close()
	end
	self._tab = tab or self._tab
	local m, inventory = self._metrics, self._inventory
	local header = StudKit.sheetHeader(m)
	local win = StudKit.window(self._canvas, {
		Name = inventory and "Inventory" or "Shop",
		W = math.min(m.W - MARGIN * 2, MAX_W),
		H = math.min(m.H - MARGIN * 2, m.portrait and MAX_H_TALL or MAX_H),
		Title = inventory and "Заттар" or "Дүкен",
		TitleW = 110,
		Icon = inventory and StudKit.INVENTORY_ICON_ID or StudKit.ICONS.cart,
		Theme = inventory and "coral" or "rainbow",
		Sheet = header,
		ZIndex = 20,
		OnClose = function()
			self:close()
		end,
	})
	self._window = win

	local right = win.header.x + win.header.w -- правый край свободной части шапки
	if inventory then
		StudKit.text(win.window, {
			Name = "Section",
			Text = "Дыбыстар",
			Color = StudKit.COLORS.gold,
			Max = 22,
			AlignX = Enum.TextXAlignment.Right,
			Position = UDim2.fromOffset(right - 130, header * 0.24),
			Size = UDim2.fromOffset(130, header * 0.52),
			ZIndex = 2,
		})
	else
		local left = win.header.x + 118
		local cashH = header * 0.68
		local cashW = math.min(right - left, cashH * 4)
		local cash, count = StudKit.cashCounter(win.window, { ZIndex = 2 })
		StudKit.place(cash, math.max(left, (win.W - cashW) / 2), (header - cashH) / 2, cashW, cashH)
		self._cash = count
	end
	self:_render()
end

-- ===== детали =====

-- Кнопка без onActivated не нажимается
local function button(parent, name, text, theme, x, y, w, h, onActivated)
	local b = StudKit.button(parent, {
		Name = name,
		Text = text,
		Theme = theme,
		Max = 22,
		ZIndex = 4,
		Round = true,
		OnActivated = onActivated,
	})
	StudKit.place(b, x, y, w, h)
	b.Interactable = onActivated ~= nil
	return b
end

local function caption(parent, text, x, y, w, h, max)
	return StudKit.text(parent, {
		Name = "Title",
		Text = text,
		Max = max,
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(w, h),
		ZIndex = 3,
	})
end

-- Белый кружок с треугольником: прослушать. Треугольник — правая половина повёрнутого квадрата. x, y — центр
local function playButton(parent, x, y, size, onActivated)
	local b = make("TextButton", {
		Name = "Preview",
		AutoButtonColor = true,
		BackgroundColor3 = WHITE,
		BorderSizePixel = 0,
		Text = "",
		ZIndex = 4,
	}, parent)
	StudKit.place(b, x - size / 2, y - size / 2, size, size)
	make("UICorner", { CornerRadius = UDim.new(0.5, 0) }, b)
	StudKit.stroke(b, StudKit.COLORS.sheetEdge, 2.5)
	local clip = make("Frame", {
		Name = "Triangle",
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		Position = UDim2.fromScale(0.37, 0.2),
		Size = UDim2.fromScale(0.36, 0.6),
	}, b)
	make("Frame", {
		BackgroundColor3 = StudKit.COLORS.sheetEdge,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.fromOffset(size * 0.42, size * 0.42),
		Rotation = 45,
	}, clip)
	b.Activated:Connect(onActivated)
end

local function checkMark(parent, x, y, size)
	StudKit.picture(parent, StudKit.ICONS.check, x, y, size, size).ZIndex = 5
end

-- Рамка вокруг карточки: золотая — выбранный звук, белая — открыт слева
local function ring(parent, x, y, w, h, color)
	local f = make("Frame", {
		Name = "Ring",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(x - 4, y - 4),
		Size = UDim2.fromOffset(w + 8, h + 8),
	}, parent)
	StudKit.corner(f, 12)
	StudKit.stroke(f, color, 2.5)
end

local function scroller(self, parent, x, y, w, h, size)
	self._scroll = make("ScrollingFrame", {
		Name = "List",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = BAR,
		ScrollBarImageColor3 = StudKit.COLORS.gold,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ElasticBehavior = Enum.ElasticBehavior.WhenScrollable,
		CanvasSize = UDim2.fromOffset(0, size),
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(w, h),
	}, parent)
	return self._scroll
end

-- ===== звуки =====

-- Подпись, тема и действие главной кнопки пака
function ShopUi:_action(pack)
	local profile = self._profile
	if not profile then
		return "...", "gray"
	elseif profile.equipped == pack.Id then
		return "Таңдалған", "forest"
	elseif profile.owned[pack.Id] then
		return "Таңдау", "grass", function()
			self._cb.equip(pack.Id)
		end
	elseif profile.cash < pack.Price then
		return ("$%d"):format(pack.Price), "gray"
	end
	return ("$%d"):format(pack.Price), "grass", function()
		self._cb.buyCash(pack.Id)
	end
end

-- Крупная карточка выбранного пака. wide: клавиша слева, остальное справа (узкое окно)
function ShopUi:_preview(parent, pack, x, y, w, h, wide)
	local card = StudKit.card(parent, "Preview_" .. pack.Id, "sky", x, y, w, h)
	local text, theme, act = self:_action(pack)
	local owned = self._profile and self._profile.owned[pack.Id]
	local robux = pack.ProductId > 0 and self._profile and not owned

	local left = wide and w * 0.42 or 0
	local bw = w - left - 12
	local by = h - BUY_H - 6
	local nameH = 26
	local artW, artH = wide and left or w, wide and h or by - nameH - 6
	local size = math.min(artW - 36, artH - 12, 130)
	local ax, ay = (artW - size) / 2, (artH - size) / 2 + 3
	StudKit.packKey(card, pack.Id, ax, ay, size)
	playButton(card, ax + size, ay + size * 0.72, math.clamp(size * 0.44, 30, 46), function()
		self._cb.preview(pack.Id)
	end)
	caption(card, pack.Name, left + 6, wide and (by - nameH) / 2 or by - nameH - 4, w - left - 12, nameH, 22)

	if robux then
		bw = (bw - 6) / 2
		button(card, "Robux", "R$", "grass", left + 6 + bw + 6, by, bw, BUY_H, function()
			self._cb.buyRobux(pack.Id)
		end)
	end
	button(card, "Action", text, theme, left + 6, by, bw, BUY_H, act)
	if self._profile and self._profile.equipped == pack.Id then
		checkMark(card, 5, 5, 30)
	end
end

function ShopUi:_packCard(parent, pack, x, y, w, h)
	local equipped = self._profile and self._profile.equipped == pack.Id
	if equipped or self._selected == pack.Id then
		ring(parent, x, y, w, h, equipped and StudKit.COLORS.gold or WHITE)
	end
	local card = StudKit.card(parent, "Card_" .. pack.Id, "sky", x, y, w, h)
	-- вся карточка открывает пак слева, кнопки лежат выше
	local hit = make("TextButton", {
		Name = "Select",
		BackgroundTransparency = 1,
		Text = "",
		Size = UDim2.fromScale(1, 1),
		ZIndex = 3,
	}, card)
	StudKit.onClick(hit, function()
		self._selected = pack.Id
		self:_render()
	end)
	local text, theme, act = self:_action(pack)
	local by = h - 38 - 4
	caption(card, pack.Name, 5, 5, w - (equipped and 30 or 10), 18, 16)
	local size = math.min(by - 34, w - 44)
	local ax, ay = (w - size) / 2 - 8, 26 + (by - 28 - size) / 2
	StudKit.packKey(card, pack.Id, ax, ay, size)
	playButton(card, ax + size + 4, ay + size * 0.66, math.clamp(size * 0.56, 28, 40), function()
		self._cb.preview(pack.Id)
	end)
	button(card, "Action", text, theme, 4, by, w - 8, 38, act)
	if equipped then
		checkMark(card, w - 22, -4, 26)
	end
end

-- Первая карточка инвентаря: путь в магазин
function ShopUi:_moreCard(parent, x, y, w, h)
	local card = StudKit.card(parent, "More", "grass", x, y, w, h)
	local by = h - 38 - 4
	caption(card, "Тағы дыбыстар", 5, 5, w - 10, 18, 16)
	local size = math.min(by - 30, w - 30)
	StudKit.picture(card, StudKit.ICONS.cart, (w - size) / 2, 25 + (by - 27 - size) / 2, size, size)
	button(card, "OpenShop", "Дүкен", "grass", 4, by, w - 8, 38, self._cb.openShop)
end

function ShopUi:_sounds(parent, area)
	local profile = self._profile
	local packs = {}
	for _, pack in KeySoundsConfig.Packs do
		local owned = profile and profile.owned[pack.Id]
		if KeySoundsConfig.isAvailable(pack) and (owned or not self._inventory) then
			table.insert(packs, pack)
		end
	end

	local shown = packs[1]
	local wanted = self._selected or profile and profile.equipped
	for _, pack in packs do
		if pack.Id == wanted then
			shown = pack
		end
	end
	local gx, gy, gw, gh = area.x, area.y, area.w, area.h
	if shown then
		if self._metrics.portrait then
			self:_preview(parent, shown, area.x, area.y, area.w, 150, true)
			gy, gh = area.y + 150 + GAP - INNER, area.h - 150 - GAP + INNER
		else
			local w = math.clamp(area.w * 0.28, 150, 214)
			self:_preview(parent, shown, area.x, area.y, w, math.min(area.h, 300), false)
			gx, gw = area.x + w + GAP - INNER + 4, area.w - w - GAP + INNER - 4
			gy, gh = area.y - INNER, area.h + INNER
		end
	end

	local more = self._inventory and 1 or 0
	local cols = math.clamp((gw - INNER * 2 - BAR + GAP) // (CARD_MIN_W + GAP), 1, 4)
	local cardW = (gw - INNER * 2 - BAR - GAP * (cols - 1)) / cols
	local cardH = math.clamp(gh - INNER * 2, CARD_MIN_H, math.min(CARD_MAX_H, cardW * 1.15))
	local rows = math.ceil((#packs + more) / cols)
	local list = scroller(self, parent, gx, gy, gw, gh, INNER * 2 + rows * (cardH + GAP) - GAP)
	for i = 1, #packs + more do
		local x = INNER + (i - 1) % cols * (cardW + GAP)
		local y = INNER + (i - 1) // cols * (cardH + GAP)
		if i <= more then
			self:_moreCard(list, x, y, cardW, cardH)
		else
			self:_packCard(list, packs[i - more], x, y, cardW, cardH)
		end
	end
end

-- ===== пассы (только вид) =====

function ShopUi:_passes(parent, area)
	local w = area.w - INNER * 2 - BAR
	local cols = w >= 480 and 4 or 2
	local cardW = (w - GAP * (cols - 1)) / cols
	local BANNER, CARD = self._metrics.compact and 66 or 92, 144
	local rows = math.ceil(#PASSES / cols)
	local list =
		scroller(self, parent, area.x, area.y - INNER, area.w, area.h + INNER, INNER * 2 + BANNER + rows * (CARD + GAP))

	local banner = StudKit.card(list, "Season", "violet", INNER, INNER, w, BANNER)
	StudKit.picture(banner, StudKit.ICONS.ticket, 8, 6, BANNER - 12, BANNER - 12)
	local buttonW = math.min(150, w * 0.3)
	local textX = BANNER + 4
	local textW = w - textX - buttonW - 18
	local title = caption(banner, "Сөз жолы", textX, BANNER / 2 - 28, textW, 30, 26)
	title.TextXAlignment, title.TextColor3 = LEFT, StudKit.COLORS.gold
	local note = caption(
		banner,
		"Тегін және премиум сыйлықтар. " .. SOON,
		textX,
		BANNER / 2 + 5,
		textW,
		20,
		16
	)
	note.TextXAlignment = LEFT
	button(banner, "OpenPass", "Ашу", "grass", w - buttonW - 10, (BANNER - 44) / 2, buttonW, 44, self._cb.openPass)

	local y = INNER + BANNER + GAP
	for i, pass in PASSES do
		local x = INNER + (i - 1) % cols * (cardW + GAP)
		local card = StudKit.card(list, "Pass_" .. pass[1], pass[3], x, y + (i - 1) // cols * (CARD + GAP), cardW, CARD)
		caption(card, pass[2], 5, 5, cardW - 10, 22, 20)
		local size = math.min(CARD - 78, cardW - 20)
		StudKit.picture(card, pass[4], (cardW - size) / 2, 30, size, size)
		button(card, "Buy", SOON, "gray", 4, CARD - 42, cardW - 8, 38)
	end
end

-- ===== сборка =====

function ShopUi:_tabs(parent, w, h)
	local tabW = math.min(150, (w - PAD * 2 - GAP) / #TABS)
	for i, tab in TABS do
		local active = tab.id == self._tab
		local x = PAD + (i - 1) * (tabW + GAP)
		if active then
			ring(parent, x, 10, tabW, h, WHITE)
		end
		local face = StudKit.card(parent, "Tab_" .. tab.id, active and "yellow" or "navy", x, 10, tabW, h)
		local size = h - 12
		if tab.icon then
			StudKit.picture(face, tab.icon, 8, 6, size, size)
		else
			StudKit.packKey(face, "default_red", 10, 8, size - 4)
		end
		caption(face, tab.text, size + 14, h * 0.22, tabW - size - 20, h * 0.56, 19)
		local hit = make("TextButton", {
			Name = "Open",
			BackgroundTransparency = 1,
			Text = "",
			Size = UDim2.fromScale(1, 1),
			ZIndex = 4,
		}, face)
		StudKit.onClick(hit, function()
			if self._tab ~= tab.id then
				self._tab, self._scroll = tab.id, nil
				self:_render()
			end
		end)
	end
end

function ShopUi:_render()
	local win = self._window
	if not win then
		return
	end
	if self._cash then
		self._cash.Text = self._profile and ("%d"):format(self._profile.cash) or "..." -- «...» пока профиль грузится
	end
	local scrolled = self._scroll and self._scroll.CanvasPosition -- та же вкладка: место в списке сохраняется
	if self._content then
		self._content:Destroy()
	end
	local content =
		make("Frame", { Name = "Content", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, win.body)
	self._content, self._scroll = content, nil

	local y = PAD + 2
	if not self._inventory then
		local tabH = self._metrics.compact and 36 or 46
		self:_tabs(content, win.W, tabH)
		y = 10 + tabH + GAP + 4
	end
	local area = { x = PAD, y = y, w = win.W - PAD * 2, h = win.H - y - PAD }
	if self._tab == "passes" then
		self:_passes(content, area)
	else
		self:_sounds(content, area)
	end
	if scrolled then
		self._scroll.CanvasPosition = scrolled
	end
end

return ShopUi
