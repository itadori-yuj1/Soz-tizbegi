-- Общий стиль и раскладка интерфейса: «стад»-кнопки, окна, плашки, масштаб под телефон (горизонтально) и ПК.
--
-- Темы кнопок, блики (stripes), слои кнопки и тайминги нажатия взяты из Stud UI Clean Roblox
-- (c) 2026 TemporaryLooker22, MIT: https://github.com/TemporaryLooker22/Stud-UI-Clean-Roblox
-- Полный текст лицензии: THIRD_PARTY_NOTICES.md в корне репозитория.
--
-- Отличия от оригинала:
--   * есть эталон для горизонтального телефона (в оригинале только 1050x620) и для узкого окна;
--   * шрифт Arimo: в нём есть ә ғ қ ң ө ұ ү һ і;
--   * лицо кнопки — Frame, а не CanvasGroup (дешевле на телефоне);
--   * без размытия, смены FOV и скрытия чужих GUI: камерой управляет TableCamera.

local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")

local KeySoundPlayer = require(script.Parent:WaitForChild("KeySoundPlayer"))

local StudKit = {}

local RGB = Color3.fromRGB
local WHITE = Color3.new(1, 1, 1)

StudKit.FONT = Font.new("rbxasset://fonts/families/Arimo.json", Enum.FontWeight.Bold)

-- Иконка виртуальных долларов, одна на весь интерфейс: Currency/Cash/Green Cash 1st Outline.
-- Рядом с ней пишется только число; знак $ ставится там, где иконки нет («$150», «+$10»).
StudKit.CURRENCY_ICON_ID = "rbxassetid://88694661500877"
-- Плитки лобби «Сыйлық», «Заттар», «Шақыру» и «Рейтинг»
StudKit.REWARDS_ICON_ID = "rbxassetid://117389287600152" -- Item/Gift/Red Gift 1st Outline
StudKit.INVENTORY_ICON_ID = "rbxassetid://128512969418141" -- Item/Backpack/Backpack 1st Outline
StudKit.INVITE_ICON_ID = "rbxassetid://73659702190059" -- Player/Add Player/Add Player 1st Outline
StudKit.RATING_ICON_ID = "rbxassetid://85191169051998" -- Item/Trophy/Golden Trophy 1st Outline

-- ID из src/CheckUIIcons.luau. Картинки только украшают: если какая-то не загрузится, подписи и фон остаются.
-- Текстуры «стадов» из оригинала (140544932962041) здесь нет: чужим играм она не отдаётся.
StudKit.ICONS = {
	cash = StudKit.CURRENCY_ICON_ID,
	cart = "rbxassetid://118530114512540", -- Main/Shopping Cart/Red Shopping Cart 1st Outline
	practice = "rbxassetid://102422093979712", -- Item/Target/Target 1st Outline
	heart = "rbxassetid://123551223225225", -- Heart/Heart 1st Outline
	fire = "rbxassetid://110569308449201", -- Main/Fire 2/Fire Outline
	trophy = StudKit.RATING_ICON_ID,
	star = "rbxassetid://105103627769338", -- Main/Star/Golden Star 1st Outline
	book = "rbxassetid://116366045684496", -- Item/Book/Blue Book 1st Outline
	clock = "rbxassetid://77081812380832", -- Item/Clock/Clock 1st Outline
	player = "rbxassetid://84565274576236", -- Player/Player/Player 1st Outline
	group = "rbxassetid://118172592365461", -- Player/Player/4 Players 1st Outline
	check = "rbxassetid://75340450258025", -- UI/Checkmark/Checkmark 1st Outline
	chest = "rbxassetid://96112047202196", -- Item/Chest/Chest 1st Outline
	medal = "rbxassetid://101110170593107", -- Item/Medal/Golden Medal 1st Outline
	ticket = "rbxassetid://121825811165728", -- Ticket/Golden Ticket 1st Outline
	crown = "rbxassetid://99075977473111", -- Crown/Crown 1st Outline
	lock = "rbxassetid://99673707827333", -- Lock/Lock 1st Outline
	gear = "rbxassetid://75107759162473", -- Main/Settings/Settings 1 1st Outline
}

StudKit.COLORS = {
	gold = RGB(255, 210, 63),
	danger = RGB(255, 122, 122),
	muted = RGB(200, 208, 218),
	inset = RGB(20, 30, 36),
	insetStroke = RGB(8, 12, 14),
	insetLine = RGB(75, 125, 145),
	textStroke = RGB(12, 20, 26),
	sheet = RGB(43, 37, 52), -- тело окон лобби (StudKit.window, Sheet)
	sheetEdge = RGB(18, 14, 24),
	panel = RGB(62, 53, 76), -- плашка внутри такого окна
}

local function seq(...)
	local colors = { ... }
	local points = {}
	for i, c in colors do
		points[i] = ColorSequenceKeypoint.new((i - 1) / (#colors - 1), c)
	end
	return ColorSequence.new(points)
end

-- face: градиент лица; lip: нижняя грань («толщина»); edge: внешний контур; text: обводка подписи
StudKit.THEMES = {
	green = {
		face = seq(RGB(200, 254, 3), RGB(120, 254, 0), RGB(50, 251, 16)),
		lip = seq(RGB(8, 131, 6), RGB(22, 102, 10)),
		edge = RGB(15, 51, 4),
		text = RGB(26, 36, 2),
	},
	red = {
		face = seq(RGB(253, 2, 122), RGB(255, 0, 77), RGB(239, 2, 14)),
		lip = seq(RGB(140, 0, 0), RGB(98, 4, 7)),
		edge = RGB(42, 4, 16),
		text = RGB(38, 2, 10),
	},
	blue = {
		face = seq(RGB(143, 227, 252), RGB(79, 180, 253), RGB(12, 120, 239)),
		lip = seq(RGB(2, 68, 125), RGB(9, 58, 90)),
		edge = RGB(1, 46, 51),
		text = RGB(2, 40, 38),
	},
	yellow = {
		face = seq(RGB(255, 240, 130), RGB(255, 206, 50), RGB(255, 160, 0)),
		lip = seq(RGB(170, 100, 0), RGB(120, 60, 0)),
		edge = RGB(60, 32, 0),
		text = RGB(70, 40, 0),
	},
	purple = {
		face = seq(RGB(226, 130, 255), RGB(170, 60, 255), RGB(120, 20, 230)),
		lip = seq(RGB(90, 10, 150), RGB(60, 0, 110)),
		edge = RGB(30, 0, 50),
		text = RGB(40, 0, 60),
	},
	gray = {
		face = seq(RGB(230, 234, 240), RGB(190, 196, 206), RGB(150, 160, 176)),
		lip = seq(RGB(90, 98, 110), RGB(60, 66, 76)),
		edge = RGB(30, 34, 40),
		text = RGB(40, 44, 52),
	},
	-- две темы ниже свои (для клавиш): спокойные, чтобы 41 буква не рябила
	slate = {
		face = seq(RGB(104, 116, 140), RGB(76, 86, 108)),
		lip = seq(RGB(40, 46, 60), RGB(32, 37, 50)),
		edge = RGB(16, 20, 28),
		text = RGB(20, 24, 34),
	},
	teal = {
		face = seq(RGB(64, 178, 146), RGB(34, 134, 108)),
		lip = seq(RGB(14, 78, 62), RGB(10, 60, 48)),
		edge = RGB(4, 34, 28),
		text = RGB(4, 38, 30),
	},
	-- окна лобби: карточки, вкладки и кнопки внутри «листа»
	sky = {
		face = seq(RGB(164, 220, 250), RGB(92, 166, 226)),
		lip = seq(RGB(34, 84, 130), RGB(26, 66, 106)),
		edge = RGB(18, 26, 40),
		text = RGB(18, 34, 56),
	},
	grass = {
		face = seq(RGB(132, 232, 92), RGB(58, 184, 58)),
		lip = seq(RGB(24, 108, 36), RGB(18, 84, 28)),
		edge = RGB(14, 30, 18),
		text = RGB(12, 50, 18),
	},
	forest = {
		face = seq(RGB(72, 152, 78), RGB(40, 106, 50)),
		lip = seq(RGB(22, 66, 30), RGB(16, 50, 24)),
		edge = RGB(12, 24, 16),
		text = RGB(10, 36, 16),
	},
	violet = {
		face = seq(RGB(184, 142, 255), RGB(118, 72, 218)),
		lip = seq(RGB(66, 34, 140), RGB(50, 26, 112)),
		edge = RGB(24, 14, 44),
		text = RGB(38, 18, 78),
	},
	navy = {
		face = seq(RGB(78, 62, 158), RGB(50, 38, 116)),
		lip = seq(RGB(30, 22, 74), RGB(24, 18, 60)),
		edge = RGB(16, 12, 30),
		text = RGB(20, 14, 48),
	},
	coral = {
		face = seq(RGB(250, 132, 142), RGB(226, 72, 96)),
		lip = seq(RGB(134, 26, 48), RGB(106, 20, 38)),
		edge = RGB(44, 10, 20),
		text = RGB(70, 12, 28),
	},
	-- только для шапки магазина: радуга идёт слева направо
	rainbow = {
		face = seq(
			RGB(240, 104, 92),
			RGB(250, 170, 70),
			RGB(248, 226, 92),
			RGB(116, 228, 104),
			RGB(84, 214, 240),
			RGB(150, 96, 244)
		),
		turn = 0,
		lip = seq(RGB(66, 34, 140), RGB(50, 26, 112)),
		edge = RGB(24, 14, 44),
		text = RGB(40, 24, 48),
	},
}

function StudKit.make(class, props, parent)
	local inst = Instance.new(class)
	for k, v in props do
		inst[k] = v
	end
	inst.Parent = parent
	return inst
end
local make = StudKit.make

function StudKit.corner(parent, px)
	return make("UICorner", { CornerRadius = UDim.new(0, px) }, parent)
end

function StudKit.stroke(parent, color, thickness, transparency)
	return make("UIStroke", {
		Color = color,
		Thickness = thickness,
		Transparency = transparency or 0,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, parent)
end

function StudKit.gradient(parent, colors)
	return make("UIGradient", { Color = colors, Rotation = 90 }, parent)
end

-- Прямоугольник в пикселях холста. Якорь в центре, чтобы нажатие сжимало элемент к середине.
function StudKit.place(obj, x, y, w, h)
	obj.AnchorPoint = Vector2.new(0.5, 0.5)
	obj.Position = UDim2.fromOffset(x + w / 2, y + h / 2)
	obj.Size = UDim2.fromOffset(w, h)
end

-- ===== экран =====

-- Эталонные размеры холста. Масштаб подбирается так, чтобы холст был НЕ МЕНЬШЕ эталона:
-- раскладку достаточно проверить на эталонах, на остальных экранах места только больше.
--   compact   — телефон горизонтально (основной режим на телефоне): под топбаром остаётся всего ~300 px высоты;
--   landscape — ПК, ноутбук, планшет;
--   portrait  — узкое высокое окно на ПК (телефон портрет не включает).
local REF = {
	compact = { size = Vector2.new(640, 300), max = 1.6 },
	landscape = { size = Vector2.new(1050, 620), max = 1.18 },
	portrait = { size = Vector2.new(390, 720), max = 1.6 },
}
local COMPACT_MAX_H = 430 -- px экрана: ниже этой высоты раскладка ПК стала бы слишком мелкой
local MIN_SCALE = 0.45

-- Чистый расчёт (отдельно, чтобы его можно было проверить без экрана)
function StudKit.metrics(size)
	local portrait = size.Y >= size.X
	local compact = not portrait and size.Y <= COMPACT_MAX_H
	local ref = REF[portrait and "portrait" or compact and "compact" or "landscape"]
	local scale = math.clamp(math.min(size.X / ref.size.X, size.Y / ref.size.Y), MIN_SCALE, ref.max)
	return { W = size.X / scale, H = size.Y / scale, scale = scale, portrait = portrait, compact = compact }
end

-- Свободная часть топбара справа от кнопок Roblox, в px холста (y отрицательный: это выше холста).
-- На горизонтальном телефоне туда уходит верхний ряд, иначе под сцену не остаётся места.
-- inset: GuiService.TopbarInset (px экрана), origin: левый верхний угол холста на экране
local STRIP_FALLBACK_X = 230 -- если Roblox не сообщил границы: правее меню, чата и голосового чата
function StudKit.strip(m, inset, originX, topbarH)
	local left, right, top, h = inset.Min.X - originX, inset.Max.X - originX, inset.Min.Y - topbarH, inset.Height
	if inset.Width < 1 or h < 1 then
		left, right, top, h = STRIP_FALLBACK_X, m.W * m.scale, -topbarH, topbarH
	end
	left, right = math.max(left, 0), math.min(right, m.W * m.scale)
	return { x = left / m.scale, y = top / m.scale, w = (right - left) / m.scale, h = h / m.scale }
end

-- Холст внутри ScreenGui с одним UIScale. Все размеры интерфейса — пиксели холста.
-- onLayout(fn): fn(metrics) сразу и при каждом изменении экрана (поворот, вырез, размер окна).
function StudKit.screen(gui)
	local canvas = make("Frame", { Name = "Canvas", BackgroundTransparency = 1 }, gui)
	local uiScale = make("UIScale", { Name = "WindowScale" }, canvas)
	local screen = { canvas = canvas, metrics = nil }
	local listeners = {}

	local function update()
		local size = gui.AbsoluteSize
		if size.X <= 0 or size.Y <= 0 then
			size = REF.landscape.size -- размер ещё не посчитан: обновится по сигналу
		end
		local m = StudKit.metrics(size)
		m.strip = StudKit.strip(m, GuiService.TopbarInset, gui.AbsolutePosition.X, GuiService:GetGuiInset().Y)
		m.touch = UserInputService.TouchEnabled -- внизу слева джойстик Roblox
		screen.metrics = m
		uiScale.Scale = m.scale
		canvas.Size = UDim2.fromOffset(m.W, m.H)
		for _, fn in listeners do
			fn(m)
		end
	end

	function screen.onLayout(fn)
		table.insert(listeners, fn)
		fn(screen.metrics)
	end

	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(update)
	GuiService:GetPropertyChangedSignal("TopbarInset"):Connect(update) -- кнопок Roblox стало больше или меньше
	update()
	return screen
end

-- ===== текст =====

-- Подпись с тёмной обводкой. Текст ужимается под рамку (Max — верхний предел), поэтому не обрезается.
function StudKit.text(parent, props)
	local label = make("TextLabel", {
		Name = props.Name or "Text",
		BackgroundTransparency = 1,
		FontFace = StudKit.FONT,
		Text = props.Text or "",
		TextColor3 = props.Color or WHITE,
		TextXAlignment = props.AlignX or Enum.TextXAlignment.Center,
		TextScaled = true,
		AnchorPoint = props.AnchorPoint or Vector2.zero,
		Position = props.Position or UDim2.new(),
		Size = props.Size or UDim2.fromScale(1, 1),
		ZIndex = props.ZIndex or 1,
	}, parent)
	make("UITextSizeConstraint", { MaxTextSize = props.Max or 22 }, label)
	make("UIStroke", {
		Color = props.Stroke or StudKit.COLORS.textStroke,
		Thickness = props.Thickness or 2,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual,
	}, label)
	return label
end

-- ===== фактура =====

-- Жёсткие диагональные блики: белая рамка, у которой скачет прозрачность градиента
local function stripes(bands)
	local e = 0.001
	local points = { NumberSequenceKeypoint.new(0, 1) }
	for _, b in bands do
		table.insert(points, NumberSequenceKeypoint.new(b[1], 1))
		table.insert(points, NumberSequenceKeypoint.new(b[1] + e, b[3]))
		table.insert(points, NumberSequenceKeypoint.new(b[2], b[3]))
		table.insert(points, NumberSequenceKeypoint.new(b[2] + e, 1))
	end
	table.insert(points, NumberSequenceKeypoint.new(1, 1))
	return NumberSequence.new(points)
end
local SHINE = stripes({ { 0.326, 0.391, 0.74 }, { 0.538, 0.572, 0.76 }, { 0.641, 0.694, 0.79 } })

-- Лицо кнопки или шапки: градиент, блики, светлый внутренний кант. corner: скругление в px, nil — прямые углы
local function dressFace(face, theme, corner)
	local fill = StudKit.gradient(face, theme.face)
	fill.Name = "Fill"
	fill.Rotation = theme.turn or 90
	local shine = make("Frame", { Name = "Shine", BackgroundColor3 = WHITE, BorderSizePixel = 0, Size = UDim2.fromScale(1, 1) }, face)
	make("UIGradient", { Transparency = SHINE, Rotation = 60.57 }, shine)
	local line = make("Frame", {
		Name = "InnerLine",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(1, 1),
		Size = UDim2.new(1, -2, 1, -2),
		ZIndex = 2,
	}, face)
	StudKit.stroke(line, WHITE, 1, 0.3)
	if corner then
		for _, part in { face, shine } do
			StudKit.corner(part, corner)
		end
		StudKit.corner(line, corner - 1)
	end
end

-- ===== кнопка =====

local HOVER = TweenInfo.new(0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local PRESS = TweenInfo.new(0.05, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local RELEASE = TweenInfo.new(0.12, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

local function isPress(input)
	return input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1
end

-- onChange(true/false): палец или мышь прижали / отпустили (в том числе увели с кнопки)
function StudKit.onPress(button, onChange)
	button.InputBegan:Connect(function(input)
		if isPress(input) then
			onChange(true)
		end
	end)
	button.InputEnded:Connect(function(input)
		if isPress(input) then
			onChange(false)
		end
	end)
	button.MouseLeave:Connect(function()
		onChange(false)
	end)
end

-- Нажатие кнопки меню: щелчок и действие. Клавиши и плитки букв звучат сами, им это не нужно
function StudKit.onClick(button, callback)
	return button.Activated:Connect(function(...)
		KeySoundPlayer.PlayClick()
		callback(...)
	end)
end

-- Кнопка чуть растёт под мышью и сжимается при нажатии
local function springy(b, hover)
	local scale = make("UIScale", { Name = "ButtonScale" }, b)
	local over = false
	b.MouseEnter:Connect(function()
		-- на сенсорном экране «наведения» нет: иначе кнопка осталась бы увеличенной после касания
		if UserInputService.PreferredInput ~= Enum.PreferredInput.Touch then
			over = true
			TweenService:Create(scale, HOVER, { Scale = hover }):Play()
		end
	end)
	b.MouseLeave:Connect(function()
		over = false
	end)
	StudKit.onPress(b, function(down)
		local goal = down and 0.94 or (over and hover or 1)
		TweenService:Create(scale, down and PRESS or RELEASE, { Scale = goal }):Play()
	end)
end

-- props: Name, Text, Theme, Max, Icon, IconSize, ZIndex, LayoutOrder, OnActivated, Round (скруглённая, для «листа»).
-- Место задаёт StudKit.place.
local ROUND = 9
function StudKit.button(parent, props)
	local theme = StudKit.THEMES[props.Theme or "blue"]
	local b = make("TextButton", {
		Name = props.Name or "Button",
		AutoButtonColor = false,
		BackgroundColor3 = theme.edge,
		BorderSizePixel = 0,
		Text = "",
		ZIndex = props.ZIndex or 1,
		LayoutOrder = props.LayoutOrder or 0,
	}, parent)
	-- у скруглённой грань лежит под всем лицом: иначе в углах был бы просвет
	local lip = make("Frame", {
		Name = "Lip",
		BackgroundColor3 = WHITE,
		BorderSizePixel = 0,
		Position = props.Round and UDim2.fromOffset(2, 2) or UDim2.new(0, 2, 1, -8),
		Size = props.Round and UDim2.new(1, -4, 1, -4) or UDim2.new(1, -4, 0, 6),
	}, b)
	StudKit.gradient(lip, theme.lip)
	if props.Round then
		StudKit.corner(b, ROUND)
		StudKit.corner(lip, ROUND - 2)
	end
	local face = make("Frame", {
		Name = "Face",
		BackgroundColor3 = WHITE,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		Position = UDim2.fromOffset(2, 2),
		Size = UDim2.new(1, -4, 1, -9),
		ZIndex = 2,
	}, b)
	dressFace(face, theme, props.Round and ROUND - 2 or nil)

	local left = 8
	if props.Icon then
		local size = props.IconSize or 30
		make("ImageLabel", {
			Name = "Icon",
			BackgroundTransparency = 1,
			Image = props.Icon,
			ScaleType = Enum.ScaleType.Fit,
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, 7, 0.5, -3),
			Size = UDim2.fromOffset(size, size),
			Rotation = -8,
			ZIndex = 3,
		}, b)
		left = 7 + size + 3
	end
	-- Выдавленная подпись: тёмная копия на 2 px ниже белой
	for i, name in { "Shadow", "Label" } do
		StudKit.text(b, {
			Name = name,
			Text = props.Text,
			Color = i == 1 and theme.text or WHITE,
			Stroke = theme.text,
			Max = props.Max or 22,
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, left, 0.5, i == 1 and -2 or -4),
			Size = UDim2.new(1, -left - 8, 0.62, 0),
			ZIndex = 3 + i,
		})
	end

	springy(b, 1.04)
	if props.OnActivated then
		StudKit.onClick(b, props.OnActivated)
	end
	return b
end

-- Число в красном кружке у правого верхнего угла. Возвращает setBadge(n): nil или 0 прячет его
local function countBadge(parent, size)
	local badge = make("Frame", {
		Name = "Count",
		Visible = false,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(1, -3, 0, 9),
		Size = size,
		BackgroundColor3 = RGB(232, 40, 52),
		BorderSizePixel = 0,
		ZIndex = 5,
	}, parent)
	make("UICorner", { CornerRadius = UDim.new(0.5, 0) }, badge)
	StudKit.stroke(badge, StudKit.COLORS.insetStroke, 2)
	local number = StudKit.text(badge, {
		Name = "Number",
		Thickness = 1,
		Max = 18,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.86, 0.8),
	})
	return function(n)
		badge.Visible = n ~= nil and n > 0
		number.Text = n and (n > 9 and "9+" or tostring(n)) or ""
	end
end

-- Квадратная плитка: крупная иконка, подпись поверх нижнего края, счётчик в углу.
-- props: Name, Text, Theme, Icon, OnActivated. Размер задаёт родитель, квадрат держит UIAspectRatioConstraint.
-- Возвращает кнопку и setBadge(n): число в красном кружке, nil или 0 прячет его.
local TILE_CORNER = 9
function StudKit.tile(parent, props)
	local theme = StudKit.THEMES[props.Theme or "blue"]
	local b = make("TextButton", {
		Name = props.Name or "Tile",
		AutoButtonColor = false,
		BackgroundColor3 = WHITE,
		BorderSizePixel = 0,
		Text = "",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
	}, parent)
	make("UIAspectRatioConstraint", { AspectRatio = 1 }, b)
	StudKit.corner(b, TILE_CORNER)
	StudKit.gradient(b, theme.face)
	StudKit.stroke(b, theme.edge, 3.5)
	local shine = make("Frame", { Name = "Shine", BackgroundColor3 = WHITE, BorderSizePixel = 0, Size = UDim2.fromScale(1, 1) }, b)
	StudKit.corner(shine, TILE_CORNER)
	make("UIGradient", { Transparency = SHINE, Rotation = 45 }, shine)
	local line = make("Frame", {
		Name = "InnerLine",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(2, 2),
		Size = UDim2.new(1, -4, 1, -4),
		ZIndex = 2,
	}, b)
	StudKit.corner(line, TILE_CORNER - 2)
	StudKit.stroke(line, WHITE, 1.5, 0.45)
	make("ImageLabel", {
		Name = "Icon",
		BackgroundTransparency = 1,
		Image = props.Icon,
		ScaleType = Enum.ScaleType.Fit,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.4),
		Size = UDim2.fromScale(0.76, 0.76),
		ZIndex = 3,
	}, b)
	-- подпись чуть шире плитки: «Жаттығу» остаётся крупным
	StudKit.text(b, {
		Name = "Label",
		Text = props.Text,
		Stroke = theme.edge,
		Thickness = 2.5,
		Max = 20,
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, 1),
		Size = UDim2.new(1, 2, 0.33, 0),
		ZIndex = 4,
	})
	local setBadge = countBadge(b, UDim2.fromScale(0.36, 0.36))
	springy(b, 1.06)
	if props.OnActivated then
		StudKit.onClick(b, props.OnActivated)
	end
	return b, setBadge
end

-- Кнопка-стрелка: размер задаёт рамка-родитель. Возвращает кнопку, рисунок стрелки и setBadge(n), как у плитки.
-- Стрелка собрана из рамок (картинки для неё в наборе нет): Rotation 0 — влево, 180 — вправо.
function StudKit.arrowButton(parent, props)
	local theme = StudKit.THEMES[props.Theme or "gray"]
	local b = make("TextButton", {
		Name = props.Name or "Arrow",
		AutoButtonColor = false,
		BackgroundColor3 = WHITE,
		BorderSizePixel = 0,
		Text = "",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
	}, parent)
	StudKit.corner(b, TILE_CORNER)
	StudKit.gradient(b, theme.face)
	StudKit.stroke(b, theme.edge, 3.5)
	local arrow = make("Frame", {
		Name = "Arrow",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.82, 0.82),
		ZIndex = 2,
	}, b)
	make("UIAspectRatioConstraint", { AspectRatio = 1 }, arrow)
	-- сначала тёмная подложка обеих половин, потом белые: обводка не перечёркивает угол
	for layer, look in { { StudKit.COLORS.textStroke, 0.84, 0.46 }, { WHITE, 0.62, 0.22 } } do
		for _, side in { -1, 1 } do
			local bar = make("Frame", {
				Name = "Bar",
				BackgroundColor3 = look[1],
				BorderSizePixel = 0,
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.47, 0.5 + side * 0.18),
				Size = UDim2.fromScale(look[2], look[3]),
				Rotation = side * 45,
				ZIndex = layer,
			}, arrow)
			make("UICorner", { CornerRadius = UDim.new(0.5, 0) }, bar)
		end
	end
	springy(b, 1.06)
	if props.OnActivated then
		StudKit.onClick(b, props.OnActivated)
	end
	return b, arrow, countBadge(b, UDim2.fromScale(0.55, 0.46))
end

-- ===== панели =====

-- Тёмная утопленная плашка (доллары, таймер, поле слова, карточки)
function StudKit.inset(parent, props)
	local f = make("Frame", {
		Name = props.Name or "Inset",
		BackgroundColor3 = props.Color or StudKit.COLORS.inset,
		BackgroundTransparency = props.Transparency or 0.1,
		BorderSizePixel = 0,
		ZIndex = props.ZIndex or 1,
		LayoutOrder = props.LayoutOrder or 0,
	}, parent)
	StudKit.corner(f, 6)
	StudKit.stroke(f, StudKit.COLORS.insetStroke, 2.5)
	local line = make("Frame", {
		Name = "InnerLine",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(2, 2),
		Size = UDim2.new(1, -4, 1, -4),
	}, f)
	StudKit.corner(line, 4)
	StudKit.stroke(line, StudKit.COLORS.insetLine, 1, 0.45)
	return f
end

-- Картинка, вписанная в прямоугольник
function StudKit.picture(parent, image, x, y, w, h)
	return make("ImageLabel", {
		Name = "Icon",
		BackgroundTransparency = 1,
		Image = image,
		ScaleType = Enum.ScaleType.Fit,
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(w, h),
		ZIndex = 2,
	}, parent)
end

-- Яркая скруглённая карточка «листа»: градиент темы, блики, тёмный контур
function StudKit.card(parent, name, theme, x, y, w, h)
	theme = StudKit.THEMES[theme]
	local f = make("Frame", {
		Name = name,
		BackgroundColor3 = WHITE,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(w, h),
	}, parent)
	dressFace(f, theme, ROUND)
	StudKit.stroke(f, theme.edge, 3)
	return f
end

-- Клавиша цвета звукового пака: картинок для паков нет, она нарисована рамками
local PACK_KEYS = {
	default_red = { RGB(255, 112, 112), RGB(206, 34, 48) },
	blue_clicky = { RGB(118, 190, 255), RGB(32, 104, 222) },
	brown_tactile = { RGB(206, 156, 112), RGB(128, 78, 44) },
	thocky_cream = { RGB(255, 246, 220), RGB(224, 198, 148) },
}
function StudKit.packKey(parent, packId, x, y, size)
	local colors = PACK_KEYS[packId] or { RGB(150, 160, 176), RGB(88, 98, 116) }
	local key = make("Frame", {
		Name = "Key",
		BackgroundColor3 = colors[2]:Lerp(Color3.new(), 0.35),
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(size, size),
		ZIndex = 2,
	}, parent)
	make("UICorner", { CornerRadius = UDim.new(0.18, 0) }, key)
	StudKit.stroke(key, StudKit.COLORS.sheetEdge, math.max(2, size * 0.04))
	local cap = make("Frame", {
		Name = "Cap",
		BackgroundColor3 = WHITE,
		BorderSizePixel = 0,
		Position = UDim2.fromScale(0.1, 0.05),
		Size = UDim2.fromScale(0.8, 0.74),
	}, key)
	make("UICorner", { CornerRadius = UDim.new(0.18, 0) }, cap)
	StudKit.gradient(cap, ColorSequence.new(colors[1], colors[2]))
	StudKit.text(cap, { Text = "Ә", Max = 60, Position = UDim2.fromScale(0.14, 0.1), Size = UDim2.fromScale(0.72, 0.8) })
	return key
end

-- Счётчик долларов без плашки: крупная иконка и число с обводкой, размер задаёт рамка
function StudKit.cashCounter(parent, props)
	local root = make("Frame", { Name = props.Name or "Cash", BackgroundTransparency = 1, ZIndex = props.ZIndex or 1 }, parent)
	make("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 6),
	}, root)
	local icon = make("ImageLabel", {
		Name = "Icon",
		BackgroundTransparency = 1,
		Image = StudKit.CURRENCY_ICON_ID,
		ScaleType = Enum.ScaleType.Fit,
		Size = UDim2.fromScale(1, 1),
		LayoutOrder = 1,
	}, root)
	make("UIAspectRatioConstraint", { AspectRatio = 1, DominantAxis = Enum.DominantAxis.Height }, icon)
	local count = StudKit.text(root, {
		Name = "Count",
		Text = props.Text or "0",
		Thickness = 3,
		Max = 40,
		AlignX = Enum.TextXAlignment.Left,
		Size = UDim2.fromScale(0.7, 0.86),
	})
	count.LayoutOrder = 2
	return root, count
end

-- Шапка «листа»: скруглена сверху, нижние углы закрыты полосой цвета тела. По ней разбросаны бледные буквы
local SHEET_CORNER = 14
local SHEET_LETTERS = { "Ә", "Қ", "Ң", "Ө", "Ұ", "Ғ", "Ү", "І", "Һ" }
local function dressSheet(window, header, headerH, width)
	StudKit.corner(window, SHEET_CORNER)
	header.Size = UDim2.new(1, 0, 0, headerH + SHEET_CORNER)
	for i = 1, width // 52 do
		make("TextLabel", {
			Name = "Letter",
			BackgroundTransparency = 1,
			FontFace = StudKit.FONT,
			Text = SHEET_LETTERS[(i - 1) % #SHEET_LETTERS + 1],
			TextColor3 = WHITE,
			TextTransparency = 0.82,
			TextSize = 20,
			Rotation = i % 2 == 0 and 12 or -12,
			Position = UDim2.fromOffset((i - 1) * 52 + 16, i % 2 == 0 and headerH - 26 or 3),
			Size = UDim2.fromOffset(24, 24),
		}, header)
	end
	for _, strip in { { StudKit.COLORS.sheet, SHEET_CORNER }, { StudKit.COLORS.sheetEdge, 3 } } do
		make("Frame", {
			Name = "HeaderEdge",
			BackgroundColor3 = strip[1],
			BorderSizePixel = 0,
			Position = UDim2.fromOffset(0, headerH),
			Size = UDim2.new(1, 0, 0, strip[2]),
		}, window)
	end
end

-- Окно по центру с затемнением позади. Возвращает { root, window, body, W, H, header } (W, H — размер тела,
-- header — { x, w, h }: свободная часть шапки правее иконки, заголовок занимает её левый край).
-- props: Name, W, H, Title, Icon (слева от заголовка), Theme (шапка), OnClose, ZIndex,
--   Sheet — скруглённое окно лобби; значение — высота шапки (StudKit.sheetHeader),
--   TitleW — ширина заголовка, если правее него в шапке стоит что-то ещё
local HEADER = 58
function StudKit.sheetHeader(m)
	return m.compact and 46 or 60
end
local BLEED = 200 -- затемнение выходит за холст: закрывает зону топбара и вырез
function StudKit.window(canvas, props)
	local root = make("Frame", {
		Name = props.Name,
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		ZIndex = props.ZIndex or 10,
	}, canvas)
	-- кнопка, а не Frame: не пропускает касания к тому, что под окном
	make("TextButton", {
		Name = "Backdrop",
		AutoButtonColor = false,
		Selectable = false,
		Text = "",
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.45,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(-BLEED, -BLEED),
		Size = UDim2.new(1, BLEED * 2, 1, BLEED * 2),
	}, root)

	local sheet = props.Sheet
	local headerH = sheet or HEADER
	local window = make("Frame", {
		Name = "Window",
		BackgroundColor3 = sheet and StudKit.COLORS.sheet or RGB(16, 22, 28),
		BackgroundTransparency = sheet and 0 or 0.08,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(props.W, props.H),
		ZIndex = 2,
	}, root)
	StudKit.stroke(window, RGB(2, 4, 3), 3)

	local header = make("Frame", {
		Name = "Header",
		BackgroundColor3 = WHITE,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		Size = UDim2.new(1, 0, 0, headerH),
	}, window)
	local theme = StudKit.THEMES[props.Theme or "blue"]
	dressFace(header, theme, sheet and SHEET_CORNER or nil)
	if sheet then
		dressSheet(window, header, headerH, props.W)
	end
	local titleX = 16
	if props.Icon and sheet then
		-- иконка крупнее шапки и чуть выступает за её угол, но не выше холста (поле окна 8 px)
		StudKit.picture(window, props.Icon, -5, -7, headerH + 12, headerH + 12).ZIndex = 3
		titleX = headerH + 13
	elseif props.Icon then
		StudKit.picture(window, props.Icon, 8, -3, 60, 60)
		titleX = 74
	end
	local closeSize = sheet and headerH - 8 or 46
	local free = props.W - titleX - (props.OnClose and closeSize + 22 or 16)
	StudKit.text(window, {
		Name = "Title",
		Text = props.Title,
		Max = 32,
		Thickness = 3,
		Stroke = theme.text,
		AlignX = props.OnClose and Enum.TextXAlignment.Left or Enum.TextXAlignment.Center,
		Position = UDim2.fromOffset(titleX, sheet and headerH * 0.14 or 9),
		Size = UDim2.fromOffset(props.TitleW or free, sheet and headerH * 0.72 or 40),
		ZIndex = 2,
	})
	if props.OnClose then
		local close = StudKit.button(window, {
			Name = "Close",
			Text = "X",
			Theme = "red",
			Max = 28,
			ZIndex = 3,
			Round = sheet ~= nil,
			OnActivated = props.OnClose,
		})
		StudKit.place(close, props.W - closeSize - 6, (headerH - closeSize) / 2, closeSize, closeSize)
	end
	local body = make("Frame", {
		Name = "Body",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, headerH),
		Size = UDim2.new(1, 0, 1, -headerH),
	}, window)

	local pop = make("UIScale", { Name = "Pop", Scale = 0.86 }, window)
	TweenService:Create(pop, TweenInfo.new(0.32, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	return {
		root = root,
		window = window,
		body = body,
		W = props.W,
		H = props.H - headerH,
		header = { x = titleX, w = free, h = headerH },
	}
end

return StudKit
