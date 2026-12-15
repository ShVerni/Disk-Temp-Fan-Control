# Disk Temp Fan Controller

## Description
This project is designed to control CPU fan speeds using disk temperatures. This was originally designed to work with TrueNAS Scale but should work with any computer (though the provided Bash scripts will need to be adapted or rewritten for that specific system).

This project was adapted from the very helpful [esp32-fan-controller](https://github.com/KlausMu/esp32-fan-controller) project for the Fabrica-IO platform. If you want a version not on Fabrica-IO and with MQTT and other features, definitely check it out.

### Principle
[Fabrica-IO](https://gabrica-io.com) is used as the fan control platform on an ESP32 hooked up to a computer fan or fans. A script running on the computer or NAS reads the disk temperatures, calculates an appropriate PWM value from those temperatures, and makes a webhook request to the EPS32 to set the fan speed. Example scripts are provided below with further details.

## Setup
> [!NOTE]
> Currently, reading from the fan's tachometer is not supported. You can either ignore anything related to that or hook it up now to be ready if/when a software update adds it in.

### Hardware

An example of the hardware needed is provided below, you don't need these exact items.

1. One or more 4-pin PWM CPU fans.
2. ESP32, this project uses the [ESP32-S3 or C3 Zero](https://www.aliexpress.us/item/3256806984814685.html), but any Fabrica-IO compatible device should work by tweaking the pins used.
3. Optional: [4-pin fan cable](https://www.amazon.com/skineat-Extension-Cable%EF%BC%8C4-Cable%EF%BC%8CCable-pc%EF%BC%8C3-Pin/dp/B08FT643QL), can optionally add fan splitters or hubs to control more fans.
4. Optional: [4-pin Molex](https://www.amazon.com/YiKaiEn-Molex-Video-Power-Supply/dp/B0BQRTBJWX) or [SATA](https://www.amazon.com/Express-Graphics-Video-Power-Adapter/dp/B0793N7TP9) power cable to get power from the computer power supply.
5. Optional: 0.1 nF (100 pF), 10 uF, and 100 uF capacitors. 10 KΩ and 3.3 KΩ resistors for reading the fan tachometer.

#### Assembly

Hardware assembly is based off of [this guide](https://github.com/KlausMu/esp32-fan-controller). Please follow the wiring guide outline [here](https://github.com/KlausMu/esp32-fan-controller/wiki/01-Wiring-diagram#wiring-diagram-for-fan-and-bme280) for hooking up the fan and connect the fan PWM to `pin 6` on the ESP32-S3 or `pin 5` on the C3. Ignore the BME280. If you don't want to use the tachometer from the fan (__WIP__) you can also ignore everything connected to the `tacho` wire, otherwise connect it as shown using `pin 4` on the ESP32-S3 or `pin 3` on the C3. You can either hook up to the fan directly or use the optional fan cable from above.

You can use the 4-pin Molex or SATA connector (see [pinout](https://www.smpspowersupply.com/connectors-pinouts.html)) to harvest the GND, 12V, and 5V lines from the computer's power supply. Hook up the 5V line to the `5V pin` on the ESP32. The 12V line can be connected to the 12V line on the fan cable, either by soldering to the fan cable from above or soldering the fan in directly.

Be sure to connect all the grounds (GND) together.

For added power smoothing, optionally connect the 10 uF capacitor across 5V and GND, and the 100 uF capacitor across 12V and GND.

![Example assembled device](photos/FanHub.jpg)

Plug in power form the computer power supply, then hook up the fan or fans, and that's it!

## Software

### Fabrica-IO

1. Follow the [Fabirca-IO guide](https://github.com/FabricaIO/FabricaIO-App/wiki/App-Usage#using-the-fabrica-io-app) for installing and setting up the Fabrica-IO app.
2. Copy the `fabricaio-[XX].json` file (`-S3` or `-C3`) appropriate to the ESP32 device you used to the project directory and then load the project in the app.
3. Compile and flash the program using the Fabrica-IO app.
4. See [this guide](https://github.com/FabricaIO/FabricaIO-esp32hub/wiki/WiFi-and-Web-Interface#connecting-to-wifi) for connecting to, and setting up, the default web interface on the ESP32.
5. From the `Storage Manager` section on the web interface restore the [Backup.json](Backup.json) file to add the default configuration. Adjust the configuration through the web interface as needed.

### Script drive_temp_hook.sh

The [drive_temp_hook.sh](drive_temp_hook.sh) script should be copied to the host computer. It reads drive temperatures from the Linux `drivetemp` kernel module (loaded by default on TrueNAS Scale), so no extra tools are needed. To check which drives it sees:
```shell
for h in /sys/class/hwmon/hwmon*; do
  [ "$(cat $h/name)" = drivetemp ] && echo "$h $(ls $h/device/block) $(( $(cat $h/temp1_input) / 1000 ))°C"
done
```

> [!NOTE]
> `drivetemp` only reports SATA drives. NVMe and SAS drives are not included.

The script runs every 10 seconds in an infinite loop, finds the hottest drive, and sends a PWM value to the ESP32. Only one copy can run at a time (it holds a lock on `/run/drive_temp_hook.lock`). If no drive temperatures can be read, the fans are set to full speed as a fail-safe.

The settings at the top of the script control the behavior:
- `FANHUB`: address of the ESP32. The mDNS address `fanhub.local` can take a few minutes to update or be flakey, so use the ESP32's IP address if one is reserved for it.
- `DRIVES`: which drives to monitor, space-separated. Leave empty to use all SATA drives. Use `/dev/disk/by-id/...` paths (see `ls -l /dev/disk/by-id/`) rather than `/dev/sdX`, since `sdX` names can change between boots. If none of the listed drives can be read, the fans go to full speed.
- `INTERVAL`: seconds between updates.
- `MIN_T`/`MAX_T` and `MIN_PWM`/`MAX_PWM`: the linear fan curve. By default, disk temperatures between 35-47 C map to PWM values between 32-255.

#### Credentials

The FanHub user name and password are read from a curl config file named `.fanhub_curl` in the same directory as the script, so they never appear on the command line or in logs. Create it with the user name and password set in the web interface, and make it readable only by root:
```shell
cat > .fanhub_curl <<'EOF'
digest
user = "Fabrica:Fabrica"
EOF
chmod 600 .fanhub_curl
```
Remove the `digest` line if your device uses basic authentication. This file is in `.gitignore`; never commit it.

If you need to test or troubleshoot, uncomment the `echo` statements in the script. It's not recommended to leave those uncommented when not testing.

### Script temp_launcher.sh

The [temp_launcher.sh](temp_launcher.sh) script is intended to be used from a cron job or similar, and should be placed in the same directory as the `drive_temp_hook.sh` script.

This script starts `drive_temp_hook.sh` in the background. If it's already running, the new copy exits immediately because of the lock. A cron interval of 5 minutes (`*/5 * * * *`) is a good starting point to ensure the `drive_temp_hook.sh` script is always running.

Run the cron job as root (on TrueNAS Scale: **System → Advanced → Cron Jobs**, user `root`) and don't use `sudo` in the command. On TrueNAS, `sudo` logs every command run inside it, which floods the system logs every 10 seconds.
