import Foundation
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
        let arguments = attribute.arguments?.as(LabeledExprListSyntax.self)
        let id: ExprSyntax
        if let explicit = arguments?.first(where: { $0.label == nil })?.expression,
           !explicit.is(NilLiteralExprSyntax.self) {
            guard let literal = explicit.as(StringLiteralExprSyntax.self),
                  literal.segments.count == 1,
                  let segment = literal.segments.first?.as(StringSegmentSyntax.self),
                  !segment.content.text.isEmpty else {
                throw MacroExpansionErrorMessage("@PageComponent expects a nonempty string literal for an explicit ID.")
            }
            id = explicit
        } else {
            guard let component = declaration.as(ClassDeclSyntax.self) else {
                throw MacroExpansionErrorMessage("@PageComponent requires a class.")
            }
            id = ExprSyntax(literal: defaultComponentID(for: component.name.text))
        }

        let services = arguments?.first { $0.label?.text == "services" }?.expression ?? ExprSyntax("[]")
        let access = memberAccess(for: declaration)
        var types: [String] = []
        var paths: [String] = []
        var wrappers: [String] = []
        for member in declaration.memberBlock.members {
            guard let property = member.decl.as(VariableDeclSyntax.self),
                  let injection = property.attributes.compactMap({ $0.as(AttributeSyntax.self) }).first(where: {
                      $0.attributeName.trimmedDescription.split(separator: ".").last == "PageInjected"
                  }) else { continue }
            guard property.bindings.count == 1, let binding = property.bindings.first,
                  let name = binding.pattern.as(IdentifierPatternSyntax.self)?.identifier.text else {
                throw MacroExpansionErrorMessage("@PageInjected needs a single stored property.")
            }
            if case let .argumentList(arguments) = injection.arguments, let path = arguments.first?.expression {
                paths.append("PageServiceDependency(\(path.trimmedDescription))")
            } else if let type = binding.typeAnnotation?.type.trimmedDescription {
                types.append("(\(type)).self")
            } else {
                throw MacroExpansionErrorMessage("@PageInjected needs a service key path or an explicit property type.")
            }
            wrappers.append("_\(name)")
        }
        let inferred = "[" + types.joined(separator: ", ") + "]"
        let dependencies = types.isEmpty ? services.trimmedDescription : services.trimmedDescription + " + " + inferred
        var members: [DeclSyntax] = [
            "\(raw: access)static let id = PageComponentID(\(id))",
            "\(raw: access)static var requiredServices: [Any.Type] { \(raw: dependencies) }",
        ]
        if !paths.isEmpty {
            members.append("\(raw: access)static var serviceDependencies: [PageServiceDependency] { [\(raw: paths.joined(separator: ", "))] }")
        }
        if !wrappers.isEmpty {
            members.append("\(raw: access)var pageInjections: [any PageInjection] { [\(raw: wrappers.joined(separator: ", "))] }")
        }
        return members
    }
}

private func defaultComponentID(for name: String) -> String {
    let suffix = "Component"
    let stem = name.hasSuffix(suffix) && name != suffix ? String(name.dropLast(suffix.count)) : name
    return stem
        .replacingOccurrences(of: "([A-Z]+)([A-Z][a-z])", with: "$1-$2", options: .regularExpression)
        .replacingOccurrences(of: "([a-z0-9])([A-Z])", with: "$1-$2", options: .regularExpression)
        .lowercased()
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

        let registrations = arguments.map { ".init(\($0.expression.trimmedDescription), content: { $0 })" }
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
