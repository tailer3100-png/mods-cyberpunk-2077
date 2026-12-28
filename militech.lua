-- ICONIC HEIST: в Пустошах (Badlands) вместо NCPD в погоне и таране участвует Милитех.
-- Используются только модели бойцов Militech и исключительно внедорожники Militech
-- (Chevalier Emperor в раскраске Милитеха), без «Гончего» (Hellhound).
local T={
 CARS={
  'Vehicle.v_standard3_chevalier_emperor_militech',
  'Vehicle.v_standard3_chevalier_emperor_militech_wasteland_prevention',
  'Vehicle.v_standard3_chevalier_emperor_militech_wasteland_prevention_2',
  'Vehicle.v_standard3_chevalier_emperor_militech_wasteland_heavy_prevention',
  'Vehicle.v_standard3_chevalier_emperor_militech_border_prevention',
 },
 seen={},
}
local SKIP={'netrunner','sniper','heavy','drone','robot','mech','android','max_?tac','melee','netwatch','corpse','dead','barghest'}
local found,validCars
local function exists(id)
 local ok,r=pcall(function() return TweakDB:GetRecord(id) end)
 return ok and r~=nil
end
local function hasInline(n) return type(n)=='string' and n:find('_inline',1,true)~=nil end
-- автоматическое определение Пустошей (Badlands, в т.ч. SouthBadlands / NorthBadlands
-- и все вложенные подрайоны через цепочку ParentDistrict и пресет BadlandsPrevention)
function T.isBadlands()
 local ok,res=pcall(function()
  local ps=Game.GetScriptableSystemsContainer():Get(CName.new('PreventionSystem'))
  if not ps then return false end
  local d=ps:GetCurrentDistrict()
  if not d then return false end
  local okB,ib=pcall(function() return d:IsBadlands() end)
  if okB and ib==true then return true end
  local okP,pid=pcall(function() return tostring(d:GetPresetID().value or d:GetPresetID()) end)
  if okP and pid and pid:lower():find('badlands',1,true) then return true end
  local r=d:GetDistrictRecord()
  local guard=0
  while r and guard<8 do
   guard=guard+1
   local en=''
   pcall(function() en=r:EnumName() or '' end)
   if en=='' then pcall(function() en=tostring(r:GetID().value or r:GetID()) end) end
   local l=en:lower()
   if l:find('badlands',1,true) or l:find('lagunabend',1,true) then return true end
   local nxt
   pcall(function() nxt=r:ParentDistrict() end)
   if not nxt or nxt==r then break end
   r=nxt
  end
  return false
 end)
 return ok and res==true
end
local function discover()
 if found then return found end
 local f={wa={},ma={}};local strict={wa={},ma={}}
 local ok,err=pcall(function()
  for _,r in ipairs(TweakDB:GetRecords('gamedataCharacter_Record')) do
   local n=r:GetID().value;local l=n and n:lower() or ''
   local sex=l:match('_(wa)$') or l:match('_(ma)$')
   if sex and l:find('militech',1,true) and l:find('ranged',1,true) and not hasInline(n) then
    local bad=false
    for _,s in ipairs(SKIP) do if l:find(s) then bad=true;break end end
    if not bad and exists(n) then
     table.insert(f[sex],n)
     -- обычные бойцы, а не персонажи из заданий
     if l:find('^character%.militech_') then table.insert(strict[sex],n) end
    end
   end
  end
 end)
 if not ok then print('[ICONIC HEIST] militech search: '..tostring(err));return f end
 for _,sex in ipairs({'wa','ma'}) do
  if #strict[sex]>0 then f[sex]=strict[sex] end
  table.sort(f[sex])
  print('[ICONIC HEIST] militech '..sex..' ('..#f[sex]..'): '..table.concat(f[sex],', '))
 end
 found=f
 return f
end
local function cars()
 if validCars then return validCars end
 validCars={}
 for _,id in ipairs(T.CARS) do
  local l=id:lower()
  if not l:find('hellhound',1,true) and exists(id) then validCars[#validCars+1]=id end
 end
 return validCars
end
function T.car()
 local list=cars()
 if #list>0 then return list[math.random(#list)] end
 return exists(T.CARS[1]) and T.CARS[1] or nil
end
function T.pick(sex)
 local list=discover()[sex]
 if list and #list>0 then return list[math.random(#list)] end
 local other=sex=='wa' and discover().ma or discover().wa
 if other and #other>0 then return other[math.random(#other)] end
end
function T.isUnit(npc)
 if not npc then return false end
 local okN,isN=pcall(function() return npc:IsNPC() end)
 if not okN or isN~=true then return false end
 local okR,rid=pcall(function() return npc:GetRecordID() end)
 if not okR or not rid then return false end
 local s=tostring(rid.value or rid):lower()
 if s:find('militech',1,true) and not s:find('barghest',1,true) then return true end
 local okA,aff=pcall(function() return TweakDBInterface.GetCharacterRecord(rid):Affiliation():Type() end)
 return okA and tostring(aff):lower():find('militech',1,true)~=nil
end
-- Милитех в роли местных правоохранителей Пустошей: общая группа отношений и
-- полицейский пресет реакции, чтобы бойцы не переходили во враждебность к V
-- от стрельбы по бандитам рядом, но штатно отвечали на прямую агрессию игрока.
function T.calm(npc,keepGroup)
 pcall(function()
  local k=tostring(npc:GetEntityID().hash)
  if T.seen[k] then return end
  local a,b=npc:GetAttitudeAgent(),Game.GetPlayer():GetAttitudeAgent()
  -- не сбрасываем уже включённую враждебность (если игрок уже напал на бойцов)
  if a:GetAttitudeTowards(b)==EAIAttitude.AIA_Hostile then T.seen[k]=true;return end
  -- keepGroup: бойцам Arasaka не даём полицейскую группу (синие значки)
  if not keepGroup then pcall(function() a:SetAttitudeGroup(CName.new('police')) end) end
  a:SetAttitudeTowards(b,EAIAttitude.AIA_Neutral)
  b:SetAttitudeTowards(a,EAIAttitude.AIA_Neutral)
  if not keepGroup then
  pcall(function()
   local rc=npc.GetStimReactionComponent and npc:GetStimReactionComponent() or npc.reactionComponent
   local pr=TweakDBInterface.GetReactionPresetRecord(TweakDBID.new('ReactionPresets.Police_Aggressive'))
   if rc and pr then rc:SetReactionPreset(pr) end
  end)
  end
  T.seen[k]=true
 end)
end
function T.reset() T.seen={} end
return T
