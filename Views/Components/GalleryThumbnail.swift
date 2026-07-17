//
//  GalleryThumbnail.swift
//  Shutter
//
//  52px rounded square showing the most recent captured image
//

import SwiftUI

struct GalleryThumbnail: View {
    let image: UIImage?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            RoundedRectangle(cornerRadius: CameraGeometry.thumbnailRadius)
                .fill(Color.white.opacity(0.06))
                .frame(width: CameraGeometry.thumbnailSize, height: CameraGeometry.thumbnailSize)
                .overlay(
                    Group {
                        if let image = image {
                            Image(uiImage: image)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: CameraGeometry.thumbnailSize, height: CameraGeometry.thumbnailSize)
                                .clipShape(RoundedRectangle(cornerRadius: CameraGeometry.thumbnailRadius))
                        } else {
                            Image(systemName: "photo")
                                .font(.system(size: 18))
                                .foregroundColor(.white.opacity(0.4))
                        }
                    }
                )
                .overlay(
                    RoundedRectangle(cornerRadius: CameraGeometry.thumbnailRadius)
                        .stroke(Color.white.opacity(0.35), lineWidth: 1.5)
                )
        }
    }
}
