-- ICONIC HEIST 0.20.0: погоня Arasaka (только Найт-Сити): джип Arasaka и бойцы Arasaka.
-- Точные имена записей подбираются в TweakDB во время игры.
local A={seen={}}
local CARS={
 'Vehicle.v_standard3_chevalier_emperor_arasaka',
 'Vehicle.v_standard3_chevalier_emperor_arasaka_player',
}
local SKIP={'netrunner','sniper','heavy','drone','robot','mech','android','max_?tac','melee','netwatch','corpse','dead','ninja','smasher'}
local people,cars
local function exists(id)
 local ok,r=pcall(function() return TweakDB:GetRecord(id) end)
 return ok and r~=nil
end
local function findCars()
 if cars then return cars end
 local out,have,all={},{},{}
 for _,id in ipairs(CARS) do
  if not id:find('_player',1,true) and exists(id) then out[#out+1]=id;have[id]=true end
 end
 local ok,err=pcall(function()
  for _,r in ipairs(TweakDB:GetRecords('gamedataVehicle_Record')) do
   local n=r:GetID().value;local l=n and n:lower() or ''
   if l:find('arasaka',1,true) and not l:find('_inline',1,true) then
    all[#all+1]=n
    -- только джипы Emperor: без разбитых, декораций и машин игрока
    if l:find('chevalier_emperor',1,true) and not have[n] and not l:find('destr',1,true)
     and not l:find('deco',1,true) and not l:find('player',1,true) and not l:find('disabled',1,true) then
     out[#out+1]=n;have[n]=true
    end
   end
  end
 end)
 if not ok then print('[ICONIC HEIST] arasaka car search: '..tostring(err));return out end
 print('[ICONIC HEIST] arasaka vehicles in TweakDB ('..#all..'): '..table.concat(all,', '))
 print('[ICONIC HEIST] arasaka jeeps used ('..#out..'): '..table.concat(out,', '))
 cars=out
 return out
end
-- запас: любая женская запись Arasaka, чтобы женщина в экипаже была всегда
local function anyWomen()
 local out={}
 pcall(function()
  for _,r in ipairs(TweakDB:GetRecords('gamedataCharacter_Record')) do
   local n=r:GetID().value;local l=n and n:lower() or ''
   if l:find('arasaka',1,true) and not l:find('_inline',1,true) then
    local path=''
    pcall(function() path=tostring(TweakDB:GetFlat(n..'.entityTemplatePath')):lower() end)
    local s=l..' '..path
    local woman=l:find('_wa$') or l:find('_wa_') or l:find('female',1,true) or l:find('woman',1,true) or path:find('_wa.ent',1,true) or path:find('woman',1,true)
    local bad=false
    for _,x in ipairs(SKIP) do if x~='heavy' and x~='melee' and s:find(x) then bad=true;break end end
    if woman and not bad and exists(n) then out[#out+1]=n end
   end
  end
 end)
 table.sort(out)
 print('[ICONIC HEIST] arasaka women, wide search ('..#out..'): '..table.concat(out,', '))
 return out
end
local function findPeople()
 if people then return people end
 local f={wa={},ma={}};local strict={wa={},ma={}}
 local ok,err=pcall(function()
  for _,r in ipairs(TweakDB:GetRecords('gamedataCharacter_Record')) do
   local n=r:GetID().value;local l=n and n:lower() or ''
   local sex=l:match('_(wa)$') or l:match('_(ma)$')
   if sex and l:find('arasaka',1,true) and l:find('ranged',1,true) and not l:find('_inline',1,true) then
    local bad=false
    for _,s in ipairs(SKIP) do if l:find(s) then bad=true;break end end
    if not bad and exists(n) then
     table.insert(f[sex],n)
     if l:find('^character%.arasaka_') then table.insert(strict[sex],n) end
    end
   end
  end
 end)
 if not ok then print('[ICONIC HEIST] arasaka search: '..tostring(err));return f end
 for _,sex in ipairs({'wa','ma'}) do
  if #strict[sex]>0 then f[sex]=strict[sex] end
  table.sort(f[sex])
  print('[ICONIC HEIST] arasaka '..sex..' ('..#f[sex]..'): '..table.concat(f[sex],', '))
 end
 if #f.wa==0 then f.wa=anyWomen() end
 people=f
 return f
end
function A.car()
 local list=findCars()
 if #list>0 then return list[math.random(#list)] end
end
function A.pick(sex)
 local all=findPeople()
 local list=all[sex]
 if #list==0 then list=sex=='wa' and all.ma or all.wa end
 if #list>0 then return list[math.random(#list)] end
end
function A.available() return A.car()~=nil and A.pick('ma')~=nil end
function A.isUnit(npc)
 if not npc then return false end
 local ok,res=pcall(function()
  if not npc:IsNPC() then return false end
  local rid=npc:GetRecordID()
  return tostring(rid.value or rid):lower():find('arasaka',1,true)~=nil
 end)
 return ok and res==true
end
function A.reset() A.seen={} end
return A
