# ViLocal Home Assistant App

## Introduction

ViLocal brings Viessmann ViCare thermostats and climate sensors into Home Assistant through MQTT **without requiring any cloud connectivity or Viessmann API subscriptions**.

It works by passively sniffing ZigBee communication between your ViCare devices and coordinator / Vitoconnect, capturing encrypted traffic and publishing device attributes to your local MQTT broker. With optional thermostat control, you can change radiator setpoints and floor heating output from Home Assistant.

### Key Features

✅ **Completely Local** - No internet or cloud connectivity required<br>
✅ **Non-Intrusive** - Passive sniffing doesn't interfere with your ViCare network<br>
✅ **Control Optional** - Thermostat control can be enabled optionally<br>
✅ **Zero Startup Cost** - Works with affordable ZigBee sniffing hardware<br>
✅ **MQTT Discovery** - Automatic Home Assistant entity creation<br>
✅ **Configurable** - Simple UI for MQTT settings and device configuration<br>
✅ **Privacy-First** - All data stays on your local network<br>

### Supported ViCare Devices

- **Viessmann ViCare Thermostat Radiator Valves (TRVs)**
- **Viessmann ViCare Floor Thermostats** with up to six zones each
- **Viessmann ViCare Climate Sensors** (temperature/humidity)

**Important:**

By default ViLocal monitors your devices through passive sniffing. Changing radiator thermostat setpoints or floor heating output requires optional control and a paired EmberZNet adapter. See [Thermostat Control](#d-thermostat-control-optional).

## Quick Start

1. **Install sniffing hardware** (e.g. SMLIGHT SLZB-06M or Ubisys Wireshark stick, see [tested devices](https://github.com/kristian/zbtk/blob/main/docs/tested-capture-devices.md))
2. **Find your ZigBee network key** (see [ViLocal set-up docs.](https://github.com/kristian/ViLocal#set-up--installation))
3. **Install this app** from Home Assistant app menu
4. **Configure MQTT** and enter your network key
5. **Add thermostats/climate sensors**
6. **View devices** in Home Assistant

## Installation

### Requirements

- Home Assistant (OS, Container, or Supervised)
- MQTT broker (best use Mosquitto app)
- ZigBee sniffing hardware
- ZigBee network key (see [section 1. and 2. of ViLocal's instructions](https://github.com/kristian/ViLocal#set-up--installation))

### Add the Repository

[![Add ViLocal Home Assistant App Repository to your Home Assistant](https://my.home-assistant.io/badges/supervisor_add_addon_repository.svg)](https://my.home-assistant.io/redirect/supervisor_add_addon_repository/?repository_url=https%3A%2F%2Fgithub.com%2Fkristian%2FViLocal-ha_app)

Alternatively in Home Assistant:

1. Go to **Settings → Apps → Install app**
2. Click the three-dot menu → **Repositories**
3. Add: `https://github.com/kristian/ViLocal-ha_app`
4. Search for "ViLocal" and install the app

### Configure the App via the UI

1. Open Settings -> App -> ViLocal.
2. Open Configuration.
3. Fill in each section below.
4. Save.
5. Start from the Info tab.

#### A. Core Connection Settings

Network key:

- Enter your 32-character ZigBee transport / network key (hex, no spaces)

Data source mode:

- `embersniff` uses ember-sniff, best for network sniffers that expose serial/TCP streams
- `tcpdump`: best when sniffing from a local interface
- `whsniff`: direct channel-based sniffer output

If you choose `embersniff`:

- Set Interface / Path (example: `tcp://10.0.50.16:6638` or `/dev/ttyUSB0`)
- Set ZigBee channel (11-26)

If you choose `tcpdump`:

- Set Interface / Path to local interface name (example: `enx001fee00295e`)

If you choose `whsniff`:

- Set ZigBee channel (11-26)

Optional for any source in the advanced settings:

- Set Additional Capture CLI Arguments to append raw flags for the selected tool
- Example `tcpdump` args: `-n -vvv -s 0`
- Example `ember-sniff` args: `-v -P 10 -gg`

MQTT broker settings:

- Broker URL (example: mqtt://192.168.1.10:1883)
- Username/password if required
- Topic and discovery prefix can usually stay at their defaults. If you set a custom Discovery Prefix, use the same prefix in Home Assistant's MQTT integration.

#### B. Device List Settings (Optional, Recommended)

You can enable **Publish Unknown Devices** in Advanced Settings to discover radiator thermostats, floor thermostat zones and climate sensors automatically. Add them in the app configuration to give them friendly names in Home Assistant. A floor thermostat can show up as a radiator thermostat until one of its zones reports. ViLocal then replaces it with the floor thermostat and its zones.

For each device, enter the following.

- Serial number as found in your ViCare app or the printed label on the device
- Friendly name (e.g. "Living Room Thermostat")
- Optional Entity ID override (slug only, without domain). If left empty, it is generated from Name using Home Assistant-like slug rules (lowercase, spaces/camel-case converted to `_`, diacritics normalized, e.g. `Gäste WC` -> `gaste_wc`).
- Suggested area (optional)
- For radiator thermostats and floor thermostat zones, you can link a climate sensor by serial number to show its temperature and humidity readings.

Under **Floor Thermostat Zones**, add one entry for each zone you want to see in Home Assistant. Enter the floor thermostat's eight-byte serial number and the zone number (1–6). Zones on the same thermostat share its serial number. Give each zone a distinct name or Entity ID. ViLocal adds the floor thermostat automatically and shows its **Supply Temperature**.

The ViCare app shows a zone's ID as the thermostat's serial number followed by the zone number. For example, `AB-CD-EF-12-34-56-78-91-05` is zone 5 of the floor thermostat `AB-CD-EF-12-34-56-78-91`.

#### C. Advanced Settings (Optional)

Most users can keep defaults.

Only change advanced options when you have a clear reason:

- Language applies only to default device and entity names. Choose `en` for English (default) or `de` for German. ViLocal uses your configured names and suggested areas as entered. This setting will be removed when ViLocal can use the Home Assistant instance language automatically.
- Log level: more detail only when troubleshooting
- Buffer format: keep default unless integration requires another format
- Publish unknown devices: enable if you want data from unlisted devices
- Unwrap layers: packet parsing tuning for special setups
- Additional Control CLI Arguments passes flags such as `--log-level info` to ember-router. Dedicated adapters reconnect automatically with `-gg` by default. In shared router mode, the router waits five seconds after reconnecting for each request. Use `--settle-delay` to change the delay in milliseconds.

#### D. Thermostat Control (Optional)

Control lets you change a radiator thermostat's heating setpoint or a floor thermostat zone's requested output level from Home Assistant. The adapter used for control must have EmberZNet coordinator (NCP) firmware and be paired to your ViCare network as a repeater.

**Pair the adapter once**

If you paired the adapter to find your network key, you can reuse that pairing. Otherwise, stop other processes using the adapter and pair it from a machine that can reach it, with Node.js, Ember Router 2.8.1 or later, and ZBTK installed. For Active Sniffing, pair with `-m UBISYS_TECHNOLOGIES_GMBH` as shown in the guide. If you already use Active Sniffing and need to re-pair, restore the saved tokens using the steps below first. [ViLocal pairing instructions](https://github.com/kristian/ViLocal/blob/v3.9.1/README.md#recommended-pair-your-adapter-as-a-router)

In Ember Router control modes, the app passes `--answer-coordinator-requests` and defaults the manufacturer code to `UBISYS_TECHNOLOGIES_GMBH`. If your adapter was paired with a different manufacturer code, set it with `-m` in **Additional Control CLI Arguments**.

Turn on **Enable Control** under **Thermostat Control** and choose a setup.

- **Active Sniffing** is the preferred single-adapter mode. Select `embersniff` and the paired adapter under Capture Settings. Turn on **Active Sniffing** and leave **Dedicated Control Interface / Path** empty. The adapter sends commands and answers Vitoconnect's checks while capture continues.
- **Shared router** also uses one paired adapter with `embersniff`. Leave **Active Sniffing** off and **Dedicated Control Interface / Path** empty. Capture briefly pauses for each command. ViCare may show the repeater as timed out between commands.
- **Dedicated router** sends commands through a second adapter while capture continues. Leave **Active Sniffing** off and enter the paired adapter's path under **Dedicated Control Interface / Path** (e.g. `tcp://192.168.1.43:6638`). Capture can use any source.

**Using Active Sniffing**

On the first start, ViLocal backs up the paired capture adapter's tokens and keeps them up to date across app restarts. The app stores the token file, which includes the network key, in its private data under `/data/active-sniffing`. Allow time for ViLocal to see traffic from your devices before sending commands. The thermostat or its nearby router must be in direct radio range of the capture adapter. ViLocal reads values back after a write is delivered so Home Assistant can show the value the device is using. Active Sniffing is experimental. [Tested adapters](https://github.com/kristian/ViLocal/blob/v3.9.0/README.md#tested-devices)

> [!IMPORTANT]
> **Before running `ember-router` yourself on this adapter, follow the restore steps below and then stop ViLocal.** During Active Sniffing, ViLocal updates the send counters in the saved token file. Starting the router before restoring those tokens can make ViCare reject its messages because the adapter still holds older counters.

To switch back to Ember Router, turn off **Active Sniffing**, keep **Enable Control** on, and restart ViLocal with the original capture adapter reachable at its saved address. The app restores the saved tokens to that adapter. Complete this step before replacing the adapter, changing its address, or re-pairing. Turning off **Enable Control** keeps the saved tokens for later.

In shared router mode, Home Assistant shows a requested radiator setpoint right away because capture may miss the thermostat's report while paused. A later captured report can update the display.

With **Enable Control** on, use a Home Assistant automation to turn a radiator's **External Window Open** switch on and off when a window contact sensor changes state. Once ViLocal has seen traffic from the thermostat, it reads the switch state once, so the switch is correct after a restart. The **Window Open** sensor shows the state reported by the thermostat. [Example automation](https://github.com/kristian/ViLocal/blob/v3.10.1/README.md#external-window-open)

Each floor thermostat zone shows its **Requested Output Level** and whether its output is active. Turn on **Enable Control** to request a level from 0 to 100%. In shared router mode, the active state may take until the floor thermostat's next report to update. Vitoconnect can replace the requested level, and ViCare still manages temperature targets and schedules. [ViLocal floor heating documentation](https://github.com/kristian/ViLocal/blob/v3.10.1/README.md#floor-heating)

If you have several radiator thermostats in one room, the room thermostat blueprint lets Home Assistant show and control them together. It requires Home Assistant 2026.10 or later. [Blueprint setup](https://github.com/kristian/ViLocal/blob/v3.8.0/README.md#thermostat-groups-in-home-assistant)

#### E. Read and Write ZigBee Attributes from Home Assistant

MQTT attribute reads and writes require shared or dedicated Ember Router control. Connect the Home Assistant MQTT integration to the same broker as ViLocal. Use **Developer Tools → Actions → MQTT: Publish** to send a request manually, or add an `mqtt.publish` action to an automation or script. ViLocal needs to have observed traffic from the target device to know its current ZigBee network address.

Use a topic in the form `<mqtt.topic>/<device-id>/<cluster>/<attribute>/<read or write>`. Use your device's hyphen-separated EUI or the floor zone ID described below. Replace `ViLocal` in the examples with your configured MQTT topic. Always leave **Retain** off for requests.

For example, this automation action reads the local temperature attribute.

```yaml
- action: mqtt.publish
  data:
    topic: "ViLocal/28-DB-A7-FF-FE-23-C0-0E/0x0201/0x0000/read"
    payload: ""
    retain: false
```

This action writes a heating setpoint of 22 °C. Send a JSON payload in the attribute's ZigBee units. If ViLocal cannot infer the data type, use a JSON object such as `{"type":"0x29","value":2200}`, where `0x29` is a signed 16-bit integer.

```yaml
- action: mqtt.publish
  data:
    topic: "ViLocal/28-DB-A7-FF-FE-23-C0-0E/0x0201/0x0012/write"
    payload: "2200"
    retain: false
```

ViLocal publishes successful reads and acknowledged write values to the attribute's MQTT state topic, `<mqtt.topic>/<device-id>/<cluster>/<attribute>`. Use an MQTT trigger on that topic if an automation needs to react to updates. For manufacturer-specific attributes, include the manufacturer code in the request payload. Details can be found in [ViLocal's MQTT attribute command documentation](https://github.com/kristian/ViLocal/blob/v3.10.1/README.md#read-and-write-zigbee-attributes-over-mqtt).

For floor thermostat zones, use the zone ID from the ViCare app: the floor thermostat's EUI followed by the two-digit zone number, for example `AB-CD-EF-12-34-56-78-91-05` for zone 5. Again refer to the [ViLocal floor heating MQTT topics](https://github.com/kristian/ViLocal/blob/v3.10.1/README.md#floor-heating-mqtt-topics) for more details.

## Device Diagnostics

**Firmware Version** shows the software build reported by a device. Radiator thermostats also show the following diagnostics.

- **Valve Position** shows the estimated valve opening.
- **Target Valve Position** shows the opening the thermostat is aiming for.
- **Lifetime Motor Steps** shows the thermostat's lifetime motor movement counter.
- **Identification Mode** briefly turns on when you tap the thermostat's connection button.
- **Installation Mode** shows when the thermostat is ready to install.
- **Child Lock** shows the thermostat's lock state. With **Enable Control** on, you can also change it.

You can enable **Firmware Version**, **Target Valve Position**, **Lifetime Motor Steps**, **Identification Mode**, **Installation Mode**, and **Child Lock** in Home Assistant. These entities are disabled by default when first discovered.

ViLocal learns the valve's range during everyday heating and ViCare calibration sweeps. It adjusts the range as it sees new positions and reuses the previous range if calibration is inconclusive. ViLocal saves the range through the MQTT broker so it can restore it after a restart. Home Assistant shows **Unavailable** while ViLocal learns the range, while the thermostat calibrates, or when ViLocal is offline. See the [ViLocal valve position documentation](https://github.com/kristian/ViLocal/blob/v3.7.3/README.md#thermostat-valve-positions) for more details.

## FAQ

**Q: Does this work without the internet?**<br>
A: Yes! Everything is 100% local. No cloud connectivity required.

**Q: Is this invasive to my ViCare network?**<br>
A: ViLocal listens passively by default. Enable Control allows the app to send thermostat commands to your ViCare network.

**Q: Can I control my thermostats?**<br>
A: Yes, optionally. Enable and set up thermostat control, see [Thermostat Control](#d-thermostat-control-optional).

**Q: Why do my thermostat valves show as unavailable?**<br>
A: Valve position is shown as **Unavailable** while ViLocal is learning the valve's range, during thermostat calibration, or when ViLocal is offline. You can try moving the valve manually to help ViLocal learn its range. See the [ViLocal valve position documentation](https://github.com/kristian/ViLocal/blob/v3.7.3/README.md#thermostat-valve-positions) for more details.

**Q: What hardware do I need?**<br>
A: A ZigBee capture adapter, such as the SMLIGHT SLZB-06M, Ubisys Wireshark stick, or Home Assistant Connect ZBT-1 (SkyConnect). [Tested adapters for capture and control](https://github.com/kristian/ViLocal/blob/v3.9.0/README.md#tested-devices)

**Q: How do I get the network key?**<br>
A: See [ViLocal's network key setup instructions](https://github.com/kristian/ViLocal#2-find-the-channel-and-network-key-of-your-vicare-network).

## Other Documentation

- **[ViLocal Project](https://github.com/kristian/ViLocal)** - Main project repository
- **[ZigBee Toolkit](https://github.com/kristian/zbtk)** - Underlying toolkit for parsing ZigBee traffic
