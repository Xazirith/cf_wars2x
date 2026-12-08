-- Directional acquisition backend for WolfKnight's MIT-licensed Wraith ARS 2X.
local cfg, M = CONFIG.radarEngine, RADAR_ENGINE_MATH
local names = { 'front', 'rear' }
local pool, results = {}, { front = {}, rear = {} }
local state = { front = {}, rear = {} }
local lastDiscovery, lastVehicle, lastVehicleIdentity, lastRole = nil, nil, nil, nil
local generation = 0
local orphaned, outstanding = {}, { front = 0, rear = 0 }
local losDebugEnabled, losDebug = false, { front = {}, rear = {} }

function RADAR:SetRadarLOSDebug(enabled)
    losDebugEnabled = enabled == true
    losDebug = { front = {}, rear = {} }
end

function RADAR:GetRadarLOSDebug()
    local out, now = {}, GetGameTimer()
    if not losDebugEnabled then return out end
    for _, ant in ipairs(names) do
        for veh, record in pairs(losDebug[ant]) do
            if now >= record.time and now - record.time <= 300 and DoesEntityExist(veh) then
                out[#out+1] = record
            else
                losDebug[ant][veh] = nil
            end
        end
    end
    return out
end

local function recordLOS(tx, target, pos, status, reason, samples)
    if not losDebugEnabled then return end
    losDebug[tx.antenna][target] = { antenna=tx.antenna, vehicle=target,
        from=tx.position, to=pos, status=status, reason=reason, samples=samples, time=GetGameTimer() }
end
-- Bound all native handles, including tests being drained after invalidation.
local maxOutstanding = cfg.obstruction.maxProbesPerTick * 8

-- A shape-test handle must be polled to completion even if its target or
-- antenna was invalidated. Discard its result without affecting any return.
local function abandon(entry)
    if not entry or not entry.pending then return end
    for _, probe in pairs(entry.pending) do
        if not probe.done then orphaned[#orphaned+1] = probe end
    end
    entry.pending = nil
end

local function drainOrphans(now)
    for i = #orphaned, 1, -1 do
        local probe = orphaned[i]
        local status = GetShapeTestResultIncludingMaterial(probe.handle)
        if status ~= 1 or now < probe.started or now - probe.started > cfg.obstruction.timeout * 4 then
            table.remove(orphaned, i)
            outstanding[probe.antenna] = outstanding[probe.antenna] - 1
        end
    end
end

local function resetAntenna(ant)
    if state[ant].probes then
        for _, entry in pairs(state[ant].probes) do abandon(entry) end
    end
    state[ant] = { probes = {}, traffic = {} }
    results[ant] = {}
    -- These are transient readings, not the separately stored locked speed.
    RADAR:SetAntennaData(ant, nil, nil)
    RADAR:SetAntennaFastData(ant, nil, nil)
end
resetAntenna('front'); resetAntenna('rear')

local function validVehicle(v, identity)
    if not v or v == 0 or not DoesEntityExist(v) or not IsEntityAVehicle(v) then return false end
    if not identity then return true end
    if GetEntityModel(v) ~= identity.model then return false end
    local networked = NetworkGetEntityIsNetworked(v)
    if networked ~= identity.networked then return false end
    return not networked or NetworkGetNetworkIdFromEntity(v) == identity.netid
end

local function identity(v)
    local networked = NetworkGetEntityIsNetworked(v)
    return { model = GetEntityModel(v), networked = networked,
             netid = networked and NetworkGetNetworkIdFromEntity(v) or nil }
end

local function transmission(ant)
    local vehicle, ac = PLY.veh, cfg.antennas[ant]
    local profile = ac and cfg.profiles[ac.profile]
    if not profile or not validVehicle(vehicle) then return nil end
    local pos = GetOffsetFromEntityInWorldCoords(vehicle, ac.offset.x, ac.offset.y, ac.offset.z)
    local forward, sign = GetEntityForwardVector(vehicle), ant == 'front' and 1 or -1
    return { vehicle = vehicle, antenna = ant, position = pos,
        direction = { x=forward.x*sign, y=forward.y*sign, z=forward.z*sign },
        band = profile.band, frequencyGHz = profile.frequencyGHz, power = profile.power, sensitivity = profile.sensitivity,
        beamWidth = profile.beamWidth, offAxis = profile.offAxis, range = profile.range,
        transmitting = PLY:CanViewRadar() and RADAR:IsPowerOn() and not RADAR:IsPoweringUp()
            and RADAR:IsAntennaTransmitting(ant), profile = ac.profile }
end

exports('GetRadarTransmissions', function()
    local out = {}
    for _, ant in ipairs(names) do local tx = transmission(ant); if tx then out[#out+1] = tx end end
    return out
end)
exports('SetRadarAntennaProfile', function(ant, profile)
    if not cfg.antennas[ant] or not cfg.profiles[profile] then return false end
    cfg.antennas[ant].profile = profile
    resetAntenna(ant)
    return true
end)

local function discover(vehicle, now)
    local maxRange = 0
    for _, ant in ipairs(names) do
        local ac = cfg.antennas[ant]
        local p = ac and cfg.profiles[ac.profile]
        if p then maxRange = math.max(maxRange, p.range) end
    end
    local origin, nextPool = GetEntityCoords(vehicle), {}
    for v in UTIL:EnumerateVehicles() do
        if v ~= vehicle and validVehicle(v) and M.distance2(GetEntityCoords(v), origin) <= (maxRange + 10.0)^2
            and RADAR:IsVehicleValid(v) then
            nextPool[#nextPool+1] = { veh = v, identity = identity(v) }
        end
    end
    pool, lastDiscovery = nextPool, now
    -- Drop cached tests and direction state for vehicles no longer in range.
    local present = {}; for _, candidate in ipairs(pool) do present[candidate.veh] = true end
    for _, ant in ipairs(names) do
        for v in pairs(state[ant].probes) do if not present[v] then abandon(state[ant].probes[v]); state[ant].probes[v] = nil end end
        for v in pairs(state[ant].traffic) do if not present[v] then state[ant].traffic[v] = nil end end
    end
end

-- A return requires a clear path on at least one sample. The target itself is
-- not an obstruction; any other collision blocks that sample.
local function sampleFactor(hit, entity, material, target)
    if hit == false or hit == 0 then return 1.0 end
    if hit == true or hit == 1 then return entity == target and 1.0 or 0.0 end
    return 0.0
end

local function poll(entry, target, now)
    if not entry.pending then return end
    for index, probe in pairs(entry.pending) do
        if not probe.done then
            local status, hit, endPos, _, material, entity = GetShapeTestResultIncludingMaterial(probe.handle)
            if status ~= 1 then outstanding[probe.antenna] = outstanding[probe.antenna] - 1 end
            if status == 2 and now >= probe.started and now - probe.started <= cfg.obstruction.maxAge then
                probe.done, probe.factor = true, sampleFactor(hit, entity, material, target)
                if losDebugEnabled then
                    entry.debugSamples = entry.debugSamples or {}
                    entry.debugSamples[index] = { from=probe.from, to=probe.to,
                        hit=probe.factor == 0 and endPos or nil,
                        status=probe.factor == 1 and 'clear' or 'blocked' }
                end
                -- A single clear sample establishes partial visibility. Publish it
                -- immediately, but continue draining the other native handle.
                if probe.factor == 1.0 then
                    entry.factor, entry.at = 1.0, now
                    entry.from, entry.to = entry.pendingFrom, entry.pendingTo
                end
            elseif status == 0 or status == 2 or now < probe.started or now - probe.started > cfg.obstruction.timeout then
                if status == 1 then orphaned[#orphaned+1] = probe end
                probe.done, probe.failed = true, true
            end
        end
    end
    local a, b = entry.pending[1], entry.pending[2]
    if a and b and a.done and b.done then
        if not a.failed and not b.failed and a.factor == 0 and b.factor == 0 then
            entry.factor, entry.at = 0.0, now
            entry.from, entry.to = entry.pendingFrom, entry.pendingTo
        end
        entry.pending, entry.pendingFrom, entry.pendingTo = nil, nil, nil
    end
end

-- Poll every in-flight handle independently of the next target scan. A vehicle
-- may move outside the beam between scans, but its native handle still needs to
-- reach a terminal status. This also avoids leaving completed probes unread for
-- an entire processing interval.
function RADAR:PollObstructionProbes()
    local now, pending = GetGameTimer(), false
    drainOrphans(now)
    for _, ant in ipairs(names) do
        for target, entry in pairs(state[ant].probes) do
            if entry.pending then
                pending = true
                if validVehicle(target, entry.identity) then
                    poll(entry, target, now)
                else
                    abandon(entry)
                    state[ant].probes[target] = nil
                end
            end
        end
    end
    return pending or #orphaned > 0
end

Citizen.CreateThread(function()
    while true do
        local busy = RADAR:PollObstructionProbes()
        Citizen.Wait(busy and 0 or 50)
    end
end)

-- Vehicle collision probes can miss remote vehicles at distance. Test both
-- sightline samples against streamed vehicle bounds across the full beam range.
local function vehicleObstructs(tx, candidate)
    local min, max = GetModelDimensions(candidate.identity.model)
    local halfWidth = math.max(0.25, math.min(1.5, (max.x - min.x) * 0.35))
    local endpoints = {
        GetOffsetFromEntityInWorldCoords(candidate.veh, -halfWidth, 0.0, 0.3),
        GetOffsetFromEntityInWorldCoords(candidate.veh, halfWidth, 0.0, 0.3)
    }
    local blocked = { false, false }
    for _, other in ipairs(pool) do
        if other.veh ~= candidate.veh and validVehicle(other.veh, other.identity) then
            local lo, hi = GetModelDimensions(other.identity.model)
            local center = GetOffsetFromEntityInWorldCoords(other.veh,
                (lo.x + hi.x) * 0.5, (lo.y + hi.y) * 0.5, (lo.z + hi.z) * 0.5)
            local radius = math.max(0.2, (hi.x - lo.x) * 0.5)
            local halfHeight = math.max(0.3, (hi.z - lo.z) * 0.5)
            for i = 1, 2 do
                if not blocked[i] and M.vehicleBlocksSegment(tx.position, endpoints[i], center, radius, halfHeight) then
                    blocked[i] = true
                end
            end
            if blocked[1] and blocked[2] then return true end
        end
    end
    return false
end

-- Sampling is performed only after beam/mode filtering. Each candidate gets two
-- offset rays; at least one must be clear. Tests are asynchronous and
-- capped per processing tick across both antennas.
local function obstruction(tx, candidate, pos, now, budget)
    local entries = state[tx.antenna].probes
    local entry = entries[candidate.veh]
    if not entry or not validVehicle(candidate.veh, entry.identity) then
        abandon(entry)
        entry = { identity = candidate.identity }; entries[candidate.veh] = entry
    end
    poll(entry, candidate.veh, now)
    local maxMove2 = cfg.obstruction.maxMovement^2
    local fresh = entry.at and now >= entry.at and now - entry.at <= cfg.obstruction.maxAge
    local moved = entry.at and (M.distance2(entry.from, tx.position) > maxMove2
        or M.distance2(entry.to, pos) > maxMove2)
    -- Movement requests a refresh but must not cancel an in-flight test. The
    -- previous result remains usable only for its bounded cache lifetime.
    if (not fresh or moved or now - entry.at >= cfg.obstruction.refreshInterval)
        and not entry.pending and budget.left >= 2 and outstanding[tx.antenna] + 2 <= maxOutstanding then
        entry.pending, entry.pendingFrom, entry.pendingTo = {}, tx.position, pos
        local min, max = GetModelDimensions(candidate.identity.model)
        local halfWidth = math.max(0.25, math.min(1.5, (max.x - min.x) * 0.35))
        for i = 1, 2 do
            local side = i == 1 and -halfWidth or halfWidth
            local endpoint = GetOffsetFromEntityInWorldCoords(candidate.veh, side, 0.0, 0.3)
            local from = tx.position
            local handle = StartShapeTestLosProbe(from.x, from.y, from.z, endpoint.x, endpoint.y, endpoint.z,
                339, tx.vehicle, 4)
            entry.pending[i] = { handle = handle, started = now, antenna = tx.antenna, from=from, to=endpoint }
            outstanding[tx.antenna] = outstanding[tx.antenna] + 1
            budget.left = budget.left - 1
        end
    end
    return fresh and entry.factor or nil
end

local function measure(tx, candidate, now, budget)
    local target = candidate.veh
    if not validVehicle(target, candidate.identity) then return nil end
    local pos = GetEntityCoords(target)
    -- Split at the patrol vehicle's center, independently of antenna offsets.
    local patrolPos, forward = GetEntityCoords(tx.vehicle), GetEntityForwardVector(tx.vehicle)
    local side = (pos.x - patrolPos.x) * forward.x + (pos.y - patrolPos.y) * forward.y
    if (tx.antenna == 'front' and side <= 0) or (tx.antenna == 'rear' and side >= 0) then return nil end
    local delta = { x=pos.x-tx.position.x, y=pos.y-tx.position.y, z=pos.z-tx.position.z }
    local distance = math.sqrt(M.dot(delta, delta))
    if distance > tx.range then return nil end
    local half = math.rad(tx.beamWidth * 0.5)
    if half <= 0 then return nil end
    local angle = math.pi
    if distance > 0.01 then
        angle = math.acos(math.max(-1.0, math.min(1.0, M.dot(delta, tx.direction)/distance)))
    end
    if distance < 5.0 or angle > half then
        -- Test center and edges, not only corners: a close vehicle can
        -- straddle the beam with all four corners outside it. Pick an actual
        -- point in the antenna's cone for its radial speed calculation.
        local min, max = GetModelDimensions(candidate.identity.model)
        local bestAngle, bestDelta, bestDistance = math.pi, nil, nil
        for _, x in ipairs({ 0.0, min.x, max.x }) do
            for _, y in ipairs({ 0.0, min.y, max.y }) do
                local point = GetOffsetFromEntityInWorldCoords(target, x, y, 0.3)
                local d = { x=point.x-tx.position.x, y=point.y-tx.position.y, z=point.z-tx.position.z }
                local length = math.sqrt(M.dot(d,d))
                if length > 0.01 and length <= tx.range then
                    local a = math.acos(math.max(-1.0, math.min(1.0, M.dot(d,tx.direction)/length)))
                    if a < bestAngle then bestAngle, bestDelta, bestDistance = a, d, length end
                end
            end
        end
        if not bestDelta or bestAngle > half then
            recordLOS(tx, target, pos, 'rejected', 'outside cone')
            return nil
        end
        delta, distance, angle = bestDelta, bestDistance, bestAngle
    end
    local unit = { x=delta.x/distance, y=delta.y/distance, z=delta.z/distance }
    local patrolVelocity, targetVelocity = GetEntityVelocity(tx.vehicle), GetEntityVelocity(target)
    local speed, dir = M.speed(patrolVelocity, targetVelocity, unit)
    -- Wraith's direction codes are vehicle-relative: code 1 points forward.
    -- Closing traffic points backward on the front antenna and forward on the rear.
    if tx.antenna == 'front' then dir = dir == 1 and 2 or 1 end
    -- A moving vehicle can have no measurable radial speed when travelling
    -- perpendicular to the beam. Keep tracking it and show zero in that case.
    if M.dot(targetVelocity, targetVelocity) < 0.01 then
        recordLOS(tx, target, pos, 'rejected', 'target stationary')
        return nil
    end
    -- Operator modes follow actual relative closing/receding motion.
    local relative = { x=targetVelocity.x-patrolVelocity.x, y=targetVelocity.y-patrolVelocity.y,
        z=targetVelocity.z-patrolVelocity.z }
    local radial = M.dot(relative, unit)
    local lane = radial < -0.01 and 'opp' or (radial > 0.01 and 'same' or nil)
    local mode = RADAR:GetAntennaMode(tx.antenna)
    local relativeSpeed = math.sqrt(M.dot(relative, relative))
    -- Cross traffic has little radial motion and reverses its radial sign as
    -- it crosses the antenna axis. Both directional modes can observe it.
    if relativeSpeed > 0.1 and math.abs(radial) / relativeSpeed <= 0.3 and mode ~= 3 then
        lane = mode == 1 and 'same' or 'opp'
    elseif not lane then
        lane = mode == 1 and 'same' or 'opp'
    end
    if math.abs(radial) <= 0.01 then dir = 0 end
    if not RADAR:CheckVehicleDataFitsMode(tx.antenna, lane) then
        recordLOS(tx, target, pos, 'rejected', 'direction mode')
        return nil
    end
    if distance > tx.range * RADAR:GetSettingValue(lane) then
        recordLOS(tx, target, pos, 'rejected', 'sensitivity range')
        return nil
    end
    local function blocked(reason)
        recordLOS(tx, target, pos, 'blocked', reason)
        local st = state[tx.antenna]
        if st.peak and st.peak.veh == target then st.peak = nil end
        return nil
    end
    if not HasCollisionLoadedAroundEntity(tx.vehicle) or not HasCollisionLoadedAroundEntity(target) then return blocked('collision not loaded') end
    if not HasEntityClearLosToEntity(tx.vehicle, target, 17) then return blocked('entity LOS') end
    if vehicleObstructs(tx, candidate) then return blocked('vehicle obstruction') end
    local factor = obstruction(tx, candidate, pos, now, budget)
    local entry = state[tx.antenna].probes[target]
    if factor == 0 then
        recordLOS(tx, target, pos, 'blocked', 'collision probes', entry and entry.debugSamples)
        local st = state[tx.antenna]
        if st.peak and st.peak.veh == target then st.peak = nil end
        return nil
    end
    if not factor then
        local samples = {}
        if entry and entry.pending then
            for i, probe in pairs(entry.pending) do samples[i] = { from=probe.from, to=probe.to, status='pending' } end
        end
        recordLOS(tx, target, pos, 'pending', 'collision probes', samples)
        return nil
    end
    recordLOS(tx, target, pos, 'clear', 'collision probes', entry and entry.debugSamples)
    local _, size = RADAR:GetDynamicRadius(target)
    local model = candidate.identity.model
    local reflectivity = IsThisModelABike(model) and (cfg.motorcycleReflectivity or 0.3)
        or IsThisModelABicycle(model) and (cfg.bicycleReflectivity or 0.15) or 1.0
    local signal = M.strength(tx, size, distance, angle, half, factor * reflectivity)
    local st = state[tx.antenna]
    local retained = st.strong == target
    if not M.accept(signal, retained, cfg) then
        recordLOS(tx, target, pos, 'rejected', 'signal below threshold')
        return nil
    end
    return { veh = target, identity = candidate.identity, speed = speed, size = signal, signal = signal,
        rayType = lane, dir = dir, time = now, vehicle = tx.vehicle, generation = generation,
        dopplerHz = M.displayBeat(speed, tx.frequencyGHz), line = unit }
end

local function active(ant)
    return PLY:CanViewRadar() and RADAR:CanPerformMainTask() and RADAR:IsAntennaTransmitting(ant)
        and RADAR:GetAntennaMode(ant) > 0 and validVehicle(PLY.veh)
end

local function process(now)
    local work = {}
    for _, ant in ipairs(names) do
        local tx = transmission(ant)
        if tx and tx.transmitting and active(ant) then
            work[#work+1] = { ant = ant, tx = tx, found = {} }
        else
            resetAntenna(ant)
        end
    end
    -- Each antenna has its own full probe budget, candidate cursor and
    -- pending-handle cap; traffic on one side cannot slow the other.
    local quota = math.floor(cfg.obstruction.maxProbesPerTick / 2) * 2
    for _, w in ipairs(work) do
        local st, priority, budget = state[w.ant], {}, { left = quota }
        for _, candidate in ipairs(pool) do
            if candidate.veh == st.strong then
                priority[candidate.veh] = true
                local hit = measure(w.tx, candidate, now, budget)
                if hit then w.found[#w.found+1] = hit end
            end
        end
        local count = #pool
        local cursor = st.cursor or 0
        for n = 1, count do
            local candidate = pool[((cursor + n - 1) % count) + 1]
            if not priority[candidate.veh] then
                local hit = measure(w.tx, candidate, now, budget)
                if hit then w.found[#w.found+1] = hit end
            end
        end
        if count > 0 then st.cursor = (cursor + math.max(1, math.floor(quota / 2))) % count end
    end
    for _, w in ipairs(work) do
        local st = state[w.ant]
        local live = M.fastest(w.found)
        st.strong = live and live.veh or nil
        -- Red is one five-second peak snapshot of the selected live reading.
        -- A faster reading replaces it and restarts the timer; no queue exists.
        if RADAR:IsFastDisplayEnabled() then
            if st.peak and (now < st.peak.time or now >= st.peak.expires) then st.peak = nil end
            -- A captured target cannot remain on the opposite antenna after passing the cruiser.
            if st.peak and validVehicle(st.peak.veh, st.peak.identity) then
                local targetPos = GetEntityCoords(st.peak.veh)
                local patrolPos = GetEntityCoords(w.tx.vehicle)
                local forward = GetEntityForwardVector(w.tx.vehicle)
                local side = (targetPos.x - patrolPos.x) * forward.x + (targetPos.y - patrolPos.y) * forward.y
                if (w.ant == 'front' and side <= 0) or (w.ant == 'rear' and side >= 0) then st.peak = nil end
            end
            if live and (not st.peak or live.speed > st.peak.speed) then
                st.peak = { veh=live.veh, identity=live.identity, speed=live.speed, dir=live.dir,
                    rayType=live.rayType, vehicle=live.vehicle, generation=live.generation,
                    time=now, expires=now + 5000, captured=true }
            end
        else
            st.peak = nil
        end
        results[w.ant] = { live, st.peak }
    end
end

local function resetAll()
    pool, lastDiscovery, lastVehicle, lastVehicleIdentity, lastRole = {}, nil, nil, nil, nil
    generation = generation + 1
    resetAntenna('front'); resetAntenna('rear')
end

function RADAR:RunThreads()
    if PLY:CanViewRadar() and self:CanPerformMainTask() and self:IsEitherAntennaOn() and validVehicle(PLY.veh) then
        local vehicle, now = PLY.veh, GetGameTimer()
        local role = PLY.inDriverSeat and 'driver' or (PLY.inPassengerSeat and 'passenger' or 'other')
        if vehicle ~= lastVehicle or role ~= lastRole or not validVehicle(vehicle, lastVehicleIdentity) then
            resetAll()
            lastVehicle, lastVehicleIdentity, lastRole = vehicle, identity(vehicle), role
        end
        if not lastDiscovery or now - lastDiscovery >= cfg.discoveryInterval or now < lastDiscovery then discover(vehicle, now) end
        process(now)
        Citizen.Wait(cfg.processingInterval)
    else
        if lastVehicle then resetAll() end
        Citizen.Wait(250)
    end
end
function RADAR:UpdateVehiclePool() end
function RADAR:GetVehiclesForAntenna()
    local now, out = GetGameTimer(), { front = {}, rear = {} }
    for _, ant in ipairs(names) do
        if active(ant) then
            for i = 1, 2 do
                local hit = results[ant][i]
                if hit and hit.vehicle == PLY.veh and validVehicle(PLY.veh, lastVehicleIdentity)
                    and hit.generation == generation and now >= hit.time
                    and RADAR:CheckVehicleDataFitsMode(ant, hit.rayType)
                    and ((i == 1 and now - hit.time <= cfg.maxReadingAge and validVehicle(hit.veh, hit.identity))
                        or (i == 2 and RADAR:IsFastDisplayEnabled() and now < hit.expires)) then
                    out[ant][i] = hit
                end
            end
        end
    end
    return out
end

-- Invalidate instantaneous readings when controls change, including changes
-- received through the existing passenger synchronization handlers.
local toggleAntenna, setMode, resetOriginal = RADAR.ToggleAntenna, RADAR.SetAntennaMode, RADAR.ResetAntenna
function RADAR:ToggleAntenna(ant)
    toggleAntenna(self, ant)
    resetAntenna(ant)
end
function RADAR:SetAntennaMode(ant, mode)
    local previous = self:GetAntennaMode(ant)
    setMode(self, ant, mode)
    if self:GetAntennaMode(ant) ~= previous then resetAntenna(ant) end
end
function RADAR:ResetAntenna(ant)
    resetOriginal(self, ant)
    resetAntenna(ant)
end
