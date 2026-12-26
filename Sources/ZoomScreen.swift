import SwiftUI
import UIKit

struct ZoomScreen: UIViewRepresentable {
    let image: UIImage
    let onTap: (CGFloat, CGFloat) -> Void

    func makeUIView(context: Context) -> ZoomView { ZoomView(frame: .zero) }

    func updateUIView(_ view: ZoomView, context: Context) {
        view.picture.image = image
        view.onTap = onTap
    }
}

final class ZoomView: UIScrollView, UIScrollViewDelegate {
    let picture = UIImageView()
    var onTap: ((CGFloat, CGFloat) -> Void)?
    private var fitted = CGSize.zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        delegate = self
        minimumZoomScale = 1
        maximumZoomScale = 5
        bouncesZoom = false
        bounces = false
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        picture.isUserInteractionEnabled = true
        picture.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        addSubview(picture)
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != fitted else { return }
        fitted = bounds.size
        zoomScale = 1
        picture.frame = CGRect(origin: .zero, size: fitted)
        contentSize = fitted
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }

    @objc private func tapped(_ gesture: UITapGestureRecognizer) {
        let size = picture.bounds.size
        guard size.width > 0, size.height > 0 else { return }
        let point = gesture.location(in: picture)
        onTap?(point.x / size.width, point.y / size.height)
    }
}
