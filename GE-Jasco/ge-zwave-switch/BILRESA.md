# BILRESA relative dimming

The wall dimmer, motion dimmer and plug-in dimmer profiles expose the proposed
`statelessSwitchLevelStep` capability, version 1. Its `stepLevel` command takes
one required integer argument, `stepSize`, from -100 to 100. It has no
attributes. Ordinary switches, non-dimming outlets and fans do not gain it.
Fingerprints and model configuration are unchanged.

A positive step brightens, a negative step dims, and zero does nothing. When
off, a positive step starts at zero and turns the dimmer on; a negative step
does nothing. A result at or below zero turns it off. Nonzero targets are
bounded by the profile's `minDim` and `maxBright` preferences when present;
otherwise the bounds are 1 and 100. Invalid minimum/maximum combinations are
rejected. Switch mode rejects relative commands. Z-Wave level 99 is reported
as 100; consequently a one-point decrease from 100 goes to 98.

The driver uses its existing absolute-level/off commands and device-configured
transition times. It tracks the last requested target temporarily so consecutive
steps do not all use the same old report. It does not publish an unconfirmed
level. The existing delayed Z-Wave queries update actual state, and the target
expires two seconds after the last scheduled query. Explicit on/off, absolute
level, and scene/double-tap commands clear it. A physical change without a
scene notification, or a failed command, may therefore be superseded by a
step until the target expires; very slow configured transitions lengthen that
window. If switch/level state is unknown, the step is not applied: the driver
logs a warning and refreshes the device; retry after a report. On some legacy
models `minDim` is only supported by newer firmware, so confirm the device's
actual configuration.

## Platform evidence and limitations

This [published capability snapshot](https://github.com/pySmartThings/capabilities/blob/main/json/standard/statelessSwitchLevelStep.json)
describes the proposed capability; the [SmartThings catalog endpoint](https://developer.smartthings.com/capabilities/statelessSwitchLevelStep)
was not accessible during this investigation. [An Edge driver implementation](https://github.com/iquix/ST-Edge-Driver/blob/master/tuya-window-shade/src/init.lua)
uses its `stepLevel` handler. [BILRESA community documentation](https://community.smartthings.com/t/edge-unlock-ikea-bilresa-scroll-wheel-and-dual-button/306761)
uses `knob.rotateAmount` as the step argument. SmartThings has not documented
the complete native picker eligibility rules here: capability, device
category, profile, app version, platform version and other conditions may
matter. These profiles retain their existing Switch or SmartPlug categories;
changing categories could affect existing behavior and does not guarantee
eligibility. Native picker inclusion and execution have **not** been verified
on hardware.

## Package and install

Install and authenticate the [SmartThings CLI](https://github.com/SmartThingsCommunity/smartthings-cli),
with a compatible hub and an owned driver channel. From the repository root:

```sh
smartthings edge:drivers:package GE-Jasco/ge-zwave-switch --install
```

Select the channel and hub when prompted, or specify `--channel CHANNEL_ID
--hub HUB_ID`. This packages/uploads and installs the driver on the hub; it
does not automatically replace the driver of an existing device. See
[driver channels](https://developer.smartthings.com/docs/devices/hub-connected/driver-channels/).

For one existing dimmer, find its ID using `smartthings devices`, then use
`smartthings edge:drivers:switch DEVICE_ID` and select the installed driver.
Alternatively, in the device's SmartThings app menu use **Driver > Select
different driver**, if offered. The original fingerprints are retained.
Switching a compatible Edge driver normally preserves the paired device without
exclusion; availability and profile migration depend on SmartThings. Record
settings first and confirm the new driver and capability afterwards. If the
driver is not offered, check the installed channel, hub, and fingerprint;
do not exclude the device merely to test this patch.

## Verification

The isolated Lua test uses mocked SmartThings APIs and does not package or
exercise a hub:

```sh
lua GE-Jasco/tests/test_ge_relative_level.lua
```

The following require a SmartThings account, hub, BILRESA and compatible
physical dimmer; none were exercised as part of this patch:

1. Package/install and switch one dimmer as above. Inspect
   `smartthings devices DEVICE_ID -j` and confirm `main` exposes
   `statelessSwitchLevelStep` version 1. Confirm normal on/off and absolute
   level still work, including configured ramp, LED, associations and scene
   and paddle automations for the model.
2. With the light at 40%, run
   `smartthings devices:commands DEVICE_ID 'statelessSwitchLevelStep:stepLevel(10)'`.
   Check the physical light and reported level approach 50%; try -20, the
   limits, and positive and negative steps while off. Allow for the configured
   ramp and delayed report. Check minimum/maximum preferences where available.
3. In BILRESA, open **Control devices by rotating** for the intended group.
   Check whether the dimmer is listed, select it if available, then verify
   clockwise brightens and counterclockwise dims. Test several rapid rotations,
   both directions, the endpoints and a paddle action during/after a rotation.
   Compare the physical light with the app after the ramp and report delay.
4. If the picker excludes it, remove any native mapping before testing the
   fallback below to avoid applying steps twice.

## Rules API fallback

For the relevant BILRESA component (often `main`, `group2` or `group3`; inspect
the device), create a rule like the following after replacing both IDs and the
component in both operands. Save it as a local JSON file and run
`smartthings rules:create --location LOCATION_ID --input rule.json`.
Inspect the created rule and verify operation and locality in your environment.
Rules can run locally when supported by the hub and all involved features, but
local execution and latency are not guaranteed. This example is based on the
[community's BILRESA rule](https://community.smartthings.com/t/edge-unlock-ikea-bilresa-scroll-wheel-and-dual-button/306761);
it has not been tested with this driver.

```json
{
  "name": "BILRESA relative dimmer",
  "actions": [{
    "if": {
      "greaterThanOrEquals": {
        "left": {"device": {
          "devices": ["BILRESA_ID"], "component": "main",
          "capability": "knob", "attribute": "rotateAmount", "trigger": "Always"
        }},
        "right": {"integer": -100},
        "changesOnly": false
      },
      "then": [{
        "command": {
          "devices": ["DIMMER_ID"],
          "commands": [{
            "component": "main", "capability": "statelessSwitchLevelStep",
            "command": "stepLevel",
            "arguments": [{"device": {
              "devices": ["BILRESA_ID"], "component": "main",
              "capability": "knob", "attribute": "rotateAmount"
            }}]
          }]
        }
      }]
    }
  }]
}
```

Test repeated identical rotations as well as both signs: a `changes`
condition can [drop repeated identical values](https://community.smartthings.com/t/rules-api-changes-condition-does-not-trigger-for-same-value-when-state-change-true/307852).
If repeats are still dropped or the rule cannot run locally, this is a
SmartThings rule/platform limitation, not evidence that the native picker works.
