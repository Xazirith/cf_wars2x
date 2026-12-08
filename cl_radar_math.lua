-- Pure gameplay calculations shared by the client engine and offline tests.
RADAR_ENGINE_MATH = {}
local M = RADAR_ENGINE_MATH

function M.dot(a, b) return a.x*b.x + a.y*b.y + a.z*b.z end
function M.distance2(a, b)
    return (a.x-b.x)^2 + (a.y-b.y)^2 + (a.z-b.z)^2
end

-- Recover the target's radial ground velocity from relative Doppler plus the
-- patrol's radial contribution. No correction is applied for target cosine error.
function M.speed(patrol, target, line)
    local relative = { x=target.x-patrol.x, y=target.y-patrol.y, z=target.z-patrol.z }
    local closing = M.dot(relative, line)
    return math.abs(closing + M.dot(patrol, line)), closing < 0 and 1 or 2
end

-- Monostatic radar beat frequency from relative line-of-sight velocity.
function M.doppler(patrol, target, line, frequencyGHz)
    local relative = { x=target.x-patrol.x, y=target.y-patrol.y, z=target.z-patrol.z }
    return 2.0 * frequencyGHz * 1e9 * math.abs(M.dot(relative, line)) / 299792458.0
end

-- Audible beat proportional to the selected displayed radar speed (m/s).
function M.displayBeat(speed, frequencyGHz)
    return 2.0 * frequencyGHz * 1e9 * math.abs(speed) / 299792458.0
end

-- Target velocity determines traffic direction; stopped patrols use their local
-- forward vector. The deadband avoids changing mode on near-perpendicular traffic.
function M.traffic(patrolVelocity, patrolForward, targetVelocity, targetForward, previous)
    local function horizontal(v) return math.sqrt(v.x*v.x + v.y*v.y) end
    local p = horizontal(patrolVelocity) > 2.0 and patrolVelocity or patrolForward
    local t = horizontal(targetVelocity) > 2.0 and targetVelocity or targetForward
    local den = horizontal(p) * horizontal(t)
    if den < 0.001 then return previous, false end
    local alignment = (p.x*t.x + p.y*t.y) / den
    if alignment > 0.15 then return 'same', true end
    if alignment < -0.15 then return 'opp', true end
    return previous, false -- callers limit retention in the ambiguous band
end

-- Intersect a finite beam sample with a vehicle-sized vertical cylinder.
function M.vehicleBlocksSegment(from, to, center, radius, halfHeight)
    local dx, dy = to.x - from.x, to.y - from.y
    local length2 = dx * dx + dy * dy
    if length2 < 0.001 then return false end
    local t = ((center.x - from.x) * dx + (center.y - from.y) * dy) / length2
    if t <= 0 or t >= 1 then return false end
    local x, y = from.x + t * dx - center.x, from.y + t * dy - center.y
    local z = from.z + t * (to.z - from.z)
    return x*x + y*y <= radius*radius and math.abs(z - center.z) <= halfHeight
end

function M.strength(profile, size, distance, angle, half, attenuation)
    local angular = math.exp(-profile.offAxis * (angle / half)^2)
    return profile.power * profile.sensitivity * math.max(0.25, size / 9.0) * angular
        * attenuation / (1.0 + (distance / (profile.range * 0.15))^2)
end

-- One live reading per antenna: select the highest measured speed.
function M.fastest(found)
    local fastest
    for _, hit in ipairs(found) do
        if not fastest or hit.speed > fastest.speed then fastest = hit end
    end
    return fastest
end

function M.accept(signal, retained, cfg)
    return signal >= (retained and cfg.releaseThreshold or cfg.acquireThreshold)
end
