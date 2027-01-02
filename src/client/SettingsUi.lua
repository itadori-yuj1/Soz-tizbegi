-- Окно «Баптаулар»: громкость каналов AudioConfig по вкладкам. Применяет и сохраняет AudioBus, здесь только ползунки.
-- Страницы всех вкладок собираются сразу, переключение лишь показывает нужную.
--
-- Страница помещается без прокрутки, а на совсем низком экране листается. Тогда ползунок лежит в списке,
-- который тоже двигают пальцем. Поэтому касание сначала «думает»:
-- повели вбок — ведём ползунок, а список до отпускания не прокручивается; повели вверх или вниз — это прокрутка.
-- Область ползунка не Active: иначе она забрала бы касание себе и список под ней не листался бы.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AudioConfig = require(Shared:WaitForChild("AudioConfig"))
local Trove = require(Shared:WaitForChild("Trove"))
local AudioBus = require(script.Parent.AudioBus)
local StudKit = require(script.Parent.StudKit)

local SettingsUi = {}
SettingsUi.__index = SettingsUi

local make = StudKit.make
local LEFT, RIGHT = Enum.TextXAlignment.Left, Enum.TextXAlignment.Right

local MARGIN = 8
local PAD = 12
local MAX_W = 620
local TWO_COLUMNS_W = 460 -- уже этого карточки «Дыбыс» стоят в один столбец
local HINT_W = 320 -- в узкой карточке подпись канала не помещается
local TABS_Y, TABS_H, TAB_MAX_W = 6, 36, 132
local PAGE_Y = TABS_Y + TABS_H + 6
local BOTTOM = 8
local EDGE = 3 -- место под обводку карточек
local BAR = 6
local GAP = 6
local ROW_MIN, ROW_MAX = 54, 74 -- высота карточки; ниже минимума страница листается
local TITLE_W, VALUE_W = 118, 66
local SLIDER_Y = 22 -- отсюда и до низа карточки область касания, сама полоса тоньше
local TRACK_H, KNOB = 12, 26
local BUTTON_H = 46
local SLOP = 8 -- px экрана: меньшее движение пальца считается нажатием на месте

-- canvas: холст. handlers.onClosed(): окно закрылось (шестерёнка гаснет), handlers.onSample(id): дать послушать канал
function SettingsUi.new(canvas, handlers)
	return setmetatable({
		_canvas = canvas,
		_handlers = handlers,
		_metrics = nil,
		_window = nil,
		_trove = Trove.new(), -- всё, что живёт вместе с открытым окном
		_tab = AudioConfig.Tabs[1].Id, -- открытая вкладка, помнится до выхода из игры
		_pages = {}, -- [Id вкладки] = { frame, button }
		_rows = {}, -- [Id канала] = { track, fill, knob, value, page }
		_drag = nil, -- { input, id, touch, start, active }
	}, SettingsUi)
end

-- Что означает движение пальца от точки касания: "slide", "scroll" или nil, если пока непонятно
function SettingsUi.gesture(dx, dy)
	dx, dy = math.abs(dx), math.abs(dy)
	if math.max(dx, dy) < SLOP then
		return nil
	end
	return dx >= dy and "slide" or "scroll"
end

-- Процент под точкой x. left, width: полоса на экране
function SettingsUi.percentAt(x, left, width)
	return math.round(math.clamp((x - left) / math.max(width, 1), 0, 1) * 100)
end

function SettingsUi:isOpen()
	return self._window ~= nil
end

function SettingsUi:_clear()
	self._trove:Clean()
	self._window, self._drag = nil, nil
	table.clear(self._rows)
	table.clear(self._pages)
end

function SettingsUi:close()
	if self._window then
		self:_clear()
		AudioBus.flush()
		self._handlers.onClosed()
	end
end

-- Экран изменился: открытое окно собирается заново на той же вкладке и том же месте
function SettingsUi:layout(m)
	self._metrics = m
	if self._window then
		local scrolled = self._pages[self._tab].frame.CanvasPosition
		self:open()
		self._pages[self._tab].frame.CanvasPosition = scrolled
	end
end

-- Значения поменялись не ползунком: пришло сохранение с сервера или нажат сброс
function SettingsUi:refresh()
	for id in self._rows do
		self:_show(id)
	end
end

function SettingsUi:_show(id)
	local row, percent = self._rows[id], AudioBus.get(id)
	row.fill.Size = UDim2.fromScale(percent / 100, 1)
	row.knob.Position = UDim2.fromScale(percent / 100, 0.5)
	row.value.Text = percent .. " %"
end

-- Каналы вкладки, у которых есть звук
local function channelsOf(tab)
	local list = {}
	for _, channel in AudioConfig.Channels do
		if channel.Tab == tab.Id and AudioConfig.isShown(channel) then
			table.insert(list, channel)
		end
	end
	return list
end

-- Сколько столбцов и рядов занимает вкладка. Кнопка сброса — последняя ячейка сетки
local function gridOf(tab, channels, w)
	local cells = #channels + (tab.CanReset and 1 or 0)
	local columns = cells > 1 and w >= TWO_COLUMNS_W and 2 or 1
	return columns, math.ceil(cells / columns)
end

function SettingsUi:open()
	self:_clear()
	local m = self._metrics
	local w, header = math.min(m.W - MARGIN * 2, MAX_W), StudKit.sheetHeader(m)
	local most = 1 -- рядов на самой полной вкладке: высота окна и карточек на всех вкладках одна
	for _, tab in AudioConfig.Tabs do
		local _, rows = gridOf(tab, channelsOf(tab), w)
		most = math.max(most, rows)
	end
	local around = header + PAGE_Y + BOTTOM + EDGE * 2 + (most - 1) * GAP -- всё, кроме самих карточек
	local h = math.min(m.H - MARGIN * 2, around + most * ROW_MAX)
	local rowH = math.clamp((h - around) / most, ROW_MIN, ROW_MAX)

	local win = StudKit.window(self._canvas, {
		Name = "SettingsGui",
		W = w,
		H = h,
		Title = "Баптаулар",
		Icon = StudKit.ICONS.gear,
		Theme = "purple",
		Sheet = header,
		ZIndex = 20,
		OnClose = function()
			self:close()
		end,
	})
	self._window = win
	self._trove:Add(win.root)

	local tabW = math.min((win.W - PAD * 2) / #AudioConfig.Tabs, TAB_MAX_W)
	local tabs = make("Frame", {
		Name = "Tabs",
		BackgroundColor3 = StudKit.COLORS.sheetEdge,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset((win.W - tabW * #AudioConfig.Tabs) / 2, TABS_Y),
		Size = UDim2.fromOffset(tabW * #AudioConfig.Tabs, TABS_H),
	}, win.body)
	StudKit.corner(tabs, TABS_H / 2)
	for i, tab in AudioConfig.Tabs do
		local button = self:_tabButton(tabs, tab, (i - 1) * tabW, tabW)
		self._pages[tab.Id] = { frame = self:_page(tab, rowH), button = button }
	end
	self:_select(self._tab)
	self:_listen()
end

function SettingsUi:_tabButton(parent, tab, x, w)
	local button = make("TextButton", {
		Name = tab.Id,
		AutoButtonColor = false,
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		Text = "",
		Position = UDim2.fromOffset(x + 2, 2),
		Size = UDim2.fromOffset(w - 4, TABS_H - 4),
	}, parent)
	StudKit.corner(button, TABS_H / 2 - 2)
	StudKit.gradient(button, StudKit.THEMES.yellow.face)
	StudKit.text(button, {
		Name = "Label",
		Text = tab.Title,
		Max = 19,
		Position = UDim2.fromOffset(6, 4),
		Size = UDim2.new(1, -12, 1, -8),
		ZIndex = 2,
	})
	StudKit.onClick(button, function()
		self:_select(tab.Id)
	end)
	return button
end

function SettingsUi:_select(tabId)
	if self._drag then
		self:_release() -- вкладку нажали вторым пальцем
	end
	self._tab = tabId
	for id, page in self._pages do
		page.frame.Visible = id == tabId
		page.button.BackgroundTransparency = id == tabId and 0 or 1
	end
end

function SettingsUi:_page(tab, rowH)
	local win = self._window
	local w, h = win.W - PAD * 2, win.H - PAGE_Y - BOTTOM
	local channels = channelsOf(tab)
	local columns, rows = gridOf(tab, channels, win.W)
	local contentH = EDGE * 2 + rows * rowH + (rows - 1) * GAP
	local scrolls = contentH > h + 1
	local page = make("ScrollingFrame", {
		Name = "Page_" .. tab.Id,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = scrolls and BAR or 0,
		ScrollBarImageColor3 = StudKit.COLORS.gold,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ElasticBehavior = Enum.ElasticBehavior.WhenScrollable,
		CanvasSize = UDim2.fromOffset(0, scrolls and contentH or 0),
		Position = UDim2.fromOffset(PAD, PAGE_Y),
		Size = UDim2.fromOffset(w, h),
	}, win.body)
	local cellW = (w - EDGE * 2 - (scrolls and BAR + 4 or 0) - (columns - 1) * GAP) / columns
	local function cell(i) -- левый верхний угол ячейки
		return EDGE + (i - 1) % columns * (cellW + GAP), EDGE + (i - 1) // columns * (rowH + GAP)
	end
	for i, channel in channels do
		local x, y = cell(i)
		self:_row(page, channel, x, y, cellW, rowH)
	end
	if tab.CanReset then
		local x, y = cell(#channels + 1)
		local reset = StudKit.button(page, {
			Name = "Reset",
			Text = "Қалпына келтіру",
			Theme = "blue",
			Max = 22,
			Round = true,
			OnActivated = function()
				for _, channel in channels do
					AudioBus.set(channel.Id, AudioConfig.DEFAULT)
				end
				self:refresh()
			end,
		})
		StudKit.place(reset, x, y + (rowH - BUTTON_H) / 2, cellW, BUTTON_H)
	end
	if #channels == 0 then
		StudKit.text(page, {
			Name = "Empty",
			Text = "Музыка жақында қосылады",
			Color = StudKit.COLORS.muted,
			Max = 22,
			Position = UDim2.fromOffset(EDGE, EDGE),
			Size = UDim2.fromOffset(w - EDGE * 2, rowH),
		})
	end
	return page
end

function SettingsUi:_row(page, channel, x, y, w, h)
	local card = StudKit.inset(page, { Name = channel.Id, Color = StudKit.COLORS.panel })
	card.Position, card.Size = UDim2.fromOffset(x, y), UDim2.fromOffset(w, h)
	local function text(name, value, left, width, max, align, color)
		return StudKit.text(card, {
			Name = name,
			Text = value,
			Max = max,
			AlignX = align,
			Color = color,
			Position = UDim2.fromOffset(left, h * 0.06),
			Size = UDim2.fromOffset(width, 24),
			ZIndex = 2,
		})
	end
	local hinted = w >= HINT_W
	text("Title", channel.Title, 12, hinted and TITLE_W or w - VALUE_W - 30, 20, LEFT)
	if hinted then
		text("Hint", channel.Hint, 12 + TITLE_W + 6, w - TITLE_W - VALUE_W - 36, 16, LEFT, StudKit.COLORS.muted)
	end
	local value = text("Value", "", w - 12 - VALUE_W, VALUE_W, 20, RIGHT)

	local hit = make("Frame", {
		Name = "Slider",
		BackgroundTransparency = 1,
		Active = false,
		Position = UDim2.fromOffset(4, SLIDER_Y),
		Size = UDim2.fromOffset(w - 8, h - SLIDER_Y),
		ZIndex = 3,
	}, card)
	local track = make("Frame", {
		Name = "Track",
		BackgroundColor3 = StudKit.COLORS.sheetEdge,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, -KNOB - 12, 0, TRACK_H),
	}, hit)
	StudKit.corner(track, TRACK_H / 2)
	StudKit.stroke(track, StudKit.COLORS.sheetEdge, 3)
	local fill = make("Frame", { Name = "Fill", BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0 }, track)
	StudKit.corner(fill, TRACK_H / 2)
	StudKit.gradient(fill, StudKit.THEMES.yellow.face)
	local knob = make("Frame", {
		Name = "Knob",
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(KNOB, KNOB),
		ZIndex = 2,
	}, track)
	StudKit.corner(knob, KNOB / 2)
	StudKit.stroke(knob, StudKit.COLORS.sheetEdge, 3)

	self._rows[channel.Id] = { track = track, fill = fill, knob = knob, value = value, page = page }
	self:_show(channel.Id)

	hit.InputBegan:Connect(function(input)
		local touch = input.UserInputType == Enum.UserInputType.Touch
		if self._drag or not (touch or input.UserInputType == Enum.UserInputType.MouseButton1) then
			return
		end
		self._drag = { input = input, id = channel.Id, touch = touch, start = input.Position, active = false }
		if not touch then
			self:_grab() -- у мыши для прокрутки есть колесо, ждать нечего
			self:_move(input.Position.X)
		end
	end)
end

function SettingsUi:_grab()
	self._drag.active = true
	self._rows[self._drag.id].page.ScrollingEnabled = false
end

function SettingsUi:_move(x)
	local id = self._drag.id
	local track = self._rows[id].track
	AudioBus.set(id, SettingsUi.percentAt(x, track.AbsolutePosition.X, track.AbsoluteSize.X))
	self:_show(id)
end

function SettingsUi:_release()
	local drag = self._drag
	self._drag = nil
	self._rows[drag.id].page.ScrollingEnabled = true
	if drag.active then
		self._handlers.onSample(drag.id)
	end
end

-- Палец или мышь могут уйти за край ползунка, поэтому движение слушаем на всём экране
function SettingsUi:_listen()
	local function isOurs(input, mouseType)
		local drag = self._drag
		return drag and (drag.touch and input == drag.input or not drag.touch and input.UserInputType == mouseType)
	end
	self._trove:Connect(UserInputService.InputChanged, function(input)
		if not isOurs(input, Enum.UserInputType.MouseMovement) then
			return
		end
		local drag = self._drag
		if not drag.active then
			local moved = input.Position - drag.start
			local gesture = SettingsUi.gesture(moved.X, moved.Y)
			if gesture == "scroll" then
				self._drag = nil
			elseif gesture == "slide" then
				self:_grab()
			end
		end
		if self._drag and drag.active then
			self:_move(input.Position.X)
		end
	end)
	self._trove:Connect(UserInputService.InputEnded, function(input)
		if not isOurs(input, Enum.UserInputType.MouseButton1) then
			return
		end
		local drag = self._drag
		if not drag.active and input.UserInputState ~= Enum.UserInputState.Cancel then
			drag.active = true -- короткое касание: ползунок прыгает под палец
			self:_move(input.Position.X)
		end
		self:_release()
	end)
	self._trove:Connect(UserInputService.WindowFocusReleased, function()
		if self._drag then
			self:_release()
		end
	end)
end

return SettingsUi
