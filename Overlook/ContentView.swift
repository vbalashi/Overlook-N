import SwiftUI
import Foundation
import AppKit

enum ControlTab: String, CaseIterable {
    case session = "Session", video = "Video", input = "Input", audio = "Audio", more = "More"
}

struct ContentView: View {
    @EnvironmentObject var webRTCManager: WebRTCManager
    @EnvironmentObject var directH264Manager: DirectH264Manager
    @EnvironmentObject var inputManager: InputManager
    @EnvironmentObject var ocrManager: OCRManager
    @EnvironmentObject var kvmDeviceManager: KVMDeviceManager
    @EnvironmentObject var quickPasteManager: QuickPasteManager
    
    @State private var selectedDevice: KVMDevice?
    @State private var isConnected = false
    @State private var controlsOpen = false
    @State private var controlsClosing = false
    private var protectTopEdge: Bool { cleanFullscreen && isConnected }
    private let panelDuration = 0.28
    @Namespace private var tabHighlight
    @State private var controlTab: ControlTab = .session
    @State private var showDetails = true
    @State private var choosingDevice = false
    @AppStorage("overlook.floatingControls") private var floatingControls = false
    @State private var panelPaste = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var showingManualConnect = false
    @State private var manualHostPort = ""
    @State private var manualPort = "443"

    @State private var manualPassword = ""
    @State private var manualAllowUntrustedTLS = false

    @State private var showingPasswordPrompt = false
    @State private var pendingPasswordDevice: KVMDevice?
    @State private var pendingPassword = ""

    @State private var suppressDeviceAutoConnect = false

    @State private var didAutoOpenConnections = false
    @State private var isConnectionBusy = false
    @State private var connectionErrorMessage: String?
    @State private var isStreamPaused = false
    @State private var pausedStreamDevice: KVMDevice?
    @State private var hiddenStreamSnapshot: HiddenStreamSnapshot?
    @State private var hiddenStreamTask: Task<Void, Never>?
    @State private var isWindowStreamVisible = true

    @State private var pausedCaptureKeyboardWasEnabled: Bool?
    @State private var pausedCaptureMouseWasEnabled: Bool?
    @State private var isInputCapturePausedForUI: Bool = false

    @State private var windowRef: NSWindow?

    @State private var isFullscreen: Bool = false
    @AppStorage("overlook.cleanFullscreen") private var cleanFullscreen = false

    @AppStorage("overlook.appAppearance") private var appAppearance: String = "system"
    @AppStorage("overlook.autoResumeLastConnection") private var autoResumeLastConnection: Bool = false
    @AppStorage("overlook.reduceHiddenStreamQuality") private var reduceHiddenStreamQuality: Bool = true
    @AppStorage(VideoPlaybackBackendPreference.defaultsKey) private var videoBackendRawValue: String = VideoPlaybackBackendKind.webRTC.rawValue

    private struct HiddenStreamSnapshot {
        let desiredFps: Int?
        let quality: Int?
        let h264Bitrate: Int?
        let h264Gop: Int?
        let zeroDelay: Bool?
        let resolution: String?
    }

    private var preferredColorScheme: ColorScheme? {
        switch appAppearance {
        case "light":
            return .light
        case "dark":
            return .dark
        default:
            return nil
        }
    }

    private var activeVideoBackendKind: VideoPlaybackBackendKind {
        VideoPlaybackBackendKind(rawValue: videoBackendRawValue) ?? .webRTC
    }

    private var activeVideoStatus: any VideoPlaybackStatusProviding {
        activeVideoBackendKind == .directH264 ? directH264Manager : webRTCManager
    }

    private var windowTitle: String {
        let device = kvmDeviceManager.connectedDevice

        let deviceLabel: String
        if let device {
            if device.type == .glinetComet {
                deviceLabel = "GLKVM"
            } else {
                deviceLabel = device.type.displayName
            }
        } else {
            deviceLabel = "Overlook"
        }

        let connectionState: String
        if device == nil || isConnected == false {
            connectionState = "Disconnected"
        } else {
            connectionState = "Connected"
        }

        let resolution: String
        if let size = activeVideoStatus.videoSize {
            resolution = "\(Int(size.width))x\(Int(size.height))"
        } else {
            resolution = "—"
        }

        let kbps: String
        if let value = activeVideoStatus.inboundVideoKbps {
            kbps = "\(value) kbps"
        } else {
            kbps = "— kbps"
        }

        let fps: String
        if let value = activeVideoStatus.inboundFps {
            fps = "\(Int(value.rounded())) fps dynamic"
        } else {
            fps = "— fps dynamic"
        }

        return "Overlook - \(deviceLabel) / \(connectionState) / \(resolution) / \(kbps) / \(fps)"
    }

    private func applyAppAppearance() {
        switch appAppearance {
        case "light":
            NSApp.appearance = NSAppearance(named: .aqua)
        case "dark":
            NSApp.appearance = NSAppearance(named: .darkAqua)
        default:
            NSApp.appearance = nil
        }
    }
    
    var body: some View {
        ZStack(alignment: .trailing) {
            VideoSurfaceView(onReconnect: reconnectCurrentSession)
                .ignoresSafeArea(edges: isFullscreen ? .all : [])
                .allowsHitTesting(!controlsOpen && !controlsClosing)

            if isStreamPaused {
                VStack(spacing: 10) {
                    Text("Stream Paused")
                        .font(.headline)

                    Text("The device session is still active.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)

                    Button("Resume Stream") {
                        resumeStream()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isConnectionBusy)
                }
                .padding(14)
                .background(.ultraThinMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding()
            }

        }
        .overlay(alignment: .trailing) {
            ZStack(alignment: .trailing) {
                if controlsOpen || controlsClosing {
                    Color.clear
                        .contentShape(Rectangle())
                        .ignoresSafeArea()
                        .onTapGesture { controlsOpen = false }
                }
                if floatingControls && !controlsOpen && !controlsClosing {
                    FloatingControlsButton { openControls(.session) }
                }
                controlPanel
                    // Reserve space for the detached title bar only in the overlay.
                    .padding(.top, isFullscreen && !protectTopEdge ? 44 : 0)
                    .offset(x: controlsOpen ? 0 : 440)
                    .animation(reduceMotion ? nil : .easeInOut(duration: panelDuration), value: controlsOpen)
                    .allowsHitTesting(controlsOpen)
                    .accessibilityHidden(!controlsOpen)
                    .disabled(!controlsOpen)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
            .clipped()
        }
        .background(WindowAspectRatioSetter(sessionWindow: windowRef, videoSize: activeVideoStatus.videoSize,
                                            protectTopEdge: protectTopEdge,
                                            panelOpen: controlsOpen, panelClosing: controlsClosing))
        .background(WindowTitleSetter(title: windowTitle))
        .background(WindowReferenceSetter(window: $windowRef))
        .preferredColorScheme(preferredColorScheme)
        .onAppear {
            applyAppAppearance()
            inputManager.setup(with: webRTCManager)
            inputManager.setGLKVMClient(kvmDeviceManager.glkvmClient)

            updateInputCaptureForUIOverlays()
            updateWindowStreamVisibility()

            if autoResumeLastConnection, let lastDevice = kvmDeviceManager.lastConnectedDevice {
                didAutoOpenConnections = true
                connectToDevice(lastDevice)
            } else if !didAutoOpenConnections, !isConnected {
                didAutoOpenConnections = true
                openControls(.session)
            }
        }
        .onChange(of: controlsOpen) { _, open in
            controlsClosing = !open && !reduceMotion
            if !open { panelPaste = false }
            updateInputCaptureForUIOverlays()
        }
        .task(id: controlsClosing) {
            guard controlsClosing else { return }
            // Keep the click shield and input suspension until the panel clears.
            do { try await Task.sleep(for: .seconds(panelDuration)) } catch { return }
            controlsClosing = false
            updateInputCaptureForUIOverlays()
        }
        .onChange(of: showingManualConnect) { _, _ in
            updateInputCaptureForUIOverlays()
        }
        .onChange(of: showingPasswordPrompt) { _, _ in
            updateInputCaptureForUIOverlays()
        }
        .onChange(of: windowRef) { _, newValue in
            isFullscreen = newValue?.styleMask.contains(.fullScreen) ?? false
            updateWindowStreamVisibility()
        }
        .onChange(of: reduceHiddenStreamQuality) { _, _ in
            scheduleHiddenStreamQualityUpdate()
        }
        .onChange(of: videoBackendRawValue) { oldValue, newValue in
            handleVideoBackendPreferenceChanged(oldValue: oldValue, newValue: newValue)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { note in
            guard let window = note.object as? NSWindow, windowRef == nil || windowRef === window else { return }
            windowRef = window
            isFullscreen = true
            updateWindowStreamVisibility()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { note in
            guard let window = note.object as? NSWindow, windowRef == nil || windowRef === window else { return }
            windowRef = window
            window.toolbar?.isVisible = true
            isFullscreen = false
            updateWindowStreamVisibility()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didMiniaturizeNotification)) { note in
            guard (note.object as? NSWindow) === windowRef else { return }
            updateWindowStreamVisibility()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didDeminiaturizeNotification)) { note in
            guard (note.object as? NSWindow) === windowRef else { return }
            updateWindowStreamVisibility()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)) { note in
            guard (note.object as? NSWindow) === windowRef else { return }
            updateWindowStreamVisibility()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didHideNotification)) { _ in
            updateWindowStreamVisibility()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didUnhideNotification)) { _ in
            updateWindowStreamVisibility()
        }
        .onReceive(kvmDeviceManager.$glkvmClient) { client in
            inputManager.setGLKVMClient(client)
            scheduleHiddenStreamQualityUpdate()
        }
        .onReceive(kvmDeviceManager.$connectedDevice) { device in
            Task { @MainActor in
                if let device {
                    suppressDeviceAutoConnect = true
                    selectedDevice = device
                    webRTCManager.refreshSessionCredentials(for: device)
                    if isStreamPaused { pausedStreamDevice = device }
                    isConnected = true
                    DispatchQueue.main.async {
                        suppressDeviceAutoConnect = false
                    }
                } else {
                    isConnected = false
                    isStreamPaused = false
                    pausedStreamDevice = nil
                    hiddenStreamSnapshot = nil
                }
                scheduleHiddenStreamQualityUpdate()
            }
        }
        .onChange(of: appAppearance) { _, _ in
            applyAppAppearance()
        }
        .onReceive(NotificationCenter.default.publisher(for: .overlookShowSettings)) { _ in
            openControls(.video)
        }
        .onReceive(NotificationCenter.default.publisher(for: .overlookShowConnections)) { _ in
            choosingDevice = true
            openControls(.session)
        }
        .onReceive(NotificationCenter.default.publisher(for: .overlookShowStatistics)) { _ in
            choosingDevice = false
            showDetails = true
            openControls(.session)
        }
        .onReceive(NotificationCenter.default.publisher(for: .overlookToggleControls)) { _ in
            guard !showingManualConnect, !showingPasswordPrompt else { return }
            if let keyWindow = NSApp.keyWindow, let windowRef, keyWindow !== windowRef { return }
            if controlsOpen { controlsOpen = false } else { openControls(.session) }
        }
        .sheet(isPresented: $showingManualConnect) {
            ManualConnectSheet(
                isPresented: $showingManualConnect,
                hostPort: $manualHostPort,
                port: $manualPort,
                password: $manualPassword,
                allowUntrustedTLS: $manualAllowUntrustedTLS,
                onConnect: {
                    manualConnect()
                }
            )
        }
        .alert("Password Storage", isPresented: Binding(
            get: { kvmDeviceManager.credentialStorageError != nil },
            set: { if !$0 { kvmDeviceManager.credentialStorageError = nil } }
        )) {
            Button("OK") { kvmDeviceManager.credentialStorageError = nil }
        } message: {
            Text(kvmDeviceManager.credentialStorageError ?? "")
        }
        .sheet(isPresented: $showingPasswordPrompt) {
            PasswordPromptSheet(
                isPresented: $showingPasswordPrompt,
                password: $pendingPassword,
                onCancel: {
                    pendingPasswordDevice = nil
                    pendingPassword = ""
                },
                onConnect: {
                    if let device = pendingPasswordDevice {
                        OverlookLog.info("Password prompt submitted host=\(device.host) port=\(device.port) passwordLength=\(pendingPassword.count)")
                        connectToDevice(device, password: pendingPassword)
                    }
                    pendingPasswordDevice = nil
                    pendingPassword = ""
                }
            )
        }
        .toolbar {
            ToolbarItemGroup(placement: .automatic) {
                Button {
                    if controlsOpen { controlsOpen = false } else { openControls(.session) }
                } label: {
                    Label("Session Controls", systemImage: "sidebar.right")
                }
                .help("Session Controls (⇧⌘K)")
            }
        }
        .toolbar(isFullscreen && cleanFullscreen ? .hidden : .automatic, for: .windowToolbar)
    }

    private func openControls(_ tab: ControlTab) {
        controlTab = tab
        controlsOpen = true
    }

    private var panelDeviceName: String {
        guard let device = kvmDeviceManager.connectedDevice else { return "Overlook" }
        return device.name == "Manual KVM @ \(device.connectionString)" ? device.connectionString : device.name
    }

    private var controlPanel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "desktopcomputer")
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(PanelTone.blue)
                VStack(alignment: .leading, spacing: 3) {
                    Text(panelDeviceName)
                        .font(.system(size: 15, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    Text(isConnectionBusy ? "Connecting…" : isStreamPaused ? "Paused" : isConnected ? "Connected  ·  \(activeVideoStatus.latency) ms" : "Disconnected")
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(isConnectionBusy || isStreamPaused ? PanelTone.amber : isConnected ? PanelTone.green : PanelTone.muted)
                }
                Spacer(minLength: 4)
                Text("⇧⌘K").font(.system(size: 12)).foregroundStyle(PanelTone.muted)
                Button { controlsOpen = false } label: {
                    Image(systemName: "xmark").frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .accessibilityLabel("Close Controls")
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 20).padding(.vertical, 16)

            HStack(spacing: 2) {
                ForEach(ControlTab.allCases, id: \.self) { tab in
                    Button { controlTab = tab } label: {
                        Text(tab.rawValue)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(tab == controlTab ? Color.primary : PanelTone.muted)
                            .frame(maxWidth: .infinity, minHeight: 28)
                            .background {
                                if tab == controlTab {
                                    RoundedRectangle(cornerRadius: 7)
                                        .fill(PanelTone.selected)
                                        .matchedGeometryEffect(id: "selection", in: tabHighlight)
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(tab == controlTab ? .isSelected : [])
                }
            }
            .animation(reduceMotion || !controlsOpen ? nil : .smooth(duration: 0.24), value: controlTab)
            .padding(3)
            .background(PanelTone.track, in: RoundedRectangle(cornerRadius: 10))
            .padding(.horizontal, 16)
            .padding(.bottom, 4)

            // Keep the settings model mounted across tabs, including Session.
            ZStack(alignment: .top) {
                if controlTab == .session {
                    PanelScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            if isConnected { quickActions }
                            sessionControls
                        }
                    }
                }
                WebUISettingsPanel(
                    canSendShortcuts: isConnected && !isStreamPaused && !isConnectionBusy,
                    isPresented: controlsOpen,
                    isFullscreen: isFullscreen,
                    onToggleFullscreen: {
                        guard let window = windowRef else { return }
                        DispatchQueue.main.async { window.toggleFullScreen(nil) }
                    },
                    tab: controlTab,
                    onReconnect: {
                        openControls(.session)
                        reconnectCurrentSession()
                    }
                )
                .opacity(controlTab == .session ? 0 : 1)
                .allowsHitTesting(controlTab != .session)
                .accessibilityHidden(controlTab == .session)
            }
            .animation(reduceMotion || !controlsOpen ? nil : .easeInOut(duration: 0.16), value: controlTab)
        }
        .font(.system(size: 13))
        .frame(maxWidth: 384, maxHeight: .infinity, alignment: .top)
        .background(PanelTone.surface)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.primary.opacity(0.16)))
        .compositingGroup()
        .shadow(color: .black.opacity(0.16), radius: 10, x: 0, y: 2)
        .padding(20)
    }

    private var quickActions: some View {
        HStack(spacing: 8) {
            Button {
                if webRTCManager.audioEnabled { setAudioOutputMuted(!webRTCManager.audioOutputMuted) }
                else { controlTab = .audio }
            } label: {
                Label(!webRTCManager.audioEnabled ? "Audio…" : webRTCManager.audioOutputMuted ? "Unmute" : "Mute",
                      systemImage: !webRTCManager.audioEnabled || webRTCManager.audioOutputMuted ? "speaker.slash" : "speaker.wave.2")
            }
            .tint(!webRTCManager.audioEnabled || webRTCManager.audioOutputMuted ? PanelTone.amber : PanelTone.blue)
            Button {
                if webRTCManager.micEnabled { setMicrophoneMuted(!webRTCManager.microphoneMuted) }
                else { controlTab = .audio }
            } label: {
                Label(!webRTCManager.micEnabled ? "Mic…" : webRTCManager.microphoneMuted ? "Mic on" : "Mic off",
                      systemImage: !webRTCManager.micEnabled || webRTCManager.microphoneMuted ? "mic.slash" : "mic")
            }
            .tint(!webRTCManager.micEnabled || webRTCManager.microphoneMuted ? PanelTone.amber : PanelTone.blue)
            Button { isStreamPaused ? resumeStream() : pauseStream() } label: {
                Label(isStreamPaused ? "Resume" : "Pause", systemImage: isStreamPaused ? "play" : "pause")
            }
            .disabled(isConnectionBusy)
            Button { panelPaste.toggle() } label: {
                Label("Paste", systemImage: "doc.on.clipboard")
            }
            .popover(isPresented: $panelPaste) { QuickPasteView() }
        }
        .labelStyle(ControlActionLabel())
        .buttonStyle(PanelButtonStyle())
        .tint(PanelTone.blue)
    }

    private var sessionControls: some View {
        ConnectionsPopoverView(
            selectedDevice: $selectedDevice,
            showDetails: $showDetails,
            choosingDevice: $choosingDevice,
            audioActive: webRTCManager.audioEnabled || webRTCManager.micEnabled,
            isConnected: isConnected,
            isScanning: kvmDeviceManager.isScanning,
            devices: kvmDeviceManager.availableDevices,
            videoBackendName: activeVideoBackendKind.displayName,
            signalingModeName: activeVideoBackendKind == .webRTC ? webRTCManager.signalingMode.rawValue : nil,
            nativeHIDReady: webRTCManager.signalingMode == .native ? webRTCManager.isNativeHIDReady : nil,
            videoSize: activeVideoStatus.videoSize,
            inboundVideoKbps: activeVideoStatus.inboundVideoKbps,
            inboundFps: activeVideoStatus.inboundFps,
            inboundVideoPlayoutDelayMs: activeVideoStatus.inboundVideoPlayoutDelayMs,
            inboundVideoJitterMs: activeVideoStatus.inboundVideoJitterMs,
            inboundVideoDecodeMs: activeVideoStatus.inboundVideoDecodeMs,
            inboundVideoPacketsLost: activeVideoStatus.inboundVideoPacketsLost,
            iceCurrentRoundTripTimeMs: activeVideoStatus.iceCurrentRoundTripTimeMs,
            inboundAudioKbps: webRTCManager.inboundAudioKbps,
            inboundAudioPlayoutDelayMs: webRTCManager.inboundAudioPlayoutDelayMs,
            inboundAudioJitterMs: webRTCManager.inboundAudioJitterMs,
            inboundAudioPacketsLost: webRTCManager.inboundAudioPacketsLost,
            audioIceCurrentRoundTripTimeMs: webRTCManager.audioIceCurrentRoundTripTimeMs,
            sessionVideoBytesReceived: activeVideoStatus.sessionVideoBytesReceived,
            sessionAudioBytesReceived: webRTCManager.sessionAudioBytesReceived,
            sessionAudioBytesSent: webRTCManager.sessionAudioBytesSent,
            isConnectionBusy: isConnectionBusy,
            connectionErrorMessage: connectionErrorMessage,
            onReconnect: reconnectCurrentSession,
            onScan: {
                kvmDeviceManager.scanForDevices()
            },
            onManualConnect: {
                showingManualConnect = true
            },
            onToggleConnection: {
                toggleConnection()
            },
            onForgetSelectedDevice: {
                guard let device = selectedDevice else { return }
                guard device.id.hasPrefix("saved-") else { return }
                kvmDeviceManager.forgetDevice(device)
                selectedDevice = nil
            }
        )
    }

    private func connectToDevice(_ device: KVMDevice, password: String? = nil) {
        guard isConnectionBusy == false else { return }

        OverlookLog.info("UI connect requested host=\(device.host) port=\(device.port) id=\(device.id) passwordProvided=\((password?.isEmpty == false))")
        isConnectionBusy = true
        connectionErrorMessage = nil

        Task { @MainActor in
            defer {
                isConnectionBusy = false
            }

            do {
                let connectedDevice = try await kvmDeviceManager.connectToDevice(device, password: password)
                OverlookLog.info("KVM API connect succeeded host=\(connectedDevice.host) port=\(connectedDevice.port)")
                suppressDeviceAutoConnect = true
                selectedDevice = connectedDevice
                isConnected = true
                isStreamPaused = false
                pausedStreamDevice = nil
                choosingDevice = false
                if controlTab == .session { controlsOpen = false }
                DispatchQueue.main.async {
                    suppressDeviceAutoConnect = false
                }

                if let client = kvmDeviceManager.glkvmClient {
                    inputManager.setGLKVMClient(client)
                    inputManager.startFullInputCapture()
                    updateInputCaptureForUIOverlays()
                    try? await client.setHidConnected(true)
                }

#if canImport(WebRTC)
                do {
                    webRTCManager.disconnect()
                    directH264Manager.disconnect()
                    switch activeVideoBackendKind {
                    case .webRTC:
                        try await webRTCManager.connect(to: connectedDevice)
                        OverlookLog.info("WebRTC connect succeeded host=\(connectedDevice.host) port=\(connectedDevice.port)")
                    case .directH264:
                        try await directH264Manager.connect(to: connectedDevice)
                        OverlookLog.info("Direct H.264 connect succeeded host=\(connectedDevice.host) port=\(connectedDevice.port)")
                    }
                } catch {
                    OverlookLog.error("Video backend connect failed backend=\(activeVideoBackendKind.rawValue) host=\(connectedDevice.host) port=\(connectedDevice.port) error=\(OverlookLog.describe(error))")
                    print("Video backend connect failed (API is still connected): \(error)")
                }
#endif
            } catch {
                if let kvmError = error as? KVMError, kvmError == .authenticationFailed {
                    pendingPasswordDevice = device
                    showingPasswordPrompt = true
                } else {
                    OverlookLog.error("UI connect failed host=\(device.host) port=\(device.port) error=\(OverlookLog.describe(error))")
                    print("Failed to connect: \(error)")
                    connectionErrorMessage = connectionFailureMessage(error, device: device)
                    isConnected = false
                }
                return
            }
        }
    }

    private func connectionFailureMessage(_ error: Error, device: KVMDevice) -> String {
        return "Failed to connect to \(device.host):\(device.port): \(connectionErrorDetail(error))"
    }

    private func connectionErrorDetail(_ error: Error) -> String {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain {
            return nsError.localizedDescription
        }

        if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError {
            return "\(nsError.localizedDescription) (\(underlying.localizedDescription))"
        }

        return error.localizedDescription
    }

    private func reconnectCurrentSession() {
        guard !isConnectionBusy else { return }
        guard let device = kvmDeviceManager.connectedDevice ?? deviceForConnection() else {
            connectionErrorMessage = "Select a device before reconnecting."
            return
        }

        let client = kvmDeviceManager.glkvmClient
        isConnectionBusy = true

        Task { @MainActor in
            await restoreHiddenStreamQualityIfNeeded()
            webRTCManager.disconnect()
            directH264Manager.disconnect()
            inputManager.setGLKVMClient(nil)
            inputManager.stopFullInputCapture()
            kvmDeviceManager.disconnectFromDevice()
            isConnected = false
            try? await client?.setHidConnected(false)
            try? await Task.sleep(nanoseconds: 300_000_000)
            isConnectionBusy = false
            connectToDevice(device)
        }
    }

    private func handleVideoBackendPreferenceChanged(oldValue: String, newValue: String) {
        guard oldValue != newValue else { return }
        guard VideoPlaybackBackendKind(rawValue: newValue) != nil else {
            videoBackendRawValue = VideoPlaybackBackendKind.webRTC.rawValue
            return
        }

        OverlookLog.info("Video backend preference changed old=\(oldValue) new=\(newValue)")
        connectionErrorMessage = nil

        guard isConnected else {
            webRTCManager.disconnect()
            directH264Manager.disconnect()
            return
        }

        guard isStreamPaused == false else {
            webRTCManager.disconnect()
            directH264Manager.disconnect()
            return
        }

        reconnectCurrentSession()
    }

    private func setAudioOutputMuted(_ muted: Bool) {
        webRTCManager.setAudioOutputMuted(muted)
    }

    private func setMicrophoneMuted(_ muted: Bool) {
        webRTCManager.setMicrophoneMuted(muted)
    }

    private func manualConnect() {
        let trimmed = manualHostPort.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        var host = trimmed
        var portString = manualPort.trimmingCharacters(in: .whitespacesAndNewlines)

        if let schemeRange = host.range(of: "://") {
            host = String(host[schemeRange.upperBound...])
        }

        if let colonIndex = host.lastIndex(of: ":") {
            let maybeHost = String(host[..<colonIndex])
            let maybePort = String(host[host.index(after: colonIndex)...])
            if !maybeHost.isEmpty, !maybePort.isEmpty {
                host = maybeHost
                portString = maybePort
            }
        }

        let port = Int(portString) ?? 443
        let tlsPolicy: TLSValidationPolicy = manualAllowUntrustedTLS
            ? .allowUntrustedLegacy
            : .systemTrust
        let device = kvmDeviceManager.addManualDevice(
            host: host,
            port: port,
            type: .glinetComet,
            tlsValidationPolicy: tlsPolicy
        )

        suppressDeviceAutoConnect = true
        selectedDevice = device
        DispatchQueue.main.async {
            suppressDeviceAutoConnect = false
        }

        let password = manualPassword
        connectToDevice(device, password: password.isEmpty ? nil : password)
    }

    private func toggleConnection() {
        if isConnected {
            connectionErrorMessage = nil
            isStreamPaused = false
            pausedStreamDevice = nil
            hiddenStreamTask?.cancel()
            hiddenStreamTask = nil

            let client = kvmDeviceManager.glkvmClient
            isConnectionBusy = true
            Task { @MainActor in
                defer { isConnectionBusy = false }
                await restoreHiddenStreamQualityIfNeeded()
                webRTCManager.disconnect()
                directH264Manager.disconnect()
                try? await client?.setHidConnected(false)
                kvmDeviceManager.disconnectFromDevice()
                inputManager.setGLKVMClient(nil)
                inputManager.stopFullInputCapture()
                isConnected = false
                openControls(.session)
            }
        } else if let device = deviceForConnection() {
            connectToDevice(device)
        } else {
            connectionErrorMessage = "Select a device before connecting."
        }
    }

    private func deviceForConnection() -> KVMDevice? {
        if let selectedDevice {
            return selectedDevice
        }
        if kvmDeviceManager.availableDevices.count == 1 {
            return kvmDeviceManager.availableDevices[0]
        }
        return nil
    }

    @MainActor
    private func pauseStream() {
        guard isStreamPaused == false else { return }
        guard let device = kvmDeviceManager.connectedDevice ?? selectedDevice else {
            connectionErrorMessage = "Select a device before pausing the stream."
            return
        }

        hiddenStreamTask?.cancel()
        hiddenStreamTask = nil
        pausedStreamDevice = device
        isStreamPaused = true
        OverlookLog.info("Manual stream pause requested; keeping KVM session active host=\(device.host) port=\(device.port)")

        Task { @MainActor in
            await restoreHiddenStreamQualityIfNeeded()
            webRTCManager.disconnect()
            directH264Manager.disconnect()
            inputManager.stopFullInputCapture()
        }
    }

    @MainActor
    private func resumeStream() {
        guard isStreamPaused else { return }
        guard let device = pausedStreamDevice ?? kvmDeviceManager.connectedDevice ?? selectedDevice else {
            connectionErrorMessage = "Select a device before resuming the stream."
            return
        }

        isConnectionBusy = true
        connectionErrorMessage = nil

        Task { @MainActor in
            defer { isConnectionBusy = false }
            do {
                switch activeVideoBackendKind {
                case .webRTC:
                    try await webRTCManager.connect(to: device)
                case .directH264:
                    try await directH264Manager.connect(to: device)
                }
                if kvmDeviceManager.glkvmClient != nil {
                    inputManager.setGLKVMClient(kvmDeviceManager.glkvmClient)
                    inputManager.startFullInputCapture()
                    updateInputCaptureForUIOverlays()
                }
                isStreamPaused = false
                pausedStreamDevice = nil
                isConnected = true
                scheduleHiddenStreamQualityUpdate()
                OverlookLog.info("Manual stream resume succeeded backend=\(activeVideoBackendKind.rawValue) host=\(device.host) port=\(device.port)")
            } catch {
                connectionErrorMessage = "Failed to resume video stream: \(connectionErrorDetail(error))"
                OverlookLog.error("Manual stream resume failed host=\(device.host) port=\(device.port) error=\(OverlookLog.describe(error))")
            }
        }
    }

    @MainActor
    private func updateWindowStreamVisibility() {
        let window = windowRef ?? NSApp.keyWindow
        let isActuallyVisible = window?.isVisible == true
            && window?.isMiniaturized == false
            && window?.occlusionState.contains(.visible) == true
            && NSApp.isHidden == false

        guard isWindowStreamVisible != isActuallyVisible else { return }
        isWindowStreamVisible = isActuallyVisible
        scheduleHiddenStreamQualityUpdate()
    }

    @MainActor
    private func scheduleHiddenStreamQualityUpdate() {
        hiddenStreamTask?.cancel()
        hiddenStreamTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 500_000_000)

            guard reduceHiddenStreamQuality else {
                await restoreHiddenStreamQualityIfNeeded()
                return
            }

            guard isConnected, isStreamPaused == false, kvmDeviceManager.glkvmClient != nil else {
                await restoreHiddenStreamQualityIfNeeded()
                return
            }

            if isWindowStreamVisible {
                await restoreHiddenStreamQualityIfNeeded()
            } else {
                await reduceHiddenStreamQualityIfNeeded()
            }
        }
    }

    @MainActor
    private func reduceHiddenStreamQualityIfNeeded() async {
        guard hiddenStreamSnapshot == nil else { return }
        guard let client = kvmDeviceManager.glkvmClient else { return }

        do {
            let state = try await client.getStreamerState()
            guard let current = state.params else { return }

            hiddenStreamSnapshot = HiddenStreamSnapshot(
                desiredFps: current.desiredFps,
                quality: current.quality,
                h264Bitrate: current.h264Bitrate,
                h264Gop: current.h264Gop,
                zeroDelay: current.zeroDelay,
                resolution: current.resolution
            )

            var params: [String: String] = [:]
            if let limits = state.limits {
                params["desired_fps"] = String(clamp(5, min: limits.desiredFps.min, max: limits.desiredFps.max))
                if state.features?.h264 != false {
                    params["h264_bitrate"] = String(clamp(350, min: limits.h264Bitrate.min, max: limits.h264Bitrate.max))
                    params["h264_gop"] = String(clamp(30, min: limits.h264Gop.min, max: limits.h264Gop.max))
                }
            } else if current.desiredFps != nil {
                params["desired_fps"] = "5"
            }

            if state.features?.quality != false, current.quality != nil {
                params["quality"] = "20"
            }

            guard params.isEmpty == false else {
                hiddenStreamSnapshot = nil
                return
            }

            try await client.setStreamerParams(params)
            OverlookLog.info("Hidden window stream reduction applied params=\(params)")
        } catch {
            hiddenStreamSnapshot = nil
            OverlookLog.error("Hidden window stream reduction failed error=\(OverlookLog.describe(error))")
        }
    }

    @MainActor
    private func restoreHiddenStreamQualityIfNeeded() async {
        guard let snapshot = hiddenStreamSnapshot else { return }
        hiddenStreamSnapshot = nil
        guard let client = kvmDeviceManager.glkvmClient else { return }

        var params: [String: String] = [:]
        if let desiredFps = snapshot.desiredFps {
            params["desired_fps"] = String(desiredFps)
        }
        if let quality = snapshot.quality {
            params["quality"] = String(quality)
        }
        if let bitrate = snapshot.h264Bitrate {
            params["h264_bitrate"] = String(bitrate)
        }
        if let gop = snapshot.h264Gop {
            params["h264_gop"] = String(gop)
        }
        if let zeroDelay = snapshot.zeroDelay {
            params["zero_delay"] = zeroDelay ? "true" : "false"
        }
        if let resolution = snapshot.resolution?.trimmingCharacters(in: .whitespacesAndNewlines),
           resolution.isEmpty == false {
            params["resolution"] = resolution
        }

        guard params.isEmpty == false else { return }

        do {
            try await client.setStreamerParams(params)
            OverlookLog.info("Hidden window stream settings restored")
        } catch {
            OverlookLog.error("Hidden window stream settings restore failed error=\(OverlookLog.describe(error))")
            connectionErrorMessage = "Failed to restore stream quality after hidden-window reduction: \(connectionErrorDetail(error))"
        }
    }

    private func clamp(_ value: Int, min minValue: Int, max maxValue: Int) -> Int {
        Swift.max(minValue, Swift.min(maxValue, value))
    }
    
    @MainActor
    private func fitWindowToGuest() {
        guard let videoSize = webRTCManager.videoSize,
              videoSize.width > 0,
              videoSize.height > 0 else { return }
        guard let window = windowRef ?? NSApp.keyWindow else { return }

        let currentFrame = window.frame
        let currentLayout = window.contentLayoutRect

        let deltaW = currentFrame.size.width - currentLayout.size.width
        let deltaH = currentFrame.size.height - currentLayout.size.height

        var desiredLayoutW = CGFloat(videoSize.width)
        var desiredLayoutH = CGFloat(videoSize.height)

        if let screen = window.screen ?? NSScreen.main {
            let maxLayoutW = max(100, screen.visibleFrame.size.width - deltaW)
            let maxLayoutH = max(100, screen.visibleFrame.size.height - deltaH)
            let scale = min(1.0, maxLayoutW / desiredLayoutW, maxLayoutH / desiredLayoutH)
            desiredLayoutW = floor(desiredLayoutW * scale)
            desiredLayoutH = floor(desiredLayoutH * scale)
        }

        var newFrame = currentFrame
        newFrame.size = NSSize(width: desiredLayoutW + deltaW, height: desiredLayoutH + deltaH)
        newFrame.origin.y += currentFrame.size.height - newFrame.size.height
        window.setFrame(newFrame, display: true, animate: true)
    }

    @MainActor
    private func updateInputCaptureForUIOverlays() {
        let overlayOpen = controlsOpen || controlsClosing
            || showingManualConnect || showingPasswordPrompt

        if overlayOpen {
            // A reconnect may restart capture while an existing overlay remains
            // open. Always suspend the actual capture, not just the first time.
            pausedCaptureKeyboardWasEnabled = (pausedCaptureKeyboardWasEnabled ?? false)
                || inputManager.isKeyboardCaptureEnabled
            pausedCaptureMouseWasEnabled = (pausedCaptureMouseWasEnabled ?? false)
                || inputManager.isMouseCaptureEnabled
            if inputManager.isKeyboardCaptureEnabled {
                inputManager.stopKeyboardCapture()
            }
            if inputManager.isMouseCaptureEnabled {
                inputManager.stopMouseCapture()
            }
            isInputCapturePausedForUI = true
            return
        }

        guard isInputCapturePausedForUI else { return }

        if isConnected && !isStreamPaused {
            if let wasKeyboard = pausedCaptureKeyboardWasEnabled {
                if wasKeyboard {
                    inputManager.startKeyboardCapture()
                }
            }
            if let wasMouse = pausedCaptureMouseWasEnabled {
                if wasMouse {
                    inputManager.startMouseCapture()
                }
            }
        }

        pausedCaptureKeyboardWasEnabled = nil
        pausedCaptureMouseWasEnabled = nil
        isInputCapturePausedForUI = false
    }
}

private struct WindowReferenceSetter: NSViewRepresentable {
    @Binding var window: NSWindow?

    final class WindowProbe: NSView {
        var attached: ((NSWindow) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window, self.window === window else { return }
                self.attached?(window)
            }
        }
    }

    func makeNSView(context: Context) -> WindowProbe {
        let view = WindowProbe(frame: .zero)
        view.attached = { if window !== $0 { window = $0 } }
        return view
    }

    func updateNSView(_ nsView: WindowProbe, context: Context) {}
}

private struct WindowAspectRatioSetter: NSViewRepresentable {
    let sessionWindow: NSWindow?
    let videoSize: CGSize?

    let protectTopEdge: Bool
    let panelOpen: Bool
    let panelClosing: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSView {
        NSView(frame: .zero)
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let window = sessionWindow, nsView.window === window else { return }

        context.coordinator.protectTopEdge = protectTopEdge
        context.coordinator.panelState = panelOpen ? .open : panelClosing ? .closing : .closed
        if context.coordinator.window !== window && !context.coordinator.didConfigureWindow {
            context.coordinator.didConfigureWindow = true
            let coordinator = context.coordinator
            DispatchQueue.main.async {
                coordinator.didConfigureWindow = false
                guard nsView.window === window else { return }
                if !window.styleMask.contains(.fullScreen) {
                    window.titlebarAppearsTransparent = false
                    window.styleMask.remove(.fullSizeContentView)
                }
                coordinator.attach(to: window)
                coordinator.restoreSavedPlacementIfNeeded(window: window)
            }
        }

        guard let videoSize, videoSize.width > 0, videoSize.height > 0 else {
            if context.coordinator.lastAspect != nil {
                context.coordinator.lastAspect = nil
                context.coordinator.didInitialResizeForAspect = false
                context.coordinator.videoAspect = nil
                window.contentResizeIncrements = NSSize(width: 1, height: 1)
            }
            return
        }

        let aspect = NSSize(width: videoSize.width, height: videoSize.height)
        if let last = context.coordinator.lastAspect {
            let dw = abs(last.width - aspect.width)
            let dh = abs(last.height - aspect.height)
            if dw < 1, dh < 1 {
                return
            }
        }

        context.coordinator.lastAspect = aspect
        context.coordinator.videoAspect = Double(aspect.width / aspect.height)

        guard !window.styleMask.contains(.fullScreen) else { return }
        window.contentAspectRatio = aspect
        if !window.inLiveResize && !context.coordinator.didInitialResizeForAspect {
            context.coordinator.didInitialResizeForAspect = true

            let currentFrame = window.frame
            let currentLayout = window.contentLayoutRect.size
            let deltaH = currentFrame.size.height - currentLayout.height

            if currentLayout.width > 0 {
                let desiredLayoutHeight = currentLayout.width * (aspect.height / aspect.width)
                if desiredLayoutHeight.isFinite, desiredLayoutHeight > 0 {
                    var newFrame = currentFrame
                    newFrame.size.height = desiredLayoutHeight + deltaH
                    DispatchQueue.main.async {
                        guard !window.inLiveResize, !window.styleMask.contains(.fullScreen) else { return }
                        window.setFrame(newFrame, display: true)
                    }
                }
            }
        }
    }

    final class Coordinator: NSObject {
        var lastAspect: NSSize?
        var didInitialResizeForAspect: Bool = false
        var didConfigureWindow: Bool = false

        weak var window: NSWindow?
        weak var forwardedDelegate: NSWindowDelegate?
        var videoAspect: Double?

        private var storedWindowedTitlebarAppearsTransparent: Bool?
        private var storedWindowedStyleMaskHadFullSizeContentView: Bool?
        private var storedWindowedTitleVisibility: NSWindow.TitleVisibility?
        private var storedWindowedToolbarIsVisible: Bool?
        private var didRestoreSavedPlacement = false
        private var isClosingFromFullscreen = false

        private static let frameDefaultsKey = "overlook.window.frame"
        private static let screenIDDefaultsKey = "overlook.window.screenID"
        private static let fullscreenDefaultsKey = "overlook.window.fullscreen"

        var protectTopEdge = false {
            didSet {
                if oldValue != protectTopEdge { updatePresentation() }
            }
        }
        enum PanelState { case closed, open, closing }
        var panelState: PanelState = .closed {
            didSet {
                // Check both ends of dismissal, including instant Reduce Motion changes.
                if oldValue != panelState { schedulePresentationUpdate() }
            }
        }
        private var fullscreenReady = false
        private var previousPresentation: NSApplication.PresentationOptions?

        // The menu and Dock policy is process-wide. Own it only while the
        // connected session is key, outside native fullscreen transitions.
        // AppKit sets the native rollover policy as it finishes entering a
        // Space. Apply our override on the next turn, after that write.
        @objc func schedulePresentationUpdate(_ notification: Notification? = nil) {
            DispatchQueue.main.async { [weak self] in self?.updatePresentation() }
        }

        private func updatePresentation() {
            guard protectTopEdge, fullscreenReady, NSApp.isActive,
                  window?.isKeyWindow == true else {
                restorePresentation()
                return
            }
            // AppKit can change the rollover policy while the panel takes focus.
            // Keep the original snapshot for exit, even if we repair it again.
            let current = NSApp.presentationOptions
            if previousPresentation == nil { previousPresentation = current }
            var options = current
            options.subtract([.autoHideMenuBar, .autoHideDock, .autoHideToolbar])
            options.formUnion([.hideMenuBar, .hideDock])
            if options != current { NSApp.presentationOptions = options }
        }

        @objc private func restorePresentation(_ notification: Notification? = nil) {
            guard let previousPresentation else { return }
            self.previousPresentation = nil
            NSApp.presentationOptions = previousPresentation
        }

        func attach(to window: NSWindow) {
            if self.window === window {
                return
            }

            detach()
            self.window = window
            forwardedDelegate = window.delegate
            window.delegate = self
            let center = NotificationCenter.default
            center.addObserver(self, selector: #selector(schedulePresentationUpdate), name: NSWindow.didBecomeKeyNotification, object: window)
            center.addObserver(self, selector: #selector(restorePresentation), name: NSWindow.didResignKeyNotification, object: window)
            center.addObserver(self, selector: #selector(schedulePresentationUpdate), name: NSApplication.didBecomeActiveNotification, object: NSApp)
            center.addObserver(self, selector: #selector(restorePresentation), name: NSApplication.willResignActiveNotification, object: NSApp)
            fullscreenReady = window.styleMask.contains(.fullScreen)
            schedulePresentationUpdate()

            if storedWindowedTitlebarAppearsTransparent == nil {
                storedWindowedTitlebarAppearsTransparent = window.titlebarAppearsTransparent
                storedWindowedStyleMaskHadFullSizeContentView = window.styleMask.contains(.fullSizeContentView)
                storedWindowedTitleVisibility = window.titleVisibility
                storedWindowedToolbarIsVisible = window.toolbar?.isVisible
            }
        }

        func restoreSavedPlacementIfNeeded(window: NSWindow) {
            guard didRestoreSavedPlacement == false else { return }
            didRestoreSavedPlacement = true

            guard !window.styleMask.contains(.fullScreen) else { return }
            // Frame restoration can synchronously save a windowed placement.
            let restoreFullscreen = UserDefaults.standard.bool(forKey: Self.fullscreenDefaultsKey)
            window.setFrameAutosaveName("OverlookMainWindow")

            if let savedFrame = Self.savedFrame() {
                let screen = Self.savedScreen() ?? window.screen ?? NSScreen.main
                let restoredFrame = Self.constrainedFrame(savedFrame, on: screen)
                window.setFrame(restoredFrame, display: true, animate: false)
                didInitialResizeForAspect = true
            }

            guard restoreFullscreen else { return }

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                guard window.isVisible, window.styleMask.contains(.fullScreen) == false else { return }
                window.toggleFullScreen(nil)
            }
        }

        func detach() {
            NotificationCenter.default.removeObserver(self)
            fullscreenReady = false
            restorePresentation()
            if let window, window.delegate === self {
                window.delegate = forwardedDelegate
            }
            self.window = nil
            forwardedDelegate = nil
        }

        deinit {
            detach()
        }

        private func applyFullscreenChrome(window: NSWindow) {
            window.titlebarAppearsTransparent = false
            window.titleVisibility = .visible
            window.styleMask.insert(.fullSizeContentView)
            window.toolbar?.isVisible = !UserDefaults.standard.bool(forKey: "overlook.cleanFullscreen")
            if #available(macOS 11.0, *) {
                window.titlebarSeparatorStyle = .automatic
            }
        }

        private func restoreWindowedChrome(window: NSWindow) {
            if let stored = storedWindowedTitlebarAppearsTransparent {
                window.titlebarAppearsTransparent = stored
            }
            if let hadFullSize = storedWindowedStyleMaskHadFullSizeContentView {
                if hadFullSize {
                    window.styleMask.insert(.fullSizeContentView)
                } else {
                    window.styleMask.remove(.fullSizeContentView)
                }
            }
            if let stored = storedWindowedTitleVisibility {
                window.titleVisibility = stored
            }
            if let stored = storedWindowedToolbarIsVisible {
                window.toolbar?.isVisible = stored
            }
            if #available(macOS 11.0, *) {
                window.titlebarSeparatorStyle = .automatic
            }
        }

        private func savePlacement(window: NSWindow, fullscreen: Bool? = nil) {
            guard !window.inLiveResize else { return }
            let isFullscreen = fullscreen ?? window.styleMask.contains(.fullScreen)
            UserDefaults.standard.set(isFullscreen, forKey: Self.fullscreenDefaultsKey)

            if let screenID = Self.screenID(window.screen) {
                UserDefaults.standard.set(screenID, forKey: Self.screenIDDefaultsKey)
            }

            guard isFullscreen == false else { return }

            UserDefaults.standard.set(NSStringFromRect(window.frame), forKey: Self.frameDefaultsKey)
        }

        private static func savedFrame() -> NSRect? {
            guard let string = UserDefaults.standard.string(forKey: frameDefaultsKey) else { return nil }
            let frame = NSRectFromString(string)
            guard frame.width > 0, frame.height > 0 else { return nil }
            return frame
        }

        private static func savedScreen() -> NSScreen? {
            guard UserDefaults.standard.object(forKey: screenIDDefaultsKey) != nil else { return nil }
            let savedID = UserDefaults.standard.integer(forKey: screenIDDefaultsKey)
            return NSScreen.screens.first { screenID($0) == savedID }
        }

        private static func screenID(_ screen: NSScreen?) -> Int? {
            let key = NSDeviceDescriptionKey("NSScreenNumber")
            return (screen?.deviceDescription[key] as? NSNumber)?.intValue
        }

        private static func constrainedFrame(_ frame: NSRect, on screen: NSScreen?) -> NSRect {
            guard let screen else { return frame }

            let visible = screen.visibleFrame
            let width = min(max(frame.width, 640), visible.width)
            let height = min(max(frame.height, 420), visible.height)
            let x = min(max(frame.minX, visible.minX), visible.maxX - width)
            let y = min(max(frame.minY, visible.minY), visible.maxY - height)

            return NSRect(x: x, y: y, width: width, height: height)
        }

        private func adjustFrameToVideoAspect(window: NSWindow) {
            guard let aspect = videoAspect, aspect.isFinite, aspect > 0 else { return }

            let currentFrame = window.frame
            let currentLayout = window.contentLayoutRect.size

            let deltaH = currentFrame.size.height - currentLayout.height

            guard currentLayout.width > 0 else { return }

            let desiredLayoutH = currentLayout.width / aspect
            guard desiredLayoutH.isFinite, desiredLayoutH > 0 else { return }

            var newFrame = currentFrame
            newFrame.size.height = desiredLayoutH + deltaH
            newFrame.origin.y += currentFrame.size.height - newFrame.size.height
            window.setFrame(newFrame, display: true, animate: false)
        }
    }
}

extension WindowAspectRatioSetter.Coordinator: NSWindowDelegate {
    func window(_ window: NSWindow, willUseFullScreenPresentationOptions proposedOptions: NSApplication.PresentationOptions = []) -> NSApplication.PresentationOptions {
        var options = proposedOptions
        options.insert(.autoHideToolbar)
        return options
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        isClosingFromFullscreen = sender.styleMask.contains(.fullScreen)
        if isClosingFromFullscreen {
            savePlacement(window: sender, fullscreen: true)
        }

        if let forwardedDelegate,
           forwardedDelegate.responds(to: #selector(NSWindowDelegate.windowShouldClose(_:))) {
            return forwardedDelegate.windowShouldClose?(sender) ?? true
        }

        return true
    }

    func windowDidMove(_ notification: Notification) {
        if let window = notification.object as? NSWindow {
            savePlacement(window: window)
        }
        forwardedDelegate?.windowDidMove?(notification)
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        if let window = notification.object as? NSWindow {
            savePlacement(window: window)
        }
        forwardedDelegate?.windowDidEndLiveResize?(notification)
    }

    func windowDidResize(_ notification: Notification) {
        if let window = notification.object as? NSWindow {
            savePlacement(window: window)
        }
        forwardedDelegate?.windowDidResize?(notification)
    }

    func windowWillClose(_ notification: Notification) {
        fullscreenReady = false
        restorePresentation()
        if let window = notification.object as? NSWindow {
            savePlacement(window: window, fullscreen: isClosingFromFullscreen ? true : nil)
        }
        forwardedDelegate?.windowWillClose?(notification)
    }

    func windowWillEnterFullScreen(_ notification: Notification) {
        if let window = notification.object as? NSWindow {
            savePlacement(window: window, fullscreen: false)
            // Clear ratio constraints with a valid resize increment. A zero
            // ratio can produce a non-finite frame on AppKit fullscreen exit.
            if lastAspect != nil {
                window.contentResizeIncrements = NSSize(width: 1, height: 1)
            }
        }
        forwardedDelegate?.windowWillEnterFullScreen?(notification)
    }

    func windowDidEnterFullScreen(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else {
            forwardedDelegate?.windowDidEnterFullScreen?(notification)
            return
        }
        savePlacement(window: window, fullscreen: true)
        applyFullscreenChrome(window: window)
        fullscreenReady = true
        schedulePresentationUpdate()
        forwardedDelegate?.windowDidEnterFullScreen?(notification)
    }

    func windowWillExitFullScreen(_ notification: Notification) {
        fullscreenReady = false
        restorePresentation()
        if let window = notification.object as? NSWindow {
            if let stored = storedWindowedToolbarIsVisible { window.toolbar?.isVisible = stored }
            savePlacement(window: window, fullscreen: isClosingFromFullscreen ? true : false)
        }
        forwardedDelegate?.windowWillExitFullScreen?(notification)
    }

    func windowDidExitFullScreen(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else {
            forwardedDelegate?.windowDidExitFullScreen?(notification)
            return
        }
        restoreWindowedChrome(window: window)
        if let lastAspect { window.contentAspectRatio = lastAspect }
        savePlacement(window: window, fullscreen: isClosingFromFullscreen ? true : false)

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            guard self.isClosingFromFullscreen == false else { return }
            self.adjustFrameToVideoAspect(window: window)
            self.savePlacement(window: window, fullscreen: false)
        }

        forwardedDelegate?.windowDidExitFullScreen?(notification)
    }
}

private struct WindowTitleSetter: NSViewRepresentable {
    let title: String

    func makeNSView(context: Context) -> NSView {
        NSView(frame: .zero)
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let window = nsView.window, !window.inLiveResize, window.title != title else { return }
        window.title = title
    }
}

private struct FloatingControlsButton: View {
    let open: () -> Void
    @AppStorage("overlook.controlX") private var x = 1.0
    @AppStorage("overlook.controlY") private var y = 0.5
    @GestureState private var translation = CGSize.zero
    @State private var hovered = false

    var body: some View {
        GeometryReader { geometry in
            let width = max(1, geometry.size.width - 56)
            let height = max(1, geometry.size.height - 56)
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 16, weight: .semibold))
                .frame(width: 36, height: 36)
                .background(.regularMaterial, in: Circle())
                .contentShape(Circle())
                .opacity(hovered || translation != .zero ? 1 : 0.42)
                .onHover { hovered = $0 }
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .updating($translation) { value, state, _ in state = value.translation }
                    .onEnded { value in
                        if hypot(value.translation.width, value.translation.height) < 4 {
                            open()
                        } else {
                            x = min(1, max(0, x + value.translation.width / width))
                            y = min(1, max(0, y + value.translation.height / height))
                        }
                    })
                .position(x: 28 + min(width, max(0, x * width + translation.width)),
                          y: 28 + min(height, max(0, y * height + translation.height)))
                .help("Session Controls (⇧⌘K) · Drag to move")
                .accessibilityLabel("Session Controls")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { open() }
        }
    }
}

enum PanelTone {
    private static func adaptive(_ light: Int, _ dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(rgb >> 16) / 255,
                           green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }

    static let surface = adaptive(0xF9FAFC, 0x292E38)
    static let track = adaptive(0xDEDFE1, 0x202124)
    static let selected = adaptive(0xF5F5F6, 0x505054)
    static let tile = adaptive(0xE9EEF6, 0x363D49)
    static let muted = adaptive(0x505F73, 0xB3BDCF)
    static let blue = adaptive(0x125DBA, 0x8CC5FF)
    static let green = adaptive(0x007451, 0x67E2B4)
    static let amber = adaptive(0xA1490A, 0xFFC691)
    static let switchOff = adaptive(0x949EAC, 0x606C80)
}

private struct PanelButtonStyle: ButtonStyle {
    var primary = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(maxWidth: .infinity, minHeight: 38)
            .foregroundStyle(primary ? Color.white : Color.primary)
            .background(primary ? Color(red: 0.13, green: 0.42, blue: 0.84) : PanelTone.tile,
                        in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
            .opacity(!enabled ? 0.48 : configuration.isPressed ? 0.7 : 1)
    }
}

private struct ControlActionLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 7) {
            configuration.icon.font(.system(size: 18, weight: .medium)).foregroundStyle(.tint).frame(height: 22)
            configuration.title.font(.system(size: 12, weight: .medium))
        }
        .frame(maxWidth: .infinity, minHeight: 64)
    }
}

struct ConnectionsPopoverView: View {
    @Binding var selectedDevice: KVMDevice?
    @Binding var showDetails: Bool
    @Binding var choosingDevice: Bool
    let audioActive: Bool

    let isConnected: Bool
    let isScanning: Bool
    let devices: [KVMDevice]
    let videoBackendName: String
    let signalingModeName: String?
    let nativeHIDReady: Bool?

    let videoSize: CGSize?
    let inboundVideoKbps: Int?
    let inboundFps: Double?
    let inboundVideoPlayoutDelayMs: Int?
    let inboundVideoJitterMs: Int?
    let inboundVideoDecodeMs: Int?
    let inboundVideoPacketsLost: Int?
    let iceCurrentRoundTripTimeMs: Int?

    let inboundAudioKbps: Int?
    let inboundAudioPlayoutDelayMs: Int?
    let inboundAudioJitterMs: Int?
    let inboundAudioPacketsLost: Int?
    let audioIceCurrentRoundTripTimeMs: Int?
    let sessionVideoBytesReceived: Int64?
    let sessionAudioBytesReceived: Int64?
    let sessionAudioBytesSent: Int64?
    let isConnectionBusy: Bool
    let connectionErrorMessage: String?

    let onReconnect: () -> Void
    let onScan: () -> Void
    let onManualConnect: () -> Void
    let onToggleConnection: () -> Void
    let onForgetSelectedDevice: () -> Void

    var body: some View {
        let resolutionText: String = {
            guard let videoSize, videoSize.width > 0, videoSize.height > 0 else { return "—" }
            return "\(Int(videoSize.width)) × \(Int(videoSize.height))"
        }()

        let kbpsText = inboundVideoKbps.map { "\($0) kbps" } ?? "— kbps"
        let fpsText = inboundFps.map { "\(Int($0.rounded())) fps" } ?? "— fps"
        let isDirectBackend = videoBackendName == VideoPlaybackBackendKind.directH264.displayName
        let playoutLabel = isDirectBackend ? "Frame age" : "Playout"
        let jitterLabel = isDirectBackend ? "Queue" : "Jitter"
        let lossLabel = isDirectBackend ? "Pending" : "Lost"
        let rttLabel = isDirectBackend ? "RTT" : "ICE RTT"
        let playoutDelayText = inboundVideoPlayoutDelayMs.map { "\($0) ms" } ?? "—"
        let jitterText = inboundVideoJitterMs.map { "\($0) ms" } ?? "—"
        let decodeText = inboundVideoDecodeMs.map { "\($0) ms" } ?? "—"
        let lossText = inboundVideoPacketsLost.map { String($0) } ?? "—"
        let rttText = iceCurrentRoundTripTimeMs.map { "\($0) ms" } ?? "—"

        let audioKbpsText = inboundAudioKbps.map { "\($0) kbps" } ?? "— kbps"
        let audioPlayoutDelayText = inboundAudioPlayoutDelayMs.map { "\($0) ms" } ?? "—"
        let audioJitterText = inboundAudioJitterMs.map { "\($0) ms" } ?? "—"
        let audioLossText = inboundAudioPacketsLost.map { String($0) } ?? "—"
        let audioRttText = audioIceCurrentRoundTripTimeMs.map { "\($0) ms" } ?? "—"
        let downstreamBytes = [sessionVideoBytesReceived, sessionAudioBytesReceived].compactMap { $0 }.reduce(Int64(0), +)
        let upstreamBytes = sessionAudioBytesSent ?? 0
        let hasTrafficStats = sessionVideoBytesReceived != nil || sessionAudioBytesReceived != nil || sessionAudioBytesSent != nil
        let totalTrafficText = hasTrafficStats ? Self.formatBytes(downstreamBytes + upstreamBytes) : "—"
        let trafficDetailText = hasTrafficStats
            ? "Down \(Self.formatBytes(downstreamBytes)) · Up \(Self.formatBytes(upstreamBytes))"
            : "Down — · Up —"

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(isConnected ? "Connection" : "Connect to a device")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                if isConnected {
                    Button(choosingDevice ? "Done" : "Change device…") { choosingDevice.toggle() }
                        .buttonStyle(.plain).foregroundStyle(PanelTone.blue)
                }
            }
            if !isConnected || choosingDevice {
                PanelPicker("Device", selection: $selectedDevice) {
                    Text("Select Device").tag(nil as KVMDevice?)
                    ForEach(devices) { device in
                        Text(device.name).tag(device as KVMDevice?)
                    }
                }
                .frame(maxWidth: .infinity)
                HStack {
                    Button("Scan", action: onScan).disabled(isScanning)
                    Button("Manual Connect…", action: onManualConnect)
                    Button("Forget", action: onForgetSelectedDevice)
                        .disabled(isConnected || selectedDevice?.id.hasPrefix("saved-") != true)
                    if isScanning { ProgressView().controlSize(.small) }
                }
                if isConnected {
                    Text("Disconnect before switching to a saved device.").foregroundStyle(PanelTone.muted)
                }
            }
            if let message = connectionErrorMessage, !message.isEmpty {
                Text(message).foregroundStyle(PanelTone.amber).fixedSize(horizontal: false, vertical: true)
            }
            if isConnected {
                VStack(spacing: 0) {
                    metric("Protocol", signalingModeName.map { $0 == "native" ? "Native WebRTC" : "Janus WebRTC" } ?? videoBackendName)
                    metric("Video", "\(resolutionText)  ·  \(fpsText)")
                    metric("Bitrate", kbpsText)
                    if audioActive || inboundAudioKbps != nil { metric("Audio", audioKbpsText) }
                    metric("Traffic", totalTrafficText)
                }
                DisclosureGroup(isExpanded: $showDetails) {
                    VStack(spacing: 0) {
                        if let nativeHIDReady {
                            metric("HID channel", nativeHIDReady ? "Ready" : "Connecting", color: nativeHIDReady ? PanelTone.green : PanelTone.amber)
                        }
                        metric(playoutLabel, playoutDelayText)
                        metric(jitterLabel, jitterText)
                        metric("Decode", decodeText)
                        metric(lossLabel, lossText, color: (inboundVideoPacketsLost ?? 0) > 0 ? PanelTone.amber : .primary)
                        metric(rttLabel, rttText)
                        metric("Transfer", trafficDetailText)
                        if audioActive || inboundAudioKbps != nil || inboundAudioJitterMs != nil || inboundAudioPacketsLost != nil || audioIceCurrentRoundTripTimeMs != nil {
                            metric("Audio playout", audioPlayoutDelayText)
                            metric("Audio jitter", audioJitterText)
                            metric("Audio lost", audioLossText)
                            metric("Audio ICE RTT", audioRttText)
                        }
                    }
                    .padding(.top, 6)
                } label: {
                    Text("Detailed statistics").fontWeight(.medium).foregroundStyle(PanelTone.blue)
                }
                .tint(PanelTone.blue)
            }
            HStack(spacing: 10) {
                if isConnected {
                    Button("Reconnect", action: onReconnect).buttonStyle(PanelButtonStyle(primary: true))
                }
                Button(action: onToggleConnection) {
                    if isConnectionBusy { ProgressView().controlSize(.small) }
                    else { Text(isConnected ? "Disconnect" : "Connect") }
                }
                .buttonStyle(PanelButtonStyle(primary: !isConnected))
                .disabled(!isConnected && selectedDevice == nil && devices.count != 1)
            }
            .font(.system(size: 14, weight: .medium))
            .disabled(isConnectionBusy)
            .padding(.top, 4)
        }
        .monospacedDigit()
    }

    private func metric(_ label: String, _ value: String, color: Color = .primary) -> some View {
        HStack(spacing: 8) {
            Text(label).foregroundStyle(PanelTone.muted)
            Spacer(minLength: 0)
            Text(value).foregroundStyle(color).multilineTextAlignment(.trailing)
        }
        .frame(minHeight: 32)
        .overlay(alignment: .bottom) { Divider().opacity(0.65) }
    }

    private static func formatBytes(_ bytes: Int64) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var value = Double(max(0, bytes))
        var unitIndex = 0
        while value >= 1024, unitIndex < units.count - 1 {
            value /= 1024
            unitIndex += 1
        }

        if unitIndex == 0 {
            return "\(Int(value)) \(units[unitIndex])"
        }
        if value < 10 {
            return String(format: "%.1f %@", value, units[unitIndex])
        }
        return String(format: "%.0f %@", value, units[unitIndex])
    }
}

#Preview {
    ContentView()
        .environmentObject(WebRTCManager())
        .environmentObject(DirectH264Manager())
        .environmentObject(InputManager())
        .environmentObject(OCRManager())
        .environmentObject(KVMDeviceManager())
}
