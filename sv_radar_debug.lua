-- The diagnostic is controlled by the server, using the same ACEs as CF admin tools.
local function toggleDebug(source)
    if source <= 0 then
        print('[cf_wars2x] /radardebug must be run in game.')
        return
    end
    if not (IsPlayerAceAllowed(source, 'command.radardebug')
        or IsPlayerAceAllowed(source, 'cf_admin.manage')
        or IsPlayerAceAllowed(source, 'group.admin')
        or IsPlayerAceAllowed(source, 'admin')) then
        TriggerClientEvent('cf_wars2x:radarDebugNotice', source, 'Radar debug: admin permission required.')
        return
    end
    TriggerClientEvent('cf_wars2x:toggleRadarDebug', source)
end

RegisterCommand('radardebug', toggleDebug, false)
RegisterNetEvent('cf_wars2x:requestRadarDebug', function()
    toggleDebug(source)
end)
