-- ICONIC HEIST 0.20.2: оружие с бандита в погоне Arasaka.
-- Каждое из шести выпадает, пока V его не подобрал; список подобранного хранится в сейве.
local A={pending=nil,session=0}
A.LIST={'Items.Preset_Warden_Amazon','Items.Preset_Ajax_Amazon','Items.Preset_Crusher_Amazon',
 'Items.Preset_Kyubi_Amazon','Items.Preset_Grit_Amazon','Items.Preset_Nekomata_Amazon'}
-- когда все шесть собраны: любое обычное оружие. Этот список - запасной, основной
-- собирается из всех базовых (_Default, без культового статуса) записей игры.
A.COMMON={'Items.Preset_Lexington_Default','Items.Preset_Unity_Default','Items.Preset_Nue_Default',
 'Items.Preset_Ajax_Default','Items.Preset_Copperhead_Default','Items.Preset_Masamune_Default',
 'Items.Preset_Saratoga_Default','Items.Preset_Crusher_Default','Items.Preset_Katana_Default'}
-- не оружие в руках V: импланты, гранаты, служебные записи
local SKIP={'mantis','strongarm','strong_arm','gorilla','nanowire','monowire','launcher','grenade','fists','cyberware','vehicle','turret','drone','test','iconic'}
local common
local function findCommon()
 if common then return common end
 local out={}
 local ok,err=pcall(function()
  for _,r in ipairs(TweakDB:GetRecords('gamedataWeaponItem_Record')) do
   local n=r:GetID().value
   if n and n:match('^Items%.Preset_[%a%d]+_Default$') then
    local l,bad=n:lower(),false
    for _,s in ipairs(SKIP) do if l:find(s,1,true) then bad=true;break end end
    if not bad then out[#out+1]=n end
   end
  end
 end)
 if not ok then print('[ICONIC HEIST] weapon search: '..tostring(err)) end
 if #out==0 then return A.COMMON end
 print('[ICONIC HEIST] common weapons ('..#out..'): '..table.concat(out,', '))
 common=out
 return out
end
local function exists(id)
 local ok,r=pcall(function() return TweakDB:GetRecord(id) end)
 return ok and r~=nil
end
local function system()
 local ok,s=pcall(function() return Game.GetScriptableSystemsContainer():Get('PoliceChaseSettings') end)
 if ok then return s end
end
local function mask()
 local ok,m=pcall(function() return system():GetAmazonMask() end)
 if ok and type(m)=='number' then return m end
 return A.session
end
local function has(m,i) return math.floor(m/2^(i-1))%2==1 end
-- ещё не подобранное оружие или nil, если собраны все
function A.pick()
 local m,left=mask(),{}
 for i,id in ipairs(A.LIST) do
  if not has(m,i) and exists(id) then left[#left+1]=id
  elseif not exists(id) then print('[ICONIC HEIST] amazon: no record '..id) end
 end
 if #left>0 then return left[math.random(#left)] end
end
function A.common()
 local ok={}
 for _,id in ipairs(findCommon()) do if exists(id) then ok[#ok+1]=id end end
 if #ok>0 then return ok[math.random(#ok)] end
end
function A.onItem(id)
 if not A.pending or id~=TweakDBID.new(A.pending) then return false end
 for i,name in ipairs(A.LIST) do
  local m=mask()
  if name==A.pending and not has(m,i) then
   A.session=m+2^(i-1)
   pcall(function() system():SetAmazonMask(A.session) end)
   print('[ICONIC HEIST] amazon: V took '..name)
  end
 end
 A.pending=nil
 return true
end
-- тир 5 для обычного оружия на теле
function A.tier5(corpse,name)
 local ts,stats=Game.GetTransactionSystem(),Game.GetStatsSystem()
 local a,b=ts:GetItemList(corpse)
 local list=type(a)=='table' and a or b
 if type(list)~='table' then return false end
 local st=gamedataStatType.Quality
 for _,d in ipairs(list) do
  if ItemID.GetTDBID(d:GetID())==TweakDBID.new(name) then
   local so=d:GetStatsObjectID()
   stats:RemoveAllModifiers(so,st,true)
   local m=gameConstantStatModifierData.new()
   m.statType=st;m.modifierType=gameStatModifierType.Additive;m.value=4 -- 4 = легендарное (тир 5)
   stats:AddSavedModifier(so,m)
   return true
  end
 end
 return false
end
return A
