import AppKit
import SwiftUI

final class FloatingOrbWindowController: NSObject {
    private var panel: NSPanel?
    private let manager: UltronAppManager

    init(manager: UltronAppManager) {
        self.manager = manager
        super.init()
    }

    func show() {
        if panel == nil {
            let content = FloatingOrbView(manager: manager)
            let hosting = NSHostingView(rootView: content)
            let p = NSPanel(
                contentRect: NSRect(x: 80, y: 120, width: 152, height: 176),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.level = .floating
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.isMovableByWindowBackground = true
            p.contentView = hosting
            self.panel = p
        }
        panel?.orderFrontRegardless()
    }

    func hide() {
        panel?.orderOut(nil)
    }

    var isVisible: Bool {
        panel?.isVisible ?? false
    }
}

struct FloatingOrbView: View {
    @ObservedObject var manager: UltronAppManager
    // Stored State values (not the @State macro) so the app also builds with the
    // Command Line Tools alone, which do not ship the SwiftUI macro plugin.
    private var pulseState = State(wrappedValue: false)
    private var pulse: Bool {
        get { pulseState.wrappedValue }
        nonmutating set { pulseState.wrappedValue = newValue }
    }
    private var spinState = State(wrappedValue: false)
    private var spin: Bool {
        get { spinState.wrappedValue }
        nonmutating set { spinState.wrappedValue = newValue }
    }

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                // Outer holographic aura
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                manager.orbState.primaryColor.opacity(0.45),
                                manager.orbState.secondaryColor.opacity(0.05),
                                .clear,
                            ],
                            center: .center,
                            startRadius: 16,
                            endRadius: 62
                        )
                    )
                    .frame(width: 120, height: 120)
                    .scaleEffect(pulse ? 1.12 : 0.94)

                // Rotating energy ring
                Circle()
                    .trim(from: 0.08, to: 0.78)
                    .stroke(
                        AngularGradient(
                            colors: [
                                manager.orbState.primaryColor,
                                manager.orbState.secondaryColor,
                                manager.orbState.primaryColor.opacity(0.2),
                            ],
                            center: .center
                        ),
                        style: StrokeStyle(lineWidth: 4, lineCap: .round)
                    )
                    .frame(width: 88, height: 88)
                    .rotationEffect(.degrees(spin ? 360 : 0))

                // Core sphere
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                .white.opacity(0.9),
                                manager.orbState.primaryColor,
                                manager.orbState.secondaryColor,
                            ],
                            center: .topLeading,
                            startRadius: 4,
                            endRadius: 44
                        )
                    )
                    .frame(width: 68, height: 68)
                    .shadow(color: manager.orbState.primaryColor.opacity(0.75), radius: 14)
                    .overlay(
                        Image(systemName: manager.orbState.iconName)
                            .font(.system(size: 24, weight: .bold))
                            .foregroundStyle(.white)
                    )
            }
            .onTapGesture {
                manager.toggleVoiceListening()
            }
            .help("Clic para activar o detener el micrófono de Ultron")

            // State pill
            Text(manager.orbState.rawValue)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(Color.black.opacity(0.76))
                        .overlay(
                            Capsule().stroke(manager.orbState.primaryColor.opacity(0.7), lineWidth: 1)
                        )
                )
        }
        .padding(8)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.5).repeatForever(autoreverses: true)) {
                pulse = true
            }
            withAnimation(.linear(duration: 5.0).repeatForever(autoreverses: false)) {
                spin = true
            }
        }
    }
}
