# VIMarkdownEditor

`VIMarkdownEditor` 是面向 iOS 17+ 与 macOS 14+ 的原生 Markdown WYSIWYG 编辑器。

## 核心原则

- 已载入或已完成语义转换的内容不显示 `#`、`**`、反引号等 Markdown 格式符号；主动键入标题快捷语法时，`# ` 会在按回车完成转换前短暂作为输入内容出现。
- Markdown 只出现在导入与导出边界，编辑期间以语义文档为唯一业务数据。
- iOS 使用 `UITextView`，macOS 使用 `NSTextView`。
- 编辑与只读预览复用同一个原生文本容器及同一套布局，不使用 WebView。
- SwiftUI 是公开接入入口，平台文本系统负责输入法、选择、撤销和布局。

## 当前能力

- 基于 `swift-markdown` / `cmark-gfm` 的 CommonMark/GFM 解析，并完成下列第一阶段语义的规范化导出。
- 标题、段落、粗体、斜体、删除线、行内代码、链接。
- 引用、有序/无序/任务列表、代码块、分隔线；代码块和引用使用原生整块背景装饰。
- 在段尾输入 `# ` 至 `###### ` 标题语法并按回车时，会立即转换成无符号标题并进入普通正文；整个转换可一步撤销/重做。
- 编辑模式下可直接点击任务列表复选框切换完成状态，并同步到导出的 GFM Markdown；复选框可隐藏，不会改变待办语义。
- GFM 表格进入结构化文档模型，并由 TextKit 附件绘制真实的表头、单元格边框和对齐；编辑模式下点击表格可直接修改单元格，并新增、移动、删除行列或调整列对齐。
- Markdown 图片以受保护的 TextKit 附件显示，已支持 Demo/App 资源、data URI 和本地文件，并保留源地址、标题和替代文本；点击图片后，精简面板不再重复显示图片，只编辑完整的 `![替代文本](地址 "标题")` 格式文本。保存内容不再是单独一张合法 Markdown 图片时，会降级为普通文本，不再渲染图片附件。HTTP(S) 资源地址会保留，内置异步网络加载仍待完成。
- 数学公式作为 Markdown 扩展支持：`$...$` 表示行内公式，`$$...$$` 表示独立公式块；使用 SwiftMath 在原生附件中排版，不使用 WebView。点击公式后会显示无 Markdown 定界符的公式编辑器、实时预览和常用公式结构按钮。
- raw HTML 无损保留，并提取安全的可见文字显示在原生内容卡片中；不会执行 HTML、脚本或使用 WebView。
- `.editing` / `.readOnly` 在同一个 `UITextView` / `NSTextView` 上切换。
- Paper、Graphite 两套内置主题；每套都有 light/dark token。宿主可分别定义正文、次要文字、页面、强调色、代码、引用、表格、网页卡片、图片占位与搜索高亮颜色，并支持整体字号比例。
- 内置中文、英文界面文案，并允许宿主用字典或解析闭包接入自己的 String Catalog / `Localizable.strings` 和任意语言。
- 支持宿主注册自定义块格式：自定义 Markdown 匹配、无标记原生显示文案与无损导出源文本。
- 提供全文搜索、上一个/下一个结果循环定位、可配置高亮颜色及自动消失时间；编辑和只读模式均可使用。
- `state.sections` 提供各级标题形成的章节索引，`VIMarkdownSectionList` 可直接展示目录并点击定位。
- 粗体、斜体、删除线与标题命令使用原生 `UndoManager`，支持连续 undo/redo。
- 格式命令只修改当前语义范围，不重建整篇文本；选择、滚动位置和 TextKit 存储对象保持不变。
- 中文输入法组合输入期间延迟主题、外部文档和格式命令更新，避免打断候选词输入。
- 外部 `load(markdown:)` 会建立新的编辑会话并清空旧撤销栈；主题、深浅色和字号变化不会清空撤销栈。
- 系统富文本字体入口默认关闭，所有可导出的格式都必须通过 `VIMarkdownEditorCommand` 写入语义属性，避免只改变外观却丢失 Markdown。
- iOS 粘贴/文本拖放和 macOS pasteboard/drag 共用安全清洗：普通文本保留 Unicode、Tab 与换行，RTF/HTML 降级为纯文本。
- 图片、文件、附件占位、危险控制字符及超大粘贴会被拒绝；粘贴不会覆盖受保护的表格、HTML 或暂不支持内容。
- 粘贴继续使用平台原生 Undo，一次粘贴可一步撤销和重做。

当前版本是可编译、可测试的架构基线，不应视为完整 Markdown 规范兼容版本。HTTP(S) 图片异步加载、复杂嵌套列表与多块引用等能力会继续按 [路线图](docs/roadmap.md) 补齐。

## 文本选择与附件编辑

正文仍由系统 `UITextView` / `NSTextView` 负责选择、拖动选区、复制和系统编辑菜单。编辑模式下只有明确命中表格、公式或图片附件时才会进入语义编辑器，因此附件不会被当作一个对象替换字符选中，也不会影响普通文本复制。

表格编辑器直接展示单元格，不显示竖线或分隔行等 GFM 语法；公式编辑器只展示公式内容和实时排版结果，不显示 `$` / `$$`；图片编辑器则直接编辑完整的图片格式文本，不显示图片预览或额外说明。完成操作会作为一次可撤销事务写回语义文档；格式文本无法解析为单独一张图片时会变成普通文本，不再生成图片附件。

## 数学公式扩展

CommonMark 和 GFM 本身没有统一规定数学公式语法。VIMarkdownEditor 采用常见的 LaTeX 定界符：

```markdown
行内公式 $E = mc^2$

$$
x = \frac{-b \pm \sqrt{b^2 - 4ac}}{2a}
$$
```

公式内容会以语义节点保留，编辑和只读模式使用同一个原生附件排版。

## Swift Package Manager

```swift
.package(url: "https://github.com/wanqingrongruo/VIMarkdownEditor.git", from: "0.1.0")
```

```swift
.target(
    name: "YourApp",
    dependencies: ["VIMarkdownEditor"]
)
```

## SwiftUI 接入

```swift
import SwiftUI
import VIMarkdownEditor

struct EditorScreen: View {
    @State private var state = VIMarkdownEditorState(
        markdown: "# 标题\n\n这是 **粗体** 内容。"
    )

    var body: some View {
        VIMarkdownEditor(state: state)
    }
}
```

切换到只读预览不会替换底层容器：

```swift
state.mode = .readOnly
```

导出 Markdown：

```swift
let markdown = state.exportMarkdown()
```

执行格式命令和撤销：

```swift
state.perform(.toggleStrong)
state.perform(.setHeading(2))
state.perform(.undo)
state.perform(.redo)
```

待办显示与快速定位：

```swift
state.showsTaskCheckboxes = false

state.focusNextTask()
state.focusPreviousTask()

if let task = state.tasks.first(where: { !$0.isCompleted }) {
    state.focusTask(task.id)
}
```

`state.tasks` 按文档顺序提供待办的 `id`、文字和完成状态。定位命令在编辑与只读预览中都可使用，只滚动并放置光标，不会主动弹出键盘。

## 国际化

默认根据系统语言使用内置简体中文或英文。宿主项目可以覆盖部分文案：

```swift
state.localization = VIMarkdownLocalization(
    localeIdentifier: "ja",
    strings: [
        .done: "完了",
        .cancel: "キャンセル",
    ]
)
```

也可以交给宿主 App 自己的本地化资源解析：

```swift
state.localization = VIMarkdownLocalization { key in
    NSLocalizedString(key.rawValue, bundle: .main, comment: "")
}
```

## 自定义主题

`VIMarkdownTheme` 由 light/dark 两套 `Palette` 组成。原有 5 个基础颜色参数仍可直接使用；表格、引用、网页内容等扩展颜色不传时会自动从基础颜色推导：

```swift
let brandTheme = VIMarkdownTheme(
    name: "Brand",
    light: .init(
        text: .init(red: 0.1, green: 0.1, blue: 0.12),
        secondaryText: .init(red: 0.4, green: 0.4, blue: 0.45),
        background: .init(red: 1, green: 1, blue: 1),
        accent: .init(red: 0.45, green: 0.2, blue: 0.9),
        codeBackground: .init(red: 0.95, green: 0.93, blue: 0.99),
        tableBackground: .init(red: 1, green: 1, blue: 1),
        tableHeaderBackground: .init(red: 0.94, green: 0.91, blue: 0.99),
        searchHighlight: .init(red: 1, green: 0.8, blue: 0.2, alpha: 0.55)
    ),
    dark: /* 同样提供一套 Palette */
)
state.theme = brandTheme
```

## 搜索与章节定位

```swift
state.search("关键词", options: VIMarkdownSearchOptions(
    scrollPosition: .middle,             // .top / .middle / .bottom，默认 middle
    highlightColor: nil,                 // nil 使用主题色
    automaticHighlightRemovalDelay: 2   // nil 表示不自动取消
))
state.focusNextSearchResult()
state.focusPreviousSearchResult()
state.clearSearchHighlight()

let sections = state.sections
state.focusSection(sections[0].id, scrollPosition: .middle)
```

库也提供可直接嵌入业务界面的 `VIMarkdownSearchBar` 与 `VIMarkdownSectionList`；后者同样接受 `scrollPosition`。靠近文档开头或结尾、没有足够内容完成指定对齐时，滚动位置会停在原生容器允许的边界，不会产生额外空白。业务也可以只使用状态 API 绘制自己的 UI。

## 自定义块格式

自定义格式通过匹配闭包定义导入边界，通过展示闭包定义 WYSIWYG 文案。原始源文本会保留，导出时无损恢复：

```swift
let callout = VIMarkdownCustomFormat.fencedDirective(identifier: "callout") {
    payload, _ in "💡 \(payload)"
}

let state = VIMarkdownEditorState(
    markdown: source,
    customFormats: [callout]
)
```

复杂语法可直接使用 `VIMarkdownCustomFormat(identifier:matches:presentation:)`，返回基于完整 Markdown 源码 UTF-16 范围的匹配结果。当前入口面向块级格式，展示结果是受保护的原生语义卡片；自定义交互式附件属于后续扩展边界。

应用在中文输入法组合期间调用 `load(markdown:)` 时，默认保留用户正在输入的内容；如果业务必须让外部文档覆盖当前组合输入，可显式选择：

```swift
let state = VIMarkdownEditorState(
    markdown: initialMarkdown,
    compositionConflictPolicy: .preferExternalDocument
)
```

`canUndo` / `canRedo` 可用于驱动应用自己的按钮。默认策略 `.preserveUserInput` 更适合普通编辑场景。

## 粘贴策略

当前版本把外部 RTF/HTML 的视觉样式降级为纯文本，再使用光标所在位置的编辑器语义和主题重新渲染。这样不会出现“界面看起来是粗体，但导出的 Markdown 丢失格式”的情况。

外部粘贴的图片、文件和其他附件会被忽略，不会插入文件路径、对象替换字符或不可导出的系统附件。这与 Markdown 文档中已有的图片语义节点无关。单个 RTF/HTML 表示的编码数据上限为 8 MB，合并并清洗后的文本上限为 2,000,000 个 UTF-16 code units。

为了避免列表语义已经产生、但新行还没有可见 bullet/checkbox 的不一致，当前列表项只接受单行粘贴；多行列表粘贴会在原生列表编辑完成后开放。中文输入法仍有 marked text 时也不会执行粘贴，用户已组合的内容不会被强制提交或取消。

## 开发验证

```bash
swift test
xcodegen generate --spec Examples/VIMarkdownEditorDemo/project.yml
```

生成后打开 `Examples/VIMarkdownEditorDemo/VIMarkdownEditorDemo.xcodeproj`，可分别运行 iOS 与 macOS scheme。Demo 使用本地 Swift Package 依赖，不依赖原 `NativeMarkdownEditor`。

公式排版使用 MIT 许可的 SwiftMath。VIMarkdownEditor 自身许可证尚未指定；在确定公开发布或商业分发方式前，不应发布正式版本。
