# LeafClear PDF 发布日志 / Release notes

## v1.0.4 · Build 5

### 中文

- **黑白扫描**　修复部分扫描页导出后变成白页、页码或签名被误删的问题。对符合条件的整页单色图像直接读取原始像素。读到疑似空白页时重新绘制核对，读取失败且无法确认内容时停止导出并提示页码。
- **旋转与纠偏**　修复 CPU 旋转时可能引发崩溃的内存错误。Metal 处理失败时，改从原图重新计算，避免重复旋转或调整色阶。
- **并行处理**　保护 JBIG2 首次解码，后续解码与整页绘制可并行。关闭 IA 后，在 M4 上处理同一本书的前 30 页，中位耗时从串行修复版的 7.57 秒降至 3.16 秒。538 页整本输出与该对照版逐字节一致。
- **缩放与压缩**　使用 macOS 系统缩放。关闭降噪时，JBIG2 有损编码不再额外删除孤立像素。新配置的 JPEG 质量默认为 85%，已有配置保留明确设置的数值。需要更小文件时，可将质量调低至 60%。
- **版面模型**　更新 AI 模型下载地址，直接指向当前 GitHub 仓库。

从 v1.0.2 升级还包括多文档状态隔离、书签跳转和批注位置修复、图片提取改进、部分导出防覆盖，以及加密和签名文档的保护措施。详见 [v1.0.3 修复记录](https://github.com/anirvacaniya/LeafClearPDF/blob/v1.0.4/docs/BUGFIXES-v1.0.3.zh-CN.md)。

### English

- **Monochrome scans** — Fixed blank output and missing page numbers or signatures on sparse pages. Eligible full-page images retain their original pixel grid. Suspect blanks are rendered again. If decoding fails and the page cannot be verified, export stops and reports its number.
- **Rotation and deskew** — Fixed a CPU rotation memory error that could crash exports. If Metal fails, CPU processing restarts from the original pixels to avoid applying rotation or tone adjustments twice.
- **Parallel processing** — The first JBIG2 read is synchronized. Subsequent decoding and page rendering can run concurrently. With IA disabled, median processing time for 30 pages on an M4 dropped from 7.57 seconds in the serialized test build to 3.16 seconds. The full 538-page output matched that build byte for byte.
- **Scaling and compression** — Switched to native macOS scaling. Lossy JBIG2 no longer performs an extra isolated-pixel cleanup when denoising is off. New JPEG settings default to 85%. Saved values are preserved. For smaller files, try 60%.
- **Layout model** — Model downloads now point directly to the current GitHub repository.

Upgrading from v1.0.2 also brings better document isolation, more accurate bookmark and annotation placement, improved image extraction, safer partial exports, and safeguards for signed and encrypted PDFs.

## v1.0.3 · Build 4

### 中文

- **导出与取消**　保存后不再自动打开访达。可从「文件」菜单定位最近导出。中途停止后，部分 PDF 和 OCR 文本会自动避开已有文件名。
- **多文档工作台**　修复渲染失败仍显示旧页、关闭标签后后台结果回写、自动识别覆盖手动框选等问题。多选编辑、移动页面和撤销时保持源页与参数对应。
- **书签与结构优化**　每份文档独立保存偏移量，修复整数溢出。编辑目录时保留特殊跳转、缩放和网址。统一页宽时同步调整批注和支持的跳转坐标，减少表单、附件和页码标签丢失。
- **扫描与图片提取**　改进整页 JPEG 重采样、贴边裁切、混排插图保护和单色编码。补提继承资源和批注外观中的图片。
- **受保护文档**　输入正确密码可预览加密 PDF，导出需使用获授权的未加密副本。检测到已填写的数字签名或认证签名时阻止重写。应用不验证签署者身份。

本版面向 Apple 芯片，最低编译目标为 macOS 13。发布构建通过 39 项引擎和 33 项离屏界面测试。19 组网页对照中，4 组结构优化输出逐字节一致，7 组扫描的二值像素一致率为 99.418% 至 100%。[查看修复明细、测试口径与限制](docs/BUGFIXES-v1.0.3.zh-CN.md)

### English

- **Export and cancellation** — Saving no longer opens Finder. Use File → Show Last Export in Finder to locate the result. Partial PDF and OCR text exports avoid existing filenames.
- **Document tabs** — Failed previews now clear the previous page. Late background results no longer overwrite closed tabs or manual regions. Batch edits and page reordering keep settings with their source pages.
- **Bookmarks and structure** — Offsets are isolated per document and checked for overflow. Editing preserves destination coordinates, zoom and external links. Uniform page sizing scales annotations and supported destinations. Structure optimization retains form fields, attachments and page labels in the tested documents.
- **Scans and extraction** — Improved JPEG resampling, edge cropping, mixed-layout illustrations and monochrome encoding. Extraction now finds images in inherited resources and annotation appearances.
- **Protected files** — Encrypted PDFs support password-authorized preview. Export requires an authorized unencrypted copy. Detected signatures block PDF rewriting. The app does not verify signer identity.

The Apple silicon build targets macOS 13. All 39 engine and 33 offscreen UI tests passed. Across 19 web comparisons, all four structure outputs matched byte for byte. Binary pixel agreement across the seven scan cases ranged from 99.418% to 100%.

[Earlier releases / 历史版本](https://github.com/anirvacaniya/LeafClearPDF/releases)
