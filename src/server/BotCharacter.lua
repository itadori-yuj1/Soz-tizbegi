-- Персонаж бота за столом: один образец на сервер, на каждую партию копия садится на стул.
-- Чужих ассетов нет: стандартное тело Roblox, тақия собрана из деталей, поза «сидя» взята
-- из набора анимаций самого образца (или персонажа игрока).

local Players = game:GetService("Players")

local BotCharacter = {}

local SKIN = Color3.fromRGB(234, 184, 146)
local SHIRT = Color3.fromRGB(62, 120, 118)
local TROUSERS = Color3.fromRGB(58, 48, 44)
local CAP = Color3.fromRGB(156, 62, 50)
local CAP_BAND = Color3.fromRGB(226, 172, 84)

local template = nil
local building = false

local function capPart(head, name, height, width, y, color)
	local p = Instance.new("Part")
	p.Name = name
	p.Shape = Enum.PartType.Cylinder -- лежит вдоль X, ставим вертикально
	p.Size = Vector3.new(height, width, width)
	p.CFrame = head.CFrame * CFrame.new(0, y, 0) * CFrame.Angles(0, 0, math.pi / 2)
	p.Color = color
	p.Material = Enum.Material.Fabric
	p.CanCollide, p.CanTouch, p.CanQuery, p.Massless = false, false, false, true
	local weld = Instance.new("WeldConstraint")
	weld.Part0, weld.Part1 = head, p
	weld.Parent = p
	p.Parent = head.Parent
end

local function build()
	local look = Instance.new("HumanoidDescription")
	look.HeadColor, look.LeftArmColor, look.RightArmColor = SKIN, SHIRT, SHIRT
	look.TorsoColor = SHIRT
	look.LeftLegColor, look.RightLegColor = TROUSERS, TROUSERS
	local model = Players:CreateHumanoidModelFromDescriptionAsync(look, Enum.HumanoidRigType.R15)
	for _, hand in { "LeftHand", "RightHand" } do
		local part = model:FindFirstChild(hand)
		if part then
			part.Color = SKIN
		end
	end
	local head = model:FindFirstChild("Head")
	if head then
		local top = head.Size.Y / 2
		capPart(head, "CapBand", 0.22, head.Size.X * 1.04, top - 0.12, CAP_BAND)
		capPart(head, "Cap", 0.3, head.Size.X * 0.98, top + 0.12, CAP)
	end
	local hum = model:FindFirstChildOfClass("Humanoid")
	hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	hum.BreakJointsOnDeath = false
	model.Archivable = true
	return model
end

-- Собрать образец заранее, чтобы первая партия не ждала. Ошибка не мешает игре: бот будет без тела.
function BotCharacter.prepare()
	if template or building then
		return
	end
	building = true
	local ok, result = pcall(build)
	building = false
	if ok then
		template = result
	else
		warn("[BotCharacter] не удалось собрать персонажа бота:", result)
	end
end

local function sitAnimation(model)
	local animate = model and model:FindFirstChild("Animate")
	local sit = animate and animate:FindFirstChild("sit")
	return sit and sit:FindFirstChildWhichIsA("Animation")
end

-- Сажает копию на стул. rival: персонаж игрока (запасной источник позы). Возвращает модель или nil.
function BotCharacter.spawn(seat, name, rival)
	BotCharacter.prepare()
	if not template then
		return nil
	end
	local model = template:Clone()
	local hum = model:FindFirstChildOfClass("Humanoid")
	model.Name = "SozBot"
	hum.DisplayName = name
	model:PivotTo(seat.CFrame + Vector3.new(0, 2, 0))
	local folder = workspace:FindFirstChild("SozBots")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "SozBots"
		folder.Parent = workspace
	end
	model.Parent = folder
	seat:Sit(hum)

	local animation = sitAnimation(model) or sitAnimation(rival)
	local animator = hum:FindFirstChildOfClass("Animator")
	if animation and animator then
		local ok, track = pcall(animator.LoadAnimation, animator, animation)
		if ok then
			track.Looped = true
			track:Play(0)
		end
	end
	return model
end

return BotCharacter
