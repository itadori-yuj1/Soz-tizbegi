-- Панель лобби: плитки «Дүкен», «Жаттығу» и «Профиль» у левого края и счётчик долларов.
-- В полосе кнопок Roblox ничего нет: холст начинается под ней.
-- Левый край холста уже безопасный (CoreUISafeInsets): вырез камеры учтён при любом повороте.
--   ПК: три плитки столбиком у середины экрана (ниже окна чата Roblox), доллары в левом нижнем углу;
--   телефон и планшет: над джойстиком на три ряда места нет, «Профиль» стоит справа от «Дүкен»,
--   а под ним стрелка. Доллары в самом левом нижнем углу, вровень с плитками;
--   низкое окно на ПК: плитки как на телефоне, доллары под ними.
-- Стрелка ToggleButton сворачивает плитки и доллары (CollapsibleCluster) за левый край, сама остаётся у края.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local StudKit = require(script.Parent.StudKit)

local LobbyBar = {}
LobbyBar.__index = LobbyBar

local make = StudKit.make

-- Всё в px экрана: масштаб окна размеры не раздувает
local LEFT, TOP, BOTTOM = 16, 6, 16
local TILE_MIN, TILE_MAX = 44, 88
local TILE_PHONE, TILE_BASE = 64, 64
local TILE_SHARE = 0.09 -- доля высоты экрана на ПК и планшете, в пределах TILE_BASE..TILE_MAX
local CASH_MIN, CASH_MAX = 36, 52
local CASH_SHARE = 0.05 -- доля высоты экрана, как у плиток
local CASH_ASPECT = 4.2 -- место под иконку и число
local CASH_GAP = 12 -- между колонкой и долларами
-- Сенсорный экран: высота счётчика и отступ снизу. До первого касания над углом стоит джойстик Roblox,
-- просвет под ним 19 px на телефоне и 38 на планшете: на телефоне цифры немного заходят на кольцо,
-- после касания Roblox его прячет.
local CASH_PHONE, CASH_TABLET, CASH_LOW = 28, 40, 4
local STICK_GAP = 12 -- между долларами и джойстиком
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

-- Чистый расчёт в px холста: колонка { x, y, tile, gap }, доллары { cashY, cashW, cashH }
-- (на сенсорном экране вместо cashY отступ снизу cashBottom),
-- стрелка { toggleX, toggleY, toggleW, toggleH } и сдвиг свёрнутого блока { slide }
function LobbyBar.measure(m)
	local h = m.H * m.scale
	local hasStick = m.compact or m.touch
	local floor = hasStick and h - (m.compact and STICK_PHONE or STICK_TABLET) - STICK_GAP or h - BOTTOM
	local gap = m.compact and 8 or 12
	local cash = m.compact and CASH_MIN or math.clamp(h * CASH_SHARE, CASH_MIN, CASH_MAX)

	local tile = m.compact and TILE_PHONE or math.clamp(h * TILE_SHARE, TILE_BASE, TILE_MAX)
	tile = math.clamp((floor - TOP - cash - CASH_GAP - gap) / 2, TILE_MIN, tile)
	local chat = h * CHAT_SHARE + CHAT_BASE
	local grid = hasStick or chat + tile * 3 + gap * 2 + CASH_GAP + cash > floor
	local column = grid and tile * 2 + gap or tile * 3 + gap * 2

	local y = TOP
	if not m.compact then
		y = math.max((h - column) / 2, chat)
		y = math.max(TOP, math.min(y, floor - cash - CASH_GAP - column))
	end
	local cashY = hasStick and y + column + CASH_GAP or floor - cash
	-- стрелка: у столбика напротив середины, в сетке напротив нижнего ряда
	local toggleMid = grid and y + tile * 1.5 + gap or y + column / 2

	local px = 1 / m.scale
	return {
		x = LEFT * px,
		y = y * px,
		tile = tile * px,
		gap = gap * px,
		grid = grid,
		cashY = cashY * px,
		cashW = cash * CASH_ASPECT * px,
		cashH = (m.touch and (m.compact and CASH_PHONE or CASH_TABLET) or cash) * px,
		cashBottom = CASH_LOW * px,
		toggleX = (LEFT + tile + TOGGLE_GAP) * px,
		toggleY = math.max((toggleMid - TOGGLE_H / 2) * px, BANNER_BOTTOM),
		toggleW = TOGGLE_W * px,
		toggleH = TOGGLE_H * px,
		slide = (LEFT + math.max(grid and tile * 2 + gap or tile, cash * CASH_ASPECT) + OFFSCREEN) * px,
	}
end

-- Место плитки. Плитка сжимается и растёт внутри него, поэтому соседи при нажатии не сдвигаются.
local function slot(parent, name)
	return make("Frame", { Name = name, BackgroundTransparency = 1 }, parent)
end

-- callbacks: { onPractice(), onShop(), onProfile(), onToggled() }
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
	self._shopSlot = slot(tiles, "ShopSlot")
	self._practiceSlot = slot(tiles, "PracticeSlot")
	self._profileSlot = slot(tiles, "ProfileSlot")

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
		Icon = Config.PRACTICE_ICON ~= "" and Config.PRACTICE_ICON or StudKit.ICONS.practice,
		OnActivated = guarded(callbacks.onPractice),
	})
	StudKit.tile(self._profileSlot, {
		Name = "Profile",
		Text = "Профиль",
		Theme = "yellow",
		Icon = StudKit.ICONS.player,
		OnActivated = guarded(callbacks.onProfile),
	})
	self._cash, self._count = StudKit.cashCounter(cluster, {})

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
	if r.grid and not self.collapsed then
		self.right = math.max(self.right, r.x + r.tile * 2 + r.gap + 4)
	end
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
	local step = r.tile + r.gap
	self._tiles.Size = UDim2.fromOffset(r.grid and step + r.tile or r.tile, step * (r.grid and 1 or 2) + r.tile)
	for i, s in { self._shopSlot, self._practiceSlot, self._profileSlot } do
		s.Size = UDim2.fromOffset(r.tile, r.tile)
		s.Position = UDim2.fromOffset(0, (i - 1) * step)
	end
	if r.grid then
		self._profileSlot.Position = UDim2.fromOffset(step, 0)
	end
	if m.touch then
		-- место под доллары в колонке остаётся пустым, поэтому плитки не сдвигаются
		self._cash.AnchorPoint = Vector2.new(0, 1)
		self._cash.Position = UDim2.new(0, r.x, 1, -r.cashBottom)
		self._cash.Size = UDim2.fromOffset(r.cashW, r.cashH)
	else
		StudKit.place(self._cash, r.x, r.cashY, r.cashW, r.cashH)
	end
	self._toggleSlot.Size = UDim2.fromOffset(r.toggleW, r.toggleH)
	self:_snap()
end

-- Правый край плиток, стоящих у верха экрана (там же, где баннер), или 0
function LobbyBar:topRight()
	local r = self._r
	if self.collapsed or not r.grid or r.y > BANNER_BOTTOM then
		return 0
	end
	return r.x + r.tile * 2 + r.gap + 4 -- 4: обводка
end

function LobbyBar:setCash(cash)
	self._count.Text = ("%d"):format(cash)
end

-- Счётчик на плитке: name = "shop" | "practice", n = nil или 0 прячет его
function LobbyBar:setBadge(name, n)
	self._badges[name](n)
end

function LobbyBar:setVisible(visible)
	self.root.Visible = visible
end

return LobbyBar
