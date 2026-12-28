-- ICONIC HEIST: финал погони. Вторая машина NCPD появляется впереди бандита и
-- идёт на таран. Машину толкают физические импульсы, в ней двое копов:
-- после удара они выходят и вступают в бой.
-- Если поставить или разогнать её не вышло - обычная остановка (fallback).
local R={job=nil,id=nil,key=nil,crew={},hooks=nil,exitAt=nil}
local COP_MA='Character.ncpd_police_ranged2_lexington_ma'
local COP_WA='Character.ncpd_police_ranged2_lexington_wa'
local SEATS={'seat_front_left','seat_front_right'}
local RECORDS={
 'Vehicle.v_standard2_archer_hella_police',
 'Vehicle.v_standard2_villefort_cortes_police',
 'Vehicle.v_standard3_chevalier_emperor_police_siren',
 'Vehicle.v_standard3_chevalier_emperor_police',
 'Vehicle.v_standard25_thorton_merrimac_police',
}
local function say(s) print('[ICONIC HEIST] ram: '..s) end
local function flat(a,b) return math.sqrt((a.x-b.x)^2+(a.y-b.y)^2) end
local function blocked(a,b)
 local ok,hit=pcall(function()
  return Game.GetSpatialQueriesSystem():SyncRaycastByCollisionGroup(
   Vector4.new(a.x,a.y,a.z,1),Vector4.new(b.x,b.y,b.z,1),'Static',false,false)
 end)
 return not ok or hit==true
end
local function push(v,x,y,z)
 local p=v:GetWorldPosition()
 local mass=1800
 pcall(function() local m=v:GetTotalMass();if m and m>100 then mass=m end end)
 local ev=PhysicalImpulseEvent.new()
 ev.radius=1.0
 ev.worldPosition=Vector3.new(p.x,p.y,p.z+0.4)
 ev.worldImpulse=Vector3.new(x*mass,y*mass,(z or 0)*mass)
 v:QueueEvent(ev)
end
-- точка засады: открытое ровное место. Сначала строго в лоб, потом всё более
-- широкий угол. Порядок всегда один и тот же, без случайного выбора.
-- level: 0 - полная проверка, машина прячется от взгляда V; 1 - можно и на виду,
-- но далеко; 2 - крайний случай: только прямо по курсу
local ANGLES={0,-15,15,-30,30,-45,45}
local DISTS={65,80,95,50,110}
local function findSpot(car,level)
 local p,f=car:GetWorldPosition(),car:GetWorldForward()
 local len=math.sqrt(f.x*f.x+f.y*f.y)
 if len<.9 then return nil end
 local fx,fy=f.x/len,f.y/len
 local me=Game.GetPlayer():GetWorldPosition()
 local look=Game.GetCameraSystem():GetActiveCameraForward()
 local ll=math.max(math.sqrt(look.x^2+look.y^2),.01)
 local eye={x=me.x,y=me.y,z=me.z+1.7}
 local function up(q,h) return {x=q.x,y=q.y,z=q.z+h} end
 local function ground(x,y,near)
  local ok,hit,tr=pcall(function()
   return Game.GetSpatialQueriesSystem():SyncRaycastByCollisionGroup(
    Vector4.new(x,y,near+2.5,1),Vector4.new(x,y,near-4,1),'Static',false,false)
  end)
  if ok and hit and tr then return tr.position.z end
 end
 -- машина целиком помещается: ровная земля под углами и пусто вокруг
 local function roomy(s,ux,uy)
  local function at(a,b,h) return {x=s.x+ux*a-uy*b,y=s.y+uy*a+ux*b,z=s.z+h} end
  for _,a in ipairs({-2.8,2.8}) do
   for _,b in ipairs({-1.4,1.4}) do
    local q=at(a,b,0)
    local z=ground(q.x,q.y,s.z)
    if not z or math.abs(z-s.z)>.35 then return false end
   end
  end
  for _,h in ipairs({.5,1.3}) do
   for _,b in ipairs({-1.6,0,1.6}) do if blocked(at(-3.2,b,h),at(3.2,b,h)) then return false end end
   for _,a in ipairs({-2.8,0,2.8}) do if blocked(at(a,-1.6,h),at(a,1.6,h)) then return false end end
  end
  return true
 end
 -- коридор разгона до точки удара: три луча по ширине и земля без обрывов
 local function open(a,b,wide)
  local dx,dy=b.x-a.x,b.y-a.y
  local d=math.sqrt(dx*dx+dy*dy)
  if d<1 then return false end
  local nx,ny=-dy/d,dx/d
  for _,w in ipairs(wide and {-1.3,0,1.3} or {0}) do
   for _,h in ipairs({.6,1.3}) do
    if blocked({x=a.x+nx*w,y=a.y+ny*w,z=a.z+h},{x=b.x+nx*w,y=b.y+ny*w,z=b.z+h}) then return false end
   end
  end
  local last=a.z
  for k=1,math.floor(d/6) do
   local q=k*6/d
   local z=ground(a.x+dx*q,a.y+dy*q,last)
   if not z or math.abs(z-last)>1.2 then return false end
   last=z
  end
  return true
 end
 local function unseen(s)
  local d=flat(s,me)
  if d<30 then return false end
  if level>0 and d>=70 then return true end
  if ((s.x-me.x)*look.x+(s.y-me.y)*look.y)/(d*ll)<-.2 then return true end
  return blocked(eye,up(s,.7)) and blocked(eye,up(s,1.8))
 end
 for _,deg in ipairs(level<2 and ANGLES or {0}) do
  local a=math.rad(deg)
  local rx,ry=fx*math.cos(a)-fy*math.sin(a),fx*math.sin(a)+fy*math.cos(a)
  for _,d in ipairs(DISTS) do
   -- точка удара впереди бандита; копы заезжают на неё по прямой под углом deg
   local ax,ay=p.x+fx*d*.45,p.y+fy*d*.45
   local x,y=ax+rx*d*.55,ay+ry*d*.55
   local z,az=ground(x,y,p.z),ground(ax,ay,p.z)
   if z and az and math.abs(z-p.z)<4 then
    local s,aim={x=x,y=y,z=z},{x=ax,y=ay,z=az}
    if not (R.occupied and R.occupied(s,-rx,-ry)) and unseen(s) and (level==2 or roomy(s,-rx,-ry)) and open(s,aim,level<2) and open(p,aim,false) then
     return s,math.deg(math.atan2(rx,-ry)),{aim=aim,run=flat(s,aim),deg=deg}
    end
   end
  end
 end
end
local function pickPoliceCar()
 local valid={}
 for _,id in ipairs(RECORDS) do
  local ok,r=pcall(function() return TweakDB:GetRecord(id) end)
  if ok and r~=nil and not id:lower():find('hellhound',1,true) then valid[#valid+1]=id end
 end
 return #valid>0 and valid[math.random(#valid)] or RECORDS[1]
end
local function spawn(s,yaw)
 local spec=DynamicEntitySpec.new()
 spec.persistState=false;spec.persistSpawn=false;spec.alwaysSpawned=true;spec.spawnInView=true
 local useMilitech=R.useMilitech and R.militech
 spec.recordID=TweakDBID.new(useMilitech and R.militech.car() or pickPoliceCar())
 spec.position=Vector4.new(s.x,s.y,s.z+.1,1) -- s.z = уровень земли
 spec.orientation=EulerAngles.new(0,0,yaw):ToQuat()
 return Game.GetDynamicEntitySystem():CreateEntity(spec)
end
-- автоматы экипажа тарана: выдаются и держатся в руках, пистолет забирается
local RIFLES={'Items.Preset_Ajax_Default','Items.Preset_Copperhead_Default','Items.Preset_Masamune_Default'}
local function copRecord(sex)
 R.cops=R.cops or {}
 if R.cops[sex] then return R.cops[sex] end
 local found={}
 pcall(function()
  for _,r in ipairs(TweakDB:GetRecords('gamedataCharacter_Record')) do
   local n=r:GetID().value;local l=n and n:lower() or ''
   if l:find('ncpd',1,true) and l:find('police',1,true)
    and (l:find('ajax',1,true) or l:find('copperhead',1,true) or l:find('lexington',1,true))
    and not l:find('max_?tac') and not l:find('netwatch',1,true)
    and l:match('_('..sex..')$') then
    local okE,ep=pcall(function() return TweakDB:GetFlat(n..'.entityTemplatePath') end)
    if not (okE and ep and tostring(ep):lower():find('max_tac',1,true)) then found[#found+1]=n end
   end
  end
 end)
 table.sort(found)
 say('cop records ('..sex..'): '..table.concat(found,', '))
 R.cops[sex]=#found>0 and found[math.random(#found)] or (sex=='wa' and COP_WA or COP_MA)
 return R.cops[sex]
end
local function rifle(c,npc,now)
 if now<(c.gunAt or 0) then return end
 c.gunAt=now+1.5
 local ts=Game.GetTransactionSystem()
 local slot=TweakDBID.new('AttachmentSlots.WeaponRight')
 local name
 for _,n in ipairs(RIFLES) do if TweakDB:GetRecord(n) then name=n;break end end
 if not name then return end
 local tdb=TweakDBID.new(name);local id=ItemID.FromTDBID(tdb)
 local held
 pcall(function() local w=ts:GetItemInSlot(npc,slot);if w then held=tostring(ItemID.GetTDBID(w:GetItemID())) end end)
 if held==tostring(tdb) then return end
 c.gunTries=(c.gunTries or 0)+1
 if c.gunTries>3 then return end -- не взял: пусть воюет своим оружием
 if ts:GetItemQuantity(npc,id)<1 then ts:GiveItem(npc,id,1) end
 local cmd=NewObject('AIEquipCommand')
 cmd.slotId=slot;cmd.itemId=id
 npc:GetAIControllerComponent():SendCommand(cmd:Copy())
 say('officer takes '..name)
end
local function spawnCrew(v)
 local p=v:GetWorldPosition()
 for i,seat in ipairs(SEATS) do
  local spec=DynamicEntitySpec.new()
  spec.persistState=false;spec.persistSpawn=false;spec.alwaysSpawned=true;spec.spawnInView=true
  -- первый мужчина, вторая женщина; в городе - NCPD, в Пустошах - Militech
  local sex=i==1 and 'ma' or 'wa'
  local useMilitech=R.useMilitech and R.militech
  spec.recordID=TweakDBID.new((useMilitech and R.militech.pick(sex)) or copRecord(sex))
  spec.position=Vector4.new(p.x,p.y,p.z+.2,1)
  spec.orientation=v:GetWorldOrientation()
  R.crew[i]={id=Game.GetDynamicEntitySystem():CreateEntity(spec),seat=seat}
 end
 if R.onSync then pcall(R.onSync) end
end
local function mount(c,npc,v)
 local cmd=NewObject('AIMountCommand');local data=MountEventData.new()
 data.mountParentEntityId=v:GetEntityID();data.isInstant=true
 data.setEntityVisibleWhenMountFinish=true;data.ignoreHLS=false
 local opts=NewObject('handle:gameMountEventOptions')
 opts.entityID=v:GetEntityID();opts.alive=true;opts.occupiedByNeutral=true
 data.mountEventOptions=opts;data.slotName=c.seat;cmd.mountData=data
 npc:GetAIControllerComponent():SendCommand(cmd:Copy())
end
local function unmount(c,npc,v)
 local cmd=NewObject('AIUnmountCommand');local data=MountEventData.new()
 data.mountParentEntityId=v:GetEntityID();data.slotName=c.seat;data.isInstant=false
 cmd.mountData=data
 npc:GetAIControllerComponent():SendCommand(cmd:Copy())
end
-- после выхода копы остаются на месте: обратно в машину не садятся
local function stay(c,npc,v,state,now)
 if c.posing then return end -- стоит в позе: это не посадка в машину
 if now<(c.watch or 0) then return end
 c.watch=now+.5
 -- V сел в эту машину: она его, двигатель не трогаем
 local mine=Game.GetMountedVehicle(Game.GetPlayer())
 if not (mine and tostring(mine:GetEntityID().hash)==R.key) then
  pcall(function() v:TurnEngineOn(false) end)
 end
 if Game.GetMountingFacility():IsMountedToAnything(npc:GetEntityID()) then
  pcall(function() c.seat=v:GetSlotIdForMountedObject(npc).value end)
  unmount(c,npc,v)
  say('officer got back in - out again')
  return
 end
 local hot=false
 pcall(function() hot=npc:IsPuppetInCombat()==true end)
 local ai=npc:GetAIControllerComponent()
 if state=='aftermath' and not hot and not c.hold then
  local cmd=NewObject('handle:AIHoldPositionCommand')
  cmd.duration=600
  ai:SendCommand(cmd);c.hold=cmd
 elseif hot and c.hold then -- напали: снова свободны для боя
  ai:StopExecutingCommand(c.hold,true);c.hold=nil
 end
end
-- сирена, пока экипаж в машине; мигалки горят и после высадки
local function signals(v,now)
 if now<(R.lightAt or 0) then return end
 R.lightAt=now+.5
 local sound=false
 for _,c in ipairs(R.crew) do if not c.out then sound=true end end
 pcall(function()
  local ps=v:GetVehiclePS()
  if ps:GetSirenLightsState()==true and ps:GetSirenSoundsState()==sound then return end
  v:GetVehicleComponent():ToggleLightsAndSirens(true,sound)
 end)
end
-- посадка, выход после удара и передача в бой
local function crewTick(state,now)
 if not R.id or #R.crew==0 then return end
 local v=Game.FindEntityByID(R.id)
 if not v then return end
 signals(v,now)
 for _,c in ipairs(R.crew) do
  pcall(function()
   local npc=Game.FindEntityByID(c.id)
   if not npc then return end
   -- у Arasaka нет calm(): без проверки ошибка обрывала посадку экипажа
   if R.useMilitech and R.militech and R.militech.calm then R.militech.calm(npc) end
   -- до удара экипаж не замечает бандитов, чтобы не выскочить на ходу
   if not c.out then pcall(function() npc:GetSensesComponent():Toggle(false) end) end
   if not c.mounted then c.mounted=true;mount(c,npc,v)
   elseif R.exitAt and now>=R.exitAt and not c.out then c.out=now;pcall(function() npc:GetSensesComponent():Toggle(true) end);unmount(c,npc,v)
   elseif not c.out and now>=(c.seatAt or now+1.5) and not Game.GetMountingFacility():IsMountedToAnything(npc:GetEntityID()) then
    c.seatAt=now+1.5;mount(c,npc,v) -- вывалился до удара: сажаем снова
   elseif not c.out and not c.seatAt then c.seatAt=now+1.5
   elseif c.out and now-c.out>2.5 and not c.joined and state=='ground' then
    c.joined=true;R.hooks.join(npc)
    say('officer joined the fight')
   end
   if c.out and now-c.out>1.2 and not npc:IsDead() and not npc:IsDefeated() then rifle(c,npc,now) end
   if c.out and now-c.out>2.5 then stay(c,npc,v,state,now) end
  end)
 end
end
function R.busy() return R.job~=nil end
-- id копа тарана, если он уже вышел из машины (для позы)
function R.standing(i)
 local c=R.crew[i]
 if c and c.out and os.clock()-c.out>4 then return c.id end
end
function R.posing(i,on) if R.crew[i] then R.crew[i].posing=on or nil end end
function R.start(car,hooks)
 R.clean();R.frozen=nil
 R.hooks=hooks
 R.job={car=car,hooks=hooks,began=os.clock(),next=0}
 say('looking for an open spot ahead')
end
local function fallback(why)
 local j=R.job;R.job=nil
 say(why..' - normal stop')
 R.clean()
 pcall(j.hooks.fallback,j.car)
end
-- после удара машина бандита встаёт сразу: штатные тормоза, выключенный
-- двигатель и каждый кадр гасится остаток скорости
local function freeze(car)
 pcall(function() car:ForceBrakesUntilStoppedOrFor(6) end)
 pcall(function() car:TurnEngineOn(false) end)
 local v=car:GetLinearVelocity()
 if math.sqrt(v.x*v.x+v.y*v.y)>.4 then push(car,-v.x*.85,-v.y*.85) end
end
local function finish(why,v)
 local j=R.job;R.job=nil
 say(why)
 R.exitAt=os.clock()+1.2 -- после удара копы выходят
 if why:find('impact',1,true) then -- отбрасываем только после настоящего удара
 pcall(function()
  local s=j.car:GetLinearVelocity()
  push(j.car,-s.x,-s.y,.6) -- мгновенно гасим ход, чуть подбрасывая
 end)
 if v then pcall(function() local s=v:GetLinearVelocity();push(v,-s.x*.7,-s.y*.7) end) end
 end
 pcall(j.hooks.stop,j.car)
 R.frozen={car=j.car,stop=os.clock()+6}
end
-- бандит резко сбрасывает скорость перед ударом (не останавливаясь): тогда
-- машина копов не может промахнуться
local SLOW,RAM=5,19
local function brakeBandit(car)
 local v=car:GetLinearVelocity()
 local speed=math.sqrt(v.x*v.x+v.y*v.y)
 if speed<=SLOW+.5 then return end
 local cut=math.min(speed-SLOW,1.2)/speed
 push(car,-v.x*cut,-v.y*cut)
end
local function step(j,now)
 if not R.id then
  local bv=j.car:GetLinearVelocity()
  if math.sqrt(bv.x^2+bv.y^2)<1.5 then j.slow=j.slow or now else j.slow=nil end
  if j.slow and now-j.slow>8 then fallback('bandit stopped, no spot');return end
  local waited=now-j.began
  if waited>45 then fallback('no open spot in 45 s');return end
  if now<(j.search or 0) then return end
  j.search=now+.4
  local s,yaw,plan=findSpot(j.car,waited<10 and 0 or waited<20 and 1 or 2)
  if s then R.id=assert(spawn(s,yaw),'spawn rejected');j.spawned=now;j.plan=plan;if R.onSync then pcall(R.onSync) end;say('waiting in ambush, angle '..plan.deg) end
  return
 end
 local v=Game.FindEntityByID(R.id)
 if not v then
  if now-j.spawned>3 then fallback('car did not appear') end
  return
 end
 if not j.hitAt then
  j.hitAt=now;R.key=tostring(v:GetEntityID().hash)
  pcall(function() v:GetVehicleComponent():ToggleLightsAndSirens(true,true) end)
  local ok,err=pcall(spawnCrew,v)
  if not ok then say('crew failed: '..tostring(err)) end
 end
 if now-j.hitAt<.5 then return end -- копы садятся
 local p,t=v:GetWorldPosition(),j.car:GetWorldPosition()
 local tv,vv=j.car:GetLinearVelocity(),v:GetLinearVelocity()
 local d=flat(p,t)
 -- ждём в засаде, пока бандит не подъедет и между машинами не станет чисто
 if not j.launched then
  local near=flat(t,j.plan.aim)<=j.plan.run*.8+10 or d<=55
  if near and d<=90 and not blocked({x=p.x,y=p.y,z=p.z+.9},{x=t.x,y=t.y,z=t.z+.9}) then
   j.launched=now;pcall(j.hooks.found)
  elseif now-j.hitAt>12 then
   -- бандит свернул: убираем засаду и ищем заново
   say('bandit turned away, looking again')
   R.clean();j.hitAt=nil;j.spawned=nil;j.plan=nil
  end
  return
 end
 if d<5.2 then finish(string.format('impact, %.1f m',d),v);return end
 if now-j.launched>15 then finish(d<9 and 'impact (close)' or 'missed',v);return end
 -- последние 35 м: бандит "подставляется"
 if d<35 then
  if not j.braking then j.braking=true;pcall(j.hooks.slow,j.car) end
  brakeBandit(j.car)
 end
 -- упреждение по времени до встречи: вблизи целимся прямо в машину
 local lead=math.min(d/(RAM+math.sqrt(tv.x^2+tv.y^2)),.6)
 local dx,dy=t.x+tv.x*lead-p.x,t.y+tv.y*lead-p.y
 local l=math.max(math.sqrt(dx*dx+dy*dy),.01)
 local ix,iy=dx/l*RAM-vv.x,dy/l*RAM-vv.y
 local il=math.sqrt(ix*ix+iy*iy)
 if il>4.5 then ix,iy=ix/il*4.5,iy/il*4.5 end
 push(v,ix,iy)
end
function R.tick(state)
 local now=os.clock()
 crewTick(state,now)
 local f=R.frozen
 if f and (now>=f.stop or not pcall(freeze,f.car)) then R.frozen=nil end
 local j=R.job
 if not j then return end
 if now<j.next then return end
 j.next=now+.1
 local ok,err=pcall(step,j,now)
 if not ok and R.job then fallback('ERR '..tostring(err)) end
end
function R.clean()
 for _,c in ipairs(R.crew) do pcall(function() Game.GetDynamicEntitySystem():DeleteEntity(c.id) end) end
 R.crew={};R.exitAt=nil
 if not R.id then return end
 local id=R.id;R.id=nil;R.key=nil
 pcall(function()
  local v=Game.FindEntityByID(id)
  local mine=Game.GetMountedVehicle(Game.GetPlayer())
  -- V сел в эту машину: она остаётся ему
  if v and mine and tostring(v:GetEntityID().hash)==tostring(mine:GetEntityID().hash) then return end
  Game.GetDynamicEntitySystem():DeleteEntity(id)
 end)
end
function R.reset() R.job=nil;R.frozen=nil;R.clean() end
return R
