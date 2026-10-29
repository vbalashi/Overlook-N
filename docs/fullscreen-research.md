# Fullscreen controls research

Research date: 2026-10-29. Application source inspected at commit `7ca298a`. No application changes or runtime validation were performed for this report. Sources below are primary documentation or first-party source; historical guides are identified explicitly.

## Findings that change the diagnosis

Apple documents strict presentation-option combinations: `hideMenuBar` requires `hideDock`; `hideMenuBar` and `autoHideMenuBar` are mutually exclusive; `hideDock` and `autoHideDock` are mutually exclusive. `autoHideToolbar` additionally requires `fullScreen` and `autoHideMenuBar`. Invalid combinations raise `invalidArgumentException`. The native fullscreen toolbar follows the auto-hidden system menu bar. The documented options do not expose a corner-specific native reveal region. These are API facts, not runtime observations of Overlook. [Apple PresentationOptions](https://developer.apple.com/documentation/appkit/nsapplication/presentationoptions-swift.struct)

**Confirmed code defect:** `WindowAspectRatioSetter.Coordinator.window(_:willUseFullScreenPresentationOptions:)` copies `proposedOptions`, inserts `hideMenuBar` and `autoHideDock`, removes only `autoHideToolbar`, and returns the result. This fails the documented `hideMenuBar`/`hideDock` requirement and may also preserve a conflicting proposed `autoHideMenuBar`. The compiler cannot detect this runtime option-set error. Consequently a successful build never established correct fullscreen behavior. It is not yet established which exception, fallback, or transition behavior occurred on this Mac. Fixing the combinations is necessary but does not by itself prove the exit button or input routing correct.

Apple describes `autoHideMenuBar` as normally hidden with pointer-triggered appearance, and `hideMenuBar` as entirely hidden and disabled. Thus “never reveal locally while controlling the remote screen” and “show the native menu bar at the corner” are separate policies. The latter requires the app to switch policies when it releases local control; it is not a built-in per-corner setting. [Apple autoHideMenuBar](https://developer.apple.com/documentation/appkit/nsapplication/presentationoptions-swift.struct/autohidemenubar)

## Similar applications

**Parallels Desktop:** the official v20 guide provides an “Optimize Full Screen for Games” mode that suppresses the local Dock, menu bar, and notifications on edge approach. Its support article distinguishes native macOS fullscreen from Parallels-designed fullscreen. This establishes that an immersive remote/guest experience is feasible, but does not establish which private implementation details Parallels uses. [v20 fullscreen settings](https://docs.parallels.com/landing/pdfm-ug/v20-en-us/parallels-desktop-for-mac-20-users-guide/use-windows-on-your-mac/setting-how-windows-works-with-macos/running-windows-in-full-screen-mode/adjusting-full-screen-settings), [Parallels KB 123101](https://kb.parallels.com/en/123101)

A Parallels staff explanation describes an explicit Ctrl+Option release gesture that makes local menu/Dock access available again. This is stronger UX evidence than copying a hover heuristic: remote control and local control are distinct modes. It is a 2023 support explanation, not a guarantee for every current version. [Parallels staff reply](https://forum.parallels.com/threads/a-setting-to-delay-the-apple-menu-and-dock-appearing.360145/)

**Moonlight:** its first-party setup guide documents independent commands for releasing keyboard/mouse capture, toggling fullscreen, showing performance stats, and minimizing. Its current settings source distinguishes fullscreen choices and accounts for native and notch-excluding resolutions. The transferable lesson is independent escape and stats controls plus explicit geometry policy; it is not evidence that Moonlight implements a native corner-reveal menu. [Setup guide](https://github.com/moonlight-stream/moonlight-docs/wiki/Setup-Guide), [current SettingsView.qml](https://github.com/moonlight-stream/moonlight-qt/blob/master/app/gui/SettingsView.qml)

**Apple Remote Desktop:** Apple explicitly describes controls overlaying the client screen in fullscreen. An overlay is therefore an established pattern, but ARD's scaling choices should not be copied: this user's requirement is to preserve the existing remote image transform. [Apple Remote Desktop guide](https://support.apple.com/en-mo/guide/remote-desktop/apd7926bfdf/mac)

**Parallels Client:** its historical v18 user guide describes delayed top-edge menu reveal to reduce accidental activation. Delay is a valid alternative if the user prefers native chrome, but it still consumes the same edge needed by nested RDP controls. [Official v18 client guide](https://download.parallels.com/ras/v18/docs/en_US/Parallels-Client-for-Mac-18-User-Guide.pdf)

## Overlook code audit: evidence versus hypotheses

Evidence from `Overlook/ContentView.swift`:

- `WindowTitleSetter.updateNSView` asynchronously forces `window.titleVisibility = .visible`, directly conflicting with the fullscreen coordinator setting `.hidden`. Because the title changes with stream statistics, this is a recurring competing writer, not just startup configuration. This is a confirmed code conflict; its exact visible impact needs runtime confirmation.
- Native `.toolbar` content continues to exist while fullscreen code hides the window toolbar and adds a separate custom overlay. There are multiple chrome controllers: the SwiftUI notification handlers and the AppKit coordinator.
- Fullscreen enter/exit notifications are accepted without filtering for the intended main window; they replace `windowRef`. Other visibility notifications do filter window identity. An unrelated fullscreen window could therefore contaminate state. This is a code risk, not a reproduced cause.
- The native exit button silently returns unless its own containing window has `.fullScreen`. Its action dispatches `toggleFullScreen` asynchronously. There is no diagnostic evidence showing the button's window identity, action delivery, or transition result. A hosted/auxiliary window mismatch is a hypothesis, not a confirmed explanation.
- The corner reveal target is conditionally removed when controls appear. Hover exit starts a 500 ms hide task. This lifecycle needs testing for target replacement, pointer movement, click down/up, and open popovers.
- Remote capture suspension is keyed to overlay visibility. The video view additionally implements native mouse callbacks. Correctness requires proving that all forwarding paths obey local-control ownership, including buffered mouse movement and button-up delivery.

Do not continue treating the reported symptoms as merely an icon size problem.

## Recommended scenario

First re-establish a known working native fullscreen baseline as a recoverable mode. Develop the immersive option separately and retain a user-selectable standard mode.

For immersive mode, use one AppKit presentation/window coordinator with explicit states: windowed, entering, remote fullscreen, local controls, exiting. Construct valid presentation options deliberately and restore the previous options on exit, deactivation, and failure. Keep normal application switching enabled. A borderless fullscreen window is a fallback architecture to evaluate, not a prerequisite or an automatic cure. Apple's NSView fullscreen API is another public mechanism, but introduces its own presentation restoration and window lifecycle; adopting it simply to bypass a bug would expand the change unnecessarily. [Apple NSView fullscreen API](https://developer.apple.com/documentation/appkit/nsview/enterfullscreenmode(_:withoptions:))

The remote framebuffer retains exactly the same bounds and transform whether controls are hidden or visible. Full-width controls draw over it, never as a layout row that reserves height. Keep the full live status and reuse the same action model as the windowed toolbar, avoiding divergent copies of controls.

Only arrival at the exact physical top-right display corner reveals local controls. Use display-coordinate tracking independent of the remote renderer, with a documented one/two-point tolerance for backing scale. Once revealed, the bar remains usable while traversing it or interacting with a popover. Leaving the entire local UI hides it after a short grace period. Revealing controls transfers input ownership before accepting the first toolbar click; returning to remote control restores capture without forwarding the toolbar click or stale mouse events.

Exit Full Screen must be an explicit command to the known main session window, with visible transition success or a diagnostic error. Provide a local escape/fullscreen shortcut that the remote input mapper cannot consume. Exact shortcut selection should be agreed with the user to avoid nested RDP collisions. An optional release gesture can temporarily restore native menu/Dock access, following the Parallels pattern; do not enable it without agreement.

## Acceptance checks before delivery

1. Record the main window identity, effective presentation options, fullscreen state, and exit action receipt; verify valid options in both directions.
2. With remote RDP maximized/fullscreen, reach the top edge at left, center, and near-right: remote controls remain accessible, local chrome stays hidden.
3. Reach the exact top-right corner: exactly one full-width bar appears, with live bitrate/FPS and all features present.
4. Compare remote framebuffer bounds and coordinate mapping before/during/after bar visibility, including nonmatching aspect ratios and Retina scaling.
5. Click every toolbar action, especially Exit Full Screen; verify the resulting state and that no corresponding remote click or keystroke was sent. Exercise audio/mic only when enabled and restore initial states.
6. Exit through the button and local shortcut; reenter via native UI; repeat after restart and Cmd-Tab, with settings/popovers open, across monitors and on a notched screen where available.
7. A release requires a tested running binary matching the built commit. A successful compile alone is not an interaction test.

## Decision

The user's desired immersive remote display with corner-revealed app controls and unchanged image geometry is feasible. Moving the unmodified native macOS menu/toolbar reveal zone to a corner is not exposed by the documented presentation APIs. The correct decision is between standard native fullscreen and an explicit immersive remote-control mode with app-owned controls and a reliable local escape. The current implementation should not be extended until its invalid presentation configuration and unverified input/window ownership are resolved.
