-- Магазин звуковых паков: покупка за виртуальные доллары, покупка за Robux (Developer Products), выбор пака.
-- Клиент только просит; решения (хватает ли долларов, куплен ли пак) принимает сервер.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local KeySoundsConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("KeySoundsConfig"))
local DataService = require(script.Parent.DataService)

local ShopService = {}

function ShopService.init(remotes)
	-- Снимок профиля -> клиенту
	DataService.setSyncHandler(function(player, snapshot)
		player:SetAttribute("Streak", snapshot.streak) -- огонёк над головой видят все игроки
		remotes.profileUpdate:FireClient(player, snapshot)
	end)

	remotes.requestProfile.OnServerEvent:Connect(function(player)
		local snapshot = DataService.snapshot(player)
		if snapshot then
			remotes.profileUpdate:FireClient(player, snapshot)
		end
	end)

	remotes.buyPack.OnServerEvent:Connect(function(player, packId, currency)
		if type(packId) ~= "string" then
			return
		end
		local pack = KeySoundsConfig.get(packId)
		if not pack or not KeySoundsConfig.isAvailable(pack) or DataService.owns(player, packId) then
			return
		end
		if currency == "cash" then
			if pack.Price > 0 and DataService.spendCash(player, pack.Price) then
				DataService.grantPack(player, packId)
			end
		elseif currency == "robux" then
			if pack.ProductId > 0 then
				MarketplaceService:PromptProductPurchase(player, pack.ProductId)
			end
		end
	end)

	remotes.equipPack.OnServerEvent:Connect(function(player, packId)
		if type(packId) == "string" then
			DataService.equip(player, packId)
		end
	end)

	-- Покупки за Robux
	local packByProduct = {}
	for _, pack in KeySoundsConfig.Packs do
		if pack.ProductId > 0 then
			packByProduct[pack.ProductId] = pack
		end
	end

	MarketplaceService.ProcessReceipt = function(info)
		local player = Players:GetPlayerByUserId(info.PlayerId)
		local pack = packByProduct[info.ProductId]
		if not player or not pack then
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
		if not DataService.owns(player, pack.Id) then
			if not DataService.grantPack(player, pack.Id) then
				return Enum.ProductPurchaseDecision.NotProcessedYet
			end
		end
		if not DataService.save(player) then
			return Enum.ProductPurchaseDecision.NotProcessedYet -- Roblox повторит позже
		end
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
end

return ShopService
