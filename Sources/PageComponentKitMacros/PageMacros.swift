import SwiftCompilerPlugin
import SwiftSyntax
import SwiftSyntaxBuilder
import SwiftSyntaxMacros

@main
struct PageComponentKitPlugin: CompilerPlugin {
    let providingMacros: [Macro.Type] = [PageComponentMacro.self, PageManifestMacro.self]
}

struct PageComponentMacro: MemberMacro, ExtensionMacro {
    static func expansion(
        of attribute: AttributeSyntax,
        attachedTo declaration: some DeclGroupSyntax,
        providingExtensionsOf type: some TypeSyntaxProtocol,
        conformingTo protocols: [TypeSyntax],
        in context: some MacroExpansionContext
    ) throws -> [ExtensionDeclSyntax] {
        guard !protocols.isEmpty else { return [] }
        return [try ExtensionDeclSyntax("extension \(type.trimmed): PageComponent {}")]
    }

    static func expansion(
        of attribute: AttributeSyntax,
        providingMembersOf declaration: some DeclGroupSyntax,
        conformingTo protocols: [TypeSyntax],
        in context: some MacroExpansionContext
    ) throws -> [DeclSyntax] {
        guard case let .argumentList(arguments) = attribute.arguments,
              let literal = arguments.first?.expression.as(StringLiteralExprSyntax.self),
              literal.segments.count == 1,
              let segment = literal.segments.first?.as(StringSegmentSyntax.self),
              !segment.content.text.isEmpty else {
            throw MacroExpansionErrorMessage("@PageComponent requires a nonempty string literal ID.")
        }

        let services = arguments.first { $0.label?.text == "services" }?.expression ?? ExprSyntax("[]")
        let access = memberAccess(for: declaration)
        return [
            "\(raw: access)static let id = PageComponentID(\(literal))",
            """
            \(raw: access)static var requiredServices: [any PageService.Type] {
                \(services)
            }
            """,
        ]
    }
}

struct PageManifestMacro: MemberMacro, ExtensionMacro {
    static func expansion(
        of attribute: AttributeSyntax,
        attachedTo declaration: some DeclGroupSyntax,
        providingExtensionsOf type: some TypeSyntaxProtocol,
        conformingTo protocols: [TypeSyntax],
        in context: some MacroExpansionContext
    ) throws -> [ExtensionDeclSyntax] {
        guard !protocols.isEmpty else { return [] }
        return [try ExtensionDeclSyntax("extension \(type.trimmed): PageDefinition {}")]
    }

    static func expansion(
        of attribute: AttributeSyntax,
        providingMembersOf declaration: some DeclGroupSyntax,
        conformingTo protocols: [TypeSyntax],
        in context: some MacroExpansionContext
    ) throws -> [DeclSyntax] {
        guard case let .argumentList(arguments) = attribute.arguments else {
            throw MacroExpansionErrorMessage("@PageManifest requires parentheses around its component types.")
        }

        let registrations = arguments.map { ".init(\($0.expression.trimmedDescription))" }
            .joined(separator: ", ")
        return [
            """
            \(raw: memberAccess(for: declaration))static var components: [PageComponentRegistration<State, Content>] {
                [\(raw: registrations)]
            }
            """,
        ]
    }
}

private func memberAccess(for declaration: some DeclGroupSyntax) -> String {
    for modifier in declaration.modifiers {
        switch modifier.name.text {
        case "public", "open": return "public "
        case "package": return "package "
        default: continue
        }
    }
    return ""
}
