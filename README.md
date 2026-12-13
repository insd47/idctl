# idctl

A command-line tool that controls an Audient iD14 MkII on macOS without the Audient iD app.

> This is an unofficial tool and is not affiliated with Audient. The Audient-specific control (optical input mode) follows the protocol reverse-engineered by [monix](https://github.com/sKuhLight/monix), and has been verified on a single iD14 MkII.

## Requirements

- macOS 15 or later
- Audient iD14 MkII (VID `0x2708`, PID `0x0008`)
- The Audient iD app must not be running. It keeps the USB device open, so `idctl` cannot open it while the app runs.

## Installation

```sh
swift build -c release
install -m 755 .build/release/idctl ~/.local/bin/
```

Any other folder on your `PATH` works in place of `~/.local/bin`.

> Update an installed binary with `install`, not `cp`. Copying over an existing executable invalidates its code signature, and macOS then kills it on launch.

## Usage

```sh
# Show the sample rate, clock, optical input, monitor volume and main mix
idctl status

# Receive S/PDIF on the optical input and lock the clock to it
idctl optical-mode spdif
idctl clock optical

# Follow the optical signal: optical while it is locked, internal otherwise (needs the daemon below)
idctl clock auto

# Set the monitor volume that the front knob controls, in dB from -128 to 0
idctl volume -30

# Send the optical input (Digi 1, 2) to the main outputs at 0 dB; "off" turns a send off
idctl mixer digi1 main-left 0
idctl mixer digi2 main-right 0

# Save the sample rate, optical input mode and mixer to ~/.config/idctl/default.json, then apply them again
idctl save
idctl apply

# Print one JSON line whenever the connection, optical signal or clock changes
idctl watch
```

Run `idctl help <command>` for each command's arguments.

The profile, `~/.config/idctl/default.json` by default, holds the sample rate, the optical input mode, the mixer and the clock mode. `idctl save` keeps the clock mode already in the file, because the device cannot report it.

## Running in the background

When the device is reconnected, it returns to factory defaults: 44.1 kHz, ADAT optical input and an empty mixer. `idctl daemon` applies the profile whenever the device connects, waiting 2 seconds after it appears and retrying every 2 seconds until it answers. It also puts back the last monitor volume, because the device starts with it off, and resets the device over USB if it stops answering for 4 seconds. It switches the clock when the clock mode is `auto`: to optical once the optical signal has been locked for 2 seconds, back to internal once it has been lost for 1 second, ignoring losses for 5 seconds after switching to optical.

```sh
# Run `idctl daemon` at login as a LaunchAgent, using this binary's path
idctl service install

# Stop it and remove the LaunchAgent
idctl service uninstall
```

The daemon reads the profile again whenever it changes, so `idctl clock` and `idctl save` take effect without a restart. Logs go to `~/Library/Logs/idctl.log`. When it stops, it sets the clock back to internal if `auto` had switched it to optical, so the Mac keeps playing without an optical signal.

## Layout

```
Sources/idctl/
├── Idctl.swift          # Command list
├── ID14.swift           # iD14 MkII controls and their USB requests
├── Profile.swift        # Saved settings and clock mode
├── DeviceMonitor.swift  # Connection notifications and polling
├── Commands/            # One file per command
├── CoreAudio/           # Sample rate and clock source (CoreAudio)
└── USB/                 # USB control requests and device notifications (IOUSBHost, IOKit)
```

[docs/DESIGN.md](docs/DESIGN.md) records the measured device behavior and the reasons behind the design.
