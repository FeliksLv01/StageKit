import Foundation
import SwiftCompilerPlugin
import SwiftSyntax
import SwiftSyntaxBuilder
import SwiftSyntaxMacros

@main
struct StageKitPlugin: CompilerPlugin {
    let providingMacros: [Macro.Type] = [ComponentMacro.self]
}

struct ComponentMacro: MemberMacro, ExtensionMacro {
    static func expansion(
        of attribute: AttributeSyntax,
        attachedTo declaration: some DeclGroupSyntax,
        providingExtensionsOf type: some TypeSyntaxProtocol,
        conformingTo protocols: [TypeSyntax],
        in context: some MacroExpansionContext
    ) throws -> [ExtensionDeclSyntax] {
        guard !protocols.isEmpty else { return [] }
        return [try ExtensionDeclSyntax("extension \(type.trimmed): StageKit.Component {}")]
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
                throw MacroExpansionErrorMessage("@Component expects a nonempty string literal for an explicit ID.")
            }
            id = explicit
        } else {
            guard let component = declaration.as(ClassDeclSyntax.self) else {
                throw MacroExpansionErrorMessage("@Component requires a class.")
            }
            id = ExprSyntax(literal: defaultComponentID(for: component.name.text))
        }

        let services = arguments?.first { $0.label?.text == "services" }?.expression ?? ExprSyntax("[]")
        let access = memberAccess(for: declaration)
        var types: [String] = []
        var paths: [String] = []
        var wrappers: [String] = []
        var storeWrappers: [String] = []
        for member in declaration.memberBlock.members {
            guard let property = member.decl.as(VariableDeclSyntax.self),
                  let injection = property.attributes.compactMap({ $0.as(AttributeSyntax.self) }).first(where: {
                      let name = $0.attributeName.trimmedDescription
                      return ["Injected", "StageKit.Injected", "StoreState", "StageKit.StoreState"].contains(name)
                  }) else { continue }
            let isStoreState = ["StoreState", "StageKit.StoreState"].contains(injection.attributeName.trimmedDescription)
            guard property.bindings.count == 1, let binding = property.bindings.first,
                  let name = binding.pattern.as(IdentifierPatternSyntax.self)?.identifier.text else {
                throw MacroExpansionErrorMessage("@\(isStoreState ? "StoreState" : "Injected") needs a single stored property.")
            }
            if isStoreState {
                guard binding.accessorBlock == nil else {
                    throw MacroExpansionErrorMessage("@StoreState needs a single stored property.")
                }
                storeWrappers.append("_\(name)")
                continue
            }
            let isOptional = binding.typeAnnotation.map { isOptionalType($0.type) } ?? false
            if !isOptional {
                if case let .argumentList(arguments) = injection.arguments, let path = arguments.first?.expression {
                    paths.append("StageKit.ServiceDependency(\(path.trimmedDescription))")
                } else if let type = binding.typeAnnotation?.type.trimmedDescription {
                    types.append("(\(type)).self")
                } else {
                    throw MacroExpansionErrorMessage("@Injected needs a service key path or an explicit property type.")
                }
            }
            wrappers.append("_\(name)")
        }
        let inferred = "[" + types.joined(separator: ", ") + "]"
        let dependencies = types.isEmpty ? services.trimmedDescription : services.trimmedDescription + " + " + inferred
        var members: [DeclSyntax] = [
            "\(raw: access)static let id = StageKit.ComponentID(\(id))",
            "\(raw: access)static var requiredServices: [Any.Type] { \(raw: dependencies) }",
        ]
        if !paths.isEmpty {
            members.append("\(raw: access)static var serviceDependencies: [StageKit.ServiceDependency] { [\(raw: paths.joined(separator: ", "))] }")
        }
        if !wrappers.isEmpty {
            members.append("\(raw: access)var serviceInjections: [any StageKit.ServiceInjection] { [\(raw: wrappers.joined(separator: ", "))] }")
        }
        if !storeWrappers.isEmpty {
            members.append("\(raw: access)var storeInjections: [any StageKit.StoreInjection] { [\(raw: storeWrappers.joined(separator: ", "))] }")
        }
        return members
    }
}

private func isOptionalType(_ type: TypeSyntax) -> Bool {
    if type.is(OptionalTypeSyntax.self) || type.is(ImplicitlyUnwrappedOptionalTypeSyntax.self) {
        return true
    }
    if let identifier = type.as(IdentifierTypeSyntax.self), identifier.name.text == "Optional" {
        return true
    }
    return false
}

private func defaultComponentID(for name: String) -> String {
    let suffix = "Component"
    let stem = name.hasSuffix(suffix) && name != suffix ? String(name.dropLast(suffix.count)) : name
    return stem
        .replacingOccurrences(of: "([A-Z]+)([A-Z][a-z])", with: "$1-$2", options: .regularExpression)
        .replacingOccurrences(of: "([a-z0-9])([A-Z])", with: "$1-$2", options: .regularExpression)
        .lowercased()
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
