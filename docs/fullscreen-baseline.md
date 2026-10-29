# Native fullscreen baseline — 2026-10-29

Verified working commit: e215369. Binary preserved outside build cleanup at
`/Users/khrustal/adhoc/overlook/Overlook-working-e215369.app`.

Symptom: a permanent native 40-point toolbar window covered the top of the
remote framebuffer. Restoring the original source alone did not restore hiding.
Runtime tracing showed the session window was already fullscreen when the
AppKit delegate attached; the fullscreen presentation callback was not called.
The effective presentation policy lacked autoHideToolbar. Attempting to add
that flag through NSApp.presentationOptions after restoration did not retain it.

The verified correction is SwiftUI's supported
`windowToolbarFullScreenVisibility(.onHover)` (macOS 15+). This explicitly sets
the native toolbar policy instead of relying solely on a transition callback.
https://developer.apple.com/documentation/swiftui/view/windowtoolbarfullscreenvisibility(_:)

Live checks: native fullscreen entry, native exit, reentry, restart followed by
entry. Screenshots showed the remote Windows tabs at the top with no white
strip. This confirms auto-hiding; it does not prove an SDK version caused the
original regression. No custom toolbar or global presentation timer remained.

Next experiment: gate the original native toolbar/menu access at the exact
physical top-right corner, preserving framebuffer geometry and native actions.
Keep the verified baseline recoverable and validate both hiding and reveal.
