# Optical input detection and automatic clock switching on the iD14 MkII

This document records what was measured to control an Audient iD14 MkII (VID `0x2708`, PID `0x0008`) on macOS without the Audient iD app, and the automatic clock switching design built on those measurements. All measurements were taken on a single device.

## Optical signal state can only be polled

No path was found that notifies when the optical signal state changes.

| Candidate | Result | Evidence |
|---|---|---|
| UAC2 interrupt endpoint | Unavailable | IF0's `0x82` (6 bytes, 16 ms interval) carries status change notifications, but `usbaudiod` holds IF0, so claiming it is refused |
| CoreAudio property listeners | No notifications | Wildcard listeners on the system, the iD14 device, its streams and its clock object received nothing when the optical signal was dropped and restored |
| Audient iD app | Polling | According to monix's analysis, `UacLib::PollingTimer` refreshes `UacStateSynchroniser` periodically |
| monix | Polling | `app/main.cpp` reads the clock source and optical signal state every second |

Polling costs are negligible.

- The request is `GET_CUR` (`bmRequestType=0xA1`, `bRequest=0x01`, `wValue=0x0200`, `wIndex=44<<8`) and reads 1 byte.
- 200 consecutive reads through libusb took 0.10 ms on average and 0.52 ms at most, with no failures.
- 50 rounds of opening the device through IOUSBHost, reading once and closing took 0.24 ms on average and 0.57 ms at most.
- Reads succeeded while `usbaudiod` held the audio interface. Whether they cause audible dropouts during playback has not been checked by ear.

The monix documentation warns that reading meters per channel at high rates resets the device. Polling two requests every 0.25 seconds, as `idctl daemon` does, does not fall under that warning.

Device connection and disconnection can be received through IOKit matching notifications. Reconnecting the device returns the sample rate (to 44.1 kHz), the mixer and the optical input mode to factory defaults, so settings must be restored when the connection notification arrives. Right after a connection, CoreAudio may not list the device yet and the device may not answer, so the daemon retries a failed restore every 2 seconds until it succeeds. Twice after a disconnect and reconnect (once after three days, once after the Mac slept), the device answered no control request at all: every request timed out while CoreAudio still listed it. The first time it was unplugged and plugged in again; the second time a USB reset from software (`IOUSBHostDevice.reset`) brought it back the same way, and the daemon then restored the profile. The daemon now resets the device itself when no poll has been answered for 4 seconds, at most once a minute. The cause is unknown; to rule out requests sent while the device is still starting, the daemon also waits 2 seconds after a connection before its first request.

A reconnected device also starts with the monitor volume off (-128 dB), so the daemon remembers the last volume it read in user defaults (`lastMonitorVolumeDB`) and writes it back when it finds the volume off after restoring. Once, a restore that set 48 kHz was followed by CoreAudio reporting 44.1 kHz; the daemon therefore checks the sample rate again 5 seconds after restoring, up to three times.

## The optical signal state may drop to 0 right after a clock change

| Situation | State change | Conditions |
|---|---|---|
| Optical input mode from S/PDIF to ADAT | 1 to 0 | 0.5 s polling, reflected within 0.5 s |
| Optical input mode from ADAT to S/PDIF | 0 to 1 | 0.5 s polling, reflected within 0.5 s |
| Clock from Internal to Optical (first run) | Stayed 1, then 0 for about 3 s, then 1 again | Written directly to the clock selector over USB; reads were up to 3 s apart, so timing and length are approximate |
| Clock from Internal to Optical (second run) | Stayed 1 for 6 s | `idctl clock optical` (CoreAudio), polled every 0.5 s with `idctl watch` |
| Turning the PC off or switching the HDMI splitter input | Not measured | |

The two runs disagree, so the condition for the drop to 0 is still unknown. If it happens, it is most likely while the device resynchronizes to the incoming clock. Treating that 0 as signal loss would switch back to Internal and cause the switching to repeat.

## Automatic clock switching design

`idctl daemon` receives connection notifications and polls the optical signal state and clock every 0.25 seconds. It applies the profile on connection and, when the profile's clock mode is `auto`, switches the clock with the state machine below. The mode lives in the profile because the device only knows internal and optical; the daemon watches the profile's folder and reloads it on change. If the device turns out to reset on wake from sleep, `NSWorkspace` notifications will also be needed.

```
          optical signal valid for 2 s
INTERNAL ───────────────────────────▶ SWITCHING (clock set to Optical; state ignored for 5 s)
   ▲                                       │ 5 s elapsed
   │ optical signal invalid for 1 s        ▼
   └─────────────────────────────────── OPTICAL
```

- Switching from Internal to Optical waits 2 seconds, so a signal that appears only briefly, as when switching the HDMI splitter input, causes no change.
- Switching from Optical to Internal waits only 1 second, because Mac audio stops while the clock is Optical and the signal is lost.
- The state is ignored for 5 seconds after switching, to ride over the roughly 3-second drop seen in the first run.
- `idctl watch` reads the actual clock selection on every poll, so if another program changes the clock, the state machine follows it.

> The daemon sets the clock back to Internal when it exits. If the clock stays on Optical, the Mac produces no sound whenever the optical signal is absent.

### The clock is switched over USB, not CoreAudio

The clock is switched by writing the pin number (1 Internal, 2 Optical) to the clock selector, entity 40, over USB.

Switching through CoreAudio looked better at first, because CoreAudio and the device then report the same value. The iD14 reports its clock source as a selector control owned by the device (`kAudioClockSourceControlClassID`), with the items `Audient Internal Clock` and `Audient Optical1 Clock`. But each time the clock changed to Optical through CoreAudio at runtime, macOS removed the iD14's audio streams: CoreAudio listed 0 input and 0 output streams, and system_profiler listed no channels, so the Mac could not play through the iD14 until the clock returned to Internal. This repeated on every attempt, with or without audio playing. The streams were present when coreaudiod started while the clock was already Optical.

Writing the clock selector over USB kept the streams. Over seven switches during playback, an IO proc on the iD14 ran 90 to 98 cycles every second without a gap, and the music played without a break. The cost is that CoreAudio does not learn of the change and keeps reporting Internal; `idctl clock` reads the device instead.

- When the Audient iD app is running, it reverts a CoreAudio clock change to the value stored in the app within 1 second.

### Settings restored on connection

| Setting | Request | Value |
|---|---|---|
| Sample rate | CoreAudio `kAudioDevicePropertyNominalSampleRate` | 48000 |
| Optical input mode | `SET_CUR` entity `0x01`, selector `0x00`, int32 | `1` (S/PDIF) |
| Digi 1, Digi 2 to Main L, R | `SET_CUR` entity `60`, selector `0x01`, cells `12`, `19`, int16 | `0x0000` (0 dB) |
| DAW 1, DAW 2 to Main L, R | cells `60`, `67` | `0x0000` (0 dB) |
| Mic 1, Mic 2 to Main L, R | cells `0`, `7` | `0x8000` (off) |

A mixer cell number is `input × 6 + output`. The 16 inputs are Mic 1–2, Digi 1–8 and DAW 1–6 in that order, matching the channel list stored in the Audient iD app's `state.xml`. The outputs are Main L, Main R, Cue A L, Cue A R, Cue B L and Cue B R in that order. The monix documentation lists 4 DAW inputs for the iD14, but all 96 cells could be read on this device.

An off send reads as `0x8000` (UAC2's -∞) or `0x8001`. The factory default was `0x8001`, and `idctl` writes `0x8000` to turn a send off. Whether both values actually silence the send has not been checked by ear. The device reports a gain range of -127 to 0 dB in 1 dB steps for the RANGE request, and `idctl mixer` rejects values outside it. Unlike the iD24, this device lets the mixer values be read, so they can be read back after restoring to verify the result.

### Monitor volume

The monitor volume that the front knob controls is the Audient-specific control at entity `0x36`, selector `0x12`, read and written as an int16 in 1/256 dB. The device answers a RANGE request with the current value instead of a range, so `idctl volume` accepts -128 to 0 dB, the `0x8000` to `0xFFFF` span monix uses for this control. The value read back followed the knob (-34 dB, then -22 dB after it was turned), and a write of -24 dB read back as -24 dB. The speaker level changes as soon as the value is written.

macOS reports no volume or mute control for the iD14's output, so the menu bar volume and the volume keys cannot change it.

### The device is opened for each request

macOS lets only one process open a USB device at a time. `idctl` therefore opens the device through IOUSBHost for each request and closes it right away; if two processes' requests collide and the open fails, it retries up to 20 times at 10 ms intervals. While `idctl watch` polled every 0.5 seconds, 40 other `idctl` commands all succeeded, and while `idctl daemon` polled every 0.25 seconds, 20 `idctl volume` calls all succeeded. The Audient iD app keeps the device open, so `idctl` cannot open it while the app runs.

## Not yet verified

- The Audient-specific protocol was reverse-engineered by monix. Of it, only the optical input mode and the mixer have been verified on this device.
- How long the optical signal drops when the PC is turned off or the HDMI splitter input is switched has not been measured. The wait times may need adjusting based on the result.
- Whether the device resets on wake from sleep has not been checked.

## References

- monix: <https://github.com/sKuhLight/monix> (`docs/PROTOCOL.md`, `docs/DEVICES.md`, `app/main.cpp`)
- MixiD: <https://github.com/TheOnlyJoey/MixiD>
