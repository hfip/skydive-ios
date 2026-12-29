import CellUse
import CellUseRuntime
import Combine
import DeviceHubClient
import DeviceHubCore
import Foundation
import UIKit

/// Parallel Muse session. ChatGPT/GlideLive stays untouched.
@MainActor @Observable
final class MuseSession {
    let bridge = MuseBridge()
    private(set) var active = false
    private(set) var message = "Muse is idle."
    private(set) var lastCommand = ""
    private(set) var lastReply = ""
    @ObservationIgnored private weak var model: ProbeModel?
    @ObservationIgnored private let launcher = PairedLauncher()
    @ObservationIgnored private let voice = MuseVoiceCapture()
    @ObservationIgnored private var voiceTask: Task<Void, Never>?
    @ObservationIgnored private var healthWidth = 390
    @ObservationIgnored private var healthHeight = 844
    @ObservationIgnored private var bridgeWatch: AnyCancellable?
    private var linkEpoch = 0

    var paired: Bool { _ = linkEpoch; return bridge.paired }
    var connected: Bool { _ = linkEpoch; return bridge.connected }
    var linkStatus: String { _ = linkEpoch; return bridge.status }

    init() {
        bridge.onInvoke = { [weak self] command, params in
            guard let self else { return ["ok": false, "error": "session closed"] }
            return await self.handle(command, params)
        }
        bridgeWatch = bridge.objectWillChange.sink { [weak self] _ in
            self?.linkEpoch += 1
        }
    }

    func connectLink() {
        bridge.connect()
        message = bridge.status
    }

    func start(_ model: ProbeModel) async {
        guard !active else { return }
        self.model = model
        message = "Connecting phone control…"
        do {
            try await model.restorePhone()
            guard model.canArmControlDemo, model.session != nil, model.latestFrame != nil else {
                throw GlideError("Connect this iPhone in portrait first.")
            }
            active = true
            bridge.connect()
            message = "Waiting for Muse…"
            startVoiceLoop()
        } catch {
            active = false
            message = error.localizedDescription
            if !model.closing { await model.stop() }
        }
    }

    func stop() {
        voiceTask?.cancel()
        voiceTask = nil
        _ = voice.stop()
        launcher.cancelLaunch()
        bridge.disconnect()
        active = false
        message = "Muse session stopped."
        if let model, !model.closing {
            Task { await model.stop() }
        }
        model = nil
    }

    private func startVoiceLoop() {
        voiceTask?.cancel()
        voiceTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled && self.active {
                guard self.bridge.connected else {
                    try? await Task.sleep(for: .milliseconds(400))
                    continue
                }
                do {
                    try self.voice.start()
                    try await Task.sleep(for: .seconds(4))
                    let pcm = self.voice.stop()
                    guard pcm.count > 1600 else { continue }
                    self.message = "Sending voice to Muse…"
                    let outcome = await self.bridge.voiceTurn(pcm16k: pcm, onHeard: { heard in
                        self.message = heard
                    }, onReply: { reply in
                        self.lastReply = reply
                        self.message = reply
                    })
                    if case .failed(let error) = outcome { self.message = error }
                } catch {
                    self.message = "Microphone unavailable for Muse."
                    try? await Task.sleep(for: .seconds(2))
                }
            }
        }
    }

    private func handle(_ command: String, _ params: [String: Any]) async -> [String: Any] {
        lastCommand = command
        message = MuseActivity.verb(for: command) ?? command
        switch command {
        case "device.guide":
            return ["ok": true, "payload": ["format": "markdown", "guide": MuseBridge.deviceGuide]]
        case "device.health":
            return ["ok": true, "payload": healthPayload()]
        case "phone.screen", "camera.capture":
            return await screenPayload(includeImage: MuseCommand.bool(params["include_image"]) ?? (command == "camera.capture"),
                                       upload: MuseCommand.bool(params["upload"]) ?? true,
                                       quality: MuseCommand.number(params["quality"]) ?? 0.65,
                                       ocr: command != "camera.capture")
        case "phone.tap":
            return await tap(params)
        case "phone.swipe":
            return await swipe(params)
        case "phone.type":
            return await type(params)
        case "phone.key":
            return await key(params)
        case "phone.home":
            return await home()
        case "phone.back":
            return await back()
        case "phone.open":
            return await openApp(params)
        default:
            return ["ok": false, "error": "unsupported command \(command)"]
        }
    }

    private func healthPayload() -> [String: Any] {
        let frame = model?.latestFrame
        if let image = frame?.image {
            healthWidth = image.width
            healthHeight = image.height
        }
        return [
            "ready": active && (model?.inputReady ?? false) && frame != nil,
            "muse_connected": bridge.connected,
            "muse_paired": bridge.paired,
            "input_ready": model?.inputReady ?? false,
            "width": healthWidth,
            "height": healthHeight,
            "control": "skydive",
            "hid_board": false
        ]
    }

    private func currentFrame() -> (image: CGImage, width: Int, height: Int)? {
        guard let image = model?.latestFrame?.image else { return nil }
        healthWidth = image.width
        healthHeight = image.height
        return (image, image.width, image.height)
    }

    private func screenPayload(includeImage: Bool, upload: Bool, quality: Double, ocr: Bool) async -> [String: Any] {
        guard let frame = currentFrame() else {
            return ["ok": false, "error": "no fresh Skydive frame"]
        }
        var payload: [String: Any] = [
            "width": frame.width,
            "height": frame.height
        ]
        if ocr {
            let hits = await MuseOCR.recognize(frame.image)
            payload["texts"] = MuseOCR.payload(hits, width: frame.width, height: frame.height)
        }
        if includeImage || upload, let jpeg = MuseOCR.jpeg(from: frame.image, quality: quality) {
            if includeImage { payload["data_base64"] = jpeg.base64EncodedString() }
            if upload {
                payload["uploaded"] = await bridge.uploadFile(path: "gadget-data/iphone-screen.jpg", data: jpeg)
            }
        }
        return ["ok": true, "payload": payload]
    }

    private func requireControl() throws -> (ProbeModel, DeviceSession, CGImage) {
        guard active, let model, let session = model.session, model.inputReady,
              let image = model.latestFrame?.image else {
            throw GlideError("Skydive phone control is not ready.")
        }
        healthWidth = image.width
        healthHeight = image.height
        return (model, session, image)
    }

    private func deliver(_ action: PhoneAction, session: DeviceSession, image: CGImage) async throws {
        try await PhoneInputDelivery.deliver(action, settleVertical: true, contextIsValid: {
            self.active && self.model?.session?.id == session.id && self.model?.inputReady == true
        }, send: { event in
            try await session.command(CellUseRuntime.nativeCommand(event, width: image.width, height: image.height))
        })
    }

    private func afterAction() async -> [String: Any] {
        try? await Task.sleep(for: .milliseconds(450))
        let screen = await screenPayload(includeImage: false, upload: false, quality: 0.65, ocr: true)
        return screen["payload"] as? [String: Any] ?? [:]
    }

    private func resolveTap(_ params: [String: Any], image: CGImage) async throws -> (Double, Double) {
        if let label = MuseCommand.string(params["label"]) {
            let hits = await MuseOCR.recognize(image)
            let index = MuseCommand.int(params["index"]) ?? 0
            guard let hit = MuseLabelMatch.find(label, in: hits, index: index) else {
                throw GlideError("label not found on screen: \(label)")
            }
            return (hit.x, hit.y)
        }
        guard let point = MuseCoordinates.point(params: params, width: Double(image.width), height: Double(image.height)) else {
            throw GlideError("phone.tap requires x and y, or label")
        }
        return point
    }

    private func tap(_ params: [String: Any]) async -> [String: Any] {
        do {
            let (_, session, image) = try requireControl()
            let point = try await resolveTap(params, image: image)
            try await deliver(.tap(x: point.0, y: point.1), session: session, image: image)
            if MuseCommand.bool(params["double"]) == true {
                try await Task.sleep(for: .milliseconds(90))
                try await deliver(.tap(x: point.0, y: point.1), session: session, image: image)
            }
            var payload = await afterAction()
            payload["tapped_x"] = Int((point.0 * Double(image.width)).rounded())
            payload["tapped_y"] = Int((point.1 * Double(image.height)).rounded())
            return ["ok": true, "payload": payload]
        } catch {
            return ["ok": false, "error": error.localizedDescription]
        }
    }

    private func swipe(_ params: [String: Any]) async -> [String: Any] {
        do {
            let (_, session, image) = try requireControl()
            guard let ends = MuseSwipe.endpoints(params: params, width: Double(image.width), height: Double(image.height)) else {
                throw GlideError("phone.swipe needs a direction or from/to points")
            }
            try await deliver(.swipe(fromX: ends.fromX, fromY: ends.fromY, toX: ends.toX, toY: ends.toY, duration: 0.35),
                              session: session, image: image)
            return ["ok": true, "payload": await afterAction()]
        } catch {
            return ["ok": false, "error": error.localizedDescription]
        }
    }

    private func type(_ params: [String: Any]) async -> [String: Any] {
        do {
            let (_, session, image) = try requireControl()
            if params["label"] != nil || (params["x"] != nil && params["y"] != nil) {
                let point = try await resolveTap(params, image: image)
                try await deliver(.tap(x: point.0, y: point.1), session: session, image: image)
                try await Task.sleep(for: .milliseconds(250))
            }
            guard let text = params["text"] as? String, !text.isEmpty else {
                throw GlideError("phone.type requires non-empty text")
            }
            var method = "hid"
            switch MuseTyping.route(for: text) {
            case .ascii:
                for chunk in MuseTyping.asciiChunks(text) {
                    try await deliver(.typeText(chunk), session: session, image: image)
                }
            case .paste:
                method = "paste"
                UIPasteboard.general.string = text
                try await session.command(.keyTap(.character("v"), modifiers: .command))
            }
            if MuseCommand.bool(params["enter"]) == true {
                try await session.command(.keyTap(.return, modifiers: []))
            }
            var payload = await afterAction()
            payload["method"] = method
            payload["committed"] = false
            return ["ok": true, "payload": payload]
        } catch {
            return ["ok": false, "error": error.localizedDescription]
        }
    }

    private func key(_ params: [String: Any]) async -> [String: Any] {
        do {
            let (_, session, _) = try requireControl()
            let raw = (MuseCommand.string(params["key"]) ?? "").lowercased()
            switch raw {
            case "enter", "return":
                try await session.command(.keyTap(.return, modifiers: []))
            case "backspace", "delete":
                try await session.command(.keyTap(.delete, modifiers: []))
            case "escape":
                try await session.command(.keyTap(.escape, modifiers: []))
            case "cmd+v", "command+v", "paste":
                try await session.command(.keyTap(.character("v"), modifiers: .command))
            case "home":
                try await session.command(.buttonTap(.home))
            default:
                throw GlideError("unsupported key \(raw)")
            }
            return ["ok": true, "payload": await afterAction()]
        } catch {
            return ["ok": false, "error": error.localizedDescription]
        }
    }

    private func home() async -> [String: Any] {
        do {
            let (_, session, _) = try requireControl()
            try await session.command(.buttonTap(.home))
            return ["ok": true, "payload": await afterAction()]
        } catch {
            return ["ok": false, "error": error.localizedDescription]
        }
    }

    private func back() async -> [String: Any] {
        do {
            let (_, session, image) = try requireControl()
            try await deliver(.swipe(fromX: 0.02, fromY: 0.50, toX: 0.55, toY: 0.50, duration: 0.30),
                              session: session, image: image)
            return ["ok": true, "payload": await afterAction()]
        } catch {
            return ["ok": false, "error": error.localizedDescription]
        }
    }

    private func openApp(_ params: [String: Any]) async -> [String: Any] {
        do {
            let (_, session, image) = try requireControl()
            guard let name = MuseCommand.string(params["name"]) else {
                throw GlideError("phone.open requires app name")
            }
            if let launch = quickLaunch(named: name) {
                let (opened, _) = try await launcher.openApp(launch) {
                    self.active && self.model?.session?.id == session.id
                }
                if opened {
                    return ["ok": true, "payload": await afterAction()]
                }
            }
            try await session.command(.buttonTap(.home))
            try await Task.sleep(for: .milliseconds(400))
            try await deliver(.swipe(fromX: 0.50, fromY: 0.30, toX: 0.50, toY: 0.77, duration: 0.30),
                              session: session, image: image)
            try await Task.sleep(for: .milliseconds(350))
            if MuseTyping.route(for: name) == .ascii {
                for chunk in MuseTyping.asciiChunks(name) {
                    try await deliver(.typeText(chunk), session: session, image: image)
                }
            } else {
                UIPasteboard.general.string = name
                try await session.command(.keyTap(.character("v"), modifiers: .command))
            }
            try await Task.sleep(for: .milliseconds(700))
            if let latest = model?.latestFrame?.image {
                let hits = await MuseOCR.recognize(latest)
                if let hit = MuseLabelMatch.find(name, in: hits) {
                    try await deliver(.tap(x: hit.x, y: hit.y), session: session, image: latest)
                }
            }
            return ["ok": true, "payload": await afterAction()]
        } catch {
            return ["ok": false, "error": error.localizedDescription]
        }
    }

    private func quickLaunch(named name: String) -> QuickLaunch? {
        switch name.lowercased() {
        case "clock", "clocks": return .clock
        case "spotify": return .spotify
        case "maps", "apple maps": return .maps
        default: return nil
        }
    }
}

enum MuseActivity {
    static func verb(for command: String) -> String? {
        switch command {
        case "phone.screen", "camera.capture": "Checking the screen"
        case "phone.tap": "Tap"
        case "phone.type": "Typing"
        case "phone.swipe": "Swipe"
        case "phone.open": "Opening an app"
        case "phone.key": "Key press"
        case "phone.home": "Home"
        case "phone.back": "Back"
        default: command.hasPrefix("phone.") ? "Working" : nil
        }
    }
}
