import SwiftUI
import UishotFFI

struct RouteCrawlSheet: View {
    @Bindable var vm: StudioViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var filterText: String = ""

    private var filteredRoutes: [FfiDiscoveredRoute] {
        let query = filterText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return vm.discoveredRoutes }
        return vm.discoveredRoutes.filter { route in
            route.path.lowercased().contains(query) || route.title.lowercased().contains(query)
        }
    }

    private var selectedCount: Int {
        vm.selectedRouteUrls.count
    }

    private var totalPlannedShots: Int {
        selectedCount * vm.jobCount
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Captura de Menus em Lote")
                        .font(.system(size: 15, weight: .semibold))
                    Text("Mapeia as rotas internas da página para capturar várias telas de uma só vez.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Fechar") {
                    if vm.isCrawlingRoutes {
                        vm.cancelRouteCrawl()
                    }
                    dismiss()
                }
                .controlSize(.small)
            }

            // Controles de mapeamento
            HStack(spacing: 8) {
                TextField("https://exemplo.com", text: $vm.crawlUrlText)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.regular)
                    .onSubmit {
                        if !vm.isCrawlingRoutes {
                            vm.startRouteCrawl()
                        }
                    }

                Picker("Profundidade", selection: $vm.crawlMaxDepth) {
                    Text("1 nível").tag(UInt8(1))
                    Text("2 níveis").tag(UInt8(2))
                    Text("3 níveis").tag(UInt8(3))
                }
                .labelsHidden()
                .frame(width: 96)

                Picker("Limite", selection: $vm.crawlMaxRoutes) {
                    Text("10 rotas").tag(10)
                    Text("20 rotas").tag(20)
                    Text("40 rotas").tag(40)
                }
                .labelsHidden()
                .frame(width: 96)

                if vm.isCrawlingRoutes {
                    Button("Cancelar") {
                        vm.cancelRouteCrawl()
                    }
                    .controlSize(.regular)
                    .tint(.red)
                } else {
                    Button("Mapear rotas") {
                        vm.startRouteCrawl()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                    .disabled(vm.crawlUrlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            if vm.isCrawlingRoutes || !vm.crawlStatusText.isEmpty {
                HStack(spacing: 8) {
                    if vm.isCrawlingRoutes {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Text(vm.crawlStatusText)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                }
            }

            if let err = vm.crawlError {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                    Text(err)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.red)
                        .lineLimit(2)
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.red.opacity(0.08))
                )
            }

            // Filtro e atalhos de seleção
            if !vm.discoveredRoutes.isEmpty {
                HStack(spacing: 8) {
                    TextField("Filtrar rotas…", text: $filterText)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)

                    Button("Todas") {
                        vm.selectAllRoutes()
                    }
                    .controlSize(.small)

                    Button("Apenas menus") {
                        vm.selectMenuRoutesOnly()
                    }
                    .controlSize(.small)

                    Button("Nenhuma") {
                        vm.deselectAllRoutes()
                    }
                    .controlSize(.small)
                }
            }

            // Lista hierárquica de rotas
            Group {
                if vm.discoveredRoutes.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "point.3.connected.trianglepath.dotted")
                            .font(.system(size: 28, weight: .light))
                            .foregroundStyle(.secondary.opacity(0.75))
                        Text(vm.isCrawlingRoutes ? "Explorando links e menus…" : "Nenhuma rota mapeada ainda")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text("Informe o endereço e clique em Mapear rotas para montar a lista.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary.opacity(0.8))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(filteredRoutes, id: \.url) { route in
                            RouteRowView(
                                route: route,
                                isSelected: vm.selectedRouteUrls.contains(route.url),
                                onToggle: { vm.toggleRouteSelection(route.url) }
                            )
                        }
                    }
                    .listStyle(.inset)
                }
            }
            .frame(minHeight: 280, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
            )

            // Rodapé com resumo e botão de captura
            HStack {
                if selectedCount > 0 {
                    Text("\(selectedCount) \(selectedCount == 1 ? "rota selecionada" : "rotas selecionadas"), \(totalPlannedShots) capturas no total")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                } else {
                    Text("Selecione pelo menos uma rota para capturar")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button("Capturar selecionadas") {
                    vm.startMultiRouteCapture()
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .disabled(selectedCount == 0 || vm.jobCount == 0 || vm.isBusy || vm.isCrawlingRoutes)
            }
        }
        .padding(20)
        .frame(width: 660, height: 540)
        .tint(.uishotBrand)
    }
}

private struct RouteRowView: View {
    let route: FfiDiscoveredRoute
    let isSelected: Bool
    let onToggle: () -> Void

    private var sourceLabel: String {
        switch route.source {
        case "root": return "Início"
        case "nav": return "Menu"
        case "framework": return "Framework"
        case "sitemap": return "Sitemap"
        default: return "Link"
        }
    }

    private var sourceTint: Color {
        switch route.source {
        case "root": return .uishotAccent
        case "nav": return .green
        case "framework": return .purple
        case "sitemap": return .orange
        default: return .secondary
        }
    }

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 8) {
                Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                    .font(.system(size: 13))
                    .foregroundStyle(isSelected ? Color.uishotAccent : Color.secondary)

                if route.depth > 0 {
                    Color.clear
                        .frame(width: CGFloat(min(route.depth, 3)) * 16, height: 1)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text(route.path)
                        .font(.system(size: 12.5, weight: route.depth == 0 ? .semibold : .regular, design: .monospaced))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    if !route.title.isEmpty {
                        Text(route.title)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                if route.collapsedCount > 0 {
                    Text("+\(route.collapsedCount) similares")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            Capsule(style: .continuous)
                                .fill(Color.primary.opacity(0.06))
                        )
                }

                Text(sourceLabel)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(sourceTint)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule(style: .continuous)
                            .fill(sourceTint.opacity(0.12))
                    )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 2)
    }
}
