-- PoliceChase 0.19.62 | Armed exit + real itemID | City test | CET 1.39.2
local M={state='idle',last='-',warned={}}
M.director=require('director') -- частота событий, игровое время, смена сессии
local original={'Vehicle.v_standard3_chevalier_emperor_police_siren','Vehicle.v_standard2_archer_quartz_player'}
local standard={'Vehicle.v_standard3_chevalier_emperor_police_siren','Vehicle.v_standard2_archer_quartz'}
local records=original
local trafficID
local entries,visible,run={},false,0
local age,tick,missing,stable=0,0,0,0
local randomEnabled=false
-- Automatic-event placement flag. Declared up here so M.cleanup resets THIS
-- local (declared further down, cleanup only set a global and every later
-- manual spawn kept the random-event spacing).
local randomEvent=false
-- ===== Настройки (IconicHeist-settings.txt): частота - см. director.lua =====
local function saveSettings()
 local f=io.open('IconicHeist-settings.txt','w')
 if not f then return end
 local d=M.director
 f:write('step='..d.step..'\nasince='..math.floor(d.aSince)..(d.aNext and ('\nanext='..math.floor(d.aNext)) or '')..'\nvoice='..((M.voiceWarnings~=false) and '1' or '0')..'\nsince='..math.floor(d.since)..'\n')
 if d.next then f:write('next='..math.floor(d.next)..'\nhad='..(d.had and 1 or 0)..'\nhint='..(d.hinted and 1 or 0)..'\n') end
 f:close()
end
M.saveSettings=saveSettings
local function loadSettings()
 local f=io.open('IconicHeist-settings.txt','r')
 if not f then return end
 local newFormat=false
 for line in f:lines() do
  local n=line:match('^step=(%d)')
  if n and M.director.ranges[tonumber(n)] then M.director.step=tonumber(n);newFormat=true end
  local as,an=line:match('^asince=(%d+)'),line:match('^anext=(%d+)')
  if as then M.director.aSince=math.min(tonumber(as),86400) end
  if an then M.director.aNext=math.min(tonumber(an),90000) end
  local played=line:match('^since=(%d+)')
  if played then M.director.since=math.min(tonumber(played),86400) end
  local due=line:match('^next=(%d+)')
  if due then M.director.next=math.min(tonumber(due),90000) end
  local flag,val=line:match('^(%a+)=(%d)')
  if flag=='had' then M.director.had=val=='1' end
  if flag=='hint' then M.director.hinted=val=='1' end
  local v=line:match('^voice=(%d)')
  if v then M.voiceWarnings=(v=='1') end
 end
 f:close()
 -- срок из старой версии не годится для нового расписания
 if not newFormat then M.director.next=nil;M.director.since=0 end
end
local leadKey,anchor,heading,leadOrigin,started
IH_logOpen=false
function IH_toFile(s)
 pcall(function()
  local f=io.open('IconicHeist-log.txt',IH_logOpen and 'a' or 'w')
  if f then IH_logOpen=true;f:write(os.date('%H:%M:%S')..' '..s..'\n');f:close() end
 end)
end
local function log(s) local t='[ICONIC HEIST #'..run..'] '..s;print(t);IH_toFile(t) end
local function state(s,why)
 M.state=s; age,tick,missing,stable=0,0,0,0
 -- таймер событий: погоня пошла - отсчёт заново
 if s=='countdown' then
  if not M.arasakaEvent then M.director.advance() end
  M.director.started(M);M.director.spacing(M)
  saveSettings()
 end
 -- подсказка на самой первой погоне, после баннера
 if s=='watch' and (M.arasakaEvent or M.seenPending and not M.director.hinted) then M.hintAt=math.max(os.clock()+1,(M.bannerAt or 0)+5.5) end
 -- погоня закончилась, а V так и не подъехал: следующая раньше
 if s=='aftermath' or s=='idle' then M.settle() end
 log(s..' '..(why or ''))
end
local function dist(a,b) return math.sqrt((a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2) end
local function point(v)
 assert(v,'object is gone')
 local p=v:GetWorldPosition()
 assert(math.abs(p.x)<100000 and math.abs(p.y)<100000 and math.abs(p.z)<100000,'invalid position')
 return {x=p.x,y=p.y,z=p.z}
end
local function key(id)
 assert(id and id.hash and id.hash~=0,'invalid entity ID')
 local k=tostring(id.hash); assert(not k:match('^0[UuLl]*$'),'zero entity ID'); return k
end
local function mounted(p)
 local ok,v=pcall(function() return p:GetQuickSlotsManager():GetVehicleObject() end)
 if ok and v then return v end
 local alt,w=pcall(function() return Game.GetMountedVehicle(p) end)
 if alt then return w end
 assert(ok,'vehicle API unavailable')
 return nil
end
local function lookup(e)
 local v=Game.FindEntityByID(e.id)
 if v then
  assert(key(v:GetEntityID())==e.key,'different entity')
  assert(v:GetRecordID()==e.record,'record mismatch')
 end
 return v
end
local dynamic=false
local function create(record,t)
 if not dynamic then return exEntitySpawner.SpawnRecord(record,t) end
 local sys=assert(Game.GetDynamicEntitySystem(),'no dynamic system')
 assert(sys.CreateEntity and sys.DeleteEntity,'dynamic API missing')
 local spec=DynamicEntitySpec.new()
 spec.persistState=false;spec.persistSpawn=false;spec.alwaysSpawned=true;spec.spawnInView=true
 spec.recordID=record;spec.position=t.Position:ToVector4();spec.orientation=t.Orientation
 return sys:CreateEntity(spec)
end
local function remove(e)
 local v=lookup(e)
 if not v then
  if e.dynamic and not e.requested then
   -- false = такого объекта уже нет (например, после загрузки)
   pcall(function() Game.GetDynamicEntitySystem():DeleteEntity(e.id) end);e.requested=true
  end
  if e.requested then e.absent=e.absent+1; e.done=e.absent>=3
  else e.unseen=(e.unseen or 0)+1; e.done=e.unseen>=8 end
  return
 end
 e.absent=0;e.unseen=0
 if e.wait>0 then return end
 local p=assert(Game.GetPlayer(),'cleanup waiting for player')
 local vehicle=mounted(p)
 -- V сел в эту машину: теперь она его, мод её не трогает
 if vehicle and key(vehicle:GetEntityID())==e.key then e.done=true;log('car released to V '..e.key);return end
 e.wait=3
 if e.dynamic then assert(Game.GetDynamicEntitySystem():DeleteEntity(e.id)~=false,'delete rejected') else assert(exEntitySpawner.Despawn(v)~=false,'despawn rejected') end
 e.requested=true; log('despawn requested '..e.key)
end
local function sweep(dt)
 local done=true
 for i=#entries,1,-1 do
  local e=entries[i]
  if not e.done then
   e.wait=math.max(0,e.wait-dt)
   local ok,err=pcall(remove,e)
   if not ok then
    e.absent=0
    if e.error~=err then log(tostring(err)); e.error=err end
   end
   if not e.done then done=false end
  end
 end
 if done then entries={}; trafficID=nil; leadKey=nil; state('idle','no pending IDs')
 elseif age>=15 and M.state=='cleanup' then state('blocked','unresolved IDs; monitoring continues')
 elseif age>=60 and M.state=='blocked' then
  for _,e in pairs(entries) do if e.dynamic then pcall(function() Game.GetDynamicEntitySystem():DeleteEntity(e.id) end) end end
  entries={}; trafficID=nil; leadKey=nil; state('idle','gave up on unresolved IDs')
 end
end
local signalActive,untilAge,signalText=false,nil,'Signals: idle'
local function signal(on)
 if not on and not (entries[1] and lookup(entries[1])) then
  signalActive=false;untilAge=nil;signalText='Signals: OFF (vehicle gone)';log(signalText);return true
 end
 local ok,err=pcall(function()
  local car=assert(lookup(entries[1]),'NCPD missing')
  local comp=assert(car:GetVehicleComponent(),'component missing')
  assert(comp:ToggleLightsAndSirens(on,on)~=false,'signal rejected')
 end)
 signalText=ok and ('Signals: '..(on and 'ON' or 'OFF')..' requested') or ('Signal error: '..tostring(err))
 log(signalText)
 if ok then signalActive=on end
 if on then M.sirenFixes=0 else untilAge=nil end
 return ok
end
-- Водитель - настоящий полицейский, и его поведение само гасит мигалки и
-- сирену (V ведь не в розыске). Пока они должны работать - включаем обратно.
function M.sirenKeep()
 if not signalActive then return end
 local now=os.clock()
 if now<(M.sirenNext or 0) then return end
 M.sirenNext=now+.5
 local car=entries[1] and lookup(entries[1])
 if not car then return end
 local known,on=pcall(function()
  local ps=car:GetVehiclePS()
  return ps:GetSirenLightsState()==true and ps:GetSirenSoundsState()==true
 end)
 if known and on then return end
 -- состояние прочитать не вышло: просто повторяем включение раз в 2 с
 if not known then
  if now<(M.sirenForce or 0) then return end
  M.sirenForce=now+2
 end
 local ok=pcall(function() car:GetVehicleComponent():ToggleLightsAndSirens(true,true) end)
 M.sirenFixes=(M.sirenFixes or 0)+1
 if known and M.sirenFixes<=3 then log('siren was switched off - on again '..tostring(ok)) end
end
function M.preview()
 if M.state~='inspect' or stable<8 or not dynamic or signalActive or age>38 then return false end
 if signal(true) then untilAge=age+6;return true end
 return false
end
local combat
local trace
local audioBridgeLogged=false
-- Voice playback fix: vanilla Play on a vehicle the player has never mounted is
-- silent or frozen at the old position (engine limitation), which ate the NCPD
-- lines. Default is a 2D voice line on the dialogue mixer: always audible, no
-- occlusion, no distance loss. Optional 3D mode attaches an AudioXL emitter to
-- the moving NCPD car (the documented route for vehicle-mounted sound).
local audioMode3d=false
local voiceEmitter='policechase_ncpd_voice'
local function audioBridge()
 local systems=Game.GetScriptableSystemsContainer()
 local b=systems:Get('AudioXL.AudioXLLua') or systems:Get('PoliceChaseAudio.PoliceChaseAudioBridge')
 return assert(b,'AudioXL bridge unavailable - install AudioXL (redscript) + PoliceChaseAudio.reds')
end
local function stopVoices(fade)
 local axl=audioBridge()
 for _,n in ipairs({'policechase_ncpd_1','policechase_ncpd_2','policechase_ncpd_3','policechase_ncpd_1_3d','policechase_ncpd_2_3d','policechase_ncpd_3_3d'}) do
  pcall(function()axl:Stop(n,fade)end)
 end
 pcall(function()axl:StopOn(voiceEmitter,'',fade)end)
end
local function cue(volume)
 local axl=audioBridge()
 if not audioBridgeLogged then audioBridgeLogged=true;trace('AUDIO bridge OK') end
 if volume<=0 then
  stopVoices(.4)
  return true
 end
 local pos=math.min(2,math.floor(volume/200))
 local gain=math.max(0.08,math.min(1,(volume%200)/100))
 local base=({'policechase_ncpd_1','policechase_ncpd_3','policechase_ncpd_2'})[pos+1]
 local name=base
 local result
 if audioMode3d then
  name=base..'_3d'
  local car=assert(lookup(entries[1]),'NCPD vehicle unavailable for voice')
  assert(axl:AttachEmitter(voiceEmitter,car)~=false,'voice emitter attach failed')
  result=axl:PlayOn(voiceEmitter,name,gain*M.VOICE_LEVEL)
 else
  pcall(function()axl:SetGain(name,gain*M.VOICE_LEVEL)end)
  result=axl:Play(name)
  pcall(function()axl:SetGain(name,gain*M.VOICE_LEVEL)end)
  M.voice={name=name,stop=os.clock()+5,next=0}
 end
 trace(string.format('AUDIO Play %s gain=%.2f result=%s',name,gain,tostring(result)))
 return true
end
-- громкость голоса по расстоянию до машины полиции: до 10 м полная, к 70 м почти тихо
M.VOICE_CYCLE=120
M.VOICE_LEVEL=.9 -- громкоговоритель на 10% тише
function M.voiceGain(r)
 local k=math.max(0,math.min(1,(70-r)/60))
 return math.max(.08,k*k)
end
function M.voiceTickGain()
 local v=M.voice
 if not v or os.clock()<v.next then return end
 v.next=os.clock()+.2
 local car=entries[1] and lookup(entries[1])
 if os.clock()>v.stop or not car then M.voice=nil;return end
 audioBridge():SetGain(v.name,M.VOICE_LEVEL*M.voiceGain(dist(point(Game.GetPlayer()),point(car))))
end
function M.cleanup(reason)
 local s=M.state
 if M.seenPending and (s=='arming' or s=='spawning' or s=='drivers' or s=='parked' or s=='countdown') then
  M.seenPending=false
  local d=M.director
  if M.arasakaEvent then d.aNext=math.min(d.aNext or 1e9,d.aSince+45)
  else d.next=math.min(d.next or 1e9,d.since+45) end
  log('spawn failed ('..tostring(reason)..') - retry in 45 s')
 end
 M.laneFollow=nil;M.road=nil;M.angry=nil;M.banditAngry=false;M.banditAt=nil;M.angerPending=nil;M.hp=nil;M.lootJob=nil;M.lootName=nil;M.turned=nil
 M.armTry,M.angryWatch,M.alertUntil,M.hintAt=nil,nil,nil,nil;M.rifle=nil;M.smoking=nil
 if M.militech then M.militech.reset() end
 if M.arasaka then M.arasaka.reset() end
 pcall(M.holdCrew,nil,false)
 pcall(function()
  local sys=Game.GetScriptableSystemsContainer():Get(CName.new('PoliceChaseSettings'))
  if sys and sys.ClearEventRegistry then sys:ClearEventRegistry() end
 end)
 if M.marker then M.marker.off() end
 pcall(cue,0)
 M.randomPending=false
 randomEvent=false
 if combat and combat.called then
  local ok,e=pcall(function()assert(lookup(entries[2])):EnableNPCCombat(false)end);if not ok then log(tostring(e)) end
 end
 combat=nil
 if signalActive then signal(false) end
 if M.state=='cleanup' or M.state=='blocked' then return end
 M.last=tostring(reason or 'manual'); state('cleanup',M.last); sweep(0)
end
local function check(v)
 local pos,f=point(v),v:GetWorldForward()
 assert(math.abs(f.z)<.06 and f.x*f.x+f.y*f.y>.99,'Choose a flat road')
 return pos,{x=f.x,y=f.y}
end
local auto=false
local direct=false

local results={}
local function start(pair)
 signalText='Signals: idle';signalActive=false;untilAge=nil
 results={}
 direct=pair==true; M.last="-"
 run=run+1
 local v=assert(Game.GetPlayer()); leadKey=key(v:GetEntityID())
 -- случайное событие: старт по машине трафика (M.findRoad), V где угодно
 if M.road then anchor,heading=M.road.pos,M.road.f else anchor,heading=check(v) end
 if direct then assert(M.road or not mounted(v),"Exit vehicle first") elseif not mounted(Game.GetPlayer()) then trafficID=v:GetEntityID() end
 assert(exEntitySpawner and exEntitySpawner.SpawnRecord and exEntitySpawner.Despawn,'missing spawner')
 for _,r in ipairs(records) do assert(TweakDB:GetRecord(r),'missing '..r) end
 log('instant / empty selected');state('arming','hold still')
end
local function spawn(v,pos,f)
 if trafficID then
  local playerPos=point(Game.GetPlayer())
  for _,d in ipairs({11,24}) do
   assert(dist({x=pos.x-d*f.x,y=pos.y-d*f.y,z=pos.z},playerPos)>6,'Stand away from spawn points')
  end
 end
 state('spawning')
 for i,r in ipairs(records) do
  local t=v:GetWorldTransform()
  if M.road then t:SetOrientationEuler(EulerAngles.new(0,0,M.road.yaw)) end
  -- Stage spawn tuning only: same dynamic path, same Z, and same 13 m car gap;
  -- move the pair 6 m farther from the player than the alpha's 9/22 m offsets.
  local d=M.road and (i==1 and 26 or 12) or randomEvent and (i==1 and -15 or -28) or direct and (i==1 and -9 or -22) or (i==1 and 24 or 11)
  local expected={x=pos.x-d*f.x,y=pos.y-d*f.y,z=pos.z}
  if M.road then log('road spawn: car '..i..' '..d..'m behind the traffic car')
  elseif randomEvent then log('spawn spacing test: police 15m / suspect 28m ahead') end
  if trafficID then assert(dist(expected,point(Game.GetPlayer()))>6,'Stand away from spawn points') end
  t:SetPosition(Vector4.new(expected.x,expected.y,expected.z,1))
  local record=TweakDBID.new(r)
  local id=create(record,t); local k=key(id)
  assert(k~=leadKey and (i==1 or entries[1].key~=k),'duplicate or protected ID')
  entries[i]={dynamic=dynamic,id=id,key=k,record=record,expected=expected,absent=0,wait=0}
  log(r..' requested '..k)
 end
 M.syncRegistry(true)
end
local function guard(fn,...)
 local ok,err=pcall(fn,...); if not ok then M.cleanup(tostring(err)) end
end
local function recOK(id)
 local ok,r=pcall(function()return TweakDB:GetRecord(id)end)
 return ok and r~=nil
end
local function validFrom(list)
 local out={}
 if list then for _,id in ipairs(list) do if recOK(id) then out[#out+1]=id end end end
 return out
end
local function pickFrom(list)
 local v=validFrom(list)
 if #v==0 then return nil end
 return v[math.random(#v)]
end
-- Gang roster: members plus the cars each gang actually drives. Names are
-- checked against TweakDB at runtime and unknown ones fall away. Barghest (PL)
-- is deliberately absent. Runtime discovery adds anything the lists miss.
local gangs={
 {name='Maelstrom',token='maelstrom',
  cars={'Vehicle.cs_savable_thorton_galena_maelstrom','Vehicle.cs_savable_chevalier_thrax_maelstrom'},
  chars={'Character.maelstrom_grunt1_melee1_knife_ma','Character.maelstrom_grunt1_melee1_knife_wa','Character.maelstrom_grunt1_ranged1_lexington_ma','Character.maelstrom_grunt1_ranged1_lexington_wa','Character.cpz_maelstrom_grunt1_ranged1_lexington_ma','Character.cpz_maelstrom_grunt1_ranged1_lexington_wa','Character.cpz_maelstrom_grunt1_ranged1_copperhead_ma','Character.cpz_maelstrom_grunt1_melee1_knife_ma'}},
 {name='Valentinos',token='valentino',
  cars={'Vehicle.cs_savable_chevalier_thrax_valentino','Vehicle.cs_savable_thorton_colby_valentinos','Vehicle.cs_savable_thorton_mackinaw_valentinos','Vehicle.cs_savable_villefort_alvarado_valentinos'},
  chars={'Character.gle_valentinos_grunt1_ranged1_nue_ma','Character.gle_valentinos_grunt1_ranged1_nova_ma','Character.valentinos_grunt1_ranged1_nue_ma','Character.valentinos_grunt1_ranged1_nue_wa','Character.valentinos_grunt1_melee1_knife_ma','Character.valentinos_grunt2_ranged1_nue_ma'}},
 {name='Tyger Claws',token='tyger',
  cars={'Vehicle.cs_savable_archer_quartz_tyger','Vehicle.cs_savable_mizutani_shion_tyger','Vehicle.cs_savable_villefort_columbus_tyger'},
  chars={'Character.tyger_claws_gangster1_ranged1_copperhead_ma','Character.tyger_claws_gangster1_ranged1_copperhead_wa','Character.tyger_claws_gangster1_ranged2_saratoga_ma','Character.tyger_claws_gangster1_melee1_katana_ma','Character.tyger_claws_grunt1_ranged1_lexington_ma'}},
 {name='6th Street',token='sixth',
  cars={'Vehicle.cs_savable_archer_hella_sixth_street','Vehicle.cs_savable_thorton_mackinaw_sixth_street','Vehicle.cs_savable_villefort_columbus_sixth_street'},
  chars={'Character.mq008_6th_street_male','Character.sixth_street_grunt1_ranged1_lexington_ma','Character.sixth_street_grunt1_ranged1_lexington_wa','Character.sixth_street_grunt2_ranged1_lexington_ma'}},
 {name='Animals',token='animal',
  cars={'Vehicle.cs_savable_thorton_mackinaw','Vehicle.cs_savable_thorton_galena'},
  chars={'Character.animals_bouncer1_melee1_fists_mb','Character.animals_grunt1_melee1_fists_mb','Character.animals_grunt1_melee2_fists_mb','Character.animals_grunt2_melee1_fists_mb'}},
 {name='Voodoo Boys',token='voodoo',
  cars={'Vehicle.cs_savable_mahir_voodoo_boys','Vehicle.cs_savable_thorton_galena_voodoo_boys'},
  chars={'Character.voodooboys_grunt1_ranged2_saratoga_ma','Character.voodooboys_grunt1_ranged2_saratoga_wa','Character.voodooboys_grunt1_ranged1_nue_ma','Character.voodooboys_grunt2_ranged2_saratoga_ma'}},
 {name='Mox',token='mox',
  cars={'Vehicle.cs_savable_villefort_columbus','Vehicle.cs_savable_thorton_galena'},
  chars={'Character.kab_the_mox_1_ranged1_lexington_wa','Character.kab_the_mox_1_ranged1_lexington_ma','Character.kab_the_mox_2_ranged1_lexington_wa','Character.mox_grunt1_ranged1_lexington_wa'}},
 {name='Scavengers',token='scav',
  cars={'Vehicle.v_standard25_villefort_columbus_scavengers','Vehicle.cs_savable_villefort_columbus'},
  chars={'Character.scav_grunt1_ranged1_lexington_ma','Character.scav_grunt1_melee1_knife_ma','Character.scavengers_grunt1_ranged1_lexington_ma','Character.scav_grunt2_ranged1_nue_ma'}},
 {name='Wraiths',token='wraith',
  cars={'Vehicle.v_sport2_mizutani_shion_nomad_wraith','Vehicle.v_standard25_thorton_colby_nomad_wraith'},
  chars={'Character.wraiths_grunt1_ranged1_lexington_ma','Character.wraiths_grunt1_melee1_knife_ma','Character.wraiths_grunt2_ranged1_lexington_ma'}},
}
-- служебные машины NCPD для Найт-Сити («Гончий» / Hellhound и crowd-записи cs_savable_* полностью исключены)
local policeCars={'Vehicle.v_standard3_chevalier_emperor_police_siren','Vehicle.v_standard3_chevalier_emperor_police','Vehicle.v_standard2_archer_hella_police','Vehicle.v_standard2_villefort_cortes_police','Vehicle.v_standard25_thorton_merrimac_police'}
local gangCarsGeneric={'Vehicle.cs_savable_thorton_galena','Vehicle.cs_savable_villefort_columbus','Vehicle.cs_savable_thorton_mackinaw','Vehicle.v_standard2_archer_quartz_player'}
local discovered=false
local function refreshGangs()
 if discovered then return end
 discovered=true
 for _,g in ipairs(gangs) do
  for _,fn in ipairs({function()return TweakDB.GetRecords('gamedataCharacter_Record')end,function()return TweakDB:GetRecords('gamedataCharacter_Record')end}) do
   local ok,res=pcall(fn)
   if ok and type(res)=='table' then
    for _,rec in pairs(res) do
     local okn,name=pcall(function()
      if type(rec)=='string' then return rec end
      if rec.GetID then return tostring(rec:GetID()) end
      return tostring(rec)
     end)
     local l=type(name)=='string' and name:lower() or ''
     -- 0.19.36: no female models in the bandit pool (user request). Markers
     -- follow the game's own record naming (female / _fe_ / _f_ tokens).
     local fem=l:find('female',1,true) or l:find('woman',1,true) or l:find('_fem',1,true)
      or l:find('_fe[_%.%d]') or l:find('_fe$') or l:find('_f[_%.%d]') or l:find('_f$')
     if okn and type(name)=='string' and name:match('^Character%.') and l:find(g.token,1,true) and not name:find('_inline',1,true) and not l:find('barghest',1,true) and not fem and recOK(name) then
      local known=false
      for _,c in ipairs(g.chars) do if c==name then known=true;break end end
      if not known then g.chars[#g.chars+1]=name end
     end
    end
    trace('G gang pool '..g.token..' '..#g.chars..(#g.chars>0 and (' e.g. '..g.chars[1]) or ''))
    break
   end
  end
 end
end
local function pickGang()
 refreshGangs()
 local options={}
 for _,g in ipairs(gangs) do
  g.validChars=validFrom(g.chars)
  -- погоня Arasaka: только банды с собственным киберпсихом (0.20.5)
  local psychoOK=(not M.arasakaEvent) or M.psycho.has(g)
  if #g.validChars>0 and (g.token=='wraith')==(M.badlands==true) and psychoOK then options[#options+1]=g end
 end
 if #options==0 then return nil end
 return options[math.random(#options)]
end
-- погоня Arasaka возможна, если есть хотя бы одна банда с киберпсихом (0.20.5)
function M.arasakaGangOK()
 refreshGangs()
 for _,g in ipairs(gangs) do
  if g.token~='wraith' and #validFrom(g.chars)>0 and M.psycho.has(g) then return true end
 end
 return false
end
-- четырёхместная машина: сначала своя у банды, иначе обычный седан
function M.fourSeatCar(g)
 local own={}
 for _,c in ipairs(g.cars) do
  local l=c:lower()
  if l:find('thrax',1,true) or l:find('_hella',1,true) or l:find('alvarado',1,true) then own[#own+1]=c end
 end
 return pickFrom(own) or pickFrom({'Vehicle.cs_savable_chevalier_thrax','Vehicle.cs_savable_archer_hella',
  'Vehicle.cs_savable_villefort_cortes','Vehicle.v_standard2_villefort_cortes_poor','Vehicle.v_standard2_archer_hella_player'})
end
function M.spawnPair(withNPC,walk,stock,low,crew,battle)
 if M.state=='idle' then
  M.playerVehicleWait=nil;M.randomPending=false;M.battle=battle==true;M.crew=crew==true
  if not randomEvent then M.road=nil end
  dynamic=low==true;records=stock=='B' and {original[1],standard[2]} or stock and standard or original
  M.fileError=false;auto=withNPC==true
  -- территориальное разделение: Найт-Сити -> NCPD, Пустоши -> Militech
  M.badlands=(M.militech and M.militech.isBadlands()) or false
  if M.militech then M.militech.reset() end
  local wantArasaka=not M.badlands and not M.forceFour and (M.forceArasaka or M.director.arasakaDue())
  M.arasakaEvent=wantArasaka and M.arasaka.available() and M.arasakaGangOK() or false
  if wantArasaka and not M.arasakaEvent then M.director.aNext=M.director.aSince+1200 end
  -- вариация полиции: с шансом 40% в машине бандитов четверо
  M.fourBandits=not M.badlands and not M.arasakaEvent and M.crew and M.gang~=nil and (M.forceFour or math.random()<.4) or false
  M.forceArasaka,M.forceFour=nil,nil
  if M.ram then
   M.ram.militech=M.arasakaEvent and M.arasaka or M.militech
   M.ram.useMilitech=M.badlands or M.arasakaEvent
  end
  M.gang=pickGang();M.duoBandit=true -- два бандита: водитель и пассажир
  local pc=M.badlands and M.militech.car() or M.arasakaEvent and M.arasaka.car() or pickFrom(policeCars)
  local bc=M.gang and pickFrom(M.gang.cars) or nil
  if M.fourBandits then
   local four=M.fourSeatCar(M.gang)
   if four then bc=four else M.fourBandits=false end
  end
  records={pc or records[1],bc or (M.gang and pickFrom(gangCarsGeneric)) or records[2]}
  log('Zone: '..(M.badlands and 'Badlands (Militech)' or M.arasakaEvent and 'Night City (Arasaka)' or 'Night City (NCPD)')..' Gang: '..(M.gang and M.gang.name or 'fallback')..' duo='..tostring(M.duoBandit)..' cars='..records[1]..' / '..records[2])
  guard(start,true)
 end
end
-- Regular NCPD officers only. The vanilla MaxTac fighter look comes from
-- records bound to corpo__max_tac_* entities (per the CDPR entity docs:
-- corpo__max_tac_ma/mb/wa vs corpo__ncpd_ma/mb/wa). Such records are rejected
-- at runtime through their entityTemplatePath flat. Character.Policeman is
-- additionally excluded on user request (renders as a MaxTac fighter here).
-- 0.19.36 (user report): Character.PoliceWoman/Policeman are CROWD records -
-- unarmed and they panic and flee on gunfire like civilians. Real NCPD combat
-- records (CDPR tweak source ncpd.tweak): Police_Aggressive preset, real
-- weapons, ordinary policemen as requested.
local policePool={
 'Character.ncpd_police_ranged2_lexington_wa','Character.ncpd_police_ranged2_lexington_ma',
 'Character.ncpd_constable_ranged1_lexington_ma','Character.ncpd_inspector_ranged1_lexington_ma',
 'Character.ncpd_investigator_officer_omaha_wa','Character.ncpd_investigator_officer_omaha_ma',
 'Character.ncpd_police_melee2_baton_ma','Character.ncpd_police_melee2_baton_wa',
}
local policeExclude={['Character.Policeman']=true,['Character.PoliceWoman']=true}
local function policeRecOK(rec)
 if policeExclude[rec] then return false end
 if not recOK(rec) then return false end
 local ok,p=pcall(function() return TweakDB:GetFlat(rec..'.entityTemplatePath') end)
 if ok and p and tostring(p):lower():find('max_tac',1,true) then return false end
 return true
end
local function pickPolice(exclude,female)
 local pool={}
 for _,r in ipairs(policePool) do
  if r~=exclude and policeRecOK(r) then
   local isF=(r:lower():find('_wa',1,true)~=nil)
   if female==nil or (female==true and isF) or (female==false and not isF) then pool[#pool+1]=r end
  end
 end
 if #pool==0 then return female==false and 'Character.ncpd_police_melee2_baton_ma' or 'Character.ncpd_police_ranged2_lexington_wa' end
 return pool[math.random(#pool)]
end
local function findMeleeCop()
 if M.meleeRec~=nil then return M.meleeRec end
 local found={}
 local ok,err=pcall(function()
  for _,r in ipairs(TweakDB:GetRecords('gamedataCharacter_Record')) do
   local n=r:GetID().value
   local l=n and n:lower() or ''
   if (l:find('ncpd',1,true) or l:find('police',1,true) or l:find('prevention',1,true))
    and (l:find('melee',1,true) or l:find('baton',1,true))
    and (l:match('_ma$') or l:match('_mb$'))
    and not l:find('max_?tac') and not l:find('netwatch',1,true) and policeRecOK(n) then found[#found+1]=n end
  end
 end)
 if not ok then log('melee search failed: '..tostring(err)) end
 -- Confirmed vanilla melee police records (CDPR tweak source
 -- characters/npcs/records/gameplay/factions/ncpd.tweak): Items.Preset_Baton_Alpha
 -- on AttachmentSlots.WeaponRight, archetype GenericMelee - a real NCPD type.
 local seed={'Character.ncpd_police_melee2_baton_ma','Character.ncpd_constable_melee1_baton_ma','Character.ncpd_inspector_melee1_baton_ma'}
 local have={}
 for _,n in ipairs(found) do have[n]=true end
 for _,n in ipairs(seed) do if not have[n] and policeRecOK(n) then found[#found+1]=n end end
 table.sort(found)
 log('melee cop candidates ('..#found..'): '..table.concat(found,', '))
 local pick
 for _,n in ipairs(found) do if n:lower():find('police_melee',1,true) then pick=n;break end end
 if not pick then for _,n in ipairs(found) do if n:lower():find('baton',1,true) then pick=n;break end end end
 pick=pick or found[1]
 M.meleeRec=pick or false
 return M.meleeRec
end
-- напарник: только патрульный NCPD второго тира, мужчина (точные записи,
-- без поиска по TweakDB - поиск приводил бойцов Баргеста)
function M.partnerPick()
 local pool={}
 for _,gun in ipairs({'lexington'}) do
  local r='Character.ncpd_police_ranged2_'..gun..'_ma'
  if policeRecOK(r) then pool[#pool+1]=r end
 end
 if #pool>0 then return pool[math.random(#pool)] end
end
function M.eliteOf(token)
 local out={}
 pcall(function()
  for _,r in ipairs(TweakDB:GetRecords('gamedataCharacter_Record')) do
   local n=r:GetID().value;local l=n and n:lower() or ''
   if (l:find('^character%.'..token) or l:find('^character%.%a+_'..token))
    and (l:find('elite',1,true) or l:find('grunt3',1,true) or l:find('gangster3',1,true) or l:find('heavy',1,true))
    and (l:find('_m[ab]$') or l:find('_male')) then
    local bad=false
    for _,x in ipairs({'inline','sniper','netrunner','corpse','dead','boss','female'}) do if l:find(x,1,true) then bad=true end end
    if not bad then out[#out+1]=n end
   end
  end
 end)
 out=validFrom(out)
 print('[ICONIC HEIST] elite '..token..' ('..#out..'): '..table.concat(out,', '))
 return out
end
local function addDrivers()
 local g=M.gang
 local function choose()
  if not g then return nil end
  local guns={}
  for _,c in ipairs(g.validChars) do
   local lc=c:lower()
   if lc:find('ranged',1,true) or lc:find('gunner',1,true) then guns[#guns+1]=c end
  end
  local function male(c)
   local l=c:lower()
   return l:find('_m[ab]$') or l:find('_m[ab]_') or l:find('_male')
  end
  local mg,ma={},{}
  for _,c in ipairs(guns) do if male(c) then mg[#mg+1]=c end end
  for _,c in ipairs(g.validChars) do if male(c) then ma[#ma+1]=c end end
  if #mg>0 then return pickFrom(mg) end
  if #ma>0 then return pickFrom(ma) end
  return nil -- no male record: use the fallback below
 end
 -- погоня на четверых: только бойцы старшего уровня этой банды
 if M.fourBandits and g then
  local elite=M.eliteOf(g.token)
  if #elite>0 then
   local plain=choose
   choose=function() return pickFrom(elite) or plain() end
  end
 end
 local bandit1=choose() or (M.badlands and 'Character.wraiths_grunt1_ranged1_lexington_ma' or M.battle and 'Character.cpz_maelstrom_grunt1_ranged1_lexington_ma' or 'Character.maelstrom_grunt1_melee1_knife_ma')
 local bandit2=choose() or bandit1
 local psycho=M.arasakaEvent and M.psycho.pick(g) or nil
 if psycho then
  bandit2=psycho
  log('cyberpsycho passenger: '..psycho..(M.psycho.real and '' or ' (no psycho record for this gang - strongest member)'))
 end
 -- территориальный выбор правоохранителей:
 -- в Найт-Сити участвуют исключительно офицеры NCPD, в Пустошах - исключительно бойцы Militech
 local pRec1,pRec2
 if M.badlands then
  pRec1=M.militech.pick('wa') or M.militech.pick('ma')
  pRec2=M.militech.pick('ma') or M.militech.pick('wa') or pRec1
  M.heavyRec=pRec2;M.meleeRec=nil
 elseif M.arasakaEvent then
  pRec1=M.arasaka.pick('wa')
  pRec2=M.arasaka.pick('ma') or pRec1
  M.heavyRec=pRec2;M.meleeRec=nil
 else
  pRec1=pickPolice(nil,true) -- driver stays a woman
  M.heavyRec=M.partnerPick()
  pRec2=M.heavyRec or findMeleeCop() or pickPolice(pRec1,false) -- partner is never a woman
  if M.heavyRec then M.meleeRec=nil end
 end
 M.extras.melee=pRec2==M.meleeRec and pRec2 or nil
 log('officers: '..pRec1..' / '..tostring(M.crew and pRec2 or '-'))
 for _,r in ipairs(policePool) do
  local ok,p=pcall(function() return TweakDB:GetFlat(r..'.entityTemplatePath') end)
  log('police pool '..r..': '..(policeRecOK(r) and 'OK' or 'REJECTED')..' ent='..tostring(ok and p or '?'))
 end
 local squad={
  {rec=pRec1,car=1,seat=1,label='NCPD'},
  {rec=bandit1,car=2,seat=1,label=g and g.name or 'Suspect'},
 }
 if M.crew then squad[#squad+1]={rec=pRec2,car=1,seat=2,label='Partner'} end
 if bandit2 then squad[#squad+1]={rec=bandit2,car=2,seat=2,label='Suspect2'} end
 if M.fourBandits then
  squad[#squad+1]={rec=choose() or bandit1,car=2,seat=3,label='Suspect3'}
  squad[#squad+1]={rec=choose() or bandit1,car=2,seat=4,label='Suspect4'}
 end
 for _,spec in ipairs(squad) do assert(TweakDB:GetRecord(spec.rec),'missing '..spec.rec) end
 local p=assert(Game.GetPlayer()); assert(M.road or not mounted(p),'exit vehicle')
 local plans={}
 for i,spec in ipairs(squad) do
  local car=assert(lookup(entries[spec.car]),'car lost');local pos=point(car);local f=car:GetWorldForward()
  local len=math.sqrt(f.x*f.x+f.y*f.y)
  log(string.format('car %d forward.z=%.3f horizontal=%.3f',spec.car,f.z,len))
  if not (len>.97 and math.abs(f.z)<.20 and dist(pos,entries[spec.car].expected)<3) then
   M.last='Check car '..spec.car..' position / tilt. Retry or cleanup';log(M.last);return
  end
  local t=car:GetWorldTransform()
  local side=(spec.seat==2 or spec.seat==4) and -2 or 2
  local back=spec.seat>=3 and 2 or 0
  t:SetPosition(Vector4.new(pos.x-(side*f.y+back*f.x)/len,pos.y+(side*f.x-back*f.y)/len,pos.z+.15,1))
  plans[i]=t
 end
 state('drivers','waiting for NPCs')
 for i,spec in ipairs(squad) do
  local t=plans[i]
  local record=TweakDBID.new(spec.rec); local id=create(record,t); local k=key(id)
  assert(k~=leadKey,'player ID'); for _,e in ipairs(entries) do assert(k~=e.key,'duplicate ID') end
 entries[i+2]={dynamic=dynamic,id=id,key=k,record=record,wait=0,absent=0}
 if psycho and spec.label=='Suspect2' then entries[i+2].psycho=psycho end
 log(spec.rec..' ('..spec.label..') requested '..k)
 end
 M.syncRegistry(true)
end
function M.addDrivers() if M.state=='parked' then guard(addDrivers) end end
local function readID(id)
 if not id or id.hash==nil then return 'missing' end
 local s=tostring(id.hash)
 if id.hash==0 or s:match('^0[ULul]*$') then return 'zero' end
 return s
end
-- команды посадки запоминаются, чтобы отменить их перед высадкой
M.mounts={}
function M.keepMount(npc,cmd)
 table.insert(M.mounts,{key=tostring(npc:GetEntityID().hash),cmd=cmd})
 return cmd
end
function M.dropMounts(npc)
 local k=tostring(npc:GetEntityID().hash)
 for _,m in ipairs(M.mounts) do
  if m.key==k then pcall(function() npc:GetAIControllerComponent():StopExecutingCommand(m.cmd,true) end) end
 end
end
local function seat(npc,car,right)
 local cmd=assert(NewObject('AIMountCommand')); local data=MountEventData.new()
 data.mountParentEntityId=car:GetEntityID(); data.isInstant=true
 data.setEntityVisibleWhenMountFinish=true; data.ignoreHLS=false
 local opts=assert(NewObject('handle:gameMountEventOptions'))
 opts.entityID=car:GetEntityID(); opts.alive=true; opts.occupiedByNeutral=true
 data.mountEventOptions=opts; data.slotName=type(right)=='string' and right or right and 'seat_front_right' or 'seat_front_left'; cmd.mountData=data
 assert(npc:GetAIControllerComponent():SendCommand(assert(M.keepMount(npc,cmd:Copy())))~=false,'mount rejected')
end
local function slotName(car,npc)
 local slot=assert(car:GetSlotIdForMountedObject(npc),'empty slot')
 return type(slot)=='string' and slot or tostring(slot.value)
end
local function note(s)
 log(s)
 local ok=pcall(function()
  local f=assert(io.open('IconicHeist-seats.txt','a'));local w=f:write('#'..run..' '..s..'\n');local c=f:close();assert(w and c)
 end)
 if not ok then M.fileError=true end
end
local function sample(label,car,n)
 local fac=Game.GetMountingFacility()
 local id=NewObject('gamemountingMountingSlotId');id.id='seat_front_left'
 local parent=key(car:GetEntityID())
 note(label..' car='..parent..' playerDriver='..tostring(car:IsPlayerDriver()))
 local function probe(name,fn)
  local ok,val=pcall(fn);note(label..' '..name..' '..tostring(val));return ok and val or nil
 end
 local function describe(info)
  return 'child='..readID(info.childId)..' parent='..readID(info.parentId)
 end
 local occupant=probe('bySeat',function()
  local info=fac:GetMountingInfoSingleWithObjects(nil,car,id)
  note(label..' '..describe(info))
  if readID(info.parentId)==parent then return key(info.childId) end
 end)
 if not n and occupant then
  local info=fac:GetMountingInfoSingleWithObjects(nil,car,id)
  if readID(info.childId)==occupant then n=Game.FindEntityByID(info.childId) end
 end
 if not n then return 'Driver unavailable; see log' end
 note(label..' expected child='..key(n:GetEntityID()))
 local slot=probe('slot',function()return slotName(car,n)end)
 probe('mounted',function()return fac:IsMountedToAnything(n:GetEntityID())end)
 probe('byChild',function()return describe(fac:GetMountingInfoSingleWithObjects(n))end)
 probe('byPair',function()return describe(fac:GetMountingInfoSingleWithObjects(n,car,id))end)
 return label..' slot='..tostring(slot)
end
function M.control()
 if M.state~='idle' then return end
 local ok,msg=pcall(function()
  local p=assert(Game.GetPlayer());local car=mounted(p)
  if car then return sample('PLAYER',car,p) end
  car=Game.GetTargetingSystem():GetLookAtObject(p,false,false)
  assert(car and car:IsVehicle(),'Look at a car or enter one')
  return sample('TRAFFIC',car,nil)
 end)
 M.last=tostring(msg);if not ok then note(M.last) end
end
local queued,behaviorReport,scanned,scanStatus
local function driverTick()
 if M.state=='drivers' then
  local player=assert(Game.GetPlayer());local pv=mounted(player)
  if pv then
   local id=key(pv:GetEntityID())
   if (entries[1] and entries[1].key==id) or (entries[2] and entries[2].key==id) then
    if not M.playerVehicleWait then M.playerVehicleWait=age;note('Player entered pursuit vehicle; pause until exit') end
    return
   end
  end
  M.playerVehicleWait=nil
  -- запись киберпсиха не появляется: в следующий раз берём другую
  if age>=15 and entries[6] and entries[6].psycho and not lookup(entries[6]) then M.psycho.bad[entries[6].psycho]=true end
  assert(age<20,'NPC timeout')
  local a,b=lookup(entries[3]),lookup(entries[4]);if not a or not b then return end
  local partner=M.crew and lookup(entries[5]);if M.crew and not partner then return end
  local bandit2=entries[6] and lookup(entries[6]);if entries[6] and not bandit2 then return end
  for i=7,8 do if entries[i] and not lookup(entries[i]) then return end end
  if not entries[3].readyAt then
   entries[3].readyAt=age
   note('0.19.36 '..(dynamic and 'DYNAMIC ' or 'CET ')..records[1]..' / '..records[2]..' gang='..(M.gang and M.gang.name or '?')..' duo='..tostring(entries[6]~=nil))
  end
  if not entries[3].sentSeat then
   seat(a,assert(lookup(entries[1])));entries[3].sentSeat=true;note('NCPD mount sent')
  end
  seat(b,assert(lookup(entries[2])));note('Suspect mount sent')
  if partner then seat(partner,assert(lookup(entries[1])),true);note('Partner mount sent') end
  if bandit2 then seat(bandit2,assert(lookup(entries[2])),true);note('Suspect2 mount sent') end
  for i=7,8 do if entries[i] then seat(lookup(entries[i]),assert(lookup(entries[2])),M.SLOT[i]);note('Suspect'..(i-4)..' mount sent') end end
  if M.battle then entries[1].waitingPos=point(assert(lookup(entries[1]))) end
  state('inspect','monitoring 45s');return
 end
 if M.battle and entries[1].waitingPos then
  local moved=dist(point(assert(lookup(entries[1]))),entries[1].waitingPos)
  if moved>3 then local why=string.format('G: NCPD moved %.1fm before XYZ',moved);note(why);M.cleanup(why);return end
 end
 local both=true
 local specs={{npc=3,veh=1,seatID='seat_front_left',label='NCPD'},{npc=4,veh=2,seatID='seat_front_left',label='Suspect'}}
 if M.crew then specs[#specs+1]={npc=5,veh=1,seatID='seat_front_right',label='Partner'} end
 if entries[6] then specs[#specs+1]={npc=6,veh=2,seatID='seat_front_right',label='Suspect2'} end
 for i=7,8 do if entries[i] then specs[#specs+1]={npc=i,veh=2,seatID=M.SLOT[i],label=M.NAME[i]} end end
 results={}
 local rearFailed=false
 for si,spec in ipairs(specs) do
  local seatID=spec.seatID
  local e=entries[spec.npc];local vehicle=entries[spec.veh]
  local ok,msg,verified=pcall(function()
   local car,n=assert(lookup(vehicle)),assert(lookup(entries[spec.npc]))
   if spec.label~='NCPD' and age>=3 and not e.sampled then e.sampled=true;local ok,why=pcall(sample,spec.label,car,n);if not ok then note(tostring(why)) end end
   local slot=slotName(car,n)
   local mountedFlag=Game.GetMountingFacility():IsMountedToAnything(n:GetEntityID())
   local good,pair=pcall(function()
    local id=assert(NewObject('gamemountingMountingSlotId'));id.id=seatID
    local info=assert(Game.GetMountingFacility():GetMountingInfoSingleWithObjects(n,car,id))
    local child,parent=readID(info.childId),readID(info.parentId)
    local raw='child='..child..' parent='..parent
    if raw~=e.raw then note(spec.label..' '..raw..' expected='..entries[spec.npc].key..'/'..vehicle.key);e.raw=raw end
    if child=='missing' or parent=='missing' then return 'missing' end
    if child=='zero' or parent=='zero' then return 'empty' end
    return child==entries[spec.npc].key and parent==vehicle.key and 'match' or 'other'
   end)
   if not good and not e.probeError then note(spec.label..' query: '..tostring(pair));e.probeError=true end
   local status=good and pair or 'error'
   local d=dist(point(car),point(n))
   if not e.distTime or age>=e.distTime then note(string.format('%s distance %.2fm',spec.label,d));e.distTime=age+5 end
   return slot..' mounted='..tostring(mountedFlag)..' pair='..status,slot==seatID and mountedFlag==true and status=='match'
  end)
  if not ok then msg='ERR '..tostring(msg) end
  if not verified then both=false;if spec.npc>=7 then rearFailed=true end end
  if msg~=e.prev or age>=(e.nextLog or 0) then
   note(string.format('%.2fs %s %s',age,spec.label,msg));e.prev=msg;e.nextLog=age+5
  end
  results[si]=spec.label..': '..msg
 end
 -- в машине не оказалось задних мест: задние бандиты убираются, погоня идёт вдвоём
 if rearFailed and age>=8 then
  for i=8,7,-1 do
   if entries[i] then pcall(function() Game.GetDynamicEntitySystem():DeleteEntity(entries[i].id) end);entries[i]=nil end
  end
  M.fourBandits=false;M.syncRegistry(true);note('no rear seats - two bandits');return
 end
 if not both then stable=0 else stable=stable+1 end
 local extra=(M.crew and ' +partner' or '')..(entries[6] and ' +suspect2' or '')
 M.last=stable>=3 and ('Seats confirmed'..extra..' (8 samples)') or 'Checking seats - no driving'
 if untilAge and (age>=untilAge or not both) then signal(false) end
 if M.randomPending and stable>=3 and not signalActive then
  M.randomPending=false
  if M.launchRandom() then M.randomPending=false else M.randomPending=true end;return
 end
 if queued and queued.run==run and stable>=3 and not signalActive then local q=queued;queued=nil;M.testQuartz(true,true,true,true,q.fast);return end
 if age>=(M.battle and 120 or 45) then note('End: '..M.last);M.cleanup('inspection timeout') end
end
trace=function(s)
 log(s)
 local f=assert(io.open('IconicHeist-motion.txt','a'))
 local w=f:write('0.19.36 #'..run..' '..s..'\n');local c=f:close();assert(w and c,'motion log unavailable')
end
local function verified(i)
 local e,n=entries[i],entries[i+2]
 local car,npc=assert(lookup(e),'vehicle missing'),assert(lookup(n),'NPC missing')
 local fac=Game.GetMountingFacility()
 local linked=fac:IsMountedToAnything(npc:GetEntityID());local slot=slotName(car,npc)
 local who=i==1 and 'NCPD' or 'Quartz'
 if not linked or slot~='seat_front_left' then error(who..' seat lost: '..slot..' mounted='..tostring(linked)) end
 local id=NewObject('gamemountingMountingSlotId');id.id='seat_front_left'
 local pair=fac:GetMountingInfoSingleWithObjects(npc,car,id)
 assert(readID(pair.childId)==n.key and readID(pair.parentId)==e.key,who..' pair mismatch')
 return car
end
local chase,followAt,origin,axis,refollowAt
local extended,farTime=false,0
local closeMode,prevQ,prevP,stopped
local function profile(c)
 local function read(fn)
  local ok,v=pcall(fn);if not ok then return 'ERR' end;return tostring(v)
 end
 return 'pattern='..read(function()local n=c.drivingTrafficPattern;return n and (n.value or tostring(n)) or 'nil' end)..' lane='..read(function()return c:IsInTrafficLane()end)..' physics='..read(function()return c:IsInTrafficPhysicsState()end)..' limiter='..read(function()return c:IsVehicleInsideInnerAreaOfAreaSpeedLimiter()end)
end
local mon
local function saveAD(s)
 local f=assert(io.open('IconicHeist-auto.txt','a'));local w=f:write(s..'\n');local c=f:close();assert(w and c,'write failed')
end
local function adStop(reason)
 mon=nil;M.last=reason..' | IconicHeist-auto.txt';saveAD('END '..reason)
end
local function adGuard(fn,...)
 local ok,e=pcall(fn,...);if not ok then mon=nil;M.last=tostring(e);log(M.last) end
end
local function adCar()
 local c=mounted(assert(Game.GetPlayer()));assert(c and c:IsPlayerDriver(),'Enter driver seat');return c
end
local function adStart()
 local c=adCar();local lines={'0.19.36 BEGIN | speed and force raw'}
 for _,v in ipairs({c,c:GetVehicleComponent()}) do
  local ok,s=pcall(function()return tostring(Dump(v,true))end)
  if ok then for line in s:gmatch('[^\r\n]+') do if line:lower():find('autodrive') then lines[#lines+1]=line end end end
 end
 saveAD(table.concat(lines,'\n'));mon={id=readID(c:GetEntityID()),t=0,d=.2};M.last='Recording'
end
local function adTick(dt)
 if M.state~='idle' then return adStop('chase started') end
 mon.t=mon.t+dt;mon.d=mon.d+dt;if mon.d<.2 then return end;mon.d=0
 local c=adCar();if readID(c:GetEntityID())~=mon.id then return adStop('vehicle changed') end
 local mode=tostring(c:IsAutoDriveModeEnabled());local ok,f=pcall(function()local v=c:GetCollisionForce();return string.format('%.2f,%.2f,%.2f',v.x,v.y,v.z)end)
 local msg=string.format('%.2f AD=%s speed=%.2f slot=%s force=%s ',mon.t,mode,c:GetCurrentSpeed(),tostring(c:HasTrafficSlot()),ok and f or 'ERR')..profile(c)
 if mon.mode~=mode then msg='CHANGE '..msg;mon.mode=mode end
 saveAD(msg);M.last=string.format('%.1fs AD=%s',mon.t,mode);if mon.t>=120 then adStop('limit') end
end

local function research(label)
 local rows={'0.19.36 '..label}
 local function add(s) rows[#rows+1]=s end
 if label=='scan' then
  for n in ('worldSplineNode worldSplineData worldSplineNodeInstance vehiclePortalsList VehicleRaceQuestEvent AIVehicleOnSplineCommand AIVehicleSplineCommand AIVehicleRacingCommand AIVehicleFollowCommand'):gmatch('%S+') do
   local ok,v=pcall(function()return tostring(DumpType(n,true))end);add(n..' '..(ok and v or 'ERR'))
  end
  for n in ('gameVehicleSystem vehicleBaseObject gameNavigationSystem gameObject GameInstance'):gmatch('%S+') do
   add(n);local ok,v=pcall(function()return tostring(DumpType(n,true))end)
   if ok then for line in v:gmatch('[^\r\n]+') do local l=line:lower();if l:find('spline') or l:find('traffic') or l:find('racing') or l:find('noderef') or l:find('unknown') then add(line) end end end
  end
 else
  local c=Game.GetTargetingSystem():GetLookAtObject(Game.GetPlayer(),false,false)
  assert(c and c:IsVehicle(),'No vehicle in focus');add(profile(c))
 end
 local f=assert(io.open('IconicHeist-racing.txt','a'));local w=f:write(table.concat(rows,'\n')..'\n');local a=f:close();assert(w and a)
end

behaviorReport=function()
 local rows={'0.19.36 | Quartz driver'}
 local function scan(label,fn)
  rows[#rows+1]='--- '..label
  local ok,text=pcall(function()return tostring(fn())end)
  if not ok then rows[#rows+1]=text;return end
  for l in text:gmatch('[^\r\n]+') do
   local a=l:lower():gsub('#.*','')
   for k in ('panic fear flee escape aggress reckless threat danger stim reaction attitude driving driver traffic vehicle combat alert intimidat evasive avoid'):gmatch('%S+') do
    if a:find(k) then rows[#rows+1]=l:gsub('#.*','');break end
   end
  end
 end
 local n=assert(lookup(entries[4]))
 scan('NPC',function()return Dump(n,true)end)
 scan('AI',function()return Dump(n:GetAIControllerComponent(),true)end)
 scan('reaction',function()return Dump(n:GetStimReactionComponent(),true)end)
 for _,t in ipairs({'ReactionManagerComponent','StimBroadcasterComponent','vehicleBaseObject','VehicleComponent','gameVehicleSystem'}) do scan(t,function()return DumpType(t,true)end) end
 local f=assert(io.open('IconicHeist-behavior.txt','w'));local w=f:write(table.concat(rows,'\n'));local c=f:close();assert(w and c);log('Saved IconicHeist-behavior.txt')
end

local function trafficReport(car)
 local rows={'PoliceChase 0.19.36 | Quartz'}
 local function scan(name,fn)
  local ok,text=pcall(function()return tostring(fn())end)
  rows[#rows+1]='--- '..name
  if not ok then rows[#rows+1]=text;return end
  if text=='' or text=='nil' then rows[#rows+1]='No dump returned' end
  for row in text:gmatch('[^\r\n]+') do
   local r=row:lower()
   if name:match('^AIVehicle') or r:find('race') or r:find('racing') or r:find('spline') or r:find('avoid') or r:find('obstacle') or r:find('overtak') or r:find('collision') or r:find('traffic') or r:find('speed') or r:find('yield') or r:find('intersection') or r:find('greenlight') or r:find('reckless') or r:find('aggress') or r:find('drive') or r:find('flee') or r:find('path') or r:find('noderef') or r:find('destination') then rows[#rows+1]=row end
  end
 end
 scan('car',function()return Dump(car,true)end)
 scan('component',function()return Dump(car:GetVehicleComponent(),true)end)
 for _,name in ipairs({'AIVehicleToNodeCommand','AIVehicleDriveToCommand','AIVehicleFleeCommand','AIVehicleJoinTrafficCommand','AIVehicleCommand','AIVehicleRaceCommand','AIVehicleRacingCommand','AIVehicleFollowSplineCommand','AIVehicleDriveOnSplineCommand','AIVehicleDriveToPointCommand'}) do scan(name,function()return DumpType(name,true)end) end
 local f=assert(io.open('IconicHeist-traffic.txt','w'));local w=f:write(table.concat(rows,'\n'));local c=f:close();assert(w and c)
 log('Saved IconicHeist-traffic.txt')
end
local picking,mapController,dest,route=false,nil,nil,nil
local mapStatus='Select PICK ROUTE first'
local function validRoute(car,r)
 local p=point(car);local f=car:GetWorldForward();local d=dist(p,r.pos)
 return d>=400 and d<=4000 and ((r.pos.x-p.x)*f.x+(r.pos.y-p.y)*f.y)>d*.25
end
local lastAngle
function M.launchRandom()
 local player=assert(Game.GetPlayer());local pv=mounted(player)
 if pv and ((entries[1] and key(pv:GetEntityID())==entries[1].key) or (entries[2] and key(pv:GetEntityID())==entries[2].key)) then M.last='Exit the pursuit car to start';return false end
 local car=verified(2);local a=point(car);local f=car:GetWorldForward()
 local len=math.sqrt(f.x*f.x+f.y*f.y);assert(len>.97,'Quartz not level')
 local angle,length
 for try=1,10 do
 angle=math.random(-40,40);length=math.random(950,1650)
 if lastAngle and math.abs(angle-lastAngle)<10 then angle=lastAngle>=0 and math.random(-40,-12) or math.random(12,40) end
 lastAngle=angle
 local rad=math.rad(angle);local c,b=math.cos(rad),math.sin(rad)
 dest={pos={x=a.x+length*(f.x*c-f.y*b)/len,y=a.y+length*(f.y*c+f.x*b)/len,z=a.z}}
  if validRoute(car,dest) then break end
 end
 -- если V перед машиной, ведём маршрут через него: погоня проедет мимо
 local me=point(player)
 local dx,dy=me.x-a.x,me.y-a.y
 local d=math.sqrt(dx*dx+dy*dy)
 if d>12 and (dx*f.x+dy*f.y)/(d*len)>.45 then
  for _,extra in ipairs({700,400,250}) do
   local far=d+extra
   local past={pos={x=a.x+far*dx/d,y=a.y+far*dy/d,z=a.z}}
   if validRoute(car,past) then dest,angle,length=past,0,math.floor(far);log('route goes past V');break end
  end
 end
 assert(validRoute(car,dest),'Invalid random target')
 M.randomLabel=string.format('AUTO XYZ: %dm / %+d deg | %s%s',length,angle,M.gang and M.gang.name or 'gang?',M.duoBandit and ' +1' or '');trace(M.randomLabel)
 assert(M.testQuartz(true,true,true,false,nil,false,false,true),'Random launch failed')
 return true
end
-- место старта берётся по машине трафика - это гарантированно дорога.
-- Дороги, где недавно ехал трафик, запоминаются на случай пустой улицы.
M.roadMemo={}
local function nearbyCars(radius)
 local p=assert(Game.GetPlayer())
 local q=TSQ_ALL();q.maxDistance=radius;q.testedSet=TargetingSet.Complete
 local a,b=Game.GetTargetingSystem():GetTargetParts(p,q)
 local parts=type(a)=='table' and a or b
 local cars,seen={},{}
 for _,part in ipairs(type(parts)=='table' and parts or {}) do
  pcall(function()
   local v=part:GetComponent():GetEntity()
   if v and v:IsVehicle() then
    local k=tostring(v:GetEntityID().hash)
    if not seen[k] then seen[k]=true;cars[#cars+1]={v=v,k=k,pos=point(v)} end
   end
  end)
 end
 return cars
end
local function roadOf(c)
 if not (c.v:IsInTrafficLane() or c.v:HasTrafficSlot()) then return nil end
 local f=c.v:GetWorldForward()
 if math.abs(f.z)>=.09 then return nil end
 local len=math.sqrt(f.x*f.x+f.y*f.y)
 return {pos=c.pos,f={x=f.x/len,y=f.y/len},yaw=c.v:GetWorldOrientation():ToEulerAngles().yaw}
end
local function ours(k)
 for _,e in pairs(entries) do if e.key==k then return true end end
 return false
end
local memoAt=0
function M.rememberRoads()
 if M.state~='idle' or os.clock()<memoAt then return end
 memoAt=os.clock()+1
 for _,c in ipairs(nearbyCars(180)) do
  pcall(function()
   local r=roadOf(c)
   if not r then return end
   for _,o in ipairs(M.roadMemo) do if dist(o.pos,r.pos)<12 then return end end
   table.insert(M.roadMemo,r)
   if #M.roadMemo>200 then table.remove(M.roadMemo,1) end
  end)
 end
end
-- Точка годится, если V не увидит появления обеих машин: за спиной или сбоку,
-- за домом/поворотом или очень далеко. Машины потока на месте спавна убираются,
-- прочие (припаркованные) делают точку негодной.
function M.findRoad()
 -- есть ли стена/здание между двумя точками
 local function wall(a,b)
  local ok,hit=pcall(function()
   return Game.GetSpatialQueriesSystem():SyncRaycastByCollisionGroup(
    Vector4.new(a.x,a.y,a.z,1),Vector4.new(b.x,b.y,b.z,1),'Static',false,false)
  end)
  return ok and hit==true
 end
 local function up(p,h) return {x=p.x,y=p.y,z=p.z+h} end
 -- машина потока, которую можно убрать с дороги (не V, не наша, не припаркованная)
 local function removable(c,own)
  if c.k==own or ours(c.k) then return false end
  local ok,yes=pcall(function() return c.v:IsCrowdVehicle() and (c.v:IsInTrafficLane() or c.v:HasTrafficSlot()) end)
  return ok and yes==true
 end
 local function spots(r)
  local t={}
  for _,back in ipairs({12,26}) do t[#t+1]={x=r.pos.x-back*r.f.x,y=r.pos.y-back*r.f.y,z=r.pos.z} end
  return t
 end
 local p=assert(Game.GetPlayer());local me=point(p);local mine=mounted(p)
 local own=mine and tostring(mine:GetEntityID().hash)
 local cars=nearbyCars(200)
 local look=Game.GetCameraSystem():GetActiveCameraForward()
 local eye=up(me,1.7)
 local drive
 if mine then pcall(function() drive=mine:GetWorldForward() end) end
 -- впереди: по взгляду камеры или по ходу машины V
 local function isAhead(s)
  local d=math.max(dist(me,s),1)
  local function dot(v) return v and ((s.x-me.x)*v.x+(s.y-me.y)*v.y)/d or -1 end
  return dot(look)>=.15 or dot(drive)>=.15
 end
 local function hidden(s)
  local d=dist(me,s)
  if d<18 then return nil end
  local function dot(v)
   if not v then return nil end
   local l=math.max(math.sqrt(v.x*v.x+v.y*v.y),.01)
   return ((s.x-me.x)*v.x+(s.y-me.y)*v.y)/(d*l)
  end
  local view,ride=dot(look),dot(drive)
  -- сзади: вне кадра и не по ходу машины V
  if view<=-.2 and (not ride or ride<=0) then return 'back' end
  -- впереди: только почти прямо и из-за угла/здания. Сбоку спереди - никогда
  local side=d*math.sqrt(math.max(0,1-view*view))
  if view>.5 and side<22 and d>=60 and wall(eye,up(s,.7)) and wall(eye,up(s,1.7)) then return 'corner' end
 end
 local found,seen,raw={},0,{}
 for _,c in ipairs(cars) do
  pcall(function()
   local r=roadOf(c)
   if not r then return end
   raw[#raw+1]=r
   -- соседние точки той же полосы: чуть дальше и ближе самой машины
   for _,k in ipairs({-25,25,45}) do
    local q={x=r.pos.x+k*r.f.x,y=r.pos.y+k*r.f.y,z=r.pos.z}
    if not wall(up(r.pos,1),up(q,1)) and wall(up(q,3),up(q,-3)) then raw[#raw+1]={pos=q,f=r.f,yaw=r.yaw} end
   end
  end)
 end
 for _,r in ipairs(M.roadMemo) do raw[#raw+1]=r end
 for _,r in ipairs(raw) do
  pcall(function()
   local d=dist(me,r.pos)
   -- только тот же уровень, что и V: не на мосту над ним и не под ним
   if d<22 or d>115 or math.abs(r.pos.z-me.z)>math.max(3.5,d*.05) then return end
   for _,b in ipairs(M.badSpots or {}) do if dist(b,r.pos)<15 then return end end
   local s=spots(r)
   local a,b=hidden(s[1]),hidden(s[2])
   if not (a and b) then seen=seen+1;return end
   for _,c in ipairs(cars) do
    if (dist(c.pos,s[1])<9 or dist(c.pos,s[2])<9) and not removable(c,own) then return end
   end
   local coming=((me.x-r.pos.x)*r.f.x+(me.y-r.pos.y)*r.f.y)/d>.5
   if not coming then return end -- иначе погоня уезжает прочь от V
   -- впереди годится только встречный поток
   if (a=='corner' or b=='corner') and ((me.x-r.pos.x)*r.f.x+(me.y-r.pos.y)*r.f.y)/d<.85 then return end
   local score=math.abs(d-(isAhead(r.pos) and 80 or 38))+math.random()*20
   found[#found+1]={road=r,score=score,how=a..'/'..b}
  end)
 end
 log('road spots: '..#found..' hidden, '..seen..' in sight, points='..#raw..', cars='..#cars)
 if #found==0 then return nil end
 table.sort(found,function(x,y) return x.score<y.score end)
 local best=found[1]
 local removed=0
 local s=spots(best.road)
 for _,c in ipairs(cars) do
  if (dist(c.pos,s[1])<10 or dist(c.pos,s[2])<10) and removable(c,own) then
   if pcall(function() c.v:Dispose() end) then removed=removed+1 end
  end
 end
 log(string.format('road spot: %.0f m, %s, traffic removed %d',dist(me,best.road.pos),best.how,removed))
 return best.road
end
-- 0.20.0: стоит ли на этом месте машина. Проверяется и список машин рядом, и
-- лучи вниз по площади кузова (ловят то, чего нет в списке).
function M.occupied(s,fx,fy)
 for _,c in ipairs(nearbyCars(220)) do
  if math.abs(c.pos.z-s.z)<3 and dist(c.pos,s)<8 then return true end
 end
 for _,a in ipairs({-2.8,-1.4,0,1.4,2.8}) do
  for _,b in ipairs({-1.2,0,1.2}) do
   local x,y=s.x+fx*a-fy*b,s.y+fy*a+fx*b
   local ok,hit=pcall(function()
    return Game.GetSpatialQueriesSystem():SyncRaycastByCollisionGroup(
     Vector4.new(x,y,s.z+3,1),Vector4.new(x,y,s.z-.5,1),'Vehicle',false,false)
   end)
   if ok and hit==true then return true end
  end
 end
 return false
end
function M.roadBlocked()
 local r=M.road
 if not r then return false end
 for _,back in ipairs({12,26}) do
  if M.occupied({x=r.pos.x-back*r.f.x,y=r.pos.y-back*r.f.y,z=r.pos.z},r.f.x,r.f.y) then return true end
 end
 return false
end
-- ручной запуск без дороги: ждём и пробуем ещё до минуты
function M.retryStart()
 local w=M.wantStart
 if not w or os.clock()<w.at then return end
 if M.state~='idle' or os.clock()>w.stop then M.wantStart=nil;return end
 w.at=os.clock()+2
 M.randomStart(w.duo,w.battle,true)
end
-- меньше трафика вокруг погони: убираем только машины потока, не рядом с V
-- и не у него на глазах
local thinAt=0
function M.thinTraffic()
 local s=M.state
 if not (s=='drivers' or s=='inspect' or s=='countdown' or s=='watch' or s=='exit' or s=='ground') or os.clock()<thinAt then return end
 thinAt=os.clock()+.25
 local p=assert(Game.GetPlayer());local me=point(p);local mine=mounted(p)
 local own=mine and tostring(mine:GetEntityID().hash)
 local chasers={}
 for _,i in ipairs({1,2}) do
  local v=entries[i] and lookup(entries[i])
  if v then chasers[#chasers+1]={pos=point(v),f=v:GetWorldForward()} end
 end
 local look=Game.GetCameraSystem():GetActiveCameraForward()
 local n=0
 for _,c in ipairs(nearbyCars(220)) do
  pcall(function()
   if c.k==own or ours(c.k) or n>=20 then return end
   if not c.v:IsCrowdVehicle() or not (c.v:IsInTrafficLane() or c.v:HasTrafficSlot()) then return end
   local d=dist(me,c.pos)
   if d<30 then return end
   if d<45 and ((c.pos.x-me.x)*look.x+(c.pos.y-me.y)*look.y)/d>.4 then return end
   for _,h in ipairs(chasers) do
    local ahead=(c.pos.x-h.pos.x)*h.f.x+(c.pos.y-h.pos.y)*h.f.y
    if dist(c.pos,h.pos)<(ahead>0 and 180 or 40) then c.v:Dispose();n=n+1;return end
   end
  end)
 end
 if n>0 then M.thinned=(M.thinned or 0)+n;trace('traffic removed '..n..' total '..M.thinned) end
end
function M.randomStart(duo,battle,retry)
 if not M.setting('IsModEnabled') then M.last='Мод отключён в Mod Settings';return end
 if M.state~='idle' then return end
 local ok,road=pcall(M.findRoad)
 if not ok or not road then
  M.last='Нет свободной дороги рядом, ищу...';log(M.last..(ok and '' or (' '..tostring(road))))
  if not retry then M.wantStart={duo=duo,battle=battle,at=os.clock()+2,stop=os.clock()+60} end
  return
 end
 M.wantStart=nil;M.thinned=0
 M.road=road
 dest=nil;M.randomLabel=nil;queued=nil
 randomEvent=true
 M.spawnPair(true,false,false,true,duo,battle)
 M.randomPending=M.state=='arming'
 if M.randomPending then
  -- событие уже видно игроку: отсчёт заново, даже если погоня потом не
  -- стартует, - чтобы оно не повторялось чаще выбранного интервала
  M.director.started(M);saveSettings()
  M.seenPending,M.chaseSeen,M.bannerAt=true,false,os.clock()
 end
 if M.state~='arming' then randomEvent=false end
end
-- Sharp brake (user request: cars brake hard after two minutes). The game has
-- no dedicated stop command in its script API (checked against the decompiled
-- scripts) - so the proven vehicle drive command is re-sent through the same
-- AINPCCommandEvent path the chase launch uses, targeting the car's own
-- position: the current order is replaced and the car brakes to a standstill.
local function hardBrake(veh)
 if not veh then return end
 local ok,why=pcall(function()
  local p=point(veh)
  local v=Vector3.new();v.x=p.x;v.y=p.y;v.z=p.z
  local cmd=assert(NewObject('handle:AIVehicleDriveToPointAutonomousCommand'))
  cmd.targetPosition=v;cmd.minSpeed=0;cmd.maxSpeed=3;cmd.clearTrafficOnPath=false
  cmd.minimumDistanceToTarget=1;cmd.forcedStartSpeed=-1;cmd.driveDownTheRoadIndefinitely=false
  cmd.needDriver=true;cmd.useKinematic=false
  local ev=assert(NewObject('handle:AINPCCommandEvent'));ev.command=cmd
  assert(veh:QueueEvent(ev)~=false,'brake rejected')
 end)
 trace('brake '..tostring(ok)..' '..tostring(why))
end
-- копы застряли или отстали: переставляем машину на след бандита, то есть на
-- дорогу, по которой он только что проехал (тот же уровень, то же направление)
function M.unstick(e,police,car,gap,qs,ps,dt)
 local c=point(car);local t=e.trail or {};e.trail=t
 local last=t[#t]
 if not last or dist(last,c)>=3 then
  t[#t+1]={x=c.x,y=c.y,z=c.z}
  if #t>80 then table.remove(t,1) end
 end
 local bad=(ps<2 and qs>4 and gap>15) or gap>60
 e.bad=bad and (e.bad or 0)+dt or 0
 if e.bad<3 or os.clock()<(e.fixAt or 0) then return false end
 local spot,ahead
 for i=#t-1,1,-1 do
  if dist(t[i],c)>=22 then
   local dx,dy=t[i+1].x-t[i].x,t[i+1].y-t[i].y
   local l=math.max(math.sqrt(dx*dx+dy*dy),.01)
   if not M.occupied(t[i],dx/l,dy/l) then
    spot,ahead=t[i],t[i+1];break
   end
  end
 end
 if not spot then return false end
 local me=point(Game.GetPlayer());local look=Game.GetCameraSystem():GetActiveCameraForward()
 local function seen(q)
  local d=dist(me,q)
  if d>120 then return false end
  if ((q.x-me.x)*look.x+(q.y-me.y)*look.y)/math.max(d,1)<.3 then return false end
  local ok,hit=pcall(function()
   return Game.GetSpatialQueriesSystem():SyncRaycastByCollisionGroup(
    Vector4.new(me.x,me.y,me.z+1.7,1),Vector4.new(q.x,q.y,q.z+1,1),'Static',false,false)
  end)
  return not (ok and hit==true)
 end
 -- на глазах у V не переставляем, пока копы не застряли надолго
 if e.bad<9 and (seen(spot) or seen(point(police))) then return false end
 local ok,why=pcall(function()
  local yaw=math.deg(math.atan2(-(ahead.x-spot.x),ahead.y-spot.y))
  Game.GetTeleportationFacility():Teleport(police,Vector4.new(spot.x,spot.y,spot.z+.2,1),EulerAngles.new(0,0,yaw))
 end)
 trace('G unstick '..(ok and 'moved' or ('failed '..tostring(why)))..string.format(' gap=%.1f',gap))
 e.fixAt=os.clock()+6;e.bad=0;e.kick=ok or nil
 return ok
end
-- притормозить перед тараном: не остановка, а медленный ход вперёд
function M.slowCar(veh)
 if not veh then return end
 local ok,why=pcall(function()
  local p,f=point(veh),veh:GetWorldForward()
  local v=Vector3.new();v.x=p.x+f.x*40;v.y=p.y+f.y*40;v.z=p.z
  local cmd=assert(NewObject('handle:AIVehicleDriveToPointAutonomousCommand'))
  cmd.targetPosition=v;cmd.minSpeed=3;cmd.maxSpeed=5;cmd.clearTrafficOnPath=false
  cmd.minimumDistanceToTarget=1;cmd.forcedStartSpeed=-1;cmd.driveDownTheRoadIndefinitely=false
  cmd.needDriver=true;cmd.useKinematic=false
  local ev=assert(NewObject('handle:AINPCCommandEvent'));ev.command=cmd
  assert(veh:QueueEvent(ev)~=false,'slow rejected')
 end)
 trace('slow '..tostring(ok)..' '..tostring(why))
end
-- Дым из-под капота. Здоровье машины опускается до 35% (не ниже: от пуль в
-- перестрелке не должно дойти до огня и взрыва), а густой дым включается сразу
-- тем же эффектом, что игра показывает на разбитой машине.
local function smokeFx(veh)
 -- stage3 is left out on purpose (fire)
 for _,fx in ipairs({'damage_engine_stage1','damage_engine_stage1b','damage_engine_stage2','damage_engine_stage2b','cooler_destro_fx','overheating'}) do
  local name=CName.new(fx)
  if not pcall(function() GameObjectEffectHelper.StartEffectEvent(veh,name,false,nil,true) end) then
   pcall(function() GameObjectEffectHelper.StartEffectEvent(veh,name) end)
  end
 end
end
function M.fullCar(veh)
 pcall(function() Game.GetStatPoolsSystem():RequestSettingStatPoolValue(veh:GetEntityID(),gamedataStatPoolType.Health,100,nil,true) end)
end
function M.smoke(veh)
 if not veh then return end
 M.smoking={veh=veh,next=os.clock()+4,stop=os.clock()+180}
 local ok,why=pcall(function()
  M.fullCar(veh) -- здоровье на максимуме, дым только эффектом
 end)
 local okFx,errFx=pcall(smokeFx,veh)
 log('smoke '..tostring(ok)..' '..tostring(why or '')..' | fx '..tostring(okFx)..' '..tostring(errFx or ''))
end
function M.smokeTick()
 local j=M.smoking
 if not j or os.clock()<j.next then return end
 j.next=os.clock()+4
 if M.state=='idle' or os.clock()>j.stop or not pcall(smokeFx,j.veh) then M.smoking=nil end
end
-- 0.19.36: back to the DISTANCE gate (user request: remove the time timer,
-- distance again, very small for tests). What actually ends the trip is the
-- hard brake at the gate - the route would drive to its destination forever
-- otherwise. After the brake the cars get 8 s to slow down; if they don't,
-- the hold is forced so the scene can never get stuck.
local function finale(e,dt,q,p,gap,inactive)
 if dt>0 and dt<=1 and q>=1 and q<=55 then e.metres=e.metres+q*dt end
 local open=e.metres>=e.limit
 local slow=dt>0 and dt<=1 and q<.55 and p<.8 and (gap<=30 or open) and (inactive or open)
 if e.braked and dt>0 and dt<=1 then
  e.waited=(e.waited or 0)+dt
  if e.waited>=8 then slow=true end
 end
 e.hold=slow and e.hold+dt or 0
 local label=open and 'AVAILABLE' or 'LOCKED'
 -- 0.20.0: до финальной точки никакой высадки, даже если машины встали
 if open and e.hold>=(M.battle and 1.5 or 6) then label='READY - OBSERVE' end
 if label~=e.phase then e.phase=label;trace(string.format('FINALE %s %.1f/%dm',label,e.metres,e.limit)) end
end
local function voiceTick(e,now,start,r)
 if not start then return false end
 e.range=r
 if r>70 then e.due=nil;return false end
 e.due=e.due or now+math.max(0,2-(now-start))
 -- Organic pacing: bursts of three lines (1, new cargo line, 2). The gap
 -- after line 1 = 3.2+random(5,8) s start-to-start (old gap +2 s per request);
 -- after the new line = 3.85 s start-to-start (3.83 s clip: back-to-back, the
 -- 2 s pause is gone).
 -- 0.20.0: the whole burst repeats every M.VOICE_CYCLE seconds.
 -- The close-call "shout when you get close" shortcut only tightens the
 -- line-1 gap (e.count%3==1), never the 2 s gap, never the 30 s silence.
 if e.cool and now<e.cool and r<=20 and e.cool-now>6 and e.count%3==1 then e.cool=now+6;e.due=e.cool;trace('VOICE close-call: cue pulled forward') end
 if now<e.due or now<(e.cool or 0) then return false end
 e.gap=now-(e.lastVoice or now)
 e.count=(e.count or 0)+1;e.lastVoice=now
 local pos=(e.count-1)%3
 -- цикл из трёх фраз повторяется раз в 2 минуты (от первой фразы до первой)
 local first=pos==0 and (1.2+math.random(5,8)) or nil
 if first then e.firstGap=first end
 local delay=first or pos==1 and 3.85 or math.max(5,M.VOICE_CYCLE-(e.firstGap or 7.7)-3.85)
 e.cool=now+delay;e.due=e.cool
 return true
end
local escape
local panic
function M.testQuartz(pair,long,tight,useRoute,fast,wantPanic,experiment,xyz)
 if not M.setting('IsModEnabled') then M.last='Мод отключён в Mod Settings';return false end
 if signalActive or M.state~='inspect' or not dynamic or stable<3 then return false end
 escape=nil
 if xyz then
  local ok,good=pcall(function()return dest and validRoute(verified(2),dest)end)
  if not ok or not good then M.last='XYZ: pick a point ahead 400-4000m';return false end
  escape={pos=dest.pos,status='countdown',steps=0,metres=0,limit=math.random(500,800)+(M.arasakaEvent and M.ARASAKA_EXTRA or 0),hold=0,phase='LOCKED'};picking=false;mapController=nil
 end
 route=nil
 combat=experiment and {label="waiting"} or nil
 panic=wantPanic and {label="waiting for pursuit"} or nil
 if useRoute then
  picking=false;mapController=nil
  local ok,d=pcall(function()return dest and dist(point(verified(2)),dest.pos)end)
  if fast and not (ok and d and d>=400 and d<=4000) then M.last='Experiment needs a route 400-4000m';log(M.last);return false end
  if ok and d and d>=400 and d<=4000 then
   route={lane=fast=='lane',fast=fast==true,ref=dest.ref,pos=dest.pos,status='Waiting for movement'};log('Route accepted')
  else log('GREEN unavailable: starting CLOSE only') end
 end
 queued=nil
 extended=pair==true and long==true;farTime=0
 closeMode=extended and tight==true;prevQ=nil;prevP=nil;stopped=0
 chase=pair==true;followAt=nil;refollowAt=nil;origin=nil;axis=nil
 state('countdown',chase and 'paired test' or 'Quartz only');M.last='1s delay';return true
end
local function liveSeat(i)
 local ok,v=pcall(verified,i);local e=entries[i]
 if ok then
  if e.lost then trace('seat restored '..i);e.lost=nil end
  return v
 end
 local msg=tostring(v)
 if M.sceneFar(200) then e.lost=nil;return nil end -- V далеко: ждём возвращения
 if not msg:find('seat lost',1,true) and not msg:find('pair mismatch',1,true) then trace(msg);error(msg) end
 if not e.lost then e.lost=age;trace(msg..' route='..(escape and 'XYZ' or route and route.status or 'CLOSE')) end
 M.last=msg
 if age-e.lost>=3 then trace('persistent '..msg);M.cleanup(msg) end
 return nil
end
local function impact(c)
 local v=c:GetCollisionForce();return math.sqrt(v.x*v.x+v.y*v.y+v.z*v.z)
end
local function fieldTeam()
 local team={}
 for i=3,8 do
  if i<6 or entries[i] then
   local n=assert(lookup(entries[i]),'NPC missing')
   assert(key(n:GetEntityID())~=key(Game.GetPlayer():GetEntityID()),'protected player')
   team[i]=n
  end
 end
 return team
end
local officerGun
local function officerWeapon()
 if officerGun then return officerGun end
 for _,g in ipairs({'Items.Preset_Lexington_Default','Items.Preset_Unity_Default','Items.Preset_Nue_Default'}) do
  local ok,rec=pcall(function()return TweakDB:GetRecord(g)end)
  if ok and rec then officerGun=g;trace('G officer weapon record: '..g);return g end
 end
 return nil
end
local function statMod(stat,typ,val)
 if RPGManager and RPGManager.CreateStatModifier then return RPGManager.CreateStatModifier(stat,typ,val) end
 return Game['gameRPGManager::CreateStatModifier;gamedataStatTypegameStatModifierTypeFloat'](stat,typ,val)
end
-- Real health POOL handling. For a unit to HAVE N hit points two separate
-- facts must hold: the Health STAT reads N (modifiers below) and the engine
-- Health POOL (what bullets subtract from) has max+value set to N. The pool
-- does NOT follow the stat by itself. CONFIRMED by the game's own type error:
-- param 4 of RequestSettingStatPoolValue is the source GameObject, params
-- 1-3 are (targetID, poolType, number). Whether that number is absolute
-- points or percent is UNCONFIRMED - so every shape is tried with the
-- intended amount, the winner is cached, and the result is READ BACK into
-- the log ('G pool ... value= pct='). Nothing is silently assumed.
local poolMethod
local poolSeen={}
local function poolFull(n,amount,label)
 local id=n:GetEntityID()
 local pools=Game.GetStatPoolsSystem()
 local okd,down=pcall(function() return n:IsDead() or n:IsDefeated() end)
 if okd and down then return false end
 local okc,cur=pcall(function() return pools:GetStatPoolValue(id,gamedataStatPoolType.Health,false) end)
 if okc and type(cur)=='number' and cur<=0.5 then return false end
 local hv=tonumber(amount)
 if not hv then
  pcall(function() hv=Game.GetStatsSystem():GetStatValue(id,gamedataStatPoolType.Health) end)
  hv=tonumber(hv) or 100
 end
 local tries={
  function() pools:RequestSettingStatPoolMaxValue(id,gamedataStatPoolType.Health,hv);pools:RequestSettingStatPoolValue(id,gamedataStatPoolType.Health,hv,n) end,
  function() pools:RequestSettingStatPoolValue(id,gamedataStatPoolType.Health,hv,n) end,
  function() pools:RequestSettingStatPoolValue(id,gamedataStatPoolType.Health,hv,n,true) end,
  function() pools:RequestSettingStatPoolValue(id,gamedataStatPoolType.Health,100,n) end,
 }
 if poolMethod then pcall(tries[poolMethod]) else
  for k,f in ipairs(tries) do
   local ok=pcall(f)
   if ok then poolMethod=k;trace('G pool top-up method #'..k);break end
  end
  if not poolMethod then trace('G pool top-up: no working method') end
 end
 local vb,pctv
 pcall(function() vb=pools:GetStatPoolValue(id,gamedataStatPoolType.Health,false) end)
 pcall(function() pctv=pools:GetStatPoolPercents(id,gamedataStatPoolType.Health) end)
 if pctv==nil then pcall(function() pctv=pools:GetStatPoolPercents(id,gamedataStatPoolType.Health,id) end) end
 local sig=string.format('G pool %s -> %.0f hp value=%s pct=%s',tostring(label or '?'),hv,tostring(vb),tostring(pctv))
 if poolSeen[label or '?']~=sig then poolSeen[label or '?']=sig;log(sig) end
 return poolMethod~=nil
end
-- Is this inventory item an actual weapon? Uses the vanilla item record type;
-- false for clothes and everything else. pcall-safe.
local function isWeaponItem(d)
 local ok,res=pcall(function()
  local id=d:GetID()
  local tdb
  pcall(function() tdb=ItemID.GetTDBID(id) end)
  local rec=(tdb or id) and TweakDB:GetRecord(tdb or id) or nil
  if not rec then return false end
  if rec.ItemType then
   return tostring(rec:ItemType()):lower():find('weapon',1,true)~=nil
  end
  return false
 end)
 return ok and res==true
end
-- Scale EVERYTHING the NPC carries to the fight level: the weapon they actually
-- draw may be their own loadout gun, not the preset we hand out. Item stats
-- live on each item's own stats object (PowerLevel/ItemLevel/Quality).
local function scaleArsenal(npc,label)
 local ok,why=pcall(function()
  local ts=Game.GetTransactionSystem();local stats=Game.GetStatsSystem()
  local bandit=assert(lookup(entries[4]),'bandit missing')
  local bpow=stats:GetStatValue(bandit:GetEntityID(),gamedataStatType.PowerLevel)
  assert(type(bpow)=='number','no bandit PL')
  local okL,r1,r2=pcall(function() return ts:GetItemList(npc) end)
  local list=okL and (type(r1)=='table' and r1 or type(r2)=='table' and r2) or nil
  local n,scaled=0,0
  if list then
   for _,d in ipairs(list) do
    local oks,soid=pcall(function() return d:GetStatsObjectID() end)
    if oks and soid then
     n=n+1
     for _,tname in ipairs({'PowerLevel','ItemLevel'}) do
      local st=gamedataStatType[tname]
      if st then
       local wv=stats:GetStatValue(soid,st)
       if type(wv)=='number' and bpow-wv>0 then
        pcall(function()stats:AddSavedModifier(soid,statMod(st,gameStatModifierType.Additive,bpow-wv))end)
        scaled=scaled+1
       end
      end
     end
     local q=gamedataStatType.Quality
     if q then
      local qv=stats:GetStatValue(soid,q)
      if type(qv)=='number' and qv<4 then pcall(function()stats:AddSavedModifier(soid,statMod(q,gameStatModifierType.Additive,4-qv))end) end
     end
    end
   end
  end
  trace('G arsenal '..label..' items='..n..' scaled='..scaled..' to PL '..string.format('%.0f',bpow))
 end)
 if not ok then trace('G arsenal failed '..label..' '..tostring(why)) end
end
-- Diagnostic: what the NPC actually holds (vanilla ScriptedPuppet.GetActiveWeapon).
-- 0.19.36: errors are SURFACED (were silently swallowed as 'n/a'): a broken
-- probe must NOT make us spam AIEquip - every equip restarts the draw
-- animation and traps the NPC in fists pose instead of fighting.
local probeDead=false
-- CONFIRMED getter (compiled MuchBetterAI redscript uses it 96x): the active
-- weapon lives on GameObject.GetActiveWeapon(npc). The old ScriptedPuppet /
-- gameScriptedPuppet names were WRONG - the probe was dead, so nothing could
-- stop the equip retries (animation kept restarting -> fists pose).
local function activeGun(npc)
 local w
 pcall(function() if GameObject and GameObject.GetActiveWeapon then w=GameObject.GetActiveWeapon(npc) end end)
 if not w then pcall(function() w=Game['gameObject::GetActiveWeapon'](npc) end) end
 if not w then pcall(function() if ScriptedPuppet and ScriptedPuppet.GetActiveWeapon then w=ScriptedPuppet.GetActiveWeapon(npc) end end) end
 if not w then pcall(function() w=Game['gameScriptedPuppet::GetActiveWeapon'](npc) end) end
 return w
end
local function weaponInHand(npc,label)
 local ok,info=pcall(function()
  local w=activeGun(npc)
  if not w then return 'none' end
  local s='gun'
  pcall(function() s=tostring(w:GetItemID()) end)
  return s
 end)
 trace('G wpn '..label..' '..(ok and tostring(info) or ('ERR '..tostring(info))))
end
-- Is a weapon actually materialized for this NPC? THREE-STATE: true = gun out,
-- false = probe works and says fists, nil = probe errored (unknown -> do nothing).
local function isArmed(npc)
 local ok,res=pcall(function() return activeGun(npc)~=nil end)
 if ok then return res==true end
 if not probeDead then probeDead=true;trace('G wpn probe DEAD: '..tostring(res)) end
 return nil
end
-- Put our pistol into the NPC inventory BEFORE the ground phase so the exit
-- can happen armed (MaxTac lands with guns ready, never with fists).
local function givePistol(npc,label)
 if M.meleeRec and npc:GetRecordID()==TweakDBID.new(M.meleeRec) then return end
 local gun=officerWeapon()
 if not gun then trace('G arm '..tostring(label)..': NO weapon record found!');return end
 -- Always force-give (no quantity gate): a duplicate pistol is harmless, a
 -- silently skipped give leaves the officer with fists.
 local ok=pcall(function()
  local item=ItemID.FromTDBID(gun)
  Game.GetTransactionSystem():GiveItem(npc,item,1)
 end)
 trace('G arm '..tostring(label)..' '..gun..' '..(ok and 'given' or 'GIVE FAILED'))
end
-- Iconic implant drop: when the suspect goes down, one random iconic
-- cyberware drops - first onto the corpse (physical loot), and if the corpse
-- does not keep it, straight to V as a fallback so the reward never vanishes.
-- Names are the game's own item IDs (published item-code lists, e.g. IGN/
-- wiki); each is re-checked with GetRecord at runtime in several known
-- quality-suffix variants - unknown names are skipped, never invented.
-- Iconic cyberware record bases. Names cross-checked against community
-- CET spawn guides and the Cyberpunk wiki internals (Steam "All Iconic Items"
-- guide, wiki Iconics table); every base is probed with quality suffixes and
-- validated through TweakDB at runtime (recOK), so a name that does not exist
-- in the user's game is simply skipped. Corrected in 0.19.36: Chitin is
-- IconicAdvancedChiton (AdvancedBoringPlating is plain Subdermal Armor and is
-- gone from the pool); added Adreno-trigger, Revulsor, Peripheral Inverse,
-- Militech Berserk, Netdriver Mk.1, MaxTac Mantis Blades and alt-record names
-- (CapacityBooster, JenkinsTendons) so the pool can never come up empty.
local iconicBase={
 'Items.IconicAdvancedSubdermalCoProcessor', -- Axolotl
 'Items.IconicBioConductors',                -- COX-2 Cybersomatic Optimizer
 'Items.AdvancedTimeBank',                   -- Quantum Tuner
 'Items.IconicCamilloRamManager',            -- RAM Reallocator
 'Items.IconicCyberwareCapacityBooster',     -- Chrome Compressor
 'Items.CapacityBooster',                    -- Chrome Compressor (alt record)
 -- 0.19.36: Items.HauntedCyberdeck (Militech Canto «Милитех Песнь») removed
 -- from the pool per user request - it must not drop as loot.
 'Items.AdvancedSandevistanC4MK5',           -- Militech C4 MK5 Sandevistan
 'Items.Iconic_AdvancedKiroshiOpticsBare',   -- Kiroshi Cockatrice Optics
 'Items.AdvancedKiroshiOpticsCombined',      -- Kiroshi The Oracle Optics
 'Items.IconicAdvancedT1000',                -- Rara Avis
 'Items.IconicGunStabilizer',                -- Immovable Force
 'Items.IconicAdvancedVisualCortexSupport',  -- Deep-field Visual Interface
 'Items.IconicDischargeConnector',           -- Electromag Recycler
 'Items.IconicShockAbsorber',                -- Isometric Stabilizer
 'Items.IconicAdvancedChiton',               -- Chitin
 'Items.IconicJenkinsTendons',               -- Leeroy Ligament System
 'Items.AdvancedJenkinsTendons',             -- Leeroy (alt record)
 'Items.IconicAdvancedReflexRecorder',       -- Revulsor
 'Items.IconicAdvancedDetectorRush',         -- Adreno-trigger
 'Items.IconicAdvancedProximityReducer',     -- Peripheral Inverse
 'Items.AdvancedBerserkC4',                  -- Militech Berserk
 'Items.BerserkC4',                          -- Militech Berserk (alt record)
 'Items.AdvancedNetwatchNetdriverMK',        -- Netdriver Mk.1
 'Items.NetWatchNetdriver',                  -- Netdriver Mk.1 (alt record)
 'Items.AdvancedMaxTacMantisBlades',         -- MaxTac Mantis Blades
}
local poolCache
local iconSuffixes={'','Legendary','LegendaryPlusPlus','_Legendary','_LegendaryPlusPlus','PlusPlus'}
-- sfx: optional suffix list. dropImplant first asks for base records only -
-- base records carry the real IsItemIconic stat the corpse loot marker reads;
-- suffixed variant records lost the iconic highlight (0.19.37 fix).
-- 0.19.48: onePerBase keeps the first suffix that exists for each item.
local function implantPool(sfx,onePerBase)
 sfx=sfx or iconSuffixes
 local key=(sfx[1] or '')..'#'..#sfx..(onePerBase and '#1' or '')
 if poolCache and poolCache.key==key then return poolCache.pool end
 local pool,seen={},{}
 for _,b in ipairs(iconicBase) do
  for _,s in ipairs(sfx) do
   local v=b..s
   if not seen[v] and recOK(v) then seen[v]=true;pool[#pool+1]=v;if onePerBase then break end end
  end
 end
 poolCache={key=key,pool=pool}
 trace('G loot pool: '..#pool..' iconic records ('..key..')')
 return pool
end
-- 0.19.45: helpers for the REAL iconic check. The corpse marker colour =
-- RPGManager.IsItemIconic(item) = stat IsItemIconic > 0 on the item's stats
-- object, built from the record's statModifiers / statModifierGroups. A record
-- counts as iconic only if one of its stat modifiers (directly or inside a
-- stat modifier group) has statType StatType.IsItemIconic.
-- 0.19.48: GetFlat returns modifier lists as TweakDBID values, which have no
-- readable name in CET (tostring gives "ToTweakDBID{ hash = 0x..."). The old
-- name lookup failed for every modifier, so no record passed this check and
-- only the Apogee fallback could drop. Extend the ID with the flat instead.
local function flatOf(rec,flatName)
 local ok,v=pcall(function()
  if type(rec)=='string' then return TweakDB:GetFlat(rec..'.'..flatName) end
  return TweakDB:GetFlat(rec+('.'..flatName))
 end)
 return ok and v or nil
end
local function isIconicStat(st)
 if not st then return false end
 if st==gamedataStatType.IsItemIconic then return true end
 local okID,isID=pcall(function() return st==TweakDBID.new('BaseStats.IsItemIconic') end)
 if okID and isID then return true end
 local s=tostring(st)
 if s:find('IsItemIconic',1,true) then return true end
 local ok1,n=pcall(function() return tonumber(st) end)
 local ok2,m=pcall(function() return tonumber(gamedataStatType.IsItemIconic) end)
 return ok1 and ok2 and n~=nil and n==m
end
local function recIsIconic(rec)
 local seen,queue={}, {rec}
 local hops=0
 while #queue>0 and hops<64 do
  hops=hops+1
  local r=table.remove(queue,1)
  local rn=tostring(r)
  if not seen[rn] then
   seen[rn]=true
   local mods=flatOf(r,'statModifiers')
   if type(mods)=='table' then
    for _,m in ipairs(mods) do
     if isIconicStat(flatOf(m,'statType')) then return true end
     queue[#queue+1]=m
    end
   end
   local grps=flatOf(r,'statModifierGroups')
   if type(grps)=='table' then
    for _,g in ipairs(grps) do queue[#queue+1]=g end
   end
  end
 end
 return false
end
-- GetItemList отдаёт (успех, список): старый код брал "успех" и предмет не
-- находился. Плюс труп получает предмет не сразу - повторяем до 6 раз.
function M.markLoot(corpse,name)
 local ts,stats=Game.GetTransactionSystem(),Game.GetStatsSystem()
 local st=gamedataStatType.IsItemIconic
 local a,b=ts:GetItemList(corpse)
 local list=type(a)=='table' and a or b
 if type(list)~='table' then return 0,0 end
 local want=TweakDBID.new(name)
 local found=0
 for _,d in ipairs(list) do
  if ItemID.GetTDBID(d:GetID())==want then
   found=found+1
   local so=d:GetStatsObjectID()
   if stats:GetStatValue(so,st)<1 then stats:AddSavedModifier(so,statMod(st,gameStatModifierType.Additive,1)) end
  end
 end
 if found>0 and not pcall(function() ScriptedPuppet.EvaluateLootQuality(corpse) end) then
  pcall(function() corpse:QueueEvent(NewObject('handle:gameEvaluateLootQualityEvent')) end)
 end
 return found,#list
end
function M.lootTick()
 local j=M.lootJob
 if not j or os.clock()<j.at then return end
 j.tries=j.tries+1;j.at=os.clock()+0.7
 if j.tier5 then
  local ok,done=pcall(M.amazon.tier5,j.corpse,j.name)
  log('loot tier 5 try '..j.tries..' ok='..tostring(ok)..' done='..tostring(done))
  if (ok and done) or j.tries>=6 then M.lootJob=nil end
  return
 end
 local ok,found,listed=pcall(M.markLoot,j.corpse,j.name)
 log('loot mark try '..j.tries..' ok='..tostring(ok)..' found='..tostring(found)..' listed='..tostring(listed))
 if j.tries>=6 then M.lootJob=nil end
end
-- самые простые культовые импланты: у каждого берётся младший тир из тех, что
-- есть в TweakDB игры, затем остаются только предметы не выше Rare
function M.lowIconicPool()
 if M.lowPool then return M.lowPool end
 local ranks={'Common','CommonPlus','Uncommon','UncommonPlus','Rare','RarePlus','Epic','EpicPlus','Legendary','LegendaryPlus','LegendaryPlusPlus'}
 local function rankOf(rec)
  local q=flatOf(rec,'quality')
  if q==nil then return nil end
  for i,n in ipairs(ranks) do
   local ok,same=pcall(function() return q==TweakDBID.new('Quality.'..n) end)
   if ok and same then return i end
  end
 end
 local suffixes={'','PlusPlus','MK5'}
 for _,n in ipairs(ranks) do suffixes[#suffixes+1]=n;suffixes[#suffixes+1]='_'..n end
 local best={}
 for _,b in ipairs(iconicBase) do
  local name,rank
  for _,x in ipairs(suffixes) do
   local v=b..x
   if recOK(v) and recIsIconic(v) then
    local r=rankOf(v) or 99
    if not rank or r<rank then name,rank=v,r end
   end
  end
  if name then best[#best+1]={n=name,r=rank};log('implant '..name..' tier '..tostring(ranks[rank] or '?')) end
 end
 if #best==0 then return {} end
 local low=99
 for _,e in ipairs(best) do low=math.min(low,e.r) end
 local cap=math.max(low,6) -- 6 = RarePlus
 local out={}
 for _,e in ipairs(best) do if e.r<=cap then out[#out+1]=e.n end end
 log('implant pool: '..#out..' of '..#best..' iconic, lowest tier '..tostring(ranks[low] or '?'))
 M.lowPool=out
 return out
end
function M.setting(method)
 local ok,v=pcall(function()
  local sys=Game.GetScriptableSystemsContainer():Get('PoliceChaseSettings')
  return sys[method](sys)
 end)
 return not (ok and v==false)
end
local function dropImplant(corpse,label)
 -- одна записка и один имплант на сцену: второй бандит пустой
 if M.implantGiven then trace('G loot '..tostring(label)..': nothing (already on the other bandit)');return true end
 -- погоня Arasaka: вместо импланта оружие (и записка)
 if M.arasakaEvent then
  local weapon=M.amazon.pick()
  local name=weapon or M.amazon.common()
  if not name then trace('G loot FAILED: no weapon records');return false end
  local ts=Game.GetTransactionSystem()
  local ok=pcall(function() ts:GiveItem(corpse,ItemID.FromTDBID(TweakDBID.new(name)),1) end)
  if not ok then return false end
  M.implantGiven=true;M.lootName=name
  M.amazon.pending=weapon
  M.lootJob={corpse=corpse,name=name,tries=0,at=os.clock()+0.3,tier5=not weapon}
  pcall(function()
   local note=M.notes.nextNote();local nid=note and M.notes.noteItemID()
   if nid then
    ts:GiveItem(corpse,ItemID.FromTDBID(TweakDBID.new(nid)),1)
    M.notes.queueNote(note,nid,corpse:GetEntityID())
   end
  end)
  trace('G loot '..tostring(label)..': '..name..(weapon and '' or ' (all six collected, tier 5)'))
  return true
 end
 -- импланты только в погоне Militech за городом; в NCPD - один чип
 if not M.badlands or not M.setting('IsImplantDrop') then
  local note=M.notes.nextNote()
  local nid=note and M.notes.noteItemID()
  if nid then
   Game.GetTransactionSystem():GiveItem(corpse,ItemID.FromTDBID(TweakDBID.new(nid)),1)
   M.notes.queueNote(note,nid,corpse:GetEntityID())
   M.lootName=nid
  end
  M.implantGiven=true
  trace('G loot '..tostring(label)..': note only (implants are off)')
  return true
 end
 local pool=M.lowIconicPool()
 if #pool==0 then trace('G loot FAILED: no implant records found');return false end
 local name=pool[math.random(#pool)]
 local note=M.notes.nextNote()
 -- 0.19.46: mark the record iconic the vanilla way (Quality.IconicItem) BEFORE
 -- the item instance is created. Once per record per session.
 M.iconicDone=M.iconicDone or {}
 if not M.iconicDone[name] then
  local ok,res=pcall(function()
   local mods=TweakDB:GetFlat(name..'.statModifiers')
   local out={}
   if type(mods)=='table' then for _,v in ipairs(mods) do out[#out+1]=v end end
   out[#out+1]=TweakDBID.new('Quality.IconicItem')
   local w=TweakDB:SetFlat(name..'.statModifiers',out)
   TweakDB:Update(name)
   return w~=false
  end)
  M.iconicDone[name]=ok and res
  trace('G loot iconic: Quality.IconicItem '..name..' '..tostring(ok and res))
 end
 -- 0.19.36: REAL LOOT (user request) - the implant and one random note go
 -- into the bandit's own inventory; V takes them from the corpse loot window
 -- like any other loot. Nothing is auto-given on proximity.
 local dropped=pcall(function()
  Game.GetTransactionSystem():GiveItem(corpse,ItemID.FromTDBID(TweakDBID.new(name)),1)
 end)
 if dropped then M.implantGiven=true end
 if dropped and note then
  pcall(function()
   local ts=Game.GetTransactionSystem()
   local nid=M.notes.noteItemID()
   if nid then ts:GiveItem(corpse,ItemID.FromTDBID(TweakDBID.new(nid)),1) end
   local owner
   pcall(function() owner=corpse:GetEntityID() end)
   M.notes.queueNote(note,nid or name,owner)
  end)
 end
 if dropped then
  M.lootName=name
  M.lootJob={corpse=corpse,name=name,tries=0,at=os.clock()+0.3}
  local function has(id)
   local ok,q=pcall(function() return Game.GetTransactionSystem():GetItemQuantity(corpse,ItemID.FromTDBID(TweakDBID.new(id))) end)
   return ok and tostring(q) or 'ERR'
  end
  local nid=M.notes.noteItemID()
  trace('G loot '..tostring(label)..': '..name..' on body qty='..has(name)..' note '..tostring(nid)..'='..(nid and has(nid) or '-'))
  return true
 end
 -- Corpse no longer usable (despawned): hand the implant straight to V so
 -- the drop is guaranteed either way.
 local given=pcall(function()
  Game.GetTransactionSystem():GiveItem(Game.GetPlayer(),ItemID.FromTDBID(TweakDBID.new(name)),1)
 end)
 trace('G loot '..tostring(label)..' '..name..' direct '..tostring(given))
 return given
end
-- Make the NPC draw a weapon, vanilla-first: their own loadout gun if they have
-- one (the AI knows how to handle it), our pistol only as a last resort. Sent
-- sparingly: every AIEquip restarts the draw animation, so spamming it keeps
-- the NPC in a transition state (fists pose) instead of fighting. A 6 s
-- per-NPC rate limit now ENFORCES that; force=true bypasses it (used only at
-- the car-exit moment, the single best time to equip).
-- Engine-level weapon mount: TroubleGenerator's proven recipe from
-- TG_TroubledMind.TG_ApplyWeaponProfile (the framework ships weapon profiles
-- to spawned NPCs this way): clear the right-hand slot, set the active item in
-- it, force-equip it. This is a TransactionSystem SLOT operation, not an AI
-- command - it works even when the AI ignores AIEquipCommand, which is
-- exactly what left both officers standing in fists.
local function mountWeapon(npc,itemID,label)
 local ok,why=pcall(function()
  local ts=Game.GetTransactionSystem()
  local slot=TweakDBID.new('AttachmentSlots.WeaponRight')
  pcall(function() ts:RemoveItemFromSlot(npc,slot,true,false,true) end)
  pcall(function() ts:SetActiveItemInSlot(npc,slot,itemID) end)
  pcall(function() ts:EquipActiveItemInSlot(npc,slot,true) end)
  local has
  pcall(function() has=tostring(ts:HasItem(npc,itemID)) end)
  trace('G mount '..tostring(label)..' has='..tostring(has)..' id='..tostring(itemID))
 end)
 if not ok then trace('G mount '..tostring(label)..' ERR '..tostring(why)) end
end
local equipAt={}
local function drawOwn(npc,label,force)
 -- The melee cop draws his OWN baton only (no pistol - that is his design):
 -- his record (Character.ncpd_police_melee2_baton_ma and friends) carries
 -- Items.Preset_Baton_Alpha and the vanilla GenericMelee archetype equips it.
 local isMelee=M.meleeRec and npc:GetRecordID()==TweakDBID.new(M.meleeRec)
 local k=key(npc:GetEntityID())
 -- 0.19.48: age restarts with every state; an older stamp is not a cooldown
 if not force and equipAt[k] and age>=equipAt[k] and age-equipAt[k]<6 then trace('G draw '..label..' rate-limited');return end
 equipAt[k]=age
 if isArmed(npc) then trace('G draw '..label..' already armed');return end
 local realID,how
 pcall(function()
  local w=activeGun(npc)
  if w and w.GetItemID then realID=w:GetItemID();how='own-active' end
 end)
 -- Our officers (Driver/Partner) skip the own-loadout preference: a broken or
 -- hidden own item left one cop visibly unarmed. Anyone else keeps it.
 if not realID and label~='Driver' and (label~='Partner' or isMelee or M.heavyRec) then
  pcall(function()
   local ts=Game.GetTransactionSystem()
   local okL,r1,r2=pcall(function() return ts:GetItemList(npc) end)
   local list=okL and (type(r1)=='table' and r1 or type(r2)=='table' and r2) or nil
   if list then
    for _,d in ipairs(list) do
     if isWeaponItem(d) then
      local okid,id=pcall(function() return d:GetID() end)
      if okid and id then realID=id;how='own-list';break end
     end
    end
   end
  end)
 end
 if not realID and not isMelee then
  local gun=officerWeapon()
  if not gun then trace('G draw '..label..' nothing');return end
  -- Resolve the REAL instance id (with rng seed): equipping by bare TDBID
  -- silently does nothing, which left the officers in fists. Two passes:
  -- if the instance is not found, re-give and scan again.
  for attempt=1,2 do
   pcall(function()
    local item=ItemID.FromTDBID(gun);local ts=Game.GetTransactionSystem()
    if ts:GetItemQuantity(npc,item)<1 then ts:GiveItem(npc,item,1) end
   end)
   realID=ItemID.FromTDBID(gun);how='given'
   pcall(function()
    local ts=Game.GetTransactionSystem();local item=ItemID.FromTDBID(gun)
    local okL,r1,r2=pcall(function() return ts:GetItemList(npc) end)
    local list=okL and (type(r1)=='table' and r1 or type(r2)=='table' and r2) or nil
    if list then
     for _,d in ipairs(list) do
      local okid,id=pcall(function() return d:GetID() end)
      if okid and id then
       local m=tostring(id)==tostring(item)
       if not m then
        local okT,tdb=pcall(function() return ItemID.GetTDBID(id) end)
        if okT and tdb and tostring(tdb)==tostring(TweakDBID.new(gun)) then m=true end
       end
       if m then realID=id;how='given-id';break end
      end
     end
    end
   end)
   if how=='given-id' then break end
  end
  -- Engine-level slot mount FIRST (TG recipe, see mountWeapon): one bare
  -- ItemID pass and one resolved-instance pass, verified in between. The AI
  -- command below stays as the draw-animation fallback.
  mountWeapon(npc,ItemID.FromTDBID(gun),label..' bare')
  if isArmed(npc)~=true and realID then mountWeapon(npc,realID,label..' id') end
 end
 if not realID then trace('G draw '..label..' no weapon to draw');return end
 local ok,why=pcall(function()
  local cmd=NewObject('AIEquipCommand')
  cmd.slotId=TweakDBID.new('AttachmentSlots.WeaponRight')
  cmd.itemId=realID
  assert(npc:GetAIControllerComponent():SendCommand(assert(cmd:Copy()))~=false,'equip rejected')
 end)
 if not ok then
  pcall(function()
   local cmd=NewObject('AIEquipCommand')
   cmd.slotId=TweakDBID.new('AttachmentSlots.WeaponRight')
   cmd.itemId=realID
   npc:GetAIControllerComponent():SendCommand(cmd)
  end)
 end
 trace('G draw '..label..' '..tostring(how)..' '..(ok and 'sent' or ('fallback:'..tostring(why)))..' id='..tostring(realID))
 weaponInHand(npc,label)
end
-- Вооружить офицера после планшета. Сначала штатной командой ИИ (достаёт из
-- своего набора: напарник - дубинку, водитель - пистолет). Если рука всё ещё
-- пустая - вкладываем прямо в слот. Только для сцены после перестрелки: сама
-- перестрелка и высадка из машины вооружаются по-прежнему (drawOwn).
local function findItem(npc,want)
 local found
 pcall(function()
  local ts=Game.GetTransactionSystem()
  local okL,r1,r2=pcall(function() return ts:GetItemList(npc) end)
  local list=okL and (type(r1)=='table' and r1 or type(r2)=='table' and r2) or nil
  for _,d in ipairs(list or {}) do
   local okid,id=pcall(function() return d:GetID() end)
   if okid and id and ItemID.GetTDBID(id)==want then found=id;break end
  end
 end)
 return found
end
function M.putWeapon(n,label)
 local ok,why=pcall(function()
  local melee=M.meleeRec and n:GetRecordID()==TweakDBID.new(M.meleeRec)
  local want=TweakDBID.new(melee and 'Items.Preset_Baton_Alpha' or assert(officerWeapon(),'no gun record'))
  local id=findItem(n,want)
  if not id then
   Game.GetTransactionSystem():GiveItem(n,ItemID.FromTDBID(want),1)
   id=findItem(n,want) or ItemID.FromTDBID(want)
  end
  mountWeapon(n,id,label..' arm')
  local cmd=NewObject('AIEquipCommand')
  cmd.slotId=TweakDBID.new('AttachmentSlots.WeaponRight')
  cmd.itemId=want -- здесь нужна запись предмета (TweakDBID), а не ItemID
  n:GetAIControllerComponent():SendCommand(cmd)
 end)
 trace('G arm '..label..' slot '..(ok and 'sent' or tostring(why)))
end
function M.arm(n,label)
 M.armTry=M.armTry or {}
 local armed=isArmed(n)
 if armed==true then M.armTry[label]=nil;return true end
 local a=M.armTry[label] or {n=0,at=-1e9};M.armTry[label]=a
 local now=os.clock()
 if now-a.at<2.5 or a.n>=(armed==nil and 2 or 8) then return false end
 a.at,a.n=now,a.n+1
 if a.n%2==1 then
  local ok,why=pcall(function()
   local cmd=assert(NewObject('handle:AISwitchToPrimaryWeaponCommand'))
   cmd.unEquip=false
   assert(n:GetAIControllerComponent():SendCommand(cmd)~=false,'rejected')
  end)
  trace('G arm '..label..' primary '..(ok and 'sent' or tostring(why)))
 else
  M.putWeapon(n,label)
 end
 return false
end
-- Golden recipe from vanilla psychoSquadAVSystem (MaxTac landing): the game
-- turns a freshly landed unit into a fighter with exactly these calls
-- (published redscript, copied by the Acceptable Loss author from vanilla):
--   SetAttitudeTowards -> Senses.Toggle(true) -> InjectThreat -> HLS=Combat.
-- Adapted here for NPC-vs-NPC pairs. Threat carries WHO + WHERE, so the
-- vanilla aim locks onto the right entity instead of the ground/cars.
local function injectThreat(n,target)
 local ok=pcall(function() TargetTrackingExtension.InjectThreat(n,target,1.0,-1.0) end)
 if not ok then ok=pcall(function() Game['gameTargetTrackingExtension::InjectThreat'](n,target,1.0,-1.0) end) end
 return ok
end
local function sensesOn(n)
 local ok=pcall(function() n:GetSensesComponent():Toggle(true) end)
 if not ok then
  ok=pcall(function()
   local c=n:FindComponentByName('senseComponent') or n:GetComponentByClassName('senseComponent')
   c:Toggle(true)
  end)
 end
 return ok
end
local function combatHLS(n)
 local ok=pcall(function() NPCPuppet.ChangeHighLevelState(n,gamedataNPCHighLevelState.Combat) end)
 if not ok then ok=pcall(function() Game['gameNPCPuppet::ChangeHighLevelState'](n,gamedataNPCHighLevelState.Combat) end) end
 return ok
end
-- ============ VANILLA COMBAT ACTIVATION (plan 7-point) ============
-- Every call below is copied from the game's own decompiled scripts
-- (adamsmasher/cyberpunk - core/ai/actions/aiActionHelper.swift and friends):
--   #1 AIActionHelper.TryChangingAttitudeToHostile(owner: ref<ScriptedPuppet>,
--      target: ref<GameObject>) -> Bool
--   #2 AIActionHelper.TryStartCombatWithTarget(owner, target) -> Bool
--      (= #1 + TargetTrackingExtension.InjectThreat(owner, target))
--   #3 SetCommandCombatTarget writes the 'CommandCombatTarget' behavior
--      argument through ScriptExecutionContext; outside a behavior the same
--      native write is AIHumanComponent.SetBehaviorArgument(n: CName,
--      nv: Variant) (aiComponent.swift:4) - vanilla itself writes
--      'CombatTarget' that way (targetTrackingComponent.swift:514).
--   #4 equipment check: Character_Record.PrimaryEquipment() /
--      SecondaryEquipment() via GetRecordID + TweakDBInterface.GetCharacterRecord
--      (tweakAIActionTasks.swift:911, transactionSystem.swift:39-41).
--   #5 VehicleComponent.IsMountedToVehicle(game, npc) (reactionComponent
--      .swift:755) + GetMountedVehicle(object) -> VehicleObject: in a car =
--      dismount FIRST, combat activation only after the exit.
-- Movement and spawning are NOT touched - combat activation only.
local function getMountedCar(npc)
 local v
 pcall(function() v=npc:GetMountedVehicle() end)
 if not v then pcall(function() v=GetMountedVehicle(npc) end) end
 if not v then pcall(function() v=VehicleComponent.GetMountedVehicle(npc) end) end
 return v
end
local function setBArg(n,name,tgt)
 local ok=pcall(function() n:GetAIControllerComponent():SetBehaviorArgument(name,tgt) end)
 if not ok then ok=pcall(function() n:GetAIControllerComponent():SetBehaviorArgument(name,ToVariant(tgt)) end) end
 return ok
end
-- Brief: "в runtime часто нужно снимать invulnerable-теги" - records tagged
-- "Invulnerable" get engine god-mode (vehicleComponent.swift:2702). The game's
-- own NPCManager.ClearNPCImmortalityMode does exactly:
--   GameInstance.GetGodModeSystem(game).ClearGodMode(entityID, n"Default")
-- (npcManager.swift:115). HasGodMode + gameGodModeType.Immortal/Invulnerable
-- are confirmed in the same sources.
local function clearGod(npc,label)
 local ok,rep=pcall(function()
  local gm
  pcall(function() gm=Game.GetGodModeSystem() end)
  if not gm then pcall(function() gm=GameInstance.GetGodModeSystem(npc:GetGame()) end) end
  if not gm then return 'no GodModeSystem' end
  local id=npc:GetEntityID()
  local im,iv
  pcall(function() im=gm:HasGodMode(id,gameGodModeType.Immortal) end)
  pcall(function() iv=gm:HasGodMode(id,gameGodModeType.Invulnerable) end)
  if im or iv then pcall(function() gm:ClearGodMode(id,'Default') end) end
  return 'immortal='..tostring(im)..' invuln='..tostring(iv)
 end)
 trace('G god '..tostring(label)..' '..(ok and tostring(rep) or ('ERR '..tostring(rep))))
end
local function vanillaActivate(npc,tgt,label)
 if not npc or not tgt then return false end
 local okR,rep=pcall(function()
  local car=getMountedCar(npc)
  local mounted=false
  pcall(function() mounted=VehicleComponent.IsMountedToVehicle(npc:GetGame(),npc) end)
  if mounted or car then
   -- #5 dismount FIRST; activation happens on a later pass once on foot
   local okU=pcall(function()
    local cmd=NewObject('AIUnmountCommand')
    local data=MountEventData.new()
    data.mountParentEntityId=car:GetEntityID()
    data.isInstant=false
    cmd.mountData=data
    npc:GetAIControllerComponent():SendCommand(cmd)
   end)
   return 'mounted->unmount='..tostring(okU)
  end
  local a1,a2
  pcall(function() a1=AIActionHelper.TryChangingAttitudeToHostile(npc,tgt) end)
  pcall(function() a2=AIActionHelper.TryStartCombatWithTarget(npc,tgt) end)
  local a3=setBArg(npc,'CommandCombatTarget',tgt)
  local a4=setBArg(npc,'CombatTarget',tgt)
  pcall(function()
   local src=TweakDB:GetRecord('AIThreatPersistenceSource.CommandInjectCombatTarget')
   if src and src.EnumValue then TargetTrackingExtension.SetThreatPersistence(npc,tgt,true,src:EnumValue()) end
  end)
  return string.format('hostile=%s start=%s cmdtgt=%s ctarget=%s',tostring(a1),tostring(a2),tostring(a3),tostring(a4))
 end)
 trace('G act '..tostring(label)..' '..(okR and tostring(rep) or ('ERR '..tostring(rep))))
 return okR and rep~='mounted->unmount' and not (type(rep)=='string' and rep:find('mounted->unmount',1,true))
end
M.activate=vanillaActivate -- 0.19.36: extras.lua engagement watchdog reuses this
-- #4: does the NPC's own character record carry equipment groups at all?
-- transactionSystem.swift:94 - vanilla treats PrimaryEquipment() being defined
-- as "has equipment"; without it the equip behaviors have nothing to draw.
local function gearCheck(npc,label)
 local ok,why=pcall(function()
  local chr
  pcall(function() chr=TweakDBInterface.GetCharacterRecord(npc:GetRecordID()) end)
  if not chr then pcall(function() chr=TweakDB:GetRecord(npc:GetRecordID()) end) end
  if not chr then trace('G gear '..tostring(label)..' no character record');return end
  local p,s
  pcall(function() p=chr:PrimaryEquipment() end)
  if p==nil then pcall(function() p=chr.primaryEquipment end) end
  pcall(function() s=chr:SecondaryEquipment() end)
  if s==nil then pcall(function() s=chr.secondaryEquipment end) end
  local tg=''
  pcall(function() if chr.TagsContains then tg=' invulnTag='..tostring(chr:TagsContains('Invulnerable')) end end)
  local gd=''
  pcall(function()
   local gm=Game.GetGodModeSystem()
   if gm then gd=' god='..tostring(gm:HasGodMode(npc:GetEntityID(),gameGodModeType.Immortal))..'/'..tostring(gm:HasGodMode(npc:GetEntityID(),gameGodModeType.Invulnerable)) end
  end)
  trace(string.format('G gear %s primary=%s secondary=%s%s%s',tostring(label),p~=nil and 'yes' or 'nil',s~=nil and 'yes' or 'nil',tg,gd))
 end)
 if not ok then trace('G gear '..tostring(label)..' ERR '..tostring(why)) end
end
-- ==================== SUPPORT (EAI-style faction help) ====================
-- Idea borrowed from "Enemy Aggro Improvements" (Nexus 19351, Andrzej
-- Kwiatkowski): one faction helps its own in combat. EAI does it engine-wide
-- via redscript (ReactionManagerComponent @replaceMethod); here the same
-- outcome on the scenario side with the proven activation recipe only:
-- nearby police NPCs are enlisted against the suspects at the ground shootout.
-- 0.19.48: defined before the support code - enlistSupport used it from below
-- its declaration (nil global), so reinforcements always failed.
local function able(n)
 local ok,dead=pcall(function()return n:IsDead() end)
 if not ok or type(dead)~='boolean' then return nil end
 if dead then return false end
 local known,down=pcall(function()return n:IsDefeated() end)
 if known and down then return false end
 return true
end
local supportList,supportNext={},0
local targetNext=0
local function isPoliceNPC(n)
 if not n then return false end
 -- 0.19.48: ask the object itself. CET does not print references as
 -- "...Puppet", so the old name test rejected every officer.
 local okT,npc=pcall(function() return n:IsNPC() end)
 if not okT or npc~=true then return false end
 if M.badlands then
  return M.militech and M.militech.isUnit(n) or false
 end
 if M.arasakaEvent then return M.arasaka.isUnit(n) end
 -- Найт-Сити: только обычные полицейские NCPD (не бойцы Militech)
 if M.militech and M.militech.isUnit(n) then return false end
 local ok,prev=pcall(function() return n:IsPrevention() end)
 if ok and prev==true then return true end
 local okR,rid=pcall(function() return n:GetRecordID() end)
 if not okR or not rid then return false end
 for _,rec in ipairs(policePool) do
  if rid==TweakDBID.new(rec) then return true end
 end
 return false
end
-- список всех правоохранителей текущего события (основной экипаж, экипаж тарана, подмога)
function M.allLawUnits()
 local out,seen={},{}
 local function add(n,lbl)
  if not n then return end
  local ok,k=pcall(function() return tostring(n:GetEntityID().hash) end)
  if ok and k and not seen[k] then seen[k]=true;out[#out+1]={n=n,label=lbl} end
 end
 for _,i in ipairs({3,5}) do
  if entries[i] then pcall(function() add(lookup(entries[i]),i==3 and 'Driver' or 'Partner') end) end
 end
 if M.ram and M.ram.crew then
  for idx,c in ipairs(M.ram.crew) do
   if c and c.id then pcall(function() add(Game.FindEntityByID(c.id),'Ram'..idx) end) end
  end
 end
 for _,n in pairs(supportList) do add(n,'Support') end
 return out
end
function M.isOurLawUnit(npc)
 if not npc then return false end
 local ok,k=pcall(function() return tostring(npc:GetEntityID().hash) end)
 if not ok or not k then return false end
 for _,i in ipairs({3,5}) do
  if entries[i] and entries[i].key==k then return true end
 end
 if M.ram and M.ram.crew then
  for _,c in ipairs(M.ram.crew) do
   if c and c.id and tostring(c.id.hash)==k then return true end
  end
 end
 if supportList[k] then return true end
 if M.nearby and M.nearby[k] then return true end
 return false
end
function M.isOurLawVehicle(veh)
 if not veh then return false end
 local ok,k=pcall(function() return tostring(veh:GetEntityID().hash) end)
 if not ok or not k then return false end
 if entries[1] and entries[1].key==k then return true end
 if M.ram and M.ram.key and M.ram.key==k then return true end
 return false
end
-- синхронизация участников текущего события с PoliceChaseSettings (Redscript)
function M.syncRegistry(force)
 local now=os.clock()
 if not force and now<(M.syncRegistryAt or 0) then return end
 M.syncRegistryAt=now+0.5
 pcall(function()
  local sys=Game.GetScriptableSystemsContainer():Get(CName.new('PoliceChaseSettings'))
  if not sys or not sys.ClearEventRegistry then return end
  local s=M.state
  local active=(s=='parked' or s=='drivers' or s=='mounting' or s=='inspect' or s=='countdown' or s=='watch' or s=='exit' or s=='ground' or s=='aftermath')
  sys:ClearEventRegistry()
  sys:SetEventState(active,M.angry==true)
  if not active then return end
  if entries[1] and entries[1].id then pcall(function() sys:RegisterOfficerVehicle(entries[1].id) end) end
  if M.ram and M.ram.id then pcall(function() sys:RegisterOfficerVehicle(M.ram.id) end) end
  if entries[2] and entries[2].id then pcall(function() sys:RegisterSuspectVehicle(entries[2].id) end) end
   -- в перестрелке попадания и взрывы машин копов тоже не дают розыска
   if s=='exit' or s=='ground' then
    if entries[1] and entries[1].id then pcall(function() sys:RegisterSuspectVehicle(entries[1].id) end) end
    if M.ram and M.ram.id then pcall(function() sys:RegisterSuspectVehicle(M.ram.id) end) end
   end
  for _,i in ipairs(M.FOES) do
   if entries[i] and entries[i].id then pcall(function() sys:RegisterSuspect(entries[i].id) end) end
  end
  for _,i in ipairs({3,5}) do
   if entries[i] and entries[i].id then pcall(function() sys:RegisterOfficer(entries[i].id) end) end
  end
  if M.ram and M.ram.crew then
   for _,c in ipairs(M.ram.crew) do
    if c and c.id then pcall(function() sys:RegisterOfficer(c.id) end) end
   end
  end
  for _,n in pairs(supportList) do
   pcall(function() if n then sys:RegisterOfficer(n:GetEntityID()) end end)
  end
  for _,n in pairs(M.nearby or {}) do
   pcall(function() sys:RegisterOfficer(n:GetEntityID()) end)
  end
  -- Arasaka не полиция: урон по ее бойцам и машинам не дает розыска
  if M.arasakaEvent then
   local ids={entries[1] and entries[1].id,M.ram and M.ram.id}
   for _,u in ipairs(M.allLawUnits()) do ids[#ids+1]=u.n:GetEntityID() end
   for _,id in pairs(ids) do pcall(function() sys:RegisterSuspectVehicle(id) end) end
  end
 end)
end
local function enlistSupport(n,label)
 if not n then return false end
 if able(n)~=true then return false end
 local nk=readID(n:GetEntityID())
 for _,e in ipairs(entries) do
  if e.key and nk==e.key then return false end
 end
 if supportList[nk] then return false end
 if (function() local c=0;for _ in pairs(supportList) do c=c+1 end return c end)()>=4 then return false end
 local bandits={}
 for _,i in ipairs(M.FOES) do
  local e=entries[i]
  if e then
   local b=Game.FindEntityByID(e.id)
   if b and able(b)~=false then bandits[#bandits+1]=b end
  end
 end
 if #bandits==0 then return false end
 for _,b in ipairs(bandits) do
  pcall(function()
   n:GetAttitudeAgent():SetAttitudeTowards(b:GetAttitudeAgent(),EAIAttitude.AIA_Hostile)
   b:GetAttitudeAgent():SetAttitudeTowards(n:GetAttitudeAgent(),EAIAttitude.AIA_Hostile)
  end)
  injectThreat(n,b);injectThreat(b,n)
  vanillaActivate(n,b,label)
 end
 -- enlisted help is on the officers' side: friendly both ways
 for _,i in ipairs({3,5}) do
  local e2=entries[i]
  if e2 then
   local off=Game.FindEntityByID(e2.id)
   if off then pcall(function()
    n:GetAttitudeAgent():SetAttitudeTowards(off:GetAttitudeAgent(),EAIAttitude.AIA_Friendly)
    off:GetAttitudeAgent():SetAttitudeTowards(n:GetAttitudeAgent(),EAIAttitude.AIA_Friendly)
   end) end
  end
 end
 sensesOn(n);combatHLS(n);drawOwn(n,label);clearGod(n,label)
 if M.badlands and not M.angry and M.militech then M.militech.calm(n) end
 supportList[nk]=n
 M.syncRegistry(true)
 trace('G support enlisted: '..tostring(label))
 return true
end
-- все свои (NCPD / Arasaka / Militech) рядом с V, даже не записанные в подмогу
function M.guardScan()
 if M.state~='ground' and M.state~='aftermath' and M.state~='exit' then M.nearby={};return end
 M.nearby=M.nearby or {}
 local now=os.clock()
 if now<(M.guardNext or 0) then return end
 M.guardNext=now+0.5
 pcall(function()
  local q=Game.TSQ_NPC()
  pcall(function() q.testedSet=(gameTargetingSet or TargetingSet).Complete end)
  q.maxDistance=80
  local _,parts=Game.GetTargetingSystem():GetTargetParts(Game.GetPlayer(),q)
  for _,part in ipairs(parts or {}) do
   pcall(function()
    local n=part:GetComponent():GetEntity()
    if isPoliceNPC(n) then M.nearby[tostring(n:GetEntityID().hash)]=n end
   end)
  end
 end)
end
-- убрать V из списка угроз своего бойца
function M.forgetV(n)
 local p=Game.GetPlayer()
 if not n or not p or M.angry then return end
 local ok,err=pcall(function()
  local tt=n:GetTargetTrackerComponent()
  local found=tt:ThreatFromEntity(p)
  if not found then return end
  if os.clock()>=(M.forgetLogAt or 0) then
   M.forgetLogAt=os.clock()+1
   log('V in threat list, targetV='..tostring(NPCPuppet.IsInCombatWithTarget(n,p)))
  end
  pcall(function()
   local src=TweakDB:GetRecord('AIThreatPersistenceSource.CommandInjectCombatTarget')
   tt:SetThreatPersistence(p,false,src:EnumValue())
  end)
  tt:RemoveThreat(tt:MapThreat(p))
 end)
 if not ok and not M.forgetErr then M.forgetErr=true;log('forgetV ERR '..tostring(err)) end
end
-- значок и имя: боец в бою с бандой красится красным, хотя с V не воюет
function M.calmUnit(n)
 if M.state=='idle' or M.state=='cleanup' or M.angry then return false end
 -- пока V сам не напал, свои не красные, даже если движок числит V их целью
 return n~=nil and M.isOurLawUnit(n)==true
end
function M.calmIcon(self,hook)
 local ok,res=pcall(function()
  if not self.m_isAlive then return false end
  local n=self.m_stealthMappin:GetGameObject()
  local calm=M.calmUnit(n)
  -- диагностика значка: по одной строке на перехват, бойца и результат
  if n and M.state~='idle' and M.isOurLawUnit(n) then
   local k=tostring(hook)..' '..tostring(n:GetEntityID().hash)..' calm='..tostring(calm)
   M.iconLog=M.iconLog or {}
   if not M.iconLog[k] then M.iconLog[k]=true;IH_toFile('ICON '..k) end
  end
  return calm
 end)
 if not ok and not M.iconErr then M.iconErr=true;IH_toFile('ICON ERR '..tostring(hook)..' '..tostring(res)) end
 return ok and res==true
end
function M.uiHooks()
 local function hook(name,fn)
  local ok,err=pcall(fn)
  log('UI hook '..name..': '..(ok and 'ok' or tostring(err)))
 end
 hook('minimap',function()
  Override('MinimapStealthMappinController','GetStateForAttitude',function(self,attitude,canSee,wrapped)
   if M.calmIcon(self,'attitude') then return CName.new('Neutral') end
   return wrapped(attitude,canSee)
  end)
 end)
 hook('minimap NCPD',function()
  Override('MinimapStealthMappinController','GetPreventionMapinState',function(self,wrapped)
   if M.calmIcon(self,'prevention') then return CName.new('Neutral') end
   return wrapped()
  end)
 end)
 -- итоговое состояние значка: именно отсюда берётся цвет
 hook('minimap root',function()
  Override('MinimapStealthMappinController','ComputeRootState',function(self,wrapped)
   if M.calmIcon(self,'root') then return CName.new('Neutral') end
   return wrapped()
  end)
 end)
 local flag
 hook('nameplate',function()
  ObserveBefore('NameplateVisualsLogicController','SetAttitudeColors',function(self)
   flag=nil
   pcall(function()
    if self.m_npcIsAggressive and M.calmUnit(self.m_cachedPuppet) then self.m_npcIsAggressive=false;flag=true end
   end)
  end)
  ObserveAfter('NameplateVisualsLogicController','SetAttitudeColors',function(self)
   if flag then pcall(function() self.m_npcIsAggressive=true end);flag=nil end
  end)
 end)
end
-- пока V не напал сам, никто из своих не остается враждебным к нему
function M.keepNeutral()
 if M.angry or M.state=='idle' or M.state=='cleanup' then return end
 local v=Game.GetPlayer()
 local list={}
 for _,u in ipairs(M.allLawUnits()) do list[#list+1]=u.n end
 for _,n in pairs(M.nearby or {}) do list[#list+1]=n end
 for _,n in ipairs(list) do
  M.forgetV(n)
  pcall(function()
   local a,b=n:GetAttitudeAgent(),v:GetAttitudeAgent()
   local k=tostring(n:GetEntityID().hash)
   local st=tostring(a:GetAttitudeTowards(b))..' | V->npc '..tostring(b:GetAttitudeTowards(a))..' group='..tostring(a:GetAttitudeGroup().value)..' targetV='..tostring(NPCPuppet.IsInCombatWithTarget(n,v))..' ours='..tostring(M.isOurLawUnit(n))..' state='..tostring(M.state)
   M.stLog=M.stLog or {}
   if M.stLog[k]~=st then M.stLog[k]=st;IH_toFile('STATUS '..k..' '..st..' record='..tostring(n:GetRecordID().value)) end
   if a:GetAttitudeTowards(b)==EAIAttitude.AIA_Hostile or b:GetAttitudeTowards(a)==EAIAttitude.AIA_Hostile then
    a:SetAttitudeTowards(b,EAIAttitude.AIA_Neutral)
    b:SetAttitudeTowards(a,EAIAttitude.AIA_Neutral)
   end
  end)
 end
end
-- копы из таранящей машины: на стороне офицеров, против бандита
function M.joinRam(n)
 local ok,err=pcall(enlistSupport,n,'Support')
 if not ok then trace('G ram crew: '..tostring(err)) end
end
local function reinforceScan()
 local center
 for _,i in ipairs(M.FOES) do
  local e=entries[i]
  if e then local b=Game.FindEntityByID(e.id);if b then center=point(b);break end end
 end
 if not center then return end
 -- 0.19.48: NPCs around V through the targeting system (every direction, not
 -- only on screen). Game.GetAllEntities, used before, does not exist, so the
 -- automatic scan never ran.
 local okA,all=pcall(function()
  local q=Game.TSQ_NPC()
  pcall(function() q.testedSet=(gameTargetingSet or TargetingSet).Complete end)
  q.maxDistance=80
  local _,parts=Game.GetTargetingSystem():GetTargetParts(Game.GetPlayer(),q)
  assert(type(parts)=='table','no target parts')
  local out,seen={},{}
  for _,part in ipairs(parts) do
   pcall(function()
    local ent=part:GetComponent():GetEntity()
    local k=readID(ent:GetEntityID())
    if not seen[k] then seen[k]=true;out[#out+1]=ent end
   end)
  end
  return out
 end)
 if not okA then
  trace('G support: auto scan unavailable ('..tostring(all)..'), manual button only')
  supportNext=1e12
  return
 end
 local found=0
 for _,n in ipairs(all) do
  if found>=3 then break end
  if isPoliceNPC(n) then
   local okD,d=pcall(function() return dist(point(n),center) end)
   if okD and d<=50 then
    local okE,joined=pcall(enlistSupport,n,'Support')
    if okE and joined then found=found+1
    elseif not okE then trace('G support error: '..tostring(joined)) end
   end
  end
 end
 if found>0 then trace('G support scan: enlisted '..found) end
end
-- =================== end SUPPORT ===================
local function dumpAI()
 pcall(function()
  local lines={}
  for _,name in ipairs({'AITargetTrackerComponent','TargetTrackingExtension','AIHumanComponent','AIControllerComponent','AIScriptedPuppet'}) do
   local ok,data=pcall(DumpType,name,true)
   lines[#lines+1]='== '..name..' ==\n'..tostring(data)
  end
  local f=assert(io.open('IconicHeist-ai.txt','w'));f:write(table.concat(lines,'\n\n'));f:close()
  trace('G ai types dumped -> IconicHeist-ai.txt')
 end)
end
-- One clean handoff to vanilla combat ~1.2s after the last NPC clears its car:
-- the exit-vehicle behavior must finish first. The sequence below is the exact
-- vanilla MaxTac activation order (psychoSquadAVSystem), retargeted for
-- NPC-vs-NPC: attitudes -> senses -> threats(with coordinates) -> HLS=Combat.
local function engageAll(t)
 escape.engaged=true
 dumpAI()
 for _,i in ipairs(M.ALL) do
  if t[i] then clearGod(t[i],M.NAME[i]) end
 end
 local foes={};for _,h in ipairs(M.FOES) do if t[h] then foes[#foes+1]=h end end
 local all={3,5}
 for _,h in ipairs(foes) do all[#all+1]=h end
 -- 1) attitudes: each side sees the other as hostile (both ways)
 for _,i in ipairs({3,5}) do
  for _,h in ipairs(foes) do
   pcall(function()
    t[i]:GetAttitudeAgent():SetAttitudeTowards(t[h]:GetAttitudeAgent(),EAIAttitude.AIA_Hostile)
    t[h]:GetAttitudeAgent():SetAttitudeTowards(t[i]:GetAttitudeAgent(),EAIAttitude.AIA_Hostile)
   end)
  end
 end
 -- Officers are ONE team: force friendly attitude both ways. Without this the
 -- melee cop read the driver as neutral/unknown and swung the baton at her at
 -- the start of the fight instead of charging the bandit.
 for _,i in ipairs({3,5}) do
  for _,j in ipairs({3,5}) do
   if i~=j then pcall(function() t[i]:GetAttitudeAgent():SetAttitudeTowards(t[j]:GetAttitudeAgent(),EAIAttitude.AIA_Friendly) end) end
  end
 end
 -- 2) senses on + 4) high-level state = Combat (MaxTac recipe)
 local okS,okH=0,0
 for _,i in ipairs(all) do
  if sensesOn(t[i]) then okS=okS+1 end
  if combatHLS(t[i]) then okH=okH+1 end
 end
 -- 3) threat with coordinates: WHO + WHERE (core of the recipe)
 local okT,nT=0,0
 for _,i in ipairs({3,5}) do
  for _,h in ipairs(foes) do
   nT=nT+2
   if injectThreat(t[i],t[h]) then okT=okT+1 end
   if injectThreat(t[h],t[i]) then okT=okT+1 end
  end
 end
 -- 5) weapons: vanilla draws its own from the combat state; one request as a nudge
 for _,i in ipairs({3,5}) do drawOwn(t[i],i==3 and 'Driver' or 'Partner');entries[i].nextDraw=age+3 end
 -- extra alert on top of the recipe (kept from earlier builds)
 for _,h in ipairs(foes) do pcall(function() t[h].reactionComponent:TriggerCombat(t[3]) end) end
 for _,i in ipairs({3,5}) do pcall(function() t[i].reactionComponent:TriggerCombat(t[4]) end) end
 -- vanilla activation chain (plan 7-point #1-#3) both ways
 for _,i in ipairs({3,5}) do
  for _,h in ipairs(foes) do
   vanillaActivate(t[i],t[h],(i==3 and 'Driver' or 'Partner')..'->'..M.NAME[h])
   vanillaActivate(t[h],t[i],M.NAME[h]..'->'..(i==3 and 'Driver' or 'Partner'))
  end
 end
 local h3,h4
 pcall(function() h3=tostring(t[3]:GetHighLevelStateFromBlackboard()) end)
 pcall(function() h4=tostring(t[4]:GetHighLevelStateFromBlackboard()) end)
 trace(string.format('G engage foes=%d senses=%d hls=%d threat=%d/%d state=%s/%s',#foes,okS,okH,okT,nT,tostring(h3),tostring(h4)))
 M.last='G: combat requested';trace(M.last)
end
-- Battle parity: top the officers up to the suspect's Level, PowerLevel, Health
-- and Armor plus offensive stats (buff only). Safe to call twice: the level
-- change re-derives Health once, the second pass (at ground start) tops it up.
local function battleParity(team)
 local stats=Game.GetStatsSystem();local bid=team[4]:GetEntityID()
 for _,i in ipairs({3,5}) do
  local id=team[i]:GetEntityID()
  local ok,why=pcall(function()
   local rep={}
   for _,tname in ipairs({'Level','PowerLevel','Armor','CritChance','CritDamage','Accuracy','ArmorPenetration'}) do
    local st=gamedataStatType[tname]
    if st then
     local bv,ov=stats:GetStatValue(bid,st),stats:GetStatValue(id,st)
     if type(bv)=='number' and type(ov)=='number' and bv-ov>0 then
      stats:AddModifier(id,statMod(st,gameStatModifierType.Additive,bv-ov))
      local now=stats:GetStatValue(id,st)
      if type(now)=='number' and now<bv-0.5 then
       pcall(function()stats:AddSavedModifier(id,statMod(st,gameStatModifierType.Additive,bv-now))end)
       now=stats:GetStatValue(id,st)
      end
      rep[#rep+1]=string.format('%s %.0f->%.0f/%.0f',tname,ov,now or -1,bv)
     end
    end
   end
   local pools=Game.GetStatPoolsSystem()
   poolFull(team[i],nil,i==3 and 'Driver' or 'Partner')
   trace(string.format('G parity %s %s',i==3 and 'Driver' or 'Partner',table.concat(rep,' | ')))
  end)
  if not ok then trace('G parity failed '..i..' '..tostring(why)) end
  scaleArsenal(team[i],i==3 and 'Driver' or 'Partner')
 end
end
-- The engine realizes only part of each additive Health modifier at first, so
-- parity is topped up every tick until the officer really reads the bandit's value.
local function convergeParity(team)
 local stats=Game.GetStatsSystem();local bid=team[4]:GetEntityID()
 local pending=false
 for _,i in ipairs({3,5}) do
  local id=team[i]:GetEntityID()
  local ok=pcall(function()
   local st=nil -- здоровье офицеров не тянется за бандитом
   if not st then poolFull(team[i],nil,i==3 and 'Driver' or 'Partner');return end
   local bv,ov=stats:GetStatValue(bid,st),stats:GetStatValue(id,st)
   if type(bv)=='number' and type(ov)=='number' and bv-ov>0.5 then
    pending=true
    stats:AddModifier(id,statMod(st,gameStatModifierType.Additive,bv-ov))
    local now=stats:GetStatValue(id,st)
    if type(now)=='number' and now<bv-0.5 then
     pcall(function()stats:AddSavedModifier(id,statMod(st,gameStatModifierType.Additive,bv-now))end)
    end
    trace(string.format('G top-up %s %.0f->%.0f/%.0f',i==3 and 'Driver' or 'Partner',ov,stats:GetStatValue(id,st),bv))
   end
   poolFull(team[i],nil,i==3 and 'Driver' or 'Partner')
  end)
  if not ok then trace('G top-up failed '..i) end
 end
 if not pending then
  if not escape.parityOK then escape.parityOK=true;trace('G parity settled') end
 else
  escape.topups=(escape.topups or 0)+1
  if escape.topups>60 then escape.parityOK=true;trace('G parity top-up capped') end
 end
end
-- Single weak suspect per user request: at most ONE health segment on the
-- bar. Max Health is capped DOWN to HEALTH_CAP (Additive modifier), then the
-- pool is topped to full. Officers keep their own health (parity is buff-only
-- and never raises anyone to this cap).
local HEALTH_CAP=200
-- Officers get a solid protection floor: their records start at low level
-- values and the (buff-only) parity no longer tops them up to a weak suspect.
local HEALTH_FLOOR=1000
local function officerFloor(team)
 local stats=Game.GetStatsSystem()
 for _,i in ipairs({3,5}) do
  local n=team[i]
  if n then
   local id=n:GetEntityID()
   local ok,why=pcall(function()
    local st=gamedataStatType.Health
    local hv=stats:GetStatValue(id,st)
    if type(hv)=='number' and hv<HEALTH_FLOOR then
     stats:AddModifier(id,statMod(st,gameStatModifierType.Additive,HEALTH_FLOOR-hv))
    end
    poolFull(n,HEALTH_FLOOR,i==3 and 'Driver' or 'Partner')
   end)
   local now
   pcall(function() now=stats:GetStatValue(id,gamedataStatType.Health) end)
   trace('G officer floor '..(i==3 and 'Driver' or 'Partner')..' -> '..HEALTH_FLOOR..' hp stat='..tostring(now)..' '..(ok and 'ok' or tostring(why)))
  end
 end
end
local function weakSuspect(team)
 local stats=Game.GetStatsSystem()
 for _,i in ipairs(M.FOES) do
  local n=team[i]
  if n then
   local id=n:GetEntityID()
   local ok,why=pcall(function()
    local st=gamedataStatType.Health
    local hv=stats:GetStatValue(id,st)
    if type(hv)=='number' and hv>HEALTH_CAP then
     stats:AddModifier(id,statMod(st,gameStatModifierType.Additive,HEALTH_CAP-hv))
    end
    poolFull(n,HEALTH_CAP,M.NAME[i])
   end)
   local now
   pcall(function() now=stats:GetStatValue(id,gamedataStatType.Health) end)
   trace('G weak suspect '..i..' -> '..HEALTH_CAP..' hp stat='..tostring(now)..' '..(ok and 'ok' or tostring(why)))
  end
 end
end
-- The engine realizes only part of each additive Health modifier at first -
-- the same for the DOWN cap as for the parity buff. The suspect's Max Health
-- is re-capped (HEALTH_CAP=200, one segment) and the pool re-pinned every
-- tick until the READ-BACK really says so; the officer floor (HEALTH_FLOOR)
-- is held the same way. Bounded to 60 corrections per battle (endless saved
-- modifiers would pile up on a misbehaving engine); it stops early on success.
local capTicks=0
local function convergeCap(team)
 if capTicks>=60 then return end
 local stats=Game.GetStatsSystem()
 local function hold(i,target,dir,label)
  local n=team[i]
  if not n then return end
  local ok=pcall(function()
   local st=gamedataStatType.Health
   local id=n:GetEntityID()
   local cur=stats:GetStatValue(id,st)
   if type(cur)=='number' and ((dir<0 and cur>target+0.5) or (dir>0 and cur<target-0.5)) then
    capTicks=capTicks+1
    stats:AddModifier(id,statMod(st,gameStatModifierType.Additive,target-cur))
    local now=stats:GetStatValue(id,st)
    if type(now)=='number' and ((dir<0 and now>target+0.5) or (dir>0 and now<target-0.5)) then
     pcall(function()stats:AddSavedModifier(id,statMod(st,gameStatModifierType.Additive,target-now))end)
     now=stats:GetStatValue(id,st)
    end
    trace(string.format('G cap %s %.0f->%.0f/%.0f',label,cur,tonumber(now) or -1,target))
   end
   local hp
   pcall(function() hp=Game.GetStatPoolsSystem():GetStatPoolValue(id,gamedataStatPoolType.Health,false) end)
   if dir>0 or type(hp)~='number' or hp>target then poolFull(n,target,label) end
  end)
  if not ok then trace('G cap failed '..tostring(i)) end
 end
 hold(3,HEALTH_FLOOR,1,'Driver');hold(5,HEALTH_FLOOR,1,'Partner')
end
-- бандиту много здоровья, чтобы перестрелка длилась дольше. Пул доливается
-- только пока поднимается максимум, дальше он не лечится.
M.SUSPECT_HEALTH=3000 -- каждому бандиту
M.PSYCHO_HEALTH=6000 -- киберпсиху
function M.toughSuspect(team,i)
 if not i then for _,h in ipairs(M.FOES) do M.toughSuspect(team,h) end;return end
 local n,e=team[i],entries[i]
 if not n or not e or e.toughDone or able(n)~=true then return end
 e.toughTries=(e.toughTries or 0)+1
 if e.toughTries>30 then e.toughDone=true;return end
 local health=e.psycho and M.PSYCHO_HEALTH or M.fourBandits and 8000 or M.SUSPECT_HEALTH
 pcall(function()
  local stats=Game.GetStatsSystem();local id=n:GetEntityID();local st=gamedataStatType.Health
  local cur=stats:GetStatValue(id,st)
  if type(cur)~='number' then return end
  if cur<health-.5 then
   stats:AddModifier(id,statMod(st,gameStatModifierType.Additive,health-cur))
   poolFull(n,health,'Suspect')
  else
   poolFull(n,cur,'Suspect');e.toughDone=true
   trace('G tough suspect hp='..math.floor(cur))
  end
 end)
end
local function beginGround()
 local team=fieldTeam();local jobs={}
 M.holdCrew(team,false) -- финальная точка: можно выходить
 -- 0.19.48: fresh battle state. These kept values from the previous scene
 -- while the clock restarted, so later battles lost the target watchdog and
 -- the 4-officer support limit stayed used up for the whole session.
 supportList,supportNext,targetNext={},0,0
 trace('G loot ready: '..#implantPool({'','Legendary','MK5'},true)..' implant records')
 -- Armed exit (MaxTac style): pistol into inventory and drawn BEFORE the
 -- unmount, so the officers step out with guns ready, not fists.
 for _,i in ipairs({3,5}) do givePistol(team[i],i==3 and 'Driver' or 'Partner') end
 for i=3,8 do
  if team[i] then gearCheck(team[i],M.NAME[i]);clearGod(team[i],M.NAME[i]) end
 end
 -- 0.19.45: the implant + chip are given to the CORPSE at death (the 0.19.43
 -- pre-death give to the live NPC was a dead end - a live NPC's inventory
 -- does NOT flow into the corpse loot container, so nothing dropped). The
 -- iconic marker works from the corpse give (proven in 0.19.38) as long as
 -- the record itself is iconic and unmutated (both fixed in 0.19.43-44).
 M.implantGiven=false
 officerFloor(team)
 battleParity(team)
 M.toughSuspect(team)
 capTicks=0
 for _,i in ipairs({3,5}) do drawOwn(team[i],i==3 and 'Driver' or 'Partner',true);entries[i].nextDraw=age+3;entries[i].draws=0 end
 for i=3,8 do
  if team[i] then
   local car=assert(lookup(entries[M.CAR[i]]))
   local slot=M.SLOT[i]
   local okSeat,now=pcall(slotName,car,team[i])
   if okSeat then slot=now else trace('G already out of the car: '..i) end
   if okSeat then
   local cmd=assert(NewObject('AIUnmountCommand'),'AIUnmountCommand unavailable')
   local data=MountEventData.new();data.mountParentEntityId=car:GetEntityID();data.slotName=slot;data.isInstant=false
   cmd.mountData=data;jobs[i]=assert(cmd:Copy())
   end
  end
 end
 -- 0.19.38: the chase guard held everyone neutral in the cars - restore the
 -- battle hostility per-pair BEFORE the exits (the ground kicks re-apply it
 -- too, but the ground phase begins here).
 pcall(function()
  local function foe(a,b)
   if a and b then
    a:GetAttitudeAgent():SetAttitudeTowards(b:GetAttitudeAgent(),EAIAttitude.AIA_Hostile)
    b:GetAttitudeAgent():SetAttitudeTowards(a:GetAttitudeAgent(),EAIAttitude.AIA_Hostile)
   end
  end
  for _,h in ipairs(M.FOES) do foe(team[3],team[h]);foe(team[5],team[h]) end
  -- 0.19.48: the two officers are one team. They were set hostile to each
  -- other here until engageAll ran, which let the baton cop swing at her.
  if team[3] and team[5] then
   team[3]:GetAttitudeAgent():SetAttitudeTowards(team[5]:GetAttitudeAgent(),EAIAttitude.AIA_Friendly)
   team[5]:GetAttitudeAgent():SetAttitudeTowards(team[3]:GetAttitudeAgent(),EAIAttitude.AIA_Friendly)
  end
  trace('G battle hostility restored')
 end)
 for i=3,8 do if team[i] then M.dropMounts(team[i]) end end
 M.mounts={}
 for i=1,2 do
  local v=lookup(entries[i])
  if v then pcall(function() v:TurnEngineOn(false) end) end
 end
 M.exitInfo=nil;signal(false);farTime=0;state('exit','G dismount');local exits=0;for _ in pairs(jobs) do exits=exits+1 end;M.last='G: waiting for '..exits..' exits';trace('G EXIT requested')
 for _,i in ipairs({4,5,3,6,7,8}) do
  if jobs[i] then assert(team[i]:GetAIControllerComponent():SendCommand(jobs[i])~=false,'exit rejected '..i) end
 end
end
local function separation(e,gap,dt)
 if gap<=75 then
  if e.behind then trace('G gap recovered') end
  if e.quiet then signal(true) end
  e.behind=nil;e.quiet=nil;return
 end
 if not e.behind then trace('G gap grace') end
 e.behind=(e.behind or 0)+dt
 if e.behind>=12 and not e.quiet then
  e.quiet=true;pcall(cue,0);signal(false);trace('G gap hold - follow retained')
 end
end
-- After the shootout the surviving officers walk back into the NCPD car and
-- leave in traffic (vanilla vehicle AI): walk-in mounts first, then one
-- JoinTraffic command once the driver seat is actually filled.
local departAt,departTry=0,0
local function mountSeat(npc,car,right)
 local cmd=assert(NewObject('AIMountCommand')); local data=MountEventData.new()
 data.mountParentEntityId=car:GetEntityID(); data.isInstant=false
 -- ignoreHLS=true: the walk-in mount must work the moment the fight ends,
 -- even if Combat HLS needs one more tick to relax.
 data.setEntityVisibleWhenMountFinish=true; data.ignoreHLS=true
 local opts=assert(NewObject('handle:gameMountEventOptions'))
 opts.entityID=car:GetEntityID(); opts.alive=true; opts.occupiedByNeutral=true
 data.mountEventOptions=opts; data.slotName=right and 'seat_front_right' or 'seat_front_left'; cmd.mountData=data
 assert(npc:GetAIControllerComponent():SendCommand(assert(cmd:Copy()))~=false,'mount rejected')
end
-- Combat OFF - the exact reverse of the activation above, mirroring the
-- vanilla AIActionHelper.ClearCommandCombatTarget (aiActionHelper.swift:244):
-- drop the threat persistence, null the CommandCombatTarget / CombatTarget
-- behavior arguments (vanilla writes ToVariant(null) for 'CombatTarget' in
-- targetTrackingComponent.swift:514) and clear the threat tracker. Without
-- this the officers keep Combat HLS and the seat mount (ignoreHLS respects
-- HLS) is refused forever - they never get back into the patrol car.
local function combatDeactivate(npc,tgt,label,friendly)
 if not npc or able(npc)==false then return end
 local ok,why=pcall(function()
  if tgt then
   pcall(function()
    local src=TweakDB:GetRecord('AIThreatPersistenceSource.CommandInjectCombatTarget')
    if src and src.EnumValue then TargetTrackingExtension.SetThreatPersistence(npc,tgt,false,src:EnumValue()) end
   end)
  end
  -- 0.19.36: the raw nil clears are gone - SetBehaviorArgument is a native and
  -- a nil Variant through it is the second suspected crash right after the
  -- bandit dies ('G clear' runs on every crew member incl. the dead suspect).
  -- Vanilla lets IsCommandCombatTargetValid drop dead targets on its own; the
  -- attitude change + threat clears above already end the fight.
  pcall(function() npc:GetTargetTrackerComponent():ClearThreats() end)
  if tgt and friendly then
   pcall(function() npc:GetAttitudeAgent():SetAttitudeTowards(tgt:GetAttitudeAgent(),EAIAttitude.AIA_Friendly) end)
  end
 end)
 trace('G clear '..tostring(label)..' '..(ok and 'ok' or ('ERR '..tostring(why))))
end
local function departPolice()
 local car=lookup(entries[1])
 if not car then trace('G depart: no NCPD car');return end
 local d,p=lookup(entries[3]),lookup(entries[5])
 local dOK,pOK=d and able(d)==true,p and able(p)==true
 if not (dOK or pOK) then trace('G depart: no officers to leave');return end
 -- Both walk back to their seats; if the driver is down, the partner takes
 -- the wheel so the car can actually leave.
 if dOK then pcall(mountSeat,d,car,false) end
 if pOK then pcall(mountSeat,p,car,not dOK) end
 departAt=age+7;departTry=0
 M.last='G: officers returning to the car';trace('G depart: mounts sent '..(dOK and 'D' or '')..(pOK and 'P' or ''))
end
local function departTick()
 if departAt<=0 or age<departAt then return end
 local car=lookup(entries[1])
 if not car then departAt=0;return end
 local wheel=false
 for _,i in ipairs({3,5}) do
  local n=lookup(entries[i])
  if n and able(n)==true then
   local ok,s=pcall(slotName,car,n)
   if ok and s=='seat_front_left' then wheel=true end
  end
 end
 if not wheel then
  departTry=departTry+1
  if departTry>6 then departAt=0;trace('G depart: no driver seated - stay') else departAt=age+4 end
  return
 end
 local ok,err=pcall(function()
  local cmd=assert(NewObject('handle:AIVehicleJoinTrafficCommand'));cmd.needDriver=true;cmd.useKinematic=false
  local ev=assert(NewObject('handle:AINPCCommandEvent'));ev.command=cmd
  assert(car:QueueEvent(ev)~=false,'rejected')
 end)
 departAt=0
 trace('G depart: NCPD car leaving ('..tostring(ok or err)..')')
 M.last='G: NCPD car departed'
end
local function nearbyEnd(dt)
 departTick()
 local p=point(Game.GetPlayer())
 for _,e in ipairs(entries) do
  local obj=lookup(e)
  if obj and dist(p,point(obj))<=900 then farTime=0;return end
 end
 farTime=farTime+dt
 if farTime>=90 then M.cleanup('scene distant') end
end
-- === POST-BATTLE (0.19.63): officers stay on scene. The woman (driver, slot 3)
-- stands with arms crossed, the man (partner, slot 5) holds an Ajax rifle.
-- The pose is played through a workspot device (exEntitySpawner.Spawn +
-- WorkspotSystem:PlayInDeviceSimple).
M.pose={
 ent='base\\policechase\\arms.ent', -- женщина: руки скрещены
 comp='policechase_arms',
 anim=''                              -- пусто: workspot сам проигрывает свою анимацию
}
local poseID,poseBusy,poseTries,poseDev=nil,false,0,nil
local function poseStart()
 local cop=lookup(entries[3]) -- Driver = the woman
 if not cop or able(cop)~=true then return end
 if M.pose.ent=='' then trace('pose: off (M.pose.ent пуст)');M.last='G: офицер стоит (нет файла позы)';return end
 if exEntitySpawner==nil then trace('pose: exEntitySpawner недоступен');return end
 M.poseAt=os.clock();M.poseCalm={};M.poseHP={};M.poseAmmo=nil
 local ok,err=pcall(function()
  local t=cop:GetWorldTransform()
  local a=cop:GetWorldOrientation():ToEulerAngles();a.yaw=a.yaw+180
  t:SetOrientationEuler(EulerAngles.new(0,0,a.yaw))
  poseID=exEntitySpawner.Spawn(M.pose.ent,t,'')
  poseBusy=true;poseTries=0
 end)
 trace('pose: spawn '..tostring(ok or err))
end
-- мгновенный выход из анимации: один StopInDevice играет плавный выход
-- несколько секунд, поэтому сначала жёсткие остановки
function M.freeFromWorkspot(n)
 if not n then return end
 local ws=Game.GetWorkspotSystem()
 pcall(function() ws:StopNpcInWorkspot(n) end)
 pcall(function() ws:SendFastExitSignal(n,Vector3.new(0,0,0),false,false,true) end)
 pcall(function() ws:StopInDevice(n) end)
end
local function poseStop()
 if M.poses and not M.keepPoses then
  if M.poses.playing('partner') then M.swapPartner=true;M.freeAt=os.clock()+1.2 end
  M.poses.stopAll();M.posesAt=os.clock()+8
 end
 local cop
 pcall(function() cop=lookup(entries[3]) end)
 local dev=poseDev
 if not dev and poseID then pcall(function() dev=Game.FindEntityByID(poseID) end) end
 if poseDev and cop then
  M.freeFromWorkspot(cop)
  -- перенос в ту же точку окончательно сбрасывает позу
  pcall(function() Game.GetTeleportationFacility():Teleport(cop,cop:GetWorldPosition(),cop:GetWorldOrientation():ToEulerAngles()) end)
  M.freeAt=os.clock()+1.2 -- боевые команды только после выхода из позы
  M.swap=true -- после позы она не видит целей: заменим на свежую копию
  -- устройство убираем позже: мгновенное удаление подвешивает выход
  M.oldDev={dev=dev,at=os.clock()+3}
 elseif dev then
  pcall(function() exEntitySpawner.Despawn(dev);dev:Dispose() end)
 end
 poseDev=nil;poseBusy=false;poseID=nil
end
-- та же запись и внешность на том же месте, но без следов анимации
function M.swapDriver(slot)
 slot=slot or 3
 local ok,why=pcall(function()
  local e=assert(entries[slot],'no officer')
  local old=assert(lookup(e),'driver gone')
  assert(able(old)==true,'driver down')
  local t=old:GetWorldTransform()
  local spec=DynamicEntitySpec.new()
  spec.persistState=false;spec.persistSpawn=false;spec.alwaysSpawned=true;spec.spawnInView=true
  spec.recordID=e.record;spec.position=t.Position:ToVector4();spec.orientation=t.Orientation
  pcall(function() spec.appearanceName=old:GetCurrentAppearanceName() end)
  local sys=Game.GetDynamicEntitySystem()
  local id=assert(sys:CreateEntity(spec),'create rejected')
  if e.dynamic then sys:DeleteEntity(e.id) else exEntitySpawner.Despawn(old) end
  e.id=id;e.key=key(id);e.dynamic=true
  if M.hp then M.hp[slot]=nil end
  M.armTry=nil
  M.syncRegistry(true)
 end)
 trace('G swap driver '..(ok and 'ok' or tostring(why)))
end
-- напарник (дубинка) - планшет, один из копов тарана - сигарета
M.posesAt=0
function M.posesTick()
 if M.state=='idle' then M.poses.reset();return end
 local wanted={}
 local ok=M.state=='aftermath' and not M.angry and os.clock()>=M.posesAt
 if ok then
  local e=entries[5]
  if e then wanted.partner={id=e.id,ent='base\\policechase\\tablet.ent',comp='policechase_tablet'} end
  local c=M.ram.standing(1)
  if c then wanted.ram={id=c,ent='base\\policechase\\smoke.ent',comp='policechase_smoke'} end
 end
 M.poses.tick(wanted)
 M.ram.posing(1,M.poses.playing('ram'))
end
function M.dropOldDevice()
 local o=M.oldDev
 if not o or os.clock()<o.at then return end
 M.oldDev=nil
 pcall(function() exEntitySpawner.Despawn(o.dev);o.dev:Dispose() end)
end
-- перед боем: офицеры больше не в спокойной сцене
function M.dropRifle() M.rifle=nil end
-- пока офицеры стоят на месте: что заставляет его бросить это занятие
-- снять «патрулируй на месте» после боя: пока команда идёт, офицер не атакует
function M.releaseHold(target)
 for _,h in ipairs(M.holds or {}) do
  local ok,why=pcall(function()
   local ai=h.n:GetAIControllerComponent()
   local a=pcall(function() ai:StopExecutingCommand(h.cmd,true) end)
   local b=pcall(function() ai:CancelCommand(h.cmd) end)
   if target then h.n:GetStanceScanner():SetGuardArea(target:GetWorldPosition()) end
   trace('G hold released stop='..tostring(a)..' cancel='..tostring(b))
  end)
  if not ok then trace('G hold release ERR '..tostring(why)) end
 end
 M.holds={}
end
function M.poseThreat()
 if M.angry then return 'angry' end
 for _,i in ipairs({5,3}) do
  local n
  pcall(function() n=lookup(entries[i]) end)
  if n and able(n)==true then
   local hot=false
   pcall(function() hot=n:IsPuppetInCombat()==true end)
   if not hot then pcall(function() hot=tostring(n:GetHighLevelStateFromBlackboard()):find('Combat')~=nil end) end
   if not hot then M.poseCalm[i]=true elseif M.poseCalm[i] then return 'combat' end
  end
 end
end
function M.poseBreak(why,attacker)
 local cop,driver
 pcall(function() cop=lookup(entries[5]) end)
 pcall(function() driver=lookup(entries[3]) end)
 poseStop()
 pcall(M.releaseHold,attacker)
 pcall(trace,'pose: break - '..why)
 M.last='G: офицеры насторожились'
 if M.angry then return end -- M.anger уже всё делает сам
 -- стрельба Ви рядом или бой Ви с другими врагами НЕ делают офицеров враждебными;
 -- враждебность к Ви включается только от прямой атаки/скрипта по ним или кражи особого лута
 if attacker and not pcall(function()
  assert(not M.isOurLawUnit(attacker))
 end) then attacker=nil end
 M.dropRifle()
 M.armTry=nil;M.alertUntil=os.clock()+15 -- пока оружия нет, повторяем
 if M.freeAt and os.clock()<M.freeAt then M.foe=attacker;return end
 for _,pair in ipairs({{cop,'Partner'},{driver,'Driver'}}) do
  local n,label=pair[1],pair[2]
  if n and able(n)==true then
   pcall(M.arm,n,label)
   if attacker then
    pcall(sensesOn,n);pcall(injectThreat,n,attacker);pcall(combatHLS,n)
    pcall(vanillaActivate,n,attacker,label..'->attacker')
   end
  end
 end
end
local function poseTick()
 M.dropOldDevice()
 if M.state~='aftermath' then if poseDev or poseBusy then poseStop() end;return end
 if not (poseDev or poseBusy) then return end
 local why=M.poseThreat()
 if why then M.poseBreak(why);return end
 if not poseBusy then return end
 poseTries=poseTries+1
 if poseTries>240 then poseBusy=false;poseID=nil;trace('pose: устройство не появилось');M.last='G: устройство позы не появилось';return end
 local dev=poseID and Game.FindEntityByID(poseID) or nil
 if not dev then return end
 local cop=lookup(entries[3])
 local ok,err=pcall(function()
  -- 0.19.37: holstered before seating - the baton must not merge with the
  -- tablet in the workspot (user report). Same call as mountWeapon's slot
  -- clear: RemoveItemFromSlot(npc, 'AttachmentSlots.WeaponRight', true, false, true).
  pcall(function()
   Game.GetTransactionSystem():RemoveItemFromSlot(cop,TweakDBID.new('AttachmentSlots.WeaponRight'),true,false,true)
  end)
  Game.GetWorkspotSystem():PlayInDeviceSimple(dev,cop,false,M.pose.comp,CName.new('AMM_WORKSPOT'),nil,0,1,nil)
  if M.pose.anim~='' then Game.GetWorkspotSystem():SendJumpToAnimEnt(cop,M.pose.anim,true) end
 end)
 -- 0.19.36: keep retrying while the entity warms up (0.19.36: 'parameter 1
 -- must be handle:gameObject' - the device was not ready / wrong class)
 if not ok then trace('pose: руки retry '..tostring(err));return end
 poseBusy=false;poseDev=dev
 trace('pose: руки ok')
 M.last='G: офицер стоит, скрестив руки'
end
function M.poseWatch()
 local now=os.clock()
 if M.state~='aftermath' then M.poseRestarts=0;M.poseCheck=nil;return end
 if M.angry or now<(M.poseCheck or 0) then return end
 M.poseCheck=now+2
 local cop=entries[3] and lookup(entries[3])
 if not cop or able(cop)~=true then return end
 local inside=false
 pcall(function() inside=Game.GetWorkspotSystem():IsActorInWorkspot(cop)==true end)
 if inside or poseBusy then M.poseLost=nil;return end
 M.poseLost=M.poseLost or now
 if now-M.poseLost<5 or (M.poseRestarts or 0)>=6 then return end
 local hot=false
 pcall(function() hot=cop:IsPuppetInCombat()==true or Game.GetPlayer():IsInCombat()==true end)
 if hot then return end
 M.poseLost=nil;M.poseRestarts=(M.poseRestarts or 0)+1
 trace('pose: not in workspot, start again #'..M.poseRestarts)
 M.keepPoses=true;poseStop();M.keepPoses=nil;poseStart() -- позы других не трогаем
end
local function postBattle()
 -- the officers do NOT leave; they hold the scene
 local cop,w=lookup(entries[5]),lookup(entries[3])
 -- 0.19.39 (user request): the officers regenerate to full health once the
 -- battle is over - both the Health stat max and the engine health pool.
 pcall(function()
  local stats=Game.GetStatsSystem()
  for _,spec in ipairs({{w,'Driver'},{cop,'Partner'}}) do
   local n,lab=spec[1],spec[2]
   if n and able(n)==true then
    local id=n:GetEntityID()
    local max=stats:GetStatValue(id,gamedataStatType.Health)
    if type(max)=='number' and max>0 then
     poolFull(n,max,lab)
     trace('G heal '..lab..' -> '..math.floor(max)..' hp')
    end
   end
  end
 end)
 local function hold(n,at)
  pcall(function() n:GetStanceScanner():SetGuardArea(at or n:GetWorldPosition()) end)
  pcall(function()
   local cmd=assert(NewObject('handle:AIHoldPositionCommand'))
   cmd.duration=600
   assert(n:GetAIControllerComponent():SendCommand(cmd)~=false,'rejected')
   M.holds=M.holds or {};M.holds[#M.holds+1]={n=n,cmd=cmd}
  end)
 end
 M.holds={}
 -- оба остаются на месте с автоматами (через секунду, после выхода из боя)
 M.rifle={}
 for i,n in pairs({[3]=w,[5]=cop}) do
  if n and able(n)==true then
   pcall(function() Game.GetTransactionSystem():RemoveItemFromSlot(n,TweakDBID.new('AttachmentSlots.WeaponRight'),true,false,true) end)
  end
 end
 M.freeAt,M.foe,M.swap=nil,nil,nil
 M.posesAt=os.clock()+1.5;M.poses.reset()
 poseStart()
 trace('G post: officers stay on scene')
 M.last='G: полиция остаётся на месте'
end
-- копы / бойцы Militech нападают на V за прямую агрессию по ним или за особый лут бандита
-- ===== 0.20.4: погоня Arasaka - бандиты и психа нейтральны к игроку =====
-- Арасака (3,5) атакует V, только если V стреляет по ним или берёт лут с психа (M.anger, как у полиции).
-- Водитель (4) и психа (6) не атакуют V, пока V не ударил водителя или психа.
-- Водитель и психа - союзники. На финальной точке психа атакует офицеров и остальных бандитов, кроме водителя.
M.banditAngry=false
do
local function bEnt(i)
  local e=entries[i]
  if not e then return nil end
  local ok,n=pcall(function() return Game.FindEntityByID(e.id) end)
  if not ok or not n or able(n)==false then return nil end
  return n
end
local function bAtt(a,b,v)
  if not a or not b then return end
  pcall(function() a:GetAttitudeAgent():SetAttitudeTowards(b:GetAttitudeAgent(),v) end)
end
function M.banditRules()
  if not M.arasakaEvent or M.angry then return end
  local p=Game.GetPlayer()
  local d,ps=bEnt(4),bEnt(6)
  local vs=M.banditAngry and EAIAttitude.AIA_Hostile or EAIAttitude.AIA_Neutral
  if d then bAtt(d,p,vs);bAtt(p,d,vs) end
  if ps then bAtt(ps,p,vs);bAtt(p,ps,vs) end
  if d and ps then bAtt(d,ps,EAIAttitude.AIA_Friendly);bAtt(ps,d,EAIAttitude.AIA_Friendly) end
  for _,i in ipairs({3,5}) do
    local o=bEnt(i)
    if o then bAtt(o,p,EAIAttitude.AIA_Neutral);bAtt(p,o,EAIAttitude.AIA_Neutral) end
  end
  -- финальная точка: психа атакует всех, кроме водителя
  if ps and M.state=='ground' then
    for _,i in ipairs({3,5,7,8}) do
      local o=bEnt(i)
      if o then bAtt(ps,o,EAIAttitude.AIA_Hostile) end
    end
  end
end
function M.banditHit(npc,evt)
  if not M.arasakaEvent or M.angry or M.banditAngry then return end
  local who=evt and evt.attackData and evt.attackData:GetInstigator() or nil
  if not who or not who:IsPlayer() then return end
  local k=tostring(npc:GetEntityID().hash)
  local d,ps=entries[4],entries[6]
  if not ((d and d.key==k) or (ps and ps.key==k)) then return end
  M.banditAngry=true
  log('bandit hit by V: driver or psycho - fight starts')
  local p=Game.GetPlayer()
  for _,i in ipairs({4,6}) do
    local n=bEnt(i)
    if n then
      pcall(sensesOn,n);pcall(injectThreat,n,p);pcall(combatHLS,n)
      if i==6 then pcall(clearGod,n,'Psycho') end
    end
  end
  M.banditRules()
end
function M.banditTick()
  if M.angry or not M.arasakaEvent then return end
  local now=os.clock()
  if M.banditAt and now<M.banditAt then return end
  M.banditAt=now+1
  M.banditRules()
end
M.bEnt=bEnt
end

function M.anger(why)
 local p=Game.GetPlayer()
 local first=not M.angry
 M.angry=true;M.angerAt=os.clock()+4
 M.syncRegistry(true)
 pcall(M.dropRifle)
 if first then
  M.armTry,M.angryWatch=nil,nil
  -- запускаем штатную систему розыска (звезда розыска как при обычном нападении на правоохранителей)
  -- погоня Arasaka - не полиция: вызова NCPD (розыск) не делаем (0.20.5)
  if not M.arasakaEvent then pcall(function() PreventionSystem.CrimeWitnessRequestToPreventionSystem(p:GetGame(),p:GetWorldPosition()) end) end
 end
 pcall(poseStop)
 pcall(M.releaseHold,p)
 if M.freeAt and os.clock()<M.freeAt then
  M.angerAt=M.freeAt;M.armTry=nil
  if first then log('police angry at V: '..tostring(why)) end
  return
 end
 for _,unit in ipairs(M.allLawUnits()) do
  local n,label=unit.n,unit.label
  local fighting=false
  if n and not first then
   pcall(function() fighting=n:IsPuppetInCombat()==true and isArmed(n)==true end)
   trace('G angry '..label..' fighting='..tostring(fighting)..' armed='..tostring(isArmed(n)))
  end
  -- уже воюет: не перезапускать бой каждые 4 секунды
  if n and able(n)==true and not fighting then
   pcall(function()
    n:GetAttitudeAgent():SetAttitudeTowards(p:GetAttitudeAgent(),EAIAttitude.AIA_Hostile)
    p:GetAttitudeAgent():SetAttitudeTowards(n:GetAttitudeAgent(),EAIAttitude.AIA_Hostile)
   end)
   M.turned=M.turned or {}
   local hash=tostring(n:GetEntityID().hash)
   if first or not M.turned[hash] then
    M.turned[hash]=true
    local function step(name,fn)
     local ok,why2=pcall(fn)
     if not ok then trace('G hostile '..label..' '..name..' ERR '..tostring(why2)) end
    end
    step('role',function() local c=n:GetAIControllerComponent();c:SetAIRole(AIRole.new());c:OnAttach() end)
    step('group',function() n:GetAttitudeAgent():SetAttitudeGroup(CName.new('Hostile'));n:GetAttitudeAgent():SetAttitudeTowards(p:GetAttitudeAgent(),EAIAttitude.AIA_Hostile) end)
    step('preset',function() n.reactionComponent:SetReactionPreset(TweakDBInterface.GetReactionPresetRecord(TweakDBID.new('ReactionPresets.Ganger_Aggressive'))) end)
    trace('G hostile '..label..' applied')
   end
   pcall(clearGod,n,label);pcall(sensesOn,n);pcall(injectThreat,n,p);pcall(combatHLS,n)
   pcall(function() n.reactionComponent:TriggerCombat(p) end)
   pcall(vanillaActivate,n,p,label..'->V')
   pcall(M.arm,n,label)
  end
 end
 if first then log('police angry at V: '..tostring(why)) end
end
function M.copNear()
 local p=point(Game.GetPlayer())
 for _,unit in ipairs(M.allLawUnits()) do
  local n=unit.n
  if n and able(n)==true and dist(p,point(n))<60 then return true end
 end
 return false
end
-- пока полиция зла на V: оружие в руки, а напарник, застывший вдали, бежит к V
function M.angryTick()
 local p=Game.GetPlayer();local me=point(p)
 M.angryWatch=M.angryWatch or {}
 local now=os.clock()
 for idx,unit in ipairs(M.allLawUnits()) do
  local n,label=unit.n,unit.label
  if n and able(n)==true then
   local q=point(n);local d=dist(me,q)
   if d<60 then
    M.arm(n,label)
    local w=M.angryWatch[idx] or {pos=q,since=now,cool=0};M.angryWatch[idx]=w
    if now>=(w.aim or 0) then
     w.aim=now+1
     pcall(function() n:GetAttitudeAgent():SetAttitudeTowards(p:GetAttitudeAgent(),EAIAttitude.AIA_Hostile) end)
     pcall(sensesOn,n);pcall(injectThreat,n,p)
    end
    if dist(w.pos,q)>.6 then w.pos,w.since=q,now end
    local melee=M.meleeRec and n:GetRecordID()==TweakDBID.new(M.meleeRec)
    if melee and d>2.5 and now-w.since>=2.5 and now>=w.cool then
     w.cool=now+4
     local ok,err=M.extras.move(n,p,1.5)
     trace('G angry '..label..' move to V '..tostring(ok or err))
    end
   end
  end
 end
end
function M.sceneTick()
 if M.freeAt then
  if os.clock()<M.freeAt then return end
  if M.swap or M.swapPartner then
   if M.swap then M.swapDriver(3) end
   if M.swapPartner then M.swapDriver(5) end
   M.swap,M.swapPartner=nil,nil
   M.freeAt=os.clock()+1;M.angerAt=M.freeAt -- ждём появления копии
   return
  end
  M.freeAt=nil
  local foe=M.foe;M.foe=nil
  if foe and not M.angry then
   for _,i in ipairs({3,5}) do
    local n=entries[i] and lookup(entries[i])
    if n and able(n)==true then
     pcall(sensesOn,n);pcall(injectThreat,n,foe);pcall(combatHLS,n)
     pcall(vanillaActivate,n,foe,(i==3 and 'Driver' or 'Partner')..'->attacker')
    end
   end
  end
 end
 M.safe('bandits',M.banditTick)
 if M.angry then
  M.safe('angry',M.angryTick)
  if os.clock()>=M.angerAt and M.copNear() then M.anger() end
  return
 end
 -- напарник бросил планшет из-за бандита: пока оружия нет, повторяем
 if M.alertUntil and os.clock()<M.alertUntil then
  for _,i in ipairs({3,5}) do
   local n=entries[i] and lookup(entries[i])
   if n and able(n)==true then pcall(M.arm,n,i==3 and 'Driver' or 'Partner') end
  end
 end
 if M.angerPending and M.copNear() then M.anger('loot');return end
 M.angerPending=nil
end
-- намеренное нападение: несколько попаданий подряд, а не шальная пуля
function M.deliberate(kind,need)
 local now=os.clock()
 M.aggro=M.aggro or {}
 local a=M.aggro[kind]
 if not a or now-a.last>6 then a={n=0,last=-1};M.aggro[kind]=a end
 if now-a.last>=.15 then a.n=a.n+1;a.last=now end
 return a.n>=need
end
-- V целился именно в эту цель: шальные пули по пути в бандита и взрывы не в счёт
function M.aimedAt(target,evt)
 local ok,res=pcall(function()
  local kind=''
  pcall(function() kind=tostring(evt.attackData:GetAttackType()) end)
  if kind:find('Explosion',1,true) then return false end
  local look=Game.GetTargetingSystem():GetLookAtObject(Game.GetPlayer(),false,false)
  return look~=nil and tostring(look:GetEntityID().hash)==tostring(target:GetEntityID().hash)
 end)
 if not ok then return true end
 return res==true
end
function M.onHit(npc,evt)
 if M.state=='idle' or M.state=='cleanup' or M.state=='blocked' then return end
 pcall(function() -- кто последним попал по бандиту
  local key=tostring(npc:GetEntityID().hash)
  for _,i in ipairs(M.FOES) do
   local e=entries[i]
   if e and e.key==key then
    local from=evt.attackData:GetInstigator()
    e.lastByV=from~=nil and from:IsPlayer()
    if e.lastByV then e.hitByV=true end
   end
  end
 end)
 if M.arasakaEvent then pcall(M.banditHit,npc,evt) end
 if not M.isOurLawUnit(npc) then return end
 local who=evt and evt.attackData and evt.attackData:GetInstigator() or nil
 local byV=who and who:IsPlayer()
 if byV and not M.angry and M.aimedAt(npc,evt) then
  -- 3 попадания по копам в прицеле, либо боец убит/выведен из строя прицельно
  local down=false
  pcall(function() down=npc:IsDead()==true or npc:IsDefeated()==true end)
  if M.deliberate('officer',3) or down then M.anger('hit') end
 end
 -- по офицеру попали, пока они стоят на месте - сразу реагируют
 if (not byV or M.angry) and M.state=='aftermath' and (poseDev or poseBusy or M.rifle or M.poses.any()) then M.poseBreak('hit',not byV and who or nil) end
end
function M.onQuickHack(npc,evt)
 if M.state=='idle' or M.state=='cleanup' or M.state=='blocked' or M.angry then return end
 if not M.isOurLawUnit(npc) then return end
 local byV=false
 pcall(function()
  local p=Game.GetPlayer()
  byV=p and evt and evt.instigatorEntityID==p:GetEntityID()
 end)
 if byV then
  M.anger('quickhack')
  if M.state=='aftermath' and (poseDev or poseBusy or M.rifle or M.poses.any()) then M.poseBreak('quickhack') end
 end
end
function M.onVehicleHit(veh,evt)
 -- пока идёт перестрелка, машина служит укрытием: шальная пуля в неё - не нападение
 if M.state=='exit' or M.state=='ground' then return end
 if M.state=='idle' or M.state=='cleanup' or M.state=='blocked' or M.angry then return end
 if not M.isOurLawVehicle(veh) then return end
 -- если V уже сам сидит в этой машине после боя, не считаем это атакой на полицию
 local mine=mounted(Game.GetPlayer())
 if mine and tostring(mine:GetEntityID().hash)==tostring(veh:GetEntityID().hash) then return end
 local who=evt and evt.attackData and evt.attackData:GetInstigator() or nil
 if who and who:IsPlayer() and M.aimedAt(veh,evt) and M.deliberate('vehicle',3) then
  M.anger('vehicle_hit')
  if M.state=='aftermath' and (poseDev or poseBusy or M.rifle or M.poses.any()) then M.poseBreak('vehicle_hit') end
 end
end
function M.onVehicleBump(veh,evt)
 if M.state=='idle' or M.state=='cleanup' or M.state=='blocked' or M.angry then return end
 if not M.isOurLawVehicle(veh) then return end
 local ok,byPlayerRam=pcall(function()
  if not evt or (evt.impactVelocityChange or 0)<4.5 then return false end
  local hv=evt.hitVehicle
  return hv and hv:IsPlayerDriver()==true
 end)
 if ok and byPlayerRam then
  M.anger('vehicle_ram')
  if M.state=='aftermath' and (poseDev or poseBusy or M.rifle or M.poses.any()) then M.poseBreak('vehicle_ram') end
 end
end
-- V забрал с трупа имплант или чип (чип открывает notes.lua)
function M.onItem(itemID)
 local id=ItemID.GetTDBID(itemID)
 -- отмечаем взятое оружие, даже если сцена уже убрана
 local took=M.amazon.onItem(id)
 if M.state=='idle' then return end
 local mine=took or (M.lootName and id==TweakDBID.new(M.lootName))
 for i=1,#M.notes.list do
  if id==TweakDBID.new('Items.PoliceChaseNote'..i) then mine=true end
 end
 if mine then log('V took suspect loot');M.angerPending=true end
end
local function finishScene(reason)
 signal(false);pcall(cue,0);farTime=0
 pcall(M.holdCrew,nil,false)
 -- Combat OFF before anything else (see combatDeactivate): the officers must
 -- leave Combat HLS BEFORE the seat mount; support NPCs must not stand in
 -- combat forever either.
 pcall(function()
  local t=fieldTeam()
  for _,i in ipairs({3,5}) do
   local n=t[i]
   if n and able(n)==true then
    local any=false
    for _,h in ipairs(M.FOES) do
     if t[h] then any=true;combatDeactivate(n,t[h],i==3 and 'Driver' or 'Partner',true) end
    end
    if not any then combatDeactivate(n,nil,i==3 and 'Driver' or 'Partner',true) end
   end
  end
  for _,h in ipairs(M.FOES) do
   if t[h] and able(t[h])==true then combatDeactivate(t[h],nil,h==4 and 'Suspect' or 'Suspect2',false) end
  end
  for _,n in pairs(supportList) do combatDeactivate(n,nil,'Support',true) end
 end)
 if reason=='Suspects down' then
  M.safe('reward',M.reward)
  local ok,why=pcall(postBattle)
  if not ok then trace('pose: post-battle ERR '..tostring(why)) end
 end
 state('aftermath',reason);M.last=reason;trace(reason)
 if reason=='Suspects down' then M.smoke(lookup(entries[2])) end
 if M.marker then M.marker.off() end
end
local function recover(t)
 local offs={3,5}
 local foes={}
 for _,h in ipairs(M.FOES) do if t[h] then foes[#foes+1]=h end end
 local live,active={},{}
 for _,i in ipairs(offs) do live[i]=able(t[i]);active[i]=t[i]:IsPuppetInCombat() end
 for _,i in ipairs(foes) do live[i]=able(t[i]);active[i]=t[i]:IsPuppetInCombat() end
 local function fmt(list)
  local a,b={},{}
  for _,i in ipairs(list) do a[#a+1]=tostring(active[i]);b[#b+1]=tostring(live[i]) end
  return table.concat(a,'/')..' able='..table.concat(b,'/')
 end
 local msg='G combat off '..fmt(offs)..' | foe '..fmt(foes)
 if msg~=M.last then M.last=msg;trace(msg) end
 -- Iconic implant drop at the moment the suspect goes down. Marked done only
 -- on CONFIRMED delivery (corpse or V); transient failures retry next ticks.
 for _,i in ipairs(foes) do
  local e=entries[i]
  if live[i]==true and e then e.downAt=nil end
  if live[i]==false and e then e.diedAt=e.diedAt or age end
  if live[i]==false and e and not e.lootDone then e.downAt=e.downAt or age end
  if live[i]==false and e and not e.lootDone and age-e.downAt>=1.5 then
   e.lootTries=(e.lootTries or 0)+1
   local ok,res=true,true
   if not (i==4 and M.arasakaEvent and M.bEnt(6)) then ok,res=pcall(dropImplant,t[i],M.NAME[i]) end
   if not ok then trace('G loot ERROR '..tostring(res)) end
   if (ok and res==true) or e.lootTries>=10 then e.lootDone=true end
  end
 end
 local anyFoe,anyOff=false,false
 for _,i in ipairs(foes) do if live[i]~=false then anyFoe=true end end
 for _,i in ipairs(offs) do if live[i]~=false then anyOff=true end end
 local result
 if not anyFoe then result='Suspects down' elseif not anyOff then result='Both officers down' end
 if result~=escape.outcome then escape.outcome=result;escape.since=age end
 if result and age-escape.since>=3 then finishScene(result);return end
 if not escape.parityOK then convergeParity(t) end
 pcall(convergeCap,t)
 pcall(M.toughSuspect,t)
 -- Weapon watchdog: an officer standing in fists gets repair draws on a
 -- COOLDOWN for the whole battle (the freeze trap: a permanent retry budget
 -- left an unarmed officer frozen in fists forever once it ran out). Spacing
 -- grows 7/10/13/16 s and caps at 16 s; drawOwn itself rate-limits sends to
 -- 6 s per NPC so no code path can animation-lock the NPC in fists pose.
 for _,i in ipairs({3,5}) do
  local e=entries[i]
  local armed=isArmed(t[i])
  if armed==false then e.unarmedAt=e.unarmedAt or age else e.unarmedAt=nil end
  if live[i]==true and e.unarmedAt and age-e.unarmedAt>=3 and age>=(e.nextDraw or 0) then
   e.draws=(e.draws or 0)+1;e.nextDraw=age+math.min(4+3*(e.draws or 0),16)
   drawOwn(t[i],i==3 and 'Driver' or 'Partner')
   trace('G draw retry '..i..' try '..e.draws)
  end
 end
 -- Target watchdog: vanilla SetTopThreatToCombatTarget flips the combat
 -- target to whatever tops the threat list ("теряют цель"). Re-pin the
 -- vanilla activation chain only when the behavior argument is actually gone.
 if age>=(targetNext or 0) then
  targetNext=age+4
  -- Keep the officers friendly to each other all battle long (see engageAll).
  for _,i in ipairs({3,5}) do
   for _,j in ipairs({3,5}) do
    if i~=j and t[i] and t[j] then pcall(function() t[i]:GetAttitudeAgent():SetAttitudeTowards(t[j]:GetAttitudeAgent(),EAIAttitude.AIA_Friendly) end) end
   end
  end
  for _,i in ipairs({3,5}) do
   for _,h in ipairs(foes) do
    local n,o=t[i],t[h]
    if n and o and able(n)==true and able(o)==true then
     local cur
     pcall(function() cur=n:GetAIControllerComponent():GetBehaviorArgument('CombatTarget') end)
     if cur==nil or tostring(cur)~=tostring(o) then
      vanillaActivate(n,o,(i==3 and 'Driver' or 'Partner')..'->'..M.NAME[h])
     end
    end
   end
  end
 end
 if not escape.engaged then
  if age-(escape.groundAt or 0)>=1.2 then engageAll(t) end
  return
 end
 -- EAI-style "faction helps faction" (scenario side): nearby police NPCs join
 -- the shootout against the suspects. Rescan every 20s during the fight.
 if age>=supportNext then supportNext=age+20;pcall(reinforceScan) end
 local function reengage(i,pool,side)
  if live[i]~=true then return end
  local best,bd=nil,1e9
  for _,j in ipairs(pool) do
   if live[j]==true then
    local d=dist(point(t[i]),point(t[j]))
    if d<bd then best,bd=j,d end
   end
  end
  if not best or bd>80 then return end
  local e=entries[i]
  if active[i] then
   e.idleAt=nil;e.retries=0;e.nextTry=nil
   if age>=(e.nextThreat or 0) then e.nextThreat=age+4;injectThreat(t[i],t[best]) end
   return
  end
  e.idleAt=e.idleAt or age
  -- Recurring kick with NO permanent retry cap: in a long shootout the vanilla
  -- combat state decays again and again, so any idle NPC must stay re-kickable
  -- for the whole battle - only the cooldown limits the command rate.
  if age-e.idleAt<2 or age<(e.nextTry or 0) then return end
  e.nextTry=age+5;e.retries=(e.retries or 0)+1
  local ok,why=pcall(function()
   t[i]:GetAttitudeAgent():SetAttitudeTowards(t[best]:GetAttitudeAgent(),EAIAttitude.AIA_Hostile)
   sensesOn(t[i])
   injectThreat(t[i],t[best])
   injectThreat(t[best],t[i])
   combatHLS(t[i])
   t[i].reactionComponent:TriggerCombat(t[best])
   vanillaActivate(t[i],t[best],side..tostring(i))
   -- An idle officer often lost the weapon with the combat state; a fresh
   -- draw request rides along with the combat kick.
   if i==3 or i==5 then drawOwn(t[i],i==3 and 'Driver' or 'Partner') end
  end)
  local hls,tgt
  pcall(function() hls=tostring(t[i]:GetHighLevelStateFromBlackboard()) end)
  pcall(function()
   local v=t[i]:GetAIControllerComponent():GetBehaviorArgument('CombatTarget')
   if v~=nil then tgt=string.sub(tostring(v),1,40) end
  end)
  trace(string.format('G re-engage %s %d -> %d try %d hls=%s tgt=%s %s',side,i,best,e.retries,tostring(hls),tostring(tgt or 'nil'),ok and '' or 'err='..tostring(why)))
 end
 for _,i in ipairs(offs) do reengage(i,foes,'off') end
 for _,i in ipairs(foes) do reengage(i,offs,'foe') end
end
local function groundTick()
 local ok,t=pcall(fieldTeam)
 if not ok then finishScene('NPC missing - native despawn; keep scene');return end
 -- Safety net only: a prolonged shootout MUST be allowed to finish naturally
 -- (one side down). The old 90s cut ended fights mid-way and left every
 -- participant standing idle; 300s only catches a truly stuck battle.
 if age>=300 then finishScene('Ground timeout 300s');return end
 nearbyEnd(.25);if M.state~='ground' and M.state~='exit' then return end
 if M.state=='exit' then
  local left,flags,want=0,{},0
  local names=M.NAME
  for i=3,8 do
   if t[i] then
    want=want+1
    local mountedNow=Game.GetMountingFacility():IsMountedToAnything(t[i]:GetEntityID())
    local e=entries[i];local car=lookup(entries[M.CAR[i]])
    local status=mountedNow==false and 'OUT' or mountedNow==true and 'IN' or '?'
    if mountedNow==false then left=left+1 end
    flags[#flags+1]=names[i]..':'..status
    if e.exitFlag~=status then
     trace('G '..names[i]..' '..status..' t='..age)
     -- The moment an officer's feet touch the ground is the best time to
     -- equip: reset the draw budget and request a fresh draw at once.
     if status=='OUT' and (i==3 or i==5) then
      e.draws=0;e.nextDraw=age+3
      pcall(drawOwn,t[i],names[i],true)
     end
     e.exitFlag=status
    end
    if car and mountedNow==true and age>=6 and age<18 and not e.exitRetry then
     local pos=point(car);local still=e.exitPos and dist(pos,e.exitPos)<.08;e.exitPos=pos
     local ok,why=pcall(function()
      if not still or car:IsPlayerMounted() then return end
      local slot=M.SLOT[i]
      if slotName(car,t[i])~=slot then return end
      e.exitRetry=true
      local cmd=assert(NewObject('AIUnmountCommand'));local data=MountEventData.new()
      data.mountParentEntityId=car:GetEntityID();data.slotName=slot;data.isInstant=true
      cmd.mountData=data
      assert(t[i]:GetAIControllerComponent():SendCommand(assert(cmd:Copy()))~=false,'retry rejected')
      trace('G instant exit requested '..names[i])
     end)
     if not ok then e.exitRetry=true;trace('G retry '..tostring(why)) end
    end
   end
  end
  M.exitInfo=table.concat(flags,' ')
  M.last='G: dismounted '..left..'/'..want
  if age>=20 and left~=want then
   M.last='G: waiting for officers to get out';if not escape.warned then trace(M.last..' '..M.exitInfo);escape.warned=true end
  end
  if left~=want then escape.clearAt=nil;return end
  escape.clearAt=escape.clearAt or age;if age-escape.clearAt<0.25 then return end
  for i=3,8 do if t[i] then assert(t[i].reactionComponent and t[i].reactionComponent.TriggerCombat and t[i]:GetAttitudeAgent(),'G missing reaction '..i) end end
  for i=3,8 do if t[i] then local e=entries[i];e.idleAt=nil;e.nextTry=nil;e.retries=nil;e.repaired=nil;e.noTarget=nil;e.tries=nil end end
  state('ground','NPC combat');trace('G ground '..want..' out')
  escape.groundAt=age;escape.engaged=nil;escape.parityOK=nil;escape.topups=nil
  battleParity(t)
  M.last='G: settle before engage';trace(M.last)
 else
  local ok,msg=pcall(recover,t)
  if not ok and not escape.reported then escape.reported=true;trace('G recovery error '..tostring(msg)) end
 end
end
local function motion(dt)
 if M.state=='countdown' then
  -- Short countdown only (was 3s / 1.5s): users read the long one as "cars
  -- start moving late"; one behaviour tick is all the queue needs to settle.
  local delay=.25
  if age<delay then M.last=string.format('Starting in %.1fs',delay-age);return end
  trace('preflight mode='..(escape and 'XYZ' or route and (route.lane and 'LANE' or route.fast and 'DIRECT' or 'GREEN') or 'normal')); verified(1);local car=verified(2)
  assert(car:CommandsFromDriverEnabled(),'commands disabled')
  local e=entries[2];e.origin=point(car)
  local cmd
  if escape then
   assert(validRoute(car,escape),'XYZ invalid at launch')
   local t=escape.pos
   local v=Vector3.new();v.x=t.x;v.y=t.y;v.z=t.z
   cmd=assert(NewObject('handle:AIVehicleDriveToPointAutonomousCommand'))
   cmd.targetPosition=v;cmd.minSpeed=10;cmd.maxSpeed=19;cmd.clearTrafficOnPath=true
   cmd.minimumDistanceToTarget=8;cmd.forcedStartSpeed=-1;cmd.driveDownTheRoadIndefinitely=false
   cmd.needDriver=true;cmd.useKinematic=false
   local r=cmd.targetPosition
   assert(math.abs(r.x-t.x)+math.abs(r.y-t.y)+math.abs(r.z-t.z)<.1 ,'XYZ readback failed')
   pcall(function()
    local list={}
    for _,name in ipairs({'AIUnmountCommand','AIExitVehicleCommand','UnmountEventData','gameUnmountEventOptions'}) do
     local ok,data=pcall(DumpType,name,true);list[#list+1]=name..' '..tostring(data)
    end
    local f=assert(io.open('IconicHeist-exit.txt','w'));f:write(table.concat(list,'\n'));f:close()
   end)
   trace(string.format('XYZ target %.1f %.1f %.1f',r.x,r.y,r.z));escape.status='requested'
  else
  trace('JoinTraffic first; green='..tostring(route~=nil))
  cmd=assert(NewObject('handle:AIVehicleJoinTrafficCommand'));cmd.needDriver=true;cmd.useKinematic=false
  end
  trace('before event');local ev=assert(NewObject('handle:AINPCCommandEvent'));ev.command=cmd
  trace('before Quartz QueueEvent');assert(car:QueueEvent(ev)~=false,'rejected')
  trace('QueueEvent returned');state('watch',chase and 'waiting for traffic' or 'Quartz only');M.last='Measuring displacement';return
 end
 if not chase and math.floor(age)==math.floor(age-dt) then return end
 if escape and escape.behind then
  for i=1,4 do if not lookup(entries[i]) then finishScene("Lost contact - entity unavailable");return end end
  if entries[1].lost or entries[2].lost then finishScene("Lost contact - seat changed");return end
 end
 -- 0.20.0: после финальной точки кто-то уже вышел - начинаем бой, а не сажаем обратно
 if escape and escape.braked and M.battle then
  for i=3,8 do
   local n=entries[i] and lookup(entries[i])
   if n and not Game.GetMountingFacility():IsMountedToAnything(n:GetEntityID()) then
    trace('G exit after final point');beginGround();return
   end
  end
 end
 local car=liveSeat(2);if not car then return end; local pos=point(car);local a=entries[2].origin
 local d=math.sqrt((pos.x-a.x)^2+(pos.y-a.y)^2)
 if chase then
  local police=liveSeat(1);if not police then return end;local x=point(police);local gap=dist(x,pos)
  origin=origin or x
  local dp=dist(origin,x);local traffic=car:HasTrafficSlot()
  local f=police:GetWorldForward()
  axis=axis or {x=f.x,y=f.y}
  local forward=(x.x-origin.x)*axis.x+(x.y-origin.y)*axis.y
  local facing=((pos.x-x.x)*f.x+(pos.y-x.y)*f.y)/math.max(gap,.01)
  local summary=string.format('%.2fs Q=%.1f P=%.1f gap=%.1f',age,d,dp,gap)
  local qs=prevQ and dist(prevQ,pos)/dt or 0
  local ps=prevP and dist(prevP,x)/dt or 0
  stopped=prevQ and qs<.6 and stopped+dt or 0
  if escape then
   local progress=(pos.x-a.x)*axis.x+(pos.y-a.y)*axis.y
   escape.steps=prevQ and qs>1 and progress>0 and escape.steps+1 or 0
   escape.ready=escape.steps>=1 and progress>=1
   local ok,st=pcall(function()return car:GetAIComponent():IsCommandExecuting('AIVehicleDriveToPointAutonomousCommand',false)end)
   if followAt then
    separation(escape,gap,dt)
    finale(escape,dt,qs,ps,gap,ok and st==false)
    -- бандит разбился или встал до точки тарана: бой начинается сразу
    if M.battle and not escape.braked and not M.ram.busy() and not M.crash.busy()
     and age-followAt>=5 and (escape.metres or 0)>=10 and stopped>=3.5 and gap<=60 then
     trace(string.format('suspect stopped early at %.0fm - fight',escape.metres))
     beginGround();return
    end
    -- Brake at the distance gate (or when the cars stop early): the drive
    -- order is replaced by a drive-to-own-position and the trip ends HERE.
    if M.battle and not escape.braked and not M.ram.busy() and ((escape.metres or 0)>=escape.limit ) then
     -- погоня не тормозит, пока машина тарана не пошла в атаку
     local e=escape
     local function brake() e.braked=true;e.waited=0;trace(string.format('brake order at %.1fm',e.metres));hardBrake(police) end
     trace(string.format('ram search starts at %.1fm',e.metres));M.fullCar(car)
     M.ram.start(car,{found=brake,slow=M.slowCar,
      fallback=function(c) brake();M.crash.start(c,hardBrake);M.smoke(c) end,
      stop=function(c) brake();hardBrake(c);M.smoke(c) end,join=M.joinRam})
    end
    if M.battle and escape.phase=='READY - OBSERVE' and age<420 and not M.crash.busy() and not M.ram.busy() then beginGround();return end
    summary=summary..string.format(' road=%.1f/%d',escape.metres,escape.limit)
   end
   local label=ok and ('executing='..tostring(st)) or 'execution unknown'
   if escape.status~=label then trace('XYZ '..label);escape.status=label end
   local left=math.sqrt((pos.x-escape.pos.x)^2+(pos.y-escape.pos.y)^2)
   local dz=math.abs(pos.z-escape.pos.z)
   if not escape.best or left<escape.best then escape.best=left;escape.dz=dz end
   if left<=8 and not escape.near then escape.near=true;trace(string.format('XYZ within 8m XY, dz=%.1f',dz)) end
   summary=summary..string.format(' left=%.1f dz=%.1f',left,dz)
  end
  prevQ,prevP=pos,x
  M.last=summary
  if math.floor(age*2)~=math.floor((age-dt)*2) then
   local e=entries[2]
   if e.peak and e.peak>0 then if route and route.lane and route.status=='LANE sent' and e.peak>=1 then route.hit=age end;trace(summary..' Q force peak='..string.format('%.3f',e.peak));e.peak=0 end
   local adok,ad=pcall(function()return car:IsAutoDriveModeEnabled()end)
   local profiles='Q AD='..(adok and tostring(ad) or 'ERR')..' '..profile(car)..' P '..profile(police)
   if entries[2].profiles~=profiles then entries[2].profiles=profiles;trace(summary..' '..profiles) end
   trace((escape and 'XYZ' or route and route.status or 'CLOSE')..' '..summary..string.format(' tight=%s Qkmh=%.1f Pkmh=%.1f stopped=%.1f',tostring(closeMode),qs*3.6,ps*3.6,stopped)..string.format(' forward=%.1f facing=%.2f Qtraffic=%s Ptraffic=%s sent=%s',forward,facing,tostring(traffic),tostring(police:HasTrafficSlot()),tostring(followAt~=nil)))
  end
  local reason
  if extended then
   local playerPos=point(assert(Game.GetPlayer()))
   if M.arasakaEvent and M.voiceWarnings~=false and escape and not escape.behind and voiceTick(escape,age,followAt,dist(playerPos,x)) then
    local cueOK,cueError=pcall(cue,200*((escape.count-1)%3)+math.floor(100*M.voiceGain(escape.range)))
    escape.cueOK=cueOK
    trace(string.format('VOICE cue #%d t=%.2f gap=%.1fs police=%.1fm ok=%s%s',escape.count,age,escape.gap or 0,escape.range,tostring(cueOK),cueOK and '' or ' error='..tostring(cueError)))
   end
   if math.min(dist(playerPos,pos),dist(playerPos,x))>900 then farTime=farTime+dt else farTime=0 end
  end
  local cap=escape and 300 or 90
  if extended and (age>=cap or farTime>=90) then reason=age>=cap and (cap..'s limit') or 'both cars distant'
  elseif not extended and (age>=25 or d>=150) then reason='test limit'
  elseif followAt and age-followAt<6 and forward < -5 and facing<0 and gap>30 then reason='wrong direction'
  elseif gap>75 and not (escape and followAt) then reason='gap limit'
  elseif not followAt and age>=12 then reason=escape and 'XYZ no stable start' or 'no traffic start'
  elseif followAt and age-followAt>=8 and dp<3 and not (escape and gap>75) then reason='police stalled' end
  -- V отъехал: машины замирают или выгружаются, это не повод убирать погоню
  if reason and age<cap and farTime<90 and M.sceneFar(200) then reason=nil end
  if reason and escape and followAt and (age>=cap or escape.behind) then finishScene(reason);return end
  if reason then trace(reason..' '..summary);M.cleanup(reason..' '..M.last);return end
  if panic and not panic.failed and followAt and age-followAt>=1 then
   local ok,err=pcall(function()
    if not panic.report then
     panic.report=true
     local function read(fn)local ok,v=pcall(fn);if ok then return tostring(v) end;return 'ERR' end
     trace('PANIC record='..records[2]..' can='..read(function()return car:CanStartPanicDriving()end)..' crowd='..read(function()return car:IsCrowdVehicle()end)..' trafficVehicle='..read(function()return car:GetVehicleComponent():IsTrafficVehicle()end)..' playerVehicle='..read(function()return car:IsPlayerVehicle()end))
     local ok,text=pcall(function()return tostring(Dump(assert(car:GetAIComponent()),true))end)
     if not ok or text:find('Unknown') then text=read(function()return DumpType('AIVehicleAgent',true)end) end
     trace('AGENT '..text)
    end
    local active=car:IsPerformingPanicDriving()
    local label=active and 'ACTIVE' or (panic.sent and 'requested, inactive' or 'waiting for permission')
    if active then panic.sent=true;panic.seen=true elseif panic.seen then label='ended' end
    if not panic.sent and not panic.priority and traffic and facing>.5 and gap>=6 and d>=5 and not car:IsVehicleUpsideDown() and not car:CanStartPanicDriving() then
     panic.priority=true
     local function probe(fn) local good,v=pcall(fn);if good then return tostring(v) end;return 'ERR' end
     trace('PANIC can=false crowd='..probe(function()return car:IsCrowdVehicle()end)..' trafficVehicle='..probe(function()return car:GetVehicleComponent():IsTrafficVehicle()end)..' playerVehicle='..probe(function()return car:IsPlayerVehicle()end)..' lane='..probe(function()return car:IsInTrafficLane()end))
     local good,msg=pcall(function()car:EnableHighPriorityPanicDriving()end)
     trace(good and 'PANIC priority requested' or 'PANIC priority error '..tostring(msg));panic.label='priority checked';return
    end
    if not panic.sent and traffic and facing>.5 and gap>=6 and d>=5 and not car:IsVehicleUpsideDown() and car:CanStartPanicDriving() then
     panic.sent=true;trace('PANIC before trigger NCPD position')
     car:TriggerDrivingPanicBehavior(police:GetWorldPosition())
     label='requested'
    end
    if not panic.sent and age-followAt>=12 then label='blocked: can='..tostring(car:CanStartPanicDriving())..' traffic='..tostring(traffic) end
    if label~=panic.label then panic.label=label;trace('PANIC '..label..' '..summary) end
   end)
   if not ok then panic.failed=true;panic.label='error';trace('PANIC error '..tostring(err)) end
  end
  if combat and followAt and age-followAt>=1 then
   local n=assert(lookup(entries[4]));local ai=n:GetAIControllerComponent()
   local fighting=n:IsPuppetInCombat();local target=n:GetStimReactionComponent():HasCombatTarget()
   local label='fighting='..tostring(fighting)..' target='..tostring(target)..' mode='..tostring(ai:GetCombatMode())
   if combat.label~=label then combat.label=label;trace('COMBAT '..label) end
   if target or (fighting and not combat.called) then trace('COMBAT stop '..label);M.cleanup('COMBAT target or pre-existing combat');return end
   if fighting and not combat.since then combat.since=age;combat.start=pos;trace('COMBAT observe 6s '..summary) end
   if combat.since then
    if not fighting or age-combat.since>=6 then
     trace(string.format('COMBAT result duration=%.2f displacement=%.1f fighting=%s',age-combat.since,dist(pos,combat.start),tostring(fighting)))
     M.cleanup('COMBAT observation finished');return
    end
   end
   if not combat.called then
    combat.called=true;trace('COMBAT before EnableNPCCombat Quartz');car:EnableNPCCombat(true);trace('COMBAT call returned')
    pcall(function()local text=tostring(Dump(car:GetAIComponent(),true));local f=assert(io.open('IconicHeist-agent.txt','w'));f:write(text);f:close()end)
    return
   end
  end
  local retry=false
  if route and route.hit and not route.retry and age-route.hit<=6 and age-route.hit>=1 and stopped>=2 and gap>=6 and validRoute(car,route) and car:CommandsFromDriverEnabled() then
   retry=true;route.retry=age;route.origin=pos;trace('RECOVERY retry after impact '..summary)
  elseif route and route.retry and not route.result then
   if dist(pos,route.origin)>=5 then route.result='moved 5m' elseif age-route.retry>=8 then route.result='still blocked' end
   if route.result then trace('RECOVERY '..route.result);route.status=route.result end
  end
  if retry or route and not route.tried and followAt and age-followAt>=2 and traffic and d>=8 and dp>=2 then
   if not validRoute(car,route) then
    if route.status~='CLOSE - waiting for turn' then route.status='CLOSE - waiting for turn';trace('GREEN deferred: '..route.status) end
    return
   end
   route.tried=true
   local ok,err=pcall(function()
    assert(validRoute(car,route),'route no longer ahead')
    trace('GREEN before ToNode useTraffic='..tostring(not route.fast)..' speed='..(route.fast and '16' or '19'))
    local cmd=assert(NewObject('handle:AIVehicleToNodeCommand'))
    if route.lane and not retry then cmd.ignoreNoAIDrivingLanes=true;trace('LANE ignoreNoAIDrivingLanes='..tostring(cmd.ignoreNoAIDrivingLanes)) end
    cmd.nodeRef=route.ref;cmd.useTraffic=not route.fast;cmd.stopAtPathEnd=true
    cmd.trafficTryNeighborsForStart=true;cmd.trafficTryNeighborsForEnd=true
    cmd.speedInTraffic=route.fast and 16 or 19;cmd.forceGreenLights=true;cmd.needDriver=true
    local ev=assert(NewObject('handle:AINPCCommandEvent'));ev.command=cmd
    trace('GREEN before QueueEvent');assert(car:QueueEvent(ev)~=false,'route rejected')
   end)
   route.status=ok and (retry and 'RECOVERY sent' or route.lane and 'LANE sent' or route.fast and 'DIRECT sent' or 'ToNode sent') or ('Route error: '..tostring(err));trace('GREEN '..route.status)
  end
 -- 0.20.0: столкновение до финальной точки - все сидят, машина получает приказ снова
 if escape and followAt and not escape.braked and escape.metres<escape.limit
    and stopped>=6 and age>=(escape.redriveAt or 0) then
  escape.redriveAt=age+8
  local ok,why=pcall(function()
   local v=Vector3.new();v.x=escape.pos.x;v.y=escape.pos.y;v.z=escape.pos.z
   local cmd=assert(NewObject('handle:AIVehicleDriveToPointAutonomousCommand'))
   cmd.targetPosition=v;cmd.minSpeed=10;cmd.maxSpeed=19;cmd.clearTrafficOnPath=true
   cmd.minimumDistanceToTarget=8;cmd.forcedStartSpeed=-1;cmd.driveDownTheRoadIndefinitely=false
   cmd.needDriver=true;cmd.useKinematic=false
   local ev=assert(NewObject('handle:AINPCCommandEvent'));ev.command=cmd
   assert(car:QueueEvent(ev)~=false,'redrive rejected')
  end)
  escape.kick=true
  trace('G redrive after stall '..tostring(ok)..' '..tostring(why or ''))
 end
 if escape and followAt and age-followAt>=3 and not escape.braked then M.unstick(escape,police,car,gap,qs,ps,dt) end
 -- Re-follow watchdog: at city forks the vanilla Follow AI can commit to the
 -- wrong branch and never re-path. When the formation breaks (gap opens or the
 -- target leaves the forward cone) re-issue the SAME vanilla
 -- AIVehicleFollowCommand - a fresh command forces the AI to recompute the
 -- road path onto the target. Cooldown 5s, hard cap 12 per chase.
 if followAt and age-followAt>=3 and (not refollowAt or age-refollowAt>=3)
    and (gap>23 or facing<0.6 or (escape and escape.kick)) then
  -- только напрямую за целью: по полосам трафика копы сворачивали в обратную сторону
  local lanes=false
  local cdOK,cd=pcall(function() return police:CommandsFromDriverEnabled() end)
  if cdOK and cd then
  local used=entries[2].refollows or 0
  if used<40 then
   local ok,err=pcall(function()
    local cmd=assert(NewObject('handle:AIVehicleFollowCommand'))
    cmd.target=car;cmd.needDriver=true;cmd.useTraffic=lanes;cmd.useKinematic=false
    if lanes then cmd.trafficTryNeighborsForStart=true;cmd.trafficTryNeighborsForEnd=true end
    cmd.distanceMin=closeMode and 10 or 13;cmd.distanceMax=closeMode and 16 or 21;cmd.stopWhenTargetReached=false
    local ev=assert(NewObject('handle:AINPCCommandEvent'));ev.command=cmd
    assert(police:QueueEvent(ev)~=false,'NCPD refollow rejected')
   end)
   M.laneFollow=ok and lanes
   refollowAt=age;entries[2].refollows=(entries[2].refollows or 0)+1
   if escape then escape.kick=nil end
   trace('G refollow '..(ok and 'sent' or ('failed '..tostring(err)))..string.format(' gap=%.1f facing=%.2f',gap,facing))
  end
  end
 end
 -- Disciplined driving: keep a tighter formation (10-22m) so the NCPD car does
 -- not lag behind on city turns.
 if not followAt and ((escape and escape.ready) or (not escape and traffic)) and d>=1 and gap>=6 and facing>.65 then
  assert(police:CommandsFromDriverEnabled(),'NCPD commands disabled')
  trace('before Follow construction')
  local cmd=assert(NewObject('handle:AIVehicleFollowCommand'))
  cmd.target=car;cmd.needDriver=true;cmd.useTraffic=false;cmd.useKinematic=false
  -- дистанция на 5 м больше прежней: и в погоне, и при остановке
  cmd.distanceMin=closeMode and 10 or 13;cmd.distanceMax=closeMode and 16 or 21;cmd.stopWhenTargetReached=false
   trace('before Follow event')
   local ev=assert(NewObject('handle:AINPCCommandEvent'));ev.command=cmd
   followAt=age;origin=x;trace('before NCPD QueueEvent')
   assert(police:QueueEvent(ev)~=false,'NCPD rejected');trace('NCPD QueueEvent returned');signal(true)
  end
  return
 end
 M.last=string.format('%.0fs Quartz %.1fm traffic=%s',age,d,tostring(car:HasTrafficSlot()));trace(M.last)
 if age>=20 or d>=100 or (age>=12 and d<3) then M.cleanup(M.last) end
end
local function update(dt)
 if M.state=='idle' or not dt or dt~=dt or dt<=0 then return end
 if M.state~='cleanup' and M.state~='blocked' then
  local ok,menu=pcall(function()
   local ui=GetAllBlackboardDefs().UI_System
   return Game.GetBlackboardSystem():Get(ui):GetBool(ui.IsInMenu)
  end)
  if ok and menu then return end
 end
 dt=math.min(.5,dt); age=age+dt; tick=tick+dt
 if tick<(M.state=='blocked' and 2 or .25) then return end
 local elapsed=tick; tick=0
 if M.state=='cleanup' or M.state=='blocked' then sweep(elapsed); return end
 if M.state=='aftermath' then nearbyEnd(elapsed);if M.state=='aftermath' then M.sceneTick() end;return end
 if M.state=='exit' or M.state=='ground' then groundTick();return end
 if M.state=='countdown' or M.state=='watch' then motion(elapsed);return end
 if M.state=='drivers' or M.state=='mounting' or M.state=='inspect' then driverTick(); return end
 if M.state=='parked' then
  if auto and math.floor(age/2)~=math.floor((age-elapsed)/2) then M.addDrivers() end
  if M.state=='parked' and age>=60 then M.cleanup('pair timeout') end
  return
 end
 local lead=assert(Game.GetPlayer()); local z=point(lead)
 if M.state=='arming' or M.state=='spawning' then
  local pos,f=anchor,heading
  if M.state=='arming' and not M.road then pos,f=check(lead) end
  if trafficID and M.state=='spawning' then
   assert(dist(pos,anchor)<45,'Traffic moved too far'); pos,f=anchor,heading
  end
  assert(dist(pos,anchor)<.35 and math.abs(f.x-heading.x)<.025 and math.abs(f.y-heading.y)<.025,'hold still until running')
  if M.state=='arming' then
   if age>=.25 then
    if M.roadBlocked() then
     -- ждём, пока место освободится; не дождались - ищем другое
     if age>=3 then
      local again={duo=true,battle=M.battle,at=os.clock()+2,stop=os.clock()+60}
      M.badSpots=M.badSpots or {};table.insert(M.badSpots,M.road.pos)
      if #M.badSpots>8 then table.remove(M.badSpots,1) end
      M.cleanup('spawn spot occupied');M.wantStart=again
     end
     return
    end
    spawn(lead,pos,f)
   end
   return
  end
  assert(age<12,'spawn timeout')
 end
 local a,b=entries[1],entries[2]
 local police,car=lookup(a),lookup(b)
 if not police or not car then
  stable=0; missing=missing+elapsed
  assert(M.state=='spawning' or missing<2 or (missing<90 and M.sceneFar(200)),'lost vehicle'); return
 end
 missing=0
 local x,y=point(police),point(car); local gap,ahead=dist(x,y),dist(y,z)
 if M.state=='spawning' then
  if dist(x,a.expected)>3 or dist(y,b.expected)>3 or gap<7 or (not direct and ahead<6) then stable=0; return end
  stable=stable+elapsed; if stable<.75 then return end
  if direct then
   state('parked','both vehicles found')
   M.markPending=M.battle and true or false
   if auto then addDrivers() end; return
  end
 end
end
-- ===== PC COMBATIZE (0.19.36): эксперимент «минимальный боевой набор» (REPORT-04) =====
-- СЕССИОННО! Только TweakDB: копия боевых полей с донора на записи полиции +
-- проверка обратным чтением (verified=YES/NO). Reload Mods/рестарт = откат.
-- Консоль CET: GetMod('ICONIC HEIST').PCAudit() / GetMod('ICONIC HEIST').PCCombatize()
local PC_DONOR='Character.cpz_maelstrom_grunt1_ranged1_lexington_ma'
local PC_TARGETS={'Character.Policeman','Character.PoliceWoman'}
local PC_COPY={'archetypeData','primaryEquipment','secondaryEquipment','abilities','rarity','statPools','statModifierGroups','squadParamsID','communitySquad'}
local PC_FULL={'archetypeData','archetypeName','primaryEquipment','secondaryEquipment','abilities','reactionPreset','sensePreset','combatSensesPreset','alertedSensesPreset','relaxedSensesPreset','threatTrackingPreset','squadParamsID','communitySquad','baseAttitudeGroup','affiliation','rarity','statPools','statModifierGroups','entityTemplatePath'}
function M.PCAudit()
 local out={}
 for _,rec in ipairs({'Character.Policeman','Character.PoliceWoman',PC_DONOR}) do
  local head='--- '..rec..' ---';log('GT '..head);out[#out+1]=head
  for _,f in ipairs(PC_FULL) do
   local ok,v=pcall(function() return TweakDB:GetFlat(rec..'.'..f) end)
   local line
   if ok then
    local s=tostring(v);if s=='' or s=='nil' then s='(пусто)' end
    line=string.format('  %-22s = %s',f,s)
   else line=string.format('  %-22s = <нет поля>',f) end
   log('GT '..line);out[#out+1]=line
  end
 end
 local fo=io.open('IconicHeist-audit.txt','w')
 if fo then fo:write(table.concat(out,'\n'));fo:close();log('GT audit -> IconicHeist-audit.txt (папка bin игры)') end
end
function M.PCCombatize()
 log('GT combatize donor='..PC_DONOR)
 for _,tgt in ipairs(PC_TARGETS) do
  for _,f in ipairs(PC_COPY) do
   local okD,v=pcall(function() return TweakDB:GetFlat(PC_DONOR..'.'..f) end)
   if okD and v~=nil then
    local before;pcall(function() before=tostring(TweakDB:GetFlat(tgt..'.'..f)) end)
    local okS,ret=pcall(function() return TweakDB:SetFlat(tgt..'.'..f,v) end)
    local after;pcall(function() after=tostring(TweakDB:GetFlat(tgt..'.'..f)) end)
    local verified=(after==tostring(v))
    log('GT SetFlat '..tgt..'.'..f..' ret='..(okS and tostring(ret) or 'ERR')..' verified='..(verified and 'YES' or 'NO!!!'))
    log('GT   было: '..tostring(before))
    log('GT   стало: '..tostring(after))
   else
    log('GT donor flat '..f..' = nil')
   end
  end
 end
 log('GT combatize done — СЕССИОННО; запускай финал погони и наблюдай')
end
-- Ручной ремонт оружия в бою: повторная выдача+экипировка для Driver/Partner
-- с полной диагностикой. Консоль: GetMod("ICONIC HEIST").PCDraw()
function M.PCDraw()
 if not entries or not entries[3] then log('GT PCDraw: нет активной погони (сначала G)');return end
 for _,i in ipairs({3,5}) do
  local n=lookup(entries[i])
  if n then
   drawOwn(n,i==3 and 'Driver' or 'Partner')
   weaponInHand(n,i==3 and 'Driver' or 'Partner')
  else
   log('GT PCDraw: entry '..i..' не найден')
  end
 end
end
M.version="0.20.3"
M.FOES={4,6,7,8};M.ALL={3,5,4,6,7,8}
M.CAR={[3]=1,[4]=2,[5]=1,[6]=2,[7]=2,[8]=2}
M.NAME={[3]='Driver',[4]='Suspect',[5]='Partner',[6]='Suspect2',[7]='Suspect3',[8]='Suspect4'}
M.SLOT={[3]='seat_front_left',[4]='seat_front_left',[5]='seat_front_right',[6]='seat_front_right',[7]='seat_back_left',[8]='seat_back_right'}
M.ARASAKA_EXTRA=25 -- на сколько метров длиннее погоня Arasaka
function M.show() visible=true;log('UI requested') end
function M.toggleRandomEvents()
 randomEnabled=not randomEnabled
 M.randomEvents=randomEnabled
 M.last=randomEnabled and 'Random events enabled' or 'Random events paused'
 log(M.last)
end
-- V дальше r метров от всех участников сцены
function M.sceneFar(r)
 local ok,far=pcall(function()
  local p=point(Game.GetPlayer())
  for _,e in pairs(entries) do
   local v=lookup(e)
   if v and dist(p,point(v))<=r then return false end
  end
  return true
 end)
 return ok and far
end
-- бой, розыск или сюжетная сцена (после них даётся передышка)
function M.busy(p)
 local ok,v=pcall(function() return p:IsInCombat() end)
 if ok and v==true then return true end
 ok,v=pcall(function() return PlayerPuppet.GetSceneTier(p) end)
 if ok and type(v)=='number' and v>1 then return true end
 ok,v=pcall(function() return Game.GetScriptableSystemsContainer():Get(CName.new('PreventionSystem')):GetHeatStageAsInt() end)
 return ok and type(v)=='number' and v>0
end
-- V в мирной зоне (квартира, бар): погони там не начинаются
function M.safeZone(p)
 local ok,v=pcall(function()
  local d=GetAllBlackboardDefs().PlayerStateMachine
  return Game.GetBlackboardSystem():GetLocalInstanced(p:GetEntityID(),d):GetInt(d.Zones)
 end)
 return ok and v==2 -- gamePSMZones.Safe
end
-- событие закончилось, а V так и не оказался рядом с погоней
function M.settle()
 if not M.seenPending then return end
 M.seenPending=false
 if not M.chaseSeen then log('V missed the chase') end
end
function M.watchSeen()
 if not M.seenPending or M.chaseSeen then return end
 local s=M.state
 if s~='watch' and s~='exit' and s~='ground' then return end
 local c=entries[2] and lookup(entries[2])
 local from=entries[2] and entries[2].origin
 -- у самого старта не считается: погоню надо увидеть в пути
 if s=='watch' and not (c and from and dist(from,point(c))>=80) then return end
 local me=point(Game.GetPlayer())
 for _,i in ipairs({1,2,4}) do
  local n=entries[i] and lookup(entries[i])
  if n and dist(me,point(n))<60 then M.chaseSeen=true;log('V is at the chase');return end
 end
end
-- событие не ждёт, пока V стоит: можно идти или ехать. Не начинается в меню,
-- в бою, при розыске, в сюжетных сценах и в мирных зонах.
function M.eligible(p)
 local ok,v=pcall(function()
  local ui=GetAllBlackboardDefs().UI_System
  return Game.GetBlackboardSystem():Get(ui):GetBool(ui.IsInMenu)
 end)
 if ok and v then return false end
 return not (M.busy(p) or M.safeZone(p))
end
local function randomEventsTick(dt)
 if not randomEnabled or not dt or dt<=0 or not M.director.due(not (M.militech and M.militech.isBadlands())) then return end
 local ok,p=pcall(function()return assert(Game.GetPlayer())end);if not ok then return end
 -- пора нового события, а старая сцена далеко позади - убираем её
 if M.state=='aftermath' and not M.angry and M.sceneFar(100) then M.cleanup('next event due') end
 if M.state~='idle' or not M.eligible(p) then return end
 log('AUTOMATIC RANDOM EVENT')
 local started,err=pcall(function()M.randomStart(true,true,true)end)
 if not started then log('AUTO start failed: '..tostring(err)) end
 if not started or M.state=='idle' then M.director.failed(10) end
end
M.notes=require('notes')
M.marker=require('marker')
M.crash=require('crash')
M.poses=require('poses')
M.ram=require('ram')
M.militech=require('militech')
M.arasaka=require('arasaka')
M.amazon=require('amazon')
M.psycho=require('psycho')
M.ram.militech=M.militech
M.ram.occupied=function(s,fx,fy) return M.occupied(s,fx,fy) end
M.ram.onSync=function() M.syncRegistry(true) end
registerForEvent('onInit',function()
 M.uiHooks()
 loadSettings()
 M.director.launched();saveSettings()
 pcall(M.notes.init)
 -- 0.19.48: chip pickup -> auto-open (see notes.lua N.onItemAdded)
 ObserveAfter('PlayerPuppet','OnItemAddedToInventory',function(_,evt)
  local ok,err=pcall(function() M.notes.onItemAdded(evt.itemID) end)
  if not ok then print('[ICONIC HEIST] note pickup error: '..tostring(err)) end
  ok,err=pcall(M.onItem,evt.itemID)
  if not ok then print('[ICONIC HEIST] loot hook error: '..tostring(err)) end
 end)
 ObserveAfter('NPCPuppet','OnHit',function(npc,evt)
  local ok,err=pcall(M.onHit,npc,evt)
  if not ok then print('[ICONIC HEIST] hit hook error: '..tostring(err)) end
 end)
 ObserveAfter('NPCPuppet','OnQuickHackEffectApplied',function(npc,evt)
  local ok,err=pcall(M.onQuickHack,npc,evt)
  if not ok then print('[ICONIC HEIST] quickhack hook error: '..tostring(err)) end
 end)
 ObserveAfter('VehicleObject','OnHit',function(veh,evt)
  local ok,err=pcall(M.onVehicleHit,veh,evt)
  if not ok then print('[ICONIC HEIST] vehicle hit hook error: '..tostring(err)) end
 end)
 ObserveAfter('VehicleObject','OnVehicleBumpEvent',function(veh,evt)
  local ok,err=pcall(M.onVehicleBump,veh,evt)
  if not ok then print('[ICONIC HEIST] vehicle bump hook error: '..tostring(err)) end
 end)
 -- случайные события включены сразу после загрузки
 randomEnabled=true;M.randomEvents=true
 Override('VehicleComponent','OnVehicleNotifyPassengersOfCollision',function(self,evt,wrapped)
  local ok,hold=pcall(function() return M.holdsVehicle(self:GetVehicle()) end)
  if ok and hold then return false end
  return wrapped(evt)
 end)
 log('0.20.3 READY step='..M.director.step..' voice='..((M.voiceWarnings~=false) and 'ON' or 'OFF'))
end)
M.extras=require('extras')
M.extras.activate=vanillaActivate -- 0.19.36: extras.lua engagement watchdog
-- 0.19.38 (user report: police bail at chase start -> seat watchdog despawns
-- the scene): while the chase runs, keep every crew pair NEUTRAL to each
-- other (incl. officer<->officer - a mixed-status crew fought inside the car)
-- and re-seat anyone who leaves at once. beginGround restores hostility.
local chaseGuardCool=0
-- 0.20.0: пока экипаж "удерживается", реакции NPC выключены, поэтому удар
-- машины не заставляет их выходить
local held={}
function M.holdCrew(t,on)
 if on then
  for i=3,8 do
   local n=t[i]
   if n and not held[i] then
    if pcall(function() n:GetStimReactionComponent():Toggle(false) end) then held[i]=n end
   end
  end
  return
 end
 for _,n in pairs(held) do pcall(function() n:GetStimReactionComponent():Toggle(true) end) end
 held={}
end
-- машина погони до финальной точки: пассажиры не реагируют на столкновения
function M.holdsVehicle(veh)
 local s=M.state
 if not (s=='drivers' or s=='inspect' or s=='countdown' or s=='watch') then return false end
 if escape and escape.braked then return false end
 local k=tostring(veh:GetEntityID().hash)
 return (entries[1] and entries[1].key==k) or (entries[2] and entries[2].key==k) or false
end
local function chaseGuard(t)
 -- 0.19.48: age restarts with every state, so only honour a stamp at most 1 s
 -- ahead (the guard went silent for as long as the previous state lasted)
 if age<chaseGuardCool and chaseGuardCool-age<=1 then return end
 chaseGuardCool=age+1
 local function pair(a,b)
  if not (a and b) then return end
  pcall(function()
   a:GetAttitudeAgent():SetAttitudeTowards(b:GetAttitudeAgent(),EAIAttitude.AIA_Neutral)
   b:GetAttitudeAgent():SetAttitudeTowards(a:GetAttitudeAgent(),EAIAttitude.AIA_Neutral)
  end)
 end
 for i=3,8 do for j=i+1,8 do pair(t[i],t[j]) end end
 for _,i in ipairs(M.FOES) do for _,j in ipairs(M.FOES) do
  if i~=j and t[i] and t[j] then pcall(function() t[i]:GetAttitudeAgent():SetAttitudeTowards(t[j]:GetAttitudeAgent(),EAIAttitude.AIA_Friendly) end) end
 end end
 -- после финальной точки никого не возвращаем в машину
 if escape and escape.braked then return end
 M.holdCrew(t,true)
 for i=3,8 do
  local n,ci=t[i],M.CAR[i]
  local c=entries[ci] and lookup(entries[ci])
  if n and c then
   pcall(function()
    if not Game.GetMountingFacility():IsMountedToAnything(n:GetEntityID()) then
     seat(n,c,M.SLOT[i])
     trace('G chase re-seat '..i)
    end
   end)
  end
 end
end
-- после высадки: мигалки основной машины горят без сирены
function M.lightsKeep()
 if not (M.state=='exit' or M.state=='ground' or M.state=='aftermath') or not entries[1] then return end
 local now=os.clock()
 if now<(M.lightsNext or 0) then return end
 M.lightsNext=now+1
 local car=Game.FindEntityByID(entries[1].id)
 if not car then return end
 local ps=car:GetVehiclePS()
 if ps:GetSirenLightsState()~=true then car:GetVehicleComponent():ToggleLightsAndSirens(true,false) end
end
-- в бою все копы получают урон: снимаем бессмертие и неуязвимость
function M.mortalLaw()
 if M.state~='ground' then return end
 local now=os.clock()
 if now<(M.mortalNext or 0) then return end
 M.mortalNext=now+2
 local gm=Game.GetGodModeSystem()
 for _,u in ipairs(M.allLawUnits()) do
  local id=u.n:GetEntityID()
  if gm:HasGodMode(id,gameGodModeType.Immortal) or gm:HasGodMode(id,gameGodModeType.Invulnerable) then
   gm:ClearGodMode(id,'Default')
   if gm:HasGodMode(id,gameGodModeType.Immortal) or gm:HasGodMode(id,gameGodModeType.Invulnerable) then
    print('[ICONIC HEIST] still protected: '..u.label..' '..tostring(u.n:GetRecordID().value))
   end
  end
 end
end
function M.psychoTick()
 if not M.arasakaEvent or not (M.state=='ground' or M.state=='aftermath') then return end
 local e=entries[6]
 if not (e and e.psycho) then return end
 local n=Game.FindEntityByID(e.id)
 if n then M.psycho.tick(n,M.allLawUnits(),M.extras.move,os.clock()) end
end
-- экипаж тарана после высадки всегда имеет цель среди бандитов
function M.ramHunt()
 if M.state~='ground' or M.angry or not M.ram.crew then return end
 local foes={}
 for _,i in ipairs(M.FOES) do
  local n=entries[i] and Game.FindEntityByID(entries[i].id)
  if n then foes[#foes+1]={n=n} end
 end
 if #foes==0 then return end
 local now=os.clock()
 for _,c in ipairs(M.ram.crew) do
  local n=c.out and now-c.out>3 and not c.posing and Game.FindEntityByID(c.id)
  if n then
   c.hunt=c.hunt or {}
   if c.hold then pcall(function() n:GetAIControllerComponent():StopExecutingCommand(c.hold,true) end);c.hold=nil end
   M.psycho.tick(n,foes,M.extras.move,now,c.hunt,true)
  end
 end
end
-- пока идет погоня, бандиты не замечают V (если он сам не стрелял по ним)
function M.blindBandits()
 local s=M.state
 if not (s=='drivers' or s=='mounting' or s=='inspect' or s=='countdown' or s=='watch') then return end
 if M.angry or M.banditAngry then return end
 local now=os.clock()
 if now<(M.blindNext or 0) then return end
 M.blindNext=now+.25
 local v=Game.GetPlayer()
 for _,i in ipairs(M.FOES) do
  local n=entries[i] and Game.FindEntityByID(entries[i].id)
  if n then
   pcall(function()
    n:GetAttitudeAgent():SetAttitudeTowards(v:GetAttitudeAgent(),EAIAttitude.AIA_Neutral)
    v:GetAttitudeAgent():SetAttitudeTowards(n:GetAttitudeAgent(),EAIAttitude.AIA_Neutral)
   end)
   pcall(function() n:GetSensesComponent():Toggle(false) end)
   pcall(function() n:GetTargetTrackerComponent():ClearThreats() end)
  end
 end
end
-- здоровье водителя и напарника в бою только убывает
function M.noHeal()
 if M.state~='ground' then return end
 local now=os.clock()
 local pools=Game.GetStatPoolsSystem()
 for _,i in ipairs({3,5}) do
  local e=entries[i]
  local n=e and Game.FindEntityByID(e.id)
  if n and not n:IsDead() then
   e.fightAt=e.fightAt or now
   if now-e.fightAt>3 then -- первые секунды идет начальная настройка здоровья
    local id=n:GetEntityID()
    local hp=pools:GetStatPoolValue(id,gamedataStatPoolType.Health,true)
    if e.low and hp>e.low+.2 then pools:RequestSettingStatPoolValue(id,gamedataStatPoolType.Health,e.low,n,true)
    else e.low=hp end
   end
  end
 end
end
-- четверо бандитов: пока V не помогает, копы неизбежно проигрывают
function M.outgunned()
 if M.state~='ground' or not M.fourBandits then return end
 local foe
 for _,i in ipairs(M.FOES) do
  local e=entries[i]
  if e then
   if e.hitByV then return end
   local n=Game.FindEntityByID(e.id)
   if n and not n:IsDead() and not n:IsDefeated() then foe=foe or n end
  end
 end
 if not foe then return end
 local now=os.clock()
 local e=entries[3]
 if not e then return end
 e.drainAt=e.drainAt or now+4
 if now<e.drainAt then return end
 e.drainAt=now+1.5
 local pools=Game.GetStatPoolsSystem()
 for _,u in ipairs(M.allLawUnits()) do
  pcall(function() pools:RequestChangingStatPoolValue(u.n:GetEntityID(),gamedataStatPoolType.Health,-7,foe,false,true) end)
 end
end
-- награда 5-15 тысяч, если последнего бандита добил V
function M.reward()
 if not M.fourBandits then return end
 local last,at=nil,-1
 for _,i in ipairs(M.FOES) do
  local e=entries[i]
  if e and e.diedAt and (e.diedAt>at or e.diedAt==at and e.lastByV) then last,at=e,e.diedAt end
 end
 if not (last and last.lastByV) or last.paid then return end
 last.paid=true
 local sum=math.random(5000,15000)
 Game.GetTransactionSystem():GiveItem(Game.GetPlayer(),ItemID.FromTDBID(TweakDBID.new('Items.money')),sum)
 print('[ICONIC HEIST] reward '..sum)
end
M.extraTick=function()
 M.safe('noheal',M.noHeal);M.safe('outgunned',M.outgunned)
 M.safe('ramhunt',M.ramHunt);M.safe('blind',M.blindBandits)
 M.safe('lights',M.lightsKeep);M.safe('mortal',M.mortalLaw);M.safe('psycho',M.psychoTick)
 if M.state=='idle' or M.state=='cleanup' then M.crash.cancel();M.ram.reset() else M.crash.tick();M.ram.tick(M.state);M.extras.ramKey=M.ram.key end
 if M.state=='idle' or M.state=='aftermath' then M.markPending=false
 elseif M.markPending and M.marker then
  -- «!» в погоне Arasaka - на киберпсихе; синий значок - когда бандитов четверо
  local e
  if M.arasakaEvent then e=entries[6] elseif M.fourBandits then e=entries[2] else M.markPending=false end
  if e then -- пока участник не появился, ждём
   local ok,n=pcall(function() return Game.FindEntityByID(e.id) end)
   if ok and n then M.marker.on(n,M.fourBandits and 'crime' or 'psycho');M.markPending=false end
  end
 end
 local t={}
 for i=1,8 do if entries[i] then pcall(function() t[i]=Game.FindEntityByID(entries[i].id) end) end end
 -- свои остаются нейтральными к V, пока он сам не напал
 if (M.badlands or M.arasakaEvent) and not M.angry then
  for _,u in ipairs(M.allLawUnits()) do M.militech.calm(u.n,M.arasakaEvent) end
 end
 M.safe('guardscan',M.guardScan);M.safe('neutral',M.keepNeutral)
 M.syncRegistry()
 M.extras.tick(M.state,t)
 if M.state=='drivers' or M.state=='inspect' or M.state=='countdown' or M.state=='watch' then
  pcall(chaseGuard,t)
 end
end
-- новая игровая сессия (загрузка после смерти, выход в меню): прежних
-- участников больше нет, всё забываем и начинаем с чистого листа
function M.resetDrive()
 chase,followAt,origin,axis,refollowAt=nil,nil,nil,nil,nil
 extended,farTime=false,0
 closeMode,prevQ,prevP,stopped=nil,nil,nil,nil
 combat,escape,route,panic,mon=nil,nil,nil,nil,nil
 queued,scanned,dest,mapController,picking=nil,nil,nil,nil,false
 signalActive,untilAge,signalText=false,nil,'Signals: idle'
 departAt,departTry,chaseGuardCool=0,0,0
 supportList,supportNext,targetNext,capTicks={},0,0,0
 for k in pairs(equipAt) do equipAt[k]=nil end
 results={}
end
function M.hardReset(why)
 log('session reset: '..why)
 local here=false -- участники всё ещё в мире (ложное срабатывание)?
 pcall(function() here=lookup(entries[1])~=nil end)
 if here then pcall(poseStop) else poseDev,poseBusy,poseID=nil,false,nil end
 for _,e in pairs(entries) do
  pcall(function()
   local v=lookup(e)
   if v then
    if e.dynamic then Game.GetDynamicEntitySystem():DeleteEntity(e.id) else exEntitySpawner.Despawn(v) end
   end
  end)
 end
 if M.marker then if here then M.marker.off() else M.marker.forget() end end
 entries={};trafficID=nil;leadKey=nil;anchor,heading=nil,nil
 M.state='idle';age,tick,missing,stable=0,0,0,0
 randomEvent,auto,direct=false,false,false
 M.resetDrive()
 M.road,M.angry,M.angerPending,M.hp,M.lootJob,M.lootName,M.laneFollow=nil,nil,nil,nil,nil,nil,nil;M.rifle=nil;M.wantStart=nil;M.roadMemo={};M.smoking=nil;M.turned=nil
 M.armTry,M.angryWatch,M.alertUntil,M.hintAt=nil,nil,nil,nil
 M.seenPending,M.chaseSeen=false,false
 M.randomPending,M.playerVehicleWait,M.randomLabel,M.exitInfo=false,nil,nil,nil
 if M.militech then M.militech.reset() end
 if M.arasaka then M.arasaka.reset() end
 if M.amazon then M.amazon.pending=nil;M.amazon.session=0 end
 M.arasakaEvent=false
 M.syncRegistry(true)
 M.notes.reset();M.extras.reset()
 pcall(cue,0)
 M.last='Новая игровая сессия'
end
function M.onPlayerDeath()
 log('V died - scene on hold until load')
 pcall(cue,0)
 if signalActive then pcall(signal,false) end
end
function M.safe(tag,fn,...)
 local ok,err=pcall(fn,...)
 if not ok and M.warned[tag]~=tostring(err) then M.warned[tag]=tostring(err);print('[ICONIC HEIST] '..tag..': '..tostring(err)) end
end
registerForEvent('onUpdate',function(dt)
 if M.director.update(M,dt)~='play' then return end
 if not M.setting('IsModEnabled') then
  M.wantStart=nil
  if M.state~='idle' then M.safe('disable',function() M.cleanup('mod disabled') end) end
  return
 end
 M.safe('posewatch',M.poseWatch);M.safe('poses',M.posesTick)
 M.safe('loot',M.lootTick);M.safe('notes',M.notes.tick);M.safe('extras',M.extraTick);M.safe('pose',poseTick)
 M.safe('siren',M.sirenKeep);M.safe('seen',M.watchSeen)
 M.safe('smoke',M.smokeTick);M.safe('voice',M.voiceTickGain);M.safe('roads',M.rememberRoads);M.safe('retry',M.retryStart);M.safe('traffic',M.thinTraffic)
 if M.hintAt and os.clock()>=M.hintAt then
  M.hintAt=nil
  if M.state~='idle' then
   -- Arasaka: пока не собраны все шесть предметов (pick() вернет nil - молчим)
   local hint
   if M.arasakaEvent then hint=M.amazon.pick() and 'Рядом с вами погоня, там может быть ценное снаряжение' or nil
   else hint=M.fourBandits and 'Следуй за синим значком, а после боя осмотри тело бандита' or nil end
   if hint then
    if not M.arasakaEvent then M.director.hinted=true;saveSettings() end
    pcall(function() Game.GetPlayer():SetWarningMessage(hint) end)
   end
  end
 end
 if M.state=='watch' and entries[2] then
 local e=entries[2];local ok,v=pcall(function()return impact(lookup(e))end);if ok then e.peak=math.max(e.peak or 0,v) end end
 if mon then adGuard(adTick,dt) end;M.safe('random',randomEventsTick,dt);guard(update,dt) end)
registerForEvent('onShutdown',function() if M.extras then pcall(M.extras.calmStreet) end;if M.state~='idle' then M.cleanup('shutdown') end;saveSettings() end)
registerForEvent('onOverlayOpen',function() visible=true end)
registerForEvent('onOverlayClose',function() visible=false end)
local function routeUI()
 if M.state=='exit' or M.state=='ground' or M.state=='aftermath' then return end
 if M.randomPending then ImGui.Text('AUTO: waiting for seats') end
 if M.randomLabel and (M.state=='watch' or M.state=='countdown') then ImGui.Text(M.randomLabel) end
 if escape and (M.state=='watch' or M.state=='countdown') then
  if escape.behind then ImGui.Text(string.format('NCPD behind: %.1fs',escape.behind)) end
  ImGui.Text('XYZ '..escape.status)
  ImGui.Text(string.format('Travel: %.1f / %d m',escape.metres,escape.limit))
  ImGui.Text('Finale: '..escape.phase)
  if M.state=='watch' then ImGui.Text(string.format('Timer: %.0f / 300 s',age)) end
  if escape.range then
   ImGui.Text(string.format('VOICE OUT | %.1fm | cues %d',escape.range,escape.count or 0))
   if escape.lastVoice and age-escape.lastVoice<1.5 and escape.range<=70 then ImGui.Text(escape.cueOK and ('NCPD line '..(1+(escape.count-1)%3)) or 'Cue write failed') end
  end
  if escape.best then ImGui.Text(string.format('Closest XY: %.1f m | height diff: %.1f m',escape.best,escape.dz)) end
  return
 end
end
registerForEvent('onDraw',function()
 if not visible then return end
 if ImGui.Begin('ICONIC HEIST 0.20.3') then
  if ImGui.BeginTabBar('PCTabs') then
  if ImGui.BeginTabItem('Diagnostics') then
  if M.state=='idle' then
   local rt=ImGui.Button(randomEnabled and 'RANDOM EVENTS: ON' or 'ENABLE RANDOM EVENTS')
   if rt then M.toggleRandomEvents() end
   if randomEnabled then ImGui.Text(string.format('Next event in ~%.0f min',M.director.remaining()/60)) end
   if ImGui.Button('G - RANDOM PURSUIT + SHOOTOUT') then M.randomStart(true,true) end
   if ImGui.Button('TEST - ARASAKA') then M.forceArasaka=true;M.randomStart(true,true) end
   if ImGui.Button('TEST - 4 BANDITS') then M.forceFour=true;M.randomStart(true,true) end
   if ImGui.Button('F - RANDOM DUO') then M.randomStart(true,false) end
   if ImGui.Button('E - RANDOM SOLO') then M.randomStart(false,false) end
   if mon then
    if ImGui.Button('STOP + SAVE') then adGuard(adStop,'manual') end
   elseif ImGui.Button('START AUTODRIVE MONITOR') then adGuard(adStart) end
   ImGui.Text(M.last or '')
   local scan=ImGui.Button('SCAN SPLINE API')
   if scan or ImGui.Button('SAMPLE CAR IN FOCUS') then
    local ok,msg=pcall(research,scan and 'scan' or 'focus');M.last=ok and 'Saved IconicHeist-racing.txt' or tostring(msg);log(M.last)
   end
  end
  if not M.randomPending and M.state=='inspect' and dynamic and stable>=8 then
   if scanned==run then ImGui.Text(scanStatus) end
   if ImGui.Button('SCAN DRIVER AI') then local ok,msg=pcall(behaviorReport);M.last=ok and 'Saved IconicHeist-behavior.txt' or tostring(msg) end
  end
  if not M.randomPending and M.state=='inspect' and dynamic and stable>=8 and not signalActive then
   if ImGui.Button('COMBAT OBSERVE - NO MAP') then M.testQuartz(true,true,true,false,nil,false,true) end
   if ImGui.Button('PANIC PRIORITY - NO MAP') then M.testQuartz(true,true,true,false,nil,true) end
  end
  if combat and M.state=='watch' then ImGui.Text('COMBAT '..combat.label) end
  if panic and M.state=='watch' then ImGui.Text('PANIC '..panic.label) end
  routeUI()
  if closeMode and not escape and not route and not panic and not combat and (M.state=='watch' or M.state=='countdown') then ImGui.Text('CLOSE active - no Green Route') end
  if route and (M.state=='watch' or M.state=='countdown') then ImGui.Text('GREEN: '..route.status) end
  if M.state=='exit' then ImGui.Text(M.exitInfo or 'G exiting') end
  if M.state=='exit' or M.state=='ground' then
   local btnLabel=M.badlands and 'ПОДМОГА: прицельный боец Militech в бой' or 'ПОДМОГА: прицельный полицейский в бой'
   if ImGui.Button(btnLabel) then
    local c=Game.GetTargetingSystem():GetLookAtObject(Game.GetPlayer(),false,false)
    if not c then M.last=M.badlands and 'G support: наведись на бойца Militech' or 'G support: наведись на полицейского'
    elseif not isPoliceNPC(c) then M.last=M.badlands and 'G support: цель не боец Militech' or 'G support: цель не полицейский'
    else
     local ok,res=pcall(enlistSupport,c,'Support')
     M.last=not ok and ('G support: '..tostring(res)) or res and 'G support: в бою' or 'G support: не подключён (уже в бою, лимит 4, ранен или нет цели)'
    end
   end
  end
  ImGui.Text('State: '..M.state); ImGui.Text('Last: '..M.last)
  if M.state=='idle' then
   ImGui.Text('On foot: clear 30 m AHEAD on a level road.')
   ImGui.Text('Keep 4 m clear on the left.')
   if ImGui.Button(audioMode3d and 'VOICE: 3D ON NCPD CAR' or 'VOICE: 2D ALWAYS CLEAR') then
    audioMode3d=not audioMode3d;M.last='Voice mode: '..(audioMode3d and '3D attached to car' or '2D dialogue mixer');log(M.last)
   end
   if ImGui.Button('CHECK PLAYER / TRAFFIC') then M.control() end
   if ImGui.Button('B - BASE QUARTZ + INSTANT') then M.spawnPair(true,false,'B',true) end
   if ImGui.Button('A - INSTANT SEATS') then M.spawnPair(true) end
   if ImGui.Button('STANDARD CARS - INSTANT') then M.spawnPair(true,false,true) end
   if ImGui.Button('EMPTY CARS ONLY') then M.spawnPair() end
   ImGui.Separator()
  elseif M.state=='blocked' or M.state=='cleanup' then ImGui.Text('Monitoring IDs. Exit test vehicles.')
  else
   if M.state=='parked' and ImGui.Button('ADD DRIVERS') then M.addDrivers() end
   if M.fileError then ImGui.Text('File failed: see CET console') end
   if not M.randomPending and M.state=='inspect' and dynamic and stable>=8 then
    ImGui.Text('Experimental - crash possible')
    if not signalActive and age<=38 and ImGui.Button('TEST LIGHTS + SIREN (6s)') then M.preview() end
    if not signalActive and ImGui.Button('CHASE - CLOSE (90s)') then M.testQuartz(true,true,true) end
    if not signalActive and ImGui.Button('CHASE - EXTENDED (90s)') then M.testQuartz(true,true) end
    if not signalActive and ImGui.Button('CHASE - DIRECT FOLLOW') then M.testQuartz(true) end
    if not signalActive and ImGui.Button('TEST QUARTZ ONLY') then M.testQuartz() end
   end
   ImGui.Text(signalText)
   if untilAge and ImGui.Button('STOP SIGNALS') then signal(false) end
   if ImGui.Button('Cleanup') then M.cleanup() end
   if M.state=='inspect' then for _,msg in ipairs(results) do ImGui.Text(msg) end end
  end
  ImGui.EndTabItem()
  end
  if ImGui.BeginTabItem('Settings') then
   ImGui.Text('Полиция по кругу: 8-15, 15-25, 25-45 мин. Arasaka: 20-25 мин')
   ImGui.Text(string.format('Следующее событие через ~%.0f мин игры',M.director.remaining()/60))
   local okC,ch,v=pcall(ImGui.Checkbox,'Громкоговоритель Arasaka',M.voiceWarnings~=false)
   if okC and ch~=nil then
    local newVal=(type(v)=='boolean') and v or ch
    if newVal~=(M.voiceWarnings~=false) then
     M.voiceWarnings=newVal;saveSettings();log('Предупреждения полиции: '..(newVal and 'ВКЛ' or 'ВЫКЛ'))
    end
   end
   ImGui.Text('Фразы громкоговорителя повторяются раз в 2 минуты')
   ImGui.Text('Настройки сохраняются в IconicHeist-settings.txt')
   ImGui.EndTabItem()
  end
  ImGui.EndTabBar()
 end
 end
 ImGui.End()
end)
return M