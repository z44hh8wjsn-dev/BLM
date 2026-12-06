# BLM motion and Liquid Glass notes

This pass adds a shared motion language to the SwiftUI interface. The goal is a quiet Apple-like feel: movement should clarify hierarchy and state changes, not compete with the content.

## Motion primitives

- `BLMTransitions.screen` is used for main section changes: a short fade-through with a very small scale and vertical movement.
- `BLMTransitions.glass` is used for transient glass panels and conditional content: fade, slight scale and a restrained upward reveal.
- `View.softAppear(delay:distance:scale:)` provides a staggered entrance for important screen groups. It fades opacity, clears a small blur and settles into place with a spring.
- `View.staggered(index:visible:)` adds a lighter version of the same treatment to sidebar rows and setup choices.
- `PressableButtonStyle` continues to provide the small press-depth response for buttons.

## Where it is applied

- Home: header, new conversation action, beta notice and content columns.
- Setup: logo/header, device options, selection highlight and Continue action.
- Sidebar and navigation: drawer depth, row reveals and section transitions.
- Models: recommendations, source controls, search controls and result-state changes.
- AI Tools: category groups enter in a short cascade.
- Agent: header, team card and ready state.
- Voice: the orb, status, microphone, transcript/reply cards and options.
- Library: empty, search-empty and list states.

## Accessibility and performance

- Entrance and stagger effects respect the system `accessibilityReduceMotion` preference.
- The app's existing Reduce Animations preference disables the root navigation animation transaction.
- No third-party animation dependency or continuously running background timer was added by this pass.
- The voice-orb movie in `Design-Previews/` is a design reference only. It is not copied into the installed app bundle; the app renders the motion natively with SwiftUI.

## Preview

See [the BLM Voice Orb animation preview](Design-Previews/BLM-Voice-Orb-Animation.mp4).


## Native Liquid Glass pass (iOS 26+)

- Uses SwiftUI's native `glassEffect`, `GlassEffectContainer`, `glassEffectID`, and
  `glassEffectTransition` APIs behind iOS 26 availability checks.
- Sidebar surface, selected navigation highlight, search field, navigation controls,
  chat composers, setup selectors, and floating action controls use native system glass.
- Standard buttons use the system `glass` / `glassProminent` button styles, not a custom
  blur layer applied to button labels.
- Static information panels and activity/file cards remain opaque low-contrast content
  surfaces. This follows Apple's guidance to reserve Liquid Glass for the control layer.
- Sheets use the platform's default presentation appearance instead of forcing
  `.ultraThinMaterial`, allowing current iPadOS to render its native sheet treatment.
- iOS 17-25 keep a restrained `.ultraThinMaterial` fallback.
- Not compiled or visually verified with Xcode or on an iPad in this environment.
