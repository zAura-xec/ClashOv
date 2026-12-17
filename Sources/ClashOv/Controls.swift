import SwiftUI

struct GlassButton: ButtonStyle {
  var prominent = false
  var onAccent = false
  @Environment(\.isEnabled) private var enabled
  @Environment(\.accessibilityReduceMotion) private var reduce
  @Environment(\.colorScheme) private var scheme
  @State private var hovering = false

  func makeBody(configuration: Configuration) -> some View {
    let accent = configuration.role == .destructive ? Color.red : Color.blue
    let shape = Capsule()
    return configuration.label
      .font(.system(size: 13, weight: .medium))
      .foregroundStyle(
        (prominent || onAccent) ? Color.white : configuration.role == .destructive ? accent : Color.primary
      )
      .lineLimit(1).padding(.horizontal, 15).frame(minHeight: 35)
      .background {
        if onAccent {
          shape.fill(.black.opacity(hovering && enabled ? 0.23 : 0.13))
        } else if prominent {
          shape.fill(
            LinearGradient(
              colors: [.blue.opacity(0.87), Color(red: 0.06, green: 0.37, blue: 0.95)],
              startPoint: .top, endPoint: .bottom))
        } else {
          shape.fill(.thinMaterial)
        }
        shape.fill(accent.opacity(hovering && enabled ? 0.12 : 0.03))
      }
      .overlay(shape.strokeBorder(.white.opacity(onAccent ? 0.4 : (scheme == .dark ? 0.17 : 0.68))))
      .shadow(color: accent.opacity(prominent ? 0.19 : 0.07), radius: 5, y: 3)
      .contentShape(shape).onHover { hovering = $0 }
      .opacity(enabled ? 1 : 0.48)
      .scaleEffect(configuration.isPressed && !reduce ? 0.96 : 1)
      .animation(reduce ? nil : .snappy(duration: 0.18), value: configuration.isPressed)
  }
}

struct GlassField: TextFieldStyle {
  @Environment(\.colorScheme) private var scheme
  @FocusState private var focused: Bool
  func _body(configuration: TextField<Self._Label>) -> some View {
    configuration.textFieldStyle(.plain).focused($focused)
      .padding(.horizontal, 13).frame(minHeight: 36)
      .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
      .overlay(
        RoundedRectangle(cornerRadius: 14).strokeBorder(
          focused ? Color.blue.opacity(0.7) : .white.opacity(scheme == .dark ? 0.15 : 0.6)))
  }
}

struct SearchBox: View {
  let prompt: String
  @Binding var query: String
  @FocusState private var focused: Bool
  var body: some View {
    HStack(spacing: 8) {
      Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
      TextField(prompt, text: $query).textFieldStyle(.plain).focused($focused)
      if !query.isEmpty {
        Button {
          query = ""
          focused = true
        } label: {
          Image(systemName: "xmark.circle.fill")
        }
        .buttonStyle(.plain).foregroundStyle(.secondary).help("清除搜索")
      }
    }.padding(.horizontal, 14).frame(height: 38)
      .background(.thinMaterial, in: Capsule())
      .overlay(
        Capsule().strokeBorder(focused ? Color.blue.opacity(0.65) : .secondary.opacity(0.15))
      )
      .contentShape(Capsule()).onTapGesture { focused = true }
  }
}

struct EmptyPanel: View {
  let symbol: String
  let title: String
  let detail: String
  var actionTitle: String? = nil
  var action: () -> Void = {}
  var body: some View {
    VStack(spacing: 10) {
      Image(systemName: symbol).font(.system(size: 32, weight: .medium)).foregroundStyle(
        .blue.gradient
      )
      .frame(width: 76, height: 76).background(.blue.opacity(0.09), in: Circle())
      .overlay(Circle().strokeBorder(.blue.opacity(0.12))).padding(.bottom, 6)
      Text(title).font(.system(size: 18, weight: .semibold))
      Text(detail).foregroundStyle(.secondary).multilineTextAlignment(.center)
      if let actionTitle {
        Button(actionTitle, action: action).buttonStyle(GlassButton(prominent: true)).padding(
          .top, 9)
      }
    }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
  }
}

struct Choice<Value: Hashable>: View {
  let label: String
  @Binding var selection: Value
  let options: [(Value, String)]
  var disabled: Set<Value> = []
  var body: some View {
    Menu {
      Picker(label, selection: $selection) {
        ForEach(options, id: \.0) { option in
          Text(option.1).tag(option.0).disabled(disabled.contains(option.0))
        }
      }.pickerStyle(.inline)
    } label: {
      HStack(spacing: 9) {
        Text(options.first(where: { $0.0 == selection })?.1 ?? label).lineLimit(1)
        Image(systemName: "chevron.down").font(.caption2)
      }
    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize(
      horizontal: true, vertical: false
    )
    .padding(.horizontal, 13).frame(height: 34).background(.thinMaterial, in: Capsule())
    .overlay(Capsule().strokeBorder(.secondary.opacity(0.12))).accessibilityLabel(label)
  }
}
