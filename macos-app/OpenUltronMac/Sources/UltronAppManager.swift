import AVFoundation
import AppKit
import ApplicationServices
import Combine
import CoreGraphics
import Foundation
import Speech
import SwiftUI

@MainActor
final class UltronAppManager: ObservableObject {
    @Published var backendRunning: Bool = false
    @Published var backendStatusText: String = "Detenido"
    @Published var serverURL: String = "http://127.0.0.1:8000"
    @Published var selectedEngine: ModelEngineOption = .ollamaLocal
    @Published var orbState: UltronOrbState = .idle
    @Published var pilotEnabled: Bool = false
    @Published var orbVisible: Bool = true
    @Published var voiceReplyEnabled: Bool = true
    @Published var isListeningMic: Bool = false
    @Published var repoPath: String = ""

    @Published var telemetry = TelemetrySnapshot()
    @Published var permissions = MacPermissionStatus()
    @Published var messages: [ChatEntry] = [
        ChatEntry(
            role: "assistant",
            text: "Listo en tu Mac. Inicia el motor local o haz clic en la esfera flotante para hablarle a Ultron.",
            timestamp: Date()
        )
    ]
    @Published var pendingApprovals: [PendingApproval] = []
    @Published var lastActionFeedback: String = ""

    private var backendProcess: Process?
    private var pollTimer: Timer?
    private let speechSynthesizer = AVSpeechSynthesizer()
    private var audioEngine: AVAudioEngine?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "es-ES"))
    private let conversationId = "macos-native-main"

    var orbController: FloatingOrbWindowController?

    init() {
        self.repoPath = Self.detectRepoPath()
        refreshPermissions()
        startPolling()
    }

    static func detectRepoPath() -> String {
        let envPath = ProcessInfo.processInfo.environment["OPENULTRON_ROOT"] ?? ""
        if !envPath.isEmpty && FileManager.default.fileExists(atPath: envPath) {
            return envPath
        }
        let candidates = [
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("OpenUltron-Mac").path,
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop/OpenUltron-Mac").path,
            "/workspace/OpenUltron-Mac",
        ]
        for path in candidates where FileManager.default.fileExists(atPath: path) {
            return path
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("OpenUltron-Mac").path
    }

    // MARK: - Backend Process Control

    func startBackend() {
        guard !backendRunning else { return }
        let venvPy = URL(fileURLWithPath: repoPath).appendingPathComponent(".venv/bin/python").path
        let executable = FileManager.default.fileExists(atPath: venvPy) ? venvPy : "/usr/bin/env"
        let args = FileManager.default.fileExists(atPath: venvPy)
            ? ["-m", "uvicorn", "ultron.server.app:app", "--host", "127.0.0.1", "--port", "8000"]
            : ["python3", "-m", "uvicorn", "ultron.server.app:app", "--host", "127.0.0.1", "--port", "8000"]

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = args
        proc.currentDirectoryURL = URL(fileURLWithPath: repoPath)

        var env = ProcessInfo.processInfo.environment
        env["PYTHONPATH"] = URL(fileURLWithPath: repoPath).appendingPathComponent("src").path
        switch selectedEngine {
        case .ollamaLocal:
            env["ULTRON_PROVIDER"] = "ollama"
        case .nvidiaNIM:
            env["ULTRON_PROVIDER"] = "nvidia"
        case .openRouter:
            env["ULTRON_PROVIDER"] = "openrouter"
        }
        proc.environment = env

        proc.terminationHandler = { [weak self] _ in
            Task { @MainActor in
                self?.backendRunning = false
                self?.backendStatusText = "Detenido"
            }
        }

        do {
            try proc.run()
            backendProcess = proc
            backendRunning = true
            backendStatusText = "Iniciando servidor local..."
            Task {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                await fetchStats()
            }
        } catch {
            backendStatusText = "Error al iniciar: \(error.localizedDescription)"
        }
    }

    func stopBackend() {
        backendProcess?.terminate()
        backendProcess = nil
        backendRunning = false
        backendStatusText = "Detenido"
        orbState = .idle
    }

    // MARK: - Live Polling (Telemetry + Approvals)

    private func startPolling() {
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                await self?.fetchStats()
                await self?.fetchPendingApprovals()
            }
        }
        Task {
            await fetchStats()
        }
    }

    func fetchStats() async {
        guard let url = URL(string: "\(serverURL)/v1/ultron/stats") else { return }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return }
            backendRunning = true
            backendStatusText = "En línea (127.0.0.1:8000)"

            if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
                var snap = telemetry
                snap.cpuPercent = (json["cpu"] as? Double) ?? snap.cpuPercent
                snap.ramUsedGB = (json["ram_used"] as? Double) ?? snap.ramUsedGB
                snap.ramTotalGB = (json["ram_total"] as? Double) ?? snap.ramTotalGB
                if let ms = json["reply_ms"] as? Double {
                    snap.latencyMs = ms
                } else if let msInt = json["reply_ms"] as? Int {
                    snap.latencyMs = Double(msInt)
                }
                snap.activeModel = (json["model"] as? String) ?? snap.activeModel
                snap.chipName = (json["chip"] as? String) ?? snap.chipName
                snap.batteryPercent = json["battery_pct"] as? Int
                snap.uptimeSeconds = (json["uptime_s"] as? Int) ?? snap.uptimeSeconds
                telemetry = snap
            }
        } catch {
            if backendProcess == nil {
                backendRunning = false
                backendStatusText = "Desconectado"
            }
        }
    }

    func fetchPendingApprovals() async {
        guard backendRunning, let url = URL(string: "\(serverURL)/v1/approvals/pending") else { return }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return }
            if let list = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                let serverItems = list.compactMap { item -> PendingApproval? in
                    guard let id = item["id"] as? String else { return nil }
                    let summary = (item["description"] as? String) ?? (item["summary"] as? String) ?? "Acción pendiente de confirmación"
                    return PendingApproval(id: id, summary: summary, action: "server_approval", tool: "approval", args: [:])
                }
                // Keep local macOS action confirmations + merge server items
                let localOnly = pendingApprovals.filter { $0.action != "server_approval" }
                pendingApprovals = localOnly + serverItems
            }
        } catch {
            // Silently ignore when endpoint is unavailable
        }
    }

    // MARK: - Chat & Voice

    func sendMessage(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        messages.append(ChatEntry(role: "user", text: trimmed, timestamp: Date()))
        orbState = .thinking
        let startTime = Date()

        Task {
            guard let url = URL(string: "\(serverURL)/v1/ultron/reply") else { return }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")

            let historyPayload = messages.suffix(12).map { ["role": $0.role, "content": $0.text] }
            let payload: [String: Any] = [
                "conversation_id": conversationId,
                "messages": historyPayload,
                "spoken": voiceReplyEnabled,
            ]
            req.httpBody = try? JSONSerialization.data(withJSONObject: payload)

            do {
                let (data, response) = try await URLSession.shared.data(for: req)
                let elapsed = Date().timeIntervalSince(startTime) * 1000.0
                telemetry.latencyMs = elapsed

                guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                      let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let replyText = json["text"] as? String else {
                    messages.append(ChatEntry(role: "system", text: "No pude conectar con el backend local en \(serverURL). Inicia el servidor primero.", timestamp: Date()))
                    orbState = pilotEnabled ? .pilotActive : .idle
                    return
                }

                messages.append(ChatEntry(role: "assistant", text: replyText, timestamp: Date()))
                if voiceReplyEnabled {
                    speakText(replyText)
                } else {
                    orbState = pilotEnabled ? .pilotActive : .idle
                }
            } catch {
                messages.append(ChatEntry(role: "system", text: "Backend sin conexión: \(error.localizedDescription)", timestamp: Date()))
                orbState = pilotEnabled ? .pilotActive : .idle
            }
        }
    }

    func speakText(_ text: String) {
        orbState = .speaking
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "es-MX") ?? AVSpeechSynthesisVoice(language: "es-ES")
        utterance.rate = 0.50
        utterance.pitchMultiplier = 0.90
        speechSynthesizer.stopSpeaking(at: .immediate)
        speechSynthesizer.speak(utterance)
        Task {
            let approxSeconds = max(1.5, min(14.0, Double(text.count) / 14.0))
            try? await Task.sleep(nanoseconds: UInt64(approxSeconds * 1_000_000_000))
            if orbState == .speaking {
                orbState = pilotEnabled ? .pilotActive : .idle
            }
        }
    }

    func toggleVoiceListening() {
        if isListeningMic {
            stopVoiceListening()
        } else {
            startVoiceListening()
        }
    }

    private func startVoiceListening() {
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            Task { @MainActor in
                guard let self else { return }
                guard status == .authorized else {
                    self.lastActionFeedback = "Activa el permiso de Micrófono y Reconocimiento de Voz en Configuración del Sistema."
                    return
                }
                self.beginAudioCapture()
            }
        }
    }

    private func beginAudioCapture() {
        stopVoiceListening()
        let engine = AVAudioEngine()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true

        let inputNode = engine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }

        do {
            engine.prepare()
            try engine.start()
            self.audioEngine = engine
            self.recognitionRequest = request
            self.isListeningMic = true
            self.orbState = .listening

            self.recognitionTask = speechRecognizer?.recognitionTask(with: request) { [weak self] result, error in
                Task { @MainActor in
                    guard let self else { return }
                    if let result, result.isFinal {
                        let heard = result.bestTranscription.formattedString
                        self.stopVoiceListening()
                        self.sendMessage(heard)
                    } else if error != nil {
                        self.stopVoiceListening()
                    }
                }
            }
        } catch {
            lastActionFeedback = "Error de micrófono: \(error.localizedDescription)"
            stopVoiceListening()
        }
    }

    func stopVoiceListening() {
        audioEngine?.stop()
        audioEngine?.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        audioEngine = nil
        recognitionRequest = nil
        recognitionTask = nil
        isListeningMic = false
        if orbState == .listening {
            orbState = pilotEnabled ? .pilotActive : .idle
        }
    }

    // MARK: - Pilot & Full-Mac Control Actions

    func togglePilot(_ on: Bool) {
        pilotEnabled = on
        orbState = on ? .pilotActive : .idle
        Task {
            guard let url = URL(string: "\(serverURL)/v1/ultron/pilot?on=\(on ? "true" : "false")") else { return }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            if let (data, _) = try? await URLSession.shared.data(for: req),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let say = json["say"] as? String {
                lastActionFeedback = say
            }
        }
    }

    func runMacAction(tool: String, args: [String: Any], confirmed: Bool = false, actionName: String? = nil) {
        Task {
            guard let url = URL(string: "\(serverURL)/v1/ultron/macos/action") else { return }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            var body: [String: Any] = ["tool": tool, "args": args, "confirmed": confirmed]
            if let actionName { body["action"] = actionName }
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)

            do {
                let (data, _) = try await URLSession.shared.data(for: req)
                if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    if let confirmDict = json["result"] as? [String: Any],
                       let confirmText = confirmDict["confirm"] as? String,
                       let act = confirmDict["action"] as? String {
                        let strArgs = (confirmDict["args"] as? [String: Any])?.mapValues { "\($0)" } ?? [:]
                        let approval = PendingApproval(
                            id: UUID().uuidString,
                            summary: confirmText,
                            action: act,
                            tool: tool,
                            args: strArgs
                        )
                        pendingApprovals.insert(approval, at: 0)
                        lastActionFeedback = "Esperando confirmación de seguridad..."
                    } else if let text = json["result"] as? String {
                        lastActionFeedback = text
                    }
                }
            } catch {
                lastActionFeedback = "Inicia el servidor local para ejecutar acciones del sistema."
            }
        }
    }

    func approve(_ item: PendingApproval) {
        pendingApprovals.removeAll { $0.id == item.id }
        if item.action == "server_approval" {
            Task {
                guard let url = URL(string: "\(serverURL)/v1/approvals/\(item.id)/approve") else { return }
                var req = URLRequest(url: url)
                req.httpMethod = "POST"
                _ = try? await URLSession.shared.data(for: req)
                lastActionFeedback = "Acción aprobada."
            }
        } else {
            runMacAction(tool: item.tool, args: item.args, confirmed: true, actionName: item.action)
        }
    }

    func deny(_ item: PendingApproval) {
        pendingApprovals.removeAll { $0.id == item.id }
        if item.action == "server_approval" {
            Task {
                guard let url = URL(string: "\(serverURL)/v1/approvals/\(item.id)/deny") else { return }
                var req = URLRequest(url: url)
                req.httpMethod = "POST"
                _ = try? await URLSession.shared.data(for: req)
            }
        }
        lastActionFeedback = "Acción cancelada por seguridad."
    }

    // MARK: - macOS Permissions Assistant

    func refreshPermissions() {
        let ax = AXIsProcessTrusted()
        let screen = CGPreflightScreenCaptureAccess()
        let mic = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        permissions = MacPermissionStatus(
            accessibility: ax,
            screenRecording: screen,
            microphone: mic,
            automationChecked: permissions.automationChecked,
            fullDiskNoteShown: true
        )
    }

    func openPrivacyPane(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }

    func toggleOrbVisibility() {
        orbVisible.toggle()
        if orbVisible {
            orbController?.show()
        } else {
            orbController?.hide()
        }
    }
}
