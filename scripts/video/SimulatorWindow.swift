// macOS 15+, hosted disposable iPhone 17 only. No display filter or permission requests.
import AppKit
import ApplicationServices
import AVFoundation
import CryptoKit
import ScreenCaptureKit

private let width = 1206, height = 2622

private func check(_ ok: Bool, _ reason: String) throws {
    if !ok { throw NSError(domain: "Journal.Window", code: 1, userInfo: [NSLocalizedDescriptionKey:reason]) }
}

private func diagnostic(_ message: String) {
    FileHandle.standardError.write(Data((message + "\n").utf8))
}

private func fail(_ message: String) -> Never {
    diagnostic(message)
    exit(1)
}

@MainActor private func displayGeometry() {
    // Read only the host's public geometry. Never capture the desktop,
    // modify a display mode, or interpret host scaling as device pixels.
    let main = CGMainDisplayID()
    diagnostic("Main display pixels=\(CGDisplayPixelsWide(main))x\(CGDisplayPixelsHigh(main))")
    for (index, screen) in NSScreen.screens.enumerated() {
        let points = screen.frame.size, visible = screen.visibleFrame.size
        let backing = screen.convertRectToBacking(screen.frame).size
        diagnostic("Display \(index): points=\(points.width)x\(points.height) " +
                   "visiblePoints=\(visible.width)x\(visible.height) " +
                   "backingPixels=\(backing.width)x\(backing.height) scale=\(screen.backingScaleFactor)")
    }
}

private func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
    var result: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, key as CFString, &result) == .success ? result : nil
}

// Only use the public Simulator Window > Pixel Accurate menu, if already trusted.
private func pixelAccurate(_ pid: pid_t) throws {
    try check(AXIsProcessTrusted(), "Pixel Accurate required, no existing AX access")
    let app = AXUIElementCreateApplication(pid)
    guard let bar = attribute(app, kAXMenuBarAttribute), CFGetTypeID(bar) == AXUIElementGetTypeID() else {
        throw NSError(domain: "Missing Simulator menu bar", code: 1)
    }
    var node = bar as! AXUIElement
    for label in ["Window", "Pixel Accurate"] {
        let children = attribute(node, kAXChildrenAttribute) as? [AXUIElement] ?? []
        let items = children.filter { (attribute($0, kAXTitleAttribute) as? String) == label }
        try check(items.count == 1, "Ambiguous or missing Simulator menu item \(label)")
        node = items[0]
        if label == "Window" {
            let menu = attribute(node, kAXChildrenAttribute) as? [AXUIElement] ?? []
            try check(menu.count == 1, "Ambiguous Window submenu")
            node = menu[0]
        }
    }
    let enabled = (attribute(node, kAXEnabledAttribute) as? NSNumber)?.boolValue
    diagnostic("Pixel Accurate enabled=\(enabled.map { String(describing:$0) } ?? "unavailable")")
    try check(enabled != false, "Simulator Pixel Accurate menu item disabled")
    let result = AXUIElementPerformAction(node, kAXPressAction as CFString)
    diagnostic("Pixel Accurate AX result=\(result.rawValue)")
    try check(result == .success, "Simulator did not accept Pixel Accurate")
}

private func simulator(_ bundle: URL) async throws -> SCWindow {
    let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
    let windows = content.windows.filter {
        $0.owningApplication?.bundleIdentifier == "com.apple.iphonesimulator" &&
        $0.windowLayer == 0 && $0.isOnScreen &&
        ["Journal pack", "Journal pack – iOS 26.2", "Journal pack - iOS 26.2"].contains($0.title ?? "")
    }
    try check(windows.count == 1, "Expected one visible Journal pack window in the selected Simulator")
    let w = windows[0]
    let app = NSRunningApplication(processIdentifier: w.owningApplication!.processID)
    try check(app?.bundleURL?.resolvingSymlinksInPath().path == bundle.resolvingSymlinksInPath().path,
              "Simulator does not belong to selected Xcode")
    return w
}

// SCContentFilter uses screen points; its pointPixelScale is the actual
// selected window's conversion, not the device's assumed 3x scale.
private func viewport(_ window: SCWindow, _ filter: SCContentFilter, _ phase: String) throws -> (w:Int,h:Int) {
    let rect = filter.contentRect
    let scale = CGFloat(filter.pointPixelScale)
    let pixelWidth = rect.width * scale, pixelHeight = rect.height * scale
    diagnostic("\(phase): window=\(window.windowID) framePoints=\(window.frame.width)x\(window.frame.height) " +
               "contentPoints=\(rect.width)x\(rect.height) pointPixelScale=\(scale) " +
               "contentPixels=\(pixelWidth)x\(pixelHeight)")
    try check(scale.isFinite && scale > 0 && pixelWidth.isFinite && pixelHeight.isFinite &&
              pixelWidth >= 0 && pixelHeight >= 0 &&
              pixelWidth <= CGFloat(Int32.max) && pixelHeight <= CGFloat(Int32.max),
              "Invalid selected Simulator window geometry")
    return (Int(pixelWidth.rounded()), Int(pixelHeight.rounded()))
}

private func nativeViewport(_ size: (w:Int,h:Int)) -> Bool {
    (width...width+350).contains(size.w) && (height...height+550).contains(size.h)
}

@MainActor private func readyWindow(_ bundle: URL) async throws -> (SCWindow, SCContentFilter, Int, Int) {
    var window = try await simulator(bundle)
    let owner = window.owningApplication!.processID
    var filter = SCContentFilter(desktopIndependentWindow:window)
    var size = try viewport(window, filter, "Initial Simulator")
    if filter.contentRect.width*CGFloat(filter.pointPixelScale) < CGFloat(width) ||
       filter.contentRect.height*CGFloat(filter.pointPixelScale) < CGFloat(height) {
        // AX success does not prove that the window resize has settled.
        // Observe actual geometry within six seconds of the single action,
        // rather than a fixed delay. The enclosing recorder's 20s watchdog
        // still bounds any hung WindowServer or AX call.
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by:.seconds(6))
        try pixelAccurate(owner)
        while clock.now < deadline {
            let nextPoll = min(deadline, clock.now.advanced(by:.milliseconds(200)))
            try await clock.sleep(until:nextPoll,tolerance:.zero)
            try check(clock.now < deadline, "Pixel Accurate geometry readiness timed out at \(size.w)x\(size.h)")
            window = try await simulator(bundle)
            try check(window.owningApplication?.processID == owner, "Simulator process changed during resize")
            filter = SCContentFilter(desktopIndependentWindow:window)
            size = try viewport(window, filter, "After Pixel Accurate")
            try check(clock.now < deadline, "Pixel Accurate geometry readiness timed out at \(size.w)x\(size.h)")
            if nativeViewport(size) { break }
        }
        try check(clock.now < deadline, "Pixel Accurate geometry readiness timed out at \(size.w)x\(size.h)")
    }
    try check(nativeViewport(size),
              "No full-resolution viewport in \(size.w)x\(size.h) Simulator window")
    return (window, filter, size.w, size.h)
}

// Find a 1:1 integer crop of the device display in the window. No image scaling.
// Reference is an independent simctl PNG decoded into BGRA, never a video source.
private func locate(_ pixels: UnsafePointer<UInt8>, _ stride: Int, _ w: Int, _ h: Int,
                    _ reference: Data, _ mismatch: inout [String:Any]) throws -> (Int,Int) {
    try check(reference.count == width*height*4, "Invalid reference")
    return try reference.withUnsafeBytes { raw in
        let ref = raw.bindMemory(to: UInt8.self).baseAddress!
        var best = Int.max, second = Int.max, bx = 0, by = 0
        var probes: [(Int,Int)] = []
        for y in Swift.stride(from: 39, to: height-40, by: 67) {
            for x in Swift.stride(from: 36, to: width-36, by: 59) {
                probes.append((y*stride+x*4, (y*width+x)*4))
            }
        }
        for dy in 0...(h-height) {
            for dx in 0...(w-width) {
                let origin = dy*stride+dx*4
                var score = 0
                for (window, device) in probes {
                    for k in 0..<3 {
                        score += abs(Int(pixels[origin+window+k]) - Int(ref[device+k]))
                    }
                    if score >= second { break }
                }
                if score < best {
                    second = best
                    (best,bx,by) = (score,dx,dy)
                } else { second = min(score,second) }
            }
        }
        // Record diagnostics only on the same rejection path. Never change
        // the search, uniqueness requirement, threshold or source pixels.
        if !(best < probes.count*3*6 && best < second) {
            var sums = [0,0,0], counts = [0,0,0]
            var minAlpha = 255, maxAlpha = 0, nonOpaque = 0
            let origin = by*stride+bx*4
            for (window,device) in probes {
                let band = min(2, (device/(width*4))*3/height)
                for k in 0..<3 {
                    sums[band] += abs(Int(pixels[origin+window+k]) - Int(ref[device+k]))
                    counts[band] += 1
                }
                let alpha = Int(pixels[origin+window+3])
                minAlpha = min(minAlpha,alpha)
                maxAlpha = max(maxAlpha,alpha)
                nonOpaque += alpha < 255 ? 1 : 0
            }
            mismatch = ["best":best,"second":second,"threshold":probes.count*3*6,
                        "probes":probes.count,"bestOrigin":[bx,by],
                        "bandMeanAbsRGB":zip(sums,counts).map { Double($0.0)/Double(max(1,$0.1)) },
                        "probedAlphaMin":minAlpha,"probedAlphaMax":maxAlpha,"nonOpaqueProbes":nonOpaque]
            diagnostic("Viewport rejected: best=\(best) second=\(second) threshold=\(probes.count*3*6) " +
                       "origin=\(bx),\(by), probes=\(probes.count)")
        }
        try check(best < probes.count*3*6 && best < second, "Ambiguous or mismatched 1:1 viewport")
        return (bx,by)
    }
}

private final class Receiver: NSObject, SCStreamDelegate, SCStreamOutput {
    let queue = DispatchQueue(label: "journal.window.frames")
    let writer: AVAssetWriter
    let input: AVAssetWriterInput
    let adaptor: AVAssetWriterInputPixelBufferAdaptor
    let w: Int, h: Int, prefix: String, reference: Data
    var crop: (Int, Int)?
    var scale: Int32 = 0
    var ticks: [Int64] = []
    var receipt: [String:Any]

    init(_ path: String, _ codec: String, _ w: Int, _ h: Int, _ reference: Data,
         _ window: SCWindow, _ id: String) throws {
        self.w = w
        self.h = h
        self.reference = reference
        prefix = path
        receipt = ["window": Int(window.windowID), "device":id, "windowSize":[w,h],
                   "title":window.title ?? "", "codec":codec, "preflight":true]
        writer = try AVAssetWriter(outputURL: URL(fileURLWithPath:path), fileType:.mp4)
        let output: [String:Any] = [
            AVVideoCodecKey: codec == "hevc" ? AVVideoCodecType.hevc : AVVideoCodecType.h264,
            AVVideoWidthKey:width, AVVideoHeightKey:height,
            AVVideoCompressionPropertiesKey:[AVVideoAllowFrameReorderingKey:false,
                                             AVVideoAverageBitRateKey:18000000] as [String:Any]]
        input = AVAssetWriterInput(mediaType:.video, outputSettings:output)
        input.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:input, sourcePixelBufferAttributes:[
            kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String:width, kCVPixelBufferHeightKey as String:height,
            kCVPixelBufferIOSurfacePropertiesKey as String:[:] as [String:Any]])
        super.init()
        try check(writer.canApply(outputSettings:output, forMediaType:.video) && writer.canAdd(input),
                  "Unsupported native encoder settings")
        writer.add(input)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        fail("Stream stopped: \(error)")
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer,
                of type: SCStreamOutputType) {
        do { try append(sample,type) } catch { fail(error.localizedDescription) }
    }

    // One exact complete selected-window sample, on mismatch only. The raw
    // file is diagnostic (not a video source or a substitute match). Strip
    // row padding only; preserve every BGRA pixel including alpha.
    func rejectedSample(_ source: CVPixelBuffer, _ pixels: UnsafePointer<UInt8>, _ stride: Int,
                        _ pts: CMTime, _ frame: [SCStreamFrameInfo:Any],
                        _ mismatch: [String:Any]) throws {
        try check(stride >= w*4, "Invalid source row geometry")
        var data = Data(capacity:w*h*4)
        for row in 0..<h {
            data.append(pixels.advanced(by:row*stride),count:w*4)
        }
        func sha(_ bytes: Data) -> String {
            SHA256.hash(data:bytes).map { String(format:"%02x",$0) }.joined()
        }
        var detail: [String:Any] = ["window":receipt["window"]!, "device":receipt["device"]!,
                                   "size":[w,h],"pixelFormat":"32BGRA",
                                   "originalRowBytes":stride,"storedRowBytes":w*4,
                                   "bytes":data.count,"sha256":sha(data),
                                   "referenceBGRA_SHA256":sha(reference),
                                   "sourcePTS":pts.value,"sourceTimeScale":pts.timescale,
                                   "mismatch":mismatch]
        for (key,label) in [(SCStreamFrameInfo.contentRect,"contentRect"),
                            (.contentScale,"contentScale"),(.scaleFactor,"scaleFactor"),
                            (.screenRect,"screenRect")] {
            if let value = frame[key] { detail[label] = String(describing:value) }
        }
        if let space = CVImageBufferGetColorSpace(source)?.takeUnretainedValue(),
           let name = space.name {
            detail["colorSpaceName"] = String(describing:name)
        }
        let color = CVBufferCopyAttachments(source,.shouldPropagate) as? [String:Any] ?? [:]
        for key in [kCVImageBufferColorPrimariesKey, kCVImageBufferTransferFunctionKey,
                    kCVImageBufferYCbCrMatrixKey] {
            if let value = color[key as String] { detail[key as String] = String(describing:value) }
        }
        try data.write(to:URL(fileURLWithPath:prefix+".rejected.bgra"),options:.atomic)
        try JSONSerialization.data(withJSONObject:detail).write(
            to:URL(fileURLWithPath:prefix+".rejected.json"),options:.atomic)
        diagnostic("Saved one rejected native selected-window sample, not accepted evidence")
    }

    // A failed AVAssetWriter append is never repaired or retried. Retain
    // the exact accepted prefix and original failed sample timestamp only
    // as diagnostics (not the success ledger or a reconstructed movie).
    func saveWriterRejection(_ pts: CMTime, _ source: CVPixelBuffer, _ destination: CVPixelBuffer) {
        func errorDetails(_ error: Error, _ depth: Int) -> [String:Any] {
            let native = error as NSError
            var details: [String:Any] = ["domain":native.domain,"code":native.code,
                                         "description":native.localizedDescription]
            if let reason = native.localizedFailureReason { details["reason"] = reason }
            if depth < 3, let underlying = native.userInfo[NSUnderlyingErrorKey] as? Error {
                details["underlying"] = errorDetails(underlying,depth+1)
            }
            return details
        }
        var details = receipt
        let status = writer.status.rawValue
        let error = writer.error
        var failure: [String:Any] = ["diagnosticOnly":true,"stage":"pixel-buffer-append",
                              "acceptedSourceTicks":ticks,"rejectedSourcePTS":pts.value,
                              "rejectedTimeScale":pts.timescale,"rejectedEpoch":pts.epoch,
                              "writerStatus":status,"inputReadyAfterReject":input.isReadyForMoreMediaData,
                              "inputMediaTimeScale":input.mediaTimeScale,"movieTimeScale":writer.movieTimeScale,
                              "sourceSize":[CVPixelBufferGetWidth(source),CVPixelBufferGetHeight(source)],
                              "sourceRowBytes":CVPixelBufferGetBytesPerRow(source),
                              "sourcePixelFormat":CVPixelBufferGetPixelFormatType(source),
                              "encodedInputSize":[CVPixelBufferGetWidth(destination),CVPixelBufferGetHeight(destination)],
                              "encodedInputRowBytes":CVPixelBufferGetBytesPerRow(destination),
                              "encodedInputPixelFormat":CVPixelBufferGetPixelFormatType(destination)]
        if let error = error { failure["writerError"] = errorDetails(error,0) }
        else { failure["writerError"] = NSNull() }
        details["failure"] = failure
        diagnostic("Writer append rejected original PTS=\(pts.value)/\(pts.timescale) " +
                   "accepted=\(ticks.count) writerStatus=\(status) error=\(String(describing:error))")
        do {
            try JSONSerialization.data(withJSONObject:details).write(
                to:URL(fileURLWithPath:prefix+".writer-rejected.json"),options:.atomic)
        } catch {
            diagnostic("Could not save writer rejection diagnostics: \(error.localizedDescription)")
        }
    }

    func append(_ sample: CMSampleBuffer, _ type: SCStreamOutputType) throws {
        guard type == .screen, sample.isValid,
              let items = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary:false)
                  as? [[SCStreamFrameInfo:Any]],
              let raw = items.first?[.status] as? Int, let status = SCFrameStatus(rawValue:raw) else {
            fail("Invalid screen sample metadata")
        }
        if status == .idle || status == .started || status == .stopped { return }
        guard status == .complete, let source = sample.imageBuffer,
              (items.first?[.contentScale] as? NSNumber)?.doubleValue == 1,
              CVPixelBufferGetWidth(source) == w, CVPixelBufferGetHeight(source) == h,
              CVPixelBufferGetPixelFormatType(source) == kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(source,.readOnly) == kCVReturnSuccess else {
            fail("Incomplete, scaled, or resized Simulator frame")
        }
        defer { CVPixelBufferUnlockBaseAddress(source,.readOnly) }
        let pts = sample.presentationTimeStamp
        let pixels = CVPixelBufferGetBaseAddress(source)!.assumingMemoryBound(to: UInt8.self)
        let stride = CVPixelBufferGetBytesPerRow(source)
        try check(pts.isNumeric && pts.timescale > 0 && pts.epoch == 0, "No capture PTS")
        if ticks.isEmpty {
            var mismatch: [String:Any] = [:]
            do {
                crop = try locate(pixels,stride,w,h,reference,&mismatch)
            } catch {
                if !mismatch.isEmpty {
                    do { try rejectedSample(source,pixels,stride,pts,items.first!,mismatch) }
                    catch { diagnostic("Could not save mismatch diagnostics: \(error.localizedDescription)") }
                }
                throw error
            }
            scale = pts.timescale
            input.mediaTimeScale = scale
            writer.movieTimeScale = scale
            try check(writer.startWriting(), "Cannot start writer")
            writer.startSession(atSourceTime:pts)
        }
        try check(pts.timescale == scale && (ticks.last.map { pts.value > $0 } ?? true),
                  "Nonmonotonic complete sample or changed time base")
        guard input.isReadyForMoreMediaData, let pool = adaptor.pixelBufferPool else {
            fail("Writer back pressure before frame \(ticks.count)")
        }
        var output: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil,pool,&output) == kCVReturnSuccess,
              let destination = output, CVPixelBufferLockBaseAddress(destination,[]) == kCVReturnSuccess
        else { fail("No output pixel buffer") }
        let (x,y) = crop!
        let dst = CVPixelBufferGetBaseAddress(destination)!
        let dstStride = CVPixelBufferGetBytesPerRow(destination)
        for row in 0..<height {
            memcpy(dst.advanced(by:row*dstStride),pixels.advanced(by:(y+row)*stride+x*4),width*4)
        }
        CVPixelBufferUnlockBaseAddress(destination,[])
        if !adaptor.append(destination,withPresentationTime:pts) {
            saveWriterRejection(pts,source,destination)
            fail("Rejected original sample")
        }
        ticks.append(pts.value)
        if ticks.count == 1 {
            receipt["origin"] = [x,y]
            receipt["scale"] = scale
            receipt["first"] = pts.value
            try save(".ready")
        }
    }

    func save(_ suffix: String) throws {
        try JSONSerialization.data(withJSONObject:receipt).write(to:URL(fileURLWithPath:prefix+suffix),
                                                                options:.atomic)
    }
}

@main private struct SimulatorCapture {
    @MainActor static func main() async {
        // A swiftc command-line entry point does not run NSApplicationMain.
        // Establish the WindowServer connection before any Quartz preflight.
        _ = NSApplication.shared
        guard !NSScreen.screens.isEmpty else { fail("No graphical session for Simulator") }
        FileHandle.standardError.write(Data("AppKit connected to WindowServer\n".utf8))
        do { try await run() } catch { fail(error.localizedDescription) }
    }

    @MainActor static func run() async throws {
        let args = CommandLine.arguments
        try check(args.count == 6 && ["h264","hevc"].contains(args[2]), "Invalid capture arguments")
        try check(CGPreflightScreenCaptureAccess(), "Screen capture unavailable, no permission requested")
        let bundle = URL(fileURLWithPath:args[4])
        displayGeometry()
        let (window, filter, w, h) = try await readyWindow(bundle)
        let config = SCStreamConfiguration()
        config.width = w
        config.height = h
        config.scalesToFit = false
        config.ignoreShadowsSingleWindow = true
        config.ignoreGlobalClipSingleWindow = true
        config.includeChildWindows = false
        config.capturesAudio = false
        config.showsCursor = false
        config.queueDepth = 6
        config.minimumFrameInterval = .zero
        config.pixelFormat = kCVPixelFormatType_32BGRA
        let receiver = try Receiver(args[1],args[2],w,h,Data(contentsOf:URL(fileURLWithPath:args[3])),
                                    window,args[5])
        let stream = SCStream(filter:filter, configuration:config, delegate:receiver)
        try stream.addStreamOutput(receiver, type:.screen, sampleHandlerQueue:receiver.queue)
        try await stream.startCapture()
        let stop = await Task.detached { readLine() }.value
        try check(stop == "stop", "No controlled stop")
        try await stream.stopCapture()
        try receiver.queue.sync {
            try check(receiver.ticks.count >= 3, "No motion frames")
            receiver.receipt["ticks"] = receiver.ticks
            try receiver.save(".pts.json")
            receiver.input.markAsFinished()
        }
        await receiver.writer.finishWriting()
        try check(receiver.writer.status == .completed,
                  "Writer failed: \(String(describing:receiver.writer.error))")
    }
}
