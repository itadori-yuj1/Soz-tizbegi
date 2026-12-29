-- Магазин звуковых паков (экран на весь экран): список паков с кнопками
-- «Тыңдау» (прослушать), «Сатып алу» (купить за монеты), R$ (за Robux), «Таңдау» (выбрать).
-- Сам ничего не покупает: вызывает колбэки, а решения принимает сервер.

local KeySoundsConfig = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("KeySoundsConfig"))

local ShopUi = {}
ShopUi.__index = ShopUi

local FONT = Enum.Font.Arimo
local WHITE = Color3.new(1, 1, 1)
local GOLD = Color3.fromRGB(255, 200, 60)
local BLUE = Color3.fromRGB(50, 110, 200)
local GREEN = Color3.fromRGB(60, 160, 100)
local GREY = Color3.fromRGB(90, 92, 104)

local function make(class, props, parent)
	local inst = Instance.new(class)
	for k, v in props do
		inst[k] = v
	end
	inst.Parent = parent
	return inst
end

local function corner(parent, radius)
	return make("UICorner", { CornerRadius = UDim.new(radius or 0.2, 0) }, parent)
end

-- callbacks: { buyCoins(id), buyRobux(id), equip(id), preview(id) }
function ShopUi.new(gui, callbacks)
	return setmetatable({ _gui = gui, _cb = callbacks, _profile = nil, _overlay = nil, _list = nil, _coins = nil }, ShopUi)
end

function ShopUi:setProfile(profile)
	self._profile = profile
	if self._overlay then
		self:_render()
	end
end

function ShopUi:isOpen()
	return self._overlay ~= nil
end

function ShopUi:close()
	if self._overlay then
		self._overlay:Destroy()
		self._overlay, self._list, self._coins = nil, nil, nil
	end
end

function ShopUi:open()
	self:close()
	local o = make("Frame", { Name = "Shop", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(24, 26, 38), ZIndex = 5 }, self._gui)
	self._overlay = o

	make("TextLabel", {
		Position = UDim2.fromScale(0.03, 0.03),
		Size = UDim2.fromScale(0.4, 0.09),
		BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = GOLD,
		Font = FONT,
		TextScaled = true,
		Text = "Дүкен",
		ZIndex = 6,
	}, o)
	self._coins = make("TextLabel", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(0.78, 0.04),
		Size = UDim2.fromScale(0.34, 0.07),
		BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = WHITE,
		Font = FONT,
		TextScaled = true,
		Text = "",
		ZIndex = 6,
	}, o)
	local close = make("TextButton", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(0.98, 0.03),
		Size = UDim2.fromScale(0.17, 0.09),
		BackgroundColor3 = Color3.fromRGB(150, 60, 60),
		TextColor3 = WHITE,
		Font = FONT,
		TextScaled = true,
		Text = "Жабу",
		ZIndex = 6,
	}, o)
	corner(close, 0.2)
	close.Activated:Connect(function()
		self:close()
	end)

	make("TextLabel", {
		Position = UDim2.fromScale(0.03, 0.12),
		Size = UDim2.fromScale(0.94, 0.05),
		BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = Color3.fromRGB(180, 184, 200),
		Font = FONT,
		TextScaled = true,
		Text = "Пернетақта дыбыстары",
		ZIndex = 6,
	}, o)

	self._list = make("ScrollingFrame", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.19),
		Size = UDim2.fromScale(0.96, 0.78),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ZIndex = 6,
	}, o)
	make("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, self._list)

	self:_render()
end

function ShopUi:_render()
	if not self._list then
		return
	end
	for _, child in self._list:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	local profile = self._profile
	self._coins.Text = profile and ("Монеталар: %d"):format(profile.coins) or "Жүктелуде..."

	for i, pack in KeySoundsConfig.Packs do
		if not KeySoundsConfig.isAvailable(pack) then
			continue
		end
		local owned = profile ~= nil and profile.owned[pack.Id] == true
		local equipped = profile ~= nil and profile.equipped == pack.Id
		local card = make("Frame", {
			Size = UDim2.new(1, -10, 0, 78),
			LayoutOrder = i,
			BackgroundColor3 = Color3.fromRGB(50, 54, 72),
			ZIndex = 6,
		}, self._list)
		corner(card, 0.15)
		make("TextLabel", {
			Position = UDim2.fromScale(0.02, 0.08),
			Size = UDim2.fromScale(0.36, 0.84),
			BackgroundTransparency = 1,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextColor3 = WHITE,
			Font = FONT,
			TextScaled = true,
			Text = pack.Name,
			ZIndex = 7,
		}, card)

		local row = make("Frame", {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.fromScale(0.99, 0.5),
			Size = UDim2.fromScale(0.6, 0.76),
			BackgroundTransparency = 1,
			ZIndex = 7,
		}, card)
		make("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			HorizontalAlignment = Enum.HorizontalAlignment.Right,
			Padding = UDim.new(0.02, 0),
		}, row)

		local function button(text, color, cb)
			local b = make("TextButton", {
				Size = UDim2.fromScale(0.31, 1),
				BackgroundColor3 = color,
				TextColor3 = WHITE,
				Font = FONT,
				TextScaled = true,
				Text = text,
				ZIndex = 8,
			}, row)
			corner(b, 0.2)
			if cb then
				b.Activated:Connect(cb)
			end
			return b
		end

		button("Тыңдау", GREY, function()
			self._cb.preview(pack.Id)
		end)

		if equipped then
			button("Таңдалған", GREEN, nil)
		elseif owned then
			button("Таңдау", BLUE, function()
				self._cb.equip(pack.Id)
			end)
		else
			local canAfford = profile ~= nil and profile.coins >= pack.Price
			button(("%d мон."):format(pack.Price), canAfford and GOLD or GREY, function()
				self._cb.buyCoins(pack.Id)
			end)
			if pack.ProductId > 0 then
				button("R$", Color3.fromRGB(0, 150, 90), function()
					self._cb.buyRobux(pack.Id)
				end)
			end
		end
	end
end

return ShopUi
