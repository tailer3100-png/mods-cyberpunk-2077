-- Записки с тела бандита (0.19.29): настоящий лут. Имплант и одна случайная
-- записка кладутся в инвентарь бандита - V забирает их из окна лута на теле,
-- как обычный лут. Ничего не выдаётся автоматически.
--
-- 0.19.41 (баги 0.19.40: чип назывался "invalid" и не читался): полноценный
-- конвейер архивного чипа по рецепту CDPR (creating-custom-shards.md):
--   * PoliceChase_journal.archive       - shards.journal (7 записей
--     gameJournalOnscreen pc_note_1..7, тег notes) + pc_notes.json
--     (локализация: заголовок «Чип с данными» + 7 текстов).
--   * PoliceChase_journal.archive.xl    - journal: + localization: onscreens:
--     (требуется ArchiveXL!).
--   * 7 предметов Items.PoliceChaseNote1..7 с localizedName LocKey (имя
--     «Чип с данными» вместо "invalid") и 7 действий Read с journalEntry =
--     путь к своей записи журнала (чип открывается штатным чтением).
-- LocKey#N <-> primaryKey N в pc_notes.json (общий заголовок + 7 текстов + 7
-- имён «Чип с данными: <заголовок>» для лута; строки - точные, дробные числа
-- Lua их не хранят).
local N={pending={},bag={}}
local LK_NAME={
 'LocKey#2281215166693563674','LocKey#2281215166693563675','LocKey#2281215166693563676',
 'LocKey#2281215166693563677','LocKey#2281215166693563678','LocKey#2281215166693563679',
 'LocKey#2281215166693563680'}
local LK_FALLBACK='LocKey#2281215166693563663'
local function displayName(i,title) return 'Чип с данными: '..(title or '') end
-- 0.19.43: the journalEntry separator is PROBED at runtime (the game's own
-- shard pickup callback resolves the entry from this flat; a wrong separator
-- means no vanilla "Read" prompt after pickup).
local entrySep='/'
local function entryPath(i)
 local s=entrySep
 return 'onscreens'..s..'emails'..s..'quests'..s..'minor_quest'..s..'policechase'..s..'shards'..s..'pc_note_'..i
end
N.list={
 {'Не тот заказчик',[[Знаешь, что мне нравится в нашей работе? Стабильность.

Каждый раз одно и то же: находим клиента, крадём товар, получаем аванс, потом нас пытаются убить.

Я даже начал подозревать, что проблема не в заказчиках.

Хотя нет. Нет, проблема точно в заказчиках. Особенно в том ублюдке, который сказал, что Милитеха не будет.]]},
 {'Я же говорил',[[Я говорил тебе, что эта затея воняет дерьмом ещё до того, как мы сели в машину.

Но нет, великий стратег решил, что знает город лучше всех.

Ну что, стратег? Как тебе обстановка? Нравится пейзаж? Особенно вот эта мигалка в зеркале?

Я бы сейчас многое отдал за возможность вернуться на десять минут назад и дать себе по ебалу за то, что согласился работать с тобой.]]},
 {'Я не создан для бедности',[[Ты вообще понимаешь, какой товар у нас в машине?! Этот имплант стоит больше, чем вся твоя родословная, включая ещё не родившихся идиотов!

Мы сейчас буквально в одном шаге от богатства. Одном, блядь, шаге!

Да, за нами Милитех. Да, машина разваливается. Но это временные трудности! У великих людей всегда проблемы с логистикой!]]},
 {'Проклятая сделка',[[Этот имплант должен был изменить нашу жизнь.

Мы должны были получить деньги, снять пентхаус, заказать шлюх и забыть про эту вонючую жизнь.

Но нет! Какой-то корпоративный охранник решил стать героем месяца, а наш покупатель, видимо, вообще родился мудаком.

Я клянусь, если мы выберемся, я открою собственную корпорацию.

Название будет «Нахуй всех».]]},
 {'Критика сервиса',[[Я хочу оставить отзыв.

Корпоративная охрана — ноль звёзд. Слишком много внимания, слишком мало гостеприимства.

Милитех — минус пять звёзд. Постоянно едет за клиентом, не уважает личное пространство.

Транспорт — отдельная жалоба. Машина дрянь, водитель ещё хуже.

Зато имплант хороший. Пять звёзд. Рекомендую. Только нахуя он мне, если нас сейчас обнулят?]]},
}
-- 0.19.41: a REAL gameJournalOnscreen entry per note (PoliceChase_journal).
-- The shard popup calls the native SetEntryVisited(entry, true) on close and
-- DIES on a nil entry (the old crash), so the popup is queued ONLY with a real
-- JournalOnscreen entry; without one the note stays in the shard journal only.
local entryCache={}
local function findEntry(i)
 local path=entryPath(i)
 local c=entryCache[path]
 if c~=nil then return c or nil end
 local found
 for _,p in ipairs({path,path:gsub('/','\\')}) do
  if found then break end
  pcall(function()
   local e=Game.GetJournalManager():GetEntryByString(p,'gameJournalOnscreen')
   if e then found=e end
  end)
 end
 if not found then
  -- Fallback (no ArchiveXL / journal not merged): any real JournalOnscreen is
  -- a valid entry - the popup only marks it visited and shows OUR title/text.
  pcall(function()
   local jm=Game.GetJournalManager()
   local ctx=JournalRequestContext.new()
   pcall(function()
    local sf=JournalRequestStateFilter.new()
    sf.active=true;sf.inactive=true;sf.succeeded=true;sf.failed=true
    ctx.stateFilter=sf
   end)
   pcall(function() ctx.stateFilter.active=true;ctx.stateFilter.inactive=true end)
   local a,b=jm:GetOnscreens(ctx,'notes')
   local groups=type(a)=='table' and a or b
   if type(groups)=='table' then
    for _,g in ipairs(groups) do
     local es=g:GetEntries()
     if es and #es>0 then found=es[1];break end
    end
   end
  end)
 end
 entryCache[path]=found or false
 print('[ICONIC HEIST] note entry '..i..': '..(found and 'found' or 'none (journal only)'))
 return found or nil
end
-- 0.19.44 (user: "убери авто-открытие"): picking the chip up does NOT open
-- any window - the vanilla game shows its own short "Read" prompt (T key)
-- from the shard pickup notification. This only logs and keeps the text for
-- the diagnostics overlay.
function N.picked(note,idx)
 local disp=displayName(idx,note[1])
 N.current={title=disp,text=note[2]}
 -- в журнал шардов запись не добавляется: там (в .archive) старые тексты
 print('[ICONIC HEIST] note picked up: '..note[1])
 -- 0.19.47: открыть чип автоматически, чуть позже окна лута
 N.openNote,N.openIdx,N.openAt=note,idx,os.clock()+0.8
end
-- 0.19.48: the game removes Gen_Readable items from V's inventory inside
-- PlayerPuppet.OnItemAddedToInventory (it only activates the journal entry),
-- so counting V's inventory never saw the chip and nothing auto-opened.
-- init.lua forwards that pickup event here.
function N.onItemAdded(itemID)
 if not itemID then return end
 local tid=ItemID.GetTDBID(itemID)
 for i=1,#N.list do
  if tid==TweakDBID.new('Items.PoliceChaseNote'..i) then
   for k=#N.pending,1,-1 do
    if N.pending[k].idx==i then table.remove(N.pending,k) end
   end
   N.picked(N.list[i],i)
   return
  end
 end
end
-- Show a note in the game's shard window (title + paragraphs, like in-game).
function N.show(note,idx)
 if not note then
  if #N.bag==0 then for i=1,#N.list do N.bag[i]=i end end
  idx=table.remove(N.bag,math.random(#N.bag))
  note=N.list[idx]
 end
 local disp=displayName(idx,note[1])
 N.current={title=disp,text=note[2]}
 print('[ICONIC HEIST] note: '..note[1])
 -- текст только в игровом окне шарда: отдельного окна CET с тем же текстом нет
 local entry=idx and findEntry(idx) or nil
 if entry then
  local ok,err=pcall(function()
   local e=NotifyShardRead.new()
   e.title=disp;e.text=note[2];e.entry=entry
   Game.GetUISystem():QueueEvent(e)
  end)
  print('[ICONIC HEIST] note popup '..(ok and 'queued' or ('failed ('..tostring(err)..')')))
 end
end
-- random note without repeats until all notes have been shown; remembers the
-- pick so noteItemID() can hand out the matching Items.PoliceChaseNoteN.
function N.nextNote()
 if #N.bag==0 then for i=1,#N.list do N.bag[i]=i end end
 N.pick=table.remove(N.bag,math.random(#N.bag))
 return N.list[N.pick]
end
-- The loot items that represent the notes in the corpse loot window.
-- 0.19.39 (user request: "как архивный чип"): REAL archive-chip items built
-- from the game's own shard recipe (CDPR custom-shard guide): gamedataItem_Record
-- items with itemType ItemType.Gen_Readable and tags Shard/Readable, each with
-- a gamedataItemAction_Record (actionName: Read, journalEntry: its own
-- gameJournalOnscreen path) as secondary action. Created at runtime through
-- CET's TweakDB:CreateRecord(name, type).
local notesMade,noteTrace
local function makeNotes()
 if notesMade then return end
 notesMade=true
 local trace=''
 -- 0.19.43: probe which separator the game's journal resolver accepts and
 -- bake the winning one into the action flats (the vanilla shard pickup
 -- "Read" prompt resolves the entry from this flat).
 pcall(function()
  local jm=Game.GetJournalManager()
  for _,s in ipairs({'/','\\'}) do
   local p='onscreens'..s..'emails'..s..'quests'..s..'minor_quest'..s..'policechase'..s..'shards'..s..'pc_note_1'
   local e
   pcall(function() e=jm:GetEntryByString(p,'gameJournalOnscreen') end)
   if e then entrySep=s;break end
  end
 end)
 print('[ICONIC HEIST] note journal sep: '..(entrySep=='/' and '/' or '\\')..' (entry resolvable = '..tostring(findEntry(1)~=nil)..')')
 local function flat(rec,f,v)
  local o,r=pcall(function() return TweakDB:SetFlat(rec..'.'..f,v) end)
  if not o or r==false then trace=trace..' ['..f..' fail]' end
 end
 for i=1,#N.list do
  local id='Items.PoliceChaseNote'..i
  local function exists(x) local o,r=pcall(function() return TweakDB:GetRecord(x) end) return o and r~=nil end
  if not exists(id) then
   local o,e=pcall(function() assert(TweakDB:CreateRecord(id,'gamedataItem_Record'),'create failed') end)
   if not o then trace=trace..' item'..i..'='..tostring(e) end
   flat(id,'itemType','ItemType.Gen_Readable')
   flat(id,'itemCategory','ItemCategory.General')
   flat(id,'quality','Quality.Common')
   flat(id,'canDrop',true)
   flat(id,'savable',true)
   flat(id,'isSingleInstance',false)
   flat(id,'mass',1)
   flat(id,'icon','UIIcon.ItemIcon')
   flat(id,'dropObject','defaultItemDrop')
   -- имя «Чип с данными»; заголовок истории виден в окне чтения
   flat(id,'localizedName',LK_FALLBACK)
   flat(id,'friendlyName',displayName(i,N.list[i][1]))
   flat(id,'tags',{'Readable','Shard','SkipActivityLog','HideAtVendor'})
   flat(id,'objectActions',{'ItemAction.Drop'})
  end
  pcall(function() TweakDB:Update(id) end)
 end
 noteTrace=trace
 print('[ICONIC HEIST] note loot items: Items.PoliceChaseNote1..'..#N.list..trace)
end
function N.noteItemID()
 if N.itemOverride and N.itemOverride~='' then return N.itemOverride end
 makeNotes()
 if not TweakDB or not TweakDB:GetRecord('Items.PoliceChaseNote1') then return nil end
 return 'Items.PoliceChaseNote'..(N.pick or 1)
end
-- Register a note that waits for V to loot its chip from the corpse.
-- 0.19.43: the PLAYER counter alone is the trigger (baseline at queue time,
-- fires when it GROWS = V picked the chip up). The old corpse-side check is
-- gone: with the pre-death give the corpse counter reads 1 while alive and 0
-- once the body becomes a loot container, which fired the note at DEATH (the
-- 0.19.39 bug again).
function N.queueNote(note,watch,owner)
 local base=0
 if watch then pcall(function() base=Game.GetTransactionSystem():GetItemQuantity(Game.GetPlayer(),ItemID.FromTDBID(TweakDBID.new(watch))) end) end
 N.pending[#N.pending+1]={title=note[1],text=note[2],watch=watch,base=type(base)=='number' and base or 0,owner=owner,idx=N.pick}
end
-- Loot watch: logs when V takes its chip from the corpse loot window and
-- keeps the text for the overlay. No window opens - the vanilla "Read"
-- prompt (T) does the reading offer. Nothing fires at the bandit's death.
function N.tick()
 if N.openNote and os.clock()>=N.openAt then
  local inMenu=false
  pcall(function()
   local ui=GetAllBlackboardDefs().UI_System
   inMenu=Game.GetBlackboardSystem():Get(ui):GetBool(ui.IsInMenu)
  end)
  if not inMenu then
   local note,idx=N.openNote,N.openIdx;N.openNote=nil
   local ok,err=pcall(N.show,note,idx)
   if not ok then print('[ICONIC HEIST] note open error: '..tostring(err)) end
  end
 end
 if #N.pending==0 then return end
 pcall(function()
  local now=os.clock()
  if now<(N.tNext or 0) then return end
  N.tNext=now+0.4
  local ts=Game.GetTransactionSystem();local pl=Game.GetPlayer()
  for i=#N.pending,1,-1 do
   local p=N.pending[i]
   if not p.watch then
    table.remove(N.pending,i);N.picked({p.title,p.text},p.idx)
   else
    local tid=ItemID.FromTDBID(TweakDBID.new(p.watch))
    local q=ts:GetItemQuantity(pl,tid)
    local took=type(q)=='number' and q>p.base
    if took then
     table.remove(N.pending,i)
     -- 0.19.39: the chip STAYS in the inventory as a collectible - it is
     -- not consumed on open (the old placeholder was).
     N.picked({p.title,p.text},p.idx)
    end
   end
  end
 end)
end
function N.reset() N.pending={};N.openNote=nil;N.current=nil;N.tNext=0 end
N.init=makeNotes
return N
