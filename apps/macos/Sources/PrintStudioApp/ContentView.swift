import QuickLook
import SwiftUI

struct ContentView: View {
    @Bindable var vm: StudioViewModel
    @FocusState private var urlFocused: Bool

    var body: some View {
        NavigationSplitView {
            PresetSidebarView(vm: vm)
                .navigationSplitViewColumnWidth(min: 220, ideal: 256, max: 320)
        } detail: {
            VStack(spacing: 0) {
                if let err = vm.errorMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                        Text(err)
                            .font(.system(size: 11.5))
                            .lineLimit(2)
                        Spacer()
                        Button("Fechar") { vm.errorMessage = nil }
                            .controlSize(.mini)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .background(Color.red.opacity(0.1))
                }

                LivePreviewView(vm: vm)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider()

                ResultsGridView(vm: vm)
            }
            .quickLookPreview($vm.quickLookURL)
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    vm.goBack()
                } label: {
                    Image(systemName: "chevron.left")
                }
                .disabled(!vm.isLiveActive)
                .help("Voltar")

                Button {
                    vm.goForward()
                } label: {
                    Image(systemName: "chevron.right")
                }
                .disabled(!vm.isLiveActive)
                .help("Avançar")

                Button {
                    vm.reloadPreview()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(!vm.isLiveActive)
                .help("Recarregar preview")
            }

            ToolbarItem(placement: .principal) {
                HStack(spacing: 8) {
                    TextField("https://exemplo.com", text: $vm.urlText)
                        .textFieldStyle(.plain)
                        .frame(minWidth: 260, idealWidth: 360, maxWidth: 460)
                        .focused($urlFocused)
                        .onSubmit {
                            vm.loadUrlInPreview()
                        }

                    Button {
                        vm.loadUrlInPreview()
                    } label: {
                        Image(systemName: "arrow.turn.down.left")
                            .padding(.horizontal, 4)
                    }
                    .buttonStyle(.plain)
                    .help("Carregar URL no preview")
                    .disabled(vm.urlText.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(.horizontal, 10)
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Picker("DPI", selection: $vm.scale) {
                    Text("1×").tag(UInt8(1))
                    Text("2×").tag(UInt8(2))
                    Text("3×").tag(UInt8(3))
                }
                .pickerStyle(.segmented)
                .frame(minWidth: 128)
                .padding(.horizontal, 6)
                .help("Escala (DPI)")

                HStack(spacing: 4) {
                    Toggle(isOn: Binding(
                        get: { vm.selectedThemes.contains("dark") },
                        set: { _ in vm.toggleTheme("dark") }
                    )) {
                        Image(systemName: "moon.fill")
                            .padding(.horizontal, 4)
                    }
                    .toggleStyle(.button)
                    .help("Tema escuro")

                    Toggle(isOn: Binding(
                        get: { vm.selectedThemes.contains("light") },
                        set: { _ in vm.toggleTheme("light") }
                    )) {
                        Image(systemName: "sun.max.fill")
                            .padding(.horizontal, 4)
                    }
                    .toggleStyle(.button)
                    .help("Tema claro")

                    Toggle(isOn: $vm.fullPage) {
                        Image(systemName: "arrow.up.and.down.text.horizontal")
                            .padding(.horizontal, 4)
                    }
                    .toggleStyle(.button)
                    .help("Página completa")
                }
                .padding(.horizontal, 6)

                Picker("Modo", selection: $vm.captureMode) {
                    ForEach(CaptureMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.menu)
                .fixedSize()
                .padding(.horizontal, 8)
                .help("Paralelo (rápido e isolado) ou Ao vivo (estado atual do preview)")

                Button {
                    vm.exportAllZip()
                } label: {
                    Label(vm.shots.count <= 1 ? "Baixar" : "ZIP (\(vm.shots.count))", systemImage: "arrow.down.circle")
                        .padding(.horizontal, 4)
                }
                .disabled(vm.shots.isEmpty)

                if vm.isBusy {
                    Button {
                        vm.cancelCapture()
                    } label: {
                        Label("\(vm.progressDone)/\(vm.progressTotal)", systemImage: "stop.circle.fill")
                            .padding(.horizontal, 4)
                    }
                    .tint(.red)
                    .help("Cancelar captura (⌘.)")
                } else {
                    Button {
                        vm.startCapture()
                    } label: {
                        Label("Capturar · \(vm.jobCount)", systemImage: "camera.shutter.button")
                            .padding(.horizontal, 4)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!vm.canCapture)
                    .help("Capturar lote (⌘R)")
                }
            }
        }
        .onChange(of: vm.focusUrlTrigger) { _, _ in
            urlFocused = true
        }
        .navigationSubtitle(vm.statusText)
    }
}
