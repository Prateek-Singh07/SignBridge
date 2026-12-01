//
//  CameraPreviewView.swift
//  SignBridge_1
//
//  Created by KIET2 on 23/10/26.
//

import AVFoundation
import SwiftUI
import UIKit

/// UIViewRepresentable hosting AVCaptureVideoPreviewLayer for live camera display.
struct CameraPreviewView: UIViewRepresentable {
    let session: AVCaptureSession
    let presentation: CameraPresentation

    func makeUIView(context: Context) -> CameraPreviewUIView {
        let view = CameraPreviewUIView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        view.presentation = presentation
        return view
    }

    func updateUIView(_ uiView: CameraPreviewUIView, context: Context) {
        if uiView.previewLayer.session !== session {
            uiView.previewLayer.session = session
        }
        uiView.presentation = presentation
    }
}

/// Backing UIView whose layer is an AVCaptureVideoPreviewLayer.
final class CameraPreviewUIView: UIView {
    var presentation: CameraPresentation? {
        didSet { applyPresentation() }
    }
    override class var layerClass: AnyClass {
        AVCaptureVideoPreviewLayer.self
    }

    var previewLayer: AVCaptureVideoPreviewLayer {
        guard let layer = layer as? AVCaptureVideoPreviewLayer else {
            fatalError("Expected AVCaptureVideoPreviewLayer")
        }
        return layer
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        applyPresentation()
    }

    private func applyPresentation() {
        if let connection = previewLayer.connection {
            presentation?.apply(to: connection)
        }
    }
}
