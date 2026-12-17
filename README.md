# TapHelm · 轻舵

用蓝牙小遥控器控制 Mac 上的后台应用，不必切走正在使用的窗口。

**当前是命令行原型。** 已实测华为三脚架自拍杆（智能控制版）与哔哩哔哩 Mac 客户端 1.17.5。通用预设和菜单栏界面是设计目标，还未实现。

## 启动

在 macOS 安装 Xcode Command Line Tools 后，从仓库根目录运行：

```sh
mkdir -p .build
clang -fobjc-arc -framework Cocoa -framework IOKit prototype/remote.m -o .build/remote
.build/remote --test
```

`--test` 回放五种手势的精简样本，不连接硬件、不发送按键。实机试用时，先在系统蓝牙中连接 `HUAWEI Tripod Selfie Stick`，打开哔哩哔哩客户端的播放窗口，再运行 `.build/remote`。需要辅助功能和发送事件权限；若系统提示，也需允许输入监控。程序运行 15 分钟，按 `Ctrl+C` 可提前结束。

使用短视频模式。如果中键改变音量，长按 M 约 3 秒切换模式。

| 短按 | 发往哔哩哔哩的按键 | 预期动作 |
|---|---|---|
| 中键 | Space | 播放或暂停 |
| 上 / 下 | `[` / `]` | 上一集 / 下一集 |
| 左侧电源 / 右侧 M | `←` / `→` | 快退 / 快进 |

原型按进程定向发送，不锁定具体窗口。切集有 1.5 秒间隔限制；左右键可能连续触发。`Sent key` 只表示已发送，不代表播放器已执行。共享读取不会屏蔽系统原生音量行为。

## 调试与设计

```sh
clang -framework IOKit -framework CoreFoundation tools/probe.c -o .build/probe
swiftc tools/check.swift -o .build/check
```

- [HID 探针](tools/probe.c) 输出目标遥控器报告；[客户端检查工具](tools/check.swift) 可读取窗口和控件。调试输出可能含观看内容，请勿直接提交。
- [初始技术方案](docs/design-v0.1.md) · [后台控制设计](docs/design-v0.2.md)。两份历史稿中的 HIDClick 是轻舵的早期代号，功能状态以本页为准。
- 初始提交按原型开发阶段追溯整理，日期为实际入库时间，不是原始开发时间。
