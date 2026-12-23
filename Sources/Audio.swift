import AVFoundation
import Speech

@MainActor
final class Dictation {
    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var generation = UUID()
    private var timer: Task<Void, Never>?

    func stop() {
        generation = UUID()
        timer?.cancel()
        timer = nil
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        task = nil
        request = nil
        engine = nil
    }

    func start(update: @escaping (String) -> Void, end: @escaping (String?) -> Void) async throws {
        stop()
        let ticket = generation
        let permission = await withCheckedContinuation { c in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) }
        }
        guard generation == ticket else { return }
        guard permission == .authorized else {
            throw Problem("请在系统设置的“隐私与安全性”中允许窗语开源版使用语音识别。")
        }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh_CN")),
              recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
            throw Problem("这台 Mac 暂时无法离线识别普通话，请检查系统听写语言或使用键盘输入。")
        }
        let allowed = await AVCaptureDevice.requestAccess(for: .audio)
        guard generation == ticket else { return }
        guard allowed else { throw Problem("请在系统设置的“隐私与安全性”中允许窗语开源版使用麦克风。") }
        let audio = AVAudioEngine()
        let input = audio.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else { throw Problem("找不到可用的麦克风。") }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.requiresOnDeviceRecognition = true
        req.shouldReportPartialResults = true
        req.addsPunctuation = true
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in req.append(buffer) }
        engine = audio
        request = req
        task = recognizer.recognitionTask(with: req) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let complete = result?.isFinal == true
            Task { @MainActor in
                guard let self, self.generation == ticket else { return }
                if let text, !text.isEmpty { update(text) }
                if complete || error != nil {
                    self.stop()
                    end(complete ? nil : "听写已结束，请检查语音输入或系统的普通话听写资源。")
                }
            }
        }
        audio.prepare()
        do { try audio.start() } catch { stop(); throw error }
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(55))
            guard let self, generation == ticket else { return }
            self.stop()
            end(nil)
        }
    }
}
