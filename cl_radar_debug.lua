-- Live diagnostic only: this does not modify readings, locks or the radar UI.
local enabled, running = false, false
local lines, lastSample = {}, nil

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
    local output = { 'RADAR DEBUG - live targets (toggle /radardebug)' }
    for _, ant in ipairs({ 'front', 'rear' }) do
        if RADAR:IsAntennaTransmitting(ant) then
            output[#output+1] = describe(ant, 'live', readings[ant][1], unit, multiplier)
        else
            output[#output+1] = ant:upper() .. ': antenna not transmitting'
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
                local ok, err = pcall(draw, lines)
                if not ok then
                    print(('[cf_wars2x] radar debug display: %s'):format(tostring(err)))
                    notify('Radar debug display error; see F8 console.')
                    enabled = false
                    break
                end
                Citizen.Wait(0)
            end
            lines, lastSample, running = {}, nil, false
        end)
    end
end)
