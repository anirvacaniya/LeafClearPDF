# <img src="App/readme_icon.png" width="36" align="absmiddle" alt="LeafClear PDF"> LeafClear PDF

[English](README.md) | 中文

[发布日志](CHANGELOG.md) · [v1.0.3 修复明细与复测步骤](docs/BUGFIXES-v1.0.3.zh-CN.md)

**LeafClear PDF** 是一款专为 macOS 打造的扫描书籍与 PDF 处理桌面应用，无需另装运行环境，适合古籍、扫描书、学术 PDF 的清晰化、瘦身、目录整理与原图提取。

## 主要功能

### 1. 扫描优化
面向扫描版书籍与文档的一站式处理工作台，支持多文档切换、实时预览、原图对比与 40 步撤销/重做。

- **页面调节**：支持自动色阶 / 对比度 / 亮度矫正、自动纠偏旋转、去除黑边、自由裁切，以及支持 4 顶点任意拖拽的图文混排插图保护区（默认使用内置启发式算法，可选切换 `PP-DocLayoutV4` CoreML ANE 模型）。
- **参数调节**：支持黑白 / 灰度 / 原色三种模式（打开新书默认首页原色、正文黑白）、智能预设、Otsu / 固定 / 自适应阈值、放大重采样、细节增强、锐化、平滑与降噪。
- **IA 掩膜模式**：专为 Internet Archive（互联网档案馆）等 MRC 多层掩膜扫描书设计。打开文档时自动识别（也可按 `⌘I` 手动切换），黑白正文页直接提取 PDF 内嵌的 1-bit 文字掩膜并按原生 JBIG2 无损直通，跳过全页重渲染与二次二值化——字迹锐利无损、数百页极速导出；同时仍支持反相、裁切与彩页独立缩放平滑。
- **批量应用与导出**：支持按页码范围或侧栏多选批量应用页面调节、参数或全部设置；导出支持 JBIG2 无损 / 有损、CCITT G4、JPEG 质量调节、统一页宽、保留书签，以及 Vision ANE 中英文 OCR（内嵌可搜索文字层或导出纯文本 `.txt`）。
- 多选可直接调节参数或将所选页移到最后。扫描配置兼容 v35 网页端。裁切时按回车确认，按 Esc 放弃。

### 2. 书签编辑
独立的 PDF 目录编辑器，导出时无损写入书签而不重新压缩页面。

- **所见即所得编辑**：支持单选与多选鼠标拖拽调整顺序（自动联动子树）、`Shift` / `⌘` 多选、`Tab` / `⇧Tab` 调整层级、单击已选项或双击原位编辑标题与页码、批量页码偏移以及剪贴板剪切/复制/粘贴。
- 粘贴会替换选中书签及子树。取消选择后粘贴可追加到末尾。
- **文本书签导入导出**：内置左右分栏文本编辑器，实时预览层级解析结果，支持 `Tab` 缩进、拖入 `.txt`、追加或替换导入，以及 JSON 导出。

### 3. 结构优化
在后台优化扫描 PDF 并暂存结果。保存前可以查看文件大小变化和逐页日志。

- 直通模式保留原 PDF 对象，只转换适用的单色图像。JBIG2 有损模式可选降噪。JBIG2 无损和 CCITT G4 不降噪。
- 统一页宽时，以最常见的可见页宽为目标，按比例调整页面、裁切框及批注。保存前可查看输出大小。
- 原生扫描页写入器添加 `/OneColumn` 连续单页与 `/FitH` 适应页宽提示。中途停止导出 PDF 或文本时保留已有文件，重名时为部分结果自动编号。

### 4. 图片提取
无损提取 PDF 内嵌原图（JPG / JP2 / PNG / 1-bit 单色图），递归解析页面、Form XObject 、批注外观与各类遮罩。

- 支持按最小边长过滤小图标，扫描后可按格式标签即时筛选并采用视口懒加载浏览。
- 支持自由勾选单图另存、批量导出到文件夹或一键打包为 ZIP。

## 导出与受保护文档

- 保存成功后不会自动打开访达。可从「文件」菜单选择「在访达中显示最近导出」。
- 书签偏移量按文档保存。选中书签时只移动选中项。编辑中允许页码超过末页，写入 PDF 时限制在有效页码内。原书签中的页内位置、缩放和外部链接会在改名或调整层级时保留。
- 打开需要密码的 PDF 时，请使用有权使用的密码。密码仅用于当前会话的预览，导出需使用已获授权的未加密副本。
- 检测到已填写的数字签名字段或认证签名时，应用会阻止重写 PDF，避免使原签名失效。检测提示仅说明文档包含签名，未认证签署者身份。

## 常用快捷键

| 快捷键 | 功能 |
| :--- | :--- |
| `⌘1` – `⌘4` | 切换 扫描优化 / 书签编辑 / 结构优化 / 图片提取 |
| `⌘⌥←` / `⌘⌥→`、`⌘⇧[` / `⌘⇧]` | 切换上一个 / 下一个已打开的文档 |
| `⌘O` / `⌘E` | 打开 PDF / 导出当前工作区结果 |
| `⌘Z` / `⌘⇧Z` | 撤销 / 重做 |
| 按住 `Space` | 扫描画布即时对比原图 |
| `←` `→` / `⌘+` `⌘-` `⌘0` | 翻页 / 画布缩放与复位 |
| `Tab` / `⇧Tab` | 书签增加 / 减少缩进（含子树） |
| `⌘X` / `⌘C` / `⌘V` / `Delete` | 书签剪切 / 复制 / 粘贴 / 删除 |

## 从源码构建

需要 macOS 与 Xcode Command Line Tools（Swift 编译器与 Clang）。发布包面向 Apple 芯片，最低编译目标为 macOS 13。

全新检出可直接执行 `--safety` 和 `--stress`。常规、界面及全量测试还需要本地的 `测试用例/` 目录。网页对照另需 `Legacy/`、Node.js 和 Chrome。这两个目录不随仓库分发。

```bash
bash build.sh            # 编译并签名生成 build/LeafClear PDF.app
bash App/pack_icon.sh    # （可选）重新生成应用图标 AppIcon.icns
bash Tests/test.sh       # 运行 39 项原生引擎测试
bash Tests/test.sh --gui # 运行全部引擎测试 + 33 项原生界面回归测试
bash Tests/test.sh --safety # 单独验证加密、签名、批注和并发取消
bash Tests/test.sh --corpus # 四种操作覆盖测试用例中的全部 PDF，逐页重读
python3 Tests/verify_corpus.py "$CORPUS_DIR" # 用 pypdf 独立核对输出页面和 JBIG2 掩膜
swift Tests/verify_images.swift "$CORPUS_DIR" # 逐一解码图片并核对尺寸，目录取自 --corpus 的首行输出
bash Tests/test.sh --stress # 构造 2048 页文档，连续优化三次并记录内存峰值
bash Tests/run_web_parity.sh  # 用 Chrome 运行四个原网页并逐页比较输出
```

如需独立核验签名内容及表单、链接和批注位置，安装 pypdf 和 OpenSSL 后运行 `python3 Tests/verify_fixtures.py <测试输出目录>`，目录取自普通测试或 `--safety` 首行。签名样本使用测试证书，同时检查原件和改动副本，不修改系统信任设置。压力测试会在临时目录生成约 1 GB 数据。

构建脚本优先静态链接与目标架构及最低系统版本兼容的 libjpeg-turbo 3.x。可用 `LEAFCLEAR_JPEG_ROOT` 指定安装路径。没有匹配的静态库时使用 ImageIO，JPEG 体积和像素可能有差异。

界面测试通过隐藏窗口离屏绘制快照，使用独立剪贴板。测试会检查窗口可见性和焦点变化。快照与输出保存在脚本打印的临时目录。

## 项目结构

```text
LeafClear PDF/
├── App/          # AppKit 桌面界面层与状态管理
├── Engine/       # PDF 解析/写入、版面与 OCR、Metal 加速及 NativeCore 多核 C 内核
├── Tests/        # 引擎回归测试与界面测试脚本
└── build.sh      # 一键编译与代码签名脚本
```

## 版面识别模型

图文混排检测默认使用内置启发式算法；可选的 **PP-DocLayoutV4** CoreML FP16 模型（`Models/PPDocLayoutV4-mlmodelc.zip`）直接托管在本仓库 `Models/` 目录中。在左侧栏「重新扫描」菜单中（或 **LeafClear PDF → 模型管理…（`⌘,`）**）即可切换识别引擎，或打开模型管理一键下载、手动导入（`.mlmodelc` / `.mlpackage` / `.zip`）、定位或移除模型（存储于 `~/Library/Application Support/LeafClear PDF/Models/`）。

## 开源许可与第三方致谢

- This software is based in part on the work of the Independent JPEG Group.
- 本项目采用 [GNU General Public License v3.0](LICENSE) 开源协议。
- 书签和结构编辑使用随应用打包的 [pdf-lib 1.17.1](Vendor/pdf-lib/LICENSE.md)（MIT），通过系统 JavaScriptCore 离线运行。
- 可选版面识别模型基于 PaddlePaddle 开源的 **PP-DocLayoutV4** 转换为 CoreML FP16 格式（采用 **Apache License 2.0** 协议）。

## 支持与赞助

如果这个项目对你有帮助，欢迎通过 [Buy Me a Coffee](https://buymeacoffee.com/akira304moto) 请作者喝杯咖啡。
