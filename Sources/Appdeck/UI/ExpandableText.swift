import AppdeckKit
import SwiftUI

struct ExpandableText: View {
  let text: String
  let size: CGFloat
  @State private var expanded = false
  @State private var full: CGFloat = 0
  @State private var collapsed: CGFloat = 0

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      paragraph.lineLimit(expanded ? nil : 5).textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
          ZStack {
            paragraph.lineLimit(nil).onGeometryChange(for: CGFloat.self) {
              $0.size.height
            } action: {
              full = $0
            }
            paragraph.lineLimit(5).onGeometryChange(for: CGFloat.self) {
              $0.size.height
            } action: {
              collapsed = $0
            }
          }.hidden().accessibilityHidden(true).allowsHitTesting(false)
        }
      if full > collapsed + 1 {
        Button(L(expanded ? "Show Less" : "Read More")) { expanded.toggle() }.buttonStyle(.link)
      }
    }
  }
  private var paragraph: some View {
    Text(text).font(.system(size: size)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
  }
}
