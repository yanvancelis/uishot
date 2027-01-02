import AppKit
import AVKit
import SwiftUI

private enum SessionContentFilter: String, CaseIterable, Identifiable {
    case all = "Todos"
    case prints = "Prints"
    case videos = "Vídeos"
    var id: String { rawValue }
}

private enum SessionMixedItem: Identifiable {
    case print(StudioShot)
    case video(SavedFlowTake)
    case export(StudioExportedMedia)

    var id: String {
        switch self {
        case .print(let shot): return "p-\(shot.id.uuidString)"
        case .video(let take): return "v-\(take.id.uuidString)"
        case .export(let media): return "e-\(media.id.uuidString)"
        }
    }

    var sortDate: Date {
        switch self {
        case .print(let shot): return shot.createdAt
        case .video(let take): return take.startedAt
        case .export(let media): return media.createdAt
        }
    }
}

@Observable
@MainActor
final class MediaPreviewHeaderState {
    var isHeaderVisible: Bool = false
    var sessionName: String = ""
    var itemTitle: String = ""
    var metadataText: String = ""
    var shareItems: [URL] = []

    var onClose: (() -> Void)?
    var onGoToSessions: (() -> Void)?
    var onShare: (() -> Void)?
    var onCopy: (() -> Void)?
    var onSave: (() -> Void)?
    var onQuickLook: (() -> Void)?
    var onRevealInFinder: (() -> Void)?
    var onDelete: (() -> Void)?

    func resetActions() {
        isHeaderVisible = false
        onClose = nil
        onGoToSessions = nil
        onShare = nil
        onCopy = nil
        onSave = nil
        onQuickLook = nil
        onRevealInFinder = nil
        onDelete = nil
    }
}

struct MediaPreviewLeadingToolbarView: View {
    @Bindable var header: MediaPreviewHeaderState

    var body: some View {
        HStack(spacing: 12) {
            Button {
                header.onClose?()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.uishotInk)
                    .frame(width: 36, height: 36)
                    .modifier(FlowGlassCircleModifier())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Voltar para a sessão (Esc)")

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    LibraryBreadcrumbLink(title: "Sessões") {
                        header.onGoToSessions?()
                    }
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Color.uishotInkMuted)
                    LibraryBreadcrumbLink(title: header.sessionName) {
                        header.onClose?()
                    }
                    .truncationMode(.tail)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Color.uishotInkMuted)
                    Text(header.itemTitle)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Color.uishotInk)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                if !header.metadataText.isEmpty {
                    Text(header.metadataText)
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(Color.uishotInkSecondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: 420, alignment: .leading)
        }
        .opacity(header.isHeaderVisible ? 1 : 0)
        .animation(.easeOut(duration: 0.26), value: header.isHeaderVisible)
    }
}

struct MediaPreviewTrailingToolbarView: View {
    @Bindable var header: MediaPreviewHeaderState
    @State private var didCopy = false

    var body: some View {
        HStack(spacing: 8) {
            Button {
                header.onShare?()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text("Compartilhar")
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                }
                .foregroundStyle(Color.uishotInk)
                .padding(.horizontal, 12)
                .frame(height: 36)
                .modifier(FlowGlassCapsuleModifier(isInteractive: true))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .background(MacSharePickerAnchor(items: $header.shareItems))
            .help("Compartilhar via AirDrop, Mail, Mensagens e outros apps do macOS")

            Button {
                header.onCopy?()
                withAnimation(.easeOut(duration: 0.14)) {
                    didCopy = true
                }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(1400))
                    withAnimation(.easeOut(duration: 0.14)) {
                        didCopy = false
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: didCopy ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(didCopy ? Color.green : Color.uishotInk)
                    Text(didCopy ? "Copiado" : "Copiar")
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                }
                .foregroundStyle(Color.uishotInk)
                .padding(.horizontal, 12)
                .frame(height: 36)
                .modifier(FlowGlassCapsuleModifier(isInteractive: true))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("Copiar para colar rapidamente")

            Button {
                header.onSave?()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.down.to.line")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text("Salvar")
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                }
                .foregroundStyle(Color.uishotInk)
                .padding(.horizontal, 12)
                .frame(height: 36)
                .modifier(FlowGlassCapsuleModifier(isInteractive: true))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("Salvar arquivo em pasta…")

            Button {
                header.onQuickLook?()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "eye")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text("Quick Look")
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 13)
                .frame(height: 36)
                .background(Capsule(style: .continuous).fill(Color.uishotBrand))
                .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.24), lineWidth: 0.75))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("Abrir na visualização nativa do macOS")

            Menu {
                Button {
                    header.onRevealInFinder?()
                } label: {
                    Label("Mostrar no Finder", systemImage: "folder")
                }

                Divider()

                Button(role: .destructive) {
                    header.onDelete?()
                } label: {
                    Label("Mover para o Lixo", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.uishotInk)
                    .frame(width: 36, height: 36)
                    .modifier(FlowGlassCircleModifier())
            }
            .tint(Color.uishotInk)
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Mais opções")
        }
        .opacity(header.isHeaderVisible ? 1 : 0)
        .animation(.easeOut(duration: 0.26), value: header.isHeaderVisible)
    }
}

struct FullWindowMediaPreviewOverlay: View {
    @Bindable var vm: StudioViewModel
    @Bindable var header: MediaPreviewHeaderState

    @State private var contentRevealed: Bool = false
    @State private var appearTask: Task<Void, Never>?

    private var resolvedShot: (session: StudioSessionRecord, shot: StudioShot)? {
        guard case .shot(let sid, let shotId) = vm.expandedLibraryPreview,
              let session = vm.sessions.first(where: { $0.id == sid }),
              let shot = session.shots.first(where: { $0.id == shotId }) else {
            return nil
        }
        return (session, shot)
    }

    private var resolvedMedia: (session: StudioSessionRecord, media: StudioExportedMedia)? {
        guard case .media(let sid, let mediaId) = vm.expandedLibraryPreview,
              let session = vm.sessions.first(where: { $0.id == sid }),
              let media = session.exports.first(where: { $0.id == mediaId }) else {
            return nil
        }
        return (session, media)
    }

    private var ambientThumbURL: URL? {
        if let shot = resolvedShot?.shot {
            return FileManager.default.fileExists(atPath: shot.thumbnailPath) ? shot.thumbURL : shot.fileURL
        }
        if let media = resolvedMedia?.media {
            return FileManager.default.fileExists(atPath: media.thumbnailPath) ? media.thumbURL : (media.kind == .gif ? media.fileURL : nil)
        }
        return nil
    }

    private func closePreview() {
        appearTask?.cancel()
        appearTask = nil
        header.isHeaderVisible = false
        contentRevealed = false
        vm.expandedLibraryPreview = nil
    }

    private func syncHeader() {
        if let exp = resolvedShot {
            header.sessionName = exp.session.name
            header.itemTitle = shotCardTitle(for: exp.shot, vm: vm)
            header.metadataText = "\(exp.shot.displayTheme) · \(exp.shot.scale)x · \(exp.shot.formattedSize)"
            header.onClose = { closePreview() }
            header.onGoToSessions = {
                closePreview()
                vm.openedLibrarySessionId = nil
            }
            header.onShare = { header.shareItems = [exp.shot.fileURL] }
            header.onCopy = { vm.copyShotToClipboard(exp.shot) }
            header.onSave = { vm.saveSingleShot(exp.shot) }
            header.onQuickLook = { vm.quickLookURL = exp.shot.fileURL }
            header.onRevealInFinder = { vm.revealInFinder(exp.shot) }
            header.onDelete = {
                let sId = exp.session.id
                let shot = exp.shot
                closePreview()
                vm.removeShot(shot, fromSessionId: sId)
            }
        } else if let exp = resolvedMedia {
            header.sessionName = exp.session.name
            header.itemTitle = exp.media.name
            header.metadataText = "\(exp.media.kind.badgeLabel) · \(FlowExporter.formatDuration(exp.media.duration)) · \(exp.media.formattedSize)"
            header.onClose = { closePreview() }
            header.onGoToSessions = {
                closePreview()
                vm.openedLibrarySessionId = nil
            }
            header.onShare = { header.shareItems = [exp.media.fileURL] }
            header.onCopy = { vm.copyExportedMediaToClipboard(exp.media) }
            header.onSave = { vm.saveExportedMediaAs(exp.media) }
            header.onQuickLook = { vm.quickLookURL = exp.media.fileURL }
            header.onRevealInFinder = {
                NSWorkspace.shared.activateFileViewerSelecting([exp.media.fileURL])
            }
            header.onDelete = {
                let sId = exp.session.id
                let media = exp.media
                closePreview()
                vm.deleteExportedMedia(media, fromSessionId: sId)
            }
        }
    }

    private func navigateShot(in session: StudioSessionRecord, currentShotId: UUID, delta: Int) {
        guard let idx = session.shots.firstIndex(where: { $0.id == currentShotId }),
              session.shots.count > 1 else { return }
        let count = session.shots.count
        let nextIdx = (idx + delta + count) % count
        withAnimation(.easeOut(duration: 0.18)) {
            vm.expandedLibraryPreview = .shot(sessionId: session.id, shotId: session.shots[nextIdx].id)
        }
    }

    var body: some View {
        ZStack {
            Button("") {
                closePreview()
            }
            .keyboardShortcut(.escape, modifiers: [])
            .opacity(0)
            .frame(width: 0, height: 0)

            Group {
                if let exp = resolvedShot {
                    ExpandedShotStageView(
                        shot: exp.shot,
                        vm: vm,
                        canNavigate: exp.session.shots.count > 1,
                        onPrevious: { navigateShot(in: exp.session, currentShotId: exp.shot.id, delta: -1) },
                        onNext: { navigateShot(in: exp.session, currentShotId: exp.shot.id, delta: 1) },
                        onSingleTapImage: {},
                        onDoubleTapImage: { vm.quickLookURL = exp.shot.fileURL },
                        onDismiss: { closePreview() }
                    )
                } else if let exp = resolvedMedia {
                    ExpandedExportedMediaStageView(
                        media: exp.media,
                        onDoubleTap: { vm.quickLookURL = exp.media.fileURL },
                        onDismiss: { closePreview() }
                    )
                }
            }
            .padding(.top, 56)
            .opacity(contentRevealed ? 1 : 0)
            .offset(y: contentRevealed ? 0 : 14)

            if let feedback = vm.clipboardFeedback {
                VStack {
                    Spacer()
                    Label(feedback, systemImage: "checkmark.circle.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Capsule(style: .continuous).fill(Color.green.opacity(0.88)))
                        .shadow(color: .black.opacity(0.32), radius: 10, y: 3)
                        .padding(.bottom, 22)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.18), value: vm.clipboardFeedback)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            FlowAmbientBackdrop(jpegData: nil, accentHex: nil, imageURL: ambientThumbURL)
        }
        .clipped()
        .tint(.uishotBrand)
        .onAppear {
            contentRevealed = false
            header.isHeaderVisible = false
            header.shareItems = []
            syncHeader()
            appearTask?.cancel()
            appearTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(70))
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.32)) {
                    contentRevealed = true
                }
                try? await Task.sleep(for: .milliseconds(50))
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.26)) {
                    header.isHeaderVisible = true
                }
            }
        }
        .onChange(of: vm.expandedLibraryPreview) { _, _ in
            syncHeader()
        }
        .onDisappear {
            appearTask?.cancel()
            appearTask = nil
            header.resetActions()
        }
    }
}

struct LibraryOverlayView: View {
    @Bindable var vm: StudioViewModel

    @State private var searchText: String = ""
    @State private var contentFilter: SessionContentFilter = .all
    @State private var sessionNameDraft: String = ""
    @State private var isHoveringLibraryFolder: Bool = false
    @FocusState private var isSessionTitleFocused: Bool

    private let gridColumns = [
        GridItem(.adaptive(minimum: 200, maximum: 240), spacing: 24, alignment: .top)
    ]

    private var openedSession: StudioSessionRecord? {
        guard let id = vm.openedLibrarySessionId else { return nil }
        return vm.sessions.first { $0.id == id }
    }

    private var filteredSessions: [StudioSessionRecord] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return vm.sessions }
        return vm.sessions.filter { session in
            if session.name.lowercased().contains(query) { return true }
            if session.displayHost.lowercased().contains(query) { return true }
            if session.takes.contains(where: { $0.name.lowercased().contains(query) }) { return true }
            if session.shots.contains(where: { $0.filename.lowercased().contains(query) }) { return true }
            if session.exports.contains(where: {
                $0.name.lowercased().contains(query) || $0.filename.lowercased().contains(query)
            }) { return true }
            return false
        }
    }

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(Color.uishotOverlayBackdrop)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    if vm.expandedLibraryPreview == nil && !vm.showFlowReviewSheet && openedSession == nil {
                        closeOverlay()
                    }
                }

            VStack(spacing: 0) {
                // Atalho Esc global do overlay (fecha Sessões apenas quando não há preview ou ilha aberta)
                if vm.expandedLibraryPreview == nil && !vm.showFlowReviewSheet {
                    Button("") {
                        if let session = openedSession {
                            commitSessionName(for: session)
                        }
                        closeOverlay()
                    }
                    .keyboardShortcut(.escape, modifiers: [])
                    .opacity(0)
                    .frame(width: 0, height: 0)
                }

                if let session = openedSession {
                    sessionDetailHeader(session: session)
                }

                ZStack {
                    if let session = openedSession {
                        sessionDetailGrid(session: session)
                    } else {
                        sessionsOverviewGrid
                    }

                    if vm.isLoadingTake {
                        ZStack {
                            Color.black.opacity(0.35)
                                .ignoresSafeArea()
                            VStack(spacing: 10) {
                                ProgressView()
                                    .controlSize(.regular)
                                Text("Abrindo vídeo…")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(Color.uishotInk)
                            }
                            .padding(.horizontal, 24)
                            .padding(.vertical, 18)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(.ultraThinMaterial)
                            )
                        }
                    }

                    if vm.isCopyingTakeMedia {
                        VStack {
                            Spacer()
                            HStack(spacing: 8) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Preparando cópia…")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(.white)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(Color.black.opacity(0.78))
                            )
                            .padding(.bottom, 22)
                        }
                        .allowsHitTesting(false)
                    } else if let feedback = vm.clipboardFeedback {
                        VStack {
                            Spacer()
                            Label(feedback, systemImage: "checkmark.circle.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(Color.green.opacity(0.88))
                                )
                                .shadow(color: .black.opacity(0.32), radius: 10, y: 3)
                                .padding(.bottom, 22)
                        }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .allowsHitTesting(false)
                    }
                }
                .animation(.easeOut(duration: 0.18), value: vm.clipboardFeedback)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            vm.refreshSavedTakes()
            if let session = openedSession {
                sessionNameDraft = session.name
            }
        }
        .onChange(of: vm.openedLibrarySessionId) { _, _ in
            contentFilter = .all
            sessionNameDraft = openedSession?.name ?? ""
        }
        .onChange(of: openedSession?.name) { _, newName in
            if !isSessionTitleFocused, let newName {
                sessionNameDraft = newName
            }
        }
    }

    // MARK: - Nível 1: Overview de Sessões (estilo Safari)

    private var sessionsOverviewGrid: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(vm.sessions.isEmpty
                     ? "Sessões"
                     : "\(vm.sessions.count) \(vm.sessions.count == 1 ? "sessão" : "sessões")")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Color.uishotInk)

                Button {
                    vm.openProjectsLibraryInFinder()
                } label: {
                    Image(systemName: "folder")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(isHoveringLibraryFolder ? Color.uishotInk : Color.uishotInkSecondary)
                        .frame(width: 24, height: 24)
                        .background(
                            Circle()
                                .fill(isHoveringLibraryFolder ? Color.uishotBorder : Color.uishotSubtleFill)
                        )
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    withAnimation(.easeOut(duration: 0.16)) {
                        isHoveringLibraryFolder = hovering
                    }
                }
                .help("Abrir pasta no Finder (\(vm.projectsLibraryDisplayPath))")

                Button {
                    vm.chooseProjectsLibraryDirectory(confirmOnboarding: false)
                } label: {
                    Image(systemName: "folder.badge.gearshape")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color.uishotInkSecondary)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Color.uishotSubtleFill))
                }
                .buttonStyle(.plain)
                .help("Alterar pasta de projetos (\(vm.projectsLibraryDisplayPath))…")

                if isHoveringLibraryFolder {
                    Text(vm.projectsLibraryDisplayPath)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color.uishotInkSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .padding(.horizontal, 9)
                        .frame(height: 24)
                        .background(
                            Capsule(style: .continuous)
                                .fill(Color.uishotSubtleFill)
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(Color.uishotBorder, lineWidth: 0.75)
                        )
                        .transition(.opacity.combined(with: .move(edge: .leading)))
                        .allowsHitTesting(false)
                }

                Spacer(minLength: 12)

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.uishotInkSecondary)
                    TextField("Buscar sessões", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color.uishotInk)
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(Color.uishotInkSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .frame(width: 240, height: 28)
                .background(
                    Capsule(style: .continuous)
                        .fill(Color.uishotSubtleFill)
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(Color.uishotBorder, lineWidth: 0.75)
                )
            }
            .padding(.horizontal, 32)
            .frame(height: 44)
            .padding(.top, 8)

            ScrollView(.vertical) {
                LazyVGrid(columns: gridColumns, alignment: .center, spacing: 24) {
                    ForEach(filteredSessions) { session in
                        SessionOverviewCard(
                            session: session,
                            isActive: session.id == vm.activeSessionId,
                            onOpen: {
                                withAnimation(.easeOut(duration: 0.16)) {
                                    vm.openedLibrarySessionId = session.id
                                }
                            },
                            onRename: { newName in
                                vm.renameSession(id: session.id, newName: newName)
                            },
                            onDelete: {
                                vm.deleteSession(session)
                            }
                        )
                    }

                    if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        NewSessionPlusCard {
                            vm.startNewSession()
                        }
                    }
                }
                .padding(.horizontal, 32)
                .padding(.vertical, 20)
            }
        }
    }

    // MARK: - Nível 2: Conteúdo misto da sessão (Prints + Vídeos)

    private var breadcrumbChevron: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundStyle(Color.uishotInkMuted)
    }

    private func sessionDetailHeader(session: StudioSessionRecord) -> some View {
        HStack(spacing: 8) {
            LibraryBreadcrumbLink(title: "Sessões") {
                commitSessionName(for: session)
                withAnimation(.easeOut(duration: 0.16)) {
                    vm.openedLibrarySessionId = nil
                }
            }

            breadcrumbChevron

            HStack(spacing: 5) {
                TextField("Nome da sessão", text: $sessionNameDraft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Color.uishotInk)
                    .fixedSize(horizontal: true, vertical: false)
                    .focused($isSessionTitleFocused)
                    .onSubmit {
                        commitSessionName(for: session)
                    }

                Image(systemName: "pencil")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.uishotInkMuted)
                    .onTapGesture {
                        isSessionTitleFocused = true
                    }
            }

            Spacer(minLength: 12)

            if !session.shots.isEmpty && (!session.takes.isEmpty || !session.exports.isEmpty) {
                LibraryFilterCapsule(selection: $contentFilter)
            }

            if !session.isLegacyTakeFolder && session.id != vm.activeSessionId {
                LibraryActionCapsuleButton(
                    title: "Continuar aqui",
                    systemImage: nil,
                    isProminent: false
                ) {
                    commitSessionName(for: session)
                    vm.setActiveSession(session.id)
                }
            }

            if !session.shots.isEmpty {
                LibraryActionCapsuleButton(
                    title: vm.savedAllFeedback ? "Salvos ✓" : "Salvar prints…",
                    systemImage: vm.savedAllFeedback ? "checkmark" : "arrow.down.to.line",
                    isProminent: true
                ) {
                    vm.saveSessionShotsToFolder(session)
                }
            }

            Menu {
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([session.folderURL])
                } label: {
                    Label("Mostrar pasta no Finder", systemImage: "folder")
                }

                Divider()

                Button(role: .destructive) {
                    vm.deleteSession(session)
                } label: {
                    Label("Mover sessão para o Lixo", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color.uishotInk)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color.uishotSubtleFill))
                    .overlay(Circle().strokeBorder(Color.uishotBorder, lineWidth: 0.75))
            }
            .tint(Color.uishotInk)
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Mais opções da sessão")
        }
        .padding(.horizontal, 32)
        .frame(height: 44)
        .padding(.top, 8)
        .onChange(of: isSessionTitleFocused) { _, focused in
            if !focused {
                commitSessionName(for: session)
            }
        }
    }

    private func sessionDetailGrid(session: StudioSessionRecord) -> some View {
        let items: [SessionMixedItem] = {
            var list: [SessionMixedItem] = []
            if contentFilter == .all || contentFilter == .prints {
                list.append(contentsOf: session.shots.map { .print($0) })
            }
            if contentFilter == .all || contentFilter == .videos {
                list.append(contentsOf: session.takes.map { .video($0) })
                list.append(contentsOf: session.exports.map { .export($0) })
            }
            return list.sorted { $0.sortDate > $1.sortDate }
        }()

        return Group {
            if items.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 32, weight: .light))
                        .foregroundStyle(Color.uishotInkMuted)
                    Text("Sessão vazia")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.uishotInk)
                    Text("Capture prints ou grave vídeos para eles aparecerem aqui.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color.uishotInkSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical) {
                    LazyVGrid(columns: gridColumns, alignment: .center, spacing: 24) {
                        ForEach(items) { item in
                            switch item {
                            case .print(let shot):
                                LibraryPrintCard(
                                    shot: shot,
                                    title: shotCardTitle(for: shot, vm: vm),
                                    onSingleTap: {
                                        vm.expandedLibraryPreview = .shot(sessionId: session.id, shotId: shot.id)
                                    },
                                    onDoubleTap: {
                                        vm.quickLookURL = shot.fileURL
                                    },
                                    onCopy: { vm.copyShotToClipboard(shot) },
                                    onRename: { newName in vm.renameShot(id: shot.id, inSessionId: session.id, newName: newName) },
                                    onSave: { vm.saveSingleShot(shot) },
                                    onReveal: { vm.revealInFinder(shot) },
                                    onDelete: {
                                        vm.removeShot(shot, fromSessionId: session.id)
                                    }
                                )
                            case .video(let take):
                                LibraryTakeCard(
                                    take: take,
                                    onOpen: { vm.openTake(take) },
                                    onRename: { newName in vm.renameTake(id: take.id, newName: newName) },
                                    onCopyGif: { vm.copyTakeToClipboard(take, asGif: true) },
                                    onCopyVideo: { vm.copyTakeToClipboard(take, asGif: false) },
                                    onReveal: {
                                        NSWorkspace.shared.activateFileViewerSelecting([take.folderURL])
                                    },
                                    onDelete: { vm.deleteTake(take) }
                                )
                            case .export(let media):
                                LibraryExportedMediaCard(
                                    media: media,
                                    onSingleTap: {
                                        vm.expandedLibraryPreview = .media(sessionId: session.id, mediaId: media.id)
                                    },
                                    onDoubleTap: {
                                        vm.quickLookURL = media.fileURL
                                    },
                                    onCopy: { vm.copyExportedMediaToClipboard(media) },
                                    onRename: { newName in
                                        vm.renameExportedMedia(id: media.id, inSessionId: session.id, newName: newName)
                                    },
                                    onSave: { vm.saveExportedMediaAs(media) },
                                    onReveal: {
                                        NSWorkspace.shared.activateFileViewerSelecting([media.fileURL])
                                    },
                                    onDelete: {
                                        vm.deleteExportedMedia(media, fromSessionId: session.id)
                                    }
                                )
                            }
                        }
                    }
                    .padding(.horizontal, 32)
                    .padding(.vertical, 24)
                }
            }
        }
    }

    private func commitSessionName(for session: StudioSessionRecord) {
        let trimmed = sessionNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            sessionNameDraft = session.name
            return
        }
        if trimmed != session.name {
            vm.renameSession(id: session.id, newName: trimmed)
        }
    }

    private func closeOverlay() {
        withAnimation(.easeOut(duration: 0.16)) {
            vm.showLibraryOverlay = false
        }
    }
}

// MARK: - Card de Sessão (1:1 limpo sem moldura de janela)

private struct SessionOverviewCard: View {
    let session: StudioSessionRecord
    let isActive: Bool
    let onOpen: () -> Void
    let onRename: (String) -> Void
    let onDelete: () -> Void

    @State private var isHovered = false
    @State private var nameDraft: String = ""
    @FocusState private var isNameFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.uishotSubtleFill)

                        let thumbs = session.previewThumbnailURLs
                        if session.totalItemsCount > 1 && thumbs.count >= 2 {
                            SessionFannedStackPreview(thumbnailURLs: thumbs, isHovered: isHovered)
                        } else if let coverURL = thumbs.first ?? session.coverThumbnailURL,
                                  let nsImage = NSImage(contentsOf: coverURL) {
                            Image(nsImage: nsImage)
                                .resizable()
                                .scaledToFill()
                        } else {
                            Image(systemName: "photo.on.rectangle.angled")
                                .font(.system(size: 28, weight: .light))
                                .foregroundStyle(Color.uishotInkMuted)
                        }
                    }
                }
                .overlay {
                    // Menu ••• flutuante no canto superior direito
                    VStack {
                        HStack {
                            Spacer()
                            Menu {
                                Button(action: onOpen) {
                                    Label("Abrir sessão", systemImage: "arrow.up.right.square")
                                }

                                Button {
                                    NSWorkspace.shared.activateFileViewerSelecting([session.folderURL])
                                } label: {
                                    Label("Mostrar no Finder", systemImage: "folder")
                                }

                                Divider()

                                Button(role: .destructive, action: onDelete) {
                                    Label("Mover para o Lixo", systemImage: "trash")
                                }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(Color.primary)
                                    .frame(width: 28, height: 28)
                                    .modifier(CardFloatingGlassCircleModifier(accentFill: nil))
                            }
                            .tint(Color.uishotInk)
                            .menuStyle(.borderlessButton)
                            .menuIndicator(.hidden)
                            .fixedSize()
                            .help("Opções da sessão")
                        }
                        .padding(8)
                        Spacer()
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(
                            isHovered
                                ? Color.uishotBorderStrong
                                : (isActive ? Color.uishotBrand.opacity(0.85) : Color.uishotBorder),
                            lineWidth: isActive ? 1.5 : 1
                        )
                )
                .shadow(color: .black.opacity(isHovered ? 0.42 : 0.28), radius: isHovered ? 14 : 8, y: 4)
                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .onTapGesture(perform: onOpen)
                .onHover { hovering in
                    withAnimation(.easeOut(duration: 0.14)) {
                        isHovered = hovering
                    }
                }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    if isActive {
                        Circle()
                            .fill(Color.uishotBrand)
                            .frame(width: 6, height: 6)
                            .help("Sessão ativa")
                    }

                    TextField("Nome da sessão", text: $nameDraft)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.uishotInk)
                        .lineLimit(1)
                        .focused($isNameFocused)
                        .onSubmit { commitName() }
                }

                Text(session.summaryText)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Color.uishotInkSecondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 2)
        }
        .onAppear {
            nameDraft = session.name
        }
        .onChange(of: session.name) { _, newValue in
            if !isNameFocused {
                nameDraft = newValue
            }
        }
        .onChange(of: isNameFocused) { _, focused in
            if !focused {
                commitName()
            }
        }
    }

    private func commitName() {
        let trimmed = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            nameDraft = session.name
            return
        }
        if trimmed != session.name {
            onRename(trimmed)
        }
    }
}

private struct SessionFannedStackPreview: View {
    let thumbnailURLs: [URL]
    let isHovered: Bool

    var body: some View {
        GeometryReader { geo in
            let cardW = geo.size.width * 0.72
            let cardH = geo.size.height * 0.54

            ZStack {
                LinearGradient(
                    colors: [Color.uishotSubtleFill, Color.black.opacity(0.28)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                if thumbnailURLs.count >= 3 {
                    SessionMiniStackCard(url: thumbnailURLs[2], width: cardW, height: cardH)
                        .brightness(-0.14)
                        .rotationEffect(.degrees(isHovered ? -12 : -7.5))
                        .offset(x: isHovered ? -22 : -12, y: isHovered ? 4 : 5)

                    SessionMiniStackCard(url: thumbnailURLs[1], width: cardW, height: cardH)
                        .brightness(-0.07)
                        .rotationEffect(.degrees(isHovered ? 10 : 6))
                        .offset(x: isHovered ? 20 : 11, y: isHovered ? 3 : 4)

                    SessionMiniStackCard(url: thumbnailURLs[0], width: cardW, height: cardH)
                        .rotationEffect(.degrees(isHovered ? -1.5 : 0))
                        .offset(x: 0, y: isHovered ? -6 : -2)
                } else if thumbnailURLs.count == 2 {
                    SessionMiniStackCard(url: thumbnailURLs[1], width: cardW, height: cardH)
                        .brightness(-0.08)
                        .rotationEffect(.degrees(isHovered ? -9 : -5.5))
                        .offset(x: isHovered ? -16 : -9, y: isHovered ? 3 : 4)

                    SessionMiniStackCard(url: thumbnailURLs[0], width: cardW, height: cardH)
                        .rotationEffect(.degrees(isHovered ? 6 : 3))
                        .offset(x: isHovered ? 12 : 6, y: isHovered ? -5 : -2)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .animation(.spring(response: 0.28, dampingFraction: 0.75), value: isHovered)
        }
    }
}

private struct SessionMiniStackCard: View {
    let url: URL
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        Group {
            if let nsImage = NSImage(contentsOf: url) {
                Image(nsImage: nsImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: width, height: height, alignment: .top)
                    .clipped()
            } else {
                Rectangle()
                    .fill(Color.uishotSubtleFill)
                    .frame(width: width, height: height)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.uishotBorderStrong, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.32), radius: 7, y: 3)
    }
}

private struct NewSessionPlusCard: View {
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        ZStack {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(isHovered ? Color.uishotCardHoverFill : Color.uishotSubtleFill)
                            Image(systemName: "plus")
                                .font(.system(size: 34, weight: .ultraLight))
                                .foregroundStyle(isHovered ? Color.uishotInk : Color.uishotInkSecondary)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(isHovered ? Color.uishotBorderStrong : Color.uishotBorder, lineWidth: 1)
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text("Nova sessão")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.uishotInkSecondary)
                        .lineLimit(1)
                    Text("Começar do zero")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.uishotInkMuted)
                        .lineLimit(1)
                }
                .padding(.horizontal, 2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) {
                isHovered = hovering
            }
        }
        .help("Criar nova sessão")
    }
}

// MARK: - Superfícies Translúcidas para Ações Flutuantes nos Cards

private struct CardFloatingGlassCircleModifier: ViewModifier {
    var accentFill: Color? = nil

    func body(content: Content) -> some View {
        if let accentFill {
            content
                .background(Circle().fill(accentFill))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.28), lineWidth: 0.75))
        } else if #available(macOS 26.0, *) {
            content
                .glassEffect(.regular.interactive(), in: .circle)
        } else {
            content
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.15), lineWidth: 0.75))
        }
    }
}

private struct CardFloatingGlassCapsuleModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content
                .glassEffect(.regular, in: .capsule)
        } else {
            content
                .background(.ultraThinMaterial, in: Capsule(style: .continuous))
                .overlay(Capsule(style: .continuous).strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5))
        }
    }
}

private struct CardFormatBadgePill: View {
    let label: String

    var body: some View {
        Text(label)
            .font(.system(size: 10, weight: .bold))
            .tracking(0.4)
            .foregroundStyle(Color.primary)
            .padding(.horizontal, 8)
            .frame(height: 24)
            .modifier(CardFloatingGlassCapsuleModifier())
            .allowsHitTesting(false)
    }
}

// MARK: - Ações Rápidas no Hover (Olho + Copiar)

private struct CardHoverQuickActions: View {
    let isVisible: Bool
    let viewTooltip: String
    let copyTooltip: String
    let onView: () -> Void
    let onCopy: () -> Void

    @State private var didCopy = false
    @State private var isViewHovered = false
    @State private var isCopyHovered = false

    var body: some View {
        ZStack {
            ZStack {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .opacity(isVisible ? 0.35 : 0)
                Color.black.opacity(isVisible ? 0.08 : 0)
            }
            .allowsHitTesting(false)

            HStack(spacing: 10) {
                Button(action: onView) {
                    Image(systemName: "eye")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(isViewHovered ? Color.white : Color.primary)
                        .frame(width: 40, height: 40)
                        .modifier(CardFloatingGlassCircleModifier(accentFill: isViewHovered ? Color.uishotBrand : nil))
                        .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    withAnimation(.easeOut(duration: 0.12)) {
                        isViewHovered = hovering
                    }
                }
                .help(viewTooltip)

                let activeFill: Color? = didCopy
                    ? Color.green.opacity(0.92)
                    : (isCopyHovered ? Color.uishotBrand : nil)

                Button {
                    onCopy()
                    withAnimation(.easeOut(duration: 0.14)) {
                        didCopy = true
                    }
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(1400))
                        withAnimation(.easeOut(duration: 0.14)) {
                            didCopy = false
                        }
                    }
                } label: {
                    Image(systemName: didCopy ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(activeFill != nil ? Color.white : Color.primary)
                        .frame(width: 40, height: 40)
                        .modifier(CardFloatingGlassCircleModifier(accentFill: activeFill))
                        .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    withAnimation(.easeOut(duration: 0.12)) {
                        isCopyHovered = hovering
                    }
                }
                .help(copyTooltip)
            }
            .scaleEffect(isVisible ? 1.0 : 0.92)
        }
        .opacity(isVisible ? 1 : 0)
        .allowsHitTesting(isVisible)
        .animation(.easeOut(duration: 0.14), value: isVisible)
    }
}

// MARK: - Cards dentro da sessão (1:1 Print + Mídia Exportada + Projeto)

private struct LibraryPrintCard: View {
    let shot: StudioShot
    let title: String
    let onSingleTap: () -> Void
    let onDoubleTap: () -> Void
    let onCopy: () -> Void
    let onRename: (String) -> Void
    let onSave: () -> Void
    let onReveal: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false
    @State private var shareItems: [URL] = []
    @State private var nameDraft: String = ""
    @FocusState private var isNameFocused: Bool

    private var formatBadgeLabel: String {
        let mime = shot.mime.lowercased()
        let ext = shot.fileURL.pathExtension.lowercased()
        if mime.contains("webp") || ext == "webp" { return "WEBP" }
        if mime.contains("jpeg") || mime.contains("jpg") || ext == "jpg" || ext == "jpeg" { return "JPG" }
        return "PNG"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.uishotSubtleFill)

                        if let nsImage = NSImage(contentsOfFile: shot.thumbnailPath) {
                            Image(nsImage: nsImage)
                                .resizable()
                                .scaledToFill()
                        } else {
                            Image(systemName: "photo")
                                .font(.system(size: 26, weight: .light))
                                .foregroundStyle(Color.uishotInkMuted)
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .onTapGesture(count: 2, perform: onDoubleTap)
                    .onTapGesture(count: 1, perform: onSingleTap)
                }
                .overlay {
                    ZStack {
                        CardHoverQuickActions(
                            isVisible: isHovered,
                            viewTooltip: "Visualizar print",
                            copyTooltip: "Copiar imagem",
                            onView: onSingleTap,
                            onCopy: onCopy
                        )

                        VStack {
                            HStack(spacing: 6) {
                                Spacer()
                                CardFormatBadgePill(label: formatBadgeLabel)
                                Menu {
                                    Button(action: onCopy) {
                                        Label("Copiar imagem", systemImage: "doc.on.doc")
                                    }

                                    Button {
                                        shareItems = [shot.fileURL]
                                    } label: {
                                        Label("Compartilhar…", systemImage: "square.and.arrow.up")
                                    }

                                    Button(action: onSave) {
                                        Label("Salvar como…", systemImage: "arrow.down.to.line")
                                    }

                                    Button(action: onReveal) {
                                        Label("Mostrar no Finder", systemImage: "folder")
                                    }

                                    Divider()

                                    Button(role: .destructive, action: onDelete) {
                                        Label("Mover para o Lixo", systemImage: "trash")
                                    }
                                } label: {
                                    Image(systemName: "ellipsis")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(Color.primary)
                                        .frame(width: 28, height: 28)
                                        .modifier(CardFloatingGlassCircleModifier(accentFill: nil))
                                }
                                .tint(Color.uishotInk)
                                .menuStyle(.borderlessButton)
                                .menuIndicator(.hidden)
                                .fixedSize()
                                .background(MacSharePickerAnchor(items: $shareItems))
                                .help("Opções do print")
                            }
                            .padding(8)
                            Spacer()
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(isHovered ? Color.uishotBorderStrong : Color.uishotBorder, lineWidth: 1)
                )
                .shadow(color: .black.opacity(isHovered ? 0.42 : 0.28), radius: isHovered ? 14 : 8, y: 4)
                .onHover { hovering in
                    withAnimation(.easeOut(duration: 0.14)) {
                        isHovered = hovering
                    }
                }

            VStack(alignment: .leading, spacing: 2) {
                TextField("Nome do print", text: $nameDraft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.uishotInk)
                    .lineLimit(1)
                    .focused($isNameFocused)
                    .onSubmit { commitName() }

                Text("\(shot.displayTheme) · \(shot.scale)x · \(shot.formattedSize)")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Color.uishotInkSecondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 2)
        }
        .onAppear {
            nameDraft = title
        }
        .onChange(of: title) { _, newValue in
            if !isNameFocused {
                nameDraft = newValue
            }
        }
        .onChange(of: isNameFocused) { _, focused in
            if !focused {
                commitName()
            }
        }
    }

    private func commitName() {
        let trimmed = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            nameDraft = title
            return
        }
        if trimmed != title {
            onRename(trimmed)
        }
    }
}

private struct LibraryExportedMediaCard: View {
    let media: StudioExportedMedia
    let onSingleTap: () -> Void
    let onDoubleTap: () -> Void
    let onCopy: () -> Void
    let onRename: (String) -> Void
    let onSave: () -> Void
    let onReveal: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false
    @State private var shareItems: [URL] = []
    @State private var nameDraft: String = ""
    @FocusState private var isNameFocused: Bool

    private var previewImage: NSImage? {
        if let thumb = NSImage(contentsOfFile: media.thumbnailPath) {
            return thumb
        }
        if media.kind == .gif {
            return NSImage(contentsOfFile: media.filePath)
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.uishotSubtleFill)

                        if let nsImage = previewImage {
                            Image(nsImage: nsImage)
                                .resizable()
                                .scaledToFill()
                        } else {
                            Image(systemName: media.kind == .gif ? "photo.on.rectangle" : "film")
                                .font(.system(size: 26, weight: .light))
                                .foregroundStyle(Color.uishotInkMuted)
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .onTapGesture(count: 2, perform: onDoubleTap)
                    .onTapGesture(count: 1, perform: onSingleTap)
                }
                .overlay {
                    ZStack {
                        CardHoverQuickActions(
                            isVisible: isHovered,
                            viewTooltip: media.kind == .gif ? "Visualizar GIF" : "Visualizar vídeo",
                            copyTooltip: media.kind == .gif ? "Copiar GIF" : "Copiar vídeo (MP4)",
                            onView: onSingleTap,
                            onCopy: onCopy
                        )

                        VStack {
                            HStack(spacing: 6) {
                                Spacer()
                                CardFormatBadgePill(label: media.kind.badgeLabel)
                                Menu {
                                    Button(action: onSingleTap) {
                                        Label("Visualizar", systemImage: "eye")
                                    }

                                    Button(action: onDoubleTap) {
                                        Label("Quick Look", systemImage: "arrow.up.left.and.arrow.down.right")
                                    }

                                    Button(action: onCopy) {
                                        Label(
                                            media.kind == .gif ? "Copiar GIF" : "Copiar vídeo (MP4)",
                                            systemImage: "doc.on.doc"
                                        )
                                    }

                                    Button {
                                        shareItems = [media.fileURL]
                                    } label: {
                                        Label("Compartilhar…", systemImage: "square.and.arrow.up")
                                    }

                                    Button(action: onSave) {
                                        Label("Salvar como…", systemImage: "arrow.down.to.line")
                                    }

                                    Button(action: onReveal) {
                                        Label("Mostrar no Finder", systemImage: "folder")
                                    }

                                    Divider()

                                    Button(role: .destructive, action: onDelete) {
                                        Label("Mover para o Lixo", systemImage: "trash")
                                    }
                                } label: {
                                    Image(systemName: "ellipsis")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(Color.primary)
                                        .frame(width: 28, height: 28)
                                        .modifier(CardFloatingGlassCircleModifier(accentFill: nil))
                                }
                                .tint(Color.uishotInk)
                                .menuStyle(.borderlessButton)
                                .menuIndicator(.hidden)
                                .fixedSize()
                                .background(MacSharePickerAnchor(items: $shareItems))
                                .help("Opções do arquivo")
                            }
                            .padding(8)

                            Spacer()

                            HStack {
                                Text("\(media.kind.badgeLabel) · \(FlowExporter.formatDuration(media.duration))")
                                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(Color.primary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3.5)
                                    .modifier(CardFloatingGlassCapsuleModifier())

                                Spacer()

                                Text(media.formattedSize)
                                    .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                                    .foregroundStyle(Color.primary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3.5)
                                    .modifier(CardFloatingGlassCapsuleModifier())
                            }
                            .padding(8)
                            .allowsHitTesting(false)
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(isHovered ? Color.uishotBorderStrong : Color.uishotBorder, lineWidth: 1)
                )
                .shadow(color: .black.opacity(isHovered ? 0.42 : 0.28), radius: isHovered ? 14 : 8, y: 4)
                .onHover { hovering in
                    withAnimation(.easeOut(duration: 0.14)) {
                        isHovered = hovering
                    }
                }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Image(systemName: media.kind == .gif ? "photo.on.rectangle" : "film")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.uishotBrand)

                    TextField("Nome do arquivo", text: $nameDraft)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.uishotInk)
                        .lineLimit(1)
                        .focused($isNameFocused)
                        .onSubmit { commitName() }
                }

                Text("\(media.kind.badgeLabel) · \(FlowExporter.formatDuration(media.duration)) · \(media.formattedSize)")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Color.uishotInkSecondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 2)
        }
        .onAppear {
            nameDraft = media.name
        }
        .onChange(of: media.name) { _, newValue in
            if !isNameFocused {
                nameDraft = newValue
            }
        }
        .onChange(of: isNameFocused) { _, focused in
            if !focused {
                commitName()
            }
        }
    }

    private func commitName() {
        let trimmed = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            nameDraft = media.name
            return
        }
        if trimmed != media.name {
            onRename(trimmed)
        }
    }
}

private struct LibraryTakeCard: View {
    let take: SavedFlowTake
    let onOpen: () -> Void
    let onRename: (String) -> Void
    let onCopyGif: () -> Void
    let onCopyVideo: () -> Void
    let onReveal: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false
    @State private var nameDraft: String = ""
    @FocusState private var isNameFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.uishotSubtleFill)

                        if let nsImage = NSImage(contentsOf: take.thumbnailURL) {
                            Image(nsImage: nsImage)
                                .resizable()
                                .scaledToFill()
                        } else {
                            Image(systemName: "film")
                                .font(.system(size: 26, weight: .light))
                                .foregroundStyle(Color.uishotInkMuted)
                        }
                    }
                }
                .overlay {
                    ZStack {
                        if isHovered {
                            Text("Abrir na ilha")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(Color.primary)
                                .padding(.horizontal, 13)
                                .padding(.vertical, 7)
                                .modifier(CardFloatingGlassCapsuleModifier())
                                .shadow(color: .black.opacity(0.16), radius: 8, y: 3)
                                .allowsHitTesting(false)
                        }

                        VStack {
                            HStack(spacing: 6) {
                                Spacer()
                                CardFormatBadgePill(label: "VÍDEO")
                                Menu {
                                    Button(action: onOpen) {
                                        Label("Abrir na ilha", systemImage: "slider.horizontal.3")
                                    }

                                    Button(action: onCopyGif) {
                                        Label("Copiar GIF", systemImage: "photo.on.rectangle")
                                    }

                                    Button(action: onCopyVideo) {
                                        Label("Copiar vídeo (MP4)", systemImage: "doc.on.doc")
                                    }

                                    Button(action: onReveal) {
                                        Label("Mostrar no Finder", systemImage: "folder")
                                    }

                                    Divider()

                                    Button(role: .destructive, action: onDelete) {
                                        Label("Mover para o Lixo", systemImage: "trash")
                                    }
                                } label: {
                                    Image(systemName: "ellipsis")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(Color.primary)
                                        .frame(width: 28, height: 28)
                                        .modifier(CardFloatingGlassCircleModifier(accentFill: nil))
                                }
                                .tint(Color.uishotInk)
                                .menuStyle(.borderlessButton)
                                .menuIndicator(.hidden)
                                .fixedSize()
                                .help("Opções do vídeo")
                            }
                            .padding(8)

                            Spacer()

                            HStack {
                                Text(FlowExporter.formatDuration(take.duration))
                                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(Color.primary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3.5)
                                    .modifier(CardFloatingGlassCapsuleModifier())

                                Spacer()

                                if take.hasAudio || take.hasWebcam || take.hasTranscript {
                                    HStack(spacing: 4) {
                                        if take.hasAudio { Image(systemName: "mic.fill") }
                                        if take.hasWebcam { Image(systemName: "video.fill") }
                                        if take.hasTranscript { Image(systemName: "captions.bubble.fill") }
                                    }
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(Color.primary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3.5)
                                    .modifier(CardFloatingGlassCapsuleModifier())
                                }
                            }
                            .padding(8)
                            .allowsHitTesting(false)
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(
                            isHovered ? Color.uishotBrand.opacity(0.85) : Color.uishotBorder,
                            lineWidth: isHovered ? 1.5 : 1
                        )
                )
                .shadow(color: .black.opacity(isHovered ? 0.42 : 0.28), radius: isHovered ? 14 : 8, y: 4)
                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .onTapGesture(perform: onOpen)
                .onHover { hovering in
                    withAnimation(.easeOut(duration: 0.14)) {
                        isHovered = hovering
                    }
                }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.uishotBrand)

                    TextField("Nome do vídeo", text: $nameDraft)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.uishotInk)
                        .lineLimit(1)
                        .focused($isNameFocused)
                        .onSubmit { commitName() }
                }

                Text("Projeto · \(take.stepCount) \(take.stepCount == 1 ? "passo" : "passos") · \(take.formattedDate)")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Color.uishotInkSecondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 2)
        }
        .onAppear {
            nameDraft = take.name
        }
        .onChange(of: take.name) { _, newValue in
            if !isNameFocused {
                nameDraft = newValue
            }
        }
        .onChange(of: isNameFocused) { _, focused in
            if !focused {
                commitName()
            }
        }
    }

    private func commitName() {
        let trimmed = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            nameDraft = take.name
            return
        }
        if trimmed != take.name {
            onRename(trimmed)
        }
    }
}

// MARK: - Palco Expandido de Mídia Exportada (GIF / MP4)

private struct ExpandedExportedMediaStageView: View {
    let media: StudioExportedMedia
    let onDoubleTap: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        ZStack {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    onDismiss()
                }

            VStack(spacing: 12) {
                Group {
                    if media.kind == .mp4 {
                        LoopingVideoPlayerView(url: media.fileURL)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Color.uishotBorderStrong, lineWidth: 0.75)
                            )
                            .shadow(color: .black.opacity(0.45), radius: 28, y: 12)
                    } else {
                        AnimatedGifImageView(url: media.fileURL)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Color.uishotBorderStrong, lineWidth: 0.75)
                            )
                            .shadow(color: .black.opacity(0.45), radius: 28, y: 12)
                            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .onTapGesture(count: 2) {
                                onDoubleTap()
                            }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 44)
                .padding(.top, 24)

                Text("Clique duas vezes para abrir na visualização do sistema · Esc para voltar")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.uishotInkMuted)
                    .padding(.bottom, 16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct LoopingVideoPlayerView: NSViewRepresentable {
    let url: URL

    final class Coordinator {
        var currentURL: URL?
        var loopObserver: NSObjectProtocol?
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .floating
        view.showsFullScreenToggleButton = true
        view.videoGravity = .resizeAspect
        configure(view: view, coordinator: context.coordinator, with: url)
        return view
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        if context.coordinator.currentURL != url {
            configure(view: nsView, coordinator: context.coordinator, with: url)
        }
    }

    static func dismantleNSView(_ nsView: AVPlayerView, coordinator: Coordinator) {
        if let observer = coordinator.loopObserver {
            NotificationCenter.default.removeObserver(observer)
            coordinator.loopObserver = nil
        }
        nsView.player?.pause()
        nsView.player = nil
        coordinator.currentURL = nil
    }

    private func configure(view: AVPlayerView, coordinator: Coordinator, with url: URL) {
        if let observer = coordinator.loopObserver {
            NotificationCenter.default.removeObserver(observer)
            coordinator.loopObserver = nil
        }
        view.player?.pause()

        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        view.player = player
        coordinator.currentURL = url

        coordinator.loopObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak player] _ in
            player?.seek(to: .zero)
            player?.play()
        }
        player.play()
    }
}

private struct AnimatedGifImageView: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> NSImageView {
        let view = NSImageView()
        view.animates = true
        view.imageScaling = .scaleProportionallyUpOrDown
        view.imageAlignment = .alignCenter
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        view.image = NSImage(contentsOf: url)
        return view
    }

    func updateNSView(_ nsView: NSImageView, context: Context) {
        nsView.image = NSImage(contentsOf: url)
        nsView.animates = true
    }
}

// MARK: - Componentes de Breadcrumb e Ações do Overlay

private struct LibraryBreadcrumbLink: View {
    let title: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(isHovered ? Color.uishotInk : Color.uishotInkSecondary)
                .lineLimit(1)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
    }
}

private struct LibraryFilterCapsule: View {
    @Binding var selection: SessionContentFilter
    @Namespace private var activeNamespace

    var body: some View {
        HStack(spacing: 2) {
            ForEach(SessionContentFilter.allCases) { filter in
                let isSelected = selection == filter
                Button {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                        selection = filter
                    }
                } label: {
                    Text(filter.rawValue)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? Color.white : Color.uishotInkSecondary)
                        .padding(.horizontal, 11)
                        .frame(height: 22)
                        .background {
                            if isSelected {
                                Capsule(style: .continuous)
                                    .fill(Color.uishotBrand)
                                    .overlay(
                                        Capsule(style: .continuous)
                                            .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.75)
                                    )
                                    .matchedGeometryEffect(id: "libraryFilterActive", in: activeNamespace)
                            }
                        }
                        .contentShape(Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .frame(height: 28)
        .background(
            Capsule(style: .continuous)
                .fill(Color.uishotSubtleFill)
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(Color.uishotBorder, lineWidth: 0.75)
        )
    }
}

private struct LibraryActionCapsuleButton: View {
    let title: String
    let systemImage: String?
    let isProminent: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 11, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(isProminent ? Color.white : Color.uishotInk)
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(
                Capsule(style: .continuous)
                    .fill(
                        isProminent
                            ? Color.uishotBrand.opacity(isHovered ? 0.92 : 1.0)
                            : (isHovered ? Color.uishotCardHoverFill : Color.uishotSubtleFill)
                    )
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(
                        isProminent ? Color.white.opacity(0.22) : Color.uishotBorder,
                        lineWidth: 0.75
                    )
            )
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
    }
}

struct ProjectsFolderSetupSheet: View {
    @Bindable var vm: StudioViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(systemName: "folder.badge.plus")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(Color.uishotBrand)
                    .frame(width: 44, height: 44)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.uishotBrand.opacity(0.12))
                    )

                VStack(alignment: .leading, spacing: 3) {
                    Text("Pasta de projetos do uishot")
                        .font(.system(size: 16, weight: .semibold))
                    Text("Salvamento automático por sessão")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }

            Text("Assim como em um editor de vídeo, seus prints, vídeos, áudios, legendas e ajustes ficam salvos automaticamente nessa pasta, organizados por sessão, para você retomar depois sem perder nada.")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                Image(systemName: "folder.fill")
                    .foregroundStyle(Color.uishotAccent)
                Text(vm.projectsLibraryDisplayPath)
                    .font(.system(size: 12.5))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Button("Escolher outra pasta…") {
                    vm.chooseProjectsLibraryDirectory(confirmOnboarding: true)
                }
                .controlSize(.small)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
            )

            HStack {
                Spacer()
                Button("Usar esta pasta") {
                    vm.confirmProjectsLibraryDirectory(vm.projectsLibraryDirectory)
                }
                .buttonStyle(.borderedProminent)
                .tint(.uishotBrand)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 460)
    }
}
