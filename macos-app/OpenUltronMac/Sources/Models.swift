import Foundation
import SwiftUI

enum UltronOrbState: String, CaseIterable {
    case idle = "Inactivo"
    case listening = "Escuchando \"Ultron\""
    case thinking = "Pensando"
    case speaking = "Hablando"
    case pilotActive = "Pilot activo"

    var primaryColor: Color {
        switch self {
        case .idle: return Color(red: 0.14, green: 0.68, blue: 0.92)
        case .listening: return Color(red: 0.08, green: 0.85, blue: 0.68)
        case .thinking: return Color(red: 0.98, green: 0.68, blue: 0.14)
        case .speaking: return Color(red: 0.93, green: 0.18, blue: 0.25)
        case .pilotActive: return Color(red: 0.64, green: 0.28, blue: 0.96)
        }
    }

    var secondaryColor: Color {
        switch self {
        case .idle: return Color(red: 0.09, green: 0.24, blue: 0.45)
        case .listening: return Color(red: 0.06, green: 0.42, blue: 0.52)
        case .thinking: return Color(red: 0.72, green: 0.30, blue: 0.08)
        case .speaking: return Color(red: 0.55, green: 0.07, blue: 0.14)
        case .pilotActive: return Color(red: 0.93, green: 0.18, blue: 0.36)
        }
    }

    var iconName: String {
        switch self {
        case .idle: return "waveform.circle.fill"
        case .listening: return "mic.fill"
        case .thinking: return "cpu.fill"
        case .speaking: return "speaker.wave.3.fill"
        case .pilotActive: return "cursorarrow.motionlines.click"
        }
    }
}

enum ModelEngineOption: String, CaseIterable, Identifiable {
    case ollamaLocal = "Ollama Local (Gratis)"
    case nvidiaNIM = "NVIDIA NIM (Gratis)"
    case openRouter = "OpenRouter"

    var id: String { rawValue }

    var subtitle: String {
        switch self {
        case .ollamaLocal: return "100% privado en tu Mac Apple Silicon"
        case .nvidiaNIM: return "Nube gratuita con API key NVIDIA"
        case .openRouter: return "Enrutador multi-modelo"
        }
    }

    var badgeColor: Color {
        switch self {
        case .ollamaLocal: return Color(red: 0.12, green: 0.74, blue: 0.45)
        case .nvidiaNIM: return Color(red: 0.46, green: 0.76, blue: 0.12)
        case .openRouter: return Color(red: 0.22, green: 0.56, blue: 0.96)
        }
    }
}

struct ChatEntry: Identifiable, Equatable {
    let id = UUID()
    let role: String // "user" | "assistant" | "system"
    var text: String
    let timestamp: Date
}

struct PendingApproval: Identifiable, Equatable {
    let id: String
    let summary: String
    let action: String
    let tool: String
    let args: [String: String]
}

struct TelemetrySnapshot: Equatable {
    var cpuPercent: Double = 0
    var ramUsedGB: Double = 0
    var ramTotalGB: Double = 16
    var latencyMs: Double = 0
    var activeModel: String = "ollama/local"
    var chipName: String = "Apple Silicon"
    var batteryPercent: Int? = nil
    var uptimeSeconds: Int = 0

    var ramPercent: Double {
        guard ramTotalGB > 0 else { return 0 }
        return min(100, max(0, (ramUsedGB / ramTotalGB) * 100.0))
    }
}

struct MacPermissionStatus: Equatable {
    var accessibility: Bool = false
    var screenRecording: Bool = false
    var microphone: Bool = false
    var automationChecked: Bool = false
    var fullDiskNoteShown: Bool = true
}
