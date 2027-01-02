-- Окно «Сыйлықтар»: шесть вкладок в одной рамке.
-- Забрать можно только ежедневную награду: её выдаёт сервер (DailyRewards), окно показывает его ответ.
-- Остальные вкладки показывают настоящий прогресс из профиля, но ничего не выдают: сервера для них ещё нет,
-- такие кнопки не нажимаются и помечены «Жақында». Серия — только из партий с людьми, её считает DataService.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local ProfileUi = require(script.Parent.ProfileUi)
local StudKit = require(script.Parent.StudKit)

local RewardsUi = {}
RewardsUi.__index = RewardsUi

local make = StudKit.make
local WHITE = Color3.new(1, 1, 1)
local LEFT = Enum.TextXAlignment.Left
local SOON = "Жақында"
local SOON_NOTE = "Сыйлықтар жақында қосылады"

-- px холста
local MARGIN = 8
local MAX_W, MAX_H = 780, 420
local PAD, GAP = 12, 8
local TABS_H, TAB_MAX_W = 34, 112
local FOOTER_H = 42
local INNER = 4 -- запас внутри прокрутки: обводка карточек не обрезается
local BAR = 6 -- толщина полосы прокрутки
local CARD_MIN_W, CARD_MAX_H = 74, 190
local ROW_MIN_H, ROW_MAX_H = 46, 64
local ROW_COLOR = Color3.fromRGB(92, 84, 168)

local TABS = {
	{ id = "daily", text = "7 күн" },
	{ id = "time", text = "Уақыт" },
	{ id = "streak", text = "Серия" },
	{ id = "bonus", text = "Бонус" },
	{ id = "quests", text = "Тапсырма" },
	{ id = "achievements", text = "Жетістік" },
}

-- callbacks: { claim(), refresh(), favorite(), joinGroup() }
function RewardsUi.new(canvas, callbacks)
	return setmetatable({
		_canvas = canvas,
		_cb = callbacks,
		_tab = TABS[1].id,
		_daily = nil, -- { step, canClaim, left } с сервера
		_waiting = false,
		_profile = nil,
		_favorite = nil, -- ответ Roblox: true — добавлено, false — окно не открылось
		_startedAt = os.clock(), -- вход в игру: от него считается «Ойналды»
		_metrics = nil,
		_window = nil,
		_content = nil,
		_scroll = nil,
	}, RewardsUi)
end

function RewardsUi:isOpen()
	return self._window ~= nil
end

function RewardsUi:close()
	if self._window then
		self._window.root:Destroy()
		self._window, self._content, self._scroll = nil, nil, nil
	end
end

-- Экран изменился: открытое окно собирается заново
function RewardsUi:layout(m)
	self._metrics = m
	if self._window then
		self:open()
	end
end

-- Запрос ушёл: до ответа кнопка не нажимается
function RewardsUi:setWaiting()
	self._waiting = true
	self:_render()
end

-- state = nil: сервер не ответил, кнопка предложит повторить
function RewardsUi:setState(state)
	self._daily, self._waiting = state, false
	self:_render()
end

function RewardsUi:setProfile(profile)
	self._profile = profile
	if self._tab == "streak" or self._tab == "achievements" then
		self:_render()
	end
end

-- added: true — игра в «Избранном», false — Roblox не смог показать своё окно
function RewardsUi:setFavorite(added)
	self._favorite = added
	if self._tab == "bonus" then
		self:_render()
	end
end

function RewardsUi:open()
	self:close()
	local m = self._metrics
	self._window = StudKit.window(self._canvas, {
		Name = "Rewards",
		W = math.min(m.W - MARGIN * 2, MAX_W),
		H = math.min(m.H - MARGIN * 2, MAX_H),
		Title = "Сыйлықтар",
		Icon = StudKit.REWARDS_ICON_ID,
		Theme = "blue",
		ZIndex = 20,
		OnClose = function()
			self:close()
		end,
	})
	self:_render()
end

-- ===== детали =====

local function clock(seconds)
	seconds = math.max(0, math.floor(seconds))
	local h, m, s = seconds // 3600, seconds // 60 % 60, seconds % 60
	return h > 0 and ("%d:%02d:%02d"):format(h, m, s) or ("%d:%02d"):format(m, s)
end

-- 45 -> «45 мин», 60 -> «1 сағ», 90 -> «1 сағ 30»
local function minutesText(n)
	local h, rest = n // 60, n % 60
	if h == 0 then
		return ("%d мин"):format(n)
	end
	return rest == 0 and ("%d сағ"):format(h) or ("%d сағ %d"):format(h, rest)
end

local function picture(parent, image, x, y, w, h, faded)
	return make("ImageLabel", {
		Name = "Icon",
		BackgroundTransparency = 1,
		Image = image,
		ImageTransparency = faded and 0.5 or 0,
		ScaleType = Enum.ScaleType.Fit,
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(w, h),
		ZIndex = 2,
	}, parent)
end

local function label(parent, name, text, x, y, w, h, props)
	props = props or {}
	props.Name, props.Text, props.ZIndex = name, text, 3
	props.Position, props.Size = UDim2.fromOffset(x, y), UDim2.fromOffset(w, h)
	return StudKit.text(parent, props)
end

-- Красный «!»: здесь есть что забрать. x, y — центр
local function alert(parent, x, y)
	local mark = make("Frame", {
		Name = "Alert",
		BackgroundColor3 = Color3.fromRGB(232, 40, 52),
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(18, 18),
		ZIndex = 6,
	}, parent)
	StudKit.corner(mark, 4)
	StudKit.stroke(mark, StudKit.COLORS.insetStroke, 2)
	StudKit.text(mark, { Text = "!", Max = 16, Thickness = 1 })
end

-- Кнопка без OnActivated не нажимается. Soon: метка «Жақында» на верхнем крае
local function button(parent, x, y, w, h, props)
	props.Theme = props.OnActivated and (props.Theme or "green") or "gray"
	local b = StudKit.button(parent, props)
	StudKit.place(b, x, y, w, h)
	b.Interactable = props.OnActivated ~= nil
	if props.Soon then
		local tag = make("Frame", {
			Name = "Soon",
			BackgroundColor3 = StudKit.COLORS.inset,
			BorderSizePixel = 0,
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -4, 0, -7),
			Size = UDim2.fromOffset(58, 16),
			ZIndex = 8,
		}, b)
		StudKit.corner(tag, 5)
		StudKit.stroke(tag, StudKit.COLORS.insetLine, 1)
		StudKit.text(tag, {
			Text = SOON,
			Color = StudKit.COLORS.gold,
			Max = 13,
			Thickness = 1,
			Position = UDim2.fromOffset(3, 1),
			Size = UDim2.new(1, -6, 1, -2),
		})
	end
	return b
end

-- Кнопки в ряд внизу вкладки, ширина поровну
local function footer(parent, area, buttons)
	local w = (area.w - GAP * (#buttons - 1)) / #buttons
	for i, props in buttons do
		button(parent, area.x + (i - 1) * (w + GAP), area.y + area.h - FOOTER_H, w, FOOTER_H, props)
	end
end

-- Прокрутка. size — длина содержимого вдоль неё
function RewardsUi:_scroller(parent, x, y, w, h, vertical, size)
	local frame = make("ScrollingFrame", {
		Name = "List",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = BAR,
		ScrollBarImageColor3 = WHITE,
		ScrollingDirection = vertical and Enum.ScrollingDirection.Y or Enum.ScrollingDirection.X,
		ElasticBehavior = Enum.ElasticBehavior.WhenScrollable,
		CanvasSize = vertical and UDim2.fromOffset(0, size) or UDim2.fromOffset(size, 0),
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(w, h),
	}, parent)
	self._scroll = frame
	return frame
end

-- Ряд карточек: помещаются все или, если тесно, ряд листается вбок. draw(list, i, x, y, w, h)
function RewardsUi:_cards(parent, x, y, w, h, count, minW, draw)
	local fit = (w - INNER * 2 - GAP * (count - 1)) / count
	local cardW = math.max(fit, minW)
	local scrolls = fit < minW
	local cardH = math.min(h - INNER * 2 - (scrolls and BAR or 0), CARD_MAX_H)
	local list = self:_scroller(parent, x, y, w, h, false, INNER * 2 + count * (cardW + GAP) - GAP)
	local top = INNER + (h - INNER * 2 - (scrolls and BAR or 0) - cardH) / 2
	for i = 1, count do
		draw(list, i, INNER + (i - 1) * (cardW + GAP), top, cardW, cardH)
	end
end

-- props: Name, Theme, Title, Icon, Value, Done (галочка), Status, StatusTheme, OnActivated, Alert.
-- Возвращает полоску состояния внизу карточки
local STATUS_H = 30
local function card(parent, x, y, w, h, props)
	local theme = StudKit.THEMES[props.Theme]
	local frame = make("Frame", {
		Name = props.Name,
		BackgroundColor3 = WHITE,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(w, h),
	}, parent)
	StudKit.corner(frame, 8)
	StudKit.gradient(frame, theme.face)
	StudKit.stroke(frame, theme.edge, 3)
	label(frame, "Title", props.Title, 4, 3, w - 8, 20, { Stroke = theme.text, Max = 20 })
	local bottom = h - (props.Status and STATUS_H + 3 or 4)
	if props.Value then
		bottom -= 22
		label(frame, "Value", props.Value, 4, bottom, w - 8, 21, { Color = StudKit.COLORS.gold, Max = 22 })
	end
	local size = math.min(bottom - 26, w - 12)
	picture(frame, props.Icon, (w - size) / 2, 24 + (bottom - 26 - size) / 2, size, size, props.Done)
	if props.Done then
		local check = size * 0.7
		picture(frame, StudKit.ICONS.check, (w - check) / 2, 24 + (bottom - 26 - check) / 2, check, check).ZIndex = 4
	end
	if props.Alert then
		alert(frame, w - 9, 10)
	end
	if not props.Status then
		return nil
	end
	return button(frame, 3, h - STATUS_H - 1, w - 6, STATUS_H, {
		Name = "Status",
		Text = props.Status,
		Max = 18,
		OnActivated = props.OnActivated,
	})
end

-- Строка списка. props: Name, Icon, Title, Text, Progress («3/10»), Share (0..1), Status, Button
local function row(parent, x, y, w, h, props)
	local frame = make("Frame", {
		Name = props.Name,
		BackgroundColor3 = ROW_COLOR,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(w, h),
	}, parent)
	StudKit.corner(frame, 7)
	StudKit.stroke(frame, StudKit.COLORS.insetStroke, 2.5)
	picture(frame, props.Icon, 8, 5, h - 10, h - 10)

	local right = w - 8
	if props.Button then
		local buttonW = math.min(150, w * 0.3)
		right -= buttonW
		button(frame, right, (h - 40) / 2, buttonW, 40, props.Button)
		right -= GAP
	end
	if props.Status and w >= 480 then
		right -= 108
		label(frame, "Status", props.Status, right, h / 2 - 9, 104, 18, { Color = StudKit.COLORS.muted, Max = 16 })
		right -= GAP
	end
	if props.Progress then
		right -= 104
		local track = make("Frame", {
			Name = "Progress",
			BackgroundColor3 = StudKit.COLORS.inset,
			BorderSizePixel = 0,
			ClipsDescendants = true,
			Position = UDim2.fromOffset(right, h / 2 - 11),
			Size = UDim2.fromOffset(104, 22),
			ZIndex = 2,
		}, frame)
		StudKit.corner(track, 7)
		local fill = make("Frame", {
			Name = "Fill",
			BackgroundColor3 = Color3.fromRGB(64, 190, 60),
			BorderSizePixel = 0,
			Size = UDim2.fromScale(props.Share, 1),
		}, track)
		StudKit.corner(fill, 7)
		StudKit.text(
			track,
			{ Name = "Count", Text = props.Progress, Max = 17, Size = UDim2.fromScale(1, 0.9), ZIndex = 3 }
		)
		right -= GAP
	end
	local textX = h + 4
	label(frame, "Title", props.Title, textX, h / 2 - 20, right - textX, 21, { AlignX = LEFT, Max = 20 })
	label(frame, "Text", props.Text, textX, h / 2 + 2, right - textX, 17, {
		AlignX = LEFT,
		Color = StudKit.COLORS.muted,
		Max = 15,
		Thickness = 1.5,
	})
end

-- Список строк, при нехватке высоты листается
function RewardsUi:_rows(parent, x, y, w, h, list)
	local rowH = math.clamp((h - INNER * 2 - GAP * (#list - 1)) / #list, ROW_MIN_H, ROW_MAX_H)
	local total = INNER * 2 + #list * (rowH + GAP) - GAP
	local frame = self:_scroller(parent, x, y, w, h, true, total)
	local rowW = w - INNER * 2 - (total > h + 0.5 and BAR + 2 or 0)
	for i, props in list do
		row(frame, INNER, INNER + (i - 1) * (rowH + GAP), rowW, rowH, props)
	end
end

-- Низ списков без сервера: пояснение и «Бәрін алу»
local function soonFooter(parent, area, props)
	local w = math.min(220, area.w * 0.4)
	props.Soon = true
	button(parent, area.x + area.w - w, area.y + area.h - FOOTER_H, w, FOOTER_H, props)
	return area.w - w - GAP
end

local function note(parent, x, y, w)
	label(
		parent,
		"Note",
		SOON_NOTE,
		x,
		y + FOOTER_H / 2 - 10,
		w,
		20,
		{ AlignX = LEFT, Color = StudKit.COLORS.muted, Max = 17 }
	)
end

-- ===== вкладки =====

local draw = {}

function draw.daily(self, parent, area)
	local state, prizes = self._daily, Config.DAILY_REWARDS
	local now = state and state.canClaim and state.step % #prizes + 1 or nil
	local taken = now and now - 1 or state and state.step or 0 -- новый круг: прошлые отметки уже не показываем
	local claim = now and not self._waiting and self._cb.claim or nil

	self:_cards(
		parent,
		area.x,
		area.y,
		area.w,
		area.h - FOOTER_H - GAP,
		#prizes,
		CARD_MIN_W,
		function(list, day, x, y, w, h)
			local done, isNow = day <= taken, day == now
			card(list, x, y, w, h, {
				Name = "Day" .. day,
				Theme = done and "gray" or isNow and "green" or day == #prizes and "yellow" or "blue",
				Title = ("%d-күн"):format(day),
				Icon = StudKit.CURRENCY_ICON_ID,
				Value = ("$%d"):format(prizes[day]),
				Done = done,
				Status = done and "Алынды" or isNow and "Алу" or "Жабық",
				OnActivated = isNow and claim or nil,
				Alert = isNow,
			})
		end
	)

	local main = { Name = "Claim", Max = 24 }
	if self._waiting then
		main.Text = "..."
	elseif not state then
		main.Text, main.Theme, main.OnActivated = "Қате. Қайталау", "red", self._cb.refresh
	elseif now then
		main.Text, main.Icon, main.OnActivated = "Бәрін алу (1)", StudKit.REWARDS_ICON_ID, claim
	else
		main.Text = "Келесі: " .. ProfileUi.formatTime(state.left)
	end
	footer(parent, area, {
		main,
		{ Name = "SkipDay", Text = "Күнді өткізу", Max = 22, Soon = true },
		{ Name = "WholeWeek", Text = "Бүкіл апта", Max = 22, Soon = true },
	})
end

function draw.time(self, parent, area)
	local minutes = Config.REWARD_TIME
	local timers = {}
	local function played()
		return os.clock() - self._startedAt
	end
	self:_cards(
		parent,
		area.x,
		area.y,
		area.w,
		area.h - FOOTER_H - GAP,
		#minutes,
		CARD_MIN_W,
		function(list, i, x, y, w, h)
			local left = minutes[i] * 60 - played()
			local status = card(list, x, y, w, h, {
				Name = "Time" .. minutes[i],
				Theme = left <= 0 and "green" or "blue",
				Title = minutesText(minutes[i]),
				Icon = StudKit.ICONS.clock,
				Done = left <= 0,
				Status = left <= 0 and "Толды" or clock(left),
			})
			if left > 0 then
				table.insert(timers, { at = minutes[i] * 60, status = status })
			end
		end
	)

	local y = area.y + area.h - FOOTER_H
	local free = soonFooter(parent, area, { Name = "SkipAll", Text = "Бәрін өткізу", Max = 22 })
	local pill = StudKit.inset(parent, { Name = "Played" })
	local pillW = math.min(170, free * 0.5)
	pill.Position, pill.Size = UDim2.fromOffset(area.x + 2, y + 4), UDim2.fromOffset(pillW, FOOTER_H - 8)
	picture(pill, StudKit.ICONS.clock, 5, 4, 26, 26)
	local count = label(pill, "Count", "", 36, 6, pillW - 42, 22, { AlignX = LEFT, Max = 18 })
	note(parent, area.x + pillW + GAP * 2, y, free - pillW - GAP * 2)

	task.spawn(function()
		while parent.Parent do
			local now = played()
			count.Text = "Ойналды " .. clock(now)
			for _, timer in timers do
				if now >= timer.at then
					self:_render() -- порог пройден: карточка меняет вид, а этот цикл заканчивается
					return
				end
				for _, name in { "Shadow", "Label" } do
					timer.status[name].Text = clock(timer.at - now)
				end
			end
			task.wait(1)
		end
	end)
end

function draw.streak(self, parent, area)
	local goals, profile = Config.REWARD_STREAK, self._profile
	local streak, best = profile and profile.streak or 0, profile and profile.bestStreak or 0
	local LINE = 24
	self:_cards(
		parent,
		area.x,
		area.y,
		area.w,
		area.h - FOOTER_H - LINE - GAP * 2,
		#goals,
		66,
		function(list, i, x, y, w, h)
			local reached = best >= goals[i]
			card(list, x, y, w, h, {
				Name = "Streak" .. goals[i],
				Theme = reached and "green" or "slate",
				Title = ("%dx"):format(goals[i]),
				Icon = StudKit.ICONS.fire,
				Done = reached,
			})
		end
	)
	local buttons = { x = area.x, y = area.y, w = area.w, h = area.h - LINE - 4 }
	footer(parent, buttons, {
		{ Name = "ClaimAll", Text = "Бәрін алу", Max = 22, Soon = true },
		{ Name = "Claim", Text = "Алу", Max = 22, Soon = true },
	})
	local y, half = area.y + area.h - LINE, area.w / 2
	for i, line in
		{ { "Current", "Ағымдағы серия: ", streak }, { "Best", "Үздік серия: ", best } }
	do
		label(parent, line[1], line[2] .. line[3], area.x + 4 + (i - 1) * half, y + 2, half - 8, 20, {
			AlignX = i == 1 and LEFT or Enum.TextXAlignment.Right,
			Color = StudKit.COLORS.gold,
			Max = 18,
		})
	end
end

function draw.bonus(self, parent, area)
	self:_rows(parent, area.x, area.y, area.w, area.h, {
		{
			Name = "Group",
			Icon = StudKit.ICONS.group,
			Title = "Топқа қосыл",
			Text = SOON_NOTE,
			Button = {
				Name = "Join",
				Text = "Қосылу",
				OnActivated = Config.GROUP_ID > 0 and self._cb.joinGroup or nil,
				Soon = Config.GROUP_ID <= 0,
			},
		},
		{
			Name = "Favorite",
			Icon = StudKit.ICONS.star,
			Title = "Таңдаулыға қос",
			Text = SOON_NOTE,
			Button = {
				Name = "Favorite",
				Text = self._favorite and "Қосылды"
					or self._favorite == false and "Қолжетімсіз"
					or "Қосу",
				OnActivated = self._favorite == nil and self._cb.favorite or nil,
			},
		},
		-- лайк из игры поставить нельзя, такого окна у Roblox нет: только подсказка
		{
			Name = "Like",
			Icon = StudKit.ICONS.heart,
			Title = "Лайк бас",
			Text = "Лайк Roblox-тағы ойын бетінде қойылады",
		},
	})
end

function draw.quests(self, parent, area)
	local list = {}
	for i, quest in Config.REWARD_QUESTS do
		list[i] = {
			Name = "Quest" .. i,
			Icon = StudKit.ICONS[quest.ICON],
			Title = quest.TITLE,
			Text = quest.TEXT,
			Progress = ("–/%d"):format(quest.GOAL), -- счёт за день сервер ещё не ведёт
			Share = 0,
			Status = SOON,
		}
	end
	self:_rows(parent, area.x, area.y, area.w, area.h - FOOTER_H - GAP, list)
	local free = soonFooter(parent, area, { Name = "ClaimAll", Text = "Бәрін алу", Max = 22 })
	note(parent, area.x + 4, area.y + area.h - FOOTER_H, free)
end

function draw.achievements(self, parent, area)
	local list = {}
	for i, goal in Config.REWARD_ACHIEVEMENTS do
		local have = (self._profile and self._profile[goal.FIELD] or 0) // (goal.UNIT or 1)
		have = math.min(have, goal.GOAL)
		list[i] = {
			Name = "Achievement" .. i,
			Icon = StudKit.ICONS[goal.ICON],
			Title = goal.TITLE,
			Text = goal.TEXT,
			Progress = ("%d/%d"):format(have, goal.GOAL),
			Share = have / goal.GOAL,
			Status = have >= goal.GOAL and "Орындалды" or "Орындалуда",
		}
	end
	self:_rows(parent, area.x, area.y, area.w, area.h - FOOTER_H - GAP, list)
	local free = soonFooter(parent, area, { Name = "ClaimAll", Text = "Бәрін алу", Max = 22 })
	note(parent, area.x + 4, area.y + area.h - FOOTER_H, free)
end

-- ===== сборка =====

function RewardsUi:_tabs(parent, w)
	local tabW = math.min((w - PAD * 2) / #TABS, TAB_MAX_W)
	local bar = StudKit.inset(parent, { Name = "Tabs" })
	bar.Position = UDim2.fromOffset((w - tabW * #TABS) / 2, GAP)
	bar.Size = UDim2.fromOffset(tabW * #TABS, TABS_H)
	for i, tab in TABS do
		local active = tab.id == self._tab
		local b = make("TextButton", {
			Name = tab.id,
			AutoButtonColor = false,
			BackgroundColor3 = WHITE,
			BackgroundTransparency = active and 0 or 1,
			BorderSizePixel = 0,
			Text = "",
			Position = UDim2.fromOffset((i - 1) * tabW + 2, 2),
			Size = UDim2.fromOffset(tabW - 4, TABS_H - 4),
			ZIndex = 3,
		}, bar)
		if active then
			StudKit.corner(b, 7)
			StudKit.gradient(b, StudKit.THEMES.yellow.face)
		end
		label(b, "Label", tab.text, 6, 5, tabW - 16, TABS_H - 14, { Max = 18 })
		if tab.id == "daily" and self._daily and self._daily.canClaim then
			alert(b, tabW - 11, 7)
		end
		b.Activated:Connect(function()
			if self._tab ~= tab.id then
				self._tab, self._scroll = tab.id, nil
				self:_render()
			end
		end)
	end
end

function RewardsUi:_render()
	local win = self._window
	if not win then
		return
	end
	local scrolled = self._scroll and self._scroll.CanvasPosition -- та же вкладка: место в списке сохраняется
	if self._content then
		self._content:Destroy()
	end
	local content =
		make("Frame", { Name = "Content", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, win.body)
	self._content, self._scroll = content, nil
	self:_tabs(content, win.W)
	local y = GAP * 2 + TABS_H
	draw[self._tab](self, content, { x = PAD, y = y, w = win.W - PAD * 2, h = win.H - y - PAD })
	if scrolled and self._scroll then
		self._scroll.CanvasPosition = scrolled
	end
end

return RewardsUi
