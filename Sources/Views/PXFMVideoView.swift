import SwiftUI
import AVFoundation

/// 承载 AVSampleBufferDisplayLayer 的视图（零拷贝显示解码结果）
final class PXSampleBufferHostView: UIView {
    override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
    var displayLayer: AVSampleBufferDisplayLayer { layer as! AVSampleBufferDisplayLayer }
}

struct PXFMVideoView: UIViewRepresentable {
    let pipeline: PXFMPipeline

    func makeUIView(context: Context) -> PXSampleBufferHostView {
        let view = PXSampleBufferHostView()
        view.backgroundColor = .black
        if pipeline.displayLayer.superlayer == nil {
            pipeline.displayLayer.removeFromSuperlayer()
            pipeline.displayLayer.frame = view.bounds
            view.layer.addSublayer(pipeline.displayLayer)
        }
        return view
    }

    func updateUIView(_ uiView: PXSampleBufferHostView, context: Context) {
        if pipeline.displayLayer.superlayer !== uiView.layer {
            pipeline.displayLayer.removeFromSuperlayer()
            pipeline.displayLayer.frame = uiView.bounds
            uiView.layer.addSublayer(pipeline.displayLayer)
            pipeline.displayLayer.frame = uiView.bounds
        } else {
            pipeline.displayLayer.frame = uiView.bounds
        }
    }
}
