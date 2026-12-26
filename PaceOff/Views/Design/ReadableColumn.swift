// ReadableColumn.swift
// Keeps a column of cards or text at a comfortable width in a wide window
// (iPad), centred. In a narrower one it changes nothing.

import SwiftUI

extension View {
    func readableColumn(maxWidth: CGFloat = 760) -> some View {
        frame(maxWidth: maxWidth).frame(maxWidth: .infinity)
    }
}
