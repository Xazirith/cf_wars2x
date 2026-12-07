-- Directional radar backend for Wraith ARS 2X. The original resource and its
-- UI remain subject to the MIT license and attribution in LICENSE.
local cfg = CONFIG.radarEngine
local antennaNames = { 'front', 'rear' }
local pool, results = {}, { front = {}, rear = {} }
local selected = { front = nil, rear = nil }
local lastDiscovery, lastVehicle = 0, 0

local function dot(a, b)
    return a.x * b.x + a.y * b.y + a.z * b.z
end

local function transmission(ant)
    local vehicle = PLY.veh
    local ac = cfg.antennas[ant]
    local profile = ac and cfg.profiles[ac.profile]
    if not profile or not vehicle or vehicle == 0 or not DoesEntityExist(vehicle) then return nil end
    local pos = GetOffsetFromEntityInWorldCoords(vehicle, ac.offset.x, ac.offset.y, ac.offset.z)
    local forward = GetEntityForwardVector(vehicle)
    local sign = ant == 'front' and 1 or -1
    return {
        vehicle = vehicle, antenna = ant, position = pos,
        direction = { x = forward.x * sign, y = forward.y * sign, z = forward.z * sign },
        band = profile.band, frequencyGHz = profile.frequencyGHz, power = profile.power,
        beamWidth = profile.beamWidth, offAxis = profile.offAxis, range = profile.range,
        transmitting = PLY:CanViewRadar() and RADAR:IsPowerOn() and not RADAR:IsPoweringUp()
            and RADAR:IsAntennaTransmitting(ant), profile = ac.profile
    }
end

-- Local client snapshot only: no network entities or broadcast are created.
exports('GetRadarTransmissions', function()
    local out = {}
    for _, ant in ipairs(antennaNames) do
        local tx = transmission(ant)
        if tx then out[#out + 1] = tx end
    end
    return out
end)

exports('SetRadarAntennaProfile', function(ant, profile)
    if not cfg.antennas[ant] or not cfg.profiles[profile] then return false end
    cfg.antennas[ant].profile = profile
    selected[ant] = nil
    return true
end)

local function discover(vehicle, now)
    local maxRange = 0
    for _, a in pairs(cfg.antennas) do
        local p = cfg.profiles[a.profile]
        if p then maxRange = math.max(maxRange, p.range) end
    end
    local origin = GetEntityCoords(vehicle)
    local nextPool = {}
    for v in UTIL:EnumerateVehicles() do
        if v ~= vehicle and DoesEntityExist(v) and RADAR:IsVehicleValid(v) then
            local d = GetEntityCoords(v) - origin
            if dot(d, d) <= (maxRange + 10.0) ^ 2 then nextPool[#nextPool + 1] = v end
        end
    end
    pool, lastDiscovery = nextPool, now
end

local function measure(tx, target, profile, old)
    if not DoesEntityExist(target) then return nil end
    local pos = GetEntityCoords(target)
    local delta = pos - tx.position
    local distance = math.sqrt(dot(delta, delta))
    if distance < 1.0 or distance > profile.range then return nil end
    local unit = { x = delta.x / distance, y = delta.y / distance, z = delta.z / distance }
    local cosine = math.max(-1.0, math.min(1.0, dot(unit, tx.direction)))
    local half = math.rad(profile.beamWidth * 0.5)
    local angle = math.acos(cosine)
    if half <= 0 or angle > half then return nil end
    local patrolVelocity, targetVelocity = GetEntityVelocity(tx.vehicle), GetEntityVelocity(target)
    local relative = { x = targetVelocity.x - patrolVelocity.x, y = targetVelocity.y - patrolVelocity.y, z = targetVelocity.z - patrolVelocity.z }
    local radial = dot(relative, unit)
    -- Compensate the signed patrol radial velocity; retain target cosine error.
    local measured = math.abs(radial + dot(patrolVelocity, unit))
    if measured < 0.1 then return nil end
    local heading = GetEntityForwardVector(target)
    local same = dot(heading, GetEntityForwardVector(tx.vehicle)) >= 0
    local lane = same and 'same' or 'opp'
    if distance > profile.range * RADAR:GetSettingValue(lane) then return nil end
    if not RADAR:CheckVehicleDataFitsMode(tx.antenna, lane) then return nil end
    -- Geometry is a return filter, never candidate discovery. GTA's LOS test
    -- includes world and vehicles; an obstructed path is rejected.
    if not HasEntityClearLosToEntity(tx.vehicle, target, 15) then return nil end
    local _, size = RADAR:GetDynamicRadius(target)
    local reflectivity = math.max(0.25, size / 9.0)
    local angular = math.exp(-profile.offAxis * (angle / half) ^ 2)
    local signal = profile.power * profile.sensitivity * reflectivity * angular / (1.0 + (distance / 50.0) ^ 2)
    local threshold = old == target and cfg.releaseThreshold or cfg.acquireThreshold
    if signal < threshold then return nil end
    return { veh = target, speed = measured, size = signal, signal = signal,
        rayType = lane, dir = radial < 0 and 1 or 2 }
end

local function process(vehicle)
    for _, ant in ipairs(antennaNames) do
        local tx, found = transmission(ant), {}
        if tx and tx.transmitting and RADAR:CanPerformMainTask() then
            local profile = cfg.profiles[tx.profile]
            for _, target in ipairs(pool) do
                local hit = measure(tx, target, profile, selected[ant])
                if hit then found[#found + 1] = hit end
            end
            table.sort(found, function(a, b) return a.signal > b.signal end)
            local strongest = found[1]
            if strongest and selected[ant] and strongest.veh ~= selected[ant] then
                for _, hit in ipairs(found) do
                    if hit.veh == selected[ant] and strongest.signal < hit.signal * cfg.switchRatio then
                        strongest = hit
                        break
                    end
                end
            end
            local fastest
            if strongest and RADAR:IsFastDisplayEnabled() then
                for _, hit in ipairs(found) do
                    if hit.veh ~= strongest.veh and hit.signal < strongest.signal and hit.speed > strongest.speed + 1.0
                        and (not fastest or hit.speed > fastest.speed) then fastest = hit end
                end
            end
            selected[ant] = strongest and strongest.veh or nil
            results[ant] = { strongest, fastest }
        else
            selected[ant], results[ant] = nil, {}
        end
    end
end

-- Replace only the acquisition entry points; the existing UI and sync remain.
function RADAR:RunThreads()
    if PLY:CanViewRadar() and self:CanPerformMainTask() and self:IsEitherAntennaOn() then
        local vehicle, now = PLY.veh, GetGameTimer()
        if vehicle ~= lastVehicle then
            pool, selected = {}, { front = nil, rear = nil }
            lastVehicle, lastDiscovery = vehicle, 0
        end
        if lastDiscovery == 0 or now - lastDiscovery >= cfg.discoveryInterval then discover(vehicle, now) end
        process(vehicle)
        Citizen.Wait(cfg.processingInterval)
    else
        pool, results, selected, lastVehicle, lastDiscovery = {}, { front = {}, rear = {} }, { front = nil, rear = nil }, 0, 0
        Citizen.Wait(250)
    end
end
function RADAR:UpdateVehiclePool() end
function RADAR:GetVehiclesForAntenna() return results end
