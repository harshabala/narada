import SwiftUI

/// A ScrollView in the app, or its bare content when `scrollable` is false.
/// Offscreen screenshots (StateRenderer) cannot draw a ScrollView: ImageRenderer leaves it blank.
struct ScrollContainer<Content: View>: View {
    var scrollable: Bool = true
    var showsIndicators: Bool = true
    @ViewBuilder let content: Content

    var body: some View {
        if scrollable {
            ScrollView(.vertical, showsIndicators: showsIndicators) { content }
        } else {
            // Clip tall content at the viewport, as scrolling would, so it cannot push the header out of frame.
            Color.clear
                .overlay(alignment: .top) {
                    content
                        .frame(maxWidth: .infinity, alignment: .top)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .clipped()
        }
    }
}
