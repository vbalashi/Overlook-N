# Overlook N

Overlook N is a native macOS app for GL.iNet Comet KVM devices. Control a remote computer from its boot screen, adjust video quality live, and copy text from the video with on-device OCR.

**[Download Overlook N 1.1.2 for Apple silicon](https://github.com/vbalashi/Overlook/releases/download/v1.1.2/Overlook-N-1.1.2-macOS-arm64.zip)** · macOS 14 or later · [Release notes and checksum](https://github.com/vbalashi/Overlook/releases/tag/v1.1.2) · [Build from source](#build-from-source)

![Overlook N with a remote Windows desktop on the left and the Session panel showing video, HID and network statistics on the right](OverlookScreenshot.png)

*Native WebRTC at 1920 × 1080 and 60 fps with the Ultra-high preset. The device address is hidden.*

## Get started

1. Download the **arm64 ZIP** above and unzip it. Quit any running copy before moving **Overlook.app** to **Applications**. The download requires an Apple silicon Mac (M1 or later).
2. Open **Overlook**. The app is ad hoc signed and has no Apple notarization. If macOS cannot verify the developer, [review Apple’s guidance](https://support.apple.com/en-us/102445). If you trust this download, use **System Settings → Privacy & Security → Open Anyway** after the first launch attempt.
3. In **Session**, scan for a device or choose **Manual Connect**. Enter the device address and sign in.
4. When prompted, grant **Overlook** access in **System Settings → Privacy & Security → Accessibility** for keyboard and mouse capture. Close the panel to control the remote machine.

## Session controls

Press **⇧⌘K** to open or close the panel. You can also press **Esc** or click outside to close it. While the panel is open, keyboard and mouse input stay on your Mac. The video keeps its size and brightness.

| Tab | What you can do |
| --- | --- |
| **Session** | Connect, pause or reconnect. Check frame rate, bitrate, packet loss, decode time and HID status. |
| **Video** | Compare quality presets, adjust orientation and EDID, or switch from WebRTC to Direct H.264. |
| **Input** | Set mouse mode, scroll direction, keymap and paste speed. Click a device-provided shortcut such as **Ctrl + Alt + Del** to send the whole combination. |
| **Audio** | Choose input and output devices. Mute the speaker or microphone without restarting the stream. |
| **More** | Restore the last connection on launch, choose an appearance, show a floating controls button or enable the local Agent API. |

**Full-screen access.** Enable **More → Hide toolbar and macOS menu bar** to reach the remote computer’s top row. While the connected full-screen window is active, macOS also hides the Dock. Use **⇧⌘K → More → Exit Full Screen** to leave.

**Session recovery.** If the device session expires, Overlook can sign in again using saved credentials and retry settings reads. It never replays input or configuration changes during this recovery.

**Video and input.** The app supports native WebRTC signaling with a Janus fallback. It uses the native HID data channel when available and falls back to WebSocket input. [Direct H.264](docs/direct-h264-troubleshooting.md) is optional and requires a compatible device media endpoint. Switching video backends reconnects the stream. Use WebRTC for audio and microphone support.

## Compatibility

| Device | Firmware tested | Observed in use |
| --- | --- | --- |
| [GL-RM10 Comet Pro](https://www.gl-inet.com/products/gl-rm10) | [1.11.0 beta 3](https://forum.gl-inet.com/t/1-11-0-release1-is-now-in-testing-for-rm10/72875) | Native WebRTC, keyboard and mouse input, video presets |
| GL-RM4PE | 1.10.1 release 3 | Native WebRTC video and HID connection |

These combinations were tested during development. Available controls vary by model and firmware.

## Build from source

Install Xcode and select it as the active developer directory. The first build downloads the pinned [WebRTC package](https://github.com/stasel/WebRTC).

```sh
git clone https://github.com/vbalashi/Overlook.git
cd Overlook
./build.sh -c release
open build/release/Overlook.app
```

Quit any running copy before rebuilding. The build script replaces the local app and removes duplicate Overlook builds.

## Keyboard shortcuts

| On your Mac | Action |
| --- | --- |
| **⇧⌘K** | Open or close session controls |
| **⇧⌘C** | Drag over text in the video to copy it to the Mac clipboard using Apple Vision |
| **⇧⌘V** | Type the Mac clipboard into the focused remote field over HID |
| **⌘Tab** or **⇧⌘Tab** | Switch between Mac apps while remote input is captured |
| **Esc** | Close the controls or cancel an OCR selection |

If a remote console misses characters, choose **Input → Keyboard settings → Paste speed → Slow**. During capture, most other shortcuts go to the remote computer. Command acts as its Meta or Windows key.

## Automation

Enable **More → Agent API** to let local tools read frames, run OCR and send input over HTTP or MCP. Keep the API key private. [API reference](docs/agent-api.md) · [Test plan](docs/test-plan.md)

## Credits and license

Based on [rcawston/Overlook](https://github.com/rcawston/Overlook), with keyboard routing and build improvements from [dh0er](https://github.com/dh0er/Overlook) and automation and Quick Paste work from [moming2k](https://github.com/moming2k/Overlook). This is an independent community fork.

[GNU General Public License v3.0](LICENSE.MD)
