-- Нейтралитет к V и обход машин полицейскими (0.19.36)
-- 0.19.36: движение переведено на доказанный рецепт (AIMoveToCommand через
-- AINPCCommandEvent - как в 0.19.31, orphans.swift), добавлены LOS-триггер
-- (машина напротив - обход даже с малой дистанции) и вступление в бой через
-- vanillaActivate (hostile attitude + combat target + threat persistence).
local E={wp={},next=0}
local function alive(n) local ok,r=pcall(function() return not (n:IsDead() or n:IsDefeated()) end) return ok and r end
-- proven movement recipe (0.19.31, orphans.swift): push the NPC toward the
-- FOE ENTITY with AIMoveToCommand (AIPositionSpec.SetEntity) delivered as
-- AINPCCommandEvent. The navmesh routes him AROUND obstacles (cars) himself.
-- 0.19.36: entity targets only - the hand-built world positions of 0.19.36
-- teleported officers through the floor (SetWorldPosition took script_ref
-- and silently produced an empty target).
local function advanceMove(n,foe,dist)
 local ok,err=pcall(function()
  local spec=AIPositionSpec.new()
  pcall(function() AIPositionSpec.SetEntity(spec,foe) end)
  pcall(function() if not spec.entity then spec.entity=foe end end)
  local cmd=assert(NewObject('handle:AIMoveToCommand'))
  cmd.movementTarget=spec
  cmd.desiredDistanceFromTarget=dist or 2.5
  cmd.movementType=moveMovementType.Run
  cmd.finishWhenDestinationReached=true
  cmd.rotateEntityTowardsFacingTarget=false
  cmd.ignoreNavigation=false
  local ev=assert(NewObject('handle:AINPCCommandEvent'));ev.command=cmd
  assert(n:QueueEvent(ev)~=false,'rejected')
 end)
 return ok,err
end
-- LOS probe: true = a static obstacle (car) between officer and suspect
-- (SyncRaycastByCollisionGroup returns hit==true, 0.19.31 recipe)
local function losBlocked(a,b)
 local blocked=false
 pcall(function()
  local sq=Game.GetSpatialQueriesSystem()
  if sq then
   local hit=sq:SyncRaycastByCollisionGroup(
    Vector4.new(a.x,a.y,a.z+1.4,1),
    Vector4.new(b.x,b.y,b.z+1.2,1),CName.new('Static')) -- 0.19.48: CET has no n'..'
   blocked=(hit==true)
  end
 end)
 return blocked
end
-- officer stuck / cut off behind a car -> go round it or close in; an officer
-- who never entered combat gets the proven activation first
local function around(t,now)
 local s
 for _,i in ipairs({4,6,7,8}) do if t[i] and alive(t[i]) then s=t[i];break end end
 if not s then return end
 local q=s:GetWorldPosition()
 for _,i in ipairs({3,5}) do
  local n=t[i]
  if n and alive(n) then
   local p=n:GetWorldPosition()
   local w=E.wp[i] or {x=p.x,y=p.y,since=now,cool=0,eng=0};E.wp[i]=w
   if (p.x-w.x)^2+(p.y-w.y)^2>0.5 then w.x,w.y,w.since=p.x,p.y,now end
   local dx,dy=q.x-p.x,q.y-p.y;local d=math.sqrt(dx*dx+dy*dy)
   local melee=false
   if E.melee then pcall(function() melee=(n:GetRecordID()==TweakDBID.new(E.melee)) end) end
   local stop=melee and 1.5 or 8
   local blocked=losBlocked(p,q)
   -- 0.19.36: officer frozen without combat (e.g. behind the car) -> join in
   if E.activate and not n:IsPuppetInCombat() and now>=w.eng and d<30 then
    w.eng=now+6
    local okE=pcall(function() E.activate(n,s,'part '..i) end)
    print('[ICONIC HEIST] officer '..i..' activate='..tostring(okE))
   end
   -- trigger: stuck >=2s AND (line of sight blocked - the car-standoff case
   -- the old distance gate missed - or far / merely stuck)
   if now-w.since>=2 and now>=w.cool and (blocked or d>stop+1 or d>2.2) then
    local why,ddist
    for _,c in ipairs({1,2}) do
     if t[c] then
      local v=t[c]:GetWorldPosition()
      local k=((v.x-p.x)*dx+(v.y-p.y)*dy)/(d*d)
      if k>0 and k<1 and (p.x+dx*k-v.x)^2+(p.y+dy*k-v.y)^2<7.3 then
       why,ddist='around car '..c,(melee and 1.5 or 2.5)
       break
      end
     end
    end
    if not why and (melee or blocked or not n:IsPuppetInCombat()) then
     why,ddist='close in',(melee and 1.5 or 5)
    end
    if why then
     local okM,errM=advanceMove(n,s,ddist)
     w.cool=now+4
     print('[ICONIC HEIST] officer '..i..' '..why..' block='..tostring(blocked)..' '..tostring(okM or errM))
    end
   end
  end
 end
end
-- ===== погоня в городе: меньше трафика и бандит не отвлекается =====
local CHASE={drivers=true,inspect=true,countdown=true,watch=true}
-- убираются только машины; пешеходы не трогаются
local PER_PASS=8 -- сколько машин максимум убрать за один проход (раз в 0.5 с)
local C={on=false,clear=0,warned={}}
local function try(name,fn)
 local ok,err=pcall(fn)
 if not ok and not C.warned[name] then C.warned[name]=true;print('[ICONIC HEIST] '..name..': '..tostring(err)) end
 return ok
end
function E.calmStreet()
 if not C.on then return end
 C.on=false
 for _,b in pairs(C.suspects or {}) do pcall(function() b:GetSensesComponent():Toggle(true) end) end;C.suspects=nil
 print('[ICONIC HEIST] traffic restored')
end
-- убрать обычные машины перед погоней, только там, где V их не видит
local function clearAhead(t)
 local car=t[2] or t[1]
 local player=Game.GetPlayer()
 local c,f=car:GetWorldPosition(),car:GetWorldForward()
 local me,look=player:GetWorldPosition(),Game.GetCameraSystem():GetActiveCameraForward()
 local q=TSQ_ALL();q.maxDistance=110;q.testedSet=TargetingSet.Complete
 local a,b=Game.GetTargetingSystem():GetTargetParts(player,q)
 local mine=Game.GetMountedVehicle(player)
 local skip={}
 for _,v in ipairs({t[1],t[2],mine}) do if v then skip[tostring(v:GetEntityID().hash)]=true end end
 local n=0
 for _,part in ipairs(type(a)=='table' and a or b or {}) do
  pcall(function()
   local v=part:GetComponent():GetEntity()
   if n>=PER_PASS or not v:IsVehicle() then return end
   local k=tostring(v:GetEntityID().hash)
   if skip[k] or k==E.ramKey or v:IsPlayerVehicle() or v:IsQuest() then return end
   if not (v:IsInTrafficLane() or v:HasTrafficSlot()) then return end
   local p=v:GetWorldPosition()
   local dx,dy=p.x-c.x,p.y-c.y
   local ahead,side=dx*f.x+dy*f.y,math.abs(dx*f.y-dy*f.x)
   if ahead<12 or ahead>100 or side>14 then return end
   local mx,my=p.x-me.x,p.y-me.y
   local d=math.sqrt(mx*mx+my*my)
   if d<35 or (d<80 and (mx*look.x+my*look.y)/d>.3) then return end
   skip[k]=true;n=n+1
   v:Dispose()
  end)
 end
end
local function chaseTick(state,t,now)
 if not CHASE[state] or not (t[1] or t[2]) then E.calmStreet();return end
 if not C.on then
  C.on=true;C.next=0
  print('[ICONIC HEIST] traffic reduced')
 end
 if now>=C.clear then C.clear=now+.4;try('clear road',function() clearAhead(t) end) end
 -- бандит за рулём не замечает чужих копов и не ввязывается в бой
 C.suspects={t[4],t[6],t[7],t[8]}
 for _,i in ipairs({4,6,7,8}) do
  local s=t[i]
  if s then
   pcall(function() s:GetSensesComponent():Toggle(false) end)
   pcall(function() s:GetTargetTrackerComponent():ClearThreats() end)
  end
 end
end
-- водитель и пассажир банды - свои друг для друга
local function allies(t)
 for _,pair in ipairs({{4,6},{4,7},{4,8},{6,7},{6,8},{7,8}}) do
 local a,b=t[pair[1]],t[pair[2]]
 if a and b then
 pcall(function()
  local x,y=a:GetAttitudeAgent(),b:GetAttitudeAgent()
  y:SetAttitudeGroup(x:GetAttitudeGroup())
  x:SetAttitudeTowards(y,EAIAttitude.AIA_Friendly);y:SetAttitudeTowards(x,EAIAttitude.AIA_Friendly)
 end)
 pcall(function() a:GetTargetTrackerComponent():DeactivateThreat(b) end)
 pcall(function() b:GetTargetTrackerComponent():DeactivateThreat(a) end)
 end
 end
end
function E.tick(state,t)
 if state~='exit' and state~='ground' and state~='aftermath' then E.wp={};return end
 local now=os.clock()
 if now<E.next then return end
 E.next=now+0.5
 allies(t)
 chaseTick(state,t,now)
 if not (t[3] or t[5]) then return end
 if state=='exit' or state=='ground' then
  local ok,err=pcall(around,t,now)
  if not ok and not E.warned2 then E.warned2=true;print('[ICONIC HEIST] flank: '..tostring(err)) end
 end
end
E.move=advanceMove
function E.reset() E.wp={};E.next=0 end
return E
