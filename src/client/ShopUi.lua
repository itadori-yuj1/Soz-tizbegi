-- Магазин звуковых паков (окно): список паков с кнопками
-- «Тыңдау» (прослушать), «$N» (купить за виртуальные доллары), R$ (за Robux), «Таңдау» (выбрать).
-- Узкое окно: в карточке название сверху, кнопки под ним. Телефон горизонтально и ПК: всё в одну строку.
-- Сам ничего не покупает: вызывает колбэки, а решения принимает сервер.
-- Второй режим — инвентарь «Заттар»: те же карточки, но только свои паки и без цен.

local KeySoundsConfig = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("KeySoundsConfig"))
local StudKit = require(script.Parent.StudKit)

local ShopUi = {}
ShopUi.__index = ShopUi

local make = StudKit.make

local MARGIN = 8
local MAX_W, MAX_H = 662, 640
local PAD = 12 -- отступ внутри окна и карточки
local BUTTON_H, BUTTON_GAP = 46, 8
local MAX_BUTTON_W = 132

-- callbacks: { buyCash(id), buyRobux(id), equip(id), preview(id) }. inventory = true: окно «Заттар»
function ShopUi.new(canvas, callbacks, inventory)
	return setmetatable({
		_canvas = canvas,
		_cb = callbacks,
		_inventory = inventory == true,
		_profile = nil,
		_metrics = nil,
		_window = nil,
		_list = nil,
		_cash = nil,
	}, ShopUi)
end

function ShopUi:setProfile(profile)
	self._profile = profile
	if self._window then
		self:_render()
	end
end

function ShopUi:isOpen()
	return self._window ~= nil
end

function ShopUi:close()
	if self._window then
		self._window.root:Destroy()
		self._window, self._list, self._cash = nil, nil, nil
	end
end

-- Экран изменился: окно зависит от размера, поэтому открытое собирается заново
function ShopUi:layout(m)
	self._metrics = m
	if self._window then
		self:open()
	end
end

function ShopUi:open()
	self:close()
	local m = self._metrics
	local win = StudKit.window(self._canvas, {
		Name = self._inventory and "Inventory" or "Shop",
		W = math.min(m.W - MARGIN * 2, MAX_W),
		H = math.min(m.H - MARGIN * 2, MAX_H),
		Title = self._inventory and "Заттар" or "Дүкен",
		Theme = self._inventory and "teal" or "yellow",
		ZIndex = 20,
		OnClose = function()
			self:close()
		end,
	})
	self._window = win

	StudKit.text(win.body, {
		Name = "Subtitle",
		Text = "Пернетақта дыбыстары",
		Color = StudKit.COLORS.muted,
		Max = 18,
		AlignX = Enum.TextXAlignment.Left,
		Position = UDim2.fromOffset(PAD, 18),
		Size = UDim2.fromOffset(win.W - PAD * 3 - 124, 24),
	})
	if not self._inventory then
		local pill, count = StudKit.cashPill(win.body, {})
		StudKit.place(pill, win.W - PAD - 124, 10, 124, 40)
		self._cash = count
	end

	self._list = make("ScrollingFrame", {
		Name = "List",
		Position = UDim2.fromOffset(PAD, 62),
		Size = UDim2.fromOffset(win.W - PAD * 2, win.H - 62 - PAD),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
	}, win.body)
	make("UIListLayout", { Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder }, self._list)
	-- место под обводку карточек и полосу прокрутки
	make("UIPadding", {
		PaddingTop = UDim.new(0, 3),
		PaddingBottom = UDim.new(0, 3),
		PaddingLeft = UDim.new(0, 3),
		PaddingRight = UDim.new(0, 10),
	}, self._list)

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
	if self._cash then
		self._cash.Text = profile and ("%d"):format(profile.cash) or "..." -- «...» пока профиль грузится
	end

	local portrait = self._metrics.portrait
	local cardW = self._window.W - PAD * 2 - 13
	for i, pack in KeySoundsConfig.Packs do
		if not KeySoundsConfig.isAvailable(pack) then
			continue
		end
		local owned = profile ~= nil and profile.owned[pack.Id] == true
		if self._inventory and not owned then
			continue
		end
		local equipped = profile ~= nil and profile.equipped == pack.Id

		-- { подпись, тема, действие }
		local buttons = { { "Тыңдау", "gray", function()
			self._cb.preview(pack.Id)
		end } }
		if equipped then
			table.insert(buttons, { "Таңдалған", "green" })
		elseif owned then
			table.insert(buttons, { "Таңдау", "blue", function()
				self._cb.equip(pack.Id)
			end })
		else
			local canAfford = profile ~= nil and profile.cash >= pack.Price
			table.insert(buttons, { ("$%d"):format(pack.Price), canAfford and "yellow" or "gray", function()
				self._cb.buyCash(pack.Id)
			end })
			if pack.ProductId > 0 then
				table.insert(buttons, { "R$", "green", function()
					self._cb.buyRobux(pack.Id)
				end })
			end
		end

		local n = #buttons
		local card = StudKit.inset(self._list, { Name = "Card_" .. pack.Id, LayoutOrder = i, Color = Color3.fromRGB(34, 44, 56) })
		local buttonW, buttonsX, buttonsY, nameW
		if portrait then
			buttonW = (cardW - PAD * 2 - (n - 1) * BUTTON_GAP) / n
			buttonsX, buttonsY = PAD, 46
			nameW = cardW - PAD * 2
			card.Size = UDim2.fromOffset(cardW, 46 + BUTTON_H + PAD)
		else
			buttonW = math.min(MAX_BUTTON_W, (cardW * 0.62 - (n - 1) * BUTTON_GAP) / n)
			buttonsX, buttonsY = cardW - PAD - n * buttonW - (n - 1) * BUTTON_GAP, 14
			nameW = buttonsX - PAD * 2
			card.Size = UDim2.fromOffset(cardW, BUTTON_H + 28)
		end
		StudKit.text(card, {
			Name = "PackName",
			Text = pack.Name,
			Max = 20,
			AlignX = Enum.TextXAlignment.Left,
			Position = UDim2.fromOffset(PAD, portrait and 12 or 20),
			Size = UDim2.fromOffset(nameW, portrait and 26 or 34),
			ZIndex = 2,
		})
		for k, b in buttons do
			local btn = StudKit.button(card, { Name = "Action" .. k, Text = b[1], Theme = b[2], Max = 19, ZIndex = 2, OnActivated = b[3] })
			StudKit.place(btn, buttonsX + (k - 1) * (buttonW + BUTTON_GAP), buttonsY, buttonW, BUTTON_H)
		end
	end
end

return ShopUi
