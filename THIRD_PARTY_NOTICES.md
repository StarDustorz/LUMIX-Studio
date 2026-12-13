# 来源与致谢

本项目新增代码使用 [MIT 许可证](LICENSE)。下列作者的作品保留各自的版权、声明和许可。应用构建时会将声明放入 Contents/Resources/Notices，并将字体许可放在对应字体目录。

## 实现与协议

- [LUMIX-LUT-Manager](https://github.com/lhsheung/LUMIX-LUT-Manager) 是本项目的起点。感谢 **Lau Hing Sheung（[lhsheung](https://github.com/lhsheung)）**。沿用其 LUMIX Lab 目录与下载思路、LUT 解析、格调命名、卡目录与索引约定。保留[上游作者声明与许可](native/Notices/LUMIX-LUT-Manager.txt)和[起始版本的 MIT 声明](native/Notices/LUMIX-LUT-Manager-legacy.txt)。本仓库发布的是独立的 macOS 原生版本，不代表上游作者。
- [Luminol](https://github.com/LumiMod/Luminol) 的 [bake_s5l.py](https://github.com/LumiMod/Luminol/blob/292e96e3ca043db365a645f96f7a3e82d4d6d6c6/tools/bake_s5l.py) 与 [lut17.c](https://github.com/LumiMod/Luminol/blob/292e96e3ca043db365a645f96f7a3e82d4d6d6c6/plugins/lut17.c) 是 S5L 采样、地址表、校验和目录读取的依据。感谢 LumiMod。[MIT 声明](native/Notices/Luminol.txt)。
- [lumix-lut-tools](https://github.com/smi-leonivkovic/lumix-lut-tools) 的 [机内 LUT 操作](https://github.com/smi-leonivkovic/lumix-lut-tools/blob/main/lumix/luts.py)与协议研究为 S9 实现提供参考。感谢 smi-leonivkovic 及贡献者。Swift 传输使用系统 ImageCaptureCore。[MIT 声明](native/Notices/lumix-lut-tools.txt)。
- 文件规则参考松下 [DC-S9 说明书](https://eww.pavc.panasonic.co.jp/dscoi/DC-S9/html/DC-S9_DVQP3138_eng/0074.html)及 [VARICAM 3DLUT 格式](https://pro-av.panasonic.net/en/products/cinema_cameras/previous_models/pdf/VARICAM_3DLUT.pdf)。校验通过 macOS 系统 zlib，旧库读取使用系统 SQLite。

## 字体

五个字体文件来自四个家族，均保留 SIL Open Font License 1.1。构建仅做可逆压缩，不裁字、不改字形。[来源和校验值](native/Sources/Fonts/SOURCES.md)。

| 字体 | 版权与许可 |
| --- | --- |
| LXGW WenKai Light | [LXGW、Klee Project Authors](native/Sources/Fonts/WenKai/OFL.txt) |
| ZCOOL XiaoWei | [ZCOOL XiaoWei Project Authors](native/Sources/Fonts/XiaoWei/OFL.txt) |
| Cormorant Garamond Medium / Italic | [Cormorant Project Authors](native/Sources/Fonts/Cormorant/OFL.txt) |
| Barlow Condensed Medium | [Barlow Project Authors](native/Sources/Fonts/Barlow/OFL.txt) |

## 设计、交互与资料边界

应用布局与操作研究参考 Meso、Apple Photos 和 Pixelmator Pro。应用图标由 Swift 和 Core Graphics 绘制。排版与对照交互参考 [Lumfolio](https://lumfolio.xiayuanguide.cloud/board)、[photo_watermark](https://github.com/go-farther-and-farther/photo_watermark)、[LUTzy](https://github.com/tsvb/lutzy) 与 [LUTviewer](https://github.com/830prod/LUTviewer)。

设计评审参考 [Primer](https://github.com/primer/design)、[React Spectrum](https://github.com/adobe/react-spectrum)、[Vercel](https://github.com/vercel-labs/web-interface-guidelines)、[Impeccable](https://github.com/pbakaus/impeccable)、[Apple Design Skill](https://github.com/dickwu/apple-design-skill)、[Frontend Design](https://github.com/anthropics/skills/tree/main/skills/frontend-design) 和 [Peek Design](https://github.com/wrencanfly/peekdesign-plugin)。这些参考工具不随应用分发。

Panasonic、LUMIX 及其他商标归各自权利人所有。本项目独立开发，与松下没有官方隶属关系。MIT 许可不覆盖第三方商标、网站素材、社区 LUT、作者样片、用户相片、固件或外部机背图。仓库没有分发这些文件。请依照对应服务和作者的授权使用下载内容。
