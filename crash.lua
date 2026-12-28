-- Конец погони: машина бандита врезается в ближайшее препятствие впереди
local C={job=nil}
local function ray(x,y,z,tx,ty)
 local ok,hit,tr=pcall(function()
  return Game.GetSpatialQueriesSystem():SyncRaycastByCollisionGroup(
   Vector4.new(x,y,z,1),Vector4.new(tx,ty,z,1),'Static',false,false)
 end)
 if ok and hit and tr then
  local p=tr.position
  return math.sqrt((p.x-x)^2+(p.y-y)^2),p
 end
end
-- стена = препятствие на двух высотах на одном расстоянии (не склон дороги)
local function findWall(car)
 local p,f=car:GetWorldPosition(),car:GetWorldForward()
 local yaw=math.atan2(f.y,f.x)
 local player=Game.GetPlayer():GetWorldPosition()
 local best
 for _,deg in ipairs({0,-10,10,-20,20,-30,30,-40,40,-50,50}) do
  local a=yaw+math.rad(deg)
  local tx,ty=p.x+math.cos(a)*45,p.y+math.sin(a)*45
  local d1,h=ray(p.x,p.y,p.z+0.8,tx,ty)
  local d2=ray(p.x,p.y,p.z+1.5,tx,ty)
  if d1 and d2 and math.abs(d1-d2)<1 and d1>7 then
   local nearV=(h.x-player.x)^2+(h.y-player.y)^2<64
   local score=d1+math.abs(deg)*0.25
   if not nearV and (not best or score<best.score) then best={x=h.x,y=h.y,dist=d1,score=score,deg=deg} end
  end
 end
 return best
end
function C.busy() return C.job~=nil end
-- stop: чем закончить (обычное торможение)
function C.start(car,stop)
 C.job={car=car,stop=stop,began=os.clock(),next=0,search=0}
 print('[ICONIC HEIST] crash: looking for a wall')
end
local function finish(why)
 local j=C.job;C.job=nil
 print('[ICONIC HEIST] crash: '..why)
 pcall(j.stop,j.car)
end
function C.tick()
 local j=C.job
 if not j then return end
 local ok,err=pcall(function()
  local now=os.clock()
  if now<j.next then return end
  j.next=now+0.1
  local p=j.car:GetWorldPosition()
  if not j.wall then
   -- машина ещё едет: ищем до 6 секунд
   if now>=j.search then j.search=now+0.4;j.wall=findWall(j.car) end
   if j.wall then j.hitAt=now;print(string.format('[ICONIC HEIST] crash: wall %.0f m, %d deg',j.wall.dist,j.wall.deg))
   elseif now-j.began>6 then finish('no wall found, normal stop') end
   return
  end
  local dx,dy=j.wall.x-p.x,j.wall.y-p.y
  local d=math.sqrt(dx*dx+dy*dy)
  local v=j.car:GetLinearVelocity()
  local speed=math.sqrt(v.x*v.x+v.y*v.y)
  if d<3.2 or (d<6 and speed<3 and now-j.hitAt>0.5) then finish('impact');return end
  if now-j.hitAt>5 then finish('did not reach the wall');return end
  local mass=1800
  pcall(function() local m=j.car:GetTotalMass();if m and m>100 then mass=m end end)
  -- подтянуть скорость к 13 м/с в сторону стены
  local ix,iy=dx/d*13-v.x,dy/d*13-v.y
  local len=math.sqrt(ix*ix+iy*iy)
  if len>3 then ix,iy=ix/len*3,iy/len*3 end
  local ev=PhysicalImpulseEvent.new()
  ev.radius=1.0
  ev.worldPosition=Vector3.new(p.x,p.y,p.z+0.4)
  ev.worldImpulse=Vector3.new(ix*mass,iy*mass,0)
  j.car:QueueEvent(ev)
 end)
 if not ok then finish('ERR '..tostring(err)) end
end
function C.cancel() C.job=nil end
return C
