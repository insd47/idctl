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

# Set the monitor volume that the front knob controls, in dB from -128 to 0
idctl volume -30

# Send the optical input (Digi 1, 2) to the main outputs at 0 dB; "off" turns a send off
idctl mixer digi1 main-left 0
idctl mixer digi2 main-right 0

# Save the optical input mode and mixer, then apply them again after reconnecting the device
idctl save ~/.config/idctl/default.json
idctl apply ~/.config/idctl/default.json

# Print one JSON line whenever the connection, optical signal or clock changes
idctl watch
```

Run `idctl help <command>` for each command's arguments.

When the device is reconnected, its mixer and optical input mode return to factory defaults. Run `idctl apply` after each connection to restore them.

## Layout

```
Sources/idctl/
├── Idctl.swift          # Command list
├── ID14.swift           # iD14 MkII controls and their USB requests
├── Commands/            # One file per command
├── CoreAudio/           # Sample rate and clock source (CoreAudio)
└── USB/                 # USB control requests and device notifications (IOUSBHost, IOKit)
```

[docs/DESIGN.md](docs/DESIGN.md) records the measured device behavior and the reasons behind the design.
