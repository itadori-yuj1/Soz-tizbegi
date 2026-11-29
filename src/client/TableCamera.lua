-- Камера за столом: плавно уходит в ракурс «сверху-сбоку» (позади своего стула, взгляд через стол),
-- чтобы были видны все сидящие. При выходе плавно возвращается и отдаёт управление Custom.

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local TableCamera = {}

local focused = false
local currentTween = nil
local token = 0

local function rootPart()
	local char = Players.LocalPlayer.Character
	return char and char:FindFirstChild("HumanoidRootPart")
end

local function tweenTo(cf, duration, onDone)
	local cam = workspace.CurrentCamera
	if currentTween then
		currentTween:Cancel()
	end
	cam.CameraType = Enum.CameraType.Scriptable
	currentTween = TweenService:Create(cam, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { CFrame = cf })
	if onDone then
		currentTween.Completed:Once(onDone)
	end
	currentTween:Play()
end

function TableCamera.focus(center)
	token += 1
	focused = true
	local hrp = rootPart()
	local dir = Vector3.new(0, 0, 1)
	if hrp then
		local flat = Vector3.new(hrp.Position.X - center.X, 0, hrp.Position.Z - center.Z)
		if flat.Magnitude > 0.1 then
			dir = flat.Unit
		end
	end
	local eye = center + dir * 13 + Vector3.new(0, 12, 0)
	tweenTo(CFrame.lookAt(eye, center + Vector3.new(0, 2, 0)), 0.9)
end

function TableCamera.release()
	if not focused then
		return
	end
	focused = false
	token += 1
	local myToken = token
	local hrp = rootPart()
	local function finish()
		if token == myToken and not focused then
			workspace.CurrentCamera.CameraType = Enum.CameraType.Custom
		end
	end
	if hrp then
		local pos = hrp.Position
		tweenTo(CFrame.lookAt(pos + Vector3.new(0, 6, 12), pos), 0.7, finish)
	else
		finish()
	end
end

return TableCamera
