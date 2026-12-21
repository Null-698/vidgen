# Vidgen

Experimental on-device Wan 2.1 1.3B text-to-video for iPhone. Silent MP4 output. The unsigned IPA requires signing before installation.

## Build and install

Open Actions → Build unsigned iPhone IPA. Choose the latest successful app run and download Vidgen-unsigned. Unzip the artifact once and sign Vidgen.ipa with your own provisioning profile using a compatible iOS sideloading tool. You can also run the workflow manually on main. The build uses an arm64 device target with iOS 17 minimum.

## First render

Download about 6.15 GB over Wi-Fi. Keep the app in the foreground. The download uses Hugging Face and checks file sizes. Once all three files are present, turn on airplane mode to test local inference. Try the sample prompt with 9 frames at 12 steps. Share the silent MP4 or open Files → On My iPhone → Vidgen. At 8 fps the three presets last about 1.1, 2.1 and 3.1 seconds.

Experimental. No physical iPhone validation yet. Long render times, heat, noisy results and termination by iOS under memory pressure are possible. The IPA includes no weights. Removing the app deletes local models and videos. Back up wanted clips first.

## Components

- [stable-diffusion.cpp](https://github.com/leejet/stable-diffusion.cpp) and GGML with Metal. See licenses inside the app bundle.
- [Wan 2.1 1.3B T2V FP16 and VAE](https://huggingface.co/Comfy-Org/Wan_2.1_ComfyUI_repackaged)
- [UMT5 XXL encoder Q3_K_M](https://huggingface.co/city96/umt5-xxl-encoder-gguf)
