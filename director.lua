-- ICONIC HEIST: когда начинать случайные события, учёт игрового времени и
-- смена игровой сессии (смерть / загрузка / выход в меню).
--
-- Частота задаётся в Mod Settings (вкладка «ICONIC HEIST», см.
-- r6/scripts/PoliceChaseSettings). Без Mod Settings - на вкладке Settings
-- в оверлее CET.
local D={}
-- следующее событие - в случайный момент внутри диапазона, секунды игры
-- 0.20.0: круг из трёх пауз: 8-15, 15-25, 25-45 мин игры, потом снова
D.ranges={{480,900},{900,1500},{1500,2700}}
D.step=1           -- из какого диапазона ждём следующую погоню (в файле)
D.arasaka={1200,1500} -- Arasaka отдельно: раз в 20-25 мин игры
D.minGap=300       -- не меньше 5 мин между полицией и Arasaka
D.aSince,D.aNext=0,nil -- таймер Arasaka (в файле)
D.breather={60,120}    -- передышка после боя, розыска, сюжетной сцены
D.since=0          -- секунд игры после последнего события (в файле)
D.next=nil         -- при каком since придёт следующее (в файле)
D.had=false        -- хоть одна погоня уже была (в файле)
D.hinted=false     -- подсказка на первой погоне показана (в файле)
D.lastMissed=false -- прошлую уже приблизили из-за пропуска (в файле)
D.calm,D.need=0,0  -- спокойных секунд после боя и сколько их нужно
D.retry=0          -- пауза, если рядом нет дороги, и после загрузки
D.lost=false       -- игрока не было: главное меню или загрузка
D.stamp=nil        -- отметка текущей игровой сессии (PoliceChaseSettings.reds)
D.dead=false
D.modSettings=false

local saveIn=30
local busyIn,busyNow=0,false

local function roll(r) return r[1]+math.random()*(r[2]-r[1]) end
local function range() return D.ranges[D.step] or D.ranges[1] end

local function player()
 local ok,p=pcall(Game.GetPlayer)
 if not ok or not p then return nil end
 if IsDefined then
  local okD,defined=pcall(IsDefined,p)
  if okD and defined==false then return nil end
 end
 local okA,attached=pcall(function() return p:IsAttached() end)
 if okA and attached==false then return nil end
 return p
end

local function call(obj,name)
 if not obj then return nil end
 local ok,v=pcall(function() return obj[name](obj) end)
 if ok then return v end
end

local function bridge()
 local ok,s=pcall(function() return Game.GetScriptableSystemsContainer():Get('PoliceChaseSettings') end)
 if ok then return s end
end

-- меню, пауза и фоторежим в игровое время не входят
local function frozen()
 local ok,v=pcall(function()
  local ui=GetAllBlackboardDefs().UI_System
  return Game.GetBlackboardSystem():Get(ui):GetBool(ui.IsInMenu)
 end)
 if ok and v==true then return true end
 ok,v=pcall(function() return Game.GetTimeSystem():IsPausedState() end)
 return ok and v==true
end

function D.arasakaDue() return D.aNext~=nil and D.aSince>=D.aNext end
-- city=false: в Пустошах Arasaka не ездит, ждёт возвращения в город
function D.due(city)
 local police=D.next~=nil and D.since>=D.next
 return D.retry<=0 and D.calm>=D.need and (police or (city~=false and D.arasakaDue()))
end
function D.remaining() return math.max(0,math.min((D.next or 0)-D.since,(D.aNext or 1e9)-D.aSince),D.retry,D.need-D.calm) end
function D.started(M)
 D.retry=0;D.had=true
 if M.arasakaEvent then D.aSince=0;D.aNext=roll(D.arasaka) else D.since=0;D.next=roll(range()) end
end
-- после начала одной погони другая не раньше чем через 5 мин
function D.spacing(M)
 if M.arasakaEvent then D.next=math.max(D.next or 0,D.since+D.minGap)
 else D.aNext=math.max(D.aNext or 0,D.aSince+D.minGap) end
end
-- погоня действительно поехала: следующая пауза из следующего диапазона
function D.advance() D.step=D.step%#D.ranges+1 end
function D.failed(sec) D.retry=math.max(D.retry,sec) end

-- игра запущена (настройки уже прочитаны)
function D.launched()
 if not D.next then D.since,D.had,D.next=0,false,roll(range()) end
 if not D.aNext then D.aSince,D.aNext=0,roll(D.arasaka) end
end

-- Возвращает 'play', 'dead' или nil (нет игровой сессии).
function D.update(M,dt)
 local p=player()
 if not p then D.lost=true;return nil end
 local sys=bridge()
 local stamp=call(sys,'GetSessionStamp')
 if type(stamp)~='number' or stamp==0 then stamp=nil end
 local new=D.lost or (stamp~=nil and D.stamp~=nil and stamp~=D.stamp)
 D.stamp=stamp or D.stamp
 D.lost=false
 if new then
  D.dead=false;D.retry=30;D.calm,D.need=0,0;busyIn,busyNow=0,false
  M.hardReset('new game session')
 end
 local ok,dead=pcall(function() return p:IsDead() end)
 if ok and dead==true then
  if not D.dead then D.dead=true;M.onPlayerDeath() end
  return 'dead'
 end
 D.dead=false
 if dt and dt>0 and not frozen() then
  dt=math.min(dt,.5)
  D.since=D.since+dt
  D.aSince=D.aSince+dt
  if D.retry>0 then D.retry=D.retry-dt end
  -- после боя, розыска или сцены нужна спокойная минута-две
  busyIn=busyIn-dt
  if busyIn<=0 then busyIn=.5;busyNow=M.busy(p) end
  if busyNow then
   if D.calm>0 or D.need==0 then D.need=roll(D.breather) end
   D.calm=0
  elseif D.calm<D.need then D.calm=D.calm+dt end
  saveIn=saveIn-dt
  if saveIn<=0 then saveIn=30;M.saveSettings() end
 end
 return 'play'
end

return D
