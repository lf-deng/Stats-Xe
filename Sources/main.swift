import AppKit
import IOKit

// Uses the accelerator and command queues without querying the framebuffer.
struct Reading {
    var usage: EngineUsage? = nil
    var queue: Int? = nil
    // Both observations can include the same work; never add them.
    var estimate: Int? { usage.map {max($0.total,queue ?? 0)} }
    var percent: String { estimate.map { "\($0)%" } ?? "—" }
    var windowSeconds = 3
    let rate: Double?
    let mapped: UInt64?
    let time: Double
    var speed: String { rate.map { String(format: "%.0f", $0) } ?? "—" }
    var memory: String { mapped.map { String(format: "%.0f MiB", Double($0) / 1048576) } ?? "—" }
}

final class Reader {
    private var gpu: io_service_t = 0
    private var activity = XeActivity()
    private var queueClock = QueueClock()
    private func releaseGPU() {
        if gpu != 0 { IOObjectRelease(gpu); gpu = 0 }
        activity = XeActivity()
        queueClock = QueueClock()
    }
    deinit { releaseGPU() }
    func read() -> Reading {
        let clock = ProcessInfo.processInfo.systemUptime
        if gpu == 0 {
            gpu = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IntelAccelerator"))
        }
        func object(_ key: String) -> [String: Any]? {
            guard gpu != 0 else { return nil }
            return IORegistryEntryCreateCFProperty(gpu, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any]
        }
        let agc = object("AGCInfo")
        let n = (agc?["fSubmissionsSinceLastCheck"] as? NSNumber)?.uint64Value
        let bytes = (object("PerformanceStatistics")?["gartUsedBytes"] as? NSNumber)?.uint64Value
        if n == nil && bytes == nil { releaseGPU() }
        let rate = activity.measure(n, at: clock)
        return Reading(queue:queueClock.read(gpu),rate: rate, mapped: bytes, time: clock)
    }
}

final class MonitorView: NSView {
    var points = [Reading]()
    let accent = NSColor.systemBlue
    func update(_ reading: Reading) {
        points.removeAll { reading.time - $0.time > 60 }
        points.append(reading)
        if points.count > 64 { points.removeFirst(points.count - 64) }
        needsDisplay = true
    }
    override func draw(_ rect: NSRect) {
        guard let latest = points.last else {return}
        func text(_ s: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ weight: NSFont.Weight = .regular,
                  _ color: NSColor = .labelColor, _ numeric: Bool = false) {
            let font = numeric ? NSFont.monospacedDigitSystemFont(ofSize:size, weight:weight) : NSFont.systemFont(ofSize:size, weight:weight)
            (s as NSString).draw(at:NSPoint(x:x,y:y), withAttributes:[.font:font,.foregroundColor:color])
        }
        let soft = NSColor.secondaryLabelColor
        text("Intel Iris Xe",18,323,15,.semibold)
        text("最近 60 秒",237,325,11,.regular,soft)
        text("GPU 利用率 · 估算",18,296,12,.medium,soft)
        text(latest.percent,18,248,34,.semibold,accent,true)
        let u=latest.usage
        for (i, metric) in [("引擎活跃",u?.total),("最忙队列",latest.queue)].enumerated() {
            let y=CGFloat(288-27*i)
            text(metric.0,170,y,12,.regular,soft)
            text(metric.1.map { "\($0)%" } ?? "—",253,y,12,.semibold,.labelColor,true)
        }
        text("渲染 \(u.map { "\($0.render)%" } ?? "—")      计算 \(u.map { "\($0.compute)%" } ?? "—")      其他 \(u.map { "\($0.other)%" } ?? "—")",18,221,11,.medium,soft,true)
        let frame = NSRect(x:18,y:134,width:276,height:68)
        NSColor.quaternaryLabelColor.setFill()
        for i in 0...2 {
            NSBezierPath(rect:NSRect(x:18, y:frame.minY + CGFloat(i)*34, width:276, height:0.7)).fill()
        }
        var last: NSPoint?
        let path = NSBezierPath()
        path.lineWidth = 2
        path.lineJoinStyle = .round
        for p in points {
            guard let rate = p.estimate else {last=nil;continue}
            let pt = NSPoint(x:frame.maxX-CGFloat(latest.time-p.time)/60*frame.width,
                             y:frame.minY+CGFloat(rate)/100*frame.height)
            if last == nil {path.move(to:pt)} else {path.line(to:pt)}
            last=pt
        }
        accent.setStroke();path.stroke()
        if let p=last {
            accent.setFill();NSBezierPath(ovalIn:NSRect(x:p.x-3,y:p.y-3,width:6,height:6)).fill()
        }
        text("命令提交 / 秒",18,99,11,.medium,soft)
        text("GART 映射内存",170,99,11,.medium,soft)
        text(latest.speed,18,75,17,.semibold,.labelColor,true)
        text(latest.memory,170,75,17,.semibold,.labelColor,true)
        if let u {
            text("近 \(latest.windowSeconds) 秒采样 \(u.samples) 次，取引擎活跃率与队列占比",18,43,11,.regular,soft)
            text("中的较高值。短任务和并行负载可能低估。",18,24,11,.regular,soft)
        } else {
            text("等待有效的 GPU 引擎状态样本…",18,35,11,.regular,soft)
        }
    }
}

private func stackedReadout(_ metric: String, memory: String) -> NSImage {
    let font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium)
    let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
    let top = NSAttributedString(string: "Xe \(metric)", attributes: attributes)
    let bottom = NSAttributedString(string: memory, attributes: attributes)
    // Reserve space for three digits so fluctuations don't move adjacent items.
    let minimum = ("Xe 100%" as NSString).size(withAttributes: attributes).width
    let width = ceil(max(minimum, top.size().width, bottom.size().width))
    let image = NSImage(size: NSSize(width: width, height: 20), flipped: false) { rect in
        for (line, center) in [(top, rect.midY + 5), (bottom, rect.midY - 5)] {
            let size = line.size()
            line.draw(at: NSPoint(x: round(rect.midX - size.width / 2), y: round(center - size.height / 2)))
        }
        return true
    }
    image.isTemplate = true
    return image
}

final class App: NSObject, NSApplicationDelegate {
    private let item = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
    private let dashboard = MonitorView(frame:NSRect(x:0,y:0,width:312,height:355))
    private let engines = EngineSampler()
    private var eco = UserDefaults.standard.bool(forKey:"eco")
    private let ecoItem=NSMenuItem(title:"节能采样",action:#selector(toggleEco),keyEquivalent:"")
    private let reader = Reader()
    private let worker = DispatchQueue(label:"local.statsxe.monitor",qos:.utility)
    private var timer: Timer?
    private var latest: Reading?
    private var pending = false
    private var mode = UserDefaults.standard.integer(forKey:"xeMode11")
    private var period = UserDefaults.standard.integer(forKey:"refreshSeconds")
    private var modes = [NSMenuItem]()
    private var periods = [NSMenuItem]()
    func applicationDidFinishLaunching(_ n: Notification) {
        if ![1,2,5].contains(period) {period=1}
        let menu = NSMenu()
        menu.autoenablesItems=false
        let head = NSMenuItem()
        head.view=dashboard
        menu.addItem(head)
        menu.addItem(.separator())
        for (i,title) in ["显示 GPU 利用率（估算）","显示提交速率","显示映射内存","显示利用率和内存","显示提交速率和内存"].enumerated() {
            let option = menu.addItem(withTitle:title,action:#selector(selectMode(_:)),keyEquivalent:"")
            option.target=self;option.tag=i;modes.append(option)
        }
        menu.addItem(.separator())
        let sub=NSMenu()
        let interval = menu.addItem(withTitle:"刷新间隔",action:nil,keyEquivalent:"")
        interval.submenu=sub
        ecoItem.target=self
        menu.addItem(ecoItem)
        for t in [1,2,5] {
            let opt=sub.addItem(withTitle:"每 \(t) 秒",action:#selector(selectPeriod(_:)),keyEquivalent:"")
            opt.target=self;opt.tag=t;periods.append(opt)
        }
        menu.addItem(.separator())
        let quit=menu.addItem(withTitle:"退出 Stats Xe",action:#selector(quitApp),keyEquivalent:"q")
        quit.target=self
        item.menu=menu
        item.button?.font = .monospacedDigitSystemFont(ofSize:12, weight:.medium)
        item.isVisible=true
        NSWorkspace.shared.notificationCenter.addObserver(self, selector:#selector(wake), name:NSWorkspace.didWakeNotification, object:nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector:#selector(sleepDisplay), name:NSWorkspace.screensDidSleepNotification, object:nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector:#selector(wake), name:NSWorkspace.screensDidWakeNotification, object:nil)
        refresh(); wake()
    }
    @objc private func quitApp() {NSApp.terminate(nil)}
    @objc private func sleepDisplay() {
        timer?.invalidate()
        worker.async { [self] in engines.stop();reader.reset() }
    }
    @objc private func toggleEco() {
        eco.toggle()
        UserDefaults.standard.set(eco,forKey:"eco")
        refresh();wake()
    }
    @objc private func wake() {
        let saving=eco
        worker.async { [self] in reader.reset();engines.start(on:worker,eco:saving) }
        dashboard.points.removeAll()
        schedule();sample()
    }
    @objc private func selectMode(_ option:NSMenuItem) {
        mode=option.tag;UserDefaults.standard.set(mode,forKey:"xeMode11");refresh()
    }
    @objc private func selectPeriod(_ option:NSMenuItem) {
        period=option.tag;UserDefaults.standard.set(period,forKey:"refreshSeconds");schedule();refresh()
    }
    private func schedule() {
        timer?.invalidate()
        let t=Timer(timeInterval:TimeInterval(period),repeats:true) { [weak self] _ in self?.sample() }
        t.tolerance=0.1;RunLoop.main.add(t,forMode:.common);timer=t
    }
    private func refresh() {
        ecoItem.state=eco ? .on : .off
        for opt in modes {opt.state=opt.tag==mode ? .on : .off}
        for opt in periods {opt.state=opt.tag==period ? .on : .off}
        let speed=latest.map { $0.speed + "/s" } ?? "—"
        let memory=latest?.memory ?? "—"
        let percent=latest?.percent ?? "—"
        guard let button = item.button else { return }
        if mode == 3 || mode == 4 {
            button.title = ""
            button.image = stackedReadout(mode == 3 ? percent : speed, memory: memory)
        } else {
            button.image = nil
            let metric = mode == 1 ? speed : mode == 2 ? memory : percent
            button.title = "Xe \(metric)"
        }
        button.toolTip = "Intel Iris Xe  ·  利用率 \(percent)  ·  提交 \(speed)  ·  GART \(memory)"
        button.setAccessibilityLabel(button.toolTip)
    }
    private func sample() {
        guard !pending else {return};pending=true
        let seconds=eco ? 5 : 3
        worker.async { [self] in
            var result=reader.read()
            result.usage=engines.get()
            result.windowSeconds=seconds
            let reading=result
            DispatchQueue.main.async { [self] in
                pending=false;latest=reading;dashboard.update(reading);refresh()
            }
        }
    }
}
extension Reader {func reset(){releaseGPU()}}
if CommandLine.arguments.contains("--check") {
    runEngineTests()
    let engine=EngineSampler(), reader=Reader(), queue=DispatchQueue(label:"xe.test",qos:.utility)
    let eco=CommandLine.arguments.contains("--eco")
    let seconds=Int(CommandLine.arguments.last ?? "") ?? 4
    guard (2...3600).contains(seconds) else {
        fputs("Choose a duration between 2 and 3600 seconds.\n",stderr)
        exit(2)
    }
    let dashboard=MonitorView(frame:NSRect(x:0,y:0,width:312,height:355))
    queue.sync {engine.start(on:queue,eco:eco)}
    let start=ProcessInfo.processInfo.systemUptime, cpu=clock()
    var valid=0
    for i in 1...seconds {
        Thread.sleep(forTimeInterval:1)
        let r=queue.sync { () -> Reading in
            var value=reader.read()
            value.usage=engine.get();value.windowSeconds=eco ? 5 : 3
            return value
        }
        dashboard.update(r)
        if let u=r.usage {
            print(i,"estimate",r.percent,"engine",u.total,"queue",r.queue ?? -1,"R",u.render,"C",u.compute,"other",u.other,r.speed,r.memory)
            valid += 1
        }
    }
    queue.sync {engine.stop()}
    let pct=100*Double(clock()-cpu)/Double(CLOCKS_PER_SEC)/(ProcessInfo.processInfo.systemUptime-start)
    print("CPU one core %",pct,"valid",valid)
    _=NSApplication.shared
    let data=dashboard.dataWithPDF(inside:dashboard.bounds)
    print("render bytes",data.count)
    if let path=ProcessInfo.processInfo.environment["XE_PREVIEW"] {
        try data.write(to:URL(fileURLWithPath:path))
    }
    exit(valid>=seconds-1 && valid>0 && dashboard.points.last?.queue != nil && !data.isEmpty ? 0 : 4)
}
let application = NSApplication.shared
application.setActivationPolicy(.accessory)
let delegate=App()
application.delegate=delegate
application.run()
