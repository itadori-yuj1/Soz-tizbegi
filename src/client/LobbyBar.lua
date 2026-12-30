-- Панель лобби: колонка плиток «Дүкен» и «Жаттығу» у левого края и счётчик монет под ней.
-- В полосе кнопок Roblox ничего нет: холст начинается под ней.
-- Левый край холста уже безопасный (CoreUISafeInsets): вырез камеры учтён при любом повороте.
--   телефон горизонтально: колонка сразу под полосой, монеты между колонкой и джойстиком;
--   планшет: колонка у середины экрана, монеты под ней, выше джойстика;
--   ПК: колонка у середины экрана (ниже окна чата Roblox), монеты в левом нижнем углу.
-- Стрелка ToggleButton сворачивает плитки и монеты (CollapsibleCluster) за левый край, сама остаётся у края.

local TweenService = game:GetService("TweenService")

local StudKit = require(script.Parent.StudKit)

local LobbyBar = {}
LobbyBar.__index = LobbyBar

local make = StudKit.make

-- Всё в px экрана: масштаб окна размеры не раздувает
local LEFT, TOP, BOTTOM = 16, 6, 16
local TILE_MIN, TILE_MAX = 44, 88
local TILE_PHONE, TILE_BASE = 64, 64
local TILE_SHARE = 0.09 -- доля высоты экрана на ПК и планшете, в пределах TILE_BASE..TILE_MAX
local COIN_MIN, COIN_MAX = 36, 52
local COIN_SHARE = 0.05 -- доля высоты экрана, как у плиток
local COIN_ASPECT = 4.2 -- место под иконку и число
local COIN_GAP = 12 -- между колонкой и монетами
local STICK_GAP = 12 -- между монетами и джойстиком
-- Верх джойстика Roblox от нижнего края экрана: телефон и планшет (замерено в эмуляторе)
local STICK_PHONE, STICK_TABLET = 93, 186
-- Низ окна чата Roblox от верха холста: доля высоты + постоянная часть (замерено на ПК)
local CHAT_SHARE, CHAT_BASE = 0.25, 78
local TOGGLE_W, TOGGLE_H = 40, 48
local TOGGLE_GAP = 11 -- между плитками и стрелкой
local BANNER_BOTTOM = 60 -- px холста: ниже баннера лобби, на узком телефоне он доходит до стрелки
local OFFSCREEN = 90 -- запас сдвига: холст начинается правее выреза камеры
local FOLD = TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local TILES_GUARD = 0.4 -- с после стрелки: плитка приезжает под палец, двойной тап не должен её нажать

-- Чистый расчёт в px холста: колонка { x, y, tile, gap }, монеты { coinY, coinW, coinH },
-- стрелка { toggleX, toggleY, toggleW, toggleH } и сдвиг свёрнутого блока { slide }
function LobbyBar.measure(m)
	local h = m.H * m.scale
	local hasStick = m.compact or m.touch
	local floor = hasStick and h - (m.compact and STICK_PHONE or STICK_TABLET) - STICK_GAP or h - BOTTOM
	local gap = m.compact and 8 or 12
	local coin = m.compact and COIN_MIN or math.clamp(h * COIN_SHARE, COIN_MIN, COIN_MAX)

	local tile = m.compact and TILE_PHONE or math.clamp(h * TILE_SHARE, TILE_BASE, TILE_MAX)
	tile = math.clamp((floor - TOP - coin - COIN_GAP - gap) / 2, TILE_MIN, tile)
	local column = tile * 2 + gap

	local y = TOP
	if not m.compact then
		y = math.max((h - column) / 2, h * CHAT_SHARE + CHAT_BASE)
		y = math.max(TOP, math.min(y, floor - coin - COIN_GAP - column))
	end
	local coinY = hasStick and y + column + COIN_GAP or floor - coin

	local px = 1 / m.scale
	return {
		x = LEFT * px,
		y = y * px,
		tile = tile * px,
		gap = gap * px,
		coinY = coinY * px,
		coinW = coin * COIN_ASPECT * px,
		coinH = coin * px,
		toggleX = (LEFT + tile + TOGGLE_GAP) * px,
		toggleY = math.max((y + (column - TOGGLE_H) / 2) * px, BANNER_BOTTOM),
		toggleW = TOGGLE_W * px,
		toggleH = TOGGLE_H * px,
		slide = (LEFT + math.max(tile, coin * COIN_ASPECT) + OFFSCREEN) * px,
	}
end

-- Ячейка столбика. Плитка сжимается и растёт внутри неё, поэтому соседи при нажатии не сдвигаются.
local function slot(parent, name, order)
	return make("Frame", { Name = name, BackgroundTransparency = 1, LayoutOrder = order }, parent)
end

-- callbacks: { onPractice(), onShop(), onToggled() }
function LobbyBar.new(canvas, callbacks)
	local root = make("Frame", {
		Name = "LobbyBar",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 3,
	}, canvas)
	local cluster = make("Frame", {
		Name = "CollapsibleCluster",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
	}, root)
	local tiles = make("Frame", { Name = "Tiles", BackgroundTransparency = 1 }, cluster)

	-- right: правее этой линии блок не мешает
	local self = setmetatable({
		root = root,
		right = 0,
		collapsed = false,
		isTweening = false,
		_cluster = cluster,
		_tiles = tiles,
		_badges = {},
		_tweens = {},
		_tilesReadyAt = 0,
		_onToggled = callbacks.onToggled,
	}, LobbyBar)
	self._list = make("UIListLayout", {
		FillDirection = Enum.FillDirection.Vertical,
		HorizontalAlignment = Enum.HorizontalAlignment.Left,
		VerticalAlignment = Enum.VerticalAlignment.Top,
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, tiles)
	self._shopSlot = slot(tiles, "ShopSlot", 1)
	self._practiceSlot = slot(tiles, "PracticeSlot", 2)

	local function guarded(fn)
		return function()
			if os.clock() >= self._tilesReadyAt then
				fn()
			end
		end
	end

	local _
	_, self._badges.shop = StudKit.tile(self._shopSlot, {
		Name = "Shop",
		Text = "Дүкен",
		Theme = "green",
		Icon = StudKit.ICONS.cart,
		OnActivated = guarded(callbacks.onShop),
	})
	_, self._badges.practice = StudKit.tile(self._practiceSlot, {
		Name = "Practice",
		Text = "Жаттығу",
		Theme = "blue",
		Icon = StudKit.ICONS.practice,
		OnActivated = guarded(callbacks.onPractice),
	})
	self._coins, self._count = StudKit.coinCounter(cluster, {})

	self._toggleSlot = make("Frame", { Name = "ToggleSlot", BackgroundTransparency = 1, ZIndex = 2 }, root)
	_, self._arrow = StudKit.arrowButton(self._toggleSlot, {
		Name = "ToggleButton",
		OnActivated = function()
			self:setCollapsed(not self.collapsed)
		end,
	})
	return self
end

-- Куда приходят блок, стрелка и её поворот в текущем состоянии
function LobbyBar:_goals()
	local r, folded = self._r, self.collapsed
	return {
		{ self._cluster, { Position = UDim2.fromOffset(folded and -r.slide or 0, 0) } },
		{ self._toggleSlot, { Position = UDim2.fromOffset(folded and r.x or r.toggleX, r.toggleY) } },
		{ self._arrow, { Rotation = folded and 180 or 0 } },
	}
end

function LobbyBar:_updateRight()
	local r = self._r
	self.right = (self.collapsed and r.x or r.toggleX) + r.toggleW + 3 -- 3: обводка
end

-- Свернуть или вернуть блок. Пока идёт анимация, новые нажатия не принимаются.
function LobbyBar:setCollapsed(collapsed)
	if self.isTweening or collapsed == self.collapsed then
		return
	end
	self.isTweening = true
	self._tilesReadyAt = os.clock() + TILES_GUARD
	self.collapsed = collapsed
	self._cluster.Visible = true
	self:_updateRight()

	self._tweens = {}
	for i, goal in self:_goals() do
		self._tweens[i] = TweenService:Create(goal[1], FOLD, goal[2])
	end
	self._tweens[1].Completed:Once(function(state)
		if state == Enum.PlaybackState.Completed then -- при отмене всё уже расставил layout
			self._cluster.Visible = not self.collapsed
			self.isTweening = false
		end
	end)
	for _, tween in self._tweens do
		tween:Play()
	end
	if self._onToggled then
		self._onToggled()
	end
end

-- Экран повернули или изменили размер: анимация обрывается, блок сразу встаёт на место
function LobbyBar:_snap()
	for _, tween in self._tweens do
		tween:Cancel()
	end
	self._tweens = {}
	self.isTweening = false
	for _, goal in self:_goals() do
		for name, value in goal[2] do
			goal[1][name] = value
		end
	end
	self._cluster.Visible = not self.collapsed
	self:_updateRight()
end

function LobbyBar:layout(m)
	local r = LobbyBar.measure(m)
	self._r = r
	self._tiles.Position = UDim2.fromOffset(r.x, r.y)
	self._tiles.Size = UDim2.fromOffset(r.tile, r.tile * 2 + r.gap)
	self._list.Padding = UDim.new(0, r.gap)
	self._shopSlot.Size = UDim2.fromOffset(r.tile, r.tile)
	self._practiceSlot.Size = UDim2.fromOffset(r.tile, r.tile)
	StudKit.place(self._coins, r.x, r.coinY, r.coinW, r.coinH)
	self._toggleSlot.Size = UDim2.fromOffset(r.toggleW, r.toggleH)
	self:_snap()
end

function LobbyBar:setCoins(coins)
	self._count.Text = ("%d"):format(coins)
end

-- Счётчик на плитке: name = "shop" | "practice", n = nil или 0 прячет его
function LobbyBar:setBadge(name, n)
	self._badges[name](n)
end

function LobbyBar:setVisible(visible)
	self.root.Visible = visible
end

return LobbyBar
