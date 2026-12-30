# My KTV Player V2 - Combined YouTube KTV Prototype

Developer: Moe Tain Yan

This package combines the current My KTV Player source with the V2 YouTube browser/DSP prototype and the Professional KTV layout.

## Included

- Existing local audio/video playback, queue, lyrics, settings and AI model screen source retained.
- Built-in YouTube mobile website screen at the YouTube KTV navigation item.
- First-stage JavaScript Web Audio DSP prototype (`assets/dsp/ktv_dsp.js`) with Vocal Reduction, Bass, Treble and Master controls.
- Separate Professional KTV landscape layout entry from the TV icon in the main toolbar.
- Existing Android GitHub Actions workflow retained.

## Important integration limits

- The built-in YouTube browser and the older YouTube iframe/player state are separate playback paths in this prototype. The standalone KTV layout in `main.dart` does not yet share the WebView browser's media session. Use the KTV mode control inside the YouTube KTV browser for that browser's own landscape console.
- WebView/YouTube may prevent Web Audio from accessing the media stream. The DSP reports an unsupported/capture-blocked status in that case. This must be tested on the target Redmi device.
- Vocal Reduction is stereo DSP, not AI stem separation. Centered instruments and mono audio may also be reduced.
- MIC input, Echo and Reverb sliders in the older standalone KTV layout are UI controls only and are not connected to microphone DSP.
- Bluetooth latency and Android/HyperOS audio routing have not been validated.
- This source package has not been Flutter-built or device-tested in this environment. Build it with GitHub Actions before installing.

## Build

Upload the contents of `my-ktv-player-main/` to the root of the existing GitHub repository, preserving `.github/workflows/android.yml`, then run the Android workflow.
