-- Standalone server authorization and client overlay checks.
local checks = 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end
local commands, events, sent, allowed = {}, {}, {}, {}
RegisterCommand = function(name, fn) commands[name] = fn end
RegisterNetEvent = function(name, fn) events[name] = fn end
IsPlayerAceAllowed = function(_, ace) return allowed[ace] == true end
TriggerClientEvent = function(name, target, data) sent[#sent+1] = {name=name, target=target, data=data} end
dofile('sv_radar_debug.lua')
commands.radardebug(12)
check(sent[1].name == 'cf_wars2x:radarDebugNotice' and sent[1].target == 12, 'non-admin denied')
allowed['admin'] = true
commands.radardebug(12)
check(sent[2].name == 'cf_wars2x:toggleRadarDebug' and sent[2].target == 12, 'admin toggle sent only to caller')
allowed['admin'] = nil; allowed['command.radardebug'] = true
commands.radardebug(14)
check(sent[3].target == 14 and sent[3].name == 'cf_wars2x:toggleRadarDebug', 'command ACE permitted')

allowed['command.radardebug'] = nil
source = 19; events['cf_wars2x:requestRadarDebug']()
check(sent[4].target == 19 and sent[4].name == 'cf_wars2x:radarDebugNotice', 'network request still requires admin')
allowed['admin'] = true
source = 12; events['cf_wars2x:requestRadarDebug']()
check(sent[5].target == 12 and sent[5].name == 'cf_wars2x:toggleRadarDebug', 'authorized network request toggles only caller')
local thread, drawn = nil, {}
Citizen = {CreateThread=function(fn) thread=coroutine.create(fn) end, Wait=function() coroutine.yield() end}
GetGameTimer = function() return 1000 end
DoesEntityExist = function() return true end
GetOffsetFromEntityInWorldCoords = function() return {x=0,y=0,z=0} end
GetEntityCoords = function() return {x=100,y=100,z=0} end
GetEntityVelocity = function() return {x=0,y=26.8224,z=0} end
GetVehicleNumberPlateText = function() return ' TEST123 ' end
PLY = {veh=1}
CONFIG = {radarEngine={antennas={front={offset={x=0,y=0,z=0}},rear={offset={x=0,y=0,z=0}}}}}
RADAR = {
    GetSettingValue=function() return 'mph' end,
    GetVehiclesForAntenna=function() return {front={{veh=2,speed=13.4112}},rear={}} end,
    IsAntennaTransmitting=function(_, ant) return ant == 'front' end,
}
BeginTextCommandThefeedPost=function() end; EndTextCommandThefeedPostTicker=function() end
SetTextFont=function() end; SetTextScale=function() end; SetTextColour=function() end; SetTextOutline=function() end
BeginTextCommandDisplayText=function() end
AddTextComponentSubstringPlayerName=function(line) drawn[#drawn+1]=line end
EndTextCommandDisplayText=function() end
local requested
TriggerServerEvent = function(name) requested = name end
dofile('cl_radar_debug.lua')
commands.radardebug()
check(requested == 'cf_wars2x:requestRadarDebug', 'client command sends authorization request')
source = 1; events['cf_wars2x:toggleRadarDebug']()
check(thread == nil, 'client-originated toggle rejected')
source = 65535; events['cf_wars2x:toggleRadarDebug']()
check(thread ~= nil, 'server toggle starts overlay')
drawn = {}
local ok, err = coroutine.resume(thread); assert(ok, err)
check(drawn[2]:find('FRONT live %[TEST123%] actual 60.00 | radar 30.00 mph | angle 45.0 deg') ~= nil,
    'overlay shows target plate, actual speed, radar speed and LOS angle')
check(drawn[3] == 'REAR: antenna not transmitting', 'rear state shown independently')
events['cf_wars2x:toggleRadarDebug']()
ok, err = coroutine.resume(thread); assert(ok, err)
check(coroutine.status(thread) == 'dead', 'second server toggle stops overlay')
local originalReadings = RADAR.GetVehiclesForAntenna
RADAR.GetVehiclesForAntenna = function() error('simulated debug failure') end
events['cf_wars2x:toggleRadarDebug']()
ok, err = coroutine.resume(thread); assert(ok, err)
check(coroutine.status(thread) == 'dead', 'sampling error closes thread cleanly')
RADAR.GetVehiclesForAntenna = originalReadings
events['cf_wars2x:toggleRadarDebug']()
check(coroutine.status(thread) == 'suspended', 'debug can restart after sampling failure')
ok, err = coroutine.resume(thread); assert(ok, err)
events['cf_wars2x:toggleRadarDebug']()
ok, err = coroutine.resume(thread); assert(ok, err)
print(('radar debug regression: %d checks passed'):format(checks))
