-- Звуки интерфейса. Вставь ID ассетов (Creator Store -> Audio) в таблицу IDS.
-- Пустой ID = звук просто не играет, ничего не ломается.
-- Звук клавиш подаётся с разной скоростью (высотой), поэтому буквы звучат по-разному.

local SoundService = game:GetService("SoundService")
local Debris = game:GetService("Debris")

local Sfx = {}

local IDS = {
	key = "", -- нажатие буквы, например "rbxassetid://123456"
	delete = "", -- «Өшіру»
	send = "", -- «Жіберу»
	reject = "", -- неверное слово
	tick = "", -- тик-так на последних секундах
}

local sounds = {}
for name, id in IDS do
	if id ~= "" then
		local s = Instance.new("Sound")
		s.Name = "Sfx_" .. name
		s.SoundId = id
		s.Volume = 0.5
		s.Parent = SoundService
		sounds[name] = s
	end
end

function Sfx.play(name, speed)
	local s = sounds[name]
	if not s then
		return
	end
	local c = s:Clone()
	c.PlaybackSpeed = speed or 1
	c.Parent = SoundService
	c:Play()
	Debris:AddItem(c, 3)
end

return Sfx
