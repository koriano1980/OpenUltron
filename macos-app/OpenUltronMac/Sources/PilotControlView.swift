import SwiftUI

struct PilotControlView: View {
    @ObservedObject var manager: UltronAppManager
    // Stored State values (not the @State macro) so the app also builds with the
    // Command Line Tools alone, which do not ship the SwiftUI macro plugin.
    private var shortcutNameState = State(wrappedValue: "")
    private var shortcutName: String {
        get { shortcutNameState.wrappedValue }
        nonmutating set { shortcutNameState.wrappedValue = newValue }
    }
    private var volumeLevelState = State(wrappedValue: 60.0)
    private var volumeLevel: Double {
        get { volumeLevelState.wrappedValue }
        nonmutating set { volumeLevelState.wrappedValue = newValue }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // Header card for Pilot Mode
                HStack(spacing: 16) {
                    Image(systemName: manager.pilotEnabled ? "cursorarrow.motionlines.click" : "hand.raised.fill")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(manager.pilotEnabled ? Color(red: 0.64, green: 0.28, blue: 0.96) : Color(red: 0.14, green: 0.68, blue: 0.92))
                        .frame(width: 52, height: 52)
                        .background(Circle().fill(Color.white.opacity(0.08)))

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Modo Pilot — Control Total de tu Mac")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                        Text("Controla mouse, teclado, ventanas, apps, sistema, Finder y Atajos. Presiona Esc dos veces para detenerlo al instante.")
                            .font(.system(size: 14))
                            .foregroundStyle(Color.white.opacity(0.78))
                    }

                    Spacer()

                    Toggle("", isOn: Binding(
                        get: { manager.pilotEnabled },
                        set: { manager.togglePilot($0) }
                    ))
                    .toggleStyle(.switch)
                    .labelsHidden()
                }
                .padding(18)
                .background(cardBackground(accent: manager.pilotEnabled ? Color(red: 0.64, green: 0.28, blue: 0.96) : Color(red: 0.14, green: 0.68, blue: 0.92)))

                // Pending Safety Confirmations
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label("Confirmaciones de Seguridad (Pilot)", systemImage: "shield.lefthalf.filled")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                        Spacer()
                        Text("\(manager.pendingApprovals.count) pendientes")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(manager.pendingApprovals.isEmpty ? Color(red: 0.12, green: 0.78, blue: 0.48) : Color(red: 0.98, green: 0.68, blue: 0.16))
                    }

                    if manager.pendingApprovals.isEmpty {
                        Text("No hay acciones riesgosas esperando confirmación. Toda acción destructiva (apagar Wi-Fi, reposo, comandos shell o clics críticos) pedirá tu aprobación aquí.")
                            .font(.system(size: 14))
                            .foregroundStyle(Color.white.opacity(0.70))
                    } else {
                        ForEach(manager.pendingApprovals) { item in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.summary)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(.white)
                                    Text("Acción: \(item.action)")
                                        .font(.system(size: 13))
                                        .foregroundStyle(Color.white.opacity(0.65))
                                }
                                Spacer()
                                Button("Cancelar") {
                                    manager.deny(item)
                                }
                                .buttonStyle(.bordered)
                                Button("Aprobar") {
                                    manager.approve(item)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(Color(red: 0.12, green: 0.74, blue: 0.45))
                            }
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.06)))
                        }
                    }
                }
                .padding(18)
                .background(cardBackground(accent: Color(red: 0.98, green: 0.68, blue: 0.16)))

                // Quick Full-Machine Controls Grid
                VStack(alignment: .leading, spacing: 14) {
                    Text("Control Directo del Sistema macOS")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 168), spacing: 12)], spacing: 12) {
                        actionButton("Modo Oscuro", icon: "moon.stars.fill", color: Color(red: 0.42, green: 0.45, blue: 0.95)) {
                            manager.runMacAction(tool: "mac_system", args: ["setting": "dark_mode"])
                        }
                        actionButton("Silenciar Audio", icon: "speaker.slash.fill", color: Color(red: 0.93, green: 0.30, blue: 0.32)) {
                            manager.runMacAction(tool: "mac_system", args: ["setting": "mute"])
                        }
                        actionButton("No Molestar", icon: "bell.slash.fill", color: Color(red: 0.64, green: 0.32, blue: 0.92)) {
                            manager.runMacAction(tool: "mac_system", args: ["setting": "dnd", "enabled": true])
                        }
                        actionButton("Bloquear Mac", icon: "lock.fill", color: Color(red: 0.98, green: 0.64, blue: 0.16)) {
                            manager.runMacAction(tool: "mac_system", args: ["setting": "lock"])
                        }
                        actionButton("Apagar Wi-Fi", icon: "wifi.slash", color: Color(red: 0.85, green: 0.24, blue: 0.30)) {
                            manager.runMacAction(tool: "mac_system", args: ["setting": "wifi", "enabled": false])
                        }
                        actionButton("Reposo Mac", icon: "powersleep", color: Color(red: 0.20, green: 0.60, blue: 0.92)) {
                            manager.runMacAction(tool: "mac_system", args: ["setting": "sleep"])
                        }
                    }

                    // Volume slider
                    HStack(spacing: 12) {
                        Image(systemName: "speaker.wave.2.fill")
                            .foregroundStyle(Color(red: 0.14, green: 0.68, blue: 0.92))
                        Text("Volumen: \(Int(volumeLevel))%")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.white)
                            .frame(width: 115, alignment: .leading)
                        Slider(value: volumeLevelState.projectedValue, in: 0...100, step: 5)
                        Button("Aplicar") {
                            manager.runMacAction(tool: "mac_system", args: ["setting": "volume", "level": Int(volumeLevel)])
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(.top, 4)
                }
                .padding(18)
                .background(cardBackground(accent: Color(red: 0.14, green: 0.68, blue: 0.92)))

                // Window management + Shortcuts
                VStack(alignment: .leading, spacing: 14) {
                    Text("Ventanas y Atajos de macOS")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)

                    HStack(spacing: 10) {
                        Button("Mitad Izquierda") {
                            manager.runMacAction(tool: "mac_window", args: ["action": "left_half"])
                        }
                        .buttonStyle(.bordered)
                        Button("Mitad Derecha") {
                            manager.runMacAction(tool: "mac_window", args: ["action": "right_half"])
                        }
                        .buttonStyle(.bordered)
                        Button("Maximizar") {
                            manager.runMacAction(tool: "mac_window", args: ["action": "maximize"])
                        }
                        .buttonStyle(.bordered)
                        Button("Centrar") {
                            manager.runMacAction(tool: "mac_window", args: ["action": "center"])
                        }
                        .buttonStyle(.bordered)
                    }

                    HStack(spacing: 10) {
                        TextField("Nombre del Atajo de macOS (ej. Modo Trabajo)", text: shortcutNameState.projectedValue)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 14))
                        Button("Ejecutar Atajo") {
                            guard !shortcutName.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                            manager.runMacAction(tool: "mac_shortcut", args: ["action": "run", "name": shortcutName])
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color(red: 0.12, green: 0.74, blue: 0.45))
                    }

                    if !manager.lastActionFeedback.isEmpty {
                        Text("Resultado: \(manager.lastActionFeedback)")
                            .font(.system(size: 14))
                            .foregroundStyle(Color(red: 0.12, green: 0.85, blue: 0.65))
                    }
                }
                .padding(18)
                .background(cardBackground(accent: Color(red: 0.12, green: 0.74, blue: 0.45)))
            }
            .padding(20)
        }
    }

    private func actionButton(_ title: String, icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(RoundedRectangle(cornerRadius: 8).fill(color))
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white.opacity(0.07))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(color.opacity(0.4), lineWidth: 1))
            )
        }
        .buttonStyle(.plain)
    }

    private func cardBackground(accent: Color) -> some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(Color(red: 0.11, green: 0.14, blue: 0.20))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(accent.opacity(0.32), lineWidth: 1.2)
            )
    }
}
