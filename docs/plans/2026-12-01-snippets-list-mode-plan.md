# 「常驻」改为「常用」+ 任务 / 常用 切换：执行文档

- 日期：2026-12-01
- 执行：agy；审核：Claude
- 交互原型（已确认，画板 E）：https://claude.ai/artifact/RsMo5NV8qmsBCXs1TfFDSE
- 仓库规则：先读 `AGENTS.md`、`ARCHITECTURE.md`。所有用户可见文案禁止使用破折号（—），用 `-`。颜色只用 `remarc*` token。

## 0. 背景与目标

现状问题：
1. 列表把待处理、进行中、常驻、暂缓按时间混排；想找常驻要不停滚动。
2. 「常驻」(`CommentStatus.reusable`，wire 值 `handedOff`) 现在会在底部 ▶「开始」时被一起复制出去，但用户的真实用法是：常驻 = 经常要用的提示词（如发布流程），**只在需要时从卡片上单独复制**，不应混进批量开始。

目标（已与维护者对齐）：
1. 「常驻」改名「常用」，英文界面一起改（English: `Snippet` / 复数 `Snippets`）。
2. 列表分为两种模式：**任务**（待处理 / 进行中 / 暂缓）和**常用**，不会同屏混排。
3. 批量 ▶「开始」不再包含常用。
4. 左侧会话侧栏**结构保持原样**（搜索框、+、收件箱、会话列表都不动）。

## 1. 交互规格（以原型画板 E 为准）

### 1.1 头部（一行，沿用 A2 布局）

```
[ ○5  ◐1  ⏸3 ]  |  ☆ 常用 2            🔍 ✎ ⌖
  状态筛选组    分隔线  常用按钮           原有按钮不变
```

- 状态筛选组只保留三个：待处理、进行中、暂缓（去掉原来的常驻 chip）。
- 分隔线：1pt 宽、18pt 高的 hairline（用 `remarcHairline`）。
- 「常用」按钮：星形图标 + 文案「常用」+ 当前会话的常用数量。
  - 未选中：`remarcInfo` 前景色 + 浅底（`remarcInfo` 低透明度，参考 `StatusDotView` 的胶囊底）。
  - 选中（常用模式）：`remarcInfoButtonFill` 实心底 + 白色前景。
  - tooltip：任务模式「常用：经常复制来用的内容」；常用模式「再点一次返回任务」。

### 1.2 任务模式下的状态筛选

- **单击**某个状态：只看这一种（solo）。
- 再单击**已经 solo 的那个**：恢复默认（待处理 + 进行中）。
- **⌘ 单击**：在当前选择上增删这一项（多选）；如果删到空，恢复默认。
- 默认选择：`[.open, .inProgress]`。选择永远非空。
- tooltip：`<状态名>: <说明>. 单击只看这一种，再点恢复默认；⌘ 单击多选`（英文同步翻译）。

### 1.3 常用模式

- 点「常用」进入常用模式：列表只显示**当前会话**中状态为常用的评论，卡片样式和任务卡片完全一样。
- 此时左侧状态筛选组**整体变灰（opacity 0.5）并整体变成一个按钮**：
  - 组内三个 chip 保持进入常用前的选中外观，但**不能单独点击**。
  - 点组内任意位置 = 回到任务模式，**保留进入常用前的筛选**，不触发任何单个状态的切换。
  - tooltip / accessibilityLabel：「返回任务」。
- 再点一次「常用」按钮也回到任务模式。
- **常用模式跨会话保持**：在常用模式下点左侧其他会话，仍停留在常用模式。模式用 `@AppStorage` 持久化（与现有 `commentListStatusFilters` 同级，全局，不按会话存）。
- 当前会话没有常用时显示空状态：第一行「这个会话还没有常用内容」，第二行「在任意卡片的状态菜单里选「常用」」。
- 搜索（⌘F）行为不变：搜索时仍跨所有状态匹配（现有 `visibleComments` 的规则），不受模式影响。

### 1.4 列表排序（任务模式）

任务模式内顺序：**进行中 → 待处理 → 暂缓 → 已完成**，每组内部沿用当前「最新在前 / 最旧在前」设置。常用模式：按当前排序设置排列。

### 1.5 左侧会话侧栏

- 视觉和结构不改。
- **只改数字**：会话角标数量跟随当前模式。
  - 任务模式：当前任务筛选下的数量（现有逻辑，只是筛选集合里不再可能含常用）。
  - 常用模式：该会话的常用数量。

### 1.6 卡片（`CommentCardView`）

- 常用卡片（`status == .reusable`）：在头部 `StatusDotView` 左侧**常驻显示**一个「复制」胶囊按钮（不需要 hover），`remarcInfo` 前景 + 浅底，点击调用现有 `ExportManager.shared.copyCommentToClipboard(comment)`，toast「已复制到剪贴板」（沿用现有 key `Copied to clipboard`）。
- 常用卡片的 hover 操作栏：**去掉 ▶（复制并开始）**，也去掉重复的复制按钮；编辑、移动、webhook、删除保留。
- 其他状态的卡片不变。
- 复制常用后**状态不变**（现有逻辑已满足，确认不回归）。

### 1.7 底部栏

- 任务模式：不变（复制全部、▶ 开始、完成、更多、同步、设置）。
- 常用模式：**隐藏**「复制全部」「▶ 开始」「完成」三个按钮；左侧显示一行次要文字「点卡片上的「复制」即可使用，状态不会改变」；右侧「更多」、同步按钮、设置保留（应用级入口）。
- 底栏高度两种模式保持一致，避免列表高度跳动。

### 1.8 批量开始 / 复制范围

- ▶「开始」只复制并处理 **待处理 + 进行中**；不再包含常用。
- ▶ 的 tooltip 改为「复制当前列表中的待处理和进行中评论；将 N 条待处理设为进行中，并保留评论」（英文同步）。
- 「复制全部」仍复制当前列表可见的评论（任务模式下自然不含常用）。

## 2. 代码改动清单

> 不新增源文件，避免 SwiftPM 源归属和 `tests/architecture` 的 ownership 检查需要同步。如确需新增，按 `ARCHITECTURE.md` 同步 manifest 与架构测试。
> 标准构建 macOS 14，另有 Ventura (macOS 13) profile：不要无条件使用 macOS 14+ 专属 API（如 `onKeyPress`），需要时加 `#available`。

### 2.1 `Sources/Features/Comments/Model/CommentStatus.swift`

- 新增：
  ```swift
  /// Bulk "Copy and Start" only hands off task work; Snippets are copied on demand from their card.
  public var joinsBulkHandoff: Bool { self == .open || self == .inProgress }
  ```
- `exportLabel`：`.reusable` 改为 `"Snippet"`。
- `localizedLabel`：`.reusable` 改用 key `"Snippet"`。
- `iconName`：`.reusable` 改为 `"star"`（原型为星形）。
- 保留 enum case 名 `reusable` 和 raw value `"handedOff"`，**不改**（同步与已有数据依赖它）。
- `canStartDevelopment` 保持不变（单卡开始的底层逻辑不动，UI 层隐藏入口即可）。

### 2.2 `Sources/Features/Comments/Policy/CommentListQuery.swift`

1. `CommentStatusFilter`
   - `displayOrder` 改为 `[.open, .inProgress, .deferred]`。`allCases` 和 raw value 不变（持久化兼容）。
   - `.reusable` 的 `title` / `help` / `emptyStateTitle` 改为常用的文案（见第 3 节）。
   - 新增 `public static let taskDefault: Set<CommentStatusFilter> = [.open, .inProgress]`。
   - 新增纯函数（便于测试）：
     ```swift
     /// Stored selection for the task list: drops Snippets (they have their own mode) and never returns empty.
     public static func taskSelection(from storageValue: String) -> Set<CommentStatusFilter>
     /// Plain click solos a status (clicking the soloed one restores the default);
     /// additive (⌘) click toggles it, falling back to the default when emptied.
     public static func pressing(_ filter: CommentStatusFilter, in selection: Set<CommentStatusFilter>, additive: Bool) -> Set<CommentStatusFilter>
     ```
     `taskSelection`：解析旧值后去掉 `.reusable`；结果为空则返回 `taskDefault`。这同时完成老用户存储值的迁移（老值为空 = 以前的「全部」，迁移后变成默认）。
2. 新增模式枚举（放在同一文件）：
   ```swift
   public enum CommentListMode: String, Sendable { case tasks, snippets }
   ```
3. `visibleComments` 增加 `mode: CommentListMode` 参数（调用方全部更新）：
   - 搜索词非空：保持现有行为（跨所有状态，`unresolvedFirst`）。
   - `.snippets`：只保留 `.reusable`，按 `newestFirst` 排序。
   - `.tasks`：排除 `.reusable`，按 `statuses` 过滤，再按 `进行中 → 待处理 → 暂缓 → 已完成` 分组排序（新函数 `taskOrder(_:)`，组内保持原排序）。
4. `countsBySession` 增加 `mode` 参数：`.snippets` 时只数 `.reusable`；`.tasks` 时用传入的任务筛选（排除 `.reusable`）。

### 2.3 `Sources/Features/Comments/UI/Export/ExportManager.swift`

- `copySessionAndStartDevelopment`：过滤条件由 `canStartDevelopment` 改为 `joinsBulkHandoff`，更新函数上方注释（去掉 reusable context 的描述）。
- `copyCommentAndStartDevelopment` 不改。

### 2.4 `Sources/Features/Comments/UI/List/PopoverContentView.swift`

- 新增 `@AppStorage("commentListMode") private var listModeStorage = CommentListMode.tasks.rawValue` 与计算属性 `listMode`。
- `statusFilters` 改为 `CommentStatusFilter.taskSelection(from: statusFilterStorage)`。
- `toggleStatusFilter` 替换为 `pressStatusFilter(_:additive:)`，内部调用 `CommentStatusFilter.pressing`。⌘ 判断：`NSEvent.modifierFlags.contains(.command)`。
- `listModel` 传入 `mode`；`ListModel` 增加当前会话常用数量 `snippetCount`。
- `normalHeader`：按 1.1 / 1.3 实现。常用模式下状态组用**一个** `Button` 包裹三个只读 chip 外观（不要嵌套 Button），`opacity(0.5)`，action = 切回 `.tasks`。保留现有 `accessibilityIdentifier` 风格，新增：
  - `remarc.comments.snippets.toggle`（常用按钮）
  - `remarc.comments.tasks.back`（常用模式下的状态组按钮）
- `SessionSidebarView(statusFilters:)` 调用处同时传 `mode`。
- 空状态 `emptyFilterMessage`：常用模式返回 1.3 的两行文案。
- `footer`：常用模式下隐藏三个任务按钮并显示 1.7 的说明文字；▶ 的 `disabled` 条件改用 `joinsBulkHandoff`；更新 ▶ 的 help 文案（1.8）。
- 切换会话时（`activeSessionID` onChange）**不要**重置模式。
- `StatusFilterChip` 复用于只读外观即可（可加 `isInteractive` 参数或拆出纯外观子视图），不要复制粘贴一份。

### 2.5 `Sources/Features/Comments/UI/Sessions/SessionSidebarView.swift`

- 新增 `var mode: CommentListMode = .tasks`，`countsBySession` 传入。其余不动。

### 2.6 `Sources/Features/Comments/UI/List/CommentCardView.swift`

- 按 1.6：头部新增常用卡片的常驻「复制」胶囊；`cardActions` 对 `.reusable` 不渲染 ▶ 和复制按钮。
- 新增 `accessibilityIdentifier("remarc.card.snippet.copy")`。

### 2.7 `Sources/Features/Comments/UI/List/StatusDotView.swift`

- 两处 `.reusable` 的 help 文案改为新 key（见第 3 节）。
- 下拉菜单仍用 `status.label`，自然显示「常用 / Snippet」。

### 2.8 其他引用

- 全局搜索 `Reusable`、`reusable`、`常驻`、`every start`、`handedOff` 的用户可见文案（含 `docs-site/`、`website/`、`README`、`CHANGELOG` 不改历史条目），把**当前功能描述**更新为「常用 / Snippets」。代码标识符 `reusable` 不改名。

## 3. 本地化（`Sources/Core/Localization/Resources/Localizations.json`）

key 是英文原文。删除不再使用的旧 key，新增以下 key（中文值）：

| 英文 key | 中文 |
|---|---|
| `Snippet` | 常用 |
| `Snippets` | 常用 |
| `Copied text you reuse often` | 经常复制来用的内容 |
| `Copy it from the card when needed; not included when starting` | 需要时在卡片上复制使用，不会随「开始」一起复制 |
| `No snippets in this session` | 这个会话还没有常用内容 |
| `Choose "Snippet" from any card's status menu` | 在任意卡片的状态菜单里选「常用」 |
| `Click Copy on a card to use it; its status stays the same` | 点卡片上的「复制」即可使用，状态不会改变 |
| `Back to tasks` | 返回任务 |
| `Click again to go back to tasks` | 再点一次返回任务 |
| `Copy visible Open and In Progress comments; set Open to In Progress and keep comments` | 复制当前列表中的待处理和进行中评论；将待处理设为进行中，并保留评论 |
| `Copy visible Open and In Progress comments; set {0} Open to In Progress and keep comments` | 复制当前列表中的待处理和进行中评论；将 {0} 条待处理设为进行中，并保留评论 |
| `{0}: {1}. Click to show only this; click again to restore the default; ⌘-click to combine` | {0}：{1}。单击只看这一种，再点恢复默认；⌘ 单击多选 |

需要删除的旧 key（确认无引用后删）：`Reusable`、`No reusable comments`、`Included in every start; kept when completing tasks`、`Copy visible Open, Reusable and In Progress comments; ...` 两条、旧的 chip tooltip key。

按现有插值写法使用（参考已有的 `L10n.tr("\(filter.title): \(filter.help). ...")` 生成的 key 形式），以 `LocalizationTests` 为准。

## 4. 测试

更新：
- `Tests/RemarcFeatureTests/Architecture/RequirementCopyTests.swift`
  - `sessionCopyThenStart`：快照应为 `[open, inProgress]`，常用不在其中；测试名改为不再提 reusable context。
  - `reusablePromptSurvivesRepeatedUse`：单卡复制 / 单卡开始不改状态（保留）；**只有常用的会话批量开始返回 `nil`、不写剪贴板、不改状态**。
  - `filteredClipboardScope`：`selections` 去掉 `[.reusable]`；`eligible` 改用 `joinsBulkHandoff`。
- `Tests/RemarcFeatureTests/Features/Comments/CommentListQueryTests.swift`：`displayOrder`、排序、`visibleComments(mode:)`。
- `Tests/RemarcFeatureTests/Core/Localization/LocalizationTests.swift`：标签期望改为 `["Open", "Snippet", "In Progress", "On Hold", "Resolved"]`，`exportLabel` 同步，`iconName == "star"`，key 列表里 `Reusable` 换成 `Snippet`。
- 其余引用 `reusable` 的测试（`CommentCountPolicyTests`、`SessionTask*Tests`、`AppStateMergeTests`、`UnknownFieldPreservationTests`、`ExportFormatTests`）跑一遍，只在断言了旧文案 / 旧批量行为时修改；**wire 值 `handedOff` 的断言必须保持**。

新增（放进已有测试文件，不新增文件）：
1. `taskSelection(from:)`：`""` → 默认；`"handedOff"` → 默认；`"open,handedOff"` → `[.open]`；`"deferred"` → `[.deferred]`。
2. `pressing`：solo；再点 solo 项 → 默认；⌘ 增加；⌘ 删到空 → 默认。
3. `visibleComments`：`.snippets` 只含常用；`.tasks` 不含常用且顺序为 进行中 → 待处理 → 暂缓；有搜索词时两种模式都跨状态匹配。
4. `countsBySession(mode: .snippets)` 只计常用。
5. 批量开始：混合会话里常用不进入快照，`startDevelopment` 只收到待处理 ID。

运行：
```bash
xcrun swift test --package-path app/RemarcPackage --cache-path "$(pwd)/app/DerivedData/PackageCache"
python3 tests/architecture/test_swift_boundaries.py   # 若存在对应入口，按 ARCHITECTURE.md 的说明执行
```
如果本机工具链编不了（Xcode 14 / Swift 5.8 的 Ventura Intel 机器编不了这个包，见 `AGENTS.md`），**不要**降级依赖或绕过；如实报告「未能本地编译和测试」，由维护者决定是否手动触发 Development workflow。不要自行触发 GitHub workflow。

## 5. Git 与提交

- 按 `AGENTS.md`：作者和提交者都是 `liuyang <40610243@qq.com>`，**不要**加 `Co-authored-by` 或任何 bot / 模型署名。
- 为方便审核，在临时分支 `feat/snippets-mode` 上开发（`AGENTS.md` 允许按需使用临时分支），审核通过后再合入 `main`。
- 建议按以下顺序拆成多个提交，每个提交都能编译：
  1. `feat(comments): rename Reusable to Snippets and keep them out of bulk start`（模型、ExportManager、本地化、相关测试）
  2. `feat(comments): split the list into Tasks and Snippets modes`（CommentListQuery、PopoverContentView、SessionSidebarView、测试）
  3. `feat(comments): always show Copy on snippet cards`（CommentCardView、StatusDotView）
  4. `docs: describe Snippets`（如有文档改动）
- 不要 push、不要发版、不要改版本号。

## 6. 验收清单（审核时逐条核对）

- [ ] 头部一行：三个状态 chip | 分隔线 | ☆ 常用 N | 搜索 / 新建 / 截图。
- [ ] 单击 solo、再点恢复默认（待处理 + 进行中）、⌘ 单击多选、删空恢复默认。
- [ ] 进入常用：列表只剩当前会话常用；状态组整体变灰，点它整体回到任务且保留之前的筛选；单个 chip 不可单独触发。
- [ ] 常用模式下切换会话仍在常用模式；退出 / 重开面板后模式保留。
- [ ] 侧栏结构未变；角标在两种模式下分别显示任务数 / 常用数。
- [ ] 常用卡片：头部常驻「复制」，hover 栏无 ▶；复制后状态不变。
- [ ] 常用模式底栏：无复制全部 / 开始 / 完成；有说明文字；更多 / 同步 / 设置在；底栏高度不变。
- [ ] ▶ 开始：不包含常用；只含常用的会话里 ▶ 不可用。
- [ ] 任务模式排序：进行中 → 待处理 → 暂缓。
- [ ] 中英文界面里不再出现「常驻」/「Reusable」；用户可见文案无破折号。
- [ ] `handedOff` wire 值、iCloud 同步数据不变；老用户的 `commentListStatusFilters` 里有 `handedOff` 时能正常迁移。
- [ ] 颜色全部使用 `remarc*` token，浅色 / 深色模式都正常。
- [ ] 全部测试通过（或如实说明无法在本机运行）。

## 7. 不在本次范围

- 常用按「最近使用」排序、全局快捷键调出常用（以后再做）。
- 侧栏的任何结构改动。
- 新建便签时直接创建为常用。
