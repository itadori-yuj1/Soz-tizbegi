--!strict
-- Каталог звуковых паков клавиатуры (механические свитчи).
-- ЗАГЛУШКИ: пустая строка "" = звука нет, ничего не ломается. Подставь свои ID: "rbxassetid://123456".
-- Другой текст вместо "" не пиши: пак появится в магазине и будет молчать (см. isAvailable).
-- Важно: используй только аудио, которое доступно твоей игре (свои загрузки или явно открытые).
--
-- Accept/Reject/Tick в паке необязательные: пусто = общий звук игры из KeySoundsConfig.Common.

export type Pack = {
	Id: string,
	Name: string, -- для магазина и инвентаря
	Price: number, -- в виртуальных долларах; 0 = бесплатный базовый
	ProductId: number, -- Developer Product для покупки за Robux; 0 = за Robux не продаётся
	KeySoundId: string, -- обычные буквы
	BackspaceSoundId: string, -- «Өшіру»: более глухой/низкий звук стабилизатора
	SubmitSoundId: string, -- «Жіберу»
	AcceptSoundId: string, -- слово принято (необязательно)
	RejectSoundId: string, -- слово отклонено (необязательно)
	TickSoundId: string, -- тик-так последних секунд (необязательно)
	PitchRange: { number }, -- {мин, макс} PlaybackSpeed для естественной вариации
}

local KeySoundsConfig = {}

KeySoundsConfig.DEFAULT_ID = "default_red"

-- Общие звуки игры, не зависят от выбранного пака. "" = звука нет
KeySoundsConfig.Common = {
	AcceptSoundId = "rbxassetid://101998761022990", -- correct.ogg: слово принято, 0,96 с
	RejectSoundId = "rbxassetid://102287170576162", -- wrong.ogg: слово отклонено, 0,32 с
	TickSoundId = "rbxassetid://134194384785766", -- timer_tick.ogg: последние 3 секунды хода, 0,09 с
	ClickSoundId = "rbxassetid://136678681174871", -- ui_click.ogg: кнопки меню и окон, 0,1 с
}

KeySoundsConfig.Packs = {
	{
		Id = "default_red",
		Name = "Қызыл свитч (Red)",
		Price = 0,
		ProductId = 0, -- TODO: ID Developer Product (создать на create.roblox.com)
		KeySoundId = "rbxassetid://112590128208807", -- Creator Store: «Keyboard clicking noise»
		BackspaceSoundId = "", -- TODO
		SubmitSoundId = "", -- TODO
		AcceptSoundId = "",
		RejectSoundId = "",
		TickSoundId = "",
		PitchRange = { 0.94, 1.06 },
	},
	{
		Id = "blue_clicky",
		Name = "Көк свитч (Clicky)",
		Price = 150,
		ProductId = 0, -- TODO: ID Developer Product (создать на create.roblox.com)
		KeySoundId = "rbxassetid://136733209561609", -- cherry_blue_click.wav: Cherry MX Blue, 0,11 с
		BackspaceSoundId = "", -- пусто: тот же щелчок, ниже тоном
		SubmitSoundId = "", -- пусто: тот же щелчок, выше тоном
		AcceptSoundId = "",
		RejectSoundId = "",
		TickSoundId = "",
		PitchRange = { 0.95, 1.08 },
	},
	{
		Id = "brown_tactile",
		Name = "Қоңыр свитч (Brown)",
		Price = 150,
		ProductId = 0, -- TODO: ID Developer Product (создать на create.roblox.com)
		KeySoundId = "rbxassetid://99940319969434", -- cherry_brown_click.wav: Cherry MX Brown, 0,11 с
		BackspaceSoundId = "", -- пусто: тот же щелчок, ниже тоном
		SubmitSoundId = "", -- пусто: тот же щелчок, выше тоном
		AcceptSoundId = "",
		RejectSoundId = "",
		TickSoundId = "",
		PitchRange = { 0.94, 1.05 },
	},
	{
		Id = "thocky_cream",
		Name = "Кілегей (Thocky)",
		Price = 300,
		ProductId = 0, -- TODO: ID Developer Product (создать на create.roblox.com)
		KeySoundId = "", -- TODO: глубокий «тхок»
		BackspaceSoundId = "", -- TODO
		SubmitSoundId = "", -- TODO
		AcceptSoundId = "",
		RejectSoundId = "",
		TickSoundId = "",
		PitchRange = { 0.92, 1.04 },
	},
	{
		Id = "typewriter",
		Name = "Жазу машинкасы",
		Price = 250,
		ProductId = 0, -- TODO: ID Developer Product (создать на create.roblox.com)
		KeySoundId = "", -- TODO: удар печатной машинки
		BackspaceSoundId = "", -- TODO
		SubmitSoundId = "", -- TODO (звонок каретки)
		AcceptSoundId = "",
		RejectSoundId = "",
		TickSoundId = "",
		PitchRange = { 0.96, 1.05 },
	},
} :: { Pack }

local byId: { [string]: Pack } = {}
for _, pack in KeySoundsConfig.Packs do
	byId[pack.Id] = pack
end

function KeySoundsConfig.get(id: string): Pack?
	return byId[id]
end

-- Пак можно показывать и продавать, только если у него есть звук клавиш: иначе игрок купит тишину.
-- Заполнишь KeySoundId, и пак сам появится в магазине.
function KeySoundsConfig.isAvailable(pack: Pack): boolean
	return pack.KeySoundId ~= ""
end

return KeySoundsConfig
