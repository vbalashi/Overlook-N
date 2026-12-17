# Overlook N

Overlook N is a native Mac app for controlling a computer through a GL.iNet Comet KVM. You can work in the BIOS, install an operating system or use a remote desktop, all from the same window.

My favorite part of [the original Overlook](https://github.com/rcawston/Overlook) was moving text between machines. I kept both directions in this fork. **⇧⌘C** lets me drag over an error on the remote screen and copy it as text. **⇧⌘V** types a command from my Mac straight into the remote console. Both work even when the two computers have no shared clipboard.

**[Download Overlook N 1.1.2 for Apple silicon](https://github.com/vbalashi/Overlook-N/releases/download/v1.1.2/Overlook-N-1.1.2-macOS-arm64.zip)** · macOS 14 or later · [Release notes and checksum](https://github.com/vbalashi/Overlook-N/releases/tag/v1.1.2) · [Build from source](#build-from-source)

![Overlook N with a remote Windows desktop on the left and the Session panel showing video, HID and network statistics on the right](OverlookScreenshot.png)

*Native WebRTC at 1920 × 1080 and 60 fps with the Ultra-high preset. The device address is hidden.*

## What’s different in Overlook N

**A redesigned interface.** I rebuilt the controls around one panel that slides over the right side of the picture. You can change video quality and see the difference immediately. The image stays sharp and the mouse stays aligned. In full screen you can reach a remote browser tab at the very top without bringing down the Mac menu bar.

**Native WebRTC on newer Comet firmware.** The original app connects through Janus. Overlook N also speaks the device’s native WebRTC protocol for video, keyboard and mouse. It can fall back to Janus for video and WebSocket for input. On compatible devices you can also choose [Direct H.264](docs/direct-h264-troubleshooting.md).

**A local API for agents.** An agent on your Mac can capture a KVM frame, find a button by its text, click it and check the next frame. That works even in an OS installer, before you can install remote desktop software. The optional [HTTP and MCP API](docs/agent-api.md) listens on localhost and requires an API key.

**Ideas from two other forks.** [dh0er](https://github.com/dh0er/Overlook) improved device discovery, keyboard routing and OCR selection. [moming2k](https://github.com/moming2k/Overlook) contributed the foundation for the Agent API, Quick Paste snippets and automatic reconnection on launch.

**Tested on macOS 27.2.1** with an Apple silicon Mac. The app targets macOS 14 and later. The newest firmware tested during development was **1.11.0 beta 3** on the Comet Pro (GL-RM10). [See tested devices](#compatibility).

## Install 1.1.2

1. Download the **arm64 ZIP** above and unzip it. Quit any running copy before moving **Overlook.app** to **Applications**. The download requires an Apple silicon Mac (M1 or later).
2. Open **Overlook** (the name in 1.1.2). The app is ad hoc signed and has no Apple notarization. If macOS cannot verify the developer, [review Apple’s guidance](https://support.apple.com/en-us/102445). If you trust this download, use **System Settings → Privacy & Security → Open Anyway** after the first launch attempt.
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

**Playback.** Switching video backends reconnects the stream. Use WebRTC for audio and microphone support.

## Compatibility

| Device | Firmware tested | Observed in use |
| --- | --- | --- |
| [GL-RM10 Comet Pro](https://www.gl-inet.com/products/gl-rm10) | [1.11.0 beta 3](https://forum.gl-inet.com/t/1-11-0-release1-is-now-in-testing-for-rm10/72875) | Native WebRTC, keyboard and mouse input, video presets |
| GL-RM4PE | 1.10.1 release 3 | Native WebRTC video and HID connection |

These combinations were tested during development. Available controls vary by model and firmware.

## Build from source

The `main` branch builds **Overlook N.app** (1.1.3 in development). For the source matching the published ZIP, use the [v1.1.2 tag](https://github.com/vbalashi/Overlook-N/tree/v1.1.2).

Install Xcode and select it as the active developer directory. The first build downloads the pinned [WebRTC package](https://github.com/stasel/WebRTC).

```sh
git clone https://github.com/vbalashi/Overlook-N.git
cd Overlook-N
./build.sh -c release
open "build/release/Overlook N.app"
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

Open **More → Agent API** and enable **Agent HTTP API**. Give the API key only to tools you trust with the remote keyboard, mouse and screen. [API reference](docs/agent-api.md) · [Test plan](docs/test-plan.md)

## License

Overlook N is an independent community fork of [Ross Cawston’s Overlook](https://github.com/rcawston/Overlook), released under the [GNU General Public License v3.0](LICENSE.MD).
