-- Run from the repository root with: lua GE-Jasco/tests/test_ge_relative_level.lua
local dir = "GE-Jasco/ge-zwave-switch/src/"
package.path = dir .. "?.lua;" .. package.path

local function capability(id, commands)
  local result = {ID = id, commands = {}}
  for _, name in ipairs(commands or {}) do result.commands[name] = {NAME = name} end
  return result
end
local caps = {
  switch = capability("switch", {"on", "off"}),
  switchLevel = capability("switchLevel", {"setLevel"}),
  statelessSwitchLevelStep = capability("statelessSwitchLevelStep", {"stepLevel"}),
  fanSpeed = capability("fanSpeed"), refresh = capability("refresh"),
  button = capability("button"), motionSensor = capability("motionSensor"),
  energyMeter = capability("energyMeter"), powerMeter = capability("powerMeter")
}
caps.button.button = {
  pushed_2x = function() return {} end,
  down_2x = function() return {} end,
  up_2x = function() return {} end
}
local classes = {BASIC = 1, SWITCH_BINARY = 2, SWITCH_MULTILEVEL = 3, CENTRAL_SCENE = 4}
local function command_class(name)
  local class = {
    SET = 1, REPORT = 2, NOTIFICATION = 3,
    value = {OFF_DISABLE = 0, ON_ENABLE = 255},
    key_attributes = {KEY_PRESSED_1_TIME = 1, KEY_RELEASED = 2, KEY_HELD_DOWN = 3,
      KEY_PRESSED_2_TIMES = 4, KEY_PRESSED_3_TIMES = 5, KEY_PRESSED_4_TIMES = 6, KEY_PRESSED_5_TIMES = 7}
  }
  function class:Set(args) return {class = name, command = "Set", args = args} end
  function class:Get(args) return {class = name, command = "Get", args = args} end
  return function() return class end
end
package.preload["st.capabilities"] = function() return caps end
package.preload["st.zwave.CommandClass"] = function() return classes end
for _, name in ipairs({"Basic", "SwitchBinary", "SwitchMultilevel", "CentralScene", "Configuration", "Association"}) do
  package.preload["st.zwave.CommandClass." .. name] = function() return command_class(name) end
end
local template
package.preload["st.zwave.driver"] = function()
  return function(_, t) template = t; return {run = function() end} end
end
package.preload["st.zwave.defaults"] = function() return {register_for_default_handlers = function() end} end
package.preload["st.zwave.constants"] = function()
  return {MIN_DIMMING_GET_STATUS_DELAY = 5, DEFAULT_POST_DIMMING_DELAY = 1, DEFAULT_GET_STATUS_DELAY = 2}
end
package.preload["st.utils"] = function()
  return {round = function(v) return math.floor(v + 0.5) end,
    clamp_value = function(v, lo, hi) return math.max(lo, math.min(hi, v)) end}
end
local warnings = {}
package.preload["log"] = function() return {warn = function(message) warnings[#warnings + 1] = message end} end
package.preload["zwave-fan-3-speed"] = function() return {} end
dofile(dir .. "init.lua")

local function device(level, switch, preferences)
  local d = {level = level, switch = switch, preferences = preferences or {}, fields = {}, sent = {}, timers = {}}
  function d:get_latest_state(_, cap)
    if cap == "switch" then return self.switch end
    return self.level
  end
  function d:get_field(key) return self.fields[key] end
  function d:set_field(key, value) self.fields[key] = value end
  function d:is_cc_supported(class) return class == classes.SWITCH_MULTILEVEL end
  function d:send_to_component(message) self.sent[#self.sent + 1] = message end
  function d:refresh() self.refreshed = true end
  function d:emit_event() end
  d.thread = {call_with_delay = function(_, delay, callback)
    d.timers[#d.timers + 1] = {delay = delay, callback = callback}
  end}
  return d
end
local step = template.capability_handlers.statelessSwitchLevelStep.stepLevel
local set = template.capability_handlers.switchLevel.setLevel
local off = template.capability_handlers.switch.off
local function rotate(d, value)
  step(nil, d, {component = "main", args = {stepSize = value}})
end
local function sent_value(d, index, value)
  assert(d.sent[index] and d.sent[index].args.value == value,
    "unexpected command " .. index .. ": expected " .. value)
end

local d = device(40, "on")
rotate(d, 10); rotate(d, 10); rotate(d, -20)
sent_value(d, 1, 50); sent_value(d, 2, 60); sent_value(d, 3, 40)
d.timers[2].callback() -- stale expiry must not clear the latest target
rotate(d, 10); sent_value(d, 4, 50)
d.level = 35
d.timers[#d.timers].callback()
rotate(d, 10); sent_value(d, 5, 45)

d = device(95, "on")
rotate(d, 15); sent_value(d, 1, 99)
rotate(d, 15); assert(#d.sent == 1)
rotate(d, -20); sent_value(d, 2, 80)

d = device(100, "on")
rotate(d, -1); sent_value(d, 1, 98)
rotate(d, 1); sent_value(d, 2, 99)
rotate(d, 1); assert(#d.sent == 2)

d = device(40, "on", {dimStepsZwave = 1, dimTimeZwave = 100})
rotate(d, 10)
assert(d.timers[1].delay == 11 and d.timers[2].delay == 13)

d = device(5, "on")
rotate(d, -15); sent_value(d, 1, 0)
rotate(d, -10); assert(#d.sent == 1)
rotate(d, 10); sent_value(d, 2, 10)

d = device(40, "on", {minDim = 20, maxBright = 70})
rotate(d, 80); sent_value(d, 1, 70)
rotate(d, -60); sent_value(d, 2, 20)
rotate(d, -20); sent_value(d, 3, 0)
rotate(d, 1); sent_value(d, 4, 20)

d = device(40, "on")
rotate(d, 10)
set(nil, d, {component = "main", args = {level = 70, rate = 3}})
assert(d.sent[2].class == "SwitchMultilevel" and d.sent[2].args.duration == 3)
d.level = 70
rotate(d, 10); sent_value(d, 3, 80)
off(nil, d, {component = "main", args = {}})
d.switch = "off"
rotate(d, 10); sent_value(d, 5, 10)

d = device(40, "on")
rotate(d, 10)
template.zwave_handlers[classes.BASIC][1](nil, d, {args = {value = 1}})
d.level = 25
rotate(d, 10); sent_value(d, 2, 35)

d = device(nil, "on")
rotate(d, 10); assert(d.refreshed and #d.sent == 0)
d = device(40, nil)
rotate(d, 10); assert(d.refreshed and #d.sent == 0)
d = device(40, "on", {switchMode = 1})
rotate(d, 10); assert(#d.sent == 0)
d = device(40, "on", {minDim = 80, maxBright = 20})
rotate(d, 10); assert(#d.sent == 0)
d = device(40, "on")
rotate(d, 101); rotate(d, 0); assert(#d.sent == 0 and #warnings >= 4)
print("relative dimming tests passed")
