# Landscape and Responsive Layout

This update makes the app shell and primary pages adapt to the actual window dimensions instead of assuming a portrait canvas.

## Shared page container

`BLM/Components/Layout/AdaptiveScrollView.swift` provides a scroll container that measures its available geometry, applies smaller margins in short/narrow windows, centers content on wide iPad windows, and keeps tall content reachable by scrolling. It is used by Home, Models, Model Detail, Agent setup and its editor, Agent Team, AI Tools and its runner, AI Booster, Voice, and the GGUF variants sheet.

## App shell and sidebar

`RootView` now sizes the drawer from the current window width and uses a shorter top bar in compact-height windows. The sidebar keeps its brand header and model/settings footer visible while its navigation and recent conversations scroll independently. This prevents the lower sections from being clipped in landscape or Stage Manager windows.

## Chat and voice

Regular Chat and Agent Chat keep their composers in bottom safe-area insets. Chat uses smaller horizontal margins and less decorative edge glow, while Agent Chat's unavailable state is now scrollable. Voice switches to a two-column layout in landscape and remains a stacked page in portrait; both versions scroll when the window is too short to show every optional panel.

## Setup

The device setup screen reduces its decorative vertical spacing and brand mark size in short windows. The walkthrough already scrolls its page content independently of its fixed navigation controls.

## Build notes

No package, target, test source list, bundle identifier, product name, or CI workflow changes are required. The new SwiftUI component is under `BLM/Components/Layout/`, which is auto-included by the existing XcodeGen source rule.
