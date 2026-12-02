//  ImageViews.swift
//  L5: what you can do with a selected image (Copy · Text (OCR) · Delete), and the iPad camera.

import SwiftUI
import CaptionNotesUI

struct ImageActionBar: View {
    let reading: Bool
    let onCopy: () -> Void
    let onText: () -> Void
    let onDelete: () -> Void
    let onDone: () -> Void

    var body: some View {
        HStack(spacing: 2) {
            action("Copy", symbol: "doc.on.doc", action: onCopy)
            if reading {
                VStack(spacing: 3) {
                    ProgressView().controlSize(.small)
                    Text("Reading…").cnTextStyle(.meta)
                }
                .frame(minWidth: 72, minHeight: CNSpace.minTarget)
                .accessibilityLabel("Reading the text in the image")
            } else {
                action("Text (OCR)", symbol: "text.viewfinder", action: onText)
            }
            action("Delete", symbol: "trash", tint: CNColor.errorText, action: onDelete)
            Rectangle().fill(CNColor.borderDefault).frame(width: 1, height: 28).padding(.horizontal, CNSpace.s1)
            action("Done", symbol: "checkmark", action: onDone)
        }
        .padding(.horizontal, CNSpace.s2)
        .padding(.vertical, CNSpace.s1)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(CNColor.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(CNColor.borderDefault))
        .shadow(color: .black.opacity(0.08), radius: 10, y: 4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Image")
    }

    private func action(_ title: String, symbol: String, tint: Color = CNColor.textPrimary,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 16, weight: .medium))
                Text(title).cnTextStyle(.meta)
            }
            .foregroundStyle(tint)
            .frame(minWidth: 64, minHeight: CNSpace.minTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

#if os(iOS)
import UIKit

/// Take a photo with the iPad camera.
struct CameraPicker: UIViewControllerRepresentable {
    static var isAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }
    let onPhoto: (Data?) -> Void
    @Environment(\.dismiss) private var dismiss

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            let image = info[.originalImage] as? UIImage
            parent.onPhoto(image?.jpegData(compressionQuality: 0.9))
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIImagePickerController, context: Context) {}
}
#endif
