# Nightshift（原型 v0.1）

在任何正在放歌的 App（Spotify、Apple Music、浏览器里的 YouTube……）上叠一个搓碟台。
不换播放器、不用装虚拟声卡：Nightshift 用 macOS 的 Core Audio process tap 直接抓那个 App 的声音，把原声静音，由自己输出。

## 这个原型要验证的两件事

1. **只抓一个 App 的声音**，并接管它的输出（原 App 静音，停止后恢复）。
2. **低延迟搓碟**：最近 60 秒的声音放在环形缓冲区，手指一动唱头就跟着走，正放、倒放、变速都要跟手、不能有爆音。

## 需要

- macOS 14.2 或更新
- Xcode 15.2 或更新（或对应的 Command Line Tools），用到 macOS 14.2 SDK 里的 `CATapDescription`

## 运行

```bash
cd ~/Documents/GitHub/Nightshift
./build.sh
open build/Nightshift.app
```

1. 先在 Spotify / Apple Music / Chrome 里放一首歌。
2. 点菜单栏的 💿 图标，在列表里点那个 App（正在出声的排在最前面，带 🔊）。
3. 第一次会弹「录制系统音频」的权限请求，点允许。没弹或者没声音：去 **系统设置 → 隐私与安全性 → 屏幕与系统录音 → 仅系统录音**，把 Nightshift 打开，然后在菜单里重新点一次那个 App。
4. 点「打开搓碟台」。

> 每次重新 `./build.sh`，ad-hoc 签名会变，macOS 可能会再问一次权限，或者需要在设置里把旧的 Nightshift 删掉重加。

## 怎么玩

把光标放在唱片上：

| 操作 | 效果 |
|---|---|
| 双指放在触控板上不动 | 按住唱片，声音停住 |
| 双指左右 / 上下滑 | 搓碟（往右或往上 = 往前转） |
| 抬起手指 | 松手，马达把唱片拉回正常速度 |
| 鼠标按住拖拽 | 同上（没有触控板时用） |
| 按住 空格 | 切掉 Deck（transformer） |
| L 或 回车 | 回到直播位置（搓完后唱片会落后几秒，按这个追上） |
| M | 刹车 / 重新启动唱机 |
| C / V | 打 Cue / 跳回 Cue |

推子：最右边只听 Deck（默认）。往中间推，Live 一路会继续往前放原曲，这时候搓 Deck 就是「一边放 beat 一边搓」。
方向反了的话勾「反向」；觉得太灵敏或太钝就调「灵敏度」（手指移动 1 个点 = 多少毫秒音频）。

## 代码结构

| 文件 | 作用 |
|---|---|
| `CoreAudioUtils.swift` | Core Audio 属性读取；列出正在出声的 App（把 Chrome helper、Safari WebKit 进程归到主 App） |
| `TapSession.swift` | 创建 process tap（`mutedWhenTapped`）+ 私有聚合设备（默认输出 + tap），注册 IOProc |
| `ScratchEngine.swift` | 实时引擎：环形缓冲、唱头物理（手势跟随 / 马达 / 刹车）、Hermite 插值、推子、滤波、回声、软限幅 |
| `DeckModel.swift` | UI 状态，把参数传给引擎 |
| `ScratchPad.swift` | 触控板 / 鼠标 / 键盘事件 → 搓碟手势 |
| `DeckView.swift`, `NightshiftApp.swift` | 菜单栏和搓碟台界面 |

声音的路径：tap 和输出设备在同一个聚合设备里，同一个 IOProc 回调里读入、处理、写出，没有额外的缓冲，所以额外延迟就是一个 IO buffer（通常 512 帧 ≈ 10ms）。

## 已知限制

- 只能搓已经播过的部分（缓存 60 秒），拿不到「未来」的音频。
- 接管期间切换系统输出设备（比如插上耳机）不会跟着切，需要停止再重新接管。
- 浏览器如果在接管之后新开了一个出声的标签页进程，可能抓不到，重新接管一次即可。
- 归到 Safari 的是所有 WebKit 进程，用别的 WebKit App 放声音也会被一起抓。
- 没有 BPM、波形、MIDI，这些留到下一版。
