-- Прогон логики RaidPartyLeader на заглушках:
--   texlua test/run.lua <папка проекта> <папка скриптов>      (запускает test/run.sh)
-- Скрипты — lua/, пропущенные через tools/strip_debug.py (обычная или отладочная сборка).
local ROOT = arg and arg[ 1 ] or "."
local L = ( arg and arg[ 2 ] or ( ROOT .. "/lua" ) ) .. "/"
local originalType = type
dofile( ROOT .. "/test/mock.lua" )

-- Сохранённые формирования (как их пишет аддон: участники по группам и местам)
local function F( id, name, kind, groups, assist, lootN, scheme, quality )
	local m = {}
	for g, grp in ipairs( groups ) do for s, n in ipairs( grp ) do m[ #m + 1 ] = { n = n, g = g, s = s } end end
	return { id = id, name = name, kind = kind, members = m, leader = ME, assist = assist, loot = lootN, lootScheme = scheme, lootQuality = quality }
end
G24 = {
	{ ME, "Вельмира", "Ксаэль", "Лиорана", "Сайрен", "Эйлин" },
	{ "Торбьорн", "Иссандра", "Мракобес", "Тиаль", "Гримтус", "Кельтар" },
	{ "Нордрик", "Сельвия", "Миракс", "Ферония", "Ольвейн", "Ракшас" },
	{ "Бурелом", "Злата", "Каэлум", "Хаггард", "Ярена", "Дорн" },
}
G12 = { { ME, "Вельмира", "Ксаэль", "Лиорана", "Сайрен", "Эйлин" }, { "Торбьорн", "Мракобес", "Тиаль", "Гримтус", "Кельтар", "Иссандра" } }
CONFIG.RaidPartyLeader = { version = 1, nextId = 4, classes = {}, autoRetry = true, list = {
	F( 1, "Вечерний рейд", "raid", G24, { "Вельмира", "Торбьорн" }, "Нордрик", "MASTER", "RARE" ),
	F( 2, "Статик", "small", G12, { "Вельмира" }, "Эйлин", "GROUP", "EPIC" ),
	F( 3, "Пати", "party", { { ME, "Ксаэль", "Сельвия", "Тиаль", "Ферония", "Дорн" } }, {}, nil, "FREE_FOR_ALL", "COMMON" ),
} }

local function LoadAddon()
	for _, f in ipairs( { "LibDnD", "Util", "Storage", "Game", "View", "Main" } ) do dofile( L .. f .. ".lua" ) end
end
LoadAddon()

local fails = 0
local function check( cond, what )
	if cond then print( "OK   " .. what ) else print( "FAIL " .. what ) fails = fails + 1 end
end
local nlog = 0
local function second( n )
	for _ = 1, n or 1 do
		AdvanceDelay( 1000 )
		NOW = NOW + 1000
		EVENTS.EVENT_SECOND_TIMER( {} )
		-- сервер ответил на операцию с отрядом — событие изменения (как в игре)
		if #LOG > nlog then nlog = #LOG NOW = NOW + 400 EVENTS.EVENT_RAID_CHANGED( {} ) end
	end
end
local function react( r, w, extra )
	local p = { widget = FIND( w or "RPLButton" ), sender = w or "RPLButton" }
	for k, v in pairs( extra or {} ) do p[ k ] = v end
	REACTIONS[ r ]( p )
end
local function rmb( shift ) react( "rpl_rmb", "RPLButton", { kbFlags = shift and KBF_SHIFT or KBF_NONE } ) end
local function invited() local t = {} for _, i in ipairs( INVITES ) do t[ #t + 1 ] = i.to end return t end
local function has( list, x ) for _, v in ipairs( list ) do if v == x then return true end end return false end
local function toast() return TEXT( "ToastText" ) end
local function same( a, b ) -- составы групп совпадают поимённо и по местам
	if #a ~= #b then return false end
	for g = 1, #a do
		if #a[ g ] ~= #b[ g ] then return false end
		for s = 1, #a[ g ] do if a[ g ][ s ] ~= b[ g ][ s ] then return false end end
	end
	return true
end
local Store = RPL.Store

-- 1. Старт: вне группы, связи нет, автоповтор вычищен из конфига
react( "rpl_toggle" ) second()
check( RPL.link == nil and RPL.tab == "current", "старт: без связи" )
check( CONFIG.RaidPartyLeader.autoRetry == nil, "старт: ключ autoRetry убран" )
check( FIND( "EmptyView" ).visible, "старт: «Вы не в группе»" )
check( RPL.VERSION == "0.11.8", "версия 0.11.8" )

-- 2. Неизвестный состав: ровно как в сохранённом «Пати», но связи нет — угадывания больше нет
SET( "party", { { ME, "Ксаэль", "Сельвия", "Тиаль", "Ферония", "Дорн" } } )
second( 3 )
check( RPL.link == nil, "неизвестный: не связывается сам, даже при полном совпадении" )
check( TEXT( "LinkTitle" ) == "Текущая группа" and FIND( "SaveButton" ).visible, "неизвестный: «Текущая группа» и «Сохранить»" )
INVITES = {}
rmb( true ) second()
check( #INVITES == 0, "неизвестный: Shift+ПКМ ничего не делает" )
RPL.detailId = 1 react( "rpl_tab_saved" ) RPL.tab = "detail" RPL.Refresh()
check( not FIND( "StartInviteButton" ).enabled and TEXT( "InviteNote" ) == "", "карточка: «Пригласить всех» неактивна в неизвестном составе" )
react( "rpl_start_invite", "StartInviteButton" ) second()
check( #INVITES == 0 and RPL.link == nil, "карточка: нажатие ничего не делает" )
react( "rpl_tab_current" )

-- 3. ПКМ в неизвестном: снимок в «Быстрое», «Текущее» связано с ним
rmb( false ) second()
check( RPL.link == Store.QUICK and Store.QuickIsSnap(), "ПКМ: снимок, связь со снимком" )
check( Store.Get( Store.QUICK ).name == "Группа 6 · 15.11 21:40", "ПКМ: имя снимка «" .. tostring( Store.Get( Store.QUICK ).name ) .. "»" )
check( ( toast() == "" ), "ПКМ: тост" )
check( string.find( TEXT( "LinkTitle" ), "Не сохранено · Группа 6", 1, true ) and FIND( "SaveButton" ).visible, "«Текущее»: «Не сохранено · …» и «Сохранить»" )
-- снимок -> «Сохранённые»: «Быстрое» и связь переходят на сохранённое
react( "rpl_tab_quick" )
check( FIND( "QuickSaveButton" ).visible and FIND( "QuickDeleteButton" ).visible and not FIND( "BackButton" ).visible, "«Быстрое»: у снимка «Сохранить» и «Удалить»" )
react( "rpl_quick_save", "QuickSaveButton" )
check( TEXT( "DialogHint" ) == "", "диалог без инструкции об автоназвании" )
FIND( "NameEdit" ).text = "Статик"
react( "rpl_dialog_ok", "ConfirmButton" )
check( TEXT( "DialogHint" ) == "Такое название уже есть" and RPL.dialog, "ошибка дублирования названия сохранена" )
FIND( "NameEdit" ).text = "Пати-2"
react( "rpl_dialog_ok", "ConfirmButton" )
check( Store.Get( 4 ) and Store.Get( 4 ).name == "Пати-2" and RPL.link == 4 and Store.QuickKey() == 4, "снимок сохранён: связь и «Быстрое» — на сохранённое" )
check( not FIND( "QuickSaveButton" ).visible, "«Быстрое»: у ссылки нет «Сохранить»" )
react( "rpl_quick_delete", "QuickDeleteButton" )
check( Store.QuickKey() == nil and Store.Get( 4 ) and RPL.link == 4, "«Быстрое»: ссылка убрана, сохранённое и связь на месте" )
react( "rpl_tab_current" )

-- 4. Выход из группы — связь сброшена (через 2 с), «Быстрое» не трогается
rmb( false ) -- в сохранённом: в «Быстрое» ссылка, снимка нет
check( Store.QuickKey() == 4 and not Store.QuickIsSnap() and RPL.link == 4, "ПКМ в сохранённом: ссылка, связь не тронута" )
LEAVE() second( 3 )
check( RPL.link == nil and Store.QuickKey() == 4, "вышли: связь сброшена, «Быстрое» осталось" )

-- 5. Shift+ПКМ вне группы: «Быстрое» = «Вечерний рейд» (отряд). Первый по местам ->
--    группа -> отряд -> по кнопке все остальные -> пришли все -> расстановка, роли, дележ
Store.SetQuickRef( 1 )
INVITES = {} LOG = {} nlog = 0
rmb( true ) second()
check( #INVITES == 1 and INVITES[ 1 ].to == "Вельмира" and RPL.link == 1, "Shift+ПКМ вне группы: позван первый по местам" )
check( TEXT( "ModeText" ) == "Без группы · идёт сбор", "шапка: «Без группы · идёт сбор»" )
second( 3 )
check( RPL.link == 1, "вне группы во время сбора связь держится" )
check( FIND( "CurrentView" ).visible and TEXT( "LinkTitle" ) == "Вечерний рейд", "«Текущее» во время сбора показывает, что собираем" )
ACCEPT( "Вельмира" ) second()
check( has( LOG, "create" ) and STATE.kind == "raid", "принял первый: группа стала отрядом" )
second( 2 )
check( #INVITES == 1, "превращение в отряд не отправляет приглашений" )
react( "rpl_invite_all", "InviteAllButton" )
check( mainForm.kids.LinkState == nil, "отрисовка не запрашивает строку изменений" )
local rest = invited()
check( #rest == 23 and INVITES[ 2 ].into == "raid", "по нажатию позваны остальные (" .. ( #rest - 1 ) .. ")" )
second( 3 )
check( #INVITES == 23, "без нажатий больше не зовёт" )
-- приходят все, кроме одного, вперемешку по группам
local order = { "Дорн", "Ярена", "Хаггард", "Каэлум", "Злата", "Бурелом", "Ракшас", "Ольвейн", "Ферония", "Миракс", "Сельвия",
	"Нордрик", "Кельтар", "Гримтус", "Тиаль", "Мракобес", "Иссандра", "Торбьорн", "Эйлин", "Сайрен", "Лиорана" }
for _, n in ipairs( order ) do ACCEPT( n ) end
second()
check( RPL.asm.active and #RPL.model.pending == 1, "не хватает одного — сбор идёт" )
INVITES = {}
rmb( true ) second()
check( #INVITES == 1 and INVITES[ 1 ].to == "Ксаэль", "Shift+ПКМ в своём: дозвал недостающего" )
ACCEPT( "Ксаэль" ) second( 40 )
check( same( STATE.groups, G24 ), "все пришли: расставлены по местам" )
check( STATE.helpers[ "Вельмира" ] and STATE.helpers[ "Торбьорн" ] and STATE.loot == "Нордрик", "роли выданы" )
check( STATE.scheme == LOOT_SCHEME_TYPE_MASTER and STATE.quality == ITEM_QUALITY_RARE, "дележ и ценность выставлены" )
-- перемешались — Shift+ПКМ приводит в готовность (без приглашений)
local g = STATE.groups g[ 1 ][ 2 ], g[ 3 ][ 4 ] = g[ 3 ][ 4 ], g[ 1 ][ 2 ]
STATE.helpers[ "Вельмира" ] = nil
INVITES = {}
rmb( true ) second( 30 )
check( #INVITES == 0 and same( STATE.groups, G24 ), "Shift+ПКМ: перемешанных расставил" )
check( STATE.helpers[ "Вельмира" ], "Shift+ПКМ: снятую руками роль выдал заново" )

-- 6. ПКМ в сохранённом не ломает его
Store.ClearQuick()
rmb( false )
check( RPL.link == 1 and Store.QuickKey() == 1 and not Store.QuickIsSnap(), "ПКМ в сохранённом: «Быстрое» = ссылка, связь та же" )

-- 7. Скрепка в чужом малом отряде: «Статик», в составе чужой — последние по местам не влезают
LEAVE() second( 3 )
SET( "small", { { ME, "Вельмира", "Ксаэль", "Лиорана", "Сайрен", "Эйлин" }, { "Торбьорн", "Мракобес", "Тиаль", "Чужак", "Кельтар" } } )
second()
check( RPL.link == nil, "чужой отряд: связи нет" )
RPL.link = 2 Store.SetLink( 2 ) RPL.Refresh() -- скрепка (как OnMenuPick)
check( FIND( "UpdateButton" ).visible and FIND( "SaveAsNewButton" ).visible and FIND( "RPLBadge" ).tex == "tex:DOT_WARN",
	"при отличиях доступны обновление и сохранение копии, индикатор жёлтый" )
check( TEXT( "InviteAllButton" ) == "Пригласить всех · 1", "кнопка считает только тех, кто влезет" )
local stranger = RPL.st.byName[ "Чужак" ]
check( stranger and stranger.stranger, "Чужак помечен «не из состава»" )
INVITES = {}
rmb( true ) second()
check( #INVITES == 1 and INVITES[ 1 ].to == "Гримтус", "Shift+ПКМ: позвал только влезающего (Гримтус), Иссандра не влез" )

-- 8. Тип не совпадает: малый отряд не превратить в отряд
RPL.link = 1 Store.SetLink( 1 ) RPL.Refresh()
INVITES = {}
rmb( true ) second()
check( #INVITES == 0 and ( toast() == "" ), "малый -> отряд: не собирает, объясняет" )

-- 9. Не лидер: Shift+ПКМ молчит
STATE.leader = "Вельмира" RPL.link = 2 Store.SetLink( 2 ) second()
INVITES = {} local t0 = toast()
rmb( true ) second()
check( #INVITES == 0, "не лидер: Shift+ПКМ ничего не делает" )

-- 10. Собирали вне группы, но вступили в чужое — сбор отменён
LEAVE() second( 3 )
Store.SetQuickRef( 1 )
INVITES = {}
rmb( true ) second()
check( #INVITES == 1 and RPL.asm and RPL.asm.active, "сбор вне группы начат" )
SET( "party", { { "Незнакомец", ME, "Ещёодин" } }, "Незнакомец" ) second()
check( RPL.link == nil and ( toast() == "" ), "вступили в чужое: сбор отменён" )

-- 11. Удалили сохранённое, на которое ссылалось «Быстрое» — «Быстрое» пусто
LEAVE() second( 3 )
Store.SetQuickRef( 3 )
Store.Delete( 3 )
react( "rpl_toggle" ) react( "rpl_toggle" ) react( "rpl_tab_quick" )
check( Store.QuickKey() == nil and FIND( "QuickEmptyView" ).visible, "удалили сохранённое: «Быстрое» пусто" )
INVITES = {}
rmb( true ) second()
check( #INVITES == 0, "пустое «Быстрое»: Shift+ПКМ ничего не делает" )

-- 12. Группа (не отряд) из снимка: вне группы зовёт всех сразу
SET( "party", { { ME, "Тарвин", "Ульма" } } ) second()
rmb( false )
LEAVE() second( 3 )
INVITES = {}
rmb( true ) second()
check( #INVITES == 2 and INVITES[ 1 ].into == "group", "снимок группы: вне группы позваны все" )

-- 13. Собирали отряд вне группы, а первый по местам сам позвал нас к себе и превратил
-- группу в отряд: мы не лидер — остальных сами не зовём
LEAVE() second( 3 )
Store.SetQuickRef( 1 )
INVITES = {}
rmb( true ) second()
check( #INVITES == 1, "сбор отряда вне группы: позван первый" )
SET( "party", { { "Вельмира", ME } }, "Вельмира" ) second()
INVITES = {}
SET( "raid", { { "Вельмира", ME } }, "Вельмира" ) second( 3 )
check( #INVITES == 0, "в чужом отряде без прав остальных не зовём" )

-- 14. Отряд вне группы: повторное нажатие зовёт следующего по местам
LEAVE() second( 3 )
Store.SetQuickRef( 1 )
INVITES = {}
rmb( true ) second()
rmb( true ) second()
check( #INVITES == 2 and INVITES[ 1 ].to == "Вельмира" and INVITES[ 2 ].to == "Ксаэль", "отряд вне группы: второй раз позван следующий по местам" )

-- 15. Вне группы скрепка только отменяет сбор и ни с чем не связывает
react( "rpl_link_pick" )
check( TEXT( "MenuText1" ) == "Отменить сбор" and not FIND( "MenuOpt2" ).visible, "вне группы в меню скрепки только «Отменить сбор»" )
react( "rpl_menu_pick", "MenuOpt1" ) second()
check( RPL.link == nil and RPL.asm == nil, "«Отменить сбор»: связи и сбора нет" )

-- 16. При сборе снимка ПКМ сохраняет только текущих участников
SET( "party", { { ME, "Вельмира", "Тарвин" } } ) second()
rmb( false )
LEAVE() second( 3 )
INVITES = {}
rmb( true ) second()
SET( "party", { { ME, "Вельмира" } } ) second()
check( RPL.asm and RPL.asm.active, "сбор ждёт отсутствующего участника" )
rmb( false ) second()
local snap = Store.Get( Store.QUICK )
check( snap.kind == "party" and #snap.members == 2 and snap.members[ 2 ].n == "Вельмира"
	and RPL.asm == nil, "ПКМ сохраняет текущую группу и завершает сбор" )
LEAVE() second( 3 )
INVITES = {}
rmb( true ) second()
check( #INVITES == 1 and INVITES[ 1 ].to == "Вельмира", "новый снимок зовёт только принявших приглашение" )

-- 17. В формировании только мы сами: вне группы сбор не начинается
LEAVE() second( 3 )
Store.ClearQuick()
SET( "party", { { ME, "Тарвин" } } ) second()
rmb( false )
local solo = Store.Get( Store.QUICK )
solo.members = { solo.members[ 1 ] }
LEAVE() second( 3 )
INVITES = {}
rmb( true ) second()
check( #INVITES == 0 and RPL.asm == nil, "состав из одного себя: сбор не начинается" )

-- 18. Игрок сменил класс: при новом входе в состав значок новый, запомненный класс обновлён;
-- вне игры (className не приходит) показываем запомненный. Смена класса — не изменение состава.
LEAVE() second( 3 )
CLS[ "Тарвин" ] = "MAGE"
SET( "party", { { ME, "Тарвин" } } ) second()
react( "rpl_save" ) react( "rpl_dialog_ok" ) second()
local savedId = RPL.link
check( RPL.st.byName[ "Тарвин" ].cls == "MAGE" and Store.GetClass( "Тарвин" ) == "MAGE", "класс участника прочитан" )
LEAVE() second( 3 )
CLS[ "Тарвин" ] = "PRIEST"
SET( "party", { { ME, "Тарвин" } } ) second()
check( RPL.st.byName[ "Тарвин" ].cls == "PRIEST" and Store.GetClass( "Тарвин" ) == "PRIEST", "сменил класс: значок и запомненный класс новые" )
RPL.link = savedId Store.SetLink( savedId ) RPL.Refresh()
check( not RPL.View.Differs( Store.Get( savedId ), RPL.st ), "смена класса — не изменение состава" )
CLS[ "Тарвин" ] = ""
second()
check( RPL.st.byName[ "Тарвин" ].cls == "PRIEST", "класс не пришёл: показываем запомненный" )

-- Подтверждение лидерства находится внутри окна; уведомлений и колокольчика нет.
LEAVE() second( 3 )
SET( "party", { { ME, "Тарвин" } } ) second()
rmb( false )
check( Store.Get( Store.QUICK ) ~= nil and RPL.link == Store.QUICK, "снимок работает без уведомлений" )
check( REACTIONS.rpl_bell == nil and toast() == "", "нет уведомлений и их переключателя" )
RPL.sel = "Тарвин"
react( "rpl_leader" )
check( string.find( TEXT( "ConfirmStatus" ), "ещё раз", 1, true ) and STATE.leader == ME, "первое нажатие: подтверждение в окне" )
local status = FIND( "ConfirmStatus" )
check( status.visible and not FIND( "ModeChip" ).visible and not FIND( "TitleText" ).visible
	and status.pl.posX + status.pl.sizeX <= FIND( "RPLWindow" ).pl.sizeX - RPL.Px( 40 ), "подтверждение помещается до крестика" )
RPL.sel = "Тарвин" react( "rpl_leader" )
check( STATE.leader == "Тарвин" and TEXT( "ConfirmStatus" ) == "", "второе нажатие передаёт лидерство и убирает подтверждение" )
STATE.leader = ME second()
-- Форма раньше называлась MainForm: места кнопки и окон, сохранённые LibDnD, переезжают на новое имя формы
GCONFIG.RaidPartyLeader = GCONFIG.RaidPartyLeader or {}
GCONFIG.RaidPartyLeader.keepMe = 7
GCONFIG.RaidPartyLeader[ "DnD:MainForm.RPLHost" ] = { posX = 111, posY = 222 }
GCONFIG.RaidPartyLeader[ "DnD:MainForm.Twice" ] = { posX = 1 }
GCONFIG.RaidPartyLeader[ "DnD:RaidPartyLeader.Twice" ] = { posX = 2 }
RPL.MoveWindowPlaces()
do
	local cfg = GCONFIG.RaidPartyLeader
	local moved = cfg[ "DnD:RaidPartyLeader.RPLHost" ]
	check( mainForm:GetName() == "RaidPartyLeader", "форма называется именем аддона" )
	check( moved and moved.posX == 111 and moved.posY == 222 and cfg[ "DnD:MainForm.RPLHost" ] == nil, "место окна переехало на новое имя формы, старый ключ убран" )
	check( cfg[ "DnD:RaidPartyLeader.Twice" ].posX == 2 and cfg[ "DnD:MainForm.Twice" ] == nil, "место, уже сохранённое под новым именем, не затирается" )
	check( cfg.keepMe == 7, "остальные настройки при переносе не тронуты" )
end
RPL.MoveWindowPlaces()
check( GCONFIG.RaidPartyLeader[ "DnD:RaidPartyLeader.RPLHost" ].posX == 111, "повторный перенос ничего не меняет" )

-- Сохранённые составы не теряют виджеты при обновлении и вставке в начало.
RPL.View.RenderSaved()
local list = RPL.W( "SavedList" )
local kept = list.items[ 1 ]
RPL.View.RenderSaved()
check( list.items[ 1 ] == kept, "повторное обновление сохраняет виджет строки" )
local addedId = Store.Add( { kind = "party", members = {} }, "Проверка списка" )
RPL.View.RenderSaved()
local added = list.items[ 1 ]
check( list.items[ 2 ] == kept and not kept.destroyed, "новая строка двигает прежнюю без пересоздания" )
Store.Delete( addedId ) RPL.View.RenderSaved()
check( list.items[ 1 ] == kept and added.destroyed and not kept.destroyed, "уничтожается только удалённая строка" )
RPL.sel = "Тарвин" react( "rpl_leader" )
AdvanceDelay( 3000 )
check( TEXT( "ConfirmStatus" ) == "" and STATE.leader == ME, "истёкшее подтверждение очищается без передачи лидерства" )

check( not status.visible and FIND( "ModeChip" ).visible and FIND( "TitleText" ).visible, "таймер вернул шапку" )
react( "rpl_tab_current" )
RPL.sel = "Тарвин" react( "rpl_leader" )
react( "rpl_tab_saved" )
check( not status.visible and STATE.leader == ME, "смена вкладки отменяет передачу" )
local ui = RPL.View.ui
ui.window.pl.posX = 1300
Store.SetQuickRef( 1 )
local narrow = ui.window.pl.sizeX
DnD.Widgets = { { wtMovable = ui.window } }
DnD.Dragging, DnD.Reset = 1, ui.window:GetPlacementPlain()
react( "rpl_tab_quick" )
check( ui.window.pl.sizeX == narrow and not ui.groupsPanel.visible, "ширина и таблица не меняются во время перетаскивания" )
DnD.StopDragging( false )
check( ui.window.pl.sizeX > narrow and ui.groupsPanel.visible, "после отпускания сразу видны все группы" )
check( ui.window.pl.posX + ui.window.pl.sizeX <= 1920 and ui.window.pl.posX > 0, "расширенное окно осталось на экране" )
for g, grp in ipairs( ui.groups ) do
	local p = grp.w.pl
	check( ui.groupsPanel.clip and grp.w.clip and p.posX + p.sizeX <= ui.window.pl.sizeX - 2 * RPL.Px( 14 ), "группа внутри таблицы " .. g )
end

-- Кнопка в быстром снимке, промежуток без группы и запоздавшие права.
LEAVE() second( 3 )
Store.SetQuickSnap( F( 0, "", "raid", G24 ), "Снимок" )
INVITES = {}
react( "rpl_tab_quick" )
react( "rpl_start_invite", "StartInviteButton" )
check( #INVITES == 1 and RPL.link == Store.QUICK and INVITES[ 1 ].to == "Вельмира", "быстрый сбор без пояснения в статусе" )
ACCEPT( "Вельмира" ) RPL.Refresh()
LEAVE() RPL.Refresh()
SET( "raid", { { ME, "Вельмира" } }, "Вельмира" ) second( 2 )
check( #INVITES == 1, "без прав нет приглашений" )
STATE.leader = ME
second( 5 )
check( #INVITES == 1, "получение прав не запускает приглашения" )
react( "rpl_invite_all", "InviteAllButton" )
check( #INVITES == 23 and INVITES[ 2 ].into == "raid", "после разрыва и задержки прав кнопка сразу зовёт остальных" )
LEAVE() second( 3 )
INVITES = {}
react( "rpl_tab_quick" )
react( "rpl_start_invite", "StartInviteButton" )
SET( "raid", { { ME, "Вельмира" } } ) RPL.Refresh()
react( "rpl_invite_all", "InviteAllButton" )
second( 4 )
check( #INVITES == 23, "ручной дозов исключает повтор по таймеру" )

LEAVE() second( 3 )
INVITES = {}
react( "rpl_tab_quick" )
react( "rpl_start_invite", "StartInviteButton" )
SET( "raid", { { ME, "Вельмира" } } ) second( 4 )
check( #INVITES == 1, "прямой переход в отряд не вызывает приглашений" )
LEAVE() second( 3 )
INVITES = {}
react( "rpl_tab_quick" )
react( "rpl_start_invite", "StartInviteButton" )
SET( "raid", { { ME, "Вельмира" } }, "Вельмира" ) second( 8 )
STATE.leader = ME second()
check( #INVITES == 1, "при позднем получении прав приглашения не уходят" )

LEAVE() second( 3 )
INVITES = {}
react( "rpl_tab_quick" )
react( "rpl_start_invite", "StartInviteButton" )
SET( "raid", { { ME, "Вельмира" } } ) RPL.Refresh()
local retry = ui.groups[ 1 ].slots[ 3 ].RetryButton
react( "rpl_retry", "RetryButton", { widget = retry, active = true } )
react( "rpl_retry", "RetryButton", { widget = retry, active = false } )
check( #INVITES == 2 and INVITES[ 2 ].to == "Ксаэль", "нажатие и отпускание плюса дают один вызов" )
FIND( "InviteNameEdit" ):SetText( userMods.ToWString( "Лиорана" ) )
react( "rpl_invite", "InviteButton" )
second()
local unique = {}
for _, inv in ipairs( INVITES ) do unique[ inv.to ] = ( unique[ inv.to ] or 0 ) + 1 end
check( #INVITES == 3 and unique[ "Ксаэль" ] == 1 and unique[ "Лиорана" ] == 1, "после плюса и ввода имени нет автодозова" )
react( "rpl_invite_all", "InviteAllButton" )
check( #INVITES == 25, "ручной вызов сразу отправляет все 22 приглашения" )
react( "rpl_retry", "RetryButton", { widget = retry } )
react( "rpl_retry", "RetryButton", { widget = retry } )
check( #INVITES == 27 and INVITES[ 26 ].to == "Ксаэль" and INVITES[ 27 ].to == "Ксаэль", "два отдельных нажатия без паузы сразу отправляют два приглашения" )

-- Быстрый отряд сохранил участник, лидерство получил после выхода игроков.
LEAVE() second( 3 )
SET( "raid", { { ME, "Тарвин", "Ульма", "Дорн" } }, "Дорн" ) second()
rmb( false )
local badge = FIND( "RPLBadge" )
SET( "raid", { { ME, "Тарвин" } }, "Тарвин" ) second()
check( RPL.link == Store.QUICK and badge.visible, "уход участников сам по себе не сбрасывает связь" )
LEAVE() second()
check( badge.visible, "при кратком разрыве индикатор остаётся до сброса связи" )
second( 3 )
check( not badge.visible and not RPL.link and Store.QuickIsSnap(), "после выхода остаётся снимок без связи" )
SET( "raid", { { ME, "Тарвин" } }, "Тарвин" ) second()
react( "rpl_tab_quick" )
INVITES = {}
rmb( true )
check( #INVITES == 0 and not FIND( "StartInviteButton" ).enabled, "без прав быстрый сбор не запускается" )
STATE.leader = ME
rmb( true )
check( #INVITES == 2 and INVITES[ 1 ].to == "Ульма" and INVITES[ 2 ].to == "Дорн", "Shift+ПКМ сразу после передачи прав вызывает недостающих" )
check( RPL.link == Store.QUICK and Store.GetLink() == Store.QUICK and badge.visible and badge.tex == "tex:DOT_WARN", "быстрый сбор вернул связь и жёлтый индикатор" )
second( 4 )
check( #INVITES == 2, "после восстановления нет автодозова" )
LEAVE() second( 3 )
SET( "raid", { { ME, "Тарвин" } } ) second()
react( "rpl_tab_quick" )
INVITES = {}
check( FIND( "StartInviteButton" ).enabled and TEXT( "InviteNote" ) == "" and not RPL.link, "лидер может выбрать быстрое без скрепки: " .. TEXT( "InviteNote" ) )
react( "rpl_start_invite", "StartInviteButton" )
check( #INVITES == 2 and RPL.link == Store.QUICK, "кнопка быстрого сбора восстанавливает связь" )

RPL.link = 4 Store.SetLink( 4 ) RPL.asm = nil
Store.SetQuickRef( 1 )
react( "rpl_tab_quick" )
check( not FIND( "StartInviteButton" ).enabled and RPL.link == 4, "быстрая ссылка не заменяет другую активную связь" )
LEAVE() second( 3 )
SET( "small", { { ME, "Вельмира" } } ) second()
INVITES = {}
rmb( true )
check( #INVITES == 0 and not RPL.link and not FIND( "StartInviteButton" ).enabled, "несовместимый тип рейда блокирует быстрый сбор" )
SET( "raid", { { ME, "Вельмира" } } ) second()
check( #INVITES == 0 and not RPL.link and badge.visible and badge.tex == "tex:DOT_BAD", "без нажатия связи нет, индикатор красный" )
rmb( true )
check( #INVITES == 22 and RPL.link == 1, "Shift+ПКМ работает и с быстрой ссылкой на сохранённый рейд" )

-- Без выхода: и снимок, и корона могут опередить очередное обновление состава.
LEAVE() second( 3 )
SET( "raid", { { ME, "Тарвин", "Ульма", "Дорн" } }, "Дорн" )
rmb( false )
check( Store.QuickIsSnap() and #Store.Get( Store.QUICK ).members == 4, "ПКМ сразу при вступлении запоминает актуальный отряд" )
SET( "raid", { { ME, "Тарвин" } }, "Тарвин" ) second()
EVENTS.EVENT_RAID_CHANGED( {} )
STATE.leader = ME
EVENTS.EVENT_RAID_LEADER_CHANGED( {} )
check( RPL.st.isLeader and RPL.st.canInvite, "событие короны не потерялось после события состава" )
INVITES = {}
rmb( true )
check( #INVITES == 2 and INVITES[ 1 ].to == "Ульма" and INVITES[ 2 ].to == "Дорн", "без выхода: корона и Shift+ПКМ в одном кадре" )

-- Перезапуск аддона: клиент сначала видит персонажа без группы.
local character, global = deep( CONFIG ), deep( GCONFIG )
-- При повторной загрузке mock не оборачиваем type второй раз: иначе теряется UniqueId.
type = originalType
dofile( ROOT .. "/test/mock.lua" )
CONFIG, GCONFIG = character, global
LEAVE()
LoadAddon()
Store = RPL.Store
check( Store.QuickIsSnap() and RPL.link == Store.QUICK, "перезапуск прочитал снимок и связь из настроек" )
second( 4 )
SET( "raid", { { ME, "Тарвин" } }, "Тарвин" ) second()
check( not RPL.link and Store.QuickIsSnap() and #INVITES == 0, "после перезахода снимок сохранён, сам никого не зовёт" )
STATE.leader = ME
rmb( true )
check( RPL.link == Store.QUICK and #INVITES == 2 and INVITES[ 1 ].to == "Ульма" and INVITES[ 2 ].to == "Дорн", "после перезахода и передачи короны собирается прежний снимок" )

-- Несколько событий в одном кадре, без тика таймера между ними.
react( "rpl_toggle" )
EVENTS.EVENT_RAID_CHANGED( {} )
ACCEPT( "Ульма" )
EVENTS.EVENT_RAID_MEMBER_ADDED( {} )
check( RPL.st.byName[ "Ульма" ] and TEXT( "InviteAllButton" ) == "Пригласить всех · 1", "вступление сразу изменило счётчик приглашений" )
SET( "raid", { { ME, "Тарвин" } } )
EVENTS.EVENT_RAID_MEMBER_REMOVED( {} )
check( not RPL.st.byName[ "Ульма" ] and TEXT( "InviteAllButton" ) == "Пригласить всех · 2", "выход в том же кадре сразу вернул счётчик" )
check( #INVITES == 2, "события состава не отправляют приглашения" )

-- Редактируем именно карточку, открыв её кнопкой из списка.
local id = Store.Add( F( 0, "", "raid", { { ME, "Тарвин", "Дорн" } }, { "Тарвин" }, "Тарвин" ), "Правка" )
Store.SetQuickRef( id )
react( "rpl_tab_saved" )
local function openCard()
	local row = FIND( "SavedList" ).items[ 1 ]
	react( "rpl_open", "OpenButton", { widget = RPL.Child( row, "OpenButton" ) } )
end
openCard()
local groups = RPL.View.ui.groups
local slot = groups[ 1 ].slots[ 2 ]
local function clickSlot( w, reaction )
	react( reaction, w:GetName(), { widget = w } )
end
local function submit( nick )
	FIND( "NameEdit" ).text = nick
	react( "NameEdit_enter", "NameEdit" )
end
INVITES = {}
check( RPL.tab == "detail" and slot.KickButton.visible and not slot.RetryButton.visible, "сразу при открытии доступно удаление" )
clickSlot( slot.KickButton, "rpl_kick" )
check( TEXT( "NameLabel" ) == "Тарвин" and not FIND( "NameEditBox" ).visible, "подтверждение показывает ник" )
react( "rpl_dialog_cancel" )
check( #Store.Get( id ).members == 3, "отмена не удаляет игрока" )
clickSlot( slot.KickButton, "rpl_kick" )
react( "rpl_dialog_ok" )
local rec = Store.Get( id )
check( #rec.members == 2 and not rec.loot and #rec.assist == 0, "с игроком удаляются его сохранённые роли" )
check( groups[ 1 ].count.val.value == "2/6" and slot.NameText.val.value == "Дорн" and groups[ 1 ].slots[ 3 ].NameText.val.value == "", "после удаления третье место сдвинулось на второе" )
slot = groups[ 1 ].slots[ 3 ]
check( slot.RetryButton.visible and not slot.KickButton.visible and STATE.groups[ 1 ][ 2 ] == "Тарвин", "действующий участник остался в отряде" )
clickSlot( slot.SlotButton, "rpl_slot" )
check( FIND( "NameEditBox" ).visible and TEXT( "NameLabel" ) == "Ник игрока" and TEXT( "ConfirmButton" ) == "Добавить", "клик по ячейке открывает ввод" )
submit( "Аб" )
check( RPL.dialog and #rec.members == 2, "короткий ник отклонён" )
submit( "Дорн" )
check( RPL.dialog and TEXT( "DialogHint" ) == "Игрок уже в составе", "дубль отклонён" )
submit( "  Замена  " )
check( not RPL.dialog and Store.MemberAt( rec, 1, 3 ).n == "Замена", "Enter добавляет игрока после оставшихся" )
local last = groups[ 4 ].slots[ 6 ]
clickSlot( last.RetryButton, "rpl_retry" )
react( "NameEdit_esc" )
check( not RPL.dialog and not Store.MemberAt( rec, 4, 6 ), "Esc отменяет ввод" )
clickSlot( last.RetryButton, "rpl_retry" )
submit( "Замена" )
check( RPL.dialog and #rec.members == 3, "нет повторов между группами" )
submit( "Финал" )
Store.Load()
react( "rpl_tab_saved" )
openCard()
check( Store.MemberAt( Store.Get( id ), 4, 1 ).n == "Финал" and groups[ 4 ].count.val.value == "1/6" and groups[ 4 ].slots[ 1 ].NameText.val.value == "Финал", "клик на шестом месте пустой группы добавляет без пропусков" )
check( #INVITES == 0 and STATE.groups[ 1 ][ 2 ] == "Тарвин", "правка не зовёт и не исключает из игры" )
react( "rpl_tab_quick" )
check( not last.KickButton.visible and not groups[ 4 ].slots[ 1 ].RetryButton.visible, "на вкладке быстрого сбора редактирования нет" )
react( "rpl_tab_saved" )
local editRow = FIND( "SavedList" ).items[ 1 ]
react( "rpl_rename", "RenameButton", { widget = RPL.Child( editRow, "RenameButton" ) } )
check( TEXT( "NameLabel" ) == "Название" and TEXT( "ConfirmButton" ) == "Сохранить", "диалог переименования возвращает обычные подписи" )
react( "rpl_dialog_cancel" )
LEAVE() second( 3 )
openCard()
clickSlot( groups[ 2 ].slots[ 5 ].SlotButton, "rpl_slot" )
submit( "Резерв" )
check( Store.MemberAt( Store.Get( id ), 2, 1 ).n == "Резерв" and #INVITES == 0, "доступно вне отряда" )

local original = Store.Get( id )
local added = Store.EditMember( id, 2, 2, nil, "Player" )
check( added and not Store.EditMember( id, 2, 3, nil, "player" ), "повтор ника с другим регистром отклонён" )
check( not Store.EditMember( id, 2, 2, "Другой", nil ) and Store.MemberAt( original, 2, 2 ).n == "Player", "устаревшее подтверждение не удалит замену" )
check( Store.EditMember( id, 1, 1, ME ) and not original.leader, "удаление лидера очищает сохранённую корону" )
check( not Store.EditMember( id, 5, 1, nil, "Игрок" ), "места вне сетки недоступны" )

LEAVE() second( 3 )
local many = { {}, {} }
for i = 1, 12 do
	local g = i <= 6 and 1 or 2
	table.insert( many[ g ], i == 1 and ME or "Участник" .. i )
end
SET( "small", many ) second()
RPL.link = 2
react( "rpl_tab_current" )
check( RPL.model.invitable == 0 and not FIND( "InviteAllButton" ).enabled and mainForm.kids.LinkState == nil,
	"отряд заполнен, список не помещающихся игроков не выводится" )
local sameLoot = { kind = "party", members = {}, lootScheme = "MASTER", lootQuality = "RARE" }
local liveLoot = { kind = "party", list = {}, lootScheme = "GROUP", lootQuality = "RARE" }
check( RPL.View.Differs( sameLoot, liveLoot ), "учитывается изменение дележа" )
liveLoot.lootScheme, liveLoot.lootQuality = "MASTER", "EPIC"
check( RPL.View.Differs( sameLoot, liveLoot ), "учитывается изменение ценности" )

-- Сервер применяет обмен позже, а события других участников уже приходят.
LEAVE() second( 3 )
local layout = Store.Add( F( 0, "", "small", G12 ), "Расстановка" )
local swap = raid.SwapMembers
local function delayedSwap( g, k )
	SET( "small", G12 )
	local a, b = STATE.groups[ 1 ], STATE.groups[ g ]
	a[ 2 ], b[ k ] = b[ k ], a[ 2 ]
	RPL.link = layout
	RPL.Refresh()
	local queue = {}
	raid.SwapMembers = function( x, y ) table.insert( queue, { x, y } ) end
	react( "rpl_place_all", "PlaceAllButton" )
	EVENTS.EVENT_RAID_MEMBER_CHANGED( {} )
	EVENTS.EVENT_READY_CHECK_INFO_CHANGED( {} )
	EVENTS.EVENT_RAID_CHANGED( {} )
	check( #queue == 1, "обмен не повторён на старом составе, группа " .. g )
	raid.SwapMembers = swap
	for _, pair in ipairs( queue ) do swap( pair[ 1 ], pair[ 2 ] ) end
	EVENTS.EVENT_RAID_CHANGED( {} )
	check( same( STATE.groups, G12 ) and RPL.placing == 0, "обмен подтверждён фактическими местами, группа " .. g )
end
delayedSwap( 2, 4 )
delayedSwap( 1, 6 )

-- Простой перенос в неполном составе, затем порядок внутри группы.
SET( "small", { { ME, "Мракобес", "Ксаэль", "Вельмира" }, { "Торбьорн" } } )
local move, moves = raid.MoveMemberToGroup, {}
raid.MoveMemberToGroup = function( uid, g ) moves[ #moves + 1 ] = { uid, g } end
react( "rpl_place_all", "PlaceAllButton" )
EVENTS.EVENT_RAID_MEMBER_CHANGED( {} )
EVENTS.EVENT_RAID_CHANGED( {} )
check( #moves == 1, "до ответа сервера перенос отправлен один раз" )
raid.MoveMemberToGroup = move
if moves[ 1 ] then move( moves[ 1 ][ 1 ], moves[ 1 ][ 2 ] ) end
EVENTS.EVENT_RAID_CHANGED( {} )
EVENTS.EVENT_RAID_CHANGED( {} )
check( same( STATE.groups, { { ME, "Вельмира", "Ксаэль" }, { "Торбьорн", "Мракобес" } } )
	and RPL.placing == 0, "подтверждённый перенос сразу запускает следующий шаг" )

-- Нет ответа: аддон не меняет пару по кругу и по новой команде продолжает.
SET( "small", G12 )
local one = STATE.groups[ 1 ]
one[ 2 ], one[ 3 ] = one[ 3 ], one[ 2 ]
local attempts = 0
raid.SwapMembers = function() attempts = attempts + 1 end
react( "rpl_place_all", "PlaceAllButton" ) second( 7 )
check( attempts == 1 and RPL.placing > 0 and FIND( "PlaceAllButton" ).visible, "без подтверждения нет повторов" )
raid.SwapMembers = swap
react( "rpl_place_all", "PlaceAllButton" ) second()
check( same( STATE.groups, G12 ), "расстановку можно запустить снова" )

-- Сбор завершён, один обмен задержался. Вторая группа независима.
SET( "small", G12 )
local function scramble( g, x, y )
	local group = STATE.groups[ g ]
	group[ x ], group[ y ] = group[ y ], group[ x ]
end
scramble( 1, 2, 3 )
scramble( 2, 4, 5 )
local held, calls = nil, 0
raid.SwapMembers = function( a, b )
	calls = calls + 1
	if not held then held = { a, b } else swap( a, b ) end
end
RPL.link = layout
rmb( true )
second( 6 )
check( calls == 2 and STATE.groups[ 2 ][ 4 ] == G12[ 2 ][ 4 ], "задержка одного обмена не блокирует вторую группу" )
raid.SwapMembers = swap
if held then swap( held[ 1 ], held[ 2 ] ) end
EVENTS.EVENT_RAID_CHANGED( {} )
check( same( STATE.groups, G12 ) and RPL.placing == 0, "запоздавший обмен завершил расстановку без повтора" )

-- Сервер применяет операции, но события состава запаздывают.
SET( "small", G12 )
scramble( 1, 2, 3 )
scramble( 2, 4, 5 )
react( "rpl_place_all", "PlaceAllButton" )
AdvanceDelay( 500 )
check( same( STATE.groups, G12 ), "места проверяются без ожидания секундного таймера" )
second( 3 )

-- Десять подтверждённых шагов с интервалом 4 секунды.
SET( "small", G12 )
for g = 1, 2 do
	for k = 1, 5 do scramble( g, k, k + 1 ) end
end
local slow = {}
raid.SwapMembers = function( a, b ) slow[ #slow + 1 ] = { a, b } end
react( "rpl_place_all", "PlaceAllButton" )
for n = 1, 10 do
	second( 4 )
	if slow[ n ] then swap( slow[ n ][ 1 ], slow[ n ][ 2 ] ) end
	EVENTS.EVENT_RAID_CHANGED( {} )
end
raid.SwapMembers = swap
check( same( STATE.groups, G12 ) and #slow == 10, "успешная расстановка не обрывается через 30 секунд" )

-- При переключении карточки под курсором появляется вторая кнопка.
-- Обе кнопки находятся в одной области, отпускание не должно запускать сбор.
LEAVE() second( 3 )
Store.SetQuickRef( layout )
SET( "small", { { ME, "Вельмира" } } ) second()
INVITES = {}
react( "rpl_tab_quick" )
react( "rpl_start_invite", "StartInviteButton", { active = true } )
check( #INVITES == 10 and RPL.tab == "current", "первое нажатие сразу зовёт десятерых" )
react( "rpl_invite_all", "InviteAllButton", { active = false } )
check( #INVITES == 10, "отпускание над другой кнопкой не дублирует вызов" )
react( "rpl_start_invite", "StartInviteButton", { active = false } )
react( "rpl_invite_all", "InviteAllButton", { active = true } )
react( "rpl_invite_all", "InviteAllButton", { active = false, widget = FIND( "Other" ) } )
check( #INVITES == 20, "смена виджета при отпускании не дублирует приглашения" )
react( "rpl_invite_all", "InviteAllButton", { active = true } )
react( "rpl_invite_all", "InviteAllButton", { active = false } )
check( #INVITES == 30, "ещё одно нажатие в том же кадре сразу отправляет приглашения" )

-- Последний вошёл до подтверждения прав лидера.
SET( "small", G12, "Вельмира" )
scramble( 1, 2, 3 )
EVENTS.EVENT_RAID_CHANGED( {} )
check( not same( STATE.groups, G12 ) and not FIND( "UpdateButton" ).visible, "до получения прав не предлагаем записать промежуточные места" )
STATE.leader = ME
EVENTS.EVENT_RAID_LEADER_CHANGED( {} )
check( same( STATE.groups, G12 ) and #INVITES == 30, "при получении прав расстановка стартует сразу и без дозывов" )

-- Ушёл единственный игрок первой группы, игра сдвинула вторую на её место.
LEAVE() second( 3 )
local compact = Store.Add( F( 0, "", "small", { { "Тарвин" }, { ME, "Дорн", "Ульма" } } ), "После выхода" )
SET( "small", { { "Тарвин" }, { ME, "Дорн", "Ульма" } } )
RPL.link = compact
second()
SET( "small", { { ME, "Дорн", "Ульма" } } )
EVENTS.EVENT_RAID_MEMBER_REMOVED( {} )
react( "rpl_tab_saved" )
openCard()
clickSlot( RPL.View.ui.groups[ 1 ].slots[ 1 ].KickButton, "rpl_kick" )
react( "rpl_dialog_ok" )
react( "rpl_tab_current" )
check( #Store.Get( compact ).members == 3 and Store.Get( compact ).members[ 1 ].g == 2, "в сохранённом остались исходные ячейки второй группы" )
check( not RPL.model.badge and not FIND( "UpdateButton" ).visible and not FIND( "SaveAsNewButton" ).visible,
	"после удаления ушедшего пустая группа не считается изменением" )
check( #RPL.model.misplaced == 0 and #INVITES == 30, "не переносим в несуществующую группу и не приглашаем повторно" )

SET( "small", { { ME, "Ульма" } } )
EVENTS.EVENT_RAID_MEMBER_REMOVED( {} )
react( "rpl_tab_saved" )
openCard()
clickSlot( RPL.View.ui.groups[ 2 ].slots[ 2 ].KickButton, "rpl_kick" )
react( "rpl_dialog_ok" )
react( "rpl_tab_current" )
check( #Store.Get( compact ).members == 2 and not RPL.model.badge and not FIND( "UpdateButton" ).visible,
	"удаление из середины сохранённой группы не требует обновления" )

Store.SetLoot( compact, RPL.st.lootScheme == "GROUP" and "MASTER" or "GROUP", RPL.st.lootQuality )
RPL.Refresh()
check( RPL.model.badge and not FIND( "UpdateButton" ).visible and not FIND( "SaveAsNewButton" ).visible,
	"разница только в дележе видна на индикаторе, но не требует перезаписи состава" )
SET( "small", { { "Ульма", ME } } )
RPL.Refresh()
check( FIND( "UpdateButton" ).visible, "реальное изменение порядка можно сохранить даже при отличиях дележа" )

local old = F( 0, "", "small", { { ME }, { "Телепорт", "ЛавандаМира" } }, {}, nil, "GROUP", "GOODS" )
old.members[ 3 ].s = 3
local oldId = Store.Add( old, "С пробелом" )
Store.Load()
SET( "small", { { ME }, { "Телепорт", "ЛавандаМира" } } )
RPL.link = oldId
RPL.Refresh()
local fixed = Store.Get( oldId )
check( Store.MemberAt( fixed, 2, 2 ) and Store.MemberAt( fixed, 2, 2 ).n == "ЛавандаМира"
	and not Store.MemberAt( fixed, 2, 3 ) and not FIND( "UpdateButton" ).visible and not FIND( "SaveAsNewButton" ).visible,
	"старая запись без повторного сохранения совпадает с текущим порядком при другом дележе" )

print( fails == 0 and "ВСЁ ОК" or ( "ИТОГ: ошибок " .. fails ) )
os.exit( fails == 0 and 0 or 1 )
