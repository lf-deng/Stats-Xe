# Stats Xe

[English](README.md) · [下载 Intel 版 v1.1.2](https://github.com/lf-deng/Stats-Xe/releases/download/v1.1.2/Stats-Xe-1.1.2.zip) · [战 66 实测配置](https://github.com/lf-deng/HP-ZHAN66-G4-Hackintosh-Tahoe)

Stats Xe 是一款独立运行的 macOS 菜单栏工具，适用于通过 WhateverXe 驱动的 Tiger Lake Iris Xe 核显。在实测机器上，Metal 能正常执行任务，但系统的 GPU 利用率始终为 0%。这个工具通过引擎状态和命令队列计时估算繁忙程度，可与原版 [Stats](https://github.com/exelban/stats) 同时使用。

<p align="center"><img src="docs/preview.png" width="312" alt="用计算和渲染测试数据绘制的面板，蓝色曲线显示最近 60 秒的 GPU 利用率估算值"></p>

## 适用范围

实测机型为惠普战 66 四代 14 英寸，i5-1135G7，Iris Xe `8086:9A49`，macOS Tahoe 26.7.4，使用[带内屏修复的 WhateverXe 0.9.0](https://github.com/lf-deng/HP-ZHAN66-G4-Hackintosh-Tahoe) 和 WhateverXe Graphics 0.4.6。构建目标为 macOS 13 及以上的 x86_64，其他配置尚未验证。

估算功能依赖驱动提供的 `TGLCSB12Live` 数据。缺少该接口或数据格式不匹配时会显示 `—`。不适用于 Apple 芯片或独立显卡。

## 安装与使用

1. 下载 [Stats-Xe-1.1.2.zip](https://github.com/lf-deng/Stats-Xe/releases/tag/v1.1.2)，解压后把 **Stats Xe.app** 放进「应用程序」。升级前先退出旧版。
2. 启动后在屏幕顶部查找 **Xe**。几秒后会显示利用率估算值，例如 **Xe 8%**。程序不显示 Dock 窗口。
3. 点击菜单栏读数查看最近 60 秒的历史、渲染和计算引擎活动、每秒提交数及 GART 映射内存。可选择 1、2、5 秒刷新，也可以开启「节能采样」。
4. 选择双指标模式时，上行显示 Xe 和利用率或提交速率，下行显示映射内存。

安装包使用本地临时签名，未经 Apple 公证。如果 macOS 阻止运行，可以从以下版本的源码在本机编译。

## 编译和自检

实测使用 Command Line Tools 26.6，无需安装完整 Xcode。

```sh
git clone --branch v1.1.2 https://github.com/lf-deng/Stats-Xe.git
cd Stats-Xe
bash build.sh
"build/Stats Xe.app/Contents/MacOS/StatsXe" --check 5
open "build/Stats Xe.app"
```

自检会验证解码和计数器重置逻辑，读取本机 GPU，并离屏绘制面板。可用 `--check --eco 10` 测试节能模式。实机自检未通过时，请先确认驱动是否提供相应数据。

## 利用率如何估算

| 读数 | 含义 |
| --- | --- |
| 引擎活跃率 | 最近 3 秒内，至少一个引擎处于活跃状态的有效样本比例。节能模式降低采样频率，窗口延长到 5 秒。 |
| 最忙队列 | 在两次刷新之间，分别计算各 Intel 命令队列的 GPU 累计时间增量与经过时间的比值，取最大值。新队列和重置后的队列需要重新采样。 |

两种测量可能覆盖同一段工作，所以菜单栏取两者的**较高值**。[采样代码](Sources/Engine.swift) 依据 WhateverXe 的[引擎记录格式](https://github.com/b00t0x/WhateverXe/blob/0.9.0/WhateverXe/kern_xe.cpp#L16810-L16823)和[上下文编号](https://github.com/b00t0x/WhateverXe/blob/0.9.0/WhateverXe/kern_tgl_csb.hpp#L22-L64)判定活动状态。程序不读取有次数限制的 `TGLPowerSample`，也不会常驻运行压力测试。

短任务可能漏采，并行队列可能重叠，取较高值也可能放大波动。该数值适合观察趋势，无法精确衡量执行单元饱和度或视频解码器占用。提交速率不等于帧率，映射内存可能包含共享系统内存。

在一次分四档的 Metal 计算测试中，稳定读数约为 28%、50%、66–67%、89–90%，对应命令缓冲区计时为 28.0%、50.2%、66.3%、89.5%。两种计时可能共用驱动数据。渲染时队列计时明显偏低，引擎采样尚未经过独立硬件计数器校准。

## 致谢

本项目与 [Stats 3.1.5](https://github.com/exelban/stats/tree/v3.1.5) 本地分支一同开发。感谢 [WhateverXe](https://github.com/b00t0x/WhateverXe) 提供诊断数据。采用 [MIT 许可](LICENSE)。
