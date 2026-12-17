import Foundation
import XiaoyaCore

// MARK: - OS-Level Window Lifecycle Delegates (Phase 1B: ChineseStudy, LearningResources, HanziHelper)

extension ChineseStudyController: XiaoyaWindowLifecycleDelegate {
    func windowDidEnterBackground(reason: XiaoyaBackgroundReason) {
        // Pause all active media, voice capture, AI tasks, and camera workbench while keeping learning progress intact.
        cancelActiveAITask()
        stopDictationPlayback()
        stopRecitationPlayback()
        stopReadingMedia()
        stopVoiceWordLoop(cancelPendingFinal: true)
        activeCaptureMode = nil
    }

    func windowReleaseResources(_ resources: XiaoyaResourceClaims) {
        if resources.contains(.camera) {
            activeCaptureMode = nil
        }
        if resources.contains(.microphone) {
            stopVoiceWordLoop(cancelPendingFinal: true)
        }
        if resources.contains(.audioPlayback) {
            stopDictationPlayback()
            stopRecitationPlayback()
            stopReadingMedia()
        }
    }

    func windowWillTerminate(reason: XiaoyaTerminationReason) {
        cleanupOnClose()
        activeCaptureMode = nil
        aiGradingVisual = nil
        inspectingStrokeWord = nil
        showWordEntrySheet = false
    }

    func windowHandleEscapeKey() -> Bool {
        if activeCaptureMode != nil || aiGradingVisual != nil {
            activeCaptureMode = nil
            if isRunningAI {
                cancelActiveAITask()
            } else {
                aiGradingVisual = nil
            }
            return true
        }
        if inspectingStrokeWord != nil {
            inspectingStrokeWord = nil
            return true
        }
        if showWordEntrySheet {
            showWordEntrySheet = false
            return true
        }
        if showTodayDictationReport {
            showTodayDictationReport = false
            return true
        }
        if screen == .dictation {
            stopDictationPlayback()
            screen = .home
            return true
        }
        return false
    }
}

extension LearningResourcesController: XiaoyaWindowLifecycleDelegate {
    func windowDidEnterBackground(reason: XiaoyaBackgroundReason) {
        // Pause active video/audio playback while preserving shelf, folder, PDF, and reading state for instant Dock restore.
        stopAndReleaseMedia()
        fullscreenVideo = nil
    }

    func windowReleaseResources(_ resources: XiaoyaResourceClaims) {
        if resources.contains(.audioPlayback) || resources.contains(.microphone) {
            stopAndReleaseMedia()
        }
    }

    func windowWillTerminate(reason: XiaoyaTerminationReason) {
        cleanupOnClose()
        stage = nil
    }

    func windowHandleEscapeKey() -> Bool {
        if openedAudioFile != nil {
            closeAudioFilePlayer()
            return true
        }
        if imageGallery != nil {
            imageGallery = nil
            return true
        }
        if pdfReader != nil {
            pdfReader = nil
            return true
        }
        if fullscreenVideo != nil {
            fullscreenVideo = nil
            return true
        }
        return false
    }
}

extension HanziController: XiaoyaWindowLifecycleDelegate {
    func windowReleaseResources(_ resources: XiaoyaResourceClaims) {
        if resources.contains(.microphone) || resources.contains(.audioPlayback) {
            endHoldToTalk(forceCancel: true)
        }
    }

    func windowWillTerminate(reason: XiaoyaTerminationReason) {
        endHoldToTalk(forceCancel: true)
    }
}

// MARK: - Phase 1C Lifecycle Delegates: CastReceiver & PraiseArchive

extension CastSessionManager: XiaoyaWindowLifecycleDelegate {
    func windowDidBecomeActive(route: String?, restoredFromBackground: Bool) {
        activateReceiverWindow()
    }

    func windowReleaseResources(_ resources: XiaoyaResourceClaims) {
        if resources.contains(.castReceiver) && !sessionState.isStreaming {
            deactivateReceiverWindow()
        }
    }

    func windowWillTerminate(reason: XiaoyaTerminationReason) {
        deactivateReceiverWindow()
    }
}

extension HomeworkPraiseService: XiaoyaWindowLifecycleDelegate {
    func windowWillTerminate(reason: XiaoyaTerminationReason) {
        if isArchivePresented {
            closeArchive()
        }
    }
}
