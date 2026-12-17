# Overlook N

A native macOS console for GL.iNet Comet KVM devices. Control a remote computer from its first boot screen, change video quality while watching the result, and copy text out of a BIOS or terminal with on-device OCR.

**Version 1.1.2** · macOS 14 or later · [Build from source](#build-from-source) · [Keyboard shortcuts](#keyboard-shortcuts)

![Overlook N with a remote Windows desktop on the left and the Session panel showing video, HID and network statistics on the right](OverlookScreenshot.png)

*Live session in Overlook N 1.1.2 over native WebRTC. The device address is hidden.*

## What changed in this fork

Overlook N builds on [Ross Cawston’s Overlook](https://github.com/rcawston/Overlook). Press **⇧⌘K** to open the controls over the live picture. The panel keeps keyboard and mouse input local while you use it. The video stays at the same size and brightness.

| Tab | What you can do |
| --- | --- |
| **Session** | Connect, pause or reconnect. Check frame rate, bitrate, packet loss, decode time and HID status. |
| **Video** | Compare quality presets, adjust orientation and EDID, or switch from WebRTC to Direct H.264. |
| **Input** | Set mouse mode, scroll direction, keymap and paste speed. Click a device-provided shortcut such as **Ctrl + Alt + Del** to send the whole combination. |
| **Audio** | Choose input and output devices. Mute the speaker or microphone without restarting the stream. |
| **More** | Restore the last connection on launch, choose an appearance, show a floating controls button or enable the local Agent API. |

**Full-screen access.** Enable **More → Hide toolbar and macOS menu bar** to reach the remote computer’s top row. While the connected full-screen window is active, macOS also hides the Dock. Use **⇧⌘K → More → Exit Full Screen** to leave.

**Session recovery.** If the device session expires, Overlook can sign in again using saved credentials and retry settings reads. It never replays input or configuration changes during this recovery.

**Video and input.** The app supports native WebRTC signaling with a Janus fallback. It uses the native HID data channel when available and falls back to WebSocket input. [Direct H.264](docs/direct-h264-troubleshooting.md) is optional and requires a compatible device media endpoint. Switching video backends reconnects the stream.

## Compatibility

| Device | Firmware tested | Observed in use |
| --- | --- | --- |
| [GL-RM10 Comet Pro](https://www.gl-inet.com/products/gl-rm10) | [1.11.0 beta 3](https://forum.gl-inet.com/t/1-11-0-release1-is-now-in-testing-for-rm10/72875) | Native WebRTC, keyboard and mouse input, video presets |
| GL-RM4PE | 1.10.1 release 3 | Native WebRTC video and HID connection |

These combinations were tested during development. Available controls vary by model and firmware. The screenshot above shows **1920 × 1080 at 60 fps** with the Ultra-high preset.

## Build from source

Install Xcode and select it as the active developer directory. The first build downloads the pinned [WebRTC package](https://github.com/stasel/WebRTC).

```sh
git clone https://github.com/vbalashi/Overlook.git
cd Overlook
./build.sh -c release
open build/release/Overlook.app
```

The app still appears as **Overlook** in macOS. Quit any running copy before rebuilding. The build script replaces the local app and removes duplicate Overlook builds.

1. In **Session**, scan for a device or choose **Manual Connect** and enter its address.
2. Connect and sign in. When prompted, allow Overlook in **System Settings → Privacy & Security → Accessibility** for keyboard and mouse capture.
3. Close the panel to control the remote machine. Press **⇧⌘K** to bring it back.

## Keyboard shortcuts

| On your Mac | Action |
| --- | --- |
| **⇧⌘K** | Open or close session controls |
| **⇧⌘C** | Drag over text in the video to copy it to the Mac clipboard using Apple Vision |
| **⇧⌘V** | Type the Mac clipboard into the focused remote field over HID |
| **Esc** | Close the controls or cancel an OCR selection |

If a remote console misses characters, choose **Input → Keyboard settings → Paste speed → Slow**. During capture, most other shortcuts go to the remote computer. Command acts as its Meta or Windows key.

## Automation

Enable **More → Agent API** to let local tools read frames, run OCR and send input over HTTP or MCP. Keep the API key private. [API reference](docs/agent-api.md) · [Test plan](docs/test-plan.md)

## Credits and license

Based on [rcawston/Overlook](https://github.com/rcawston/Overlook), with keyboard routing and build improvements from [dh0er](https://github.com/dh0er/Overlook) and automation and Quick Paste work from [moming2k](https://github.com/moming2k/Overlook). This is an independent community fork.

[GNU General Public License v3.0](LICENSE.MD)
