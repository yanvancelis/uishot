import AppKit
import SwiftUI

private enum DesktopPickerFilter: String, CaseIterable, Identifiable {
    case all = "Todos"
    case displays = "Telas"
    case windows = "Janelas"

    var id: String { rawValue }
}

struct DesktopSourcePickerOverlayView: View {
    @Bindable var vm: StudioViewModel
    @State private var filter: DesktopPickerFilter = .all
    @State private var searchText: String = ""

    private let gridColumns = [
        GridItem(.adaptive(minimum: 220, maximum: 260), spacing: 22)
    ]

    private var trimmedQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var filteredDisplays: [DesktopDisplaySource] {
        guard filter == .all || filter == .displays else { return [] }
        guard !trimmedQuery.isEmpty else { return vm.desktopDisplays }
        return vm.desktopDisplays.filter {
            $0.name.lowercased().contains(trimmedQuery) ||
            $0.resolutionLabel.lowercased().contains(trimmedQuery) ||
            ($0.isPrimary && "principal".contains(trimmedQuery))
        }
    }

    private var filteredWindows: [DesktopWindowSource] {
        guard filter == .all || filter == .windows else { return [] }
        guard !trimmedQuery.isEmpty else { return vm.desktopWindows }
        return vm.desktopWindows.filter {
            $0.displayTitle.lowercased().contains(trimmedQuery) ||
            $0.appName.lowercased().contains(trimmedQuery) ||
            $0.resolutionLabel.lowercased().contains(trimmedQuery)
        }
    }

    private var summaryText: String {
        let dCount = vm.desktopDisplays.count
        let wCount = vm.desktopWindows.count
        if dCount == 0 && wCount == 0 {
            return ""
        }
        let dLabel = dCount == 1 ? "1 tela" : "\(dCount) telas"
        let wLabel = wCount == 1 ? "1 janela" : "\(wCount) janelas"
        return "· \(dLabel) · \(wLabel)"
    }

    var body: some View {
        ZStack {
            // Fundo translúcido escuro estilo Sessões, mantendo a barra superior visível.
            Rectangle()
                .fill(Color.black.opacity(0.76))
                .background(.ultraThinMaterial)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    vm.showDesktopPickerOverlay = false
                }

            VStack(spacing: 0) {
                Button("") {
                    vm.showDesktopPickerOverlay = false
                }
                .keyboardShortcut(.escape, modifiers: [])
                .opacity(0)
                .frame(width: 0, height: 0)

                // Cabeçalho 44pt padronizado com a tela de Sessões.
                HStack(spacing: 10) {
                    Text("Telas e janelas")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.92))

                    if !summaryText.isEmpty {
                        Text(summaryText)
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.50))
                            .lineLimit(1)
                    }

                    Button {
                        vm.refreshDesktopSources()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.76))
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(Color.white.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                    .disabled(vm.isLoadingDesktopSources)
                    .help("Atualizar lista de telas e janelas")

                    Spacer(minLength: 12)

                    if !vm.desktopPermissionDenied {
                        DesktopPickerFilterCapsule(selection: $filter)

                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.white.opacity(0.55))
                            TextField("Buscar telas ou janelas", text: $searchText)
                                .textFieldStyle(.plain)
                                .font(.system(size: 12.5))
                                .foregroundStyle(.white)
                            if !searchText.isEmpty {
                                Button {
                                    searchText = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.white.opacity(0.5))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 10)
                        .frame(width: 220, height: 28)
                        .background(
                            Capsule(style: .continuous)
                                .fill(Color.white.opacity(0.10))
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75)
                        )
                    }

                    Button {
                        vm.showDesktopPickerOverlay = false
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.82))
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Color.white.opacity(0.10)))
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75))
                    }
                    .buttonStyle(.plain)
                    .help("Fechar seletor (Esc)")
                }
                .padding(.horizontal, 32)
                .frame(height: 44)
                .padding(.top, 8)

                if vm.desktopPermissionDenied {
                    permissionDeniedView
                } else if vm.isLoadingDesktopSources && vm.desktopDisplays.isEmpty && vm.desktopWindows.isEmpty {
                    loadingView
                } else if filteredDisplays.isEmpty && filteredWindows.isEmpty {
                    emptyView
                } else {
                    sourcesGridView
                }
            }
            .environment(\.colorScheme, .dark)
        }
    }

    private var permissionDeniedView: some View {
        VStack {
            Spacer()
            VStack(spacing: 14) {
                Image(systemName: "rectangle.dashed.badge.record")
                    .font(.system(size: 38, weight: .light))
                    .foregroundStyle(Color.uishotBrand)

                Text("Permita a Gravação de Tela")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)

                Text("Para listar, capturar e gravar janelas ou telas do seu Mac, ative o uishot em Ajustes do Sistema, Privacidade e Segurança, Gravação de Tela.")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.72))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 440)

                VStack(alignment: .leading, spacing: 5) {
                    Text("Já aparece ativado na lista?")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.86))
                    Text("Após atualizar ou recompilar o app, o macOS pode manter a permissão presa à versão anterior. Selecione o uishot na lista, remova com (−), adicione novamente com (+) e clique em Reiniciar uishot.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.65))
                        .fixedSize(horizontal: false, vertical: true)
                    Text("App atual: \(Bundle.main.bundleURL.path)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.45))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                        .padding(.top, 2)
                }
                .padding(12)
                .frame(maxWidth: 440, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.white.opacity(0.055))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.75)
                        )
                )

                HStack(spacing: 10) {
                    Button {
                        DesktopSourceDiscovery.requestPermissionAndOpenSettings()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "gearshape")
                                .font(.system(size: 12, weight: .semibold))
                            Text("Abrir Ajustes do Sistema")
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .frame(height: 36)
                        .background(
                            Capsule(style: .continuous)
                                .fill(Color.uishotBrand)
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.75)
                        )
                    }
                    .buttonStyle(.plain)

                    Button {
                        DesktopSourceDiscovery.relaunchCurrentApp()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 11.5, weight: .semibold))
                            Text("Reiniciar uishot")
                                .font(.system(size: 12.5, weight: .medium))
                        }
                        .foregroundStyle(.white.opacity(0.92))
                        .padding(.horizontal, 16)
                        .frame(height: 36)
                        .modifier(FlowGlassCapsuleModifier(isInteractive: true))
                    }
                    .buttonStyle(.plain)

                    Button {
                        vm.refreshDesktopSources()
                    } label: {
                        Text("Tentar novamente")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.92))
                            .padding(.horizontal, 16)
                            .frame(height: 36)
                            .modifier(FlowGlassCapsuleModifier(isInteractive: true))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 4)
            }
            .padding(32)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color.white.opacity(0.06))
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.75)
                    )
            )
            .padding(.horizontal, 24)
            Spacer()
        }
    }

    private var loadingView: some View {
        VStack(spacing: 12) {
            Spacer()
            ProgressView()
                .controlSize(.regular)
            Text("Carregando telas e janelas…")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.75))
            Spacer()
        }
    }

    private var emptyView: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: "macwindow.on.rectangle")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(.white.opacity(0.45))
            Text("Nenhuma tela ou janela encontrada")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
            if !trimmedQuery.isEmpty {
                Text("Tente limpar a busca ou atualizar a lista.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.white.opacity(0.58))
            }
            Spacer()
        }
    }

    private var sourcesGridView: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 26) {
                if !filteredDisplays.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            Label("Telas", systemImage: "display")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.72))
                            Text("Abre com HUD flutuante na parte inferior")
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.42))
                        }

                        LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 22) {
                            ForEach(filteredDisplays) { display in
                                let target = DesktopCaptureTarget.display(display)
                                DesktopSourceCard(
                                    title: display.name,
                                    subtitle: display.isPrimary
                                        ? "Tela principal · \(display.resolutionLabel)"
                                        : "Monitor · \(display.resolutionLabel)",
                                    thumbnail: display.thumbnail,
                                    appIcon: nil,
                                    fallbackSymbol: "display",
                                    badgeText: "Tela inteira",
                                    isSelected: vm.desktopTarget?.idString == target.idString
                                ) {
                                    vm.selectDesktopTarget(target)
                                }
                            }
                        }
                    }
                }

                if !filteredWindows.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Janelas", systemImage: "macwindow")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.72))

                        LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 22) {
                            ForEach(filteredWindows) { window in
                                let target = DesktopCaptureTarget.window(window)
                                let subtitle = window.appName.isEmpty || window.appName == window.displayTitle
                                    ? window.resolutionLabel
                                    : "\(window.appName) · \(window.resolutionLabel)"
                                DesktopSourceCard(
                                    title: window.displayTitle,
                                    subtitle: subtitle,
                                    thumbnail: window.thumbnail,
                                    appIcon: window.appIcon,
                                    fallbackSymbol: "macwindow",
                                    badgeText: nil,
                                    isSelected: vm.desktopTarget?.idString == target.idString
                                ) {
                                    vm.selectDesktopTarget(target)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 20)
        }
    }
}

private struct DesktopPickerFilterCapsule: View {
    @Binding var selection: DesktopPickerFilter
    @Namespace private var filterNamespace

    var body: some View {
        HStack(spacing: 2) {
            ForEach(DesktopPickerFilter.allCases) { item in
                let isSelected = selection == item
                Button {
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                        selection = item
                    }
                } label: {
                    Text(item.rawValue)
                        .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(.white.opacity(isSelected ? 1.0 : 0.68))
                        .padding(.horizontal, 10)
                        .frame(height: 22)
                        .background {
                            if isSelected {
                                Capsule(style: .continuous)
                                    .fill(Color.uishotBrand)
                                    .matchedGeometryEffect(id: "desktopFilterActive", in: filterNamespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .frame(height: 28)
        .background(
            Capsule(style: .continuous)
                .fill(Color.white.opacity(0.10))
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75)
        )
    }
}

private struct DesktopSourceCard: View {
    let title: String
    let subtitle: String
    let thumbnail: NSImage?
    let appIcon: NSImage?
    let fallbackSymbol: String
    let badgeText: String?
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 9) {
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.black.opacity(0.45))

                    if let thumbnail {
                        Image(nsImage: thumbnail)
                            .resizable()
                            .scaledToFill()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    } else {
                        VStack {
                            Image(systemName: fallbackSymbol)
                                .font(.system(size: 28, weight: .light))
                                .foregroundStyle(.white.opacity(0.45))
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }

                    if let badgeText {
                        Text(badgeText)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(Color.black.opacity(0.62))
                                    .overlay(
                                        Capsule(style: .continuous)
                                            .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.75)
                                    )
                            )
                            .padding(8)
                    }
                }
                .aspectRatio(16.0 / 10.0, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(
                            isSelected
                                ? Color.uishotBrand
                                : (isHovered ? Color.white.opacity(0.38) : Color.white.opacity(0.12)),
                            lineWidth: isSelected ? 2 : 0.75
                        )
                )
                .shadow(color: .black.opacity(isHovered ? 0.36 : 0.22), radius: isHovered ? 12 : 6, y: isHovered ? 5 : 2)
                .scaleEffect(isHovered ? 1.018 : 1.0)

                HStack(spacing: 8) {
                    if let appIcon {
                        Image(nsImage: appIcon)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 22, height: 22)
                            .cornerRadius(5)
                    } else {
                        Image(systemName: fallbackSymbol)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(isSelected ? Color.uishotBrand : .white.opacity(0.75))
                            .frame(width: 22, height: 22)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.white.opacity(0.08))
                            )
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        Text(title)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.95))
                            .lineLimit(1)
                            .truncationMode(.tail)

                        Text(subtitle)
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.55))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }

                    Spacer(minLength: 0)

                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(Color.uishotBrand)
                    }
                }
                .padding(.horizontal, 2)
            }
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) {
                isHovered = hovering
            }
        }
    }
}
