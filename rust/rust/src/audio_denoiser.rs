//! Streaming DeepFilterNet3 and RNNoise adapters for 48 kHz mono microphone audio.
//!
//! The C ABI is intentionally frame-oriented so native WebRTC capture adapters
//! can call it without crossing into Dart. Create one state per microphone
//! channel on a non-real-time thread, then call process with exactly 480 samples
//! (10 ms at 48 kHz) from the audio callback. DeepFilterNet3 adds about 30 ms
//! of algorithmic delay; RNNoise adds about 10 ms.

use dfn3_rs::{Denoiser, FRAME_SIZE};
use std::panic::{catch_unwind, AssertUnwindSafe};

/// Creates an independent RNNoise fallback stream state.
#[no_mangle]
pub extern "C" fn commet_rnnoise_create() -> *mut nnnoiseless::DenoiseState<'static> {
    catch_unwind(nnnoiseless::DenoiseState::new)
        .map(Box::into_raw)
        .unwrap_or(std::ptr::null_mut())
}

/// Processes one 10 ms mono frame at 48 kHz. The public PCM format is normalized
/// f32; RNNoise internally expects f32 values scaled like signed 16-bit PCM.
/// Returns 0 on success, -1 for invalid arguments/frame size, and -2 on panic.
#[no_mangle]
pub unsafe extern "C" fn commet_rnnoise_process(
    state: *mut nnnoiseless::DenoiseState<'static>,
    input: *const f32,
    output: *mut f32,
    samples: usize,
) -> i32 {
    if state.is_null() || input.is_null() || output.is_null()
        || samples != nnnoiseless::DenoiseState::FRAME_SIZE
    {
        return -1;
    }

    catch_unwind(AssertUnwindSafe(|| {
        let input = std::array::from_fn(|index| {
            let sample = *input.add(index);
            if sample.is_finite() {
                sample.clamp(-1.0, 1.0) * 32767.0
            } else {
                0.0
            }
        });
        let mut enhanced = [0.0_f32; nnnoiseless::DenoiseState::FRAME_SIZE];
        (*state).process_frame(&mut enhanced, &input);
        for (index, sample) in enhanced.iter().enumerate() {
            *output.add(index) = (sample / 32767.0).clamp(-1.0, 1.0);
        }
    }))
    .map(|_| 0)
    .unwrap_or(-2)
}

/// Releases an RNNoise state created by [commet_rnnoise_create].
#[no_mangle]
pub unsafe extern "C" fn commet_rnnoise_destroy(
    state: *mut nnnoiseless::DenoiseState<'static>,
) {
    if !state.is_null() {
        drop(Box::from_raw(state));
    }
}

/// Creates an independent DeepFilterNet3 stream state.
///
/// Construction loads/initializes the model and may allocate; never call this
/// from the audio callback. Returns null if initialization panics.
#[no_mangle]
pub extern "C" fn commet_dfn3_create() -> *mut Denoiser {
    catch_unwind(|| Box::into_raw(Box::new(Denoiser::new())))
        .unwrap_or(std::ptr::null_mut())
}

/// Processes one 10 ms mono frame of normalized f32 PCM at 48 kHz.
///
/// Returns 0 on success, -1 for invalid arguments/frame size, and -2 if the
/// DSP panics. The caller should pass through the original
/// input frame on any nonzero result. The function itself does not allocate.
#[no_mangle]
pub unsafe extern "C" fn commet_dfn3_process(
    state: *mut Denoiser,
    input: *const f32,
    output: *mut f32,
    samples: usize,
) -> i32 {
    if state.is_null() || input.is_null() || output.is_null() || samples != FRAME_SIZE {
        return -1;
    }

    catch_unwind(AssertUnwindSafe(|| {
        // Copy and sanitize before inference: a NaN must never poison the
        // recurrent state, and input/output are allowed to alias at the ABI.
        let input_frame = std::array::from_fn(|index| {
            let sample = *input.add(index);
            if sample.is_finite() { sample.clamp(-1.0, 1.0) } else { 0.0 }
        });
        let mut output_frame = [0.0_f32; FRAME_SIZE];
        let _local_snr_db = (*state).process(&input_frame, &mut output_frame);
        std::slice::from_raw_parts_mut(output, FRAME_SIZE).copy_from_slice(&output_frame);
        0
    }))
    .unwrap_or(-2)
}

/// Releases a state created by [commet_dfn3_create].
///
/// Call only after the capture callback has stopped using the state.
#[no_mangle]
pub unsafe extern "C" fn commet_dfn3_destroy(state: *mut Denoiser) {
    if !state.is_null() {
        drop(Box::from_raw(state));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn processes_a_silent_frame() {
        let mut denoiser = Denoiser::new();
        let input = [0.0_f32; FRAME_SIZE];
        let mut output = [0.0_f32; FRAME_SIZE];
        let _local_snr_db = denoiser.process(&input, &mut output);
        assert!(output.iter().all(|sample| sample.is_finite()));
    }

    #[test]
    fn rnnoise_processes_a_silent_frame() {
        let mut denoiser = nnnoiseless::DenoiseState::new();
        let input = [0.0_f32; nnnoiseless::DenoiseState::FRAME_SIZE];
        let mut output = [0.0_f32; nnnoiseless::DenoiseState::FRAME_SIZE];
        denoiser.process_frame(&mut output, &input);
        assert!(output.iter().all(|sample| sample.is_finite()));
    }
}
