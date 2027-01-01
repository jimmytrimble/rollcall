#if canImport(UIKit)
import SwiftUI
import UIKit

/// A photo the user just picked, waiting to be positioned before it becomes
/// their avatar. Identifiable so it can drive `fullScreenCover(item:)`.
struct AvatarCropCandidate: Identifiable {
    let id = UUID()
    let image: UIImage
}

/// Move-and-scale step for a new profile photo: drag to reposition, pinch to
/// zoom, then confirm. Nothing is uploaded until the user taps "Use Photo".
struct AvatarCropView: View {
    let image: UIImage
    /// Crop window shape: a circle for avatars, a rounded square for covers.
    /// The output is a square either way.
    var isCircular = true
    /// Pixel size of the square output.
    var outputDimension: CGFloat = 400
    /// Receives the square, already-downscaled crop when the user confirms.
    let onConfirm: (UIImage) -> Void

    @Environment(\.dismiss) private var dismiss

    /// Side length of the square crop window, measured from the container.
    @State private var cropSide: CGFloat = 300
    @State private var scale: CGFloat = 1
    @State private var committedScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var committedOffset: CGSize = .zero

    private let maxScale: CGFloat = 5
    private var cropShape: AnyShape {
        isCircular ? AnyShape(Circle())
                   : AnyShape(RoundedRectangle(cornerRadius: cropSide * 0.13, style: .continuous))
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                Image(uiImage: image)
                    .resizable()
                    .frame(width: baseSize.width * scale, height: baseSize.height * scale)
                    .offset(offset)

                // Dim everything outside the crop window.
                Rectangle()
                    .fill(Color.black.opacity(0.62))
                    .overlay(
                        cropShape
                            .frame(width: cropSide, height: cropSide)
                            .blendMode(.destinationOut)
                    )
                    .compositingGroup()
                    .ignoresSafeArea()
                    .allowsHitTesting(false)

                cropShape
                    .stroke(Theme.gold.opacity(0.9), lineWidth: 2)
                    .frame(width: cropSide, height: cropSide)
                    .allowsHitTesting(false)

                VStack {
                    Spacer()
                    Text("Drag to move · Pinch to zoom")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.75))
                        .padding(.bottom, 24)
                }
                .allowsHitTesting(false)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .contentShape(Rectangle())
            .gesture(dragGesture.simultaneously(with: magnifyGesture))
            .onTapGesture(count: 2) { resetPosition() }
            .onGeometryChange(for: CGFloat.self) { proxy in
                max(min(proxy.size.width, proxy.size.height) - 48, 120)
            } action: { newSide in
                cropSide = newSide
                offset = clampedOffset(offset, scale: scale)
                committedOffset = offset
            }
            .navigationTitle("Move and Scale")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(.white)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Use Photo") {
                        onConfirm(croppedImage())
                        dismiss()
                    }
                    .fontWeight(.bold)
                    .foregroundStyle(Theme.gold)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Geometry

    /// Image size at scale 1: aspect-filled so its shorter side spans the crop window.
    private var baseSize: CGSize {
        let shortest = min(image.size.width, image.size.height)
        guard shortest > 0 else { return CGSize(width: cropSide, height: cropSide) }
        let fit = cropSide / shortest
        return CGSize(width: image.size.width * fit, height: image.size.height * fit)
    }

    /// Keeps the image covering the whole crop window — no empty edges.
    private func clampedOffset(_ proposed: CGSize, scale: CGFloat) -> CGSize {
        let maxX = max((baseSize.width * scale - cropSide) / 2, 0)
        let maxY = max((baseSize.height * scale - cropSide) / 2, 0)
        return CGSize(
            width: min(max(proposed.width, -maxX), maxX),
            height: min(max(proposed.height, -maxY), maxY)
        )
    }

    // MARK: - Gestures

    private var dragGesture: some Gesture {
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

    private var magnifyGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                scale = min(max(committedScale * value.magnification, 1), maxScale)
                offset = clampedOffset(offset, scale: scale)
            }
            .onEnded { _ in
                committedScale = scale
                committedOffset = offset
            }
    }

    private func resetPosition() {
        withAnimation(.snappy) {
            scale = 1
            offset = .zero
        }
        committedScale = 1
        committedOffset = .zero
    }

    // MARK: - Rendering

    /// Renders exactly what sits inside the crop window into a small square image.
    private func croppedImage() -> UIImage {
        let output = outputDimension
        let ratio = output / cropSide
        let width = baseSize.width * scale * ratio
        let height = baseSize.height * scale * ratio
        let drawRect = CGRect(
            x: (output - width) / 2 + offset.width * ratio,
            y: (output - height) / 2 + offset.height * ratio,
            width: width,
            height: height
        )
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: output, height: output)
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.black.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            image.draw(in: drawRect)
        }
    }
}
#endif
