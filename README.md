# Vidgen

Experimental on-device Wan 2.1 1.3B text-to-video for iPhone. MP4 output with optional scene sound and offline English dialogue. The unsigned IPA requires signing before installation.

## Build and install

Open Actions → Build unsigned iPhone IPA. Choose the latest successful app run and download Vidgen-unsigned. Unzip the artifact once and sign Vidgen.ipa with your own provisioning profile using a compatible iOS sideloading tool. You can also run the workflow manually on main. The build uses an arm64 device target with iOS 17 minimum.

## First render

Download about 6.15 GB over Wi-Fi. Keep the app in the foreground. The download uses Hugging Face and checks file sizes. Once all three files are present, turn on airplane mode to test local inference. Try the sample prompt with 9 frames at 12 steps. Share the MP4 or open Files → On My iPhone → Vidgen. At 8 fps the three presets last about 1.1, 2.1 and 3.1 seconds.

Experimental. No physical iPhone validation yet. Long render times, heat, noisy results and termination by iOS under memory pressure are possible. The IPA includes the English voice model. Download video weights in-app over Wi-Fi. You can leave Vidgen or lock your phone during downloads. iOS schedules the transfers and force-quitting can cancel them. Keep the app open during rendering. Removing the app deletes local models and videos. Back up wanted clips first.

## Sound controls

- Write English speech in the dialogue field and preview the selected Kokoro voice. Check the duration before rendering. For longer lines use 25 frames. Speech must fit inside the video after the chosen start time. If mixing fails, the silent render stays available.
- Auto chooses a bundled ambience and effect from English keywords. Pick an explicit sound if the prompt has no matching words. Set both to Off and leave dialogue empty for silent video.
- The automatic effect cue follows the largest change in pixel intensity between consecutive frames. Footsteps repeat every half second. Camera motion can shift the cue. Turn off motion sync to set the effect frame manually. The speech slider controls start time independently. Music is excluded.
- Test background transfers by starting setup on Wi-Fi, locking the phone, and reopening after transfer. Verify an airplane-mode voice preview, then render a clip and check the exported audio in Files.

## Components

- [Kokoro English v0.19](https://github.com/k2-fsa/sherpa-onnx/releases/tag/tts-models) via [sherpa-onnx v1.12.20](https://github.com/k2-fsa/sherpa-onnx/releases/tag/v1.12.20), ONNX Runtime and eSpeak NG phonemization. See voice.sh for pinned archives and checksums.
- Bundled ambience and effects created with Sound, converted to mono PCM at 24 kHz.


- [stable-diffusion.cpp](https://github.com/leejet/stable-diffusion.cpp) and GGML with Metal. See licenses inside the app bundle.
- [Wan 2.1 1.3B T2V FP16 and VAE](https://huggingface.co/Comfy-Org/Wan_2.1_ComfyUI_repackaged)
- [UMT5 XXL encoder Q3_K_M](https://huggingface.co/city96/umt5-xxl-encoder-gguf)

## Optional lip sync (0.3)

Enter a short English line, preview it, turn on **Lip sync**, and download the additional 145 MB model over Wi-Fi. Select 25 frames for up to 3.125 seconds. Start with a well-lit close-up of a single adult facing the camera. The chosen speech start applies to both audio and lip motion. Vidgen checks that speech fits before starting Wan.

The app uses Vision landmarks on the original eight frames per second. It updates only the mouth area at 24 fps using the dry Kokoro waveform. Frames outside the dialogue or without a clear single face keep their original pixels. Small faces, profiles, occlusions and cuts can cause skipped frames or visual artifacts. A message after rendering reports incomplete coverage.

[Wav2Lip](https://github.com/Rudrabha/Wav2Lip) pretrained weights are for personal, academic and research use only. Commercial use requires separate authorization. The optional [ONNX conversion](https://huggingface.co/facefusion/models-3.0.0/blob/728b9659bd9691bf32cbf7f61af478d94b7ba81e/wav2lip_gan_96.onnx) is downloaded directly to the device and verified by SHA-256. The IPA does not include these weights.
