import SwiftUI

struct VerticalScroll<Content: View>: View {
    private let followBottom: Bool
    private let request: ScrollRequest?
    private let content: Content
    @Namespace private var viewport

    init(followBottom: Bool, request: ScrollRequest? = nil, @ViewBuilder content: () -> Content) {
        self.followBottom = followBottom
        self.request = request
        self.content = content()
    }

    var body: some View {
        GeometryReader { visible in
            let viewportHeight = visible.size.height
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 8) { content }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .id(viewport)
                        .background {
                            GeometryReader { rows in
                                let frame = rows.frame(in: .named(viewport))
                                Color.clear.onChange(of: frame.height) { oldHeight, newHeight in
                                    // Compare the old bottom edge at the current scroll offset, not the
                                    // newly appended bottom (which is already outside the viewport).
                                    guard followBottom, newHeight > oldHeight,
                                          frame.maxY > viewportHeight,
                                          frame.minY + oldHeight <= viewportHeight + 1 else { return }
                                    proxy.scrollTo(viewport, anchor: .bottom)
                                }
                            }
                        }
                }
                .coordinateSpace(name: viewport)
                .onChange(of: request) { if let request { proxy.scrollTo(request.anchor, anchor: .top) } }
            }
        }
    }
}
