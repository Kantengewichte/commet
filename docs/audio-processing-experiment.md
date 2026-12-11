# Microphone noise cancellation experiment

This branch pins Commet to the companion
[Kantengewichte/flutter-webrtc capture-processing fork](https://github.com/Kantengewichte/flutter-webrtc/tree/feature/capture-audio-processing-api).

## Current state

The Rust crate now contains frame-oriented, allocation-free C adapters for
DeepFilterNet3 (preferred) and RNNoise (fallback). Both accept normalized mono
48 kHz float PCM in 480-sample / 10 ms frames. DeepFilterNet3 has about 30 ms
algorithmic delay; RNNoise has about 10 ms. Each stream requires its own state,
created and destroyed off the real-time audio thread.

**The DSP is not yet connected to a WebRTC microphone capture callback.** The
companion fork provides fail-open insertion points on Android, iOS and macOS,
but Commet does not yet register the Rust processors there. Windows, Linux and
browser also need equivalent capture-path hooks. This is a working integration
branch, not a feature-complete all-platform denoiser.

Commet's existing microphone capture paths remain in place:
- Legacy one-to-one calls obtain microphone media through the Matrix SDK.
- Group calls obtain microphone media through LiveKit.
- The explicit default-device capture helper is used on platforms where Commet
  creates the local microphone stream itself.

The next integration step is to link the Rust C ABI into the platform capture
adapters, preserve original frames on any processing error, and add the same
processor to LiveKit's outgoing microphone track. Avoiding Dart callbacks on
the real-time audio thread is intentional.

## Test notes

This branch is not expected to change noise reduction quality yet. Please report
platform, call type (legacy/group), input device, sample rate if known, and any
audio dropouts. The Rust frame processors have unit tests, but no Rust, Flutter,
or native build was run in the authoring environment.
