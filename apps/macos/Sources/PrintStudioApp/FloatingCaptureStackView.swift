import AppKit
import SwiftUI

struct FloatingCaptureStackView: View {
    @Bindable var vm: StudioViewModel
    @State private var isHovered = false

    private var badgeCount: Int {
        vm.isBusy ? vm.progressDone : vm.shots.count
    }

    private var backShot: StudioShot? { vm.shots.first }
    private var frontShot: StudioShot? { vm.shots.last }

    var body: some View {
        Button {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                vm.showCapturesOverlay = true
            }
        } label: {
            ZStack {
                // Card de trás
                StackCardView(shot: backShot, fallbackDark: vm.selectedThemes.contains("dark"))
                    .frame(width: 132, height: 96)
                    .rotationEffect(.degrees(isHovered ? -9 : -5))
                    .offset(x: isHovered ? -14 : -6, y: isHovered ? 0 : 2)
                    .saturation(vm.isBusy ? 0.4 : 1.0)
                    .brightness(vm.isBusy ? -0.05 : 0.0)

                // Card da frente
                StackCardView(shot: frontShot, fallbackDark: false)
                    .frame(width: 132, height: 96)
                    .rotationEffect(.degrees(isHovered ? 6 : 3))
                    .offset(x: isHovered ? 10 : 4, y: isHovered ? -4 : -2)
                    .saturation(vm.isBusy ? 0.4 : 1.0)
                    .brightness(vm.isBusy ? -0.05 : 0.0)

                // Anel de progresso enquanto captura
                if vm.isBusy {
                    ZStack {
                        Circle()
                            .stroke(Color.white.opacity(0.65), lineWidth: 3)
                        Circle()
                            .trim(from: 0, to: max(0.08, vm.progressFraction))
                            .stroke(
                                Color.accentColor,
                                style: StrokeStyle(lineWidth: 3, lineCap: .round)
                            )
                            .rotationEffect(.degrees(-90))
                            .animation(.easeOut(duration: 0.25), value: vm.progressFraction)
                    }
                    .frame(width: 34, height: 34)
                    .shadow(color: .black.opacity(0.25), radius: 4)
                }

                // Badge de contagem
                Text("\(badgeCount)")
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .frame(minWidth: 22, minHeight: 22)
                    .background(Capsule().fill(Color.accentColor))
                    .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .offset(x: 8, y: -8)
            }
            .frame(width: 132, height: 96)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.spring(response: 0.28, dampingFraction: 0.75)) {
                isHovered = hovering
            }
        }
        .help("Ver capturas (⌘G)")
        .accessibilityLabel("\(badgeCount) capturas. Clique para abrir a galeria.")
    }
}

private struct StackCardView: View {
    let shot: StudioShot?
    let fallbackDark: Bool

    var body: some View {
        Group {
            if let shot, let image = NSImage(contentsOfFile: shot.thumbnailPath) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 132, height: 96, alignment: .top)
                    .clipped()
            } else {
                ZStack {
                    Rectangle()
                        .fill(fallbackDark ? Color(white: 0.08) : Color.white)
                    VStack(alignment: .leading, spacing: 6) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color.primary.opacity(0.14))
                            .frame(height: 6)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color.primary.opacity(0.08))
                            .frame(height: 28)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color.primary.opacity(0.12))
                            .frame(width: 72, height: 6)
                    }
                    .padding(10)
                    .environment(\.colorScheme, fallbackDark ? .dark : .light)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.22), radius: 14, y: 6)
    }
}
