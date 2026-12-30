import AppKit
import SwiftUI

struct ResultsGridView: View {
    @Bindable var vm: StudioViewModel

    private let columns = [
        GridItem(.adaptive(minimum: 220, maximum: 320), spacing: 10)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if vm.shots.isEmpty {
                Text("Escolha as resoluções na barra lateral e capture pelo botão Capturar. Arraste qualquer print direto para o Figma, Slack ou Finder.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            } else {
                HStack {
                    Text("Rodada · \(vm.shots.count) \(vm.shots.count == 1 ? "print" : "prints")")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("Clique para Quick Look · Arraste para exportar")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                }

                ScrollView {
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(vm.shots) { shot in
                            ShotCardView(shot: shot, vm: vm)
                        }
                    }
                    .padding(.bottom, 4)
                }
                .frame(maxHeight: 260)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

private struct ShotCardView: View {
    let shot: StudioShot
    let vm: StudioViewModel

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if let nsImage = NSImage(contentsOfFile: shot.thumbnailPath) {
                    Image(nsImage: nsImage)
                        .resizable()
                        .scaledToFit()
                } else {
                    Color.black
                }
            }
            .frame(maxWidth: .infinity)
            .aspectRatio(16 / 10, contentMode: .fit)
            .background(Color.black)
            .onTapGesture {
                vm.quickLookURL = shot.fileURL
            }

            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(shot.theme) · \(shot.presetId)")
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                    Text("\(shot.pixelWidth)×\(shot.pixelHeight) · \(shot.formattedSize) · \(shot.elapsedMs)ms")
                        .font(.system(size: 10))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Button("Salvar") {
                    vm.saveSingleShot(shot)
                }
                .controlSize(.mini)
            }
            .padding(8)
        }
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5)
        )
        .draggable(shot.fileURL)
        .contextMenu {
            Button("Quick Look") { vm.quickLookURL = shot.fileURL }
            Button("Copiar imagem") { vm.copyShotToClipboard(shot) }
            Button("Salvar como…") { vm.saveSingleShot(shot) }
            Button("Revelar no Finder") { vm.revealInFinder(shot) }
        }
    }
}
