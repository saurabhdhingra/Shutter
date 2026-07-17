//
//  CameraPreview.swift
//  Shutter
//
//  UIViewRepresentable wrapping AVCaptureVideoPreviewLayer
//

import SwiftUI
import UIKit
internal import AVFoundation

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    var onTapToFocus: ((CGPoint, CGPoint) -> Void)?
    var onPinchToZoom: ((CGFloat) -> Void)?
    var onPinchEnded: (() -> Void)?

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.backgroundColor = .black
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill

        // Add tap gesture for focus
        let tapGesture = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleTap(_:))
        )
        view.addGestureRecognizer(tapGesture)

        // Add pinch gesture for zoom
        let pinchGesture = UIPinchGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handlePinch(_:))
        )
        view.addGestureRecognizer(pinchGesture)

        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {
        // Preview layer automatically resizes with the view
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onTapToFocus: onTapToFocus,
            onPinchToZoom: onPinchToZoom,
            onPinchEnded: onPinchEnded
        )
    }

    class Coordinator: NSObject {
        var onTapToFocus: ((CGPoint, CGPoint) -> Void)?
        var onPinchToZoom: ((CGFloat) -> Void)?
        var onPinchEnded: (() -> Void)?

        init(
            onTapToFocus: ((CGPoint, CGPoint) -> Void)?,
            onPinchToZoom: ((CGFloat) -> Void)?,
            onPinchEnded: (() -> Void)?
        ) {
            self.onTapToFocus = onTapToFocus
            self.onPinchToZoom = onPinchToZoom
            self.onPinchEnded = onPinchEnded
        }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard let view = gesture.view as? PreviewView else { return }
            let screenLocation = gesture.location(in: view)
            let devicePoint = view.previewLayer.captureDevicePointConverted(fromLayerPoint: screenLocation)
            onTapToFocus?(devicePoint, screenLocation)
        }

        @objc func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            switch gesture.state {
            case .changed:
                onPinchToZoom?(gesture.scale)
            case .ended, .cancelled:
                onPinchEnded?()
                gesture.scale = 1.0
            default:
                break
            }
        }
    }
}

// Custom UIView subclass that uses AVCaptureVideoPreviewLayer as its backing layer
class PreviewView: UIView {
    override class var layerClass: AnyClass {
        AVCaptureVideoPreviewLayer.self
    }

    var previewLayer: AVCaptureVideoPreviewLayer {
        layer as! AVCaptureVideoPreviewLayer
    }
}
