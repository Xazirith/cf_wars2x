local checks = 0
local function check(ok, message) checks=checks+1; assert(ok, message) end
local thread, messages, events = nil, {}, {}
Citizen = { CreateThread=function(fn) thread=coroutine.create(fn) end, Wait=function() coroutine.yield() end }
AddEventHandler=function(name,fn) events[name]=fn end
GetCurrentResourceName=function() return 'cf_wars2x' end
SendNUIMessage=function(msg) messages[#messages+1]=msg end
local volume, powered = 0.4, true
PLY = { CanViewRadar=function() return powered end }
RADAR = {
    GetSettingValue=function() return volume end,
    CanPerformMainTask=function() return true end,
    GetVehiclesForAntenna=function() return {front={{dopplerHz=500}},rear={{dopplerHz=800}}} end,
}
local callbacks = {}
RegisterNUICallback = function(name, fn) callbacks[name] = fn end
dofile('cl_doppler.lua')
local acknowledged
callbacks.dopplerAudioStatus({message='test unavailable audio'}, function(result) acknowledged=result.ok end)
check(acknowledged == true, 'NUI audio failure callback acknowledged')
local ok, err = coroutine.resume(thread); assert(ok, err)
check(messages[1].front==500 and messages[1].rear==800 and messages[1].volume==0.4,
    'both live antennas send independent Doppler frequencies and volume')
volume=0; ok, err = coroutine.resume(thread); assert(ok, err)
check(messages[2].front==0 and messages[2].rear==0 and messages[2].volume==0, 'volume off silences both tones')
volume=0.4; powered=false; ok, err = coroutine.resume(thread); assert(ok, err)
check(messages[3].front==0 and messages[3].rear==0, 'leaving radar silences both tones')
events.onClientResourceStop('cf_wars2x')
check(messages[4].volume==0 and messages[4].front==0 and messages[4].rear==0, 'resource stop silences output')
print(('Doppler regression: %d checks passed'):format(checks))
