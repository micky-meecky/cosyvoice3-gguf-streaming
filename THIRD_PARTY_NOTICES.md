# Third-party notices

This repository contains original documentation and automation plus patches
for a locked CrispASR source revision. It does not redistribute model weights,
voice packs, reference recordings, or a prebuilt CrispASR executable.

| Component | Locked source | License | Distribution note |
| --- | --- | --- | --- |
| CrispASR | `v0.8.25`, commit `6e5bf7ff1de640617726c93a017fd7df855874c4` | MIT | The patches modify this source. Preserve `licenses/CrispASR-LICENSE` and its bundled third-party notices. |
| Fun-CosyVoice3-0.5B-2512 | FunAudioLLM model repository | Apache-2.0 as declared by the upstream model card | Download separately from the upstream publisher. |
| CosyVoice3 GGUF conversion | `cstr/cosyvoice3-0.5b-2512-GGUF`, revision `aa0ea5eb7279bcf54668bcbaa7348019de7d7178` | Apache-2.0 as declared by the publisher | Download separately. This project does not mirror the files. |
| GGML and other CrispASR dependencies | CrispASR submodules and bundled components | Multiple | See `licenses/CrispASR-THIRD_PARTY_NOTICES.txt` and the checked-out upstream source. |

Included license texts:

- `licenses/CrispASR-LICENSE`
- `licenses/CrispASR-THIRD_PARTY_NOTICES.txt`
- `licenses/LICENSE-APACHE-2.0.txt`

Default voice banks may contain third-party prompt material with additional
attribution requirements. Check the selected model repository before
redistribution. The simplest compliant setup is to let every user download
models and voice banks directly from the original publisher.

Private voice packs are biometric-like derived artifacts. Do not publish a
voice pack unless the speaker explicitly authorized that exact distribution.
