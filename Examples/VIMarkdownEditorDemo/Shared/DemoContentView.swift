import SwiftUI
import VIMarkdownEditor

struct DemoContentView: View {
#if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
#endif
    @State private var state = VIMarkdownEditorState(
        markdown: Self.sample,
        customFormats: [
            .fencedDirective(identifier: "callout") { payload, _ in
                "💡 \(payload)"
            },
        ]
    )
    @State private var showsSections = false
    @State private var automaticallyClearsSearchHighlight = true
    @State private var usesCustomSearchHighlight = false
    @State private var navigationScrollPosition = VIMarkdownScrollPosition.middle

    var body: some View {
        VStack(spacing: 0) {
            controls
            HStack(spacing: 8) {
                VIMarkdownSearchBar(state: state, options: searchOptions)

                Menu {
                    Picker("滚动位置", selection: $navigationScrollPosition) {
                        Label("顶部", systemImage: "arrow.up.to.line")
                            .tag(VIMarkdownScrollPosition.top)
                        Label("中间（默认）", systemImage: "minus")
                            .tag(VIMarkdownScrollPosition.middle)
                        Label("底部", systemImage: "arrow.down.to.line")
                            .tag(VIMarkdownScrollPosition.bottom)
                    }
                    Divider()
                    Toggle("使用自定义高亮色", isOn: $usesCustomSearchHighlight)
                    Toggle("2 秒后自动取消高亮", isOn: $automaticallyClearsSearchHighlight)
                    Divider()
                    Button("立即清除高亮", systemImage: "xmark") {
                        state.clearSearchHighlight()
                    }
                } label: {
                    Image(systemName: "paintbrush")
                }
                .accessibilityLabel("搜索高亮设置")

                extensionValidationMenu
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
            Divider()
            VIMarkdownEditorToolbar(state: state)
                .disabled(state.mode == .readOnly)
            Divider()
            VIMarkdownEditor(state: state)
        }
        .sheet(isPresented: $showsSections) {
            NavigationStack {
                VIMarkdownSectionList(
                    state: state,
                    scrollPosition: navigationScrollPosition
                ) { _ in
                    showsSections = false
                }
                .toolbar {
                    Button(state.localized(.done)) { showsSections = false }
                }
            }
        }
#if os(macOS)
        .frame(minWidth: 420, minHeight: 520)
#else
        .frame(minHeight: 520)
#endif
    }

    @ViewBuilder
    private var controls: some View {
#if os(iOS)
        if horizontalSizeClass == .compact {
            compactControls
        } else {
            wideControls
        }
#else
        wideControls
#endif
    }

    private var wideControls: some View {
        HStack(spacing: 12) {
            modePicker
            .frame(maxWidth: 240)

            themePicker
            .frame(maxWidth: 140)

            taskMenu
            sectionButton
            localizationMenu

            Spacer()

            fontScaleControls(compact: false)
        }
        .padding(12)
    }

#if os(iOS)
    private var compactControls: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                modePicker
                    .frame(maxWidth: .infinity)
                themePicker
                    .frame(width: 118)
            }

            HStack(spacing: 8) {
                taskMenu
                sectionButton
                localizationMenu
                Spacer(minLength: 4)
                fontScaleControls(compact: true)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
#endif

    private var modePicker: some View {
        Picker("模式", selection: $state.mode) {
            Text("编辑").tag(VIMarkdownEditorMode.editing)
            Text("预览").tag(VIMarkdownEditorMode.readOnly)
        }
        .pickerStyle(.segmented)
    }

    private var themePicker: some View {
        Picker("主题", selection: $state.theme) {
            ForEach(VIMarkdownTheme.builtIn + [.demoBrand], id: \.self) { theme in
                Text(theme.name).tag(theme)
            }
        }
    }

    private var taskMenu: some View {
        Menu {
            Toggle("显示待办复选框", isOn: $state.showsTaskCheckboxes)
            Divider()
            Button("上一个待办", systemImage: "chevron.up") {
                state.focusPreviousTask()
            }
            Button("下一个待办", systemImage: "chevron.down") {
                state.focusNextTask()
            }
        } label: {
            Label("待办显示与定位", systemImage: "checklist")
        }
        .labelStyle(.iconOnly)
    }

    private var sectionButton: some View {
        Button("章节", systemImage: "list.bullet.indent") {
            showsSections = true
        }
        .labelStyle(.iconOnly)
    }

    private var localizationMenu: some View {
        Menu {
            Button("简体中文") { state.localization = .simplifiedChinese }
            Button("English") { state.localization = .english }
            Divider()
            Button("宿主自定义（日语示例）") {
                state.localization = .hostOverrideDemo
            }
        } label: {
            Label("语言", systemImage: "globe")
        }
        .labelStyle(.iconOnly)
    }

    @ViewBuilder
    private func fontScaleControls(compact: Bool) -> some View {
        if compact {
            Button { state.fontScale -= 0.1 } label: {
                Label("缩小", systemImage: "textformat.size.smaller")
            }
            .labelStyle(.iconOnly)
        } else {
            Button("缩小") { state.fontScale -= 0.1 }
        }

        Text("\(Int(state.fontScale * 100))%")
            .monospacedDigit()
            .frame(width: 48)

        if compact {
            Button { state.fontScale += 0.1 } label: {
                Label("放大", systemImage: "textformat.size.larger")
            }
            .labelStyle(.iconOnly)
        } else {
            Button("放大") { state.fontScale += 0.1 }
        }
    }

    private var extensionValidationMenu: some View {
        Menu {
            Section("内容展示") {
                Button("定位表格示例", systemImage: "tablecells") {
                    focusSection(named: "GFM 表格")
                }
                Button("定位公式示例", systemImage: "function") {
                    focusSection(named: "数学公式")
                }
                Button("定位自定义格式示例", systemImage: "puzzlepiece.extension") {
                    focusSection(named: "自定义格式")
                }
            }
            Section("可配置能力") {
                Button("应用 Brand 自定义主题", systemImage: "paintpalette") {
                    state.theme = .demoBrand
                }
                Button("应用宿主自定义语言", systemImage: "character.book.closed") {
                    state.localization = .hostOverrideDemo
                }
                Button("打开章节列表", systemImage: "list.bullet.indent") {
                    showsSections = true
                }
            }
        } label: {
            Image(systemName: "checkmark.seal")
        }
        .accessibilityLabel("扩展能力验证")
    }

    private var searchOptions: VIMarkdownSearchOptions {
        VIMarkdownSearchOptions(
            scrollPosition: navigationScrollPosition,
            highlightColor: usesCustomSearchHighlight
                ? .init(red: 1, green: 0.25, blue: 0.48, alpha: 0.55)
                : nil,
            automaticHighlightRemovalDelay: automaticallyClearsSearchHighlight ? 2 : nil
        )
    }

    private func focusSection(named title: String) {
        guard let section = state.sections.first(where: { $0.title == title }) else { return }
        state.focusSection(
            section.id,
            scrollPosition: navigationScrollPosition
        )
    }

    private static let sample = #"""
    # 一级标题

    VIMarkdownEditor 在编辑和预览模式中使用同一个原生文本容器，所有 Markdown 格式符号都会隐藏。

    ## GFM 表格

    | 左对齐 | 居中 | 右对齐 |
    | :--- | :---: | ---: |
    | CommonMark | 原生 TextKit | iOS 17+ |
    | GFM | 同容器预览 | macOS 14+ |

    编辑模式下点击表格，可直接修改单元格，并新增、移动、删除行列或调整对齐。

    ## 数学公式

    行内公式会和文字排在同一行，例如质能方程 $E = mc^2$ 以及 $a^2 + b^2 = c^2$。

    $$
    x = \frac{-b \pm \sqrt{b^2 - 4ac}}{2a}
    $$

    上方是独立公式块，由原生 SwiftMath 绘制，不使用 WebView。点击公式可打开实时预览编辑器，界面不会显示 `$` 或 `$$`。

    ## 图片

    ![本地示例图片](asset:MarkdownDemoImage "VIMarkdownEditor 示例")

    上图来自 Demo 内置资源，不依赖网络。点击图片后，弹框不再显示图片预览，直接编辑完整的图片格式文本；把格式改成无法解析为单独一张图片的内容并保存后，会变为普通文本。

    ## 二级标题

    ### 三级标题

    #### 四级标题

    ##### 五级标题

    ###### 六级标题

    ## 行内格式

    这里依次展示 **粗体**、*斜体*、***粗斜体***、~~删除线~~、`行内代码` 和 [带标题的链接](https://www.swift.org "Swift 官网")。

    行内格式还可以组合，例如 **粗体中的 *斜体* 和 `代码`**。

    ## 换行

    这是软换行的第一行
    这是软换行的第二行。

    这是硬换行的第一行\
    这是硬换行的第二行。

    ## 引用

    > 这是引用中的 **粗体**、*斜体*、`行内代码` 和 [链接](https://www.swift.org)。
    >
    > 引用可以包含多个段落；编辑和预览的缩进保持一致。

    ## 列表

    - 无序列表第一项
    - 无序列表第二项

    3. 从 3 开始的有序列表
    4. 有序列表第二项

    - [x] 已完成任务（编辑模式下可点击复选框）
    - [ ] 未完成任务（点击即可切换状态）

    ## 代码块

    ```swift
    struct Greeting {
        let text = "Hello, VIMarkdownEditor!"
    }
    ```

    ## 分隔线

    ---

    分隔线之后的普通段落。

    ## 原始 HTML

    <article data-demo="raw-html"><strong>安全网页内容</strong>会提取可见文字原生展示；原始 HTML 仍会无损保留。</article>

    ## 自定义格式

    :::callout
    这是由宿主 App 注册的 callout 格式，编辑器中不会显示自定义定界符。
    :::
    """#
}

private extension VIMarkdownLocalization {
    static let hostOverrideDemo = VIMarkdownLocalization(
        localeIdentifier: "en",
        strings: [
            .editorAccessibilityLabel: "Markdown エディタ",
            .previewAccessibilityLabel: "Markdown プレビュー",
            .body: "本文",
            .heading: "見出し",
            .headingLevel: "見出し {level}",
            .cancel: "キャンセル",
            .done: "完了",
            .editTable: "表を編集",
            .formulaPreview: "数式プレビュー",
            .editFormula: "数式を編集",
            .editImage: "画像を編集",
            .search: "文書内を検索",
            .previousResult: "前の結果",
            .nextResult: "次の結果",
            .sections: "目次",
            .noSections: "見出しがありません",
        ]
    )
}

private extension VIMarkdownTheme {
    static let demoBrand = VIMarkdownTheme(
        name: "Brand",
        light: .init(
            text: .init(red: 0.10, green: 0.12, blue: 0.18),
            secondaryText: .init(red: 0.38, green: 0.42, blue: 0.50),
            background: .init(red: 0.98, green: 0.99, blue: 1),
            accent: .init(red: 0.48, green: 0.22, blue: 0.86),
            codeBackground: .init(red: 0.93, green: 0.91, blue: 0.98),
            quoteBackground: .init(red: 0.96, green: 0.94, blue: 1),
            tableBackground: .init(red: 1, green: 1, blue: 1),
            tableHeaderBackground: .init(red: 0.94, green: 0.91, blue: 0.99),
            searchHighlight: .init(red: 1, green: 0.82, blue: 0.2, alpha: 0.55)
        ),
        dark: .init(
            text: .init(red: 0.94, green: 0.94, blue: 0.98),
            secondaryText: .init(red: 0.66, green: 0.68, blue: 0.76),
            background: .init(red: 0.07, green: 0.06, blue: 0.10),
            accent: .init(red: 0.72, green: 0.56, blue: 1),
            codeBackground: .init(red: 0.15, green: 0.12, blue: 0.21),
            quoteBackground: .init(red: 0.13, green: 0.10, blue: 0.19),
            tableBackground: .init(red: 0.08, green: 0.07, blue: 0.11),
            tableHeaderBackground: .init(red: 0.17, green: 0.13, blue: 0.24),
            searchHighlight: .init(red: 0.72, green: 0.56, blue: 1, alpha: 0.5)
        )
    )
}
