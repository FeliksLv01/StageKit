public struct PagePlacementStyle: Codable, Equatable, Sendable {
    public enum Alignment: String, Codable, Sendable { case fill, leading, center, trailing }

    public var alignment: Alignment?
    public var width: Double?
    public var height: Double?
    public var widthFraction: Double?
    public var maxWidth: Double?
    public var aspectRatio: Double?
    public var spacingAfter: Double?

    public init(alignment: Alignment? = nil, width: Double? = nil, height: Double? = nil,
                widthFraction: Double? = nil, maxWidth: Double? = nil, aspectRatio: Double? = nil,
                spacingAfter: Double? = nil) {
        self.alignment = alignment
        self.width = width
        self.height = height
        self.widthFraction = widthFraction
        self.maxWidth = maxWidth
        self.aspectRatio = aspectRatio
        self.spacingAfter = spacingAfter
    }

    var isValid: Bool {
        [width, height, maxWidth, spacingAfter].compactMap { $0 }.allSatisfy { $0.isFinite && $0 >= 0 }
            && [widthFraction, aspectRatio].compactMap { $0 }.allSatisfy { $0.isFinite && $0 > 0 }
            && (width == nil || widthFraction == nil)
            && (height == nil || aspectRatio == nil)
            && (width ?? 0) <= (maxWidth ?? .infinity)
    }
}
