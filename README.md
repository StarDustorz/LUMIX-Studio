# LUMIX Studio

在 Mac 上浏览相片、试用 LUT，把选好的格调带进相机。使用 SwiftUI、AppKit、Core Image 和 SceneKit 开发，独立于松下官方应用。

<p align="center">
  <img src="docs/s9.png" width="48%" alt="应用内的 LUMIX S9 三维模型">
  <img src="docs/parts.png" width="48%" alt="相机与镜头的部件分解视图">
</p>

## 从源码运行

需要 macOS 13 或更新版本及 Xcode Command Line Tools。已在 Apple Silicon、Swift 5.8.1 上验证。首次构建会校验字体、生成图标并完成本机临时签名。

```sh
git clone https://github.com/StarDustorz/LUMIX-Studio.git
cd LUMIX-Studio
bash native/build.sh
open "_build/native/LUMIX Studio.app"
```

## 工作流

- **相片**　按时间和机型浏览，管理收藏、RAW + JPEG 配对。可直接浏览已挂载的相机卡，区分已导入项目，选片后指定保存位置。离线时可看已缓存的预览，原尺寸导出需要原片。
- **编辑**　在同一张相片上对照 LUT 效果，批量套用并导出。版式可加入拍摄参数和机身模型。仓库不附带第三方机背素材。
- **LUT**　整理本地预设，浏览在线目录，单独设置样片。支持按格调为下载文件命名。在线内容的可用性和使用条件由对应服务与作者决定。
- **相机**　切换三维机身与镜头、分解部件，或为翻转屏选择相片。连接设备后，可按设备能力从本地库选取 LUT 传输。

## 连接与写入

| 连接方式 | 适用范围 |
| --- | --- |
| 读卡器或 PC（存储） | 通过已挂载卷浏览和复制相片，按机型检查并导出 CUBE / VLT。写到卡上后还需在相机内注册。 |
| DC-S9 固件 2.1，USB LUMIX Lab | 查询机内 LUT，导入本地、写入、改名、移动和删除用户项。此模式可能无法列出卡内相片。 |
| PC（Tether） | 仅尝试读取，取决于机身提供的接口。 |
| DC-S5 / S5D，Luminol 扩展 | 把 CUBE 烘焙为 S5L，管理卡上的槽位与索引。仅通过模拟卡验证，原厂固件不提供此扩展。 |

仅接读卡器时，若无法确定机型，请按实际机身选择。**机内删除会直接执行，无法撤销**。替换或删除前请先将需要保留的 LUT 另存到本地。测试新设备时请使用已有备份的数据。

## 测试

```sh
bash verify.sh
SWIFT_OPT=-Osize bash native/photo-performance.sh
```

在已登录的 macOS 图形会话中运行。默认测试使用模拟设备和临时图库，不向真实机身或存储卡写入。参见[性能记录与测试范围](docs/performance.md)。构建产物为本机使用的应用，未经 Apple 公证。

## 来源与许可

本项目以 [LUMIX-LUT-Manager](https://github.com/lhsheung/LUMIX-LUT-Manager) 为起点，感谢 [Lau Hing Sheung（lhsheung）](https://github.com/lhsheung)。S5L 转换参考 [Luminol](https://github.com/LumiMod/Luminol)，S9 通信参考 [lumix-lut-tools](https://github.com/smi-leonivkovic/lumix-lut-tools)。

项目代码使用 [MIT 许可证](LICENSE)。字体保留 SIL OFL 1.1 许可。第三方商标、样片和 LUT 各有独立权利归属。详见[完整致谢与许可声明](THIRD_PARTY_NOTICES.md)。
