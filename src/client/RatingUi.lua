-- Окно «Рейтинг»: игроки этого сервера по числу побед, рядом серия и баланс.
-- Список приходит с сервера один раз при открытии (Leaderboard), постоянных запросов нет.

local Players = game:GetService("Players")

local StudKit = require(script.Parent.StudKit)

local RatingUi = {}
RatingUi.__index = RatingUi

local make = StudKit.make

local MARGIN = 8
local PAD = 12
local MAX_W, MAX_H = 600, 460
local HEAD_H, ROW_H = 34, 46
local PLACE_W, AVATAR = 34, 34
local COLUMNS = { { "trophy", "wins" }, { "fire", "streak" }, { "cash", "cash" } }
local PLACE_COLORS = { StudKit.COLORS.gold, Color3.fromRGB(214, 222, 232), Color3.fromRGB(232, 150, 88) }
local ROW, OWN_ROW = StudKit.COLORS.panel, Color3.fromRGB(28, 96, 160)

function RatingUi.new(canvas)
	return setmetatable(
		{ _canvas = canvas, _rows = nil, _failed = false, _metrics = nil, _window = nil, _list = nil },
		RatingUi
	)
end

function RatingUi:isOpen()
	return self._window ~= nil
end

function RatingUi:close()
	if self._window then
		self._window.root:Destroy()
		self._window, self._list, self._note = nil, nil, nil
	end
end

-- Экран изменился: открытое окно собирается заново
function RatingUi:layout(m)
	self._metrics = m
	if self._window then
		self:open()
	end
end

-- rows = nil: сервер не ответил. До первого ответа в окне «...»
function RatingUi:setRows(rows)
	self._rows, self._failed = rows, rows == nil
	self:_render()
end

function RatingUi:open()
	self:close()
	local m = self._metrics
	local win = StudKit.window(self._canvas, {
		Name = "Rating",
		W = math.min(m.W - MARGIN * 2, MAX_W),
		H = math.min(m.H - MARGIN * 2, MAX_H),
		Title = "Рейтинг",
		Icon = StudKit.RATING_ICON_ID,
		Theme = "blue",
		Sheet = StudKit.sheetHeader(m),
		ZIndex = 20,
		OnClose = function()
			self:close()
		end,
	})
	self._window = win
	self._columnW = math.min(96, win.W * 0.17)

	StudKit.text(win.body, {
		Name = "Subtitle",
		Text = "Осы сервердегі ойыншылар",
		Color = StudKit.COLORS.muted,
		Max = 18,
		AlignX = Enum.TextXAlignment.Left,
		Position = UDim2.fromOffset(PAD, 9),
		Size = UDim2.fromOffset(win.W - PAD * 2 - 16 - self._columnW * #COLUMNS, 24),
	})
	for i, column in COLUMNS do
		make("ImageLabel", {
			Name = "Column_" .. column[2],
			BackgroundTransparency = 1,
			Image = StudKit.ICONS[column[1]],
			ScaleType = Enum.ScaleType.Fit,
			Position = UDim2.fromOffset(self:_columnX(i) + self._columnW / 2 - 15, 6),
			Size = UDim2.fromOffset(30, 30),
		}, win.body)
	end

	self._list = make("ScrollingFrame", {
		Name = "List",
		Position = UDim2.fromOffset(PAD, HEAD_H + 6),
		Size = UDim2.fromOffset(win.W - PAD * 2, win.H - HEAD_H - 6 - PAD),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
	}, win.body)
	make("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, self._list)
	-- место под обводку строк и полосу прокрутки
	make(
		"UIPadding",
		{ PaddingTop = UDim.new(0, 3), PaddingBottom = UDim.new(0, 3), PaddingLeft = UDim.new(0, 3) },
		self._list
	)
	self._note = StudKit.text(win.body, {
		Name = "Note",
		Max = 24,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.55),
		Size = UDim2.new(1, -PAD * 2, 0, 32),
	})
	self:_render()
end

-- Левый край колонки с числом, в px окна: колонки прижаты к правому краю, справа место под прокрутку
function RatingUi:_columnX(i)
	return self._window.W - PAD - 13 - self._columnW * (#COLUMNS - i + 1)
end

function RatingUi:_render()
	if not self._window then
		return
	end
	for _, child in self._list:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	local rows = self._rows or {}
	self._note.Visible = #rows == 0
	self._note.Text = self._failed and "Жүктелмеді. Кейін қайта ашыңыз" or "..."

	local listX = PAD + 3 -- строка начинается правее края окна
	for place, row in rows do
		local own = row.userId == Players.LocalPlayer.UserId
		local line =
			StudKit.inset(self._list, { Name = "Row" .. place, LayoutOrder = place, Color = own and OWN_ROW or ROW })
		line.Size = UDim2.fromOffset(self._window.W - PAD * 2 - 13, ROW_H)
		local function text(name, value, x, w, align, color)
			return StudKit.text(line, {
				Name = name,
				Text = value,
				Color = color,
				Max = 20,
				AlignX = align,
				Position = UDim2.fromOffset(x, ROW_H / 2 - 13),
				Size = UDim2.fromOffset(w, 26),
				ZIndex = 2,
			})
		end
		text("Place", tostring(place), 4, PLACE_W, Enum.TextXAlignment.Center, PLACE_COLORS[place])
		local face = make("ImageLabel", {
			Name = "Avatar",
			BackgroundColor3 = Color3.fromRGB(74, 178, 250),
			BorderSizePixel = 0,
			Image = ("rbxthumb://type=AvatarHeadShot&id=%d&w=48&h=48"):format(row.userId),
			Position = UDim2.fromOffset(PLACE_W + 8, (ROW_H - AVATAR) / 2),
			Size = UDim2.fromOffset(AVATAR, AVATAR),
			ZIndex = 2,
		}, line)
		StudKit.corner(face, 6)
		local nameX = PLACE_W + 8 + AVATAR + 8
		local name = text("PlayerName", row.name, nameX, self:_columnX(1) - listX - nameX - 4, Enum.TextXAlignment.Left)
		name.TextTruncate = Enum.TextTruncate.AtEnd
		name:FindFirstChildOfClass("UITextSizeConstraint").MinTextSize = 14 -- длинный ник обрезается, а не мельчает
		for i, column in COLUMNS do
			text(
				column[2],
				("%d"):format(row[column[2]]),
				self:_columnX(i) - listX + 2,
				self._columnW - 4,
				Enum.TextXAlignment.Center
			)
		end
	end
end

return RatingUi
