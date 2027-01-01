# SPDX-License-Identifier: MIT
# Invoked after ModemManager and 81voltd. A locked SIM will be retried by systemd.
set -euo pipefail

field() {
  awk -F ' *: *' -v key="$1" '$1 == key { print $2; exit }'
}

modem=$(mmcli -m any -K)
while [ "$(field modem.generic.state-failed-reason <<< "$modem")" = sim-missing ]; do
  echo "Waiting for SIM insertion"
  sleep 30
  modem=$(mmcli -m any -K)
done
state=$(field modem.generic.state <<< "$modem")
if [ "$state" != registered ] && [ "$state" != connected ]; then
  echo "Waiting for modem registration (state: $state)"
  exit 1
fi
sim=$(field modem.generic.sim <<< "$modem")
sim_info=$(mmcli -i "$sim" -K)
if [ "$(field sim.properties.operator-code <<< "$sim_info")" != "$operator" ]; then
  echo "SIM operator does not match the configured VoLTE profile"
  exit 0
fi

calls=$(mmcli -m any --voice-list-calls)
if grep -E 'Call/[0-9]+' <<< "$calls" | grep -vq '(terminated)'; then
  echo "Waiting for the current call to finish"
  exit 1
fi

active=$(qcom-ims-control profile-status)
status=$(qcom-ims-control status)
if [ "$active" != "Active profile: $profile" ]; then
  # Enable IMS before activating the target profile, as tested on enchilada.
  qcom-ims-control enable
  timeout -k 2 30 qmicli -d qrtr://0 --pdc-activate-config="software,$profile"
  sleep 5
elif ! grep -Fxq 'IMS voice: enabled' <<< "$status" ||
     ! grep -Fxq 'Voice domain: ps-preferred' <<< "$status"; then
  qcom-ims-control enable
fi

# Wait for the modem to finish activating the profile and registering IMS.
for attempt in $(seq 1 12); do
  active=$(qcom-ims-control profile-status) || exit 1
  status=$(qcom-ims-control status) || exit 1
  if [ "$active" = "Active profile: $profile" ] &&
     grep -Fxq 'IMS voice: enabled' <<< "$status" &&
     grep -Fxq 'Voice domain: ps-preferred' <<< "$status" &&
     grep -Fxq 'IMS registration: registered' <<< "$status" &&
     grep -Fxq 'IMS registration technology: wwan' <<< "$status"; then
    printf '%s\n%s\n' "$active" "$status"
    exit 0
  fi
  sleep 5
done
printf '%s\n%s\n' "$active" "$status"
echo "Waiting for IMS registration"
exit 1
