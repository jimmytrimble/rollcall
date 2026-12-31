import SwiftUI

// MARK: - Tap-to-zoom for profile photos

extension View {
    /// Makes a profile photo tappable: it zooms up into a full-screen viewer,
    /// like other social apps. Does nothing when there's no photo (an initials
    /// avatar has nothing more to show).
    func avatarZoom(imageData: Data?, label: String) -> some View {
        modifier(AvatarZoomModifier(imageData: imageData, label: label))
    }
}

private struct AvatarZoomModifier: ViewModifier {
    let imageData: Data?
    let label: String

    @State private var showing = false
    @Namespace private var zoomNamespace

    func body(content: Content) -> some View {
        #if os(iOS)
        if let imageData, let image = platformImage(from: imageData) {
            content
                .matchedTransitionSource(id: "avatar", in: zoomNamespace)
                .contentShape(Circle())
                .onTapGesture {
                    Haptics.light()
                    showing = true
                }
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("\(label)'s profile photo")
                .accessibilityHint("Opens the photo full screen")
                .fullScreenCover(isPresented: $showing) {
                    AvatarZoomView(image: image, label: label)
                        .navigationTransition(.zoom(sourceID: "avatar", in: zoomNamespace))
                }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

/// Full-screen profile photo: pinch or double-tap to zoom, drag to pan while
/// zoomed, tap the backdrop or the close button to dismiss.
private struct AvatarZoomView: View {
    let image: Image
    let label: String

    @Environment(\.dismiss) private var dismiss

    @State private var side: CGFloat = 320
    @State private var scale: CGFloat = 1
    @State private var committedScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var committedOffset: CGSize = .zero

    private let maxScale: CGFloat = 4

    var body: some View {
        ZStack {
            // Backdrop — tapping anywhere outside the photo closes the viewer.
            Color.black
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { dismiss() }

            image
                .resizable()
                .scaledToFill()
                .frame(width: side, height: side)
                .clipShape(Circle())
                .scaleEffect(scale)
                .offset(offset)
                .onTapGesture(count: 2) { toggleZoom() }
                .gesture(magnifyGesture)
                // Only claim drags while zoomed, so the system's swipe-down
                // dismissal still works at normal size.
                .gesture(scale > 1 ? panGesture : nil)
                .accessibilityLabel("\(label)'s profile photo")
                .accessibilityAddTraits(.isImage)
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            max(min(proxy.size.width, proxy.size.height) - 32, 120)
        } action: { newSide in
            side = newSide
        }
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(.white.opacity(0.16), in: Circle())
            }
            .accessibilityLabel("Close")
            .padding(.trailing, 16)
            .padding(.top, 8)
        }
        .presentationBackground(.black)
        .preferredColorScheme(.dark)
    }

    // MARK: - Gestures

    private var magnifyGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                // Allow a little under-zoom for a rubber-band feel.
                scale = min(max(committedScale * value.magnification, 0.8), maxScale)
                offset = clampedOffset(offset, scale: scale)
            }
            .onEnded { _ in
                withAnimation(.snappy) {
                    scale = max(scale, 1)
                    offset = clampedOffset(offset, scale: scale)
                }
                committedScale = scale
                committedOffset = offset
            }
    }

    private var panGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                let proposed = CGSize(
                    width: committedOffset.width + value.translation.width,
                    height: committedOffset.height + value.translation.height
                )
                offset = clampedOffset(proposed, scale: scale)
            }
            .onEnded { _ in committedOffset = offset }
    }

    private func toggleZoom() {
        withAnimation(.snappy) {
            scale = scale > 1 ? 1 : 2.5
            offset = .zero
        }
        committedScale = scale
        committedOffset = .zero
    }

    /// Keeps the zoomed photo from being dragged entirely off its own frame.
    private func clampedOffset(_ proposed: CGSize, scale: CGFloat) -> CGSize {
        let limit = max(side * (scale - 1) / 2, 0)
        return CGSize(
            width: min(max(proposed.width, -limit), limit),
            height: min(max(proposed.height, -limit), limit)
        )
    }
}
