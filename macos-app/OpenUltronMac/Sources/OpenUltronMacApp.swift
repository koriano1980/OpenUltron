import SwiftUI

@main
struct OpenUltronMacApp: App {
    @StateObject private var manager = UltronAppManager()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        WindowGroup("OpenUltron Mac", id: "main") {
            MainDashboardView(manager: manager)
                .onAppear {
                    if manager.orbController == nil {
                        let ctrl = FloatingOrbWindowController(manager: manager)
                        manager.orbController = ctrl
                        ctrl.show()
                    }
                }
        }
        .windowStyle(.titleBar)

        MenuBarExtra("OpenUltron", systemImage: manager.orbState.iconName) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Estado: \(manager.orbState.rawValue)")
                    .font(.system(size: 14, weight: .semibold))
                Divider()
                Button("Abrir Centro de Mando") {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
                Button(manager.orbVisible ? "Ocultar Esfera Flotante" : "Mostrar Esfera Flotante") {
                    manager.toggleOrbVisibility()
                }
                Button(manager.isListeningMic ? "Detener Micrófono" : "Hablar con Ultron") {
                    manager.toggleVoiceListening()
                }
                Button(manager.pilotEnabled ? "Desactivar Modo Pilot" : "Activar Modo Pilot") {
                    manager.togglePilot(!manager.pilotEnabled)
                }
                Divider()
                Button(manager.backendRunning ? "Detener Backend" : "Iniciar Backend Local") {
                    if manager.backendRunning {
                        manager.stopBackend()
                    } else {
                        manager.startBackend()
                    }
                }
                Divider()
                Button("Salir de OpenUltron Mac") {
                    manager.stopBackend()
                    NSApp.terminate(nil)
                }
            }
            .padding(6)
        }
    }
}
