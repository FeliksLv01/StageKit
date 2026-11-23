public extension PageComponent {
    static func place<Region: Hashable>(in region: Region) -> PagePlacement<Region> {
        PagePlacement(Self.self, in: region)
    }
}

@resultBuilder
public enum PageLayoutBuilder<Region: Hashable> {
    public typealias Placements = [PagePlacement<Region>]

    public static func buildExpression(_ placement: PagePlacement<Region>) -> Placements {
        [placement]
    }

    public static func buildExpression(_ placements: Placements) -> Placements {
        placements
    }

    public static func buildBlock(_ parts: Placements...) -> Placements {
        parts.flatMap { $0 }
    }

    public static func buildOptional(_ placements: Placements?) -> Placements {
        placements ?? []
    }

    public static func buildEither(first placements: Placements) -> Placements {
        placements
    }

    public static func buildEither(second placements: Placements) -> Placements {
        placements
    }

    public static func buildArray(_ parts: [Placements]) -> Placements {
        parts.flatMap { $0 }
    }
}
