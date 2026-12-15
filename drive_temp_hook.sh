#!/bin/bash
# Sets the FanHub fan PWM from the hottest drive temperature.
# Temperatures come from the 'drivetemp' kernel module (SATA drives only).

FANHUB="http://fanhub.local"                 # or the ESP32's reserved IP
AUTH_FILE="$(dirname "$0")/.fanhub_curl"     # curl config with credentials (chmod 600)
# Drives to monitor, space-separated. Empty = all SATA drives.
# /dev/disk/by-id/... paths are recommended, since /dev/sdX names can change between boots.
DRIVES=""
INTERVAL=10                                  # seconds between updates
MIN_T=35; MAX_T=47                           # linear ramp between these temps (°C)
MIN_PWM=32; MAX_PWM=255

# Only one copy runs at a time
exec 9>/run/drive_temp_hook.lock
flock -n 9 || exit 0

while true; do
  # Resolve selected drives to kernel names (e.g. sda), re-checked each loop in case they change
  selected=" "
  for d in $DRIVES; do
    r=$(readlink -f "$d") && selected+="${r##*/} "
  done

  hottest=-1
  for h in /sys/class/hwmon/hwmon*; do
    [ "$(< "$h/name")" = drivetemp ] || continue
    if [ -n "$DRIVES" ]; then
      for b in "$h"/device/block/*; do dev=${b##*/}; done
      [[ "$selected" == *" $dev "* ]] || continue
    fi
    t=$(< "$h/temp1_input") 2>/dev/null || continue
    t=$(( t / 1000 ))
    (( t > hottest )) && hottest=$t
  done
  #echo "Hottest: $hottest"

  if   (( hottest < 0 ));      then pwm=$MAX_PWM   # no temps readable: fail safe
  elif (( hottest >= MAX_T )); then pwm=$MAX_PWM
  elif (( hottest <= MIN_T )); then pwm=$MIN_PWM
  else pwm=$(( MIN_PWM + (hottest - MIN_T) * (MAX_PWM - MIN_PWM) / (MAX_T - MIN_T) ))
  fi
  #echo "PWM: $pwm"

  curl -s -o /dev/null --max-time 5 -K "$AUTH_FILE" \
    "${FANHUB}/actors/add?actorName=FanControl&actionID=1&payload=${pwm}"
  sleep "$INTERVAL"
done
