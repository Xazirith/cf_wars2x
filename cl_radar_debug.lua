-- Live diagnostic only: this does not modify readings, locks or the radar UI.
local enabled, running = false, false
local lines, lastSample = {}, nil
local conePreviewRange = 250.0

local function drawLOS()
    for _, record in ipairs(RADAR:GetRadarLOSDebug()) do
        local function line(from, to, status)
            if not from or not to then return end
            local r, g, b = 255, 210, 40
            if status == 'clear' then r, g, b = 60, 255, 100
            elseif status == 'blocked' then r, g, b = 255, 60, 60
            elseif status == 'rejected' then r, g, b = 220, 80, 255 end
            DrawLine(from.x, from.y, from.z, to.x, to.y, to.z, r, g, b, 255)
        end
        local drew = false
        for _, sample in pairs(record.samples or {}) do
            line(sample.from, sample.hit or sample.to, sample.status)
            drew = true
        end
        if not drew then line(record.from, record.to, record.status) end
    end
end

-- Draw the horizontal section of each live antenna cone. The preview is capped
-- so the lines remain useful at street level; sensitivity still limits range.
local function drawCones()
    if not PLY:CanViewRadar() or not RADAR:CanPerformMainTask() or not DoesEntityExist(PLY.veh) then return end
    local forward = GetEntityForwardVector(PLY.veh)
    local horizontal = math.sqrt(forward.x * forward.x + forward.y * forward.y)
    if horizontal < 0.001 then return end
    for _, ant in ipairs({ 'front', 'rear' }) do
        local mode = RADAR:GetAntennaMode(ant)
        local ac = CONFIG.radarEngine.antennas[ant]
        local profile = ac and CONFIG.radarEngine.profiles[ac.profile]
        if profile and RADAR:IsAntennaTransmitting(ant) and mode > 0 then
            local sensitivity = 0
            if mode == 1 or mode == 3 then sensitivity = math.max(sensitivity, RADAR:GetSettingValue('same') or 0) end
            if mode == 2 or mode == 3 then sensitivity = math.max(sensitivity, RADAR:GetSettingValue('opp') or 0) end
            local range = math.min(conePreviewRange, profile.range * sensitivity)
            if range > 0 then
                local origin = GetOffsetFromEntityInWorldCoords(PLY.veh, ac.offset.x, ac.offset.y, ac.offset.z)
                local sign = ant == 'front' and 1 or -1
                local fx, fy = sign * forward.x / horizontal, sign * forward.y / horizontal
                local half = math.rad(profile.beamWidth * 0.5)
                local red, green, blue = ant == 'front' and 60 or 255, ant == 'front' and 210 or 120, ant == 'front' and 255 or 70
                local function point(angle, dist)
                    local c, s = math.cos(angle), math.sin(angle)
                    return { x = origin.x + (fx*c - fy*s)*dist*horizontal,
                        y = origin.y + (fx*s + fy*c)*dist*horizontal,
                        z = origin.z + sign*forward.z*dist }
                end
                local function line(a, b)
                    DrawLine(a.x, a.y, a.z, b.x, b.y, b.z, red, green, blue, 210)
                end
                for i = 0, 8 do line(origin, point(-half + 2*half*i/8, range)) end
                for _, distance in ipairs({25.0, 75.0, 150.0, range}) do
                    if distance <= range then
                        local last = point(-half, distance)
                        for i = 1, 24 do
                            local nextPoint = point(-half + 2*half*i/24, distance)
                            line(last, nextPoint)
                            last = nextPoint
                        end
                    end
                end
            end
        end
    end
end

local function describe(ant, label, hit, units, multiplier)
    if not hit or not hit.veh or not DoesEntityExist(hit.veh) then
        return ('%s %s: no live target'):format(ant:upper(), label)
    end
    local ac = CONFIG.radarEngine.antennas[ant]
    local origin = GetOffsetFromEntityInWorldCoords(PLY.veh, ac.offset.x, ac.offset.y, ac.offset.z)
    local pos, vel = GetEntityCoords(hit.veh), GetEntityVelocity(hit.veh)
    local dx, dy, dz = pos.x-origin.x, pos.y-origin.y, pos.z-origin.z
    -- Use the exact beam point used for the live reading, including close
    -- targets where the target center is behind the antenna's origin.
    if hit.line then dx, dy, dz = hit.line.x, hit.line.y, hit.line.z end
    local distance = math.sqrt(dx*dx + dy*dy + dz*dz)
    local actual = math.sqrt(vel.x*vel.x + vel.y*vel.y + vel.z*vel.z)
    local angle = 0
    if distance > 0 and actual > 0 then
        local cosine = math.abs((dx*vel.x + dy*vel.y + dz*vel.z) / (distance*actual))
        angle = math.deg(math.acos(math.max(0, math.min(1, cosine))))
    end
    local plate = (GetVehicleNumberPlateText(hit.veh) or ''):gsub('~', ''):match('^%s*(.-)%s*$')
    return ('%s %s [%s] actual %.2f | radar %.2f %s | angle %.1f deg'):format(
        ant:upper(), label, plate, actual*multiplier, hit.speed*multiplier, units, angle)
end

local function sample()
    local unit = RADAR:GetSettingValue('speedType') == 'kmh' and 'km/h' or 'mph'
    local multiplier = unit == 'mph' and 2.2369362921 or 3.6
    local readings = RADAR:GetVehiclesForAntenna()
    local output = { 'RADAR DEBUG - live targets (toggle /radardebug)',
        'Cones: FRONT cyan, REAR orange; preview capped at 250m',
        'LOS: green clear, red blocked, yellow pending, purple filtered' }
    for _, ant in ipairs({ 'front', 'rear' }) do
        if RADAR:IsAntennaTransmitting(ant) then
            output[#output+1] = describe(ant, 'live', readings[ant][1], unit, multiplier)
        else
            output[#output+1] = ant:upper() .. ': antenna not transmitting'
        end
    end
    local shown = 0
    local records = RADAR:GetRadarLOSDebug()
    table.sort(records, function(a, b)
        local function distance(record)
            local dx, dy, dz = record.to.x-record.from.x, record.to.y-record.from.y, record.to.z-record.from.z
            return dx*dx + dy*dy + dz*dz
        end
        return distance(a) < distance(b)
    end)
    for _, record in ipairs(records) do
        if (record.status == 'rejected' or record.status == 'blocked' or record.status == 'pending') and shown < 3 then
            local plate = (GetVehicleNumberPlateText(record.vehicle) or ''):gsub('~', ''):match('^%s*(.-)%s*$')
            output[#output+1] = ('%s [%s]: %s'):format(record.antenna:upper(), plate, record.reason)
            shown = shown + 1
        end
    end
    return output
end

local function draw(linesToDraw)
    for i, line in ipairs(linesToDraw) do
        SetTextFont(0)
        SetTextScale(0.31, 0.31)
        SetTextColour(255, 255, 255, 255)
        SetTextOutline()
        BeginTextCommandDisplayText('STRING')
        AddTextComponentSubstringPlayerName(line)
        EndTextCommandDisplayText(0.015, 0.22 + (i-1)*0.022)
    end
end

local function notify(message)
    BeginTextCommandThefeedPost('STRING')
    AddTextComponentSubstringPlayerName(message)
    EndTextCommandThefeedPostTicker(false, false)
end

-- Client command gives immediate feedback and asks the server to authorize.
RegisterCommand('radardebug', function()
    notify('Radar debug: checking admin access...')
    TriggerServerEvent('cf_wars2x:requestRadarDebug')
end, false)

RegisterNetEvent('cf_wars2x:radarDebugNotice', function(message)
    if source ~= 65535 then return end
    notify(message)
end)

RegisterNetEvent('cf_wars2x:toggleRadarDebug', function()
    if source ~= 65535 then return end
    enabled = not enabled
    RADAR:SetRadarLOSDebug(enabled)
    local status = enabled and 'Radar debug ON' or 'Radar debug OFF'
    notify(status)
    print('[cf_wars2x] ' .. status)
    if enabled and not running then
        running = true
        Citizen.CreateThread(function()
            while enabled do
                local now = GetGameTimer()
                if not lastSample or now < lastSample or now - lastSample >= 100 then
                    local ok, result = pcall(sample)
                    if ok then
                        lines, lastSample = result, now
                    else
                        print(('[cf_wars2x] radar debug: %s'):format(tostring(result)))
                        notify('Radar debug error; see F8 console.')
                        enabled = false
                        break
                    end
                end
                local ok, err = pcall(function() draw(lines); drawCones(); drawLOS() end)
                if not ok then
                    print(('[cf_wars2x] radar debug display: %s'):format(tostring(err)))
                    notify('Radar debug display error; see F8 console.')
                    enabled = false
                    break
                end
                Citizen.Wait(0)
            end
            RADAR:SetRadarLOSDebug(false)
            lines, lastSample, running = {}, nil, false
        end)
    end
end)
