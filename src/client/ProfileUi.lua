-- Окно «Профиль»: слева аватар, имя и текущая серия, справа счётчики за всё время.
-- Все числа приходят с сервера снимком профиля (ProfileUpdate), сам клиент ничего не считает.

local StudKit = require(script.Parent.StudKit)

local ProfileUi = {}
ProfileUi.__index = ProfileUi

local make = StudKit.make
local WHITE = Color3.new(1, 1, 1)

local MARGIN = 8
local PAD = 12
local WIDE = { w = 600, h = 372, side = 168 } -- side: ширина левой карточки
local TALL = { w = 374, h = 520, head = 104 } -- узкое окно: карточка сверху, счётчики под ней
local TITLE_H = 28
local ROW_MAX = 44
local PANEL = { Color3.fromRGB(74, 178, 250), Color3.fromRGB(28, 126, 220) }
local CARD = Color3.fromRGB(14, 78, 148)

-- 7000 -> «1 сағ 56 мин»
function ProfileUi.formatTime(seconds)
	local minutes = math.floor(seconds / 60)
	if minutes < 60 then
		return ("%d мин"):format(minutes)
	end
	return ("%d сағ %d мин"):format(minutes // 60, minutes % 60)
end

local ROWS = {
	{ "star", "Ұпай", "points" },
	{ "trophy", "Жеңіс", "wins" },
	{ "fire", "Үздік серия", "bestStreak" },
	{ "book", "Сөз", "words" },
	{ "coin", "Монета", "coins" },
	{ "clock", "Ойын уақыты", "playTime", ProfileUi.formatTime },
}

-- user: { id, name, displayName }
function ProfileUi.new(canvas, user)
	return setmetatable({ _canvas = canvas, _user = user, _profile = nil, _metrics = nil, _window = nil, _values = {}, _streak = nil }, ProfileUi)
end

function ProfileUi:setProfile(profile)
	self._profile = profile
	self:_render()
end

function ProfileUi:close()
	if self._window then
		self._window.root:Destroy()
		self._window, self._values, self._streak = nil, {}, nil
	end
end

-- Экран изменился: открытое окно собирается заново
function ProfileUi:layout(m)
	self._metrics = m
	if self._window then
		self:open()
	end
end

local function icon(parent, name, x, y, size)
	return make("ImageLabel", {
		Name = "Icon",
		BackgroundTransparency = 1,
		Image = StudKit.ICONS[name],
		ScaleType = Enum.ScaleType.Fit,
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(size, size),
	}, parent)
end

function ProfileUi:_card(parent, x, y, w, h, tall)
	local card = make("Frame", {
		Name = "Card",
		BackgroundColor3 = CARD,
		BackgroundTransparency = 0.35,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(w, h),
	}, parent)
	StudKit.corner(card, 8)

	-- tall: аватар слева, подписи справа от него; иначе всё столбиком
	local textH = 24 + 20 + 30
	local avatar = tall and h - PAD * 2 or math.min(w - PAD * 2, h - PAD * 2 - textH - 6)
	local ax = tall and PAD or (w - avatar) / 2
	local frame = make("Frame", {
		Name = "Avatar",
		BackgroundColor3 = PANEL[1],
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(ax, PAD),
		Size = UDim2.fromOffset(avatar, avatar),
	}, card)
	StudKit.corner(frame, 8)
	StudKit.stroke(frame, StudKit.COLORS.gold, 3)
	local face = make("ImageLabel", {
		Name = "Face",
		BackgroundTransparency = 1,
		Image = ("rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150"):format(self._user.id),
		Size = UDim2.fromScale(1, 1),
	}, frame)
	StudKit.corner(face, 8)

	local tx = tall and avatar + PAD * 2 or 6
	local tw = w - tx - 6
	local ty = tall and (h - textH) / 2 or PAD + avatar + 6
	local align = tall and Enum.TextXAlignment.Left or Enum.TextXAlignment.Center
	-- длинный ник обрезается многоточием, а не сжимается до нечитаемого
	local function text(name, value, max, dy, height, color)
		local label = StudKit.text(card, {
			Name = name,
			Text = value,
			Max = max,
			Color = color,
			AlignX = align,
			Position = UDim2.fromOffset(tx, ty + dy),
			Size = UDim2.fromOffset(tw, height),
		})
		label.TextTruncate = Enum.TextTruncate.AtEnd
		label:FindFirstChildOfClass("UITextSizeConstraint").MinTextSize = 13
		return label
	end
	text("DisplayName", self._user.displayName, 20, 0, 24)
	text("UserName", "@" .. self._user.name, 15, 24, 20, StudKit.COLORS.muted)
	self._streak = text("Streak", "", 18, 48, 24, StudKit.COLORS.gold)
end

function ProfileUi:open()
	self:close()
	local m = self._metrics
	local tall = m.W < WIDE.w and m.portrait
	local size = tall and TALL or WIDE
	local win = StudKit.window(self._canvas, {
		Name = "Profile",
		W = math.min(m.W - MARGIN * 2, size.w),
		H = math.min(m.H - MARGIN * 2, size.h),
		Title = "Профиль",
		Theme = "yellow",
		ZIndex = 20,
		OnClose = function()
			self:close()
		end,
	})
	self._window = win

	local pw, ph = win.W - PAD * 2, win.H - PAD * 2
	local panel = make("Frame", {
		Name = "Panel",
		BackgroundColor3 = WHITE,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(PAD, PAD),
		Size = UDim2.fromOffset(pw, ph),
	}, win.body)
	StudKit.corner(panel, 8)
	StudKit.gradient(panel, ColorSequence.new(PANEL[1], PANEL[2]))
	StudKit.stroke(panel, StudKit.COLORS.insetStroke, 2)

	local gap = 8
	local sx, sy = gap, gap
	if tall then
		self:_card(panel, gap, gap, pw - gap * 2, TALL.head, true)
		sy += TALL.head + gap
	else
		self:_card(panel, gap, gap, WIDE.side, ph - gap * 2, false)
		sx += WIDE.side + gap * 2
	end
	local sw = pw - sx - gap * 2

	StudKit.text(panel, {
		Name = "Heading",
		Text = "Барлық уақытта",
		Max = 20,
		Position = UDim2.fromOffset(sx, sy),
		Size = UDim2.fromOffset(sw, TITLE_H - 4),
	})
	local top = sy + TITLE_H
	local rowH = math.min(ROW_MAX, (ph - top - gap) / #ROWS)
	for i, row in ROWS do
		local line = make("Frame", {
			Name = "Row_" .. row[3],
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(sx, top + (i - 1) * rowH),
			Size = UDim2.fromOffset(sw, rowH),
		}, panel)
		local s = rowH - 6
		icon(line, row[1], 0, 3, s)
		local split = s + 8 + (sw - s - 8) * 0.52
		StudKit.text(line, {
			Name = "Label",
			Text = row[2],
			Max = 22,
			AlignX = Enum.TextXAlignment.Left,
			Position = UDim2.fromOffset(s + 8, rowH * 0.12),
			Size = UDim2.fromOffset(split - s - 14, rowH * 0.76),
		})
		self._values[i] = StudKit.text(line, {
			Name = "Value",
			Max = 22,
			AlignX = Enum.TextXAlignment.Right,
			Position = UDim2.fromOffset(split, rowH * 0.12),
			Size = UDim2.fromOffset(sw - split, rowH * 0.76),
		})
	end
	self:_render()
end

function ProfileUi:_render()
	if not self._window then
		return
	end
	local profile = self._profile
	for i, row in ROWS do
		local value = profile and (profile[row[3]] or 0)
		self._values[i].Text = not value and "..." or row[4] and row[4](value) or ("%d"):format(value) -- «...» пока профиль грузится
	end
	self._streak.Text = ("Серия: %d"):format(profile and profile.streak or 0)
end

return ProfileUi
