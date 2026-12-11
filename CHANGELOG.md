# Changelog

Notable changes to Remarc. The [GitHub Releases page](https://github.com/handsomeliuyang/Remarc/releases) is the authoritative list going forward.

## 1.2.56 - 2026-12-11

### 修复

- 检测云盘生成的重复同步目录（如 `sync-v4 2`、`devices 2`、`blobs 2` 与设备冲突副本）并在主窗口横幅、同步弹窗与设置页明确告警，同时忽略历史 `sync-v3` 目录 ([aa4c6e1](https://github.com/handsomeliuyang/JotBaton/commit/aa4c6e1581bc9de1ef666682cee84be723588c0e))
- 延后 `sync-v4` 目录创建至实际发布写入前，并改用 `NSFileCoordinator` 协调刷新父目录与创建目录，减少多机同步时的目录竞争窗口 ([aa4c6e1](https://github.com/handsomeliuyang/JotBaton/commit/aa4c6e1581bc9de1ef666682cee84be723588c0e))
- 将云盘冲突图片副本（如 `<digest> (1).blob`）纳入定时与手动云端清理流程，在主文件存在或无活跃引用且超过宽限期后安全回收 ([aa4c6e1](https://github.com/handsomeliuyang/JotBaton/commit/aa4c6e1581bc9de1ef666682cee84be723588c0e))

[完整变更](https://github.com/handsomeliuyang/JotBaton/compare/v1.2.55...v1.2.56)

<!-- remarc-release: {"base_tag": "v1.2.55", "build": "75", "source_sha": "aa4c6e1581bc9de1ef666682cee84be723588c0e"} -->

## 1.2.55 - 2026-12-10

### 新增

- 升级云同步格式至 `sync-v4`：采用按设备隔离的不可变增量日志（`ops/`）+ 定期压缩快照（`snapshots/`），单张卡片改动仅追加小增量文件，不再重写整份大 JSON，同时保持零网盘冲突（旧版 `sync-v3` 目录保留不自动删除） ([ab11dbf](https://github.com/handsomeliuyang/JotBaton/commit/ab11dbf7f140b201fff352b0047431738dd4d725))
- 同步设置页新增云端图片资源数量/占用展示与「清理云端冗余资源」手动清理入口，并标记超过 14 天未同步的失活设备 ([ab11dbf](https://github.com/handsomeliuyang/JotBaton/commit/ab11dbf7f140b201fff352b0047431738dd4d725))

### 优化与修复

- 带标注截图云端瘦身为单 Blob（仅上传底图 + 内联矢量标注，接收端本地渲染成图，消除 3 倍文件放大与跨机重复写入） ([ab11dbf](https://github.com/handsomeliuyang/JotBaton/commit/ab11dbf7f140b201fff352b0047431738dd4d725))
- 软删除的历史卡片不再长期占用云端图片引用，自动 GC 宽限期调整为 24 小时、清理周期 6 小时，超过 14 天的失活设备不再阻塞云端垃圾回收 ([ab11dbf](https://github.com/handsomeliuyang/JotBaton/commit/ab11dbf7f140b201fff352b0047431738dd4d725))
- 修复历史记录过期清理仅在启动时执行的问题，补充每小时定时、唤醒、设置变更与同步前自动清理，并安全回收本地 `images/` 中超过 24 小时的未追踪孤儿图片 ([ab11dbf](https://github.com/handsomeliuyang/JotBaton/commit/ab11dbf7f140b201fff352b0047431738dd4d725))
- 修复列举尚未创建的设备 `snapshots/`、`ops/` 子目录时未将 `NSFileReadNoSuchFileError`（260）视为空目录的问题 ([80fcd31](https://github.com/handsomeliuyang/JotBaton/commit/80fcd31c4bef15728dca9d6e91159d2e7fa09956))

### 其他变更

- 修正 `CloudSyncTests` 中 `#expect` 宏内异步闭包的抛错推断 ([bbdc70a](https://github.com/handsomeliuyang/JotBaton/commit/bbdc70a5a65f69914c14af35d054c86fb493c80b))

[完整变更](https://github.com/handsomeliuyang/JotBaton/compare/v1.2.52...v1.2.55)

<!-- remarc-release: {"base_tag": "v1.2.52", "build": "74", "source_sha": "80fcd31c4bef15728dca9d6e91159d2e7fa09956"} -->

## 1.2.54 - 2026-12-10

### 新增

- 升级云同步格式至 `sync-v4`：采用按设备隔离的不可变增量日志（`ops/`）+ 定期压缩快照（`snapshots/`），单张卡片改动仅追加小增量文件，不再重写整份大 JSON，同时保持零网盘冲突（旧版 `sync-v3` 目录保留不自动删除） ([ab11dbf](https://github.com/handsomeliuyang/JotBaton/commit/ab11dbf7f140b201fff352b0047431738dd4d725))
- 同步设置页新增云端图片资源数量/占用展示与「清理云端冗余资源」手动清理入口，并标记超过 14 天未同步的失活设备 ([ab11dbf](https://github.com/handsomeliuyang/JotBaton/commit/ab11dbf7f140b201fff352b0047431738dd4d725))

### 优化与修复

- 带标注截图云端瘦身为单 Blob（仅上传底图 + 内联矢量标注，接收端本地渲染成图，消除 3 倍文件放大与跨机重复写入） ([ab11dbf](https://github.com/handsomeliuyang/JotBaton/commit/ab11dbf7f140b201fff352b0047431738dd4d725))
- 软删除的历史卡片不再长期占用云端图片引用，自动 GC 宽限期调整为 24 小时、清理周期 6 小时，超过 14 天的失活设备不再阻塞云端垃圾回收 ([ab11dbf](https://github.com/handsomeliuyang/JotBaton/commit/ab11dbf7f140b201fff352b0047431738dd4d725))
- 修复历史记录过期清理仅在启动时执行的问题，补充每小时定时、唤醒、设置变更与同步前自动清理，并安全回收本地 `images/` 中超过 24 小时的未追踪孤儿图片 ([ab11dbf](https://github.com/handsomeliuyang/JotBaton/commit/ab11dbf7f140b201fff352b0047431738dd4d725))

### 其他变更

- 修正 `CloudSyncTests` 中 `#expect` 宏内异步闭包的抛错推断 ([bbdc70a](https://github.com/handsomeliuyang/JotBaton/commit/bbdc70a5a65f69914c14af35d054c86fb493c80b))

[完整变更](https://github.com/handsomeliuyang/JotBaton/compare/v1.2.52...v1.2.54)

<!-- remarc-release: {"base_tag": "v1.2.52", "build": "73", "source_sha": "bbdc70a5a65f69914c14af35d054c86fb493c80b"} -->

## 1.2.53 - 2026-12-10

### 新增

- 升级云同步格式至 `sync-v4`：采用按设备隔离的不可变增量日志（`ops/`）+ 定期压缩快照（`snapshots/`），单张卡片改动仅追加小增量文件，不再重写整份大 JSON，同时保持零网盘冲突（旧版 `sync-v3` 目录保留不自动删除） ([ab11dbf](https://github.com/handsomeliuyang/JotBaton/commit/ab11dbf7f140b201fff352b0047431738dd4d725))
- 同步设置页新增云端图片资源数量/占用展示与「清理云端冗余资源」手动清理入口，并标记超过 14 天未同步的失活设备 ([ab11dbf](https://github.com/handsomeliuyang/JotBaton/commit/ab11dbf7f140b201fff352b0047431738dd4d725))

### 优化与修复

- 带标注截图云端瘦身为单 Blob（仅上传底图 + 内联矢量标注，接收端本地渲染成图，消除 3 倍文件放大与跨机重复写入） ([ab11dbf](https://github.com/handsomeliuyang/JotBaton/commit/ab11dbf7f140b201fff352b0047431738dd4d725))
- 软删除的历史卡片不再长期占用云端图片引用，自动 GC 宽限期调整为 24 小时、清理周期 6 小时，超过 14 天的失活设备不再阻塞云端垃圾回收 ([ab11dbf](https://github.com/handsomeliuyang/JotBaton/commit/ab11dbf7f140b201fff352b0047431738dd4d725))
- 修复历史记录过期清理仅在启动时执行的问题，补充每小时定时、唤醒、设置变更与同步前自动清理，并安全回收本地 `images/` 中超过 24 小时的未追踪孤儿图片 ([ab11dbf](https://github.com/handsomeliuyang/JotBaton/commit/ab11dbf7f140b201fff352b0047431738dd4d725))

[完整变更](https://github.com/handsomeliuyang/JotBaton/compare/v1.2.52...v1.2.53)

<!-- remarc-release: {"base_tag": "v1.2.52", "build": "72", "source_sha": "ab11dbf7f140b201fff352b0047431738dd4d725"} -->

## 1.2.52 - 2026-12-07

### 新增

- 待处理列头及单卡新增「复制并完成」按钮，复制后可直接标记完成并支持 5 秒撤销 ([8637d51](https://github.com/handsomeliuyang/JotBaton/commit/8637d514aa05231a20b52ab4e8106338da498025))
- 速记、截图、划词、网页元素及编辑评论弹窗新增状态选择器，新建时可直接指定待处理、常用、进行中或暂缓状态 ([8637d51](https://github.com/handsomeliuyang/JotBaton/commit/8637d514aa05231a20b52ab4e8106338da498025))

[完整变更](https://github.com/handsomeliuyang/JotBaton/compare/v1.2.51...v1.2.52)

<!-- remarc-release: {"base_tag": "v1.2.51", "build": "71", "source_sha": "8637d514aa05231a20b52ab4e8106338da498025"} -->

## 1.2.51 - 2026-12-07

### 修复

- 移除鼠标划词与拖动监听中的自动模拟 `Cmd+C` 行为，避免在终端、IDE、Figma 等 GPU 渲染应用中频繁触发意外复制、菜单闪烁、剪贴板污染及主线程卡顿；将模拟复制收口至快捷键与外部 URL 按需触发路径，并在发送前等待物理修饰键松开、异步轮询读取剪贴板，修饰键持续按住超时时回退至辅助功能「编辑 → 拷贝」菜单操作 ([4240893](https://github.com/handsomeliuyang/JotBaton/commit/4240893ce8acf0ad087bb42a1e4fe5aa2778c23f))

[完整变更](https://github.com/handsomeliuyang/JotBaton/compare/v1.2.50...v1.2.51)

<!-- remarc-release: {"base_tag": "v1.2.50", "build": "70", "source_sha": "4240893ce8acf0ad087bb42a1e4fe5aa2778c23f"} -->

## 1.2.50 - 2026-12-02

### 新增

- 评论主区域重构为双视图双列看板（「任务」显示待处理 / 进行中，「暂缓 · 常用」显示暂缓 / 常用），批量操作收口至各列标题，全局工具移至底栏 ([5ef8ccd](https://github.com/handsomeliuyang/JotBaton/commit/5ef8ccd1f6e93f87cb1d0b463bacc7f278064304), [815fa58](https://github.com/handsomeliuyang/JotBaton/commit/815fa589abc3bfc0e2756252731f972830ddc995))
- 评论卡片改为图片在上、文字在下的堆叠排版，支持跨列拖放切换状态，悬停主操作与列顶按钮对齐（待处理为实心启动，进行中为实心完成并支持 5 秒撤销），编辑移入卡片点击与右键菜单 ([74497d7](https://github.com/handsomeliuyang/JotBaton/commit/74497d7ef9ed30a8f99244a56df2a541c32853d0), [c0a4c2a](https://github.com/handsomeliuyang/JotBaton/commit/c0a4c2a3db3252ed3c0f62ff409cc57cb24e57d1))
- 侧栏会话支持组内手动拖动排序并通过 `sortIndex` 同步到 iCloud，每行计数固定显示待办总数（待处理 + 进行中） ([241da61](https://github.com/handsomeliuyang/JotBaton/commit/241da61f3149c73d96db5445b02fe8ddb6d6b400), [dec5962](https://github.com/handsomeliuyang/JotBaton/commit/dec596244882b7816d6afe99fcb314a6e19ea51b))

### 修复

- 侧栏拖动改为悬停时在左侧图标位置原地显示 6 点把手并响应零延迟 `DragGesture`，解决点击与拖动竞争识别导致的延迟，同时支持在列表间隙与空白处松手提交排序 ([2e5f75b](https://github.com/handsomeliuyang/JotBaton/commit/2e5f75b80c059698239ba370da885e4f4a593e65), [81603ad](https://github.com/handsomeliuyang/JotBaton/commit/81603ad343d6704c403818d47dfdd3bc5f68d031), [8bd2eeb](https://github.com/handsomeliuyang/JotBaton/commit/8bd2eebee7fe88db47a30b1b1c9fcb79b9d381a1))
- 看板拖放目标拒绝外部应用拖入的文本；会话为空时「暂缓 · 常用」视图正常展示两个空列与对应提示 ([e5953ff](https://github.com/handsomeliuyang/JotBaton/commit/e5953ff157275b51b99f7b21b60b3a4007e1da9a), [7a522aa](https://github.com/handsomeliuyang/JotBaton/commit/7a522aaf16f9543edd0797ee736d585d87ad0c49))

### 性能

- 堆叠卡片缩略图解码宽度按 20pt 步进取整，减少窗口缩放时的缩略图缓存重建 ([19f7f8c](https://github.com/handsomeliuyang/JotBaton/commit/19f7f8cb9326374d9a9be4c45f00edd08ee561d9))

### 其他变更

- 视觉细节对齐原型：补齐置顶分组分隔线、主面板与列容器层级底色、底栏白色浮起视图切换器及无边框更多菜单 ([7934ad2](https://github.com/handsomeliuyang/JotBaton/commit/7934ad2f37400eb4a16e89d1403485882c2100ef), [aa0725a](https://github.com/handsomeliuyang/JotBaton/commit/aa0725a4da6567f3c9755572a18932a38da95ba7))
- 更新 `.gitleaks.toml` 中的 `WebhookTests.swift` 路径以匹配当前测试目录 ([3a1429a](https://github.com/handsomeliuyang/JotBaton/commit/3a1429af847ce6f31cc4071545e7837dc3d1d0bd))

[完整变更](https://github.com/handsomeliuyang/JotBaton/compare/v1.2.49...v1.2.50)

<!-- remarc-release: {"base_tag": "v1.2.49", "build": "69", "source_sha": "c0a4c2a3db3252ed3c0f62ff409cc57cb24e57d1"} -->

## 1.2.49 - 2026-12-01

### 修复

- 对齐主面板底色、左侧会话栏、顶部筛选条、评论卡片表面与「常用」全局蓝色配色，提升亮暗模式层次与可读性 ([d898b38](https://github.com/handsomeliuyang/JotBaton/commit/d898b38daa0c8d5e452cd60dd682cd8201485540))
- 任务列表中将待处理卡片设为「进行中」或点击开始后，卡片保持在原时间顺序位置，不再跳到列表顶部 ([9fc8563](https://github.com/handsomeliuyang/JotBaton/commit/9fc8563b158953bcfc6eb42053ce9c1d7a675550))

[完整变更](https://github.com/handsomeliuyang/JotBaton/compare/v1.2.48...v1.2.49)

<!-- remarc-release: {"base_tag": "v1.2.48", "build": "68", "source_sha": "9fc8563b158953bcfc6eb42053ce9c1d7a675550"} -->

## 1.2.48 - 2026-12-01

### 新增

- 将「常驻」更名为「常用」（Snippets），且不再随批量「复制并开始」一并复制 ([1af6083](https://github.com/handsomeliuyang/JotBaton/commit/1af608371d3299dfd23a9aca01778642b6ffb687))
- 评论列表拆分为「任务」与「常用」两种模式，支持按需切换查看 ([8413d58](https://github.com/handsomeliuyang/JotBaton/commit/8413d5899581b60c4327b425a9a72a389dd7b028))
- 「常用」卡片常驻显示「复制」按钮，方便直接复制使用 ([27d9362](https://github.com/handsomeliuyang/JotBaton/commit/27d9362a7f2d3d08560b219ed24a1dd133d69204))

### 修复

- 新增或恢复任务评论时自动切回「任务」模式，恢复「常用」卡片时则保持停留在「常用」模式 ([c3000b7](https://github.com/handsomeliuyang/JotBaton/commit/c3000b74b804531caf6ea37bb643ad8bfded27bf), [69b080b](https://github.com/handsomeliuyang/JotBaton/commit/69b080b0c83ddd773072e86e6c1122428302d057))
- 「常用」模式下隐藏批量的「全部完成」与「全部删除」操作 ([5b82cc9](https://github.com/handsomeliuyang/JotBaton/commit/5b82cc97992aff796323d9533d297ffaa78e4990))
- 顶栏较窄时使用 `ViewThatFits` 自动折叠「常用」切换按钮的文字标签 ([106e4f3](https://github.com/handsomeliuyang/JotBaton/commit/106e4f34e0b15998ca24e0efb5753aaa5b136804))
- 优化默认「待处理/进行中」筛选无结果时的空状态提示文案 ([28c04a1](https://github.com/handsomeliuyang/JotBaton/commit/28c04a1ded0f350591cb2fc5e0b6e919e7b6622b))
- 修复在「常用」模式下搜索时未显示任务底栏的问题 ([73ae686](https://github.com/handsomeliuyang/JotBaton/commit/73ae6868f27c95d6c3ab0789a232d252d169cfcb))

### 其他变更

- 更新 README 与文档中关于「常用」（Snippets）的说明 ([911fddb](https://github.com/handsomeliuyang/JotBaton/commit/911fddb8c02662ede769681c561bc5a80f81e397))
- 精简列表页状态筛选视图代码并复用列表模型 ([c2a4baf](https://github.com/handsomeliuyang/JotBaton/commit/c2a4baf38644fc25ae7421b1a49b6d775cd09ab7))

[完整变更](https://github.com/handsomeliuyang/JotBaton/compare/v1.2.47...v1.2.48)

<!-- remarc-release: {"base_tag": "v1.2.47", "build": "67", "source_sha": "69b080b0c83ddd773072e86e6c1122428302d057"} -->

## 1.2.47 - 2026-11-27

### 新增

- 评论卡片与历史记录卡片支持整卡点击打开编辑页，缩略图新增悬停放大提示与统一右键复制/另存为菜单 ([2b819fe](https://github.com/handsomeliuyang/JotBaton/commit/2b819fe33c487a33a36725bd8fb22fcd1051a26b))
- 评论编辑页主图按编辑器宽度大图显示，支持随拖动自适应、小屏高度限制与删除附件后自动顺延 ([85db81c](https://github.com/handsomeliuyang/JotBaton/commit/85db81cbb7f1072645bf2bb34dbc042d4dd8534b))

### 其他变更

- 看图预览窗口移除评论文字区，仅保留图片与复制、另存为、标注、关闭工具栏 ([081a45a](https://github.com/handsomeliuyang/JotBaton/commit/081a45aa8590a2e1b3b7cf135722268dd13abcd2))

[完整变更](https://github.com/handsomeliuyang/JotBaton/compare/v1.2.46...v1.2.47)

<!-- remarc-release: {"base_tag": "v1.2.46", "build": "66", "source_sha": "081a45aa8590a2e1b3b7cf135722268dd13abcd2"} -->

## 1.2.46 - 2026-11-26

### 截图与标注

- 框选后默认进入标注，光标保留在评论框，可在设置中关闭自动标注。新增「调整选区」，「仅复制图片」支持 ⌘C，并修复 Esc 和关闭按钮的响应。 [fdd3eeb](https://github.com/handsomeliuyang/JotBaton/commit/fdd3eeb4c56318440816c78aa6642b36ec3fe9d5)

### 评论与会话

- 评论卡片收紧布局，常用操作移至顶部。截图缩略图从顶部裁切，保留截图开头的内容。 [7814bb5](https://github.com/handsomeliuyang/JotBaton/commit/7814bb5298885e08ec609f9deb6696408130b2c3) [40887ff](https://github.com/handsomeliuyang/JotBaton/commit/40887ff89e5702d414e1831f6dea3cc11b59eb2d)
- 可从卡片的「移动到…」按钮或右键菜单将评论移至其他会话。 [a0d7a41](https://github.com/handsomeliuyang/JotBaton/commit/a0d7a413857c146992655cd07dd43d0a2fd98271)
- 浮动编辑器默认更宽，拖动窗口边缘即可调整宽度。 [77635e4](https://github.com/handsomeliuyang/JotBaton/commit/77635e4396a9258a9abf40d0c7e54b05cad9a5a3)
- 「复制并开始」显示待处理条数，「完成」按钮使用强调色，状态筛选项顺序已统一。 [494bc1a](https://github.com/handsomeliuyang/JotBaton/commit/494bc1a0c12887802b2400aaac56034deaf79c57)
- 来源应用名称省略 .app 后缀，评论时间按自然日区分今天和昨天。 [d4bc39a](https://github.com/handsomeliuyang/JotBaton/commit/d4bc39acfcf9a0a2e14b6f27f9547941096d8d78)

### 测试修复

- 修复评论卡片媒体测试中类型重名和参数标签造成的编译错误。 [40782a3](https://github.com/handsomeliuyang/JotBaton/commit/40782a3efe149540ed0c7fc112f91f0ea38d6e5d)

[完整变更](https://github.com/handsomeliuyang/JotBaton/compare/v1.2.44...v1.2.46)

<!-- remarc-release: {"base_tag": "v1.2.44", "build": "65", "source_sha": "40782a3efe149540ed0c7fc112f91f0ea38d6e5d"} -->

## 1.2.45 - 2026-11-26

### 截图与标注

- 框选后默认进入标注，光标保留在评论框，可在设置中关闭自动标注。新增「调整选区」，「仅复制图片」支持 ⌘C，并修复 Esc 和关闭按钮的响应。 [fdd3eeb](https://github.com/handsomeliuyang/JotBaton/commit/fdd3eeb4c56318440816c78aa6642b36ec3fe9d5)

### 评论与会话

- 评论卡片收紧布局，常用操作移至顶部。截图缩略图从顶部裁切，保留截图开头的内容。 [7814bb5](https://github.com/handsomeliuyang/JotBaton/commit/7814bb5298885e08ec609f9deb6696408130b2c3) [40887ff](https://github.com/handsomeliuyang/JotBaton/commit/40887ff89e5702d414e1831f6dea3cc11b59eb2d)
- 可从卡片的「移动到…」按钮或右键菜单将评论移至其他会话。 [a0d7a41](https://github.com/handsomeliuyang/JotBaton/commit/a0d7a413857c146992655cd07dd43d0a2fd98271)
- 浮动编辑器默认更宽，拖动窗口边缘即可调整宽度。 [77635e4](https://github.com/handsomeliuyang/JotBaton/commit/77635e4396a9258a9abf40d0c7e54b05cad9a5a3)
- 「复制并开始」显示待处理条数，「完成」按钮使用强调色，状态筛选项顺序已统一。 [494bc1a](https://github.com/handsomeliuyang/JotBaton/commit/494bc1a0c12887802b2400aaac56034deaf79c57)
- 来源应用名称省略 .app 后缀，评论时间按自然日区分今天和昨天。 [d4bc39a](https://github.com/handsomeliuyang/JotBaton/commit/d4bc39acfcf9a0a2e14b6f27f9547941096d8d78)

[完整变更](https://github.com/handsomeliuyang/JotBaton/compare/v1.2.44...v1.2.45)

<!-- remarc-release: {"base_tag": "v1.2.44", "build": "64", "source_sha": "494bc1a0c12887802b2400aaac56034deaf79c57"} -->

## 1.2.44 - 2026-11-25

### 新增

- 同步支持选择本地同步目录（兼容 Google Drive 桌面版、Syncthing 等网盘或同步文件夹），保持通道隔离与多机无冲突合并。([a4f67f7](https://github.com/handsomeliuyang/JotBaton/commit/a4f67f72afb0b52a58c62803f9ed1cded91151dd))
- 新增云端未引用图片 blob 定期清理机制（需所有设备文件完整可读且超过 3 天宽限期，每 24 小时最多执行一次，兼容 iCloud 占位文件与本地同步目录）。([8ccdc1a](https://github.com/handsomeliuyang/JotBaton/commit/8ccdc1a4fd646cd58ecf73fb9dc51d68e0254775))

### 修复

- 支持在 Herdr 中读取选中的文本。([3c3f49f](https://github.com/handsomeliuyang/JotBaton/commit/3c3f49ffa4e1cd9143c50f0379cee46cbe0a164a))
- 修复多机同步合并移除已清理的历史评论后本机残留图片未被加入待清理队列的问题，并补充回归测试。([8ccdc1a](https://github.com/handsomeliuyang/JotBaton/commit/8ccdc1a4fd646cd58ecf73fb9dc51d68e0254775), [be7e3d0](https://github.com/handsomeliuyang/JotBaton/commit/be7e3d00f0be26b56271dd79d54205fcbfbae536))

[完整变更](https://github.com/handsomeliuyang/JotBaton/compare/v1.2.43...v1.2.44)

<!-- remarc-release: {"base_tag": "v1.2.43", "build": "63", "source_sha": "be7e3d00f0be26b56271dd79d54205fcbfbae536"} -->

## 1.2.43 - 2026-11-19

### 新增

- 将“已转交”调整为“常驻”，用于反复使用的提示词和协作说明；每次“复制并开始”都会加入，批量完成和导出清理时保留，兼容已有数据与同步记录。([78d64f4](https://github.com/handsomeliuyang/JotBaton/commit/78d64f48c26e60499148321b2595c877063e64cb))
- 底栏“复制全部”“复制并开始”“完成进行中任务”仅作用于当前筛选列表中的评论，涵盖滚动区域内尚未显示的卡片；更多菜单保留会话级操作，并更新使用说明与回归测试。([78d64f4](https://github.com/handsomeliuyang/JotBaton/commit/78d64f48c26e60499148321b2595c877063e64cb))

### 修复

- 将进行中评论的导出状态文本统一为 `In Progress`。([78d64f4](https://github.com/handsomeliuyang/JotBaton/commit/78d64f48c26e60499148321b2595c877063e64cb))
- 未保存导出偏好时，默认不添加编号、来源、日期、评论 ID 和类型，保留已保存的用户设置及旧版元数据偏好的兼容行为。([1480beb](https://github.com/handsomeliuyang/JotBaton/commit/1480beb7597083cea50c9e783f8f0d5a144e4825))

[完整变更](https://github.com/handsomeliuyang/JotBaton/compare/v1.2.42...v1.2.43)

<!-- remarc-release: {"base_tag": "v1.2.42", "build": "62", "source_sha": "1480beb7597083cea50c9e783f8f0d5a144e4825"} -->

## 1.2.42 - 2026-11-18

### 新增

- 内容区新增搜索按钮，统一当前会话与历史页的搜索样式、快捷键和多关键词匹配，切换搜索时保持顶栏高度一致。([f2b79a1](https://github.com/handsomeliuyang/JotBaton/commit/f2b79a1643c3173b807b327dab9e659c9bb6399c))
- 卡片底部显示所属会话，点击即可移动或新建会话并支持撤销；左侧长会话名直接裁切，优化数量徽标和文字空间。([f2b79a1](https://github.com/handsomeliuyang/JotBaton/commit/f2b79a1643c3173b807b327dab9e659c9bb6399c))

### 修复

- 改善状态筛选的选中提示，统一列表底栏与同步界面的按钮样式。([73f6667](https://github.com/handsomeliuyang/JotBaton/commit/73f66671ffaa406816e96a1f049cd0c6b5de7a8b))
- 支持从历史卡片打开、编辑内容及预览截图。([b39d9f4](https://github.com/handsomeliuyang/JotBaton/commit/b39d9f422046d5e59f990f80a0e436d68b4946a0))
- 改善评论列表使用鼠标滚轮时的滚动流畅度。([2338b4e](https://github.com/handsomeliuyang/JotBaton/commit/2338b4e75fc2b5e79c82b8aa1a9d7e405fb20e4c))
- 避免未发生内容变化的保存与本机状态更新反复触发 iCloud 同步。([7954ff6](https://github.com/handsomeliuyang/JotBaton/commit/7954ff6c06f1bb93a1e94160688df84502d3ce7b))

[完整变更](https://github.com/handsomeliuyang/JotBaton/compare/v1.2.41...v1.2.42)

<!-- remarc-release: {"base_tag": "v1.2.41", "build": "61", "source_sha": "f2b79a1643c3173b807b327dab9e659c9bb6399c"} -->

## 1.2.41 - 2026-11-17

### 新增

- 复制和导出 Markdown 支持可自定义的整体后缀，默认追加“先对齐方案再执行”；可在设置中关闭或修改。([2735580](https://github.com/handsomeliuyang/JotBaton/commit/273558091dc6623d8783819171d80e609508a5c6))

### 修复

- 新建任务时选择会话会同步更新主窗口的当前会话，并保留草稿选择的目标会话。([73b50ca](https://github.com/handsomeliuyang/JotBaton/commit/73b50caac9593d9384601b75152b6f7a0d58d920))
- 编辑器支持在可调整大小的独立窗口中查看完整引用，并可选中文本或复制全文。([f8b33ff](https://github.com/handsomeliuyang/JotBaton/commit/f8b33ff361fc73de9c7b24c7fa147fdb5429429a))
- 修复菜单栏外观通知触发重复重绘、导致 CPU 占用过高的问题。([c27a0a9](https://github.com/handsomeliuyang/JotBaton/commit/c27a0a9ff019cc51a26e93644be4685b41e3a60e))

### 性能与体验

- 增大任务面板默认高度，保留原生滚动惯性和边缘回弹，减少卡片悬停引发的刷新与动画。([2735580](https://github.com/handsomeliuyang/JotBaton/commit/273558091dc6623d8783819171d80e609508a5c6))
- 截图缩略图改为后台降采样并缓存，减少滚动时主线程的图片读取与解码开销。([2735580](https://github.com/handsomeliuyang/JotBaton/commit/273558091dc6623d8783819171d80e609508a5c6))

[完整变更](https://github.com/handsomeliuyang/JotBaton/compare/v1.2.40...v1.2.41)

<!-- remarc-release: {"base_tag": "v1.2.40", "build": "60", "source_sha": "273558091dc6623d8783819171d80e609508a5c6"} -->

## 1.2.40 - 2026-11-14

### 新增

- iCloud 改为自动增量同步任务、会话和图片，支持离线编辑、逐字段合并、冲突提示及合并前恢复点。([5e79731](https://github.com/handsomeliuyang/JotBaton/commit/5e7973115571fa6668ea76c671bcc9aadb831d3f))
- 重绘菜单栏图标：支持数量、圆点和关闭指示，新增橙色同步异常标记，并遵循系统减少动态效果设置。([5e79731](https://github.com/handsomeliuyang/JotBaton/commit/5e7973115571fa6668ea76c671bcc9aadb831d3f))
- 同步浮层新增文件夹按钮，可直接在 Finder 中打开当前版本的 iCloud 同步目录。([d58a646](https://github.com/handsomeliuyang/JotBaton/commit/d58a64671e1812835dbe43d424f54e2b55eb570c))

### 修复

- 补全本机版本胜出时的冲突备选内容，阻止关闭同步后的后续合并与发布，并修复离线新增任务进入隐藏收件箱的问题。([d58a646](https://github.com/handsomeliuyang/JotBaton/commit/d58a64671e1812835dbe43d424f54e2b55eb570c))
- 云端图片下载完成后刷新缩略图，阻止同步目录通过符号链接重定向，并保留已有恢复资料。([d58a646](https://github.com/handsomeliuyang/JotBaton/commit/d58a64671e1812835dbe43d424f54e2b55eb570c))

### 使用变化

- 正式版同步目录改为 iCloud Drive/JotBaton，Dev 改为 iCloud Drive/JotBaton Dev；直接同步当前本机数据，不导入或回退到旧 Remarc 云端目录及备份。原手动快照流程由自动同步替代。([5e79731](https://github.com/handsomeliuyang/JotBaton/commit/5e7973115571fa6668ea76c671bcc9aadb831d3f), [d58a646](https://github.com/handsomeliuyang/JotBaton/commit/d58a64671e1812835dbe43d424f54e2b55eb570c))

[完整变更](https://github.com/handsomeliuyang/JotBaton/compare/v1.2.39...v1.2.40)

<!-- remarc-release: {"base_tag": "v1.2.39", "build": "59", "source_sha": "d58a64671e1812835dbe43d424f54e2b55eb570c"} -->

## 1.2.39 - 2026-11-14

### 新增

- 新增「暂缓」评论状态，使用玫紫色和暂停图标，自动排在活跃评论之后，并支持筛选及手动恢复待处理。（[提交](https://github.com/handsomeliuyang/JotBaton/commit/e9acb833a56626840756a57af97a5bad655c954e)）

### 优化

- 顶部筛选调整为「待处理、已转交、进行中、暂缓」，已转交独立计数，移除已完成筛选。（[提交](https://github.com/handsomeliuyang/JotBaton/commit/e9acb833a56626840756a57af97a5bad655c954e)）
- 单条与批量启动统一只复制待处理和进行中的评论；待处理转为进行中，已转交、暂缓、已完成均跳过，无可处理评论时禁用启动。（[提交](https://github.com/handsomeliuyang/JotBaton/commit/e9acb833a56626840756a57af97a5bad655c954e)）
- 再次启动进行中的评论保留原状态；完成按钮继续仅处理进行中的评论，普通复制仍保留完整内容。（[提交](https://github.com/handsomeliuyang/JotBaton/commit/e9acb833a56626840756a57af97a5bad655c954e)）

[完整变更](https://github.com/handsomeliuyang/JotBaton/compare/v1.2.38...v1.2.39)

<!-- remarc-release: {"base_tag": "v1.2.38", "build": "58", "source_sha": "e9acb833a56626840756a57af97a5bad655c954e"} -->

## 1.2.38 - 2026-11-13

### 重大变更

- 正式采用 JotBaton 名称与独立图标，应用、菜单栏、Dev 标识及浏览器配套界面统一品牌；保留原有 Bundle ID、签名及本地/iCloud 数据目录。旧 Remarc 版本需手动升级一次，之后使用新版更新流程。安装包文件名暂保留 `Remarc-` 前缀以兼容已有下载入口。([1233b54](https://github.com/handsomeliuyang/JotBaton/commit/1233b54f421c045e899b053568f330a7614e7276))
- 移除内置语音功能及现有 MCP/agent 集成，当前工作流为快速记录、复制给外部 AI 执行、手动标记完成。([badd431](https://github.com/handsomeliuyang/JotBaton/commit/badd43106f2c7bed7845838f487e12622682af69), [36aca55](https://github.com/handsomeliuyang/JotBaton/commit/36aca55837f1abae5aae7f87d7a2bfa5d34a7252))

### 新增与修复

- 正式版支持经 Sparkle 验证的应用内升级：下载并校验原生安装包，备份应用与数据后安装、重启。Dev 保持渠道隔离。([e209a77](https://github.com/handsomeliuyang/JotBaton/commit/e209a77cfe116e27f30b92b7b7fbbad874c30f50))
- 增加速记快捷键，方便随时记录临时想法。([badd431](https://github.com/handsomeliuyang/JotBaton/commit/badd43106f2c7bed7845838f487e12622682af69))
- 取消会话数量限制，并修正浮窗高度。([53e1ef1](https://github.com/handsomeliuyang/JotBaton/commit/53e1ef1ce49e9a0bb096688d09fbe2cee4a6dce3))

### 其他变更

- 发布流程从提交生成更新日志，并在侧栏显示版本信息。([e28548a](https://github.com/handsomeliuyang/JotBaton/commit/e28548ab16e782ba0e36c98a5cece5fba65661f2))
- GitHub 仓库改名为 JotBaton 并解除 fork 关系，保留历史发布资产和发布配置，更新独立维护与发布说明。([ea2134f](https://github.com/handsomeliuyang/JotBaton/commit/ea2134f6ae54d9e29556bc4c8ed304dafe62141f))
- 同步 JotBaton 品牌后的发布保护与 Webhook 测试断言，保持原有仓库保护和签名发布检查。([2b65402](https://github.com/handsomeliuyang/JotBaton/commit/2b6540224e113728ee3c6acca084be3163b81d2a))

[完整变更](https://github.com/handsomeliuyang/JotBaton/compare/v1.2.36...v1.2.38)

<!-- remarc-release: {"base_tag": "v1.2.36", "build": "57", "source_sha": "2b6540224e113728ee3c6acca084be3163b81d2a"} -->

## 1.2.37 - 2026-11-13

### 重大变更

- 正式采用 JotBaton 名称与独立图标，应用、菜单栏、Dev 标识及浏览器配套界面统一品牌；保留原有 Bundle ID、签名及本地/iCloud 数据目录。旧 Remarc 版本需手动升级一次，之后使用新版更新流程。安装包文件名暂保留 `Remarc-` 前缀以兼容已有下载入口。([1233b54](https://github.com/handsomeliuyang/JotBaton/commit/1233b54f421c045e899b053568f330a7614e7276))
- 移除内置语音功能及现有 MCP/agent 集成，当前工作流为快速记录、复制给外部 AI 执行、手动标记完成。([badd431](https://github.com/handsomeliuyang/JotBaton/commit/badd43106f2c7bed7845838f487e12622682af69), [36aca55](https://github.com/handsomeliuyang/JotBaton/commit/36aca55837f1abae5aae7f87d7a2bfa5d34a7252))

### 新增与修复

- 正式版支持经 Sparkle 验证的应用内升级：下载并校验原生安装包，备份应用与数据后安装、重启。Dev 保持渠道隔离。([e209a77](https://github.com/handsomeliuyang/JotBaton/commit/e209a77cfe116e27f30b92b7b7fbbad874c30f50))
- 增加速记快捷键，方便随时记录临时想法。([badd431](https://github.com/handsomeliuyang/JotBaton/commit/badd43106f2c7bed7845838f487e12622682af69))
- 取消会话数量限制，并修正浮窗高度。([53e1ef1](https://github.com/handsomeliuyang/JotBaton/commit/53e1ef1ce49e9a0bb096688d09fbe2cee4a6dce3))

### 其他变更

- 发布流程从提交生成更新日志，并在侧栏显示版本信息。([e28548a](https://github.com/handsomeliuyang/JotBaton/commit/e28548ab16e782ba0e36c98a5cece5fba65661f2))
- GitHub 仓库改名为 JotBaton 并解除 fork 关系，保留历史发布资产和发布配置，更新独立维护与发布说明。([ea2134f](https://github.com/handsomeliuyang/JotBaton/commit/ea2134f6ae54d9e29556bc4c8ed304dafe62141f))

[完整变更](https://github.com/handsomeliuyang/JotBaton/compare/v1.2.36...v1.2.37)

<!-- remarc-release: {"base_tag": "v1.2.36", "build": "56", "source_sha": "ea2134f6ae54d9e29556bc4c8ed304dafe62141f"} -->

## 1.2.30 - 2026-11-12

- Session counts now follow the selected comment status filters, including multiple selections and all statuses when none are selected.
- Comment status changes update each session's count immediately; sessions with zero matching comments remain visible.
- Release artifact downloads explicitly use the current workflow run and authenticated GitHub API access.

## 1.2.29 - 2026-11-11

- Production now checks this repository's GitHub Releases and opens the installer matching the Mac's architecture for manual installation.
- Production builds, both full Swift test profiles and publication run through the manually dispatched GitHub Release workflow. Local builds are Dev only.
- Removes the iCloud software publisher and automatic installer while preserving channel-isolated iCloud data snapshot synchronization.

## 0.5.1 - 2026-08-06

- Fixes an update issue where the previous Claude Code integration could be removed before the new plugin was installed
- More reliable one-click plugin install when the command line prints warnings

## 0.5.0 - 2026-08-06

- Claude Code integration is now a plugin: one-click install from Preferences or onboarding, with automatic cleanup of the old integration
- Webhooks: send comment events (created, resolved, deleted) to any service as HTTP POST
- Compact timestamps on comment cards, loopback-only extension listener, and an updated speech recognition stack

## 0.4.1 - 2026-05-12

- Improvements to web context capture when commenting on web pages
- Improvements to dictation and voice notes
- Bug fixes and polish

## 0.4.0 - 2026-05-08

- Improved MCP integration logic; Remarc now auto-installs a skill for Claude / Codex / Cursor
- Added MCP integration installers for Codex and Cursor
- Improved Chrome/web context capture for comments and screenshots
- Improved dictation reliability and microphone selection; built-in mic is preferred over AirPods unless a better mic is available
- Lots of other quality-of-life improvements

## 0.3.3 - 2026-03-31

- Added Show in Dock preference for window management
- Onboarding and settings windows are now focusable and miniaturizable
- Fixed MCP/hook script paths for release builds
- Fixed tooltip dismissal on activation policy switch
- Improved settings titlebar appearance

## 0.3.2 - 2026-03-27

- Lowered minimum macOS version from 14.4 to 14.0 (Sonoma)

## 0.3.1 - 2026-03-24

- Added Chrome extension information to settings and invite page

## 0.3.0 - 2026-03-24

- New landing page for the Remarc Early Testing program
- Fixed comment and overlay positioning on external displays
- Added tooltip position setting (above or below selection)
- Added Open Remarc and Start Crit Mode global shortcuts
- Added sound effects toggle and improved dictation sound timing
- Fixed tooltip shadow clipping and AX activation fallback

## 0.2.2 - 2026-03-21

- Added mic and screen recording permission checks to onboarding
- Added paste last dictation shortcut (Ctrl-Opt-L)
- Added Claude Desktop setup section and permissions tip in settings
- Improved button contrast in dark mode
- Fixed crash when switching audio input device between recordings
- Fixed push-to-talk keyUp forwarding to comment box
- Changed default shortcuts to use Control+Option

## 0.2.1 - 2026-03-21

- Improved first-run reliability for MCP dependency detection
- Show MCP error state in main window when Node.js or Claude CLI is missing

## 0.2.0 - 2026-03-21

- Added voice input with WhisperKit and Parakeet transcription engines
- Added dictation mode with fn/globe key shortcut support
- Added Claude Code integration with MCP server, hooks, and session management
- Added in-app feedback feature
