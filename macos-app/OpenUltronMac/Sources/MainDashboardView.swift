import SwiftUI

enum MainTab: String, CaseIterable, Identifiable {
    case command = "Centro de Mando"
    case pilot = "Pilot y Control Mac"
    case permissions = "Permisos macOS"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .command: return "waveform.badge.mic"
        case .pilot: return "macwindow.on.rectangle"
        case .permissions: return "checkmark.shield.fill"
        }
    }
}

struct MainDashboardView: View {
    @ObservedObject var manager: UltronAppManager
    // Stored State values (not the @State macro) so the app also builds with the
    // Command Line Tools alone, which do not ship the SwiftUI macro plugin.
    private var selectedTabState = State(wrappedValue: MainTab.command)
    private var selectedTab: MainTab {
        get { selectedTabState.wrappedValue }
        nonmutating set { selectedTabState.wrappedValue = newValue }
    }
    private var inputTextState = State(wrappedValue: "")
    private var inputText: String {
        get { inputTextState.wrappedValue }
        nonmutating set { inputTextState.wrappedValue = newValue }
    }

    var body: some View {
        NavigationSplitView {
            VStack(alignment: .leading, spacing: 14) {
                // Brand header
                HStack(spacing: 12) {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Color(red: 0.93, green: 0.18, blue: 0.25), Color(red: 0.14, green: 0.68, blue: 0.92)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 40, height: 40)
                        .overlay(
                            Image(systemName: "cpu.fill")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(.white)
                        )
                    VStack(alignment: .leading, spacing: 2) {
                        Text("OpenUltron Mac")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                        Text(manager.telemetry.chipName)
                            .font(.system(size: 13))
                            .foregroundStyle(Color.white.opacity(0.68))
                            .lineLimit(1)
                    }
                }
                .padding(.bottom, 6)

                // Navigation buttons
                ForEach(MainTab.allCases) { tab in
                    Button {
                        selectedTab = tab
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: tab.icon)
                                .font(.system(size: 15, weight: .semibold))
                            Text(tab.rawValue)
                                .font(.system(size: 14, weight: .semibold))
                            Spacer()
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .foregroundStyle(selectedTab == tab ? .white : Color.white.opacity(0.75))
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(selectedTab == tab ? Color(red: 0.16, green: 0.44, blue: 0.86) : Color.clear)
                        )
                    }
                    .buttonStyle(.plain)
                }

                Divider().overlay(Color.white.opacity(0.12))

                // Engine selector
                VStack(alignment: .leading, spacing: 8) {
                    Text("Motor de IA")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.72))
                    Picker("Motor", selection: $manager.selectedEngine) {
                        ForEach(ModelEngineOption.allCases) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    Text(manager.selectedEngine.subtitle)
                        .font(.system(size: 13))
                        .foregroundStyle(Color.white.opacity(0.65))
                }

                Spacer()

                // Orb & Backend quick controls
                VStack(spacing: 10) {
                    Button {
                        manager.toggleOrbVisibility()
                    } label: {
                        Label(manager.orbVisible ? "Ocultar Esfera Flotante" : "Mostrar Esfera Flotante", systemImage: "circle.hexagongrid.fill")
                            .font(.system(size: 14, weight: .medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        if manager.backendRunning {
                            manager.stopBackend()
                        } else {
                            manager.startBackend()
                        }
                    } label: {
                        Label(manager.backendRunning ? "Detener Backend" : "Iniciar Backend Local", systemImage: manager.backendRunning ? "stop.fill" : "play.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(manager.backendRunning ? Color(red: 0.88, green: 0.24, blue: 0.28) : Color(red: 0.12, green: 0.74, blue: 0.45))

                    HStack(spacing: 6) {
                        Circle()
                            .fill(manager.backendRunning ? Color(red: 0.12, green: 0.82, blue: 0.48) : Color(red: 0.94, green: 0.34, blue: 0.30))
                            .frame(width: 9, height: 9)
                        Text(manager.backendStatusText)
                            .font(.system(size: 13))
                            .foregroundStyle(Color.white.opacity(0.75))
                            .lineLimit(1)
                        Spacer()
                    }
                }
            }
            .padding(16)
            .frame(minWidth: 240)
            .background(Color(red: 0.08, green: 0.10, blue: 0.15))
        } detail: {
            ZStack {
                Color(red: 0.07, green: 0.09, blue: 0.13).ignoresSafeArea()
                switch selectedTab {
                case .command:
                    commandCenterView
                case .pilot:
                    PilotControlView(manager: manager)
                case .permissions:
                    PermissionsAssistantView(manager: manager)
                }
            }
        }
        .preferredColorScheme(.dark)
        .frame(minWidth: 980, minHeight: 680)
    }

    private var commandCenterView: some View {
        VStack(spacing: 16) {
            // Live Animated Needle Gauges Strip
            HStack(spacing: 14) {
                NeedleGaugeView(
                    title: "CPU Mac",
                    value: manager.telemetry.cpuPercent,
                    maxValue: 100,
                    unit: "%",
                    subtitle: manager.telemetry.chipName
                )
                NeedleGaugeView(
                    title: "Memoria RAM",
                    value: manager.telemetry.ramPercent,
                    maxValue: 100,
                    unit: "%",
                    subtitle: String(format: "%.1f / %.0f GB", manager.telemetry.ramUsedGB, manager.telemetry.ramTotalGB)
                )
                NeedleGaugeView(
                    title: "Latencia IA",
                    value: min(manager.telemetry.latencyMs, 5000),
                    maxValue: 5000,
                    unit: " ms",
                    subtitle: manager.telemetry.activeModel
                )
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)

            // Chat transcript
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(manager.messages) { msg in
                            HStack {
                                if msg.role == "user" { Spacer(minLength: 60) }
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(msg.role == "user" ? "Tú" : (msg.role == "assistant" ? "Ultron" : "Sistema"))
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(msg.role == "user" ? Color(red: 0.56, green: 0.84, blue: 1.0) : Color(red: 0.98, green: 0.56, blue: 0.58))
                                    Text(msg.text)
                                        .font(.system(size: 14))
                                        .lineSpacing(4)
                                        .foregroundStyle(.white)
                                        .textSelection(.enabled)
                                }
                                .padding(14)
                                .background(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(msg.role == "user" ? Color(red: 0.14, green: 0.34, blue: 0.62) : Color(red: 0.12, green: 0.15, blue: 0.22))
                                )
                                if msg.role != "user" { Spacer(minLength: 60) }
                            }
                            .id(msg.id)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
                }
                .onChange(of: manager.messages.count) { _ in
                    if let last = manager.messages.last {
                        withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
            }

            // Voice & Text Composer
            HStack(spacing: 12) {
                Button {
                    manager.toggleVoiceListening()
                } label: {
                    Image(systemName: manager.isListeningMic ? "mic.fill" : "mic")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 42, height: 42)
                        .background(Circle().fill(manager.isListeningMic ? Color(red: 0.93, green: 0.18, blue: 0.25) : Color(red: 0.14, green: 0.52, blue: 0.86)))
                }
                .buttonStyle(.plain)
                .help("Hablar con Ultron")

                TextField("Escribe o dicta un comando para tu Mac (ej. 'Abre Safari y pon Modo Oscuro')...", text: inputTextState.projectedValue)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 14))
                    .onSubmit {
                        let txt = inputText
                        inputText = ""
                        manager.sendMessage(txt)
                    }

                Toggle("Voz", isOn: $manager.voiceReplyEnabled)
                    .font(.system(size: 14, weight: .medium))
                    .toggleStyle(.switch)

                Button("Enviar") {
                    let txt = inputText
                    inputText = ""
                    manager.sendMessage(txt)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(red: 0.14, green: 0.56, blue: 0.94))
            }
            .padding(16)
            .background(Color(red: 0.10, green: 0.12, blue: 0.18))
        }
    }
}
