-- Transmit only live selected returns; captured and locked speeds are historical.
Citizen.CreateThread(function()
    while true do
        local front, rear = 0, 0
        local volume = tonumber(RADAR:GetSettingValue('doppler')) or 0
        if volume > 0 and PLY:CanViewRadar() and RADAR:CanPerformMainTask() then
            local returns = RADAR:GetVehiclesForAntenna()
            front = returns.front[1] and returns.front[1].dopplerHz or 0
            rear = returns.rear[1] and returns.rear[1].dopplerHz or 0
        end
        SendNUIMessage({ _type='doppler', front=front, rear=rear, volume=volume })
        Citizen.Wait(100)
    end
end)

AddEventHandler('onClientResourceStop', function(name)
    if name == GetCurrentResourceName() then
        SendNUIMessage({ _type='doppler', front=0, rear=0, volume=0 })
    end
end)

-- Only the resource's own NUI can invoke this callback; do not accept data as code.
RegisterNUICallback('dopplerAudioStatus', function(data, cb)
    if type(data) == 'table' and type(data.message) == 'string' then
        print(('[cf_wars2x] Doppler audio: %s'):format(data.message:sub(1, 200)))
    end
    cb({ ok=true })
end)
