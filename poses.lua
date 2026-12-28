-- Дополнительные позы после боя: напарник с планшетом, коп из тарана с сигаретой
local P={list={},old={},tries={}}
local function say(s) print('[ICONIC HEIST] pose: '..s) end
local function alive(n) local ok,r=pcall(function() return not (n:IsDead() or n:IsDefeated()) end) return ok and r end
local function hot(n) local ok,r=pcall(function() return n:IsPuppetInCombat() end) return ok and r==true end
local function start(name,id,ent,comp)
 local a=P.list[name]
 if a then return end
 local n=Game.FindEntityByID(id)
 if not n or not alive(n) or hot(n) or (P.tries[name] or 0)>=4 then return end
 P.tries[name]=(P.tries[name] or 0)+1
 pcall(function()
  local t=n:GetWorldTransform()
  local yaw=n:GetWorldOrientation():ToEulerAngles().yaw+180
  t:SetOrientationEuler(EulerAngles.new(0,0,yaw))
  P.list[name]={id=id,comp=comp,dev=exEntitySpawner.Spawn(ent,t,''),frames=0,
   hp=Game.GetStatPoolsSystem():GetStatPoolValue(id,gamedataStatPoolType.Health,false)}
 end)
end
local function drop(dev,at) if dev then P.old[#P.old+1]={id=dev,at=at} end end
function P.stop(name)
 local a=P.list[name]
 if not a then return end
 P.list[name]=nil
 pcall(function()
  local n=Game.FindEntityByID(a.id)
  if n and a.playing then
   local ws=Game.GetWorkspotSystem()
   pcall(function() ws:StopNpcInWorkspot(n) end)
   pcall(function() ws:SendFastExitSignal(n,Vector3.new(0,0,0),false,false,true) end)
   pcall(function() ws:StopInDevice(n) end)
   pcall(function() Game.GetTeleportationFacility():Teleport(n,n:GetWorldPosition(),n:GetWorldOrientation():ToEulerAngles()) end)
  end
 end)
 drop(a.dev,os.clock()+3)
end
function P.stopAll() for name in pairs(P.list) do P.stop(name) end end
function P.any() return next(P.list)~=nil end
function P.playing(name) local a=P.list[name];return a~=nil and a.playing==true end
function P.reset() P.stopAll();P.tries={} end
-- wanted: {name={id=..,ent=..,comp=..}}
function P.tick(wanted)
 local now=os.clock()
 for i=#P.old,1,-1 do
  local o=P.old[i]
  if now>=o.at then
   table.remove(P.old,i)
   pcall(function() local e=Game.FindEntityByID(o.id);if e then exEntitySpawner.Despawn(e);e:Dispose() end end)
  end
 end
 for name,w in pairs(wanted) do start(name,w.id,w.ent,w.comp) end
 for name,a in pairs(P.list) do
  local n=Game.FindEntityByID(a.id)
  if not wanted[name] or not n or not alive(n) then P.stop(name)
  else
   local hp=a.hp
   pcall(function() hp=Game.GetStatPoolsSystem():GetStatPoolValue(a.id,gamedataStatPoolType.Health,false) end)
   if hot(n) or (a.hp and hp<a.hp-.5) then P.stop(name)
   elseif not a.playing then
    a.frames=a.frames+1
    local dev=Game.FindEntityByID(a.dev)
    if dev then
     pcall(function() Game.GetTransactionSystem():RemoveItemFromSlot(n,TweakDBID.new('AttachmentSlots.WeaponRight'),true,false,true) end)
     local ok,err=pcall(function()
      Game.GetWorkspotSystem():PlayInDeviceSimple(dev,n,false,a.comp,CName.new('AMM_WORKSPOT'),nil,0,1,nil)
     end)
     if ok then a.playing=true;say(name..' ok') elseif a.frames>60 then say(name..' failed '..tostring(err));P.stop(name) end
    elseif a.frames>240 then say(name..' device did not appear');P.stop(name) end
   end
  end
 end
end
return P
