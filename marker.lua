-- PoliceChase: значок «!» над самим бандитом.
-- Штатными средствами игры нужны два маркера:
--  мир:       обычный «!» с расстоянием (виден сквозь стены до ~100 м);
--  миникарта: второй маркер с описанием GameplayRoleMappinData и вариантом
--             K.MINI. В мире он стоит в той же точке, что и первый.
local K={marks={}}
-- значок над бандитом (в мире). Поменьше квестового - значки преступлений NCPD:
--   'GangWatchVariant'        подозрение на преступную активность (сейчас)
--   'Zzz06_NCPDGigVariant'    заказ / задание NCPD
--   'ExclamationMarkVariant'  прежний крупный «!»
K.ICON='DefaultQuestVariant' -- значок minor_quest: маленький жёлтый «!»
-- значок для миникарты (вариант «машина полиции» на человеке не отображался)
K.MINI='ExclamationMarkVariant'
K.CRIME='GangWatchVariant' -- синий значок преступления NCPD

local function register(obj,variant,script,height)
 local d=MappinData.new()
 d.mappinType=TweakDBID.new('Mappins.QuestDynamicMappinDefinition')
 d.variant=variant
 d.active=true;d.visibleThroughWalls=true
 if script then d.scriptData=script end
 K.marks[#K.marks+1]=Game.GetMappinSystem():RegisterMappinWithObject(d,obj,CName.new('poi_mappin'),Vector3.new(0,0,height or 0.3))
end

function K.on(obj,kind)
 K.off()
 local height=kind=='car' and 1.8 or nil -- над крышей машины
 if kind=='crime' then
  local ok,err=pcall(function()
   register(obj,gamedataMappinVariant[K.CRIME],nil,1.8)
   local role
   pcall(function() role=GameplayRoleMappinData.new() end)
   role=role or NewObject('handle:GameplayRoleMappinData')
   role.m_showOnMiniMap=true;role.m_visibleThroughWalls=true
   register(obj,gamedataMappinVariant[K.CRIME],role,1.8)
  end)
  if not ok then print('[ICONIC HEIST] crime marker: '..tostring(err)) end
  return
 end
 local ok,err=pcall(function() register(obj,gamedataMappinVariant[K.ICON],nil,height) end)
 if not ok then print('[ICONIC HEIST] marker: '..tostring(err)) end
 local okM,errM=pcall(function()
  local role
  pcall(function() role=GameplayRoleMappinData.new() end)
  role=role or NewObject('handle:GameplayRoleMappinData')
  role.m_showOnMiniMap=true;role.m_isQuest=true;role.m_visibleThroughWalls=true
  role.m_textureID=TweakDBID.new('MappinIcons.QuestMappin')
  register(obj,gamedataMappinVariant[K.MINI],role,height)
 end)
 if not okM then print('[ICONIC HEIST] minimap marker: '..tostring(errM)) end
end

function K.off()
 for _,id in ipairs(K.marks) do
  pcall(function() Game.GetMappinSystem():UnregisterMappin(id) end)
 end
 K.marks={}
end

-- после загрузки старых значков уже нет, а их номера могли занять чужие
function K.forget() K.marks={} end

return K
