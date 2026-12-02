//  CaptionNotesGalleryApp.swift
//  Add this file to a new Xcode "Multiplatform App" target (iPadOS + macOS),
//  add the CaptionNotesUI package as a local dependency, and run on an iPad or "My Mac".

import SwiftUI
import CaptionNotesUI

@main
struct CaptionNotesGalleryApp: App {
    var body: some Scene {
        WindowGroup("Caption Notes Components") {
            ComponentGallery()
        }
        #if os(macOS)
        .defaultSize(width: 1440, height: 900)
        #endif
    }
}
