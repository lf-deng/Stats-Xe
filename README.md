# Stats Xe

[简体中文](README.zh-CN.md) · [Download v1.1.1 for Intel Macs](https://github.com/lf-deng/Stats-Xe/releases/download/v1.1.1/Stats-Xe-1.1.1.zip) · [Tested laptop configuration](https://github.com/lf-deng/HP-ZHAN66-G4-Hackintosh-Tahoe)

Stats Xe is a standalone macOS menu bar monitor for **Intel Iris Xe on Tiger Lake with WhateverXe**. On the test machine, Metal ran correctly while the standard GPU utilization counter stayed at 0%. Stats Xe reads engine transitions and command queue times to estimate activity.

<p align="center"><img src="docs/preview.png" width="312" alt="Stats Xe panel with a blue history chart, a 55 percent GPU estimate, engine activity and mapped memory"></p>

The panel above replays a compute and rendering test. The interface is in Simplified Chinese. Stats Xe can run alongside [Stats](https://github.com/exelban/stats). It requires no changes to Stats or the installed graphics driver.

## Compatibility

Tested on an HP Zhan 66 Pro 14 G4 with an i5-1135G7, Iris Xe `8086:9A49`, macOS Tahoe 26.7.4, a [patched WhateverXe 0.9.0](https://github.com/lf-deng/HP-ZHAN66-G4-Hackintosh-Tahoe) and WhateverXe Graphics 0.4.6. The app targets x86_64, macOS 13 or later. Other configurations are unverified.

The estimate requires the Tiger Lake `TGLCSB12Live` diagnostic data in the format described below. A missing or incompatible data source leaves the estimate at `—`. Apple silicon and discrete GPUs are outside the scope of this project.

## Run it

1. Download [Stats-Xe-1.1.1.zip](https://github.com/lf-deng/Stats-Xe/releases/tag/v1.1.1), unpack it and move **Stats Xe.app** to Applications. Quit any earlier copy before replacing it.
2. Open the app and look for **Xe** in the menu bar. Allow a few seconds for the first estimate, such as **Xe 8%**. There is no Dock window.
3. Click the readout for a 60-second chart, per-engine activity, submissions per second and GART mapped memory. Choose a 1, 2 or 5 second refresh interval. **节能采样** reduces the sampling rate.
4. In both two-metric modes, the top line shows Xe and either utilization or submissions per second. The bottom line shows mapped memory.

The release is ad-hoc signed and has no Apple notarization. If macOS blocks the downloaded app, build it locally from the tagged source.

## Build and test

Use a Mac with Swift and the macOS SDK. The tested build used Command Line Tools 26.6.

```sh
git clone --branch v1.1.1 https://github.com/lf-deng/Stats-Xe.git
cd Stats-Xe
bash build.sh
"build/Stats Xe.app/Contents/MacOS/StatsXe" --check 5
open "build/Stats Xe.app"
```

The self-check exercises the decoder and counter reset logic, samples the local GPU and renders the panel offscreen. Run `--check --eco 10` for a ten-second check in power-saving mode. A failed live check can indicate missing driver data.

## What the percentage means

The menu bar shows the **higher** of two measurements. Adding them would count overlapping work twice.

| Measurement | Calculation |
| --- | --- |
| Engine activity | Fraction of valid samples where at least one engine's most recent incoming context was active. The rolling window covers 3 seconds, or 5 seconds in power-saving mode. |
| Busiest queue | Largest increase in an individual Intel command queue's `accumulatedGPUTime`, divided by elapsed time between refreshes. New or reset queues need a fresh baseline. |

The [sampler](Sources/Engine.swift) reads [WhateverXe's six engine records](https://github.com/b00t0x/WhateverXe/blob/0.9.0/WhateverXe/kern_xe.cpp#L16810-L16823) and follows its [Tiger Lake context ID layout](https://github.com/b00t0x/WhateverXe/blob/0.9.0/WhateverXe/kern_tgl_csb.hpp#L22-L64). It does not poll `TGLPowerSample` or run a background benchmark.

**Use this value for trends.** Short commands may fall between samples. Multiple queues can overlap, and taking the larger measurement can amplify noise. The percentage cannot establish execution-unit saturation or video decoder occupancy. Submissions per second and GART mapped bytes are separate metrics. Mappings can include shared system memory.

In a four-stage Metal compute test on the laptop, steady readings were about 28%, 50%, 66–67% and 89–90%. Command-buffer timestamps gave 28.0%, 50.2%, 66.3% and 89.5% respectively. These signals can share driver timing data. During rendering the queue time alone severely underreported activity, and the engine samples have no independent hardware calibration.

## Credits

Developed alongside a local branch of [Stats 3.1.5](https://github.com/exelban/stats/tree/v3.1.5). Thanks to [WhateverXe](https://github.com/b00t0x/WhateverXe) for the driver diagnostics. [MIT license](LICENSE).
