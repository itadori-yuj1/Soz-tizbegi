-- Огонёк с серией побед над игроками. Число приходит с сервера атрибутом Streak на Player.
-- Таблички собирает каждый клиент у себя: в мире и на сервере ничего не появляется.
--   * серии нет (0) — огонька нет;
--   * стоит выше ника и не поверх сцены (AlwaysOnTop = false): таблички столов остаются над ним;
--   * размер = часть в стадах + часть в px: вблизи не закрывает экран, вдали число ещё читается;
--   * во время своей партии скрыт у всех: иначе попадает в кадр камеры.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local StudKit = require(script.Parent.StudKit)

local StreakBadges = {}

local STUDS, PIXELS = 1.3, 18 -- размер огонька: стады + px
local HEIGHT = 2.6 -- низ огонька над серединой головы, стады: ник Roblox помещается под ним
local OWN_HEIGHT = 1.5 -- над собой ниже: свой ник Roblox не показывает
local MAX_DISTANCE = 70
local REFRESH = 0.3 -- персонаж может появиться или догрузиться (стриминг) в любой момент

local badges = {} -- [Player] = { gui, icon, count }
local parent = nil
local hidden = false

local function iconFor(player)
	local own = Config.STREAK_ICON_BY_USER[player.UserId]
	return own or (Config.STREAK_ICON ~= "" and Config.STREAK_ICON) or StudKit.ICONS.fire
end

-- Огонёк с числом. Отдельно от игроков, чтобы его можно было проверить в редакторе.
function StreakBadges.build(gui, icon)
	gui.Size = UDim2.new(STUDS, PIXELS, STUDS, PIXELS)
	gui.StudsOffsetWorldSpace = Vector3.new(0, HEIGHT, 0)
	gui.SizeOffset = Vector2.new(0, 0.5) -- точка привязки — низ огонька
	gui.MaxDistance = MAX_DISTANCE
	gui.AlwaysOnTop = false
	gui.LightInfluence = 0
	local image = StudKit.make("ImageLabel", {
		Name = "Icon",
		BackgroundTransparency = 1,
		Image = icon,
		ScaleType = Enum.ScaleType.Fit,
		Size = UDim2.fromScale(1, 1),
	}, gui)
	local count = StudKit.text(gui, {
		Name = "Count",
		Max = 60,
		Thickness = 2,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.66),
		Size = UDim2.fromScale(0.72, 0.5),
		ZIndex = 2,
	})
	return image, count
end

local function update(player)
	local badge = badges[player]
	local streak = player:GetAttribute("Streak") or 0
	local head = player.Character and player.Character:FindFirstChild("Head")
	if streak <= 0 or not head then
		if badge then
			badge.gui.Enabled = false
		end
		return
	end
	if not badge then
		local gui = StudKit.make("BillboardGui", { Name = "Streak", ResetOnSpawn = false }, nil)
		local image, count = StreakBadges.build(gui, iconFor(player))
		if player == Players.LocalPlayer then
			gui.StudsOffsetWorldSpace = Vector3.new(0, OWN_HEIGHT, 0)
		end
		badge = { gui = gui, icon = image, count = count }
		badges[player] = badge
		gui.Parent = parent
	end
	badge.gui.Adornee = head
	badge.gui.Enabled = not hidden
	badge.count.Text = streak > 999 and "999+" or tostring(streak)
end

function StreakBadges.start(playerGui)
	parent = playerGui
	Players.PlayerRemoving:Connect(function(player)
		if badges[player] then
			badges[player].gui:Destroy()
			badges[player] = nil
		end
	end)
	task.spawn(function()
		while true do
			for _, player in Players:GetPlayers() do
				update(player)
			end
			task.wait(REFRESH)
		end
	end)
end

function StreakBadges.setHidden(value)
	hidden = value
	for player in badges do
		update(player)
	end
end

return StreakBadges
