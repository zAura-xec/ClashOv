import SwiftUI

struct ProxyGroupBar: View {
  let groups: [Group]
  @Binding var selection: String
  @Environment(\.accessibilityReduceMotion) private var reduce
  @State private var hovered: String?

  var body: some View {
    ViewThatFits(in: .horizontal) {
      tabs.fixedSize()
      HStack(spacing: 4) {
        step(-1)
        ScrollViewReader { reader in
          ScrollView(.horizontal) { tabs }
            .scrollIndicators(.hidden)
            .onChange(of: selection, initial: true) { old, new in
              withAnimation(reduce || old == new ? nil : .snappy(duration: 0.22)) {
                reader.scrollTo(new, anchor: .center)
              }
            }
        }
        step(1)
      }
    }
    .frame(idealWidth: 440)
    .frame(height: 42)
    .background(.primary.opacity(0.045), in: Capsule())
    .accessibilityElement(children: .contain)
    .accessibilityLabel("代理组")
  }

  private var tabs: some View {
    HStack(spacing: 3) {
      ForEach(groups) { group in
        let selected = group.id == selection
        Button {
          selection = group.id
        } label: {
          HStack(spacing: 7) {
            Text(group.id).font(.system(size: 13, weight: .medium))
              .lineLimit(1).truncationMode(.middle).frame(maxWidth: 208)
            Text("\(group.nodes.count)").font(
              .system(size: 11, weight: .semibold, design: .rounded)
            )
            .foregroundStyle(selected ? Color.white.opacity(0.92) : Color.secondary)
          }
          .fixedSize().padding(.horizontal, 15).frame(height: 34)
          .foregroundStyle(selected ? Color.white : Color.primary.opacity(0.82))
          .background {
            if selected {
              Capsule().fill(Optics.blue)
            } else if hovered == group.id {
              Capsule().fill(.primary.opacity(0.06))
            }
          }
          .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { inside in
          if inside { hovered = group.id } else if hovered == group.id { hovered = nil }
        }
        .help("\(group.id) · \(group.type) · \(group.nodes.count) 个节点")
        .accessibilityLabel(group.id)
        .accessibilityValue("\(group.type)，\(group.nodes.count) 个节点")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .id(group.id)
      }
    }.padding(4)
      .animation(reduce ? nil : .easeOut(duration: 0.16), value: selection)
  }

  private func step(_ offset: Int) -> some View {
    let index = (groups.firstIndex { $0.id == selection } ?? 0) + offset
    let label = offset < 0 ? "上一个代理组" : "下一个代理组"
    return Button {
      if groups.indices.contains(index) { selection = groups[index].id }
    } label: {
      Image(systemName: offset < 0 ? "chevron.left" : "chevron.right")
        .font(.system(size: 12, weight: .semibold)).frame(width: 34, height: 34)
        .contentShape(Rectangle())
    }.buttonStyle(.plain).disabled(!groups.indices.contains(index))
      .accessibilityLabel(label).help(label)
  }
}
