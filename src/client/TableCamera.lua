-- Камера партии. Scriptable только на время партии: перед первым кадром запоминаем режим, FOV и ракурс
-- игрока, на выходе плавно возвращаем их и отдаём управление обычной камере.
--
-- TableCamera.duel(view) в начале партии, затем TableCamera.shot(имя, UserId соперника):
--   SeatCam       — общий диагональный план стола: посадка и отсчёт;
--   PlayerTurnCam — со стороны соперника, со сдвигом вбок: игрок виден спереди в три четверти;
--   BotTurnCam    — крупно соперник (бот или игрок, чей сейчас ход) и центр стола;
--   EndCam        — откат на общий план с другой стороны, под окном результата.
-- За столом с людьми места бывают рядом, а не напротив. Поэтому каждого снимаем через центр стола:
-- «напротив» — точка, симметричная ему относительно центра. Вдвоём друг против друга это сам соперник.
-- setCovered(top, bottom): какую долю экрана сверху и снизу закрывает интерфейс (открылась клавиатура).
-- Камера наклоняется и чуть расширяет FOV так, чтобы сцена осталась в открытой части.

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local TableCamera = {}

local DUEL_TIME = 0.3
local EASING = { Enum.EasingStyle.Quad, Enum.EasingDirection.Out }
local WIDEN = 10 -- на столько градусов шире становится FOV, когда интерфейс закрыл весь экран
local RADIUS = 0.5 -- запас вокруг камеры при проверке препятствий, стады
local MIN_FREE = 0.7 -- если с этой стороны открыто меньше такой доли пути, пробуем другую сторону

-- eye, look: смещения в осях стола { вбок, вверх, вперёд (к сопернику) }.
-- from: от чего считается eye ("me" — голова игрока, "bot" — голова соперника, "table" — центр столешницы)
-- look: доля пути от центра столешницы к голове соперника, или "me" — смотреть в лицо игроку
-- reach: eye по оси «вперёд» не дальше этой доли расстояния между головами (за короткими столами ближе)
local TABLE_H = 3
local SHOTS = {
	SeatCam = { from = "table", eye = Vector3.new(8.5, 5.5, -5.5), look = 0, fov = 60 },
	PlayerTurnCam = { from = "me", eye = Vector3.new(2.6, 0.7, 6), look = "me", reach = 0.65, fov = 58 },
	BotTurnCam = { from = "bot", eye = Vector3.new(2, 2.6, -8.6), look = 0.78, fov = 50 },
	EndCam = { from = "table", eye = Vector3.new(-8.5, 6.5, -7), look = 0, fov = 62 },
}

local saved = nil -- { type, fov, offset }: каким был вид до партии
local currentTween = nil
local token = 0
local view = nil -- { center, botSeat }; за столом с людьми botSeat нет
local rivalId = nil -- UserId соперника в кадре BotTurnCam
local shotName = nil
local coveredTop, coveredBottom = 0, 0

local function rootPart()
	local char = Players.LocalPlayer.Character
	return char and char:FindFirstChild("HumanoidRootPart")
end

local function capture()
	if saved then
		return
	end
	local cam = workspace.CurrentCamera
	local hrp = rootPart()
	saved = {
		type = cam.CameraType == Enum.CameraType.Scriptable and Enum.CameraType.Custom or cam.CameraType,
		fov = cam.FieldOfView,
		offset = hrp and cam.CFrame.Position - hrp.Position or nil,
	}
end

local function tweenTo(cf, fov, duration, onDone)
	token += 1
	local myToken = token
	local cam = workspace.CurrentCamera
	if currentTween then
		currentTween:Cancel()
	end
	cam.CameraType = Enum.CameraType.Scriptable
	currentTween = TweenService:Create(cam, TweenInfo.new(duration, table.unpack(EASING)), { CFrame = cf, FieldOfView = fov })
	if onDone then
		currentTween.Completed:Once(function()
			if token == myToken then
				onDone()
			end
		end)
	end
	currentTween:Play()
end

-- ===== ракурсы =====

-- Идём от сцены к камере. Если по пути есть препятствие, камера встаёт перед ним.
-- Персонажи и невидимые детали не мешают. Возвращает точку и открытую долю пути.
local function clearEye(anchor, eye)
	local params = RaycastParams.new()
	local ignore = {}
	for _, p in Players:GetPlayers() do
		table.insert(ignore, p.Character)
	end
	table.insert(ignore, workspace:FindFirstChild("SozBots"))
	local path = eye - anchor
	for _ = 1, 8 do
		params.FilterDescendantsInstances = ignore
		local hit = workspace:Spherecast(anchor, RADIUS, path, params)
		if not hit then
			return eye, 1
		end
		if hit.Instance.Transparency < 0.9 then
			local free = math.clamp((hit.Distance - 0.1) / path.Magnitude, 0, 1)
			return anchor + path * free, free
		end
		table.insert(ignore, hit.Instance)
	end
	return eye, 1
end

-- Чистый расчёт ракурса без препятствий: me, bot — головы, center — центр стола на полу.
-- side: 1 или -1, с какой стороны от линии «игрок — соперник» стоит камера
function TableCamera.frame(name, me, bot, center, side)
	local shot = SHOTS[name]
	local top = center + Vector3.new(0, TABLE_H, 0)
	local forward = (bot - me) * Vector3.new(1, 0, 1)
	local along = shot.reach and math.min(shot.eye.Z, forward.Magnitude * shot.reach) or shot.eye.Z
	forward = forward.Magnitude > 0.1 and forward.Unit or Vector3.zAxis
	local right = forward:Cross(Vector3.yAxis)
	local origin = shot.from == "me" and me or shot.from == "bot" and bot or top
	local eye = origin + right * shot.eye.X * side + Vector3.new(0, shot.eye.Y, 0) + forward * along
	return eye, shot.look == "me" and me or top:Lerp(bot, shot.look), shot.fov
end

-- Точка напротив: через центр стола, на той же высоте
function TableCamera.across(head, center)
	return Vector3.new(2 * center.X - head.X, head.Y, 2 * center.Z - head.Z)
end

-- Сдвиг сцены в открытую часть экрана: угол наклона камеры и новый FOV
function TableCamera.shift(fov, top, bottom)
	fov += WIDEN * math.clamp(top + bottom, 0, 1)
	local up = bottom - top -- насколько выше середины экрана центр открытой части, в долях половины высоты
	return math.atan(up * math.tan(math.rad(fov / 2))), fov
end

local function heads()
	local hrp = rootPart()
	local head = hrp and hrp.Parent:FindFirstChild("Head")
	local me = head and head.Position or hrp and hrp.Position + Vector3.new(0, 1.5, 0) or view.center + Vector3.new(0, 4.5, 6)
	if not view.botSeat then
		local rival = SHOTS[shotName].from == "bot" and rivalId and Players:GetPlayerByUserId(rivalId)
		local face = rival and rival.Character and rival.Character:FindFirstChild("Head")
		if face then
			return TableCamera.across(face.Position, view.center), face.Position
		end
		return me, TableCamera.across(me, view.center)
	end
	local bot = Vector3.new(view.botSeat.X, me.Y, view.botSeat.Z)
	local folder = workspace:FindFirstChild("SozBots")
	for _, model in folder and folder:GetChildren() or {} do
		local head = model:FindFirstChild("Head")
		if head and ((head.Position - bot) * Vector3.new(1, 0, 1)).Magnitude < 3 then
			bot = head.Position
		end
	end
	return me, bot
end

-- С какой стороны ставить камеру сначала. За столом на троих соперник сидит не прямо напротив:
-- лицо игрока лучше видно с той стороны, куда он повёрнут.
local function sidesFor(name, me, bot)
	local hrp = rootPart()
	if SHOTS[name].look == "me" and hrp then
		local facing = {}
		for _, side in { 1, -1 } do
			local eye = TableCamera.frame(name, me, bot, view.center, side)
			facing[side] = (eye - me).Unit:Dot(hrp.CFrame.LookVector)
		end
		if facing[-1] > facing[1] + 0.1 then
			return { -1, 1 }
		end
	end
	return { 1, -1 }
end

local function apply(duration)
	if not view or not shotName then
		return
	end
	local me, bot = heads()
	local best, bestFree
	for _, side in sidesFor(shotName, me, bot) do
		local eye, look, fov = TableCamera.frame(shotName, me, bot, view.center, side)
		-- от точки чуть выше столешницы: сам стол препятствием не считается
		local free
		eye, free = clearEye(look + Vector3.new(0, 1, 0), eye)
		if not best or free > bestFree then
			best, bestFree = { eye, look, fov }, free
		end
		if free >= MIN_FREE then
			break
		end
	end
	local eye, look, fov = table.unpack(best)
	local pitch
	pitch, fov = TableCamera.shift(fov, coveredTop, coveredBottom)
	tweenTo(CFrame.lookAt(eye, look) * CFrame.Angles(-pitch, 0, 0), fov, duration)
end

-- newView: { center, botSeat }, с сервера. botSeat = nil: за столом люди
function TableCamera.duel(newView)
	capture()
	view, shotName, rivalId = newView, nil, nil
end

-- rival: UserId того, чей ход (для BotTurnCam за столом с людьми)
function TableCamera.shot(name, rival)
	if view and (shotName ~= name or rivalId ~= rival) then
		shotName, rivalId = name, rival
		apply(DUEL_TIME)
	end
end

-- Доли высоты экрана, закрытые интерфейсом сверху и снизу. Вызывается вместе со сменой ракурса или клавиатуры.
function TableCamera.setCovered(top, bottom)
	if math.abs(top - coveredTop) < 0.005 and math.abs(bottom - coveredBottom) < 0.005 then
		return
	end
	coveredTop, coveredBottom = top, bottom
	apply(DUEL_TIME)
end

-- ===== возврат =====

function TableCamera.release()
	if not saved then
		return
	end
	local before = saved
	saved, view, shotName, rivalId = nil, nil, nil, nil
	coveredTop, coveredBottom = 0, 0
	local hrp = rootPart()
	local function finish()
		local cam = workspace.CurrentCamera
		cam.FieldOfView = before.fov
		cam.CameraType = before.type
	end
	if hrp then
		local offset = before.offset
		if not offset or offset.Magnitude > 60 then
			offset = Vector3.new(0, 6, 12)
		end
		local pos = hrp.Position
		tweenTo(CFrame.lookAt(pos + offset, pos + Vector3.new(0, 1.5, 0)), before.fov, DUEL_TIME, finish)
	else
		token += 1
		if currentTween then
			currentTween:Cancel()
		end
		finish()
	end
end

return TableCamera
