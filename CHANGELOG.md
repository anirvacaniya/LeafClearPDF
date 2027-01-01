# LeafClear PDF 更新记录 / Changelog

## v1.0.3 · Build 6

### 中文

从 v1.0.2 升级后，扫描导出会复核疑似空白页。多文档编辑、书签写回、结构优化、图片提取和取消导出也有改进。

#### 扫描、旋转与压缩

- **黑白页内容丢失**　整页只有一张符合条件的 1 位图，且位置、尺寸与输出匹配时，直接读取原始像素。解码失败或读到全白时再绘制一次。若读取失败且重绘仍无法确认内容，导出会停止并提示页码。
- **细小笔迹**　已经二值化的页面跳过空白纸张判断，保留稀疏的页码、签名和标点。关闭降噪后，JBIG2 有损编码不再额外清除孤立像素。
- **纠偏与旋转**　修复 CPU 旋转时错误释放缓冲区导致的崩溃。Metal 创建计算任务或执行失败时，CPU 从原始像素重新处理，避免重复旋转或调整色阶。
- **并行渲染**　首次读取 JBIG2 图像时进行同步，避免多个任务同时初始化解码器。后续解码和整页绘制可并行。根据输入和输出像素数限制并发，降低大页面同时处理时的内存占用。
- **图文混排**　只有符合条件的整页图像才跳过页面绘制，避免遗漏叠加的文字、矢量线条或蒙版。开启自动混排后，未预览的页面也会在导出时识别插图。纠偏后按四个顶点裁切彩色区域，编码失败会提示。
- **缩放与 JPEG**　采用 macOS 系统缩放。彩色页面和插图使用静态链接的 libjpeg-turbo，灰度图和回退路径使用 ImageIO，并换算质量刻度。新配置默认 85%，已保存的明确数值保持不变。需要更小文件时可调低至 60%。

#### 多文档编辑与版面识别

- **预览和标签页**　预览失败时清空旧画面。快速切换或关闭文档后，旧的预览、分析和文件面板结果不会写入其他文档。手动修改保护区后，较早启动的自动识别不会覆盖新框选。
- **多选与页序**　支持将选中页移至末尾。批量调节、移动、撤销、重做和导出时，源页、参数、选区与检测结果保持对应。
- **裁切与配置**　回车确认裁切，Esc 放弃草稿。扫描和 OCR 共用边界计算，修复贴边小框漏行、漏列和越界。修正网页 v35 配置导入、导出时锐化和细节增强等参数的换算。
- **AI 模型**　协调模型安装、删除、缓存刷新与正在运行的预测。更新 PP-DocLayoutV4 下载地址，可从应用内单独下载。

#### 书签、结构优化与图片提取

- **书签编辑**　每个文档独立保存偏移量与选区。选中时仅调整所选书签，处理极端偏移值时避免整数溢出。草稿页码可以超过末页，写入时限制在有效范围内。修正同级插入、子树粘贴和文本追加的层级。
- **跳转与链接**　重命名、移动或调整层级时保留页内位置、缩放、命名目标、网址和样式。修改共享目标时为当前书签创建副本，避免其他书签跟着跳页。
- **结构保留**　书签写回和结构优化通过系统 JavaScriptCore 离线运行随包提供的 pdf-lib，在原 PDF 对象上修改，保留表单、附件和页码标签。统一页宽时同步缩放页面框、批注和支持的跳转坐标。扫描优化仍会重建页面。
- **图片提取**　补查父级继承的资源、嵌套表单对象、蒙版和批注外观，能找到只出现在印章中的图片。写入失败计入失败数，同名输出不覆盖已有文件。

#### 导出与文档保护

- **保存与取消**　保存成功后不再自动打开访达，可使用「文件 → 在访达中显示最近导出」。中途停止时，部分 PDF 和 OCR 文本遇到重名会自动编号。批量图片导出使用新目录。
- **加密与签名**　输入正确密码后可在当前会话预览加密 PDF，导出需使用获授权的未加密副本。检测到已填写的签名字段或认证签名时阻止重写。应用不验证签署者身份。
- **系统兼容性**　统一 Swift、C、静态库与应用声明的最低系统版本。Apple 芯片安装包以 macOS 13.0 为最低编译目标，尚未在 macOS 13 真机验证。

#### 验证结果

- M4 上通过 43 项原生引擎测试和 33 项离屏界面测试，覆盖 Metal、Core ML 版面识别和 Vision OCR。11 页版面样本中的 9 个含图页和 2 个纯文字页均分类正确。OCR 测试验证了可搜索文字层的写入与读取。
- JBIG2 和 CCITT G4 样本共冷启动 300 次，900 页导出位图与对应输入逐像素一致。
- 关闭 IA 模式，在 M4 上对同一本书的前 30 页各测 3 次，串行修复版耗时中位数为 7.57 秒，并行版为 3.16 秒。538 页整本输出逐字节一致。此项比较针对两种并发实现，不代表所有文档相对 v1.0.2 的提速。

### English

This release covers all changes since v1.0.2. It addresses missing content in scans, crashes during rotation, and data loss when switching documents or cancelling exports.

#### Scanning and compression

- **Blank pages** — Read the original pixels of eligible full-page 1-bit images when placement and output dimensions match. Render the page independently if decoding fails or returns white. If decoding fails and the second pass cannot establish the content, stop and report the page number.
- **Sparse ink** — Preserve small page numbers, signatures and punctuation on binary pages. Lossy JBIG2 no longer removes isolated pixels in a second cleanup pass when denoising is off.
- **Rotation and deskew** — Fixed incorrect buffer ownership during CPU rotation. If a Metal operation fails, the CPU restarts from the original pixels to avoid applying rotation or tone adjustments twice.
- **Parallel rendering** — Synchronize the first JBIG2 read, then decode and render pages concurrently. Worker limits account for both input and output dimensions to reduce memory pressure on large pages.
- **Mixed layouts** — Check for overlaid text, vector content and masks before decoding a full-page image directly. Detect illustrations during export even on pages never previewed. Preserve all four corners after deskew and report image encoding failures.
- **Scaling and JPEG** — Use native macOS scaling. Color pages and illustrations use statically linked libjpeg-turbo. Grayscale and fallback encoding use ImageIO with a calibrated quality scale. New settings default to 85%. Explicit saved values remain unchanged. Try 60% for smaller files.

#### Editing and layout detection

- **Previews and tabs** — Clear stale images after a failed preview. Ignore late preview, analysis and file-panel results for closed or unrelated documents. Manual region edits take precedence over older detection results.
- **Page order** — Move selected pages to the end. Keep source pages, settings, selections and detected regions together during batch editing, moves, undo, redo and export.
- **Crop and settings** — Return applies a crop and Escape discards it. Scanning and OCR share pixel bounds at page edges. Fixed sharpening and detail settings when exchanging configuration files with the v35 web tool.
- **AI model** — Coordinate model installation, removal and cache updates with active predictions. The optional PP-DocLayoutV4 download points to the current repository.

#### Bookmarks, PDF structure and images

- **Outline editing** — Store offsets and selections per document. Apply offsets to selected entries when present, handle integer overflow and clamp draft destinations to the page range on save. Fixed sibling insertion, subtree pasting and text imports.
- **Destinations** — Preserve page coordinates, zoom, named destinations, URLs and styles when renaming or moving entries. Changing one shared target no longer redirects unrelated bookmarks.
- **Structure optimization** — Edit existing PDF objects offline with the bundled pdf-lib and system JavaScriptCore. Preserve forms, attachments and page labels. Uniform page sizing adjusts page boxes, annotations and supported destinations. Scan optimization still rebuilds pages.
- **Extraction** — Find images in inherited resources, nested forms, masks and annotation appearances, including stamps. Count failed writes correctly and protect existing files from name collisions.

#### Export and compatibility

- **Saving and cancellation** — Saving no longer opens Finder automatically. Use File → Show Last Export in Finder. Partial PDFs and OCR text files receive a unique suffix if needed. Batch image exports use a new folder.
- **Protected documents** — A correct password allows preview for the current session. Export requires an authorized unencrypted copy. Detected filled signature fields or certification signatures prevent rewriting. The app does not verify signer identity.
- **Deployment** — The Apple silicon build targets macOS 13.0 consistently across Swift, C, static dependencies and the app bundle. Runtime behavior on macOS 13 hardware has not been verified.

#### Verification

- On an M4, 43 engine tests and 33 offscreen UI tests passed, including Metal, Core ML layout detection and Vision OCR. The layout model classified all nine illustrated and two text-only sample pages correctly. The OCR check verified a readable, searchable text layer.
- Across 300 cold launches, all 900 exported JBIG2 and CCITT G4 sample bitmaps matched their inputs pixel for pixel.
- With IA off, median time over three runs on the first 30 pages of one book fell from 7.57 seconds in a serialized test build to 3.16 seconds in the parallel build. The full 538-page outputs matched byte for byte. This benchmark compares two rendering implementations.

[历史版本 / Earlier releases](https://github.com/anirvacaniya/LeafClearPDF/releases)
