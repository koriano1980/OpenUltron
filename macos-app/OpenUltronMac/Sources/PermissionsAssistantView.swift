import SwiftUI

struct PermissionsAssistantView: View {
    @ObservedObject var manager: UltronAppManager

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Asistente de Permisos de macOS")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                        Text("Otorga estos permisos una sola vez para que OpenUltron controle toda tu Mac sin bloqueos.")
                            .font(.system(size: 14))
                            .foregroundStyle(Color.white.opacity(0.76))
                    }
                    Spacer()
                    Button("Actualizar Estado") {
                        manager.refreshPermissions()
                    }
                    .buttonStyle(.borderedProminent)
                }

                permissionRow(
                    title: "Accesibilidad (Control de Mouse, Teclado y Ventanas)",
                    detail: "Necesario para Modo Pilot, Quartz CGEvent, mover/redimensionar ventanas y hacer clic en apps.",
                    granted: manager.permissions.accessibility,
                    buttonTitle: "Abrir Accesibilidad",
                    accent: Color(red: 0.64, green: 0.28, blue: 0.96),
                    anchor: "Privacy_Accessibility"
                )

                permissionRow(
                    title: "Grabación de Pantalla (Visión Local y OCR)",
                    detail: "Permite capturar la pantalla con screencapture y leer texto en pantalla con Apple Vision sin salir de tu Mac.",
                    granted: manager.permissions.screenRecording,
                    buttonTitle: "Abrir Grabación de Pantalla",
                    accent: Color(red: 0.14, green: 0.68, blue: 0.92),
                    anchor: "Privacy_ScreenCapture"
                )

                permissionRow(
                    title: "Automatización (Apple Events)",
                    detail: "Autoriza el control directo de Finder, Safari, Google Chrome, Music y System Events.",
                    granted: nil,
                    buttonTitle: "Abrir Automatización",
                    accent: Color(red: 0.98, green: 0.64, blue: 0.16),
                    anchor: "Privacy_Automation"
                )

                permissionRow(
                    title: "Micrófono (Voz y Activación \"Ultron\")",
                    detail: "Permite activar a Ultron por voz y dictar comandos en español o inglés localmente.",
                    granted: manager.permissions.microphone,
                    buttonTitle: "Abrir Micrófono",
                    accent: Color(red: 0.12, green: 0.78, blue: 0.48),
                    anchor: "Privacy_Microphone"
                )

                permissionRow(
                    title: "Acceso Total al Disco (Opcional)",
                    detail: "Solo necesario si deseas que Ultron busque o gestione archivos en carpetas protegidas (Mail, Mensajes, Time Machine o copias).",
                    granted: nil,
                    buttonTitle: "Abrir Acceso Total al Disco",
                    accent: Color(red: 0.93, green: 0.26, blue: 0.34),
                    anchor: "Privacy_AllFiles"
                )
            }
            .padding(20)
        }
        .onAppear {
            manager.refreshPermissions()
        }
    }

    private func permissionRow(
        title: String,
        detail: String,
        granted: Bool?,
        buttonTitle: String,
        accent: Color,
        anchor: String
    ) -> some View {
        HStack(spacing: 16) {
            Image(systemName: granted == true ? "checkmark.seal.fill" : (granted == false ? "exclamationmark.triangle.fill" : "gearshape.fill"))
                .font(.system(size: 26))
                .foregroundStyle(granted == true ? Color(red: 0.12, green: 0.78, blue: 0.48) : accent)
                .frame(width: 44, height: 44)
                .background(Circle().fill(accent.opacity(0.16)))

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                    if let granted {
                        Text(granted ? "Activo" : "Pendiente")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(granted ? Color(red: 0.12, green: 0.70, blue: 0.42) : Color(red: 0.88, green: 0.32, blue: 0.24)))
                    }
                }
                Text(detail)
                    .font(.system(size: 14))
                    .foregroundStyle(Color.white.opacity(0.76))
            }

            Spacer()

            Button(buttonTitle) {
                manager.openPrivacyPane(anchor)
            }
            .buttonStyle(.borderedProminent)
            .tint(accent)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(red: 0.11, green: 0.14, blue: 0.20))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(accent.opacity(0.32), lineWidth: 1.2)
                )
        )
    }
}
