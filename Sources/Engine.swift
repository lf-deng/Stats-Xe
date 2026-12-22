import Foundation
import IOKit

// WhateverXe 0.9.0, kern_xe.cpp tglCSBSerialize, kern_tgl_csb.hpp classify.
// This reads the last context transition processed by the driver, not MMIO.
// Do not deserialize the registry tree or request TGLPowerSample.
struct EngineState {
    let active: UInt8
    let resets: [UInt64]
    static func decode(_ data: Data) -> EngineState? {
        guard data.count == 6 * 10 * 8 else {return nil}
        return data.withUnsafeBytes { raw -> EngineState? in
            var active: UInt8 = 0
            var resets = [UInt64]()
            var anyReady = false
            for engine in 0..<6 {
                func field(_ j:Int) -> UInt64 {
                    UInt64(littleEndian:raw.loadUnaligned(fromByteOffset:8*(10*engine+j),as:UInt64.self))
                }
                guard field(8)==1, field(9)<=1 else {return nil}
                resets.append(field(6))
                guard field(9)==1 else {continue}
                guard field(2)==0 else {return nil}
                anyReady=true
                guard field(3)>0 else {continue}
                let event=field(7)
                guard event != UInt64.max, event != 0 else {return nil}
                // Tiger Lake has a distinct idle context ID. Use the incoming
                // identity, not the context which just left the engine.
                let incoming=(event >> 15) & 0x7ff
                if incoming != 0x7ff {
                    let engineClass=(event >> 3) & 7
                    active |= (engineClass==0 ? 1 : (engineClass==5 ? 2 : 4))
                }
            }
            return anyReady ? EngineState(active:active,resets:resets) : nil
        }
    }
}

struct EngineUsage {
    let samples: Int
    let total, render, compute, other: Int
    var percent: String { "\(total)%" }
}

// The Intel driver places the cumulative time directly on IGAccelCommandQueue.
// Consider each queue separately: summed times can overlap across engines.
struct QueueClock {
    private var last=[UInt64:UInt64]()
    private var timestamp:Double?
    mutating func measure(_ counters:[UInt64:UInt64], at now:Double) -> Int? {
        defer {last=counters; timestamp=now}
        guard let before=timestamp, now-before>=0.25, now-before<=8 else {return nil}
        var busiest:Double?
        for (id,current) in counters {
            guard let old=last[id], current>=old else {continue}
            let fraction=Double(current-old)/1e9/(now-before)
            // Exclude implausible jumps after a reset or delayed accounting.
            if fraction<=1.05 {busiest=max(busiest ?? 0, fraction)}
        }
        return busiest.map {min(100,Int(($0*100).rounded()))}
    }
    mutating func read(_ gpu: io_service_t) -> Int? {
        var iterator:io_iterator_t=0
        guard gpu != 0, IORegistryEntryGetChildIterator(gpu,kIOServicePlane,&iterator)==KERN_SUCCESS else {
            self=QueueClock();return nil
        }
        defer {IOObjectRelease(iterator)}
        var values=[UInt64:UInt64]()
        while true {
            let service=IOIteratorNext(iterator)
            if service==0 {break}
            defer { IOObjectRelease(service) }
            var id:UInt64=0
            guard IOObjectConformsTo(service,"IGAccelCommandQueue") != 0,
                  IORegistryEntryGetRegistryEntryID(service,&id)==KERN_SUCCESS else {continue}
            if let time=IORegistryEntryCreateCFProperty(service,"accumulatedGPUTime" as CFString,kCFAllocatorDefault,0)?.takeRetainedValue() as? NSNumber {
                values[id]=time.uint64Value
            } else {
                var fields:Unmanaged<CFMutableDictionary>?
                if IORegistryEntryCreateCFProperties(service,&fields,kCFAllocatorDefault,0)==KERN_SUCCESS,
                   let info=fields?.takeRetainedValue() as? [String:Any],
                   let time=info["accumulatedGPUTime"] as? NSNumber {values[id]=time.uint64Value}
            }
        }
        guard IOIteratorIsValid(iterator) != 0 else {self=QueueClock();return nil}
        return measure(values,at:ProcessInfo.processInfo.systemUptime)
    }
}

struct Window {
    var samples=[(Double,UInt8)]()
    var resets=[UInt64]()
    mutating func add(_ point: EngineState?, time: Double) {
        guard let p=point else {samples.removeAll(keepingCapacity:true);return}
        if resets != p.resets || (samples.last.map { time <= $0.0 || time-$0.0>0.65 } ?? false) {
            samples.removeAll(keepingCapacity:true)
        }
        resets=p.resets
        samples.append((time,p.active))
        if samples.count>160 {samples.removeFirst(samples.count-160)}
    }
    func result(at now: Double, seconds: Double) -> EngineUsage? {
        guard let last=samples.last, now-last.0<0.65 else {return nil}
        let valid=samples.filter {now-$0.0<=seconds}
        guard valid.count>=6, let first=valid.first, last.0-first.0>=0.45 else {return nil}
        func share(_ mask:UInt8) -> Int {
            let hits=valid.reduce(0) {$0 + ($1.1 & mask == 0 ? 0 : 1)}
            return Int((Double(hits)*100/Double(valid.count)).rounded())
        }
        // A simultaneous render+compute sample counts once for the aggregate.
        return EngineUsage(samples:valid.count,total:share(7),render:share(1),compute:share(2),other:share(4))
    }
}

// All mutable state lives on the same serial queue as the accelerator reader.
final class EngineSampler {
    private let key = "TGLCSB12Live" as CFString
    private let root = IORegistryGetRootEntry(kIOMainPortDefault)
    private var timer:DispatchSourceTimer?
    private var window=Window()
    private var eco=false
    private var available=true
    deinit {timer?.cancel(); if root != 0 {IOObjectRelease(root)}}
    func stop() {
        timer?.cancel()
        timer=nil
        window=Window()
    }
    func start(on queue:DispatchQueue, eco:Bool) {
        stop()
        self.eco=eco
        let source=DispatchSource.makeTimerSource(queue:queue)
        timer=source
        source.setEventHandler { [weak self] in
            guard let self else {return}
            autoreleasepool { self.takeSample() }
            // Jitter prevents synchronizing with display refresh / frame pacing.
            let ms = !self.available ? 1000 : (self.eco ? Int.random(in:88...152) : Int.random(in:31...63))
            self.timer?.schedule(deadline:.now() + .milliseconds(ms), leeway:.milliseconds(3))
        }
        source.schedule(deadline:.now())
        source.resume()
    }
    private func takeSample() {
        var point:EngineState?
        if root != 0, let data=IORegistryEntryCreateCFProperty(root,key,kCFAllocatorDefault,0)?.takeRetainedValue() as? Data {
            point=EngineState.decode(data)
        }
        available=point != nil
        window.add(point,time:ProcessInfo.processInfo.systemUptime)
    }
    func get() -> EngineUsage? {
        window.result(at:ProcessInfo.processInfo.systemUptime,seconds:eco ? 5 : 3)
    }
}

func runEngineTests() {
    var q=QueueClock()
    precondition(q.measure([1:0,2:10],at:1)==nil)
    precondition(q.measure([1:800000000,2:500000010],at:2)==80)
    precondition(q.measure([1:2000000000,2:1,3:567],at:3)==nil)
    precondition(q.measure([3:567],at:4)==0)
    precondition(q.measure([3:1234],at:20)==nil)
    var fake=[UInt64](repeating:0,count:60)
    for e in 0..<6 {fake[e*10+8]=1}
    func decode() -> EngineState? {fake.withUnsafeBytes {EngineState.decode(Data($0))}}
    precondition(decode()==nil)
    fake[9]=1;fake[3]=100;fake[7]=0x3000003ff8000
    precondition(decode()?.active==0)
    fake[7]=0x3ff800001a68001
    precondition(decode()?.active==1)
    fake[19]=1;fake[13]=100;fake[17]=0x3ff800001aa0029
    precondition(decode()?.active==3)
    fake[7]=UInt64.max
    precondition(decode()==nil)
    fake[7]=0x3000003ff8000;fake[8]=2
    precondition(decode()==nil)
    precondition(EngineState.decode(Data())==nil)
    var w=Window()
    for i in 0..<20 {w.add(EngineState(active:[0,1,3,0][i%4],resets:[1]),time:Double(i)/20)}
    let v=w.result(at:1,seconds:3)
    precondition(v?.total==50 && v?.render==50 && v?.compute==25 && v?.other==0)
    precondition(w.result(at:2,seconds:3)==nil)
    w.add(EngineState(active:1,resets:[2]),time:1)
    precondition(w.result(at:1,seconds:3)==nil)
    for i in 1...300 {w.add(EngineState(active:0,resets:[2]),time:1+Double(i)/20)}
    precondition(w.samples.count<=160 && w.result(at:16,seconds:3)?.total==0)
    w.add(nil,time:16.1)
    precondition(w.result(at:16.1,seconds:3)==nil)
    print("Engine tests passed")
}
