-- ICONIC HEIST 0.20.2: пассажир в погоне Arasaka - киберпсих из банды водителя.
local P={cache={},bad={},real=false}
local function exists(id)
 local ok,r=pcall(function() return TweakDB:GetRecord(id) end)
 return ok and r~=nil
end
local function female(l)
 return l:find('female',1,true) or l:find('woman',1,true) or l:find('_fem',1,true) or l:find('_wa$') or l:find('_wa_')
end
-- записи киберпсихов этой банды (по имени или принадлежности)
local function search(token)
 if P.cache[token] then return P.cache[token] end
 local out={}
 local ok,err=pcall(function()
  for _,r in ipairs(TweakDB:GetRecords('gamedataCharacter_Record')) do
   local n=r:GetID().value;local l=n and n:lower() or ''
   if l:find('psycho',1,true) and not l:find('_inline',1,true) and not l:find('victim',1,true)
    and not l:find('dead',1,true) and not l:find('corpse',1,true) and not female(l) then
    local mine=l:find(token,1,true)~=nil
    if not mine then pcall(function() mine=tostring(r:Affiliation():Type()):lower():find(token,1,true)~=nil end) end
    if mine and exists(n) then out[#out+1]=n end
   end
  end
 end)
 if not ok then print('[ICONIC HEIST] psycho search: '..tostring(err));return out end
 print('[ICONIC HEIST] cyberpsycho '..token..' ('..#out..'): '..table.concat(out,', '))
 P.cache[token]=out
 return out
end
-- если записи киберпсиха нет, берём самого крепкого бойца банды
-- у банды есть рабочая запись киберпсиха (та же банда, что у водителя)
function P.has(gang)
 if not gang then return false end
 for _,n in ipairs(search(gang.token)) do if not P.bad[n] then return true end end
 return false
end
-- психа ТОЛЬКО из той же банды; если записи нет - nil (банда в погоне Arasaka не участвует)
function P.pick(gang)
 if not gang then return nil end
 local list={}
 for _,n in ipairs(search(gang.token)) do if not P.bad[n] then list[#list+1]=n end end
 if #list>0 then P.real=true;return list[math.random(#list)] end
 P.real=false
 do return nil end
 local strong,male={},{}
 for _,c in ipairs(gang.validChars or {}) do
  local l=c:lower()
  if not female(l) then
   male[#male+1]=c
   if l:find('elite',1,true) or l:find('boss',1,true) or l:find('grunt3',1,true) or l:find('_mb$') then strong[#strong+1]=c end
  end
 end
 local pool=#strong>0 and strong or male
 if #pool>0 then return pool[math.random(#pool)] end
end
local function alive(n)
 local ok,r=pcall(function() return not (n:IsDead() or n:IsDefeated()) end)
 return ok and r
end
local function far(a,b) return math.sqrt((a.x-b.x)^2+(a.y-b.y)^2) end
-- финал: псих сам ищет цель (ближайший боец, а если их не осталось - V)
-- и идёт к ней по навмешу в обход препятствий
function P.tick(n,units,move,now,s,keepV)
 s=s or P -- своё состояние у каждого охотника; keepV: V не цель
 if now<(s.next or 0) or not alive(n) then return end
 s.next=now+1
 local p=n:GetWorldPosition()
 local foe,best=nil,60
 for _,u in ipairs(units) do
  if alive(u.n) then
   local d=far(p,u.n:GetWorldPosition())
   if d<best then foe,best=u.n,d end
  end
 end
 if not foe and not keepV then
  local v=Game.GetPlayer()
  local d=far(p,v:GetWorldPosition())
  if d<40 then foe,best=v,d end
 end
 if not foe then return end
 local k=tostring(n:GetEntityID().hash)
 if s.key~=k or not s.pos or far(p,s.pos)>.8 then s.key,s.pos,s.since=k,{x=p.x,y=p.y,z=p.z},now end
 local hot=false
 pcall(function() hot=n:IsPuppetInCombat()==true end)
 pcall(function() n:GetAttitudeAgent():SetAttitudeTowards(foe:GetAttitudeAgent(),EAIAttitude.AIA_Hostile) end)
 pcall(function() n:GetSensesComponent():Toggle(true) end)
 pcall(function() TargetTrackingExtension.InjectThreat(n,foe,1.0,-1.0) end)
 -- и боец тоже видит охотника
 if foe~=Game.GetPlayer() then
  pcall(function() foe:GetAttitudeAgent():SetAttitudeTowards(n:GetAttitudeAgent(),EAIAttitude.AIA_Hostile) end)
  pcall(function() foe:GetSensesComponent():Toggle(true) end)
  pcall(function() TargetTrackingExtension.InjectThreat(foe,n,1.0,-1.0) end)
 end
 if not hot then
  pcall(function() NPCPuppet.ChangeHighLevelState(n,gamedataNPCHighLevelState.Combat) end)
  pcall(function() n.reactionComponent:TriggerCombat(foe) end)
 end
 -- стоит 3 с вдали от цели (или вне боя): отправляем к ней
 if now-s.since>=3 and (best>12 or not hot) then
  local ok,err=move(n,foe,2.5)
  s.since=now
  print('[ICONIC HEIST] moves to target '..tostring(ok or err))
 end
end
return P
