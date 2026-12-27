-- Drift Look Camera for BeamNG.drive
-- v0.1.3
-- Global camera filter: smoothly turns the cockpit view toward the vehicle's
-- actual travel direction during forward motion.

local C = {}
C.__index = C

-- User-tunable settings
local MAX_YAW_DEG = 78        -- Maximum head turn in either direction
local DEADZONE_DEG = 2.0      -- Ignore tiny slip angles
local MIN_SPEED = 4.5         -- m/s; do not react below this speed
local MIN_FORWARD_SPEED = 1.0 -- m/s; ignore reverse/near-sideways motion
local RESPONSE = 6.5          -- Higher = faster response

local WORLD_UP = vec3(0, 0, 1)
local MAX_YAW = math.rad(MAX_YAW_DEG)
local DEADZONE = math.rad(DEADZONE_DEG)
local TWO_PI = math.pi * 2

local function clamp(value, low, high)
  return math.max(low, math.min(high, value))
end

local function wrapAngle(angle)
  while angle > math.pi do angle = angle - TWO_PI end
  while angle < -math.pi do angle = angle + TWO_PI end
  return angle
end

local function getActiveCameraName()
  if not core_camera or type(core_camera.getActiveCamName) ~= "function" then
    return nil
  end

  -- Player 0 is the local player in BeamNG's GE camera API.
  local ok, name = pcall(core_camera.getActiveCamName, 0)
  if not ok then
    return nil
  end

  return name
end

local function isInteriorCamera(name)
  if type(name) ~= "string" then
    return false
  end

  -- Different vehicles/mods expose their cabin cameras under different names.
  -- The user's log reports "occupant.FR", so occupant.* must be included.
  return name == "driver"
      or name == "onboard"
      or name == "onboard.driver"
      or name:match("^onboard%.") ~= nil
      or name:match("^occupant%.") ~= nil
end

function C:init()
  self.isGlobal = true
  self.isFilter = true
  self.hidden = true
  self.runningOrder = 0.95

  self.currentYaw = 0
  self.loggedLoaded = false
  self.loggedInterior = false
end

function C:update(data)
  if not data then return true end
  if data.renderView and data.renderView ~= "main" then return true end
  if not data.res or not data.res.rot then return true end

  if not self.loggedLoaded then
    log("I", "DriftLookCamera", "v0.1.3 filter is running")
    self.loggedLoaded = true
  end

  local cameraName = getActiveCameraName()
  if not isInteriorCamera(cameraName) then
    self.currentYaw = 0
    return true
  end

  if not self.loggedInterior then
    log("I", "DriftLookCamera", "interior camera detected: " .. tostring(cameraName))
    self.loggedInterior = true
  end

  local targetYaw = 0

  if data.veh and data.vel then
    -- getDirectionVector() points in the direction the vehicle is facing.
    local forward = vec3(data.veh:getDirectionVector())
    local velocity = vec3(data.vel)

    -- Calculate slip in the horizontal road plane.
    forward.z = 0
    velocity.z = 0

    local forwardLength = forward:length()
    local speed = velocity:length()

    if speed >= MIN_SPEED and forwardLength > 0.001 then
      forward = forward / forwardLength
      local forwardSpeed = velocity:dot(forward)

      -- Do not make the head look around while reversing or spinning in place.
      if forwardSpeed >= MIN_FORWARD_SPEED then
        local velocityDir = velocity / speed
        local crossZ = forward.x * velocityDir.y - forward.y * velocityDir.x
        local dot = clamp(forward:dot(velocityDir), -1, 1)
        local slipAngle = math.atan2(crossZ, dot)

        if math.abs(slipAngle) > DEADZONE then
          local limitedSlip = clamp(slipAngle, -MAX_YAW, MAX_YAW)
          targetYaw = -limitedSlip
        end
      end
    end
  end

  -- Smooth in radians, using render-frame delta time.
  local dt = tonumber(data.dtReal) or tonumber(data.dt) or (1 / 60)
  dt = clamp(dt, 0, 0.1)
  local blend = 1 - math.exp(-RESPONSE * dt)
  self.currentYaw = self.currentYaw
      + wrapAngle(targetYaw - self.currentYaw) * blend

  if math.abs(self.currentYaw) > 0.0001 then
    local yawRotation = quatFromAxisAngle(WORLD_UP, self.currentYaw)
    data.res.rot = yawRotation * data.res.rot
  end

  return true
end

return function(...)
  local instance = ... or {}
  setmetatable(instance, C)
  instance:init()
  return instance
end
