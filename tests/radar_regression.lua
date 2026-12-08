-- Standalone Lua 5.4 regression suite, using simulated FiveM natives.
local tests = 0
local function check(ok, message) tests = tests + 1; assert(ok, message) end
local function near(a, b) return math.abs(a - b) < 0.001 end
local function v(x,y,z) return { x=x, y=y, z=z or 0 } end

dofile('config.lua')
dofile('cl_radar_math.lua')
local M = RADAR_ENGINE_MATH
local speed, dir = M.speed(v(0,0), v(0,-20), v(0,1))
check(near(speed,20) and dir == 1, 'stationary closing')
speed, dir = M.speed(v(0,0), v(0,20), v(0,1))
check(near(speed,20) and dir == 2, 'stationary receding')
speed, dir = M.speed(v(0,15), v(0,-25), v(0,1))
check(near(speed,25) and dir == 1, 'moving opposite compensation')
speed, dir = M.speed(v(0,15), v(0,25), v(0,1))
check(near(speed,25) and dir == 2, 'moving same compensation')
speed = M.speed(v(0,15), v(0,25), v(0.6,0.8))
check(near(speed,20), 'off-axis cosine error')
local expectedHz = 2 * 34.7e9 * 20 / 299792458
check(near(M.doppler(v(0,0),v(0,-20),v(0,1),34.7), expectedHz), 'actual Ka Doppler beat frequency')
check(near(M.doppler(v(0,15),v(0,15),v(0,1),34.7), 0), 'matching patrol and target speed has zero Doppler')
check(near(M.doppler(v(0,15),v(0,-20),v(0,1),34.7), expectedHz * 35/20), 'physical Doppler uses relative radial speed')
local displayed = M.speed(v(0,20), v(0,20), v(0,1))
check(near(M.displayBeat(displayed,34.7), expectedHz), 'display tone follows displayed speed even at matching patrol speed')
displayed = M.speed(v(0,15), v(0,-20), v(0,1))
check(near(M.displayBeat(displayed,34.7), expectedHz), 'display tone follows displayed speed for opposing traffic')
-- A projected 60-unit target reads 60, 52 and 42.43 at 0, 30 and
-- 45 degrees; patrol compensation must not erase that cosine error.
for _, angle in ipairs({0, 30, 45, 60}) do
    local theta = math.rad(angle)
    local line = v(math.sin(theta), math.cos(theta))
    for _, patrol in ipairs({v(0,0), v(0,15), v(0,-15)}) do
        local measured = M.speed(patrol, v(0,60), line)
        check(near(measured,60*math.cos(theta)), 'cosine projection and patrol compensation at '..angle..' degrees')
        measured = M.speed(patrol, v(0,-60), line)
        check(near(measured,60*math.cos(theta)), 'closing cosine projection at '..angle..' degrees')
    end
end
speed = M.speed(v(0,15), v(60,0), v(0,1))
check(near(speed,0), 'perpendicular target velocity has no radial speed')
local forwardSpeed, forwardDir = M.speed(v(0,15), v(0,-25), v(0,1))
local rearSpeed, rearDir = M.speed(v(0,15), v(0,-25), v(0,-1))
check(near(forwardSpeed,rearSpeed) and forwardDir ~= rearDir, 'front and rear radial magnitude agree and directions invert')

check(M.traffic(v(0,10),v(0,1),v(7,7),v(0,-1)) == 'same', 'curved same direction uses velocity')
check(M.traffic(v(0,10),v(0,1),v(-7,-7),v(0,1)) == 'opp', 'curved opposite uses velocity')
check(M.traffic(v(0,0),v(0,1),v(0,-10),v(0,1)) == 'opp', 'stationary patrol classification')
check(M.traffic(v(0,10),v(0,1),v(10,0),v(1,0)) == nil, 'cross traffic not arbitrarily classified')
check(M.traffic(v(0,10),v(0,1),v(10,0),v(1,0),'same') == 'same', 'classification deadband')
local profile = CONFIG.radarEngine.profiles.ka347
check(M.strength(profile,18,50,0,0.2,1) > M.strength(profile,9,50,0,0.2,1), 'larger return')
check(M.strength(profile,9,50,0,0.2,1) > M.strength(profile,9,50,0.19,0.2,1), 'beam attenuation')
local c = CONFIG.radarEngine
check(c.processingInterval == 8 and c.discoveryInterval <= 50 and c.obstruction.refreshInterval <= 25,
    'high-speed acquisition uses the configured fast scan and refresh intervals')
check(profile.beamWidth == 30 and profile.range >= 1500, 'wide long-range default profile')
check(M.strength(profile,9,900,math.rad(15),math.rad(profile.beamWidth/2),1) >= c.acquireThreshold, 'distant wide-angle target has sufficient signal')
check(M.strength(profile,9,350,math.rad(14),math.rad(profile.beamWidth/2),1) >= c.acquireThreshold, 'distant target inside widened beam is detectable')
check(not M.accept(c.acquireThreshold - 0.0001, false, c), 'below acquisition threshold')
check(M.accept((c.acquireThreshold + c.releaseThreshold)/2, true, c), 'retained above release threshold')
check(not M.accept(c.releaseThreshold - 0.0001, true, c), 'below release threshold')
local a,b,d = {veh=1,signal=0.1,speed=10}, {veh=2,signal=0.11,speed=20}, {veh=3,signal=0.05,speed=20.5}
check(M.fastest({a,b,d}) == d, 'select highest speed regardless of signal strength')
check(M.fastest({a,b}) == b and M.fastest({}) == nil, 'one selected target and empty case')

local time, flags, nextProbe, probeStarts, startedFront, startedRear = 100, {}, 0, 0, 0, 0
local entities = {
    [1] = { pos=v(0,0), vel=v(0,0), forward=v(0,1), model=1 },
    [2] = { pos=v(0,60), vel=v(0,-20), forward=v(0,-1), model=2 },
    [3] = { pos=v(1,65), vel=v(0,-30), forward=v(0,-1), model=3 },
    [4] = { pos=v(2000,60), vel=v(0,-20), forward=v(0,-1), model=4 },
}
local modes, transmitting = {front=3,rear=3}, {front=true,rear=false}
local obstructions, handles, exportsTable, seen = {}, {}, {}, {}
PLY = {veh=1, CanViewRadar=function() return true end}
RADAR = {
    IsPowerOn=function() return true end, IsPoweringUp=function() return false end,
    CanPerformMainTask=function() return true end, IsEitherAntennaOn=function() return transmitting.front or transmitting.rear end,
    IsAntennaTransmitting=function(_, ant) return transmitting[ant] end,
    GetAntennaMode=function(_, ant) return modes[ant] end,
    GetSettingValue=function(_, key) if key == 'same' or key == 'opp' then return 1 end end,
    CheckVehicleDataFitsMode=function(_, ant, lane) return modes[ant] == 3 or modes[ant] == (lane == 'same' and 1 or 2) end,
    IsFastDisplayEnabled=function() return true end,
    IsVehicleValid=function() return true end,
    GetDynamicRadius=function(_, target) return 1, target == 2 and 18 or 9 end,
    SetAntennaData=function(self, ant, s, d) self[ant..'strong'] = s end,
    SetAntennaFastData=function(self, ant, s, d) self[ant..'fast'] = s end,
    ToggleAntenna=function(_, ant) transmitting[ant] = not transmitting[ant] end,
    SetAntennaMode=function(_, ant, mode) modes[ant] = mode end,
    ResetAntenna=function(_, ant) transmitting[ant] = false; modes[ant] = 0 end,
}
UTIL = { EnumerateVehicles=function() local ids={}; for id in pairs(entities) do if id ~= 99 then ids[#ids+1]=id end end; table.sort(ids); local i=0; return function() i=i+1; return ids[i] end end }
Citizen = { Wait=function() end, CreateThread=function() end }
exports = function(name, fn) exportsTable[name] = fn end
DoesEntityExist = function(id) return entities[id] ~= nil end
HasCollisionLoadedAroundEntity = function() return true end
HasEntityClearLosToEntity = function() return true end
IsEntityAVehicle = function(id) return entities[id] ~= nil end
NetworkGetEntityIsNetworked = function() return false end
NetworkGetNetworkIdFromEntity = function() return 0 end
GetEntityModel = function(id) return entities[id].model end
IsThisModelABike = function(model) return model == 999 end
IsThisModelABicycle = function(model) return model == 998 end
GetEntityCoords = function(id) return entities[id].pos end
GetEntityVelocity = function(id) return entities[id].vel end
GetEntityForwardVector = function(id) return entities[id].forward end
GetOffsetFromEntityInWorldCoords = function(id,x,y,z)
    local p, f = entities[id].pos, entities[id].forward
    return v(p.x + f.y*x + f.x*y, p.y - f.x*x + f.y*y, p.z+z)
end
GetModelDimensions = function() return v(-1,-2,-1),v(1,2,1) end
GetGameTimer = function() return time end
StartShapeTestLosProbe = function(x1,y1,z1,x2,y2,z2,mask,ignore,options)
    check(mask == 339 and ignore == 1 and options == 4, 'probe flags include glass and ignored patrol')
    nextProbe=nextProbe+1; probeStarts=probeStarts+1
    if y2 > 0 then startedFront=startedFront+1 else startedRear=startedRear+1 end
    local target = y2 >= 100 and (math.floor(y2)-100+10) or (y2 < 0 and 5 or (y2 < 62 and 2 or 3))
    seen[target] = true
    handles[nextProbe] = {target=target, side=x2, y=y2}; return nextProbe
end
GetShapeTestResultIncludingMaterial = function(handle)
    local h=handles[handle]; assert(h,'invalid probe'); handles[handle]=nil
    local o=obstructions[h.target]
    if o and (not o.side or (o.side == 'left' and h.side < 1)) then
        return 2,true,v(0,0),v(0,0),o.material or 0,o.entity or 0
    end
    -- Exercise both FiveM clear-hit representations across the paired probes.
    local clear = 0
    if handle % 2 == 0 then clear = false end
    return 2,clear,v(0,0),v(0,0),0,0
end

dofile('cl_radar_engine.lua')
local function tick(dt) time=time+(dt or c.processingInterval); probeStarts=0; startedFront=0; startedRear=0; RADAR:RunThreads(); check(probeStarts <= c.obstruction.maxProbesPerTick * (transmitting.front and transmitting.rear and 2 or 1),'per-antenna probe budget') end
local function reading() return RADAR:GetVehiclesForAntenna().front end
RADAR:SetRadarLOSDebug(true)
tick(); check(reading()[1] == nil, 'pending probes do not produce returns')
local debugPending = RADAR:GetRadarLOSDebug()
check(#debugPending > 0 and debugPending[1].status == 'pending' and #debugPending[1].samples == 2,
    'debug exposes the actual pending probe endpoints')
tick(); check(reading()[1] and reading()[1].veh == 3, 'fastest live target acquired')
local hasClearProbe = false
for _, record in ipairs(RADAR:GetRadarLOSDebug()) do
    if record.status == 'clear' and record.samples and record.samples[1] and record.samples[1].status == 'clear' then hasClearProbe = true end
end
check(hasClearProbe, 'debug exposes completed clear collision probes')
RADAR:SetRadarLOSDebug(false)
check(#RADAR:GetRadarLOSDebug() == 0, 'disabling debug discards LOS records')
check(reading()[2] and reading()[2].veh == 3, 'fastest captured')
check(RADAR:GetVehiclesForAntenna().front.liveFast == nil, 'no second live target exposed')
check(math.abs(reading()[1].speed-30)<0.01 and reading()[1].dir == 2,'front closing direction matches Wraith UI')
check(near(reading()[1].dopplerHz, M.displayBeat(reading()[1].speed, profile.frequencyGHz)),
    'engine sends tone based on selected orange speed')

-- Velocity changes are reflected on the next directional-engine cycle.
entities[2].vel = v(0,-40)
tick(c.processingInterval)
check(reading()[1] and math.abs(reading()[1].speed - 40) < 0.05, 'moving target speed updates on the next 25ms cycle')
entities[2].vel = v(0,-35)
tick(c.processingInterval)

-- A moving target must not cancel its in-flight refresh merely by crossing the
-- eight-metre cache movement threshold.
local nativeResult = GetShapeTestResultIncludingMaterial
local pendingRefresh = true
GetShapeTestResultIncludingMaterial = function(handle)
    if pendingRefresh then return 1 end
    return nativeResult(handle)
end
tick(60)
entities[2].pos = v(0,70)
tick(100)
check(reading()[1] and reading()[1].veh == 2, 'recent verified visibility survives pending refresh')
pendingRefresh = false
tick(25); tick(25); tick(25)
check(reading()[1] and reading()[1].veh == 2, 'moving refresh completes after crossing movement threshold')
GetShapeTestResultIncludingMaterial = nativeResult
entities[2].pos = v(0,60)
tick(25)

-- Either clear sample is sufficient even while its paired test is unfinished.
RADAR:ToggleAntenna('front'); RADAR:ToggleAntenna('front')
local waitRight = true
GetShapeTestResultIncludingMaterial = function(handle)
    if waitRight and handles[handle] and handles[handle].side > 0 then return 1 end
    return nativeResult(handle)
end
tick(); tick()
check(reading()[1] ~= nil, 'one clear probe acquires while paired probe is incomplete')
waitRight = false
RADAR:PollObstructionProbes()
GetShapeTestResultIncludingMaterial = nativeResult

check(exportsTable.GetRadarTransmissions()[1].transmitting,'active transmission')

-- A delayed refresh must not blank an already visible target while its most
-- recent clear line-of-sight result is still valid.
local actualProbeResult = GetShapeTestResultIncludingMaterial
local delayed = true
GetShapeTestResultIncludingMaterial = function(handle)
    if delayed then return 1 end
    return actualProbeResult(handle)
end
for _ = 1, 5 do tick(c.processingInterval); check(reading()[1] ~= nil, 'retained target survives delayed line-of-sight refresh') end
delayed = false
tick(c.processingInterval)
GetShapeTestResultIncludingMaterial = actualProbeResult


-- Acquiring a newly enabled antenna should require only one configured scan
-- interval after probes complete, rather than waiting for the old 250ms tick.
RADAR:ToggleAntenna('front'); RADAR:ToggleAntenna('front')
tick(1)
RADAR:PollObstructionProbes()
tick(c.processingInterval)
check(reading()[1] ~= nil and c.processingInterval <= 25, 'quick acquisition after probes complete')


-- A target can leave the selected mode before the next scan. Its pending native
-- handles must still be polled and drained instead of waiting for re-entry.
local oldResult = GetShapeTestResultIncludingMaterial
local pendingCalls = 0
RADAR:ToggleAntenna('front'); RADAR:ToggleAntenna('front')
GetShapeTestResultIncludingMaterial = function(handle)
    pendingCalls = pendingCalls + 1
    if pendingCalls <= 4 then return 1 end
    return oldResult(handle)
end
tick()
modes.front = 1
RADAR:PollObstructionProbes()
check(pendingCalls == 4, 'in-flight probes polled when target no longer matches mode')
RADAR:PollObstructionProbes()
check(pendingCalls == 8, 'delayed probes reach terminal status independent of target scan')
GetShapeTestResultIncludingMaterial = oldResult
modes.front = 3

entities[2] = nil
check(reading()[1] == nil, 'deleted handle not displayed')
tick(); check(reading()[1] and reading()[1].veh == 3, 'reacquire after deletion')
RADAR:ToggleAntenna('front'); check(reading()[1] == nil and RADAR.frontstrong == nil, 'hold clears transient reading')
RADAR:ToggleAntenna('front'); tick(); tick(); check(reading()[1] and reading()[1].veh == 3, 'reacquire after hold')
RADAR:SetAntennaMode('front',1); check(reading()[1] == nil, 'mode change invalidates')
tick(); tick(); check(reading()[1] == nil, 'same mode excludes opposite traffic')
entities[3].vel, entities[3].forward = v(0,30), v(0,1)
tick(); tick(); check(reading()[1] and reading()[1].veh == 3, 'same mode acquires same-direction traffic')
RADAR:SetAntennaMode('front',2)
tick(); tick(); check(reading()[1] == nil, 'opposite mode excludes same-direction traffic')
entities[3].vel, entities[3].forward = v(0,-30), v(0,-1)
tick(); tick(); check(reading()[1] and reading()[1].veh == 3, 'opposite mode acquires opposite-direction traffic')
RADAR:SetAntennaMode('front',3)
obstructions[3] = {entity=99}; entities[99] = {model=99}
time=time+2000; tick(); tick(); check(reading()[1] == nil, 'vehicle blocking both rays prevents a return')
obstructions[3] = {material=0x46CA81E8, side='left'}
time=time+2000; tick(); tick(); check(reading()[1] ~= nil, 'one blocked sample preserves partial return')
obstructions[3] = {material=0x22AD7B72}
time=time+2000; tick(); tick(); check(reading()[1] == nil, 'foliage blocking both rays prevents a return')
obstructions[3] = {material=0xCDEB5023}
time=time+2000; tick(); tick(); check(reading()[1] == nil, 'terrain strongly attenuates return')
obstructions[3] = {material=0x46CA81E8}
time=time+2000; tick(); tick(); check(reading()[1] == nil, 'building strongly attenuates return')
obstructions[3] = nil
time=time+2000; tick(); tick(); check(reading()[1] ~= nil, 'return reacquired after obstruction')
-- Visibility and collision availability must independently deny a cached target.
HasEntityClearLosToEntity = function() return false end
tick(); check(reading()[1] == nil and reading()[2] == nil, 'entity visibility clears live and captured readings')
HasEntityClearLosToEntity = function() return true end
HasCollisionLoadedAroundEntity = function() return false end
tick(); check(reading()[1] == nil, 'unloaded collision denies the reading')
HasCollisionLoadedAroundEntity = function() return true end

time=time+c.maxReadingAge+1; check(reading()[1] == nil, 'stale reading expires')
entities[5] = {pos=v(0,-60),vel=v(0,18),forward=v(0,1),model=5}
transmitting.rear = true
time=time+2000; tick(); tick()
check(RADAR:GetVehiclesForAntenna().rear[1] and RADAR:GetVehiclesForAntenna().rear[1].veh == 5,
    'rear antenna independently acquires')
check(RADAR:GetVehiclesForAntenna().rear[1].dir == 1, 'rear closing direction matches Wraith UI')
check(reading()[1] and reading()[1].veh == 3, 'front sees only front vehicle with both antennas transmitting')
check(RADAR:GetVehiclesForAntenna().rear[2] and RADAR:GetVehiclesForAntenna().rear[2].veh == 5,
    'single rear target also populates fast capture')
local held = RADAR:GetVehiclesForAntenna().rear[2].speed
entities[5].vel = v(0,8)
tick()
check(RADAR:GetVehiclesForAntenna().rear[2].speed == held, 'slower speed does not replace captured peak')
entities[5] = nil
tick()
check(RADAR:GetVehiclesForAntenna().rear[1] == nil and RADAR:GetVehiclesForAntenna().rear[2].speed == held,
    'captured peak remains after target leaves')
check(RADAR:GetVehiclesForAntenna().rear[2].captured, 'historical peak explicitly marked as captured')
time = time + 5001
check(RADAR:GetVehiclesForAntenna().rear[2] == nil, 'captured peak expires after five seconds')
entities[5] = {pos=v(0,-60),vel=v(0,18),forward=v(0,1),model=5}
tick(); tick()
entities[5].vel = v(0,30)
tick()
check(RADAR:GetVehiclesForAntenna().rear[2].speed > held, 'faster reading replaces captured peak')
local higher = RADAR:GetVehiclesForAntenna().rear[2].speed
entities[5].vel = v(0,12)
tick(4800); tick()
check(RADAR:GetVehiclesForAntenna().rear[1].speed < higher
    and RADAR:GetVehiclesForAntenna().rear[2].speed == higher, 'red retains higher peak while orange updates live')
tick(200)
check(RADAR:GetVehiclesForAntenna().rear[2] and RADAR:GetVehiclesForAntenna().rear[2].speed < higher,
    'peak expires after five seconds and takes current live speed, without a queue')

-- A close following vehicle can overlap the rear emitter. Its body still
-- intersects the beam, including on the center line between its corners.
RADAR:ToggleAntenna('rear'); RADAR:ToggleAntenna('rear')
for _, y in ipairs({-5.0, -3.0, -2.5, -2.0, -1.0}) do
    entities[5].pos, entities[5].vel = v(0,y), v(0,20)
    time=time+300; tick(); tick()
    local hit = RADAR:GetVehiclesForAntenna().rear[1]
    check(hit and hit.veh == 5, 'close following target acquired at y='..y)
    check(hit and hit.speed > 19.0, 'close following speed projects along a valid beam point at y='..y)
end
RADAR:SetAntennaMode('rear',2)
time=time+300; tick(); tick()
check(RADAR:GetVehiclesForAntenna().rear[1] ~= nil, 'approaching rear traffic is detected in opposite mode')
RADAR:SetAntennaMode('rear',1)
time=time+300; tick(); tick()
check(RADAR:GetVehiclesForAntenna().rear[1] == nil, 'same mode excludes approaching rear traffic')
RADAR:SetAntennaMode('rear',3)
obstructions[5] = {entity=99}
time=time+300; tick(); tick()
check(not RADAR:GetVehiclesForAntenna().rear[1], 'close following vehicle behind obstruction rejected')
obstructions[5] = nil
entities[5].pos = v(0,5)
time=time+300; tick(); tick()
check(not RADAR:GetVehiclesForAntenna().rear[1], 'rear never reads a vehicle in front even at close distance')
entities[5].pos = v(0,-60)
time=time+300; tick(); tick()
RADAR:ToggleAntenna('front')
check(RADAR:GetVehiclesForAntenna().rear[1] ~= nil,'front hold preserves rear')
RADAR:ToggleAntenna('front')
check(exportsTable.SetRadarAntennaProfile('front','k'), 'profile change accepted')
check(not exportsTable.SetRadarAntennaProfile('bad','k'), 'invalid antenna rejected')
-- Exercise cone boundaries and actual antenna-to-vehicle speed projection on
-- both sides, with equal 10-degree geometry and unobstructed probes.
RADAR:ToggleAntenna('front'); RADAR:ToggleAntenna('front')
RADAR:ToggleAntenna('rear'); RADAR:ToggleAntenna('rear')
for id in pairs(entities) do if id ~= 1 then entities[id] = nil end end
entities[2] = {pos=v(58*math.tan(math.rad(10)),60),vel=v(0,-20),forward=v(0,-1),model=2}
entities[5] = {pos=v(58*math.tan(math.rad(10)),-60),vel=v(0,20),forward=v(0,1),model=5}
time=time+2000; tick(); tick()
local frontAngle, rearAngle = RADAR:GetVehiclesForAntenna().front[1], RADAR:GetVehiclesForAntenna().rear[1]
check(frontAngle and rearAngle, 'both antennas acquire within tightened cones')
check(math.abs(frontAngle.speed - 20*math.cos(math.rad(10))) < 0.01 and math.abs(rearAngle.speed - 20*math.cos(math.rad(10))) < 0.01,
    'both antennas report cosine-reduced 10-degree target speed')
entities[2].pos, entities[5].pos = v(58*math.tan(math.rad(12)),60), v(58*math.tan(math.rad(12)),-60)
time=time+200; tick(); tick()
check(RADAR:GetVehiclesForAntenna().front[1] and RADAR:GetVehiclesForAntenna().rear[1],
    'both antennas acquire oncoming traffic 12 degrees off-axis')
entities[2].pos, entities[5].pos = v(1000*math.sin(math.rad(20)),2+1000*math.cos(math.rad(20))), v(1000*math.sin(math.rad(20)),-2-1000*math.cos(math.rad(20)))
tick()
check(not RADAR:GetVehiclesForAntenna().front[1] and not RADAR:GetVehiclesForAntenna().rear[1],
    'both antennas reject vehicles outside tightened cones')
entities[2].pos = v(1000*math.sin(math.rad(15.05)),2+1000*math.cos(math.rad(15.05)))
entities[5].pos = v(1000*math.sin(math.rad(15.05)),-2-1000*math.cos(math.rad(15.05)))
time=time+200; tick(); tick()
check(RADAR:GetVehiclesForAntenna().front[1] and RADAR:GetVehiclesForAntenna().rear[1],
    'front and rear acquire vehicle bodies overlapping the beam edge')


-- A cruiser angled 30 degrees to road traffic: each target is directly
-- along its respective antenna axis while traffic moves along the road (Y).
RADAR:ToggleAntenna('front'); RADAR:ToggleAntenna('front')
RADAR:ToggleAntenna('rear'); RADAR:ToggleAntenna('rear')
for id in pairs(entities) do if id ~= 1 then entities[id] = nil end end
local yaw = math.rad(30)
local angled = v(math.sin(yaw), math.cos(yaw))
entities[1].forward = angled
entities[2] = {pos=v(100*angled.x,100*angled.y),vel=v(0,-20),forward=v(0,-1),model=2}
entities[5] = {pos=v(-100*angled.x,-100*angled.y),vel=v(0,20),forward=v(0,1),model=5}
time=time+2000; tick(); tick()
local angledFront, angledRear = RADAR:GetVehiclesForAntenna().front[1], RADAR:GetVehiclesForAntenna().rear[1]
check(angledFront and angledRear, 'angled parked cruiser detects traffic on both sides')
check(math.abs(angledFront.speed - 20*math.cos(yaw)) < 0.01
    and math.abs(angledRear.speed - 20*math.cos(yaw)) < 0.01,
    'cruiser angle and road velocity produce the correct front and rear cosine')
entities[1].vel = v(angled.x*15,angled.y*15)
tick()
angledFront, angledRear = RADAR:GetVehiclesForAntenna().front[1], RADAR:GetVehiclesForAntenna().rear[1]
check(angledFront and angledRear and math.abs(angledFront.speed - 20*math.cos(yaw)) < 0.01
    and math.abs(angledRear.speed - 20*math.cos(yaw)) < 0.01,
    'angled moving cruiser retains the correct ground radial speeds')
-- Heading changes cone coverage but must not add a second heading multiplier:
-- this target lies along the road despite the angled cruiser.
entities[1].vel = v(0,0)
entities[2].pos, entities[2].vel, entities[2].forward = v(0,100), v(0,-20), v(0,-1)
entities[1].forward = v(math.sin(math.rad(15)),math.cos(math.rad(15)))
time=time+2000; tick(); tick()
local roadAligned = RADAR:GetVehiclesForAntenna().front[1]
check(roadAligned and roadAligned.speed > 19.99, 'heading does not impose a second cosine on road-aligned target')
entities[1].forward = v(0,1)

-- A visible car in front of the target blocks it, even when the native probe says clear.
RADAR:ToggleAntenna('front'); RADAR:ToggleAntenna('front')
RADAR:ToggleAntenna('rear')
for id in pairs(entities) do if id ~= 1 then entities[id] = nil end end
entities[2] = {pos=v(0,60),vel=v(0,-10),forward=v(0,-1),model=2}
entities[3] = {pos=v(0,150),vel=v(0,-30),forward=v(0,-1),model=3}
time=time+2000; tick(); tick()
check(reading()[1] and reading()[1].veh == 2, 'near car blocks faster distant car')
entities[2].pos = v(15,60)
time=time+2000; tick(); tick()
check(reading()[1] and reading()[1].veh == 3, 'distant car returns when blocker moves aside')
RADAR:ToggleAntenna('rear')
-- Nearly perpendicular traffic approaching the antenna must not be discarded
-- by the same/opposite-heading deadband.
RADAR:ToggleAntenna('front'); RADAR:ToggleAntenna('front')
for id in pairs(entities) do if id ~= 1 then entities[id] = nil end end
entities[1].forward = v(0,1)
entities[2] = {pos=v(0,100),vel=v(-30,-0.2),forward=v(-1,0),model=2}
modes.front = 2
time=time+2000; tick(); tick()
check(reading()[1] and reading()[1].veh == 2 and reading()[1].speed < 0.3, 'near perpendicular target travel inside cone gives a small radial reading')
-- Crossing the beam reverses radial sign even though the road direction is unchanged.
entities[2].pos, entities[2].vel = v(-10,100), v(30,0)
time=time+500; tick(); tick()
check(reading()[1] and reading()[1].veh == 2, 'opposite mode detects crossing vehicle approaching beam axis')
entities[2].pos = v(10,100)
time=time+500; tick(); tick()
check(reading()[1] and reading()[1].veh == 2, 'opposite mode retains crossing vehicle after it passes the beam axis')
modes.front = 1
time=time+500; tick(); tick()
check(reading()[1] and reading()[1].veh == 2, 'same mode detects ambiguous crossing traffic')
modes.front = 2
entities[2].pos, entities[2].vel = v(0,100), v(-30,0)
time=time+500; tick(); tick()
RADAR:SetRadarLOSDebug(true)
entities[2].vel = v(-30,0)
tick(); tick()
local sawZero = false
for _, record in ipairs(RADAR:GetRadarLOSDebug()) do
    if record.vehicle == 2 and record.status == 'clear' then sawZero = true end
end
check(reading()[1] and reading()[1].speed < 0.001 and reading()[1].dir == 0 and sawZero,
    'exactly perpendicular moving target is tracked with zero radial speed and no direction')
entities[2].vel = v(0,0)
tick(); tick()
check(not reading()[1], 'stationary vehicles do not become moving targets')
entities[2].vel = v(-30,-0.05)
tick(); tick()
check(reading()[1] and reading()[1].speed > 0 and reading()[1].speed < 0.1,
    'very small nonzero approaching speed can be detected')
entities[2].pos = v(200,100)
tick(); tick()
local sawCone = false
for _, record in ipairs(RADAR:GetRadarLOSDebug()) do
    if record.vehicle == 2 and record.reason == 'outside cone' then sawCone = true end
end
check(not reading()[1] and sawCone, 'target outside cone is identified in debug')
RADAR:SetRadarLOSDebug(false)
modes.front = 3
-- Moving through the patrol center must transfer the live target and remove
-- its old antenna's captured peak rather than displaying it on both ends.
RADAR:ToggleAntenna('front'); RADAR:ToggleAntenna('front')
RADAR:ToggleAntenna('rear'); RADAR:ToggleAntenna('rear')
for id in pairs(entities) do if id ~= 1 then entities[id] = nil end end
entities[1].forward, entities[1].vel = v(0,1), v(0,0)
entities[2] = {pos=v(0,60),vel=v(0,-20),forward=v(0,-1),model=2}
modes.front, modes.rear = 3, 3
time=time+2000; tick(); tick()
check(RADAR:GetVehiclesForAntenna().front[1] and RADAR:GetVehiclesForAntenna().front[2], 'front target and capture acquired before crossing')
entities[2].pos = v(0,-60)
time=time+200; tick(); tick()
check(not RADAR:GetVehiclesForAntenna().front[1] and not RADAR:GetVehiclesForAntenna().front[2], 'front clears target and capture after it moves behind')
check(RADAR:GetVehiclesForAntenna().rear[1] and RADAR:GetVehiclesForAntenna().rear[1].veh == 2, 'rear acquires target after it moves behind')
-- At highway speed a target travels over a meter per 25ms update. It should
-- stay visible across repeated asynchronous refreshes while LOS remains clear.
RADAR:ToggleAntenna('front'); RADAR:ToggleAntenna('front')
entities[2].pos, entities[2].vel = v(0,150), v(0,-45)
time=time+500; tick(); tick()
for _ = 1, 20 do
    entities[2].pos = v(0, entities[2].pos.y - 1.125)
    tick(25)
    check(reading()[1] and reading()[1].veh == 2, 'clear fast target remains visible across refresh')
end
-- Geometric occlusion works for remote vehicles beyond the native vehicle trace range.
check(M.vehicleBlocksSegment(v(0,0,1),v(0,200,1),v(0,100,1),1,1), 'vehicle blocks distant beam')
check(not M.vehicleBlocksSegment(v(0,0,1),v(0,200,1),v(4,100,1),1,1), 'adjacent vehicle leaves beam clear')
check(not M.vehicleBlocksSegment(v(0,0,1),v(0,200,1),v(0,100,10),1,1), 'overpass vehicle does not block beam')
check(M.strength(profile,9,500,0,0.5,0.3) < M.strength(profile,9,500,0,0.5,1), 'motorcycle reflectivity reduces signal')
-- The probe scheduling stress tests intentionally place all vehicles on top of
-- the same sightline, so isolate scheduling from the occlusion tests above.
local originalVehicleBlocks = M.vehicleBlocksSegment
M.vehicleBlocksSegment = function() return false end
-- Saturate one side with delayed native probes while the opposite side has a
-- clear target. Repeat in the other direction to catch shared-cap starvation.
local oldProbeResult = GetShapeTestResultIncludingMaterial
for _, stalled in ipairs({'front', 'rear'}) do
    RADAR:ToggleAntenna('front'); RADAR:ToggleAntenna('front')
    RADAR:ToggleAntenna('rear'); RADAR:ToggleAntenna('rear')
    for id in pairs(entities) do if id ~= 1 then entities[id] = nil end end
    entities[2] = {pos=v(0,60),vel=v(0,-20),forward=v(0,-1),model=2}
    entities[5] = {pos=v(0,-60),vel=v(0,20),forward=v(0,1),model=5}
    for i = 1, 40 do
        local y = (100 + i) * (stalled == 'front' and 1 or -1)
        entities[10+i] = {pos=v(0,y),vel=v(0,y > 0 and -20 or 20),forward=v(0,y > 0 and -1 or 1),model=2}
    end
    GetShapeTestResultIncludingMaterial = function(handle)
        local h = handles[handle]
        if h and ((stalled == 'front' and h.y > 0) or (stalled == 'rear' and h.y < 0)) then return 1 end
        return oldProbeResult(handle)
    end
    time=time+2000
    for _ = 1, 40 do tick() end
    local free = stalled == 'front' and 'rear' or 'front'
    local expected = free == 'front' and 2 or 5
    check(RADAR:GetVehiclesForAntenna()[free][1] and RADAR:GetVehiclesForAntenna()[free][1].veh == expected,
        free..' keeps detecting when '..stalled..' probes are stalled under load')
    GetShapeTestResultIncludingMaterial = oldProbeResult
    RADAR:PollObstructionProbes()
end

-- With traffic on both sides, each antenna gets its full probe capacity.
RADAR:ToggleAntenna('front'); RADAR:ToggleAntenna('front')
RADAR:ToggleAntenna('rear'); RADAR:ToggleAntenna('rear')
for id in pairs(entities) do if id ~= 1 then entities[id] = nil end end
for i = 1, 12 do
    entities[100+i] = {pos=v(0,100+i),vel=v(0,-20),forward=v(0,-1),model=2}
    entities[200+i] = {pos=v(0,-100-i),vel=v(0,20),forward=v(0,1),model=2}
end
time=time+2000
tick()
check(startedFront == c.obstruction.maxProbesPerTick and startedRear == c.obstruction.maxProbesPerTick,
    'both antennas receive their full probe capacity in the same cycle')
tick()
check(RADAR:GetVehiclesForAntenna().front[1] and RADAR:GetVehiclesForAntenna().rear[1],
    'front and rear both acquire targets promptly under equal load')

-- A dense set must rotate through candidates instead of starving the end.
for id in pairs(entities) do if id ~= 1 then entities[id] = nil end end
transmitting.rear = false
for i = 1, 35 do entities[10+i] = {pos=v(0,100+i),vel=v(0,-20),forward=v(0,-1),model=2} end
time=time+2000
for _ = 1, 18 do tick() end
for i = 1, 35 do check(seen[10+i], 'dense traffic candidate was never sampled: '..i) end
M.vehicleBlocksSegment = originalVehicleBlocks
-- Load the actual Wraith lock and passenger handlers, without running game threads.
local events, nui = {}, {}
Citizen.CreateThread = function() end
Citizen.SetTimeout = function(_, fn) fn() end
RegisterNUICallback = function(name, fn) nui[name] = fn end
RegisterNetEvent = function() end
AddEventHandler = function(name, fn) events[name] = fn end
DecorRegister = function() end
SendNUIMessage = function() end
READER = {}
dofile('cl_radar.lua')
dofile('cl_sync.lua')
RADAR.vars.power = true
RADAR.vars.displayed = true
RADAR.vars.hidden = false
PLY.CanControlRadar = function() return true end
local synced = {}
SYNC.SendAntennaMode = function(_, ant, mode) synced[ant] = mode end
local function pressMode(ant, mode)
    nui.setAntennaMode({value=ant, mode=tostring(mode)}, function() end)
end
pressMode('front', 1); pressMode('front', 2)
check(RADAR:GetAntennaMode('front') == 3 and synced.front == 3, 'front SAME and OPP can both be enabled and synced')
pressMode('rear', 2); pressMode('rear', 1)
check(RADAR:GetAntennaMode('rear') == 3 and synced.rear == 3, 'rear SAME and OPP can both be enabled and synced')
for _, ant in ipairs({'front', 'rear'}) do
    check(RADAR:CheckVehicleDataFitsMode(ant, 'same') and RADAR:CheckVehicleDataFitsMode(ant, 'opp'),
        ant .. ' combined mode accepts both movement directions')
end
pressMode('front', 1)
check(RADAR:GetAntennaMode('front') == 2 and RADAR:GetAntennaMode('rear') == 3 and synced.front == 2,
    'front mode switch is independent from rear')
pressMode('front', 2)
check(RADAR:GetAntennaMode('front') == 0 and synced.front == 0, 'both switches can be turned off')
pressMode('front', 3)
check(RADAR:GetAntennaMode('front') == 3 and synced.front == 3, 'front AUTO enables and syncs both modes')
pressMode('front', 3)
check(RADAR:GetAntennaMode('front') == 3, 'AUTO remains enabled when pressed again')
pressMode('rear', 1); pressMode('rear', 3)
check(RADAR:GetAntennaMode('rear') == 3 and synced.rear == 3, 'rear AUTO restores both modes')
pressMode('front', 1)
check(RADAR:GetAntennaMode('front') == 2 and RADAR:GetAntennaMode('rear') == 3, 'manual switch changes only the selected AUTO antenna')
RADAR.vars.antennas.front.xmit = true
RADAR.vars.settings.fastDisplay = true
RADAR.GetVehiclesForAntenna = function() return {front={{veh=3,speed=20/2.236936,dir=1},{veh=2,speed=30/2.236936,dir=2}},rear={}} end
UTIL.FormatSpeed = function(_, speed) return '¦'..math.floor(speed+0.5) end
UTIL.Round = function(_, num) return math.floor(num+0.5) end
RADAR.vars.lastDisplayAt = {front = time}
RADAR:SetAntennaData('front','¦20',1)
RADAR:SetAntennaFastData('front','¦30',2)
RADAR:LockAntennaSpeed('front',nil)
check(RADAR:IsAntennaSpeedLocked('front') and RADAR:GetAntennaLockedSpeed('front') == '¦30'
    and RADAR:GetAntennaLockedType('front') == 2,'Wraith locks fast reading')
time = time + 6000
check(RADAR:GetAntennaLockedSpeed('front') == '¦30', 'locked captured speed survives peak expiry')
RADAR.vars.lastDisplayAt.front = time
RADAR:LockAntennaSpeed('front',nil)
check(not RADAR:IsAntennaSpeedLocked('front'),'Wraith unlocks')
RADAR.GetVehiclesForAntenna = function() return {front={},rear={}} end
RADAR:LockAntennaSpeed('front',nil)
check(RADAR:IsAntennaSpeedLocked('front') and RADAR:GetAntennaLockedSpeed('front') == '¦30', 'lock captures the displayed speed even if engine changes')
RADAR:LockAntennaSpeed('front',nil)
time = time + 151
RADAR:LockAntennaSpeed('front',nil)
check(not RADAR:IsAntennaSpeedLocked('front'),'stale displayed reading cannot lock')
events['wk_wars2x_sync:receiveLockAntennaSpeed']('front', {'¦41',1,'¦52',2})
check(RADAR:IsAntennaSpeedLocked('front') and RADAR:GetAntennaLockedSpeed('front') == '¦52'
    and RADAR:GetAntennaLockedDir('front') == 2, 'passenger lock packet overrides local data')
events['wk_wars2x_sync:receiveLockAntennaSpeed']('front', {})
check(not RADAR:IsAntennaSpeedLocked('front'), 'passenger unlock packet')
-- Exercise actual Main auto-lock selection with a historical red capture.
PLY.IsDriver = function() return true end
RADAR.CanPerformMainTask = function() return true end
RADAR.IsAntennaTransmitting = function(_, ant) return ant == 'front' end
RADAR.IsFastLimitAllowed = function() return true end
RADAR.IsFastLockEnabled = function() return true end
RADAR.OnlyLockFastPlayers = function() return true end
RADAR.GetFastLimit = function() return 25 end
RADAR.GetVehSpeedConverted = function(_, n) return n end
GetEntitySpeed = function() return 0 end
UTIL.Values = function(_, t) local i=0; return function() i=i+1; return t[i] end end
UTIL.IsPlayerInVeh = function(_, id) return id == 3 end
local synced
SYNC.LockAntennaSpeed = function(_, ant, packet) synced = packet end
RADAR.GetVehiclesForAntenna = function() return {
    front = { {veh=3,speed=50,dir=2}, {veh=99,speed=90,dir=2,captured=true} }, rear = {} } end
RADAR:Main()
check(RADAR:IsAntennaSpeedLocked('front') and RADAR:GetAntennaLockedSpeed('front') == '¦50',
    'automatic lock captures the live player speed, not historical peak or other vehicle')
check(synced and synced[1] == '¦50' and synced[2] == 2, 'automatic lock synchronizes the exact live reading')
RADAR:ResetAntennaSpeedLock('front')
RADAR.GetVehiclesForAntenna = function() return {
    front = { {veh=2,speed=40,dir=1}, {veh=99,speed=90,dir=2,captured=true} }, rear = {} } end
RADAR:Main()
check(not RADAR:IsAntennaSpeedLocked('front'), 'historical capture cannot trigger automatic lock')
UTIL.Log = function() end
GetResourceKvpString = function() return 'old settings' end
json = {decode=function() return {same=0.8, beep=0.4} end}
RADAR.vars.settings.doppler = 0.2
RADAR:LoadOMData()
check(RADAR.vars.settings.doppler == 0.2 and RADAR.vars.settings.same == 0.8 and RADAR.vars.settings.beep == 0.4,
    'old saved operator settings preserve new Doppler default and existing values')
print(('radar regression: %d checks passed'):format(tests))
