import SwiftUI

struct NeedleGaugeView: View {
    let title: String
    let value: Double
    let maxValue: Double
    let unit: String
    let subtitle: String

    private var normalized: Double {
        guard maxValue > 0 else { return 0 }
        return min(1.0, max(0.0, value / maxValue))
    }

    private var loadColor: Color {
        switch normalized {
        case ..<0.45:
            return Color(red: 0.12, green: 0.78, blue: 0.48) // Verde óptimo
        case 0.45..<0.75:
            return Color(red: 0.98, green: 0.68, blue: 0.16) // Ámbar medio
        default:
            return Color(red: 0.94, green: 0.20, blue: 0.26) // Rojo alta carga
        }
    }

    private var needleAngle: Angle {
        // Sweep from -130° to +130° (260° arc)
        .degrees(-130.0 + normalized * 260.0)
    }

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                // Background track arc
                Circle()
                    .trim(from: 0.14, to: 0.86)
                    .stroke(
                        Color.white.opacity(0.12),
                        style: StrokeStyle(lineWidth: 11, lineCap: .round)
                    )
                    .rotationEffect(.degrees(90))

                // Active load arc
                Circle()
                    .trim(from: 0.14, to: 0.14 + (0.72 * normalized))
                    .stroke(
                        LinearGradient(
                            colors: [loadColor.opacity(0.75), loadColor],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        style: StrokeStyle(lineWidth: 11, lineCap: .round)
                    )
                    .rotationEffect(.degrees(90))
                    .animation(.spring(response: 0.45, dampingFraction: 0.78), value: normalized)

                // Tick marks
                ForEach(0..<11, id: \.self) { tick in
                    Rectangle()
                        .fill(Color.white.opacity(tick % 5 == 0 ? 0.55 : 0.22))
                        .frame(width: tick % 5 == 0 ? 2.2 : 1.2, height: tick % 5 == 0 ? 9 : 5)
                        .offset(y: -48)
                        .rotationEffect(.degrees(-130.0 + Double(tick) * 26.0))
                }

                // Animated needle
                VStack(spacing: 0) {
                    Capsule()
                        .fill(loadColor)
                        .frame(width: 3.5, height: 42)
                        .shadow(color: loadColor.opacity(0.7), radius: 4)
                    Spacer()
                }
                .frame(height: 84)
                .rotationEffect(needleAngle)
                .animation(.spring(response: 0.42, dampingFraction: 0.72), value: normalized)

                // Center hub
                Circle()
                    .fill(Color(red: 0.13, green: 0.16, blue: 0.22))
                    .frame(width: 16, height: 16)
                    .overlay(Circle().stroke(loadColor, lineWidth: 2.5))

                // Live digital readout
                VStack(spacing: 1) {
                    Spacer()
                    Text(String(format: "%.0f%@", value, unit))
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .monospacedDigit()
                }
                .padding(.bottom, 6)
            }
            .frame(width: 120, height: 120)

            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
            Text(subtitle)
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.72))
                .lineLimit(1)
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(red: 0.11, green: 0.14, blue: 0.20))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(loadColor.opacity(0.32), lineWidth: 1.2)
                )
        )
    }
}
