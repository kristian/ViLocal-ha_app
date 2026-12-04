#!/command/with-contenv bashio
# shellcheck shell=bash
set -e

# Get configuration
NETWORK_KEY=$(bashio::config 'network_key')
MQTT_URL=$(bashio::config 'mqtt.url')
MQTT_USERNAME=$(bashio::config 'mqtt.username')
MQTT_PASSWORD=$(bashio::config 'mqtt.password')
MQTT_TOPIC=$(bashio::config 'mqtt.topic')
MQTT_DISCOVERY_PREFIX=$(bashio::config 'mqtt.device_discovery_prefix' homeassistant)
CAPTURE_SOURCE=$(bashio::config 'capture.source')
CAPTURE_INTERFACE=$(bashio::config 'capture.interface')
CAPTURE_CHANNEL=$(bashio::config 'capture.channel')
ADD_CLI_ARGS=$(bashio::config 'advanced.add_cli_args')
LOG_LEVEL=$(bashio::config 'advanced.log_level')
BUFFER_FORMAT=$(bashio::config 'advanced.buffer_format')
PUBLISH_UNKNOWN=$(bashio::config 'advanced.publish_unknown_devices')
FILTER_PAN_ID=$(bashio::config 'advanced.filter_pan_id')
RETAIN_STATE=$(bashio::config 'advanced.retain_state')
UNWRAP_LAYERS=$(jq -c '.advanced.unwrap_layers // []' '/data/options.json')
CONTROL_ENABLED=$(bashio::config 'control.enabled')
ACTIVE_SNIFFING=$(bashio::config 'control.active_sniffing' false)
CONTROL_INTERFACE=$(bashio::config 'control.dedicated_interface')
CONTROL_CLI_ARGS=$(bashio::config 'advanced.control_add_cli_args')
LANGUAGE=$(bashio::config 'advanced.language' en)

# Validate required configuration
if [ -z "$NETWORK_KEY" ]; then
    bashio::log.error "network_key is required!"
    exit 1
fi

# Prepare the control mode and launcher arguments.
TOKEN_STATE_DIR="/data/active-sniffing"
TOKEN_FILE="$TOKEN_STATE_DIR/router-tokens.nvm3"
CONTROL_MODE=""
CONTROL_PREFIX=()
OPTIMISTIC_CLIMATE_CONTROL=false
PASS_THROUGH_COMMANDS=false
PASS_THROUGH_FORMAT=json
ROUTER_REQUESTS=false

if [ "$CONTROL_ENABLED" = "true" ] && [ "$ACTIVE_SNIFFING" = "true" ]; then
    if [ "$CAPTURE_SOURCE" != "embersniff" ]; then
        bashio::log.error "Active Sniffing requires capture.source 'embersniff'!"
        exit 1
    fi
    if [ -n "$CONTROL_INTERFACE" ] && [ "$CONTROL_INTERFACE" != "null" ]; then
        bashio::log.error "Clear the Dedicated Control Interface to use Active Sniffing with the capture adapter."
        exit 1
    fi
    CONTROL_MODE="active"
    OPTIMISTIC_CLIMATE_CONTROL=true
    PASS_THROUGH_COMMANDS='"/tmp/vilocal-commands.pipe"'
    PASS_THROUGH_FORMAT="active-sniffing"
    bashio::log.info "Thermostat control enabled (mode: Active Sniffing)"
elif [ "$CONTROL_ENABLED" = "true" ]; then
    PASS_THROUGH_COMMANDS=true
    ROUTER_REQUESTS=true
    if [ -z "$CONTROL_INTERFACE" ] || [ "$CONTROL_INTERFACE" = "null" ]; then
        CONTROL_MODE="shared"
        if [ "$CAPTURE_SOURCE" != "embersniff" ]; then
            bashio::log.error "Shared control requires capture.source 'embersniff', or set control.dedicated_interface!"
            exit 1
        fi
        CONTROL_ADAPTER="$CAPTURE_INTERFACE"
        # Capture pauses during control commands, so show requested setpoints right away
        OPTIMISTIC_CLIMATE_CONTROL=true
        CONTROL_PREFIX=(--shared-adapter)
    else
        CONTROL_MODE="dedicated"
        CONTROL_ADAPTER="$CONTROL_INTERFACE"
    fi
    bashio::log.info "Thermostat control enabled (mode: $CONTROL_MODE, adapter: $CONTROL_ADAPTER)"
fi

if [[ "$CONTROL_MODE" == shared || "$CONTROL_MODE" == dedicated ]]; then
    CONTROL_EXTRA_ARGS=()
    if [ -n "$CONTROL_CLI_ARGS" ] && [ "$CONTROL_CLI_ARGS" != "null" ]; then
        # shellcheck disable=SC2206
        CONTROL_EXTRA_ARGS=($CONTROL_CLI_ARGS)
    fi

    MANUFACTURER_ARGS=(-m UBISYS_TECHNOLOGIES_GMBH)
    RECONNECT_ARGS=()
    if [ "$CONTROL_MODE" = "dedicated" ]; then
        RECONNECT_ARGS=(-gg)
    fi
    ROUTER_EXTRA_ARGS=()
    HAS_ROUTER_LOG_LEVEL=false
    ROUTER_VERBOSITY=0
    for arg in "${CONTROL_EXTRA_ARGS[@]}"; do
        case "$arg" in
            -m*|--manufacturer-code|--manufacturer-code=*) MANUFACTURER_ARGS=() ;;
            --log-level|--log-level=*) HAS_ROUTER_LOG_LEVEL=true ;;
            --verbose)
                ROUTER_VERBOSITY=$((ROUTER_VERBOSITY + 1))
                continue
                ;;
            --graceful)
                RECONNECT_ARGS=()
                [ "$CONTROL_MODE" != "shared" ] || continue
                ;;
        esac
        if [[ "$arg" =~ ^-[gv]+$ ]]; then
            # Ember Router 2.6.2 uses log levels in place of verbose flags.
            verbose_flags=${arg//[^v]/}
            ROUTER_VERBOSITY=$((ROUTER_VERBOSITY + ${#verbose_flags}))
            arg=${arg//v/}
            if [ "$arg" != "-" ]; then
                RECONNECT_ARGS=()
                # The shared socket uses a one-shot read without reconnect options.
                [ "$CONTROL_MODE" != "shared" ] || continue
            fi
            [ "$arg" != "-" ] || continue
        fi
        ROUTER_EXTRA_ARGS+=("$arg")
    done
    if ! "$HAS_ROUTER_LOG_LEVEL" && ((ROUTER_VERBOSITY > 0)); then
        if ((ROUTER_VERBOSITY > 1)); then
            ROUTER_EXTRA_ARGS+=(--log-level debug)
        else
            ROUTER_EXTRA_ARGS+=(--log-level info)
        fi
    fi
    CONTROL_PREFIX+=(
        --router ember-router -p "$CONTROL_ADAPTER" --answer-coordinator-requests
        "${MANUFACTURER_ARGS[@]}" "${RECONNECT_ARGS[@]}" "${ROUTER_EXTRA_ARGS[@]}" --
    )
fi

# Create config directory if it doesn't exist
mkdir -p /data

# Generate local_config.toml for ViLocal
bashio::log.info "Generating ViLocal configuration..."

VILOCAL_CONFIG_FILE="/app/local_config.toml"

cat > "$VILOCAL_CONFIG_FILE" <<EOF
# ViLocal configuration
# Generated by Home Assistant App

named_pipe = "/tmp/vilocal.pipe"
network_key = "$NETWORK_KEY"
log_level = "$LOG_LEVEL"
buffer_format = "$BUFFER_FORMAT"
unwrap_layers = $UNWRAP_LAYERS
publish_unknown_devices = $PUBLISH_UNKNOWN
retain_state = $RETAIN_STATE
optimistic_climate_control = $OPTIMISTIC_CLIMATE_CONTROL
pass_through_commands = $PASS_THROUGH_COMMANDS
pass_through_format = "$PASS_THROUGH_FORMAT"
ember_zcl_seq_file = "/data/.ember-router-seq"

[mqtt]
url = "$MQTT_URL"
username = "$MQTT_USERNAME"
password = "$MQTT_PASSWORD"
topic = "$MQTT_TOPIC"
device_discovery_prefix = "${MQTT_DISCOVERY_PREFIX:-homeassistant}"
router_requests = $ROUTER_REQUESTS

EOF

if [ "$CONTROL_MODE" = "active" ]; then
    printf '[active_sniffing]\ntoken_file = "%s"\n\n' "$TOKEN_FILE" >> "$VILOCAL_CONFIG_FILE"
fi

normalize_entity_id() {
    local value="$1"

    # Split camelCase/PascalCase boundaries before lowercasing.
    value=$(printf '%s' "$value" | sed -E 's/([[:lower:][:digit:]])([[:upper:]])/\1_\2/g')

    # Transliterate UTF-8 names to ASCII so IDs stay HA-friendly (e.g. Gäste -> Gaste).
    if command -v iconv >/dev/null 2>&1; then
        value=$(printf '%s' "$value" | iconv -f UTF-8 -t ASCII//TRANSLIT 2>/dev/null || printf '%s' "$value")
    fi

    value=$(printf '%s' "$value" \
        | tr '[:upper:]' '[:lower:]' \
        | sed -E 's/[^a-z0-9]+/_/g; s/^_+//; s/_+$//; s/_+/_/g')

    printf '%s' "$value"
}

# Add thermostats if configured
THERMOSTATS=$(bashio::config 'thermostats')
if [ -n "$THERMOSTATS" ] && [ "$THERMOSTATS" != "[]" ]; then
    bashio::log.info "Adding thermostats configuration..."
    echo "[thermostats]" >> "$VILOCAL_CONFIG_FILE"

    # Parse thermostats array
    THERMOSTAT_COUNT=$(jq '.thermostats | length' "/data/options.json")
    for ((i=0; i<THERMOSTAT_COUNT; i++)); do
        SERIAL=$(jq -r ".thermostats[$i].serial_no" "/data/options.json")
        NAME=$(jq -r ".thermostats[$i].name" "/data/options.json")
        ENTITY_ID=$(jq -r ".thermostats[$i].entity_id // empty" "/data/options.json")
        AREA=$(jq -r ".thermostats[$i].suggested_area // empty" "/data/options.json")
        CLIMATE_SENSOR=$(jq -r ".thermostats[$i].climate_sensor_serial_no // empty" "/data/options.json")

        if [ -z "$ENTITY_ID" ]; then
            ENTITY_ID=$(normalize_entity_id "$NAME")
        fi

        THERMOSTAT_ID="$ENTITY_ID"
        if [ -z "$THERMOSTAT_ID" ]; then
            THERMOSTAT_ID="thermostat_${i}"
        fi

        echo "" >> "$VILOCAL_CONFIG_FILE"
        echo "[thermostats.${THERMOSTAT_ID}]" >> "$VILOCAL_CONFIG_FILE"
        echo "serial_no = \"$SERIAL\"" >> "$VILOCAL_CONFIG_FILE"
        echo "name = \"$NAME\"" >> "$VILOCAL_CONFIG_FILE"

        if [ -n "$AREA" ]; then
            echo "suggested_area = \"$AREA\"" >> "$VILOCAL_CONFIG_FILE"
        fi

        if [ -n "$CLIMATE_SENSOR" ]; then
            echo "climate_sensor_serial_no = \"$CLIMATE_SENSOR\"" >> "$VILOCAL_CONFIG_FILE"
        fi
    done
fi

# Floor heating zones used to be floor_thermostats with the zone as Zigbee endpoint: move them to
# floor_heating_zones on the first start. options.json no longer has the old list, but the Supervisor
# still returns it with the stored options, until the configuration is saved. Zones entered anew win.
FLOOR_HEATING_ZONES=$(jq -c '.floor_heating_zones // []' '/data/options.json')
if STORED_OPTIONS=$(bashio::api.supervisor GET /addons/self/info false .options) &&
    jq -e 'has("floor_thermostats")' <<< "$STORED_OPTIONS" > /dev/null; then
    STORED_OPTIONS=$(jq -c 'if (.floor_heating_zones // []) == [] then .floor_heating_zones = [.floor_thermostats[]
        | .zone = .endpoint | del(.endpoint)] else . end | del(.floor_thermostats)' <<< "$STORED_OPTIONS")
    FLOOR_HEATING_ZONES=$(jq -c '.floor_heating_zones' <<< "$STORED_OPTIONS")
    if bashio::api.supervisor POST /addons/self/options "$(jq -c '{options: .}' <<< "$STORED_OPTIONS")" > /dev/null; then
        [ "$FLOOR_HEATING_ZONES" = "[]" ] || bashio::log.info "Moved the floor thermostats to the floor thermostat zones."
    else
        bashio::log.warning "Could not save the floor thermostat zones. Check them in the configuration."
    fi
fi

# Add the configured floor heating zones.
FLOOR_HEATING_ZONES=$(jq -c '.[]' <<< "$FLOOR_HEATING_ZONES")
if [ -n "$FLOOR_HEATING_ZONES" ]; then
    bashio::log.info "Adding floor thermostat zones configuration..."
    zone_index=0
    while IFS= read -r floor_heating_zone; do
        ENTITY_ID=$(jq -r '.entity_id // empty' <<< "$floor_heating_zone")
        if [ -z "$ENTITY_ID" ]; then
            NAME=$(jq -r '.name' <<< "$floor_heating_zone")
            ENTITY_ID=$(normalize_entity_id "$NAME")
        fi

        jq -r --arg id "${ENTITY_ID:-floor_heating_zone_${zone_index}}" '
            "",
            "[floor_heating_valves.\($id | tojson)]",
            "serial_no = \(.serial_no | tojson)",
            "endpoint = \(.zone)",
            "name = \(.name | tojson)",
            (.suggested_area | select(. != null and . != "") | "suggested_area = \(tojson)"),
            (.climate_sensor_serial_no | select(. != null and . != "") | "climate_sensor_serial_no = \(tojson)")
        ' <<< "$floor_heating_zone" >> "$VILOCAL_CONFIG_FILE"
        zone_index=$((zone_index + 1))
    done <<< "$FLOOR_HEATING_ZONES"
fi

# Add climate sensors if configured
CLIMATE_SENSORS=$(bashio::config 'climate_sensors')
if [ -n "$CLIMATE_SENSORS" ] && [ "$CLIMATE_SENSORS" != "[]" ]; then
    bashio::log.info "Adding climate sensors configuration..."
    echo "" >> "$VILOCAL_CONFIG_FILE"
    echo "[climate_sensors]" >> "$VILOCAL_CONFIG_FILE"

    # Parse climate_sensors array
    SENSOR_COUNT=$(jq '.climate_sensors | length' "/data/options.json")
    for ((i=0; i<SENSOR_COUNT; i++)); do
        SERIAL=$(jq -r ".climate_sensors[$i].serial_no" "/data/options.json")
        NAME=$(jq -r ".climate_sensors[$i].name" "/data/options.json")
        ENTITY_ID=$(jq -r ".climate_sensors[$i].entity_id // empty" "/data/options.json")
        AREA=$(jq -r ".climate_sensors[$i].suggested_area // empty" "/data/options.json")

        if [ -z "$ENTITY_ID" ]; then
            ENTITY_ID=$(normalize_entity_id "$NAME")
        fi

        SENSOR_ID="$ENTITY_ID"
        if [ -z "$SENSOR_ID" ]; then
            SENSOR_ID="sensor_${i}"
        fi

        echo "" >> "$VILOCAL_CONFIG_FILE"
        echo "[climate_sensors.${SENSOR_ID}]" >> "$VILOCAL_CONFIG_FILE"
        echo "serial_no = \"$SERIAL\"" >> "$VILOCAL_CONFIG_FILE"
        echo "name = \"$NAME\"" >> "$VILOCAL_CONFIG_FILE"

        if [ -n "$AREA" ]; then
            echo "suggested_area = \"$AREA\"" >> "$VILOCAL_CONFIG_FILE"
        fi
    done
fi

bashio::log.info "Configuration generated at $VILOCAL_CONFIG_FILE"

# Dump the configuration file for debugging (hiding secrets)
bashio::log.info "Dumping configuration file:"
sed -E \
    -e 's/(network_key[[:space:]]*=[[:space:]]*").*(")/\1****\2/' \
    -e 's/(password[[:space:]]*=[[:space:]]*").*(")/\1****\2/' \
    "$VILOCAL_CONFIG_FILE" | while read -r line; do
    bashio::log.info "$line"
done

# Set ZBTK environment variables
if [ -n "$FILTER_PAN_ID" ] && [ "$FILTER_PAN_ID" != "null" ]; then
    export ZBTK_PARSE_FILTER_DST_PAN="$FILTER_PAN_ID"
    bashio::log.info "PAN ID $FILTER_PAN_ID filter set"
else
    bashio::log.info "No PAN ID filter set"
fi

# Start ViLocal with configured capture backend
bashio::log.info "Starting ViLocal with capture source: $CAPTURE_SOURCE"

cd /app

CAPTURE_EXTRA_ARGS=()
if [ -n "$ADD_CLI_ARGS" ] && [ "$ADD_CLI_ARGS" != "null" ]; then
    # Split extra flags by whitespace to allow optional passthrough CLI args.
    # shellcheck disable=SC2206
    CAPTURE_EXTRA_ARGS=($ADD_CLI_ARGS)
fi

log_effective_command() {
    local rendered
    printf -v rendered '%q ' "$@"
    bashio::log.info "Effective command: ${rendered% }"
}

if [ "$CAPTURE_SOURCE" = "embersniff" ]; then
    if [ -z "$CAPTURE_INTERFACE" ]; then
        bashio::log.error "capture.interface is required when using ember-sniff!"
        exit 1
    fi

    if [ -z "$CAPTURE_CHANNEL" ]; then
        bashio::log.error "capture.channel is required when using ember-sniff!"
        exit 1
    fi

    bashio::log.info "Using ember-sniff capture interface/path: $CAPTURE_INTERFACE on channel: $CAPTURE_CHANNEL"
    CAPTURE_ARGS=(ember-sniff -p "$CAPTURE_INTERFACE" -c "$CAPTURE_CHANNEL")

elif [ "$CAPTURE_SOURCE" = "tcpdump" ]; then
    # Use tcpdump capture (requires interface to be set)
    if [ -z "$CAPTURE_INTERFACE" ]; then
        bashio::log.error "capture.interface is required when using tcpdump!"
        exit 1
    fi

    bashio::log.info "Using tcpdump on interface: $CAPTURE_INTERFACE"
    CAPTURE_ARGS=(tcpdump -i "$CAPTURE_INTERFACE" -U -w -)
elif [ "$CAPTURE_SOURCE" = "whsniff" ]; then
    if [ -z "$CAPTURE_CHANNEL" ]; then
        bashio::log.error "capture.channel is required when using whsniff!"
        exit 1
    fi

    bashio::log.info "Using whsniff on channel: $CAPTURE_CHANNEL"
    CAPTURE_ARGS=(whsniff -c "$CAPTURE_CHANNEL")
else
    bashio::log.error "Unknown capture source: $CAPTURE_SOURCE"
    exit 1
fi

capture_connection() {
    local adapter="$CAPTURE_INTERFACE"
    local arg value
    local serial_args=()
    while (($#)); do
        arg=$1
        shift
        # Peel off short switches so bundled options such as -rp/dev/ttyUSB0
        # resolve to the same adapter and serial settings as ember-sniff.
        case "$arg" in
            -[grsv]?*)
                set -- "-${arg:2}" "$@"
                arg=${arg:0:2}
                ;;
        esac
        case "$arg" in
            -p|--path|-b|--baud-rate|-c|--channel|-P|--radio-power)
                (($#)) || return 1
                value=$1
                shift
                case "$arg" in
                    -p|--path) adapter=$value ;;
                    -b|--baud-rate) serial_args+=("$arg" "$value") ;;
                esac
                ;;
            --path=*) adapter=${arg#*=} ;;
            -p?*) adapter=${arg#-p} ;;
            -b?*|--baud-rate=*|-r|--rtscts) serial_args+=("$arg") ;;
            -o*|--out|--out=*|--)
                bashio::log.error "Active Sniffing requires ember-sniff to stream its capture to ViLocal." >&2
                return 1
                ;;
        esac
    done
    [ -n "$adapter" ] && [ "$adapter" != "null" ] || return 1
    jq -cn --arg adapter "$adapter" --args '{adapter: $adapter, serial_args: $ARGS.positional}' -- "${serial_args[@]}"
}

backup_active_tokens() (
    umask 077
    staged=$(mktemp -d /data/.active-sniffing.XXXXXX)
    trap 'rm -rf -- "$staged"' EXIT
    printf '%s\n' "$1" > "$staged/connection.json"
    shift

    bashio::log.info "Backing up the paired capture adapter for Active Sniffing..."
    if ! ember-router tokens "$@" -o "$staged/router-tokens.nvm3" ||
        ! validate_token_backup "$staged/router-tokens.nvm3"; then
        bashio::log.error "Token backup failed. Check that the capture adapter is paired as a ViCare repeater and available."
        exit 1
    fi
    # Publish the connection and token file together after a successful backup.
    mv -T -- "$staged" "$TOKEN_STATE_DIR"
)

validate_token_backup() {
    # Check that ViLocal can load the staged backup before recording the handover.
    node --require ./.pnp.cjs --loader ./.pnp.loader.mjs --disable-warning=ExperimentalWarning \
        --input-type=module - "$1" <<'NODE'
import { readFile } from 'node:fs/promises';
import { parse } from 'smol-toml';
import { createActiveSniffer } from './active-sniffing.js';

const { network_key } = parse(await readFile('./local_config.toml', 'utf8'));
await createActiveSniffer({ tokenFile: process.argv[2], networkKey: network_key, transmit: () => {} });
NODE
}

restore_active_tokens() (
    retired=$(mktemp -d /data/.active-sniffing-restored.XXXXXX)
    trap 'rm -rf -- "$retired"' EXIT
    bashio::log.info "Restoring the Active Sniffing tokens to the original capture adapter..."
    if ! ember-router tokens "$@" --restore "$TOKEN_FILE"; then
        bashio::log.error "Token restore failed. The saved tokens are available for retry. Check the original capture adapter connection."
        exit 1
    fi
    # Clear the active state atomically before handing the adapter back to the router.
    mv -T -- "$TOKEN_STATE_DIR" "$retired"
)

handover_tokens() {
    local saved_connection="" saved_adapter="" current_connection current_adapter
    local serial_args=()

    if [ -e "$TOKEN_STATE_DIR" ] || [ -L "$TOKEN_STATE_DIR" ]; then
        if [ ! -s "$TOKEN_FILE" ] || ! saved_connection=$(jq -ce '
            select((.adapter | type == "string" and length > 0) and
                   (.serial_args | type == "array" and all(.[]; type == "string")))
        ' "$TOKEN_STATE_DIR/connection.json"); then
            bashio::log.error "The saved Active Sniffing handover is incomplete. Check the token and connection files in $TOKEN_STATE_DIR."
            return 1
        fi
        saved_adapter=$(jq -r '.adapter' <<< "$saved_connection")
    fi

    if [ "$CONTROL_MODE" = "active" ]; then
        if ! current_connection=$(capture_connection "${CAPTURE_EXTRA_ARGS[@]}"); then
            bashio::log.error "Active Sniffing requires a valid capture adapter connection."
            return 1
        fi
        current_adapter=$(jq -r '.adapter' <<< "$current_connection")
        if [ -n "$saved_connection" ]; then
            if [ "$current_adapter" != "$saved_adapter" ]; then
                bashio::log.error "The saved tokens belong to the capture adapter at $saved_adapter. Return it to router mode before selecting another Active Sniffing adapter."
                return 1
            fi
            bashio::log.info "Using saved Active Sniffing tokens."
        else
            mapfile -d '' -t serial_args < <(jq -jr '.serial_args[] | ., "\u0000"' <<< "$current_connection")
            backup_active_tokens "$current_connection" -p "$current_adapter" "${serial_args[@]}"
        fi
    elif [ -n "$saved_connection" ]; then
        mapfile -d '' -t serial_args < <(jq -jr '.serial_args[] | ., "\u0000"' <<< "$saved_connection")
        restore_active_tokens -p "$saved_adapter" "${serial_args[@]}"
    fi
}

if [ -n "$CONTROL_MODE" ]; then
    handover_tokens
fi

START_COMMAND=(/app/start.sh "${CONTROL_PREFIX[@]}" "${CAPTURE_ARGS[@]}" "${CAPTURE_EXTRA_ARGS[@]}")
log_effective_command "${START_COMMAND[@]}"

export LANGUAGE="$LANGUAGE"
exec "${START_COMMAND[@]}" 2>&1
