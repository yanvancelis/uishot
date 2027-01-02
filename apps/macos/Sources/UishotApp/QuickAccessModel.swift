import AppKit
import Observation
import QuickAccessKit
import SwiftUI

extension CaptureItem {
    init(shot: StudioShot) {
        self.init(
            id: shot.id,
            kind: .image,
            fileURL: shot.fileURL,
            previewURL: shot.thumbURL,
            title: shot.customName ?? shot.filename,
            createdAt: shot.createdAt,
            pixelWidth: Int(shot.pixelWidth),
            pixelHeight: Int(shot.pixelHeight)
        )
    }
}

/// Estado da miniatura flutuante pós-captura. A lógica pura (pilha, timer, preferências, gesto)
/// vive em `QuickAccessKit`; aqui só ficam a orquestração e a ponte com a UI.
@Observable
@MainActor
final class QuickAccessModel {
    static let shared = QuickAccessModel()

    @ObservationIgnored private let store = QuickAccessSettingsStore()

    var settings: QuickAccessSettings {
        didSet {
            guard settings != oldValue else { return }
            store.save(settings)
            applySettingsChange(from: oldValue)
        }
    }

    private(set) var stack = QuickAccessStack()
    private(set) var isPresented = false
    var swipeOffset: CGFloat = 0
    var feedback: String?

    var isHovering = false {
        didSet { syncPause() }
    }
    var isDragging = false {
        didSet { syncPause() }
    }

    @ObservationIgnored private var timer: QuickAccessDismissTimer
    @ObservationIgnored private var panelVisible = false
    @ObservationIgnored private var tickTask: Task<Void, Never>?
    @ObservationIgnored private var closeTask: Task<Void, Never>?
    @ObservationIgnored private var feedbackTask: Task<Void, Never>?

    private init() {
        let loaded = QuickAccessSettingsStore().load()
        settings = loaded
        timer = QuickAccessDismissTimer(timeout: loaded.timeout)
    }

    var items: [CaptureItem] { stack.items }

    // MARK: - Entrada

    /// Mostra (ou acrescenta à pilha) um item recém-capturado. Não faz nada se a miniatura estiver desativada.
    func present(_ item: CaptureItem) {
        guard settings.isEnabled else { return }
        closeTask?.cancel()
        closeTask = nil

        stack.pruneMissing()
        stack.add(item)
        swipeOffset = 0
        timer.restart(timeout: settings.timeout)
        syncPause()

        if panelVisible {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) { isPresented = true }
        } else {
            panelVisible = true
            QuickAccessPanelController.shared.show()
            Task { @MainActor [weak self] in
                withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
                    self?.isPresented = true
                }
            }
        }
        startTicking()
    }

    // MARK: - Saída

    /// Fecha a miniatura inteira. `exitOffset` faz o cartão deslizar para fora (gesto de swipe).
    func dismissAll(exitOffset: CGFloat? = nil) {
        guard panelVisible else { return }
        tickTask?.cancel()
        tickTask = nil
        withAnimation(.easeIn(duration: 0.2)) {
            isPresented = false
            if let exitOffset { swipeOffset = exitOffset }
        }
        closeTask?.cancel()
        closeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(240))
            guard let self, !Task.isCancelled else { return }
            self.stack.removeAll()
            self.isHovering = false
            self.isDragging = false
            self.swipeOffset = 0
            self.feedback = nil
            self.panelVisible = false
            self.closeTask = nil
            QuickAccessPanelController.shared.hide()
        }
    }

    func dismiss(itemID: CaptureItem.ID) {
        stack.remove(id: itemID)
        if stack.isEmpty {
            dismissAll()
        }
    }

    // MARK: - Gestos

    func updateSwipe(translation: CGFloat) {
        swipeOffset = QuickAccessSwipePolicy.visualOffset(forTranslation: translation, corner: settings.corner)
    }

    func endSwipe(translation: CGFloat) {
        let corner = settings.corner
        if QuickAccessSwipePolicy.shouldDismiss(translation: translation, corner: corner) {
            dismissAll(exitOffset: corner.isRight ? 360 : -360)
        } else {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { swipeOffset = 0 }
        }
    }

    func dragFinished(success: Bool) {
        isDragging = false
        if success { dismissAll() }
    }

    // MARK: - Ações rápidas (valem para o item único ou para a pilha inteira)

    func copyAll() {
        stack.pruneMissing()
        guard !stack.isEmpty else { return }
        flash(QuickAccessActions.copy(stack.items))
    }

    func revealAll() {
        stack.pruneMissing()
        guard !stack.isEmpty else { return }
        QuickAccessActions.reveal(stack.items)
    }

    func quickLookAll() {
        stack.pruneMissing()
        guard !stack.isEmpty else { return }
        QuickAccessActions.quickLook(stack.items)
    }

    func openInGallery() {
        QuickAccessActions.openInGallery(vm: StudioViewModel.shared)
        dismissAll()
    }

    func flash(_ message: String) {
        feedback = message
        feedbackTask?.cancel()
        feedbackTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(1400))
            guard !Task.isCancelled else { return }
            self?.feedback = nil
        }
    }

    // MARK: - Internos

    private func applySettingsChange(from old: QuickAccessSettings) {
        if !settings.isEnabled {
            dismissAll()
            return
        }
        if settings.corner != old.corner, panelVisible {
            QuickAccessPanelController.shared.reposition(animated: true)
        }
        if settings.timeout != old.timeout, panelVisible {
            timer.restart(timeout: settings.timeout)
        }
    }

    private func syncPause() {
        timer.setPaused(isHovering || isDragging)
    }

    private func startTicking() {
        tickTask?.cancel()
        tickTask = Task { @MainActor [weak self] in
            let clock = ContinuousClock()
            var last = clock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, !Task.isCancelled else { return }
                let now = clock.now
                let delta = now - last
                last = now
                let seconds = Double(delta.components.seconds) + Double(delta.components.attoseconds) / 1e18
                if self.timer.advance(by: seconds) {
                    self.dismissAll()
                    return
                }
            }
        }
    }
}
