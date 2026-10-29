#!/usr/bin/env python3
"""Replay AppKit motion delivered to the video responder outside its surface."""
from pathlib import Path
import re
import subprocess
import tempfile

source = (Path(__file__).resolve().parents[1] / "Overlook/VideoSurfaceView.swift").read_text()
methods = "\n".join(
    re.search(r"    override func " + name + r"\(with event: NSEvent\) \{.*?\n    \}", source, re.S).group()
    for name in ("mouseMoved", "mouseDragged", "rightMouseDragged")
)
code = """import Cocoa
final class Surface: NSView {
    var onMouseMove: ((CGPoint) -> Void)?
    var onMouseMoveWithLayerInfo: ((CGPoint, String) -> Void)?
    func describeVideoViewGeometry() -> String { "test" }
""" + methods + """
}
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
let surface = Surface(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
window.contentView = surface
var failures = 0
for withLayerInfo in [false, true] {
    var received: [CGPoint] = []
    surface.onMouseMove = { received.append($0) }
    surface.onMouseMoveWithLayerInfo = withLayerInfo ? { point, _ in received.append(point) } : nil
    for type: NSEvent.EventType in [.mouseMoved, .leftMouseDragged, .rightMouseDragged] {
        func deliver(_ point: CGPoint) {
            let event = NSEvent.mouseEvent(with: type, location: surface.convert(point, to: nil), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!
            switch type {
            case .mouseMoved: surface.mouseMoved(with: event)
            case .leftMouseDragged: surface.mouseDragged(with: event)
            default: surface.rightMouseDragged(with: event)
            }
        }
        received.removeAll()
        deliver(CGPoint(x: 200, y: 150))
        guard received.count == 1 else { fatalError("Inside motion was lost") }
        received.removeAll()
        for point in [CGPoint(x: -20, y: 50), CGPoint(x: -20, y: 100), CGPoint(x: surface.bounds.maxX + 20, y: 50), CGPoint(x: surface.bounds.maxX + 20, y: 100), CGPoint(x: 100, y: -20), CGPoint(x: 100, y: surface.bounds.maxY + 20)] {
            deliver(point)
        }
        if !received.isEmpty {
            print("FAIL: \\(type) forwarded \\(received.count) movements outside video (layer info: \\(withLayerInfo))")
            failures += 1
        }
        received.removeAll()
        deliver(CGPoint(x: 100, y: 100))
        guard received.count == 1 else { fatalError("Motion did not resume on reentry") }
    }
}
if failures > 0 { exit(1) }
print("PASS: outside motion ignored; inside motion and reentry preserved")
"""
with tempfile.TemporaryDirectory(prefix="overlook-mouse-boundary-") as directory:
    path = Path(directory) / "main.swift"
    path.write_text(code)
    subprocess.run(["swift", str(path)], check=True)
