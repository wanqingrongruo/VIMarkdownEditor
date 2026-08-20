import Foundation

public struct VIMarkdownTheme: Hashable, Sendable {
    public var name: String
    public var light: Palette
    public var dark: Palette
    public var typography: Typography

    public init(name: String, light: Palette, dark: Palette, typography: Typography = Typography()) {
        self.name = name
        self.light = light
        self.dark = dark
        self.typography = typography
    }

    public struct Palette: Hashable, Sendable {
        public var text: VIMarkdownColor
        public var secondaryText: VIMarkdownColor
        public var background: VIMarkdownColor
        public var accent: VIMarkdownColor
        public var codeBackground: VIMarkdownColor
        public var quoteBackground: VIMarkdownColor
        public var quoteAccent: VIMarkdownColor
        public var tableBackground: VIMarkdownColor
        public var tableHeaderBackground: VIMarkdownColor
        public var tableBorder: VIMarkdownColor
        public var webContentBackground: VIMarkdownColor
        public var imagePlaceholderBackground: VIMarkdownColor
        public var searchHighlight: VIMarkdownColor

        public init(
            text: VIMarkdownColor,
            secondaryText: VIMarkdownColor,
            background: VIMarkdownColor,
            accent: VIMarkdownColor,
            codeBackground: VIMarkdownColor,
            quoteBackground: VIMarkdownColor? = nil,
            quoteAccent: VIMarkdownColor? = nil,
            tableBackground: VIMarkdownColor? = nil,
            tableHeaderBackground: VIMarkdownColor? = nil,
            tableBorder: VIMarkdownColor? = nil,
            webContentBackground: VIMarkdownColor? = nil,
            imagePlaceholderBackground: VIMarkdownColor? = nil,
            searchHighlight: VIMarkdownColor? = nil
        ) {
            self.text = text
            self.secondaryText = secondaryText
            self.background = background
            self.accent = accent
            self.codeBackground = codeBackground
            self.quoteBackground = quoteBackground ?? codeBackground
            self.quoteAccent = quoteAccent ?? accent
            self.tableBackground = tableBackground ?? background
            self.tableHeaderBackground = tableHeaderBackground ?? codeBackground
            self.tableBorder = tableBorder ?? secondaryText
            self.webContentBackground = webContentBackground ?? codeBackground
            self.imagePlaceholderBackground = imagePlaceholderBackground ?? codeBackground
            self.searchHighlight = searchHighlight ?? VIMarkdownColor(
                red: accent.red,
                green: accent.green,
                blue: accent.blue,
                alpha: 0.3
            )
        }
    }

    public struct Typography: Hashable, Sendable {
        public var body: Double
        public var headings: [Double]
        public var code: Double
        public var lineSpacing: Double
        public var paragraphSpacing: Double

        public init(
            body: Double = 17,
            headings: [Double] = [34, 28, 24, 21, 19, 17],
            code: Double = 16,
            lineSpacing: Double = 4,
            paragraphSpacing: Double = 10
        ) {
            self.body = body
            self.headings = headings
            self.code = code
            self.lineSpacing = lineSpacing
            self.paragraphSpacing = paragraphSpacing
        }
    }

    public static let paper = VIMarkdownTheme(
        name: "Paper",
        light: Palette(
            text: .init(red: 0.10, green: 0.10, blue: 0.12),
            secondaryText: .init(red: 0.38, green: 0.38, blue: 0.42),
            background: .init(red: 1, green: 0.995, blue: 0.98),
            accent: .init(red: 0.12, green: 0.42, blue: 0.88),
            codeBackground: .init(red: 0.94, green: 0.93, blue: 0.90)
        ),
        dark: Palette(
            text: .init(red: 0.92, green: 0.92, blue: 0.94),
            secondaryText: .init(red: 0.66, green: 0.66, blue: 0.70),
            background: .init(red: 0.08, green: 0.08, blue: 0.09),
            accent: .init(red: 0.38, green: 0.64, blue: 1.0),
            codeBackground: .init(red: 0.14, green: 0.14, blue: 0.16)
        )
    )

    public static let graphite = VIMarkdownTheme(
        name: "Graphite",
        light: Palette(
            text: .init(red: 0.13, green: 0.15, blue: 0.18),
            secondaryText: .init(red: 0.42, green: 0.46, blue: 0.50),
            background: .init(red: 0.95, green: 0.97, blue: 0.98),
            accent: .init(red: 0.05, green: 0.48, blue: 0.45),
            codeBackground: .init(red: 0.87, green: 0.90, blue: 0.92)
        ),
        dark: Palette(
            text: .init(red: 0.90, green: 0.93, blue: 0.95),
            secondaryText: .init(red: 0.61, green: 0.66, blue: 0.70),
            background: .init(red: 0.07, green: 0.09, blue: 0.11),
            accent: .init(red: 0.25, green: 0.78, blue: 0.72),
            codeBackground: .init(red: 0.13, green: 0.17, blue: 0.20)
        ),
        typography: Typography(
            body: 16,
            headings: [32, 27, 23, 20, 18, 16],
            code: 15,
            lineSpacing: 5,
            paragraphSpacing: 12
        )
    )

    public static let builtIn: [VIMarkdownTheme] = [.paper, .graphite]
}

public struct VIMarkdownColor: Hashable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }
}
