-- Кнопки лобби по трём зонам и счётчик долларов:
--   слева — меню 2×2 («Дүкен», «Шақыру», «Жаттығу», «Рейтинг»), под ним доллары в нижнем углу;
--   внизу по центру — док: «Профиль» и «Заттар»;
--   справа — стопка у края: «Сыйлық».
-- В полосе кнопок Roblox ничего нет: холст начинается под ней.
-- Края холста уже безопасные (CoreUISafeInsets): вырез камеры учтён при любом повороте.
--   ПК: меню у середины экрана (ниже окна чата Roblox), правая стопка ниже списка игроков Roblox;
--   телефон: меню у середины экрана, но выше джойстика, правая стопка прямо над кнопкой прыжка.
-- Две стрелки сворачивают блоки за свой край, сами остаются у края: ToggleButton — меню и доллары
-- (CollapsibleCluster), RailToggleButton — правую стопку (RailCluster). Пока стопка свёрнута, её счётчик
-- показывает стрелка. Док на месте всегда. У админа правее дока ещё плитка «Админ» (addAdmin).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local StudKit = require(script.Parent.StudKit)

local LobbyBar = {}
LobbyBar.__index = LobbyBar

local make = StudKit.make

-- Всё в px экрана: масштаб окна размеры не раздувает
local LEFT, TOP, BOTTOM = 16, 6, 16
local DOCK_PHONE = 6 -- отступ дока от низа на телефоне
local MENU_LIFT = 12 -- на телефоне меню ещё выше над джойстиком, чем правая стопка над прыжком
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
-- Низ списка игроков Roblox: он справа вверху и растёт до половины экрана
local PLAYERS_SHARE, PLAYERS_BASE = 0.5, 40
local JUMP_TABLET = 232 -- верх кнопки прыжка Roblox от нижнего края планшета (TouchJump)
local TOGGLE_W, TOGGLE_H = 40, 48
local TOGGLE_GAP, TOGGLE_GAP_PHONE = 11, 20 -- между меню и стрелкой
local BANNER_BOTTOM = 60 -- px холста: ниже баннера лобби, на узком телефоне он доходит до стрелки
local OFFSCREEN = 90 -- запас сдвига: холст начинается правее выреза камеры
local FOLD = TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local TILES_GUARD = 0.4 -- с после стрелки: плитка приезжает под палец, двойной тап не должен её нажать

-- Чистый расчёт в px холста: плитка { tile, gap }, меню { x, y, span }, док { dockX, dockY },
-- правая стопка { railX, railY }, доллары { cashY, cashW, cashH }
-- (на сенсорном экране вместо cashY отступ снизу cashBottom),
-- стрелки { toggleW, toggleH }: левая { toggleX, toggleY }, правая { railToggleX, railToggleY }, свёрнутая
-- правая стоит в railEdgeX. Сдвиг свёрнутых блоков { slide, railSlide }
function LobbyBar.measure(m)
	local w, h = m.W * m.scale, m.H * m.scale
	local hasStick = m.compact or m.touch
	local phone = m.compact and m.touch
	local floor = hasStick and h - (m.compact and STICK_PHONE or STICK_TABLET) - STICK_GAP or h - BOTTOM
	local gap = m.compact and 8 or 12
	local cash = m.compact and CASH_MIN or math.clamp(h * CASH_SHARE, CASH_MIN, CASH_MAX)

	local tile = m.compact and TILE_PHONE or math.clamp(h * TILE_SHARE, TILE_BASE, TILE_MAX)
	tile = math.clamp((floor - TOP - cash - CASH_GAP - gap) / 2, TILE_MIN, tile)
	local span = tile * 2 + gap -- сторона меню и ширина дока

	local dockX, dockY = (w - span) / 2, h - (phone and DOCK_PHONE or BOTTOM) - tile
	local menuFloor = floor - cash - CASH_GAP
	if not hasStick and dockX < LEFT + span + TOGGLE_GAP + TOGGLE_W + gap then
		dockY = menuFloor - tile -- узкое окно на ПК: док над долларами, меню над доком
		menuFloor = dockY - CASH_GAP
	end

	local toggleGap = phone and TOGGLE_GAP_PHONE or TOGGLE_GAP
	local y, railY = TOP, TOP
	if phone then
		-- доллары в углу под джойстиком, место под них не нужно. Прыжок Roblox чуть ниже верха джойстика
		y = math.max(TOP, math.min((h - span) / 2, floor - MENU_LIFT - span))
		railY = floor - tile
	elseif not m.compact then
		y = math.max((h - span) / 2, h * CHAT_SHARE + CHAT_BASE)
		y = math.max(TOP, math.min(y, menuFloor - span))
		railY = math.min(h * PLAYERS_SHARE + PLAYERS_BASE, h - (m.touch and JUMP_TABLET or BOTTOM) - gap - tile)
	end
	local cashY = hasStick and y + span + CASH_GAP or floor - cash

	local px = 1 / m.scale
	return {
		x = LEFT * px,
		y = y * px,
		tile = tile * px,
		gap = gap * px,
		span = span * px,
		dockX = dockX * px,
		dockY = dockY * px,
		railX = (w - LEFT - tile) * px,
		railY = railY * px,
		cashY = cashY * px,
		cashW = cash * CASH_ASPECT * px,
		cashH = (m.touch and (m.compact and CASH_PHONE or CASH_TABLET) or cash) * px,
		cashBottom = CASH_LOW * px,
		toggleX = (LEFT + span + toggleGap) * px,
		toggleY = math.max((y + span - (tile + TOGGLE_H) / 2) * px, BANNER_BOTTOM),
		toggleW = TOGGLE_W * px,
		toggleH = TOGGLE_H * px,
		slide = (LEFT + math.max(span, cash * CASH_ASPECT) + OFFSCREEN) * px,
		railToggleX = (w - LEFT - tile - toggleGap - TOGGLE_W) * px,
		railToggleY = (railY + (tile - TOGGLE_H) / 2) * px,
		railEdgeX = (w - LEFT - TOGGLE_W) * px,
		railSlide = (LEFT + tile + OFFSCREEN) * px,
	}
end

-- Место плитки. Плитка сжимается и растёт внутри него, поэтому соседи при нажатии не сдвигаются.
local function slot(parent, name)
	return make("Frame", { Name = name, BackgroundTransparency = 1 }, parent)
end

-- callbacks: { onShop(), onPractice(), onProfile(), onInventory(), onDaily(), onRating(), onInvite(), onToggled() }
function LobbyBar.new(canvas, callbacks)
	local root = make("Frame", {
		Name = "LobbyBar",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 3,
	}, canvas)
	local function cluster(name)
		return make("Frame", { Name = name, BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, root)
	end
	local menuCluster, railCluster = cluster("CollapsibleCluster"), cluster("RailCluster")

	-- Зона плиток: cols — сколько в ряду, дальше следующий ряд
	local function zone(parent, name, cols)
		return { frame = make("Frame", { Name = name, BackgroundTransparency = 1 }, parent), cols = cols, slots = {} }
	end
	local menu, dock, rail = zone(menuCluster, "Tiles", 2), zone(root, "Dock", 2), zone(railCluster, "Rail", 1)

	-- right: правее этой линии левый блок не мешает
	local self = setmetatable({
		root = root,
		right = 0,
		_menu = menu,
		_dock = dock,
		_rail = rail,
		_badges = {},
		_railCounts = {}, -- [имя плитки] = число на ней, только правая стопка
		_tilesReadyAt = 0,
		_onToggled = callbacks.onToggled,
	}, LobbyBar)

	local function addTile(area, name, text, theme, icon, onActivated)
		local frame = slot(area.frame, name .. "Slot")
		table.insert(area.slots, frame)
		local _, setBadge = StudKit.tile(frame, {
			Name = name,
			Text = text,
			Theme = theme,
			Icon = icon,
			OnActivated = function()
				if os.clock() >= self._tilesReadyAt then
					onActivated()
				end
			end,
		})
		self._badges[name] = setBadge
		if area == rail then
			self._railCounts[name] = 0
		end
	end
	local practiceIcon = Config.PRACTICE_ICON ~= "" and Config.PRACTICE_ICON or StudKit.ICONS.practice
	addTile(menu, "Shop", "Дүкен", "green", StudKit.ICONS.cart, callbacks.onShop)
	addTile(menu, "Invite", "Шақыру", "blue", StudKit.INVITE_ICON_ID, callbacks.onInvite)
	addTile(menu, "Practice", "Жаттығу", "blue", practiceIcon, callbacks.onPractice)
	addTile(menu, "Rating", "Рейтинг", "red", StudKit.RATING_ICON_ID, callbacks.onRating)
	addTile(dock, "Profile", "Профиль", "yellow", StudKit.ICONS.player, callbacks.onProfile)
	addTile(dock, "Inventory", "Заттар", "teal", StudKit.INVENTORY_ICON_ID, callbacks.onInventory)
	addTile(rail, "Daily", "Сыйлық", "purple", StudKit.REWARDS_ICON_ID, callbacks.onDaily)
	self._cash, self._count = StudKit.cashCounter(menuCluster, {})

	-- Сторона: блок, его стрелка и то, свёрнут ли он
	local function side(block, slotName, buttonName)
		local this = { cluster = block, collapsed = false, tweening = false, tweens = {} }
		this.toggle = make("Frame", { Name = slotName, BackgroundTransparency = 1, ZIndex = 2 }, root)
		local _
		_, this.arrow, this.setBadge = StudKit.arrowButton(this.toggle, {
			Name = buttonName,
			OnActivated = function()
				self:_setCollapsed(this, not this.collapsed)
			end,
		})
		return this
	end
	self._left = side(menuCluster, "ToggleSlot", "ToggleButton")
	self._right = side(railCluster, "RailToggleSlot", "RailToggleButton")
	return self
end

-- Плитка «Админ» правее дока: есть только у админа, остальные плитки из-за неё не сдвигаются
function LobbyBar:addAdmin(onActivated)
	if self._admin then
		return
	end
	self._admin = slot(self.root, "AdminSlot")
	StudKit.tile(self._admin, {
		Name = "Admin",
		Text = "Админ",
		Theme = "gray",
		Icon = StudKit.ICONS.crown,
		OnActivated = onActivated,
	})
	self:_placeAdmin()
end

function LobbyBar:_placeAdmin()
	local r = self._r
	if self._admin and r then
		self._admin.Position = UDim2.fromOffset(r.dockX + r.span + r.gap, r.dockY)
		self._admin.Size = UDim2.fromOffset(r.tile, r.tile)
	end
end

-- Куда приходят блок, стрелка и её поворот в текущем состоянии
function LobbyBar:_goals(side)
	local r, folded = self._r, side.collapsed
	local shift, x, y, rotation
	if side == self._left then
		shift, x, y = folded and -r.slide or 0, folded and r.x or r.toggleX, r.toggleY
		rotation = folded and 180 or 0
	else
		shift, x, y = folded and r.railSlide or 0, folded and r.railEdgeX or r.railToggleX, r.railToggleY
		rotation = folded and 0 or 180
	end
	return {
		{ side.cluster, { Position = UDim2.fromOffset(shift, 0) } },
		{ side.toggle, { Position = UDim2.fromOffset(x, y) } },
		{ side.arrow, { Rotation = rotation } },
	}
end

-- Всё, что зависит от свёрнутых блоков: край левого и счётчик на стрелке правого
function LobbyBar:_refresh()
	local r = self._r
	self.right = (self._left.collapsed and r.x or r.toggleX) + r.toggleW + 4 -- 4: обводка
	local sum = 0
	for _, n in self._railCounts do
		sum += n
	end
	self._right.setBadge(self._right.collapsed and sum or nil)
end

-- Свернуть или вернуть блок. Пока идёт анимация, новые нажатия не принимаются.
function LobbyBar:_setCollapsed(side, collapsed)
	if side.tweening or collapsed == side.collapsed then
		return
	end
	side.tweening = true
	self._tilesReadyAt = os.clock() + TILES_GUARD
	side.collapsed = collapsed
	side.cluster.Visible = true
	self:_refresh()

	side.tweens = {}
	for i, goal in self:_goals(side) do
		side.tweens[i] = TweenService:Create(goal[1], FOLD, goal[2])
	end
	side.tweens[1].Completed:Once(function(state)
		if state == Enum.PlaybackState.Completed then -- при отмене всё уже расставил layout
			side.cluster.Visible = not side.collapsed
			side.tweening = false
		end
	end)
	for _, tween in side.tweens do
		tween:Play()
	end
	if self._onToggled then
		self._onToggled()
	end
end

-- Экран повернули или изменили размер: анимация обрывается, блок сразу встаёт на место
function LobbyBar:_snap(side)
	for _, tween in side.tweens do
		tween:Cancel()
	end
	side.tweens = {}
	side.tweening = false
	for _, goal in self:_goals(side) do
		for name, value in goal[2] do
			goal[1][name] = value
		end
	end
	side.cluster.Visible = not side.collapsed
end

-- Расставить плитки зоны от её левого верхнего угла
function LobbyBar:_arrange(area, x, y)
	local r = self._r
	local step = r.tile + r.gap
	local rows = math.ceil(#area.slots / area.cols)
	area.frame.Position = UDim2.fromOffset(x, y)
	area.frame.Size = UDim2.fromOffset(step * area.cols - r.gap, step * rows - r.gap)
	for i, s in area.slots do
		s.Size = UDim2.fromOffset(r.tile, r.tile)
		s.Position = UDim2.fromOffset((i - 1) % area.cols * step, (i - 1) // area.cols * step)
	end
end

function LobbyBar:layout(m)
	local r = LobbyBar.measure(m)
	self._r = r
	self:_arrange(self._menu, r.x, r.y)
	self:_arrange(self._dock, r.dockX, r.dockY)
	self:_arrange(self._rail, r.railX, r.railY)
	self:_placeAdmin()
	if m.touch then
		-- место под доллары в колонке остаётся пустым, поэтому плитки не сдвигаются
		self._cash.AnchorPoint = Vector2.new(0, 1)
		self._cash.Position = UDim2.new(0, r.x, 1, -r.cashBottom)
		self._cash.Size = UDim2.fromOffset(r.cashW, r.cashH)
	else
		StudKit.place(self._cash, r.x, r.cashY, r.cashW, r.cashH)
	end
	for _, side in { self._left, self._right } do
		side.toggle.Size = UDim2.fromOffset(r.toggleW, r.toggleH)
		self:_snap(side)
	end
	self:_refresh()
end

-- Что занято слева и справа у верха экрана, там же, где баннер: ширина от каждого края, px холста.
-- Левая стрелка всегда ниже баннера, правая стоит вровень с плиткой
function LobbyBar:topInsets()
	local r = self._r
	local left = not self._left.collapsed and r.y < BANNER_BOTTOM and r.x + r.span + 4 or 0
	local right = 0
	if r.railY < BANNER_BOTTOM then
		local folded = self._right.collapsed
		right = r.x + r.toggleW + 4 + (folded and 0 or r.railEdgeX - r.railToggleX)
	end
	return left, right
end

function LobbyBar:setCash(cash)
	self._count.Text = ("%d"):format(cash)
end

-- Счётчик на плитке: name — имя плитки («Daily»), n = nil или 0 прячет его
function LobbyBar:setBadge(name, n)
	self._badges[name](n)
	if self._railCounts[name] then
		self._railCounts[name] = n or 0
		if self._r then
			self:_refresh()
		end
	end
end

function LobbyBar:setVisible(visible)
	self.root.Visible = visible
end

return LobbyBar
