-- Окно «Профиль»: слева аватар, имя и текущая серия, в середине звук клавиш и пассы, справа счётчики за всё время.
-- Все числа приходят с сервера снимком профиля (ProfileUpdate), сам клиент ничего не считает.
-- Второй режим — просмотр другого игрока (ProfileViewer): заголовок «Ойыншы профилі»,
-- без долларов, времени в игре и пассов.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local KeySoundsConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("KeySoundsConfig"))
local StudKit = require(script.Parent.StudKit)

local ProfileUi = {}
ProfileUi.__index = ProfileUi

local make = StudKit.make
local WHITE = Color3.new(1, 1, 1)
local LEFT = Enum.TextXAlignment.Left

local MARGIN = 8
local PAD, GAP = 12, 12
local WIDE = { w = 760, h = 360 }
local TALL = { w = 374, h = 590, head = 116 } -- узкое окно: карточка сверху, остальное под ней
local TITLE_H = 24
local CELL_MAX, CELL_GAP = 66, 7
local SOUND_MAX = 84
local DARK = Color3.fromRGB(32, 27, 40)
local AVATAR = Color3.fromRGB(74, 178, 250)
local STREAK, NOTE = Color3.fromRGB(246, 190, 50), Color3.fromRGB(206, 44, 60)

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
	{ "cash", "Ақша", "cash" },
	{ "clock", "Ойын уақыты", "playTime", ProfileUi.formatTime },
}
local OTHER_ROWS = { ROWS[1], ROWS[2], ROWS[3], ROWS[4] }

-- user: { id, name, displayName }. other = true: окно для просмотра других, игрока задаёт view
function ProfileUi.new(canvas, user, other)
	return setmetatable({
		_canvas = canvas,
		_user = user,
		_other = other == true,
		_rows = other and OTHER_ROWS or ROWS,
		_profile = nil,
		_note = nil, -- вместо серии: игрок вышел или профиль не загрузился
		_metrics = nil,
		_window = nil,
		_values = {},
		_streak = nil, -- { frame, label }
		_sound = nil, -- { card, label, size }
	}, ProfileUi)
end

function ProfileUi:isOpen()
	return self._window ~= nil
end

-- Открыть профиль другого игрока. Числа придут позже (setProfile), до этого «...»
function ProfileUi:view(user)
	self._user, self._profile, self._note = user, nil, nil
	self:open()
end

function ProfileUi:setNote(text)
	self._note = text
	self:_render()
end

-- Игрок вышел из игры: уже показанные числа остаются, меняется только подпись
function ProfileUi:onLeft(userId)
	if self._window and self._user.id == userId then
		self:setNote("Ойыннан шықты")
	end
end

function ProfileUi:setProfile(profile)
	self._profile = profile
	self:_render()
end

function ProfileUi:close()
	if self._window then
		self._window.root:Destroy()
		self._window, self._values, self._streak, self._sound = nil, {}, nil, nil
	end
end

-- Экран изменился: открытое окно собирается заново
function ProfileUi:layout(m)
	self._metrics = m
	if self._window then
		self:open()
	end
end

local function dark(parent, name, color, x, y, w, h)
	local f = make("Frame", {
		Name = name,
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(w, h),
	}, parent)
	StudKit.corner(f, 9)
	StudKit.stroke(f, StudKit.COLORS.sheetEdge, 2.5)
	return f
end

local function heading(parent, name, text, x, y, w)
	StudKit.text(parent, {
		Name = name,
		Text = text,
		Max = 20,
		AlignX = LEFT,
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(w, TITLE_H - 2),
	})
end

-- Карточка игрока. tall: аватар слева, подписи справа от него; иначе всё столбиком
function ProfileUi:_card(parent, x, y, w, h, tall)
	local card = dark(parent, "Card", DARK, x, y, w, h)
	local BADGE = 24
	local textH = 26 + 20
	local avatar = tall and h - PAD * 2 - BADGE / 2 or math.min(w - PAD * 2, h - PAD * 2 - BADGE / 2 - textH - 8, 150)
	local ax = tall and PAD + 8 or (w - avatar) / 2
	local ay = tall and PAD or (h - avatar - BADGE / 2 - textH - 8) / 2
	local frame = make("Frame", {
		Name = "Avatar",
		BackgroundColor3 = AVATAR,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(ax, ay),
		Size = UDim2.fromOffset(avatar, avatar),
	}, card)
	StudKit.stroke(frame, WHITE, 3)
	local face = make("ImageLabel", {
		Name = "Face",
		BackgroundTransparency = 1,
		Image = ("rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150"):format(self._user.id),
		Size = UDim2.fromScale(1, 1),
	}, frame)
	for _, round in { frame, face } do
		make("UICorner", { CornerRadius = UDim.new(0.5, 0) }, round)
	end

	-- серия на нижнем крае аватара; у вышедшего или незагруженного игрока здесь пояснение
	local badgeW = tall and avatar + 20 or math.min(w - 16, 140)
	local badge = dark(card, "Streak", STREAK, ax + (avatar - badgeW) / 2, ay + avatar - BADGE / 2, badgeW, BADGE)
	badge.ZIndex = 3
	self._streak = {
		frame = badge,
		label = StudKit.text(badge, { Max = 17, Position = UDim2.fromOffset(6, 3), Size = UDim2.new(1, -12, 1, -6) }),
	}

	local tx = tall and ax + avatar + PAD * 2 or 6
	local ty = tall and (h - textH) / 2 or ay + avatar + BADGE / 2 + 8
	-- длинный ник обрезается многоточием, а не сжимается до нечитаемого
	local function text(name, value, max, dy, height, color)
		local label = StudKit.text(card, {
			Name = name,
			Text = value,
			Max = max,
			Color = color,
			AlignX = tall and LEFT or Enum.TextXAlignment.Center,
			Position = UDim2.fromOffset(tx, ty + dy),
			Size = UDim2.fromOffset(w - tx - 6, height),
		})
		label.TextTruncate = Enum.TextTruncate.AtEnd
		label:FindFirstChildOfClass("UITextSizeConstraint").MinTextSize = 13
	end
	text("DisplayName", self._user.displayName, 22, 0, 26)
	text("UserName", "@" .. self._user.name, 15, 26, 20, StudKit.COLORS.muted)
end

-- Звук клавиш игрока и, в своём профиле, пассы
function ProfileUi:_gear(parent, x, y, w, h)
	heading(parent, "SoundHeading", "Таңдалған дыбыс", x, y, w)
	local soundH = math.min(SOUND_MAX, h)
	local card = StudKit.card(parent, "Sound", "violet", x, y + TITLE_H, w, soundH)
	local label = StudKit.text(card, {
		Name = "PackName",
		Max = 22,
		Position = UDim2.fromOffset(soundH, soundH * 0.2),
		Size = UDim2.fromOffset(w - soundH - 8, soundH * 0.6),
		ZIndex = 3,
	})
	label.TextWrapped = true
	self._sound = { card = card, label = label, size = soundH }
	y += TITLE_H + soundH
	if not self._other then
		-- пассов у игры ещё нет, поэтому нет их и у игрока
		heading(parent, "PassHeading", "Менің пасстарым", x, y + 8, w)
		StudKit.text(parent, {
			Name = "Passes",
			Text = "Әзірге жоқ",
			Color = StudKit.COLORS.muted,
			Max = 20,
			AlignX = LEFT,
			Position = UDim2.fromOffset(x, y + 8 + TITLE_H),
			Size = UDim2.fromOffset(w, 22),
		})
	end
end

-- Счётчики в две колонки: сверху подпись, под ней число
function ProfileUi:_stats(parent, x, y, w, h)
	heading(parent, "Heading", "Барлық уақытта", x, y, w)
	local rows = self._rows
	local lines = math.ceil(#rows / 2)
	local cellW = (w - CELL_GAP) / 2
	local cellH = math.min(CELL_MAX, (h - TITLE_H - CELL_GAP * (lines - 1)) / lines)
	for i, row in rows do
		local cell = dark(
			parent,
			"Row_" .. row[3],
			StudKit.COLORS.panel,
			x + (i - 1) % 2 * (cellW + CELL_GAP),
			y + TITLE_H + (i - 1) // 2 * (cellH + CELL_GAP),
			cellW,
			cellH
		)
		local size = math.min(cellH - 12, 40)
		StudKit.picture(cell, StudKit.ICONS[row[1]], 6, (cellH - size) / 2, size, size)
		local textX = size + 12
		local function line(name, top, height, max, color)
			return StudKit.text(cell, {
				Name = name,
				Color = color,
				Max = max,
				AlignX = LEFT,
				Position = UDim2.fromOffset(textX, cellH * top),
				Size = UDim2.fromOffset(cellW - textX - 6, cellH * height),
			})
		end
		line("Label", 0.1, 0.36, 17, StudKit.COLORS.muted).Text = row[2]
		self._values[i] = line("Value", 0.48, 0.44, 22)
	end
end

function ProfileUi:open()
	self:close()
	local m = self._metrics
	local tall = m.portrait
	local size = tall and TALL or WIDE
	local win = StudKit.window(self._canvas, {
		Name = "Profile",
		W = math.min(m.W - MARGIN * 2, size.w),
		H = math.min(m.H - MARGIN * 2, size.h),
		Title = self._other and "Ойыншы профилі" or "Профиль",
		Icon = StudKit.ICONS.player,
		Theme = "blue",
		Sheet = StudKit.sheetHeader(m),
		ZIndex = 20,
		OnClose = function()
			self:close()
		end,
	})
	self._window = win

	local body, x, y = win.body, PAD, PAD + 2
	local w, h = win.W - PAD * 2, win.H - y - PAD
	if tall then
		self:_card(body, x, y, w, TALL.head, true)
		y += TALL.head + GAP
		local statsH = TITLE_H + math.ceil(#self._rows / 2) * (58 + CELL_GAP) - CELL_GAP
		self:_stats(body, x, y, w, statsH)
		self:_gear(body, x, y + statsH + GAP, w, 60)
	else
		local side, middle = math.clamp(w * 0.26, 140, 190), math.clamp(w * 0.28, 160, 210)
		self:_card(body, x, y, side, h, false)
		self:_gear(body, x + side + GAP, y, middle, h - TITLE_H * 2 - 30)
		self:_stats(body, x + side + middle + GAP * 2, y, w - side - middle - GAP * 2, h)
	end
	self:_render()
end

function ProfileUi:_render()
	if not self._window then
		return
	end
	local profile, note = self._profile, self._note
	local empty = note and "—" or "..." -- «...» пока профиль грузится, «—» если уже не загрузится
	for i, row in self._rows do
		local value = profile and (profile[row[3]] or 0)
		self._values[i].Text = not value and empty or row[4] and row[4](value) or ("%d"):format(value)
	end
	self._streak.label.Text = note or ("Серия: %d"):format(profile and profile.streak or 0)
	self._streak.frame.BackgroundColor3 = note and NOTE or STREAK

	local sound = self._sound
	local pack = profile and KeySoundsConfig.get(profile.equipped)
	sound.label.Text = pack and pack.Name or empty
	local key = sound.card:FindFirstChild("Key")
	if key then
		key:Destroy()
	end
	StudKit.packKey(sound.card, pack and pack.Id, 12, sound.size * 0.16, sound.size * 0.66)
end

return ProfileUi
