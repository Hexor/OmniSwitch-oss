//
//  PrivateAPI.swift
//  OmniSwitch
//
//  Copyright (C) 2026 Orbit
//
//  This program is free software: you can redistribute it and/or modify
//  it under the terms of the GNU General Public License as published by
//  the Free Software Foundation, either version 3 of the License, or
//  (at your option) any later version.
//
//  This program is distributed in the hope that it will be useful,
//  but WITHOUT ANY WARRANTY; without even the implied warranty of
//  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
//  GNU General Public License for more details.
//
//  You should have received a copy of the GNU General Public License
//  along with this program.  If not, see <https://www.gnu.org/licenses/>.
//

import ApplicationServices
import CoreGraphics

// MARK: - Private API Interface Declarations
//
// The declarations below are call interfaces for private symbols that already exist in system frameworks — they are just interface declarations (with the one correct signature),
// not their implementation. We use them to precisely match windows enumerated by CGWindowList with Accessibility (AX) API window objects.
//
// ⚠️ Private API Maintenance Notes:
//   - This is OmniSwitch's only (Phase 0) call that descends to the private layer; it should be wrapped in an independent wrapper with dlsym fallback later,
//     so that when the symbol is missing in future macOS versions, it "fails gracefully + falls back to frame matching" instead of crashing.
//   - For anything that can be accomplished equivalently with public APIs, do not descend to this layer.
//
// `_AXUIElementGetWindow(element, &wid)`: Gets the CoreGraphics window ID (CGWindowID) corresponding to an AX window element.
@_silgen_name("_AXUIElementGetWindow")
@discardableResult
func _AXUIElementGetWindow(_ element: AXUIElement, _ windowID: UnsafeMutablePointer<CGWindowID>) -> AXError
